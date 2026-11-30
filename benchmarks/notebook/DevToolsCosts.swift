import Foundation
import JavaScriptCore
import SwiftUI

// Run against the bundled workspace with no window. Native commits are verified by row count;
// no drawing, network round-trip or server-side history query is in the measured interval.
private struct Props: Decodable {
    @MainActor static weak var context: JSContext?
    init(from decoder: Decoder) throws { MainActor.assumeIsolated { Self.context = JSContext.current() } }
}
private struct Commit: Encodable {
    let _tag = "TripCommitted"
    let snapshot: TripSnapshot
}
@main enum DevToolsCosts {
    @MainActor static func main() throws {
        let args = CommandLine.arguments
        precondition(args.count == 3, "Usage: devtools-costs workspace.js ROWS")
        let size = Int(args[2])!
        precondition(size > 0 && size.isMultiple(of: 2))
        let mode = ProcessInfo.processInfo.environment["EFFECT_SWIFTUI_DEVTOOLS"] ?? "off"
        var commit: ((Commit) -> Void)?, search: (([String: String]) -> Void)?
        let registrations = [
            NativeViewRegistration(name: "NotebookWindow", container: { (_: Props, send: @escaping @MainActor (Commit) -> Void, _: [AnyView]) in commit = send; return EmptyView() }),
            NativeViewRegistration(name: "NotebookSidebar") { (_: Props, send: @escaping @MainActor ([String: String]) -> Void) in search = send; return EmptyView() },
            NativeViewRegistration(name: "NotebookQueue", container: { (_: Props, _: @escaping @MainActor (Never) -> Void, _: [AnyView]) in EmptyView() }),
            NativeViewRegistration(name: "NotebookReader", container: { (_: Props, _: @escaping @MainActor (Never) -> Void, _: [AnyView]) in EmptyView() }),
            NativeViewRegistration(name: "NotebookTaskRow") { (_: Props, _: @escaping @MainActor (Never) -> Void) in EmptyView() }
        ]
        let connectionProbe = """
        if (typeof __suDevToolsConnect === 'function') {
          const connect = __suDevToolsConnect;
          globalThis.__suDevToolsConnect = (receive, opened, lost) => connect(receive, n => {
            opened(n); globalThis.benchConnected = true; globalThis.benchGeneration = n;
          }, n => { globalThis.benchConnected = false; lost(n); });
        }
        """
        let runtime = try EffectSwiftUIRuntime(script: connectionProbe + "\n" + String(contentsOfFile: args[1], encoding: .utf8), registrations: registrations)
        defer { runtime.close() }
        func node(_ root: NativeNode, _ name: String) -> NativeNode? {
            if root.kind == "custom:" + name { return root }
            for child in root.children { if let found = node(child, name) { return found } }
            return nil
        }
        let window = node(runtime.root, "NotebookWindow")!, sidebar = node(runtime.root, "NotebookSidebar")!, queue = node(runtime.root, "NotebookQueue")!
        _ = window.customContent?([]); _ = sidebar.customContent?([])
        let connected = { Props.context?.objectForKeyedSubscript("benchConnected")?.toBool() == true }
        if mode != "off" {
            let deadline = Date(timeIntervalSinceNow: 4)
            while !connected(), Date() < deadline { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01)) }
            precondition(connected(), "Local dispatch-enabled DevTools server must be listening")
        }
        let localRows = queue.children.count
        let tasks = (0..<size).map { TripSnapshot.Task(id: "bench-\($0)", title: $0.isMultiple(of: 2) ? "Rail pass \($0)" : "Hotel booking \($0)", done: false) }
        commit!(Commit(snapshot: TripSnapshot(title: "Shared itinerary", tasks: tasks, revision: 1)))
        precondition(queue.children.count == size + localRows)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        let generation = { Props.context?.objectForKeyedSubscript("benchGeneration")?.toInt32() }
        let initialGeneration = generation()
        for sample in -8..<32 {
            let clear = !sample.isMultiple(of: 2)
            let event = ["_tag": "ChangedSearch", "query": clear ? "" : "Rail pass"]
            let start = DispatchTime.now().uptimeNanoseconds
            search!(event)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            precondition(queue.children.count == (clear ? size + localRows : size / 2), "Event did not synchronously commit the expected rows")
            if sample >= 0 { print("\(mode),\(size),\(clear ? "clear" : "filter"),\(sample),\(elapsed)") }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.125))
            precondition(mode == "off" || (connected() && generation() == initialGeneration), "DevTools disconnected during measurement")
        }
    }
}
