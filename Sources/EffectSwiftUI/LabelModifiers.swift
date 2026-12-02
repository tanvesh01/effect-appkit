// Generated from schema/style.schema.json by scripts/label-modifiers.mjs.
import SwiftUI

struct LabelModifiers: Equatable {
    enum Key: String { case truncationMode, multilineTextAlignment, lineSpacing, minimumScaleFactor, allowsTightening, bold, italic, monospaced, textCase, fontWeight }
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
        }
        return true
    }

    @MainActor func apply(to view: some View) -> some View {
        view
            .applying(truncationMode) { $0.truncationMode($1) }
            .applying(multilineTextAlignment) { $0.multilineTextAlignment($1) }
            .applying(lineSpacing) { $0.lineSpacing($1) }
            .applying(minimumScaleFactor) { $0.minimumScaleFactor($1) }
            .applying(allowsTightening) { $0.allowsTightening($1) }
            .applying(bold) { $0.bold($1) }
            .applying(italic) { $0.italic($1) }
            .applying(monospaced) { $0.monospaced($1) }
            .applying(textCase) { $0.textCase($1) }
            .applying(fontWeight) { $0.fontWeight($1) }
    }
}

private extension View {
    @ViewBuilder func applying<T, Modified: View>(_ value: T?, _ modify: (Self, T) -> Modified) -> some View {
        if let value { modify(self, value) } else { self }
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
