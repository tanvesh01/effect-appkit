#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class ListTests: XCTestCase {
    func testBridgeAcceptsRowsOnlyInList() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), row = __suCreate('label', 'Alpha');
            __suInsert(__suRoot, list, null); __suInsert(list, row, null);
            __suInsert(list, __suCreate('text', 'Beta'), null);
            """)
        defer { runtime.close() }
        let list = try XCTUnwrap(runtime.root.children.first)
        XCTAssertEqual(list.kind, "list")
        XCTAssertEqual(list.children.map(\.text), ["Alpha", "Beta"])
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('list', ''), 'rowIDs', '[\"a\",\"a\"]');"))
        for key in ["followBottom", "accessibilityHint"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('list', ''), '\(key)', 'true');"), key)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('list', ''), 'style', '{\"spacing\":4}');"))
    }

    #if os(macOS)
    func testNativeSelectionFollowsKeyedEffectRows() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/keyed-list.js"), encoding: .utf8))
        defer { runtime.close() }
        let stack = try XCTUnwrap(runtime.root.children.first), list = try XCTUnwrap(stack.children.first { $0.kind == "list" })
        let cedar = try XCTUnwrap(list.children.first), buttons = try XCTUnwrap(stack.children.last).children
        let grid = try XCTUnwrap(stack.children.first), count = try XCTUnwrap(grid.children.last?.children.last)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: NodeView(node: stack))
        window.setContentSize(NSSize(width: 360, height: 320))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func table(_ view: NSView) -> NSTableView? {
            (view as? NSTableView) ?? view.subviews.lazy.compactMap(table).first
        }
        func wait(_ condition: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(condition(), line: line)
        }
        let host = try XCTUnwrap(window.contentView)
        try await wait { table(host)?.numberOfRows == 3 }
        let native = try XCTUnwrap(table(host))
        native.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        try await wait { list.rowSelection == "Cedar" && count.text == "1" }
        buttons[0].press()
        try await wait { native.selectedRow == 2 && list.children.last === cedar }
        buttons[2].press()
        try await wait { native.numberOfRows == 2 && native.selectedRow == -1 }
        buttons[2].press()
        try await wait { native.numberOfRows == 3 && native.selectedRow == 2 }
        XCTAssertEqual(count.text, "1", "Model writes must not echo selection events")
        native.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        try await wait { count.text == "2" && native.selectedRow == 2 } // Effect rejected Birch.
        native.deselectAll(nil)
        try await wait { list.rowSelection == nil && count.text == "3" }
    }

    func testOneNativeListDisplaysInsertedRemovedAndRenamedRows() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const list = __suCreate('list', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, list, null); __suInsert(__suRoot, next, null);
            const rows = {};
            const add = (id, title, before) => { rows[id] = __suCreate('label', title); __suInsert(list, rows[id], before ? rows[before] : null); };
            add('a', 'Alpha'); add('b', 'Beta');
            const steps = [
              () => add('c', 'Gamma', 'b'),
              () => __suRemove(rows.a),
              () => { __suSet(rows.b, 'value', 'Beta 2'); __suInsert(list, rows.b, rows.c); },
              () => { __suRemove(rows.b); __suRemove(rows.c); }
            ];
            __suListen(next, () => steps.shift()());
            """)
        defer { runtime.close() }
        let list = try XCTUnwrap(runtime.root.children.first)
        let next = try XCTUnwrap(runtime.root.children.last)

        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 320),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: NodeView(node: list).environment(\.accessibilityEnabled, true))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func findTable(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews { if let table = findTable(in: child) { return table } }
            return nil
        }

        // Each step's displayed rows, derived from the script above.
        let expected: [[String]] = [["Alpha", "Beta"], ["Alpha", "Gamma", "Beta"], ["Gamma", "Beta"], ["Beta 2", "Gamma"], []]
        var firstTable: NSTableView?
        for (step, titles) in expected.enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(list.children.map(\.text), titles, "step \(step)")
            let deadline = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < deadline {
                if let table = findTable(in: host), table.numberOfRows == titles.count, window.axTexts == titles { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let table = try XCTUnwrap(findTable(in: host), "step \(step)")
            XCTAssertEqual(table.numberOfRows, titles.count, "step \(step)")
            XCTAssertEqual(window.axTexts, titles, "step \(step)")
            // Row changes update the same native list; they do not replace it.
            if let firstTable { XCTAssertTrue(table === firstTable, "step \(step)") } else { firstTable = table }
        }
    }
    #endif
}
