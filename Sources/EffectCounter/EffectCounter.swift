import EffectSwiftUI
import TravelNotebookExample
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
                surface(registrations: workspaceRegistrations)
                    .environment(client)
                    .task { await client.run() }
            } else {
                surface(registrations: [presetPicker])
            }
        }
    }

    private func surface(registrations: [NativeViewRegistration]) -> EffectSwiftUISurface {
        #if DEBUG
        EffectSwiftUISurface(script: source.script, registrations: registrations, developmentScript: source.revision)
        #else
        EffectSwiftUISurface(script: source.script, registrations: registrations)
        #endif
    }
}

@MainActor @Observable
private final class CounterScript {
    let script: String
    #if DEBUG
    private(set) var revision: String?
    #endif

    init(_ script: String) {
        self.script = script
        #if DEBUG
        guard let footer = ProcessInfo.processInfo.environment["EFFECT_COUNTER_WATCH_FOOTER"] else { return }
        let boundary = footer + "\n"
        DispatchQueue.global(qos: .userInitiated).async {
            var next = ""
            while let line = readLine(strippingNewline: false) {
                if line == boundary {
                    let complete = next
                    DispatchQueue.main.async { self.revision = complete }
                    next = ""
                } else {
                    next += line
                }
            }
        }
        #endif
    }
}
