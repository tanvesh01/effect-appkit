import Foundation
import JavaScriptCore
import SwiftUI

struct BenchSample { let entry, commit: UInt64 }

@MainActor private enum Probe {
    static var entry: UInt64 = 0, commit: UInt64 = 0
    static var entries = 0, commits = 0, updates = 0
    static var installed = false
    static var verifyCommit: (() -> Void)?
}

private struct Props: Decodable {
    init(from decoder: Decoder) throws {
        MainActor.assumeIsolated {
            guard !Probe.installed else { return }
            Probe.installed = true
            let context = JSContext.current()!
            context.setObject({ Probe.entry = DispatchTime.now().uptimeNanoseconds; Probe.entries += 1 }
                              as @convention(block) () -> Void, forKeyedSubscript: "markEntry" as NSString)
            context.setObject({ (updates: Int32) in
                Probe.commit = DispatchTime.now().uptimeNanoseconds
                Probe.commits += 1
                Probe.updates = Int(updates)
                Probe.verifyCommit?()
            } as @convention(block) (Int32) -> Void, forKeyedSubscript: "markCommit" as NSString)
        }
    }
}

@MainActor func measureNative<Event: Encodable>(
    _ events: [Event], models: [Int], initial: Int, updatesPerEvent: Int, expectedRows: [[String]]?,
    configuration: String, bundle: String, count: Int, warmup: Int, verifyKeys: Bool
) throws -> [BenchSample] {
    var send: (@MainActor (Event) -> Void)?
    let registration = NativeViewRegistration(name: "Input") { (_: Props, emit: @escaping @MainActor (Event) -> Void) in
        send = emit
        return Color.clear
    }
    let script = configuration + "\n" + (try String(contentsOfFile: bundle, encoding: .utf8))
    let runtime = try EffectSwiftUIRuntime(script: script, registrations: [registration])
    defer { Probe.verifyCommit = nil; runtime.close() }
    let root = runtime.root.children[0], driver = root.children[0], status = root.children[1]
    _ = driver.customContent?([])
    guard let emit = send else { fatalError("Missing native emitter") }
    precondition(Probe.commits == 1 && Probe.updates == 0 && status.text == String(initial), "Incorrect initial state")
    if let expectedRows {
        func labels(in node: NativeNode) -> [NativeNode] {
            if node.kind == "label" { return node === status ? [] : [node] }
            return node.children.flatMap { labels(in: $0) }
        }
        let original = verifyKeys ? Dictionary(uniqueKeysWithValues: labels(in: root).map { ($0.text, $0) }) : [:]
        var step = 0
        Probe.verifyCommit = {
            let visible = labels(in: root)
            precondition(visible.map(\.text) == expectedRows[step % expectedRows.count], "Incorrect rendered rows at commit \(step)")
            if verifyKeys {
                precondition(visible.allSatisfy { row in
                    let suffix = " — done"
                    let title = row.text.hasSuffix(suffix) ? String(row.text.dropLast(suffix.count)) : row.text
                    return original[title] === row
                }, "A keyed row remounted")
            }
            step += 1
        }
    }
    var samples: [BenchSample] = []
    samples.reserveCapacity(count)
    for i in 0..<(count + warmup) { autoreleasepool {
        let j = i % events.count, event = events[j], entries = Probe.entries, commits = Probe.commits
        let updates = (i + 1) * updatesPerEvent, start = DispatchTime.now().uptimeNanoseconds
        emit(event)
        while Probe.updates < updates && DispatchTime.now().uptimeNanoseconds - start < 500_000_000 {
            CFRunLoopRunInMode(.defaultMode, 0, true)
        }
        precondition(Probe.entries == entries + 1 && Probe.commits == commits + updatesPerEvent && Probe.updates == updates &&
                     Probe.entry >= start && Probe.commit >= Probe.entry && status.text == String(models[j]), "Incorrect delivery at event \(i)")
        if i >= warmup { samples.append(.init(entry: Probe.entry - start, commit: Probe.commit - start)) }
    } }
    return samples
}
