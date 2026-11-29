import AppKit
@testable import EffectAppKit
import EffectAppKitTesting
import XCTest

@MainActor
final class MacServicesTests: XCTestCase {
    private struct Mounted {
        let surface: EffectAppKitView
        let window: NSWindow
        let driver: NativeTestDriver
        @MainActor func close() { surface.close(); window.orderOut(nil) }
    }

    private func mount(_ appearance: NSAppearance.Name, services: [NativeAppService]) throws -> Mounted {
        _ = NSApplication.shared
        let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("dist/mac-services.js")
        let surface = try EffectAppKitView(script: String(contentsOf: bundle, encoding: .utf8), services: services)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = surface
        window.orderFront(nil)
        return Mounted(surface: surface, window: window, driver: NativeTestDriver(root: surface))
    }

    private func field(_ id: String, in view: Mounted) async throws -> NSTextField {
        let found = try await view.driver.waitFor(.init(id: id))
        return try XCTUnwrap(found as? NSTextField)
    }

    private func expect(_ id: String, _ value: String, in view: Mounted, file: StaticString = #filePath, line: UInt = #line) async throws {
        let label = try await field(id, in: view)
        let deadline = ContinuousClock.now + .seconds(2)
        while label.stringValue != value && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(label.stringValue, value, file: file, line: line)
    }

    func testPerSurfaceAppearanceWorkspaceChangesAndSubscriptionTeardown() async throws {
        // Production installs `.macEnvironment()`. Only the Reduce Motion value/notification
        // source is isolated here: both windows and their effective appearances are real.
        let center = NotificationCenter()
        var reduced = false, reads = 0
        let grant = NativeAppService.macEnvironment(center: center, reduceMotion: { reads += 1; return reduced })
        func notify() { center.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil) }
        let a = try mount(.aqua, services: [grant]); defer { a.close() }
        let b = try mount(.darkAqua, services: [grant]); defer { b.close() }
        try await expect("scheme", "light:1", in: a)
        try await expect("scheme", "dark:1", in: b)
        try await expect("motion", "false:1", in: a)
        try await expect("motion", "false:1", in: b)

        a.window.appearance = NSAppearance(named: .darkAqua)
        try await expect("scheme", "dark:2", in: a)
        try await expect("scheme", "dark:1", in: b)
        notify() // Unrelated display preferences must not deliver duplicate values.
        reduced = true; notify()
        try await expect("motion", "true:2", in: a)
        try await expect("motion", "true:2", in: b)

        try a.driver.press(.init(role: .button, label: "Toggle subscriptions"))
        try await expect("watching", "off", in: a)
        a.window.appearance = NSAppearance(named: .aqua)
        let before = reads
        reduced = false; notify()
        XCTAssertEqual(reads - before, 1, "Only B's native workspace observer remains")
        try await expect("motion", "false:3", in: b)
        try await expect("motion", "true:2", in: a)
        try await expect("scheme", "dark:2", in: a)
        try a.driver.press(.init(role: .button, label: "Toggle subscriptions"))
        try await expect("scheme", "light:3", in: a)
        try await expect("motion", "false:3", in: a)
        b.close()
        let afterClose = reads
        reduced = true; notify()
        XCTAssertEqual(reads - afterClose, 1, "Closing B removed its observer, not A's")
        try await expect("motion", "true:4", in: a)
        a.close()
        let closed = reads
        notify()
        XCTAssertEqual(reads, closed)
    }

    private func copyFromMenu(in mounted: Mounted) async throws {
        mounted.window.makeKeyAndOrderFront(nil)
        let selection = try await field("selection", in: mounted)
        try mounted.driver.focus(.init(id: "selection"))
        let editor = try XCTUnwrap(selection.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        XCTAssertEqual((editor.string as NSString).substring(with: editor.selectedRange()), "selected field text")
        let actions = try mounted.driver.find(.init(id: "actions"))
        let menu = try XCTUnwrap((actions.subviews.first as? NSPopUpButton)?.menu)
        let index = menu.indexOfItem(withTitle: "Copy Document Title")
        XCTAssertGreaterThanOrEqual(index, 0)
        if index >= 0 { menu.performActionForItem(at: index) }
    }

    func testModelTitleWritesOnlyToGrantedPasteboardAndDenialLeavesItUntouched() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard(name: .init("effect-appkit-test.\(UUID())")); defer { board.releaseGlobally() }
        // `.clipboardWrite()` grants general-pasteboard writes. Supply a named board to isolate an embedder or test.
        let allowed = try mount(.aqua, services: [.macEnvironment(), .clipboardWrite(pasteboard: board)]); defer { allowed.close() }
        let denied = try mount(.aqua, services: [.macEnvironment()]); defer { denied.close() }
        board.clearContents(); XCTAssertTrue(board.setString("previous", forType: .string))
        let previous = board.changeCount
        try await copyFromMenu(in: denied)
        try await expect("copyStatus", "clipboard.writeText: Error: Native service not installed: clipboard", in: denied)
        XCTAssertEqual(board.changeCount, previous)
        try await copyFromMenu(in: allowed)
        try await expect("copyStatus", "copied", in: allowed)
        let destination = NSTextView()
        XCTAssertTrue(destination.readSelection(from: board, type: .string))
        XCTAssertEqual(destination.string, "Café 🗒️\n雪")

        // Bypass the public TS API. Even a caller that knows the wire names cannot read,
        // observe, or mutate the board by supplying a malformed write.
        let count = board.changeCount
        let probe = try EffectAppKitView(script: """
          for (const attempt of [() => __akServiceCall('clipboard','readText','null'),
                                 () => __akServiceListen('clipboard','changes','null',()=>{}),
                                 () => __akServiceCall('clipboard','writeText','{}')]) {
            let denied = false; try { attempt() } catch (e) { denied = true }
            if (!denied) throw Error('unexpected clipboard access');
          }
          """, services: [.clipboardWrite(pasteboard: board)])
        probe.close()
        XCTAssertEqual(board.changeCount, count)
    }
}
