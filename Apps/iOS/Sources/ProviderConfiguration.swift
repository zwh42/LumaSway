import CLumaSway
import Foundation
import Security

struct ProviderConfiguration: Codable, Equatable, Sendable {
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    static let allowsExternalProviders = false
    #else
    static let allowsExternalProviders = true
    #endif

    static func effective(saved: Data) -> Self {
        guard allowsExternalProviders else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: saved)) ?? Self()
    }

    static let catalog = Result {
        let response = try RustSession.loadProviderCatalog()
        let supported = response.providers.filter { $0.id == "mock" || $0.mobileGroup != nil }
        return ProvidersResponse(catalogVersion: response.catalogVersion, lastReviewed: response.lastReviewed,
                                 providers: supported, advisories: response.advisories)
    }

    var profile = "mock"
    var endpoint = ""
    var model = ""

    var preset: ProviderPreset? { (try? Self.catalog.get())?.providers.first { $0.id == profile } }
    var isLocalAdvisor: Bool { profile == "mock" }
    var requiresKey: Bool { !isLocalAdvisor && preset?.authMethod != "none" }
    var hasFixedEndpoint: Bool {
        guard let preset, let group = preset.mobileGroup else { return false }
        return group != .local && !preset.baseUrl.isEmpty
    }
    var canAttachPhoto: Bool { !isLocalAdvisor && preset?.supportsVision == true && preset?.mobileGroup != nil }
    var requestEndpoint: String { Self.normalizedEndpoint(endpoint) }
    var host: String { URLComponents(string: requestEndpoint)?.host ?? "" }
    var keyAccount: String { "\(profile)|\(requestEndpoint)" }
    var canAuthorizeOpenRouter: Bool {
        guard profile == "openrouter", let preset, preset.supportsBrowserOAuth else { return false }
        return requestEndpoint == preset.baseUrl
    }

    enum ModelSetup: Equatable, Sendable {
        case offlineAdvisor, needsSetup, missingKey, configured
    }

    /// This checks configuration only. Opening Agent never probes a service or loads a key.
    func modelSetup(hasKey: (Self) -> Bool) -> ModelSetup {
        guard Self.allowsExternalProviders, !isLocalAdvisor else { return .offlineAdvisor }
        do { try validate() } catch { return .needsSetup }
        if requiresKey && !hasKey(self) { return .missingKey }
        if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && preset?.defaultModel.isEmpty != false {
            return .needsSetup
        }
        return .configured
    }

    static func normalizedEndpoint(_ endpoint: String) -> String {
        var value = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        if var url = URLComponents(string: value), let scheme = url.scheme, scheme != scheme.lowercased() {
            url.scheme = scheme.lowercased()
            return url.string ?? value
        }
        return value
    }

    func validate() throws {
        if isLocalAdvisor { return }
        guard Self.allowsExternalProviders else { throw ProviderConfigurationError.localAdvisorOnly }
        guard let preset, preset.mobileGroup != nil else { throw ProviderConfigurationError.profile }
        guard let url = URLComponents(string: requestEndpoint),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              url.scheme == "https" ||
                  (url.scheme == "http" && ["localhost", "127.0.0.1", "[::1]"].contains(host.lowercased())) else {
            throw ProviderConfigurationError.endpoint
        }
        if preset.mobileGroup == .local, !["localhost", "127.0.0.1", "[::1]"].contains(host.lowercased()) {
            throw ProviderConfigurationError.localEndpoint
        }
        if hasFixedEndpoint, requestEndpoint != preset.baseUrl {
            throw ProviderConfigurationError.providerEndpoint
        }
    }
}

struct OpenRouterCodeLogin: Decodable, Identifiable, Sendable {
    let id = UUID()
    let authorizationURL: URL
    private let codeVerifier: String

    enum CodingKeys: String, CodingKey {
        case authorizationURL = "authorizationUrl"
        case codeVerifier
    }

    enum Failure: Error { case begin, redeem }

    static func begin() throws -> Self {
        guard ProviderConfiguration.allowsExternalProviders,
              let raw = lumasway_auth_openrouter_code_login_json() else { throw Failure.begin }
        defer { lumasway_string_free(raw) }
        return try JSONDecoder().decode(Self.self, from: Data(String(cString: raw).utf8))
    }

    func redeem(_ code: String) async throws -> String {
        guard ProviderConfiguration.allowsExternalProviders else { throw Failure.redeem }
        let apiKey = try await Task.detached(priority: .userInitiated) {
            let result = code.withCString { codePointer in
                codeVerifier.withCString { verifierPointer in
                    lumasway_auth_redeem_openrouter_code(codePointer, verifierPointer)
                }
            }
            guard let result else { throw Failure.redeem }
            defer { lumasway_string_free(result) }
            return String(cString: result)
        }.value
        try Task.checkCancellation()
        return apiKey
    }
}

enum MobileProviderGroup: CaseIterable, Hashable {
    case local, openAPI

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .openAPI: language.text("API providers", "开放 API")
        case .local: language.text("Local services", "本机服务")
        }
    }
}

extension ProviderPreset {
    var mobileGroup: MobileProviderGroup? {
        guard policyStatus == "official" else { return nil }
        if category == "local", authMethod == "none" { return .local }
        guard category == "openPlatformApi", acceptsApiKey else { return nil }
        return .openAPI
    }
}

