struct RecordBatch: Codable, Equatable {
    struct Row: Codable, Equatable { let id, title: String; let done: Bool }
    let title: String
    let tasks: [Row]
    let revision: Int

    static let rows = (0..<32).map { Row(id: "task-\($0)", title: "Notebook task \($0)", done: $0 % 3 == 0) }
}

struct PickerEvent: Encodable { let step: Int }

struct SelectionEdit: Encodable {
    struct Document: Encodable { let id: String; let revision: Int }
    struct Selection: Encodable { let anchor, head: Int }
    let document: Document
    let selection: Selection
    let replacement: String

    init(revision: Int) {
        document = Document(id: "trip-notes", revision: revision)
        selection = Selection(anchor: 12, head: 12 + revision)
        replacement = "東京行き 🚄"
    }
}

