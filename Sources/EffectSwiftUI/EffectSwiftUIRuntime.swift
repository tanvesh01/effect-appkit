import JavaScriptCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Script may retain node identity, but cannot invoke the model's native methods.
@objc private protocol EffectSwiftUINodeExport: JSExport {}

enum LabelLineLimit: Equatable {
    case inherited, maximum(Int?)
}

struct TabDescriptor: Decodable, Equatable {
    let id: String
    let title: String
    let systemImage: String?
}

struct RowContextAction: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
}

struct ScrollRequest: Decodable, Equatable {
    let anchor: String
    let sequence: Int
}

struct RelativeFrame: Decodable {
    enum Axis: String, Decodable { case horizontal, vertical }
    let axis: Axis
    let fraction, min, max: CGFloat
}

private func isPageID(_ id: String) -> Bool {
    !id.isEmpty && id.utf8.elementsEqual(id.precomposedStringWithCanonicalMapping.utf8)
}

@MainActor @Observable
final class NativeNode: NSObject, EffectSwiftUINodeExport {
    let kind: String
    let registration: NativeViewRegistration?
    @ObservationIgnored fileprivate weak var runtime: EffectSwiftUIRuntime?
    @ObservationIgnored fileprivate(set) weak var parent: NativeNode?
    fileprivate(set) var children: [NativeNode] = []
    // An editor's UTF-16 selection can change even when two Strings compare canonically equal.
    @ObservationIgnored private var storedText: String
    fileprivate(set) var text: String {
        get { access(keyPath: \.text); return storedText }
        set { withMutation(keyPath: \.text) { storedText = newValue } }
    }
    fileprivate(set) var checked = false
    fileprivate(set) var isExpanded = false
    fileprivate(set) var isPresented = false
    fileprivate(set) var acceptsFileDrops = false
    fileprivate(set) var dialogMessage = ""
    var isPresentation: Bool { NodePropControls.isPresented.contains(kind) }
    fileprivate(set) var navigationPath: [String] = []
    fileprivate(set) var tabs: [TabDescriptor] = []
    fileprivate(set) var contextActions: [RowContextAction] = []
    fileprivate(set) var listensForHover = false
    fileprivate(set) var helpText = ""
    fileprivate(set) var tabSelection = ""
    fileprivate(set) var tableRows: [DataTableRow] = []
    fileprivate(set) var tableColumns: [DataTableColumn] = []
    // table and list: one selected row ID. A list's rows are its children, identified by listRowIDs in order.
    fileprivate(set) var rowSelection: String?
    fileprivate(set) var listRowIDs: [String]?
    fileprivate(set) var layoutControls = LayoutControls()
    fileprivate(set) var tableSort: DataTableSort?
    fileprivate(set) var value = 0.0
    // slider: Slider(value:in:) over Double. The default bounds are Apple's 0...1; set bounds always have lower < upper.
    // nil step selects the initializer without a step.
    fileprivate(set) var sliderBounds = 0.0...1.0
    fileprivate(set) var sliderStep: Double?
    // stepper: Stepper(_:value:in:step:) over Int. The default range is the safe-integer range, so every value
    // reported to JavaScript is exact; the default step is Apple's 1.
    static let safeIntegers = -9_007_199_254_740_991...9_007_199_254_740_991
    fileprivate(set) var stepperValue = 0
    fileprivate(set) var stepperRange = NativeNode.safeIntegers
    fileprivate(set) var stepperStep = 1
    // ProgressView: nil is indeterminate. SwiftUI pins a value outside 0...total.
    fileprivate(set) var progress: Double?
    fileprivate(set) var total = 1.0
    // gauge: Gauge(value:in:label:). The default bounds are Apple's 0...1; set bounds always have lower < upper.
    fileprivate(set) var gaugeValue = 0.0
    fileprivate(set) var gaugeBounds = 0.0...1.0
    // gauge: verbatim currentValueLabel and minimumValueLabel/maximumValueLabel text. nil leaves the slot out; ""
    // is a present, empty label. Apple takes the minimum and maximum together, so they are one optional pair.
    fileprivate(set) var gaugeCurrentValueLabel: String?
    fileprivate(set) var gaugeBoundsLabels: GaugeBoundsLabels?
    // labeledContent: the verbatim value text; the title is `text`.
    fileprivate(set) var contentValue = ""
    // SF Symbol name for symbolLabel and symbolImage. SwiftUI draws no glyph for an empty or unknown name.
    fileprivate(set) var systemImage = ""
    fileprivate(set) var assetName = ""
    // symbolImage: nil keeps Image(systemName:); otherwise 0...1 for Image(systemName:variableValue:).
    fileprivate(set) var variableValue: Double?
    // Stock shapes: nil fills with the inherited foreground style. Only roundedRectangle writes a radius.
    fileprivate(set) var shapeFill: Color?
    // Shape.stroke(_:style:), centered on the path. nil draws no stroke.
    fileprivate(set) var shapeStroke: (color: Color, style: StrokeStyle)?
    // InsettableShape.strokeBorder(_:style:antialiased:), wholly inside the shape. nil draws no border.
    fileprivate(set) var shapeStrokeBorder: (color: Color, style: StrokeStyle)?
    fileprivate(set) var cornerRadius = 0.0
    // roundedRectangle: while set, RoundedRectangle(cornerSize:) is drawn and cornerRadius is kept but unused.
    fileprivate(set) var cornerSize: CGSize?
    fileprivate(set) var cornerStyle: RoundedCornerStyle?
    // symbolImage: a schema-listed mode; nil leaves the image unmodified.
    fileprivate(set) var symbolRenderingMode: SymbolRenderingModeNodeValue?
    // symbolImage: 2 or 3 foreground styles (primary, secondary, tertiary); empty applies neither overload.
    fileprivate(set) var foregroundStyles: [Color] = []
    // Both image kinds: nil leaves the image unmodified.
    fileprivate(set) var resizing: ImageResizing?
    fileprivate(set) var controlLabel = ""
    fileprivate(set) var placeholder = ""
    fileprivate(set) var fieldAccessibilityLabel = ""
    fileprivate(set) var buttonControls = ButtonControls()
    fileprivate(set) var presentationControls = PresentationControls()
    fileprivate(set) var symbolLabelControls = SymbolLabelControls()
    fileprivate(set) var inputControls = InputControls()
    fileprivate(set) var submitLabel: SubmitLabelNodeValue = .return
    fileprivate(set) var accessibilityIdentifier = ""
    fileprivate(set) var hintText = ""
    fileprivate(set) var shortcut: KeyboardShortcut?
    // button: nil is Apple's documented "no assigned role", as Button(action:label:) has.
    var buttonRole: ButtonRole? { buttonControls.role }
    fileprivate(set) var wantsFocus = false
    fileprivate(set) var focusRevision: UInt = 0
    fileprivate(set) var followBottom = false
    fileprivate(set) var scrollRequest: ScrollRequest?
    fileprivate(set) var scrollAnchor = ""
    fileprivate(set) var relativeFrame: RelativeFrame?
    fileprivate(set) var accessibilityHeading = false
    fileprivate(set) var textSelectable = false
    fileprivate(set) var fontSize: CGFloat?
    fileprivate(set) var fontFamily: String?
    fileprivate(set) var disclosureLabel: LabelNodeValue?
    fileprivate(set) var scrollAxis = AxisNodeValue.vertical
    fileprivate(set) var ignoredEdge: IgnoresSafeAreaNodeValue?
    fileprivate(set) var actionName = ""
    /// View.disabled(_:). false is SwiftUI's inert value: it never re-enables a disabled ancestor.
    fileprivate(set) var disabled = false
    fileprivate(set) var labelsHidden = false
    fileprivate(set) var lineLimit = LabelLineLimit.inherited
    fileprivate(set) var labelModifiers = LabelModifiers()
    // sectionWithFooter: nil until the footer is written; "" is a present, empty footer.
    fileprivate(set) var footerText: String?
    var isSection: Bool { kind == "section" || kind == "sectionWithFooter" }
    fileprivate(set) var style: NativeStyle?
    fileprivate(set) var customContent: NativeViewRegistration.ContentBuilder?

