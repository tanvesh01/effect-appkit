#if DEBUG
import AppKit
import WebKit
import JavaScriptCore

/// Transport for one surface. JavaScript owns the upstream protocol; it cannot choose a URL.
@MainActor
final class AppKitDevTools: NSObject, NSWindowDelegate, WKNavigationDelegate {
    let dispatch: Bool
    private let port: UInt16
    private var session: URLSession?
    private var log: Channel?
    private var control: Channel?
    private var onControl: JSValue?
    private var onOpen: JSValue?
    private var onLoss: JSValue?
    private var generation = 0
    private var retry: Task<Void, Never>?
    private var delayMilliseconds = 200
    private var warned = false
    var picker: AppKitPicker?
    private(set) var inspectedSession: String?
    private(set) var inspectLookup: JSValue?
    private(set) var inspectViews: JSValue?
    private var viewer: NSWindow?
    private weak var loadingPanel: WKWebView?
    private weak var launcher: NSButton?

    init?(environment env: [String: String] = ProcessInfo.processInfo.environment) {
        switch env["EFFECT_APPKIT_DEVTOOLS"] {
        case "inspect": dispatch = false
        case "dispatch": dispatch = true
        default: return nil
        }
        guard let port = UInt16(env["EFFECT_APPKIT_DEVTOOLS_PORT"] ?? "4774"), port > 0 else { return nil }
        self.port = port
    }

