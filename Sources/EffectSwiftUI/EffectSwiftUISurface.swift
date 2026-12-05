import SwiftUI
import Textual

/// Runs one trusted, self-mounting JavaScriptCore bundle for the lifetime of this surface.
@MainActor
public struct EffectSwiftUISurface: View {
    fileprivate struct Source: Equatable {
        let script: String
        let registrations: [NativeViewRegistration]
        let transport: EffectHTTPTransport?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.transport === rhs.transport && lhs.script.utf8.elementsEqual(rhs.script.utf8) &&
                lhs.registrations.elementsEqual(rhs.registrations, by: { $0 === $1 })
        }
    }

    private let source: Source
    @State private var lifetime = Lifetime()
    #if DEBUG
    private var developmentScript: String?
    #endif

    public init(script: String, registrations: [NativeViewRegistration] = [], transport: EffectHTTPTransport? = nil) {
        source = Source(script: script, registrations: registrations, transport: transport)
    }

    #if DEBUG
    /// Evaluates development updates in the existing JavaScript context, without replacing the mount.
    public init(script: String, registrations: [NativeViewRegistration] = [], transport: EffectHTTPTransport? = nil, developmentScript: String?) {
        self.init(script: script, registrations: registrations, transport: transport)
        self.developmentScript = developmentScript
    }
    #endif

    public var body: some View {
        ZStack {
            if let runtime = lifetime.runtime {
                #if DEBUG
                if let inspector = runtime.inspector {
                    DevToolsSurface(root: runtime.root, inspector: inspector)
                        .id(ObjectIdentifier(inspector))
                } else {
                    NodeView(node: runtime.root)
                }
                #else
                NodeView(node: runtime.root)
                #endif
            } else if let message = lifetime.errorMessage { Text(verbatim: message).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            #if DEBUG
            lifetime.reload(with: developmentScript)
            #endif
            lifetime.replace(with: source)
        }
        #if DEBUG
        .onChange(of: developmentScript) { lifetime.reload(with: developmentScript) }
        #endif
        .onChange(of: source) { if lifetime.isVisible { lifetime.replace(with: source) } }
        .onDisappear { lifetime.replace(with: nil) }
    }

    @MainActor @Observable
    fileprivate final class Lifetime {
        private(set) var runtime: EffectSwiftUIRuntime?
        private(set) var errorMessage: String?
        @ObservationIgnored private(set) var isVisible = false
        @ObservationIgnored private var pending: Source?
        @ObservationIgnored private var closing = false
        #if DEBUG
        @ObservationIgnored private var developmentScript: String?

        func reload(with script: String?) {
            developmentScript = script
            if let script { runtime?.evaluateDevelopmentScript(script) }
        }
        #endif

        func replace(with source: Source?) {
            isVisible = source != nil
            pending = source
            errorMessage = nil
            guard !closing else { return }
            if let runtime {
                self.runtime = nil
                close(runtime)
            } else {
                mountPending()
            }
        }

        private func close(_ runtime: EffectSwiftUIRuntime) {
            closing = true
            runtime.close { [weak self] in
                guard let self else { return }
                self.closing = false
                self.mountPending()
            }
        }

        private func mountPending() {
            guard let source = pending else { return }
            pending = nil
            do {
                runtime = try EffectSwiftUIRuntime(script: source.script, registrations: source.registrations, transport: source.transport)
                #if DEBUG
                if let developmentScript { runtime?.evaluateDevelopmentScript(developmentScript) }
                #endif
            } catch {
                errorMessage = "EffectSwiftUI: \(error.localizedDescription)"
                if let runtime = (error as? ScriptFailure)?.closingRuntime { close(runtime) }
            }
        }
    }
}

@MainActor
struct NodeView: View {
    let node: NativeNode
    #if DEBUG
    @Environment(NativeInspector.self) private var inspector: NativeInspector?
    #endif

    init(node: NativeNode) { self.node = node }

    var body: some View {
        #if DEBUG
        if let inspector {
            identified.modifier(InspectionTarget(node: node, inspector: inspector))
        } else {
            identified
        }
        #else
        identified
        #endif
    }

