public struct TripSnapshot: Codable, Equatable, Sendable {
    public struct Task: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public let title: String
        public let done: Bool

        public init(id: String, title: String, done: Bool) {
            self.id = id
            self.title = title
            self.done = done
        }

        fileprivate enum CodingKeys: String, CodingKey { case id, title, done }

        public func encode(to encoder: Encoder) throws {
            var fields = encoder.container(keyedBy: CodingKeys.self)
            try encode(into: &fields)
        }

        fileprivate func encode(into fields: inout KeyedEncodingContainer<CodingKeys>) throws {
            try fields.encode(id, forKey: .id)
            try fields.encode(title, forKey: .title)
            try fields.encode(done, forKey: .done)
        }
    }

    public let title: String
    public let tasks: [Task]
    public let revision: Int
    public var completed: Int { tasks.reduce(0) { $0 + ($1.done ? 1 : 0) } }

    public init(title: String, tasks: [Task], revision: Int = 0) {
        self.title = title
        self.tasks = tasks
        self.revision = revision
    }

    private enum CodingKeys: String, CodingKey { case title, tasks, revision }

    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(title, forKey: .title)
        try fields.encode(revision, forKey: .revision)
        // Write rows into the array's containers instead of boxing each task as a separate Encodable.
        var rows = fields.nestedUnkeyedContainer(forKey: .tasks)
        for task in tasks {
            var row = rows.nestedContainer(keyedBy: Task.CodingKeys.self)
            try task.encode(into: &row)
        }
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        title = try fields.decode(String.self, forKey: .title)
        tasks = try fields.decode([Task].self, forKey: .tasks)
        revision = fields.contains(.revision) ? try fields.decode(Int.self, forKey: .revision) : 0
    }
}
