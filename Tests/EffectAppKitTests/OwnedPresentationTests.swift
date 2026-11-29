import AppKit
import EffectAppKit
import XCTest

@MainActor
final class OwnedPresentationTests: XCTestCase {
    private struct Props: Encodable { let kind: String; let acceptDismiss: Bool }
    private weak var shownPopover: NSPopover?

    @objc private func didShowPopover(_ note: Notification) { shownPopover = note.object as? NSPopover }

    func testInitiallyPresentedSheetAppliesPendingFieldFocusAndClosesWithSurface() async throws {
        _ = NSApplication.shared
        let surface = try EffectAppKitView(script: """
            const sheet = __akCreate("sheet", ""), first = __akCreate("textField", ""), second = __akCreate("textField", "");
            __akSet(second, "focused", "true");
            __akAttribute(second, "data-testid", "pending");
            __akSet(sheet, "presented", "true");
            __akInsert(sheet, first, null); __akInsert(sheet, second, null); __akInsert(__akRoot, sheet, null);
            """)
        let host = window(surface)
        host.makeKeyAndOrderFront(nil)
        defer { surface.close(); host.close() }
        func pending() -> NSTextField? { field("pending", in: host.attachedSheet?.contentView) }
        try await eventually("A request made before window attachment focuses the second field in the new sheet") {
            guard let editor = pending()?.currentEditor() else { return false }
            return host.attachedSheet?.firstResponder === editor
        }
        let second = try XCTUnwrap(pending())
        surface.close()
        try await eventually("Surface teardown closes its native presentation") { host.attachedSheet == nil && second.window == nil }
    }

    private func find<V: NSView>(_ root: NSView?, _ match: (V) -> Bool) -> V? {
        guard let root else { return nil }
        if let view = root as? V, match(view) { return view }
        for child in root.subviews { if let view = find(child, match) { return view } }
        return nil
    }

    private func field(_ id: String, in root: NSView?) -> NSTextField? { find(root) { $0.identifier?.rawValue == id } }

    private func click(_ title: String, in root: NSView?) throws {
        try XCTUnwrap(find(root) { (b: NSButton) in b.title == title }).performClick(nil)
    }

    private func eventually(_ message: String, file: StaticString = #filePath, line: UInt = #line, _ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !check(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(check(), message, file: file, line: line)
    }