    @ViewBuilder private var identified: some View {
        if node.kind == "textEditor" || node.isSection {
            // The representable identifies the editable AX element, not its surrounding scroll view.
            // A section takes no identifier: on a Section, SwiftUI passes modifiers to each row.
            content
        } else if #available(macOS 15, iOS 18, *) {
            content.accessibilityIdentifier(node.accessibilityIdentifier, isEnabled: !node.accessibilityIdentifier.isEmpty)
        } else if node.accessibilityIdentifier.isEmpty {
            content
        } else {
            content.accessibilityIdentifier(node.accessibilityIdentifier)
        }
    }

    @ViewBuilder private var content: some View {
        switch node.kind {
        case "root":
            VStack(alignment: .leading, spacing: 8) { children }
        case "sheet":
            SheetAnchor(node: node)
        case "popover", "alert", "confirmationDialog":
            AnchoredPresentation(node: node)
        case "text":
            Text(verbatim: node.text)
        case "section":
            // Section<S: StringProtocol>(_:content:): a String title is verbatim, like h.label. One initializer and
            // header type for every title, so a header change keeps the section and its rows.
            Section(node.text) { children }
        case "sectionWithFooter":
            // Section(content:header:footer:), not the deprecated init(header:footer:content:). Both slots are
            // always Text, so header and footer writes update the same section and keep its rows.
            Section { children } header: { Text(verbatim: node.text) } footer: { Text(verbatim: node.footerText ?? "") }
        case _ where node.registration != nil:
            if let build = node.customContent {
                build(node.children.map { AnyView(NodeView(node: $0).id(ObjectIdentifier($0))) })
            }
        default:
            // Fixing (false, false) proposes the parent's size unchanged, so an omitted fixedSize keeps the
            // intrinsic layout and one view type. It wraps only the built-in: padding and frames still apply.
            // View.disabled(_:) once for every built-in; false is inert, so the view type never changes and an
            // ancestor's disabled(true) still wins. Containers pass it on; the editor reads isEnabled into isEditable.
            safeAreaBuiltIn
                // Inert defaults keep one view type, so writing or clearing a value never remounts the
                // control. The effects cover the fill and border; opacity applies to the adjusted colors.
                .compositingGroup()
                .brightness(node.style?.brightness ?? 0)
                .saturation(node.style?.saturation ?? 1)
                .contrast(node.style?.contrast ?? 1)
                .grayscale(node.style?.grayscale ?? 0)
                .blur(radius: node.style?.blur?.radius ?? 0, opaque: node.style?.blur?.opaque ?? false)
                .opacity(node.style?.opacity ?? 1)
                .modifier(NodeClip(antialiased: node.style?.clipAntialiased))
                // Outermost, so the parent stack reads it from this child. 0 is SwiftUI's default priority.
                .layoutPriority(node.style?.layoutPriority ?? 0)
                .zIndex(node.style?.zIndex ?? 0)
        }
    }

    private var outline: RoundedRectangle { RoundedRectangle(cornerRadius: node.style?.cornerRadius ?? 0) }

    @ViewBuilder private var safeAreaBuiltIn: some View {
        if !node.scrollAnchor.isEmpty {
            rowInteractiveBuiltIn.id(node.scrollAnchor)
        } else if node.kind == "zStack" {
            borderedBuiltIn.ignoresSafeArea(.container, edges: node.ignoredEdge?.edges ?? [])
        } else { rowInteractiveBuiltIn }
    }

    @ViewBuilder private var rowInteractiveBuiltIn: some View {
        if node.kind == "row", node.listensForHover || !node.contextActions.isEmpty {
            dropAwareBuiltIn.contentShape(Rectangle())
                .onHover(perform: node.hover)
                .contextMenu {
                    ForEach(node.contextActions) { action in
                        Button(action.title) { node.chooseContextAction(action.id) }
                    }
                }
                .disabled(node.disabled)
        } else {
            dropAwareBuiltIn
        }
    }

    @ViewBuilder private var dropAwareBuiltIn: some View {
        if node.acceptsFileDrops {
            borderedBuiltIn.contentShape(Rectangle()).dropDestination(for: DroppedFile.self) { files, _ in
                node.dropFiles(files.map(\.url))
            }
        } else {
            borderedBuiltIn
        }
    }

    private var borderedBuiltIn: some View {
        sizedBuiltIn
            .modifier(NodeRelativeFrame(frame: node.relativeFrame))
            .background {
                if let gradient = node.style?.linearGradient {
                    outline.fill(gradient).allowsHitTesting(false).accessibilityHidden(true)
                } else if let fill = node.style?.fill {
                    outline.fill(fill).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay {
                if let border = node.style?.border, border.width > 0 {
                    outline.strokeBorder(border.color, lineWidth: border.width)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }

    private var sizedBuiltIn: some View {
        builtIn
            .disabled(node.disabled)
            .fixedSize(horizontal: node.style?.fixedSize.horizontal ?? false, vertical: node.style?.fixedSize.vertical ?? false)
            .padding(node.style?.padding ?? EdgeInsets())
            .frame(width: node.style?.width, height: node.style?.height, alignment: node.style?.frameAlignment ?? .center)
            .frame(minWidth: node.style?.minWidth, idealWidth: node.style?.idealWidth, maxWidth: node.style?.maxWidth,
                   minHeight: node.style?.minHeight, idealHeight: node.style?.idealHeight, maxHeight: node.style?.maxHeight,
                   alignment: node.style?.frameAlignment ?? .center)
    }

    @ViewBuilder private var builtIn: some View {
        switch node.kind {
        case "spacer":
            // nil is Spacer()'s platform minimum, not zero.
            Spacer(minLength: node.layoutControls.spacerMinLength)
        case "divider":
            Divider()
        case "stack":
            VStack(alignment: node.style?.horizontalAlignment ?? .leading, spacing: node.style?.spacing ?? 8) { children }
        case "row":
            HStack(alignment: node.style?.verticalAlignment ?? .center, spacing: node.style?.spacing ?? 8) { children }
        case "zStack":
            ZStack(alignment: node.style?.alignment?.native ?? .center) { children }
        case "grid":
            // style.spacing is shorthand for both gaps; each generated gap overrides it. Cleared values restore 8 and leading.
            let controls = node.layoutControls, spacing = node.style?.spacing ?? 8
            Grid(alignment: controls.gridAlignment ?? .leading,
                 horizontalSpacing: controls.gridHorizontalSpacing ?? spacing, verticalSpacing: controls.gridVerticalSpacing ?? spacing) {
                ForEach(node.children, id: \.self) { row in
                    // nil inherits the grid's vertical alignment.
                    GridRow(alignment: row.layoutControls.gridRowAlignment) {
                        ForEach(row.children, id: \.self) { cell in
                            NodeView(node: cell).gridCellColumns(cell.style?.gridCellColumns ?? 1)
                        }
                    }
                }
            }
        case "table":
            if #available(macOS 14.4, iOS 17.4, *) { NodeDataTable(node: node) }
            else { Text(verbatim: "Dynamic table columns require macOS 14.4 or iOS 17.4") }
        case "navigationStack":
            NodeNavigationStack(node: node)
        case "tabView":
            NodeTabView(node: node)
        case "groupBox":
            GroupBox(node.text) { children }
        case "untitledGroupBox":
            GroupBox(content: { children })
        case "disclosureGroup":
            let expansion = Binding(get: { node.isExpanded }, set: { node.requestExpansion($0) })
            if node.disclosureLabel == .firstChild, let header = node.children.first {
                DisclosureGroup(isExpanded: expansion) {
                    ForEach(node.children.dropFirst(), id: \.self) { NodeView(node: $0) }
                } label: { NodeView(node: header) }
            } else {
                DisclosureGroup(node.text, isExpanded: expansion) { children }
            }
        case "scroll":
            Group {
                switch node.scrollAxis {
                case .horizontal: ScrollViewReader { proxy in
                    ScrollView(.horizontal) { HStack(spacing: 8) { children } }
                        .onChange(of: node.scrollRequest) { if let target = node.scrollRequest { proxy.scrollTo(target.anchor, anchor: .leading) } }
                }
                case .vertical: VerticalScroll(followBottom: node.followBottom, request: node.scrollRequest) { children }
                }
            }
                .modifier(NodeScrollIndicators(axis: node.scrollAxis, visibility: node.layoutControls.scrollIndicators))
                #if DEBUG
                .clipInspectionTargets()
                #endif
        case "form":
            node.presentationControls.applyFormStyle(Form { children })
                #if DEBUG
                .clipInspectionTargets()
                #endif
        case "list":
            NodeList(node: node)
                #if DEBUG
                .clipInspectionTargets()
                #endif
        case "textEditor":
            MultilineEditor(node: node)
        case "fileImporter":
            NodeFileImporter(node: node)
        case "textField", "secureField":
            SingleLineField(node: node)
        case "markdown":
            StructuredText(node.text, parser: DocumentMarkdownParser())
                .textual.textSelection(.enabled)
                .modifier(NodeTextStyle(style: node.style))
        case "label":
            let text = node.labelModifiers.apply(to: label).nodeHint(node.hintText)
                .accessibilityAddTraits(node.accessibilityHeading ? .isHeader : [])
                .modifier(NodeTextSelection(enabled: node.textSelectable))
            switch node.lineLimit {
            case .inherited: text
            case .maximum(let limit): text.lineLimit(limit)
            }
        case "button":
            // Button(role:action:label:) in every state: a nil role is Apple's "no assigned role", so
            // setting or clearing a role updates this button instead of swapping in another initializer's view.
            let button = Button(role: node.buttonRole, action: node.press) {
                if node.children.isEmpty { node.labelModifiers.apply(to: label) }
                else { HStack { children } }
            }
                .modifier(node.buttonControls)
                .keyboardShortcut(node.shortcut)
                .nativeControl(node)
            if node.helpText.isEmpty { button } else { button.help(node.helpText) }
        case "checkbox":
            // The generated style is closer to the Toggle, so it replaces the builder's macOS checkbox default.
            Toggle(isOn: Binding(get: { node.checked }, set: { node.change(checked: $0) })) { node.labelModifiers.apply(to: label) }
                .modifier(node.inputControls)
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
                .keyboardShortcut(node.shortcut)
                .nativeControl(node)
        case "stepper":
            // Stepper(_:value:in:step:onEditingChanged:) with a String title, the StringProtocol overload, and Int values.
            // One initializer in every state, so title, range, step and value writes update the same stepper.
            Stepper(node.text, value: Binding(get: { node.stepperValue }, set: { node.change(stepper: $0) }),
                    in: node.stepperRange, step: node.stepperStep)
                .modifier(node.inputControls)
                .nodeHint(node.hintText)
        case "slider":
            // SwiftUI sizes the slider; style width and frame props set a fixed width. Adding or removing a step
            // selects the other initializer.
            let range = node.sliderBounds
            let value = Binding(get: { min(max(node.value, range.lowerBound), range.upperBound) }, set: { node.change(value: $0) })
            Group {
                // SwiftUI traps if the range contains no whole stride or the stride count overflows Int.
                // Keep independent writes safe: cap an oversized step and use continuous input below index precision.
                let span = range.upperBound - range.lowerBound
                if let step = node.sliderStep, span / step <= Double(NativeNode.safeIntegers.upperBound) {
                    Slider(value: value, in: range, step: min(span, step))
                } else { Slider(value: value, in: range) }
            }
                .modifier(node.inputControls)
                .nativeControl(node)
        case "progress":
            // One initializer and label type for every state: value, total and title changes
            // update the same ProgressView instead of replacing it with another overload's view.
            ProgressView(value: node.progress, total: node.total) {
                if !node.text.isEmpty { Text(verbatim: node.text) }
            }
            .modifier(node.inputControls)
            .nodeHint(node.hintText)
        case "gauge":
            // One Apple overload per set of label slots, all macOS 13 / iOS 16, with verbatim Text in each slot. Within
            // one set, value, bounds, title and label text writes update the same gauge; adding or removing a slot
            // selects another overload. Without labels this is Gauge(value:in:label:), as before. Apple has the
            // minimum and maximum labels only with a currentValueLabel; without one, the slot gets EmptyView, the
            // type Apple's overloads without that slot use. SwiftUI positions the value within the bounds.
            Group {
                switch (node.gaugeCurrentValueLabel, node.gaugeBoundsLabels) {
                case (nil, nil):
                    Gauge(value: node.gaugeValue, in: node.gaugeBounds) { Text(verbatim: node.text) }
                case let (current?, nil):
                    Gauge(value: node.gaugeValue, in: node.gaugeBounds) { Text(verbatim: node.text) }
                        currentValueLabel: { Text(verbatim: current) }
                case let (nil, bounds?):
                    Gauge(value: node.gaugeValue, in: node.gaugeBounds) { Text(verbatim: node.text) }
                        currentValueLabel: { EmptyView() }
                        minimumValueLabel: { Text(verbatim: bounds.minimum) }
                        maximumValueLabel: { Text(verbatim: bounds.maximum) }
                case let (current?, bounds?):
                    Gauge(value: node.gaugeValue, in: node.gaugeBounds) { Text(verbatim: node.text) }
                        currentValueLabel: { Text(verbatim: current) }
                        minimumValueLabel: { Text(verbatim: bounds.minimum) }
                        maximumValueLabel: { Text(verbatim: bounds.maximum) }
                }
            }
            .modifier(node.inputControls)
            .nodeHint(node.hintText)
        case "labeledContent":
            // LabeledContent(_:value:) with String title and value: the StringProtocol overload (macOS 13, iOS 16), so
            // both are verbatim Text. One initializer in every state: title and value writes update the same view.
            let row = LabeledContent(node.text, value: node.contentValue)
            if node.labelsHidden { row.labelsHidden() } else { row }
        case "symbolLabel":
            // A String title selects the StringProtocol overload: verbatim, like h.label.
            Label(node.text, systemImage: node.systemImage)
                .modifier(node.symbolLabelControls)
                .modifier(NodeTextStyle(style: node.style))
                .nodeHint(node.hintText)
        case "assetImage":
            if !node.assetName.isEmpty {
                resized(Image(node.assetName, bundle: .main))
                    .modifier(NodeAspectRatio(value: node.style?.aspectRatio))
            }
        case "symbolImage":
            symbolImage
                .modifier(NodeForegroundStyles(styles: node.foregroundStyles))
                .modifier(NodeAspectRatio(value: node.style?.aspectRatio))
                .modifier(NodeTextStyle(style: node.style))
                .nodeLabel(node.controlLabel)
                .nodeHint(node.hintText)
        case "rectangle", "roundedRectangle", "capsule", "circle", "ellipse":
            // One view type in every state, so adding or removing a fill, stroke or border never remounts the shape.
            // Shape.stroke(_:style:) is centered on the path and the overlay does not clip it.
            // InsettableShape.strokeBorder(_:style:antialiased:) insets the same shape by half the line width, so the
            // border lies wholly inside it. A shape with only a stroke or border draws no fill, as those overloads do;
            // an explicit fill is drawn first, then the border, then the stroke. A clear, zero-width stroke draws nothing.
            stockShape.modifier(NodeAspectRatio(value: node.style?.aspectRatio))
        default: EmptyView()
        }
    }

    private func painted(_ shape: some InsettableShape) -> some View {
        let stroke = node.shapeStroke, border = node.shapeStrokeBorder
        return shape.fill(node.shapeFill.map { AnyShapeStyle($0) } ??
                (stroke == nil && border == nil ? AnyShapeStyle(ForegroundStyle()) : AnyShapeStyle(Color.clear)))
            .overlay { if let border { shape.strokeBorder(border.color, style: border.style) } }
            .overlay { if let stroke { shape.stroke(stroke.color, style: stroke.style) } }
    }

    @ViewBuilder private var stockShape: some View {
        switch node.kind {
        case "roundedRectangle":
            let shape = switch (node.cornerSize, node.cornerStyle) {
            case let (size?, style?): RoundedRectangle(cornerSize: size, style: style)
            case let (size?, nil): RoundedRectangle(cornerSize: size)
            case let (nil, style?): RoundedRectangle(cornerRadius: node.cornerRadius, style: style)
            case (nil, nil): RoundedRectangle(cornerRadius: node.cornerRadius)
            }
            painted(shape)
        case "capsule": painted(node.cornerStyle.map { Capsule(style: $0) } ?? Capsule())
        case "circle": painted(Circle())
        case "ellipse": painted(Ellipse())
        default: painted(Rectangle())
        }
    }

    // Both initializers, resizable and symbolRenderingMode return Image, so setting or clearing any of them
    // updates the same view. Unset modifiers are not applied at all.
    private var symbolImage: Image {
        var image = resized(node.variableValue.map { Image(systemName: node.systemImage, variableValue: $0) } ?? Image(systemName: node.systemImage))
        // Exhaustive over the schema's modes: a new mode does not compile until it is mapped here.
        switch node.symbolRenderingMode {
        case .monochrome: image = image.symbolRenderingMode(.monochrome)
        case .hierarchical: image = image.symbolRenderingMode(.hierarchical)
        case .multicolor: image = image.symbolRenderingMode(.multicolor)
        case nil: break
        }
        return image
    }

    private func resized(_ image: Image) -> Image {
        guard let resizing = node.resizing else { return image }
        return image.resizable(capInsets: resizing.capInsets, resizingMode: resizing.mode)
    }

    private var label: Text {
        var text = Text(verbatim: node.text)
        if let family = node.fontFamily {
            #if os(macOS)
            let bodySize = NSFont.systemFontSize
            #else
            let bodySize: CGFloat = 17
            #endif
            text = text.font(node.fontSize.map { .custom(family, fixedSize: $0) } ?? .custom(family, size: bodySize))
        } else if let size = node.fontSize { text = text.font(.system(size: size)) }
        else if let font = node.style?.font { text = text.font(font) }
        if let color = node.style?.foreground { text = text.foregroundStyle(color) }
        return text
    }

    private var children: some View {
        ForEach(node.children, id: \.self) { child in NodeView(node: child) }
    }

}

// Without a value, pass the inherited visibility through so writing or clearing never changes the view type.
private struct NodeScrollIndicators: ViewModifier {
    let axis: AxisNodeValue
    let visibility: ScrollIndicatorVisibility?
    @Environment(\.horizontalScrollIndicatorVisibility) private var horizontal
    @Environment(\.verticalScrollIndicatorVisibility) private var vertical
    func body(content: Content) -> some View {
        content.scrollIndicators(visibility ?? (axis == .horizontal ? horizontal : vertical), axes: axis == .horizontal ? .horizontal : .vertical)
    }
}

/// Without rowIDs: List(content:), SelectionValue == Never, each Effect child one row identified by its native node.
/// With rowIDs: each direct child is identified by its corresponding row ID;
/// the native gesture only proposes a selection and the model's selection prop commits it, as NodeDataTable does.
private struct NodeList: View {
    let node: NativeNode
    @State private var pendingSelection: String??

    var body: some View {
        let rows = node.children
        if let ids = node.listRowIDs, ids.count == rows.count, !rows.contains(where: \.isSection) {
            let selected = pendingSelection ?? node.rowSelection.flatMap { ids.contains($0) ? $0 : nil }
            List(Array(zip(ids, rows)), id: \.0, selection: Binding(get: { selected }, set: { proposed in
                guard selected != proposed else { return }
                pendingSelection = .some(proposed)
                node.requestRowSelection(proposed)
            })) { _, row in NodeView(node: row) }
            .onChange(of: pendingSelection) { pendingSelection = nil }
        } else if node.listRowIDs == nil {
            List { ForEach(rows, id: \.self) { NodeView(node: $0) } }
        } else {
            Text(verbatim: "list rowIDs needs one ID per direct row and no sections")
        }
    }
}

private struct NodeRelativeFrame: ViewModifier {
    let frame: RelativeFrame?
    @ViewBuilder func body(content: Content) -> some View {
        if let frame {
            content.containerRelativeFrame(frame.axis == .horizontal ? .horizontal : .vertical) { length, _ in
                min(frame.max, max(frame.min, length * frame.fraction))
            }
        } else { content }
    }
}

private struct NodeTextSelection: ViewModifier {
    let enabled: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.textSelection(.enabled) } else { content }
    }
}

private struct SheetAnchor: View {
    let node: NativeNode
    @State private var closing = false

    var body: some View {
        let presented = node.isPresented && !closing
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            .sheet(isPresented: Binding(get: { presented }, set: { if node.isPresented { closing = !$0 } }), onDismiss: {
                // Both dismissal paths complete here. A binding write alone is not a completed dismissal.
                node.sheetDismissed()
                closing = false
            }) {
                // Always applied: the omitted value is the system's [.large], so setting or clearing detents keeps this content.
                VStack(alignment: .leading) {
                    ForEach(node.children, id: \.self) { child in NodeView(node: child) }
                }
                .presentationDetents(node.presentationControls.presentationDetentsValue)
            }
    }
}

private struct AnchoredPresentation: View {
    let node: NativeNode

    @ViewBuilder var body: some View {
        if node.kind != "popover" && node.children.dropFirst().contains(where: { $0.kind != "button" }) {
            Text(verbatim: "\(node.kind) needs button actions after its anchor")
        } else if let source = node.children.first {
            let anchor = NodeView(node: source).id(source)
            let presented = Binding(get: { node.isPresented }, set: { if !$0 { node.dismissFromSystem() } })
            switch node.kind {
            case "popover":
                let controls = node.presentationControls
                #if compiler(>=6.0.2)
                // The SDK maps nil to any edge on macOS 15.1/iOS 18.1+, ignores the edge on 15.0/18.0 and uses top earlier.
                let arrowEdge = controls.arrowEdgeValue
                #else
                let arrowEdge = controls.arrowEdgeValue ?? .top
                #endif
                anchor.popover(isPresented: presented, attachmentAnchor: controls.attachmentAnchorValue, arrowEdge: arrowEdge) {
                    VStack(alignment: .leading) {
                        ForEach(node.children.dropFirst(), id: \.self) { NodeView(node: $0) }
                    }
                }
            case "alert":
                anchor.alert(node.text, isPresented: presented) { actions } message: { message }
            default:
                anchor.confirmationDialog(node.text, isPresented: presented, titleVisibility: node.presentationControls.titleVisibilityValue) { actions } message: { message }
            }
        } else {
            Text(verbatim: "\(node.kind) needs an anchor child")
        }
    }

    @ViewBuilder private var message: some View {
        if !node.dialogMessage.isEmpty { Text(verbatim: node.dialogMessage) }
    }

    private var actions: some View {
        ForEach(node.children.dropFirst(), id: \.self) { child in
            Button(child.text, role: child.buttonRole, action: child.press).disabled(child.disabled)
        }
    }
}

private struct NodeTabView: View {
    let node: NativeNode

    var body: some View {
        let tabs = node.tabs, pages = node.children, selection = node.tabSelection
        if tabs.isEmpty && pages.isEmpty {
            EmptyView()
        } else if tabs.count == pages.count, tabs.contains(where: { $0.id == selection }) {
            TabView(selection: Binding(get: { node.tabSelection }, set: { node.requestTab(from: selection, to: $0) })) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    NodeView(node: pages[index]).id(ObjectIdentifier(pages[index]))
                        .tabItem {
                            if let systemImage = tab.systemImage { Label { Text(verbatim: tab.title) } icon: { Image(systemName: systemImage) } }
                            else { Text(verbatim: tab.title) }
                        }
                        .tag(tab.id)
                }
            }
        } else {
            Text(verbatim: "tabView needs one child per tab and a selection matching a tab ID")
        }
    }
}

