import Foundation

/// Serializes Keychain operations across model discovery, connection tests and AI requests.
/// Only successful reads and writes populate the process-local cache.
actor ProviderKeySession {
    typealias Read = @Sendable (String, String) throws -> String?
    typealias Write = @Sendable (String, String, String) -> Bool
    typealias Delete = @Sendable (String, String) -> Bool

    private let read: Read
    private let write: Write
    private let delete: Delete
    private var keys: [String: String] = [:]

    init(read: @escaping Read = KeychainVault.readKey,
         write: @escaping Write = KeychainVault.saveKey,
         delete: @escaping Delete = KeychainVault.removeKey) {
        self.read = read
        self.write = write
        self.delete = delete
    }

    func key(for provider: String, endpoint: String) throws -> String? {
        let account = KeychainVault.accountIdentifier(forProvider: provider, endpoint: endpoint)
        if let cached = keys[account] { return cached }
        let key = try read(provider, endpoint)
        keys[account] = key
        return key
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
