import AppKit
import XCTest
@testable import EffectAppKit

// XCTest runs a main run loop, not NSApplication.run(). Dispatch activation
// events from WindowServer so isKeyWindow, first mouse and menu routing are real.
@MainActor func bringWorkspaceWindowForward(_ window: NSWindow, file: StaticString = #filePath, line: UInt = #line) {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    let deadline = Date(timeIntervalSinceNow: 2)
    while !window.isKeyWindow && Date() < deadline {
        if let event = NSApp.nextEvent(matching: .any, until: deadline, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
    }
    XCTAssertTrue(window.isKeyWindow, file: file, line: line)
}

final class WorkspaceSurfaceTests: XCTestCase {
    @MainActor private func find<T: NSView>(_ type: T.Type, in root: NSView, where match: (T) -> Bool = { _ in true }) -> T? {
        if let view = root as? T, match(view) { return view }
        for child in root.subviews { if let found = find(type, in: child, where: match) { return found } }
        return nil
    }

    @MainActor private func window(_ view: NSView) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 1000, height: 600), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.animationBehavior = .none
        w.contentView = view; w.makeKeyAndOrderFront(nil); w.displayIfNeeded()
        return w
    }

    @MainActor private func eventually(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let until = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < until { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor func testNotebookUsesRendererChildrenAndNativeSelectionAndToolbarActions() async throws {
        _ = NSApplication.shared
        let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("dist/desktop.js")
        let surface = try EffectAppKitView(script: String(contentsOf: bundle, encoding: .utf8))
        let w = window(surface)
        defer { surface.close(); w.close() }
        XCTAssertEqual(w.title, "Travel Notebook")
        let split = try XCTUnwrap(find(NSSplitView.self, in: surface))
        XCTAssertEqual(split.arrangedSubviews.count, 3)
        XCTAssertEqual(split.bounds.width, surface.bounds.width, accuracy: 2)
        XCTAssertEqual(surface.bounds.width, 1000, accuracy: 2, "A wrapping paragraph must not grow the entire window")
        let paragraph = try XCTUnwrap(find(NSTextField.self, in: split) { $0.stringValue.hasPrefix("First, a few days") })
        XCTAssertGreaterThan(paragraph.bounds.height, 25)
        XCTAssertGreaterThan(split.bounds.height, 400)
        let list = try XCTUnwrap(find(NSTableView.self, in: split) { $0.headerView == nil })
        let notes = try XCTUnwrap(find(NSTableView.self, in: split) { $0.tableColumns.count == 2 })
        let grid = try XCTUnwrap(find(NSGridView.self, in: split))
        XCTAssertEqual(grid.numberOfColumns, 2)
        XCTAssertEqual(grid.numberOfRows, 1)
        XCTAssertNotNil(find(NSImageView.self, in: split) { $0.accessibilityLabel() == "Travel journal" && $0.image != nil })
        list.deselectAll(nil) // Sidebar ignores empty selection; restore even if no model changed.
        try await eventually { list.selectedRow == 0 }
        list.selectRowIndexes([2], byExtendingSelection: false) // Inbox
        try await eventually { notes.numberOfRows == 1 && self.find(NSTextField.self, in: split) { $0.stringValue == "A reply from the rifugio" && !($0.superview is NSTableCellView) } != nil }
        XCTAssertTrue(find(NSTableView.self, in: split) { $0.tableColumns.count == 2 } === notes)
        list.selectRowIndexes([0], byExtendingSelection: false)
        try await eventually { notes.numberOfRows == 2 }
        notes.selectRowIndexes([1], byExtendingSelection: false)
        let item = try XCTUnwrap(w.toolbar?.items.first { $0.label == "Show checklist" })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
        func booking() -> NSButton? { find(NSButton.self, in: split) { $0.title == "Reserve a bunk near Courmayeur" } }
        try await eventually { booking() != nil }
        try XCTUnwrap(booking()).performClick(nil)
        notes.selectRowIndexes([0], byExtendingSelection: false)
        try await eventually { booking() == nil }
        notes.selectRowIndexes([1], byExtendingSelection: false)
        try await eventually { booking()?.state == .on }
        XCTAssertEqual(notes.selectedRow, 1)
    }

    @MainActor func testScrollToOffsetWithoutMountedDestination() throws {
        _ = NSApplication.shared
        let surface = try EffectAppKitView(script: """
            const scroll = __akCreate('scroll', ''), spacer = __akCreate('stack', ''), jump = __akCreate('button', '');
            __akSet(scroll, 'size', '{"width":200,"height":80}');
            __akSet(spacer, 'size', '{"height":100000}');
            __akInsert(scroll, spacer, null);
            __akInsert(__akRoot, scroll, null);
            __akInsert(__akRoot, jump, null);
            __akListen(jump, () => __akScrollTo(scroll, 0, 50000));
            """)
        let w = window(surface)
        defer { surface.close(); w.close() }
        let scroll = try XCTUnwrap(find(NSScrollView.self, in: surface))
        XCTAssertEqual(scroll.contentView.bounds.minY, 0)
        try XCTUnwrap(find(NSButton.self, in: surface)).performClick(nil)
        XCTAssertEqual(scroll.contentView.bounds.minY, 50_000, accuracy: 0.5)
    }

    @MainActor func testAppKitEventsReachJSCAndScrollDocumentHasARealViewport() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.setActivationPolicy(policy) }
        let surface = try EffectAppKitView(script: """
            const status = __akCreate('label', 'ready'), area = __akCreate('inputArea', ''), scroll = __akCreate('scroll', '');
            __akSet(area, 'size', '{"width":200,"height":40}');
            __akSet(scroll, 'size', '{"width":200,"height":80}');
            for (let i = 0; i < 30; i++) __akInsert(scroll, __akCreate('text', 'Note '+i), null);
            for (const child of [area, scroll, status]) __akInsert(__akRoot, child, null);
            __akWorkspaceEvents(scroll, 'scroll', (_, p) => __akSet(status, 'value', 'scroll '+Math.round(p.y)));
            __akWorkspaceEvents(area, 'pointer,key,hover,resize', (event, p) => {
                if (event === 'key') __akSet(status, 'value', p.phase+':'+p.characters+':'+p.code);
                if (event === 'pointer') __akSet(status, 'value', p.phase+':'+Math.round(p.x)+':'+Math.round(p.y));
                if (event === 'hover') __akSet(status, 'value', 'hover '+p);
                if (event === 'resize') __akSet(status, 'value', 'size '+p.width);
            });
            """)
        let w = window(surface)
        defer { surface.close(); w.close() }
        bringWorkspaceWindowForward(w)
        let area = try XCTUnwrap(find(WorkspaceInputArea.self, in: surface))
        let label = try XCTUnwrap((surface.subviews.first as? NSStackView)?.arrangedSubviews.last as? NSTextField)
        let scroll = try XCTUnwrap(find(NSScrollView.self, in: surface))
        XCTAssertGreaterThan(try XCTUnwrap(scroll.documentView).frame.height, scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 42))
        XCTAssertEqual(label.stringValue, "scroll 42")
        let point = area.convert(NSPoint(x: 14, y: 18), to: nil)
        let click = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 10, clickCount: 1, pressure: 1))
        w.sendEvent(click)
        XCTAssertEqual(label.stringValue, "down:14:18")
        XCTAssertTrue(w.firstResponder === area)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: point, modifierFlags: [], timestamp: 1, windowNumber: w.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        w.sendEvent(key)
        XCTAssertEqual(label.stringValue, "down:a:0")
        let enter = try XCTUnwrap(NSEvent.enterExitEvent(with: .mouseEntered, location: point, modifierFlags: [], timestamp: 2, windowNumber: w.windowNumber, context: nil, eventNumber: 11, trackingNumber: 1, userData: nil))
        area.mouseEntered(with: enter)
        XCTAssertEqual(label.stringValue, "hover true")
        area.setFrameSize(NSSize(width: 197, height: 40))
        try await eventually { label.stringValue.hasPrefix("size ") }
    }
}
