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

struct WorkspaceTask: Decodable {
    let id, documentID, title, due: String
    let done: Bool
}

private struct SearchProps: Decodable { let query: String }
private struct SectionButtonProps: Decodable {
    let name, symbol: String
    let selected: Bool
}
private struct HeadingProps: Decodable { let anchor: String }
struct ProgressTitleProps: Decodable {
    let id: String
    let fraction: CGFloat
    let selected: Bool?
}

struct QueueProps: Decodable {
    let section, filter, documentID, selectedTitle: String
    let canArchive, showCompleted: Bool
}

struct ReaderProps: Decodable {
    let documentID, title: String
    let hasChecklist: Bool
}

struct RowProps: Decodable {
    let task: WorkspaceTask
    let inQueue: Bool
}

private struct WindowProps: Decodable { let showSidebar: Bool }

enum WorkspaceEvent: Encodable {
    case toggledSidebar, closedDocument
    case changedSearch(String), selectedSection(String), selectedFilter(String)
    case changedShowCompleted(Bool), addedTask(documentID: String, title: String), archivedDocument(String), openedDocument(String)
    case setLocalTaskDone(documentID: String, taskID: String, done: Bool)
    case tripCommitted(TripSnapshot)

    private enum Field: String, CodingKey {
        case _tag, query, section, filter, showCompleted, title, documentID, taskID, done, snapshot
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: Field.self)
        let tag: String
        switch self {
        case .toggledSidebar: tag = "ToggledSidebar"
        case .closedDocument: tag = "ClosedDocument"
        case let .changedSearch(query): tag = "ChangedSearch"; try fields.encode(query, forKey: .query)
        case let .selectedSection(section): tag = "SelectedSection"; try fields.encode(section, forKey: .section)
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
    NativeViewRegistration(name: "NotebookSearch") { (props: SearchProps, send: @escaping WorkspaceSend) in
        WorkspaceSearch(props: props, send: send)
    },
    NativeViewRegistration(name: "NotebookSectionButton", container: { (props: SectionButtonProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        Button { send(.selectedSection(props.name)) } label: {
            HStack(spacing: 7) {
                Image(systemName: props.symbol).frame(width: 16)
                children.first
                Spacer(minLength: 0)
                if children.count > 1 { children[1] }
            }.lineLimit(1).padding(.horizontal, 8).frame(height: 29).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(props.name).accessibilityAddTraits(props.selected ? .isSelected : [])
    }),
    NativeViewRegistration(name: "NotebookHeading", container: { (props: HeadingProps, _: @escaping WorkspaceSend, children: [AnyView]) in
        children.first.accessibilityAddTraits(.isHeader).id(props.anchor)
    }),
    NativeViewRegistration(name: "NotebookProgressTitle", container: { (props: ProgressTitleProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceProgressTitle(props: props, send: send, label: children.first)
    }),
    NativeViewRegistration(name: "NotebookQueue", container: { (props: QueueProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceQueue(props: props, send: send, children: children)
    }),
    NativeViewRegistration(name: "NotebookReader", container: { (props: ReaderProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceReader(props: props, send: send, children: children)
    }),
    NativeViewRegistration(name: "NotebookTaskRow", container: { (props: RowProps, send: @escaping WorkspaceSend, children: [AnyView]) in
        WorkspaceTaskRow(props: props, send: send, dueLabel: children.first)
    })
]

private struct Workspace: View {
    var props: WindowProps
    let send: WorkspaceSend
    let children: [AnyView]
    @Environment(NotebookClient.self) private var client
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
                VStack(spacing: 0) {
                    pane(props.showSidebar ? 2 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    pane(props.showSidebar ? 3 : 2)
                        .frame(height: min(152, max(136, geometry.size.height * 0.21)))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
            .background(.background.opacity(reduceTransparency ? 1 : 0.22))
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

private struct WorkspaceSearch: View {
    let props: SearchProps
    let send: WorkspaceSend

    var body: some View {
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
    }
}
#endif
