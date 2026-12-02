#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class ProgressViewTests: XCTestCase {
    func testBridgeRejectsInvalidProgressWrites() throws {
        let cases = [
            ("value", "-1"), ("value", "nan"), ("value", "inf"), ("value", "half"),
            ("total", "0"), ("total", "-0"), ("total", "-1"), ("total", "inf"), ("total", ""),
            ("focused", "true"), ("checked", "true"), ("accessibilityLabel", "Copying")
        ]
        for (key, value) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('progress', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('progress', ''), () => {});"))
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
            __suInsert(__suCreate('progress', ''), __suCreate('text', '50%'), null);
            """))
    }

    #if os(macOS)
    func testOneProgressViewFollowsIndeterminateAndValueTotalWrites() async throws {
        struct MountProbe: NSViewRepresentable {
            let didMount: () -> Void
            func makeNSView(context: Context) -> NSView { didMount(); return NSView() }
            func updateNSView(_ view: NSView, context: Context) {}
        }
        // Reports what the stock ProgressView passes to its style, then draws the stock view.
        struct ProbeStyle: ProgressViewStyle {
            let didRender: (Double?) -> Void
            let didMount: () -> Void
            func makeBody(configuration: Configuration) -> some View {
                didRender(configuration.fractionCompleted)
                return ProgressView(configuration)
                    .background { MountProbe(didMount: didMount).accessibilityHidden(true) }
            }
        }

        let runtime = try EffectSwiftUIRuntime(script: """
            const progress = __suCreate('progress', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, progress, null); __suInsert(__suRoot, next, null);
            __suSet(progress, 'title', 'Copying'); __suSet(progress, 'value', '');
            const steps = [[['value', '1'], ['total', '4']], [['value', '3']], [['value', '6']],
              [['total', '12']], [['value', '']], [['title', '']], [['value', '0']]];
            __suListen(next, () => { for (const [key, value] of steps.shift()) __suSet(progress, key, value); });
            """)
        defer { runtime.close() }
        let progress = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)
        XCTAssertEqual(progress.kind, "progress")
        XCTAssertNil(progress.progress)
        XCTAssertEqual(progress.total, 1)

        _ = NSApplication.shared
        var mounts = 0
        var fraction: Double?? = .none
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: NodeView(node: progress)
            .progressViewStyle(ProbeStyle(didRender: { fraction = .some($0) }, didMount: { mounts += 1 })))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        // A value above total is passed through; SwiftUI documents that it pins it to total.
        let expected: [(value: Double?, total: Double, title: String, fraction: Double?)] = [
            (nil, 1, "Copying", nil), (1, 4, "Copying", 0.25), (3, 4, "Copying", 0.75), (6, 4, "Copying", 1),
            (6, 12, "Copying", 0.5), (nil, 12, "Copying", nil), (nil, 12, "", nil), (0, 12, "", 0)
        ]
        for (step, state) in expected.enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(progress.progress, state.value, "step \(step)")
            XCTAssertEqual(progress.total, state.total, "step \(step)")
            XCTAssertEqual(progress.text, state.title, "step \(step)")
            let deadline = ContinuousClock.now + .seconds(2)
            while fraction != .some(state.fraction), ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTAssertEqual(fraction, .some(state.fraction), "step \(step)")
            XCTAssertEqual(mounts, 1, "step \(step)")
        }
    }
    #endif
}
