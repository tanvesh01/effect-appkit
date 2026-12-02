import Foundation
import JavaScriptCore

/// An opt-in network capability for a trusted bundle. Keep one configuration per surface source.
/// Only plain relative path segments under `baseURL` can be addressed. No redirects, cookies,
/// credentials or custom headers. The optional projection receives application-validated UTF-8 JSON.
/// Throw from `onCommit` to report a local projection failure without closing the HTTP connection.
@MainActor
public final class EffectHTTPTransport {
    let baseURL: URL
    let onCommit: (@MainActor (Data) throws -> Void)?

    public init(baseURL: URL, onCommit: (@MainActor (Data) throws -> Void)? = nil) {
        self.baseURL = baseURL
        self.onCommit = onCommit
    }

    func request(method: String, path: String, body: String, stream: Bool) throws -> URLRequest {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")
        guard ["http", "https"].contains(baseURL.scheme?.lowercased() ?? ""), baseURL.host?.isEmpty == false,
              baseURL.user == nil, baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil,
              !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.unicodeScalars.allSatisfy(allowed.contains) }),
              ["GET", "POST", "PUT"].contains(method), !stream || method == "GET", method != "GET" || body.isEmpty
        else { throw URLError(.badURL) }
        let url = parts.reduce(baseURL) { $0.appendingPathComponent(String($1)) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: stream ? 86_400 : 10)
        request.httpMethod = method
        request.setValue(stream ? "application/x-ndjson" : "application/json", forHTTPHeaderField: "Accept")
        if !body.isEmpty {
            request.httpBody = Data(body.utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

private final class AnonymousHTTP: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

@MainActor
final class SurfaceHTTP {
    private let config: EffectHTTPTransport
    private let session: URLSession
    private var nextID = 0
    private var active: [Int: (task: Task<Void, Never>, callback: JSValue)] = [:]
    private var closed = false

    init(_ config: EffectHTTPTransport) {
        self.config = config
        let options = URLSessionConfiguration.ephemeral
        options.httpCookieStorage = nil
        options.httpShouldSetCookies = false
        options.urlCredentialStorage = nil
        options.urlCache = nil
        session = URLSession(configuration: options, delegate: AnonymousHTTP(), delegateQueue: nil)
    }

    func install(_ bind: (String, Any) -> Void) {
        bind("__suHTTPStart", { [weak self] (method: String, path: String, body: String, stream: Bool, callback: JSValue) -> Int in
            guard let self, !self.closed else { callback.call(withArguments: ["error", "Surface closed"]); return 0 }
            do {
                let request = try self.config.request(method: method, path: path, body: body, stream: stream)
                return self.start(request, stream: stream, callback: callback)
            } catch { callback.call(withArguments: ["error", error.localizedDescription]); return 0 }
        } as @convention(block) (String, String, String, Bool, JSValue) -> Int)
        bind("__suHTTPStop", { [weak self] (id: Int) in self?.active.removeValue(forKey: id)?.task.cancel() }
             as @convention(block) (Int) -> Void)
        if config.onCommit != nil {
            bind("__suHTTPCommit", { [weak self] (json: String) -> String? in
                guard let self, !self.closed else { return "Surface closed" }
                do { try self.config.onCommit?(Data(json.utf8)); return nil }
                catch { return error.localizedDescription }
            } as @convention(block) (String) -> String?)
        }
    }

    private func start(_ request: URLRequest, stream: Bool, callback: JSValue) -> Int {
        nextID += 1
        let id = nextID
        let task = Task<Void, Never> { [weak self, session] in
            do {
                let result = try await Self.read(session, request, stream: stream) { [weak self] line in
                    self?.active[id]?.callback.call(withArguments: ["line", line])
                }
                self?.active.removeValue(forKey: id)?.callback.call(withArguments: ["end", result])
            } catch {
                self?.active.removeValue(forKey: id)?.callback.call(withArguments: ["error", error.localizedDescription])
            }
        }
        active[id] = (task, callback)
        return id
    }

    // Frame bytes off the main actor; only complete UTF-8 records cross into JavaScriptCore.
    nonisolated static func read(_ session: URLSession, _ request: URLRequest, stream: Bool,
                                 line: @escaping @MainActor @Sendable (String) -> Void) async throws -> String {
        let (bytes, response) = try await session.bytes(for: request)
        let task = bytes.task
        defer { task.cancel() }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: NSURLErrorDomain, code: URLError.badServerResponse.rawValue,
                          userInfo: [NSLocalizedDescriptionKey: "Server returned HTTP \(http.statusCode)."])
        }
        return try await withTaskCancellationHandler {
            var buffer = Data()
            for try await byte in bytes {
                if stream && byte == 10 {
                    guard let record = String(data: buffer, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
                    try Task.checkCancellation()
                    await line(record)
                    buffer.removeAll(keepingCapacity: true)
                } else {
                    guard buffer.count < 4 * 1024 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
                    buffer.append(byte)
                }
            }
            guard (!stream || buffer.isEmpty), let text = String(data: buffer, encoding: .utf8) else {
                throw URLError(.cannotDecodeContentData)
            }
            return text
        } onCancel: { task.cancel() }
    }

    func close() {
        closed = true
        let remaining = active
        active.removeAll()
        session.invalidateAndCancel()
        for operation in remaining.values {
            operation.task.cancel()
            operation.callback.call(withArguments: ["error", "Surface closed"])
        }
    }
}
