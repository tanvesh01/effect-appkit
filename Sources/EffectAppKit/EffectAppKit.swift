import AppKit
import JavaScriptCore

// The empty export is deliberate: JS can hold a node but cannot call AppKit APIs on it.
@objc private protocol EffectAppKitNodeExport: JSExport {}

// Respect the user's normal key-view loop; only an explicit request bypasses
// the system preference that otherwise keeps some controls out of keyboard focus.
@MainActor
private protocol FocusControl: NSControl {
    var focusSurface: EffectAppKitView? { get set }
}

private final class FocusButton: NSButton, FocusControl {
    weak var focusSurface: EffectAppKitView?
    override var acceptsFirstResponder: Bool { focusSurface?.requestingResponder === self || super.acceptsFirstResponder }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusSurface?.applyPendingFocus(to: self)
    }
}

private final class FocusSlider: NSSlider, FocusControl {
    weak var focusSurface: EffectAppKitView?
    override var acceptsFirstResponder: Bool { focusSurface?.requestingResponder === self || super.acceptsFirstResponder }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusSurface?.applyPendingFocus(to: self)
    }
}

private final class ChoicePicker: NSPopUpButton, FocusControl {
    private struct Option: Decodable { let value: String; let title: String }
    weak var focusSurface: EffectAppKitView?
    override var acceptsFirstResponder: Bool { focusSurface?.requestingResponder === self || super.acceptsFirstResponder }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusSurface?.applyPendingFocus(to: self)
    }

    func setOptions(_ json: String) {
        do {
            let options = try JSONDecoder().decode([Option].self, from: Data(json.utf8))
            var values = Set<String>()
            guard options.allSatisfy({ values.insert($0.value).inserted }) else { return bridgeError("Picker option values must be unique") }
            let previous = selectedItem?.representedObject as? String
            removeAllItems()
            for option in options {
                let item = NSMenuItem(title: option.title, action: nil, keyEquivalent: "")
                item.representedObject = option.value
                menu?.addItem(item)
            }
            if !options.isEmpty {
                let index = previous.map { indexOfItem(withRepresentedObject: $0) } ?? -1
                selectItem(at: max(0, index))
            }
        } catch { bridgeError("Expected picker options with string value and title: \(error)") }
    }

    func selectValue(_ value: String) {
        let index = indexOfItem(withRepresentedObject: value)
        if index != indexOfSelectedItem { selectItem(at: index) }
    }
}

private struct KeyboardShortcut: Decodable {
    let key: String
    let modifiers: [String]?

    @MainActor
    static func set(_ json: String, on button: NSButton) {
        var equivalent = ""
        var mask: NSEvent.ModifierFlags = []
        if !json.isEmpty {
            guard let shortcut = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else {
                return bridgeError("Expected an AppKit keyboard shortcut")
            }
            switch shortcut.key {
            case "return": equivalent = "\r"
            case "escape": equivalent = "\u{1b}"
            case "space": equivalent = " "
            default:
                guard shortcut.key.utf8.count == 1, let byte = shortcut.key.utf8.first,
                      (97...122).contains(byte) || (48...57).contains(byte) else {
                    return bridgeError("Invalid AppKit keyboard shortcut key: \(shortcut.key)")
                }
                equivalent = shortcut.key
            }
            for modifier in shortcut.modifiers ?? [] {
                switch modifier {
                case "command": mask.insert(.command)
                case "option": mask.insert(.option)
                case "control": mask.insert(.control)
                case "shift": mask.insert(.shift)
                default: return bridgeError("Invalid AppKit keyboard shortcut modifier: \(modifier)")
                }
            }
        }
        if button.keyEquivalent != equivalent { button.keyEquivalent = equivalent }
        if button.keyEquivalentModifierMask != mask { button.keyEquivalentModifierMask = mask }
    }
}

