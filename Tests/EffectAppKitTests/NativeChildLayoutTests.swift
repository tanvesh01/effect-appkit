import AppKit
import EffectAppKit
import XCTest

@MainActor
final class NativeChildLayoutTests: XCTestCase {
    func testCallbackContainerMountsPendingChildrenAndMovesWithoutRemounting() throws {
        _ = NSApplication.shared
        var events: [String] = []
        let container = NativeViewRegistration(name: "Pane", make: { (name: String, _: @escaping @MainActor (String) -> Void) -> NSStackView in
            let stack = NSStackView()
            stack.identifier = .init(name)
            return stack
        }, update: { _, _ in }, insertChild: { stack, child, index in
            events.append("insert \(child.identifier!.rawValue) in \(stack.identifier!.rawValue) at \(index)")
            stack.insertArrangedSubview(child, at: index)
        }, removeChild: { stack, child in
            events.append("remove \(child.identifier!.rawValue) from \(stack.identifier!.rawValue)")
            stack.removeArrangedSubview(child)
        }, dismantle: { stack in
            XCTAssertTrue(stack.arrangedSubviews.isEmpty)
            events.append("close \(stack.identifier!.rawValue)")
        })
        let leaf = NativeViewRegistration(name: "Row", make: { (name: String, _: @escaping @MainActor (String) -> Void) in
            let view = NSView()
            view.identifier = .init(name)
            return view
        }, update: { _, _ in }, dismantle: { events.append("close \($0.identifier!.rawValue)") })
        let app = try EffectAppKitView(script: """
            const left = __akCreate('container:Pane', ''), right = __akCreate('container:Pane', '');
            const a = __akCreate('custom:Row', ''), b = __akCreate('custom:Row', '');
            const mount = (node, name) => __akSet(node, 'props', JSON.stringify(name));
            mount(a, 'a'); mount(b, 'b');
            __akInsert(left, b, null); __akInsert(left, a, b);
            mount(left, 'left'); mount(right, 'right');
            __akInsert(__akRoot, left, null); __akInsert(__akRoot, right, null);
            __akInsert(left, b, a);
            __akDetach(b); __akInsert(right, b, null);
            __akRemove(left);
            """, registrations: [container, leaf])
        app.close()
        XCTAssertEqual(events.filter { !$0.hasPrefix("close ") }, [
            "insert a in left at 0", "insert b in left at 1", "remove b from left", "insert b in left at 0",
            "remove b from left", "insert b in right at 0", "remove a from left", "remove b from right"
        ])
        XCTAssertEqual(events.filter { $0.hasPrefix("close ") }.sorted(), ["close a", "close b", "close left", "close right"])
    }

    func testClosingDuringFirstInsertionDoesNotRemoveUninstalledChildren() throws {
        _ = NSApplication.shared
        var surface: EffectAppKitView?
        var events: [String] = []
        let pane = NativeViewRegistration(name: "Pane", make: { (_: Bool, _: @escaping @MainActor (Bool) -> Void) in
            NSStackView()
        }, update: { _, _ in }, insertChild: { stack, child, index in
            stack.insertArrangedSubview(child, at: index)
            events.append("insert")
            surface?.close()
        }, removeChild: { stack, child in
            XCTAssertTrue(stack.arrangedSubviews.contains(child))
            events.append("remove")
        }, dismantle: { _ in events.append("close") })
        surface = try EffectAppKitView(script: """
            const pane = __akCreate('container:Pane', '');
            __akInsert(pane, __akCreate('label', 'first'), null);
            __akInsert(pane, __akCreate('label', 'second'), null);
            globalThis.__akSetRootProps = json => __akSet(pane, 'props', json);
            """, registrations: [pane])
        try XCTUnwrap(surface).updateProps(true)
        XCTAssertEqual(events, ["insert", "remove", "close"])
    }
}
