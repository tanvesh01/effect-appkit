import AppKit
import EffectAppKit
import XCTest

@MainActor
final class ControlledChoiceTests: XCTestCase {
    func testIgnoredAndUnhandledEditsRejectedClickAcceptedChoiceAndModelReset() async throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("dist/controlled-choice.js")
        let surface = try EffectAppKitView(script: String(contentsOf: url, encoding: .utf8))
        let window = NSWindow(contentRect: NSRect(x: 20, y: 20, width: 380, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        defer { surface.close(); window.orderOut(nil) }
        window.contentView = surface
        window.makeKeyAndOrderFront(nil)
        surface.layoutSubtreeIfNeeded()

        func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap { descendants($0) } }
        let views = descendants(surface)
        let field = try XCTUnwrap(views.first { $0.accessibilityLabel() == "Ignored" } as? NSTextField)
        let area = try XCTUnwrap(views.first { $0.accessibilityLabel() == "Unhandled" } as? NSTextView)
        let box = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == "Agree" })
        let pick = try XCTUnwrap(views.first { $0.accessibilityLabel() == "Pick" } as? NSPopUpButton)
        let accepted = try XCTUnwrap(views.first { $0.accessibilityLabel() == "Accepted" } as? NSPopUpButton)
        let reset = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.title == "Reset" })
        let capsule = try XCTUnwrap(reset.superview)
        XCTAssertEqual(reset.frame, capsule.bounds, "The actual button must cover the entire capsule")
        let edge = NSPoint(x: 3, y: capsule.bounds.midY)
        let hit = capsule.hitTest(capsule.convert(edge, to: capsule.superview))
        XCTAssertTrue(hit === reset || hit?.isDescendant(of: reset) == true)
        XCTAssertGreaterThan(capsule.layer?.borderWidth ?? 0, 0)
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            let glass = try XCTUnwrap(capsule.subviews.compactMap { $0 as? NSGlassEffectView }.first)
            XCTAssertEqual(glass.tintColor, .controlAccentColor)
        }
        #endif

        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("typed", replacementRange: NSRange(location: 0, length: 5))
        XCTAssertEqual(editor.string, "fixed")
        XCTAssertTrue(window.makeFirstResponder(area))
        area.insertText("typed", replacementRange: NSRange(location: 0, length: 5))
        XCTAssertEqual(area.string, "fixed")

        XCTAssertEqual(pick.titleOfSelectedItem, "B")
        pick.selectItem(at: 0)
        XCTAssertEqual(pick.titleOfSelectedItem, "A")
        XCTAssertTrue(pick.sendAction(pick.action, to: pick.target))
        XCTAssertEqual(pick.titleOfSelectedItem, "B", "No handler: restore the model selection")
        box.performClick(nil)
        XCTAssertEqual(box.state, .off)

        accepted.selectItem(at: 0)
        XCTAssertTrue(accepted.sendAction(accepted.action, to: accepted.target))
        let acceptedDeadline = ContinuousClock.now + .seconds(2)
        while pick.titleOfSelectedItem != "A" && ContinuousClock.now < acceptedDeadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(accepted.titleOfSelectedItem, "A")
        XCTAssertEqual(pick.titleOfSelectedItem, "A", "The accepted change updated the shared model")
        reset.performClick(nil)
        let resetDeadline = ContinuousClock.now + .seconds(2)
        while field.stringValue != "reset" && ContinuousClock.now < resetDeadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(pick.titleOfSelectedItem, "B")
        XCTAssertEqual(accepted.titleOfSelectedItem, "B")
        XCTAssertEqual(field.stringValue, "reset")
        XCTAssertEqual(area.string, "reset")
        XCTAssertEqual(box.state, .on)
    }
}
