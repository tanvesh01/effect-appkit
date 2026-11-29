import AppKit
import EffectAppKit
import EffectAppKitTesting
import XCTest

final class EffectAppKitTests: XCTestCase {
    @MainActor
    private func find<T: NSView>(_ type: T.Type, in view: NSView, matching: (T) -> Bool = { _ in true }) -> T? {
        if let match = view as? T, matching(match) { return match }
        for child in view.subviews {
            if let match = find(type, in: child, matching: matching) { return match }
        }
        return nil
    }

    @MainActor
    private func increment(_ button: NSButton) async throws {
        XCTAssertEqual(button.title, "Count: 0")
        button.performClick(nil)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while button.title == "Count: 0" && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(button.title, "Count: 1")
    }

    @MainActor
    func testBundledCounterUpdatesInPlaceAndSurfacesAreIndependent() async throws {
        _ = NSApplication.shared
        let script = try exampleScript("counter")
        let first = try EffectAppKitView(script: script)
        defer { first.close() }
        let second = try EffectAppKitView(script: script)
        defer { second.close() }
        XCTAssertEqual(find(NSTextField.self, in: first)?.stringValue, "Native Effect counter")
        let firstButton = try XCTUnwrap(find(NSButton.self, in: first))
        let secondButton = try XCTUnwrap(find(NSButton.self, in: second))
        try await increment(firstButton)
        XCTAssertTrue(find(NSButton.self, in: first) === firstButton)
        XCTAssertEqual(secondButton.title, "Count: 0")

        first.close()
        XCTAssertTrue(first.subviews.isEmpty)
        XCTAssertNil(firstButton.target)
        XCTAssertNil(firstButton.action)
        try await increment(secondButton)
    }

    private func exampleScript(_ name: String) throws -> String {
        let bundle = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("dist/\(name).js")
        return try String(contentsOf: bundle, encoding: .utf8)
    }

    #if DEBUG
    @MainActor
    func testDevToolsDispatchUpdatesTheNativeWindow() async throws {
        _ = NSApplication.shared
        let script = try exampleScript("counter")
        let agent = Process()
        agent.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        agent.arguments = ["node", tests.appendingPathComponent("devtools-counter.mjs").path]
        let output = Pipe()
        agent.standardOutput = output
        try agent.run()
        defer { if agent.isRunning { agent.terminate() } }
        var lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        let ready = try await lines.next()
        let port = try XCTUnwrap(ready.flatMap(UInt16.init), "MCP server failed to start")
        // Mount synchronously on the main actor: no other surface can read these temporary settings.
        func mount(_ mode: String, bundle: String? = nil) throws -> EffectAppKitView {
            let keys = ["EFFECT_APPKIT_DEVTOOLS": mode, "EFFECT_APPKIT_DEVTOOLS_PORT": String(port)]
            let environment = ProcessInfo.processInfo.environment
            for (key, value) in keys { setenv(key, value, 1) }
            defer {
                for key in keys.keys {
                    if let old = environment[key] { setenv(key, old, 1) } else { unsetenv(key) }
                }
            }
            return try EffectAppKitView(script: bundle.map(exampleScript) ?? script)
        }
        let inspect = try mount("inspect")
        defer { inspect.close() }
        let drive = try mount("dispatch")
        defer { drive.close() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = drive
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let panel = try mount("dispatch", bundle: "inspector")
        let meterWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                                   styleMask: [.titled], backing: .buffered, defer: false)
        meterWindow.contentView = panel
        meterWindow.makeKeyAndOrderFront(nil)
        defer { panel.close(); meterWindow.orderOut(nil) }
        let driver = NativeTestDriver(root: panel)
        try driver.insertText("native-test-edit", into: .init(role: .textField, id: "meter-code"))
        let pick = try await lines.next()
        XCTAssertEqual(pick, "pick")
        guard pick == "pick" else { return }
        panel.layoutSubtreeIfNeeded()
        let meter = try XCTUnwrap(find(NSButton.self, in: panel) { $0.title == "Units: 0" })
        let point = meter.convert(NSPoint(x: meter.bounds.midX, y: meter.bounds.midY), to: nil)
        func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [.option, .shift],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: meterWindow.windowNumber,
                                             context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        NSApp.postEvent(try mouse(.leftMouseUp), atStart: false)
        NSApp.sendEvent(try mouse(.leftMouseDown))
        let history = try await lines.next()
        XCTAssertEqual(history, "history")
        guard history == "history" else { return }
        // The preview grid installs its cell views during the constraint pass.
        panel.layoutSubtreeIfNeeded()
        XCTAssertTrue(meter.isHiddenOrHasHiddenAncestor)
        XCTAssertEqual(meter.title, "Units: 7", "live tree must continue rendering while its historical copy is visible")
        XCTAssertNotNil(find(NSButton.self, in: panel) { $0.title == "Units: 0" && !$0.isHiddenOrHasHiddenAncestor })
        XCTAssertNotNil(find(NSGridView.self, in: panel) { !$0.isHiddenOrHasHiddenAncestor })
        XCTAssertEqual(meterWindow.title, "Live meter")
        let resume = try XCTUnwrap(find(NSButton.self, in: panel) { $0.title == "Resume live view" })
        resume.performClick(nil)
        XCTAssertFalse(meter.isHiddenOrHasHiddenAncestor)
        let finished = try await lines.next()
        XCTAssertEqual(finished, "close", "MCP client exited before dispatch completed")
        XCTAssertNotNil(find(NSButton.self, in: drive) { $0.title == "Count: -10" })
        XCTAssertNotNil(find(NSButton.self, in: inspect) { $0.title == "Count: 0" })
        drive.close()
        inspect.close()
        while agent.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(agent.terminationStatus, 0, "MCP inspection or dispatch failed")
    }
    #endif

