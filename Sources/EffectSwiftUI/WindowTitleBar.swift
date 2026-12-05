#if os(macOS)
import AppKit
import SwiftUI

/// Each declaration mounts once per window. Only the first claim captures the host setting.
@MainActor final class WindowTitleVisibility {
    enum Claim { case bar, subtitle }
    private static let windows = NSMapTable<NSWindow, WindowTitleVisibility>.weakToStrongObjects()
    private let original: NSWindow.TitleVisibility
    private var claims: Set<Claim> = []

    private init(_ window: NSWindow) { original = window.titleVisibility }

    static func attach(_ claim: Claim, to window: NSWindow) {
        let state = windows.object(forKey: window) ?? WindowTitleVisibility(window)
        windows.setObject(state, forKey: window)
        state.claims.insert(claim)
        window.titleVisibility = state.claims.contains(.bar) ? .hidden : .visible
    }

    static func detach(_ claim: Claim, from window: NSWindow) {
        guard let state = windows.object(forKey: window) else { return }
        state.claims.remove(claim)
        if state.claims.isEmpty {
            windows.removeObject(forKey: window)
            window.titleVisibility = state.original
        } else { window.titleVisibility = state.claims.contains(.bar) ? .hidden : .visible }
    }
}

/// This zero-sized anchor installs the children into the owning window, not the page layout.
struct WindowTitleBar: NSViewRepresentable {
    enum Style: String, Decodable { case unified, unifiedCompact }
    let style: Style?
    let content: AnyView

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        view.host.rootView = content
        view.style = style
    }
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: NSView {
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        private let accessory = NSTitlebarAccessoryViewController()
        private weak var owner: NSWindow?
        private var previousStyle: NSWindow.ToolbarStyle = .automatic
        private var installedToolbar: NSToolbar?
        var style: Style? { didSet { if oldValue != style { applyStyle() } } }

        private func applyStyle() {
            guard let window = owner else { return }
            if let style {
                window.toolbarStyle = style == .unified ? .unified : .unifiedCompact
                if window.toolbar == nil {
                    let toolbar = NSToolbar(identifier: "EffectSwiftUI.WindowTitleBar")
                    toolbar.displayMode = .iconOnly
                    window.toolbar = toolbar
                    installedToolbar = toolbar
                }
            } else { restoreStyle(in: window) }
            fitTitleBar()
        }

        private func restoreStyle(in window: NSWindow) {
            if let installedToolbar, window.toolbar === installedToolbar { window.toolbar = nil }
            installedToolbar = nil
            window.toolbarStyle = previousStyle
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window !== owner else { return }
            detach()
            guard let window else { return }
            owner = window
            previousStyle = window.toolbarStyle
            WindowTitleVisibility.attach(.bar, to: window)
            if style != nil { applyStyle() }
            host.sizingOptions = [] // AppKit owns the accessory height; the window owns its width.
            accessory.layoutAttribute = .leading
            accessory.view = host
            window.addTitlebarAccessoryViewController(accessory)
            NotificationCenter.default.addObserver(self, selector: #selector(fitTitleBar), name: NSWindow.didResizeNotification, object: window)
            fitTitleBar()
        }

        @objc private func fitTitleBar() {
            guard let window = owner, host.window === window else { return }
            let rect = host.convert(host.bounds, to: nil)
            let width = host.userInterfaceLayoutDirection == .rightToLeft ? rect.maxX : window.frame.width - rect.minX
            if host.frame.width != width { host.setFrameSize(NSSize(width: max(0, width), height: host.frame.height)) }
        }

        func detach() {
            guard let window = owner else { return }
            owner = nil
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: window)
            if let index = window.titlebarAccessoryViewControllers.firstIndex(of: accessory) {
                window.removeTitlebarAccessoryViewController(at: index)
            }
            if style != nil { restoreStyle(in: window) }
            WindowTitleVisibility.detach(.bar, from: window)
        }
    }
}
#endif
