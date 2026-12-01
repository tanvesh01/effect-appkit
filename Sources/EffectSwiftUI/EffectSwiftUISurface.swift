import SwiftUI

/// Runs one trusted, self-mounting JavaScriptCore bundle for the lifetime of this surface.
@MainActor
public struct EffectSwiftUISurface: View {
    fileprivate struct Source: Equatable {
        let script: String
        let registrations: [NativeViewRegistration]

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.script.utf8.elementsEqual(rhs.script.utf8) &&
                lhs.registrations.elementsEqual(rhs.registrations, by: { $0 === $1 })
        }
    }

    private let source: Source
    @State private var lifetime = Lifetime()
    #if DEBUG
    private var developmentScript: String?
    #endif

    public init(script: String, registrations: [NativeViewRegistration] = []) {
        source = Source(script: script, registrations: registrations)
    }

    #if DEBUG
    /// Evaluates development updates in the existing JavaScript context, without replacing the mount.
    public init(script: String, registrations: [NativeViewRegistration] = [], developmentScript: String?) {
        self.init(script: script, registrations: registrations)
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
                runtime = try EffectSwiftUIRuntime(script: source.script, registrations: source.registrations)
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
        if node.kind == "textEditor" {
            // The representable identifies the editable AX element, not its surrounding scroll view.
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
        case "text":
            Text(verbatim: node.text)
        case _ where node.registration != nil:
            if let build = node.customContent {
                build(node.children.map { AnyView(NodeView(node: $0).id(ObjectIdentifier($0))) })
            }
        default:
            builtIn
                .padding(node.style?.padding ?? 0)
                .background {
                    if let fill = node.style?.fill {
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
    }

    private var outline: RoundedRectangle { RoundedRectangle(cornerRadius: node.style?.cornerRadius ?? 0) }

    @ViewBuilder private var builtIn: some View {
        switch node.kind {
        case "stack":
            VStack(alignment: node.style?.horizontalAlignment ?? .leading, spacing: node.style?.spacing ?? 8) { children }
        case "row":
            HStack(alignment: node.style?.verticalAlignment ?? .center, spacing: node.style?.spacing ?? 8) { children }
        case "scroll":
            VerticalScroll(followBottom: node.followBottom) { children }
                #if DEBUG
                .clipInspectionTargets()
                #endif
        case "textEditor":
            MultilineEditor(node: node)
        case "label":
            label
        case "button":
            Button(action: node.press) { Text(verbatim: node.text) }
                .keyboardShortcut(node.shortcut)
                .nativeControl(node)
        case "checkbox":
            Toggle(isOn: Binding(get: { node.checked }, set: { node.change(checked: $0) })) { Text(verbatim: node.text) }
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
                .keyboardShortcut(node.shortcut)
                .nativeControl(node)
        case "slider":
            Slider(value: Binding(get: { node.value }, set: { node.change(value: $0) }), in: 0...1)
                .frame(width: 160)
                .accessibilityLabel(Text(verbatim: node.controlLabel))
                .nativeControl(node)
        default: EmptyView()
        }
    }
    private var label: Text {
        var text = Text(verbatim: node.text)
        if let font = node.style?.font { text = text.font(font) }
        if let color = node.style?.foreground { text = text.foregroundStyle(color) }
        return text
    }

    private var children: some View {
        ForEach(node.children, id: \.self) { child in NodeView(node: child) }
    }
}

private extension View {
    @MainActor func nativeControl(_ node: NativeNode) -> some View {
        modifier(NodeTint(color: node.style?.tint)).modifier(NodeFocus(node: node))
    }
}

private extension EnvironmentValues {
    // A writable key path that leaves every inherited environment value untouched.
    var unmodifiedTint: AnyShapeStyle? {
        get { nil }
        set {}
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
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused)
            .onAppear { apply() }
            .onChange(of: node.focusRevision) { apply() }
    }

    private func apply() {
        node.applyFocusRequest { if focused != $0 { focused = $0 } }
    }
}
