#if os(macOS)
import ApplicationServices
import NotebookSync
import NotebookUI
import SwiftUI

struct WorkspaceQueue: View {
    var props: QueueProps
    let send: WorkspaceSend
    let children: [AnyView]
    @State private var localRing: String?
    @State private var adding = false
    @State private var draft = ""
    @Environment(NotebookClient.self) private var client
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var titleFocused: Bool

    var body: some View {
        let doneDocumentID = props.canArchive ? props.documentID : nil
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(props.section).font(.headline).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                ViewThatFits(in: .horizontal) {
                    filter.pickerStyle(.segmented).fixedSize()
                    filter.pickerStyle(.menu).fixedSize()
                }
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
                if let groups = children.first {
                    groups.environment(\.notebookLocalRing, $localRing)
                } else {
                    ContentUnavailableView("No matching tasks", systemImage: "checklist",
                                           description: Text("Try another view or due date."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var filter: some View {
        Picker("Due date filter", selection: Binding(get: { props.filter }, set: { send(.selectedFilter($0)) })) {
            ForEach(["All", "Today", "Upcoming"], id: \.self) { Text($0).tag($0) }
        }
        .labelsHidden()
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
}

struct WorkspaceReader: View {
    var props: ReaderProps
    let send: WorkspaceSend
    let children: [AnyView]
    @State private var localRing: String?
    @State private var textSize: CGFloat = 15
    @State private var showDetails = false

    var body: some View {
        VStack(spacing: 0) {
            if let article = children.first {
                ScrollViewReader { scroll in
                    VStack(spacing: 0) {
                        readerToolbar(scroll: scroll)
                        GeometryReader { viewport in
                            ScrollView {
                                article
                                    .font(.system(size: textSize)).lineSpacing(3).textSelection(.enabled)
                                    .environment(\.notebookLocalRing, $localRing)
                                    .padding(.horizontal, min(60, max(24, viewport.size.width * 0.072)))
                                    .padding(.top, 26).padding(.bottom, 50)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .id(props.documentID)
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

    private func readerToolbar(scroll: ScrollViewProxy) -> some View {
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
                .disabled(!props.hasChecklist)
                .accessibilityLabel("Go to checklist").help("Go to checklist")
            }
            .modifier(WorkspaceGlassCapsule())
            HStack(spacing: 0) {
                Button { showDetails.toggle() } label: {
                    Image(systemName: "note").frame(width: 29, height: 30)
                }
                .accessibilityLabel("Document details").help("Document details")
                .popover(isPresented: $showDetails) {
                    if children.count > 1 { children[1] }
                }
                Menu {
                    Button("Copy Document Title") {
                        var clipboard: Pasteboard?
                        if PasteboardCreate(kPasteboardClipboard as CFString, &clipboard) == noErr, let clipboard,
                           PasteboardClear(clipboard) == noErr {
                            PasteboardPutItemFlavor(clipboard, UnsafeMutableRawPointer(bitPattern: 1)!,
                                                    "public.utf8-plain-text" as CFString, Data(props.title.utf8) as CFData, PasteboardFlavorFlags(rawValue: 0))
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
}

struct WorkspaceProgressTitle: View {
    let props: ProgressTitleProps
    let send: WorkspaceSend
    let label: AnyView?
    @Environment(\.notebookLocalRing) private var localRing

    var body: some View {
        let title = NotebookProgressHeading(fraction: props.fraction, ringSize: props.selected == nil ? 24 : 16,
                                            spacing: props.selected == nil ? 9 : 12,
                                            animationDelay: localRing.wrappedValue == props.id ? 0 : 0.16) { label }
            .onChange(of: props.fraction) { if localRing.wrappedValue == props.id { localRing.wrappedValue = nil } }
        if let selected = props.selected {
            Button { send(.openedDocument(props.id)) } label: {
                title.lineLimit(1).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            title
        }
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
    let dueLabel: AnyView?
    @Environment(NotebookClient.self) private var client
    @Environment(\.notebookLocalRing) private var localRing
    private var task: WorkspaceTask { props.task }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painted: Bool
    @State private var requested: Bool?

    init(props: RowProps, send: @escaping WorkspaceSend, dueLabel: AnyView?) {
        self.props = props
        self.send = send
        self.dueLabel = dueLabel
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
        NotebookTaskRow(task.title, isDone: binding, due: task.due, paintedDone: painted, dueLabel: dueLabel,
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
