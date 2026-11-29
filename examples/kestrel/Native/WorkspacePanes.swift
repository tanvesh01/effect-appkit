import AppKit
import SwiftUI

struct WorkspaceQueue: View {
    var props: QueueProps
    let send: WorkspaceSend
    @ObservedObject var children: NotebookChildren
    @State private var adding = false
    @State private var draft = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var titleFocused: Bool

    init(props: QueueProps, send: @escaping WorkspaceSend, children: NotebookChildren) {
        self.props = props
        self.send = send
        self.children = children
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
            .disabled(props.documentID.isEmpty)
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
                            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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

    private func addTask() {
        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !props.documentID.isEmpty else { return }
        send(.addedTask(title))
        adding = false
    }

    private func checklist(_ group: QueueProps.Group) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                send(.openedDocument(group.id))
            } label: {
                HStack(spacing: 12) {
                    CompletionRing(fraction: group.fraction,
                                   documentID: group.id, localRing: $children.localRing).frame(width: 16, height: 16)
                    Text(group.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(group.id == props.documentID ? .isSelected : [])

            ForEach(group.taskIDs, id: \.self) { id in children.slot(id) }
        }
    }
}

struct WorkspaceReader: View {
    var props: ReaderProps
    let send: WorkspaceSend
    @ObservedObject var children: NotebookChildren
    @State private var textSize: CGFloat = 15
    @State private var showDetails = false

