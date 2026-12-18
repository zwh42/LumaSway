import CLumaSway
import Foundation
import Security
import StoreKit
import Synchronization

struct ProviderConfiguration: Codable, Equatable, Sendable {
    static func eligibleStorefront(_ code: String?) -> Bool {
        guard let code, code.utf8.count == 3, code.utf8.allSatisfy({ (65...90).contains($0) }) else { return false }
        return code != "CHN"
    }

    // Never infer App Store territory from the language, time zone or device locale.
    // Simulator fixtures exercise the same gate without requiring an App Store account.
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    static let allowsExternalProviders = false
    #elseif targetEnvironment(simulator)
    static let allowsExternalProviders = eligibleStorefront(ProcessInfo.processInfo.environment["LUMASWAY_TEST_STOREFRONT"] ?? "USA")
    #else
    private static let allowed = Mutex(false)
    static var allowsExternalProviders: Bool { allowed.withLock { $0 } }
    #endif

    static func monitorStorefront(_ changed: @MainActor (Bool) -> Void) async {
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY && !targetEnvironment(simulator)
        func refresh() async {
            let eligible = eligibleStorefront(await Storefront.current?.countryCode)
            guard !Task.isCancelled else { return }
            allowed.withLock { $0 = eligible }
            await changed(eligible)
        }
        await refresh()
        for await _ in Storefront.updates { await refresh() }
        #endif
    }

    static func checkBeforeConnection() async throws {
        guard allowsExternalProviders else { throw ProviderConfigurationError.localAdvisorOnly }
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY && !targetEnvironment(simulator)
        guard eligibleStorefront(await Storefront.current?.countryCode) else {
            throw ProviderConfigurationError.localAdvisorOnly
        }
        #endif
        try Task.checkCancellation()
    }

    static func effective(saved: Data) -> Self {
        guard allowsExternalProviders else { return Self() }
        guard let value = try? JSONDecoder().decode(Self.self, from: saved),
              value.preset?.mobileGroup == .openAPI, value.requiresKey else { return Self() }
        #if LUMASWAY_REVIEWED_BYOK
        guard value.eligibleAccount == true, (try? value.validate()) != nil else { return Self() }
        #endif
        return value
    }

    static let catalog = Result {
        let response = try RustSession.loadProviderCatalog()
        let supported = response.providers.filter(MobileAPI.available)
        return ProvidersResponse(catalogVersion: response.catalogVersion, lastReviewed: response.lastReviewed,
                                 providers: supported, advisories: response.advisories)
    }

    var profile = ""
    var endpoint = ""
    var model = ""
    var eligibleAccount: Bool?
    var oneTimeKey: Bool?
    var usesOneTimeKey: Bool { requiresKey && oneTimeKey == true }

    var preset: ProviderPreset? { (try? Self.catalog.get())?.providers.first { $0.id == profile } }
    var isUnconfigured: Bool { profile.isEmpty || profile == "mock" }
    var requiresKey: Bool { !isUnconfigured && preset?.authMethod != "none" }
    var hasFixedEndpoint: Bool {
        guard let preset, let group = preset.mobileGroup else { return false }
        return group != .local && !preset.baseUrl.isEmpty
    }
    // Optional for older saved settings. Permission is scoped to the exact model
    // and destination, never inherited from a previous connection.
    struct PhotoOption: Codable, Equatable, Sendable {
        let account: String
        let model: String
        let declaredInput: Bool?
        var enabled: Bool
    }
    var photoOption: PhotoOption?
    var selectedModel: String {
        let id = model.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty ? preset?.defaultModel ?? "" : id
    }

    private var matchingOption: PhotoOption? {
        guard photoOption?.account == keyAccount, photoOption?.model == selectedModel else { return nil }
        return photoOption
    }

