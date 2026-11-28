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
    let pinned, archived: Bool
    let lead, body, launch: String
}

struct WorkspaceProps: Decodable {
    let tasks: [WorkspaceTask]
    let documents: [WorkspaceDocument]
    let documentID, section, filter, query: String

    var selectedDocument: WorkspaceDocument? { documents.first { $0.id == documentID } }

    func includes(_ doc: WorkspaceDocument, in section: String) -> Bool {
        if section == "Archive" { return doc.archived }
        guard !doc.archived else { return false }
        switch section {
        case "Tasks": return tasks.contains { $0.documentID == doc.id }
        case "Pinned": return doc.pinned
        case "Travel": return ["Travel", "Japan", "Dolomites"].contains(doc.space)
        default: return doc.space == section || doc.tags.contains(section)
        }
    }

    var visibleDocuments: [WorkspaceDocument] {
        documents.filter { doc in
            includes(doc, in: section) && (!visibleTasks(for: doc.id).isEmpty ||
                (filter == "All" && (query.isEmpty || doc.title.localizedCaseInsensitiveContains(query))))
        }
    }

    func visibleTasks(for id: String) -> [WorkspaceTask] {
        let matchesTitle = documents.first { $0.id == id }?.title.localizedCaseInsensitiveContains(query) == true
        return tasks.filter { task in
            task.documentID == id && (filter == "All" || (!task.done && (filter == "Today" ? task.due == "Today" : !task.due.isEmpty && task.due != "Today"))) &&
                (query.isEmpty || matchesTitle || task.title.localizedCaseInsensitiveContains(query))
        }
    }
}

private struct WorkspaceEvent: Encodable { let action, value: String }

// The renderer centers intrinsic-size examples. This particular native leaf is a window-sized canvas.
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

@MainActor let workspaceRegistration = NativeViewRegistration(name: "KestrelWorkspace", make: {
    (props: WorkspaceProps, emit: @escaping @MainActor (WorkspaceEvent) -> Void) -> WindowCanvas in
    let view = WindowCanvas(rootView: Workspace(props: props, send: { emit(WorkspaceEvent(action: $0, value: $1)) }))
    view.sizingOptions = []
    return view
}, update: { view, props in view.rootView.props = props })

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
    var props: WorkspaceProps
    let send: (String, String) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var showSidebar = true
    @State private var composing = false
    @State private var note = ""

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if showSidebar {
                    sidebar.frame(width: max(174, min(244, geometry.size.width * 0.17)))
                        .background(Color(nsColor: .windowBackgroundColor).opacity(0.10))
                    Divider().opacity(0.5)
                }
                WorkspaceQueue(props: props, send: send)
                    .padding(.top, showSidebar ? 0 : 36)
                    .frame(width: min(365, max(272, geometry.size.width * 0.255)))
                WorkspaceReader(props: props, send: send)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background {
                ZStack {
                    WorkspaceBackdrop()
                    LinearGradient(colors: [.cyan.opacity(0.09), .clear, .orange.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .overlay(alignment: .topLeading) {
                Button { showSidebar.toggle() } label: { Image(systemName: "sidebar.left").frame(width: 28, height: 22) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel(showSidebar ? "Hide sidebar" : "Show sidebar")
                    .padding(.leading, 97).padding(.top, 15)
            }
        }
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search workspace…", text: Binding(get: { props.query }, set: { send("query", $0) }))
                    .textFieldStyle(.plain).accessibilityLabel("Search workspace")
                if !props.query.isEmpty {
                    Button { send("query", "") } label: { Image(systemName: "xmark.circle.fill") }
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
                            Button("Add to Inbox") { send("note", note); composing = false }
                                .disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }.padding(16).frame(width: 300)
                    }
                    row("Inbox", "tray", .secondary)
                    row("Tasks", "checklist", .primary)
                    row("Pinned", "pin", .secondary)
                    row("Archive", "archivebox", .secondary)
                    heading("Spaces")
                    ForEach(spaces, id: \.0) { item in row(item.0, item.1, item.2) }
                    heading("Tags")
                    ForEach(Array(Set(props.documents.flatMap(\.tags))).sorted(), id: \.self) { tag in row(tag, "tag", .secondary) }
                }.padding(.horizontal, 8)
            }.scrollIndicators(.hidden)
        }.frame(maxHeight: .infinity, alignment: .top)
    }

    private var spaces: [(String, String, Color)] {
        [("Kestrel", "flask", .green), ("Journal", "book.closed", .purple), ("Ideas", "lightbulb", .orange),
         ("Reading", "book", .teal), ("Recipes", "carrot", .orange), ("Travel", "suitcase", .mint),
         ("Japan", "globe.asia.australia", .pink), ("Dolomites", "mountain.2", .blue), ("Health", "leaf", .green)]
    }

    private func heading(_ label: String) -> some View {
        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 8).padding(.top, 16).padding(.bottom, 4)
    }

    private func row(_ name: String, _ icon: String, _ tint: Color) -> some View {
        let selected = props.section == name
        let docs = props.documents.filter { props.includes($0, in: name) }
        let count = name == "Tasks" ? props.tasks.filter { t in !t.done && docs.contains { $0.id == t.documentID } }.count : docs.count
        return Button { send("section", name) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(tint).frame(width: 16)
                    .padding(.leading, name == "Japan" || name == "Dolomites" ? 16 : 0)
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
