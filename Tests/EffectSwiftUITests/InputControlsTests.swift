import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class InputControlsTests: XCTestCase {
    func testBridgeRejectsUnsupportedStyleAndSliderWrites() {
        var cases = [("slider", "bounds", #"{"lower":2,"upper":2}"#), ("slider", "step", "0"),
                     ("slider", "value", "nan"), ("slider", "step", "inf"), ("slider", "toggleStyle", "switch"),
                     ("gauge", "gaugeStyle", "circular"), ("secureField", "textFieldStyle", "bordered")]
        #if os(iOS)
        cases += [("checkbox", "toggleStyle", "checkbox"), ("textField", "textFieldStyle", "squareBorder")]
        #endif
        for (kind, key, wire) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), '\(key)', '\(wire)');"))
        }
    }

    func testSteppedSliderRendersEvenWhenStepExceedsRangeOrIndexPrecision() throws {
        for step in ["2", "1e-250"] {
            let runtime = try EffectSwiftUIRuntime(script: """
                const slider = __suCreate('slider', ''); __suSet(slider, 'step', '\(step)'); __suInsert(__suRoot, slider, null);
                """)
            defer { runtime.close() }
            let node = try XCTUnwrap(runtime.root.children.first)
            XCTAssertNotNil(ImageRenderer(content: NodeView(node: node).frame(width: 200, height: 32)).cgImage)
        }
    }

    #if os(macOS)
    func testNativeSliderEditsTheEffectModelAndToggleRestoresDefaults() async throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runtime = try EffectSwiftUIRuntime(script: String(contentsOf: repo.appendingPathComponent("dist/input-controls.js"), encoding: .utf8))
        defer { runtime.close() }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 380),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: NodeView(node: runtime.root).background(.white).environment(\.accessibilityEnabled, true))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func settle(_ check: () -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(3)
            while !check(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(check())
        }
        try await settle { window.axTexts.contains("Level: -2.5") }
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try await settle { window.axElements.contains { $0.accessibilityRole?() == .slider && ($0.accessibilityFrame?().width ?? 0) > 240 } }
        let slider = try XCTUnwrap(window.axElements.first { $0.accessibilityRole?() == .slider } as? NSObject)
        slider.accessibilityPerformAction(.increment)
        try await settle { window.axTexts.contains("Level: -2") }
        let toggle = try XCTUnwrap(window.axElements.first { $0.accessibilityRole?() == .button || $0.accessibilityRole?() == .checkBox } as? NSObject)
        toggle.accessibilityPerformAction(.press)
        try await settle { window.axTexts.contains("Level: 0.5") }
        let children = try XCTUnwrap(runtime.root.children.first).children
        let continuous = try XCTUnwrap(children.first { $0.kind == "slider" })
        XCTAssertEqual(continuous.sliderBounds, 0...1)
        XCTAssertNil(continuous.sliderStep)
        XCTAssertFalse(try XCTUnwrap(children.first { $0.kind == "secureField" }).disabled)
    }
    #endif
}
