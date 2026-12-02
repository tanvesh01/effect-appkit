#if os(macOS)
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class DataTableTests: XCTestCase {
    func testFilteredRecordEditReturnsToTheSameSelectedRow() async throws {
        guard #available(macOS 14.4, *) else { throw XCTSkip("Dynamic table columns require macOS 14.4") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/packed-record-editor.js"), encoding: .utf8))
        defer { runtime.close() }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 350), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: NodeView(node: runtime.root))
        hosting.sizingOptions = []
        window.contentView = hosting
        window.setContentSize(NSSize(width: 480, height: 350))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func wait(_ message: String, _ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(4)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            _ = try XCTUnwrap(condition() ? true : nil, message)
        }
        func table(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            return view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        let host = try XCTUnwrap(window.contentView)
        try await wait("three initial records") { table(in: host)?.numberOfRows == 3 }
        let native = try XCTUnwrap(table(in: host)), surface = try XCTUnwrap(runtime.root.children.first)
        let list = surface.children[0].children, editor = surface.children[1].children[0].children
        list[1].editText("East")
        try await wait("filtered records") { native.numberOfRows == 2 }
        native.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        try await wait("edit enabled for Cedar") { list[2].tableSelection == "3" && !list[3].disabled }
        list[3].press()
        try await wait("sheet edits Cedar") { window.attachedSheet != nil && editor[1].text == "Cedar" }
        editor[1].editText(" ")
        let save = editor[3].children[1]
        try await wait("blank draft blocked") { save.disabled && editor[2].text == "Enter a site name." }
        editor[1].editText("Cedar Ridge")
        try await wait("valid draft") { !save.disabled && editor[2].text.isEmpty }
        save.press()
        try await wait("saved and dismissed") { window.attachedSheet == nil && list[2].tableRows.last?.cells["name"] == "Cedar Ridge" }
        list[1].editText("")
        try await wait("selection follows record after clearing search") { native.numberOfRows == 3 && native.selectedRow == 2 }
        XCTAssertEqual(list[2].tableSelection, "3")
        XCTAssertEqual(list[2].tableRows.map { $0.cells["name"] }, ["Alder", "Birch", "Cedar Ridge"])
    }

    func testSelectedRowFollowsRecordThroughModelSortAndFilter() async throws {
        guard #available(macOS 14.4, *) else { throw XCTSkip("Dynamic TableColumnForEach requires macOS 14.4") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: root.appendingPathComponent("dist/data-layout.js"), encoding: .utf8))
        defer { runtime.close() }
        let controls = try XCTUnwrap(runtime.root.children.first).children
        let node = try XCTUnwrap(controls.first { $0.kind == "table" })
        let search = try XCTUnwrap(controls.first { $0.kind == "textField" })
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentViewController = NSHostingController(rootView: NodeView(node: runtime.root))
        window.orderFront(nil)
        defer { window.close() }
        func findTable(_ view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for subview in view.subviews { if let table = findTable(subview) { return table } }
            return nil
        }
        func settle(_ condition: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(condition(), line: line)
        }
        let content = try XCTUnwrap(window.contentView)
        try await settle { findTable(content)?.numberOfRows == 4 }
        let table = try XCTUnwrap(findTable(content))
        XCTAssertEqual(table.numberOfColumns, 3)
        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        try await settle { node.tableSelection == "ST-208" }
        node.requestTableSort(DataTableSort(column: "elevation", ascending: true))
        try await settle { table.selectedRow == 3 }
        XCTAssertEqual(node.tableRows.map(\.id), ["ST-316", "ST-104", "ST-421", "ST-208"])
        search.editText("north")
        try await settle { table.numberOfRows == 2 && table.selectedRow == -1 }
        XCTAssertEqual(node.tableSelection, "ST-208")
        search.editText("")
        try await settle { table.numberOfRows == 4 && table.selectedRow == 3 }
        XCTAssertEqual(node.tableSelection, "ST-208")
    }
}
#endif
