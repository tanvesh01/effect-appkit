#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class AccessibilityHintTests: XCTestCase {
    func testButtonHintUpdatesAndRestoresHostHintWithoutRemounting() async throws {
        struct MountProbe: NSViewRepresentable {
            let didMount: () -> Void
            func makeNSView(context: Context) -> NSView { didMount(); return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        struct HostStyle: PrimitiveButtonStyle {
            let didMount: () -> Void
            func makeBody(configuration: Configuration) -> some View {
                Button(configuration).buttonStyle(.bordered)
                    .background { MountProbe(didMount: didMount).accessibilityHidden(true) }
                    .accessibilityHint("Host hint")
            }
        }

        let runtime = try EffectSwiftUIRuntime(script: """
            const action = __suCreate('button', 'Details'); __suInsert(__suRoot, action, null);
            const hints = ['Shows details', 'Shows 50%', ''];
            __suListen(action, () => __suSet(action, 'accessibilityHint', hints.shift()));
            """)
        defer { runtime.close() }
        let action = try XCTUnwrap(runtime.root.children.first)
        _ = NSApplication.shared
        let enhanced = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        let previous = NSApp.accessibilityAttributeValue(enhanced) as? Bool ?? false
        NSApp.accessibilitySetValue(true, forAttribute: enhanced)
        defer { NSApp.accessibilitySetValue(previous, forAttribute: enhanced) }
        var mounts = 0
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: NodeView(node: action).buttonStyle(HostStyle { mounts += 1 })
            .environment(\.accessibilityEnabled, true))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        // Read the actual button's AXHelp, not the renderer node or its wrapper.
        func buttonHelp(_ element: AnyObject) -> String? {
            if element.accessibilityRole?() == .button { return element.accessibilityHelp?() }
            for child in element.accessibilityChildren?() ?? [] {
                if let help = buttonHelp(child as AnyObject) { return help }
            }
            return nil
        }
        for (step, expected) in ["Host hint", "Shows details", "Shows 50%", "Host hint"].enumerated() {
            if step > 0 { action.press() }
            let deadline = ContinuousClock.now + .seconds(2)
            while buttonHelp(window) != expected, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertEqual(buttonHelp(window), expected)
            XCTAssertEqual(mounts, 1)
        }
    }
}
#endif
