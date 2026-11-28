import AppKit
import EffectAppKit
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
    func testWeatherSearchCanRetryWithoutChangingCityOrUnits() async throws {
        struct Draft: Decodable { let initialCity: String }
        struct Search: Encodable { let city: String; let fahrenheit: Bool }
        struct Request: Decodable, Equatable { let city: String; let fahrenheit: Bool; let request: Int }
        var submit: (@MainActor (Search) -> Void)?
        var current: Request?
        let search = NativeViewRegistration(name: "WeatherSearch", make: { (draft: Draft, emit: @escaping @MainActor (Search) -> Void) -> NSTextField in
            submit = emit
            return NSTextField(string: draft.initialCity)
        }, update: { _, _ in })
        let report = NativeViewRegistration(name: "WeatherReport", make: { (request: Request, _: @escaping @MainActor (String) -> Void) -> NSTextField in
            current = request
            return NSTextField(labelWithString: request.city)
        }, update: { field, request in
            current = request
            field.stringValue = request.city
        })
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: exampleScript("weather"), registrations: [search, report])
        defer { view.close() }
        let send = try XCTUnwrap(submit)
        let retry = Search(city: "  Tokyo  ", fahrenheit: true)
        send(Search(city: "   ", fahrenheit: false))
        send(retry)
        try await waitFor { current == Request(city: "Tokyo", fahrenheit: true, request: 1) }
        send(retry)
        try await waitFor { current == Request(city: "Tokyo", fahrenheit: true, request: 2) }
    }

    @MainActor
    func testWorkspaceAddsToSelectedDocumentAndKeepsTaskStateAcrossNavigation() async throws {
        struct Event: Encodable { let action, value: String }
        struct TaskValue: Decodable { let id, documentID, title: String; let done: Bool }
        struct Props: Decodable { let documentID: String; let tasks: [TaskValue] }
        var send: (@MainActor (Event) -> Void)?
        var current: Props?
        let registration = NativeViewRegistration(name: "KestrelWorkspace", make: { (props: Props, emit: @escaping @MainActor (Event) -> Void) -> NSView in
            current = props
            send = emit
            return NSView()
        }, update: { _, props in current = props })
        _ = NSApplication.shared
        let view = try EffectAppKitView(script: exampleScript("workspace"), registrations: [registration])
        defer { view.close() }
        let emit = try XCTUnwrap(send)
        emit(Event(action: "section", value: "Inbox"))
        try await waitFor { current?.documentID == "trailhead" }
        emit(Event(action: "add", value: "  Confirm trail signs  "))
        try await waitFor { current?.tasks.contains { $0.documentID == "trailhead" && $0.title == "Confirm trail signs" } == true }
        let task = try XCTUnwrap(current?.tasks.first { $0.title == "Confirm trail signs" })
        emit(Event(action: "toggle", value: task.id))
        emit(Event(action: "section", value: "Pinned"))
        try await waitFor { current?.documentID == "launch" && current?.tasks.first { $0.id == task.id }?.done == true }
        emit(Event(action: "archive", value: "trailhead"))
        emit(Event(action: "section", value: "Inbox"))
        try await waitFor { current?.documentID == "" }
        emit(Event(action: "section", value: "Archive"))
        try await waitFor { current?.documentID == "trailhead" }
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