    init(props: ReaderProps, send: @escaping WorkspaceSend, children: NotebookChildren) {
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
        .background(Color(nsColor: .textBackgroundColor))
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
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(document.title, forType: .string)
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
            HStack(spacing: 9) {
                CompletionRing(fraction: props.fraction,
                               documentID: document.id, localRing: $children.localRing).frame(width: 24, height: 24)
                Text(document.title).font(.system(size: textSize + 13, weight: .bold)).tracking(-0.5)
            }
            .accessibilityAddTraits(.isHeader)

            if !props.taskIDs.isEmpty {
                Text(document.nextStop.isEmpty ? "Checklist" : "Before we go")
                    .font(.system(size: textSize + 3, weight: .semibold))
                    .accessibilityAddTraits(.isHeader).padding(.top, 40).padding(.bottom, 7)
                    .id("checklist")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(props.taskIDs, id: \.self) { id in children.slot(id, textSize: textSize) }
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

// The renderer owns this visible host. Its controller measures multiline titles at
// the actual scroll-column width, not at an unconstrained intrinsic width.
@MainActor final class TaskRowHost: NSView {
    let controller: NSHostingController<WorkspaceTaskRow>

    init(props: RowProps, send: @escaping WorkspaceSend) {
        controller = NSHostingController(rootView: WorkspaceTaskRow(props: props, send: send))
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier(props.task.id)
        controller.sizingOptions = []
        controller.safeAreaRegions = []
        controller.view.frame = bounds
        controller.view.autoresizingMask = [.width, .height]
        addSubview(controller.view)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

struct WorkspaceTaskRow: View {
    var props: RowProps
    var textSize: CGFloat
    let send: WorkspaceSend
    var markLocal: ((String) -> Void)?
    private var task: WorkspaceTask { props.task }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var painted: Bool
    @State private var requested: Bool?

    init(props: RowProps, send: @escaping WorkspaceSend) {
        self.props = props
        self.send = send
        textSize = props.inQueue ? 13.5 : 15
        _painted = State(initialValue: props.task.done)
    }

    var body: some View {
        let checked = reduceMotion ? task.done : painted
        let binding = Binding(get: { task.done }, set: { value in
            guard value != task.done else { return }
            requested = value
            markLocal?(task.documentID)
            send(.toggledTask(task.id))
        })
        HStack(spacing: 12) {
            Toggle(isOn: binding) {
                if props.inQueue { title(checked: checked) }
                else { title(checked: checked).textSelection(.enabled) }
            }
                .toggleStyle(WorkspaceCheckbox(checked: checked, showsLabel: !props.inQueue))
                .accessibilityLabel(task.title)
                .accessibilityHint(task.due)
            if props.inQueue {
                Button { send(.openedDocument(task.documentID)) } label: {
                    title(checked: checked)
                        .frame(maxWidth: .infinity, minHeight: 40.5, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Open document")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineSpacing(props.inQueue ? 0 : 3)
        .task(id: task.done) {
            // The toggle's binding and AX value always use the committed model.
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

    private func title(checked: Bool) -> some View {
        let inQueue = props.inQueue
        return HStack(alignment: .firstTextBaseline, spacing: inQueue ? 7 : 10) {
            Text(task.title).font(.system(size: textSize))
                .lineLimit(inQueue ? 1 : nil).truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .strikethrough(checked)
                .opacity(checked ? (inQueue ? 0.42 : 0.28) : 1)
            if !task.due.isEmpty {
                let ink: Color = checked || !inQueue ? .secondary : .blue
                Text(task.due).font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .foregroundStyle(ink)
                    .background(ink.opacity(0.10), in: Capsule())
                    .opacity(checked ? 0.48 : 1)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.075), value: checked)
    }
}

private struct WorkspaceCheckbox: ToggleStyle {
    let checked: Bool
    let showsLabel: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                CheckboxGlyph(phase: checked ? 1 : 0)
                    .frame(width: 16, height: 16)
                    .animation(reduceMotion ? nil : .linear(duration: checked ? 0.18 : 0.05), value: checked)
                if showsLabel { configuration.label }
            }
            .frame(minHeight: 27).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { configuration.isOn }, set: { configuration.isOn = $0 })) {
                configuration.label
            }
            .toggleStyle(.checkbox)
        }
    }
}

private struct CheckStroke: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.width * 0.27, y: r.height * 0.53))
            p.addLine(to: CGPoint(x: r.width * 0.44, y: r.height * 0.69))
            p.addLine(to: CGPoint(x: r.width * 0.75, y: r.height * 0.34))
        }
    }
}

private struct CheckboxGlyph: View, Animatable {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        let box = RoundedRectangle(cornerRadius: 5.7, style: .continuous)
        let grow = min(1, max(0, (phase - 0.2) / 0.8))
        ZStack {
            box.strokeBorder(Color.primary.opacity(0.50), lineWidth: 1.35)
                .opacity(Double(max(0, 1 - phase * 4)))
            box.fill(.blue)
                .opacity(Double(min(1, phase * 5)))
                .scaleEffect(0.68 + 0.32 * (1 - pow(1 - grow, 2)))
            CheckStroke().trim(from: 0, to: min(1, max(0, (phase - 0.27) / 0.68)))
                .stroke(.white, style: StrokeStyle(lineWidth: 1.95, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct CompletionRing: View {
    let fraction: CGFloat
    let documentID: String
    @Binding var localRing: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Beyond one full turn the center expands and the white tick draws in.
        CompletionDial(phase: fraction == 1 ? 1.09 : fraction)
            .animation(reduceMotion ? nil : .easeInOut(duration: fraction == 1 ? 0.38 : 0.23)
                .delay(localRing == documentID ? 0 : 0.16), value: fraction)
            .onChange(of: fraction) {
                if localRing == documentID { localRing = nil }
            }
            .accessibilityHidden(true)
    }
}

private struct CompletionDial: View, Animatable {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let d = size.width, bounds = CGRect(origin: .zero, size: size)
            let center = CGPoint(x: bounds.midX, y: bounds.midY)
            let dots = max(0, 1 - phase * 30), seal = min(1, max(0, (phase - 1) / 0.09))
            let rim = Path(ellipseIn: bounds.insetBy(dx: d * 0.05, dy: d * 0.05))
            context.stroke(rim, with: .color(.blue.opacity(Double(dots))),
                           style: StrokeStyle(lineWidth: d * 0.095, lineCap: .round, dash: [0.01, d * 0.18]))
            context.stroke(rim, with: .color(.blue.opacity(Double(1 - dots))), lineWidth: d * 0.095)
            if phase > 0 {
                var sector = Path()
                sector.move(to: center)
                sector.addArc(center: center, radius: d * (0.30 + 0.20 * seal), startAngle: .degrees(-90),
                              endAngle: .degrees(-90 + 360 * Double(min(phase, 1))), clockwise: false)
                sector.closeSubpath()
                context.fill(sector, with: .color(.blue))
            }
            if seal > 0 {
                let check = CheckStroke().path(in: bounds).trimmedPath(from: 0, to: seal)
                context.stroke(check, with: .color(.white),
                               style: StrokeStyle(lineWidth: d * 0.13, lineCap: .round, lineJoin: .round))
            }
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