    /// nil means unknown. Never use a provider-wide flag for an arbitrary model.
    var imageInput: Bool? {
        guard !isUnconfigured, let preset, preset.mobileGroup != nil, !selectedModel.isEmpty,
              !requestEndpoint.isEmpty else { return nil }
        if preset.interactivePlan {
            return requestEndpoint == preset.baseUrl && selectedModel == preset.defaultModel && preset.supportsVision
        }
        if let declared = matchingOption?.declaredInput { return declared }
        guard hasFixedEndpoint, requestEndpoint == preset.baseUrl,
              selectedModel == preset.defaultModel else { return nil }
        return preset.supportsVision ? true : nil
    }

    var canAttachPhoto: Bool { matchingOption?.enabled == true && imageInput == true }

    mutating func updateImageInput(from models: [DiscoveredModel]) {
        let declared = models.first { $0.id == selectedModel }?.declaredImageInput
        let wasEnabled = canAttachPhoto
        photoOption = PhotoOption(account: keyAccount, model: selectedModel, declaredInput: declared, enabled: false)
        setPhotoPermission(wasEnabled)
    }

    mutating func setPhotoPermission(_ enabled: Bool) {
        photoOption = PhotoOption(account: keyAccount, model: selectedModel,
                                  declaredInput: matchingOption?.declaredInput, enabled: enabled && imageInput == true)
    }

    var requestEndpoint: String { Self.normalizedEndpoint(endpoint) }
    var host: String { URLComponents(string: requestEndpoint)?.host ?? "" }
    var keyAccount: String { "\(profile)|\(requestEndpoint)" }
    var canAuthorizeDevice: Bool {
        profile == "huggingface" && !usesOneTimeKey && preset?.supportsDeviceOAuth == true
            && hasFixedEndpoint && requestEndpoint == preset?.baseUrl
    }

    var canAuthorizeOpenRouter: Bool {
        guard profile == "openrouter", let preset, preset.supportsBrowserOAuth else { return false }
        return requestEndpoint == preset.baseUrl
    }

    enum ModelSetup: Equatable, Sendable {
        case needsSetup, missingKey, configured
    }

    /// This checks configuration only. Opening Agent never probes a service or loads a key.
    func modelSetup(hasKey: (Self) -> Bool) -> ModelSetup {
        guard Self.allowsExternalProviders, !isUnconfigured else { return .needsSetup }
        do { try validate() } catch { return .needsSetup }
        if requiresKey && !usesOneTimeKey && !hasKey(self) { return .missingKey }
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
        if AgentAccess.looksLikeSecret(model) || AgentAccess.looksLikeSecret(endpoint) { throw AgentSecurityError.secret }
        if isUnconfigured { throw ProviderConfigurationError.missingKey }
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
        defer { lumasway_secret_free(raw) }
        return try JSONDecoder().decode(Self.self, from: Data(String(cString: raw).utf8))
    }

