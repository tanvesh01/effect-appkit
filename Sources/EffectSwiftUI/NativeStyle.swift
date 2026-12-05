import SwiftUI

/// Immutable rendering values. JSON, hex strings and per-element rules are handled only on a bridge write.
final class NativeStyle: Decodable {
    let editorBackgroundHidden: Bool?
    let textInset: CGFloat?
    let width, height: CGFloat?
    let minWidth, idealWidth, maxWidth, minHeight, idealHeight, maxHeight: CGFloat?
    /// The built-in's position inside its fixed and flexible frames. SwiftUI's default is center.
    let frameAlignment: Alignment
    /// Axes fixed at the built-in's ideal size. `true` means both, like View.fixedSize(); omitted or false means neither.
    let fixedSize: (horizontal: Bool, vertical: Bool)
    /// View.aspectRatio(_:contentMode:). A nil ratio keeps the view's own aspect ratio, so "fit" and "fill"
    /// are scaledToFit() and scaledToFill(). Omitted applies no aspect-ratio modifier at all. Images and shapes only.
    let aspectRatio: (ratio: CGFloat?, contentMode: ContentMode)?
    /// View.layoutPriority(_:) takes any Double; SwiftUI's default is 0 and negative values shrink first.
    let layoutPriority: Double?
    let zIndex: Double?
    let clipAntialiased: Bool? // nil omits the modifier; false still clips.
    let spacing: Double?
    let gridCellColumns: Int?
    let alignment: StyleAlignment?
    /// A number pads every edge equally. In an object, a missing edge is 0, not SwiftUI's platform default,
    /// and leading/trailing follow the layout direction like EdgeInsets.
    let padding: EdgeInsets?
    let cornerRadius: Double?
    let fill: Color?
    let linearGradient: LinearGradient?
    let border: (color: Color, width: Double)?
    let font: Font?
    let foreground: Color?
    let tint: Color?
    let opacity, brightness, saturation, contrast, grayscale: Double?
    let blur: (radius: CGFloat, opaque: Bool)?

    static func decode(_ json: String, for kind: String) throws -> NativeStyle {
        let style = try JSONDecoder().decode(NativeStyle.self, from: Data(json.utf8))
        if style.editorBackgroundHidden != nil && !StyleControls.editorBackgroundHidden.contains(kind) { throw InvalidStyle("editorBackgroundHidden requires textEditor") }
        if style.textInset != nil && !StyleControls.textInset.contains(kind) { throw InvalidStyle("textInset requires textEditor") }
        if style.spacing != nil && !StyleControls.spacing.contains(kind) { throw InvalidStyle("spacing is not supported on <\(kind)>") }
        if let alignment = style.alignment {
            switch (kind, alignment) {
            case ("stack", .leading), ("stack", .center), ("stack", .trailing),
                 ("row", .top), ("row", .center), ("row", .bottom), ("zStack", _): break
            default: throw InvalidStyle("alignment '\(alignment.rawValue)' is not supported on <\(kind)>")
            }
        }
        if style.font != nil && !StyleControls.textStyle.contains(kind) { throw InvalidStyle("textStyle is not supported on <\(kind)>") }
        if style.foreground != nil && !StyleControls.foreground.contains(kind) {
            throw InvalidStyle("foreground is not supported on <\(kind)>")
        }
        // aspectRatio has no inert value, so its modifier is conditional and adding or removing it remounts
        // the view. Only stateless, childless views take it.
        if style.aspectRatio != nil && !StyleControls.aspectRatio.contains(kind) {
            throw InvalidStyle("aspectRatio requires an image or a shape")
        }
        if style.clipAntialiased != nil && !StyleControls.clipped.contains(kind) {
            throw InvalidStyle("clipped requires an image or a shape")
        }
        if style.tint != nil && !StyleControls.tint.contains(kind) {
            throw InvalidStyle("tint requires button, checkbox or slider")
        }
        return style
    }

