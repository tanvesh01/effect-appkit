#if DEBUG
import AppKit

struct AppKitPick {
    let session: String
    let instance: Int
    let path: String
    let component: String
    let tag: String
    var control: AppKitControl? = nil
}

struct AppKitControl {
    let role: String
    let label: String
    let value: String?
    let enabled: Bool
}

@MainActor
final class AppKitPicker {
    private weak var surface: NSView?
    private weak var root: NSView?
    private let owner: (NSView) -> AppKitPick?
    private let views: (String, Int) -> [NSView]
    private let finish: (AppKitPick?) -> Void
    private let overlay = Overlay(frame: .zero)
    private weak var lastHit: NSView?
    private weak var hovered: NSView?
    private var hoveredPath: String?
    private var hoverPoint: NSPoint?
    private var highlighted: [NSView] = []
    private var keyMonitor: Any?
    private var timer: Timer?

    init(surface: NSView, root: NSView, owner: @escaping (NSView) -> AppKitPick?,
         views: @escaping (String, Int) -> [NSView], finish: @escaping (AppKitPick?) -> Void) {
        self.surface = surface
        self.root = root
        self.owner = owner
        self.views = views
        self.finish = finish
        overlay.inspector = self
        overlay.isHidden = true
        overlay.wantsLayer = true
        overlay.autoresizingMask = [.width, .height]
        overlay.setAccessibilityElement(false)
    }

