import XCTest
#if os(macOS)
import SwiftUI
#endif
@testable import EffectSwiftUI

@MainActor
final class EffectSwiftUITests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: directory.appendingPathComponent("dist/\(name).js"), encoding: .utf8)
    }

    private func find(in node: NativeNode, where matches: (NativeNode) -> Bool) -> NativeNode? {
        if matches(node) { return node }
        for element in node.children {
            if let found = find(in: element, where: matches) { return found }
        }
        return nil
    }

    private func child(_ kind: String, text: String? = nil, in node: NativeNode) -> NativeNode? {
        find(in: node) { $0.kind == kind && (text == nil || $0.text == text) }
    }

    private func settle(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(1)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    #if os(macOS)
    func testWindowTitleBarUsesRemainingWidthAndRestoresWindowTitle() async throws {
        _ = NSApplication.shared
        let runtime = try EffectSwiftUIRuntime(script: fixture("window-title-bar"))
        defer { runtime.close() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 300), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Original title"
        let originalStyle = window.toolbarStyle
        window.contentView = NSHostingView(rootView: NodeView(node: runtime.root))
        window.orderFront(nil)
        defer { window.close() }

        try await settle { window.titlebarAccessoryViewControllers.count == 1 }
        let slot = try XCTUnwrap(window.titlebarAccessoryViewControllers.first?.view)
        let zoom = try XCTUnwrap(window.standardWindowButton(.zoomButton))
        for width in [640, 410] {
            window.setContentSize(NSSize(width: width, height: 300))
            try await settle {
                let rect = slot.convert(slot.bounds, to: nil), button = zoom.convert(zoom.bounds, to: nil)
                return rect.minX >= button.maxX && rect.minX - button.maxX < 24 && abs(rect.maxX - CGFloat(width)) < 2 && rect.intersects(NSRect(x: rect.minX, y: button.midY, width: 1, height: 1))
            }
        }
        XCTAssertEqual(window.titleVisibility, .hidden)
        XCTAssertEqual(window.toolbarStyle, .unified)
        XCTAssertNotNil(window.toolbar)
        try XCTUnwrap(child("button", text: "Hide header", in: runtime.root)).press()
        try await settle { window.titlebarAccessoryViewControllers.isEmpty }
        XCTAssertEqual(window.titleVisibility, .visible)
        XCTAssertEqual(window.toolbarStyle, originalStyle)
        XCTAssertNil(window.toolbar)
        XCTAssertEqual(window.title, "Original title")
    }
    #endif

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

    func testLocalFilesOnlyReportRegularFilesOncePerDrop() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("local-files"))
        defer { runtime.close() }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let picker = try XCTUnwrap(child("fileImporter", in: runtime.root))
        let target = try XCTUnwrap(find(in: runtime.root) { $0.kind == "row" && $0.acceptsFileDrops })
        let ordinary = try XCTUnwrap(child("row", in: runtime.root))
        let rejected = [file.deletingLastPathComponent(), URL(string: "https://example.com/file.txt")!]
        for url in rejected { picker.selectFile(url) }
        XCTAssertFalse(target.dropFiles(rejected))
        XCTAssertFalse(ordinary.dropFiles([file]))
        picker.selectFile(file)
        XCTAssertTrue(target.dropFiles(rejected + [file, file]))
        try await settle {
            self.child("label", text: "Events: 2", in: runtime.root) != nil &&
                self.child("label", text: "\(file.lastPathComponent), \(file.lastPathComponent)", in: runtime.root) != nil
        }
    }

    #if DEBUG
    func testInstalledBootstrapRetainsCountAndNativeButtonAcrossEdit() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("packed-hot"))
        defer { runtime.close() }
        let initial = try fixture("packed-counter")
        runtime.evaluateDevelopmentScript(initial)
        let count = try XCTUnwrap(child("button", text: "Count: 0", in: runtime.root))
        count.press()
        try await settle { count.text == "Count: 1" }
        runtime.evaluateDevelopmentScript(initial.replacingOccurrences(of: "Count: ${model.count}", with: "Edited: ${model.count}"))
        try await settle { count.text == "Edited: 1" }
        XCTAssertTrue(child("button", in: runtime.root) === count)
        count.press()
        try await settle { count.text == "Edited: 2" }
    }
    #endif

    func testBrowserHostControlledCheckbox() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("compat-form"))
        defer { runtime.close() }
        let box = try XCTUnwrap(child("checkbox", in: runtime.root))
        XCTAssertEqual(box.text, "Agree")
        box.change(checked: true)
        try await settle { !box.checked }
    }

    func testMarkdownReplyUpdatesClearsAndRestoresWithoutParsingLabels() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("markdown"))
        defer { runtime.close() }
        let document = try XCTUnwrap(child("markdown", in: runtime.root))
        let next = try XCTUnwrap(child("button", in: runtime.root))
        let label = try XCTUnwrap(child("label", in: runtime.root))
        let parser = DocumentMarkdownParser()
        let original = document.text
        XCTAssertTrue(original.hasSuffix("\n```"))
        for (title, expected) in [("Append text", "```"), ("Clear", String(original.dropLast(4))), ("Restore", ""), ("Start stream", original)] {
            next.press()
            try await settle { next.text == title }
            XCTAssertEqual(document.text, expected)
            XCTAssertEqual(document.style != nil, expected == original)
            let rendered = try parser.attributedString(for: document.text)
            let text = String(rendered.characters)
            if expected.hasPrefix("##") {
                XCTAssertTrue(text.contains("const answer = 42"))
                XCTAssertFalse(text.contains("**native**"))
                XCTAssertTrue(rendered.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
            } else { XCTAssertEqual(text, expected) }
            XCTAssertEqual(label.text, "Literal label: **native**")
        }
    }

    func testMarkdownKeepsAltTextButNotExternalImagesOrCustomSchemeActions() throws {
        let value = try DocumentMarkdownParser().attributedString(for: "![diagram](https://example.org/chart.png) [site](https://example.org) [local](file:///tmp/example)")
        XCTAssertEqual(String(value.characters), "diagram site local")
        XCTAssertTrue(value.runs.allSatisfy { $0.imageURL == nil })
        XCTAssertEqual(value.runs.compactMap(\.link).map(\.absoluteString), ["https://example.org"])
    }

    func testControlledEditorRestoresRejectedDraftAndSubmitsCurrentText() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("compat-form"))
        defer { runtime.close() }
        let scroll = try XCTUnwrap(child("scroll", in: runtime.root))
        let editor = try XCTUnwrap(child("textEditor", in: scroll))
        let submitted = try XCTUnwrap(child("label", in: scroll))
        let draft = "one\n二"
        editor.editText("o")
        editor.editText(draft)
        editor.editText("This edit exceeds the form limit")
        try await settle { editor.text == draft }
        XCTAssertEqual(submitted.text, "")
        editor.submitText(editor.text)
        try await settle { editor.text.isEmpty && submitted.text == draft }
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

    func testCloseFinishesTimerBackedCommandReleaseOnceAfterOwnerDropsRuntime() async throws {
        var runtime: EffectSwiftUIRuntime? = try EffectSwiftUIRuntime(script: fixture("lifetime"))
        let disposed = { [weak runtime] in runtime == nil }
        let root = try XCTUnwrap(runtime?.root)
        XCTAssertNotNil(child("button", text: "Replace root (previous: none)", in: root))
        let trace = try XCTUnwrap(child("label", in: root))
        try await settle { trace.text == "acquire 1" }

        runtime?.close()
        runtime?.close()
        runtime = nil

        try await settle { trace.text == "acquire 1, release 1" && root.children.isEmpty && disposed() }
    }

    func testCloseDisposesScopedMountWithoutClosingUnrelatedCallerResources() async throws {
        let script = try "globalThis.callerOwnedScope = true;\n" + fixture("lifetime")
        let runtime = try EffectSwiftUIRuntime(script: script)
        let trace = try XCTUnwrap(child("label", in: runtime.root))
        try await settle { trace.text == "acquire caller, acquire 1" }

        var traceAtDisposal: String?
        runtime.close {
            traceAtDisposal = trace.text
            XCTAssertTrue(runtime.root.children.isEmpty)
        }
        try await settle { traceAtDisposal != nil }
        XCTAssertEqual(traceAtDisposal, "acquire caller, acquire 1, release 1")
    }

    func testReplacingRootInSameContextWaitsForPreviousCommandRelease() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("lifetime"))
        defer { runtime.close() }
        let trace = try XCTUnwrap(child("label", in: runtime.root))
        let replace = try XCTUnwrap(child("button", in: runtime.root))
        try await settle { trace.text == "acquire 1" }
        replace.press()

        try await settle { self.child("button", text: "Replace root (previous: acquire 1, release 1)", in: runtime.root) != nil }
        try await settle { trace.text == "acquire 1, release 1, acquire 2" }
        runtime.close()
        try await settle { trace.text == "acquire 1, release 1, acquire 2, release 2" && runtime.root.children.isEmpty }
    }

    func testUnhandledRootCommandDisplaysDiagnosticInsteadOfBlankSurface() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("failures"))
        defer { runtime.close() }
        try XCTUnwrap(child("button", text: "Fail root", in: runtime.root)).press()
        try await settle { self.find(in: runtime.root) { $0.text.contains("root command failed") } != nil }
        XCTAssertNotNil(find(in: runtime.root) { $0.text.contains("EffectSwiftUI") })
        XCTAssertNil(child("button", in: runtime.root))
    }

    func testMatchedErrorAndFailedChildLeaveParentInteractive() async throws {
        let runtime = try EffectSwiftUIRuntime(script: fixture("failures"))
        defer { runtime.close() }
        try XCTUnwrap(child("button", text: "Try save", in: runtime.root)).press()
        try await settle { self.child("label", text: "Save failed: offline", in: runtime.root) != nil }
        try XCTUnwrap(child("button", text: "Count: 0", in: runtime.root)).press()
        try await settle { self.child("button", text: "Count: 1", in: runtime.root) != nil }

        try XCTUnwrap(child("button", text: "Fail child", in: runtime.root)).press()
        try await settle { self.child("label", text: "Child unavailable", in: runtime.root) != nil }
        XCTAssertNil(child("button", text: "Fail child", in: runtime.root))
        try XCTUnwrap(child("button", text: "Count: 1", in: runtime.root)).press()
        try await settle { self.child("button", text: "Count: 2", in: runtime.root) != nil }
    }
}
