import SwiftUI

/// Immutable rendering values. JSON, hex strings and per-element rules are handled only on a bridge write.
final class NativeStyle: Decodable {
    let spacing: Double?
    let alignment: StyleAlignment?
    let padding: Double?
    let cornerRadius: Double?
    let fill: Color?
    let border: (color: Color, width: Double)?
    let font: Font?
    let foreground: Color?
    let tint: Color?

    static func decode(_ json: String, for kind: String) throws -> NativeStyle {
        let style = try JSONDecoder().decode(NativeStyle.self, from: Data(json.utf8))
        if style.spacing != nil && kind != "stack" && kind != "row" { throw InvalidStyle("spacing requires stack or row") }
        if let alignment = style.alignment {
            switch (kind, alignment) {
            case ("stack", .leading), ("stack", .center), ("stack", .trailing),
                 ("row", .top), ("row", .center), ("row", .bottom): break
            default: throw InvalidStyle("alignment '\(alignment.rawValue)' is not supported on <\(kind)>")
            }
        }
        if style.font != nil && kind != "label" { throw InvalidStyle("textStyle requires label") }
        if style.foreground != nil && kind != "label" { throw InvalidStyle("foreground requires label") }
        if style.tint != nil && kind != "button" && kind != "checkbox" && kind != "slider" {
            throw InvalidStyle("tint requires button, checkbox or slider")
        }
        return style
    }

    required init(from decoder: Decoder) throws {
        // Synthesized Codable ignores extra keys and treats an explicit null as omission. Inspect the
        // actual keys of this same decoder, using the generated records as the source of field names.
        try checkFields(decoder.container(keyedBy: Field.self), permitted: StyleWire.CodingKeys.self)
        let wire = try StyleWire(from: decoder)
        func dimension(_ n: Double, _ name: String) throws -> Double {
            guard n.isFinite && n >= 0 else { throw InvalidStyle("\(name) must be a finite, nonnegative number") }
            return n
        }
        spacing = try wire.spacing.map { try dimension($0, "spacing") }
        alignment = wire.alignment
        padding = try wire.padding.map { try dimension($0, "padding") }
        cornerRadius = try wire.cornerRadius.map { try dimension($0, "cornerRadius") }
        fill = try wire.fill?.color(at: "fill")
        border = try wire.border.map { (try $0.color.color(at: "border.color"), try dimension($0.width, "border.width")) }
        switch wire.textStyle {
        case .body: font = .body
        case .caption: font = .caption
        case .headline: font = .headline
        case .subheadline: font = .subheadline
        case .title: font = .title
        case nil: font = nil
        }
        foreground = try wire.foreground?.color(at: "foreground")
        tint = try wire.tint?.color(at: "tint")
    }

    var horizontalAlignment: HorizontalAlignment {
        switch alignment { case .center: .center; case .trailing: .trailing; default: .leading }
    }
    var verticalAlignment: VerticalAlignment {
        switch alignment { case .top: .top; case .bottom: .bottom; default: .center }
    }
}

private struct InvalidStyle: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private struct Field: CodingKey {
    let stringValue: String
    init(stringValue: String) { self.stringValue = stringValue }
    var intValue: Int? { nil }
    init?(intValue: Int) { return nil }
}

private func checkFields<Key: CodingKey>(_ fields: KeyedDecodingContainer<Field>, permitted: Key.Type) throws {
    for field in fields.allKeys {
        guard Key(stringValue: field.stringValue) != nil else { throw InvalidStyle("Unknown style field '\(field.stringValue)'") }
        guard try !fields.decodeNil(forKey: field) else { throw InvalidStyle("Style field '\(field.stringValue)' cannot be null") }
        switch field.stringValue {
        case "border":
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: field), permitted: StyleBorder.CodingKeys.self)
        case "fill", "foreground", "tint", "color":
            if let palette = try? fields.nestedContainer(keyedBy: Field.self, forKey: field) {
                try checkFields(palette, permitted: StylePalette.CodingKeys.self)
            }
        default: break
        }
    }
}

private extension StyleColor {
    func color(at path: String) throws -> Color {
        switch self {
        case .enumeration(.primary): return .primary
        case .enumeration(.secondary): return .secondary
        case .enumeration(.accent): return .accentColor
        case .stylePalette(let palette):
            return try Color(AdaptiveColor(light: hex(palette.light, at: "\(path).light"),
                                           dark: hex(palette.dark, at: "\(path).dark")))
        }
    }

    private func hex(_ text: String, at path: String) throws -> Color {
        let length = text.utf8.count, digits = text.dropFirst()
        guard (length == 7 || length == 9), text.first == "#", digits.allSatisfy(\.isHexDigit),
              var value = UInt32(digits, radix: 16) else { throw InvalidStyle("\(path) must be #RRGGBB or #RRGGBBAA") }
        if length == 7 { value = value << 8 | 0xff }
        func channel(_ shift: Int) -> Double { Double((value >> shift) & 0xff) / 255 }
        return Color(.sRGB, red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0))
    }
}

private struct AdaptiveColor: ShapeStyle, Hashable {
    let light, dark: Color
    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        (environment.colorScheme == .dark ? dark : light).resolve(in: environment)
    }
}
