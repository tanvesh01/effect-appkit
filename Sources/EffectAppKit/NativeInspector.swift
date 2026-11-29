#if DEBUG
import AppKit
import JavaScriptCore

/// Surface-scoped: neither hit testing nor search is allowed to escape the live root.
@MainActor
final class NativeInspector: NSObject {
    private weak var live: NSView?
    private var monitor: Any?
    private weak var previousFocus: NSResponder?
    private var overlay: NSStackView?
    private var onResume: JSValue?
    private var onPick: JSValue?

    init(live: NSView) { self.live = live }

    func install(_ bind: (String, Any) -> Void, resolve: @escaping (JSValue) -> (view: NSView, semantic: NSView)?) {
        bind("__akDevToolsMatch", { [weak self] (node: JSValue, key: String, value: String) -> Bool in
            guard let live = self?.live, let target = resolve(node), target.view.isDescendant(of: live),
                  !target.view.isHiddenOrHasHiddenAncestor else { return false }
            let view = target.semantic
            switch key {
            case "tag": return true // The JS renderer already matched its actual element tag.
            case "id": return view.accessibilityIdentifier() == value || target.view.accessibilityIdentifier() == value || target.view.identifier?.rawValue == value
            case "label": return view.accessibilityLabel() == value || (view as? NSButton)?.title == value
            case "text":
                if let button = view as? NSButton { return button.title == value }
                guard let field = view as? NSTextField, !(field is NSSecureTextField), !field.isEditable else { return false }
                return field.stringValue == value
            default: return false
            }
        } as @convention(block) (JSValue, String, String) -> Bool)
        bind("__akDevToolsPreview", { [weak self] (node: JSValue, seq: Int) -> Bool in
            guard let self else { return false }
            if node.isNull { return self.show(nil, seq: seq) }
            guard let view = resolve(node)?.view else { return false }
            return self.show(view, seq: seq)
        } as @convention(block) (JSValue, Int) -> Bool)
        bind("__akDevToolsObserve", { [weak self] (pick: JSValue, resume: JSValue) in
            guard let self else { return }
            self.close()
            guard !pick.isNull && !pick.isUndefined else { return }
            self.onResume = resume
            self.onPick = pick
            self.monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let live = self.live, self.overlay == nil,
                      event.modifierFlags.intersection(.deviceIndependentFlagsMask).isSuperset(of: [.shift, .option]),
                      let window = event.window, window === live.window, let content = window.contentView,
                      let hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow),
                      hit === live || hit.isDescendant(of: live) else { return event }
                let contains: @convention(block) (JSValue) -> Bool = { node in
                    guard let view = resolve(node)?.view else { return false }
                    return view === hit || hit.isDescendant(of: view)
                }
                return self.onPick?.call(withArguments: [contains])?.toBool() == true ? nil : event
            }
        } as @convention(block) (JSValue, JSValue) -> Void)
    }

    @discardableResult
    private func show(_ drawing: NSView?, seq: Int) -> Bool {
        guard let live, let surface = live.superview else { return false }
        let wasShowing = overlay != nil
        if drawing != nil && (surface.window == nil || surface.isHiddenOrHasHiddenAncestor || live.isHidden && !wasShowing) { return false }
        overlay?.removeFromSuperview()
        overlay = nil
        guard let drawing else {
            if wasShowing {
                live.isHidden = false
                if let previousFocus, surface.window?.firstResponder === surface.window || surface.window?.firstResponder == nil {
                    surface.window?.makeFirstResponder(previousFocus)
                }
            }
            previousFocus = nil
            return true
        }
        if !live.isHidden {
            if let responder = surface.window?.firstResponder as? NSView, responder === live || responder.isDescendant(of: live) {
                previousFocus = responder
                surface.window?.makeFirstResponder(nil)
            }
            live.isHidden = true
        }
        let resume = NSButton(title: "Resume live view", target: self, action: #selector(resumeLive))
        let heading = NSStackView(views: [NSTextField(labelWithString: "History #\(seq)"), resume])
        let shield = InertDrawing()
        shield.addSubview(drawing)
        NSLayoutConstraint.activate([drawing.topAnchor.constraint(equalTo: shield.topAnchor), drawing.bottomAnchor.constraint(equalTo: shield.bottomAnchor),
                                     drawing.leadingAnchor.constraint(equalTo: shield.leadingAnchor), drawing.trailingAnchor.constraint(equalTo: shield.trailingAnchor)])
        func excludeFromKeyboard(_ view: NSView) {
            if let control = view as? NSControl { control.refusesFirstResponder = true }
            for child in view.subviews { excludeFromKeyboard(child) }
        }
        excludeFromKeyboard(drawing)
        let panel = NSStackView(views: [heading, shield])
        panel.orientation = .vertical
        panel.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(panel)
        NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo: surface.centerXAnchor), panel.centerYAnchor.constraint(equalTo: surface.centerYAnchor)])
        overlay = panel
        func find<T: NSView>(_ view: NSView, _ type: T.Type, _ matches: (T) -> Bool) -> T? {
            if let v = view as? T, matches(v) { return v }
            for child in view.subviews { if let v = find(child, type, matches) { return v } }
            return nil
        }
        if let grid = find(drawing, NSGridView.self, { _ in true }),
           let seven = find(live, NSButton.self, { $0.title == "Units: 7" }) {
            func sample(_ phase: String) {
                let zero = find(surface, NSButton.self) { $0.title == "Units: 0" && !$0.isHiddenOrHasHiddenAncestor }
                print("[meter-pair] \(phase) seq=\(seq) rows=\(grid.numberOfRows) gridVisible=\(!grid.isHiddenOrHasHiddenAncestor) visibleZero=\(zero != nil) hiddenSeven=\(seven.title == "Units: 7" && seven.isHiddenOrHasHiddenAncestor)")
            }
            sample("before")
            surface.layoutSubtreeIfNeeded()
            sample("after")
        }
        return true
    }

    @objc private func resumeLive() { onResume?.call(withArguments: []) }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        show(nil, seq: 0)
        onPick = nil; onResume = nil
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    private final class InertDrawing: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    }
}
#endif