    required init(from decoder: Decoder) throws {
        // Synthesized Codable ignores extra keys and treats an explicit null as omission. Inspect the
        // actual keys of this same decoder, using the generated records as the source of field names.
        try checkFields(decoder.container(keyedBy: Field.self), permitted: StyleWire.CodingKeys.self)
        let wire = try StyleWire(from: decoder)
        // Bounds are generated from schema/style.schema.json into StyleBounds.swift.
        func number(_ n: Double, _ name: String, _ range: some RangeExpression<Double> & CustomStringConvertible) throws -> Double {
            guard n.isFinite && range.contains(n) else { throw InvalidStyle("\(name) must be a finite number in \(range)") }
            return n
        }
        func limit(_ value: FrameLimit, _ name: String, _ range: ClosedRange<Double>) throws -> CGFloat {
            switch value {
            case .double(let points): return try number(points, name, range)
            case .enumeration(.fill): return .infinity
            }
        }
        editorBackgroundHidden = wire.editorBackgroundHidden
        textInset = try wire.textInset.map { CGFloat(try number($0, "textInset", StyleBounds.textInset)) }
        width = try wire.width.map { CGFloat(try number($0, "width", StyleBounds.width)) }
        height = try wire.height.map { CGFloat(try number($0, "height", StyleBounds.height)) }
        minWidth = try wire.minWidth.map { CGFloat(try number($0, "minWidth", StyleBounds.minWidth)) }
        idealWidth = try wire.idealWidth.map { CGFloat(try number($0, "idealWidth", StyleBounds.idealWidth)) }
        maxWidth = try wire.maxWidth.map { try limit($0, "maxWidth", StyleBounds.maxWidth) }
        minHeight = try wire.minHeight.map { CGFloat(try number($0, "minHeight", StyleBounds.minHeight)) }
        idealHeight = try wire.idealHeight.map { CGFloat(try number($0, "idealHeight", StyleBounds.idealHeight)) }
        maxHeight = try wire.maxHeight.map { try limit($0, "maxHeight", StyleBounds.maxHeight) }
        // The same order check as SwiftUI's inlinable View.frame(minWidth:...), which only logs a fault.
        func nondecreasing(_ min: CGFloat?, _ ideal: CGFloat?, _ max: CGFloat?, _ axis: String) throws {
            let min = min ?? -.infinity, ideal = ideal ?? min, max = max ?? ideal
            guard min <= ideal && ideal <= max else { throw InvalidStyle("min\(axis) <= ideal\(axis) <= max\(axis) is required") }
        }
        try nondecreasing(minWidth, idealWidth, maxWidth, "Width")
        try nondecreasing(minHeight, idealHeight, maxHeight, "Height")
        layoutPriority = try wire.layoutPriority.map { try number($0, "layoutPriority", StyleBounds.layoutPriority) }
        zIndex = try wire.zIndex.map { try number($0, "zIndex", StyleBounds.zIndex) }
        clipAntialiased = wire.clipped.map { $0.antialiased ?? false }
        switch wire.aspectRatio {
        case .enumeration(let mode): aspectRatio = (nil, mode.contentMode)
        case .styleAspectRatio(let value):
            aspectRatio = (try value.ratio.map { CGFloat(try number($0, "aspectRatio.ratio", StyleBounds.aspectRatioRatio)) },
                           value.contentMode.contentMode)
        case nil: aspectRatio = nil
        }
        switch wire.fixedSize {
        case .bool(let both): fixedSize = (both, both)
        case .styleFixedAxes(let axes): fixedSize = (axes.horizontal, axes.vertical)
        case nil: fixedSize = (false, false)
        }
        frameAlignment = wire.frameAlignment?.native ?? .center
        spacing = try wire.spacing.map { try number($0, "spacing", StyleBounds.spacing) }
        gridCellColumns = try wire.gridCellColumns.map {
            guard let columns = Int(exactly: $0), StyleBounds.gridCellColumns.contains($0) else {
                throw InvalidStyle("gridCellColumns requires a positive safe integer")
            }
            return columns
        }
        alignment = wire.alignment
        padding = try wire.padding.map { padding in
            switch padding {
            case .double(let n):
                let all = CGFloat(try number(n, "padding", StyleBounds.padding))
                return EdgeInsets(top: all, leading: all, bottom: all, trailing: all)
            case .styleInsets(let edges):
                return try NativeStyle.insets(edges, at: "padding")
            }
        }
        cornerRadius = try wire.cornerRadius.map { try number($0, "cornerRadius", StyleBounds.cornerRadius) }
        fill = try wire.fill?.color(at: "fill")
        linearGradient = try wire.linearGradient.map { gradient in
            guard gradient.stops.count >= 2 else { throw InvalidStyle("linearGradient needs at least two stops") }
            var previous = 0.0
            let stops = try gradient.stops.map { stop in
                let location = try number(stop.location, "linearGradient.stops.location", previous...1)
                previous = location
                return Gradient.Stop(color: try stop.color.color(at: "linearGradient.stops.color"), location: location)
            }
            return LinearGradient(stops: stops, startPoint: gradient.startPoint.point, endPoint: gradient.endPoint.point)
        }
        border = try wire.border.map { (try $0.color.color(at: "border.color"), try number($0.width, "border.width", StyleBounds.borderWidth)) }
        font = wire.textStyle?.font
        foreground = try wire.foreground?.color(at: "foreground")
        tint = try wire.tint?.color(at: "tint")
        // View.opacity(_:) and View.brightness(_:) document 0...1. View.saturation(_:) maps 0 to gray and
        // 1 to no change; GraphicsContext.Filter.saturation(_:) documents values above 1 as valid.
        opacity = try wire.opacity.map { try number($0, "opacity", StyleBounds.opacity) }
        brightness = try wire.brightness.map { try number($0, "brightness", StyleBounds.brightness) }
        saturation = try wire.saturation.map { try number($0, "saturation", StyleBounds.saturation) }
        // View.contrast(_:) documents negative values as inverting. View.grayscale(_:) documents
        // "0.0 to less than 1.0"; accepting 1 later is compatible, rejecting it later would not be.
        contrast = try wire.contrast.map { try number($0, "contrast", StyleBounds.contrast) }
        grayscale = try wire.grayscale.map { try number($0, "grayscale", StyleBounds.grayscale) }
        blur = try wire.blur.map { (CGFloat(try number($0.radius, "blur.radius", StyleBounds.blurRadius)), $0.opaque ?? false) }
    }

