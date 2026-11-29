import SwiftUI

/// Runs one trusted, self-mounting JavaScriptCore bundle for the lifetime of this surface.
@MainActor
public struct EffectSwiftUISurface: View {
    private struct Source: Equatable {
        let script: String
        let registrations: [NativeViewRegistration]

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.script.utf8.elementsEqual(rhs.script.utf8) &&
                lhs.registrations.elementsEqual(rhs.registrations, by: { $0 === $1 })
        }
    }

    private let source: Source
    @State private var runtime: EffectSwiftUIRuntime?
    @State private var errorMessage: String?

    public init(script: String, registrations: [NativeViewRegistration] = []) {
        source = Source(script: script, registrations: registrations)
    }

    public var body: some View {
        ZStack {
            if let runtime { NodeView(node: runtime.root) }
            else if let errorMessage { Text(verbatim: errorMessage).textSelection(.enabled) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { load() }
        .onChange(of: source) { load() }
        .onDisappear {
            runtime?.close()
            runtime = nil
            errorMessage = nil
        }
    }

    private func load() {
        runtime?.close()
        do {
            runtime = try EffectSwiftUIRuntime(script: source.script, registrations: source.registrations)
            errorMessage = nil
        } catch {
            runtime = nil
            errorMessage = "EffectSwiftUI: \(error.localizedDescription)"
        }
    }
}

@MainActor
private struct NodeView: View {
    let node: NativeNode

    var body: some View {
        switch node.kind {
        case "root", "stack":
            VStack(alignment: .leading, spacing: 8) { children }
        case "row":
            HStack(spacing: 8) { children }
        case "button":
            Button(action: node.press) { Text(verbatim: node.text) }
                .keyboardShortcut(node.shortcut)
                .modifier(NodeFocus(node: node))
        case "checkbox":
            Toggle(isOn: Binding(get: { node.checked }, set: { node.change(checked: $0) })) { Text(verbatim: node.text) }
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif
                .keyboardShortcut(node.shortcut)
                .modifier(NodeFocus(node: node))
        case "slider":
            Slider(value: Binding(get: { node.value }, set: { node.change(value: $0) }), in: 0...1)
                .frame(width: 160)
                .accessibilityLabel(Text(verbatim: node.controlLabel))
                .modifier(NodeFocus(node: node))
        case "label", "text":
            Text(verbatim: node.text)
        default:
            if let build = node.customContent {
                build(node.children.map { AnyView(NodeView(node: $0).id(ObjectIdentifier($0))) })
            }
        }
    }

    private var children: some View {
        ForEach(node.children, id: \.self) { child in NodeView(node: child) }
    }
}

@MainActor
private struct NodeFocus: ViewModifier {
    let node: NativeNode
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content.focused($focused)
            .onAppear { apply() }
            .onChange(of: node.focusRevision) { apply() }
    }

    private func apply() {
        node.applyFocusRequest { if focused != $0 { focused = $0 } }
    }
}
