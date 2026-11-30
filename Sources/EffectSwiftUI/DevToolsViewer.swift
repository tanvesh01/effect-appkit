#if DEBUG
import SwiftUI
import WebKit

struct DevToolsViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Effect UI DevTools").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(8)
            Divider()
            if let failure {
                VStack {
                    Text("Could not open \(url.absoluteString)")
                    Text(verbatim: failure).foregroundStyle(.secondary)
                    Button("Retry") { self.failure = nil }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DevToolsPage(url: url) { failure = $0 }
            }
        }
        #if os(macOS)
        .frame(minWidth: 600, minHeight: 400)
        #else
        .presentationCompactAdaptation(.sheet)
        #endif
    }
}

#if os(macOS)
private typealias PageRepresentable = NSViewRepresentable
#else
private typealias PageRepresentable = UIViewRepresentable
#endif

private struct DevToolsPage: PageRepresentable {
    let url: URL
    let fail: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(url: url, fail: fail) }

    private func makePage(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .zero, configuration: configuration)
        page.navigationDelegate = context.coordinator
        page.load(URLRequest(url: url))
        return page
    }

    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView { makePage(context: context) }
    func updateNSView(_ page: WKWebView, context: Context) {}
    #else
    func makeUIView(context: Context) -> WKWebView { makePage(context: context) }
    func updateUIView(_ page: WKWebView, context: Context) {}
    #endif

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        private let url: URL
        private let fail: (String) -> Void

        init(url: URL, fail: @escaping (String) -> Void) { self.url = url; self.fail = fail }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            let defaultPort = url.scheme == "https" ? 443 : 80
            guard action.targetFrame?.isMainFrame == true, let target = action.request.url,
                  target.scheme == url.scheme, target.host?.lowercased() == url.host?.lowercased(),
                  (target.port ?? defaultPort) == (url.port ?? defaultPort),
                  target.user == nil, target.password == nil, target.path == "/" || target.path.isEmpty,
                  target.query == nil, target.fragment == nil else { return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
            webView.stopLoading()
            fail("The DevTools viewer does not follow redirects.")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { fail(error.localizedDescription) }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { fail(error.localizedDescription) }
        }
    }
}
#endif
