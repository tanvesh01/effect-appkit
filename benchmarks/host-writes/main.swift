import Foundation
import JavaScriptCore
import SwiftUI
@testable import EffectSwiftUI
import KestrelExample

@MainActor enum Driver { static var js: JSContext? }
struct Probe: Decodable {
    init(from decoder: Decoder) throws { MainActor.assumeIsolated { Driver.js = JSContext.current() } }
}
struct Record: Decodable { let id, title: String; let done: Bool }

@MainActor func run() throws {
    let a = CommandLine.arguments, mode = a[1], rows = Int(a[4])!, samples = Int(a[5])!
    if mode == "decoder" {
        // Isolate decoder construction: same UTF-8 buffers, no JS, no view construction.
        let json = ["false", "true"].map { Data("{\"id\":\"rail\",\"title\":\"Train to Zürich\",\"done\":\($0)}".utf8) }
        let shared = JSONDecoder(), batch = 256
        for i in 0..<(samples + 4) {
            for fresh in i.isMultiple(of: 2) ? [false, true] : [true, false] {
                var done = 0
                let start = DispatchTime.now().uptimeNanoseconds
                for j in 0..<batch {
                    if try (fresh ? JSONDecoder() : shared).decode(Record.self, from: json[j % 2]).done { done += 1 }
                }
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                precondition(done == batch / 2)
                if i >= 4 { print("\(fresh ? "fresh" : "reused"),\(i - 4),\(batch),\(elapsed)") }
            }
        }
        return
    }
    let counted = mode == "counter" || mode == "counts", notebook = mode == "counts" || mode == "filter"
    let capture = """
    (() => {
      const listen = __suListen, callbacks = new WeakMap();
      globalThis.__suListen = (n, cb) => {callbacks.set(n, cb); listen(n, cb)};
      globalThis.initialListener = n => callbacks.get(n);
      globalThis.endCapture = () => { globalThis.__suListen = listen };
    })();
    """
    let script = try "__suSet(__suCreate('custom:Probe', ''), 'props', '{}');\n" +
        (counted ? String(contentsOfFile: a[3], encoding: .utf8) : "") + (notebook ? capture : "") +
        String(contentsOfFile: a[2], encoding: .utf8)
    let runtime = try EffectSwiftUIRuntime(script: script, registrations: workspaceRegistrations + [
        NativeViewRegistration(name: "Probe") { (_: Probe, _: @escaping @MainActor (Int) -> Void) in Color.clear },
        NativeViewRegistration(name: "Record") { (_: Record, _: @escaping @MainActor (Int) -> Void) in Color.clear }
    ])
    defer { runtime.close(); Driver.js = nil }
    let js = Driver.js!, now = { DispatchTime.now().uptimeNanoseconds }
    func counts(_ step: String) {
        print("\(step),\(js.objectForKeyedSubscript("takeCounts").call(withArguments: []).toString()!)")
    }
    func settle(_ check: () -> Bool) {
        let start = now()
        while !check() && now() - start < 500_000_000 { CFRunLoopRunInMode(.defaultMode, 0, true) }
        precondition(check(), "Native tree did not reach expected state")
    }
    if mode == "counter" {
        let children = runtime.root.children[0].children
        let button = children[1].children[0], slider = children[2].children[0], checkbox = children[1].children[1]
        counts("mount")
        button.press(); settle { button.text == "Count: 1" }; counts("press")
        slider.change(value: 0.97); settle { slider.value == 1 && children[2].children[1].text == "Step: 10" }; counts("slider")
        checkbox.change(checked: true); button.press(); settle { button.text == "Count: -9" }; counts("checkbox+press")
    } else if notebook {
        let window = runtime.root.children[0], sidebar = window.children[0], queue = window.children[1], reader = window.children[2]
        let initial = js.objectForKeyedSubscript("initialListener")!
        let commit = initial.call(withArguments: [window])!, search = initial.call(withArguments: [sidebar])!
        js.objectForKeyedSubscript("endCapture").call(withArguments: [])
        func send(_ listener: JSValue, _ event: [String: Any]) throws {
            let value = try JSONSerialization.data(withJSONObject: event)
            listener.call(withArguments: [String(decoding: value, as: UTF8.self)])
        }
        let n = rows - queue.children.count
        let tasks = (0..<n).map { ["id": "rail-\($0)", "title": "Réserver le train \($0)", "done": false] as [String: Any] }
        try send(commit, ["_tag": "TripCommitted", "snapshot": ["revision": 1, "title": "Journey", "tasks": tasks]])
        settle { queue.children.count == rows && reader.children.count == n }
        let readerChildren = reader.children
        func rowProps(_ nodes: [NativeNode]) -> [String] {
            let read = js.objectForKeyedSubscript("benchRowProps")!
            return nodes.map { node in
                let value = read.call(withArguments: [node])!
                precondition(value.isString, "Missing row props")
                return value.toString()!
            }
        }
        let expectedProps = counted ? rowProps(queue.children) : []
        if counted { counts("seed") }
        let empty = try JSONSerialization.data(withJSONObject: ["_tag": "ChangedSearch", "query": "zz-no-results-zz"])
        let clear = try JSONSerialization.data(withJSONObject: ["_tag": "ChangedSearch", "query": ""])
        let events = [String(decoding: empty, as: UTF8.self), String(decoding: clear, as: UTF8.self)]
        for i in 0..<(counted ? 2 : (samples + 3) * 2) { autoreleasepool {
            let j = i % 2, step = j == 0 ? "many-to-none" : "restore"
            let removed = counted && j == 0 ? queue.children : []
            let start = now()
            search.call(withArguments: [events[j]])
            settle { queue.children.count == (j == 0 ? 0 : rows) }
            let elapsed = now() - start
            precondition(window.children[0] === sidebar && window.children[1] === queue && window.children[2] === reader)
            precondition(reader.children.elementsEqual(readerChildren, by: { $0 === $1 }))
            precondition(removed.allSatisfy { $0.parent == nil && $0.customContent == nil })
            if counted && j == 1 {
                precondition(rowProps(queue.children) == expectedProps, "Restored row props or order changed")
                precondition(queue.children.allSatisfy { $0.parent === queue && $0.customContent != nil })
            }
            if counted { counts(step) } else if i >= 6 { print("\(step),\(i / 2 - 3),1,\(elapsed)") }
        } }
    } else {
        precondition(mode == "micro")
        let batch = js.objectForKeyedSubscript("hostBatch")!, size = 256
        for work in ["label-same", "label-change", "slider-same", "slider-change", "checkbox-same", "checkbox-change", "props-same", "props-change"] {
            for i in 0..<(samples + 4) { autoreleasepool {
                let start = now(); batch.call(withArguments: [work, size]); let elapsed = now() - start
                precondition(js.exception == nil)
                if i >= 4 { print("\(work),\(i - 4),\(size),\(elapsed)") }
            } }
        }
        let children = runtime.root.children
        precondition(children[0].text == "Done" && children[1].value == 1 && children[2].checked && children[3].customContent != nil)
    }
}
try MainActor.assumeIsolated { try run() }
