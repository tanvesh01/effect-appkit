import EffectSwiftUI
import SwiftUI

@main
struct StarterApp: App {
    private let script = Result {
        guard let url = Bundle.main.url(forResource: "App", withExtension: "js") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    var body: some Scene {
        WindowGroup {
            switch script {
            case .success(let source): EffectSwiftUISurface(script: source)
            case .failure(let error): Text("Cannot load App.js: \(error.localizedDescription)")
            }
        }
    }
}
