#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

private struct PageProbe: View {
    let name: String
    let appeared: (String, UUID, DismissAction) -> Void
    @State private var identity = UUID()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Text(verbatim: name).onAppear { appeared(name, identity, dismiss) }
    }
}

@MainActor
final class NavigationStackTests: XCTestCase {
    func testModelNavigationAndNativeDismissReturnToTheSameRoot() async throws {
        var visible = "", identity: UUID?, dismiss: DismissAction?
        let probe = NativeViewRegistration(name: "PageProbe") { (name: String, _: @escaping @MainActor (Bool) -> Void) in
            PageProbe(name: name) { visible = $0; identity = $1; dismiss = $2 }
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const stack = __suCreate('navigationStack', ''), step = __suCreate('button', ''), count = __suCreate('label', '0');
            __suInsert(__suRoot, stack, null); __suInsert(__suRoot, step, null); __suInsert(__suRoot, count, null);
            function page(name) {
                const p = __suCreate('custom:PageProbe', ''); __suSet(p, 'props', JSON.stringify(name)); __suInsert(stack, p, null); return p;
            }
            page('Root'); let detail, calls = 0;
            function push() { detail = page('Detail'); __suSet(stack, 'path', '["detail"]'); }
            function pop() { __suSet(stack, 'path', '[]'); __suRemove(detail); }
            const steps = [push, pop, push]; __suListen(step, () => steps.shift()());
            __suListen(stack, rest => {
                if (!Array.isArray(rest) || rest.length !== 0) throw new Error('Unexpected Back path');
                __suSet(count, 'value', String(++calls)); pop();
            });
            """, registrations: [probe])
        defer { runtime.close() }
        let stack = runtime.root.children[0], step = runtime.root.children[1], count = runtime.root.children[2]
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentViewController = NSHostingController(rootView: NodeView(node: stack))
        window.orderFront(nil)
        defer { window.close() }
        func settle(_ page: String, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while visible != page, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertEqual(visible, page, line: line)
        }
        try await settle("Root")
        let rootIdentity = try XCTUnwrap(identity)
        step.press(); try await settle("Detail")
        // Only the binding proposal is observable. These are not simulated gestures.
        stack.requestBack(from: ["detail"], to: ["detail"])
        stack.requestBack(from: ["old"], to: [])
        XCTAssertEqual(stack.navigationPath, ["detail"])
        step.press(); try await settle("Root")
        XCTAssertEqual(identity, rootIdentity)
        XCTAssertEqual(count.text, "0")
        step.press(); try await settle("Detail")
        let detailDismiss = try XCTUnwrap(dismiss)
        detailDismiss(); try await settle("Root")
        XCTAssertEqual(count.text, "1")
        XCTAssertEqual(stack.navigationPath, [])
        XCTAssertEqual(identity, rootIdentity)
    }
}
#endif
