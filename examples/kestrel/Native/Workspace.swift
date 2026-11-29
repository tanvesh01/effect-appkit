import AppKit
import EffectAppKit
import SwiftUI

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
    case changedShowCompleted(Bool), addedTask(String), archivedDocument(String), openedDocument(String), toggledTask(String)

    private enum Field: String, CodingKey {
        case _tag, query, section, text, filter, showCompleted, title, documentID, taskID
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
        case let .addedTask(title): tag = "AddedTask"; try fields.encode(title, forKey: .title)
        case let .archivedDocument(id): tag = "ArchivedDocument"; try fields.encode(id, forKey: .documentID)
        case let .openedDocument(id): tag = "OpenedDocument"; try fields.encode(id, forKey: .documentID)
        case let .toggledTask(id): tag = "ToggledTask"; try fields.encode(id, forKey: .taskID)
        }
        try fields.encode(tag, forKey: ._tag)
    }
}

typealias WorkspaceSend = @MainActor (WorkspaceEvent) -> Void

@MainActor final class NotebookChildren: ObservableObject {
    private struct Entry {
        let view: NSView
        let revision: Int
    }

    @Published private var views: [NSUserInterfaceItemIdentifier: Entry] = [:]
    private var revision = 0
    @Published var localRing: String?

    func insert(_ view: NSView) {
        guard let key = view.identifier else { preconditionFailure("A notebook child must identify its slot") }
        if let row = view as? TaskRowHost { row.controller.rootView.markLocal = { [weak self] in self?.localRing = $0 } }
        // Even a move of the same view detaches it in AppKit. Give SwiftUI a
        // fresh slot to adopt it; the child (and its native state) stays alive.
        revision += 1
        views[key] = Entry(view: view, revision: revision)
    }

    func remove(_ view: NSView) {
        guard let key = view.identifier, views[key]?.view === view else { return }
        views.removeValue(forKey: key)
        view.removeFromSuperview()
    }

    @ViewBuilder func slot(_ id: String, textSize: CGFloat? = nil) -> some View {
        if let entry = views[NSUserInterfaceItemIdentifier(id)] {
            NotebookSlot(child: entry.view, textSize: textSize).id(entry.revision)
        }
    }
}

// SwiftUI owns this slot, not the mounted view. Recreating a lazy scroll cell or
// moving a keyed child can reparent the same native host without recreating it.
private struct NotebookSlot: NSViewRepresentable {
    let child: NSView
    let textSize: CGFloat?

    func makeNSView(context: Context) -> NSView {
        let slot = NSView()
        slot.clipsToBounds = true
        return slot
    }

    func updateNSView(_ slot: NSView, context: Context) {
        if child.superview !== slot {
            child.removeFromSuperview()
            child.frame = slot.bounds
            child.autoresizingMask = [.width, .height]
            child.translatesAutoresizingMaskIntoConstraints = true
            slot.addSubview(child)
        }
        if let row = child as? TaskRowHost, let textSize, row.controller.rootView.textSize != textSize {
            row.controller.rootView.textSize = textSize
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        let size = proposal.replacingUnspecifiedDimensions()
        guard size.width.isFinite, size.height.isFinite else { return nil }
        guard let row = child as? TaskRowHost else { return size }
        let measured = row.controller.sizeThatFits(in: CGSize(width: size.width, height: .greatestFiniteMagnitude))
        return CGSize(width: size.width, height: measured.height)
    }
}

// Intrinsic-size examples are centered by the renderer; this shell fills the window.
@MainActor private final class WindowCanvas: NSHostingView<Workspace> {
    private var edges: [NSLayoutConstraint] = []
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NSLayoutConstraint.deactivate(edges)
        guard let container = window?.contentView, isDescendant(of: container) else { edges = []; return }
        edges = [widthAnchor.constraint(equalTo: container.widthAnchor), heightAnchor.constraint(equalTo: container.heightAnchor)]
        NSLayoutConstraint.activate(edges)
    }
}

@MainActor private func pane<V: View>(_ name: String, _ root: V) -> NSHostingView<V> {
    let view = NSHostingView(rootView: root)
    view.identifier = NSUserInterfaceItemIdentifier(name)
    view.sizingOptions = []
    view.safeAreaRegions = []
    return view
}

@MainActor package let workspaceRegistrations: [NativeViewRegistration] = [
    NativeViewRegistration(name: "NotebookWindow", make: { (props: WindowProps, send: @escaping WorkspaceSend) -> WindowCanvas in
        let view = WindowCanvas(rootView: Workspace(props: props, send: send, children: NotebookChildren()))
        view.sizingOptions = []
        view.safeAreaRegions = []
        return view
    }, update: { $0.rootView.props = $1 },
       insertChild: { view, child, _ in view.rootView.children.insert(child) },
       removeChild: { view, child in view.rootView.children.remove(child) }),
    NativeViewRegistration(name: "NotebookSidebar", make: { (props: SidebarProps, send: @escaping WorkspaceSend) in
        pane("NotebookSidebar", WorkspaceSidebar(props: props, send: send))
    }, update: { $0.rootView.props = $1 }),
    NativeViewRegistration(name: "NotebookQueue", make: { (props: QueueProps, send: @escaping WorkspaceSend) in
        pane("NotebookQueue", WorkspaceQueue(props: props, send: send, children: NotebookChildren()))
    }, update: { $0.rootView.props = $1 },
       insertChild: { view, child, _ in view.rootView.children.insert(child) },
       removeChild: { view, child in view.rootView.children.remove(child) }),
    NativeViewRegistration(name: "NotebookReader", make: { (props: ReaderProps, send: @escaping WorkspaceSend) in
        pane("NotebookReader", WorkspaceReader(props: props, send: send, children: NotebookChildren()))
    }, update: { $0.rootView.props = $1 },
       insertChild: { view, child, _ in view.rootView.children.insert(child) },
       removeChild: { view, child in view.rootView.children.remove(child) }),
    NativeViewRegistration(name: "NotebookTaskRow", make: { (props: RowProps, send: @escaping WorkspaceSend) in
        TaskRowHost(props: props, send: send)
    }, update: { view, props in view.controller.rootView.props = props })
]

private struct WorkspaceBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct Workspace: View {
    var props: WindowProps
    let send: WorkspaceSend
    @ObservedObject var children: NotebookChildren

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if props.showSidebar {
                    children.slot("NotebookSidebar").frame(width: max(174, min(244, geometry.size.width * 0.17)))
                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.10))
                    Divider().opacity(0.5)
                }
                children.slot("NotebookQueue")
                    .padding(.top, props.showSidebar ? 0 : 36)
                    .frame(width: min(365, max(272, geometry.size.width * 0.255)))
                children.slot("NotebookReader")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                ZStack {
                    WorkspaceBackdrop()
                    LinearGradient(colors: [.cyan.opacity(0.09), .clear, .orange.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .overlay(alignment: .topLeading) {
                Button { send(.toggledSidebar) } label: { Image(systemName: "sidebar.left").frame(width: 28, height: 22) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(props.showSidebar ? "Hide sidebar" : "Show sidebar")
                    .padding(.leading, 97).padding(.top, 15)
            }
        }
        .ignoresSafeArea()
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
            .padding(.horizontal, 10).padding(.top, 52).padding(.bottom, 10)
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
