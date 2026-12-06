import Foundation
import Security

struct ProviderConfiguration: Codable, Equatable, Sendable {
    var profile = "mock"
    var endpoint = ""
    var model = ""

    var isLocalAdvisor: Bool { profile == "mock" }
    var host: String { URLComponents(string: endpoint)?.host ?? "" }
    var keyAccount: String { "\(profile)|\(endpoint)" }

    func validate() throws {
        if isLocalAdvisor { return }
        guard let url = URLComponents(string: endpoint),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              url.scheme?.lowercased() == "https" ||
                  (url.scheme?.lowercased() == "http" && ["localhost", "127.0.0.1", "::1"].contains(host.lowercased())) else {
            throw ProviderConfigurationError.endpoint
        }
    }
}

enum ProviderConfigurationError: LocalizedError {
    case endpoint, missingKey, keychain(OSStatus)
    case modelList(Int)

    var errorDescription: String? {
        switch self {
        case .endpoint: String(localized: "Use an HTTPS endpoint, or HTTP on localhost.")
        case .missingKey: String(localized: "Save an API key in Agent settings first.")
        case .keychain(let status): SecCopyErrorMessageString(status, nil) as String? ?? "Keychain (\(status))"
        case .modelList(let status): String(localized: "Couldn’t load the model list (HTTP \(status)). Enter a model ID instead.")
        }
    }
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
            case .endpoint:
                return Self(message: language.text("Use an HTTPS endpoint or HTTP on localhost.",
                                                   "请使用 HTTPS 端点，或使用本机 HTTP 端点。"), recovery: .settings)
            case .missingKey:
                return Self(message: language.text("Save an API key in Agent settings first.",
                                                   "请先在 Agent 设置中保存 API 密钥。"), recovery: .settings)
            case .keychain, .modelList:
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

final class ProviderModelDiscovery: NSObject, URLSessionTaskDelegate, Sendable {
    func list(_ configuration: ProviderConfiguration, key: String?) async throws -> [String] {
        try configuration.validate()
        guard !configuration.isLocalAdvisor, let base = URL(string: configuration.endpoint) else { return [] }
        let transport = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { transport.finishTasksAndInvalidate() }
        var request = URLRequest(url: base.appending(path: "models"), timeoutInterval: 12)
        if let key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (body, response) = try await transport.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw ProviderConfigurationError.modelList(status) }
        struct Listing: Decodable {
            struct Model: Decodable { let id: String }
            let data: [Model]
        }
        let listing = try JSONDecoder().decode(Listing.self, from: body)
        return Set(listing.data.map(\.id).filter { !$0.isEmpty }).sorted()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}

struct ProviderKeyStore: Sendable {
    private let service = "com.lumasway.ios.agent"

    private func query(_ configuration: ProviderConfiguration) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: configuration.keyAccount]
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
