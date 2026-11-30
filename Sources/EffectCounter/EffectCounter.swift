import EffectSwiftUI
import KestrelExample
import NotebookSync
import SwiftUI

@main
@MainActor
private struct EffectCounter: App {
    @State private var source: CounterScript
    let example: String
    @State private var client: NotebookClient

    init() {
        if let value = ProcessInfo.processInfo.environment["TRIP_SERVER_URL"],
           let url = URL(string: value), url.scheme == "http",
           let host = url.host, ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host) {
            _client = State(initialValue: NotebookClient(baseURL: url))
        } else {
            _client = State(initialValue: NotebookClient())
        }
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: EffectCounter <path/to/example.js>\n".utf8))
            exit(64)
        }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        example = url.deletingPathExtension().lastPathComponent
        do {
            _source = State(initialValue: CounterScript(try String(contentsOf: url, encoding: .utf8)))
        } catch {
            FileHandle.standardError.write(Data("EffectCounter: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private var isWorkspace: Bool { example == "workspace" }

    var body: some Scene {
        WorkspaceWindow(isWorkspace ? "Travel Notebook Example" : "Effect \(example.capitalized)", isWorkspace: isWorkspace) {
            if isWorkspace {
                EffectSwiftUISurface(script: source.script, registrations: workspaceRegistrations)
                    .environment(client)
                    .task { await client.run() }
            } else {
                EffectSwiftUISurface(script: source.script, registrations: [presetPicker])
            }
        }
    }
}

@MainActor @Observable
private final class CounterScript {
    private(set) var script: String

    init(_ script: String) {
        self.script = script
        #if DEBUG
        guard let footer = ProcessInfo.processInfo.environment["EFFECT_COUNTER_WATCH_FOOTER"] else { return }
        let boundary = footer + "\n"
        DispatchQueue.global(qos: .userInitiated).async {
            var next = ""
            while let line = readLine(strippingNewline: false) {
                if line == boundary {
                    // Bun separates its footer from the compiled script with a blank line.
                    if next.hasSuffix("\n\n") { next.removeLast() }
                    let complete = next
                    DispatchQueue.main.async { self.script = complete }
                    next = ""
                } else {
                    next += line
                }
            }
        }
        #endif
    }
}
