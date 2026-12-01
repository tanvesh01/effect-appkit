import EffectSwiftUI
#if os(macOS)
import TravelNotebookExample
#endif
import NotebookSync
import NotebookUI
import SwiftUI
import WidgetKit

@main
@MainActor
struct TravelNotebookApp: App {
    @State private var client = NotebookClient()
    private let script = Result {
        #if os(macOS)
        let resource = "Workspace"
        #else
        let resource = "Pocket"
        #endif
        guard let url = Bundle.main.url(forResource: resource, withExtension: "js") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(resource).js"])
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    var body: some Scene {
        #if os(macOS)
        WorkspaceWindow { NotebookRoot(script: script).environment(client) }
        #else
        WindowGroup { NotebookRoot(script: script).environment(client) }
        #endif
    }
}

private struct NotebookRoot: View {
    let script: Result<String, Error>
    @Environment(NotebookClient.self) private var client
    @State private var projectionError: String?

    var body: some View {
        switch script {
        case .success(let script):
            EffectSwiftUISurface(script: script, registrations: registrations)
                .safeAreaInset(edge: .bottom) {
                    if let projectionError {
                        Text("Couldn’t update Next Stop: \(projectionError)").font(.callout).padding(6)
                    }
                }
                .onChange(of: client.snapshot?.revision) {
                    guard let snapshot = client.snapshot else { return }
                    do {
                        try TripStore.write(snapshot)
                        WidgetCenter.shared.reloadTimelines(ofKind: TripStore.widgetKind)
                        projectionError = nil
                    } catch {
                        projectionError = error.localizedDescription
                    }
                }
                .task { await client.run() }
        case .failure(let error):
            ContentUnavailableView("Couldn’t open Travel Notebook", systemImage: "exclamationmark.triangle",
                                   description: Text(verbatim: error.localizedDescription))
        }
    }

    private var registrations: [NativeViewRegistration] {
        #if os(macOS)
        workspaceRegistrations
        #else
        Self.pocketRegistrations
        #endif
    }

    #if os(iOS)
    private static let pocketRegistrations = [
        NativeViewRegistration(name: "PocketNotebook", container: {
            (props: NotebookProps, received: @escaping @MainActor (TripSnapshot) -> Void, rows: [AnyView]) in
            NotebookPage(props: props, received: received, rows: rows)
        }),
        NativeViewRegistration(name: "PocketTask") { (task: TripSnapshot.Task, _: @escaping @MainActor (Never) -> Void) in
            PocketTask(task: task)
        }
    ]
    #endif
}

#if os(iOS)
private struct PocketTask: View {
    @Environment(NotebookClient.self) private var client
    let task: TripSnapshot.Task

    var body: some View {
        NotebookTaskRow(task.title, isDone: Binding(
            get: { task.done },
            set: { if $0 != task.done { client.setDone(task.id, done: $0) } }
        ))
        .font(.title3)
        .controlSize(.large)
        .disabled(!client.isConnected)
        .accessibilityIdentifier("task.\(task.id)")
    }
}

private struct NotebookProps: Decodable {
    struct Article: Decodable {
        let lead: String
        let body: String
    }
    let article: Article
    let title: String?
    let done: [Bool]
}

private struct NotebookPage: View {
    let props: NotebookProps
    let received: @MainActor (TripSnapshot) -> Void
    let rows: [AnyView]
    @Environment(NotebookClient.self) private var client
    @State private var section = NotebookSection.checklist

    private var completedOnly: Bool {
        section == .completed
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Travel Notebook")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                if let errorMessage = client.errorMessage {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(client.isConnected ? "Couldn’t update the itinerary" : "Itinerary unavailable — reconnecting",
                              systemImage: "exclamationmark.triangle").font(.headline)
                        Text(verbatim: errorMessage).font(.callout)
                    }
                    .padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                } else if props.title != nil && !client.isConnected {
                    Label("Reconnecting to the itinerary…", systemImage: "network.slash").foregroundStyle(.secondary)
                }
                if let title = props.title {
                    let completed = props.done.reduce(0) { $0 + ($1 ? 1 : 0) }
                    NotebookTitle(title, fraction: props.done.isEmpty ? 0 : CGFloat(completed) / CGFloat(props.done.count))
                    if !completedOnly {
                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("The route")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .accessibilityAddTraits(.isHeader)
                                Text(verbatim: props.article.lead)
                                    .font(.body.weight(.semibold))
                                    .lineSpacing(3)
                            }
                            Text(verbatim: props.article.body)
                                .font(.body)
                                .foregroundStyle(.primary.opacity(0.76))
                                .lineSpacing(6)
                        }
                        .padding(.bottom, 6)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if completedOnly {
                            Text("Completed tasks")
                                .font(.title3.bold())
                                .accessibilityAddTraits(.isHeader)
                        }
                        if completedOnly && completed == 0 {
                            Text("No completed tasks yet.").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical)
                        }
                        ForEach(rows.indices, id: \.self) { index in
                            if !completedOnly || (props.done.indices.contains(index) && props.done[index]) {
                                rows[index]
                            }
                        }
                    }
                } else if client.errorMessage == nil {
                    ProgressView("Opening itinerary…")
                }
            }
            .padding(20)
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 2) {
                ForEach(NotebookSection.allCases, id: \.self) { tab in
                    Button {
                        section = tab
                    } label: {
                        Label(tab.rawValue, systemImage: tab == .checklist ? "checklist" : "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(section == tab ? Color.blue.opacity(0.14) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(section == tab ? Color.blue : .primary)
                    .accessibilityAddTraits(section == tab ? .isSelected : [])
                    .accessibilityIdentifier("section.\(tab.rawValue)")
                }
            }
            .padding(4).background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.vertical, 6)
        }
        .tint(.blue)
        .onChange(of: client.snapshot?.revision, initial: true) {
            if let snapshot = client.snapshot { received(snapshot) }
        }
    }
}

private enum NotebookSection: String, CaseIterable {
    case checklist = "Checklist"
    case completed = "Completed"
}
#endif
