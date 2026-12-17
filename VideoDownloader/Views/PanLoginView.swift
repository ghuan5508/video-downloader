import SwiftUI
import WebKit

/// In-app web login for pan accounts: the user logs in on the official
/// page inside a WKWebView, and the app captures the session cookies
/// from the web view's cookie store. No computer needed.
struct PanLoginView: View {
    let platform: PanPlatform
    let onCaptured: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var captured = false

    private var loginURL: URL {
        switch platform {
        case .quark: return URL(string: "https://pan.quark.cn/")!
        case .baidu: return URL(string: "https://pan.baidu.com/")!
        case .ali: return URL(string: "https://www.alipan.com/")!
        case .uc: return URL(string: "https://drive.uc.cn/")!
        case .pan123: return URL(string: "https://www.123pan.com/")!
        case .tianyi: return URL(string: "https://cloud.189.cn/")!
        case .xunlei, .lanzou, .ctfile, .yidong, .guangya, .unknown: return URL(string: "https://pan.xunlei.com/")!
        }
    }

    var body: some View {
        NavigationStack {
            PanLoginWebView(platform: platform, url: loginURL) { cookie in
                guard !captured else { return }
                captured = true
                onCaptured(cookie)
                dismiss()
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("登录\(platform.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}

private struct PanLoginWebView: UIViewRepresentable {
    let platform: PanPlatform
    let url: URL
    let onCaptured: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(platform: platform, onCaptured: onCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        // Desktop UA so the full login page (QR / SMS) shows instead of
        // an "open the app" promotion.
        webView.customUserAgent = HTTP.desktopUA
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        context.coordinator.startPolling(webView: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let platform: PanPlatform
        private let onCaptured: (String) -> Void
        private var timer: Timer?
        private var finished = false

        init(platform: PanPlatform, onCaptured: @escaping (String) -> Void) {
            self.platform = platform
            self.onCaptured = onCaptured
        }

        func startPolling(webView: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self, weak webView] _ in
                guard let self, let webView, !self.finished else { return }
                webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    self.check(cookies: cookies)
                }
                // Xunlei/Ali keep tokens in localStorage, not cookies.
                let js = """
                (function(){var out={};for(var i=0;i<localStorage.length;i++){var k=localStorage.key(i);if(k&&(k.indexOf('captcha')>=0||k.indexOf('token')>=0||k.indexOf('Token')>=0)){out[k]=localStorage.getItem(k);}}return JSON.stringify(out);})()
                """
                webView.evaluateJavaScript(js) { result, _ in
                    guard let text = result as? String,
                          let data = text.data(using: .utf8),
                          let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String]
                    else { return }
                    for (key, value) in dict {
                        if key.contains("captcha") {
                            UserDefaults.standard.set(value, forKey: "xunleiCaptchaToken")
                        }
                        if key.contains("access_token") || key.contains("accessToken") {
                            UserDefaults.standard.set(value, forKey: "xunleiAccessToken")
                        }
                        if key.contains("refresh_token") || key.contains("refreshToken") {
                            UserDefaults.standard.set(value, forKey: "aliRefreshToken")
                        }
                    }
                }
            }
        }

        func stopPolling() {
            timer?.invalidate()
            timer = nil
        }

        private func check(cookies: [HTTPCookie]) {
            let domainKeyword: String
            let requiredNames: [String]
            switch platform {
            case .quark:
                domainKeyword = "quark.cn"
                requiredNames = ["__pus", "__puus"]
            case .baidu:
                domainKeyword = "baidu.com"
                requiredNames = ["BDUSS"]
            case .ali:
                domainKeyword = "alipan.com"
                requiredNames = ["refresh_token"]
            case .uc:
                domainKeyword = "uc.cn"
                requiredNames = ["__pus", "__puus"]
            case .pan123:
                domainKeyword = "123pan.com"
                requiredNames = ["Authorization"]
            case .tianyi:
                domainKeyword = "189.cn"
                requiredNames = ["COOKIE_LOGIN_USER"]
            case .xunlei, .lanzou, .ctfile, .yidong, .guangya, .unknown:
                domainKeyword = "xunlei.com"
                requiredNames = ["sessionid"]
            }
            if platform == .ali,
               let token = UserDefaults.standard.string(forKey: "aliRefreshToken"),
               !token.isEmpty, !finished {
                finished = true
                stopPolling()
                DispatchQueue.main.async { self.onCaptured(token) }
                return
            }
            let relevant = cookies.filter { $0.domain.contains(domainKeyword) }
            let names = Set(relevant.map(\.name))
            guard requiredNames.allSatisfy({ names.contains($0) }) else { return }
            finished = true
            stopPolling()
            let cookieString = relevant
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            DispatchQueue.main.async { self.onCaptured(cookieString) }
        }
    }
}