    var horizontalAlignment: HorizontalAlignment {
        switch alignment { case .center: .center; case .trailing: .trailing; default: .leading }
    }
    var verticalAlignment: VerticalAlignment {
        switch alignment { case .top: .top; case .bottom: .bottom; default: .center }
    }
}

extension StyleAlignment {
    var point: UnitPoint {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }

    var native: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }
}

extension NativeStyle {
    /// A standalone color write, such as a shape's fill, with the same checks as a style color field.
    static func color(_ json: String, at path: String) throws -> Color {
        try JSONDecoder().decode(ColorValue.self, from: Data(json.utf8)).wire.color(at: path)
    }

    /// A JSON array of 2 or 3 colors, each checked like a style color field.
    static func colors(_ json: String, at path: String) throws -> [Color] {
        let values = try JSONDecoder().decode([ColorValue].self, from: Data(json.utf8))
        guard values.count == 2 || values.count == 3 else { throw InvalidStyle("\(path) must have 2 or 3 colors") }
        return try values.enumerated().map { try $1.wire.color(at: "\(path)[\($0)]") }
    }
}

extension NativeStyle {
    /// StyleInsets as EdgeInsets: a missing edge is 0, and leading/trailing follow the layout direction.
    /// The padding.* bounds are generated from the StyleInsets definition, so every StyleInsets field shares them.
    static func insets(_ edges: StyleInsets, at path: String) throws -> EdgeInsets {
        func edge(_ n: Double?, _ name: String, _ range: ClosedRange<Double>) throws -> CGFloat {
            guard let n else { return 0 }
            guard n.isFinite && range.contains(n) else { throw InvalidStyle("\(path).\(name) must be a finite number in \(range)") }
            return CGFloat(n)
        }
        return EdgeInsets(top: try edge(edges.top, "top", StyleBounds.paddingTop),
                          leading: try edge(edges.leading, "leading", StyleBounds.paddingLeading),
                          bottom: try edge(edges.bottom, "bottom", StyleBounds.paddingBottom),
                          trailing: try edge(edges.trailing, "trailing", StyleBounds.paddingTrailing))
    }

