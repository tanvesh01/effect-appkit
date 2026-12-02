#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class StepperTests: XCTestCase {
    func testBridgeRejectsInvalidStepperWrites() throws {
        let cases = [
            ("value", "1.5"), ("value", "9007199254740992"), ("value", ""), ("step", "0"), ("step", "-1"), ("step", "1.5"),
            ("range", #"{"lower":2,"upper":1}"#), ("range", #"{"lower":0}"#), ("range", #"{"lower":0,"upper":9007199254740992}"#),
            ("checked", "true"), ("focused", "true"), ("accessibilityLabel", "Guests"), ("style", #"{"tint":"accent"}"#)
        ]
        for (key, value) in cases {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: """
                __suSet(__suCreate('stepper', ''), '\(key)', '\(value)');
                """), "\(key)=\(value)")
        }
        // range and step belong to the stepper only.
        for kind in ["slider", "progress", "button"] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), 'step', '1');"), kind)
        }
    }

    /// Range, step and value are checked alone, so any write order is valid. Empty range and step "1" restore
    /// Apple's defaults (the safe-integer range here, and a step of 1).
    func testOneNodeFollowsWritesInAnyOrderAndClearsToDefaults() throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const stepper = __suCreate('stepper', 'Guests'); __suInsert(__suRoot, stepper, null);
            __suSet(stepper, 'value', '12'); __suSet(stepper, 'step', '3'); __suSet(stepper, 'range', '{"lower":-4,"upper":10}');
            """#)
        defer { runtime.close() }
        let node = try XCTUnwrap(runtime.root.children.first)
        XCTAssertEqual(node.stepperValue, 12)
        XCTAssertEqual(node.stepperStep, 3)
        XCTAssertEqual(node.stepperRange, -4...10)
        let cleared = try EffectSwiftUIRuntime(script: #"""
            const stepper = __suCreate('stepper', 'Guests'); __suInsert(__suRoot, stepper, null);
            __suSet(stepper, 'range', '{"lower":-4,"upper":10}'); __suSet(stepper, 'range', ''); __suSet(stepper, 'step', '1');
            """#)
        defer { cleared.close() }
        let fresh = try XCTUnwrap(cleared.root.children.first)
        XCTAssertEqual(fresh.stepperRange, NativeNode.safeIntegers)
        XCTAssertEqual(fresh.stepperStep, 1)
    }

    #if os(macOS)
    /// Increments the real NSStepper through accessibility. The script accepts values up to 6 and writes the
    /// committed value back, as the adapter restores a rejected change.
    func testNativeIncrementReportsTheSteppedIntAndARejectedValueIsRestored() async throws {
        let runtime = try EffectSwiftUIRuntime(script: #"""
            const stepper = __suCreate('stepper', 'Guests'); __suInsert(__suRoot, stepper, null);
            __suSet(stepper, 'range', '{"lower":0,"upper":10}'); __suSet(stepper, 'step', '3'); __suSet(stepper, 'value', '1');
            let committed = 1, attempts = 0;
            __suListen(stepper, value => {
              if (value <= 6) committed = value;
              __suSet(stepper, 'title', ++attempts + ': proposed ' + value); __suSet(stepper, 'value', String(committed));
            });
            """#)
        defer { runtime.close() }
        let node = try XCTUnwrap(runtime.root.children.first)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: NodeView(node: node))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func incrementor(_ element: NSAccessibilityProtocol) -> NSAccessibilityProtocol? {
            if element.accessibilityRole() == .incrementor { return element }
            for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] {
                if let found = incrementor(child) { return found }
            }
            return nil
        }
        func settle(_ done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }
        let host = try XCTUnwrap(window.contentView)
        try await settle { incrementor(host) != nil }
        let control = try XCTUnwrap(incrementor(host))
        // 1 + 3 = 4 is accepted; 4 + 3 = 7 is rejected and restored to 4.
        for (step, proposed) in [(1, 4), (2, 7)] {
            XCTAssertTrue(control.accessibilityPerformIncrement())
            let receipt = "\(step): proposed \(proposed)"
            try await settle { node.text == receipt && node.stepperValue == 4 }
            XCTAssertEqual(node.text, receipt)
            XCTAssertEqual(node.stepperValue, 4)
        }
        XCTAssertTrue(incrementor(host) === control, "the same native stepper")
    }
    #endif
}
