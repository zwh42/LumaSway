import Foundation
import CryptoKit
import Synchronization

/// Per request. The Rust callback runs off the main thread; the UI samples at 5 Hz.
/// Keep only a short suffix, and never publish inline thinking blocks.
final class AgentOutputTail: Sendable {
    private struct State {
        var text = ""
        var hidden = false
        var tag = ""
    }

    let start = Date()
    private let state = Mutex(State())

    func append(_ chunk: String) {
        state.withLock { value in
            for c in chunk {
                if c == "<" || !value.tag.isEmpty {
                    value.tag.append(c)
                    let tag = value.tag.lowercased()
                    if tag == "<think>" || tag == "</think>" {
                        value.hidden = tag == "<think>"
                        value.tag = ""
                    } else if !"<think>".hasPrefix(tag) && !"</think>".hasPrefix(tag) {
                        if !value.hidden { value.text += value.tag }
                        value.tag = ""
                    }
                } else if !value.hidden {
                    value.text.append(c)
                }
            }
            value.text = String(value.text.suffix(240))
        }
    }

    var text: String {
        state.withLock { $0.text }.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

/// A successful, explicitly approved send remembers only the destination and permission scope.
/// Never use the key, prompt, project or attachment as an identifier.
enum AgentSendPermission {
    private static let key = "agent.approvedDestination.v1"

    private static func scope(_ config: ProviderConfiguration) -> Data {
        let fields = [config.profile, config.requestEndpoint, config.selectedModel,
                      config.canAttachPhoto ? "selected-previews" : "text"]
        return Data(SHA256.hash(data: Data(fields.joined(separator: "\u{0}").utf8)))
    }

    static func allows(_ config: ProviderConfiguration, in defaults: UserDefaults = .standard) -> Bool {
        !config.requiresConfirmation && config.requiresKey && defaults.data(forKey: key) == scope(config)
    }

    static func remember(_ config: ProviderConfiguration, in defaults: UserDefaults = .standard) {
        guard !config.requiresConfirmation, config.requiresKey else { return }
        defaults.set(scope(config), forKey: key)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

import LocalAuthentication
import Security
import Synchronization

enum KeyProtection: String, CaseIterable, Sendable {
    case everyUse, fiveMinutes, currentBiometrics

    var flags: SecAccessControlCreateFlags {
        self == .currentBiometrics ? .biometryCurrentSet : .userPresence
    }

    func title(_ language: AppLanguage) -> String {
        switch self {
        case .everyUse: language.text("Every use", "每次验证")
        case .fiveMinutes: language.text("5 minutes", "5 分钟内有效")
        case .currentBiometrics: language.text("Current biometrics only", "仅当前面容或指纹")
        }
    }
}

enum AgentSecurityError: Error {
    case authentication, passcode, biometrics, migration, conflict, secret, limits, expired, photo

    func message(_ language: AppLanguage) -> String {
        switch self {
        case .authentication: language.text("Authentication cancelled or failed. Try again, or replace an invalid key in Settings.",
                                             "验证已取消或失败。请重试，或到设置中替换失效的密钥。")
        case .passcode: language.text("Set an iPhone passcode to save a key.", "请先设置 iPhone 锁屏密码，再保存密钥。")
        case .biometrics: language.text("Set up Face ID or Touch ID to use strict protection.", "请先设置面容 ID 或触控 ID，再使用严格保护。")
        case .migration: language.text("Open Settings and save again to protect your existing key before use.",
                                       "使用前请打开设置并重新保存，为原有密钥启用身份验证。")
        case .conflict: language.text("Key migration is incomplete. Remove this connection’s keys and enter a new one.",
                                      "密钥迁移未完成。请移除此连接的密钥并重新输入。")
        case .secret: language.text("A field may contain a credential. Enter keys only in the secure API key field.",
                                    "内容可能包含凭据。请仅在 API 密钥安全输入框中填写密钥。")
        case .limits: language.text("Couldn’t verify limits. Check your key in OpenRouter.", "无法核实限额。请在 OpenRouter 中查看密钥。")
        case .photo: language.text("Preview unavailable. Check photo permission and model support in Settings.",
                                   "无法附加预览。请在设置中检查照片开关和模型支持情况。")
        case .expired: language.text("Authorization expired. Review the request again.", "授权已失效，请重新确认请求。")
        }
    }
}

/// A grant is invalidated even when an old request is still rendering in Rust.
/// The only reusable object is an authenticated LAContext, scoped to one account.
enum AgentAccess {
    private struct State {
        var generation: UInt64 = 1
        var foreground = true
        var session: Session?
    }

    final class Session: @unchecked Sendable {
        let account: String
        let context = LAContext()
        let authenticated = Mutex(false)
        let mode: KeyProtection
        let expires: ContinuousClock.Instant
        func authenticate(_ reason: String) async throws {
            if mode == .fiveMinutes, authenticated.withLock({ $0 }) { return }
            let policy: LAPolicy = mode == .currentBiometrics
                ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
            guard (try? await context.evaluatePolicy(policy, localizedReason: reason)) == true else {
                throw AgentSecurityError.authentication
            }
            authenticated.withLock { $0 = true }
        }

        init(account: String, mode: KeyProtection, now: ContinuousClock.Instant) {
            self.mode = mode
            self.account = account
            expires = now + .seconds(300)
        }
    }

    private static let state = Mutex(State())
    static var generation: UInt64 { state.withLock { $0.generation } }

    static func permits(_ grant: UInt64) -> Bool {
        state.withLock { $0.foreground && $0.generation == grant }
    }

    static func check(_ grant: UInt64) throws {
        try Task.checkCancellation()
        guard permits(grant) else { throw AgentSecurityError.expired }
    }

    static func lock(background: Bool = false) {
        state.withLock {
            if background { $0.foreground = false }
            $0.generation &+= 1
            $0.session?.context.invalidate()
            $0.session = nil
        }
    }

    static func finish(_ session: Session) {
        state.withLock {
            guard $0.session === session else { return }
            session.context.invalidate()
            $0.session = nil
        }
    }

    static func resume() { state.withLock { $0.foreground = true } }

    static func context(for account: String, mode: KeyProtection, grant: UInt64,
                        now: ContinuousClock.Instant = .now) throws -> Session {
        try state.withLock { state in
            guard state.foreground, state.generation == grant else { throw AgentSecurityError.expired }
            if mode == .fiveMinutes, let previous = state.session, previous.account == account, previous.mode == mode,
               now < previous.expires { return previous }
            state.session?.context.invalidate()
            let session = Session(account: account, mode: mode, now: now)
            state.session = session
            if mode == .fiveMinutes {
                Task.detached { [weak session] in
                    try? await Task.sleep(for: .seconds(300))
                    if let session { finish(session) }
                }
            }
            return session
        }
    }

    static func looksLikeSecret(_ text: String) -> Bool {
        text.range(of: #"(?i)(?:\b(?:bce-v3/|sk-|hf_|gsk_|AIza|xai-|ghp_|github_pat_|st-)[a-z0-9_-]{12,}|\b(?:bearer\s+|(?:x-api-key|api[_ -]?key)\s*[:=]\s*)\S{8,}|\b[a-f0-9]{32}\.[a-z0-9_-]{10,})"#,
                   options: .regularExpression) != nil
    }
}

/// Service names version the ACL. An existing ACL cannot be changed with
/// SecItemUpdate. A partial migration must never fall back to a weaker slot.
struct ProviderKeyStore: Sendable {
    private static let service = "com.lumasway.ios.agent"
    private let namespace: String
    init() { namespace = Self.service }
    init(isolatedTestID: UUID) { namespace = Self.service + ".test." + isolatedTestID.uuidString }

    private func query(_ configuration: ProviderConfiguration?, _ mode: KeyProtection?) -> [String: Any] {
        var request: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: namespace + (mode.map { ".v2." + $0.rawValue } ?? ""),
            kSecAttrSynchronizable as String: false
        ]
        if let configuration { request[kSecAttrAccount as String] = configuration.keyAccount }
        return request
    }

    private var slots: [KeyProtection?] { KeyProtection.allCases.map(Optional.some) + [nil] }

    private func exists(_ configuration: ProviderConfiguration, _ mode: KeyProtection?) throws -> Bool {
        var request = query(configuration, mode)
        let context = LAContext()
        context.interactionNotAllowed = true
        request[kSecUseAuthenticationContext as String] = context
        request[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        switch status {
        case errSecSuccess, errSecInteractionNotAllowed: return true
        case errSecItemNotFound: return false
        default: throw ProviderConfigurationError.keychain(status)
        }
    }

    func contains(for configuration: ProviderConfiguration) -> Bool {
        configuration.scope == ProviderConfiguration.region && slots.contains { (try? exists(configuration, $0)) == true }
    }

    func protection(for configuration: ProviderConfiguration) throws -> KeyProtection? {
        guard configuration.scope == ProviderConfiguration.region else { throw ProviderConfigurationError.profile }
        let matches = try slots.filter { try exists(configuration, $0) }
        guard matches.count <= 1 else { throw AgentSecurityError.conflict }
        guard let first = matches.first else { return nil }
        guard let mode = first else { throw AgentSecurityError.migration }
        return mode
    }

    private func read(_ configuration: ProviderConfiguration, mode: KeyProtection?, context: LAContext) throws -> Data {
        var request = query(configuration, mode)
        request[kSecUseAuthenticationContext as String] = context
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        guard status == errSecSuccess, let bytes = item as? Data, !bytes.isEmpty else {
            throw AgentSecurityError.authentication
        }
        return bytes
    }

    private func authenticated(_ configuration: ProviderConfiguration, mode: KeyProtection, grant: UInt64,
                               language: AppLanguage, update: Data? = nil, forUse: Bool = false) async throws -> Data {
        let session = try AgentAccess.context(for: configuration.keyAccount, mode: mode, grant: grant)
        let reason = language.text("Use the key for \(configuration.host)", "使用 \(configuration.host) 的密钥")
        do {
            try await session.authenticate(reason)
            try AgentAccess.check(grant)
            let usable = try await Self.renewal.use(self, configuration, mode: mode, session: session,
                                                    grant: grant, update: update, forUse: forUse)
            if mode != .fiveMinutes { AgentAccess.finish(session) }
            return usable
        } catch {
            AgentAccess.finish(session)
            throw error
        }
    }

    // Serialize the complete read/refresh/write after user presence. A second
    // request must read the rotated token, never reuse its predecessor.
    private static let renewal = LoginRenewal()
    private actor LoginRenewal {
        func use(_ store: ProviderKeyStore, _ configuration: ProviderConfiguration, mode: KeyProtection,
                 session: AgentAccess.Session, grant: UInt64, update: Data?, forUse: Bool) throws -> Data {
            try AgentAccess.check(grant)
            let bytes = try store.read(configuration, mode: mode, context: session.context)
            try AgentAccess.check(grant)
            var replacement = update
            var usable = bytes
            if forUse, let login = try ProviderKeyStore.storedLogin(bytes, configuration) {
                let renewed = try login.current()
                try AgentAccess.check(grant)
                if renewed != login { replacement = try Data(renewed.encoded().utf8) }
                usable = Data(renewed.access.utf8)
            }
            if let update = replacement {
                try ProviderKeyStore.validate(bytes, configuration)
                try ProviderKeyStore.validate(update, configuration)
                var request = store.query(configuration, mode)
                request[kSecUseAuthenticationContext as String] = session.context
                let status = SecItemUpdate(request as CFDictionary, [kSecValueData as String: update] as CFDictionary)
                guard status == errSecSuccess else { throw ProviderConfigurationError.keychain(status) }
            }
            return usable
        }
    }

    private static func storedLogin(_ data: Data, _ configuration: ProviderConfiguration) throws -> HFLogin? {
        try HFLogin.stored(String(decoding: data, as: UTF8.self), provider: configuration.profile,
                           endpoint: configuration.requestEndpoint)
    }

    /// The only use of an unprotected legacy entry is an explicit upgrade in Settings.
    func save(_ input: String, for configuration: ProviderConfiguration, mode: KeyProtection,
              language: AppLanguage, grant: UInt64, login: HFLogin? = nil) async throws {
        try configuration.validate()
        try AgentAccess.check(grant)
        guard !configuration.usesOneTimeKey else { throw AgentSecurityError.secret }
        guard configuration.requiresKey else { throw ProviderConfigurationError.profile }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { throw AgentSecurityError.passcode }
        if mode == .currentBiometrics && !context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) {
            throw AgentSecurityError.biometrics
        }
        let matches = try slots.filter { try exists(configuration, $0) }
        guard matches.count <= 1 else { throw AgentSecurityError.conflict }
        if input.isEmpty, login == nil, matches.first == .some(mode) { return }
        guard input.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AgentSecurityError.secret }
        if let login {
            guard configuration.canAuthorizeDevice, login.access == input else { throw AgentSecurityError.secret }
        }
        var bytes = try Data((login?.encoded() ?? input).utf8)
        defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
        if !bytes.isEmpty { try Self.validate(bytes, configuration) }
        if let previous = matches.first {
            var old: Data
            if let previous {
                old = try await authenticated(configuration, mode: previous, grant: grant, language: language,
                                              update: previous == mode && !input.isEmpty ? bytes : nil)
            } else {
                let reason = language.text("Protect the saved key for \(configuration.host)", "升级 \(configuration.host) 的密钥保护")
                guard (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true else {
                    throw AgentSecurityError.authentication
                }
                try AgentAccess.check(grant)
                old = try read(configuration, mode: nil, context: context)
            }
            defer { old.resetBytes(in: old.startIndex..<old.endIndex) }
            try Self.validate(old, configuration)
            if input.isEmpty { bytes = old }
            if previous == mode {
                if !input.isEmpty { AgentSendPermission.reset(); AgentAccess.lock() }
                return
            }
        }
        try Self.validate(bytes, configuration)
        try AgentAccess.check(grant)
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                           mode.flags, nil) else { throw AgentSecurityError.authentication }
        var insert = query(configuration, mode)
        insert[kSecAttrAccessControl as String] = access
        insert[kSecValueData as String] = bytes
        AgentSendPermission.reset()
        let result = SecItemAdd(insert as CFDictionary, nil)
        guard result == errSecSuccess else { throw ProviderConfigurationError.keychain(result) }
        if let previous = matches.first {
            do {
                var verified = try await authenticated(configuration, mode: mode, grant: grant, language: language)
                defer { verified.resetBytes(in: verified.startIndex..<verified.endIndex) }
                guard verified == bytes else { throw AgentSecurityError.authentication }
                try AgentAccess.check(grant)
                try remove(configuration, previous)
            } catch {
                try remove(configuration, mode)
                throw error
            }
        }
        AgentAccess.lock()
    }

    static func validate(_ bytes: Data, _ configuration: ProviderConfiguration) throws {
        guard !bytes.isEmpty else { throw ProviderConfigurationError.missingKey }
        if configuration.isMainland, let issuer = MobileAPI.issuer(of: String(decoding: bytes, as: UTF8.self)),
           issuer != configuration.profile { throw AgentSecurityError.secret }
        if let login = try storedLogin(bytes, configuration) {
            for secret in [login.access, login.refresh].compactMap({ $0 }) {
                guard !configuration.model.contains(secret), !configuration.requestEndpoint.contains(secret) else {
                    throw AgentSecurityError.secret
                }
            }
            return
        }
        guard bytes.count <= 8192, bytes.allSatisfy({ (33...126).contains($0) }),
              Data(configuration.model.utf8).range(of: bytes) == nil,
              Data(configuration.requestEndpoint.utf8).range(of: bytes) == nil else { throw AgentSecurityError.secret }
    }

    fileprivate func credential(_ configuration: ProviderConfiguration, language: AppLanguage,
                                grant: UInt64, draft: String = "") async throws -> ProviderCredential {
        try configuration.validate()
        try AgentAccess.check(grant)
        guard draft.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AgentSecurityError.secret }
        var data = Data(draft.utf8)
        if configuration.usesOneTimeKey && draft.isEmpty { throw ProviderConfigurationError.missingKey }
        if data.isEmpty && configuration.requiresKey {
            guard let mode = try protection(for: configuration) else { throw ProviderConfigurationError.missingKey }
            data = try await authenticated(configuration, mode: mode, grant: grant, language: language, forUse: true)
        }
        if configuration.requiresKey { try Self.validate(data, configuration) }
        try AgentAccess.check(grant)
        if configuration.isMainland {
            return ProviderCredential(data, grant: grant, allowed: {
                AgentAccess.permits($0) && ProviderConfiguration.region == .mainland
            })
        }
        return ProviderCredential(data, grant: grant, allowed: {
            AgentAccess.permits($0) && ProviderConfiguration.region == .international
        })
    }

    private func remove(_ configuration: ProviderConfiguration?, _ mode: KeyProtection?) throws {
        let status = SecItemDelete(query(configuration, mode) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderConfigurationError.keychain(status) }
    }

    func delete(for configuration: ProviderConfiguration? = nil) throws {
        AgentAccess.lock()
        AgentSendPermission.reset()
        for slot in slots { try remove(configuration, slot) }
    }
}

struct OpenRouterLimits: Decodable, Sendable {
    let limit: Double?
    let limitRemaining: Double?
    let limitReset: String?
    let expiresAt: String?
    let includeByokInLimit: Bool?
    let usage: Double?
}

/// Deliberately memory-only. Never record text, model IDs, paths, headers or responses.
@MainActor @Observable final class AgentActivity {
    static let shared = AgentActivity()
    struct Entry: Identifiable {
        let id = UUID()
        let date = Date()
        let provider: String
        let destination: String?
        let photos: Int
        let operation: Operation
        let tokens: UInt64?
    }
    enum Operation { case summary, preview, models, limits }
    private(set) var entries: [Entry] = []
    func record(_ configuration: ProviderConfiguration, _ operation: Operation, tokens: UInt64? = nil, photos: Int = 0) {
        guard configuration.scope == ProviderConfiguration.region else { return }
        // Keep only known catalog labels. Never store user-entered URLs or model names.
        let destination = configuration.isMainland ? configuration.preset.map {
            [URL(string: $0.baseUrl)?.host, $0.defaultModel].compactMap { $0 }.joined(separator: " · ")
        } : nil
        entries.insert(Entry(provider: configuration.profile, destination: destination, photos: photos,
                             operation: operation, tokens: tokens), at: 0)
        entries = Array(entries.prefix(30))
    }
    func clear() { entries.removeAll() }
}

/// All iOS provider dispatch goes through this boundary. The editor can request
/// an operation but has no API for retrieving or exporting stored key bytes.
struct AgentConnection: Sendable {
    private let keys: ProviderKeyStore
    private let once: SingleUse?

