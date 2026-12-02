#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class AdaptiveControlsTests: XCTestCase {
    func testHorizontalStopsAndNamedActionUpdateTheEffectScreen() async throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: repo.appendingPathComponent("dist/adaptive.js"), encoding: .utf8))
        defer { runtime.close() }
        _ = NSApplication.shared
        // Ask AppKit to expose virtual descendants of the native scroll view, as an AX client does.
        let enhanced = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")
        let previous = NSApp.accessibilityAttributeValue(enhanced) as? Bool ?? false
        NSApp.accessibilitySetValue(true, forAttribute: enhanced)
        defer { NSApp.accessibilitySetValue(previous, forAttribute: enhanced) }
        let window = NSWindow(contentRect: NSRect(x: 80, y: 120, width: 340, height: 160),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: NodeView(node: runtime.root)
            .safeAreaPadding(.leading, 48).background(Color.white).environment(\.accessibilityEnabled, true))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        // SwiftUI AX elements implement the AppKit selectors but need not declare NSAccessibilityProtocol conformance.
        func element(_ name: String, in item: AnyObject) -> AnyObject? {
            let value: Any? = item.accessibilityValue?()
            if item.accessibilityLabel?() == name || item.accessibilityTitle?() == name || value as? String == name { return item }
            for child in item.accessibilityChildren?() ?? [] {
                if let found = element(name, in: child as AnyObject) { return found }
            }
            return nil
        }
        func scrollView(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            return view.subviews.lazy.compactMap { scrollView($0) }.first
        }
        func settle(_ condition: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(condition(), line: line)
        }
        try await settle { (scrollView(host)?.documentView?.bounds.width ?? 0) > 400 }
        let scroll = try XCTUnwrap(scrollView(host))
        XCTAssertGreaterThan(try XCTUnwrap(scroll.documentView).bounds.width, scroll.documentVisibleRect.width + 100)
        scroll.contentView.scroll(to: CGPoint(x: 200, y: 0))
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertGreaterThan(scroll.documentVisibleRect.minX, 100)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle { element("Open Kyoto stop", in: window) != nil }
        let initial = try XCTUnwrap(element("Open Kyoto stop", in: window))
        XCTAssertEqual(initial.accessibilityRole(), .button)
        let x = initial.accessibilityFrame().minX
        let action = try XCTUnwrap(initial.accessibilityCustomActions()?.first { $0.name == "Pin Kyoto" })
        XCTAssertTrue(try XCTUnwrap(action.handler)())
        try await settle { element("Pin Kyoto", in: window) != nil && element("Kyoto", in: window) != nil }
        let button = try XCTUnwrap(element("Kyoto", in: window))
        XCTAssertEqual(x - button.accessibilityFrame().minX, 48, accuracy: 1)
        XCTAssertFalse(button.accessibilityCustomActions()?.contains { $0.name == "Pin Kyoto" } == true)
        XCTAssertTrue(button.accessibilityPerformPress())
        try await settle { element("Opened Kyoto", in: window) != nil }
        XCTAssertEqual(try XCTUnwrap(element("Kyoto", in: window)).accessibilityFrame().minX, x, accuracy: 1)
    }
}
#endif