private struct NodeNavigationStack: View {
    let node: NativeNode

    var body: some View {
        let path = node.navigationPath
        let pages = node.children
        if let root = pages.first, pages.count == path.count + 1 {
            NavigationStack(path: Binding(get: { node.navigationPath }, set: { node.requestBack(from: path, to: $0) })) {
                NodeView(node: root).id(ObjectIdentifier(root))
                    .navigationDestination(for: String.self) { route in
                        if let index = path.firstIndex(of: route) {
                            let page = pages[index + 1]
                            NodeView(node: page).id(ObjectIdentifier(page))
                        }
                    }
            }
        } else {
            Text(verbatim: "navigationStack needs one root child and one child per route")
        }
    }
}

private struct SingleLineField: View {
    let node: NativeNode
    // SwiftUI may write the same edit twice. Compare with the editor's draft, not
    // node.text: the model can reject the first write before the second arrives.
    @State private var draft: String
    @State private var editRevision: UInt = 0

    init(node: NativeNode) {
        self.node = node
        _draft = State(initialValue: node.text)
    }

    var body: some View {
        input.modifier(NodeFocus(node: node))
            .onSubmit { node.submitText(node.text) }
            .onChange(of: editRevision) { reconcile() }
            .onChange(of: Array(node.text.utf8)) { reconcile() }
    }

