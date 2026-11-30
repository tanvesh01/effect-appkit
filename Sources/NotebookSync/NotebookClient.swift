import Foundation
import Observation

@MainActor @Observable
public final class NotebookClient {
    public private(set) var snapshot: TripSnapshot?
    public var isConnected: Bool { !connectedStreams.isEmpty }
    public var errorMessage: String? { connectionError ?? editError }

    private var connectedStreams: Set<UUID> = []
    private var connectionError: String?
    private var editError: String?
    @ObservationIgnored private var connectionGeneration: UInt = 0
    @ObservationIgnored private var lastWrite: Task<Void, Never>?
    private let tripURL: URL
    private static let notSent = "This change wasn’t sent. Try again when the notebook reconnects."

    public init(baseURL: URL = URL(string: "http://127.0.0.1:47831")!) {
        tripURL = baseURL.appending(component: "trip")
    }

    public func run() async {
        let id = UUID()
        let url = tripURL.appending(component: "stream")
        // A healthy stream can be idle for hours when nobody edits the trip.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 86_400)
        request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        while !Task.isCancelled {
            do {
                try await readStream(request, id: id)
                throw URLError(.networkConnectionLost)
            } catch {
                if connectedStreams.remove(id) != nil && !isConnected { connectionGeneration &+= 1 }
                guard !Task.isCancelled else { return }
                if !isConnected { connectionError = "Notebook disconnected. Reconnecting… \(error.localizedDescription)" }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    private nonisolated func readStream(_ request: URLRequest, id: UUID) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let task = bytes.task
        defer { task.cancel() }
        try Self.check(response)
        try await withTaskCancellationHandler {
            let decoder = JSONDecoder()
            var line = Data()
            var first = true
            for try await byte in bytes {
                if byte == 0x0A {
                    try Task.checkCancellation()
                    let next = try decoder.decode(TripSnapshot.self, from: line)
                    await receive(next, stream: first ? id : nil)
                    first = false
                    line.removeAll(keepingCapacity: true)
                } else {
                    line.append(byte)
                }
            }
        } onCancel: { task.cancel() }
    }

    private func receive(_ next: TripSnapshot, stream: UUID? = nil) {
        if let stream {
            connectedStreams.insert(stream)
            connectionError = nil
        }
        if let snapshot, snapshot.revision >= next.revision { return }
        snapshot = next
    }

    public func setDone(_ id: String, done: Bool) {
        send("PUT", to: tripURL.appending(component: "tasks").appending(component: id), body: ["done": done])
    }

    public func addTask(_ title: String) {
        send("POST", to: tripURL.appending(component: "tasks"), body: ["id": UUID().uuidString, "title": title])
    }

    private func send(_ method: String, to url: URL, body: some Encodable) {
        guard isConnected else { editError = Self.notSent; return }
        editError = nil
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do { request.httpBody = try JSONEncoder().encode(body) } catch { editError = error.localizedDescription; return }

        let previous = lastWrite
        let generation = connectionGeneration
        lastWrite = Task {
            await previous?.value
            guard isConnected, generation == connectionGeneration else { editError = Self.notSent; return }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                try Self.check(response)
                receive(try JSONDecoder().decode(TripSnapshot.self, from: data))
            } catch {
                editError = "Couldn’t confirm the change: \(error.localizedDescription)"
            }
        }
    }

    private nonisolated static func check(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(response.statusCode) else {
            throw NSError(domain: NSURLErrorDomain, code: URLError.badServerResponse.rawValue, userInfo: [
                NSLocalizedDescriptionKey: "Server returned HTTP \(response.statusCode) (\(HTTPURLResponse.localizedString(forStatusCode: response.statusCode)))."
            ])
        }
    }
}
