import AppKit
import JavaScriptCore

// The empty export is deliberate: JS can hold a node but cannot call AppKit APIs on it.
@objc private protocol EffectAppKitNodeExport: JSExport {}

@MainActor
private final class NativeNode: NSObject, EffectAppKitNodeExport {
    let view: NSView

    init(_ view: NSView) {
        self.view = view
        super.init()
        view.translatesAutoresizingMaskIntoConstraints = false
    }

    static func stack() -> NativeNode {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        return NativeNode(stack)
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
    // NSControl.target is weak. Neither an exported node nor a JS block owns this view.
    private var listeners: [NSButton: JSValue] = [:]
    private var nextTimer = 0
    private var timers: [Int: (source: DispatchSourceTimer, callback: JSValue)] = [:]

    public init(script: String) throws {
        guard let context = JSContext() else { throw ScriptFailure(message: "Cannot create JavaScriptCore context") }
        self.context = context
        super.init(frame: .zero)
        addSubview(root.view)
        NSLayoutConstraint.activate([
            root.view.centerXAnchor.constraint(equalTo: centerXAnchor),
            root.view.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        context.exceptionHandler = { [weak self] _, error in
            let message = error?.toString() ?? "Unknown JavaScript exception"
            self?.lastException = message
            NSLog("EffectAppKit: %@", message)
        }
        installBridge(in: context)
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
        for timer in timers.values { timer.source.cancel() }
        timers.removeAll()
        for button in listeners.keys {
            button.action = nil
            button.target = nil
        }
        listeners.removeAll()
        for view in root.view.subviews { view.removeFromSuperview() }
        root.view.removeFromSuperview()
        context.exceptionHandler = nil
    }

    @objc private func pressed(_ sender: NSButton) {
        listeners[sender]?.call(withArguments: [])
    }

    private func installBridge(in context: JSContext) {
        func bind(_ key: String, _ value: Any) {
            context.setObject(value, forKeyedSubscript: key as NSString)
        }
        bind("__akRoot", root)
        bind("__akCreate", { (kind: String, value: String) -> NSObject? in
            switch kind {
            case "root", "stack": return NativeNode.stack()
            case "button": return NativeNode(NSButton(title: value, target: nil, action: nil))
            case "label", "text": return NativeNode(NSTextField(labelWithString: value))
            default: bridgeError("Unknown AppKit node: \(kind)"); return nil
            }
        } as @convention(block) (String, String) -> NSObject?)
        bind("__akInsert", { (parent: NativeNode, node: NativeNode, anchor: JSValue) in
            guard let stack = parent.view as? NSStackView else { return bridgeError("Only a stack can contain children") }
            guard node !== parent, !stack.isDescendant(of: node.view) else { return bridgeError("Cannot insert an ancestor") }
            if anchor.isNull || anchor.isUndefined {
                node.view.removeFromSuperview()
                stack.addArrangedSubview(node.view)
            } else {
                guard let before = anchor.toObject() as? NativeNode, before.view.superview === stack else {
                    return bridgeError("Insertion anchor is not a child of this stack")
                }
                if before === node { return }
                node.view.removeFromSuperview()
                guard let index = stack.arrangedSubviews.firstIndex(of: before.view) else { return bridgeError("Invalid insertion anchor") }
                stack.insertArrangedSubview(node.view, at: index)
            }
        } as @convention(block) (NativeNode, NativeNode, JSValue) -> Void)
        bind("__akRemove", { (node: NativeNode) in
            node.view.removeFromSuperview()
        } as @convention(block) (NativeNode) -> Void)
        bind("__akSet", { (node: NativeNode, key: String, value: String) in
            if let button = node.view as? NSButton, key == "title" {
                button.title = value
            } else if let label = node.view as? NSTextField, key == "value" {
                label.stringValue = value
            } else {
                bridgeError("Unsupported AppKit property: \(key)")
            }
        } as @convention(block) (NativeNode, String, String) -> Void)
        bind("__akListen", { [weak self] (node: NativeNode, callback: JSValue) in
            guard let self else { return }
            guard let button = node.view as? NSButton else { return bridgeError("Only buttons have press events") }
            if callback.isNull || callback.isUndefined {
                self.listeners.removeValue(forKey: button)
                button.action = nil
                button.target = nil
            } else {
                self.listeners[button] = callback
                button.target = self
                button.action = #selector(EffectAppKitView.pressed(_:))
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
