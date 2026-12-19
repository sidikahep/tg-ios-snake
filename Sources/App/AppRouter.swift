import SwiftUI
import UIKit
import WebKit
import PuzzleBoxCore

@MainActor
@Observable
final class AppRouter {
    enum Screen {
        case game, lock, messenger
    }

    var screen: Screen = .game
    var session: VaultSession?
    /// Monotonic uptime of the last touch or screen entry.
    var lastActivity = ProcessInfo.processInfo.systemUptime
    /// Set while a transient system UI (permission alert, Control Center,
    /// app switcher) hides the secret without unloading it.
    private var maskedForSystemUI = false
    /// Mirrors `vault.exists` so the lock screen reacts to setup and to a reset.
    var vaultExists: Bool
    /// Mirrors `vault.hasPassword`. The password sheet watches this.
    var passwordIsSet: Bool
    /// "Позже" hides the set-password sheet until the site is closed.
    var suppressPasswordPrompt = false
    /// The secret layer stays after the first entry so Hide does not rebuild the page.
    var secretLayerMounted = false
    /// The site view stays in the hidden layer until a capture or background blanks it.
    var pageIsWarm = false
    /// Selected Telegram web client (Web A by default, Web K as fallback).
    var webClient: TelegramWebClient {
        didSet {
            guard oldValue != webClient else { return }
            UserDefaults.standard.set(webClient.rawValue, forKey: TelegramWeb.clientPreferenceKey)
        }
    }

    let vault: PasswordVault

    init() {
        let vault = PasswordVault()
        self.vault = vault
        self.vaultExists = vault.exists
        self.passwordIsSet = vault.hasPassword
        if let stored = UserDefaults.standard.string(forKey: TelegramWeb.clientPreferenceKey),
           let parsed = TelegramWebClient(rawValue: stored) {
            self.webClient = parsed
        } else {
            self.webClient = TelegramWeb.defaultClient
        }
    }

    /// Five-second hold on the record tile. No password yet means the site
    /// opens immediately; a password still stops on the lock screen.
    func enterSecret() {
        // The five-minute clock starts when the secret opens, not at launch.
        lastActivity = ProcessInfo.processInfo.systemUptime
        maskedForSystemUI = false
        secretLayerMounted = true
        switch SecretEntry.destination(hasPassword: vault.hasPassword) {
        case .lock:
            passwordIsSet = true
            screen = .lock
        case .messenger:
            do {
                didUnlock(session: try vault.openWithoutPassword())
            } catch {
                screen = .game
                if !pageIsWarm { secretLayerMounted = false }
            }
        }
        guard screen != .game else { return }
        guard !CapturePolicy.hidesMessenger(isCaptured: screenIsCaptured, didTakeScreenshot: false) else {
            conceal(for: .recordingOn)
            return
        }
        SecretSurface.shared.reveal()
    }

    func cancelLock() {
        conceal(for: .cancel)
    }

    func didUnlock(session: VaultSession) {
        self.session = session
        lastActivity = ProcessInfo.processInfo.systemUptime
        maskedForSystemUI = false
        vaultExists = true
        passwordIsSet = session.isPasswordProtected
        pageIsWarm = true
        secretLayerMounted = true
        screen = .messenger
        guard !CapturePolicy.hidesMessenger(isCaptured: screenIsCaptured, didTakeScreenshot: false) else {
            conceal(for: .recordingOn)
            return
        }
        SecretSurface.shared.reveal()
    }

    /// Recording that is already running does not post a change notification.
    private var screenIsCaptured: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0.screen.isCaptured }
    }

    func hide() {
        conceal(for: .hideButton)
    }

    /// Hides the secret while the app is inactive: a permission prompt, a file
    /// picker, Control Center or the app switcher snapshot. The page and any
    /// sheet stay alive, so Telegram is not reset by a system dialog.
    func maskForSystemUI() {
        guard screen != .game else { return }
        maskedForSystemUI = true
        SecretSurface.shared.maskForSystemUI()
    }

    /// Returns from a transient inactive state. If the app actually went to the
    /// background, `conceal(for: .background)` has already cleared this flag.
    func unmaskAfterSystemUI() {
        guard maskedForSystemUI else { return }
        maskedForSystemUI = false
        guard screen != .game else { return }
        guard !CapturePolicy.hidesMessenger(isCaptured: screenIsCaptured, didTakeScreenshot: false) else {
            conceal(for: .recordingOn)
            return
        }
        SecretSurface.shared.unmask()
    }

    /// Returns to the game. Hide keeps the loaded page; leaving the app blanks it.
    func conceal(for trigger: ConcealTrigger) {
        let blank = Concealment.pageRetention(for: trigger) == .blank
        maskedForSystemUI = false
        suppressPasswordPrompt = false
        if blank {
            // Drop any unlocked session when leaving the app or on capture.
            session = nil
        }
        showGameImmediately(blankPage: blank)
        if blank {
            pageIsWarm = false
            secretLayerMounted = false
            let downloads = FileManager.default.temporaryDirectory
                .appendingPathComponent("tg-downloads", isDirectory: true)
            try? FileManager.default.removeItem(at: downloads)
        } else if !pageIsWarm {
            // Cancelling the lock screen before Telegram was ever loaded leaves
            // nothing warm to keep, so unmount the overlay completely.
            secretLayerMounted = false
        }
    }

    /// Wipes the vault and the website data for this app, including the Telegram login.
    func resetVault() async {
        maskedForSystemUI = false
        session = nil
        vault.reset()
        vaultExists = false
        passwordIsSet = false
        suppressPasswordPrompt = false
        showGameImmediately(blankPage: true)
        pageIsWarm = false
        secretLayerMounted = false
        webClient = TelegramWeb.defaultClient
        UserDefaults.standard.removeObject(forKey: TelegramWeb.clientPreferenceKey)
        await clearWebsiteData()
    }

    func setAppPassword(_ password: String) async throws {
        guard let session else { throw VaultError.corrupted }
        let vault = self.vault
        try await Task.detached {
            try vault.setPassword(password, session: session)
        }.value
        passwordIsSet = true
        vaultExists = true
    }

    func changeAppPassword(from old: String, to new: String) async throws {
        guard let session else { throw VaultError.corrupted }
        let vault = self.vault
        try await Task.detached {
            try vault.changePassword(from: old, to: new, session: session)
        }.value
        passwordIsSet = true
    }

    /// Drops the secret screen before the next frame, with no transition.
    /// A fade would leave the site on screen long enough for a snapshot.
    private func showGameImmediately(blankPage: Bool) {
        SecretSurface.shared.concealImmediately(blankPage: blankPage)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            screen = .game
        }
    }

    private func clearWebsiteData() async {
        URLCache.shared.removeAllCachedResponses()
        let downloads = FileManager.default.temporaryDirectory
            .appendingPathComponent("tg-downloads", isDirectory: true)
        try? FileManager.default.removeItem(at: downloads)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: Date(timeIntervalSince1970: 0)
            ) {
                continuation.resume()
            }
        }
    }
}
