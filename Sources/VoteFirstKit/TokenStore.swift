import Foundation

#if canImport(Security)
import Security
#endif

/// Where the anonymous voter token lives between launches, deliberately not user defaults, which is a required reason API for every host.
public protocol TokenStore: Sendable {
    func token(forProject project: String) -> String?
    func setToken(_ token: String?, forProject project: String)
    /// Whether the last read was refused rather than answered, which is not the same as there being no token.
    var lastReadWasRefused: Bool { get }
}

public extension TokenStore {
    var lastReadWasRefused: Bool { false }
}

public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private var tokens: [String: String] = [:]
    private let lock = NSLock()

    public init() {}

    public func token(forProject project: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return tokens[project]
    }

    public func setToken(_ token: String?, forProject project: String) {
        lock.lock()
        defer { lock.unlock() }
        tokens[project] = token
    }
}

/// A file in the application support directory, the fallback for a build that cannot reach the keychain, such as an unsigned one.
public final class FileTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()

    public init() {}

    public func token(forProject project: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = url(project), let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String?, forProject project: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = url(project) else { return }
        guard let token, let data = token.data(using: .utf8) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        #if canImport(Security)
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try? data.write(to: url, options: .atomic)
        #endif
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func url(_ project: String) -> URL? {
        VoteFirstStorage.directory(project: project)?.appendingPathComponent("voter.token")
    }
}

#if canImport(Security)
public final class KeychainTokenStore: TokenStore, @unchecked Sendable {
    private let service: String
    private let fallback = FileTokenStore()
    private let lock = NSLock()
    private var keychainRefused = false
    private var readRefused = false

    /// Set when the device was locked, which is why the item could not be read; the caller must not read that as "no token".
    public var lastReadWasRefused: Bool {
        lock.lock()
        defer { lock.unlock() }
        return readRefused
    }

    public init(service: String = "com.votefirst.sdk") {
        self.service = service
    }

    /// kSecUseDataProtectionKeychain is required: the old file based keychain prompts, and that call never returns in a process with no window.
    private func query(_ project: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: project,
            kSecUseDataProtectionKeychain as String: true
        ]
    }

    private var usable: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !keychainRefused
    }

    private func refuse() {
        lock.lock()
        keychainRefused = true
        lock.unlock()
    }

    public func token(forProject project: String) -> String? {
        guard usable else { return fallback.token(forProject: project) }

        var query = query(project)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecMissingEntitlement || status == errSecNotAvailable {
            refuse()
            return fallback.token(forProject: project)
        }
        // The item is stored kSecAttrAccessibleAfterFirstUnlock, so before the
        // first unlock after a reboot it exists and cannot be read. Answering nil
        // there is indistinguishable from having no token, and the caller minted a
        // second voter and cast this reader's votes as a stranger for the session.
        lock.lock()
        readRefused = status == errSecInteractionNotAllowed
        lock.unlock()
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String?, forProject project: String) {
        guard usable else { return fallback.setToken(token, forProject: project) }

        let query = query(project)
        guard let token, let data = token.data(using: .utf8) else {
            let status = SecItemDelete(query as CFDictionary)
            if status == errSecMissingEntitlement || status == errSecNotAvailable {
                refuse()
                fallback.setToken(nil, forProject: project)
            }
            return
        }

        let attributes: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess {
            return
        }

        var insert = query
        insert[kSecValueData as String] = data
        // Readable before first unlock, because a write queued on a previous launch is flushed as soon as the process starts.
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(insert as CFDictionary, nil)
        if status == errSecMissingEntitlement || status == errSecNotAvailable {
            refuse()
            fallback.setToken(token, forProject: project)
        }
    }
}
#endif

/// The store a client uses when the caller does not supply one.
public func defaultTokenStore() -> TokenStore {
    #if canImport(Security)
    return KeychainTokenStore()
    #else
    return FileTokenStore()
    #endif
}
