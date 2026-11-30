import Foundation
import JavaScriptCore
import SwiftUI
#if FORMAT_BENCH
@testable import EffectSwiftUI
#endif

struct PickerEvent: Encodable { let step: Int }

@inline(__always) func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
@MainActor enum Probe {
    static var entry: UInt64 = 0, commit: UInt64 = 0
    static var entries = 0, commits = 0, updates = 0
}
struct ProbeProps: Decodable {
    init(from decoder: Decoder) throws {
        // Props are decoded during the initial JS mount, before its first commit.
        MainActor.assumeIsolated {
            let js = JSContext.current()!
            js.setObject({ Probe.entry = now(); Probe.entries += 1 } as @convention(block) () -> Void,
                         forKeyedSubscript: "markEntry" as NSString)
            js.setObject({ (updates: Int32) in
                Probe.commit = now(); Probe.commits += 1; Probe.updates = Int(updates)
            } as @convention(block) (Int32) -> Void, forKeyedSubscript: "markCommit" as NSString)
        }
    }
}

typealias Emit<Event> = @MainActor (Event) -> Void
typealias BenchView<Event> = @MainActor (ProbeProps, @escaping Emit<Event>) -> Color
typealias Register<Event> = @MainActor (String, @escaping BenchView<Event>) -> NativeViewRegistration

@MainActor func measure<Event: Encodable>(_ events: [Event], deltas: [Int], script: String,
                                           samples: Int, warmup: Int, probe: String,
                                           register: Register<Event>) throws {
    var live: Emit<Event>?, quiet: Emit<Event>?
    let expected = probe == "verify" ? "globalThis.expectedEvents=" + String(decoding: try JSONEncoder().encode(events), as: UTF8.self) + ";\n" : ""
    let runtime = try EffectSwiftUIRuntime(script: expected + script, registrations: [
        register("Input") { _, emit in live = emit; return .clear },
        register("Silent") { _, emit in quiet = emit; return .clear }
    ])
    defer { runtime.close() }
    let nodes = runtime.root.children[0].children
    // Capture the same emitters a real view receives, without creating a window or timing view construction.
    for node in nodes { _ = node.customContent?([]) }
    guard let emit = live, let drop = quiet else { fatalError("Missing native event emitter") }
    let label = nodes[2], encoder = JSONEncoder()
    let sizes = try events.map { try encoder.encode($0).count }
    precondition(label.text == "0" && Probe.updates == 0)
    var model = 0
    var delivery: [(UInt64, UInt64)] = []
    delivery.reserveCapacity(samples)
    for i in 0..<(warmup + samples) { autoreleasepool {
        let j = i % events.count, event = events[j], entries = Probe.entries, commits = Probe.commits
        let start = now()
        emit(event)
        while Probe.commits == commits && now() - start < 500_000_000 {
            CFRunLoopRunInMode(.defaultMode, 0, true)
        }
        let entry = Probe.entry, commit = Probe.commit
        model += deltas[j]
        precondition(Probe.entries == entries + 1 && Probe.commits == commits + 1 && Probe.updates == i + 1 &&
                     entry >= start && commit >= entry && label.text == String(model), "Wrong delivery at event \(i)")
        if i >= warmup { delivery.append((entry - start, commit - start)) }
    } }

    let before = (Probe.entries, Probe.commits, Probe.updates), batch = 32
    let batches = max(1, samples / 8)
    var unobserved: [UInt64] = []
    unobserved.reserveCapacity(batches)
    for i in 0..<(warmup + batches) { autoreleasepool {
        let event = events[i % events.count], start = now()
        for _ in 0..<batch { drop(event) }
        let elapsed = now() - start
        if i >= warmup { unobserved.append(elapsed) }
    } }
    precondition(before == (Probe.entries, Probe.commits, Probe.updates) && label.text == String(model),
                 "Unobserved input changed the model")
    for (i, pair) in delivery.enumerated() {
        let bytes = sizes[(warmup + i) % sizes.count]
        print("\(probe),\(i),1,\(pair.0),\(bytes)")
        print("commit,\(i),1,\(pair.1),\(bytes)")
    }
    for (i, elapsed) in unobserved.enumerated() {
        print("unobserved,\(i),\(batch),\(elapsed),\(sizes[(warmup + i) % sizes.count])")
    }
}

