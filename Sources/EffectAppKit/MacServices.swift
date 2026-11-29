import AppKit

/// AppKit's appearance-change override follows inherited appearances (including reparenting).
/// A zero-sized view lets the subscription use that override without polling a window or NSApp.
private final class AppearanceObserver: NSView {
    var emit: NativeAppService.Emit?
    private var last: NSAppearance.Name?

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); refresh() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }

    func refresh() {
        // Scripts can subscribe before the host attaches their surface. Don't publish an app
        // default as the initial appearance of a window that hasn't been attached yet.
        guard window != nil, let appearance = superview?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]),
              appearance != last else { return }
        last = appearance
        emit?(.value(appearance == .darkAqua ? "dark" : "light"))
    }
}

extension NativeAppService {
    /// Read-only initial values and changes; each install follows its own surface.
    public static func macEnvironment() -> NativeAppService {
        macEnvironment(center: NSWorkspace.shared.notificationCenter,
                       reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
    }

    static func macEnvironment(center: NotificationCenter, reduceMotion: @escaping @MainActor () -> Bool) -> NativeAppService {
        NativeAppService("macEnvironment", onSurface: { surface in
            Endpoint(listen: { [weak surface] method, _, emit in
                switch method {
                case "effectiveAppearance":
                    guard let surface else { throw NativeServiceError("Native surface closed") }
                    let observer = AppearanceObserver(frame: .zero)
                    observer.setAccessibilityElement(false)
                    observer.emit = emit
                    surface.addSubview(observer)
                    observer.refresh()
                    return { observer.emit = nil; observer.removeFromSuperview() }
                case "reduceMotion":
                    var last: Bool?
                    let refresh: @MainActor () -> Void = {
                        let value = reduceMotion()
                        guard last != value else { return }
                        last = value
                        emit(.value(value))
                    }
                    let token = center.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                   object: nil, queue: .main) { _ in MainActor.assumeIsolated { refresh() } }
                    refresh()
                    return { center.removeObserver(token) }
                default: throw NativeServiceError("Unknown macEnvironment stream: \(method)")
                }
            })
        })
    }

    /// Grants only replacement of plain text on the specified pasteboard. No read/watch API.
    public static func clipboardWrite(pasteboard: NSPasteboard = .general) -> NativeAppService {
        NativeAppService("clipboard") {
            Endpoint(call: { method, input in
                guard method == "writeText" else { throw NativeServiceError("Unknown clipboard method: \(method)") }
                guard let text = input as? String else { throw NativeServiceError("Expected clipboard text") }
                pasteboard.clearContents()
                guard pasteboard.setString(text, forType: .string) else { throw NativeServiceError("Pasteboard rejected text") }
                return NSNull()
            })
        }
    }
}