    private func window(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 540, height: 340), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.contentView = view
        return window
    }

    func testModelOwnsSheetAndPopoverAndCommandsUseOnlyTheirLiveFields() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.setActivationPolicy(policy) }
        NotificationCenter.default.addObserver(self, selector: #selector(didShowPopover(_:)), name: NSPopover.didShowNotification, object: nil)
        defer { NotificationCenter.default.removeObserver(self) }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("dist/owned-presentation.js")
        let script = try String(contentsOf: url, encoding: .utf8)
        for kind in ["sheet", "popover"] {
            let surface = try EffectAppKitView(script: script)
            let host = window(surface)
            defer { surface.close(); host.close() }
            try surface.updateProps(Props(kind: kind, acceptDismiss: false))
            bringWorkspaceWindowForward(host)
            let original = try XCTUnwrap(field("prior", in: surface))
            let state = try XCTUnwrap(field("state", in: surface)), result = try XCTUnwrap(field("result", in: surface))
            let range = try XCTUnwrap(field("range", in: surface))
            XCTAssertTrue(host.makeFirstResponder(original))
            func open() throws {
                let edit = try XCTUnwrap(host.toolbar?.items.first { $0.label == "Edit" })
                XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(edit.action), to: edit.target, from: edit))
            }
            try open()
            try await eventually("\(kind): the opening update's Focus command and real focusChange succeeded") {
                result.stringValue == "focus:true" && state.stringValue == "true:0:true"
            }
            let presented = try XCTUnwrap(NSApp.windows.first { $0.isVisible && self.field("second", in: $0.contentView) != nil })
            XCTAssertFalse(presented === host)
            if kind == "sheet" { XCTAssertTrue(presented === host.attachedSheet) }
            let first = try XCTUnwrap(field("first", in: presented.contentView)), second = try XCTUnwrap(field("second", in: presented.contentView))
            let editor = try XCTUnwrap(second.currentEditor() as? NSTextView)
            XCTAssertTrue(presented.firstResponder === editor)
            editor.setSelectedRange(NSRange(location: 1, length: 2))
            try await eventually("\(kind): receives UTF-16 selection in the presented field editor") { range.stringValue == "1:3" }
            let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: presented.windowNumber,
                                                    context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
            editor.keyDown(with: tab)
            try await eventually("\(kind): ranked Tab moves from second to first") { first.currentEditor() != nil && state.stringValue == "true:0:false" }
            try click("Focus", in: surface)
            try await eventually("\(kind): public Focus returns to the second field") { second.currentEditor() != nil && state.stringValue == "true:0:true" }
            try click("Blur", in: surface)
            try await eventually("\(kind): public Blur resigns its field editor") { result.stringValue == "blur:true" && state.stringValue == "true:0:false" }

            let scroll = try XCTUnwrap(second.enclosingScrollView), document = try XCTUnwrap(scroll.documentView)
            let box = document.convert(second.bounds, from: second)
            scroll.contentView.scroll(to: NSPoint(x: 0, y: box.midY > document.bounds.midY ? 0 : document.bounds.maxY))
            XCTAssertFalse(scroll.documentVisibleRect.intersects(box))
            try click("Reveal", in: surface)
            try await eventually("\(kind): revealed the field in the native clip view") { result.stringValue == "scroll:true" && scroll.documentVisibleRect.intersects(box) }
            try click("Measure", in: surface)
            try await eventually("\(kind): measured the field") { result.stringValue.hasPrefix("{") }
            let rect = try JSONDecoder().decode([String: CGFloat].self, from: Data(result.stringValue.utf8))
            let screen = presented.convertToScreen(second.convert(second.bounds, to: nil))
            let local = surface.convert(host.convertFromScreen(screen), from: nil)
            XCTAssertEqual(rect["x"], local.minX); XCTAssertEqual(rect["y"], local.minY)
            XCTAssertEqual(rect["width"], local.width); XCTAssertEqual(rect["height"], local.height)

            if kind == "popover" {
                try await eventually("Popover is shown") { self.shownPopover?.isShown == true }
                try XCTUnwrap(shownPopover).performClose(nil)
            } else { try click("Done", in: presented.contentView) }
            try await eventually("\(kind): one dismissal request; model declined it") { state.stringValue == "true:1:false" && second.window === presented }
            try surface.updateProps(Props(kind: kind, acceptDismiss: true))
            let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: presented.windowNumber,
                                                       context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            XCTAssertTrue(presented.performKeyEquivalent(with: escape))
            try await eventually("\(kind): Escape closes once and restores the original responder") {
                state.stringValue == "false:2:false" && second.window == nil && original.currentEditor() != nil && host.firstResponder === original.currentEditor()
            }
            try open()
            try await eventually("\(kind): reopening reacquires the same owned ref") { state.stringValue == "true:2:true" && result.stringValue == "focus:true" }
            try click("Save", in: second.window?.contentView)
            try await eventually("\(kind): setting presented=false does not feed back another dismiss") { second.window == nil && state.stringValue == "false:2:false" }

            // A stale ref must not acquire authority even if an embedder attaches the old view elsewhere.
            let otherResponder = NSTextView(), foreign = window(NSView())
            defer { foreign.close() }
            foreign.contentView?.addSubview(otherResponder)
            foreign.contentView?.addSubview(second)
            XCTAssertTrue(foreign.makeFirstResponder(otherResponder))
            for (action, expected) in [("Focus", "focus:false"), ("Blur", "blur:false"), ("Reveal", "scroll:false"), ("Measure", "null")] {
                try click(action, in: surface)
                try await eventually("\(kind): \(action) rejects the old field") { result.stringValue == expected }
                XCTAssertTrue(foreign.firstResponder === otherResponder)
            }
        }
    }
}
