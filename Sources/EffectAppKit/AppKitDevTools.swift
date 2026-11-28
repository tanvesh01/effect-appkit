#if DEBUG
import Foundation
import JavaScriptCore

/// Transport for one surface. JavaScript owns the upstream protocol; it cannot choose a URL.
@MainActor
final class AppKitDevTools {
    private let dispatch: Bool
    private let port: UInt16
    private var session: URLSession?
    private var log: Channel?
    private var control: Channel?
    private var onControl: JSValue?
    private var onControlOpen: JSValue?

    init?() {
        let env = ProcessInfo.processInfo.environment
        switch env["EFFECT_APPKIT_DEVTOOLS"] {
        case "inspect": dispatch = false
        case "dispatch": dispatch = true
        default: return nil
        }
        guard let port = UInt16(env["EFFECT_APPKIT_DEVTOOLS_PORT"] ?? "4774"), port > 0 else { return nil }
        self.port = port
    }

    func install(_ bind: (String, Any) -> Void) {
        bind("__akDevToolsDispatch", dispatch)
        bind("__akDevToolsConnect", { [weak self] (receive: JSValue, opened: JSValue) in
            self?.connect(receive: receive, opened: opened)
        } as @convention(block) (JSValue, JSValue) -> Void)
        bind("__akDevToolsSend", { [weak self] (name: String, text: String) in
            guard let self else { return }
            switch name {
            case "log": self.enqueue(text, on: self.log)
            case "control": self.enqueue(text, on: self.control)
            default: break
            }
        } as @convention(block) (String, String) -> Void)
        bind("__akDevToolsClose", { [weak self] in self?.close() } as @convention(block) () -> Void)
    }

    private func connect(receive: JSValue, opened: JSValue) {
        close()
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:] // Never use the system's HTTP/SOCKS proxy.
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let delegate = Delegate()
        delegate.owner = self
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: .main)
        self.session = session
        let base = URL(string: "ws://127.0.0.1:\(port)")!
        func open(_ path: String) -> Channel {
            let task = session.webSocketTask(with: base.appendingPathComponent(path))
            task.maximumMessageSize = Channel.byteLimit
            task.resume()
            return Channel(task)
        }
        log = open("log")
        if dispatch {
            onControl = receive
            onControlOpen = opened
            control = open("control")
        }
    }

    func close() {
        log = nil
        control = nil
        onControl = nil
        onControlOpen = nil
        session?.invalidateAndCancel()
        session = nil
    }

    deinit { session?.invalidateAndCancel() }

    private final class Channel {
        static let byteLimit = 1024 * 1024
        let task: URLSessionWebSocketTask
        var pending: [String] = []
        var bytes = 0
        var open = false
        var writing = false
        init(_ task: URLSessionWebSocketTask) { self.task = task }
    }

    private func channel(for task: URLSessionTask) -> Channel? {
        if log?.task === task { return log }
        if control?.task === task { return control }
        return nil
    }

    private func enqueue(_ text: String, on channel: Channel?) {
        guard let channel else { return }
        let bytes = text.utf8.count
        // Disconnect rather than silently create holes in the timeline. The app keeps running.
        guard channel.pending.count < 1024, bytes <= Channel.byteLimit - channel.bytes else { return close() }
        channel.bytes += bytes
        channel.pending.append(text)
        flush(channel)
    }

    private func flush(_ channel: Channel) {
        guard channel.open, !channel.writing, !channel.pending.isEmpty else { return }
        channel.writing = true
        Task { @MainActor [weak self, weak channel] in
            // At most one bounded batch in flight and one accumulating per socket.
            var batch: [String] = []
            while let channel, !channel.pending.isEmpty {
                swap(&batch, &channel.pending)
                channel.bytes = 0
                do {
                    for text in batch {
                        guard self?.channel(for: channel.task) === channel else { return }
                        try await channel.task.send(.string(text))
                    }
                } catch {
                    self?.ended(channel.task)
                    return
                }
                batch.removeAll(keepingCapacity: true)
            }
            channel?.writing = false
        }
    }

    private func opened(_ task: URLSessionWebSocketTask) {
        guard let channel = channel(for: task) else { return }
        channel.open = true
        flush(channel)
        if channel === control {
            let opened = onControlOpen
            onControlOpen = nil
            opened?.call(withArguments: [])
        }
        Task { @MainActor [weak self] in
            do {
                while self?.channel(for: task) != nil {
                    let frame = try await task.receive()
                    guard let self, self.channel(for: task) != nil else { return }
                    // /log is write-only. Only the separately opted-in control socket can call JS.
                    guard self.control?.task === task else { return self.close() }
                    let text: String?
                    switch frame {
                    case .string(let value): text = value
                    case .data(let data): text = String(data: data, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    guard let text else { return self.close() }
                    self.onControl?.call(withArguments: [text])
                }
            } catch { self?.ended(task) }
        }
    }

    private func ended(_ task: URLSessionTask) {
        if channel(for: task) != nil { close() }
    }

    // URLSession retains its delegate until invalidation. Keep the surface and its JSValues out
    // of that retain cycle; all session delegate callbacks use the main operation queue.
    private final class Delegate: NSObject, URLSessionWebSocketDelegate {
        @MainActor weak var owner: AppKitDevTools?

        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                        didOpenWithProtocol protocol: String?) {
            MainActor.assumeIsolated { owner?.opened(webSocketTask) }
        }

        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
            MainActor.assumeIsolated { owner?.ended(webSocketTask) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            MainActor.assumeIsolated { owner?.ended(task) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
#endif
