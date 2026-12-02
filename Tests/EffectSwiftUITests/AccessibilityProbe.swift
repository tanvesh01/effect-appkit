#if os(macOS)
import AppKit

extension NSWindow {
    // Virtual SwiftUI descendants respond to AX selectors without declaring NSAccessibilityProtocol conformance.
    var axElements: [AnyObject] {
        func descendants(_ item: AnyObject) -> [AnyObject] {
            // AppKit outline rows expose their cells through the older attribute API.
            let children = item.accessibilityChildren?() ?? (item as? NSObject)?.accessibilityAttributeValue(.children) as? [Any] ?? []
            return [item] + children.flatMap { descendants($0 as AnyObject) }
        }
        return descendants(self)
    }

    var axTexts: [String] {
        axElements.compactMap { item in
            let role = item.accessibilityRole?()
            guard role == .staticText || role?.rawValue == "AXHeading" else { return nil }
            let value: Any? = item.accessibilityValue?()
            return value as? String ?? item.accessibilityLabel?()
        }
    }
}
#endif
