import SwiftUI
import XCTest
@testable import EffectSwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

private struct SheetProbe: View {
    @Environment(\.dismiss) private var dismiss
    let changed: (DismissAction?) -> Void

    var body: some View {
        Text("Sheet child").padding()
            .onAppear { changed(dismiss) }.onDisappear { changed(nil) }
    }
}

@MainActor
final class SheetTests: XCTestCase {
    func testNativeAndModelDismissalAndSurfaceTeardown() async throws {
        var dismiss: DismissAction?
        let probe = NativeViewRegistration(name: "Probe") { (_: Bool, _: @escaping @MainActor (Bool) -> Void) in
            SheetProbe { dismiss = $0 }
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const stack = __suCreate('zStack', ''), sheet = __suCreate('sheet', ''), count = __suCreate('text', '0');
            const child = __suCreate('custom:Probe', ''); __suSet(child, 'props', 'true');
            __suInsert(sheet, child, null); __suInsert(stack, sheet, null); __suInsert(__suRoot, stack, null);
            __suInsert(__suRoot, count, null);
            for (const value of ['true', 'false']) {
                const button = __suCreate('button', value); __suInsert(__suRoot, button, null);
                __suListen(button, () => __suSet(sheet, 'isPresented', value));
            }
            let n = 0;
            __suListen(sheet, () => { __suSet(count, 'value', String(++n)); __suSet(sheet, 'isPresented', 'false'); });
            """, registrations: [probe])
        defer { runtime.close() }
        let root = NodeView(node: runtime.root)
        #if os(macOS)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.orderFront(nil)
        defer { window.close() }
        #else
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            throw XCTSkip("Sheet presentation needs a hosted window scene")
        }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: root)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        #endif

        func wait(_ predicate: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(4)
            while !predicate(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(predicate(), line: line)
        }
        let count = runtime.root.children[1], open = runtime.root.children[2], close = runtime.root.children[3]
        XCTAssertNil(dismiss)
        open.press()
        try await wait { dismiss != nil }
        try XCTUnwrap(dismiss)() // Native dismiss action from within the presented content.
        try await wait { dismiss == nil && count.text == "1" }
        open.press()
        try await wait { dismiss != nil }
        close.press()
        try await wait { dismiss == nil && count.text == "2" }
        open.press()
        try await wait { dismiss != nil }
        runtime.close()
        try await wait { dismiss == nil }
        XCTAssertEqual(count.text, "2")
    }
}
