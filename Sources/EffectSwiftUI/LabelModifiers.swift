// Generated from schema/style.schema.json by scripts/label-modifiers.mjs.
import SwiftUI

struct LabelModifiers: Equatable {
    enum Key: String { case truncationMode, multilineTextAlignment, lineSpacing, minimumScaleFactor, allowsTightening, bold, italic, monospaced, textCase, fontWeight, fontDesign, fontWidth, kerning, tracking, baselineOffset, underline, strikethrough, textScale }
    private(set) var truncationMode: Text.TruncationMode?
    private(set) var multilineTextAlignment: TextAlignment?
    private(set) var lineSpacing: CGFloat?
    private(set) var minimumScaleFactor: CGFloat?
    private(set) var allowsTightening: Bool?
    private(set) var bold: Bool?
    private(set) var italic: Bool?
    private(set) var monospaced: Bool?
    private(set) var textCase: Text.Case?
    private(set) var fontWeight: Font.Weight?
    private(set) var fontDesign: Font.Design?
    private(set) var fontWidth: Font.Width?
    private(set) var kerning: CGFloat?
    private(set) var tracking: CGFloat?
    private(set) var baselineOffset: CGFloat?
    private(set) var underline: Bool?
    private(set) var strikethrough: Bool?
    private(set) var textScale: Text.Scale?

    mutating func set(_ key: Key, wire: String) -> Bool {
        switch key {
        case .truncationMode:
            switch wire {
            case "": truncationMode = nil
            case "head": truncationMode = .head
            case "middle": truncationMode = .middle
            case "tail": truncationMode = .tail
            default: return false
            }
        case .multilineTextAlignment:
            switch wire {
            case "": multilineTextAlignment = nil
            case "leading": multilineTextAlignment = .leading
            case "center": multilineTextAlignment = .center
            case "trailing": multilineTextAlignment = .trailing
            default: return false
            }
        case .lineSpacing:
            let parsed = Double(wire).map { CGFloat($0) }
            guard wire.isEmpty || parsed.map({ $0.isFinite && $0 >= 0 }) == true else { return false }
            lineSpacing = parsed
        case .minimumScaleFactor:
            let parsed = Double(wire).map { CGFloat($0) }
            guard wire.isEmpty || parsed.map({ $0.isFinite && $0 >= 0 && $0 <= 1 }) == true else { return false }
            minimumScaleFactor = parsed
        case .allowsTightening:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            allowsTightening = parsed
        case .bold:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            bold = parsed
        case .italic:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            italic = parsed
        case .monospaced:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            monospaced = parsed
        case .textCase:
            switch wire {
            case "": textCase = nil
            case "uppercase": textCase = .uppercase
            case "lowercase": textCase = .lowercase
            default: return false
            }
        case .fontWeight:
            switch wire {
            case "": fontWeight = nil
            case "ultraLight": fontWeight = .ultraLight
            case "thin": fontWeight = .thin
            case "light": fontWeight = .light
            case "regular": fontWeight = .regular
            case "medium": fontWeight = .medium
            case "semibold": fontWeight = .semibold
            case "bold": fontWeight = .bold
            case "heavy": fontWeight = .heavy
            case "black": fontWeight = .black
            default: return false
            }
        case .fontDesign:
            switch wire {
            case "": fontDesign = nil
            case "default": fontDesign = .default
            case "monospaced": fontDesign = .monospaced
            case "rounded": fontDesign = .rounded
            case "serif": fontDesign = .serif
            default: return false
            }
        case .fontWidth:
            switch wire {
            case "": fontWidth = nil
            case "standard": fontWidth = .standard
            case "compressed": fontWidth = .compressed
            case "condensed": fontWidth = .condensed
            case "expanded": fontWidth = .expanded
            default: return false
            }
        case .kerning:
            let parsed = Double(wire).map { CGFloat($0) }
            guard wire.isEmpty || parsed.map({ $0.isFinite }) == true else { return false }
            kerning = parsed
        case .tracking:
            let parsed = Double(wire).map { CGFloat($0) }
            guard wire.isEmpty || parsed.map({ $0.isFinite }) == true else { return false }
            tracking = parsed
        case .baselineOffset:
            let parsed = Double(wire).map { CGFloat($0) }
            guard wire.isEmpty || parsed.map({ $0.isFinite }) == true else { return false }
            baselineOffset = parsed
        case .underline:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            underline = parsed
        case .strikethrough:
            let parsed = Bool(wire)
            guard wire.isEmpty || parsed != nil else { return false }
            strikethrough = parsed
        case .textScale:
            switch wire {
            case "": textScale = nil
            case "default": textScale = .default
            case "secondary": textScale = .secondary
            default: return false
            }
        }
        return true
    }

    @MainActor func apply(to view: some View) -> some View {
        // Only the label is erased, not its owning control. Avoid a conditional view type for each combination.
        var result = AnyView(view)
        if let truncationMode { result = AnyView(result.truncationMode(truncationMode)) }
        if let multilineTextAlignment { result = AnyView(result.multilineTextAlignment(multilineTextAlignment)) }
        if let lineSpacing { result = AnyView(result.lineSpacing(lineSpacing)) }
        if let minimumScaleFactor { result = AnyView(result.minimumScaleFactor(minimumScaleFactor)) }
        if let allowsTightening { result = AnyView(result.allowsTightening(allowsTightening)) }
        if let bold { result = AnyView(result.bold(bold)) }
        if let italic { result = AnyView(result.italic(italic)) }
        if let monospaced { result = AnyView(result.monospaced(monospaced)) }
        if let textCase { result = AnyView(result.textCase(textCase)) }
        if let fontWeight { result = AnyView(result.fontWeight(fontWeight)) }
        if let fontDesign { result = AnyView(result.fontDesign(fontDesign)) }
        if let fontWidth { result = AnyView(result.fontWidth(fontWidth)) }
        if let kerning { result = AnyView(result.kerning(kerning)) }
        if let tracking { result = AnyView(result.tracking(tracking)) }
        if let baselineOffset { result = AnyView(result.baselineOffset(baselineOffset)) }
        if let underline { result = AnyView(result.underline(underline)) }
        if let strikethrough { result = AnyView(result.strikethrough(strikethrough)) }
        if let textScale { result = AnyView(result.textScale(textScale)) }
        return result
    }
}

extension StyleText {
    var font: Font {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption
        case .caption2: .caption2
        }
    }
}