    fileprivate init(_ kind: String, text: String = "", registration: NativeViewRegistration? = nil) {
        self.kind = kind
        self.storedText = text
        self.registration = registration
    }

    func press() { runtime?.send(self, []) }

    func selectFile(_ url: URL) {
        if let file = localFileReference(url) { runtime?.send(self, [file]) }
    }

    func dropFiles(_ urls: [URL]) -> Bool {
        guard acceptsFileDrops, runtime?.acceptsInput == true else { return false }
        var seen: Set<URL> = []
        let files = urls.filter { seen.insert($0).inserted }.compactMap(localFileReference)
        guard !files.isEmpty else { return false }
        runtime?.send(self, [files])
        return true
    }

    func hover(_ inside: Bool) { runtime?.send(self, [inside]) }

    func chooseContextAction(_ id: String) {
        guard contextActions.contains(where: { $0.id == id }) else { return }
        runtime?.send(self, [id])
    }

    func performAccessibilityAction(_ name: String) {
        guard !name.isEmpty, name == actionName else { return }
        runtime?.send(self, [name, "accessibilityAction"])
    }

    func sheetDismissed() { runtime?.send(self, []) }

    func dismissFromSystem() {
        guard isPresented else { return }
        isPresented = false
        runtime?.send(self, [])
    }

    // The binding proposes a value. Only the model's isExpanded write changes the drawing.
    func requestExpansion(_ expanded: Bool) { runtime?.send(self, [expanded]) }

    func requestBack(from displayed: [String], to proposed: [String]) {
        guard displayed == navigationPath, proposed.count < displayed.count,
              displayed.starts(with: proposed) else { return }
        runtime?.send(self, [proposed])
    }

    func requestTab(from displayed: String, to proposed: String) {
        guard displayed == tabSelection, proposed != displayed, tabs.contains(where: { $0.id == proposed }) else { return }
        runtime?.send(self, [proposed])
    }

    func change(checked: Bool) {
        guard let runtime, runtime.acceptsInput else { return }
        self.checked = checked
        runtime.send(self, [checked])
    }

    func requestRowSelection(_ id: String?) {
        guard id != rowSelection else { return }
        // Hiding or removing a selected row is not a user deselection: only a displayed row can be selected or cleared.
        guard let visible = id ?? rowSelection,
              kind == "list" ? listRowIDs?.contains(visible) == true : tableRows.contains(where: { $0.id == visible }) else { return }
        runtime?.send(self, [id as Any? ?? NSNull()])
    }

    func requestTableSort(_ sort: DataTableSort) {
        guard sort != tableSort, tableColumns.contains(where: { $0.id == sort.column }) else { return }
        runtime?.send(self, [["column": sort.column, "ascending": sort.ascending] as [String: Any], "sort"])
    }

    func change(stepper value: Int) {
        guard let runtime, runtime.acceptsInput else { return }
        stepperValue = value
        runtime.send(self, [value])
    }

    func change(value: Double) {
        guard let runtime, runtime.acceptsInput else { return }
        self.value = value
        runtime.send(self, [value])
    }

    func editText(_ text: String) {
        guard let runtime, runtime.acceptsInput else { return }
        self.text = text
        runtime.send(self, [text])
    }

    func submitText(_ text: String) { runtime?.send(self, [text, "submit"]) }

    func applyFocusRequest(_ setFocused: (Bool) -> Void) {
        guard focusRevision != 0 else { return }
        if wantsFocus {
            guard let runtime, runtime.pendingFocus === self else { return }
            runtime.pendingFocus = nil
        }
        setFocused(wantsFocus)
    }

    fileprivate func detach() {
        guard let parent else { return }
        if let index = parent.children.firstIndex(of: self) { parent.children.remove(at: index) }
        self.parent = nil
    }
}

/// Gauge minimumValueLabel and maximumValueLabel text, the bridge's boundsLabels wire.
struct GaugeBoundsLabels: Decodable, Equatable {
    let minimum: String
    let maximum: String
}

struct ScriptFailure: LocalizedError {
    let message: String
    weak var closingRuntime: EffectSwiftUIRuntime?
    var errorDescription: String? { message }
}

private func bridgeError(_ message: String) {
    guard let context = JSContext.current() else { return }
    context.exception = JSValue(newErrorFromMessage: message, in: context)
}

