#if os(macOS)
import AppKit
#endif
import SwiftUI
import XCTest
@testable import EffectSwiftUI

@MainActor
final class ButtonRoleTests: XCTestCase {
    func testBridgeAcceptsOnlyCancelDestructiveAndClearOnButtons() throws {
        // close and confirm are macOS 26 / iOS 26 roles, after the package targets.
        for (kind, value) in [("button", "close"), ("button", "confirm"), ("button", "Cancel"), ("button", "none"),
                              ("checkbox", "cancel"), ("label", "destructive"), ("symbolLabel", "cancel")] {
            XCTAssertThrowsError(try EffectSwiftUIRuntime(script: "__suSet(__suCreate('\(kind)', ''), 'role', '\(value)');"),
                                 "\(kind) role \(value)")
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const button = __suCreate('button', 'Delete'); __suInsert(__suRoot, button, null);
            __suSet(button, 'role', 'destructive'); __suSet(button, 'role', 'cancel'); __suSet(button, 'role', '');
            """)
        defer { runtime.close() }
        XCTAssertNil(try XCTUnwrap(runtime.root.children.first).buttonRole)
    }

    #if os(macOS)
    /// Reads ButtonRole from PrimitiveButtonStyleConfiguration, the role SwiftUI hands every button style, and
    /// presses through configuration.trigger(), the real Button action. The style body is a text field, so focus and
    /// remounts are observable: the field is made once and keeps first responder while the role changes.
    func testRoleReachesTheNativeStyleWithoutRemountingFocusOrChangingDispatch() async throws {
        final class Probe {
            var role: ButtonRole?
            var trigger: (() -> Void)?
            var mounts = 0
        }
        struct RoleField: NSViewRepresentable {
            let probe: Probe
            func makeNSView(context: Context) -> NSTextField { probe.mounts += 1; return NSTextField(string: "Role") }
            func updateNSView(_ view: NSTextField, context: Context) {}
        }
        struct RoleProbe: PrimitiveButtonStyle {
            let probe: Probe
            func makeBody(configuration: Configuration) -> some View {
                probe.role = configuration.role
                probe.trigger = configuration.trigger
                return RoleField(probe: probe)
            }
        }

        // Each press records itself in the title, then writes the next role. The drawing has a role but no
        // listener, as a DevTools history drawing does.
        let runtime = try EffectSwiftUIRuntime(script: """
            const live = __suCreate('button', 'Pressed 0'), drawing = __suCreate('button', 'Drawn');
            __suInsert(__suRoot, live, null); __suInsert(__suRoot, drawing, null);
            __suSet(drawing, 'role', 'destructive');
            __suSet(live, 'focused', 'true');
            const roles = ['cancel', 'destructive', 'cancel', ''];
            let presses = 0;
            __suListen(live, () => { presses++; __suSet(live, 'title', 'Pressed ' + presses); __suSet(live, 'role', roles.shift()); });
            """)
        defer { runtime.close() }
        let live = try XCTUnwrap(runtime.root.children.first)
        let drawing = try XCTUnwrap(runtime.root.children.last)
        _ = NSApplication.shared

        func host(_ view: some View) -> NSWindow {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.contentView = NSHostingView(rootView: view)
            window.makeKeyAndOrderFront(nil)
            return window
        }
        func field(_ view: NSView) -> NSView? {
            for child in view.subviews {
                if child is NSTextField { return child }
                if let found = field(child) { return found }
            }
            return nil
        }
        func settle(_ done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(2)
            while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        }

        // Without a role write, the button reports the same nil role as the stock Button(action:label:).
        let stock = Probe()
        let stockWindow = host(Button(action: {}) { Text("Stock") }.buttonStyle(RoleProbe(probe: stock)))
        defer { stockWindow.close() }
        try await settle { stock.trigger != nil }
        XCTAssertNotNil(stock.trigger)
        XCTAssertNil(stock.role)

        let probe = Probe()
        let window = host(NodeView(node: live).buttonStyle(RoleProbe(probe: probe)))
        defer { window.close() }
        try await settle {
            window.contentView?.layoutSubtreeIfNeeded()
            return probe.trigger != nil && window.contentView.flatMap(field) != nil
        }
        XCTAssertNil(probe.role)
        let control = try XCTUnwrap(field(try XCTUnwrap(window.contentView)))
        XCTAssertTrue(window.makeFirstResponder(control))
        let responder = try XCTUnwrap(window.firstResponder as? NSTextView)

        let expected: [ButtonRole?] = [.cancel, .destructive, .cancel, nil]
        for (step, role) in expected.enumerated() {
            try XCTUnwrap(probe.trigger)()
            try await settle { live.text == "Pressed \(step + 1)" && probe.role == role }
            XCTAssertEqual(live.text, "Pressed \(step + 1)", "one dispatch per press, step \(step)")
            XCTAssertEqual(live.buttonRole, role, "step \(step)")
            XCTAssertEqual(probe.role, role, "style configuration role, step \(step)")
            XCTAssertEqual(probe.mounts, 1, "step \(step)")
            XCTAssertTrue(window.firstResponder === responder, "focus, step \(step)")
            XCTAssertTrue(control === field(try XCTUnwrap(window.contentView)), "step \(step)")
        }

        // The drawing shows its committed role, and pressing it dispatches nothing.
        let drawn = Probe()
        let drawingWindow = host(NodeView(node: drawing).buttonStyle(RoleProbe(probe: drawn)))
        defer { drawingWindow.close() }
        try await settle { drawn.trigger != nil }
        XCTAssertEqual(drawn.role, .destructive)
        try XCTUnwrap(drawn.trigger)()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(live.text, "Pressed 4")
        XCTAssertNil(live.buttonRole)
        XCTAssertEqual(drawing.text, "Drawn")
    }
    #endif
}