try MainActor.assumeIsolated {
    let a = CommandLine.arguments, samples = Int(a[3])!, warmup = Int(a[4])!, probe = a[5]
    let script = "globalThis.handlerProbe=\(probe == "handler");\n" + (try String(contentsOfFile: a[1], encoding: .utf8))
    let steps = [3, 5]
    @MainActor func run<Event: Encodable>(_ events: [Event], _ deltas: [Int],
                                          register: Register<Event> = { NativeViewRegistration(name: $0, content: $1) }) throws {
        try measure(events, deltas: deltas, script: script, samples: samples, warmup: warmup, probe: probe, register: register)
    }
    #if FORMAT_BENCH
    @MainActor func compare<Event: Encodable>(_ events: [Event], _ deltas: [Int], _ format: NativeEventFormat<Event>) throws {
        if a[6] == "json" { try run(events, deltas); return }
        precondition(a[6] == "format" || (a[2] == "records" && a[6] == "handwritten"), "Unknown transport: \(a[6])")
        try run(events, deltas) { NativeViewRegistration(name: $0, event: format, content: $1) }
    }
    let changes = probe == "verify" ? steps + [1, 17] : steps
    #endif
    switch a[2] {
    #if FORMAT_BENCH
    case "scalar": try compare(changes, changes, .int)
    case "picker": try compare(changes.map(PickerEvent.init), changes, pickerFormat)
    case "text":
        var edits = ["Café ☕️ — 次の停車駅は東京", "Café ☕️ — 次の停車駅は東京です 🚄"]
        if probe == "verify" { edits += ["e\u{301}", "東京\n\"a\u{0}b\""] }
        try compare(edits, edits.map { $0.utf16.count }, .string)
    case "nested":
        let edits = changes.map(SelectionEdit.init)
        let deltas = edits.map { $0.document.id.utf16.count + $0.document.revision +
            abs($0.selection.head - $0.selection.anchor) + $0.replacement.utf16.count }
        try compare(edits, deltas, selectionEditFormat)
    case "numbers":
        let readings = changes.map { start in (0..<64).map { start + $0 - 16 } }
        try compare(readings, readings.map { $0.reduce(0, +) }, .array(.int))
    #else
    case "scalar": try run(steps, steps)
    case "picker": try run(steps.map(PickerEvent.init), steps)
    #endif
    case "records", "snapshot":
        let rows = RecordBatch.rows
        let title = "Travel notebook"
        let offset = rows.reduce(title.utf8.count) { $0 + $1.id.utf8.count + $1.title.utf8.count + ($1.done ? 1 : 0) }
        let deltas = steps.map { $0 + offset }
        if a[2] == "records" {
            var events = steps.map { RecordBatch(title: title, tasks: rows, revision: $0) }
            var expectedDeltas = deltas
            if probe == "verify" {
                events += [RecordBatch(title: "", tasks: [], revision: -1),
                           RecordBatch(title: "🚄", tasks: [.init(id: "a\u{0}b", title: "東京\n\"", done: true)], revision: 0)]
                expectedDeltas += [-1, 10] // JS string lengths count UTF-16 code units.
            }
            #if FORMAT_BENCH
            try compare(events, expectedDeltas, a[6] == "handwritten" ? handWrittenFormat : recordFormat)
            #else
            try run(events, expectedDeltas)
            #endif
        } else {
            let tasks = rows.map { TripSnapshot.Task(id: $0.id, title: $0.title, done: $0.done) }
            try run(steps.map { TripSnapshot(title: title, tasks: tasks, revision: $0) }, deltas)
        }
    default: fatalError("Unknown event shape: \(a[2])")
    }
}
