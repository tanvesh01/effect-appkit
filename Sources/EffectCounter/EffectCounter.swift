import EffectSwiftUI
import KestrelExample
import NotebookSync
import SwiftUI

@main
@MainActor
private struct EffectCounter: App {
    let script: String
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
            script = try String(contentsOf: url, encoding: .utf8)
        } catch {
            FileHandle.standardError.write(Data("EffectCounter: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private var isWorkspace: Bool { example == "workspace" }

    var body: some Scene {
        WorkspaceWindow(isWorkspace ? "Travel Notebook Example" : "Effect \(example.capitalized)", isWorkspace: isWorkspace) {
            if isWorkspace {
                EffectSwiftUISurface(script: script, registrations: workspaceRegistrations)
                    .environment(client)
                    .task { await client.run() }
            } else {
                EffectSwiftUISurface(script: script, registrations: [presetPicker])
            }
        }
    }
}
