import Foundation
import CryptoKit
import CommonCrypto
import Security

public struct VaultContents: Codable, Sendable {
    public var apiId: Int32?
    public var apiHash: String?
    public var tgPassword: String?
    public var dbKeyBase64: String

    public init(apiId: Int32? = nil, apiHash: String? = nil, tgPassword: String? = nil, dbKeyBase64: String) {
        self.apiId = apiId
        self.apiHash = apiHash
        self.tgPassword = tgPassword
        self.dbKeyBase64 = dbKeyBase64
    }
}

/// The unlocked vault state. Every property is guarded by a lock because
/// password changes run off the main actor while the UI reads the session.
public final class VaultSession: @unchecked Sendable {
    struct State {
        let contents: VaultContents
        let key: SymmetricKey
        let salt: Data
        let isPasswordProtected: Bool
    }

    private let lock = NSLock()
    private var _contents: VaultContents
    private var _key: SymmetricKey
    private var _salt: Data
    private var _isPasswordProtected: Bool

    public var contents: VaultContents {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _contents
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _contents = newValue
        }
    }

    public var key: SymmetricKey {
        lock.lock()
        defer { lock.unlock() }
        return _key
    }

    public var salt: Data {
        lock.lock()
        defer { lock.unlock() }
        return _salt
    }

    /// `false` while the file is still a PBX0 envelope. The session is kept and
    /// saved in place, so the flag has to travel with it.
    public var isPasswordProtected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isPasswordProtected
    }

    public init(
        contents: VaultContents,
        key: SymmetricKey,
        salt: Data,
        isPasswordProtected: Bool = true
    ) {
        _contents = contents
        _key = key
        _salt = salt
        _isPasswordProtected = isPasswordProtected
    }

    func snapshot() -> State {
        lock.lock()
        defer { lock.unlock() }
        return State(
            contents: _contents,
            key: _key,
            salt: _salt,
            isPasswordProtected: _isPasswordProtected
        )
    }

    func adopt(key: SymmetricKey, salt: Data, isPasswordProtected: Bool) {
        lock.lock()
        defer { lock.unlock() }
        _key = key
        _salt = salt
        _isPasswordProtected = isPasswordProtected
    }
}

public enum VaultError: Error, LocalizedError {
    case wrongPassword
    case corrupted
    case keychain
    case tooShort
    case mismatch
    case passwordAlreadySet

    public var errorDescription: String? {
        switch self {
        case .wrongPassword: return "Неверный пароль"
        case .corrupted: return "Файл данных повреждён"
        case .keychain: return "Ошибка доступа к хранилищу ключей"
        case .tooShort: return "Пароль должен быть не короче 6 символов"
        case .mismatch: return "Пароли не совпадают"
        case .passwordAlreadySet: return "Пароль уже задан"
        }
    }
}

/// Holds the AES key for a vault that does not have a user password yet.
/// The key never goes into `progress.dat`.
public protocol VaultKeyStore: Sendable {
    func loadKey() throws -> SymmetricKey?
    func saveKey(_ key: SymmetricKey) throws
    func deleteKey() throws
}

public struct KeychainVaultKeyStore: VaultKeyStore {
    private let service = "com.puzzlebox.vault"
    private let account = "pbx0-key"

    public init() {}

    public func loadKey() throws -> SymmetricKey? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw VaultError.keychain }
        guard let data = item as? Data, data.count == 32 else {
            throw VaultError.corrupted
        }
        return SymmetricKey(data: data)
    }

    public func saveKey(_ key: SymmetricKey) throws {
        let data = key.withUnsafeBytes { Data($0) }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecItemNotFound {
            var add = query
            for (name, value) in attributes {
                add[name] = value
            }
            let added = SecItemAdd(add as CFDictionary, nil)
            guard added == errSecSuccess else { throw VaultError.keychain }
            return
        }
        guard update == errSecSuccess else { throw VaultError.keychain }
    }

    public func deleteKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw VaultError.keychain
        }
    }
}

public struct PasswordVault: Sendable {
    private static let legacyIterations = 600_000

    public let directory: URL
    public let iterations: Int
    private let keyStore: any VaultKeyStore

