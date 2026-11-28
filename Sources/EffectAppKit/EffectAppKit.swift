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
    var mounted: MountedNativeView?
    var isMounting = false
    // AppKit may temporarily detach arranged subviews. Keep the bridge's logical ancestry.
    var parent: NativeNode?
    var view: NSView? { builtin ?? mounted?.view }
    let isCheckbox: Bool
    var wantsFocus = false
    var fillsSurface = false
    var sizeConstraints: [NSLayoutConstraint] = []

    func detachFromContainer() {
        guard let view else { return }
        (parent?.view as? WorkspaceContainer)?.removeWorkspaceChild(view)
    }

    init(_ view: NSView, isCheckbox: Bool = false) {
        self.builtin = view
        self.registration = nil
        self.isCheckbox = isCheckbox
        super.init()
        view.translatesAutoresizingMaskIntoConstraints = false
    }

    init(_ registration: NativeViewRegistration) {
        self.registration = registration
        self.builtin = nil
        self.isCheckbox = false
        super.init()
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
    private var lastException: String?
    // Keep callbacks on the surface, never on an object exported into their JSContext.
    private var listeners: [NSObject: JSValue] = [:]
    private var customNodes: Set<NativeNode> = []
    private var pendingFocus: NativeNode?
    fileprivate var requestingResponder: NSControl?
    private var nextTimer = 0
    private var timers: [Int: (source: DispatchSourceTimer, callback: JSValue)] = [:]
#if DEBUG
    private var devTools = AppKitDevTools()
#endif

    public init(script: String, registrations: [NativeViewRegistration] = []) throws {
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
        context.evaluateScript(Self.bootstrap)
        if lastException == nil { context.evaluateScript(script) }
        if let lastException {
            close()
            throw ScriptFailure(message: lastException)
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("Use init(script:)") }

    /// Unmounts the component while its bridge still exists, then releases the runtime.
    public func close() {
        guard let context else { return }
        self.context = nil // Consume ownership before calling back into JavaScript.
        pendingFocus = nil
        resignFocus(in: root)
        if let unmount = context.objectForKeyedSubscript("__akUnmount"), !unmount.isUndefined, !unmount.isNull {
            unmount.call(withArguments: [])
        }
#if DEBUG
        devTools?.close()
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
        if let checkbox = sender as? NSButton {
            listeners[sender]?.call(withArguments: [checkbox.state == .on])
        } else if let slider = sender as? NSSlider {
            listeners[sender]?.call(withArguments: [slider.doubleValue])
        }
    }

    private func dismantle(_ node: NativeNode) {
        listeners.removeValue(forKey: node)
        node.parent = nil
        let mounted = node.mounted
        node.mounted = nil
        mounted?.dismantle()
        mounted?.view.removeFromSuperview()
    }

    private func setFocus(_ focused: Bool, on node: NativeNode, control: FocusControl) {
        guard context != nil else { return }
        if focused {
            guard !node.wantsFocus else { return }
            node.wantsFocus = true
            pendingFocus = node // The latest request supersedes any still waiting for attachment.
            control.focusSurface = self
            applyPendingFocus(to: control)
        } else {
            node.wantsFocus = false
            if pendingFocus === node { pendingFocus = nil }
            if let window = control.window, control.isDescendant(of: self), window.firstResponder === control {
                window.makeFirstResponder(nil)
            }
        }
    }

    fileprivate func applyPendingFocus(to control: NSControl) {
        guard pendingFocus?.view === control, let window = control.window, control.isDescendant(of: self) else { return }
        pendingFocus = nil // Consume before calling AppKit, which can reenter the bridge.
        requestingResponder = control
        defer { requestingResponder = nil }
        window.makeFirstResponder(control)
    }

    private func resignFocus(in subtree: NSView) {
        guard let window = subtree.window, subtree.isDescendant(of: self),
              let responder = window.firstResponder as? FocusControl,
              responder === subtree || responder.isDescendant(of: subtree) else { return }
        window.makeFirstResponder(nil)
    }

    private func remove(_ node: NativeNode) {
        if let pendingFocus, pendingFocus === node || pendingFocus.descends(from: node) {
            self.pendingFocus = nil
        }
        if let view = node.view { resignFocus(in: view) }
        node.detachFromContainer()
        node.parent = nil
        if node.registration != nil {
            if customNodes.remove(node) != nil { dismantle(node) }
            return
        }
        guard let view = node.view else { return }
        if view is NSStackView || view is WorkspaceContainer {
            let descendants = customNodes.filter { $0.descends(from: node) }
            // Invalidate the whole subtree before calling any app-owned dismantlers.
            customNodes.subtract(descendants)
            for child in descendants { dismantle(child) }
        }
        view.removeFromSuperview()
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
                let mounted = try registration.mount(data) { [weak self, weak node] payload in
                    guard let self, self.context != nil, let node, self.customNodes.contains(node) else { return }
                    self.listeners[node]?.call(withArguments: [payload])
                }
                // App code can close the surface while constructing its view.
                guard customNodes.contains(node) else { mounted.dismantle(); return }
                mounted.view.translatesAutoresizingMaskIntoConstraints = false
                node.mounted = mounted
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
        devTools?.install(bind)
#endif
        bind("__akRoot", NativeNode(root))
        bind("__akCreate", { [weak self] (kind: String, value: String) -> NSObject? in
            if kind.hasPrefix("custom:") {
                guard let registration = registrations[String(kind.dropFirst("custom:".count))] else {
                    self?.registrationError("Unregistered custom AppKit node: \(kind)")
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
            case "button", "checkbox":
                let button = FocusButton(frame: .zero)
                let checkbox = kind == "checkbox"
                button.setButtonType(checkbox ? .switch : .momentaryPushIn)
                if !checkbox { button.bezelStyle = .push }
                button.title = value
                return NativeNode(button, isCheckbox: checkbox)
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
            guard parent.registration == nil, let container = parent.view else { return bridgeError("Custom views cannot contain children") }
            guard let view = node.view else { return bridgeError("Custom AppKit node requires props before insertion") }
            guard node !== parent, !parent.descends(from: node) else { return bridgeError("Cannot insert an ancestor") }
            let before = anchor.toObject() as? NativeNode
            if !anchor.isNull && !anchor.isUndefined {
                guard let before, before.parent === parent, before.view != nil else { return bridgeError("Invalid insertion reference") }
                if before === node { return }
            }
            node.detachFromContainer()
            view.removeFromSuperview()
            do { try WorkspaceLayout.insert(view, into: container, before: before?.view) }
            catch { return bridgeError(error.localizedDescription) }
            if node.fillsSurface, let self, container === self.root {
                NSLayoutConstraint.activate([view.widthAnchor.constraint(equalTo: self.widthAnchor),
                                             view.heightAnchor.constraint(equalTo: self.heightAnchor)])
            }
            node.parent = parent
        } as @convention(block) (NativeNode, NativeNode, JSValue) -> Void)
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
            if key == "focused", let control = node.view as? FocusControl {
                guard let focused = Bool(value) else { return bridgeError("Expected a boolean focus request") }
                self?.setFocus(focused, on: node, control: control)
            } else if key == "keyboardShortcut", let button = node.view as? NSButton {
                KeyboardShortcut.set(value, on: button)
            } else if let button = node.view as? NSButton, key == "title" {
                if button.title != value { button.title = value }
            } else if node.isCheckbox, let button = node.view as? NSButton, key == "checked" {
                guard let checked = Bool(value) else { return bridgeError("Expected a boolean checkbox state") }
                let state: NSControl.StateValue = checked ? .on : .off
                if button.state != state { button.state = state }
            } else if let slider = node.view as? NSSlider, key == "value" {
                guard let number = Double(value), (0.0...1.0).contains(number) else {
                    return bridgeError("Expected a slider value from 0 to 1")
                }
                if slider.doubleValue != number { slider.doubleValue = number }
            } else if let slider = node.view as? NSSlider, key == "accessibilityLabel" {
                if slider.accessibilityLabel() != value { slider.setAccessibilityLabel(value) }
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
            guard let control = node.view as? NSControl, control is NSButton || control is NSSlider else {
                return bridgeError("Only buttons, checkboxes, and sliders support events")
            }
            if callback.isNull || callback.isUndefined {
                self.listeners.removeValue(forKey: control)
                control.action = nil
                control.target = nil
            } else {
                self.listeners[control] = callback
                control.target = self
                control.action = node.isCheckbox || control is NSSlider ? #selector(EffectAppKitView.changed(_:)) : #selector(EffectAppKitView.pressed(_:))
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
