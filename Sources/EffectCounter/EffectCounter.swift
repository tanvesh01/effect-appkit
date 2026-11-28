import AppKit
import EffectAppKit

@MainActor
private final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let surface: EffectAppKitView
    init(surface: EffectAppKitView) { self.surface = surface }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { surface.close() }

    @objc func changeAppearance(_ sender: NSMenuItem) {
        let name = sender.representedObject as? NSAppearance.Name
        NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
        for item in sender.menu?.items ?? [] { item.state = item === sender ? .on : .off }
    }

    // Keep AppKit's original controls, hit targets, and full-screen behavior.
    func windowDidUpdate(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, !window.styleMask.contains(.fullScreen),
              let close = window.standardWindowButton(.closeButton) else { return }
        for (kind, distance): (NSWindow.ButtonType, CGFloat) in [(.miniaturizeButton, 23), (.zoomButton, 46)] {
            guard let button = window.standardWindowButton(kind), let parent = button.superview else { continue }
            let x = parent.convert(close.bounds, from: close).midX + distance - button.frame.width / 2
            if abs(button.frame.minX - x) > 0.5 { button.setFrameOrigin(NSPoint(x: x, y: button.frame.minY)) }
        }
    }
}

@main
private enum EffectCounter {
    @MainActor static func main() {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: EffectCounter <path/to/example.js>\n".utf8))
            exit(64)
        }
        let app = NSApplication.shared
        do {
            let url = URL(fileURLWithPath: CommandLine.arguments[1])
            let example = url.deletingPathExtension().lastPathComponent
            let isWorkspace = example == "workspace"
            let isWeather = example == "weather"
            let surface = try EffectAppKitView(script: String(contentsOf: url, encoding: .utf8),
                                               registrations: [presetPicker, weatherSearch, weatherReport, workspaceRegistration])
            let delegate = Delegate(surface: surface)
            app.delegate = delegate
            app.setActivationPolicy(.regular)
            let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 780)
            let size = isWorkspace ? NSSize(width: min(1440, screen.width - 24), height: min(810, screen.height - 24)) :
                isWeather ? NSSize(width: 560, height: 590) : NSSize(width: 360, height: 180)
            var mask: NSWindow.StyleMask = [.titled, .closable, .resizable, .miniaturizable]
            if isWorkspace { mask.insert(.fullSizeContentView) }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: mask, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            if isWeather { window.contentMinSize = NSSize(width: 520, height: 550) }
            window.title = isWorkspace ? "Kestrel Workspace" : isWeather ? "Weather Desk" : "Effect \(example.capitalized)"
            if isWorkspace {
                window.titleVisibility = .hidden
                window.isOpaque = false
                window.backgroundColor = .clear
                window.titlebarAppearsTransparent = true
                let toolbar = NSToolbar(identifier: "KestrelWorkspace")
                toolbar.showsBaselineSeparator = false
                window.toolbarStyle = .unified
                window.toolbar = toolbar
                window.delegate = delegate
                window.contentMinSize = NSSize(width: 930, height: 540)
                let menu = NSMenu()
                let application = NSMenu()
                application.addItem(withTitle: "Quit Kestrel Workspace", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
                menu.addItem(withTitle: "Kestrel Workspace", action: nil, keyEquivalent: "").submenu = application
                let edit = NSMenu(title: "Edit")
                for (label, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
                    edit.addItem(withTitle: label, action: Selector(action), keyEquivalent: key)
                }
                menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
                let appearance = NSMenu(title: "Appearance")
                for (title, name): (String, NSAppearance.Name?) in [("System", nil), ("Light", .aqua), ("Dark", .darkAqua)] {
                    let item = appearance.addItem(withTitle: title, action: #selector(Delegate.changeAppearance(_:)), keyEquivalent: "")
                    item.target = delegate
                    item.representedObject = name
                    item.state = name == nil ? .on : .off
                }
                let view = NSMenu(title: "View")
                view.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "").submenu = appearance
                menu.addItem(withTitle: "View", action: nil, keyEquivalent: "").submenu = view
                app.mainMenu = menu
            }
            window.contentView = surface
            window.center()
            window.makeKeyAndOrderFront(nil)
            if isWorkspace { window.makeFirstResponder(nil) }
            app.activate()
            withExtendedLifetime((window, delegate)) { app.run() }
        } catch {
            FileHandle.standardError.write(Data("EffectCounter: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
