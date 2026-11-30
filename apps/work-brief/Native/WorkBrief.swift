import EffectSwiftUI
import Foundation
import SwiftUI

@main
private struct WorkBriefApp: App {
    let script: String
    let backend: URL

    init() {
        guard CommandLine.arguments.count == 3 else {
            FileHandle.standardError.write(Data("Usage: WorkBrief <ui.js> <backend/main.ts>\n".utf8))
            exit(64)
        }
        do {
            script = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
            backend = URL(fileURLWithPath: CommandLine.arguments[2]).standardizedFileURL
        } catch {
            FileHandle.standardError.write(Data("Work Brief: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    var body: some Scene {
        Window("Work Brief", id: "WorkBrief") {
            EffectSwiftUISurface(script: script, registrations: [briefRegistration(backend: backend)])
                .frame(minWidth: 720, minHeight: 500)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 940, height: 650)
        .windowResizability(.contentMinSize)
    }
}
