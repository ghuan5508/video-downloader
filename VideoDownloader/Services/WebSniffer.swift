import Foundation
import SwiftUI
import WebKit

/// A media resource spotted inside a web page.
struct SniffedResource: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
    var isHLS: Bool { url.pathExtension.lowercased() == "m3u8" }
    var typeLabel: String {
        isHLS ? "HLS 流" : url.pathExtension.uppercased()
    }
}

@MainActor
final class SnifferStore: ObservableObject {
    @Published var resources: [SniffedResource] = []
    @Published var pageTitle: String = ""
    @Published var isLoading: Bool = false
    @Published var currentURLString: String = ""

    func add(urls: [String]) {
        var changed = false
        for string in urls {
            guard let url = URL(string: string),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                continue
            }
            let ext = url.pathExtension.lowercased()
            guard ["mp4", "m3u8", "mov", "webm", "m4v"].contains(ext) else {
                continue
            }
            if !resources.contains(where: { $0.url == url }) {
                resources.append(SniffedResource(url: url))
                changed = true
            }
        }
        if changed {
            // HLS first: on most sites that is the real stream.
            resources.sort { a, b in
                if a.isHLS != b.isHLS { return a.isHLS }
                return a.url.absoluteString < b.url.absoluteString
            }
        }
    }

    func reset() {
        resources = []
        pageTitle = ""
        currentURLString = ""
    }
}

/// Built-in browser that watches the page for video resources.
/// The user can also log in on sites that require it.
struct SnifferWebView: UIViewRepresentable {
    let initialURL: URL
    @ObservedObject var store: SnifferStore
    var reloadToken: Int
    var goBackToken: Int
    var goForwardToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "sniffer")
        let script = WKUserScript(
            source: Self.sniffScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        controller.addUserScript(script)
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = HTTP.mobileUA
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
        }
        if goBackToken != context.coordinator.lastGoBackToken {
            context.coordinator.lastGoBackToken = goBackToken
            if webView.canGoBack { webView.goBack() }
        }
        if goForwardToken != context.coordinator.lastGoForwardToken {
            context.coordinator.lastGoForwardToken = goForwardToken
            if webView.canGoForward { webView.goForward() }
        }
    }

    static let sniffScript = """
    (function() {
      if (window.__vdSnifferInstalled) return;
      window.__vdSnifferInstalled = true;
      function collect() {
        var urls = new Set();
        try {
          document.querySelectorAll('video').forEach(function(v) {
            if (v.currentSrc) urls.add(v.currentSrc);
            if (v.src) urls.add(v.src);
            v.querySelectorAll('source').forEach(function(s) { if (s.src) urls.add(s.src); });
          });
          document.querySelectorAll('source').forEach(function(s) { if (s.src) urls.add(s.src); });
          performance.getEntriesByType('resource').forEach(function(e) {
            if (/\\.(mp4|m3u8|mov|webm|m4v)(\\?|$)/i.test(e.name)) urls.add(e.name);
          });
        } catch (err) {}
        var arr = Array.from(urls).filter(function(u) { return u && u.indexOf('blob:') !== 0; });
        if (arr.length && window.webkit && window.webkit.messageHandlers.sniffer) {
          window.webkit.messageHandlers.sniffer.postMessage(arr);
        }
      }
      collect();
      setInterval(collect, 1500);
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let store: SnifferStore
        weak var webView: WKWebView?
        var lastReloadToken = 0
        var lastGoBackToken = 0
        var lastGoForwardToken = 0

        init(store: SnifferStore) {
            self.store = store
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "sniffer",
                  let urls = message.body as? [String] else { return }
            let store = self.store
            Task { @MainActor in
                store.add(urls: urls)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            let store = self.store
            let urlString = webView.url?.absoluteString ?? ""
            Task { @MainActor in
                store.isLoading = true
                store.currentURLString = urlString
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let store = self.store
            let title = webView.title ?? ""
            let urlString = webView.url?.absoluteString ?? ""
            Task { @MainActor in
                store.isLoading = false
                store.pageTitle = title
                store.currentURLString = urlString
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!,
                     withError error: Error) {
            let store = self.store
            Task { @MainActor in
                store.isLoading = false
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            let store = self.store
            Task { @MainActor in
                store.isLoading = false
            }
        }
    }
}