@MainActor
final class EffectSwiftUIRuntime {
    let root = NativeNode("root")
    private weak var sheet: NativeNode?
    fileprivate weak var pendingFocus: NativeNode?
    private var context: JSContext?
    private var closeSurface: JSValue?
    // A disappearing surface or throwing initializer can drop the last external owner.
    private var closingOwner: EffectSwiftUIRuntime?
    private var closeCompletions: [() -> Void] = []
    #if DEBUG
    private var devTools = SwiftUIDevTools()
    private(set) var inspector: NativeInspector?
    #endif
    fileprivate var acceptsInput: Bool {
        #if DEBUG
        if inspector?.blocksInput == true { return false }
        #endif
        return context != nil && closingOwner == nil
    }
    private var lastException: String?
    // A JSValue retains its context; never put callbacks on nodes exported into that context.
    private var listeners: [NativeNode: JSValue] = [:]
    private var customNodes: Set<NativeNode> = []
    private var nextTimer = 0
    private var timers: [Int: (source: DispatchSourceTimer, callback: JSValue)] = [:]
    private var http: SurfaceHTTP?

    init(script: String, registrations: [NativeViewRegistration] = [], transport: EffectHTTPTransport? = nil) throws {
        var byName: [String: NativeViewRegistration] = [:]
        for registration in registrations {
            guard !registration.name.isEmpty else { throw ScriptFailure(message: "Empty SwiftUI registration name") }
            guard byName.updateValue(registration, forKey: registration.name) == nil else {
                throw ScriptFailure(message: "Duplicate SwiftUI registration: \(registration.name)")
            }
        }
        // Preserve registrations from existing apps, even if one already uses a stock name.
        for stock in NativeAppChrome.registrations + NativeDrawing.registrations + NativeInsets.registrations where byName[stock.name] == nil { byName[stock.name] = stock }
        guard let context = JSContext() else { throw ScriptFailure(message: "Cannot create JavaScriptCore context") }
        self.context = context
        http = transport.map(SurfaceHTTP.init)
        root.runtime = self
        context.exceptionHandler = { [weak self] _, error in
            let message = error?.toString() ?? "Unknown JavaScript exception"
            self?.lastException = message
            NSLog("EffectSwiftUI: %@", message)
        }
        installBridge(in: context, registrations: byName)
        closeSurface = context.evaluateScript(Self.bootstrap)
        if lastException == nil { context.evaluateScript(script) }
        if let lastException {
            close()
            throw ScriptFailure(message: lastException, closingRuntime: self)
        }
    }

    #if DEBUG
    func evaluateDevelopmentScript(_ script: String) {
        context?.evaluateScript(script)
    }
    #endif

    func close(completion: (() -> Void)? = nil) {
        guard context != nil else { completion?(); return }
        if let completion { closeCompletions.append(completion) }
        guard closingOwner == nil else { return }
        closingOwner = self
        http?.close()
        http = nil
        #if DEBUG
        inspector?.close()
        inspector = nil
        devTools?.close()
        devTools = nil
        #endif
        if let pending = closeSurface?.call(withArguments: []), pending.isObject {
            let done: @convention(block) () -> Void = { [weak self] in self?.dispose() }
            pending.invokeMethod("then", withArguments: [done, done])
        } else {
            dispose()
        }
    }

    private func dispose() {
        guard let context else { return }
        for timer in timers.values { timer.source.cancel() }
        timers.removeAll()
        listeners.removeAll()
        pendingFocus = nil
        // An exception can leave a partially constructed custom node outside the root.
        for node in customNodes { node.customContent = nil }
        customNodes.removeAll()
        for child in root.children { child.parent = nil }
        root.children.removeAll()
        context.exceptionHandler = nil
        closeSurface = nil
        self.context = nil
        closingOwner = nil
        let completions = closeCompletions
        closeCompletions.removeAll()
        for complete in completions { complete() }
    }

    fileprivate func send(_ node: NativeNode, _ arguments: [Any]) {
        guard acceptsInput else { return }
        listeners[node]?.call(withArguments: arguments)
    }

    private func sendJSON(_ json: String, to node: NativeNode) {
        // Avoid the arguments array for short JSON. Converting a large UTF-8 buffer here didn't beat the object bridge.
        guard json.utf8.count <= 15 else {
            send(node, [json])
            return
        }
        guard acceptsInput, let listener = listeners[node], let context else { return }
        let ctx = context.jsGlobalContextRef
        var exception: JSValueRef?
        if let function = JSValueToObject(ctx, listener.jsValueRef, &exception) {
            // JSON escapes embedded NUL. JSC copies this UTF-8 string and receives one primitive JS argument.
            let text = json.withCString { JSStringCreateWithUTF8CString($0)! }
            defer { JSStringRelease(text) }
            var argument = JSValueMakeString(ctx, text)
            JSObjectCallAsFunction(ctx, function, nil, 1, &argument, &exception)
        }
        if let exception { context.exceptionHandler?(context, JSValue(jsValueRef: exception, in: context)) }
    }

    private func rendererError(_ message: String) {
        // Effect may catch a renderer exception before JSContext sees it.
        lastException = message
        NSLog("EffectSwiftUI: %@", message)
        bridgeError(message)
    }

    private func insert(_ node: NativeNode, into parent: NativeNode, anchor: JSValue) {
        guard node !== root else { return bridgeError("Cannot insert the root") }
        guard node.registration == nil || node.customContent != nil else {
            return bridgeError("Custom SwiftUI node requires props before insertion")
        }
        if let registration = parent.registration {
            guard customNodes.contains(parent) else { return bridgeError("Removed custom SwiftUI node: \(registration.name)") }
            guard registration.isContainer else { return rendererError("Custom leaf cannot contain children: \(registration.name)") }
        } else if !NativeContainers.kinds.contains(parent.kind) {
            return bridgeError("<\(parent.kind)> cannot contain children")
        }
        guard (node.kind == "gridRow") == (parent.kind == "grid") else { return bridgeError("Expected grid > gridRow > cells") }
        // List and Form supply the platform-specific presentation for sections.
        guard !node.isSection || parent.kind == "list" || parent.kind == "form" else { return bridgeError("A section must be a direct child of a list or form") }
        // The footer is part of this element's structure for its lifetime; h.section is the form without one.
        guard node.kind != "sectionWithFooter" || node.footerText != nil else {
            return bridgeError("A sectionWithFooter needs its footer before insertion")
        }
        var ancestor: NativeNode? = parent
        while let current = ancestor {
            guard current !== node else { return bridgeError("Cannot insert an ancestor") }
            ancestor = current.parent
        }
        let before = anchor.toObject() as? NativeNode
        guard anchor.isNull || anchor.isUndefined || before?.parent === parent else {
            return bridgeError("Insertion anchor is not a child of this parent")
        }
        if before === node { return }
        if node.kind == "sheet" {
            guard parent.kind == "zStack" else { return bridgeError("A sheet must be a direct child of a zStack") }
            guard sheet == nil || sheet === node else { return rendererError("Only one sheet per surface is supported") }
            sheet = node
        }
        node.detach()
        if let before, let index = parent.children.firstIndex(of: before) {
            parent.children.insert(node, at: index)
        } else {
            parent.children.append(node)
        }
        node.parent = parent
    }