    private func reconcile() {
        if !draft.utf8.elementsEqual(node.text.utf8) { draft = node.text }
    }

    @ViewBuilder private var input: some View {
        let text = Binding(get: { draft }, set: { value in
            guard !draft.utf8.elementsEqual(value.utf8) else { return }
            draft = value
            editRevision &+= 1
            node.editText(value)
        })
        // Both fields share the submit label, accessibility label, style and size modifiers.
        Group {
            if node.kind == "secureField" { SecureField(node.placeholder, text: text) }
            else { TextField(node.placeholder, text: text, prompt: Text(verbatim: node.placeholder)) }
        }
            .submitLabel(node.submitLabel.native)
            .nodeLabel(node.fieldAccessibilityLabel)
            .modifier(node.inputControls)
    }
}

private extension SubmitLabelNodeValue {
    var native: SubmitLabel {
        switch self {
        case .continue: .continue
        case .done: .done
        case .go: .go
        case .join: .join
        case .next: .next
        case .return: .return
        case .route: .route
        case .search: .search
        case .send: .send
        }
    }
}

private extension IgnoresSafeAreaNodeValue {
    var edges: Edge.Set {
        switch self {
        case .all: .all
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        case .horizontal: .horizontal
        case .vertical: .vertical
        }
    }
}

