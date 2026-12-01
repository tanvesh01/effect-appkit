// This file was generated from JSON Schema using quicktype, do not modify it directly.
// To parse the JSON, add this file to your project and do:
//
//   let styleWire = try? JSONDecoder().decode(StyleWire.self, from: jsonData)

import Foundation

// MARK: - StyleWire
struct StyleWire: Codable {
    let alignment: StyleAlignment?
    let border: StyleBorder?
    let cornerRadius: Double?
    let fill: StyleColor?
    let foreground: StyleColor?
    let padding: Double?
    let spacing: Double?
    let textStyle: StyleText?
    let tint: StyleColor?

    enum CodingKeys: String, CodingKey {
        case alignment = "alignment"
        case border = "border"
        case cornerRadius = "cornerRadius"
        case fill = "fill"
        case foreground = "foreground"
        case padding = "padding"
        case spacing = "spacing"
        case textStyle = "textStyle"
        case tint = "tint"
    }
}

enum StyleAlignment: String, Codable {
    case bottom = "bottom"
    case center = "center"
    case leading = "leading"
    case top = "top"
    case trailing = "trailing"
}

// MARK: - StyleBorder
struct StyleBorder: Codable {
    let color: StyleColor
    let width: Double

    enum CodingKeys: String, CodingKey {
        case color = "color"
        case width = "width"
    }
}

enum StyleColor: Codable {
    case enumeration(StyleRole)
    case stylePalette(StylePalette)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(StyleRole.self) {
            self = .enumeration(x)
            return
        }
        if let x = try? container.decode(StylePalette.self) {
            self = .stylePalette(x)
            return
        }
        throw DecodingError.typeMismatch(StyleColor.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for StyleColor"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .enumeration(let x):
            try container.encode(x)
        case .stylePalette(let x):
            try container.encode(x)
        }
    }
}

// MARK: - StylePalette
struct StylePalette: Codable {
    let dark: String
    let light: String

    enum CodingKeys: String, CodingKey {
        case dark = "dark"
        case light = "light"
    }
}

enum StyleRole: String, Codable {
    case accent = "accent"
    case primary = "primary"
    case secondary = "secondary"
}

enum StyleText: String, Codable {
    case body = "body"
    case caption = "caption"
    case headline = "headline"
    case subheadline = "subheadline"
    case title = "title"
}
