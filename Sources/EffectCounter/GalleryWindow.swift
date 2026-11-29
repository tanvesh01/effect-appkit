import AppKit
import EffectAppKit

@MainActor
func galleryWindow(surface: EffectAppKitView, name: String, size ideal: NSSize) -> NSWindow {
    let screen = NSScreen.main?.visibleFrame.size ?? ideal
    let size = NSSize(width: min(ideal.width, screen.width - 24), height: min(ideal.height, screen.height - 32))
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.title = name
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.contentMinSize = NSSize(width: size.width, height: size.height)
    window.contentView = surface
    return window
}
