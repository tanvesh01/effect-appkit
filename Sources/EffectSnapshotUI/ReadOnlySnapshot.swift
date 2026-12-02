import SwiftUI
import WidgetKit

/// A closed, read-only view vocabulary. A snapshot cannot register handlers, evaluate code or perform I/O.
public struct ReadOnlySnapshot: Decodable {
    fileprivate enum Node: Decodable {
        case column(spacing: CGFloat, children: [Node])
        case row(children: [Node], spacing: CGFloat?, accentable: Bool?)
        case spacer
        case text(value: SnapshotMessage, font: SnapshotFont, secondary: Bool?, monospacedDigits: Bool?, lineLimit: Int?, fixedTextHeight: Bool?)
        case symbol(name: String)
        case vector(drawing: VectorDrawingProps, percentSlot: String?)
    }

    fileprivate let root: Node
    public let accessibilityLabel: SnapshotMessage
    fileprivate let fillHeight: Bool
}

public struct SnapshotMessage: Decodable {
    private enum Part: Decodable {
        case literal(String), slot(String)

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let literal = try? value.decode(String.self) { self = .literal(literal) }
            else {
                struct Reference: Decodable { let slot: String }
                self = .slot(try value.decode(Reference.self).slot)
            }
        }
    }

    private let parts: [Part]

    public init(from decoder: Decoder) throws {
        parts = try decoder.singleValueContainer().decode([Part].self)
    }

    public func resolve(_ values: [String: String]) -> String {
        parts.map { part in
            switch part {
            case .literal(let text): text
            case .slot(let key): values[key, default: ""]
            }
        }.joined()
    }
}

public enum SnapshotFont: String, Decodable {
    case caption, subheadline, boldSubheadline, headline

    public var font: Font {
        switch self {
        case .caption: .caption
        case .subheadline: .subheadline
        case .boldSubheadline: .subheadline.bold()
        case .headline: .headline
        }
    }
}

public struct BoundSnapshot {
    public let snapshot: ReadOnlySnapshot
    public let values: [String: String]
    public let percentages: [String: CGFloat]

    public init(_ snapshot: ReadOnlySnapshot, values: [String: String] = [:], percentages: [String: CGFloat] = [:]) {
        self.snapshot = snapshot
        self.values = values
        self.percentages = percentages
    }
}

public struct ReadOnlySnapshotView: View {
    let bound: BoundSnapshot
    public init(_ bound: BoundSnapshot) { self.bound = bound }

    public var body: some View {
        let snapshot = bound.snapshot
        render(snapshot.root)
            .frame(maxWidth: .infinity, maxHeight: snapshot.fillHeight ? .infinity : nil,
                   alignment: snapshot.fillHeight ? .topLeading : .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: snapshot.accessibilityLabel.resolve(bound.values)))
    }

    @ViewBuilder private func render(_ node: ReadOnlySnapshot.Node) -> some View {
        switch node {
        case .column(let spacing, let children):
            VStack(alignment: .leading, spacing: spacing) { nodes(children) }
        case .row(let children, let spacing, let accentable):
            HStack(spacing: spacing) { nodes(children) }.widgetAccentable(accentable == true)
        case .spacer: Spacer()
        case .text(let value, let font, let secondary, let digits, let lineLimit, let fixedTextHeight):
            let text = Text(verbatim: value.resolve(bound.values)).font(font.font)
            Group {
                if digits == true { text.monospacedDigit() } else { text }
            }
            .foregroundStyle(secondary == true ? Color.secondary : Color.primary)
            .lineLimit(lineLimit)
            #if os(macOS)
            .fixedSize(horizontal: false, vertical: fixedTextHeight == true)
            #endif
        case .symbol(let name):
            Image(systemName: name).foregroundStyle(.tint).widgetAccentable().accessibilityHidden(true)
        case .vector(let drawing, let slot):
            VectorDrawing(props: drawing, percent: slot.flatMap { bound.percentages[$0] })
        }
    }

    private func nodes(_ children: [ReadOnlySnapshot.Node]) -> some View {
        ForEach(children.indices, id: \.self) { index in AnyView(render(children[index])) }
    }
}

public struct SnapshotWidgetView: View {
    private let project: (WidgetFamily, Bool) -> BoundSnapshot?
    private let tint: Color
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(tint: Color, project: @escaping (WidgetFamily, Bool) -> BoundSnapshot?) {
        self.tint = tint
        self.project = project
    }

    public var body: some View {
        Group {
            if let bound = project(family, typeSize.isAccessibilitySize) { ReadOnlySnapshotView(bound) }
            else { Text("Widget layout unavailable") }
        }
        .tint(renderingMode == .fullColor ? tint : .primary)
        .containerBackground(.background, for: .widget)
    }
}
