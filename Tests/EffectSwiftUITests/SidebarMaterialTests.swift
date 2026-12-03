#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class SidebarMaterialTests: XCTestCase {
    private func effectViews(in view: NSView) -> [NSVisualEffectView] {
        ((view as? NSVisualEffectView).map { [$0] } ?? []) + view.subviews.flatMap(effectViews)
    }

    private func show(_ view: some View) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    func testOnePaneGetsBehindWindowSidebarMaterial() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const row = __suCreate('row', ''), pane = __suCreate('custom:EffectSwiftUI.SidebarMaterial', '');
            const sidebar = __suCreate('stack', ''), chat = __suCreate('stack', '');
            __suSet(row, 'style', '{"spacing":0}');
            __suSet(pane, 'props', '{}');
            __suSet(sidebar, 'style', '{"width":212,"maxHeight":"fill"}');
            __suSet(chat, 'style', '{"maxWidth":"fill","maxHeight":"fill"}');
            __suInsert(sidebar, __suCreate('label', 'Conversations'), null);
            __suInsert(chat, __suCreate('label', 'Chat'), null);
            __suInsert(pane, sidebar, null); __suInsert(row, pane, null); __suInsert(row, chat, null);
            __suInsert(__suRoot, row, null);
            """)
        let window = show(NodeView(node: runtime.root))
        defer { window.close(); runtime.close() }
        let content = try XCTUnwrap(window.contentView)
        // SwiftUI's accessibilityReduceTransparency is read-only and follows this host setting. GitHub's macOS
        // runner images turn it on, so there the public path must draw the opaque fallback instead.
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else {
            try await Task.sleep(for: .milliseconds(200))
            content.layoutSubtreeIfNeeded()
            XCTAssertTrue(effectViews(in: content).isEmpty)
            return
        }
        let deadline = ContinuousClock.now + .seconds(2)
        while effectViews(in: content).isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        content.layoutSubtreeIfNeeded()
        let views = effectViews(in: content)
        XCTAssertEqual(views.count, 1)
        let effect = try XCTUnwrap(views.first)
        XCTAssertEqual(effect.material, .sidebar)
        XCTAssertEqual(effect.blendingMode, .behindWindow)
        // Only the 212-point pane, at full height; the chat column has no material.
        let frame = effect.convert(effect.bounds, to: content)
        XCTAssertEqual(frame.width, 212, accuracy: 0.5)
        XCTAssertEqual(frame.minX, 0, accuracy: 0.5)
        XCTAssertEqual(frame.height, content.bounds.height, accuracy: 0.5)
    }

    /// The same material on every host, whatever its Reduce Transparency setting.
    func testTransparentFillIsBehindWindowSidebarMaterial() async throws {
        let window = show(SidebarMaterialFill(opaque: false).frame(width: 212, height: 300))
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        let deadline = ContinuousClock.now + .seconds(2)
        while effectViews(in: content).isEmpty, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        content.layoutSubtreeIfNeeded()
        let views = effectViews(in: content)
        XCTAssertEqual(views.count, 1)
        let effect = try XCTUnwrap(views.first)
        XCTAssertEqual(effect.material, .sidebar)
        XCTAssertEqual(effect.blendingMode, .behindWindow)
        XCTAssertEqual(effect.state, .followsWindowActiveState)
        XCTAssertEqual(effect.bounds.width, 212, accuracy: 0.5)
    }

    func testReduceTransparencyFillIsOpaqueWithoutAnEffectView() async throws {
        let window = show(SidebarMaterialFill(opaque: true).frame(width: 212, height: 300))
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        try await Task.sleep(for: .milliseconds(100))
        content.layoutSubtreeIfNeeded()
        XCTAssertTrue(effectViews(in: content).isEmpty)
    }
}
#endif