    private final class SingleUse: Sendable {
        let id: UUID
        let config: ProviderConfiguration
        let grant: UInt64
        private let value: Mutex<String?>
        init(_ request: AgentRequest, key: String) {
            id = request.id
            config = request.configuration
            grant = AgentAccess.generation
            value = Mutex(key)
        }

        func consume(_ request: AgentRequest, grant: UInt64) throws -> String {
            guard request.id == id, config == request.configuration, self.grant == grant else {
                throw AgentSecurityError.expired
            }
            return try value.withLock {
                guard let key = $0 else { throw AgentSecurityError.expired }
                $0 = nil
                return key
            }
        }
    }

    init() {
        self.keys = ProviderKeyStore()
        once = nil
    }

    init(singleUse request: AgentRequest, input: String) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let config = request.configuration
        try config.validate()
        try ProviderKeyStore.validate(Data(key.utf8), config)
        guard config.usesOneTimeKey,
              MobileAPI.issuer(of: key).map({ $0 == config.profile || !config.hasFixedEndpoint }) ?? true,
              try RustSession.previewProviderConfig(profile: config.profile, apiKeyDraft: key).keyHint == nil
        else { throw AgentSecurityError.secret }
        keys = ProviderKeyStore()
        once = SingleUse(request, key: key)
    }