    private func remove(_ node: NativeNode) {
        guard node !== root else { return bridgeError("Cannot remove the root") }
        node.detach()
        discardListeners(in: node)
    }

    private func discardListeners(in node: NativeNode) {
        if sheet === node { sheet = nil }
        if pendingFocus === node { pendingFocus = nil }
        listeners.removeValue(forKey: node)
        for child in node.children { discardListeners(in: child) }
        if customNodes.remove(node) != nil {
            node.customContent = nil
            node.detach()
            for child in node.children { child.parent = nil }
            node.children.removeAll()
        }
    }

    private func set(_ node: NativeNode, key: String, value: String) {
        guard node.kind != "gridRow" || key == "alignment" else { return bridgeError("gridRow takes only an alignment property") }
        if key == "style" {
            guard node.registration == nil && node.kind != "root" && node.kind != "text" && !node.isPresentation && !node.isSection else {
                return rendererError("Unsupported style on <\(node.kind)>")
            }
            do { node.style = value.isEmpty ? nil : try NativeStyle.decode(value, for: node.kind) }
            catch { rendererError("Invalid style on <\(node.kind)>: \(error)") }
            return
        }
        if key == "accessibilityIdentifier" {
            // On a Section, SwiftUI would pass the identifier to each of its rows.
            guard !node.isSection && !node.isPresentation else { return bridgeError("Unsupported SwiftUI property: \(key)") }
            if node.accessibilityIdentifier != value { node.accessibilityIdentifier = value }
            return
        }
        if let registration = node.registration {
            guard key == "props" else { return bridgeError("Unsupported custom SwiftUI property: \(key)") }
            guard customNodes.contains(node) else { return bridgeError("Removed custom SwiftUI node: \(registration.name)") }
            do {
                node.customContent = try registration.decode(Data(value.utf8)) { [weak self, weak node] encode in
                    guard let self, let node, self.acceptsInput, self.listeners[node] != nil, let context = self.context else { return }
                    // Encoding can synchronously remove the node or replace its listener. Both sends look it up again.
                    switch try encode(context) {
                    case .json(let text): self.sendJSON(text, to: node)
                    case .direct(let value): self.send(node, [value, true])
                    }
                }
            } catch {
                rendererError("Invalid props for custom:\(registration.name): \(error)")
            }
            return
        }
        switch (node.kind, key) {
        case ("row", "listensForHover"):
            guard let flag = Bool(value) else { return bridgeError("Expected a boolean listensForHover") }
            if node.listensForHover != flag { node.listensForHover = flag }
        case ("row", "acceptsFileDrops"):
            guard let flag = Bool(value) else { return bridgeError("Expected a boolean acceptsFileDrops") }
            if node.acceptsFileDrops != flag { node.acceptsFileDrops = flag }
        case ("fileImporter", "title"):
            if node.text != value { node.text = value }
        case (_, "relativeFrame") where NodePropControls.relativeFrame.contains(node.kind):
            if value.isEmpty { node.relativeFrame = nil; return }
            guard let frame = try? JSONDecoder().decode(RelativeFrame.self, from: Data(value.utf8)),
                  (0...1).contains(frame.fraction), frame.min >= 0, frame.max >= frame.min else { return bridgeError("Invalid relative frame") }
            node.relativeFrame = frame
        case ("scroll", "scrollTo"):
            if value.isEmpty { node.scrollRequest = nil; return }
            guard let request = try? JSONDecoder().decode(ScrollRequest.self, from: Data(value.utf8)), isPageID(request.anchor),
                  NativeNode.safeIntegers.contains(request.sequence) else { return bridgeError("Invalid scroll request") }
            node.scrollRequest = request
        case (_, "scrollAnchor") where NodePropControls.scrollAnchor.contains(node.kind): node.scrollAnchor = value
        case ("label", "accessibilityHeading"):
            guard let flag = Bool(value) else { return bridgeError("Expected a boolean accessibilityHeading") }; node.accessibilityHeading = flag
        case ("label", "textSelectable"):
            guard let flag = Bool(value) else { return bridgeError("Expected a boolean textSelectable") }; node.textSelectable = flag
        case ("label", "fontSize"):
            if value.isEmpty { node.fontSize = nil; return }
            guard let size = Double(value), size.isFinite, size > 0 else { return bridgeError("Invalid font size") }
            node.fontSize = CGFloat(size)
        case ("label", "fontFamily"): node.fontFamily = value.isEmpty ? nil : value
        case ("disclosureGroup", "label"):
            let label = LabelNodeValue(rawValue: value)
            guard value.isEmpty || label != nil else { return bridgeError("Invalid disclosure label") }
            node.disclosureLabel = label
        case (_, "help") where NodePropControls.help.contains(node.kind):
            if node.helpText != value { node.helpText = value }
        case (_, "contextMenu") where NodePropControls.contextMenu.contains(node.kind):
            guard let actions = try? JSONDecoder().decode([RowContextAction].self, from: Data(value.utf8)),
                  actions.allSatisfy({ isPageID($0.id) }), Set(actions.map(\.id)).count == actions.count else {
                return bridgeError("Invalid row context menu")
            }
            if node.contextActions != actions { node.contextActions = actions }
        case (_, "rows") where NodePropControls.rows.contains(node.kind):
            guard let rows = try? JSONDecoder().decode([DataTableRow].self, from: Data(value.utf8)),
                  rows.allSatisfy({ isPageID($0.id) && $0.cells.keys.allSatisfy(isPageID) }), Set(rows.map(\.id)).count == rows.count else {
                return bridgeError("Invalid table rows")
            }
            node.tableRows = rows
        case (_, "columns") where NodePropControls.columns.contains(node.kind):
            guard let columns = try? JSONDecoder().decode([DataTableColumn].self, from: Data(value.utf8)),
                  columns.allSatisfy({ isPageID($0.id) }), Set(columns.map(\.id)).count == columns.count else {
                return bridgeError("Invalid table columns")
            }
            node.tableColumns = columns
        case (_, "sort") where NodePropControls.sort.contains(node.kind):
            if value.isEmpty { node.tableSort = nil; return }
            guard let sort = try? JSONDecoder().decode(DataTableSort.self, from: Data(value.utf8)), isPageID(sort.column) else {
                return bridgeError("Invalid table sort")
            }
            node.tableSort = sort
        case (_, "selection") where NodePropControls.selection.contains(node.kind):
            guard value.isEmpty || isPageID(value) else { return bridgeError("Invalid row selection") }
            node.rowSelection = value.isEmpty ? nil : value
        case ("list", "rowIDs"):
            if value.isEmpty { node.listRowIDs = nil; return }
            guard let ids = try? JSONDecoder().decode([String].self, from: Data(value.utf8)),
                  ids.allSatisfy(isPageID), Set(ids).count == ids.count else { return bridgeError("Invalid list row IDs") }
            if node.listRowIDs != ids { node.listRowIDs = ids }
        case (_, _) where LayoutControls.keys.contains(key):
            var controls = node.layoutControls
            guard controls.set(kind: node.kind, key: key, wire: value) else {
                return bridgeError("Invalid or unsupported \(node.kind) \(key): \(value)")
            }
            if controls != node.layoutControls { node.layoutControls = controls }
        case (_, "message") where NodePropControls.message.contains(node.kind):
            if node.dialogMessage != value { node.dialogMessage = value }
        case (_, "title") where NodePropControls.title.contains(node.kind):
            if node.text != value { node.text = value }
        case ("navigationStack", "path"):
            guard let path = try? JSONDecoder().decode([String].self, from: Data(value.utf8)),
                  path.allSatisfy(isPageID),
                  Set(path).count == path.count else { return bridgeError("Invalid navigation path") }
            if node.navigationPath != path { node.navigationPath = path }
        case ("tabView", "tabs"):
            guard let tabs = try? JSONDecoder().decode([TabDescriptor].self, from: Data(value.utf8)),
                  tabs.allSatisfy({ isPageID($0.id) && $0.systemImage?.isEmpty != true }), Set(tabs.map(\.id)).count == tabs.count else {
                return bridgeError("Invalid tab descriptors")
            }
            if node.tabs != tabs { node.tabs = tabs }
        case ("tabView", "selection"):
            guard value.isEmpty || isPageID(value) else { return bridgeError("Invalid tab selection") }
            if node.tabSelection != value { node.tabSelection = value }
        case ("button", "focused"), ("checkbox", "focused"), ("slider", "focused"), ("textEditor", "focused"),
             (_, "focused") where SingleLineFields.kinds.contains(node.kind):
            guard let focused = Bool(value) else { return bridgeError("Expected a boolean focus request") }
            guard !focused || !node.wantsFocus else { return }
            node.wantsFocus = focused
            if focused { pendingFocus = node }
            else if pendingFocus === node { pendingFocus = nil }
            node.focusRevision &+= 1
        case ("button", _) where ButtonControls.Key(rawValue: key) != nil:
            var controls = node.buttonControls
            guard let prop = ButtonControls.Key(rawValue: key), controls.set(prop, wire: value) else {
                return bridgeError("Invalid or unavailable button \(key): \(value)")
            }
            if controls != node.buttonControls { node.buttonControls = controls }
        case (_, _) where PresentationControls.Key(rawValue: key).map { PresentationControls.accepts($0, on: node.kind) } == true:
            var controls = node.presentationControls
            guard let prop = PresentationControls.Key(rawValue: key), controls.set(prop, wire: value) else {
                return bridgeError("Invalid \(node.kind) \(key): \(value)")
            }
            if controls != node.presentationControls { node.presentationControls = controls }
        case ("symbolLabel", _) where SymbolLabelControls.Key(rawValue: key) != nil:
            var controls = node.symbolLabelControls
            guard let prop = SymbolLabelControls.Key(rawValue: key), controls.set(prop, wire: value) else {
                return bridgeError("Invalid symbolLabel \(key): \(value)")
            }
            if controls != node.symbolLabelControls { node.symbolLabelControls = controls }
        case ("button", "keyboardShortcut"), ("checkbox", "keyboardShortcut"):
            do { node.shortcut = try Self.shortcut(value) }
            catch { bridgeError(error.localizedDescription) }
        case ("button", "title"), ("checkbox", "title"), ("stepper", "title"), ("progress", "title"), ("gauge", "title"), ("labeledContent", "title"), ("symbolLabel", "title"), ("groupBox", "title"), ("disclosureGroup", "title"), ("section", "title"), ("sectionWithFooter", "title"), ("label", "value"), ("text", "value"):
            if node.text != value { node.text = value }
        case (_, "placeholder") where NodePropControls.placeholder.contains(node.kind):
            if !node.placeholder.utf8.elementsEqual(value.utf8) { node.placeholder = value }
        case ("markdown", "source"):
            if !node.text.utf8.elementsEqual(value.utf8) { node.text = value }
        case (_, "accessibilityLabel") where SingleLineFields.kinds.contains(node.kind):
            node.fieldAccessibilityLabel = value
        case (_, _) where InputControls.key(key, kind: node.kind) != nil:
            var controls = node.inputControls
            guard let prop = InputControls.key(key, kind: node.kind), controls.set(prop, wire: value) else {
                return bridgeError("Invalid or unavailable \(node.kind) \(key): \(value)")
            }
            if controls != node.inputControls { node.inputControls = controls }
        case (_, "submitLabel") where NodePropControls.submitLabel.contains(node.kind):
            guard let label = value.isEmpty ? .return : SubmitLabelNodeValue(rawValue: value) else {
                return bridgeError("Unknown submitLabel: \(value)")
            }
            if node.submitLabel != label { node.submitLabel = label }
        case ("labeledContent", "value") where NodePropControls.value.contains(node.kind):
            if node.contentValue != value { node.contentValue = value }
        case ("textEditor", "value"),
             (_, "value") where NodePropControls.value.contains(node.kind):
            if !node.text.utf8.elementsEqual(value.utf8) { node.text = value }
        case ("sectionWithFooter", "footer"):
            if node.footerText != value { node.footerText = value }
        case (_, "labelsHidden") where NodePropControls.labelsHidden.contains(node.kind):
            guard let hidden = Bool(value) else { return bridgeError("Expected a boolean labelsHidden state") }
            if node.labelsHidden != hidden { node.labelsHidden = hidden }
        case (_, "lineLimit") where NodePropControls.lineLimit.contains(node.kind):
            let limit: LabelLineLimit
            if value.isEmpty { limit = .inherited }
            else if value == "null" { limit = .maximum(nil) }
            else if let n = Int(value), n > 0, NativeNode.safeIntegers.contains(n) { limit = .maximum(n) }
            else { return bridgeError("Expected an empty lineLimit, null, or a positive safe integer") }
            if node.lineLimit != limit { node.lineLimit = limit }
        case (_, _) where TextLabelControls.kinds.contains(node.kind) && LabelModifiers.Key(rawValue: key) != nil:
            var modifiers = node.labelModifiers
            guard let field = LabelModifiers.Key(rawValue: key), modifiers.set(field, wire: value) else {
                return bridgeError("Invalid label modifier: \(key)")
            }
            if modifiers != node.labelModifiers { node.labelModifiers = modifiers }
        case (_, "disabled") where NodePropControls.disabled.contains(node.kind):
            guard let disabled = Bool(value) else { return bridgeError("Expected a boolean disabled state") }
            if node.disabled != disabled { node.disabled = disabled }
        case ("scroll", "followBottom"):
            guard let follow = Bool(value) else { return bridgeError("Expected a boolean followBottom") }
            if node.followBottom != follow { node.followBottom = follow }
        case (_, "axis") where NodePropControls.axis.contains(node.kind):
            guard let axis = value.isEmpty ? .vertical : AxisNodeValue(rawValue: value) else { return bridgeError("Unknown scroll axis") }
            if node.scrollAxis != axis { node.scrollAxis = axis }
        case (_, "ignoresSafeArea") where NodePropControls.ignoresSafeArea.contains(node.kind):
            let edge = IgnoresSafeAreaNodeValue(rawValue: value)
            guard edge != nil || value.isEmpty else { return bridgeError("Unknown safe-area edge") }
            if node.ignoredEdge != edge { node.ignoredEdge = edge }
        case ("checkbox", "checked"):
            guard let checked = Bool(value) else { return bridgeError("Expected a boolean checkbox state") }
            if node.checked != checked { node.checked = checked }
        case (_, "isExpanded") where NodePropControls.isExpanded.contains(node.kind):
            guard let expanded = Bool(value) else { return bridgeError("Expected a boolean expansion state") }
            if node.isExpanded != expanded { node.isExpanded = expanded }
        case (_, "isPresented") where NodePropControls.isPresented.contains(node.kind):
            guard let presented = Bool(value) else { return bridgeError("Expected a boolean presentation state") }
            if node.isPresented != presented { node.isPresented = presented }
        case ("stepper", "value"):
            guard let number = Int(value), NativeNode.safeIntegers.contains(number) else {
                return bridgeError("Expected a safe integer stepper value")
            }
            if node.stepperValue != number { node.stepperValue = number }
        case ("stepper", "range"):
            // Empty is the default range. Each prop is checked alone, so range, step and value may arrive in any order.
            struct Range: Decodable { let lower: Int; let upper: Int }
            let range: ClosedRange<Int>
            if value.isEmpty { range = NativeNode.safeIntegers }
            else {
                guard let wire = try? JSONDecoder().decode(Range.self, from: Data(value.utf8)), wire.lower <= wire.upper,
                      NativeNode.safeIntegers.contains(wire.lower), NativeNode.safeIntegers.contains(wire.upper) else {
                    return bridgeError("Expected an empty stepper range or {lower, upper} safe integers with lower <= upper")
                }
                range = wire.lower...wire.upper
            }
            if node.stepperRange != range { node.stepperRange = range }
        case ("stepper", "step"):
            guard let number = Int(value), number >= 1, NativeNode.safeIntegers.contains(number) else {
                return bridgeError("Expected a stepper step that is a safe integer of at least 1")
            }
            if node.stepperStep != number { node.stepperStep = number }
        case ("slider", "value"):
            guard let number = Double(value), number.isFinite else { return bridgeError("Expected a finite slider value") }
            if node.value != number { node.value = number }
        case (_, "step") where NodePropControls.step.contains(node.kind):
            let step = Double(value)
            guard value.isEmpty || step.map({ $0.isFinite && $0 > 0 }) == true else {
                return bridgeError("Expected an empty slider step or a finite number greater than 0")
            }
            if node.sliderStep != step { node.sliderStep = step }
        case ("progress", "value"):
            // An empty string is the indeterminate form, ProgressView(value: nil, ...).
            let number = Double(value)
            guard value.isEmpty || number.map({ $0.isFinite && $0 >= 0 }) == true else {
                return bridgeError("Expected an empty progress value or a finite number of at least 0")
            }
            if node.progress != number { node.progress = number }
        case ("gauge", "value"):
            guard let number = Double(value), number.isFinite else { return bridgeError("Expected a finite gauge value") }
            if node.gaugeValue != number { node.gaugeValue = number }
        case (_, "bounds") where NodePropControls.bounds.contains(node.kind):
            // Empty is Apple's default 0...1. Checked alone, so value and bounds may arrive in either order.
            struct Bounds: Decodable { let lower: Double; let upper: Double }
            let bounds: ClosedRange<Double>
            if value.isEmpty { bounds = 0...1 }
            else {
                guard let wire = try? JSONDecoder().decode(Bounds.self, from: Data(value.utf8)),
                      wire.lower.isFinite, wire.upper.isFinite, wire.lower < wire.upper,
                      node.kind != "slider" || (wire.upper - wire.lower).isFinite else {
                    return bridgeError("Expected empty \(node.kind) bounds or {lower, upper} finite numbers with lower < upper")
                }
                bounds = wire.lower...wire.upper
            }
            if node.kind == "slider" { node.sliderBounds = bounds } else { node.gaugeBounds = bounds }
        case (_, "currentValueLabel") where NodePropControls.currentValueLabel.contains(node.kind):
            // Empty leaves the slot out; otherwise a JSON string.
            let label: String?
            if value.isEmpty { label = nil }
            else {
                guard let wire = try? JSONDecoder().decode(String.self, from: Data(value.utf8)) else {
                    return bridgeError("Expected an empty currentValueLabel or a JSON string")
                }
                label = wire
            }
            if node.gaugeCurrentValueLabel != label { node.gaugeCurrentValueLabel = label }
        case (_, "boundsLabels") where NodePropControls.boundsLabels.contains(node.kind):
            let labels: GaugeBoundsLabels?
            if value.isEmpty { labels = nil }
            else {
                guard let wire = try? JSONDecoder().decode(GaugeBoundsLabels.self, from: Data(value.utf8)) else {
                    return bridgeError("Expected empty boundsLabels or {minimum, maximum} strings")
                }
                labels = wire
            }
            if node.gaugeBoundsLabels != labels { node.gaugeBoundsLabels = labels }
        case ("progress", "total"):
            guard let number = Double(value), number.isFinite, number > 0 else {
                return bridgeError("Expected a finite progress total greater than 0")
            }
            if node.total != number { node.total = number }
        case ("symbolLabel", "systemImage"), ("symbolImage", "systemName"):
            // Any name, as Image(systemName:) takes; the installed OS decides which symbols exist.
            if node.systemImage != value { node.systemImage = value }
        case ("assetImage", "name"):
            if node.assetName != value { node.assetName = value }
        case ("symbolImage", "variableValue"):
            let number = Double(value)
            guard value.isEmpty || number.map({ (0.0...1.0).contains($0) }) == true else {
                return bridgeError("Expected an empty variable value or a number from 0 to 1")
            }
            if node.variableValue != number { node.variableValue = number }
        case ("rectangle", "fill"), ("roundedRectangle", "fill"), ("capsule", "fill"), ("circle", "fill"), ("ellipse", "fill"):
            // An empty string is the inherited foreground style. This is the shape's own fill, not style.fill.
            do { node.shapeFill = value.isEmpty ? nil : try NativeStyle.color(value, at: "fill") }
            catch { rendererError("Invalid fill on <\(node.kind)>: \(error)") }
        case ("rectangle", "stroke"), ("roundedRectangle", "stroke"), ("capsule", "stroke"), ("circle", "stroke"), ("ellipse", "stroke"):
            do { node.shapeStroke = value.isEmpty ? nil : try NativeStyle.stroke(value) }
            catch { rendererError("Invalid stroke on <\(node.kind)>: \(error)") }
        case ("rectangle", "strokeBorder"), ("roundedRectangle", "strokeBorder"), ("capsule", "strokeBorder"), ("circle", "strokeBorder"), ("ellipse", "strokeBorder"):
            do { node.shapeStrokeBorder = value.isEmpty ? nil : try NativeStyle.stroke(value) }
            catch { rendererError("Invalid strokeBorder on <\(node.kind)>: \(error)") }
        case ("roundedRectangle", "cornerStyle"), ("capsule", "cornerStyle"):
            let style: RoundedCornerStyle?
            switch value {
            case "": style = nil
            case "circular": style = .circular
            case "continuous": style = .continuous
            default: return bridgeError("Expected an empty cornerStyle, circular or continuous")
            }
            if node.cornerStyle != style { node.cornerStyle = style }
        case ("roundedRectangle", "cornerSize"):
            // Independent of cornerRadius, so either write order of the two props is valid.
            do {
                let size = value.isEmpty ? nil : try NativeStyle.cornerSize(value)
                if node.cornerSize != size { node.cornerSize = size }
            } catch { rendererError("Invalid cornerSize on <\(node.kind)>: \(error)") }
        case ("roundedRectangle", "cornerRadius"):
            // The same generated bound as style.cornerRadius.
            guard let number = Double(value), number.isFinite, StyleBounds.cornerRadius.contains(number) else {
                return bridgeError("Expected a finite corner radius in \(StyleBounds.cornerRadius)")
            }
            if node.cornerRadius != number { node.cornerRadius = number }
        case ("symbolImage", "foregroundStyles"):
            do {
                let styles = value.isEmpty ? [] : try NativeStyle.colors(value, at: "foregroundStyles")
                if node.foregroundStyles != styles { node.foregroundStyles = styles }
            } catch { rendererError("Invalid foregroundStyles on <\(node.kind)>: \(error)") }
        case (_, "symbolRenderingMode") where NodePropControls.symbolRenderingMode.contains(node.kind):
            // The schema's x-node-props lists the kinds and modes; the surface maps each mode to SwiftUI.
            let mode = SymbolRenderingModeNodeValue(rawValue: value)
            guard mode != nil || value.isEmpty else {
                let names = SymbolRenderingModeNodeValue.allCases.map(\.rawValue)
                return bridgeError("Expected an empty symbol rendering mode, \(names.dropLast().joined(separator: ", ")) or \(names.last!)")
            }
            if node.symbolRenderingMode != mode { node.symbolRenderingMode = mode }
        case ("symbolImage", "resizable"), ("assetImage", "resizable"):
            do {
                let resizing = value.isEmpty ? nil : try NativeStyle.resizing(value)
                if node.resizing != resizing { node.resizing = resizing }
            } catch { rendererError("Invalid resizable on <\(node.kind)>: \(error)") }
        case (_, "accessibilityAction") where NodePropControls.accessibilityAction.contains(node.kind):
            if node.actionName != value { node.actionName = value }
        case (_, "accessibilityLabel") where NodePropControls.accessibilityLabel.contains(node.kind):
            if node.controlLabel != value { node.controlLabel = value }
        case ("button", "accessibilityHint"), ("checkbox", "accessibilityHint"), ("slider", "accessibilityHint"), ("stepper", "accessibilityHint"), ("label", "accessibilityHint"),
             ("progress", "accessibilityHint"), ("gauge", "accessibilityHint"), ("symbolLabel", "accessibilityHint"), ("symbolImage", "accessibilityHint"):
            if node.hintText != value { node.hintText = value }
        default: bridgeError("Unsupported SwiftUI property: \(key)")
        }
    }

