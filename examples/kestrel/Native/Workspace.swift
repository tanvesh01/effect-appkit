#if os(macOS)
import EffectSwiftUI
import NotebookSync
import SwiftUI

/// The standalone example and the widget-hosting app share the same window and appearance controls.
public struct WorkspaceWindow<Content: View>: Scene {
    private let title: String
    private let isWorkspace: Bool
    private let content: Content
    @State private var appearance: ColorScheme?

    public init(_ title: String = "Travel Notebook", isWorkspace: Bool = true, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isWorkspace = isWorkspace
        self.content = content()
    }

    public var body: some Scene {
        Window(title, id: "notebook") {
            if isWorkspace {
                let surface = content.frame(minWidth: 930, maxWidth: .infinity, minHeight: 540, maxHeight: .infinity)
                    .preferredColorScheme(appearance)
                if #available(macOS 15, *) {
                    surface.containerBackground(.regularMaterial, for: .window)
                } else {
                    surface.background(.regularMaterial)
                }
            } else {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .defaultSize(width: isWorkspace ? 1440 : 360, height: isWorkspace ? 810 : 180)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .toolbar) {
                if isWorkspace {
                    Menu("Appearance") {
                        Picker("Appearance", selection: $appearance) {
                            Text("System").tag(nil as ColorScheme?)
                            Text("Light").tag(ColorScheme.light as ColorScheme?)
                            Text("Dark").tag(ColorScheme.dark as ColorScheme?)
                        }.pickerStyle(.inline)
                    }
                }
            }
        }
    }
}

struct WorkspaceTask: Decodable, Identifiable {
    let id, documentID, title, due: String
    let done: Bool
}

struct WorkspaceDocument: Decodable, Identifiable {
    let id, title, space: String
    let tags: [String]
    let lead, body, nextStop: String
}

struct SidebarProps: Decodable {
    let section, query: String
    let tags: [String]
    let counts: [String: Int]
}

struct QueueProps: Decodable {
    struct Group: Decodable, Identifiable {
        let id, title: String
        let fraction: CGFloat
        let taskIDs: [String]
    }

    let section, filter, documentID, selectedTitle: String
    let canArchive, showCompleted: Bool
    let groups: [Group]
}

struct ReaderProps: Decodable {
    let document: WorkspaceDocument?
    let taskIDs: [String]
    let fraction: CGFloat
}

struct RowProps: Decodable {
    let task: WorkspaceTask
    let inQueue: Bool
}

private struct WindowProps: Decodable { let showSidebar: Bool }

enum WorkspaceEvent: Encodable {
    case toggledSidebar, closedDocument
    case changedSearch(String), selectedSection(String), createdNote(String), selectedFilter(String)
    case changedShowCompleted(Bool), addedTask(documentID: String, title: String), archivedDocument(String), openedDocument(String)
    case setLocalTaskDone(documentID: String, taskID: String, done: Bool)
    case tripCommitted(TripSnapshot)

    private enum Field: String, CodingKey {
        case _tag, query, section, text, filter, showCompleted, title, documentID, taskID, done, snapshot
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: Field.self)
        let tag: String
        switch self {
        case .toggledSidebar: tag = "ToggledSidebar"
        case .closedDocument: tag = "ClosedDocument"
        case let .changedSearch(query): tag = "ChangedSearch"; try fields.encode(query, forKey: .query)
        case let .selectedSection(section): tag = "SelectedSection"; try fields.encode(section, forKey: .section)
        case let .createdNote(text): tag = "CreatedNote"; try fields.encode(text, forKey: .text)
        case let .selectedFilter(filter): tag = "SelectedFilter"; try fields.encode(filter, forKey: .filter)
        case let .changedShowCompleted(value): tag = "ChangedShowCompleted"; try fields.encode(value, forKey: .showCompleted)
        case let .addedTask(documentID, title):
            tag = "AddedTask"
            try fields.encode(documentID, forKey: .documentID)
            try fields.encode(title, forKey: .title)
        case let .archivedDocument(id): tag = "ArchivedDocument"; try fields.encode(id, forKey: .documentID)
        case let .openedDocument(id): tag = "OpenedDocument"; try fields.encode(id, forKey: .documentID)
        case let .setLocalTaskDone(documentID, taskID, done):
            tag = "SetLocalTaskDone"
            try fields.encode(documentID, forKey: .documentID)
            try fields.encode(taskID, forKey: .taskID)
            try fields.encode(done, forKey: .done)
        case let .tripCommitted(snapshot): tag = "TripCommitted"; try fields.encode(snapshot, forKey: .snapshot)
        }
        try fields.encode(tag, forKey: ._tag)
    }
}

typealias WorkspaceSend = @MainActor (WorkspaceEvent) -> Void

