import AppKit
@testable import EffectAppKit
import XCTest

final class WorkspaceChromeTests: XCTestCase {
    @MainActor
    private func window() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        return window
    }

    @MainActor
    private func shortcut(in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40))
    }

    @MainActor
    func testCommandKeyEquivalentAndMenuFollowTheKeyWindow() throws {
        let first = window(), second = window()
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.setActivationPolicy(policy) }
        let previous = NSApp.mainMenu
        let menu = NSMenu()
        let app = menu.addItem(withTitle: "App", action: nil, keyEquivalent: "")
        app.submenu = NSMenu()
        let host = menu.addItem(withTitle: "Host", action: nil, keyEquivalent: "")
        host.submenu = NSMenu(title: "Host")
        NSApp.mainMenu = menu
        defer { second.close(); first.close(); NSApp.mainMenu = previous }

        var received: [String] = []
        let a = WorkspaceChrome(kind: "desktop"), b = WorkspaceChrome(kind: "desktop")
        a.emit = { name, value in received.append("\(name):\(value)") }
        b.emit = a.emit
        XCTAssertTrue(try a.setWorkspaceProperty("commands", json: #"[{"id":"first","title":"First","key":"k"}]"#))
        XCTAssertTrue(try b.setWorkspaceProperty("commands", json: #"[{"id":"second","title":"Second","key":"k","checked":true,"disabled":true}]"#))
        first.contentView = a
        second.contentView = b
        bringWorkspaceWindowForward(first)
        let firstCommands = try XCTUnwrap(menu.item(withTitle: "Commands")?.submenu)
        XCTAssertTrue(try menu.performKeyEquivalent(with: shortcut(in: first)))
        bringWorkspaceWindowForward(second)
        let secondCommands = try XCTUnwrap(menu.item(withTitle: "Commands")?.submenu)
        XCTAssertFalse(firstCommands === secondCommands)
        firstCommands.performActionForItem(at: 0) // A stale item must never target the inactive window.
        secondCommands.update()
        let disabled = try XCTUnwrap(secondCommands.item(at: 0))
        XCTAssertFalse(disabled.isEnabled)
        XCTAssertEqual(disabled.state, .on)
        _ = try menu.performKeyEquivalent(with: shortcut(in: second))
        XCTAssertEqual(received, ["action:first"])
        XCTAssertTrue(try b.setWorkspaceProperty("commands", json: #"[{"id":"second","title":"Second","key":"k","checked":false}]"#))
        XCTAssertEqual(menu.item(withTitle: "Commands")?.submenu?.item(at: 0)?.state, .off)
        XCTAssertTrue(try menu.performKeyEquivalent(with: shortcut(in: second)))
        XCTAssertEqual(received, ["action:first", "action:second"])
        second.contentView = NSView()
        XCTAssertNil(menu.item(withTitle: "Commands"))
        XCTAssertTrue(host.menu === menu)
        XCTAssertTrue(NSApp.mainMenu === menu)
    }

    @MainActor
    func testDesktopChromeDispatchAndRestoration() throws {
        let window = window()
        defer { window.close() }
        let original = NSToolbar(identifier: "host")
        window.title = "Host title"
        window.toolbar = original
        let desktop = WorkspaceChrome(kind: "desktop")
        let menuButton = WorkspaceChrome(kind: "menuButton")
        try desktop.insertWorkspaceChild(menuButton, before: nil)
        let actions = #"[{"id":"build","title":"Build","symbol":"hammer"}]"#
        XCTAssertTrue(try desktop.setWorkspaceProperty("title", json: #""Workspace""#))
        XCTAssertTrue(try desktop.setWorkspaceProperty("toolbar", json: actions))
        XCTAssertTrue(try desktop.setWorkspaceProperty("contextMenu", json: actions))
        XCTAssertTrue(try menuButton.setWorkspaceProperty("title", json: #""Tools""#))
        XCTAssertTrue(try menuButton.setWorkspaceProperty("items", json: actions))
        var received: [String] = []
        desktop.emit = { name, value in received.append("desktop:\(name):\(value)") }
        menuButton.emit = { name, value in received.append("button:\(name):\(value)") }
        window.contentView = desktop
        window.orderFront(nil)
        XCTAssertEqual(window.title, "Workspace")
        let item = try XCTUnwrap(window.toolbar?.items.first)
        XCTAssertEqual(item.label, "Build")
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
        try XCTUnwrap(desktop.menu).performActionForItem(at: 0)
        let button = try XCTUnwrap(menuButton.subviews.first as? NSPopUpButton)
        let menu = try XCTUnwrap(button.menu)
        XCTAssertEqual(menu.item(at: 0)?.title, "Tools")
        menu.performActionForItem(at: 1)
        XCTAssertEqual(received, ["desktop:action:build", "desktop:action:build", "button:action:build"])
        window.contentView = NSView()
        XCTAssertTrue(window.toolbar === original)
        XCTAssertEqual(window.title, "Host title")
    }

    @MainActor
    func testNavigationUsesInsertionOrderWithoutLosingPageState() throws {
        let navigation = WorkspaceChrome(kind: "navigation")
        let a = NSTextField(string: "First"), b = NSTextField(string: "Second"), c = NSTextField(string: "Third")
        try navigation.insertWorkspaceChild(a, before: nil)
        try navigation.insertWorkspaceChild(c, before: nil)
        try navigation.insertWorkspaceChild(b, before: c)
        a.stringValue = "Draft"
        XCTAssertTrue(try navigation.setWorkspaceProperty("page", json: "1"))
        XCTAssertNil(a.superview)
        XCTAssertTrue(b.isDescendant(of: navigation))
        try navigation.insertWorkspaceChild(c, before: b)
        XCTAssertTrue(c.isDescendant(of: navigation))
        navigation.removeWorkspaceChild(c)
        XCTAssertTrue(b.isDescendant(of: navigation))
        XCTAssertTrue(try navigation.setWorkspaceProperty("page", json: "null"))
        XCTAssertTrue(a.isDescendant(of: navigation))
        XCTAssertEqual(a.stringValue, "Draft")
    }

    @MainActor
    func testCloseRequestIsConsumedOnceByItsWindow() throws {
        let first = window(), second = window()
        defer { second.close(); first.close() }
        let desktop = WorkspaceChrome(kind: "desktop")
        first.contentView = desktop
        first.orderFront(nil)
        second.orderFront(nil)
        let request = #"{"id":"close-1","action":"close"}"#
        XCTAssertTrue(try desktop.setWorkspaceProperty("windowAction", json: request))
        XCTAssertFalse(first.isVisible)
        XCTAssertTrue(second.isVisible)
        first.orderFront(nil)
        XCTAssertTrue(try desktop.setWorkspaceProperty("windowAction", json: "null"))
        XCTAssertTrue(try desktop.setWorkspaceProperty("windowAction", json: request))
        XCTAssertTrue(first.isVisible)
    }

    @MainActor
    private func button(_ title: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == title { return button }
        for child in view.subviews { if let found = button(title, in: child) { return found } }
        return nil
    }

    @MainActor
    func testSheetAndPopoverRestorePriorResponderAndEmitDismiss() async throws {
        for kind in ["sheet", "popover"] {
            let window = window()
            defer { window.close() }
            let content = try XCTUnwrap(window.contentView)
            let prior = NSTextView(frame: NSRect(x: 12, y: 70, width: 240, height: 80))
            content.addSubview(prior)
            let chrome = WorkspaceChrome(kind: kind)
            chrome.frame = NSRect(x: 12, y: 15, width: 80, height: 30)
            content.addSubview(chrome)
            let child = NSTextField(string: "Editable content")
            try chrome.insertWorkspaceChild(child, before: nil)
            XCTAssertTrue(try chrome.setWorkspaceProperty("title", json: #""Show""#))
            window.makeKeyAndOrderFront(nil)
            XCTAssertTrue(window.makeFirstResponder(prior))
            let didDismiss = expectation(description: "\(kind) dismissed")
            chrome.emit = { name, value in
                XCTAssertEqual(name, "dismiss")
                XCTAssertTrue(value is NSNull)
                XCTAssertTrue(window.firstResponder === prior)
                didDismiss.fulfill()
            }
            try XCTUnwrap(button("Show", in: chrome)).performClick(nil)
            let presented = try XCTUnwrap(child.window)
            XCTAssertFalse(presented === window)
            if kind == "sheet" { XCTAssertTrue(presented === window.attachedSheet) }
            XCTAssertTrue(presented.makeFirstResponder(child))
            try XCTUnwrap(button("Done", in: XCTUnwrap(presented.contentView))).performClick(nil)
            await fulfillment(of: [didDismiss], timeout: 3)
            XCTAssertTrue(window.firstResponder === prior)
            XCTAssertNil(window.attachedSheet)
        }
    }

    @MainActor
    func testAlertDispatchesThePresentedChoice() async throws {
        let window = window()
        defer { window.close() }
        let alert = WorkspaceChrome(kind: "alert")
        window.contentView = alert
        window.makeKeyAndOrderFront(nil)
        XCTAssertTrue(try alert.setWorkspaceProperty("title", json: #""Review""#))
        XCTAssertTrue(try alert.setWorkspaceProperty("message", json: #""Unsaved changes""#))
        XCTAssertTrue(try alert.setWorkspaceProperty("detail", json: #""Keep your edits?""#))
        XCTAssertTrue(try alert.setWorkspaceProperty("items", json: #"[{"id":"keep","title":"Keep"},{"id":"discard","title":"Discard"}]"#))
        let didChoose = expectation(description: "alert choice")
        alert.emit = { name, value in
            XCTAssertEqual(name, "action")
            XCTAssertEqual(value as? String, "discard")
            didChoose.fulfill()
        }
        try XCTUnwrap(button("Review", in: alert)).performClick(nil)
        let sheet = try XCTUnwrap(window.attachedSheet?.contentView)
        // Choice IDs belong to this alert, not to a new props array received while the sheet is open.
        XCTAssertTrue(try alert.setWorkspaceProperty("items", json: "[]"))
        try XCTUnwrap(button("Discard", in: sheet)).performClick(nil)
        await fulfillment(of: [didChoose], timeout: 3)
    }
}
