import AppKit
import EffectAppKit
import Network
import XCTest

/// URLSession is the real client. The two held-open routes complete only when its peer cancels.
@MainActor private final class NotesHTTPServer {
    let listener: NWListener
    var ready: Bool { (listener.port?.rawValue ?? 0) != 0 }
    var origin: URL { URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")! }
    var redirect = ""
    var targets: [String] = []
    var cancelled: Set<String> = []
    private var open: [NWConnection] = []

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                guard let self else { connection.cancel(); return }
                self.open.append(connection)
                connection.start(queue: .main)
                self.read(connection, received: Data())
            }
        }
        listener.start(queue: .main)
    }

    private func read(_ client: NWConnection, received: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, complete, error in
            MainActor.assumeIsolated {
                var bytes = received
                if let data { bytes.append(data) }
                guard error == nil, bytes.count < 32768 else { client.cancel(); return }
                if let end = bytes.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: bytes[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                    let request = head[0].split(separator: " ")
                    guard request.count == 3 else { client.cancel(); return }
                    var headers: [String: String] = [:]
                    for line in head.dropFirst() {
                        guard let colon = line.firstIndex(of: ":") else { continue }
                        headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    }
                    let body = bytes[end.upperBound...]
                    if body.count >= (Int(headers["content-length"] ?? "0") ?? 0) {
                        self.respond(client, method: String(request[0]), target: String(request[1]), headers: headers, body: Data(body))
                        return
                    }
                }
                if complete { client.cancel() } else { self.read(client, received: bytes) }
            }
        }
    }

    private func respond(_ client: NWConnection, method: String, target: String, headers: [String: String], body: Data) {
        targets.append(target)
        var status = "200 OK", fields = "", payload = Data()
        var hold = false
        switch target {
        case "/note?rev=1&tag=a+%26+b&tag=%C3%A9":
            XCTAssertEqual(method, "GET"); XCTAssertEqual(headers["accept"], "application/json")
            fields = "X-Version: 7\r\nContent-Type: application/json\r\n"
            payload = Data(#"{"title":"First"}"#.utf8)
        case "/note":
            XCTAssertEqual(method, "PUT"); XCTAssertEqual(headers["content-type"], "application/json")
            XCTAssertEqual(headers["authorization"], "Bearer test-only")
            XCTAssertEqual((try? JSONSerialization.jsonObject(with: body)) as? [String: String], ["title": "Café 📝"])
            status = "201 Created"; fields = "Content-Type: application/json\r\n"; payload = body
        case "/conflict": status = "409 Conflict"; payload = Data("changed".utf8)
        case "/invalid-json": payload = Data("{".utf8)
        case "/binary": payload = Data([0, 128, 255])
        case "/form": payload = Data("x=a+b&x=%C3%A9%26&empty".utf8)
        case "/invalid-form": payload = Data("bad=%ZZ".utf8)
        case "/redirect": status = "302 Found"; fields = "Location: \(redirect)\r\n"
        case "/stream", "/abandon":
            hold = true; fields = "Content-Type: application/octet-stream\r\n"; payload = Data(repeating: 65, count: 8192)
        default: XCTFail("Unexpected HTTP request: \(method) \(target)"); status = "404 Not Found"
        }
        var response = Data("HTTP/1.1 \(status)\r\n\(fields)Content-Length: \(payload.count + (hold ? 1 : 0))\r\nConnection: close\r\n\r\n".utf8)
        response.append(payload)
        client.send(content: response, completion: .contentProcessed { _ in if !hold { client.cancel() } })
        if hold {
            client.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, complete, error in
                MainActor.assumeIsolated { if complete || error != nil { self.cancelled.insert(target) } }
            }
        }
    }

    func close() { listener.cancel(); for client in open { client.cancel() }; open.removeAll() }
}

final class NativeHTTPClientTests: XCTestCase {
    @MainActor func testGrantedStandardClientStreamsAndCancelsInJavaScriptCore() async throws {
        _ = NSApplication.shared
        let server = try NotesHTTPServer(), denied = try NotesHTTPServer()
        defer { server.close(); denied.close() }
        let start = ContinuousClock.now + .seconds(5)
        while !(server.ready && denied.ready), ContinuousClock.now < start { try await Task.sleep(for: .milliseconds(10)) }
        guard server.ready && denied.ready else { return XCTFail("Loopback listeners did not start") }
        server.redirect = denied.origin.absoluteString + "/forbidden"
        var reports: [String] = []
        let recorder = NativeAppService("fixture") { .init(call: { method, value in
            switch method {
            case "config": return ["base": server.origin.absoluteString, "other": denied.origin.absoluteString]
            case "report": reports.append(try XCTUnwrap(value as? String)); return NSNull()
            default: throw NativeServiceError(method)
            }
        }) }
        let bundle = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("dist/http-client.js")
        let view = try EffectAppKitView(script: String(contentsOf: bundle), services: [.http(allowedOrigins: [server.origin]), recorder]); defer { view.close() }
        let deadline = ContinuousClock.now + .seconds(8)
        while !(reports.contains("done") && server.cancelled.count == 2) && !reports.contains(where: { $0.hasPrefix("failed:") }) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(reports, ["globals:undefined:undefined:undefined", "get:First:7", "put:201:Café 📝", "conflict:409:changed:StatusCodeError",
            "bad-json:DecodeError", "bytes:0,128,255", #"form:[["x","a b"],["x","é&"],["empty",""]]"#, "bad-form:DecodeError",
            "redirect:302:true", "denied:TransportError", "reserved:TransportError", "relative:InvalidUrlError",
            "unsupported:EncodeError", "stream:true", "done"])
        XCTAssertEqual(denied.targets, []); XCTAssertFalse(server.targets.contains("/forbidden"))
        XCTAssertEqual(server.cancelled, ["/stream", "/abandon"], "Cancelling a reader or closing its request scope must release the connection while the view is alive")
    }
}
