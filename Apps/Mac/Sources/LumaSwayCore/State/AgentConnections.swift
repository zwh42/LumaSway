import Foundation

struct ModelConnection: Equatable {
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
        let pattern = #"(?i)(?:\b(?:sk-|gh[pousr]_|github_pat_|AIza|xox[baprs]-)[a-z0-9_-]{14,}|\bbearer\s+\S{8,}|\b(?:api[_-]?key|access[_-]?token|refresh[_-]?token|authorization)["']?\s*[:=]\s*["']?\S{8,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)"#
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

    static func readProposal(_ json: String, controls: [ControlSpec], language: AppLanguage) throws -> LearnedLook {
        struct Envelope: Decodable { let operations: [EditOperationPayload] }
        let zh = language == .zhCN
        let invalid = BridgeError.rustError(zh ? "请粘贴包含 operations 的调色方案。仅接受数值和点曲线，不接受文件、蒙版、构图和元数据。"
                                               : "Paste an operations object with numeric edits or point curves. Files, masks, geometry and metadata are excluded.")
        guard json.utf8.count <= 64 * 1024,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: Data(json.utf8)),
              !envelope.operations.isEmpty, envelope.operations.count <= controls.count else { throw invalid }
        var ids = Set<String>()
        let edits = try envelope.operations.map { op -> EditOperationPayload in
            guard op.op == "set", let value = op.value, ids.insert(op.controlId).inserted,
                  !op.controlId.hasPrefix("geometry."), !op.controlId.hasPrefix("lens."),
                  let spec = controls.first(where: { $0.id == op.controlId }) else { throw invalid }
            switch (spec.kind, value) {
            case ("number", .number): break
            case ("curvePoints", .array(let points)):
                guard (2...32).contains(points.count), points.allSatisfy({ point in
                    if case let .array(pair) = point, pair.count == 2,
                       case .number = pair[0], case .number = pair[1] { return true }
                    return false
                }) else { throw invalid }
            default: throw invalid
            }
            // The caller validates ranges and input compatibility using the Rust preview.
            // Discard all external prose, asset IDs, filenames, revisions and request IDs.
            return EditOperationPayload(op: "set", id: op.controlId, value: value)
        }
        let summary = zh ? "已读取外部 Agent 的 \(edits.count) 项调整，请在应用前逐项核对。"
                         : "Review \(edits.count) external adjustments before applying."
        return LearnedLook(operations: edits, summary: summary, warnings: [], errorBefore: nil, errorAfter: nil)
    }
}
