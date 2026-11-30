import Foundation

let args = CommandLine.arguments
let (count, warmup) = (Int(args[3])!, Int(args[4])!)
let probe = args[5]
let verify = probe == "verify"
let steps = verify ? [3, 5, 1, 17] : [3, 5]

@MainActor
func run<Event: Encodable>(
    _ events: [Event], deltas: [Int], initial: Int = 0, updatesPerEvent: Int = 1, rows: [[String]]? = nil
) throws {
    let encoder = JSONEncoder()
    let workflow = rows != nil
    let expected = verify && !workflow ? String(decoding: try encoder.encode(events), as: UTF8.self) : "undefined"
    let expectedRows = verify && workflow ? String(decoding: try encoder.encode(rows), as: UTF8.self) : "undefined"
    // Keep JSONEncoder out of the measurement: it runs the same Swift code for both engines.
    let inputs = try events.map { [UInt8](try encoder.encode($0)) + [0] }
    let configuration = """
        globalThis.handlerProbe=\(probe == "handler");
        globalThis.expectedEvents=\(expected);
        globalThis.expectedRows=\(expectedRows);
        globalThis.benchWorkflow='\(workflow ? args[2] : "")';
        """
    let sampleCount = verify ? events.count : count
    #if NATIVE_WORKFLOWS
    let samples = try measureNative(events, models: deltas, initial: initial, updatesPerEvent: updatesPerEvent,
        expectedRows: verify ? rows : nil, configuration: configuration, bundle: args[1],
        count: sampleCount, warmup: warmup, verifyKeys: args[2] == "task-sort")
    #else
    bench_open(args[1], configuration, Int32(initial))
    defer { bench_close() }
    var model = initial
    var samples: [BenchSample] = []
    samples.reserveCapacity(sampleCount)
    for i in 0..<(sampleCount + warmup) {
        let j = i % inputs.count
        model = workflow ? deltas[j] : model + deltas[j]
        let sample = inputs[j].withUnsafeBufferPointer {
            bench_emit($0.baseAddress!, $0.count - 1, Int32((i + 1) * updatesPerEvent), Int32(model))
        }
        if i >= warmup { samples.append(sample) }
    }
    #endif
    for (i, sample) in samples.enumerated() {
        let bytes = inputs[(i + warmup) % inputs.count].count - 1
        print("\(workflow ? "update" : probe),\(i),1,\(sample.entry),\(bytes)")
        if workflow { print("commit,\(i),1,\(sample.commit),\(bytes)") }
    }
}

let taskNames = ["Rail reservation", "Hotel booking", "Hike packing", "Museum ticket"]
let taskTitles = (0..<128).map { "\(taskNames[$0 % 4]) \($0)" }

try MainActor.assumeIsolated {
switch args[2] {
case "scalar": try run(steps, deltas: steps)
case "picker": try run(steps.map(PickerEvent.init), deltas: steps)
case "text":
    var edits = ["Café ☕️ — 次の停車駅は東京", "Café ☕️ — 次の停車駅は東京です 🚄"]
    if verify { edits += ["e\u{301}", "東京\n\"a\u{0}b\""] }
    try run(edits, deltas: edits.map { $0.utf16.count })
case "nested":
    let edits = steps.map(SelectionEdit.init)
    try run(edits, deltas: edits.map { $0.document.id.utf16.count + $0.document.revision +
        abs($0.selection.head - $0.selection.anchor) + $0.replacement.utf16.count })
case "numbers":
    let readings = steps.map { start in (0..<64).map { start + $0 - 16 } }
    try run(readings, deltas: readings.map { $0.reduce(0, +) })
case "records":
    let rows = RecordBatch.rows, title = "Travel notebook"
    let offset = rows.reduce(title.utf16.count) { $0 + $1.id.utf16.count + $1.title.utf16.count + Int($1.done ? 1 : 0) }
    var events = [3, 5].map { RecordBatch(title: title, tasks: rows, revision: $0) }
    var deltas = [3, 5].map { $0 + offset }
    if verify {
        events += [.init(title: "", tasks: [], revision: -1),
                   .init(title: "🚄", tasks: [.init(id: "a\u{0}b", title: "東京\n\"", done: true)], revision: 0)]
        deltas += [-1, 10]
    }
    try run(events, deltas: deltas)
case "task-search":
    struct Search: Encodable { let _tag = "Search"; let query: String }
    let queries = ["r", "ra", "rai", "rail", "rail reservation 1", "rail reservation 12", "rail reservation 120",
                   "rail reservation 1200", "rail reservation 120", "rail reservation 12", "rail", ""]
    let visible = queries.map { query in taskTitles.filter { $0.lowercased().contains(query) || query.isEmpty } }
    try run(queries.map(Search.init), deltas: visible.map(\.count), initial: taskTitles.count, rows: visible)
case "task-sort":
    struct Toggle: Encodable { let _tag = "Toggle"; let id: Int; let done: Bool }
    let ids = [8, 31, 77, 110]
    let events = ids.map { Toggle(id: $0, done: true) } + ids.map { Toggle(id: $0, done: false) }
    var done: Set<Int> = []
    var counts: [Int] = []
    let visible = events.map { event in
        if event.done { done.insert(event.id) } else { done.remove(event.id) }
        counts.append(done.count)
        return taskTitles.indices.filter { !done.contains($0) }.map { taskTitles[$0] } +
            done.sorted().map { "\(taskTitles[$0]) — done" }
    }
    try run(events, deltas: counts, rows: visible)
case "form-save":
    struct Save: Encodable { let _tag = "Save"; let title: String; let body: String }
    let events = [
        Save(title: "Rail tickets", body: "  Pick up the evening train tickets at Zürich HB.  "),
        Save(title: "Hotel booking", body: "\nAsk for late check-in and keep the reservation number in the app.\n"),
        Save(title: "Trail detour", body: "  Bring a headlamp and check the route after breakfast. 東京 🚄  ")
    ]
    let saved = events.map { $0.body.trimmingCharacters(in: .whitespacesAndNewlines) }
    let visible = zip(events, saved).flatMap { draft, body in [["Saving: \(draft.title)", draft.body], ["Saved: \(draft.title)", body]] }
    try run(events, deltas: saved.map { $0.utf16.count }, updatesPerEvent: 2, rows: visible)
default: fatalError("Unknown event shape: \(args[2])")
}
}