    func beginPicking() {
        endPicking()
        guard let window = surface?.window, root?.isHiddenOrHasHiddenAncestor == false else { finish(nil); return }
        showOverlay()
        overlay.picking = true
        window.invalidateCursorRects(for: overlay)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, event.window === self.overlay.window else { return event }
            self.complete(nil)
            return nil
        }
        move(to: window.mouseLocationOutsideOfEventStream)
    }

    func endPicking() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        timer?.invalidate()
        timer = nil
        overlay.picking = false
        overlay.isHidden = true
        overlay.window?.invalidateCursorRects(for: overlay)
        overlay.outlines = []
        overlay.caption = nil
        hoverPoint = nil
        lastHit = nil
        hovered = nil
        hoveredPath = nil
        highlighted.removeAll()
    }

    func highlight(session: String, instance: Int?) {
        guard !overlay.picking else { return }
        endPicking()
        guard surface?.window != nil, root?.isHiddenOrHasHiddenAncestor == false, let instance else { return }
        let targets = views(session, instance)
        guard !targets.isEmpty else { return }
        showOverlay()
        highlighted = targets
        refresh()
    }

    func close() {
        endPicking()
        overlay.inspector = nil
        overlay.removeFromSuperview()
        surface = nil
        root = nil
    }

    private func showOverlay() {
        guard let surface else { return }
        // The launcher or another sibling may have been added since initialization.
        if surface.subviews.last !== overlay {
            overlay.frame = surface.bounds
            surface.addSubview(overlay, positioned: .above, relativeTo: nil)
        }
        overlay.isHidden = false
        // Scrolling and native layout can move targets under a stationary pointer.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.refresh()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refresh() {
        if overlay.picking {
            guard root?.isHiddenOrHasHiddenAncestor == false else { complete(nil); return }
            move(to: hoverPoint)
        } else {
            overlay.outlines = highlighted.compactMap(outline)
        }
    }

    private func outline(_ view: NSView) -> NSRect? {
        guard let root, view.window != nil, view.window === overlay.window,
              view === root || view.isDescendant(of: root), !view.isHiddenOrHasHiddenAncestor else { return nil }
        let rect = overlay.convert(view.visibleRect.intersection(view.bounds), from: view).intersection(overlay.bounds)
        return rect.isEmpty ? nil : rect
    }

    private func hit(at point: NSPoint) -> NSView? {
        // hitTest takes superview coordinates. Enter at the mounted root to bypass
        // the overlay, but let AppKit/SwiftUI choose the real descendant.
        guard let root, let parent = root.superview, root.window === overlay.window,
              !root.isHiddenOrHasHiddenAncestor, root.visibleRect.contains(root.convert(point, from: nil)),
              let hit = root.hitTest(parent.convert(point, from: nil)),
              hit === root || hit.isDescendant(of: root) else { return nil }
        return hit
    }

    private func target(for hit: NSView?) -> (view: NSView, pick: AppKitPick)? {
        var current = hit
        while let view = current {
            if let pick = owner(view) { return (view, pick) }
            if view === root { break }
            current = view.superview
        }
        return nil
    }

    @MainActor
    private struct ControlHit {
        // SwiftUI's virtual controls implement the public accessibility selectors
        // without formally conforming to NSAccessibilityProtocol.
        let element: AnyObject
        let role: NSAccessibility.Role
        let name: String
        let rect: NSRect

        // A custom accessibility element can mirror its edit buffer in its title or label.
        private var allowsText: Bool {
            role != .textField && role != .textArea && role != .comboBox &&
                !(element is NSSecureTextField) && element.accessibilitySubrole?() != .secureTextField &&
                element.isAccessibilityProtectedContent?() != true
        }

        var label: String {
            guard allowsText else { return "" }
            if let label = element.accessibilityLabel?(), !label.isEmpty { return label }
            return element.accessibilityTitle?() ?? ""
        }

        var snapshot: AppKitControl {
            AppKitControl(role: name, label: label, value: value, enabled: element.isAccessibilityEnabled?() ?? true)
        }

        private func scalarValue() -> AnyObject? {
            let selector = #selector(NSAccessibilityProtocol.accessibilityValue)
            guard element.responds(to: selector) else { return nil }
            return element.perform(selector)?.takeUnretainedValue()
        }

        private var value: String? {
            let subrole = element.accessibilitySubrole?()
            guard allowsText else { return nil }
            if role == .checkBox || role == .radioButton || subrole == .toggle || subrole == .switch {
                switch scalarValue() {
                case let number as NSNumber:
                    switch number.intValue {
                    case 0: return "Unchecked"
                    case 1: return "Checked"
                    default: return "Mixed"
                    }
                case let text as String:
                    switch text.lowercased() {
                    case "0", "off", "false": return "Unchecked"
                    case "1", "on", "true": return "Checked"
                    default: return nil
                    }
                default: return nil
                }
            }
            switch role {
            case .slider, .incrementor:
                return (scalarValue() as? NSNumber)?.stringValue
            default:
                return element.isAccessibilitySelected?() == true ? "Selected" : nil
            }
        }
    }

    private func controlName(_ role: NSAccessibility.Role) -> String? {
        switch role {
        case .button: return "Button"
        case .checkBox: return "Checkbox"
        case .radioButton: return "Radio button"
        case .popUpButton: return "Pop-up button"
        case .menuButton: return "Menu button"
        case .menuItem: return "Menu item"
        case .slider: return "Slider"
        case .incrementor: return "Stepper"
        case .textField: return "Text field"
        case .textArea: return "Text area"
        case .comboBox: return "Combo box"
        case .disclosureTriangle: return "Disclosure triangle"
        case .colorWell: return "Color well"
        case .link: return "Link"
        default: return nil
        }
    }

    private func control(at point: NSPoint, hit: NSView, mounted: NSView, clip: NSRect) -> ControlHit? {
        guard let window = overlay.window else { return nil }
        let screenPoint = window.convertPoint(toScreen: point)
        var source: NSView? = hit
        // A hosting view can vend virtual controls that its native hit view doesn't know about.
        // Ask only the hit branch, stopping at the registered Effect view (never the window).
        while let view = source {
            var current = view.accessibilityHitTest(screenPoint) as AnyObject?
            // Some controls expose a label or an image at the point; lift it to its control.
            // A malformed custom accessibility hierarchy must not loop the event handler.
            for _ in 0..<64 {
                guard let element = current, !(element is NSWindow) else { break }
                if let native = element as? NSView, native !== mounted {
                    guard native.isDescendant(of: mounted),
                          native === hit || hit.isDescendant(of: native) || target(for: native)?.view === mounted
                    else { break }
                }
                if let role = element.accessibilityRole?(), let name = controlName(role),
                   let frame = element.accessibilityFrame?() {
                    if frame.contains(screenPoint) {
                        let rect = overlay.convert(window.convertFromScreen(frame), from: nil).intersection(clip)
                        if !rect.isEmpty { return ControlHit(element: element, role: role, name: name, rect: rect) }
                    }
                }
                if element === mounted { break }
                current = element.accessibilityParent?() as AnyObject?
            }
            if view === mounted { break }
            source = view.superview
        }
        return nil
    }

    private func pick(at point: NSPoint) -> AppKitPick? {
        guard let hit = hit(at: point), let target = target(for: hit) else { return nil }
        var pick = target.pick
        if let clip = outline(target.view) {
            pick.control = control(at: point, hit: hit, mounted: target.view, clip: clip)?.snapshot
        }
        return pick
    }

    private func move(to point: NSPoint?) {
        hoverPoint = point
        let hit = point.flatMap(self.hit(at:))
        let stillMounted = if let hit, let hovered { hit === hovered || hit.isDescendant(of: hovered) } else { false }
        if hit !== lastHit || !stillMounted {
            lastHit = hit
            let target = target(for: hit)
            hovered = target?.view
            hoveredPath = target?.pick.path
        }
        if let point, let hit, let hovered, let clip = outline(hovered) {
            let control = control(at: point, hit: hit, mounted: hovered, clip: clip)
            overlay.caption = control.map { hit in
                let label = hit.label
                return label.isEmpty ? hit.name : "\(hit.name) · \(label)"
            } ?? hoveredPath
            let rect = control?.rect ?? clip
            if overlay.outlines.first != rect { overlay.outlines = [rect] }
        } else {
            overlay.caption = nil
            if !overlay.outlines.isEmpty { overlay.outlines = [] }
        }
    }

    private func complete(_ pick: AppKitPick?) {
        endPicking()
        finish(pick)
    }

    private func detached() {
        if overlay.picking { complete(nil) } else { endPicking() }
    }

    deinit {
        timer?.invalidate()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    private final class Overlay: NSView {
        weak var inspector: AppKitPicker?
        var outlines: [NSRect] = [] { didSet { if outlines != oldValue { needsDisplay = true } } }
        var caption: String? { didSet { if caption != oldValue { needsDisplay = true } } }
        var picking = false {
            didSet {
                guard picking != oldValue else { return }
                if picking {
                    addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow,
                        .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag], owner: self, userInfo: nil))
                } else {
                    for area in trackingAreas { removeTrackingArea(area) }
                }
            }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let window, newWindow !== window {
                NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
                inspector?.detached()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(windowClosing),
                    name: NSWindow.willCloseNotification, object: window)
            }
        }

        @objc private func windowClosing(_ notification: Notification) { inspector?.detached() }

        override func hitTest(_ point: NSPoint) -> NSView? { picking ? super.hitTest(point) : nil }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { if picking { addCursorRect(visibleRect, cursor: .crosshair) } }
        override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseMoved(with event: NSEvent) { if picking { inspector?.move(to: event.locationInWindow) } }
        override func mouseExited(with event: NSEvent) { if picking { inspector?.move(to: nil) } }
        override func mouseDown(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
        override func mouseUp(with event: NSEvent) {
            guard picking, let inspector else { return }
            inspector.complete(inspector.pick(at: event.locationInWindow))
        }
        override func scrollWheel(with event: NSEvent) {
            inspector?.hit(at: event.locationInWindow)?.scrollWheel(with: event)
            mouseMoved(with: event)
        }

        override func draw(_ dirtyRect: NSRect) {
            for rect in outlines where rect.intersects(dirtyRect) {
                let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
                NSColor.systemBlue.withAlphaComponent(0.14).setFill()
                path.fill()
                NSColor.systemBlue.setStroke()
                path.lineWidth = 2
                path.stroke()
            }
            guard let rect = outlines.first, let caption else { return }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white
            ]
            let label = caption as NSString
            let size = label.size(withAttributes: attributes)
            let width = min(bounds.width, ceil(size.width) + 10)
            let height = ceil(size.height) + 4
            let badge = NSRect(x: max(bounds.minX, min(rect.minX, bounds.maxX - width)),
                               y: rect.maxY + height <= bounds.maxY ? rect.maxY : max(bounds.minY, rect.minY - height),
                               width: width, height: height)
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: badge, xRadius: 3, yRadius: 3).fill()
            label.draw(in: badge.insetBy(dx: 5, dy: 2), withAttributes: attributes)
        }
    }
}
#endif
