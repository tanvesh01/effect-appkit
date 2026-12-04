// Generated from schema/style.schema.json by scripts/style-controls.mjs.
import CoreGraphics

enum StyleControls {
    static let editorBackgroundHidden: Set<String> = ["textEditor"]
    static let textInset: Set<String> = ["textEditor"]
    static let aspectRatio: Set<String> = ["symbolImage", "assetImage", "rectangle", "roundedRectangle", "capsule", "circle", "ellipse"]
    static let clipped: Set<String> = ["symbolImage", "assetImage", "rectangle", "roundedRectangle", "capsule", "circle", "ellipse"]
    static let foreground: Set<String> = ["label", "markdown", "symbolLabel", "symbolImage"]
    static let spacing: Set<String> = ["stack", "row", "grid"]
    static let textStyle: Set<String> = ["label", "markdown", "symbolLabel", "symbolImage"]
    static let tint: Set<String> = ["button", "checkbox", "slider"]
}

enum NodePropControls {
    static let scrollTo: Set<String> = ["scroll"]
    static let scrollAnchor: Set<String> = ["stack", "label"]
    static let accessibilityHeading: Set<String> = ["label"]
    static let textSelectable: Set<String> = ["label"]
    static let fontSize: Set<String> = ["label"]
    static let fontFamily: Set<String> = ["label"]
    static let relativeFrame: Set<String> = ["stack", "row"]
    static let contextMenu: Set<String> = ["row"]
    static let help: Set<String> = ["button"]
    static let columns: Set<String> = ["table"]
    static let rows: Set<String> = ["table"]
    static let selection: Set<String> = ["table", "list"]
    static let sort: Set<String> = ["table"]
    static let axis: Set<String> = ["scroll"]
    static let ignoresSafeArea: Set<String> = ["zStack"]
    static let accessibilityLabel: Set<String> = ["button", "checkbox", "slider", "textEditor", "textField", "secureField", "symbolImage"]
    static let accessibilityAction: Set<String> = ["button", "checkbox", "slider"]
    static let currentValueLabel: Set<String> = ["gauge"]
    static let boundsLabels: Set<String> = ["gauge"]
    static let bounds: Set<String> = ["slider", "gauge"]
    static let step: Set<String> = ["slider"]
    static let placeholder: Set<String> = ["textField", "secureField", "textEditor"]
    static let submitLabel: Set<String> = ["textField", "secureField"]
    static let value: Set<String> = ["labeledContent", "textField", "secureField"]
    static let lineLimit: Set<String> = ["label"]
    static let labelsHidden: Set<String> = ["labeledContent"]
    static let isExpanded: Set<String> = ["disclosureGroup"]
    static let label: Set<String> = ["disclosureGroup"]
    static let isPresented: Set<String> = ["sheet", "popover", "alert", "confirmationDialog"]
    static let message: Set<String> = ["alert", "confirmationDialog"]
    static let title: Set<String> = ["alert", "confirmationDialog"]
    static let disabled: Set<String> = ["button", "checkbox", "slider", "stepper", "textEditor", "textField", "secureField", "stack", "row", "zStack", "scroll", "list", "form", "groupBox", "untitledGroupBox", "disclosureGroup"]
    static let symbolRenderingMode: Set<String> = ["symbolImage"]
}

enum AxisNodeValue: String, CaseIterable {
    case `vertical`, `horizontal`
}

enum IgnoresSafeAreaNodeValue: String, CaseIterable {
    case `all`, `top`, `bottom`, `leading`, `trailing`, `horizontal`, `vertical`
}

enum SubmitLabelNodeValue: String, CaseIterable {
    case `continue`, `done`, `go`, `join`, `next`, `return`, `route`, `search`, `send`
}

enum LabelNodeValue: String, CaseIterable {
    case `firstChild`
}

enum SymbolRenderingModeNodeValue: String, CaseIterable {
    case `monochrome`, `hierarchical`, `multicolor`
}

enum SingleLineFields {
    static let kinds: Set<String> = ["textField", "secureField"]
}

enum TextLabelControls {
    static let kinds: Set<String> = ["label", "button", "checkbox"]
}

enum NativeContainers {
    static let kinds: Set<String> = ["root", "stack", "row", "grid", "gridRow", "zStack", "sheet", "popover", "alert", "confirmationDialog", "navigationStack", "tabView", "scroll", "list", "form", "groupBox", "untitledGroupBox", "disclosureGroup", "section", "sectionWithFooter", "button"]
}

enum ShapeStrokeLineCap: String, Decodable {
    case `butt`, `round`, `square`
    var native: CGLineCap {
        switch self {
        case .butt: .butt
        case .round: .round
        case .square: .square
        }
    }
}

enum ShapeStrokeLineJoin: String, Decodable {
    case `miter`, `round`, `bevel`
    var native: CGLineJoin {
        switch self {
        case .miter: .miter
        case .round: .round
        case .bevel: .bevel
        }
    }
}