    @MainActor
    func testCheckboxAndSliderControlTheNextCount() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: exampleScript("counter"))
        defer { view.close() }
        let slider = try XCTUnwrap(find(NSSlider.self, in: view))
        let down = try XCTUnwrap(find(NSButton.self, in: view) { $0.title == "Count down" })
        let count = try XCTUnwrap(find(NSButton.self, in: view) { $0.title == "Count: 0" })
        // The model quantizes 0.97 to step 10 and writes the thumb back to 1.
        slider.doubleValue = 0.97
        slider.sendAction(slider.action, to: slider.target)
        down.performClick(nil)
        count.performClick(nil)
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while count.title != "Count: -10" && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(count.title, "Count: -10")
        XCTAssertEqual(slider.doubleValue, 1, accuracy: 0.0001)
        XCTAssertEqual(down.state, .on)
    }

    // Attach to a window that already has a first responder. AppKit's initial
    // key-view selection must not be mistaken for a declarative focus request.
    @MainActor
    private func keyboardWindow(containing view: EffectAppKitView) throws -> (NSWindow, NSTextView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let content = try XCTUnwrap(window.contentView)
        let previous = NSTextView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
        previous.isRichText = false
        content.addSubview(previous)
        window.orderFront(nil)
        XCTAssertTrue(window.makeFirstResponder(previous))
        view.frame = content.bounds
        content.addSubview(view)
        content.layoutSubtreeIfNeeded()
        return (window, previous)
    }

    @MainActor
    private func keyDown(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags,
                         in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                       isARepeat: false, keyCode: code))
    }

    @MainActor
    func testKeyboardShortcutUpdatesBundledCounterWithoutTakingFocusBack() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: exampleScript("counter"))
        defer { view.close() }
        let count = try XCTUnwrap(find(NSButton.self, in: view) { $0.title == "Count: 0" })
        let (window, previous) = try keyboardWindow(containing: view)
        defer { window.orderOut(nil) }
        try await waitFor { window.firstResponder === count }
        XCTAssertTrue(window.makeFirstResponder(previous))
        XCTAssertTrue(window.firstResponder === previous)
        let event = try keyDown("i", code: 34, modifiers: .command, in: window)
        XCTAssertTrue(window.performKeyEquivalent(with: event))
        try await waitFor { count.title == "Count: 1" }
        XCTAssertTrue(window.firstResponder === previous)
    }

    @MainActor
    func testKeyboardFocusCancellationAndResignationAreScopedToTheControl() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: """
            const box = __akCreate('checkbox', 'Focus');
            const slider = __akCreate('slider', '');
            __akInsert(__akRoot, box, null);
            __akInsert(__akRoot, slider, null);
            __akSet(box, 'focused', 'true');
            __akSet(box, 'focused', 'false');
            __akListen(box, checked => __akSet(box, 'focused', String(checked)));
            __akListen(slider, value => __akSet(slider, 'focused', String(value > 0)));
            """)
        defer { view.close() }
        let box = try XCTUnwrap(find(NSButton.self, in: view))
        let slider = try XCTUnwrap(find(NSSlider.self, in: view))
        let (window, previous) = try keyboardWindow(containing: view)
        defer { window.orderOut(nil) }
        XCTAssertTrue(window.firstResponder === previous, "Cancelled request stole focus on attachment")
        box.state = .on
        box.sendAction(box.action, to: box.target)
        try await waitFor { window.firstResponder === box }
        slider.doubleValue = 1
        slider.sendAction(slider.action, to: slider.target)
        try await waitFor { window.firstResponder === slider }
        box.state = .off
        box.sendAction(box.action, to: box.target)
        XCTAssertTrue(window.firstResponder === slider)
        slider.doubleValue = 0
        slider.sendAction(slider.action, to: slider.target)
        try await waitFor { window.firstResponder !== slider }
    }

    @MainActor
    func testKeyboardShortcutOnCheckboxCanBeReboundAndCleared() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: """
            const box = __akCreate('checkbox', 'Toggle');
            __akInsert(__akRoot, box, null);
            __akSet(box, 'keyboardShortcut', JSON.stringify({key: '7', modifiers: []}));
            __akListen(box, checked => __akSet(box, 'keyboardShortcut', checked
                ? JSON.stringify({key: 'return', modifiers: ['option', 'control']}) : ''));
            """)
        defer { view.close() }
        let box = try XCTUnwrap(find(NSButton.self, in: view))
        let (window, _) = try keyboardWindow(containing: view)
        defer { window.orderOut(nil) }
        let seven = try keyDown("7", code: 26, modifiers: [], in: window)
        XCTAssertTrue(window.performKeyEquivalent(with: seven))
        try await waitFor { box.state == .on && box.keyEquivalent == "\r" }
        XCTAssertFalse(box.performKeyEquivalent(with: seven))
        let modifiedReturn = try keyDown("\r", code: 36, modifiers: [.option, .control], in: window)
        XCTAssertTrue(window.performKeyEquivalent(with: modifiedReturn))
        try await waitFor { box.state == .off && box.keyEquivalent.isEmpty }
        XCTAssertFalse(box.performKeyEquivalent(with: modifiedReturn))
    }

    @MainActor
    func testRegisteredAppKitViewUpdatesInPlaceAndReleasesItsEventSink() async throws {
        struct Props: Decodable { let selected: Int }
        struct Event: Encodable { let step: Int }
        typealias Emit = @MainActor (Event) -> Void
        var sinks: [Emit] = []
        var removed: [NSTextField] = []
        let registration = NativeViewRegistration(name: "PresetPicker", make: { (props: Props, emit: @escaping Emit) -> NSTextField in
            sinks.append(emit)
            return NSTextField(labelWithString: "Preset \(props.selected)")
        }, update: { field, props in
            field.stringValue = "Preset \(props.selected)"
        }, dismantle: { removed.append($0) })

        _ = NSApplication.shared
        let view = try EffectAppKitView(script: exampleScript("presets"), registrations: [registration])
        defer { view.close() }
        let original = try XCTUnwrap(find(NSTextField.self, in: view) { $0.stringValue == "Preset 1" })
        let firstEvent = try XCTUnwrap(sinks.first)
        firstEvent(Event(step: 5))
        try await waitFor { original.stringValue == "Preset 5" }
        XCTAssertEqual(sinks.count, 1)

        let toggle = try XCTUnwrap(find(NSButton.self, in: view) { $0.title == "Hide presets" })
        toggle.performClick(nil)
        try await waitFor { self.find(NSButton.self, in: view) { $0.title == "Show presets" } != nil }
        XCTAssertEqual(removed, [original])
        firstEvent(Event(step: 10)) // A detached native callback must not change the model.
        let show = try XCTUnwrap(find(NSButton.self, in: view) { $0.title == "Show presets" })
        show.performClick(nil)
        try await waitFor { sinks.count == 2 }
        let replacement = try XCTUnwrap(find(NSTextField.self, in: view) { $0.stringValue == "Preset 5" })
        XCTAssertFalse(replacement === original)
        view.close()
        XCTAssertEqual(removed, [original, replacement])
    }

    @MainActor
    private func waitFor(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while !condition() && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), file: file, line: line)
    }

    @MainActor
    func testWorkspaceAddsToSelectedDocumentAndKeepsTaskStateAcrossNavigation() async throws {
        struct TaskValue: Decodable { let id, documentID, title: String; let done: Bool }
        struct Props: Decodable { let documentID: String?; let canArchive: Bool?; let task: TaskValue? }
        typealias Emit = @MainActor ([String: String]) -> Void
        final class Probe: NSStackView {
            var props: Props?
            var emit: Emit?
        }
        func registration(_ name: String, container: Bool) -> NativeViewRegistration {
            let make: @MainActor (Props, @escaping Emit) -> Probe = { props, emit in
                let view = Probe()
                view.identifier = .init(name)
                view.props = props
                view.emit = emit
                return view
            }
            if container {
                return NativeViewRegistration(name: name, make: make, update: { $0.props = $1 },
                                              insertChild: { $0.insertArrangedSubview($1, at: $2) },
                                              removeChild: { $0.removeArrangedSubview($1) })
            }
            return NativeViewRegistration(name: name, make: make, update: { $0.props = $1 })
        }
        _ = NSApplication.shared
        let registrations = ["NotebookWindow", "NotebookQueue", "NotebookReader"].map { registration($0, container: true) }
            + ["NotebookSidebar", "NotebookTaskRow"].map { registration($0, container: false) }
        let view = try EffectAppKitView(script: exampleScript("workspace"), registrations: registrations)
        defer { view.close() }
        let sidebar = try XCTUnwrap(find(Probe.self, in: view) { $0.identifier?.rawValue == "NotebookSidebar" }?.emit)
        let queue = try XCTUnwrap(find(Probe.self, in: view) { $0.identifier?.rawValue == "NotebookQueue" })
        let reader = try XCTUnwrap(find(Probe.self, in: view) { $0.identifier?.rawValue == "NotebookReader" })
        func addedRow(in pane: Probe) -> Probe? {
            find(Probe.self, in: pane) { $0.props?.task?.title == "Confirm trail signs" }
        }
        sidebar(["_tag": "SelectedSection", "section": "Inbox"])
        try await waitFor { queue.props?.documentID == "hut-reply" }
        queue.emit?(["_tag": "AddedTask", "title": "  Confirm trail signs  "])
        try await waitFor { addedRow(in: queue) != nil && addedRow(in: reader) != nil }
        let row = try XCTUnwrap(addedRow(in: queue))
        let task = try XCTUnwrap(row.props?.task)
        XCTAssertEqual(task.documentID, "hut-reply")
        row.emit?(["_tag": "ToggledTask", "taskID": task.id])
        try await waitFor { row.props?.task?.done == true && addedRow(in: reader)?.props?.task?.done == true }
        sidebar(["_tag": "SelectedSection", "section": "Pinned"])
        try await waitFor { queue.props?.documentID == "alpine-trip" && addedRow(in: reader) == nil }
        sidebar(["_tag": "SelectedSection", "section": "Inbox"])
        try await waitFor { addedRow(in: reader)?.props?.task?.done == true && queue.props?.canArchive == true }
        queue.emit?(["_tag": "ArchivedDocument", "documentID": "hut-reply"])
        try await waitFor { queue.props?.documentID == "" }
        sidebar(["_tag": "SelectedSection", "section": "Archive"])
        try await waitFor { queue.props?.documentID == "hut-reply" && addedRow(in: reader)?.props?.task?.done == true }
    }

    @MainActor
    func testUnregisteredCustomViewNamesTheMissingRegistration() throws {
        _ = NSApplication.shared
        let script = try exampleScript("presets")
        XCTAssertThrowsError(try EffectAppKitView(script: script)) { error in
            XCTAssertTrue(error.localizedDescription.contains("PresetPicker"), error.localizedDescription)
        }
    }

    @MainActor
    func testCloseRunsJavaScriptFinalizerOnceWithBridgeStillAvailable() async throws {
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: """
            const label = __akCreate('label', 'open');
            __akInsert(__akRoot, label, null);
            let calls = 0;
            globalThis.__akUnmount = () => __akSet(label, 'value', String(++calls));
            """)
        let label = try XCTUnwrap(find(NSTextField.self, in: view))
        view.close()
        view.close()
        XCTAssertEqual(label.stringValue, "1")
        XCTAssertTrue(view.subviews.isEmpty)
    }

    @MainActor
    func testScriptFailureReachesCaller() async {
        _ = NSApplication.shared
        XCTAssertThrowsError(try EffectAppKitView(script: "throw new Error('mount failed')")) { error in
            XCTAssertTrue(error.localizedDescription.contains("mount failed"))
        }
    }
}
