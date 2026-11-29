import AppKit
import EffectAppKit
import XCTest

@MainActor
final class FormTests: XCTestCase {
    private func mount() throws -> (NSWindow, EffectAppKitView) {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("dist/form.js")
        let surface = try EffectAppKitView(script: String(contentsOf: url, encoding: .utf8))
        let window = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 380, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = surface
        window.makeKeyAndOrderFront(nil)
        surface.layoutSubtreeIfNeeded()
        return (window, surface)
    }

    private func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap { views($0) } }
    private func wait(_ message: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), message)
    }
    private func key(_ window: NSWindow, _ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                                       isARepeat: false, keyCode: code))
    }

    #if DEBUG
    func testSecureEditIsRedactedOnTheActualDevToolsLogSocket() async throws {
        let collector = Process(), output = Pipe()
        collector.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        collector.arguments = ["bun", tests.appendingPathComponent("form-wire-test.mjs").path]
        collector.standardOutput = output
        try collector.run()
        defer { if collector.isRunning { collector.terminate() } }
        var lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        let port = try await lines.next()
        let number = try XCTUnwrap(port.flatMap(UInt16.init))
        let (window, surface) = try { () throws -> (NSWindow, EffectAppKitView) in
            let env = ProcessInfo.processInfo.environment
            let config = ["EFFECT_APPKIT_DEVTOOLS": "inspect", "EFFECT_APPKIT_DEVTOOLS_PORT": String(number)]
            for (key, value) in config { setenv(key, value, 1) }
            defer {
                for key in config.keys {
                    if let original = env[key] { setenv(key, original, 1) } else { unsetenv(key) }
                }
            }
            return try mount()
        }()
        defer { surface.close(); window.orderOut(nil) }
        let code = try XCTUnwrap(views(surface).first { $0.accessibilityIdentifier() == "code" } as? NSSecureTextField)
        let name = try XCTUnwrap(views(surface).first { $0.accessibilityIdentifier() == "name" } as? NSTextField)
        let selection = try XCTUnwrap(views(surface).first { $0.accessibilityIdentifier() == "selection" } as? NSTextField)
        try await wait("initial focus request finished") { selection.stringValue.hasPrefix("Name selection") }
        XCTAssertTrue(window.makeFirstResponder(code))
        let editor = try XCTUnwrap(code.currentEditor() as? NSTextView)
        editor.insertText("wire-test-canary", replacementRange: editor.selectedRange())
        XCTAssertTrue(window.makeFirstResponder(name))
        let result = try await lines.next()
        XCTAssertEqual(result, "redacted")
        XCTAssertEqual(code.stringValue, "wire-test-canary", "Redaction must not replace the actual editable value")
    }
    #endif

    func testTypeScriptFormAcceptsRejectsAndSubmitsNativeInputWithoutLosingSelectionOrMarkedText() async throws {
        let (window, surface) = try mount()
        defer { surface.close(); window.orderOut(nil) }
        let controls = views(surface)
        let name = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "name" } as? NSTextField)
        let selection = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "selection" } as? NSTextField)
        let status = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "status" } as? NSTextField)
        try await wait("focus should reflect the native field editor") { selection.stringValue.hasPrefix("Name selection") }
        let editor = try XCTUnwrap(name.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 0, length: 3))
        editor.setSelectedRange(NSRange(location: 1, length: 1))
        try await wait("selected UTF-16 range reached TS") { selection.stringValue == "Name selection 1–2" }
        editor.keyDown(with: try key(window, "!", 18, .shift))
        try await wait("model rejected the edit") { status.stringValue.contains("cannot contain") && editor.string == "Ada" }
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 1))
        XCTAssertEqual(selection.stringValue, "Name selection 1–2")
        editor.keyDown(with: try key(window, "v", 9))
        try await wait("native key accepted") { editor.string == "Ava" && status.stringValue == "Editing" }
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 2, length: 0))
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        try await wait("model renders during composition") { status.stringValue == "Composing" }
        XCTAssertTrue(editor.hasMarkedText())
        XCTAssertEqual(editor.string, "Avにa")
        editor.unmarkText() // Committing the same string may not post another didChangeText.
        try await wait("final unmarked edit accepted") { status.stringValue == "Editing" && !editor.hasMarkedText() }
        editor.keyDown(with: try key(window, "\r", 36))
        try await wait("Return submitted TS model, not just visible editor text") { status.stringValue == "Saved Avにa" }
        XCTAssertTrue(window.performKeyEquivalent(with: try key(window, "\u{1b}", 53)))
        try await wait("Escape shortcut reset the controlled field") { editor.string == "Ada" && status.stringValue == "Cancelled" }
    }

    func testGlassFieldKeepsItsNativeEditorWhenItsStyleIsRemoved() throws {
        _ = NSApplication.shared
        let surface = try EffectAppKitView(script: """
            const search = __akCreate('searchField', ''), code = __akCreate('secureField', ''), status = __akCreate('label', '');
            for (const [node, id] of [[search, 'query'], [code, 'secret'], [status, 'result']]) {
              __akAttribute(node, 'data-testid', id);
              if (node !== status) __akSet(node, 'controlStyle', '"glass"');
              __akInsert(__akRoot, node, null);
            }
            __akSet(search, 'value', 'notes');
            __akListen(search, (payload, name) => {
              if (name === 'submit') {
                __akSet(status, 'value', payload);
                __akSet(search, 'controlStyle', 'null');
              }
            });
            """)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        defer { surface.close(); window.orderOut(nil) }
        window.contentView = surface
        window.makeKeyAndOrderFront(nil)
        surface.layoutSubtreeIfNeeded()
        let controls = views(surface)
        let search = try XCTUnwrap(controls.first { $0.identifier?.rawValue == "query" } as? NSSearchField)
        let code = try XCTUnwrap(controls.first { $0.identifier?.rawValue == "secret" } as? NSSecureTextField)
        let result = try XCTUnwrap(controls.first { $0.identifier?.rawValue == "result" } as? NSTextField)
        XCTAssertEqual(code.accessibilitySubrole(), .secureTextField)
        XCTAssertFalse(search.isBezeled)
        XCTAssertTrue(window.makeFirstResponder(search))
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        editor.insertText("!", replacementRange: editor.selectedRange())
        XCTAssertFalse(search.cancelButtonBounds.isEmpty)
        editor.keyDown(with: try key(window, "\r", 36))
        XCTAssertEqual(result.stringValue, "notes!")
        XCTAssertEqual(search.isBezeled, NSSearchField().isBezeled)
        XCTAssertTrue(window.firstResponder === editor)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 0))
    }

    func testNativeTabLoopRolesSearchSecureAndMultiline() async throws {
        let (window, surface) = try mount()
        defer { surface.close(); window.orderOut(nil) }
        let controls = views(surface)
        let name = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "name" } as? NSTextField)
        let search = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "search" } as? NSSearchField)
        let code = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "code" } as? NSSecureTextField)
        let notes = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "notes" } as? NSTextView)
        let selection = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "selection" } as? NSTextField)
        let status = try XCTUnwrap(controls.first { $0.accessibilityIdentifier() == "status" } as? NSTextField)
        let group = try XCTUnwrap(controls.first { $0.accessibilityLabel() == "Contact details" })
        XCTAssertEqual(group.accessibilityRole(), .group)
        XCTAssertTrue(group.isAccessibilityElement())
        XCTAssertEqual(name.accessibilityLabel(), "Contact name")
        XCTAssertEqual(name.accessibilityHelp(), "Enter a name without spaces or exclamation marks.")
        XCTAssertEqual(name.placeholderString, "Contact name")
        XCTAssertEqual(code.accessibilitySubrole(), .secureTextField)
        XCTAssertEqual(search.accessibilitySubrole(), .searchField)
        XCTAssertEqual(notes.accessibilityRole(), .textArea)
        XCTAssertEqual(notes.accessibilityPlaceholderValue(), "Notes")
        try await wait("name receives initial focus") { selection.stringValue.hasPrefix("Name selection") }
        try XCTUnwrap(name.currentEditor() as? NSTextView).keyDown(with: key(window, "\t", 48))
        try await wait("ranked Tab skips visual neighbor search") { code.currentEditor() != nil && selection.stringValue == "Name not focused" }
        let secureEditor = try XCTUnwrap(code.currentEditor() as? NSTextView)
        secureEditor.insertText("xyz", replacementRange: secureEditor.selectedRange())
        secureEditor.keyDown(with: try key(window, "\u{19}", 48, .shift))
        try await wait("Shift-Tab reverses custom order") { name.currentEditor() != nil }
        XCTAssertEqual(code.stringValue, "xyz")
        XCTAssertTrue(window.makeFirstResponder(search))
        let searchEditor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        searchEditor.insertText("abc", replacementRange: searchEditor.selectedRange())
        searchEditor.keyDown(with: try key(window, "\t", 48))
        try await wait("Tab continues into the unranked native text area") { window.firstResponder === notes }
        XCTAssertEqual(search.stringValue, "abc")
        notes.insertText("A", replacementRange: notes.selectedRange())
        notes.keyDown(with: try key(window, "\r", 36))
        notes.insertText("B", replacementRange: notes.selectedRange())
        XCTAssertEqual(notes.string, "A\nB")
        XCTAssertTrue(window.performKeyEquivalent(with: try key(window, "\r", 36, .command)))
        try await wait("multiline ⌘Return submits") { status.stringValue == "Saved Ada" }
        let lock = try XCTUnwrap(controls.compactMap { $0 as? NSButton }.first { $0.title.hasPrefix("Lock") })
        lock.performClick(nil)
        try await wait("model disables search and locks notes and name") { !search.isEnabled && !name.isEditable && !notes.isEditable }
        XCTAssertTrue(name.isSelectable && notes.isSelectable)
        let editNotes = try XCTUnwrap(controls.compactMap { $0 as? NSButton }.first { $0.title == "Edit notes" })
        XCTAssertTrue(window.makeFirstResponder(code))
        editNotes.performClick(nil)
        try await wait("a ref Command focuses the text view, not its scrolling container") {
            status.stringValue == "Editing notes" && window.firstResponder === notes
        }
        notes.keyDown(with: try key(window, "x", 7))
        XCTAssertEqual(notes.string, "A\nB", "Read-only text must not accept typing")
    }
}