    /// Image.resizable(capInsets:resizingMode:) arguments. Omitted fields take Apple's defaults: zero insets, stretch.
    static func resizing(_ json: String) throws -> ImageResizing {
        let value = try JSONDecoder().decode(ResizableValue.self, from: Data(json.utf8))
        let mode: Image.ResizingMode
        switch value.resizingMode {
        case nil, "stretch"?: mode = .stretch
        case "tile"?: mode = .tile
        case let other?: throw InvalidStyle("resizable.resizingMode must be stretch or tile, not '\(other)'")
        }
        return ImageResizing(capInsets: try value.capInsets.map { try insets($0, at: "resizable.capInsets") } ?? EdgeInsets(), mode: mode)
    }
}

struct ImageResizing: Equatable {
    let capInsets: EdgeInsets
    let mode: Image.ResizingMode
}

private struct ResizableValue: Decodable {
    enum CodingKeys: String, CodingKey { case capInsets, resizingMode }
    let capInsets: StyleInsets?
    let resizingMode: String?
    init(from decoder: Decoder) throws {
        // The same strict field checks as style.padding: no unknown edges, no nulls.
        let fields = try decoder.container(keyedBy: Field.self)
        try checkFields(fields, permitted: CodingKeys.self)
        if fields.contains(Field(stringValue: "capInsets")) {
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: Field(stringValue: "capInsets")), permitted: StyleInsets.CodingKeys.self)
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        capInsets = try values.decodeIfPresent(StyleInsets.self, forKey: .capInsets)
        resizingMode = try values.decodeIfPresent(String.self, forKey: .resizingMode)
    }
}

extension NativeStyle {
    /// A shape's StrokeStyle: {"color", "lineWidth"} with optional lineCap, lineJoin, miterLimit, dash and dashPhase.
    /// The width must be finite and greater than 0; the miter limit and each dash length finite and at least 0.
    /// An omitted field keeps StrokeStyle's default.
    static func stroke(_ json: String) throws -> (color: Color, style: StrokeStyle) {
        let stroke = try JSONDecoder().decode(StrokeValue.self, from: Data(json.utf8))
        guard stroke.lineWidth.isFinite && stroke.lineWidth > 0 else {
            throw InvalidStyle("stroke.lineWidth must be a finite number greater than 0")
        }
        guard stroke.miterLimit.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw InvalidStyle("stroke.miterLimit must be a finite number >= 0")
        }
        guard stroke.dash?.allSatisfy({ $0.isFinite && $0 >= 0 }) ?? true else {
            throw InvalidStyle("stroke.dash must be finite numbers >= 0")
        }
        guard stroke.dashPhase?.isFinite ?? true else { throw InvalidStyle("stroke.dashPhase must be a finite number") }
        var style = StrokeStyle(lineWidth: CGFloat(stroke.lineWidth))
        if let cap = stroke.lineCap { style.lineCap = cap.native }
        if let join = stroke.lineJoin { style.lineJoin = join.native }
        if let limit = stroke.miterLimit { style.miterLimit = CGFloat(limit) }
        if let dash = stroke.dash { style.dash = dash.map { CGFloat($0) } }
        if let phase = stroke.dashPhase { style.dashPhase = CGFloat(phase) }
        return (try stroke.color.color(at: "stroke.color"), style)
    }
}

