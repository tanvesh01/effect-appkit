import Foundation

/// One navigation history per window. Forward open-URL events and target native menu items
/// at this object; the adapter does not replace the application's delegate or menus.
@MainActor
public final class AppKitNavigation: NSObject {
    private struct Entry {
        let url: String
        let state: Any
        var json: [String: Any] { ["url": url, "state": state] }
    }
    private var entries: [Entry]
    private var index = 0
    private var listener: NativeAppService.Emit?
    private let scheme: String, host: String
    private let load: ((String) throws -> Void)?
    public var currentURL: String { entries[index].url }
    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index + 1 < entries.count }

    public init(initialPath: String = "/", scheme: String, host: String, load: ((String) throws -> Void)? = nil) {
        self.entries = [Entry(url: initialPath, state: NSNull())]
        self.scheme = scheme.lowercased(); self.host = host.lowercased(); self.load = load
    }

    @discardableResult public func open(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme, components.host?.lowercased() == host,
              components.user == nil, components.password == nil, components.port == nil else { return false }
        let path = (components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath)
            + (components.percentEncodedQuery.map { "?" + $0 } ?? "") + (components.percentEncodedFragment.map { "#" + $0 } ?? "")
        if let listener { listener(.value(["kind": "open", "url": path])) }
        else { entries = [Entry(url: path, state: NSNull())]; index = 0 }
        return true
    }

    @objc public func goBack(_ sender: Any?) { go(-1) }
    @objc public func goForward(_ sender: Any?) { go(1) }
    private func go(_ delta: Int) {
        guard delta != 0, delta >= -index, delta < entries.count - index else { return }
        index += delta
        listener?(.value(["kind": "pop", "entry": entries[index].json]))
    }

    public func service() -> NativeAppService {
        NativeAppService("history") { [self] in
            NativeAppService.Endpoint(call: { [self] method, input in
                switch method {
                case "current": return entries[index].json
                case "push", "replace":
                    guard let args = input as? [String: Any], let url = args["url"] as? String else { throw NativeServiceError("Expected route entry") }
                    let entry = Entry(url: url, state: args["state"] ?? NSNull())
                    if method == "replace" { entries[index] = entry }
                    else { entries.removeSubrange((index + 1)...); entries.append(entry); index += 1 }
                case "go":
                    guard let delta = input as? Int else { throw NativeServiceError("Expected a route delta") }; go(delta)
                case "load":
                    guard let href = input as? String, let load else { throw NativeServiceError("No native full-load handler installed") }
                    try load(href)
                default: throw NativeServiceError("Unknown history method: \(method)")
                }
                return NSNull()
            }, listen: { [self] method, _, emit in
                guard method == "changes", listener == nil else { throw NativeServiceError("Expected one router per native window history") }
                listener = emit
                return { self.listener = nil }
            })
        }
    }
}
