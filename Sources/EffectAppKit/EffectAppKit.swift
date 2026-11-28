import AppKit
import JavaScriptCore

// The empty export is deliberate: JS can hold a node but cannot call AppKit APIs on it.
@objc private protocol EffectAppKitNodeExport: JSExport {}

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
        let stack = NSStackView()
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

    private func remove(_ node: NativeNode) {
        node.parent = nil
        if node.registration != nil {
            if customNodes.remove(node) != nil { dismantle(node) }
            return
        }
        guard let view = node.view else { return }
        if view is NSStackView {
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
            switch kind {
            case "root", "stack": return NativeNode(NativeNode.stack())
            case "row": return NativeNode(NativeNode.stack(.horizontal))
            case "button": return NativeNode(NSButton(title: value, target: nil, action: nil))
            case "checkbox": return NativeNode(NSButton(checkboxWithTitle: value, target: nil, action: nil), isCheckbox: true)
            case "slider":
                let slider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
                slider.isContinuous = true
                slider.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
                return NativeNode(slider)
            case "label", "text": return NativeNode(NSTextField(labelWithString: value))
            default: bridgeError("Unknown AppKit node: \(kind)"); return nil
            }
        } as @convention(block) (String, String) -> NSObject?)
        bind("__akInsert", { (parent: NativeNode, node: NativeNode, anchor: JSValue) in
            guard parent.registration == nil, let stack = parent.view as? NSStackView else { return bridgeError("Only a stack can contain children") }
            guard let view = node.view else { return bridgeError("Custom AppKit node requires props before insertion") }
            guard node !== parent, !parent.descends(from: node) else { return bridgeError("Cannot insert an ancestor") }
            if anchor.isNull || anchor.isUndefined {
                view.removeFromSuperview()
                stack.addArrangedSubview(view)
            } else {
                guard let before = anchor.toObject() as? NativeNode, let beforeView = before.view, beforeView.superview === stack else {
                    return bridgeError("Insertion anchor is not a child of this stack")
                }
                if before === node { return }
                view.removeFromSuperview()
                guard let index = stack.arrangedSubviews.firstIndex(of: beforeView) else { return bridgeError("Invalid insertion anchor") }
                stack.insertArrangedSubview(view, at: index)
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
            if let button = node.view as? NSButton, key == "title" {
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
