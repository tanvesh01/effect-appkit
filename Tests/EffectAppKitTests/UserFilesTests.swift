import AppKit
@testable import EffectAppKit
import XCTest

final class UserFilesTests: XCTestCase {
    @MainActor private func pull(_ token: String, from endpoint: NativeAppService.Endpoint) async throws -> Data {
        let finished = expectation(description: "Finish one bounded read")
        var bytes: Data?
        _ = try endpoint.listen("next", token) { event in
            switch event {
            case .value(let value): bytes = (value as? String).flatMap { Data(base64Encoded: $0) }
            case .end: finished.fulfill()
            case .failure(let message): XCTFail(message); finished.fulfill()
            }
        }
        await fulfillment(of: [finished], timeout: 2)
        return try XCTUnwrap(bytes)
    }

    @MainActor func testDropGrantsOnlyTheOpenedFileOnItsSurfaceAndReadsBoundedChunks() async throws {
        let endpoint = try NativeAppService.userFiles(window: { nil }).install()
        let other = try NativeAppService.userFiles(window: { nil }).install()
        defer { endpoint.close(); other.close() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var original = Data(repeating: 0x61, count: 64 * 1024)
        original.append(contentsOf: [0x0A, 0x62])
        try original.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        XCTAssertTrue(board.writeObjects([url as NSURL]))
        let area = WorkspaceInputArea(frame: .zero)
        var grant: [String: String]?
        area.emit = { name, payload in XCTAssertEqual(name, "fileDrop"); grant = payload as? [String: String] }
        area.events = ["fileDrop"]
        XCTAssertFalse(area.acceptDrop(board))
        area.userFiles = endpoint.userFiles
        XCTAssertTrue(area.acceptDrop(board))
        XCTAssertEqual(Set(try XCTUnwrap(grant).keys), ["name", "token"])
        XCTAssertEqual(grant?["name"], url.lastPathComponent)
        let token = try XCTUnwrap(grant?["token"])
        XCTAssertThrowsError(try other.listen("next", token) { _ in })
        XCTAssertThrowsError(try endpoint.listen("next", url.path) { _ in })
        XCTAssertThrowsError(try endpoint.call("grant", url.path))

        // Replacing the pathname must not change what the user authorized.
        try Data("replacement".utf8).write(to: url, options: .atomic)
        let first = try await pull(token, from: endpoint)
        let second = try await pull(token, from: endpoint)
        let eof = try await pull(token, from: endpoint)
        XCTAssertEqual(first.count, 64 * 1024)
        XCTAssertEqual(first + second, original)
        XCTAssertTrue(eof.isEmpty)
        XCTAssertThrowsError(try endpoint.listen("next", token) { _ in })
    }

    @MainActor func testInterruptReleaseAndTeardownRevokeAccess() throws {
        let endpoint = try NativeAppService.userFiles(window: { nil }).install()
        let files = try XCTUnwrap(endpoint.userFiles)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("one\ntwo\nthree".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertThrowsError(try files.grant(url.deletingLastPathComponent()))
        XCTAssertThrowsError(try endpoint.listen("pick", NSNull()) { _ in }) // Never fall back to an unrelated key window.
        let cancelled = try XCTUnwrap(files.grant(url)["token"])
        let stop = try endpoint.listen("next", cancelled) { if case .value = $0 { XCTFail("Delivered a cancelled read") } }
        stop()
        XCTAssertThrowsError(try endpoint.listen("next", cancelled) { _ in })
        let released = try XCTUnwrap(files.grant(url)["token"])
        _ = try endpoint.call("release", released)
        _ = try endpoint.call("release", released)
        XCTAssertThrowsError(try endpoint.listen("next", released) { _ in })
        let last = try XCTUnwrap(files.grant(url)["token"])
        endpoint.close()
        XCTAssertThrowsError(try endpoint.listen("next", last) { _ in })
        XCTAssertThrowsError(try files.grant(url))
    }
}