@MainActor
private final class NativeNode: NSObject, EffectAppKitNodeExport {
    private let builtin: NSView?
    let registration: NativeViewRegistration?
    let slot: NSStackView?
    // Core applies attributes before props, which create the app-owned view.
    private var initialAttributes: [String: String] = [:]
    var mounted: MountedNativeView?
    var isMounting = false
    // AppKit may temporarily detach arranged subviews. Keep the bridge's logical ancestry.
    var parent: NativeNode?
    // Callback-based slots need logical order even before their shell receives its first props.
    var arrangedChildren: [NSView] = []
    var laidOutChildren = 0
    var view: NSView? { builtin ?? mounted?.view }
    let isCheckbox: Bool
    var input: FormInput?
    var focusView: NSView? { input?.responder ?? view }
    var wantsFocus = false
    var fillsSurface = false
    var sizeConstraints: [NSLayoutConstraint] = []

    func detachFromContainer() {
        guard let parent else { return }
        self.parent = nil
        guard let view else { return }
        if parent.registration?.children == .callbacks {
            if let i = parent.arrangedChildren.firstIndex(of: view) {
                parent.arrangedChildren.remove(at: i)
                if i < parent.laidOutChildren {
                    parent.laidOutChildren -= 1
                    parent.mounted?.layout?.remove(view)
                }
            }
        } else if parent.registration == nil {
            (parent.view as? WorkspaceContainer)?.removeWorkspaceChild(view)
        }
    }

    init(_ view: NSView, isCheckbox: Bool = false) {
        self.builtin = view
        self.registration = nil
        self.slot = nil
        self.isCheckbox = isCheckbox
        super.init()
        view.translatesAutoresizingMaskIntoConstraints = false
    }

    init(_ registration: NativeViewRegistration) {
        self.registration = registration
        self.slot = registration.children == .stack ? Self.stack() : nil
        self.builtin = nil
        self.isCheckbox = false
        super.init()
    }

    func attribute(_ key: String, _ value: String?) {
        guard let view else { initialAttributes[key] = value; return }
        switch key {
        case "data-testid": view.identifier = value.map { NSUserInterfaceItemIdentifier($0) }
        case "accessibilityIdentifier": view.setAccessibilityIdentifier(value)
        case "toolTip": view.toolTip = value
        default: bridgeError("Unsupported native attribute: \(key)")
        }
    }

    func applyInitialAttributes() {
        for (key, value) in initialAttributes { attribute(key, value) }
        initialAttributes.removeAll()
    }

    func descends(from ancestor: NativeNode) -> Bool {
        var cursor = parent
        while let node = cursor {
            if node === ancestor { return true }
            cursor = node.parent
        }
        return false
    }

    static func stack(_ orientation: NSUserInterfaceLayoutOrientation = .vertical) -> NSStackView {
        let stack = WorkspaceStack()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = orientation
        stack.alignment = orientation == .horizontal ? .centerY : .leading
        stack.spacing = 8
        return stack
    }
}

private struct ScriptFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func bridgeError(_ message: String) {
    guard let context = JSContext.current() else { return }
    context.exception = JSValue(newErrorFromMessage: message, in: context)
}

/// An AppKit surface for one trusted, self-mounting JavaScriptCore bundle.
@MainActor
public final class EffectAppKitView: NSView {
    private let root = NativeNode.stack()
    private var context: JSContext?
    private let serviceBridge = NativeServiceBridge()
    private var lastException: String?
    // Keep callbacks on the surface, never on an object exported into their JSContext.
    private var listeners: [NSObject: JSValue] = [:]
    private var customNodes: Set<NativeNode> = []
    private let navigation = FormNavigation()
    private var pendingFocus: NativeNode?
    fileprivate var requestingResponder: NSView?
    private var headTitle: String?
    private weak var titleWindow: NSWindow?
    private var previousTitle: String?
    private var appliedTitle: String?
    private var nextTimer = 0
    private var timers: [Int: (source: DispatchSourceTimer, callback: JSValue)] = [:]
#if DEBUG
    private var devTools = AppKitDevTools()
    private var inspector: NativeInspector?
    private var inspectedNodes: NSMapTable<NSView, NativeNode>?
#endif

