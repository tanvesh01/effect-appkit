import AppKit
@testable import EffectAppKit
import XCTest

final class WorkspaceCollectionTests: XCTestCase {
    @MainActor
    private func label(_ table: NSTableView, column: Int = 0, row: Int) throws -> String {
        let cell = try XCTUnwrap(table.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView)
        return try XCTUnwrap(cell.textField).stringValue
    }

    @MainActor
    func testListSelectionCanBeSetBeforeRowsAndUserDispatchCanBeRejected() throws {
        _ = NSApplication.shared
        let list = WorkspaceCollection(kind: "list")
        let table = try XCTUnwrap(list.documentView as? NSTableView)
        XCTAssertNil(table.headerView)
        XCTAssertFalse(table.allowsMultipleSelection)
        var events: [String?] = []
        list.emit = { name, value in
            XCTAssertEqual(name, "select")
            XCTAssertTrue(value is String || value is NSNull)
            events.append(value as? String)
            if value as? String == "b" {
                // The state owner rejects this selection by immediately writing its original key.
                do { _ = try list.setWorkspaceProperty("selection", json: #""a""#) }
                catch { XCTFail("Rejected selection could not be restored: \(error)") }
            }
        }
        defer { list.emit = nil }
        XCTAssertTrue(try list.setWorkspaceProperty("selection", json: #""a""#))
        XCTAssertTrue(try list.setWorkspaceProperty("rows", json: #"[{"id":"a","title":"A"},{"id":"b","title":"B"}]"#))
        XCTAssertEqual(table.selectedRow, 0)
        XCTAssertTrue(events.isEmpty)

        table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
        XCTAssertEqual(events, ["b"])
        XCTAssertEqual(table.selectedRow, 0)
        XCTAssertTrue(try list.setWorkspaceProperty("rows", json: #"[{"id":"b","title":"B"},{"id":"a","title":"A2"}]"#))
        XCTAssertEqual(table.selectedRow, 1)
        XCTAssertTrue(try list.setWorkspaceProperty("rows", json: "null"))
        XCTAssertEqual(table.numberOfRows, 0)
        XCTAssertTrue(try list.setWorkspaceProperty("rows", json: #"[{"id":"a","title":"A3"}]"#))
        XCTAssertEqual(table.selectedRow, 0)
        XCTAssertEqual(events, ["b"])
        table.deselectAll(nil)
        XCTAssertEqual(events, ["b", nil])
    }

    @MainActor
    func testTableRefreshesKeyedCellsAndReusesReorderedColumns() throws {
        _ = NSApplication.shared
        let collection = WorkspaceCollection(kind: "table")
        let table = try XCTUnwrap(collection.documentView as? NSTableView)
        XCTAssertTrue(try collection.setWorkspaceProperty("columns", json: #"[{"id":"title","title":"Name"},{"id":"size","title":"Size","width":120}]"#))
        let size = table.tableColumns[1]
        XCTAssertEqual(size.width, 120)
        XCTAssertTrue(try collection.setWorkspaceProperty("rows", json: #"[{"id":"1","title":"One","cells":{"size":"1 MB"}},{"id":"2","title":"Two"}]"#))
        XCTAssertEqual(try label(table, row: 0), "One")
        XCTAssertEqual(try label(table, column: 1, row: 0), "1 MB")
        XCTAssertEqual(try label(table, column: 1, row: 1), "")
        XCTAssertTrue(try collection.setWorkspaceProperty("columns", json: #"[{"id":"size","title":"Bytes","width":150},{"id":"title","title":"Name"}]"#))
        XCTAssertTrue(size === table.tableColumns[0])
        XCTAssertEqual(size.title, "Bytes")
        XCTAssertEqual(size.width, 150)
        XCTAssertTrue(try collection.setWorkspaceProperty("rows", json: #"[{"id":"2","title":"Two"},{"id":"1","title":"Updated","cells":{"size":"32"}}]"#))
        XCTAssertEqual(try label(table, row: 0), "")
        XCTAssertEqual(try label(table, row: 1), "32")
        XCTAssertEqual(try label(table, column: 1, row: 1), "Updated")
        XCTAssertThrowsError(try collection.setWorkspaceProperty("columns", json: #"[{"id":"size","title":"Bad"},{"id":"size","title":"Duplicate"}]"#))
        XCTAssertEqual(size.title, "Bytes")
        XCTAssertTrue(try collection.setWorkspaceProperty("columns", json: "null"))
        XCTAssertEqual(table.tableColumns.map(\.identifier.rawValue), ["title"])
        XCTAssertFalse(try collection.setWorkspaceProperty("unrelated", json: "null"))
    }

    @MainActor
    func testOutlineRetainsItemsAndExpansionWhenMovingABranch() throws {
        _ = NSApplication.shared
        let collection = WorkspaceCollection(kind: "outline")
        let outline = try XCTUnwrap(collection.documentView as? NSOutlineView)
        XCTAssertTrue(try collection.setWorkspaceProperty("rows", json: #"[{"id":"a","title":"A","children":[{"id":"g","title":"Group","children":[{"id":"x","title":"X"}]}]},{"id":"b","title":"B"}]"#))
        let a = try XCTUnwrap(outline.item(atRow: 0) as? NSObject)
        let b = try XCTUnwrap(outline.item(atRow: 1) as? NSObject)
        outline.expandItem(a)
        let group = try XCTUnwrap(outline.item(atRow: 1) as? NSObject)
        outline.expandItem(group)
        let leaf = try XCTUnwrap(outline.item(atRow: 2) as? NSObject)
        var events: [String?] = []
        collection.emit = { name, value in
            XCTAssertEqual(name, "select")
            events.append(value as? String)
        }
        outline.selectRowIndexes(IndexSet(integer: 2), byExtendingSelection: false)
        XCTAssertEqual(events, ["x"])
        XCTAssertTrue(try collection.setWorkspaceProperty("selection", json: "null"))
        outline.collapseItem(a)
        XCTAssertTrue(try collection.setWorkspaceProperty("rows", json: #"[{"id":"b","title":"B2","children":[{"id":"g","title":"Moved","children":[{"id":"x","title":"X2"}]}]},{"id":"a","title":"A2"}]"#))
        XCTAssertTrue(outline.item(atRow: 0) as? NSObject === b)
        XCTAssertFalse(outline.isItemExpanded(b))
        outline.expandItem(b)
        XCTAssertTrue(outline.isItemExpanded(group))
        XCTAssertTrue(outline.item(atRow: 1) as? NSObject === group)
        XCTAssertTrue(outline.item(atRow: 2) as? NSObject === leaf)
        XCTAssertEqual(try label(outline, row: 2), "X2")
        outline.collapseItem(b)
        XCTAssertTrue(try collection.setWorkspaceProperty("selection", json: #""x""#))
        XCTAssertEqual(outline.selectedRow, 2)
        XCTAssertEqual(events, ["x"])

        XCTAssertThrowsError(try collection.setWorkspaceProperty("rows", json: #"[{"id":"x","title":"Bad"},{"id":"b","title":"B","children":[{"id":"x","title":"Duplicate"}]}]"#))
        XCTAssertEqual(outline.selectedRow, 2)
        XCTAssertEqual(try label(outline, row: 2), "X2")
    }

    @MainActor
    func testScrollingVirtualizesAndRebindsRecycledCells() throws {
        _ = NSApplication.shared
        let list = WorkspaceCollection(kind: "list")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 160), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = list
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let rows = (0..<2000).map { #"{"id":"\#($0)","title":"Row \#($0)"}"# }.joined(separator: ",")
        XCTAssertTrue(try list.setWorkspaceProperty("rows", json: "[\(rows)]"))
        let table = try XCTUnwrap(list.documentView as? NSTableView)
        XCTAssertEqual(table.numberOfRows, 2000)
        // Retain witnesses so the allocator reusing an address cannot masquerade as AppKit reuse.
        var witnesses: [ObjectIdentifier: (NSTableCellView, Int)] = [:]
        var reused = false
        for target in stride(from: 0, to: 1000, by: 20) {
            table.scrollRowToVisible(target)
            window.contentView?.layoutSubtreeIfNeeded()
            window.display()
            let visible = table.rows(in: table.visibleRect)
            XCTAssertGreaterThan(visible.length, 0)
            XCTAssertLessThan(visible.length, 40)
            XCTAssertNil(table.view(atColumn: 0, row: 1999, makeIfNecessary: false))
            for row in visible.location..<NSMaxRange(visible) {
                guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else { continue }
                XCTAssertEqual(cell.textField?.stringValue, "Row \(row)")
                let id = ObjectIdentifier(cell)
                if let old = witnesses[id], old.1 != row { reused = true }
                witnesses[id] = (cell, row)
            }
            if reused { break }
        }
        XCTAssertTrue(reused, "Expected the same native cell to display two distinct records after scrolling")
    }
}
