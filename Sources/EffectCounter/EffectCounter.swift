import EffectSwiftUI
import SwiftUI

@main
@MainActor
private struct EffectCounter: App {
    @State private var source: CounterScript
    let example: String
    let transport: EffectHTTPTransport?
    let window: EffectWindowConfiguration

    init() {
        guard CommandLine.arguments.count == 2 else {
            FileHandle.standardError.write(Data("Usage: EffectCounter <path/to/example.js>\n".utf8))
            exit(64)
        }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        example = url.deletingPathExtension().lastPathComponent
        let isWorkspace = example == "workspace"
        let endpoint = URL(string: ProcessInfo.processInfo.environment["TRIP_SERVER_URL"] ?? "")
        let local = endpoint?.scheme == "http" && ["127.0.0.1", "localhost", "[::1]", "::1"].contains(endpoint?.host ?? "")
        transport = isWorkspace ? EffectHTTPTransport(baseURL: local ? endpoint! : URL(string: "http://127.0.0.1:47831")!) : nil
        do {
            let configURL = url.deletingPathExtension().appendingPathExtension("window.json")
            window = FileManager.default.fileExists(atPath: configURL.path) ? try EffectWindowConfiguration(contentsOf: configURL) :
                EffectWindowConfiguration(id: "notebook", title: isWorkspace ? "Travel Notebook Example" : "Effect \(example.capitalized)",
                                          width: isWorkspace ? 1440 : 360, height: isWorkspace ? 810 : 180)
            _source = State(initialValue: CounterScript(try String(contentsOf: url, encoding: .utf8)))
        } catch {
            FileHandle.standardError.write(Data("EffectCounter: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private var isWorkspace: Bool { example == "workspace" }

    var body: some Scene {
        EffectWindow(window) {
            surface(registrations: isWorkspace ? [] : [presetPicker])
        }
    }

    private func surface(registrations: [NativeViewRegistration]) -> EffectSwiftUISurface {
        #if DEBUG
        EffectSwiftUISurface(script: source.script, registrations: registrations, transport: transport, developmentScript: source.revision)
        #else
        EffectSwiftUISurface(script: source.script, registrations: registrations, transport: transport)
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
