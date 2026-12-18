import Foundation

/// Serializes Keychain operations across model discovery, connection tests and AI requests.
/// Only successful reads and writes populate the process-local cache.
actor ProviderKeySession {
    typealias Read = @Sendable (String, String) throws -> String?
    typealias Write = @Sendable (String, String, String) -> Bool
    typealias Delete = @Sendable (String, String) -> Bool

    private let renew: HFLogin.Renew
    private let read: Read
    private let write: Write
    private let delete: Delete
    private var keys: [String: String] = [:]

    init(read: @escaping Read = KeychainVault.readKey,
         write: @escaping Write = KeychainVault.saveKey,
         delete: @escaping Delete = KeychainVault.removeKey,
         renew: @escaping HFLogin.Renew = RustSession.refreshHFLogin) {
        self.renew = renew
        self.read = read
        self.write = write
        self.delete = delete
    }

    func key(for provider: String, endpoint: String) throws -> String? {
        let account = KeychainVault.accountIdentifier(forProvider: provider, endpoint: endpoint)
        guard let raw = try keys[account] ?? read(provider, endpoint) else { return nil }
        if let login = try HFLogin.stored(raw, provider: provider, endpoint: endpoint) {
            // The actor serializes a rotating refresh, including its Keychain write.
            // Keep the renewal credential out of the in-process key cache.
            let next = try login.current(renew: renew)
            if next != login, !write(try next.encoded(), provider, endpoint) { throw HFLogin.Failure.retry }
            return next.access
        }
        keys[account] = raw
        return raw
    }

    func saveLogin(_ login: HFLogin, endpoint: String) -> Bool {
        guard endpoint == "https://router.huggingface.co/v1", let stored = try? login.encoded(),
              write(stored, "huggingface", endpoint) else { return false }
        keys.removeValue(forKey: KeychainVault.accountIdentifier(forProvider: "huggingface", endpoint: endpoint))
        return true
    }

    func save(_ raw: String, for provider: String, endpoint: String) -> Bool {
        let clean = KeychainVault.sanitizeKey(raw)
        guard !clean.isEmpty, write(clean, provider, endpoint) else { return false }
        keys[KeychainVault.accountIdentifier(forProvider: provider, endpoint: endpoint)] = clean
        return true
    }

    func remove(for provider: String, endpoint: String) -> Bool {
        let removed = delete(provider, endpoint)
        keys.removeValue(forKey: KeychainVault.accountIdentifier(forProvider: provider, endpoint: endpoint))
        return removed
    }

    func clear() {
        keys.removeAll()
    }
}
