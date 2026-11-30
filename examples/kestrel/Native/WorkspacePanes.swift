#if os(macOS)
import ApplicationServices
import NotebookSync
import NotebookUI
import SwiftUI

struct WorkspaceQueue: View {
    private struct RowKey: Hashable {
        let documentID, taskID: String
    }
    var props: QueueProps
    let send: WorkspaceSend
    private let children: [RowKey: AnyView]
    @State private var localRing: String?
    @State private var adding = false
    @State private var draft = ""
    @Environment(NotebookClient.self) private var client
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var titleFocused: Bool

    init(props: QueueProps, send: @escaping WorkspaceSend, children: [AnyView]) {
        self.props = props
        self.send = send
        let keys = props.groups.lazy.flatMap { group in group.taskIDs.lazy.map { RowKey(documentID: group.id, taskID: $0) } }
        self.children = Dictionary(uniqueKeysWithValues: zip(keys, children))
    }

    var body: some View {
        let doneDocumentID = props.canArchive ? props.documentID : nil
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(props.section).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    ForEach(["All", "Today", "Upcoming"], id: \.self) { filter in
                        Button { send(.selectedFilter(filter)) } label: {
                            Text(filter).font(.system(size: 12, weight: props.filter == filter ? .semibold : .regular))
                                .padding(.horizontal, 8).frame(height: 23)
                                .background(props.filter == filter ? Color.primary.opacity(0.09) : .clear, in: Capsule())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(props.filter == filter ? .isSelected : [])
                    }
                }
                .padding(3).modifier(WorkspaceGlassCapsule())
                Menu {
                    Toggle("Show Completed", isOn: Binding(get: { props.showCompleted }, set: { send(.changedShowCompleted($0)) }))
                } label: {
                    Image(systemName: "ellipsis").frame(width: 30, height: 30)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .modifier(WorkspaceGlassCapsule())
                .accessibilityLabel("Task list options").help("Task list options")
            }
            .padding(.leading, 25).padding(.trailing, 12)
            .frame(height: 52)

            SwiftUI.Group {
                if props.groups.isEmpty {
                    ContentUnavailableView("No matching tasks", systemImage: "checklist",
                                           description: Text("Try another view or due date."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            ForEach(props.groups) { group in checklist(group) }
                        }
                        .padding(.leading, 25).padding(.trailing, 34).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if let id = doneDocumentID {
                HStack(spacing: 8) {
                    Text("\(props.selectedTitle) is done").foregroundStyle(.secondary).lineLimit(1)
                    Button("Archive") { send(.archivedDocument(id)) }
                        .buttonStyle(.plain).fontWeight(.semibold)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 12).frame(height: 30)
                .modifier(WorkspaceGlassCapsule())
                .transition(.opacity)
            }

            Button {
                draft = ""
                adding = true
            } label: {
                Label("New Task", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 166, height: 31)
            }
            .modifier(WorkspaceGlassButton())
            .disabled(!canAddTask)
            .popover(isPresented: $adding, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("New Task").font(.headline)
                    if !props.documentID.isEmpty {
                        Text(props.selectedTitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                    TextField("Task title", text: $draft)
                        .textFieldStyle(.roundedBorder).focused($titleFocused).onSubmit(addTask)
                    HStack {
                        Spacer()
                        Button("Cancel") { adding = false }.keyboardShortcut(.cancelAction)
                        Button("Add Task", action: addTask)
                            .keyboardShortcut(.defaultAction)
                            .disabled(!canAddTask || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16).frame(width: 280)
                .onAppear { titleFocused = true }
            }
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: doneDocumentID)
    }

    private var canAddTask: Bool {
        !props.documentID.isEmpty && (props.documentID != "alpine-trip" || client.isConnected)
    }

    private func addTask() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, canAddTask else { return }
        if props.documentID == "alpine-trip" {
            client.addTask(title)
        } else {
            send(.addedTask(documentID: props.documentID, title: title))
        }
        adding = false
    }

    private func checklist(_ group: QueueProps.Group) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Button {
                send(.openedDocument(group.id))
            } label: {
                NotebookTitle(group.title, fraction: group.fraction, font: .system(size: 15, weight: .semibold),
                              ringSize: 16, spacing: 12, animationDelay: localRing == group.id ? 0 : 0.16)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).contentShape(Rectangle())
                    .onChange(of: group.fraction) { if localRing == group.id { localRing = nil } }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(group.id == props.documentID ? .isSelected : [])

            ForEach(group.taskIDs, id: \.self) { id in children[RowKey(documentID: group.id, taskID: id)] }
                .environment(\.notebookLocalRing, $localRing)
        }
    }
}

struct WorkspaceReader: View {
    var props: ReaderProps
    let send: WorkspaceSend
    let children: [AnyView]
    @State private var localRing: String?
    @State private var textSize: CGFloat = 15
    @State private var showDetails = false

    init(props: ReaderProps, send: @escaping WorkspaceSend, children: [AnyView]) {
        self.props = props
        self.send = send
        self.children = children
    }

    var body: some View {
        VStack(spacing: 0) {
            if let document = props.document {
                ScrollViewReader { scroll in
                    VStack(spacing: 0) {
                        readerToolbar(document, scroll: scroll)
                        GeometryReader { viewport in
                            ScrollView {
                                article(document)
                                    .padding(.horizontal, min(60, max(24, viewport.size.width * 0.072)))
                                    .padding(.top, 26).padding(.bottom, 50)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .id(document.id)
                        }
                    }
                }
            } else {
                ContentUnavailableView("No document selected", systemImage: "doc.text",
                                       description: Text("Choose a document in the task list to read it here."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func readerToolbar(_ document: WorkspaceDocument, scroll: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            Button { send(.closedDocument) } label: {
                Image(systemName: "xmark").frame(width: 30, height: 30)
            }
            .modifier(WorkspaceGlassCapsule())
            .accessibilityLabel("Close document").help("Close document")
            Spacer()
            HStack(spacing: 0) {
                Menu {
                    Picker("Text size", selection: $textSize) {
                        Text("Small").tag(CGFloat(13))
                        Text("Standard").tag(CGFloat(15))
                        Text("Large").tag(CGFloat(18))
                    }
                } label: {
                    Text("Aa").font(.system(size: 13, weight: .semibold))
                }
                .menuStyle(.borderlessButton).fixedSize().padding(.leading, 8)
                .accessibilityLabel("Reader text size").help("Reader text size")
                Button { scroll.scrollTo("checklist", anchor: .top) } label: {
                    Image(systemName: "checklist").frame(width: 29, height: 30)
                }
                .disabled(props.taskIDs.isEmpty)
                .accessibilityLabel("Go to checklist").help("Go to checklist")
            }
            .modifier(WorkspaceGlassCapsule())
            HStack(spacing: 0) {
                Button { showDetails.toggle() } label: {
                    Image(systemName: "note").frame(width: 29, height: 30)
                }
                .accessibilityLabel("Document details").help("Document details")
                .popover(isPresented: $showDetails) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(document.title).font(.headline)
                        Text(document.space).foregroundStyle(.secondary)
                        if !document.tags.isEmpty { Text(document.tags.joined(separator: "  ")) }
                    }
                    .padding(14)
                }
                Menu {
                    Button("Copy Document Title") {
                        var clipboard: Pasteboard?
                        if PasteboardCreate(kPasteboardClipboard as CFString, &clipboard) == noErr, let clipboard,
                           PasteboardClear(clipboard) == noErr {
                            PasteboardPutItemFlavor(clipboard, UnsafeMutableRawPointer(bitPattern: 1)!,
                                                    "public.utf8-plain-text" as CFString, Data(document.title.utf8) as CFData, PasteboardFlavorFlags(rawValue: 0))
                        }
                    }
                    Button("Close Document") { send(.closedDocument) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 29, height: 30)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Document options").help("Document options")
            }
            .modifier(WorkspaceGlassCapsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).frame(height: 52)
    }

    private func article(_ document: WorkspaceDocument) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            NotebookTitle(document.title, fraction: props.fraction, font: .system(size: textSize + 13, weight: .bold),
                          animationDelay: localRing == document.id ? 0 : 0.16)
                .tracking(-0.5)
                .onChange(of: props.fraction) { if localRing == document.id { localRing = nil } }

            if !props.taskIDs.isEmpty {
                Text(document.nextStop.isEmpty ? "Checklist" : "Before we go")
                    .font(.system(size: textSize + 3, weight: .semibold))
                    .accessibilityAddTraits(.isHeader).padding(.top, 40).padding(.bottom, 7)
                    .id("checklist")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(zip(props.taskIDs, children)), id: \.0) { $0.1 }
                        .environment(\.notebookLocalRing, $localRing)
                        .font(.system(size: textSize))
                }
                .padding(.leading, -2)
            }

            if !document.lead.isEmpty || !document.body.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    if !document.nextStop.isEmpty { heading("The route").padding(.bottom, 8) }
                    if !document.lead.isEmpty { Text(document.lead).fontWeight(.bold) }
                    if !document.body.isEmpty { Text(document.body) }
                }
                .padding(.top, props.taskIDs.isEmpty ? 36 : 56)
            }

            if !document.nextStop.isEmpty {
                VStack(alignment: .leading, spacing: 24) {
                    heading("First stop").padding(.bottom, 4)
                    Text(document.nextStop)
                }
                .padding(.top, 32)
            }
        }
        .font(.system(size: textSize)).lineSpacing(3)
        .textSelection(.enabled)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: textSize + 7, weight: .bold)).tracking(-0.45).accessibilityAddTraits(.isHeader)
    }

}