    private func authorize(_ configuration: ProviderConfiguration, language: AppLanguage,
                           grant: UInt64, draft: String = "") async throws -> ProviderCredential {
        try await ProviderConfiguration.checkBeforeConnection(for: configuration.scope)
        #if LUMASWAY_REVIEWED_BYOK
        guard configuration.eligibleAccount == true else { throw ProviderConfigurationError.profile }
        #endif
        let credential = try await keys.credential(configuration, language: language, grant: grant, draft: draft)
        try await ProviderConfiguration.checkBeforeConnection(for: configuration.scope)
        try AgentAccess.check(grant)
        return credential
    }

    func propose(_ request: AgentRequest, session: RustSession, language: AppLanguage, grant: UInt64,
                 output: AgentOutputTail = AgentOutputTail()) async throws -> AiPlanResponse {
        let config = request.configuration
        guard !request.attachPreview || config.canAttachPhoto else { throw AgentSecurityError.photo }
        let input = try once?.consume(request, grant: grant) ?? ""
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-ui-test-agent-timeout") {
            // Local UI fixture. Never authorize or contact a provider.
            output.append("正在提亮阴影，保留天空和建筑亮部的层次")
            try await Task.sleep(for: .seconds(3))
            throw AgentPlanFailure(exitCode: 5, httpStatus: 0, requestTimedOut: true)
        }
        #endif
        let credential = try await authorize(config, language: language, grant: grant, draft: input)
        func dispatch(after: URL?, before: URL?) throws -> AiPlanResponse {
            try AgentAccess.check(grant)
            return try session.proposeAiPlan(
                profile: config.profile, model: config.selectedModel, baseUrl: config.requestEndpoint, apiKey: nil,
                credential: credential, sendPreview: request.attachPreview,
                referenceAfter: after, referenceBefore: before, prompt: request.content,
                requestId: request.id.uuidString, expectedAssetId: request.assetID,
                expectedRevision: request.revision, classifyFailures: true,
                mobileExtendedWait: request.extendedWait, mobileMainland: config.isMainland,
                onToken: { if !config.isMainland { output.append($0) } })
        }
        let response: AiPlanResponse
        if let references = request.references {
            guard request.attachPreview else { throw AgentSecurityError.photo }
            response = try await references.withFiles { try dispatch(after: $0, before: $1) }
        } else {
            response = try dispatch(after: nil, before: nil)
        }
        try AgentAccess.check(grant)
        try await ProviderConfiguration.checkBeforeConnection(for: config.scope)
        try AgentAccess.check(grant)
        await AgentActivity.shared.record(config, request.attachPreview ? .preview : .summary,
                                          tokens: response.usage?.totalTokens, photos: request.photoCount)
        return response
    }

    func models(_ config: ProviderConfiguration, draft: String, language: AppLanguage, grant: UInt64) async throws -> [DiscoveredModel] {
        guard config.scope == .international, ProviderConfiguration.region == .international else {
            throw ProviderConfigurationError.profile
        }
        let credential: ProviderCredential
        if config.preset?.publicModelList == true {
            try config.validate()
            try await ProviderConfiguration.checkBeforeConnection()
            #if LUMASWAY_REVIEWED_BYOK
            guard config.eligibleAccount == true else { throw ProviderConfigurationError.profile }
            #endif
            try AgentAccess.check(grant)
            credential = ProviderCredential(Data(), grant: grant, allowed: { AgentAccess.permits($0) })
        } else {
            credential = try await authorize(config, language: language, grant: grant, draft: draft)
        }
        let models = try RustSession.discoverProviderModels(profile: config.profile, baseUrl: config.requestEndpoint, credential: credential)
        try AgentAccess.check(grant)
        await AgentActivity.shared.record(config, .models)
        return models.filter { !$0.id.isEmpty }.sorted { $0.id < $1.id }
    }

    func limits(_ config: ProviderConfiguration, language: AppLanguage, grant: UInt64) async throws -> OpenRouterLimits {
        guard config.canAuthorizeOpenRouter && !config.usesOneTimeKey else { throw ProviderConfigurationError.providerEndpoint }
        let credential = try await authorize(config, language: language, grant: grant)
        let result: OpenRouterLimits
        do { result = try JSONDecoder().decode(OpenRouterLimits.self, from: credential.openRouterLimits()) }
        catch { throw AgentSecurityError.limits }
        try AgentAccess.check(grant)
        await AgentActivity.shared.record(config, .limits)
        return result
    }
}
