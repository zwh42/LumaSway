import Foundation
import LocalAuthentication
import Security

struct KeychainReadError: Error {
    let status: OSStatus

    func message(for lang: AppLanguage) -> String {
        if status == errSecUserCanceled || status == errSecAuthFailed {
            return lang == .zhCN
                ? "钥匙串未授权读取已存的 API Key。请重试，并在系统弹窗中允许弄影访问。"
                : "Keychain access was declined. Retry and allow LumaSway to read the saved API key."
        }
        return lang == .zhCN
            ? "无法读取钥匙串中的 API Key（\(status)）。请确认钥匙串已解锁后重试。"
            : "Could not read the API key from Keychain (\(status)). Check that the keychain is unlocked and retry."
    }
}

public enum KeychainVault {
    private static let service = "com.lumasway.byok"

    public static func sanitizeKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func accountIdentifier(forProvider provider: String, endpoint: String) -> String {
        "\(provider.lowercased())|\(endpoint.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// Builds a strictly local, non-iCloud-synced Keychain query scoped to (provider, endpoint).
    static func baseQuery(provider: String, endpoint: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountIdentifier(forProvider: provider, endpoint: endpoint),
            kSecAttrSynchronizable as String: kCFBooleanFalse!,
        ]
    }

    /// Builds local-only insert attributes (never uploaded or synced to iCloud; readable only when unlocked).
    static func insertAttributes(keyData: Data, provider: String, endpoint: String) -> [String: Any] {
        var attrs = baseQuery(provider: provider, endpoint: endpoint)
        attrs[kSecValueData as String] = keyData
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return attrs
    }

    public static func saveKey(_ key: String, forProvider provider: String, endpoint: String) -> Bool {
        let clean = sanitizeKey(key)
        guard !clean.isEmpty, let data = clean.data(using: .utf8) else { return false }
        let query = baseQuery(provider: provider, endpoint: endpoint)
        let values: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        let insert = insertAttributes(keyData: data, provider: provider, endpoint: endpoint)
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    public static func hasKey(forProvider provider: String, endpoint: String) -> Bool {
        // Settings needs only the presence of the item, never permission to read its secret.
        let context = LAContext()
        context.interactionNotAllowed = true
        var query = baseQuery(provider: provider, endpoint: endpoint)
        query[kSecUseAuthenticationContext as String] = context
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnAttributes as String] = true
        var attributes: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &attributes)
        // A protected item may need the user's approval when it is actually read.
        // Keep the connection available without prompting during startup.
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    public static func removeKey(forProvider provider: String, endpoint: String) -> Bool {
        let status = SecItemDelete(baseQuery(provider: provider, endpoint: endpoint) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    public static func loadKey(forProvider provider: String, endpoint: String) -> String? {
        try? readKey(forProvider: provider, endpoint: endpoint)
    }

    static func readKey(forProvider provider: String, endpoint: String) throws -> String? {
        var query = baseQuery(provider: provider, endpoint: endpoint)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainReadError(status: status) }
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { throw KeychainReadError(status: errSecDecode) }
        return key
    }
}

/// An OAuth item is one atomic Keychain value. The space in the prefix makes
/// it invalid as a raw bearer token, including on older app versions.
struct HFLogin: Codable, Equatable, Sendable {
    enum Failure: Error {
        case signIn, retry, invalid
        func message(_ language: AppLanguage) -> String {
            if case .retry = self {
                return language == .zhCN ? "暂时无法续期，请稍后重试。已保留原登录。" : "Could not renew access. Your saved login is intact. Try again later."
            }
            return language == .zhCN ? "登录已失效，请在设置中重新授权。" : "Your login is no longer valid. Sign in again in Settings."
        }
    }
    private static let prefix = "LumaSway-HF/1 "
    let client: String
    let access: String
    let refresh: String?
    let expires: UInt64?

    init(client: String, result: RustSession.PrivateDeviceGrant) throws {
        guard result.status == "authorized", let access = result.accessToken else { throw Failure.signIn }
        self.client = client
        self.access = access
        self.refresh = result.refreshToken
        self.expires = result.expiresAt
        try validate()
    }

    private func validate() throws {
        guard RustSession.validPublicClientID(client),
              [access, refresh].compactMap({ $0 }).allSatisfy({
                  (1...8192).contains($0.utf8.count) && $0.utf8.allSatisfy { (33...126).contains($0) }
              }) else { throw Failure.invalid }
    }

    func encoded() throws -> String {
        Self.prefix + (try JSONEncoder().encode(self)).base64EncodedString()
    }

    static func stored(_ raw: String, provider: String, endpoint: String) throws -> Self? {
        guard raw.hasPrefix(prefix) else { return nil }
        guard provider == "huggingface", endpoint == "https://router.huggingface.co/v1",
              let data = Data(base64Encoded: String(raw.dropFirst(prefix.count))),
              let login = try? JSONDecoder().decode(Self.self, from: data) else { throw Failure.invalid }
        try login.validate()
        return login
    }

    typealias Renew = @Sendable (String, String) throws -> RustSession.PrivateDeviceGrant

    func current(now: UInt64 = UInt64(Date().timeIntervalSince1970),
                 renew: Renew = RustSession.refreshHFLogin) throws -> Self {
        guard let expires, expires <= now + 60 else { return self }
        guard let refresh else {
            guard expires > now else { throw Failure.signIn }
            return self
        }
        let grant: RustSession.PrivateDeviceGrant
        do { grant = try renew(client, refresh) }
        catch { throw Failure.retry }
        return try Self(client: client, result: grant)
    }
}