    private static func shortcut(_ json: String) throws -> KeyboardShortcut? {
        if json.isEmpty { return nil }
        struct Shortcut: Decodable { let key: String; let modifiers: [String]? }
        guard let shortcut = try? JSONDecoder().decode(Shortcut.self, from: Data(json.utf8)) else {
            throw ScriptFailure(message: "Expected a SwiftUI keyboard shortcut")
        }
        let key: KeyEquivalent
        switch shortcut.key {
        case "return": key = .return
        case "escape": key = .escape
        case "space": key = .space
        default:
            guard shortcut.key.utf8.count == 1, let byte = shortcut.key.utf8.first,
                  (97...122).contains(byte) || (48...57).contains(byte) else {
                throw ScriptFailure(message: "Invalid SwiftUI keyboard shortcut key: \(shortcut.key)")
            }
            key = KeyEquivalent(Character(shortcut.key))
        }
        var modifiers: EventModifiers = []
        for modifier in shortcut.modifiers ?? [] {
            switch modifier {
            case "command": modifiers.insert(.command)
            case "option": modifiers.insert(.option)
            case "control": modifiers.insert(.control)
            case "shift": modifiers.insert(.shift)
            default: throw ScriptFailure(message: "Invalid SwiftUI keyboard shortcut modifier: \(modifier)")
            }
        }
        return KeyboardShortcut(key, modifiers: modifiers)
    }

