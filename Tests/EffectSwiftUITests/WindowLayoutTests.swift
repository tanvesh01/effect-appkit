#if os(macOS)
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class WindowLayoutTests: XCTestCase {
    func testCustomBarWinsUntilRemovedAndLastDeclarationRestoresHostTitle() async throws {
        _ = NSApplication.shared
        let dist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("dist")
        for original: NSWindow.TitleVisibility in [.visible, .hidden] {
            for barFirst in [true, false] {
                for removeBarFirst in [true, false] {
                    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 280), styleMask: [.titled], backing: .buffered, defer: false)
                    window.titleVisibility = original
                    window.subtitle = "Host"
                    let bar = try EffectSwiftUIRuntime(script: String(contentsOf: dist.appendingPathComponent("window-title-bar.js"), encoding: .utf8))
                    let subtitle = try EffectSwiftUIRuntime(script: String(contentsOf: dist.appendingPathComponent("window-layout.js"), encoding: .utf8))
                    defer { bar.close(); subtitle.close() }
                    let container = try XCTUnwrap(window.contentView)
                    let barView = NSHostingView(rootView: NodeView(node: bar.root))
                    let subtitleView = NSHostingView(rootView: NodeView(node: subtitle.root))
                    for view in (barFirst ? [barView, subtitleView] : [subtitleView, barView]) {
                        view.frame = container.bounds
                        container.addSubview(view)
                        container.layoutSubtreeIfNeeded()
                        await Task.yield()
                    }
                    let deadline = ContinuousClock.now + .seconds(2)
                    while window.subtitle != "/projects/alder" || window.titlebarAccessoryViewControllers.isEmpty {
                        if ContinuousClock.now >= deadline { break }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    XCTAssertFalse(window.titlebarAccessoryViewControllers.isEmpty)
                    XCTAssertEqual(window.subtitle, "/projects/alder")
                    XCTAssertEqual(window.titleVisibility, .hidden)
                    (removeBarFirst ? barView : subtitleView).removeFromSuperview()
                    XCTAssertEqual(window.titleVisibility, removeBarFirst ? .visible : .hidden)
                    XCTAssertEqual(window.subtitle, removeBarFirst ? "/projects/alder" : "Host")
                    (removeBarFirst ? subtitleView : barView).removeFromSuperview()
                    XCTAssertEqual(window.titleVisibility, original)
                    XCTAssertEqual(window.subtitle, "Host")
                }
            }
        }
    }

    func testWorkspaceUsesOneWindowAndKeepsPaneSelection() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/window-layout.js"), encoding: .utf8))
        defer { runtime.close() }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 280), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.contentViewController = NSHostingController(rootView: NodeView(node: runtime.root).environment(\.accessibilityEnabled, true))
        window.setContentSize(NSSize(width: 720, height: 280))
        window.orderFront(nil)
        defer { window.close() }
        func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
            (view as? T) ?? view?.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        func wait(_ condition: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(condition(), "subtitle=\(window.subtitle), visibility=\(window.titleVisibility.rawValue)", line: line)
        }
        try await wait { window.subtitle == "/projects/alder" && window.titleVisibility == .visible }
        let split = try XCTUnwrap(find(NSSplitView.self, in: window.contentView))
        let list = try XCTUnwrap(find(NSTableView.self, in: window.contentView))
        let panes = split.arrangedSubviews
        XCTAssertEqual(panes.count, 2)
        guard panes.count == 2 else { return }
        list.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        try await wait { window.axTexts.filter { $0 == "Review the December field report" }.count == 2 }
        for width: CGFloat in [420, 180] {
            split.setPosition(width, ofDividerAt: 0)
            try await wait { abs(panes[0].frame.width - width) <= 1 && abs(panes[1].frame.width - (split.bounds.width - width - split.dividerThickness)) <= 1 }
            XCTAssertTrue(find(NSTableView.self, in: window.contentView) === list)
            XCTAssertEqual(list.selectedRow, 1)
        }
        for (button, subtitle) in [("Switch workspace", "/projects/birch"), ("Clear subtitle", "")] {
            let control = try XCTUnwrap(window.axElements.first { $0.accessibilityRole?() == .button && $0.accessibilityLabel?() == button })
            XCTAssertTrue(control.accessibilityPerformPress?() == true)
            try await wait { window.subtitle == subtitle && window.titleVisibility == .visible }
            XCTAssertTrue(find(NSSplitView.self, in: window.contentView) === split)
            XCTAssertEqual(list.selectedRow, 1)
        }
        window.contentViewController = nil
        try await wait { window.titleVisibility == .hidden }
    }
}
#endif