    func addLauncher(to surface: NSView) {
        let button = NSButton(title: "Open Effect UI DevTools", target: self, action: #selector(openViewer))
        button.isEnabled = inspectedSession != nil
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: surface.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            button.bottomAnchor.constraint(equalTo: surface.safeAreaLayoutGuide.bottomAnchor, constant: -6)
        ])
        launcher = button
    }

    @objc private func openViewer() {
        if let viewer {
            if viewer.isMiniaturized { viewer.deminiaturize(nil) }
            viewer.makeKeyAndOrderFront(nil)
            return
        }
        guard let id = inspectedSession,
              let file = Bundle.module.url(forResource: "AppKitDevTools", withExtension: "html"),
              let html = try? String(contentsOf: file, encoding: .utf8) else {
            NSLog("EffectAppKit: DevTools panel resource or mounted session unavailable")
            return
        }
        let config = WKWebViewConfiguration()
        let messages = PanelMessages()
        messages.owner = self
        config.userContentController.add(messages, name: "appKit")
        let literal = String(decoding: try! JSONEncoder().encode(id), as: UTF8.self)
        config.userContentController.addUserScript(WKUserScript(source: "window.appKitSession = \(literal)",
                                                               injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.websiteDataStore = .nonPersistent()
        let web = PanelWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 540),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: true)
        window.title = "Effect UI DevTools — 127.0.0.1:\(port)"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = web
        window.center()
        if let source = launcher?.window, let screen = source.screen {
            let right = source.frame.maxX + 8
            let left = source.frame.minX - window.frame.width - 8
            if right + window.frame.width <= screen.visibleFrame.maxX || left >= screen.visibleFrame.minX {
                let x = right + window.frame.width <= screen.visibleFrame.maxX ? right : left
                window.setFrameTopLeftPoint(NSPoint(x: x, y: min(screen.visibleFrame.maxY, max(source.frame.maxY, screen.visibleFrame.minY + window.frame.height))))
            }
        }
        viewer = window
        loadingPanel = web
        web.loadHTMLString(html, baseURL: URL(string: "http://127.0.0.1:\(port)/"))
        window.makeKeyAndOrderFront(nil)
    }

    private final class PanelWebView: WKWebView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private final class PanelMessages: NSObject, WKScriptMessageHandler {
        weak var owner: AppKitDevTools?
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let owner, let web = owner.viewer?.contentView as? WKWebView,
                  message.webView === web, let body = message.body as? [String: Any] else { return }
            switch body["action"] as? String {
            case "begin": owner.picker?.beginPicking()
            case "end": owner.picker?.endPicking()
            case "highlight":
                if let session = body["session"] as? String, session == owner.inspectedSession {
                    owner.picker?.highlight(session: session, instance: body["instance"] as? Int)
                }
            default: break
            }
        }
    }

    // The native message handler belongs only to the bundled document, never a navigated page.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let initial = loadingPanel === webView && action.targetFrame?.isMainFrame == true && action.navigationType == .other
        if initial { loadingPanel = nil }
        decisionHandler(initial ? .allow : .cancel)
    }

    func finishPick(_ pick: AppKitPick?) {
        guard let window = viewer, let web = window.contentView as? WKWebView else { return }
        let value: Any
        if let pick {
            var details: [String: Any] = ["session": pick.session, "instance": pick.instance, "path": pick.path,
                                          "component": pick.component, "tag": pick.tag]
            if let control = pick.control {
                var fields: [String: Any] = ["role": control.role, "label": control.label, "enabled": control.enabled]
                fields["value"] = control.value
                details["control"] = fields
            }
            value = details
        } else {
            value = NSNull()
        }
        Task {
            do { _ = try await web.callAsyncJavaScript("window.appKitPicked(pick)", arguments: ["pick": value], in: nil, contentWorld: .page) }
            catch { NSLog("EffectAppKit: picker handoff failed: %@", error.localizedDescription) }
        }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === viewer else { return }
        picker?.endPicking()
        loadingPanel = nil
        viewer = nil
    }

    private func detachSession() {
        inspectedSession = nil
        inspectLookup = nil
        inspectViews = nil
        launcher?.isEnabled = false
        viewer?.close()
        picker?.endPicking()
    }

    func tearDown() {
        detachSession()
        picker?.close()
        picker = nil
        launcher?.removeFromSuperview()
        close()
    }

    func install(_ bind: (String, Any) -> Void) {
        bind("__akInspectInstall", { [weak self] (session: String, lookup: JSValue, views: JSValue) in
            guard let self else { return }
            if self.inspectedSession != session { self.detachSession() }
            self.inspectedSession = session
            self.inspectLookup = lookup
            self.inspectViews = views
            self.launcher?.isEnabled = true
        } as @convention(block) (String, JSValue, JSValue) -> Void)
        bind("__akDevToolsVersion", 2)
        bind("__akDevToolsDispatch", dispatch)
        bind("__akDevToolsConnect", { [weak self] (receive: JSValue, opened: JSValue, lost: JSValue) in
            self?.connect(receive: receive, opened: opened, lost: lost)
        } as @convention(block) (JSValue, JSValue, JSValue) -> Void)
        bind("__akDevToolsSend", { [weak self] (name: String, text: String, generation: Int) in
            guard let self, self.generation == generation, self.ready else { return }
            switch name {
            case "log": self.enqueue(text, on: self.log)
            case "control": self.enqueue(text, on: self.control)
            default: break
            }
        } as @convention(block) (String, String, Int) -> Void)
        bind("__akDevToolsClose", { [weak self] in
            self?.detachSession()
            self?.close()
        } as @convention(block) () -> Void)
    }

    private var ready: Bool { log?.open == true && (!dispatch || control?.open == true) }

    private func connect(receive: JSValue, opened: JSValue, lost: JSValue) {
        close()
        onControl = dispatch ? receive : nil
        onOpen = opened
        onLoss = lost
        openPair()
    }

    private func openPair() {
        generation += 1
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
        if dispatch { control = open("control") }
    }

    func close() {
        retry?.cancel()
        retry = nil
        onControl = nil
        onOpen = nil
        onLoss = nil
        delayMilliseconds = 200
        warned = false
        discardPair()
    }

    private func discardPair() {
        log = nil
        control = nil
        session?.invalidateAndCancel()
        session = nil
    }

    deinit {
        retry?.cancel()
        session?.invalidateAndCancel()
        if let viewer { Task { @MainActor in viewer.close() } }
    }

    private final class Channel {
        static let byteLimit = 1024 * 1024
        let task: URLSessionWebSocketTask
        var pending: [String] = []
        // Includes the batch currently being written.
        var frames = 0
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
        guard channel.frames < 1024, bytes <= Channel.byteLimit - channel.bytes else {
            return lost("send queue limit reached")
        }
        channel.frames += 1
        channel.bytes += bytes
        channel.pending.append(text)
        flush(channel)
    }

    private func flush(_ channel: Channel) {
        guard channel.open, !channel.writing, !channel.pending.isEmpty else { return }
        channel.writing = true
        Task { @MainActor [weak self, weak channel] in
            // Swapping avoids shifting the array for every send and keeps writes ordered.
            var batch: [String] = []
            while let channel, !channel.pending.isEmpty {
                swap(&batch, &channel.pending)
                let batchBytes = channel.bytes
                do {
                    for text in batch {
                        guard self?.channel(for: channel.task) === channel else { return }
                        try await channel.task.send(.string(text))
                    }
                    // Account for the entire retained batch until its storage is cleared.
                    channel.frames -= batch.count
                    channel.bytes -= batchBytes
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
        guard ready, let log else { return }
        delayMilliseconds = 200
        if warned { NSLog("EffectAppKit DevTools: reconnected (generation %d); sending retained log history", generation) }
        warned = false
        readFrames(log.task)
        if let control { readFrames(control.task) }
        // JS sends a fresh log Hello and control State before live traffic for this pair.
        onOpen?.call(withArguments: [generation])
    }

    private func readFrames(_ task: URLSessionWebSocketTask) {
        Task { @MainActor [weak self] in
            do {
                while self?.channel(for: task) != nil {
                    let frame = try await task.receive()
                    guard let self, self.channel(for: task) != nil else { return }
                    // /log is write-only. Only the separately opted-in control socket can call JS.
                    guard self.control?.task === task else { return self.lost("unexpected /log input") }
                    let text: String?
                    switch frame {
                    case .string(let value): text = value
                    case .data(let data): text = String(data: data, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    guard let text else { return self.lost("invalid /control text") }
                    self.onControl?.call(withArguments: [text, self.generation])
                }
            } catch { self?.ended(task) }
        }
    }

    private func ended(_ task: URLSessionTask) {
        if channel(for: task) != nil { lost("socket disconnected") }
    }

    private func lost(_ reason: String) {
        let outstanding = (log?.frames ?? 0) + (control?.frames ?? 0)
        discardPair() // Invalidate both channels and their outstanding sends before notifying JS.
        if !warned {
            NSLog("EffectAppKit DevTools: %@ (%d outstanding frame(s)); retrying", reason, outstanding)
            warned = true
        }
        let delay = delayMilliseconds
        delayMilliseconds = min(delay * 2, 10_000)
        retry = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.retry = nil
            self.openPair()
        }
        onLoss?.call(withArguments: [generation])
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
