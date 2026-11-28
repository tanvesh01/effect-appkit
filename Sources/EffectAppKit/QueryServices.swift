import AppKit
import Network

extension NativeAppService {
    /// A private namespace of string values in the app's defaults. No access to unrelated preferences.
    public static func keyValueStore(namespace: String, defaults: UserDefaults = .standard) -> NativeAppService {
        NativeAppService("kvs") {
            guard !namespace.isEmpty else { throw NativeServiceError("Expected a key-value namespace") }
            let prefix = "effect-appkit.kvs." + Data(namespace.utf8).base64EncodedString() + ":"
            func keys() -> [String] { defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) } }
            return Endpoint(call: { method, input in
                switch method {
                case "keys": return keys().map { String($0.dropFirst(prefix.count)) }
                case "clear": for key in keys() { defaults.removeObject(forKey: key) }
                case "get", "remove", "set":
                    guard let args = input as? [String: String], let key = args["key"] else { throw NativeServiceError("Expected a string key") }
                    if method == "get" { return defaults.string(forKey: prefix + key) as Any? ?? NSNull() }
                    if method == "remove" { defaults.removeObject(forKey: prefix + key) }
                    else {
                        guard let value = args["value"] else { throw NativeServiceError("Expected a string value") }
                        defaults.set(value, forKey: prefix + key)
                    }
                default: throw NativeServiceError("Unknown kvs method: \(method)")
                }
                return NSNull()
            })
        }
    }

    /// Foreground activity, not merely having an NSWindow allocated.
    public static func visibility() -> NativeAppService {
        NativeAppService("visibility") {
            Endpoint(listen: { method, _, emit in
                guard method == "changes" else { throw NativeServiceError("Unknown visibility stream: \(method)") }
                let app = NSApplication.shared, center = NotificationCenter.default
                let names = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                             NSApplication.didHideNotification, NSApplication.didUnhideNotification]
                let tokens = names.map { name in
                    center.addObserver(forName: name, object: app, queue: .main) { _ in
                        MainActor.assumeIsolated { emit(.value(app.isActive && !app.isHidden)) }
                    }
                }
                emit(.value(app.isActive && !app.isHidden))
                return { for token in tokens { center.removeObserver(token) } }
            })
        }
    }
}

/// Query connectivity is a satisfied network path *and* the application's online policy.
/// This signal does not assert reachability of a particular server or itself prevent HTTP.
@MainActor
public final class AppKitConnectivity {
    public var networkEnabled: Bool { didSet { if networkEnabled != oldValue { for refresh in Array(listeners.values) { refresh() } } } }
    private var listeners: [UUID: () -> Void] = [:]
    public init(networkEnabled: Bool = true) { self.networkEnabled = networkEnabled }

    public func service() -> NativeAppService {
        NativeAppService("connectivity") { [self] in
            NativeAppService.Endpoint(listen: { [self] method, _, emit in
                guard method == "changes" else { throw NativeServiceError("Unknown connectivity stream: \(method)") }
                let monitor = NWPathMonitor(), id = UUID()
                var satisfied = monitor.currentPath.status == .satisfied
                let refresh = { emit(.value(self.networkEnabled && satisfied)) }
                listeners[id] = refresh
                monitor.pathUpdateHandler = { path in
                    MainActor.assumeIsolated { satisfied = path.status == .satisfied; refresh() }
                }
                monitor.start(queue: .main)
                refresh()
                return { self.listeners.removeValue(forKey: id); monitor.cancel() }
            })
        }
    }
}