extension NativeStyle {
    /// RoundedRectangle(cornerSize:style:) as {"width", "height"}, each within the cornerRadius bounds.
    static func cornerSize(_ json: String) throws -> CGSize {
        let size = try JSONDecoder().decode(CornerSizeValue.self, from: Data(json.utf8))
        for (name, n) in [("width", size.width), ("height", size.height)] {
            guard n.isFinite && StyleBounds.cornerRadius.contains(n) else {
                throw InvalidStyle("cornerSize.\(name) must be a finite number in \(StyleBounds.cornerRadius)")
            }
        }
        return CGSize(width: size.width, height: size.height)
    }
}

private struct CornerSizeValue: Decodable {
    enum CodingKeys: String, CodingKey { case width, height }
    let width, height: Double
    init(from decoder: Decoder) throws {
        try checkFields(decoder.container(keyedBy: Field.self), permitted: CodingKeys.self)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        width = try fields.decode(Double.self, forKey: .width)
        height = try fields.decode(Double.self, forKey: .height)
    }
}

private struct StrokeValue: Decodable {
    enum CodingKeys: String, CodingKey { case color, lineWidth, lineCap, lineJoin, miterLimit, dash, dashPhase }
    let color: StyleColor
    let lineWidth: Double
    let lineCap: ShapeStrokeLineCap?
    let lineJoin: ShapeStrokeLineJoin?
    let miterLimit, dashPhase: Double?
    let dash: [Double]?
    init(from decoder: Decoder) throws {
        // checkFields also checks a palette nested under "color".
        try checkFields(decoder.container(keyedBy: Field.self), permitted: CodingKeys.self)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        color = try fields.decode(StyleColor.self, forKey: .color)
        lineWidth = try fields.decode(Double.self, forKey: .lineWidth)
        func optional<T: Decodable>(_ key: CodingKeys) throws -> T? {
            fields.contains(key) ? try fields.decode(T.self, forKey: key) : nil
        }
        lineCap = try optional(.lineCap)
        lineJoin = try optional(.lineJoin)
        miterLimit = try optional(.miterLimit)
        dash = try optional(.dash)
        dashPhase = try optional(.dashPhase)
    }
}

private struct ColorValue: Decodable {
    let wire: StyleColor
    init(from decoder: Decoder) throws {
        if let palette = try? decoder.container(keyedBy: Field.self) {
            try checkFields(palette, permitted: StylePalette.CodingKeys.self)
        }
        wire = try StyleColor(from: decoder)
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
        case "linearGradient":
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: field), permitted: StyleLinearGradient.CodingKeys.self)
        case "stops":
            var stops = try fields.nestedUnkeyedContainer(forKey: field)
            while !stops.isAtEnd {
                try checkFields(stops.nestedContainer(keyedBy: Field.self), permitted: StyleGradientStop.CodingKeys.self)
            }
        case "border":
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: field), permitted: StyleBorder.CodingKeys.self)
        case "blur":
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: field), permitted: StyleBlur.CodingKeys.self)
        case "clipped":
            try checkFields(fields.nestedContainer(keyedBy: Field.self, forKey: field), permitted: StyleClip.CodingKeys.self)
        case "aspectRatio":
            if let value = try? fields.nestedContainer(keyedBy: Field.self, forKey: field) {
                try checkFields(value, permitted: StyleAspectRatio.CodingKeys.self)
            }
        case "fixedSize":
            if let axes = try? fields.nestedContainer(keyedBy: Field.self, forKey: field) {
                try checkFields(axes, permitted: StyleFixedAxes.CodingKeys.self)
            }
        case "padding":
            if let edges = try? fields.nestedContainer(keyedBy: Field.self, forKey: field) {
                try checkFields(edges, permitted: StyleInsets.CodingKeys.self)
            }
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

private extension StyleContentMode {
    var contentMode: ContentMode {
        switch self { case .fit: .fit; case .fill: .fill }
    }
}
