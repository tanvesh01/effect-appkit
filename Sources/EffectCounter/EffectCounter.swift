import AppKit
import EffectAppKit

@MainActor
private final class Delegate: NSObject, NSApplicationDelegate {
    let surface: EffectAppKitView
    init(surface: EffectAppKitView) { self.surface = surface }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { surface.close() }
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
            let surface = try EffectAppKitView(script: String(contentsOf: url, encoding: .utf8), registrations: [presetPicker])
            let delegate = Delegate(surface: surface)
            app.delegate = delegate
            app.setActivationPolicy(.regular)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = "Effect \(url.deletingPathExtension().lastPathComponent.capitalized)"
            window.contentView = surface
            window.center()
            window.makeKeyAndOrderFront(nil)
            app.activate()
            withExtendedLifetime((window, delegate)) { app.run() }
        } catch {
            FileHandle.standardError.write(Data("EffectCounter: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
