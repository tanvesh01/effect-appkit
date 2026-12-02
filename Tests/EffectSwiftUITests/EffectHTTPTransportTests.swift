import XCTest
@testable import EffectSwiftUI

private final class FixtureResponse: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let status = url.path == "/error" ? 409 : 200
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let body = url.path == "/partial" ? "unfinished" : "\"🚆\"\n2\n"
        for byte in body.utf8 { client?.urlProtocol(self, didLoad: Data([byte])) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
final class EffectHTTPTransportTests: XCTestCase {
    func testFramesUTF8AcrossChunksAndRejectsPartialAndUnsuccessfulResponses() async throws {
        let options = URLSessionConfiguration.ephemeral
        options.protocolClasses = [FixtureResponse.self]
        let session = URLSession(configuration: options)
        defer { session.invalidateAndCancel() }
        let base = URL(string: "https://fixture.invalid")!
        var records: [String] = []
        let result = try await SurfaceHTTP.read(session, URLRequest(url: base), stream: true) { records.append($0) }
        XCTAssertEqual(records, ["\"🚆\"", "2"])
        XCTAssertEqual(result, "")
        for path in ["partial", "error"] {
            do {
                _ = try await SurfaceHTTP.read(session, URLRequest(url: base.appendingPathComponent(path)), stream: true) { _ in
                    XCTFail("Unexpected record from \(path)")
                }
                XCTFail("Expected \(path) to fail")
            } catch {
                if path == "partial" { XCTAssertEqual((error as NSError).code, URLError.cannotDecodeContentData.rawValue) }
                else { XCTAssertTrue(error.localizedDescription.contains("409")) }
            }
        }
    }

    func testRequestsStayInsideNativeBase() throws {
        let transport = EffectHTTPTransport(baseURL: URL(string: "https://notebook.example/shared")!)
        let request = try transport.request(method: "PUT", path: "trip/tasks/hut", body: "{}", stream: false)
        XCTAssertEqual(request.url?.absoluteString, "https://notebook.example/shared/trip/tasks/hut")
        XCTAssertEqual(request.httpBody, Data("{}".utf8))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        for path in ["", "/outside", "../outside", "trip/../outside", "%2e%2e/outside", "//host", "http://host", "trip?query", "trip\\path"] {
            XCTAssertThrowsError(try transport.request(method: "GET", path: path, body: "", stream: true), path)
        }
        for base in ["file:///tmp", "https://user:password@example.com", "https://example.com/?key=value"] {
            let config = EffectHTTPTransport(baseURL: URL(string: base)!)
            XCTAssertThrowsError(try config.request(method: "GET", path: "trip", body: "", stream: false))
        }
    }

    func testTransportAndProjectionAreOptIn() throws {
        let disabled = try EffectSwiftUIRuntime(script: "if (typeof __suHTTPStart !== 'undefined') throw Error('unexpected HTTP');")
        disabled.close()
        var committed: [Data] = []
        let transport = EffectHTTPTransport(baseURL: URL(string: "https://example.com")!) { data in
            guard data != Data("unavailable".utf8) else { throw CocoaError(.fileWriteNoPermission) }
            committed.append(data)
        }
        let runtime = try EffectSwiftUIRuntime(script: """
            if (typeof __suHTTPCommit('unavailable') !== 'string') throw Error('missing projection error');
            __suHTTPStart('GET', '../outside', '', false, (event, text) => {
              if (event !== 'error') throw Error('unexpected event');
              __suHTTPCommit('rejected');
            });
            __suOnClose(() => __suHTTPCommit('after close'));
            """, transport: transport)
        runtime.close()
        XCTAssertEqual(committed, [Data("rejected".utf8)])
    }
}
