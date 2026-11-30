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

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        title = try fields.decode(String.self, forKey: .title)
        tasks = try fields.decode([Task].self, forKey: .tasks)
        revision = fields.contains(.revision) ? try fields.decode(Int.self, forKey: .revision) : 0
    }
}
