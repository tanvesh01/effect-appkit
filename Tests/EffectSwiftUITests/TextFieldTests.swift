#if os(macOS)
import AppKit
import JavaScriptCore
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class TextFieldTests: XCTestCase {
    func testFocusRequestsMoveAndReleaseTheNativeFieldEditor() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const plain = __suCreate('textField', ''), secure = __suCreate('secureField', ''), step = __suCreate('button', 'Next');
            for (const node of [plain, secure, step]) __suInsert(__suRoot, node, null);
            const requests = [[secure, 'true'], [plain, 'true'], [plain, 'false']];
            __suListen(step, () => { const [field, value] = requests.shift(); __suSet(field, 'focused', value); });
            """)
        defer { runtime.close() }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let hosting = NSHostingView(rootView: NodeView(node: runtime.root))
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func fields(in view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField, field.isEditable { return [field] }
            return view.subviews.flatMap { fields(in: $0) }
        }
        func settle(_ done: () -> Bool, line: UInt = #line) async throws {
            let end = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(done(), line: line)
        }
        try await settle { fields(in: hosting).count == 2 }
        let plain = try XCTUnwrap(fields(in: hosting).first { !($0 is NSSecureTextField) })
        let secure = try XCTUnwrap(fields(in: hosting).first { $0 is NSSecureTextField })
        let step = runtime.root.children[2]
        func ownsEditor(_ field: NSTextField) -> Bool {
            guard let editor = field.currentEditor() else { return false }
            return window.firstResponder === editor
        }
        plain.selectText(nil)
        try await settle { ownsEditor(plain) }
        step.press()
        try await settle { ownsEditor(secure) && !ownsEditor(plain) }
        step.press()
        try await settle { ownsEditor(plain) && !ownsEditor(secure) }
        step.press()
        try await settle { !ownsEditor(plain) && !ownsEditor(secure) }
        plain.selectText(nil)
        try await settle { ownsEditor(plain) }
    }

    #if DEBUG
    func testSecureFieldUsesNativeMaskedEntryAndNeverMatchesItsValue() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const field = __suCreate('secureField', ''); __suInsert(__suRoot, field, null);
            __suSet(field, 'placeholder', 'Test prompt'); __suSet(field, 'value', 'dummy-input');
            __suSet(field, 'accessibilityLabel', 'Access code'); __suSet(field, 'textFieldStyle', 'roundedBorder');
            """)
        defer { runtime.close() }
        let field = try XCTUnwrap(runtime.root.children.first)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: NodeView(node: field))
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func masked(_ view: NSView) -> NSSecureTextField? {
            if let input = view as? NSSecureTextField { return input }
            for child in view.subviews { if let input = masked(child) { return input } }
            return nil
        }
        let deadline = ContinuousClock.now + .seconds(2)
        while masked(host) == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNotNil(masked(host))

        let inspector = NativeInspector(root: runtime.root), context = try XCTUnwrap(JSContext())
        inspector.install { context.setObject($1, forKeyedSubscript: $0 as NSString) }
        inspector.appeared(field)
        context.setObject(field, forKeyedSubscript: "field" as NSString)
        func matches(_ key: String, _ query: String) throws -> Bool {
            let result = try XCTUnwrap(context.evaluateScript("__suDevToolsMatch(field, '\(key)', '\(query)')"))
            XCTAssertTrue(result.isBoolean)
            return result.toBool()
        }
        XCTAssertTrue(try matches("label", "Access code"))
        XCTAssertFalse(try matches("label", "Test prompt"))
        XCTAssertFalse(try matches("label", "dummy-input"))
        XCTAssertFalse(try matches("text", "dummy-input"))
    }
    #endif

    func testPromptWritesAndRejectedEditsKeepTheFocusedField() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const field = __suCreate('textField', ''), report = __suCreate('label', '');
            __suInsert(__suRoot, field, null); __suInsert(__suRoot, report, null);
            __suSet(field, 'placeholder', '**Name** %@');
            const submits = __suCreate('label', ''); __suInsert(__suRoot, submits, null);
            const reset = __suCreate('button', 'Reset'); __suInsert(__suRoot, reset, null);
            __suListen(reset, () => __suSet(field, 'value', 'Remote'));
            let saved = '', edits = 0, submissions = 0;
            __suListen(field, (value, event) => {
              if (event === 'submit') { __suSet(submits, 'value', `${++submissions}:${value}`); return; }
              __suSet(report, 'value', `${++edits}:${value}`);
              if (!value.includes('!')) saved = value;
              __suSet(field, 'value', saved);
              __suSet(field, 'placeholder', 'New prompt');
              __suSet(field, 'submitLabel', edits === 1 ? 'search' : '');
            });
            """)
        defer { runtime.close() }
        let field = runtime.root.children[0], report = runtime.root.children[1]
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let hosting = NSHostingView(rootView: NodeView(node: field))
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        func editable(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for child in view.subviews { if let field = editable(child) { return field } }
            return nil
        }
        func settle(_ done: () -> Bool, line: UInt = #line) async throws {
            let end = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(done(), line: line)
        }
        try await settle { editable(hosting) != nil }
        let control = try XCTUnwrap(editable(hosting))
        func prompt() -> String? { control.placeholderAttributedString?.string ?? control.placeholderString }
        XCTAssertEqual(prompt(), "**Name** %@")
        control.selectText(nil)
        let editor = try XCTUnwrap(control.currentEditor() as? NSTextView)
        editor.insertText("e\u{301}", replacementRange: editor.selectedRange())
        try await settle { prompt() == "New prompt" && report.text == "1:e\u{301}" }
        XCTAssertEqual(field.submitLabel, .search)
        XCTAssertEqual(Array(field.text.utf8), [0x65, 0xcc, 0x81])
        editor.insertText("!", replacementRange: editor.selectedRange())
        try await settle { report.text == "2:e\u{301}!" && editor.string == "e\u{301}" }
        XCTAssertEqual(field.submitLabel, .return)
        XCTAssertTrue(editable(hosting) === control)
        XCTAssertTrue(window.firstResponder === editor)
        let submits = runtime.root.children[2]
        XCTAssertEqual(submits.text, "")
        let returnKey = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36))
        window.sendEvent(returnKey)
        try await settle { !submits.text.isEmpty }
        XCTAssertEqual(Array(submits.text.utf8), Array("1:e\u{301}".utf8))
        XCTAssertEqual(report.text, "2:e\u{301}!")
        control.selectText(nil)
        let nextEditor = try XCTUnwrap(control.currentEditor() as? NSTextView)
        nextEditor.insertText("!", replacementRange: NSRange(location: nextEditor.string.utf16.count, length: 0))
        try await settle { report.text == "3:e\u{301}!" && nextEditor.string == "e\u{301}" }
        runtime.root.children[3].press()
        try await settle { nextEditor.string == "Remote" }
        XCTAssertEqual(report.text, "3:e\u{301}!")
    }
}
#elseif os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import EffectSwiftUI

@MainActor
final class TextFieldTests: XCTestCase {
    func testSubmitLabelChangesAndClearsOnOneNativeTextField() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const field = __suCreate('textField', ''), next = __suCreate('button', 'Next');
            __suInsert(__suRoot, field, null); __suInsert(__suRoot, next, null);
            const labels = ['search', 'send', '']; __suListen(next, () => __suSet(field, 'submitLabel', labels.shift()));
            """)
        defer { runtime.close() }
        let hosting = UIHostingController(rootView: NodeView(node: runtime.root.children[0]))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 100))
        window.rootViewController = hosting
        window.isHidden = false
        defer { window.isHidden = true }
        func field(in view: UIView) -> UITextField? {
            if let input = view as? UITextField { return input }
            for child in view.subviews { if let input = field(in: child) { return input } }
            return nil
        }
        func settle(_ done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }
        try await settle { field(in: hosting.view) != nil }
        let input = try XCTUnwrap(field(in: hosting.view))
        XCTAssertEqual(input.returnKeyType, .default)
        for expected: UIReturnKeyType in [.search, .send, .default] {
            runtime.root.children[1].press()
            try await settle { input.returnKeyType == expected }
            XCTAssertEqual(input.returnKeyType, expected)
            XCTAssertTrue(field(in: hosting.view) === input)
        }
    }
}
#endif
