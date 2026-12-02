import SwiftUI
import XCTest
#if os(macOS)
import AppKit
#endif
@testable import EffectSwiftUI

@MainActor
final class TabViewTests: XCTestCase {
    func testStaleDuplicateAndRemovedSelectionsDoNotReachTheModel() throws {
        let runtime = try EffectSwiftUIRuntime(script: """
            const view = __suCreate('tabView', ''), log = __suCreate('label', '');
            __suInsert(__suRoot, view, null); __suInsert(__suRoot, log, null);
            const items = ['a','b','c','d'].map(id => ({id, title: id}));
            __suSet(view, 'tabs', JSON.stringify(items)); __suSet(view, 'selection', 'a');
            const seen = [];
            __suListen(view, id => {
              seen.push(id); __suSet(log, 'value', seen.join(',')); __suSet(view, 'selection', id);
              __suSet(view, 'tabs', JSON.stringify(items.slice(0,3)));
            });
            """)
        defer { runtime.close() }
        let view = runtime.root.children[0], log = runtime.root.children[1]
        view.requestTab(from: "a", to: "b")
        view.requestTab(from: "a", to: "c") // Valid target, but old binding after the model accepted b.
        view.requestTab(from: "b", to: "b") // Reselect.
        view.requestTab(from: "b", to: "d") // Removed target.
        XCTAssertEqual(log.text, "b")
        XCTAssertEqual(view.tabSelection, "b")
    }

    #if os(macOS)
    func testNativeTabPressAndModelSwitchKeepTheSamePageState() async throws {
        struct Page: View {
            let name: String
            let appeared: (String, UUID) -> Void
            @State private var identity = UUID()
            var body: some View { Text(verbatim: name).onAppear { appeared(name, identity) } }
        }
        var visible = "", token: UUID?
        let probe = NativeViewRegistration(name: "TabProbe") { (name: String, _: @escaping @MainActor (Bool) -> Void) in
            Page(name: name) { visible = $0; token = $1 }
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            const tabs = __suCreate('tabView', ''), step = __suCreate('button',''), log = __suCreate('label','');
            for (const n of [tabs, step, log]) __suInsert(__suRoot,n,null);
            const items = [{id:'inbox',title:'Inbox tab'}, {id:'map',title:'Map tab'}];
            for (const {id} of items) {
              const page = __suCreate('custom:TabProbe',''); __suSet(page,'props',JSON.stringify(id)); __suInsert(tabs,page,null);
            }
            __suSet(tabs,'tabs',JSON.stringify(items)); __suSet(tabs,'selection','inbox');
            const requests = [];
            __suListen(tabs,id => { requests.push(id); __suSet(log,'value',requests.join(',')); __suSet(tabs,'selection',id); });
            __suListen(step,() => __suSet(tabs,'selection','inbox'));
            """, registrations: [probe])
        defer { runtime.close() }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 280),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let tabs = runtime.root.children[0], step = runtime.root.children[1], log = runtime.root.children[2]
        window.contentViewController = NSHostingController(rootView: NodeView(node: tabs))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        func mapTab(_ element: NSAccessibilityProtocol) -> NSAccessibilityProtocol? {
            if element.accessibilityLabel() == "Map tab" || element.accessibilityTitle() == "Map tab" { return element }
            for case let child as NSAccessibilityProtocol in element.accessibilityChildren() ?? [] {
                if let found = mapTab(child) { return found }
            }
            return nil
        }
        func settle(_ condition: () -> Bool, line: UInt = #line) async throws {
            let deadline = ContinuousClock.now + .seconds(3)
            while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(condition(), line: line)
        }
        try await settle { visible == "inbox" && mapTab(window) != nil }
        let inbox = try XCTUnwrap(token)
        let control = try XCTUnwrap(mapTab(window))
        XCTAssertTrue(control.accessibilityPerformPress())
        try await settle { visible == "map" && log.text == "map" }
        XCTAssertEqual(tabs.tabSelection, "map")
        step.press()
        try await settle { visible == "inbox" }
        XCTAssertEqual(tabs.tabSelection, "inbox")
        XCTAssertEqual(token, inbox)
        XCTAssertEqual(log.text, "map")
    }
    #endif
}
