import SwiftUI
import WebKit
import PuzzleBoxCore

/// Official Telegram Web K. Login is the site's own phone and code.
struct TelegramWebView: View {
    static let page = URL(string: "https://web.telegram.org/k/")!

    @Environment(AppRouter.self) private var router
    @State private var showSettings = false

    private var asksForPassword: Bool {
        !router.passwordIsSet && !router.suppressPasswordPrompt
    }

    var body: some View {
        NavigationStack {
            TelegramPage()
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(SecretChrome.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $showSettings) {
                    AppPasswordSettings()
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            router.hide()
                        } label: {
                            Label("Скрыть", systemImage: "eye.slash")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Настройки") { showSettings = true }
                    }
                }
        }
        .sheet(isPresented: Binding(
            get: { asksForPassword },
            set: { presented in
                if !presented { router.suppressPasswordPrompt = true }
            }
        )) {
            NavigationStack {
                AppPasswordSettings(allowsLater: true)
            }
            .interactiveDismissDisabled()
        }
    }
}

private struct TelegramPage: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        // Telegram Web K looks for a browser token. The plain web view token is not one.
        configuration.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = true
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.load(URLRequest(url: TelegramWebView.page))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: ()) {
        webView.stopLoading()
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }
}