private struct NamedControlAction: ViewModifier {
    let node: NativeNode
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let name = node.actionName
        return name.isEmpty || !enabled ? content.accessibilityAddTraits([]) :
            content.accessibilityAction(named: Text(verbatim: name)) { node.performAccessibilityAction(name) }
    }
}

private extension View {
    func nodeHint(_ hint: String) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        // Both branches have the same attachment type (also on macOS 14 / iOS 17).
        // Adding no traits leaves the host's hint alone, unlike setting an empty hint.
        hint.isEmpty ? accessibilityAddTraits([]) : accessibilityHint(Text(verbatim: hint))
    }

    func nodeLabel(_ label: String) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        // Like nodeHint: an empty label keeps the one SwiftUI derives from the symbol, without changing the view type.
        label.isEmpty ? accessibilityAddTraits([]) : accessibilityLabel(Text(verbatim: label))
    }

    @MainActor func nativeControl(_ node: NativeNode) -> some View {
        nodeLabel(node.controlLabel).nodeHint(node.hintText).modifier(NamedControlAction(node: node))
            .modifier(NodeTint(color: node.style?.tint)).modifier(NodeFocus(node: node))
    }
}

private extension EnvironmentValues {
    // A writable key path that leaves every inherited environment value untouched.
    var unmodifiedTint: AnyShapeStyle? {
        get { nil }
        set {}
    }
}