enum ProviderConfigurationError: LocalizedError {
    case endpoint, localEndpoint, providerEndpoint, profile, missingKey, keychain(OSStatus)
    case localAdvisorOnly
}

struct ProviderIssue: Equatable {
    enum Recovery: Equatable {
        case settings
        case retry(String)
    }

    let message: String
    var recovery: Recovery? = nil

    static func from(_ error: Error, language: AppLanguage, retryPrompt: String? = nil) -> Self {
        let retry = retryPrompt.map(Recovery.retry)
        if let configuration = error as? ProviderConfigurationError {
            switch configuration {
            case .localAdvisorOnly:
                return Self(message: language.text("This version uses the on-device photo advisor.",
                                                   "此版本使用本机画面顾问。"))
            case .endpoint:
                return Self(message: language.text("Use an HTTPS endpoint or HTTP on localhost.",
                                                   "请使用 HTTPS 端点，或使用本机 HTTP 端点。"), recovery: .settings)
            case .localEndpoint:
                return Self(message: language.text("Use a loopback address for a model running on this device.",
                                                   "本机模型请使用回环地址。"), recovery: .settings)
            case .providerEndpoint:
                return Self(message: language.text("Open Settings and save the provider’s catalog endpoint.",
                                                   "请打开设置，保存目录中该服务商的端点。"), recovery: .settings)
            case .profile:
                return Self(message: language.text("Choose an API key provider or the local advisor in Settings.",
                                                   "请在设置中选择支持 API 密钥的服务商或本地画面顾问。"), recovery: .settings)
            case .missingKey:
                return Self(message: language.text("Save an API key in Agent settings first.",
                                                   "请先在 Agent 设置中保存 API 密钥。"), recovery: .settings)
            case .keychain:
                return Self(message: language.text("Check the provider settings and try again.",
                                                   "请检查服务商设置后重试。"), recovery: .settings)
            }
        }
        if let failure = error as? AgentPlanFailure {
            switch (failure.exitCode, failure.httpStatus) {
            case (4, _):
                return Self(message: language.text("The provider refused access. Check the key and model permissions.",
                                                   "服务商拒绝访问。请检查密钥和模型权限。"), recovery: .settings)
            case (_, 429):
                return Self(message: language.text("The provider is rate limiting requests. Wait a moment and retry.",
                                                   "服务商请求过于频繁，请稍候重试。"), recovery: retry)
            case (_, 408), (_, 504):
                return Self(message: language.text("The provider took too long to respond.", "服务商响应超时。"), recovery: retry)
            case (_, 400..<500):
                return Self(message: language.text("The provider rejected the request. Check the endpoint and model.",
                                                   "服务商拒绝了本次请求。请检查端点和模型。"), recovery: .settings)
            case (_, 500..<600):
                return Self(message: language.text("The provider is temporarily unavailable.", "服务商暂时不可用。"), recovery: retry)
            case (5, _):
                return Self(message: language.text("Could not reach the provider. Check your connection and endpoint.",
                                                   "无法连接到服务商。请检查网络和端点。"), recovery: retry)
            case (2, _), (3, _):
                return Self(message: language.text("The provider did not return a usable edit proposal.",
                                                   "服务商返回的调色方案无法使用。"), recovery: retry)
            case (6, _):
                return Self(message: language.text("The photo changed. Retry from the current edit.",
                                                   "照片已有新的编辑，可在当前版本上重试。"), recovery: retry)
            default: break
            }
        }
        return Self(message: language.text("Could not prepare an edit proposal.", "无法生成调色方案。"), recovery: retry)
    }
}

struct ProviderModelDiscovery: Sendable {
    func list(_ configuration: ProviderConfiguration, key: String?) async throws -> [String] {
        try configuration.validate()
        guard !configuration.isLocalAdvisor else { return [] }
        if configuration.requiresKey, key?.isEmpty != false { throw ProviderConfigurationError.missingKey }
        let models = try await Task.detached(priority: .userInitiated) {
            try RustSession.discoverProviderModels(profile: configuration.profile, baseUrl: configuration.requestEndpoint, apiKey: key)
        }.value
        try Task.checkCancellation()
        return Set(models.map(\.id).filter { !$0.isEmpty }).sorted()
    }
}

struct ProviderKeyStore: Sendable {
    private let service = "com.lumasway.ios.agent"

    private func query(_ configuration: ProviderConfiguration) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: configuration.keyAccount,
         kSecAttrSynchronizable as String: kCFBooleanFalse!]
    }

    func contains(for configuration: ProviderConfiguration) -> Bool {
        SecItemCopyMatching(query(configuration) as CFDictionary, nil) == errSecSuccess
    }

    func load(for configuration: ProviderConfiguration) throws -> String? {
        var request = query(configuration)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw ProviderConfigurationError.keychain(status) }
        return (item as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    func save(_ key: String, for configuration: ProviderConfiguration) throws {
        let request = query(configuration)
        let values = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(request as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var insert = request
            insert[kSecValueData as String] = Data(key.utf8)
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ProviderConfigurationError.keychain(status) }
    }

    func delete(for configuration: ProviderConfiguration) throws {
        let status = SecItemDelete(query(configuration) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderConfigurationError.keychain(status) }
    }
}