@MainActor public let workspaceRegistrations: [NativeViewRegistration] = [
    NativeViewRegistration(name: "NotebookWindow", container: { (props: WindowProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        Workspace(props: props, send: send, children: children)
    }),
    NativeViewRegistration(name: "NotebookSidebar") { (props: SidebarProps, send: @escaping WorkspaceSend) in
        WorkspaceSidebar(props: props, send: send)
    },
    NativeViewRegistration(name: "NotebookQueue", container: { (props: QueueProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceQueue(props: props, send: send, children: children)
    }),
    NativeViewRegistration(name: "NotebookReader", container: { (props: ReaderProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceReader(props: props, send: send, children: children)
    }),
    NativeViewRegistration(name: "NotebookTaskRow") { (props: RowProps, send: @escaping WorkspaceSend) in
        WorkspaceTaskRow(props: props, send: send)
    }
]

private struct Workspace: View {
    var props: WindowProps
    let send: WorkspaceSend
    let children: [AnyView]
    @Environment(NotebookClient.self) private var client
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder private func pane(_ index: Int) -> some View {
        if children.indices.contains(index) { children[index] }
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if props.showSidebar {
                    pane(0)
                        .safeAreaInset(edge: .top, spacing: 0) { toolbarClearance }
                        .frame(width: max(174, min(244, geometry.size.width * 0.17)))
                        .background(.background.opacity(0.22))
                    Divider().opacity(0.5)
                }
                pane(props.showSidebar ? 1 : 0)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if !props.showSidebar { toolbarClearance }
                    }
                    .frame(width: min(365, max(272, geometry.size.width * 0.255)))
                pane(props.showSidebar ? 2 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                Color(white: scheme == .dark ? 0.13 : 0.96)
                    .opacity(reduceTransparency ? 1 : 0.22)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { send(.toggledSidebar) } label: {
                    Label(props.showSidebar ? "Hide sidebar" : "Show sidebar", systemImage: "sidebar.left")
                }
            }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .safeAreaInset(edge: .bottom) {
            if let error = client.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary).padding(6)
            } else if !client.isConnected {
                Text("Connecting to the shared itinerary…").foregroundStyle(.secondary).padding(6)
            }
        }
        .onChange(of: client.snapshot?.revision, initial: true) {
            if let snapshot = client.snapshot { send(.tripCommitted(snapshot)) }
        }
    }

    private var toolbarClearance: some View {
        Color.clear.frame(height: 52).accessibilityHidden(true)
    }
}

private struct WorkspaceSidebar: View {
    var props: SidebarProps
    let send: WorkspaceSend
    @Environment(\.colorScheme) private var scheme
    @State private var composing = false
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search trip notes…", text: Binding(get: { props.query }, set: { send(.changedSearch($0)) }))
                    .textFieldStyle(.plain).accessibilityLabel("Search trip notes")
                if !props.query.isEmpty {
                    Button { send(.changedSearch("")) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(7).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 10).padding(.vertical, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    Button { note = ""; composing = true } label: {
                        Label("Quick Note", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).frame(height: 29)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $composing) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Quick Note").font(.headline)
                            TextField("Title, then your note on the next line", text: $note, axis: .vertical)
                                .lineLimit(3...8).textFieldStyle(.roundedBorder)
                            Button("Add to Inbox") { send(.createdNote(note)); composing = false }
                                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }.padding(16).frame(width: 300)
                    }
                    row("Inbox", "tray", .secondary)
                    row("Tasks", "checklist", .primary)
                    row("Pinned", "pin", .secondary)
                    row("Archive", "archivebox", .secondary)
                    heading("Travel notebook")
                    ForEach(spaces, id: \.0) { item in row(item.0, item.1, item.2) }
                    heading("Tags")
                    ForEach(props.tags, id: \.self) { tag in row(tag, "tag", .secondary) }
                }.padding(.horizontal, 8)
            }.scrollIndicators(.hidden)
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private var spaces: [(String, String, Color)] {
        [("Itineraries", "map", .green), ("Naples", "sun.max", .orange), ("Cinque Terre", "water.waves", .teal),
         ("Turin", "tram", .purple), ("Mont Blanc", "mountain.2", .mint), ("Milan", "building.columns", .pink),
         ("Zermatt", "snowflake", .blue)]
    }

    private func heading(_ label: String) -> some View {
        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 8).padding(.top, 16).padding(.bottom, 4)
    }

    private func row(_ name: String, _ icon: String, _ tint: Color) -> some View {
        let selected = props.section == name
        let count = props.counts[name] ?? 0
        return Button { send(.selectedSection(name)) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 16)
                Text(name).lineLimit(1)
                Spacer()
                if count > 0 && !["Inbox", "Pinned", "Archive"].contains(name) {
                    Text(count.formatted()).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 8).frame(height: 29)
                .background(selected ? Color.primary.opacity(scheme == .dark ? 0.15 : 0.08) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
#endif
