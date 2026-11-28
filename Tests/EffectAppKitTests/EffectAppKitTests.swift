import AppKit
import EffectAppKit
import XCTest

final class EffectAppKitTests: XCTestCase {
    @MainActor
    private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews {
            if let match = find(type, in: child) { return match }
        }
        return nil
    }

    @MainActor
    private func increment(_ button: NSButton) async throws {
        XCTAssertEqual(button.title, "Count: 0")
        button.performClick(nil)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while button.title == "Count: 0" && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(button.title, "Count: 1")
    }

    @MainActor
    func testBundledCounterUpdatesInPlaceAndSurfacesAreIndependent() async throws {
        _ = NSApplication.shared
        let bundle = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("dist/counter.js")
        let script = try String(contentsOf: bundle, encoding: .utf8)
        let first = try EffectAppKitView(script: script)
        defer { first.close() }
        let second = try EffectAppKitView(script: script)
        defer { second.close() }
        XCTAssertEqual(find(NSTextField.self, in: first)?.stringValue, "Native Effect counter")
        let firstButton = try XCTUnwrap(find(NSButton.self, in: first))
        let secondButton = try XCTUnwrap(find(NSButton.self, in: second))
        try await increment(firstButton)
        XCTAssertTrue(find(NSButton.self, in: first) === firstButton)
        XCTAssertEqual(secondButton.title, "Count: 0")

        first.close()
        XCTAssertTrue(first.subviews.isEmpty)
        XCTAssertNil(firstButton.target)
        XCTAssertNil(firstButton.action)
        try await increment(secondButton)
    }

    @MainActor
    func testCloseRunsJavaScriptFinalizerOnceWithBridgeStillAvailable() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: """
            const label = __akCreate('label', 'open');
            __akInsert(__akRoot, label, null);
            let calls = 0;
            globalThis.__akUnmount = () => __akSet(label, 'value', String(++calls));
            """)
        let label = try XCTUnwrap(find(NSTextField.self, in: view))
        view.close()
        view.close()
        XCTAssertEqual(label.stringValue, "1")
        XCTAssertTrue(view.subviews.isEmpty)
    }

    @MainActor
    func testScriptFailureReachesCaller() async {
        _ = NSApplication.shared
        XCTAssertThrowsError(try EffectAppKitView(script: "throw new Error('mount failed')")) { error in
            XCTAssertTrue(error.localizedDescription.contains("mount failed"))
        }
    }
}
