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
        // A list sends no events and has no list-specific properties in this slice.
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suListen(__suCreate('list', ''), () => {});"))
        for key in ["followBottom", "selection", "accessibilityHint"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('list', ''), '\(key)', 'true');"), key)
        }
        XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('list', ''), 'style', '{\"spacing\":4}');"))
    }

    #if os(macOS)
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
        let host = NSHostingView(rootView: NodeView(node: list))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }

        func findTable(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews { if let table = findTable(in: child) { return table } }
            return nil
        }
        func labels(in view: NSView) -> [String] {
            var found: [String] = []
            // SwiftUI Text is exposed as a static text element whose value is the string.
            func visit(_ element: NSAccessibilityProtocol) {
                if element.accessibilityRole() == .staticText,
                   let value = element.accessibilityValue() as? String ?? element.accessibilityLabel() { found.append(value) }
                for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] { visit(child) }
            }
            visit(view)
            return found
        }

        // Each step's displayed rows, derived from the script above.
        let expected: [[String]] = [["Alpha", "Beta"], ["Alpha", "Gamma", "Beta"], ["Gamma", "Beta"], ["Beta 2", "Gamma"], []]
        var firstTable: NSTableView?
        for (step, titles) in expected.enumerated() {
            if step > 0 { next.press() }
            XCTAssertEqual(list.children.map(\.text), titles, "step \(step)")
            let deadline = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < deadline {
                if let table = findTable(in: host), table.numberOfRows == titles.count, labels(in: host) == titles { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            let table = try XCTUnwrap(findTable(in: host), "step \(step)")
            XCTAssertEqual(table.numberOfRows, titles.count, "step \(step)")
            XCTAssertEqual(labels(in: host), titles, "step \(step)")
            // Row changes update the same native list; they do not replace it.
            if let firstTable { XCTAssertTrue(table === firstTable, "step \(step)") } else { firstTable = table }
        }
    }
    #endif
}
