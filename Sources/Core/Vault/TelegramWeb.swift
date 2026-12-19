import Foundation

/// Official Telegram web clients supported by the embedded browser.
public enum TelegramWebClient: String, CaseIterable, Hashable, Sendable {
    case webA = "a"
    case webK = "k"

    public var url: URL {
        switch self {
        case .webA: return URL(string: "https://web.telegram.org/a/")!
        case .webK: return URL(string: "https://web.telegram.org/k/")!
        }
    }

    public var title: String {
        switch self {
        case .webA: return "Web A"
        case .webK: return "Web K"
        }
    }
}

public enum TelegramNavigationRoute: Equatable, Sendable {
    case allow
    case openPopup
    case download
    case cancel
}

/// Telegram web endpoints, browser identity, and navigation policy.
public enum TelegramWeb {
    public static let defaultClient: TelegramWebClient = .webA
    public static let page = defaultClient.url
    /// Neutral UserDefaults key for the selected web client.
    public static let clientPreferenceKey = "clientMode"

    /// Safari-like user agent for WKWebView. Telegram Web checks for a
    /// browser token, while the plain WebView only advertises `Mobile/15E148`.
    public static func userAgent(systemVersion: String) -> String {
        let trimmed = systemVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = trimmed.isEmpty ? "27.0" : trimmed
        let underscored = effective.replacingOccurrences(of: ".", with: "_")
        let parts = effective.split(separator: ".")
        let safariVersion: String
        if parts.count >= 2 {
            safariVersion = "\(parts[0]).\(parts[1])"
        } else {
            safariVersion = "\(parts[0]).0"
        }
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(underscored) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safariVersion) Mobile/15E148 Safari/604.1"
    }

    /// Media capture is granted only to Telegram's own pages.
    public static func isTrusted(host: String) -> Bool {
        let normalized = host.lowercased()
        return normalized == "telegram.org" || normalized.hasSuffix(".telegram.org")
    }

    /// Hosts that run the Telegram web app itself and should stay in the main view.
    public static func isWebAppHost(_ host: String?) -> Bool {
        guard let normalized = host?.lowercased() else { return false }
        return normalized == "web.telegram.org"
            || normalized == "weba.telegram.org"
            || normalized == "webk.telegram.org"
    }

    /// Decides whether a navigation stays in the main Telegram view, opens an
    /// isolated in-app popup sheet, starts a file download, or is blocked.
    public static func route(
        url: URL?,
        isMainFrame: Bool,
        isLinkClick: Bool,
        isNewWindow: Bool,
        shouldDownload: Bool
    ) -> TelegramNavigationRoute {
        guard let url, let scheme = url.scheme?.lowercased() else {
            return .cancel
        }
        if shouldDownload {
            switch scheme {
            case "http", "https", "blob", "data":
                return .download
            default:
                return .cancel
            }
        }
        switch scheme {
        case "about", "blob":
            return .allow
        case "data":
            return isMainFrame ? .cancel : .allow
        case "http", "https":
            if isNewWindow {
                return isWebAppHost(url.host) ? .allow : .openPopup
            }
            if isMainFrame && isLinkClick && !isWebAppHost(url.host) {
                return .openPopup
            }
            return .allow
        default:
            return .cancel
        }
    }

    /// Strips path traversal and control characters from a download filename.
    public static func sanitizedFilename(_ suggested: String) -> String {
        let lastComponent = suggested
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .last
            .map(String.init) ?? ""
        let cleaned = lastComponent
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.controlCharacters))
        let withoutLeadingDots = String(cleaned.drop { $0 == "." })
        guard !withoutLeadingDots.isEmpty else { return "file" }
        return String(withoutLeadingDots.prefix(180))
    }
}
