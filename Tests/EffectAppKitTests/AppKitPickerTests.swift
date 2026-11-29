#if DEBUG
import AppKit
@testable import EffectAppKit
import XCTest

@MainActor
final class AppKitPickerTests: XCTestCase {
    func testPickingConsumesClickAndDoesNotDiscloseEditableOrProtectedText() throws {
        _ = NSApplication.shared
        let bounds = NSRect(x: 0, y: 0, width: 260, height: 160)
        let window = NSWindow(contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
        let surface = NSView(frame: bounds), root = NSView(frame: bounds)
        window.contentView = surface
        surface.addSubview(root)
        let checkbox = NSButton(checkboxWithTitle: "Complete", target: nil, action: nil)
        checkbox.frame = NSRect(x: 10, y: 10, width: 160, height: 24)
        checkbox.state = .on
        root.addSubview(checkbox)
        let field = NSTextField(), secure = NSSecureTextField()
        for (index, control) in [field, secure].enumerated() {
            control.frame = NSRect(x: 10, y: 50 + 40 * CGFloat(index), width: 200, height: 24)
            control.stringValue = "do not disclose"
            control.setAccessibilityLabel(control.stringValue)
            root.addSubview(control)
        }
        var result: AppKitPick?
        let picker = AppKitPicker(surface: surface, root: root, owner: { candidate in
            guard candidate === root else { return nil }
            return AppKitPick(session: "session", instance: 7, path: "/Row", component: "Row", tag: "Pane")
        }, views: { _, _ in [root] }, finish: { result = $0 })
        defer { picker.close(); window.orderOut(nil) }
        func pick(_ view: NSView) throws -> AppKitControl {
            result = nil
            picker.beginPicking()
            let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            let hit = try XCTUnwrap(surface.hitTest(surface.superview?.convert(point, from: nil) ?? point).flatMap {
                $0 === root || $0.isDescendant(of: root) ? nil : $0
            }, "Expected the picker to intercept a click on the control")
            hit.mouseUp(with: event)
            XCTAssertEqual(result?.instance, 7)
            return try XCTUnwrap(result?.control)
        }
        let picked = try pick(checkbox)
        XCTAssertEqual(picked.label, "Complete")
        XCTAssertEqual(picked.value, "Checked")
        XCTAssertEqual(checkbox.state, .on)
        for control in [field, secure] {
            let picked = try pick(control)
            XCTAssertEqual(picked.label, "")
            XCTAssertNil(picked.value)
        }
    }
}
#endif
