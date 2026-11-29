import AppKit
import EffectAppKit
import SwiftUI
import XCTest

@MainActor
final class RendererContractTests: XCTestCase {
    private func script(_ name: String = "renderer") throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("dist/\(name).js"), encoding: .utf8)
    }

    private func find<V: NSView>(_ view: NSView, _ condition: (V) -> Bool) -> V? {
        if let v = view as? V, condition(v) { return v }
        for child in view.subviews { if let v = find(child, condition) { return v } }
        return nil
    }

    private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    func testFocusedKeyedButtonMovesAndHandlesSpaceOnce() async throws {
        _ = NSApplication.shared
        let policy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        defer { NSApp.setActivationPolicy(policy) }
        let view = try EffectAppKitView(script: script("keyed-focus"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 160), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        bringWorkspaceWindowForward(window)
        defer { view.close(); window.orderOut(nil) }

        try await waitFor { window.firstResponder is NSButton }
        let row = try XCTUnwrap(find(view) { (s: NSStackView) in s.identifier?.rawValue == "buttons" })
        let presses = try XCTUnwrap(find(view) { (f: NSTextField) in f.identifier?.rawValue == "presses" })
        func displayedButtons() -> [NSButton] {
            view.layoutSubtreeIfNeeded()
            return row.arrangedSubviews.compactMap { child in
                find(child) { (button: NSButton) in !button.visibleRect.isEmpty }
            }
                .sorted { $0.convert($0.bounds, to: row).midX < $1.convert($1.bounds, to: row).midX }
        }
        let initial = displayedButtons()
        XCTAssertEqual(initial.map(\.title), ["A", "B", "C"])
        let a = try XCTUnwrap(initial.first)
        XCTAssertTrue(window.firstResponder === a)
        try view.updateProps(["rotated": true])
        try await waitFor { displayedButtons().map(\.title) == ["B", "C", "A"] }
        XCTAssertTrue(displayedButtons().last === a)
        XCTAssertTrue(window.firstResponder === a)
        XCTAssertEqual(presses.stringValue, "")

        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let space = try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
            window.sendEvent(space)
        }
        try await waitFor { !presses.stringValue.isEmpty }
        XCTAssertEqual(presses.stringValue, "A")
    }

    func testParkedPagesPendingFallbackLivePropsCommandsAndWindow() async throws {
        _ = NSApplication.shared
        var badges: [NSTextField] = [], removed: [NSTextField] = [], closedShells: [NSScrollView] = []
        var animatedShellUpdate = false
        let badge = NativeViewRegistration(name: "Badge", make: { (text: String, _: @escaping @MainActor (String) -> Void) -> NSTextField in
            let field = NSTextField(labelWithString: text)
            badges.append(field)
            return field
        }, update: { $0.stringValue = $1 }, dismantle: { removed.append($0) })
        let shell = NativeViewRegistration(container: "ScrollShell", make: { (title: String, children: NSStackView, _: @escaping @MainActor (String) -> Void) -> NSScrollView in
            let scroll = NSScrollView()
            scroll.toolTip = title
            scroll.hasVerticalScroller = true
            scroll.documentView = children
            NSLayoutConstraint.activate([
                scroll.widthAnchor.constraint(equalToConstant: 220), scroll.heightAnchor.constraint(equalToConstant: 80),
                children.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
                children.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
            ])
            return scroll
        }, update: { scroll, title in
            scroll.toolTip = title
            // Inspect the animation during the actual patch rather than racing its short duration.
            animatedShellUpdate = sequence(first: scroll as NSView, next: { $0.superview }).contains {
                ($0.layer?.animation(forKey: kCATransition) as? CATransition)?.type == .fade
            }
        }, dismantle: { closedShells.append($0) })
        let view = try EffectAppKitView(script: script(), registrations: [badge, shell])
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Editor"
        window.contentView = view
        window.orderFront(nil)
        defer { view.close(); window.orderOut(nil) }
        func select(_ tab: String) throws { try view.updateProps(["tab": tab]) }
        func target() -> NSButton? { find(view) { $0.identifier?.rawValue == "target" } }
        func click(_ title: String) throws {
            let button = try XCTUnwrap(find(view) { (b: NSButton) in b.title == title })
            button.performClick(nil)
        }
        // A Swift update before the async initial-props Effect completes is applied to the live root.
        try select("away")
        try await waitFor { window.title == "Tab: away" }
        try select("live")
        try await waitFor { target() != nil }
        let original = try XCTUnwrap(target()), leaf = try XCTUnwrap(badges.last)
        let scroll = try XCTUnwrap(original.enclosingScrollView)
        XCTAssertEqual(scroll.identifier?.rawValue, "shell")
        XCTAssertEqual(scroll.toolTip, "Live:0")
        XCTAssertEqual(original.accessibilityIdentifier(), "count")
        XCTAssertEqual(original.toolTip, "Increment")
        original.performClick(nil)
        try await waitFor { original.title == "Live:1" }
        XCTAssertEqual(leaf.stringValue, "Live:1")
        XCTAssertEqual(scroll.toolTip, "Live:1")
        XCTAssertNil(original.toolTip)
        XCTAssertEqual(animatedShellUpdate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let result = try XCTUnwrap(find(view) { (field: NSTextField) in field.identifier?.rawValue == "result" })
        try click("Focus")
        try await waitFor { result.stringValue == "focus:true" }
        XCTAssertTrue(window.firstResponder === original)
        try click("Blur")
        try await waitFor { result.stringValue == "blur:true" }
        XCTAssertFalse(window.firstResponder === original)
        view.layoutSubtreeIfNeeded()
        let doc = try XCTUnwrap(scroll.documentView)
        let box = doc.convert(original.bounds, from: original)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: box.midY > doc.bounds.midY ? 0 : doc.bounds.maxY))
        XCTAssertFalse(scroll.documentVisibleRect.intersects(box))
        try click("Reveal")
        try await waitFor { result.stringValue == "scroll:true" }
        XCTAssertTrue(scroll.documentVisibleRect.intersects(box))
        try click("Measure")
        try await waitFor { result.stringValue.hasPrefix("{") }
        let rect = try JSONDecoder().decode([String: CGFloat].self, from: Data(result.stringValue.utf8))
        let native = view.convert(original.bounds, from: original)
        XCTAssertEqual(rect["width"], native.width); XCTAssertEqual(rect["height"], native.height)
        XCTAssertEqual(rect["x"], native.minX); XCTAssertEqual(rect["y"], native.minY)

        try select("lazy")
        try await waitFor { badges.contains { $0.stringValue == "Loading" } }
        let fallback = try XCTUnwrap(badges.last)
        XCTAssertNil(original.window); XCTAssertNil(leaf.window)
        try select("live")
        try await waitFor { original.window === window }
        XCTAssertTrue(target() === original); XCTAssertEqual(original.title, "Live:1")
        XCTAssertTrue(leaf.isDescendant(of: view)); XCTAssertNil(fallback.window)
        XCTAssertTrue(removed.isEmpty); XCTAssertTrue(closedShells.isEmpty)
        try select("lazy")
        try await waitFor { fallback.window === window }
        XCTAssertEqual(badges.filter { $0.stringValue == "Loading" }.count, 1)
        try select("away")
        try await waitFor { fallback.window == nil }
        try click("Load module")
        try select("lazy")
        try await waitFor { target()?.title == "Lazy:0" }
        XCTAssertEqual(removed, [fallback])
        let lazyButton = try XCTUnwrap(target())
        lazyButton.performClick(nil)
        try await waitFor { lazyButton.title == "Lazy:1" }
        try select("away")
        try await waitFor { lazyButton.window == nil }
        try select("lazy")
        try await waitFor { target() === lazyButton }
        XCTAssertEqual(lazyButton.title, "Lazy:1")
        XCTAssertThrowsError(try view.updateProps(["tab": 4]))
        XCTAssertTrue(target() === lazyButton)
        try select("drop")
        try await waitFor { closedShells.count == 2 && removed.count == 3 }
        XCTAssertEqual(Set(removed), Set(badges)); XCTAssertNil(original.target); XCTAssertNil(lazyButton.target)
        XCTAssertNotNil(find(view) { (field: NSTextField) in field.stringValue == "Mounts: 1" })
        view.close(); view.close()
        XCTAssertEqual(window.title, "Editor"); XCTAssertEqual(removed.count, 3)
        XCTAssertThrowsError(try select("live"))
    }

    func testSwiftUIPropsChangeUpdatesExistingRoot() async throws {
        _ = NSApplication.shared
        let source = try script() + """

            ;__akServiceListen("updates", "observe", "null", (kind, json) => {
              if (kind === "value") __akServiceCall("updates", "ack", json)
            });
            """
        var installations = 0, cancellations = 0, acknowledgements: [String] = []
        var sink: NativeAppService.Emit?
        func grant() -> NativeAppService {
            NativeAppService("updates") {
                installations += 1
                return .init(call: { _, value in
                    acknowledgements.append(try XCTUnwrap(value as? String)); return NSNull()
                }, listen: { _, _, emit in sink = emit; return { cancellations += 1 } })
            }
        }
        let firstGrant = grant()
        func panel(_ tab: String, service: NativeAppService) throws -> EffectAppKitSurface {
            EffectAppKitSurface(script: source, services: [service], props: try JSONEncoder().encode(["tab": tab]))
        }
        let host = NSHostingView(rootView: try panel("one", service: firstGrant))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFront(nil)
        defer { window.contentView = nil; window.orderOut(nil) }
        try await waitFor { window.title == "Tab: one" }
        let surface = try XCTUnwrap(find(host) { (_: EffectAppKitView) in true })
        let button = try XCTUnwrap(find(surface) { (b: NSButton) in b.title == "Load module" })
        let originalSink = try XCTUnwrap(sink)
        host.rootView = try panel("two", service: firstGrant)
        try await waitFor { window.title == "Tab: two" }
        XCTAssertTrue(button.window === window)
        XCTAssertTrue(find(host) { (_: EffectAppKitView) in true } === surface)
        originalSink(.value("still listening"))
        XCTAssertEqual(acknowledgements, ["still listening"])
        XCTAssertEqual(installations, 1); XCTAssertEqual(cancellations, 0)
        host.rootView = try panel("two", service: grant())
        try await waitFor { installations == 2 && cancellations == 1 }
        originalSink(.value("late")); sink?(.value("new grant"))
        XCTAssertEqual(acknowledgements, ["still listening", "new grant"])
    }

    func testUnsupportedAttributesAndCancellationReachRootFallback() async throws {
        _ = NSApplication.shared
        let source = try script()
        for (tab, diagnostic) in [("attr", "attribute 'style'"), ("event", "unsupported 'click' event"), ("cancel", "is not cancellable"), ("always", "is not cancellable")] {
            let view = try EffectAppKitView(script: source)
            defer { view.close() }
            try view.updateProps(["tab": tab])
            try await waitFor { self.find(view) { (field: NSTextField) in field.stringValue.contains(diagnostic) } != nil }
        }
    }
}