    private func installBridge(in context: JSContext, registrations: [String: NativeViewRegistration]) {
        func bind(_ key: String, _ value: Any) { context.setObject(value, forKeyedSubscript: key as NSString) }
        http?.install(bind)
        #if DEBUG
        if let devTools {
            devTools.install(bind)
            if devTools.dispatch {
                let inspector = NativeInspector(root: root)
                self.inspector = inspector
                inspector.install(bind)
            }
        }
        #endif
        bind("__suRoot", root)
        bind("__suCopyText", { [weak self] (text: String) -> Bool in
            guard self?.acceptsInput == true else { return false }
            #if os(macOS)
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString(text, forType: .string)
            #else
            UIPasteboard.general.string = text
            return true
            #endif
        } as @convention(block) (String) -> Bool)
        bind("__suCreate", { [weak self] (kind: String, value: String) -> NSObject? in
            guard let self else { return nil }
            let node: NativeNode
            switch kind {
            case _ where SingleLineFields.kinds.contains(kind) || NativeContainers.kinds.contains(kind):
                node = NativeNode(kind, text: value)
            case "spacer", "divider", "textEditor", "checkbox", "slider", "stepper", "label", "progress", "gauge", "labeledContent", "symbolLabel", "symbolImage", "text",
                 "assetImage", "rectangle", "roundedRectangle", "capsule", "circle", "ellipse", "table", "markdown", "fileImporter":
                node = NativeNode(kind, text: value)
            case _ where kind.hasPrefix("custom:"):
                guard let registration = registrations[String(kind.dropFirst("custom:".count))] else {
                    self.rendererError("Unregistered custom SwiftUI node: \(kind)")
                    return nil
                }
                node = NativeNode(kind, registration: registration)
                self.customNodes.insert(node)
            default: bridgeError("Unknown SwiftUI node: \(kind)"); return nil
            }
            node.runtime = self
            return node
        } as @convention(block) (String, String) -> NSObject?)
        bind("__suInsert", { [weak self] (parent: NativeNode, node: NativeNode, anchor: JSValue) in
            self?.insert(node, into: parent, anchor: anchor)
        } as @convention(block) (NativeNode, NativeNode, JSValue) -> Void)
        bind("__suRemove", { [weak self] (node: NativeNode) in self?.remove(node) } as @convention(block) (NativeNode) -> Void)
        bind("__suSet", { [weak self] (node: NativeNode, key: String, value: String) in
            self?.set(node, key: key, value: value)
        } as @convention(block) (NativeNode, String, String) -> Void)
        bind("__suListen", { [weak self] (node: NativeNode, callback: JSValue) in
            guard let self else { return }
            guard node.registration != nil || SingleLineFields.kinds.contains(node.kind) || node.isPresentation ||
                  ["button", "checkbox", "disclosureGroup", "navigationStack", "tabView", "table", "list", "slider", "stepper", "textEditor", "fileImporter", "row"].contains(node.kind) else {
                return bridgeError("Unsupported events on \(node.kind)")
            }
            if callback.isNull || callback.isUndefined { self.listeners.removeValue(forKey: node) }
            else if node.registration == nil || self.customNodes.contains(node) { self.listeners[node] = callback }
            else { bridgeError("Cannot listen on a removed custom SwiftUI node") }
        } as @convention(block) (NativeNode, JSValue) -> Void)
        bind("__suSchedule", { [weak self] (callback: JSValue, delay: Int, repeats: Bool) -> Int in
            self?.schedule(callback, delay: delay, repeats: repeats) ?? 0
        } as @convention(block) (JSValue, Int, Bool) -> Int)
        bind("__suCancel", { [weak self] (id: Int) in
            self?.timers.removeValue(forKey: id)?.source.cancel()
        } as @convention(block) (Int) -> Void)
        let origin = DispatchTime.now().uptimeNanoseconds
        bind("__suNow", { Double(DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000 } as @convention(block) () -> Double)
        bind("__suLog", { (text: String) in NSLog("EffectSwiftUI: %@", text) } as @convention(block) (String) -> Void)
    }

    private func schedule(_ callback: JSValue, delay: Int, repeats: Bool) -> Int {
        nextTimer += 1
        let id = nextTimer
        let source = DispatchSource.makeTimerSource(queue: .main)
        let interval = DispatchTimeInterval.milliseconds(max(repeats ? 1 : 0, delay))
        source.schedule(deadline: .now() + interval, repeating: repeats ? interval : .never)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let timer = self.timers[id] else { return }
                if !repeats { self.timers.removeValue(forKey: id)?.source.cancel() }
                timer.callback.call(withArguments: [])
            }
        }
        timers[id] = (source, callback)
        source.resume()
        return id
    }

    private static let bootstrap = """
        (() => {
          const g = globalThis;
          function schedule(repeats, callback, delay, args) {
            if (typeof callback !== 'function') throw new TypeError('Expected timer callback');
            return __suSchedule(args.length ? () => callback(...args) : callback, Math.max(0, delay | 0), repeats);
          }
          g.setTimeout = (fn, ms = 0, ...args) => schedule(false, fn, ms, args);
          g.setInterval = (fn, ms = 0, ...args) => schedule(true, fn, ms, args);
          g.clearTimeout = g.clearInterval = id => __suCancel(id | 0);
          g.performance = { timeOrigin: Date.now() - __suNow(), now: __suNow };
          g.queueMicrotask ??= fn => { Promise.resolve().then(fn).catch(error => __suLog(String(error))); };
          if (!g.console) {
            const log = (...args) => __suLog(args.map(String).join(' '));
            g.console = { log, debug: log, info: log, warn: log, error: log };
          }
          const stops = new Set();
          g.__suOnClose = stop => {
            stops.add(stop);
            return () => stops.delete(stop);
          };
          return g.__suCloseSurface = () => {
            const pending = [];
            const close = stop => {
              try {
                const result = stop();
                if (typeof result?.then === 'function') pending.push(result);
              } catch (error) { __suLog(String(error)); }
            };
            close(() => g.__suUnmount?.());
            for (const stop of stops) close(stop);
            if (pending.length) return Promise.allSettled(pending).then(results => {
              for (const result of results) if (result.status === 'rejected') __suLog(String(result.reason));
            });
          };
        })();
        """
}