private struct LocalRingKey: EnvironmentKey {
    static let defaultValue: Binding<String?> = .constant(nil)
}

private extension EnvironmentValues {
    var notebookLocalRing: Binding<String?> {
        get { self[LocalRingKey.self] }
        set { self[LocalRingKey.self] = newValue }
    }
}

struct WorkspaceTaskRow: View {
    var props: RowProps
    let send: WorkspaceSend
    @Environment(NotebookClient.self) private var client
    @Environment(\.notebookLocalRing) private var localRing
    private var task: WorkspaceTask { props.task }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painted: Bool
    @State private var requested: Bool?

    init(props: RowProps, send: @escaping WorkspaceSend) {
        self.props = props
        self.send = send
        _painted = State(initialValue: props.task.done)
    }

    var body: some View {
        let binding = Binding(get: { task.done }, set: { value in
            guard value != task.done, task.documentID != "alpine-trip" || client.isConnected else { return }
            requested = value
            localRing.wrappedValue = task.documentID
            if task.documentID == "alpine-trip" {
                client.setDone(task.id, done: value)
            } else {
                send(.setLocalTaskDone(documentID: task.documentID, taskID: task.id, done: value))
            }
        })
        NotebookTaskRow(task.title, isDone: binding, due: task.due, paintedDone: painted,
                        openDocument: props.inQueue ? { send(.openedDocument(task.documentID)) } : nil)
            .disabled(task.documentID == "alpine-trip" && !client.isConnected)
            .task(id: task.done) {
                // Only the other pane's paint waits; a reversal cancels this sleep.
                let local = requested == task.done
                requested = nil
                guard painted != task.done else { return }
                if !local && !reduceMotion {
                    do { try await Task.sleep(for: .milliseconds(task.done ? 167 : 100)) }
                    catch { return }
                }
                painted = task.done
            }
    }
}

private struct WorkspaceGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
        #else
        content.background(.regularMaterial, in: Capsule())
        #endif
    }
}

private struct WorkspaceGlassButton: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.buttonStyle(.glass).buttonBorderShape(.capsule)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.buttonStyle(.plain).padding(.horizontal, 8).padding(.vertical, 3)
            .background(.regularMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.primary.opacity(0.10)) }
            .shadow(color: .black.opacity(0.10), radius: 5, y: 2)
    }
}
#endif
