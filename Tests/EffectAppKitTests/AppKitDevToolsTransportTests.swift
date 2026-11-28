#if DEBUG
@testable import EffectAppKit
import Foundation
import JavaScriptCore
import XCTest

final class AppKitDevToolsTransportTests: XCTestCase {
    @MainActor
    func testDevToolsRequiresExplicitModeAndValidPort() {
        XCTAssertNil(AppKitDevTools(environment: [:]))
        XCTAssertNil(AppKitDevTools(environment: ["EFFECT_APPKIT_DEVTOOLS": "on"]))
        XCTAssertNil(AppKitDevTools(environment: ["EFFECT_APPKIT_DEVTOOLS": "dispatch", "EFFECT_APPKIT_DEVTOOLS_PORT": "0"]))
    }

    @MainActor
    func testReconnectReplacesBothChannelsAndDiscardsLateRepliesAndQueuedFrames() async throws {
        try await exerciseTransport(dispatch: true)
    }

    @MainActor
    func testInspectUsesOnlyLogAndNeverDispatchesIncomingFrames() async throws {
        try await exerciseTransport(dispatch: false)
    }

    @MainActor
    private func exerciseTransport(dispatch: Bool) async throws {
        let server = Process()
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        server.arguments = ["bun", tests.appendingPathComponent("devtools-reconnect.mjs").path] + (dispatch ? [] : ["--read-only"])
        let output = Pipe()
        server.standardOutput = output
        try server.run()
        defer { if server.isRunning { server.terminate() } }
        var lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        let announcedPort = try await lines.next()
        let port = try XCTUnwrap(announcedPort.flatMap(UInt16.init))
        let tools = try XCTUnwrap(AppKitDevTools(environment: [
            "EFFECT_APPKIT_DEVTOOLS": dispatch ? "dispatch" : "inspect", "EFFECT_APPKIT_DEVTOOLS_PORT": String(port)
        ]))
        defer { tools.close() }
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, error in XCTFail(error?.toString() ?? "unknown JS error") }
        tools.install { name, value in context.setObject(value, forKeyedSubscript: name as NSString) }
        context.evaluateScript("""
        const events = [];
        let delayedReply, opens = 0;
        __akDevToolsConnect((request, gen) => {
          events.push(`${request}:${gen}`);
          if (request === "defer") {
            delayedReply = () => __akDevToolsSend("control", "stale", gen);
            __akDevToolsSend("control", "deferred", gen);
          } else if (request === "overflow") {
            // JS executes synchronously; these frames fill the queue before its writer gets a turn.
            for (let i = 0; i <= 1024; ++i) __akDevToolsSend("log", "old", gen);
          } else if (request === "finish") {
            __akDevToolsSend("control", "finished", gen);
          }
        }, gen => {
          events.push(`open:${gen}`);
          ++opens;
          delayedReply?.();
          __akDevToolsSend("log", `hello:${opens}`, gen);
          __akDevToolsSend("control", `state:${opens}`, gen);
        }, gen => {
          events.push(`loss:${gen}`);
          if (!__akDevToolsDispatch || opens === 3) __akDevToolsClose();
        });
        """)
        let finished = try await lines.next()
        XCTAssertEqual(finished, "done", "WebSocket endpoint rejected a frame or timed out")
        let expected = dispatch ? "open:1,defer:1,loss:1,open:2,overflow:2,loss:2,open:3,finish:3,loss:3" : "open:1,loss:1"
        XCTAssertEqual(context.evaluateScript("events.join(',')")?.toString(), expected)
    }
}
#endif
