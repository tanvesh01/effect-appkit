struct RecordBatch: Codable, Equatable {
    struct Row: Codable, Equatable { let id, title: String; let done: Bool }
    let title: String
    let tasks: [Row]
    let revision: Int

    static let rows = (0..<32).map { Row(id: "task-\($0)", title: "Notebook task \($0)", done: $0 % 3 == 0) }
}
