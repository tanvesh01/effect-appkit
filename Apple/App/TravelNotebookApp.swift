import EffectSwiftUI
import NotebookSync
import SwiftUI
import WidgetKit

@main @MainActor
struct TravelNotebookApp: App {
    private static let transport = EffectHTTPTransport(baseURL: URL(string: "http://127.0.0.1:47831")!) { data in
        try TripStore.write(JSONDecoder().decode(TripSnapshot.self, from: data))
        WidgetCenter.shared.reloadTimelines(ofKind: TripStore.widgetKind)
    }

    private static func resource(_ name: String, _ ext: String) throws -> URL {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).\(ext)"])
        }
        return url
    }

    #if os(macOS)
    private let config = Result { try EffectWindowConfiguration(contentsOf: Self.resource("Workspace", "window.json")) }
    private let script = Result { try String(contentsOf: Self.resource("Workspace", "js"), encoding: .utf8) }
    #else
    private let script = Result { try String(contentsOf: Self.resource("Pocket", "js"), encoding: .utf8) }
    #endif

    var body: some Scene {
        #if os(macOS)
        EffectWindow((try? config.get()) ?? .init(id: "startup-error", title: "Travel Notebook", width: 480, height: 260)) {
            if case .failure(let error) = config { Text(verbatim: error.localizedDescription) } else { surface }
        }
        #else
        WindowGroup { surface }
        #endif
    }

    @ViewBuilder private var surface: some View {
        switch script {
        case .success(let script): EffectSwiftUISurface(script: script, transport: Self.transport)
        case .failure(let error): ContentUnavailableView("Couldn’t open Travel Notebook", systemImage: "exclamationmark.triangle",
                                                         description: Text(verbatim: error.localizedDescription))
        }
    }
}
