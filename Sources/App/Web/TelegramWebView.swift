import Foundation
import SwiftUI
import UIKit
import WebKit
import PuzzleBoxCore

/// State for an in-app popup (external links opened from chats).
struct TelegramPopup: Identifiable {
    let id = UUID()
    let url: URL
}

/// Download ready to be exported via the system share sheet.
struct TelegramDownloadedFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Loading, retry, popup, and download state for the embedded Telegram page.
@MainActor
@Observable
final class TelegramBrowser {
    var isLoading = true
    var errorMessage: String?
    var activePopup: TelegramPopup?
    var downloadedFile: TelegramDownloadedFile?
    var activeClient: TelegramWebClient
    weak var webView: WKWebView?

    init(client: TelegramWebClient) {
        self.activeClient = client
    }

    func switchClient(to client: TelegramWebClient) {
        guard activeClient != client else { return }
        activeClient = client
        errorMessage = nil
        isLoading = true
        guard let webView else { return }
        if webView.isLoading { webView.stopLoading() }
        webView.load(URLRequest(url: client.url))
    }

    func syncClient(_ client: TelegramWebClient) {
        activeClient = client
    }

    func reload() {
        errorMessage = nil
        isLoading = true
        guard let webView else { return }
        if let url = webView.url, !url.absoluteString.isEmpty, url.absoluteString != "about:blank" {
            if webView.isLoading { webView.stopLoading() }
            webView.reload()
        } else {
            webView.load(URLRequest(url: activeClient.url))
        }
    }

    func clearDownloadedFile() {
        if let url = downloadedFile?.url {
            try? FileManager.default.removeItem(at: url)
        }
        downloadedFile = nil
    }
}

/// Official Telegram Web (A by default, K selectable in Settings).
/// Login is the site's own phone and code.
struct TelegramWebView: View {
    static let page = TelegramWeb.page

    @Environment(AppRouter.self) private var router
    @State private var showSettings = false
    @State private var browser = TelegramBrowser(client: TelegramWeb.defaultClient)

    private var asksForPassword: Bool {
        router.screen == .messenger && !router.passwordIsSet && !router.suppressPasswordPrompt
    }

