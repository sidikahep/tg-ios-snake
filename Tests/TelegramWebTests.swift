import Foundation
import Testing
@testable import PuzzleBoxCore

struct TelegramWebTests {
    @Test func opensCurrentTelegramWebClient() {
        #expect(TelegramWeb.defaultClient == .webA)
        #expect(TelegramWeb.page.absoluteString == "https://web.telegram.org/a/")
        #expect(TelegramWebClient.webA.url.absoluteString == "https://web.telegram.org/a/")
        #expect(TelegramWebClient.webK.url.absoluteString == "https://web.telegram.org/k/")
    }

    @Test func userAgentLooksLikeMobileSafariWithMinorVersion() {
        let userAgent = TelegramWeb.userAgent(systemVersion: "27.1")
        #expect(userAgent.contains("CPU iPhone OS 27_1 like Mac OS X"))
        #expect(userAgent.contains("Version/27.1"))
        #expect(userAgent.contains("Mobile/15E148"))
        #expect(userAgent.contains("Safari/604.1"))
        #expect(userAgent.components(separatedBy: "Mobile/15E148").count == 2)

        let majorOnly = TelegramWeb.userAgent(systemVersion: "27")
        #expect(majorOnly.contains("Version/27.0"))

        let patch = TelegramWeb.userAgent(systemVersion: "26.2.1")
        #expect(patch.contains("CPU iPhone OS 26_2_1 like Mac OS X"))
        #expect(patch.contains("Version/26.2"))

        let fallback = TelegramWeb.userAgent(systemVersion: "")
        #expect(fallback.contains("Version/27.0"))
    }

    @Test func mediaCaptureIsTrustedOnlyForTelegram() {
        #expect(TelegramWeb.isTrusted(host: "web.telegram.org"))
        #expect(TelegramWeb.isTrusted(host: "telegram.org"))
        #expect(TelegramWeb.isTrusted(host: "TELEGRAM.ORG"))
        #expect(!TelegramWeb.isTrusted(host: "eviltelegram.org"))
        #expect(!TelegramWeb.isTrusted(host: "telegram.org.evil.com"))
    }

    @Test func routesExternalLinksToPopupAndKeepsTelegramInMainView() {
        let telegram = URL(string: "https://web.telegram.org/a/#12345")!
        let external = URL(string: "https://example.com/article")!
        let blob = URL(string: "blob:https://web.telegram.org/abc")!
        let tgScheme = URL(string: "tg://resolve?domain=telegram")!
        let jsScheme = URL(string: "javascript:alert(1)")!
        let dataURL = URL(string: "data:text/html,<h1>x</h1>")!

        #expect(TelegramWeb.route(url: telegram, isMainFrame: true, isLinkClick: true, isNewWindow: false, shouldDownload: false) == .allow)
        #expect(TelegramWeb.route(url: telegram, isMainFrame: true, isLinkClick: true, isNewWindow: true, shouldDownload: false) == .allow)
        #expect(TelegramWeb.route(url: external, isMainFrame: true, isLinkClick: true, isNewWindow: false, shouldDownload: false) == .openPopup)
        #expect(TelegramWeb.route(url: external, isMainFrame: true, isLinkClick: true, isNewWindow: true, shouldDownload: false) == .openPopup)
        // Subframe embeds (widgets, Mini Apps) stay allowed inside their iframe.
        #expect(TelegramWeb.route(url: external, isMainFrame: false, isLinkClick: false, isNewWindow: false, shouldDownload: false) == .allow)
        #expect(TelegramWeb.route(url: blob, isMainFrame: true, isLinkClick: true, isNewWindow: false, shouldDownload: true) == .download)
        #expect(TelegramWeb.route(url: blob, isMainFrame: true, isLinkClick: false, isNewWindow: false, shouldDownload: false) == .allow)
        #expect(TelegramWeb.route(url: tgScheme, isMainFrame: true, isLinkClick: true, isNewWindow: false, shouldDownload: false) == .cancel)
        #expect(TelegramWeb.route(url: jsScheme, isMainFrame: true, isLinkClick: true, isNewWindow: false, shouldDownload: false) == .cancel)
        #expect(TelegramWeb.route(url: dataURL, isMainFrame: true, isLinkClick: false, isNewWindow: false, shouldDownload: false) == .cancel)
        #expect(TelegramWeb.route(url: dataURL, isMainFrame: false, isLinkClick: false, isNewWindow: false, shouldDownload: false) == .allow)
    }

    @Test func sanitizesDownloadedFilenames() {
        #expect(TelegramWeb.sanitizedFilename("photo.jpg") == "photo.jpg")
        #expect(TelegramWeb.sanitizedFilename("../../etc/passwd") == "passwd")
        #expect(TelegramWeb.sanitizedFilename("a\\b\\doc:1.pdf") == "doc_1.pdf")
        #expect(TelegramWeb.sanitizedFilename("...hidden") == "hidden")
        #expect(TelegramWeb.sanitizedFilename("   ") == "file")
    }
}
