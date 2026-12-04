// This file was generated from JSON Schema using quicktype, do not modify it directly.
// To parse the JSON, add this file to your project and do:
//
//   let styleWire = try? JSONDecoder().decode(StyleWire.self, from: jsonData)

import Foundation

// MARK: - StyleWire
struct StyleWire: Codable {
    let alignment: StyleAlignment?
    let aspectRatio: AspectRatio?
    let blur: StyleBlur?
    let border: StyleBorder?
    let brightness: Double?
    let clipped: StyleClip?
    let contrast: Double?
    let cornerRadius: Double?
    let editorBackgroundHidden: Bool?
    let fill: StyleColor?
    let fixedSize: FixedSize?
    let foreground: StyleColor?
    let frameAlignment: StyleAlignment?
    let grayscale: Double?
    let gridCellColumns: Double?
    let height: Double?
    let idealHeight: Double?
    let idealWidth: Double?
    let layoutPriority: Double?
    let linearGradient: StyleLinearGradient?
    let maxHeight: FrameLimit?
    let maxWidth: FrameLimit?
    let minHeight: Double?
    let minWidth: Double?
    let opacity: Double?
    let padding: Padding?
    let saturation: Double?
    let spacing: Double?
    let textInset: Double?
    let textStyle: StyleText?
    let tint: StyleColor?
    let width: Double?
    let zIndex: Double?

    enum CodingKeys: String, CodingKey {
        case alignment = "alignment"
        case aspectRatio = "aspectRatio"
        case blur = "blur"
        case border = "border"
        case brightness = "brightness"
        case clipped = "clipped"
        case contrast = "contrast"
        case cornerRadius = "cornerRadius"
        case editorBackgroundHidden = "editorBackgroundHidden"
        case fill = "fill"
        case fixedSize = "fixedSize"
        case foreground = "foreground"
        case frameAlignment = "frameAlignment"
        case grayscale = "grayscale"
        case gridCellColumns = "gridCellColumns"
        case height = "height"
        case idealHeight = "idealHeight"
        case idealWidth = "idealWidth"
        case layoutPriority = "layoutPriority"
        case linearGradient = "linearGradient"
        case maxHeight = "maxHeight"
        case maxWidth = "maxWidth"
        case minHeight = "minHeight"
        case minWidth = "minWidth"
        case opacity = "opacity"
        case padding = "padding"
        case saturation = "saturation"
        case spacing = "spacing"
        case textInset = "textInset"
        case textStyle = "textStyle"
        case tint = "tint"
        case width = "width"
        case zIndex = "zIndex"
    }
}

enum StyleAlignment: String, Codable {
    case bottom = "bottom"
    case bottomLeading = "bottomLeading"
    case bottomTrailing = "bottomTrailing"
    case center = "center"
    case leading = "leading"
    case top = "top"
    case topLeading = "topLeading"
    case topTrailing = "topTrailing"
    case trailing = "trailing"
}

enum AspectRatio: Codable {
    case enumeration(StyleContentMode)
    case styleAspectRatio(StyleAspectRatio)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(StyleContentMode.self) {
            self = .enumeration(x)
            return
        }
        if let x = try? container.decode(StyleAspectRatio.self) {
            self = .styleAspectRatio(x)
            return
        }
        throw DecodingError.typeMismatch(AspectRatio.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for AspectRatio"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .enumeration(let x):
            try container.encode(x)
        case .styleAspectRatio(let x):
            try container.encode(x)
        }
    }
}

// MARK: - StyleAspectRatio
struct StyleAspectRatio: Codable {
    let contentMode: StyleContentMode
    let ratio: Double?

    enum CodingKeys: String, CodingKey {
        case contentMode = "contentMode"
        case ratio = "ratio"
    }
}

enum StyleContentMode: String, Codable {
    case fill = "fill"
    case fit = "fit"
}

// MARK: - StyleBlur
struct StyleBlur: Codable {
    let opaque: Bool?
    let radius: Double

    enum CodingKeys: String, CodingKey {
        case opaque = "opaque"
        case radius = "radius"
    }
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

// MARK: - StyleClip
struct StyleClip: Codable {
    let antialiased: Bool?

    enum CodingKeys: String, CodingKey {
        case antialiased = "antialiased"
    }
}

enum FixedSize: Codable {
    case bool(Bool)
    case styleFixedAxes(StyleFixedAxes)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(Bool.self) {
            self = .bool(x)
            return
        }
        if let x = try? container.decode(StyleFixedAxes.self) {
            self = .styleFixedAxes(x)
            return
        }
        throw DecodingError.typeMismatch(FixedSize.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for FixedSize"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let x):
            try container.encode(x)
        case .styleFixedAxes(let x):
            try container.encode(x)
        }
    }
}

// MARK: - StyleFixedAxes
struct StyleFixedAxes: Codable {
    let horizontal: Bool
    let vertical: Bool

    enum CodingKeys: String, CodingKey {
        case horizontal = "horizontal"
        case vertical = "vertical"
    }
}

// MARK: - StyleLinearGradient
struct StyleLinearGradient: Codable {
    let endPoint: StyleAlignment
    let startPoint: StyleAlignment
    let stops: [StyleGradientStop]

    enum CodingKeys: String, CodingKey {
        case endPoint = "endPoint"
        case startPoint = "startPoint"
        case stops = "stops"
    }
}

// MARK: - StyleGradientStop
struct StyleGradientStop: Codable {
    let color: StyleColor
    let location: Double

    enum CodingKeys: String, CodingKey {
        case color = "color"
        case location = "location"
    }
}

enum FrameLimit: Codable {
    case double(Double)
    case enumeration(FrameLimitEnum)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(Double.self) {
            self = .double(x)
            return
        }
        if let x = try? container.decode(FrameLimitEnum.self) {
            self = .enumeration(x)
            return
        }
        throw DecodingError.typeMismatch(FrameLimit.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for FrameLimit"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .double(let x):
            try container.encode(x)
        case .enumeration(let x):
            try container.encode(x)
        }
    }
}

enum FrameLimitEnum: String, Codable {
    case fill = "fill"
}

enum Padding: Codable {
    case double(Double)
    case styleInsets(StyleInsets)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let x = try? container.decode(Double.self) {
            self = .double(x)
            return
        }
        if let x = try? container.decode(StyleInsets.self) {
            self = .styleInsets(x)
            return
        }
        throw DecodingError.typeMismatch(Padding.self, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Wrong type for Padding"))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .double(let x):
            try container.encode(x)
        case .styleInsets(let x):
            try container.encode(x)
        }
    }
}

// MARK: - StyleInsets
struct StyleInsets: Codable {
    let bottom: Double?
    let leading: Double?
    let top: Double?
    let trailing: Double?

    enum CodingKeys: String, CodingKey {
        case bottom = "bottom"
        case leading = "leading"
        case top = "top"
        case trailing = "trailing"
    }
}

enum StyleText: String, Codable {
    case body = "body"
    case callout = "callout"
    case caption = "caption"
    case caption2 = "caption2"
    case footnote = "footnote"
    case headline = "headline"
    case largeTitle = "largeTitle"
    case subheadline = "subheadline"
    case title = "title"
    case title2 = "title2"
    case title3 = "title3"
}