    var body: some View {
        NavigationStack {
            TelegramPage(browser: browser, initialClient: router.webClient)
                .ignoresSafeArea(edges: .bottom)
                .overlay { loadStateOverlay }
                .navigationTitle(SecretChrome.navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(isPresented: $showSettings) {
                    AppPasswordSettings()
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            browser.reload()
                        } label: {
                            Label("Обновить", systemImage: "arrow.clockwise")
                        }
                    }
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
        .onAppear {
            // Do not call switchClient here: makeUIView already loaded
            // `router.webClient`, and re-running switchClient on reappear
            // would trigger a redundant reload.
            browser.syncClient(router.webClient)
        }
        .onChange(of: router.webClient) { _, next in
            browser.switchClient(to: next)
        }
        .onChange(of: router.screen) { _, next in
            if next != .messenger {
                showSettings = false
                browser.activePopup = nil
                browser.clearDownloadedFile()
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
        .sheet(item: Binding(
            get: { browser.activePopup },
            set: { browser.activePopup = $0 }
        )) { popup in
            TelegramPopupSheet(popup: popup) {
                browser.activePopup = nil
            }
        }
        .sheet(item: Binding(
            get: { browser.downloadedFile },
            set: { next in
                if next == nil {
                    browser.clearDownloadedFile()
                } else {
                    browser.downloadedFile = next
                }
            }
        )) { file in
            ActivityShareSheet(fileURL: file.url)
        }
    }

    @ViewBuilder
    private var loadStateOverlay: some View {
        if let message = browser.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
                Text("Не удалось открыть Telegram")
                    .font(.headline)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Повторить") { browser.reload() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(24)
        } else if browser.isLoading {
            ProgressView()
                .controlSize(.large)
                .allowsHitTesting(false)
        }
    }
}

@MainActor
private struct TelegramPage: UIViewRepresentable {
    let browser: TelegramBrowser
    let initialClient: TelegramWebClient

    func makeCoordinator() -> Coordinator {
        Coordinator(browser: browser)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = TelegramWeb.userAgent(systemVersion: UIDevice.current.systemVersion)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // Telegram opens its chat list from the left edge, so the system
        // back/forward swipe would compete with it.
        webView.allowsBackForwardNavigationGestures = false
        webView.isOpaque = true
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsLinkPreview = true
        browser.activeClient = initialClient
        browser.webView = webView
        webView.load(URLRequest(url: initialClient.url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if browser.webView !== webView {
            browser.webView = webView
        }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
        let browser: TelegramBrowser
        private var downloadDestinations: [ObjectIdentifier: URL] = [:]

        init(browser: TelegramBrowser) {
            self.browser = browser
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }
            let route = TelegramWeb.route(
                url: url,
                isMainFrame: true,
                isLinkClick: navigationAction.navigationType == .linkActivated,
                isNewWindow: true,
                shouldDownload: navigationAction.shouldPerformDownload
            )
            switch route {
            case .allow:
                webView.load(URLRequest(url: url))
            case .openPopup:
                // Open external links in an isolated sheet so the popup cannot
                // reach the Telegram WebView via window.opener or shared process state.
                browser.activePopup = TelegramPopup(url: url)
            case .download, .cancel:
                break
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            let route = TelegramWeb.route(
                url: navigationAction.request.url,
                isMainFrame: isMainFrame,
                isLinkClick: navigationAction.navigationType == .linkActivated,
                isNewWindow: navigationAction.targetFrame == nil,
                shouldDownload: navigationAction.shouldPerformDownload
            )
            switch route {
            case .allow:
                decisionHandler(.allow)
            case .download:
                decisionHandler(.download)
            case .openPopup:
                if let url = navigationAction.request.url {
                    browser.activePopup = TelegramPopup(url: url)
                }
                decisionHandler(.cancel)
            case .cancel:
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
        ) {
            if navigationResponse.canShowMIMEType {
                decisionHandler(.allow)
            } else {
                decisionHandler(.download)
            }
        }

        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
            download.delegate = self
        }

        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
            download.delegate = self
        }

        func download(
            _ download: WKDownload,
            decideDestinationUsing response: URLResponse,
            suggestedFilename: String,
            completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
        ) {
            let filename = TelegramWeb.sanitizedFilename(suggestedFilename)
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("tg-downloads", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let destination = directory.appendingPathComponent("\(UUID().uuidString)-\(filename)")
                downloadDestinations[ObjectIdentifier(download)] = destination
                completionHandler(destination)
            } catch {
                completionHandler(nil)
            }
        }

        func downloadDidFinish(_ download: WKDownload) {
            guard let destination = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) else {
                return
            }
            browser.clearDownloadedFile()
            browser.downloadedFile = TelegramDownloadedFile(url: destination)
        }

        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            if let destination = downloadDestinations.removeValue(forKey: ObjectIdentifier(download)) {
                try? FileManager.default.removeItem(at: destination)
            }
        }

        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
        ) {
            decisionHandler(TelegramWeb.isTrusted(host: origin.host) ? .grant : .deny)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable () -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler()
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler()
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler(false)
                return
            }
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
                completionHandler(false)
            })
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler(true)
            })
            presenter.present(alert, animated: true)
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping @MainActor @Sendable (String?) -> Void
        ) {
            guard let presenter = topPresenter(from: webView) else {
                completionHandler(nil)
                return
            }
            let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            alert.addTextField { field in
                field.text = defaultText
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in
                completionHandler(nil)
            })
            alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in
                completionHandler(alert.textFields?.first?.text)
            })
            presenter.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            let address = webView.url?.absoluteString ?? ""
            if address == "about:blank" { return }
            browser.errorMessage = nil
            browser.isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let address = webView.url?.absoluteString ?? ""
            if address == "about:blank" { return }
            browser.isLoading = false
            browser.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(error, webView: webView)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            fail(error, webView: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            let address = webView.url?.absoluteString ?? ""
            if address.isEmpty || address == "about:blank" {
                browser.isLoading = false
                return
            }
            browser.errorMessage = nil
            browser.isLoading = true
            webView.reload()
        }

        private func fail(_ error: Error, webView: WKWebView) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                if !webView.isLoading {
                    browser.isLoading = false
                }
                return
            }
            if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
                if !webView.isLoading {
                    browser.isLoading = false
                }
                return
            }
            browser.isLoading = false
            browser.errorMessage = error.localizedDescription
        }

        private func topPresenter(from view: UIView) -> UIViewController? {
            var current = view.window?.rootViewController
            while let presented = current?.presentedViewController {
                current = presented
            }
            return current
        }
    }
}

/// Isolated in-app sheet for external links so the Telegram session stays intact
/// and the user never leaves the app (which would trigger background concealment).
private struct TelegramPopupSheet: View {
    let popup: TelegramPopup
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            TelegramPopupPage(popup: popup)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(popup.url.host ?? "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Готово", action: onClose)
                    }
                }
        }
    }
}

@MainActor
private struct TelegramPopupPage: UIViewRepresentable {
    let popup: TelegramPopup

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.defaultWebpagePreferences.preferredContentMode = .mobile
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = TelegramWeb.userAgent(systemVersion: UIDevice.current.systemVersion)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: popup.url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        if let blank = URL(string: "about:blank") {
            webView.load(URLRequest(url: blank))
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard let scheme = navigationAction.request.url?.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" || scheme == "about" else {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
