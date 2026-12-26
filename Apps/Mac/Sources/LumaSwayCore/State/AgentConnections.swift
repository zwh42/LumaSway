import Foundation

struct ModelConnection: Codable, Equatable {
    let provider: String
    let endpoint: String
    let model: String
}

enum ConnectionHint: Equatable {
    case offline, missing, untested
}

extension EditorViewModel {
    var currentConnection: ModelConnection {
        let preset = providers.first { $0.id == selectedProviderId }
        let base = preset?.baseUrl ?? ""
        return ModelConnection(provider: selectedProviderId, endpoint: base.isEmpty ? customBaseUrl : base,
                               model: customModelId.isEmpty ? preset?.defaultModel ?? "" : customModelId)
    }

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    private static let savedConnectionKey = "agent.lastSavedConnection.v1"

    private func validPreference(_ connection: ModelConnection) -> Bool {
        guard let preset = providers.first(where: { $0.id == connection.provider }), preset.id != "mock",
              !connection.model.isEmpty, connection.model.utf8.count <= 512,
              !AgentInput.looksSensitive(connection.model), !AgentInput.looksSensitive(connection.endpoint),
              !connection.model.contains(where: { $0.isNewline }),
              let url = URLComponents(string: connection.endpoint), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && ["localhost","127.0.0.1","[::1]"].contains(host))
        else { return false }
        return preset.baseUrl.isEmpty || preset.baseUrl == connection.endpoint
    }

    func rememberConnection(in defaults: UserDefaults = .standard) {
        let value = currentConnection
        guard validPreference(value), let data = try? JSONEncoder().encode(value) else {
            defaults.removeObject(forKey: Self.savedConnectionKey)
            return
        }
        defaults.set(data, forKey: Self.savedConnectionKey)
    }

    func forgetConnection(in defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: Self.savedConnectionKey),
              let saved = try? JSONDecoder().decode(ModelConnection.self, from: data),
              saved.provider == currentConnection.provider, saved.endpoint == currentConnection.endpoint else { return }
        defaults.removeObject(forKey: Self.savedConnectionKey)
    }

    func restoreConnection(from defaults: UserDefaults = .standard) {
        guard let data = defaults.data(forKey: Self.savedConnectionKey),
              let saved = try? JSONDecoder().decode(ModelConnection.self, from: data),
              validPreference(saved), let preset = providers.first(where: { $0.id == saved.provider }) else { return }
        selectedProviderId = saved.provider
        customModelId = saved.model == preset.defaultModel ? "" : saved.model
        customBaseUrl = preset.baseUrl.isEmpty ? saved.endpoint : ""
        aiSendPreview = false
        verifiedConnection = nil
    }

    var canSendPhoto: Bool {
        let target = currentConnection
        guard let preset = providers.first(where: { $0.id == target.provider }),
              preset.id != "mock", !target.model.isEmpty, !target.endpoint.isEmpty else { return false }
        if preset.interactivePlan {
            return preset.supportsVision && target.endpoint == preset.baseUrl && target.model == preset.defaultModel
        }
        if let declared = imageInputModels.first(where: { $0.id == target.model })?.declaredImageInput {
            return declared
        }
        return preset.category != "local" && preset.supportsVision
            && target.endpoint == preset.baseUrl && target.model == preset.defaultModel
    }
    #endif

    var connectionHint: ConnectionHint? {
        let target = currentConnection
        if target.provider == "mock" { return .offline }
        guard let preset = providers.first(where: { $0.id == target.provider }),
              !target.model.isEmpty, !target.endpoint.isEmpty else { return .missing }
        if preset.category == "local" { return verifiedConnection == target ? nil : .untested }
        let status = authStatuses[target.provider]
        if !preset.baseUrl.isEmpty, let status, status.authenticated && (!status.expired || status.refreshable) { return nil }
        if preset.acceptsApiKey && KeychainVault.hasKey(forProvider: target.provider, endpoint: target.endpoint) { return nil }
        return verifiedConnection == target ? nil : .missing
    }

    func openConnectionChoices() {
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        showingConnectionChoices = true
        showSettingsSheet = true
        #endif
    }

    func chooseModelProvider(_ id: String) {
        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
        guard providers.contains(where: { $0.id == id }) else { return }
        selectedProviderId = id
        aiSendPreview = false
        showingConnectionChoices = false
        #endif
    }
}

enum AgentInput {
    /// Catch common accidental credential pastes before they become a draft,
    /// request, or saved conversation. Transport also checks the actual secret.
    static func looksSensitive(_ text: String) -> Bool {
        let pattern = #"(?i)(?:\b[a-f0-9]{32}\.[a-z0-9_-]{16,}\b|\b(?:bce-v3/|sk-|gh[pousr]_|github_pat_|AIza|xox[baprs]-)[a-z0-9_-]{14,}|\bbearer\s+\S{8,}|\b(?:api[_-]?key|access[_-]?token|refresh[_-]?token|authorization)["']?\s*[:=]\s*["']?\S{8,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    static func warning(_ zh: Bool) -> String {
        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        zh ? "内容疑似包含密钥，请移除后重试。" : "This may contain a credential. Remove it and try again."
        #else
        zh ? "内容疑似包含密钥，请移除后重试。密钥请填在模型设置中。"
           : "This may contain a credential. Remove it and enter keys only in model settings."
        #endif
    }
}

enum ExternalAgentBridge {
    // Only fixed bundle paths and public flags are ever placed on the pasteboard.
    static let executable = "/Applications/LumaSway.app/Contents/Helpers/lumasway"

    static func configuration(acp: Bool) throws -> String {
        var server: [String: Any] = ["command": executable, "args": acp ? ["acp"] : ["mcp", "--catalog-only"]]
        if acp { server["type"] = "custom" }
        let output = [acp ? "agent_servers" : "mcpServers": ["lumasway": server]]
        let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

}
