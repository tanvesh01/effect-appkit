import SwiftUI

public struct NotebookTaskLabel: View {
    private let title: String
    private let done: Bool
    private let due: String
    private let dueLabel: AnyView?

    public init(_ title: String, done: Bool, due: String = "", dueLabel: AnyView? = nil) {
        self.title = title
        self.done = done
        self.due = due
        self.dueLabel = dueLabel
    }

    public var body: some View {
        HStack(spacing: 12) {
            CheckboxGlyph(done: done)
            TaskText(title: title, done: done, due: due, inQueue: false, dueLabel: dueLabel)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? Text("Completed") : Text("Not completed"))
    }
}

public struct NotebookTaskRow: View {
    private let title: String
    @Binding private var isDone: Bool
    private let due: String
    private let paintedDone: Bool?
    private let dueLabel: AnyView?
    private let openDocument: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.font) private var font

    public init(_ title: String, isDone: Binding<Bool>, due: String = "", paintedDone: Bool? = nil,
                dueLabel: AnyView? = nil, openDocument: (() -> Void)? = nil) {
        self.title = title
        _isDone = isDone
        self.due = due
        self.paintedDone = paintedDone
        self.dueLabel = dueLabel
        self.openDocument = openDocument
    }

    public var body: some View {
        let checked = reduceMotion ? isDone : paintedDone ?? isDone
        HStack(spacing: 12) {
            Button { isDone.toggle() } label: {
                if openDocument != nil {
                    CheckboxGlyph(done: checked)
                        #if os(iOS)
                        .frame(width: 44, height: 44)
                        #else
                        .frame(minHeight: 27)
                        #endif
                        .contentShape(Rectangle())
                } else {
                    NotebookTaskLabel(title, done: checked, due: due, dueLabel: dueLabel)
                        .font(font)
                        #if os(iOS)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        #else
                        .textSelection(.enabled)
                        .frame(minHeight: 27)
                        #endif
                        .contentShape(Rectangle())
                }
            }
            .accessibilityRepresentation {
                // VoiceOver always reads and changes the committed value, not the animation phase.
                Toggle(title, isOn: $isDone)
                    #if os(macOS)
                    .toggleStyle(.checkbox)
                    #else
                    .toggleStyle(.switch)
                    #endif
                    .accessibilityHint(due)
            }
            if let openDocument {
                Button(action: openDocument) {
                    TaskText(title: title, done: checked, due: due, inQueue: true, dueLabel: dueLabel)
                        #if os(iOS)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        #else
                        .frame(maxWidth: .infinity, minHeight: 40.5, alignment: .leading)
                        #endif
                        .contentShape(Rectangle())
                }
                .help("Open document")
                .accessibilityHint("Open document")
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(macOS)
        .lineSpacing(openDocument == nil ? 3 : 0)
        #endif
    }
}

private struct TaskText: View {
    let title: String
    let done: Bool
    let due: String
    let inQueue: Bool
    let dueLabel: AnyView?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { textAndDue }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: inQueue ? 7 : 10) { textAndDue }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.075), value: done)
    }

    @ViewBuilder private var textAndDue: some View {
        let text = Text(title).strikethrough(done)
        #if os(macOS)
        if inQueue {
            text.font(.system(size: 13.5)).lineLimit(1).fixedSize(horizontal: false, vertical: true)
                .opacity(done ? 0.42 : 1)
        } else {
            text.fixedSize(horizontal: false, vertical: true).opacity(done ? 0.28 : 1)
        }
        #else
        text.foregroundStyle(done ? Color.secondary : Color.primary)
        #endif
        if let dueLabel {
            dueLabel.fixedSize().opacity(done ? 0.48 : 1)
        } else if !due.isEmpty {
            let ink: Color = done || !inQueue ? .secondary : .blue
            Text(due)
                #if os(macOS)
                .font(.system(size: 11, weight: .medium))
                #else
                .font(.caption2.weight(.medium))
                #endif
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 7).padding(.vertical, 2)
                .foregroundStyle(ink)
                .background(ink.opacity(0.10), in: Capsule())
                #if os(macOS)
                .opacity(done ? 0.48 : 1)
                #endif
        }
    }
}

private struct CheckboxGlyph: View {
    let done: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.controlSize) private var controlSize
    @ScaledMetric(relativeTo: .title3) private var largeSize: CGFloat = 22
    private var size: CGFloat { controlSize == .large ? largeSize : 16 }
    #else
    private let size: CGFloat = 16
    #endif

    var body: some View {
        CheckboxPaint(phase: done ? 1 : 0)
            .frame(width: size, height: size)
            .animation(reduceMotion ? nil : .linear(duration: done ? 0.18 : 0.05), value: done)
            .accessibilityHidden(true)
    }
}

private struct CheckboxPaint: View, Animatable {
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
            NotebookCheckmark().trim(from: 0, to: min(1, max(0, (phase - 0.27) / 0.68)))
                .stroke(.white, style: StrokeStyle(lineWidth: 1.95, lineCap: .round, lineJoin: .round))
        }
    }
}

struct NotebookCheckmark: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.width * 0.27, y: rect.height * 0.53))
            path.addLine(to: CGPoint(x: rect.width * 0.44, y: rect.height * 0.69))
            path.addLine(to: CGPoint(x: rect.width * 0.75, y: rect.height * 0.34))
        }
    }
}
