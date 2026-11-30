import Foundation

// Compile with Sources/NotebookSync/TripSnapshot.swift. The temporary file is never an App Group file.
@main enum SnapshotCosts {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("trip.json")
        let shared = JSONDecoder()
        print("operation,rows,round,sample,elapsed_ns")
        for size in [1, 128, 1000] {
            let tasks = (0..<size).map { TripSnapshot.Task(id: "t\($0)", title: "Reserve a bunk \($0)", done: $0.isMultiple(of: 3)) }
            let snapshot = TripSnapshot(title: "Shared itinerary", tasks: tasks, revision: size)
            let props = try JSONEncoder().encode(tasks[0])
            for round in 0..<6 {
                if size == 1 {
                    for fresh in (round.isMultiple(of: 2) ? [true, false] : [false, true]) {
                        for sample in -8..<48 {
                            let start = DispatchTime.now().uptimeNanoseconds
                            let value = try (fresh ? JSONDecoder() : shared).decode(TripSnapshot.Task.self, from: props)
                            let elapsed = DispatchTime.now().uptimeNanoseconds - start
                            precondition(value == tasks[0])
                            if sample >= 0 { print("decode-\(fresh ? "fresh" : "reuse"),1,\(round),\(sample),\(elapsed)") }
                        }
                    }
                }
                for sample in -2..<12 {
                    let start = DispatchTime.now().uptimeNanoseconds
                    try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    if sample >= 0 { print("widget-encode-and-write,\(size),\(round),\(sample),\(elapsed)") }
                }
                let saved = try shared.decode(TripSnapshot.self, from: Data(contentsOf: file))
                precondition(saved == snapshot)
            }
        }
    }
}
