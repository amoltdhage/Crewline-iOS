import Foundation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif
import OSLog
import Security

/// Keychain wrapper storing JWT credentials with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
/// (Architecture §1.10). Never logs or persists tokens outside the Keychain.
public final class KeychainService: KeychainServiceProtocol, @unchecked Sendable {
    public static let shared = KeychainService()
    private let service = "io.crewline.app.auth"
    private let lock = NSLock()

    public init() {}

    public func save(_ data: Data, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try deleteUnlocked(forKey: key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            throw DomainError.persistenceFailure("Keychain save failed (OSStatus \(status))")
        }
    }

    public func read(forKey key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: kCFBooleanTrue as Any,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw DomainError.persistenceFailure("Keychain read failed (OSStatus \(status))")
        }
        return result as? Data
    }

    public func delete(forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        try deleteUnlocked(forKey: key)
    }

    public func purgeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw DomainError.persistenceFailure("Keychain purge failed (OSStatus \(status))")
        }
    }

    private func deleteUnlocked(forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw DomainError.persistenceFailure("Keychain delete failed (OSStatus \(status))")
        }
    }
}

/// In-memory isolated Keychain double for unit tests (Roadmap Phase 0).
public final class TestKeychainService: KeychainServiceProtocol, @unchecked Sendable {
    private var storage: [String: Data] = [:]
    private let lock = NSLock()
    public var stripOnRead: Bool

    public init(stripOnRead: Bool = false) {
        self.stripOnRead = stripOnRead
    }

    public func save(_ data: Data, forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[key] = data
    }

    public func read(forKey key: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        if stripOnRead {
            return nil
        }
        return storage[key]
    }

    public func delete(forKey key: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }

    public func purgeAll() throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }
}

/// Manages JWT session lifecycle, Keychain storage, and 5-minute biometric re-lock (PRD §12).
public actor AuthService: AuthServiceProtocol {
    private let keychain: KeychainServiceProtocol
    private let sessionKey = "crewline.user.session"
    private let logger = Logger(subsystem: "io.crewline.app", category: "Auth")

    private var cachedSession: AuthSession?
    private var lastBackgroundedAt: Date?
    private var isBiometricUnlocked = true
    private let biometricGraceSeconds: TimeInterval = 300 // 5 minutes per PRD §12

    public init(keychain: KeychainServiceProtocol) {
        self.keychain = keychain
        if let data = try? keychain.read(forKey: sessionKey),
           let decoded = try? JSONDecoder().decode(AuthSession.self, from: data) {
            self.cachedSession = decoded
        }
    }

    public func currentSession() async -> AuthSession? {
        cachedSession
    }

    public func signIn(email: String, password: String) async throws -> AuthSession {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty, password.count >= 4 else {
            throw DomainError.validationFailed("Enter a valid email and password (min 4 characters).")
        }
        let user = DemoDataSeeder.allUsers.first { $0.email.lowercased() == normalized }
            ?? User(
                id: "usr_\(abs(normalized.hashValue))",
                name: normalized.split(separator: "@").first.map { String($0).capitalized } ?? "Technician",
                email: normalized,
                role: .technician
            )
        return try persistSession(for: user)
    }

    public func signInDemo(role: UserRole) async throws -> AuthSession {
        let user: User
        switch role {
        case .technician: user = DemoDataSeeder.techMarco
        case .dispatcher: user = DemoDataSeeder.dispatcherPriya
        case .manager: user = DemoDataSeeder.managerDana
        case .admin: user = DemoDataSeeder.adminAlex
        }
        return try persistSession(for: user)
    }

    public func refreshSession() async throws -> AuthSession {
        guard let existing = cachedSession else {
            throw DomainError.unauthorized("No active session to refresh.")
        }
        return try persistSession(for: existing.user)
    }

    public func signOut() async throws {
        cachedSession = nil
        lastBackgroundedAt = nil
        isBiometricUnlocked = true
        try keychain.delete(forKey: sessionKey)
        logger.debug("User signed out and Keychain session cleared.")
    }

    public func recordBackgroundTimestamp(at date: Date) async {
        lastBackgroundedAt = date
    }

    public func needsBiometricUnlock(now: Date) async -> Bool {
        guard cachedSession != nil else { return false }
        if !isBiometricUnlocked { return true }
        if let bg = lastBackgroundedAt, now.timeIntervalSince(bg) >= biometricGraceSeconds {
            isBiometricUnlocked = false
            return true
        }
        return false
    }

    public func markBiometricUnlocked() async {
        isBiometricUnlocked = true
        lastBackgroundedAt = nil
    }

    private func persistSession(for user: User) throws -> AuthSession {
        let now = Date()
        let session = AuthSession(
            accessToken: "jwt.access.\(ULIDGenerator.generate(date: now))",
            refreshToken: "jwt.refresh.\(ULIDGenerator.generate(date: now))",
            user: user,
            expiresAt: now.addingTimeInterval(900) // 15 min access token per PRD §10
        )
        let data = try JSONEncoder().encode(session)
        try keychain.save(data, forKey: sessionKey)
        cachedSession = session
        isBiometricUnlocked = true
        lastBackgroundedAt = nil
        return session
    }

    #if canImport(LocalAuthentication) && os(iOS)
    public nonisolated func authenticateWithBiometrics(reason: String = "Unlock your Crewline field session") async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
    #endif
}
