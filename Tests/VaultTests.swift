import Foundation
import CryptoKit
import Testing
@testable import PuzzleBoxCore

final class MemoryVaultKeyStore: VaultKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: SymmetricKey?

    func loadKey() throws -> SymmetricKey? {
        lock.lock()
        defer { lock.unlock() }
        return key
    }

    func saveKey(_ key: SymmetricKey) throws {
        lock.lock()
        defer { lock.unlock() }
        self.key = key
    }

    func deleteKey() throws {
        lock.lock()
        defer { lock.unlock() }
        key = nil
    }
}

struct VaultTests {
    private func makeVault(store: MemoryVaultKeyStore = MemoryVaultKeyStore()) -> PasswordVault {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        return PasswordVault(directory: directory, iterations: 10_000, keyStore: store)
    }

    private func cleanup(_ vault: PasswordVault) {
        try? FileManager.default.removeItem(at: vault.directory)
    }

    @Test func setupUnlockRoundTrip() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        #expect(vault.exists)
        #expect(!session.contents.dbKeyBase64.isEmpty)
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.dbKeyBase64 == session.contents.dbKeyBase64)
    }

    @Test func wrongPasswordThrows() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret123")
        #expect(throws: VaultError.self) {
            try vault.unlock(password: "wrong-password")
        }
    }

    @Test func credentialsPersistAcrossUnlock() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        session.contents.apiId = 12345
        session.contents.apiHash = "test-hash"
        try vault.save(session)
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.apiId == 12345)
        #expect(unlocked.contents.apiHash == "test-hash")
        #expect(unlocked.contents.dbKeyBase64 == session.contents.dbKeyBase64)
    }

    @Test func telegramPasswordPersistAcrossUnlock() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        session.contents.tgPassword = "tg-2fa-password"
        try vault.save(session)
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.tgPassword == "tg-2fa-password")
    }

    @Test func telegramPasswordAbsentByDefault() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        #expect(session.contents.tgPassword == nil)
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.tgPassword == nil)
    }

    @Test func shortPasswordRejected() {
        let vault = makeVault()
        defer { cleanup(vault) }
        #expect(throws: VaultError.self) {
            try vault.setup(password: "123")
        }
        #expect(!vault.exists)
    }

    @Test func resetRemovesVaultAndDatabase() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret123")
        try FileManager.default.createDirectory(
            at: vault.directory.appendingPathComponent("td-db"),
            withIntermediateDirectories: true
        )
        vault.reset()
        #expect(!vault.exists)
        #expect(!FileManager.default.fileExists(
            atPath: vault.directory.appendingPathComponent("td-db").path
        ))
    }

    @Test func corruptedFileThrows() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret123")
        try Data("garbage".utf8).write(to: vault.fileURL)
        #expect(throws: VaultError.self) {
            try vault.unlock(password: "secret123")
        }
    }

    @Test func openWithoutPasswordPersistsCredentialsAndDatabaseKey() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.openWithoutPassword()
        #expect(vault.exists)
        #expect(!vault.hasPassword)
        #expect(!session.isPasswordProtected)
        session.contents.apiId = 42
        session.contents.apiHash = "hash"
        try vault.save(session)
        let again = try vault.openWithoutPassword()
        #expect(again.contents.apiId == 42)
        #expect(again.contents.apiHash == "hash")
        #expect(again.contents.dbKeyBase64 == session.contents.dbKeyBase64)
    }

    @Test func setPasswordKeepsDatabaseKeyAndClosesOpenAccess() throws {
        let store = MemoryVaultKeyStore()
        let vault = makeVault(store: store)
        defer { cleanup(vault) }
        let session = try vault.openWithoutPassword()
        let dbKey = session.contents.dbKeyBase64
        try vault.setPassword("secret123", session: session)
        #expect(vault.hasPassword)
        #expect(session.isPasswordProtected)
        #expect(try store.loadKey() == nil)
        #expect(throws: VaultError.self) {
            try vault.openWithoutPassword()
        }
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.dbKeyBase64 == dbKey)
    }

    @Test func shortPasswordDoesNotPromoteEnvelope() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.openWithoutPassword()
        let dbKey = session.contents.dbKeyBase64
        #expect(throws: VaultError.self) {
            try vault.setPassword("123", session: session)
        }
        #expect(!vault.hasPassword)
        #expect(!session.isPasswordProtected)
        let again = try vault.openWithoutPassword()
        #expect(again.contents.dbKeyBase64 == dbKey)
    }

    @Test func changePasswordKeepsDatabaseKey() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        let dbKey = session.contents.dbKeyBase64
        try vault.changePassword(from: "secret123", to: "new-secret", session: session)
        let unlocked = try vault.unlock(password: "new-secret")
        #expect(unlocked.contents.dbKeyBase64 == dbKey)
        #expect(throws: VaultError.self) {
            try vault.unlock(password: "secret123")
        }
    }

    @Test func changePasswordRejectsWrongCurrentAndShortNew() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        let session = try vault.setup(password: "secret123")
        #expect(throws: VaultError.self) {
            try vault.changePassword(from: "wrong-password", to: "new-secret", session: session)
        }
        #expect(throws: VaultError.self) {
            try vault.changePassword(from: "secret123", to: "123", session: session)
        }
        let unlocked = try vault.unlock(password: "secret123")
        #expect(unlocked.contents.dbKeyBase64 == session.contents.dbKeyBase64)
    }

    @Test func corruptedOpenEnvelopeThrows() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.openWithoutPassword()
        try Data("PBX0garbage".utf8).write(to: vault.fileURL)
        #expect(throws: VaultError.self) {
            try vault.openWithoutPassword()
        }
    }

    @Test func passwordWithEmbeddedNulIsNotTruncated() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret\0one")
        #expect(throws: VaultError.self) {
            try vault.unlock(password: "secret\0two")
        }
        let unlocked = try vault.unlock(password: "secret\0one")
        #expect(!unlocked.contents.dbKeyBase64.isEmpty)
    }

    @Test func passwordFileStoresKdfParameters() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret123")
        let data = try Data(contentsOf: vault.fileURL)
        #expect(data.prefix(4) == Data("PBX2".utf8))
        let stored = data.subdata(in: 4..<8).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        #expect(stored == 10_000)
    }

    @Test func unlockUsesIterationsFromTheFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = PasswordVault(directory: directory, iterations: 10_000, keyStore: MemoryVaultKeyStore())
        let session = try writer.setup(password: "secret123")
        let reader = PasswordVault(directory: directory, iterations: 1_000, keyStore: MemoryVaultKeyStore())
        let unlocked = try reader.unlock(password: "secret123")
        #expect(unlocked.contents.dbKeyBase64 == session.contents.dbKeyBase64)
    }

    @Test func resetRemovesEverythingInTheVaultDirectory() throws {
        let vault = makeVault()
        defer { cleanup(vault) }
        _ = try vault.setup(password: "secret123")
        let stray = vault.directory.appendingPathComponent("stray.bin")
        try Data("x".utf8).write(to: stray)
        vault.reset()
        #expect(!FileManager.default.fileExists(atPath: vault.directory.path))
    }
}