    public init(script: String, registrations: [NativeViewRegistration] = [], services: [NativeAppService] = []) throws {
        var byName: [String: NativeViewRegistration] = [:]
        for registration in registrations {
            guard !registration.name.isEmpty else { throw ScriptFailure(message: "Empty AppKit registration name") }
            guard byName.updateValue(registration, forKey: registration.name) == nil else {
                throw ScriptFailure(message: "Duplicate AppKit registration: \(registration.name)")
            }
        }
        guard let context = JSContext() else { throw ScriptFailure(message: "Cannot create JavaScriptCore context") }
        self.context = context
        super.init(frame: .zero)
        addSubview(root)
        NSLayoutConstraint.activate([
            root.centerXAnchor.constraint(equalTo: centerXAnchor),
            root.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        context.exceptionHandler = { [weak self] _, error in
            let message = error?.toString() ?? "Unknown JavaScript exception"
            self?.lastException = message
            NSLog("EffectAppKit: %@", message)
        }
        installBridge(in: context, registrations: byName)
        do { try serviceBridge.install(services, in: context) }
        catch { close(); throw error }
        context.evaluateScript(Self.bootstrap)
        if lastException == nil { context.evaluateScript(script) }
        if let lastException {
            close()
            throw ScriptFailure(message: lastException)
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("Use init(script:)") }

    /// Replaces the live `start` root's complete props after decoding with its Effect schema.
    public func updateProps<Props: Encodable>(_ props: Props) throws {
        try updateProps(json: JSONEncoder().encode(props))
    }

    public func updateProps(json: Data) throws {
        guard let context, let update = context.objectForKeyedSubscript("__akSetRootProps"), !update.isUndefined else {
            throw ScriptFailure(message: "No running Effect AppKit root accepts props")
        }
        guard let text = String(data: json, encoding: .utf8) else { throw ScriptFailure(message: "Expected UTF-8 JSON props") }
        lastException = nil
        update.call(withArguments: [text])
        if let lastException { throw ScriptFailure(message: lastException) }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyWindowTitle()
        navigation.attach(context == nil ? nil : self)
        if let pendingFocus { DispatchQueue.main.async { [weak self, weak pendingFocus] in
            if let control = pendingFocus?.focusView { self?.applyPendingFocus(to: control) }
        } }
    }

    private func applyWindowTitle() {
        if titleWindow !== window || headTitle == nil {
            if let titleWindow, titleWindow.title == appliedTitle, let previousTitle { titleWindow.title = previousTitle }
            titleWindow = nil
            previousTitle = nil
            appliedTitle = nil
        }
        guard let window, let headTitle else { return }
        if titleWindow == nil { previousTitle = window.title; titleWindow = window }
        if headTitle != appliedTitle { window.title = headTitle; appliedTitle = headTitle }
    }

    /// Unmounts the component while its bridge still exists, then releases the runtime.
    public func close() {
        guard let context else { return }
        self.context = nil // Consume ownership before calling back into JavaScript.
        headTitle = nil
        applyWindowTitle()
        pendingFocus = nil
        navigation.attach(nil)
        resignFocus(in: root)
        if let unmount = context.objectForKeyedSubscript("__akUnmount"), !unmount.isUndefined, !unmount.isNull {
            unmount.call(withArguments: [])
        }
        serviceBridge.close()
#if DEBUG
        inspector?.close()
        inspector = nil
        inspectedNodes = nil
        devTools?.tearDown()
        devTools = nil
#endif
        for timer in timers.values { timer.source.cancel() }
        timers.removeAll()
        for case let control as NSControl in listeners.keys {
            control.action = nil
            control.target = nil
        }
        for case let node as NativeNode in listeners.keys {
            (node.view as? WorkspaceEventSource)?.emit = nil
            (node.view as? WorkspaceInputArea)?.events = []
        }
        listeners.removeAll()
        // Also clean up detached nodes (e.g. a script that threw before inserting them).
        let remaining = customNodes
        customNodes.removeAll()
        for node in remaining { dismantle(node) }
        for view in root.subviews { view.removeFromSuperview() }
        root.removeFromSuperview()
        context.exceptionHandler = nil
    }

    @objc private func pressed(_ sender: NSButton) {
        listeners[sender]?.call(withArguments: [])
    }

    @objc private func changed(_ sender: NSControl) {
        if let picker = sender as? ChoicePicker {
            if let value = picker.selectedItem?.representedObject as? String { listeners[sender]?.call(withArguments: [value]) }
        } else if let checkbox = sender as? NSButton {
            listeners[sender]?.call(withArguments: [checkbox.state == .on])
        } else if let slider = sender as? NSSlider {
            listeners[sender]?.call(withArguments: [slider.doubleValue])
        }
    }

    private func dismantle(_ node: NativeNode) {
        listeners.removeValue(forKey: node)
        node.detachFromContainer()
        let mounted = node.mounted
        node.mounted = nil
        let children = node.arrangedChildren.prefix(node.laidOutChildren)
        node.laidOutChildren = 0
        node.arrangedChildren.removeAll()
        if let layout = mounted?.layout { for child in children { layout.remove(child) } }
        mounted?.dismantle()
        mounted?.view.removeFromSuperview()
    }

    private func setFocus(_ focused: Bool, on node: NativeNode, control: NSView) {
        guard context != nil else { return }
        if focused {
            guard !node.wantsFocus else { return }
            node.wantsFocus = true
            pendingFocus = node // The latest request supersedes any still waiting for attachment.
            (control as? FocusControl)?.focusSurface = self
            applyPendingFocus(to: control)
        } else {
            node.wantsFocus = false
            if pendingFocus === node { pendingFocus = nil }
            if let window = control.window, control.isDescendant(of: self),
               window.firstResponder != nil,
               window.firstResponder === control || (control as? NSControl)?.currentEditor() === window.firstResponder {
                window.makeFirstResponder(nil)
            }
        }
    }

    fileprivate func applyPendingFocus(to control: NSView) {
        guard pendingFocus?.focusView === control, let window = control.window, control.isDescendant(of: self) else { return }
        pendingFocus = nil // Consume before calling AppKit, which can reenter the bridge.
        requestingResponder = control
        defer { requestingResponder = nil }
        window.makeFirstResponder(control)
    }

    private func resignFocus(in subtree: NSView) {
        guard let window = subtree.window, subtree.isDescendant(of: self),
              var responder = window.firstResponder as? NSView else { return }
        if let text = responder as? NSTextView, text.isFieldEditor, let owner = text.delegate as? NSView { responder = owner }
        guard responder === subtree || responder.isDescendant(of: subtree) else { return }
        window.makeFirstResponder(nil)
    }

    private func remove(_ node: NativeNode) {
        if let pendingFocus, pendingFocus === node || pendingFocus.descends(from: node) {
            self.pendingFocus = nil
        }
        if let view = node.view { resignFocus(in: view) }
        navigation.invalidateOrder()
        // Include nested registrations even when the shell isn't an NSStackView.
        let removed = customNodes.filter { $0 === node || $0.descends(from: node) }
        customNodes.subtract(removed)
        let view = node.view
        node.detachFromContainer()
        for child in removed { dismantle(child) }
        view?.removeFromSuperview()
    }

    // Effect UI may catch a renderer exception before it reaches JSContext.exceptionHandler.
    // Preserve native registration failures for the throwing initializer and runtime diagnostics.
    private func registrationError(_ message: String) {
        lastException = message
        NSLog("EffectAppKit: %@", message)
        bridgeError(message)
    }

    private func setCustomProps(_ json: String, node: NativeNode, registration: NativeViewRegistration) {
        guard customNodes.contains(node) else { return bridgeError("Removed custom AppKit node: \(registration.name)") }
        do {
            let data = Data(json.utf8)
            if let mounted = node.mounted {
                try mounted.update(data)
            } else {
                guard !node.isMounting else { return bridgeError("Reentrant mount of custom:\(registration.name)") }
                node.isMounting = true
                defer { node.isMounting = false }
                let mounted = try registration.mount(data, node.slot) { [weak self, weak node] payload in
                    guard let self, self.context != nil, let node, self.customNodes.contains(node) else { return }
                    self.listeners[node]?.call(withArguments: [payload])
                }
                // App code can close the surface while constructing its view.
                guard customNodes.contains(node) else { mounted.dismantle(); return }
                if let slot = node.slot, slot !== mounted.view && !slot.isDescendant(of: mounted.view) {
                    mounted.dismantle()
                    return registrationError("Container \(registration.name) must contain its renderer-managed stack")
                }
                mounted.view.translatesAutoresizingMaskIntoConstraints = false
                node.mounted = mounted
                node.applyInitialAttributes()
                if let layout = mounted.layout {
                    while node.laidOutChildren < node.arrangedChildren.count {
                        // The callback may remove a child or close the surface before the next insertion.
                        let index = node.laidOutChildren
                        node.laidOutChildren += 1
                        layout.insert(node.arrangedChildren[index], index)
                    }
                }
            }
        } catch {
            registrationError("Invalid props for custom:\(registration.name): \(error)")
        }
    }

    private func installBridge(in context: JSContext, registrations: [String: NativeViewRegistration]) {
        func bind(_ key: String, _ value: Any) {
            context.setObject(value, forKeyedSubscript: key as NSString)
        }
#if DEBUG
        if let devTools {
            devTools.install(bind)
            inspectedNodes = .weakToWeakObjects()
            devTools.picker = AppKitPicker(surface: self, root: root, owner: { [weak self, weak devTools] view in
                guard let devTools, let session = devTools.inspectedSession,
                      let node = self?.inspectedNodes?.object(forKey: view),
                      let result = devTools.inspectLookup?.call(withArguments: [node]), !result.isNull, !result.isUndefined,
                      let owner = result.toDictionary(),
                      let instance = owner["instance"] as? Int, let path = owner["path"] as? String,
                      let component = owner["component"] as? String else { return nil }
                return AppKitPick(session: session, instance: instance, path: path, component: component,
                                  tag: node.registration?.name ?? String(describing: type(of: view)))
            }, views: { [weak self, weak devTools] session, instance in
                guard let self, let devTools, session == devTools.inspectedSession,
                      let nodes = devTools.inspectViews?.call(withArguments: [instance])?.toArray() as? [NativeNode]
                else { return [] }
                return nodes.compactMap(\.view).filter { $0.isDescendant(of: self.root) }
            }, finish: { [weak devTools] in devTools?.finishPick($0) })
            devTools.addLauncher(to: self)
        }
        if devTools?.dispatch == true {
            let inspector = NativeInspector(live: root)
            inspector.install(bind) { value in
                guard let node = value.toObject() as? NativeNode, let view = node.view else { return nil }
                return (view, node.focusView ?? view)
            }
            self.inspector = inspector
        }
#endif
        bind("__akRoot", NativeNode(root))
        navigation.focusChange = { [weak self] view, focused in
            guard let self, self.context != nil else { return }
            self.listeners[view]?.call(withArguments: [focused, "focusChange"])
        }
        bind("__akObserveFocus", { [weak self] (node: NativeNode, enabled: Bool) in
            if let view = node.focusView { self?.navigation.watch(view, enabled) }
        } as @convention(block) (NativeNode, Bool) -> Void)
        bind("__akCreate", { [weak self] (kind: String, value: String) -> NSObject? in
            let container = kind.hasPrefix("container:")
            if container || kind.hasPrefix("custom:") {
                guard let registration = registrations[String(kind.dropFirst(container ? "container:".count : "custom:".count))] else {
                    self?.registrationError("Unregistered custom AppKit node: \(kind)")
                    return nil
                }
                guard (registration.children != .none) == container else {
                    self?.registrationError("Leaf/container registration mismatch: \(kind)")
                    return nil
                }
                guard let self else { return nil }
                let node = NativeNode(registration)
                self.customNodes.insert(node)
                return node
            }
            if let view = WorkspaceLayout.make(kind) {
                let node = NativeNode(view)
                node.fillsSurface = kind == "desktop"
                return node
            }
            switch kind {
            case "root", "stack": return NativeNode(NativeNode.stack())
            case "row": return NativeNode(NativeNode.stack(.horizontal))
            case "textField", "searchField", "secureField", "textArea":
                let input = FormInput(kind)
                let node = NativeNode(input.view)
                node.input = input
                return node
            case "button", "checkbox":
                let button = FocusButton(frame: .zero)
                let checkbox = kind == "checkbox"
                button.setButtonType(checkbox ? .switch : .momentaryPushIn)
                if !checkbox { button.bezelStyle = .push }
                button.title = value
                return NativeNode(button, isCheckbox: checkbox)
            case "picker": return NativeNode(ChoicePicker(frame: .zero, pullsDown: false))
            case "slider":
                let slider = FocusSlider(frame: .zero)
                slider.minValue = 0
                slider.maxValue = 1
                slider.doubleValue = 0
                slider.isContinuous = true
                slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
                return NativeNode(slider)
            case "label", "text": return NativeNode(NSTextField(labelWithString: value))
            default: bridgeError("Unknown AppKit node: \(kind)"); return nil
            }
        } as @convention(block) (String, String) -> NSObject?)
        bind("__akInsert", { [weak self] (parent: NativeNode, node: NativeNode, anchor: JSValue) in
            guard let view = node.view else { return bridgeError("Custom AppKit node requires props before insertion") }
            guard node !== parent, !parent.descends(from: node) else { return bridgeError("Cannot insert an ancestor") }
            let before = anchor.toObject() as? NativeNode
            if !anchor.isNull && !anchor.isUndefined {
                guard let before, before.parent === parent, before.view != nil else { return bridgeError("Invalid insertion reference") }
                if before === node { return }
            }
            let container = parent.slot ?? (parent.registration == nil ? parent.view : nil)
            let callbacks = parent.registration?.children == .callbacks
            guard container != nil || callbacks else { return bridgeError("Node has no child slot") }
            let sameStack = node.parent === parent && container is NSStackView
            if sameStack, let stack = container as? NSStackView {
                // Change the arrangement without removing the view from its window's responder chain.
                stack.removeArrangedSubview(view)
            } else {
                node.detachFromContainer()
                view.removeFromSuperview()
            }
            if callbacks {
                guard self?.customNodes.contains(parent) == true else { return bridgeError("Removed custom container") }
                let index: Int
                if let before {
                    guard let sibling = before.view, let i = parent.arrangedChildren.firstIndex(of: sibling)
                    else { return bridgeError("Invalid custom container anchor") }
                    index = i
                } else { index = parent.arrangedChildren.count }
                parent.arrangedChildren.insert(view, at: index)
                node.parent = parent
                if let layout = parent.mounted?.layout, index <= parent.laidOutChildren {
                    parent.laidOutChildren += 1
                    layout.insert(view, index)
                }
            } else if let container {
                do { try WorkspaceLayout.insert(view, into: container, before: before?.view) }
                catch { return bridgeError(error.localizedDescription) }
                node.parent = parent
            }
            if !sameStack, node.fillsSurface, let self, container === self.root {
                NSLayoutConstraint.activate([view.widthAnchor.constraint(equalTo: self.widthAnchor),
                                             view.heightAnchor.constraint(equalTo: self.heightAnchor)])
            }
#if DEBUG
            self?.inspectedNodes?.setObject(node, forKey: view)
#endif
            self?.navigation.invalidateOrder()
            if let pending = self?.pendingFocus?.focusView { self?.applyPendingFocus(to: pending) }
        } as @convention(block) (NativeNode, NativeNode, JSValue) -> Void)
        bind("__akDetach", { [weak self] (node: NativeNode) in
            if let view = node.view {
                self?.resignFocus(in: view)
                node.detachFromContainer()
                view.removeFromSuperview()
            }
            self?.navigation.invalidateOrder()
        } as @convention(block) (NativeNode) -> Void)
        bind("__akAttribute", { (node: NativeNode, key: String, value: JSValue) in
            node.attribute(key, value.isNull ? nil : value.toString())
        } as @convention(block) (NativeNode, String, JSValue) -> Void)
        bind("__akWindowTitle", { [weak self] (title: JSValue) in
            self?.headTitle = title.isNull ? nil : title.toString()
            self?.applyWindowTitle()
        } as @convention(block) (JSValue) -> Void)
        bind("__akTransition", { [weak self] (update: JSValue) in
            if let self, self.window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.root.wantsLayer = true
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.18
                self.root.layer?.add(fade, forKey: kCATransition)
            }
            update.call(withArguments: [])
        } as @convention(block) (JSValue) -> Void)
        bind("__akMeasure", { [weak self] (node: NativeNode) -> NSDictionary? in
            guard let self, let view = node.view, self.window != nil, view.isDescendant(of: self) else { return nil }
            self.window?.contentView?.layoutSubtreeIfNeeded()
            let rect = self.convert(view.bounds, from: view)
            return ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
        } as @convention(block) (NativeNode) -> NSDictionary?)
        bind("__akAction", { [weak self] (node: NativeNode, action: String) -> Bool in
            guard let self, let view = node.view, let window = view.window, view.isDescendant(of: self) else { return false }
            let target = node.focusView ?? view
            @MainActor func focused() -> Bool {
                if window.firstResponder === target { return true }
                if let control = target as? NSControl, let editor = control.currentEditor() { return window.firstResponder === editor }
                return false
            }
            switch action {
            case "focus":
                self.requestingResponder = target
                defer { self.requestingResponder = nil }
                return target.acceptsFirstResponder && window.makeFirstResponder(target) && focused()
            case "blur": return focused() && window.makeFirstResponder(nil)
            case "scrollIntoView":
                guard view.enclosingScrollView != nil else { return false }
                window.contentView?.layoutSubtreeIfNeeded()
                view.scrollToVisible(view.bounds)
                return true
            default: return false
            }
        } as @convention(block) (NativeNode, String) -> Bool)
        bind("__akRemove", { [weak self] (node: NativeNode) in
            self?.remove(node)
        } as @convention(block) (NativeNode) -> Void)
        bind("__akSet", { [weak self] (node: NativeNode, key: String, value: String) in
            if let registration = node.registration {
                guard key == "props" else { return bridgeError("Unsupported custom AppKit property: \(key)") }
                self?.setCustomProps(value, node: node, registration: registration)
                return
            }
            if let view = node.view {
                do {
                    if key == "size" { try WorkspaceLayout.size(value, view: view, replacing: &node.sizeConstraints); return }
                    if try WorkspaceLayout.set(key, json: value, view: view) { return }
                } catch {
                    self?.registrationError("AppKit property '\(key)': \(error.localizedDescription)")
                    return
                }
            }
            if node.input?.set(key, value) == true { return }
            guard let control = node.focusView else { return bridgeError("Missing native control") }
            if key == "focused" {
                guard let focused = Bool(value) else { return bridgeError("Expected a boolean focus request") }
                self?.setFocus(focused, on: node, control: control)
            } else if key == "tabOrder" {
                self?.navigation.rank(control, Int(value))
            } else if key == "disabled", let control = control as? NSControl {
                control.isEnabled = value != "true"
            } else if key == "accessibilityLabel" {
                control.setAccessibilityLabel(value.isEmpty ? nil : value)
            } else if key == "accessibilityHelp" {
                control.setAccessibilityHelp(value.isEmpty ? nil : value)
            } else if key == "accessibilityIdentifier" {
                control.setAccessibilityIdentifier(value)
            } else if key == "accessibilityGroup", control is NSStackView {
                let group = value == "true"
                control.setAccessibilityElement(group)
                control.setAccessibilityRole(group ? .group : nil)
            } else if key == "keyboardShortcut", let button = node.view as? NSButton {
                KeyboardShortcut.set(value, on: button)
            } else if let button = node.view as? NSButton, key == "title" {
                if button.title != value { button.title = value }
            } else if node.isCheckbox, let button = node.view as? NSButton, key == "checked" {
                guard let checked = Bool(value) else { return bridgeError("Expected a boolean checkbox state") }
                let state: NSControl.StateValue = checked ? .on : .off
                if button.state != state { button.state = state }
            } else if let picker = node.view as? ChoicePicker, key == "options" {
                picker.setOptions(value)
            } else if let picker = node.view as? ChoicePicker, key == "value" {
                picker.selectValue(value)
            } else if let slider = node.view as? NSSlider, key == "value" {
                guard let number = Double(value), (0.0...1.0).contains(number) else {
                    return bridgeError("Expected a slider value from 0 to 1")
                }
                if slider.doubleValue != number { slider.doubleValue = number }
            } else if let label = node.view as? NSTextField, key == "value" {
                if label.stringValue != value { label.stringValue = value }
            } else {
                bridgeError("Unsupported AppKit property: \(key)")
            }
        } as @convention(block) (NativeNode, String, String) -> Void)
        bind("__akListen", { [weak self] (node: NativeNode, callback: JSValue) in
            guard let self else { return }
            if node.registration != nil {
                if callback.isNull || callback.isUndefined { self.listeners.removeValue(forKey: node) }
                else if self.customNodes.contains(node) { self.listeners[node] = callback }
                else { bridgeError("Cannot listen on a removed custom AppKit node") }
                return
            }
            if let input = node.input {
                let view = input.responder
                if callback.isNull || callback.isUndefined {
                    self.listeners.removeValue(forKey: view)
                    input.send = nil
                } else {
                    self.listeners[view] = callback
                    input.send = { [weak self, weak view] name, payload in
                        if let view { self?.listeners[view]?.call(withArguments: [payload, name]) }
                    }
                }
                return
            }
            guard let control = node.view as? NSControl, control is NSButton || control is NSSlider else {
                return bridgeError("Only buttons, checkboxes, sliders, and pickers support target/action events")
            }
            if callback.isNull || callback.isUndefined {
                self.listeners.removeValue(forKey: control)
                control.action = nil
                control.target = nil
            } else {
                self.listeners[control] = callback
                control.target = self
                control.action = node.isCheckbox || control is NSSlider || control is ChoicePicker ? #selector(EffectAppKitView.changed(_:)) : #selector(EffectAppKitView.pressed(_:))
            }
        } as @convention(block) (NativeNode, JSValue) -> Void)
        bind("__akWorkspaceEvents", { [weak self] (node: NativeNode, names: String, callback: JSValue) in
            guard let self, let source = node.view as? WorkspaceEventSource else { return bridgeError("This workspace view does not emit events") }
            if callback.isNull || callback.isUndefined {
                self.listeners.removeValue(forKey: node)
                source.emit = nil
            } else {
                self.listeners[node] = callback
                source.emit = { [weak self, weak node] name, value in
                    guard let self, self.context != nil, let node else { return }
                    self.listeners[node]?.call(withArguments: [name, value])
                }
            }
            (source as? WorkspaceInputArea)?.events = Set(names.split(separator: ",").map(String.init))
        } as @convention(block) (NativeNode, String, JSValue) -> Void)

        bind("__akSchedule", { [weak self] (callback: JSValue, delay: Int, repeats: Bool) -> Int in
            self?.schedule(callback, delay: delay, repeats: repeats) ?? 0
        } as @convention(block) (JSValue, Int, Bool) -> Int)
        bind("__akCancel", { [weak self] (id: Int) in
            self?.timers.removeValue(forKey: id)?.source.cancel()
        } as @convention(block) (Int) -> Void)
        let origin = DispatchTime.now().uptimeNanoseconds
        bind("__akNow", { Double(DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000 } as @convention(block) () -> Double)
        bind("__akLog", { (text: String) in NSLog("EffectAppKit: %@", text) } as @convention(block) (String) -> Void)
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
            return __akSchedule(args.length ? () => callback(...args) : callback, Math.max(0, delay | 0), repeats);
          }
          g.setTimeout = (fn, ms = 0, ...args) => schedule(false, fn, ms, args);
          g.setInterval = (fn, ms = 0, ...args) => schedule(true, fn, ms, args);
          g.clearTimeout = g.clearInterval = id => __akCancel(id | 0);
          g.performance = { timeOrigin: Date.now() - __akNow(), now: __akNow };
          g.queueMicrotask ??= fn => { Promise.resolve().then(fn).catch(error => __akLog(String(error))); };
          if (!g.console) {
            const log = (...args) => __akLog(args.map(String).join(' '));
            g.console = { log, debug: log, info: log, warn: log, error: log };
          }
        })();
        """
}
