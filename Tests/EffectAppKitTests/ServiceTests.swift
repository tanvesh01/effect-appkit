import AppKit
import EffectAppKit
import Network
import XCTest

/// A real loopback HTTP server. Withhold the second body chunk until the JS consumer
/// observes the first; a transport that buffers the entire body cannot pass this test.
@MainActor
private final class CatalogServer {
    let listener: NWListener
    var available = false
    var redirect: URL?
    var requests = 0
    var chunks = 0
    var holdBody = false
    var peerCancelled = false
    var ready: Bool { (listener.port?.rawValue ?? 0) != 0 }
    private var connection: NWConnection?
    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] client in
            guard let self else { client.cancel(); return }
            MainActor.assumeIsolated { self.connection = client }
            client.start(queue: .main)
            client.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
                guard let self, data != nil else { client.cancel(); return }
                MainActor.assumeIsolated { self.respond(to: client) }
            }
        }
        listener.start(queue: .main)
    }
    private func respond(to client: NWConnection) {
        requests += 1
        let response: String
        if let redirect { response = "HTTP/1.1 302 Found\r\nLocation: \(redirect)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" }
        else if available {
            // URLSession chooses delegate chunk boundaries; send more than a MIME-sniff buffer.
            let prefix = String(repeating: " ", count: 4096) + "native "
            response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(prefix.utf8.count + 5)\r\nConnection: close\r\n\r\n" + prefix
        }
        else { response = "HTTP/1.1 503 Offline\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" }
        let finished = redirect != nil || !available
        client.send(content: Data(response.utf8), completion: .contentProcessed { _ in if finished { client.cancel() } })
        if holdBody {
            client.receive(minimumIncompleteLength: 1, maximumLength: 1) { [weak self] _, _, complete, error in
                MainActor.assumeIsolated { self?.peerCancelled = complete || error != nil }
            }
        }
    }
    func chunkReceived() {
        chunks += 1
        guard !holdBody, let connection else { return }
        self.connection = nil
        connection.send(content: Data("inbox".utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
    func close() { listener.cancel(); connection?.cancel() }
    var url: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }
}

final class ServiceTests: XCTestCase {
    @MainActor private func until(_ detail: @autoclosure () -> String = "", file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() && ContinuousClock.now < deadline {
            while let event = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
            try await Task.sleep(for: .milliseconds(10))
        }
        if !condition() { XCTFail("Timed out awaiting native service result: \(detail())", file: file, line: line); throw CancellationError() }
    }
    @MainActor private func views<T: NSView>(_ type: T.Type, under view: NSView) -> [T] {
        view.subviews.flatMap { ($0 as? T).map { [$0] } ?? views(type, under: $0) }
    }

    @MainActor func testServiceInstallationFailureInterruptionAndLateCallback() throws {
        _ = NSApplication.shared
        var installs = 0, closes = 0, stops = 0, values: [String] = []
        var late: NativeAppService.Emit?
        let service = NativeAppService("reader") {
            installs += 1
            return .init(call: { _, input in
                let value = try XCTUnwrap(input as? String); values.append(value); return value.uppercased()
            }, listen: { _, _, emit in late = emit; emit(.value("ready")); return { stops += 1 } }, close: { closes += 1 })
        }
        let js = """
        const report = x => JSON.parse(__akServiceCall('reader','record',JSON.stringify(x)));
        const listen = () => __akServiceListen('reader','watch','null', (kind,data) => report(JSON.parse(data)));
        if (report('round-trip') !== 'ROUND-TRIP') throw Error('response lost');
        __akServiceStop(listen()); listen();
        __akUnmount = () => report('unmount');
        """
        let view = try EffectAppKitView(script: js, services: [service]); XCTAssertEqual(stops, 1)
        view.close(); view.close(); late?(.value("late"))
        XCTAssertEqual(values, ["round-trip", "ready", "ready", "unmount"]); XCTAssertEqual(stops, 2); XCTAssertEqual(closes, 1)
        XCTAssertThrowsError(try EffectAppKitView(script: js + "throw Error('abort mount')", services: [service]))
        XCTAssertEqual(stops, 4); XCTAssertEqual(closes, 2)
        XCTAssertThrowsError(try EffectAppKitView(script: "", services: [service, service])); XCTAssertEqual(closes, 3); XCTAssertEqual(installs, 3)
        let denied = try EffectAppKitView(script: "if (typeof __akServiceCall !== 'undefined' || typeof fetch !== 'undefined') throw Error('ambient capability')")
        denied.close()
    }

    @MainActor func testStorageGrantCannotEnumerateOrClearOtherNamespaces() throws {
        _ = NSApplication.shared
        let suite = "effect-appkit-isolation." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite)); defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("private", forKey: "unrelated")
        func run(_ namespace: String, _ script: String) throws {
            let prelude = "const kv=(method,input=null)=>JSON.parse(__akServiceCall('kvs',method,JSON.stringify(input)));"
            let view = try EffectAppKitView(script: prelude + script, services: [.keyValueStore(namespace: namespace, defaults: defaults)])
            view.close()
        }
        try run("other", "kv('set',{key:'id',value:'other'});")
        try run("notes", """
            if (kv('keys').length || kv('get',{key:'unrelated'}) !== null) throw Error('ambient preferences');
            kv('set',{key:'id',value:'mine'}); if (kv('get',{key:'id'}) !== 'mine') throw Error('write lost');
            kv('clear'); if (kv('keys').length) throw Error('clear failed');
            """)
        try run("other", "if(kv('get',{key:'id'}) !== 'other') throw Error('namespace cleared');")
        XCTAssertEqual(defaults.string(forKey: "unrelated"), "private")
    }

    @MainActor func testHTTPRedirectAndOriginDenial() async throws {
        _ = NSApplication.shared
        let granted = try CatalogServer(), other = try CatalogServer(); defer { granted.close(); other.close() }
        try await until { granted.ready && other.ready }
        XCTAssertNotEqual(granted.url, other.url)
        granted.redirect = other.url
        var events: [String] = []
        let recorder = NativeAppService("recorder") { .init(call: { _, value in events.append(try XCTUnwrap(value as? String)); return NSNull() }) }
        let script = """
        const listen=url=>__akServiceListen('http','request',JSON.stringify({url}), (kind,text)=>{
          __akServiceCall('recorder','record',JSON.stringify(kind==='value' ? String(JSON.parse(text).status) : kind));
        });
        let denied='request accepted'; try { listen('\(other.url)') } catch (e) { denied=String(e) }
        if (!denied.includes('not granted')) throw Error(`expected denial for \(other.url), grant \(granted.url): ${denied}`); listen('\(granted.url)');
        """
        let view = try EffectAppKitView(script: script, services: [.http(allowedOrigins: [granted.url]), recorder]); defer { view.close() }
        try await until { events.contains("end") }
        XCTAssertEqual(events, ["302", "end"]); XCTAssertEqual(other.requests, 0)
    }

    @MainActor func testQueryReconnectWindowHistoryAndFreshProcessRestore() async throws {
        _ = NSApplication.shared
        let envKey = "EFFECT_APPKIT_RESTORE_SUITE", childSuite = ProcessInfo.processInfo.environment[envKey]
        let suite = childSuite ?? "effect-appkit-test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { if childSuite == nil { defaults.removePersistentDomain(forName: suite) } }
        let server = try CatalogServer(); defer { server.close() }
        try await until { server.ready }
        let connectivity = AppKitConnectivity(networkEnabled: false)
        let history = AppKitNavigation(scheme: "notebook", host: "app")
        let services: [NativeAppService] = [history.service(), connectivity.service(), .keyValueStore(namespace: "notebook", defaults: defaults),
            .visibility(),
            .http(allowedOrigins: [server.url]), NativeAppService("catalog") {
                .init(call: { method, _ in
                    switch method { case "summaryURL": return server.url.absoluteString; case "receivedChunk": server.chunkReceived(); return NSNull()
                    default: throw NativeServiceError(method) }
                })
            }]
        // The fresh process receives a launch URL before the window's router exists.
        if childSuite != nil {
            XCTAssertTrue(history.open(URL(string: "notebook://app/note/41")!))
        }
        let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("dist/services.js")
        let view = try EffectAppKitView(script: String(contentsOf: bundle), services: services); defer { view.close() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 180), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view; window.orderFront(nil); defer { window.orderOut(nil) }
        func has(_ value: String) -> Bool { views(NSTextField.self, under: view).contains { $0.stringValue == value } }
        if childSuite != nil {
            // New OS process, new JS VM, server always fails: there is no in-memory way to see this value.
            try await until { has("Failure: native inbox") }; XCTAssertEqual(server.chunks, 0)
            XCTAssertTrue(has("Route: /note/41"))
            XCTAssertFalse(history.canGoBack, "The launch URL is the first entry, not a push from home")
            XCTAssertTrue(history.open(URL(string: "notebook://app/note/42")!))
            try await until { has("Route: /note/42") }
            history.goBack(nil)
            try await until { has("Route: /note/41") }
            XCTAssertFalse(history.canGoBack)
            return
        }
        try await until { has("Failure: no summary") }
        NSApp.setActivationPolicy(.regular)
        NSApp.finishLaunching()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        try await until { NSApp.isActive }
        server.available = true; connectivity.networkEnabled = true
        try await until("requests=\(server.requests) chunks=\(server.chunks) labels=\(views(NSTextField.self, under: view).map { $0.stringValue })") { has("Success: native inbox") }
        XCTAssertGreaterThanOrEqual(server.chunks, 2)
        XCTAssertTrue(has("Route: /"))
        let button = try XCTUnwrap(views(NSButton.self, under: view).first { $0.title == "Open first note" }); button.performClick(nil)
        try await until { has("Route: /note/1") }; XCTAssertEqual(history.currentURL, "/note/1")
        XCTAssertFalse(history.open(URL(string: "notebook://another-host/note/7")!))
        XCTAssertTrue(history.open(URL(string: "notebook://app/note/7")!)); try await until { has("Route: /note/7") }
        let back = NSMenuItem(title: "Back", action: #selector(AppKitNavigation.goBack(_:)), keyEquivalent: "["); back.target = history
        let forward = NSMenuItem(title: "Forward", action: #selector(AppKitNavigation.goForward(_:)), keyEquivalent: "]"); forward.target = history
        let menu = NSMenu(); menu.addItem(back); menu.addItem(forward)
        let edit = try XCTUnwrap(views(NSButton.self, under: view).first { $0.title == "Edit note" })
        edit.performClick(nil); try await until { edit.title == "Discard edits" }
        menu.performActionForItem(at: 0)
        try await until { history.currentURL == "/note/7" && has("Route: /note/7") }
        XCTAssertFalse(history.canGoForward)
        edit.performClick(nil); try await until { edit.title == "Edit note" }
        menu.performActionForItem(at: 0); try await until { has("Route: /note/1") }; XCTAssertTrue(history.canGoForward)
        menu.performActionForItem(at: 1); try await until { has("Route: /note/7") }; XCTAssertFalse(history.canGoForward)
        server.available = false
        NSApp.hide(nil); try await until { NSApp.isHidden }
        NSApp.unhide(nil); NSApp.activate(ignoringOtherApps: true)
        try await until { has("Failure: native inbox") }
        let previousChunks = server.chunks
        server.holdBody = true; server.available = true
        let watch = try XCTUnwrap(views(NSButton.self, under: view).first { $0.title == "Stop watching" })
        watch.performClick(nil); try await until { watch.title == "Watch summary" }
        watch.performClick(nil) // This fetch belongs to the new watcher, not the connectivity edge.
        try await until { server.chunks > previousChunks }
        watch.performClick(nil)
        try await until { server.peerCancelled } // The peer sees interruption while the surface is still alive.
        XCTAssertTrue(has("Route: /note/7"))
        view.close() // Flush QueryPersistence before tearing down the KVS capability.
        let child = Process(), pipe = Pipe(); child.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        child.arguments = ["xctest", "-XCTest", "EffectAppKitTests.ServiceTests/testQueryReconnectWindowHistoryAndFreshProcessRestore", Bundle(for: Self.self).bundlePath]
        child.environment = ProcessInfo.processInfo.environment.merging([envKey: suite]) { _, new in new }
        child.standardOutput = pipe; child.standardError = pipe
        try child.run(); defer { if child.isRunning { child.terminate() } }
        let deadline = ContinuousClock.now + .seconds(12)
        while child.isRunning && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(30)) }
        guard !child.isRunning else { XCTFail("Fresh process did not finish"); return }
        let log = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        XCTAssertEqual(child.terminationStatus, 0, log); XCTAssertTrue(log.contains("Executed 1 test"), log)
    }
}
