import Foundation

private struct HTTPOrigin: Hashable {
    let scheme: String, host: String, port: Int
    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host?.lowercased(), !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        self.scheme = scheme; self.host = host; port = url.port ?? (scheme == "https" ? 443 : 80)
    }
}

private final class ResponseDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    @MainActor private var sinks: [Int: NativeAppService.Emit] = [:]

    @MainActor func start(_ task: URLSessionDataTask, emit: @escaping NativeAppService.Emit) -> NativeAppService.Cancel {
        sinks[task.taskIdentifier] = emit
        task.resume()
        return { if self.sinks.removeValue(forKey: task.taskIdentifier) != nil { task.cancel() } }
    }
    // The session's delegate queue is OperationQueue.main. Preserve callback ordering.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let response = response as? HTTPURLResponse else { completionHandler(.cancel); return }
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields { if let name = key as? String { headers[name.lowercased()] = String(describing: value) } }
        MainActor.assumeIsolated { sinks[dataTask.taskIdentifier]?(.value(["kind": "response", "status": response.statusCode, "headers": headers])) }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        MainActor.assumeIsolated { sinks[dataTask.taskIdentifier]?(.value(["kind": "data", "base64": data.base64EncodedString()])) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated { sinks.removeValue(forKey: task.taskIdentifier)?(error.map { .failure($0.localizedDescription) } ?? .end) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil) // Return the 3xx; never follow a redirect under the original grant.
    }
}

extension NativeAppService {
    public static func http(allowedOrigins: [URL]) -> NativeAppService {
        NativeAppService("http") {
            let origins = try Set(allowedOrigins.map { url in
                guard let origin = HTTPOrigin(url), ["", "/"].contains(url.path), url.query == nil, url.fragment == nil else {
                    throw NativeServiceError("HTTP grants must be http(s) origins without credentials, path, query or fragment")
                }; return origin
            })
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil; config.urlCredentialStorage = nil; config.httpCookieStorage = nil
            let delegate = ResponseDelegate()
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: .main)
            return Endpoint(listen: { method, input, emit in
                guard method == "request", let args = input as? [String: Any], let href = args["url"] as? String,
                      let url = URL(string: href), let origin = HTTPOrigin(url), origins.contains(origin) else {
                    throw NativeServiceError("HTTP origin not granted")
                }
                var request = URLRequest(url: url)
                let verb = args["method"] as? String ?? "GET"
                guard ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"].contains(verb) else { throw NativeServiceError("Invalid HTTP method") }
                request.httpMethod = verb
                if let headers = args["headers"] {
                    guard let headers = headers as? [String: String] else { throw NativeServiceError("Expected string HTTP headers") }
                    for (name, value) in headers {
                        let forbidden = ["host", "content-length", "connection", "transfer-encoding", "proxy-authorization", "proxy-connection"]
                        guard !forbidden.contains(name.lowercased()), !name.isEmpty,
                              name.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || "!#$%&'*+-.^_`|~".utf8.contains($0) }),
                              !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { throw NativeServiceError("Invalid or reserved HTTP header") }
                        request.setValue(value, forHTTPHeaderField: name)
                    }
                }
                if let encoded = args["body"] {
                    guard let encoded = encoded as? String, let data = Data(base64Encoded: encoded) else { throw NativeServiceError("Expected base64 HTTP body") }
                    request.httpBody = data
                }
                return delegate.start(session.dataTask(with: request), emit: emit)
            }, close: { session.invalidateAndCancel() })
        }
    }
}