private struct NodeForegroundStyles: ViewModifier {
    let styles: [Color]

    func body(content: Content) -> some View {
        // View.foregroundStyle(_:_:) and (_:_:_:). Changing how many styles are set changes the view type.
        switch styles.count {
        case 2: return AnyView(content.foregroundStyle(styles[0], styles[1]))
        case 3: return AnyView(content.foregroundStyle(styles[0], styles[1], styles[2]))
        default: return AnyView(content)
        }
    }
}

private struct NodeTextStyle: ViewModifier {
    let style: NativeStyle?

    func body(content: Content) -> some View {
        // The font reaches both title and icon. Without a style field the label inherits from its host.
        let font = content.transformEnvironment(\.font) { if let font = style?.font { $0 = font } }
        if let color = style?.foreground { return AnyView(font.foregroundStyle(color)) }
        return AnyView(font)
    }
}

// Only images and shapes use this, directly on the image or shape so a resizable image keeps its ratio
// before any frame. There is no inert aspectRatio: adding or removing it changes the view type and remounts these
// stateless views; changing ratio or mode does not. Like SwiftUI's own modifier it does not clip.
private struct NodeAspectRatio: ViewModifier {
    let value: (ratio: CGFloat?, contentMode: ContentMode)?

    @ViewBuilder func body(content: Content) -> some View {
        if let value { content.aspectRatio(value.ratio, contentMode: value.contentMode) } else { content }
    }
}

