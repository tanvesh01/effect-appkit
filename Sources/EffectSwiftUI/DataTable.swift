import SwiftUI

struct DataTableColumn: Identifiable, Decodable {
    let id: String
    let title: String
}

struct DataTableRow: Identifiable, Decodable {
    let id: String
    let cells: [String: String]
}

// SwiftUI uses the comparator to identify header clicks. It does not own the array's order.
struct DataTableSort: SortComparator, Decodable {
    let column: String
    var ascending: Bool
    var order: SortOrder {
        get { ascending ? .forward : .reverse }
        set { ascending = newValue == .forward }
    }
    func compare(_ lhs: DataTableRow, _ rhs: DataTableRow) -> ComparisonResult {
        let a = lhs.cells[column] ?? "", b = rhs.cells[column] ?? ""
        return ascending ? a.compare(b) : b.compare(a)
    }
}

@available(macOS 14.4, iOS 17.4, *)
struct NodeDataTable: View {
    let node: NativeNode
    // Table applies gestures before asking its bindings. Reflect the pending gesture for one update,
    // then return to the model even when it rejected the gesture and wrote no new prop.
    @State private var pendingSelection: String??
    @State private var pendingSort: DataTableSort?

    var body: some View {
        let selected = pendingSelection ?? node.tableSelection, primarySort = pendingSort ?? node.tableSort
        let selection = Binding<String?>(get: { selected }, set: { id in
            guard id != selected else { return }
            pendingSelection = .some(id)
            node.requestTableSelection(id)
        })
        let sort = Binding<[DataTableSort]>(get: { primarySort.map { [$0] } ?? [] }, set: { order in
            guard let first = order.first, first != primarySort else { return }
            pendingSort = first
            node.requestTableSort(first)
        })
        Table(node.tableRows, selection: selection, sortOrder: sort) {
            TableColumnForEach(node.tableColumns) { column in
                TableColumn(column.title, sortUsing: DataTableSort(column: column.id, ascending: true)) { row in
                    Text(verbatim: row.cells[column.id] ?? "")
                }
            }
        }
        .onChange(of: pendingSelection) { if pendingSelection != nil { pendingSelection = nil } }
        .onChange(of: pendingSort) { if pendingSort != nil { pendingSort = nil } }
    }
}
