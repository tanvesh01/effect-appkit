#if DEBUG
import XCTest
@testable import EffectSwiftUI

@MainActor
final class DevToolsOriginTests: XCTestCase {
    func testLoopbackByDefaultAndExplicitPort() {
        XCTAssertNil(SwiftUIDevTools(environment: [:]))
        XCTAssertNil(SwiftUIDevTools(environment: ["EFFECT_SWIFTUI_DEVTOOLS_ORIGIN": "wss://private.example"]))
        var env = ["EFFECT_SWIFTUI_DEVTOOLS": "inspect"]
        XCTAssertEqual(SwiftUIDevTools(environment: env)?.origin.absoluteString, "ws://127.0.0.1:4774")
        env["EFFECT_SWIFTUI_DEVTOOLS_PORT"] = "4810"
        XCTAssertEqual(SwiftUIDevTools(environment: env)?.origin.absoluteString, "ws://127.0.0.1:4810")
        XCTAssertEqual(SwiftUIDevTools(environment: env)?.viewerURL.absoluteString, "http://127.0.0.1:4810/")
        env["EFFECT_SWIFTUI_DEVTOOLS_PORT"] = "0"
        XCTAssertNil(SwiftUIDevTools(environment: env))
    }

    func testSecureOriginBuildsFixedChannelURLs() throws {
        for origin in ["wss://relay.example", "wss://relay.example:8443", "wss://[::1]:8443"] {
            let transport = try XCTUnwrap(SwiftUIDevTools(environment: [
                "EFFECT_SWIFTUI_DEVTOOLS": "dispatch", "EFFECT_SWIFTUI_DEVTOOLS_ORIGIN": origin + "/"
            ]))
            XCTAssertEqual(transport.origin.appendingPathComponent("control").absoluteString, origin + "/control")
            XCTAssertEqual(transport.origin.appendingPathComponent("log").absoluteString, origin + "/log")
            XCTAssertEqual(transport.viewerURL.absoluteString, "https" + origin.dropFirst(3) + "/")
        }
    }

    func testUnsafeOriginDoesNotFallBackToLoopback() {
        for origin in ["", "ws://127.0.0.1", "http://relay.example", "https://relay.example", "wss:///",
                       "wss://u@relay.example", "wss://u:p@relay.example", "wss://relay.example/path",
                       "wss://relay.example/%2F", "wss://relay.example?", "wss://relay.example#fragment",
                       "wss://relay.example:", "wss://relay.example:0", "wss://relay.example:65536"] {
            XCTAssertNil(SwiftUIDevTools(environment: [
                "EFFECT_SWIFTUI_DEVTOOLS": "dispatch", "EFFECT_SWIFTUI_DEVTOOLS_ORIGIN": origin
            ]), origin)
        }
    }
}
#endif