// Only a stateless leaf may switch branches. No clip and a non-antialiased clip are different drawings.
private struct NodeClip: ViewModifier {
    let antialiased: Bool?

    @ViewBuilder func body(content: Content) -> some View {
        if let antialiased { content.clipped(antialiased: antialiased) } else { content }
    }
}

private struct NodeTint: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        // .tint(nil) clears a host's tint. SwiftUI's Color/ShapeStyle tint modifiers are
        // environment writers: use the same concrete view type whether overriding or inheriting.
        // A ViewBuilder if/else would instead remount the control when adding or removing tint.
        if let color { return AnyView(content.tint(AnyShapeStyle(color))) }
        return AnyView(content.environment(\.unmodifiedTint, nil))
    }
}

@MainActor
private struct NodeFocus: ViewModifier {
    let node: NativeNode
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool
    @State private var acquiring = false

    func body(content: Content) -> some View {
        content.focused($focused)
            .onAppear { apply() }
            .onChange(of: node.focusRevision) { apply() }
            .onChange(of: focused) { _, hasFocus in
                guard hasFocus, acquiring else { return }
                acquiring = false
                // The field editor can move before SwiftUI reports the new focus.
                if !node.wantsFocus { focused = false }
            }
    }

    private func apply() {
        node.applyFocusRequest { requested in
            if requested { acquiring = enabled && !focused }
            if focused != requested { focused = requested }
        }
    }
}
