import EffectSnapshotUI
import SwiftUI

@MainActor enum NativeDrawing {
    static let registrations: [NativeViewRegistration] = [
        NativeViewRegistration(name: "EffectSwiftUI.VectorDrawing") { (p: VectorDrawingProps, _: @escaping @MainActor (Never) -> Void) in
            VectorDrawing(props: p)
        },
        NativeViewRegistration(name: "EffectSwiftUI.SemanticGroup", container: { (p: SemanticProps, _: @escaping @MainActor (Never) -> Void, children: [AnyView]) in
            HStack { Children(views: children) }.accessibilityElement(children: .combine).modifier(LabelSemantics(props: p))
        }),
        NativeViewRegistration(name: "EffectSwiftUI.ActionLabel", event: .bool) { (p: SemanticProps, emit, children) in
            Button { emit(true) } label: { ControlLabel(props: p, children: children) }
                .buttonStyle(.plain).modifier(LabelSemantics(props: p)).disabled(p.disabled == true)
        },
        NativeViewRegistration(name: "EffectSwiftUI.ToggleLabel", event: .bool) { (p: CheckedProps, emit, children) in
            let set: (Bool) -> Void = { if $0 != p.checked && p.label.disabled != true { emit($0) } }
            Button { set(!p.checked) } label: { ControlLabel(props: p.label, children: children) }
                .buttonStyle(.plain)
                .accessibilityRepresentation {
                    Toggle(isOn: Binding(get: { p.checked }, set: set)) { Text(verbatim: p.label.label) }
                        #if os(macOS)
                        .toggleStyle(.checkbox)
                        #else
                        .toggleStyle(.switch)
                        #endif
                        .modifier(LabelSemantics(props: p.label))
                }
                .disabled(p.label.disabled == true)
        },
        NativeViewRegistration(name: "EffectSwiftUI.AdaptiveLabelRow", container: { (p: Spacing, _: @escaping @MainActor (Never) -> Void, children: [AnyView]) in
            AdaptiveLabelRow(spacing: p.spacing, children: children)
        }),
        NativeViewRegistration(name: "EffectSwiftUI.StrikeLabel", container: { (p: Strike, _: @escaping @MainActor (Never) -> Void, children: [AnyView]) in
            HStack { Children(views: children) }.strikethrough(p.active)
        })
    ]
}

private struct SemanticProps: Decodable {
    let label: String
    let hint, identifier, value: String?
    let heading, selected, disabled, fillWidth: Bool?
    let percent: Double?, minHeight: CGFloat?
}
private struct CheckedProps: Decodable {
    let label: SemanticProps, checked: Bool
    enum Keys: CodingKey { case checked }
    init(from decoder: Decoder) throws {
        label = try SemanticProps(from: decoder)
        checked = try decoder.container(keyedBy: Keys.self).decode(Bool.self, forKey: .checked)
    }
}
private struct LabelSemantics: ViewModifier {
    let props: SemanticProps
    func body(content: Content) -> some View {
        let label = content.accessibilityLabel(Text(verbatim: props.label))
            .accessibilityHint(Text(verbatim: props.hint ?? ""))
            .accessibilityAddTraits(props.heading == true ? .isHeader : [])
            .accessibilityAddTraits(props.selected == true ? .isSelected : [])
        Group {
            if let p = props.percent { label.accessibilityValue(Text(p, format: .percent)) }
            else if let v = props.value { label.accessibilityValue(Text(verbatim: v)) }
            else { label }
        }
        .modifier(OptionalIdentifier(id: props.identifier))
    }
}
private struct OptionalIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id { content.accessibilityIdentifier(id) } else { content }
    }
}
private struct Children: View {
    let views: [AnyView]
    var body: some View { ForEach(views.indices, id: \.self) { views[$0] } }
}
private struct ControlLabel: View {
    let props: SemanticProps, children: [AnyView]
    var body: some View {
        HStack { Children(views: children) }
            #if os(iOS)
            .frame(minWidth: 44, maxWidth: props.fillWidth == true ? .infinity : nil,
                   minHeight: max(44, props.minHeight ?? 0), alignment: props.fillWidth == true ? .leading : .center)
            #else
            .frame(maxWidth: props.fillWidth == true ? .infinity : nil, minHeight: props.minHeight, alignment: .leading)
            #endif
            .contentShape(Rectangle())
    }
}
private struct Strike: Decodable { let active: Bool }
private struct Spacing: Decodable { let spacing: CGFloat }
private struct AdaptiveLabelRow: View {
    let spacing: CGFloat, children: [AnyView]
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) :
            AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: spacing))
        layout { Children(views: children) }
    }
}
