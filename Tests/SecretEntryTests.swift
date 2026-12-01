import Foundation
import Testing
@testable import PuzzleBoxCore

struct SecretEntryTests {
    @Test func noPasswordOpensMessenger() {
        #expect(SecretEntry.destination(hasPassword: false) == .messenger)
    }

    @Test func passwordOpensLock() {
        #expect(SecretEntry.destination(hasPassword: true) == .lock)
    }

    @Test func settingPasswordMakesTheNextEntryALock() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let vault = PasswordVault(directory: directory, iterations: 1_000, keyStore: MemoryVaultKeyStore())
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(SecretEntry.destination(hasPassword: vault.hasPassword) == .messenger)
        let session = try vault.openWithoutPassword()
        #expect(SecretEntry.destination(hasPassword: vault.hasPassword) == .messenger)
        try vault.setPassword("secret1", session: session)
        #expect(vault.hasPassword)
        #expect(SecretEntry.destination(hasPassword: vault.hasPassword) == .lock)
    }
}
