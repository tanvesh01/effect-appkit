import AppKit
import EffectAppKit
import EffectAppKitTesting
import XCTest

@MainActor
final class ControlledTextTests: XCTestCase {
    private func withFields(services: [NativeAppService] = [], scriptSuffix: String = "", _ test: (NativeTestDriver) async throws -> Void) async throws {
        _ = NSApplication.shared
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("dist/controlled-text.js")
        let surface = try EffectAppKitView(script: String(contentsOf: script, encoding: .utf8) + "\n" + scriptSuffix, services: services)
        let window = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 480, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface
        window.makeKeyAndOrderFront(nil)
        defer { surface.close(); window.orderOut(nil) }
        surface.layoutSubtreeIfNeeded()
        let driver = NativeTestDriver(root: surface)
        try await driver.waitFor(.init(id: "draft"))
        try await test(driver)
    }

    private func editor(_ driver: NativeTestDriver, _ id: String) throws -> NSTextView {
        let locator = NativeLocator(id: id)
        try driver.focus(locator)
        return try XCTUnwrap(driver.find(locator).window?.firstResponder as? NSTextView)
    }

    private func insert(_ value: String, in text: NSTextView) {
        text.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func eventually(_ description: String, file: StaticString = #filePath, line: UInt = #line,
                            _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), description, file: file, line: line)
    }

    private func expect(_ editor: NSTextView, _ value: String, _ start: Int, _ end: Int,
                        file: StaticString = #filePath, line: UInt = #line) async throws {
        try await eventually("Expected \(value.debugDescription) selected \(start)..<\(end)", file: file, line: line) {
            editor.string == value && editor.selectedRange() == NSRange(location: start, length: end - start)
        }
    }

    func testDraftRejectsOverlongReplacementAndAcceptsInsertionAtCaret() async throws {
        try await withFields { driver in
            let draft = try self.editor(driver, "draft")
            let model = try XCTUnwrap(driver.find(.init(id: "modelDraft")) as? NSTextField)
            self.insert("Short title", in: draft)
            try await self.eventually("Initial title reached the model") { model.stringValue == "Short title" }
            draft.selectAll(nil)
            self.insert(String(repeating: "x", count: 21), in: draft)
            try await self.expect(draft, "Short title", 0, 11)
            XCTAssertEqual(model.stringValue, "Short title")

            draft.selectAll(nil)
            self.insert("abcdef", in: draft)
            try await self.eventually("Replacement reached the model") { model.stringValue == "abcdef" }
            draft.setSelectedRange(NSRange(location: 2, length: 0))
            self.insert("X", in: draft)
            try await self.eventually("Insertion reached the model") { model.stringValue == "abXcdef" }
            try await self.expect(draft, "abXcdef", 3, 3)
        }
    }

    func testRapidTypingBeforeReconciliationKeepsBothCharactersAndCaret() async throws {
        // Keep a JS frame on the stack during both native edits. JavaScriptCore drains
        // the normal render and write-back microtasks when the outer call returns.
        var trigger: NativeAppService.Emit?
        var typeBurst: (() -> Void)?
        let service = NativeAppService("typing") {
            .init(call: { _, _ in typeBurst?(); return NSNull() },
                  listen: { _, _, emit in trigger = emit; return { trigger = nil } })
        }
        let script = #";__akServiceListen("typing", "ready", "null", () => __akServiceCall("typing", "insert", "null"));"#
        try await withFields(services: [service], scriptSuffix: script) { driver in
            let draft = try self.editor(driver, "draft")
            let model = try XCTUnwrap(driver.find(.init(id: "modelDraft")) as? NSTextField)
            self.insert("effect", in: draft)
            try await self.eventually("Seed reached the model") { model.stringValue == "effect" }
            draft.setSelectedRange(NSRange(location: 1, length: 0))
            typeBurst = {
                self.insert("X", in: draft)
                self.insert("Y", in: draft)
                XCTAssertEqual(model.stringValue, "effect", "Both edits must precede reconciliation")
                XCTAssertEqual(draft.string, "eXYffect")
            }
            try XCTUnwrap(trigger)(.value(NSNull()))
            try await self.eventually("Both edits reached the model") { model.stringValue == "eXYffect" }
            try await self.expect(draft, "eXYffect", 3, 3)
        }
    }

    func testRejectedEditRestoresInsertionPointOrReplacedRange() async throws {
        try await withFields { driver in
            let fixed = try self.editor(driver, "fixed")
            fixed.setSelectedRange(NSRange(location: 3, length: 0))
            self.insert("a", in: fixed)
            try await self.expect(fixed, "123456", 3, 3)
            fixed.setSelectedRange(NSRange(location: 3, length: 3))
            self.insert("a", in: fixed)
            try await self.expect(fixed, "123456", 3, 6)

            // A vetoed native edit makes no change. The upstream fallback concerns the *next*, unannounced
            // edit: a text service can change the storage and report didChangeText without a matching pre-edit.
            fixed.setSelectedRange(NSRange(location: 1, length: 0))
            try XCTUnwrap(fixed.textStorage).replaceCharacters(in: NSRange(location: 3, length: 0), with: "x")
            fixed.setSelectedRange(NSRange(location: 4, length: 0))
            fixed.didChangeText()
            try await self.expect(fixed, "123456", 3, 3)
        }
    }

    func testNormalizedTextMapsTheCaretThroughChangedTextAndAtTheEnd() async throws {
        try await withFields { driver in
            let upper = try self.editor(driver, "upper")
            let model = try XCTUnwrap(driver.find(.init(id: "modelUpper")) as? NSTextField)
            upper.setSelectedRange(NSRange(location: 1, length: 0))
            self.insert("X", in: upper)
            try await self.eventually("Uppercase edit committed before reset") { model.stringValue == "AXBCDEF" }
            upper.setSelectedRange(NSRange(location: 5, length: 0))
            try driver.press(.init(role: .button, label: "Reset"))
            try await self.expect(upper, "ABCDEF", 4, 4)
            upper.setSelectedRange(NSRange(location: 3, length: 0))
            self.insert("x", in: upper)
            try await self.expect(upper, "ABCXDEF", 4, 4)

            let card = try self.editor(driver, "card")
            card.setSelectedRange(NSRange(location: 4, length: 0))
            self.insert("5", in: card)
            try await self.expect(card, "1234 5", 6, 6)
            card.setSelectedRange(NSRange(location: 2, length: 0))
            self.insert("9", in: card)
            try await self.expect(card, "1293 45", 3, 3)
        }
    }

    func testModelPushClampsFocusedSelectionAndDoesNotRestoreInactiveSelection() async throws {
        try await withFields { driver in
            let pushed = try self.editor(driver, "pushed")
            let other = try XCTUnwrap(driver.find(.init(id: "other")) as? NSTextView)
            let selected = NSRange(location: 2, length: 6)
            other.setSelectedRange(selected)
            pushed.setSelectedRange(selected)
            try driver.press(.init(role: .button, label: "Push"))
            try await self.expect(pushed, "hello", 2, 5)
            try await self.expect(other, "hello", 5, 5)
            XCTAssertTrue(try driver.isFocused(.init(id: "pushed")))
            let email = try self.editor(driver, "email")
            try driver.press(.init(role: .button, label: "Push"))
            try await self.eventually("Second model push updates the newly focused field") { email.string == "hello world" }
        }
    }

    func testDelayedAcceptanceRestoresOriginalEditCaret() async throws {
        try await withFields { driver in
            let pushed = try self.editor(driver, "pushed")
            pushed.setSelectedRange(NSRange(location: 6, length: 0))
            self.insert("X", in: pushed)
            try await self.expect(pushed, "hello world", 6, 6)
            try driver.press(.init(role: .button, label: "Accept"))
            try await self.expect(pushed, "hello Xworld", 7, 7)
        }
    }

    func testRejectedCompositionSurvivesRedrawUntilCommitThenRestoresRange() async throws {
        try await withFields { driver in
            let fixed = try self.editor(driver, "fixed")
            fixed.setSelectedRange(NSRange(location: 1, length: 3))
            fixed.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0),
                                replacementRange: NSRange(location: NSNotFound, length: 0))
            let other = try XCTUnwrap(driver.find(.init(id: "other")) as? NSTextView)
            try driver.press(.init(role: .button, label: "Push"))
            try await self.eventually("An unrelated model update rendered during composition") { other.string == "hello" }
            XCTAssertTrue(fixed.hasMarkedText())
            try await self.expect(fixed, "1か56", 2, 2)
            fixed.unmarkText()
            try await self.expect(fixed, "123456", 1, 4)
            XCTAssertFalse(fixed.hasMarkedText())
        }
    }

    func testPastingCopiedSelectionReplacesRangeAndCommitsTheResult() async throws {
        try await withFields { driver in
            let draft = try self.editor(driver, "draft")
            let model = try XCTUnwrap(driver.find(.init(id: "modelDraft")) as? NSTextField)
            self.insert("abcdef", in: draft)
            try await self.eventually("Seed text committed") { model.stringValue == "abcdef" }
            // Exercise NSTextView's native copy/paste path without overwriting the user's clipboard.
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            draft.setSelectedRange(NSRange(location: 1, length: 2))
            XCTAssertTrue(draft.writeSelection(to: board, types: draft.writablePasteboardTypes))
            XCTAssertEqual(board.string(forType: .string), "bc")
            draft.setSelectedRange(NSRange(location: 3, length: 2))
            XCTAssertTrue(draft.readSelection(from: board))
            try await self.eventually("Pasted replacement reached the model") { model.stringValue == "abcbcf" }
            try await self.expect(draft, "abcbcf", 5, 5)
        }
    }
}
