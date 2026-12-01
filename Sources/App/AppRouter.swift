import SwiftUI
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
    var lastActivity = Date()
    /// Mirrors `vault.exists` so the lock screen reacts to setup and to a reset.
    var vaultExists: Bool
    /// Mirrors `vault.hasPassword`. The password sheet watches this.
    var passwordIsSet: Bool
    /// "Позже" hides the set-password sheet until the site is closed.
    var suppressPasswordPrompt = false

    let vault: PasswordVault

    init() {
        let vault = PasswordVault()
        self.vault = vault
        self.vaultExists = vault.exists
        self.passwordIsSet = vault.hasPassword
    }

    /// Five-second hold on the record tile. No password yet means the site
    /// opens immediately; a password still stops on the lock screen.
    func enterSecret() {
        // The five-minute clock starts when the secret opens, not at launch.
        lastActivity = Date()
        switch SecretEntry.destination(hasPassword: vault.hasPassword) {
        case .lock:
            passwordIsSet = true
            screen = .lock
        case .messenger:
            do {
                didUnlock(session: try vault.openWithoutPassword())
            } catch {
                screen = .game
            }
        }
    }

    func cancelLock() {
        hide()
    }

    func didUnlock(session: VaultSession) {
        self.session = session
        lastActivity = Date()
        vaultExists = true
        passwordIsSet = session.isPasswordProtected
        screen = .messenger
    }

    func hide() {
        suppressPasswordPrompt = false
        showGameImmediately()
    }

    /// Wipes the vault and the website data for this app, including the Telegram login.
    func resetVault() async {
        session = nil
        vault.reset()
        vaultExists = false
        passwordIsSet = false
        suppressPasswordPrompt = false
        showGameImmediately()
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
    private func showGameImmediately() {
        SecretSurface.shared.concealImmediately()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            screen = .game
        }
    }

    private func clearWebsiteData() async {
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