    public init(
        directory: URL? = nil,
        iterations: Int = 600_000,
        keyStore: (any VaultKeyStore)? = nil
    ) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PuzzleBox", isDirectory: true)
        self.iterations = iterations
        self.keyStore = keyStore ?? KeychainVaultKeyStore()
    }

    public var fileURL: URL {
        directory.appendingPathComponent("progress.dat")
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    /// `true` for a password-wrapped PBX1 or PBX2 file. A missing file and a
    /// PBX0 envelope both still need a password to be chosen.
    public var hasPassword: Bool {
        guard let data = FileManager.default.contents(atPath: fileURL.path), data.count >= 4 else {
            return false
        }
        let magic = data.prefix(4)
        return magic == Data("PBX1".utf8) || magic == Data("PBX2".utf8)
    }

    public func setup(password: String) throws -> VaultSession {
        guard password.count >= 6 else { throw VaultError.tooShort }
        guard !hasPassword else { throw VaultError.passwordAlreadySet }
        let salt = try Self.randomBytes(16)
        let key = try Self.deriveKey(password: password, salt: salt, iterations: iterations)
        let dbKey = SymmetricKey(size: .bits256)
        let dbKeyBase64 = dbKey.withUnsafeBytes { Data($0).base64EncodedString() }
        let session = VaultSession(
            contents: VaultContents(dbKeyBase64: dbKeyBase64),
            key: key,
            salt: salt
        )
        try save(session)
        try keyStore.deleteKey()
        return session
    }

    /// Creates a PBX0 envelope, or opens the existing one. The database key
    /// stays in the file, sealed by a key that lives only in `keyStore`.
    public func openWithoutPassword() throws -> VaultSession {
        guard exists else { return try createWithoutPassword() }
        guard let data = FileManager.default.contents(atPath: fileURL.path), data.count > 4 + 28 else {
            throw VaultError.corrupted
        }
        guard data.prefix(4) == Data("PBX0".utf8) else { throw VaultError.passwordAlreadySet }
        guard let key = try keyStore.loadKey() else { throw VaultError.corrupted }
        let combined = data.subdata(in: 4..<data.count)
        let contents = try Self.openBox(combined, using: key, failure: .corrupted)
        return VaultSession(contents: contents, key: key, salt: Data(), isPasswordProtected: false)
    }

    public func setPassword(_ password: String, session: VaultSession) throws {
        guard password.count >= 6 else { throw VaultError.tooShort }
        guard !session.isPasswordProtected, !hasPassword else { throw VaultError.passwordAlreadySet }
        let salt = try Self.randomBytes(16)
        let key = try Self.deriveKey(password: password, salt: salt, iterations: iterations)
        try rewrap(session, key: key, salt: salt, isPasswordProtected: true)
        try keyStore.deleteKey()
    }

    public func changePassword(from old: String, to new: String, session: VaultSession) throws {
        guard new.count >= 6 else { throw VaultError.tooShort }
        guard session.isPasswordProtected, hasPassword else { throw VaultError.corrupted }
        _ = try unlock(password: old)
        let salt = try Self.randomBytes(16)
        let key = try Self.deriveKey(password: new, salt: salt, iterations: iterations)
        try rewrap(session, key: key, salt: salt, isPasswordProtected: true)
    }

    public func unlock(password: String) throws -> VaultSession {
        guard !password.isEmpty else { throw VaultError.wrongPassword }
        guard let data = FileManager.default.contents(atPath: fileURL.path) else {
            throw VaultError.corrupted
        }
        let magic = data.prefix(4)
        if magic == Data("PBX2".utf8) {
            guard data.count > 24 + 28 else { throw VaultError.corrupted }
            let countBytes = data.subdata(in: 4..<8)
            let storedIterations = countBytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard storedIterations > 0, storedIterations <= 10_000_000 else {
                throw VaultError.corrupted
            }
            let salt = data.subdata(in: 8..<24)
            let combined = data.subdata(in: 24..<data.count)
            let key = try Self.deriveKey(
                password: password,
                salt: salt,
                iterations: Int(storedIterations)
            )
            let contents = try Self.openBox(combined, using: key, failure: .wrongPassword)
            return VaultSession(contents: contents, key: key, salt: salt)
        }
        if magic == Data("PBX1".utf8) {
            guard data.count > 20 + 28 else { throw VaultError.corrupted }
            let salt = data.subdata(in: 4..<20)
            let combined = data.subdata(in: 20..<data.count)
            let key = try Self.deriveKey(
                password: password,
                salt: salt,
                iterations: Self.legacyIterations
            )
            let contents = try Self.openBox(combined, using: key, failure: .wrongPassword)
            return VaultSession(contents: contents, key: key, salt: salt)
        }
        throw VaultError.corrupted
    }

    public func save(_ session: VaultSession) throws {
        try prepareDirectory()
        let state = session.snapshot()
        let plain = try JSONEncoder().encode(state.contents)
        let sealed = try AES.GCM.seal(plain, using: state.key)
        guard let combined = sealed.combined else { throw VaultError.corrupted }
        var out = Data()
        if state.isPasswordProtected {
            guard state.salt.count == 16 else { throw VaultError.corrupted }
            guard iterations > 0, iterations <= Int(UInt32.max) else { throw VaultError.corrupted }
            out.append(Data("PBX2".utf8))
            var bigEndian = UInt32(iterations).bigEndian
            out.append(Data(bytes: &bigEndian, count: MemoryLayout<UInt32>.size))
            out.append(state.salt)
        } else {
            try keyStore.saveKey(state.key)
            out.append(Data("PBX0".utf8))
        }
        out.append(combined)
        #if os(iOS)
        try out.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try out.write(to: fileURL, options: .atomic)
        #endif
    }

    public func reset() {
        try? FileManager.default.removeItem(at: directory)
        try? keyStore.deleteKey()
    }

    private func createWithoutPassword() throws -> VaultSession {
        let key = SymmetricKey(size: .bits256)
        let dbKey = SymmetricKey(size: .bits256)
        let dbKeyBase64 = dbKey.withUnsafeBytes { Data($0).base64EncodedString() }
        let session = VaultSession(
            contents: VaultContents(dbKeyBase64: dbKeyBase64),
            key: key,
            salt: Data(),
            isPasswordProtected: false
        )
        try save(session)
        return session
    }

    private func rewrap(
        _ session: VaultSession,
        key: SymmetricKey,
        salt: Data,
        isPasswordProtected: Bool
    ) throws {
        let previousKey = session.key
        let previousSalt = session.salt
        let previousFlag = session.isPasswordProtected
        session.adopt(key: key, salt: salt, isPasswordProtected: isPasswordProtected)
        do {
            try save(session)
        } catch {
            session.adopt(key: previousKey, salt: previousSalt, isPasswordProtected: previousFlag)
            throw error
        }
    }

    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var dir = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    private static func openBox(
        _ combined: Data,
        using key: SymmetricKey,
        failure: VaultError
    ) throws -> VaultContents {
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: combined)
        } catch {
            throw VaultError.corrupted
        }
        let plain: Data
        do {
            plain = try AES.GCM.open(box, using: key)
        } catch {
            throw failure
        }
        do {
            return try JSONDecoder().decode(VaultContents.self, from: plain)
        } catch {
            throw VaultError.corrupted
        }
    }

    static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let bytes = Array(password.utf8)
        guard !bytes.isEmpty else { throw VaultError.tooShort }
        guard iterations > 0, iterations <= Int(UInt32.max) else { throw VaultError.corrupted }
        var derived = Data(count: 32)
        let status = bytes.withUnsafeBytes { pwRaw -> Int32 in
            salt.withUnsafeBytes { sRaw -> Int32 in
                derived.withUnsafeMutableBytes { dRaw -> Int32 in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwRaw.bindMemory(to: Int8.self).baseAddress,
                        bytes.count,
                        sRaw.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        dRaw.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw VaultError.corrupted }
        return SymmetricKey(data: derived)
    }

    static func randomBytes(_ count: Int) throws -> Data {
        guard count >= 0 else { throw VaultError.corrupted }
        var data = Data(count: count)
        let status = data.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let base = buffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else { throw VaultError.corrupted }
        return data
    }
}