    func redeem(_ code: String) async throws -> String {
        try await ProviderConfiguration.checkBeforeConnection()
        let grant = AgentAccess.generation
        let apiKey = try await Task.detached(priority: .userInitiated) {
            try AgentAccess.check(grant)
            let result = code.withCString { codePointer in
                codeVerifier.withCString { verifierPointer in
                    lumasway_auth_redeem_openrouter_code(codePointer, verifierPointer)
                }
            }
            guard let result else { throw Failure.redeem }
            defer { lumasway_secret_free(result) }
            return String(cString: result)
        }.value
        try Task.checkCancellation()
        try AgentAccess.check(grant)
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
        guard category == "openPlatformApi" || interactivePlan, acceptsApiKey else { return nil }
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

    static func from(_ error: Error, language: AppLanguage, retryPrompt: String? = nil,
                     extendedWait: Bool = false) -> Self {
        if error is PhotoEditsOnly { return Self(message: AppStrings(language).photoEditsOnly) }
        if let failure = error as? HFLogin.Failure {
            if case .retry = failure { return Self(message: failure.message(language), recovery: retryPrompt.map(Recovery.retry)) }
            return Self(message: failure.message(language), recovery: .settings)
        }
        if let security = error as? AgentSecurityError {
            return Self(message: security.message(language), recovery: .settings)
        }
        let retry = retryPrompt.map(Recovery.retry)
        if let configuration = error as? ProviderConfigurationError {
            switch configuration {
            case .localAdvisorOnly:
                return Self(message: language.text("Agent is unavailable for this version or App Store region.",
                                                   "此版本或 App Store 地区暂不支持 Agent。"))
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
                return Self(message: language.text("Choose your API key provider in Settings.",
                                                   "请在设置中选择支持 API 密钥的服务商。"), recovery: .settings)
            case .missingKey:
                return Self(message: language.text("Save an API key in Agent settings first.",
                                                   "请先在 Agent 设置中保存 API 密钥。"), recovery: .settings)
            case .keychain:
                return Self(message: language.text("Check the provider settings and try again.",
                                                   "请检查服务商设置后重试。"), recovery: .settings)
            }
        }
        if let failure = error as? AgentPlanFailure {
            if failure.isTimeout {
                let reason: String
                switch failure.httpStatus {
                case 408:
                    reason = language.text("The provider reported a request timeout (HTTP 408).",
                                           "服务商报告请求超时（HTTP 408）。")
                case 504:
                    reason = language.text("The provider’s gateway timed out waiting for a response (HTTP 504).",
                                           "服务商网关等待响应超时（HTTP 504）。")
                default:
                    let limit = extendedWait ? 120 : 60
                    reason = language.text("The request timed out before a complete reply arrived. The wait limit was \(limit) seconds.",
                                           "请求超时，未收到完整方案。本次等待上限为 \(limit) 秒。")
                }
                let advice = extendedWait
                    ? language.text(" Your draft is saved. Try again later.", " 已保留草稿，请稍后再试。")
                    : language.text(" The model may still be processing or the network may be slow.",
                                    " 模型可能仍在处理，或网络响应较慢。")
                return Self(message: reason + advice)
            }
            switch (failure.exitCode, failure.httpStatus) {
            case (8, _):
                return Self(message: language.text("Photo input was blocked. Check the model or send without a preview.",
                                                   "照片输入已被拦截。请检查模型，或改为不附预览发送。"), recovery: .settings)
            case (4, _):
                return Self(message: language.text("The provider refused access. Check the key and model permissions.",
                                                   "服务商拒绝访问。请检查密钥和模型权限。"), recovery: .settings)
            case (_, 429):
                return Self(message: language.text("The provider is rate limiting requests. Wait a moment and retry.",
                                                   "服务商请求过于频繁，请稍候重试。"), recovery: retry)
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

enum MobileAPI {
    static let reviewed: Set<String> = [
        "huggingface", "vercel", "opencode",
        "minimax-plan", "minimax-plan-global", "kimi-plan", "kimi-plan-global",
        "ark-coding", "ark-plan", "tencent-plan", "qianfan-plan", "step-plan", "opencode-go",
        "deepseek", "glm", "zai", "openrouter", "kimi", "kimi-global",
        "minimax", "minimax-global", "siliconflow", "siliconflow-global",
        "groq", "volcengine", "hunyuan", "qianfan"
    ]

    static func available(_ preset: ProviderPreset) -> Bool {
        #if LUMASWAY_REVIEWED_BYOK
        guard reviewed.contains(preset.id), preset.mobileGroup == .openAPI,
              let url = URLComponents(string: preset.baseUrl), url.scheme == "https",
              url.host != nil, url.user == nil, url.password == nil else { return false }
        return true
        #else
        return preset.mobileGroup != nil
        #endif
    }

    private static func aliases(for id: String) -> String {
        switch id {
        case "minimax-plan", "minimax-plan-global": "MiniMax 稀宇 Coding Plan Token Plan M Plan"
        case "kimi-plan", "kimi-plan-global": "月之暗面 Kimi Code Coding Plan"
        case "ark-coding", "ark-plan": "火山引擎 豆包 方舟 Volcengine"
        case "tencent-plan": "腾讯云 TokenHub"
        case "qianfan-plan": "百度 千帆 Qianfan"
        case "step-plan": "阶跃星辰 StepFun Step Plan Token Plan"
        case "opencode-go": "OpenCode Go Plus"
        case "deepseek": "深度求索 深度探索 深求 ds shenduqiusuo"
        case "glm", "zai": "智谱 清言 智谱清言 zhipu bigmodel chatglm glm"
        case "openrouter": "openrouter 开放路由 模型聚合 路由器"
        case "kimi", "kimi-global": "月之暗面 yuezhianmian moonshot kimi"
        case "minimax", "minimax-global": "稀宇 稀宇科技 海螺 hailuo xiyu minimax"
        case "huggingface": "hugging face hf oauth device code 设备码 令牌 推理"
        case "vercel": "vercel ai gateway 网关"
        case "opencode": "open code zen console 控制台"
        case "siliconflow", "siliconflow-global": "硅基流动 guijiliudong siliconflow 模型聚合"
        case "volcengine": "豆包 火山 方舟 字节跳动 doubao huoshan fangzhou bytedance ark"
        case "hunyuan": "腾讯混元 tencent tengxun hunyuan"
        case "qianfan": "百度千帆 文心一言 wenxin baidu ernie qianfan"
        default: ""
        }
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    static func regionLabel(_ region: String, _ language: AppLanguage) -> String {
        switch region {
        case "cn": language.text("China", "中国站")
        case "global": language.text("Global", "国际站")
        case "sg": language.text("Singapore", "新加坡")
        default: ""
        }
    }

    // Each word may match a different field. Rank issuer matches above a
    // model offered through an aggregator, with stable catalog order for ties.
    static func results(_ presets: [ProviderPreset], query: String) -> [ProviderPreset] {
        let terms = query.split(whereSeparator: { $0.isWhitespace }).map { normalized(String($0)) }.filter { !$0.isEmpty }
        if terms.isEmpty { return query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? presets : [] }
        var hits: [(preset: ProviderPreset, score: Int)] = []
        for p in presets {
            let region = switch p.region {
            case "cn": "cn china 中国站 中国区 国内 大陆 国区"
            case "global": "global international intl international 国际站 国际区 全球 海外 外区"
            case "sg": "sg 新加坡 singapore 国际 海外"
            default: ""
            }
            let primary = [p.id, p.displayName.text(for: .en), p.displayName.text(for: .zhCN),
                           aliases(for: p.id), p.vendor ?? "", URL(string: p.baseUrl)?.host ?? ""].map(normalized)
            var fields = primary + [normalized(region), normalized(p.defaultModel), normalized(p.baseUrl)]
            if p.interactivePlan { fields.append(normalized("Agent 套餐 订阅 Plan")) }
            guard terms.allSatisfy({ term in fields.contains { $0.contains(term) } }) else { continue }
            let score = terms.reduce(0) { sum, term in
                if primary.contains(term) { return sum + 5 }
                return sum + (primary.contains { $0.contains(term) } ? 2 : 0)
            }
            hits.append((p, score))
        }
        return hits.sorted { $0.score > $1.score }.map(\.preset)
    }

    // Never send a key to discover its issuer. Generic sk- prefixes are ambiguous.
    static func issuer(of key: String) -> String? {
        if key.hasPrefix("hf_") { return "huggingface" }
        if key.hasPrefix("sk-or-v1-") { return "openrouter" }
        if key.hasPrefix("gsk_") { return "groq" }
        if key.hasPrefix("sk-ant-") { return "anthropic" }
        if key.hasPrefix("sk-proj-") || key.hasPrefix("sk-svcacct-") { return "openai" }
        if key.hasPrefix("AIza") { return "gemini" }
        return nil
    }
}
