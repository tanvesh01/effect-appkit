#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class MultilineEditorTests: XCTestCase {
    private func settle(_ condition: () -> Bool, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), line: line)
    }

    #if DEBUG
    func testPlaceholderChangesOnlyEmptyEditorPixels() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const editor = __suCreate('textEditor', ''); __suInsert(__suRoot, editor, null);
            __suSet(editor, 'accessibilityLabel', 'Draft');
            """)
        defer { runtime.close() }
        let node = try XCTUnwrap(runtime.root.children.first)
        _ = NSApplication.shared
        let host = NSHostingView(rootView: NodeView(node: node))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func editor(in view: NSView) -> NSTextView? {
            if let input = view as? NSTextView { return input }
            return view.subviews.lazy.compactMap { editor(in: $0) }.first
        }
        try await settle { editor(in: host)?.accessibilityLabel() == "Draft" }
        let input = try XCTUnwrap(editor(in: host))
        // Exclude the insertion point. Compare states of this editor, not SDK-specific golden pixels.
        func pixels() -> Data? {
            let rect = CGRect(x: 16, y: 0, width: 160, height: 20)
            guard let bitmap = input.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
            input.cacheDisplay(in: rect, to: bitmap)
            return bitmap.representation(using: .png, properties: [:])
        }
        let empty = try XCTUnwrap(pixels())
        runtime.evaluateDevelopmentScript("__suSet(editor, 'placeholder', 'Write a message…')")
        try await settle { pixels() != empty }
        let prompt = try XCTUnwrap(pixels())
        XCTAssertEqual(input.string, "")
        XCTAssertEqual(input.accessibilityLabel(), "Draft")
        input.insertText("A draft", replacementRange: NSRange(location: 0, length: 0))
        try await settle { node.text == "A draft" && pixels() != prompt }
        runtime.evaluateDevelopmentScript("__suSet(editor, 'value', '')")
        try await settle { input.string.isEmpty && pixels() == prompt }
        runtime.evaluateDevelopmentScript("__suSet(editor, 'placeholder', '')")
        try await settle { pixels() == empty }
        XCTAssertEqual(input.accessibilityLabel(), "Draft")
    }

    func testPickingProtectsTheEditorWhileAHotUpdateChangesItsStyleAndIdentifier() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const scroll = __suCreate('scroll', ''), editor = __suCreate('textEditor', 'live draft');
            __suSet(editor, 'focused', 'true');
            __suInsert(scroll, editor, null); __suInsert(__suRoot, scroll, null);
            """)
        defer { runtime.close() }
        let inspector = NativeInspector(root: runtime.root)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: DevToolsSurface(root: runtime.root, inspector: inspector))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await settle { (window.firstResponder as? NSTextView)?.string == "live draft" }
        let input = try XCTUnwrap(window.firstResponder as? NSTextView)
        inspector.togglePicking()
        try await settle { !input.isEditable }
        runtime.evaluateDevelopmentScript("""
            __suSet(editor, 'style', '{"padding":4}');
            __suSet(editor, 'accessibilityIdentifier', 'draft');
            """)
        try await settle { input.accessibilityIdentifier() == "draft" }
        inspector.togglePicking()
        try await settle { input.isEditable && input.window === window }
        input.insertText("!", replacementRange: NSRange(location: 10, length: 0))
        XCTAssertEqual(runtime.root.children.first?.children.first?.text, "live draft!")
    }
    #endif

    func testFocusedDraftSurvivesEchoAndCompositionThenSubmitsOnce() async throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const make = (kind, value) => {
              const node = __suCreate(kind, value); __suInsert(__suRoot, node, null); return node;
            };
            const editor = make('textEditor', 'effect'), changes = make('label', ''), submits = make('label', '');
            const replace = make('button', ''), blur = make('button', '');
            __suSet(editor, 'focused', 'true');
            __suSet(editor, 'accessibilityLabel', 'Draft');
            let edits = 0, submissions = 0;
            __suListen(editor, (value, event) => {
              if (event === 'submit') __suSet(submits, 'value', `${++submissions}:${value}`);
              else {
                __suSet(changes, 'value', `${++edits}:${value}`);
                __suSet(editor, 'value', value);
                __suSet(editor, 'accessibilityLabel', `Draft ${edits}`);
              }
            });
            __suListen(replace, () => {
              __suSet(editor, 'style', '{"editorBackgroundHidden":true,"textInset":12,"padding":4,"cornerRadius":8,"border":{"width":1,"color":"primary"}}');
              __suSet(editor, 'value', 'remote'); __suSet(editor, 'accessibilityLabel', 'Refresh');
            });
            __suListen(blur, () => { __suSet(editor, 'style', ''); __suSet(editor, 'focused', 'false'); });
            const normalize = make('button', ''), spellings = ['\\u00e9', 'e\\u0301'];
            __suListen(normalize, () => __suSet(editor, 'value', spellings.shift()));
            """)
        defer { runtime.close() }
        let nodes = runtime.root.children
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: NodeView(node: nodes[0]))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        func returnKey(_ flags: NSEvent.ModifierFlags = [], repeat isRepeat: Bool = false) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: "\r",
                                          charactersIgnoringModifiers: "\r", isARepeat: isRepeat, keyCode: 36))
        }
        try await settle { (window.firstResponder as? NSTextView)?.accessibilityLabel() == "Draft" }
        let input = try XCTUnwrap(window.firstResponder as? NSTextView)
        let originalInset = input.textContainerInset, originalPadding = input.textContainer?.lineFragmentPadding
        let current = NSRange(location: NSNotFound, length: 0)
        input.setSelectedRange(NSRange(location: 1, length: 0))
        input.insertText("X", replacementRange: current)
        input.insertText("Y", replacementRange: current)
        try await settle { input.accessibilityLabel() == "Draft 2" }
        XCTAssertEqual(nodes[1].text, "2:eXYffect")
        XCTAssertEqual(input.selectedRange(), NSRange(location: 3, length: 0))

        input.setSelectedRange(NSRange(location: 3, length: 2))
        input.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0), replacementRange: current)
        nodes[3].press()
        try await settle { input.accessibilityLabel() == "Refresh" }
        XCTAssertTrue(window.firstResponder === input)
        XCTAssertEqual(input.textContainerInset, NSSize(width: 12, height: 12))
        XCTAssertEqual(input.textContainer?.lineFragmentPadding, 0)
        XCTAssertFalse(input.drawsBackground)
        XCTAssertEqual(input.enclosingScrollView?.drawsBackground, false)
        XCTAssertEqual(input.string, "eXYかなect")
        XCTAssertEqual(input.markedRange(), NSRange(location: 3, length: 2))
        XCTAssertEqual(nodes[1].text, "2:eXYffect")
        XCTAssertTrue(window.performKeyEquivalent(with: try returnKey(.command)))
        XCTAssertEqual(nodes[2].text, "")
        XCTAssertTrue(input.hasMarkedText())

        input.insertText("仮名", replacementRange: current)
        window.sendEvent(try returnKey())
        XCTAssertFalse(input.hasMarkedText())
        XCTAssertEqual(input.string, "eXY仮名\nect")
        XCTAssertEqual(nodes[1].text, "4:eXY仮名\nect")
        XCTAssertEqual(nodes[2].text, "")
        XCTAssertTrue(window.performKeyEquivalent(with: try returnKey(.command)))
        XCTAssertTrue(window.performKeyEquivalent(with: try returnKey(.command, repeat: true)))
        XCTAssertEqual(nodes[2].text, "1:eXY仮名\nect")
        XCTAssertEqual(nodes[1].text, "4:eXY仮名\nect")

        input.setSelectedRange(NSRange(location: 2, length: 5))
        nodes[3].press()
        try await settle { input.string == "remote" }
        XCTAssertEqual(input.selectedRange(), NSRange(location: 2, length: 4))
        XCTAssertEqual(nodes[1].text, "4:eXY仮名\nect")
        nodes[5].press()
        try await settle { input.string.utf8.elementsEqual("\u{e9}".utf8) }
        nodes[5].press()
        try await settle { input.string.utf8.elementsEqual("e\u{301}".utf8) }
        nodes[4].press()
        try await settle { window.firstResponder !== input }
        XCTAssertEqual(input.textContainerInset, originalInset)
        XCTAssertEqual(input.textContainer?.lineFragmentPadding, originalPadding)
        XCTAssertTrue(input.drawsBackground)
        XCTAssertEqual(input.enclosingScrollView?.drawsBackground, true)
    }
}
#endif
