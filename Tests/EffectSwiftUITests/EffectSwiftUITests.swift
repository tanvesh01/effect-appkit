import XCTest
@testable import EffectSwiftUI

@MainActor
final class EffectSwiftUITests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: directory.appendingPathComponent("dist/\(name).js"), encoding: .utf8)
    }

    private func child(_ kind: String, in node: NativeNode) -> NativeNode? {
        if node.kind == kind { return node }
        for element in node.children {
            if let found = child(kind, in: element) { return found }
        }
        return nil
    }

    private func settle(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    func testTwoSurfacesApplyNativeEventsToIndependentModels() async throws {
        let script = try fixture("counter")
        let first = try EffectSwiftUIRuntime(script: script), second = try EffectSwiftUIRuntime(script: script)
        defer { first.close(); second.close() }
        let count = try XCTUnwrap(child("button", in: first.root))
        let slider = try XCTUnwrap(child("slider", in: first.root))
        let down = try XCTUnwrap(child("checkbox", in: first.root))
        slider.change(value: 0.97)
        try await settle { slider.value == 1 }
        down.change(checked: true)
        count.press()
        try await settle { count.text == "Count: -10" }
        let other = try XCTUnwrap(child("button", in: second.root))
        XCTAssertEqual(other.text, "Count: 0")
        first.close()
        other.press()
        try await settle { other.text == "Count: 1" }
    }

    func testBrowserHostControlledCheckbox() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("compat-form"))
        defer { runtime.close() }
        let box = try XCTUnwrap(child("checkbox", in: runtime.root))
        XCTAssertEqual(box.text, "Agree")
        box.change(checked: true)
        try await settle { !box.checked }
    }

    func testMissingRegistrationAndBrokenBundleAreReported() async throws {
        let presets = try fixture("presets")
        for (script, message) in [(presets, "PresetPicker"), ("throw Error('mount failed')", "mount failed")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: script)) { error in
                XCTAssertTrue(error.localizedDescription.contains(message), error.localizedDescription)
            }
        }
    }

    func testCloseRunsFinalizerOnceWithBridgeStillAvailable() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const label = __suCreate('label', 'open');
            __suInsert(__suRoot, label, null);
            let calls = 0;
            globalThis.__suUnmount = () => __suSet(label, 'value', String(++calls));
            """)
        let label = try XCTUnwrap(child("label", in: runtime.root))
        runtime.close()
        runtime.close()
        XCTAssertEqual(label.text, "1")
        XCTAssertTrue(runtime.root.children.isEmpty)
    }
}
