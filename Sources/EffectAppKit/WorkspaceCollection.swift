import AppKit

@MainActor
final class WorkspaceCollection: NSScrollView, WorkspaceEventSource, WorkspaceProperties,
    NSTableViewDataSource, NSTableViewDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private struct Column: Decodable {
        let id, title: String
        let width: CGFloat?
    }

    private struct RowInput: Decodable {
        let id, title: String
        let cells: [String: String]?
        let children: [RowInput]?
    }

    // NSOutlineView identifies items by object identity, not their row indexes.
    private final class Row: NSObject {
        let id: String
        var title = ""
        var cells: [String: String]?
        var children: [Row] = []
        weak var parent: Row?
        var index = 0
        var expanded = false

        init(id: String) { self.id = id }
    }

    var emit: ((String, Any) -> Void)?
    private let table: NSTableView
    private var outline: NSOutlineView? { table as? NSOutlineView }
    private var roots: [Row] = []
    private var byID: [String: Row] = [:]
    private var titleColumnID = "title"
    private var selectedID: String?
    private var applying = false
    private static let cellID = NSUserInterfaceItemIdentifier("WorkspaceCollectionCell")

    init(kind: String) {
        table = kind == "outline" ? NSOutlineView() : NSTableView()
        super.init(frame: .zero)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.allowsColumnReordering = false
        table.usesAlternatingRowBackgroundColors = kind == "table"
        table.autoresizingMask = [.width]
        if kind != "table" {
            table.headerView = nil
            table.backgroundColor = .clear
            drawsBackground = false
        }
        if let outline {
            outline.dataSource = self
            outline.delegate = self
        } else {
            table.dataSource = self
            table.delegate = self
        }
        installColumns([])
        documentView = table
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func setWorkspaceProperty(_ key: String, json: String) throws -> Bool {
        guard key == "rows" || key == "columns" || key == "selection" else { return false }
        let data = Data(json.utf8)
        let decoder = JSONDecoder()
        applying = true
        defer { applying = false }
        do {
            switch key {
            case "rows":
                try replaceRows(decoder.decode([RowInput]?.self, from: data) ?? [])
            case "columns":
                let columns = try decoder.decode([Column]?.self, from: data) ?? []
                var ids: Set<String> = []
                for column in columns {
                    guard ids.insert(column.id).inserted else { throw WorkspaceError("Duplicate column id: \(column.id)") }
                    if let width = column.width, !width.isFinite || width <= 0 {
                        throw WorkspaceError("Column \(column.id) must have a finite positive width")
                    }
                }
                installColumns(columns)
            default:
                selectedID = try decoder.decode(String?.self, from: data)
            }
        } catch let error as DecodingError {
            throw WorkspaceError("Invalid collection \(key): \(error)")
        }
        if key != "selection" {
            table.reloadData()
            if let outline { restoreExpansion(roots, in: outline) }
        }
        applySelection()
        return true
    }

    private func installColumns(_ input: [Column]) {
        let columns = input.isEmpty ? [Column(id: "title", title: "Title", width: nil)] : input
        let ids = Set(columns.map(\.id))
        titleColumnID = ids.contains("title") ? "title" : columns[0].id
        for column in table.tableColumns where !ids.contains(column.identifier.rawValue) {
            table.removeTableColumn(column)
        }
        for (index, spec) in columns.enumerated() {
            let id = NSUserInterfaceItemIdentifier(spec.id)
            let column: NSTableColumn
            let previous = table.column(withIdentifier: id)
            if previous < 0 {
                column = NSTableColumn(identifier: id)
                column.isEditable = false
                table.addTableColumn(column)
            } else {
                column = table.tableColumns[previous]
            }
            let current = previous < 0 ? table.numberOfColumns - 1 : previous
            if current != index { table.moveColumn(current, toColumn: index) }
            column.title = spec.title
            column.resizingMask = spec.width == nil ? [.autoresizingMask, .userResizingMask] : [.userResizingMask]
            if let width = spec.width { column.width = width }
        }
        outline?.outlineTableColumn = table.tableColumns.first
    }

    private func replaceRows(_ input: [RowInput]) throws {
        let hierarchical = outline != nil
        // Validate the entire update before changing a live item, including cross-branch duplicates.
        var next: [String: Row] = [:]
        next.reserveCapacity(input.count)
        func index(_ specs: [RowInput]) throws {
            for spec in specs {
                guard next[spec.id] == nil else { throw WorkspaceError("Duplicate row id: \(spec.id)") }
                next[spec.id] = byID[spec.id] ?? Row(id: spec.id)
                if hierarchical, let children = spec.children { try index(children) }
            }
        }
        try index(input)
        func link(_ specs: [RowInput], parent: Row?) -> [Row] {
            specs.enumerated().map { index, spec in
                let row = next[spec.id]!
                row.title = spec.title
                row.cells = spec.cells
                row.parent = parent
                row.index = index
                if hierarchical, let children = spec.children { row.children = link(children, parent: row) }
                else { row.children = [] }
                if row.children.isEmpty { row.expanded = false }
                return row
            }
        }
        roots = link(input, parent: nil)
        byID = next
    }

    private func restoreExpansion(_ children: [Row], in outline: NSOutlineView) {
        for child in children where child.expanded {
            if !outline.isItemExpanded(child) { outline.expandItem(child) }
            restoreExpansion(child.children, in: outline)
        }
    }

    private func applySelection() {
        guard let selectedID, let row = byID[selectedID] else {
            if table.selectedRow >= 0 { table.deselectAll(nil) }
            return
        }
        let index: Int
        if let outline {
            func reveal(_ parent: Row?) {
                guard let parent else { return }
                reveal(parent.parent)
                if !outline.isItemExpanded(parent) { outline.expandItem(parent) }
                parent.expanded = true
            }
            reveal(row.parent)
            index = outline.row(forItem: row)
        } else {
            index = row.index
        }
        if index >= 0, table.selectedRow != index {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
    }

    private func selectionChanged() {
        guard !applying else { return }
        let index = table.selectedRow
        let id: String?
        if index < 0 { id = nil }
        else if let outline { id = (outline.item(atRow: index) as? Row)?.id }
        else { id = roots[index].id }
        guard id != selectedID else { return }
        selectedID = id // Set before dispatch: a synchronous controlled write may reject the edit.
        emit?("select", id.map { $0 as Any } ?? NSNull())
    }

    func tableViewSelectionDidChange(_ notification: Notification) { selectionChanged() }
    func outlineViewSelectionDidChange(_ notification: Notification) { selectionChanged() }

    private var collapsing: Row?

    func outlineViewItemWillCollapse(_ notification: Notification) {
        if !applying, collapsing == nil { collapsing = notification.userInfo?["NSObject"] as? Row }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !applying, let row = notification.userInfo?["NSObject"] as? Row, let outline else { return }
        row.expanded = true
        applying = true
        restoreExpansion(row.children, in: outline)
        applying = false
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !applying, let row = notification.userInfo?["NSObject"] as? Row else { return }
        // AppKit also announces collapsed descendants when a parent folds.
        // Keep their own disclosure choices for reopening or keyed reparenting.
        if collapsing === row { row.expanded = false; collapsing = nil }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { roots.count }
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Row)?.children.count ?? roots.count
    }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? Row)?.children ?? roots)[index]
    }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? Row)?.children.isEmpty == false
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        cell(for: roots[row], column: tableColumn)
    }
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let row = item as? Row else { return nil }
        return cell(for: row, column: tableColumn)
    }

    private func cell(for row: Row, column: NSTableColumn?) -> NSTableCellView? {
        guard let column else { return nil }
        let cell: NSTableCellView
        if let reused = table.makeView(withIdentifier: Self.cellID, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            cell = NSTableCellView()
            cell.identifier = Self.cellID
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
        }
        let key = column.identifier.rawValue
        cell.textField?.stringValue = row.cells?[key] ?? (key == titleColumnID ? row.title : "")
        return cell
    }
}
