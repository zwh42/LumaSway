import AppKit
import SwiftUI

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
/// Multi-protocol AI provider, Coding Plan, and Web/Device OAuth settings sheet.
public struct AiSettingsSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var apiKeyDraft: String = ""
    @State private var hasSavedKey = false
    @State private var isWritingKey = false
    @State private var isAuthenticating: Bool = false
    @State private var isTesting: Bool = false
    @State private var isSyncingModels: Bool = false
    private var discoveredModels: [DiscoveredModel] { vm.imageInputModels }
    @State private var deviceClientID = ProcessInfo.processInfo.environment["LUMASWAY_HF_CLIENT_ID"] ?? ""
    @State private var activeDeviceSession: DeviceLoginSession?
    @State private var devicePollTask: Task<Void, Never>?
    @State private var feedbackMessage: String?
    @State private var feedbackIsError: Bool = false

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var activeProvider: ProviderPreset? {
        vm.providers.first(where: { $0.id == vm.selectedProviderId })
    }

    private var activeStatus: ProviderAuthStatus? {
        vm.authStatuses[vm.selectedProviderId]
    }

    private var credentialEndpoint: String {
        guard let provider = activeProvider else { return "" }
        return provider.baseUrl.isEmpty ? vm.customBaseUrl : provider.baseUrl
    }

    private var configPreview: ProviderConfigPreview? {
        let baseArg = activeProvider?.baseUrl.isEmpty == true ? vm.customBaseUrl : nil
        return try? RustSession.previewProviderConfig(
            profile: vm.selectedProviderId,
            baseUrl: baseArg,
            apiKeyDraft: apiKeyDraft
        )
    }

    private var hasDraftKey: Bool {
        !KeychainVault.sanitizeKey(apiKeyDraft).isEmpty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(vm.strings.aiSettings, systemImage: StudioStyle.modelSymbol)
                    .font(StudioStyle.heading)
                Spacer()
                if let active = activeProvider, !active.offline {
                    let signedIn = (activeStatus?.authenticated == true) || hasSavedKey
                    Label(signedIn ? vm.strings.signedInBadge : vm.strings.notSignedInBadge,
                          systemImage: signedIn ? "checkmark.circle" : "person.crop.circle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .foregroundStyle(signedIn ? Color.primary : .secondary)
                }
            }

            Form {
                Button {
                    vm.openConnectionChoices()
                } label: {
                    HStack {
                        Label(vm.language == .zhCN ? "接入方式" : "Connection options", systemImage: "point.3.connected.trianglepath.dotted")
                        Spacer()
                        Text("CC Switch · MCP · ACP").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain).disabled(isAuthenticating || hasDraftKey)
                Picker(selection: $vm.selectedProviderId) {
                    ForEach(vm.providers) { p in
                        let badge = vm.strings.providerCategoryLabel(p.category)
                        Text(badge.isEmpty
                             ? "\(p.displayName.text(for: vm.language)) (\(p.region))"
                             : "[\(badge)] \(p.displayName.text(for: vm.language))")
                            .tag(p.id)
                    }
                } label: {
                    Label(vm.strings.providerLabel, systemImage: "server.rack")
                }
                .onChange(of: vm.selectedProviderId) {
                    cancelDevicePoll()
                    feedbackMessage = nil
                    resetCredentialDraft()
                    vm.refreshAuthStatuses()
                }

                if let active = activeProvider {
                    if !active.offline {
                        if active.acceptsApiKey {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Label(vm.strings.apiKeyLabel, systemImage: "key")
                                        .font(.subheadline.weight(.medium))
                                    if hasSavedKey {
                                        Label(vm.strings.keySavedBadge, systemImage: "lock.shield")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.08), in: Capsule())
                                    }
                                    Spacer()
                                    if hasSavedKey {
                                        Button(role: .destructive) {
                                            Task { await removeSavedKey() }
                                        } label: {
                                            Label(vm.strings.removeKeyButton, systemImage: "trash")
                                                .foregroundStyle(.primary)
                                        }
                                        .controlSize(.small)
                                    }
                                }

                                HStack(spacing: 6) {
                                    SecureField(
                                        "",
                                        text: $apiKeyDraft,
                                        prompt: Text(hasSavedKey ? vm.strings.apiKeySavedPlaceholder : vm.strings.apiKeyPlaceholder)
                                    )
                                    .labelsHidden()
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))
                                    .onSubmit {
                                        Task { await saveDraftKeyIfPresent(showSuccessFeedback: true) }
                                    }

                                    Button(vm.strings.saveKeyButton, systemImage: "checkmark") {
                                        Task { await saveDraftKeyIfPresent(showSuccessFeedback: true) }
                                    }
                                    .disabled(!hasDraftKey || isAuthenticating)
                                }

                                if let hint = configPreview?.keyHint {
                                    Label(hint.text(for: vm.language), systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }

                                Label(vm.strings.apiKeyLocalOnlyNote, systemImage: "lock")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }

                        if active.supportsDeviceOAuth {
                            TextField("Hugging Face · Public Client ID", text: $deviceClientID)
                                .textFieldStyle(.roundedBorder).disabled(isAuthenticating)
                            Text(vm.language == .zhCN
                                 ? "使用公开应用的 Client ID 和 inference-api 权限。授权成功后会更新本机钥匙串中的登录。请勿填写客户端密钥。"
                                 : "Use a public app with device flow and inference-api. Authorization updates this login in Keychain. Never enter a client secret.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if active.supportsBrowserOAuth || active.supportsDeviceOAuth {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    if active.supportsBrowserOAuth {
                                        Button(vm.strings.signInWithBrowser, systemImage: "safari") {
                                            startBrowserLogin(for: active.id)
                                        }
                                        .disabled(isAuthenticating)
                                    }
                                    if active.supportsDeviceOAuth {
                                        Button(vm.strings.signInWithDeviceCode, systemImage: "person.badge.key") {
                                            startDeviceFlow(for: active.id)
                                        }
                                        .disabled(isAuthenticating || !RustSession.validPublicClientID(deviceClientID))
                                        if isAuthenticating {
                                            Button(vm.language == .zhCN ? "取消" : "Cancel") { cancelDevicePoll() }
                                        }
                                    }
                                    if activeStatus?.credentialSource == "authStore" {
                                        Button(role: .destructive) {
                                            signOut(providerId: active.id)
                                        } label: {
                                            Label(vm.strings.signOutProvider, systemImage: "rectangle.portrait.and.arrow.right")
                                                .foregroundStyle(.primary)
                                        }
                                        .disabled(isAuthenticating)
                                    }
                                }

                                if isAuthenticating, activeDeviceSession == nil {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text(vm.strings.signingInStatus)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                if let dev = activeDeviceSession {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(dev.userCode)
                                                .font(.system(.title3, design: .monospaced).weight(.bold))
                                                .textSelection(.enabled)
                                            Spacer()
                                            Button(vm.strings.copyCode, systemImage: "doc.on.doc") {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(dev.userCode, forType: .string)
                                            }
                                            if let url = URL(string: dev.verificationUriComplete ?? dev.verificationUri) {
                                                Button(vm.strings.openVerificationPage, systemImage: "arrow.up.right.square") {
                                                    NSWorkspace.shared.open(url)
                                                }
                                            }
                                        }
                                        HStack(spacing: 6) {
                                            ProgressView().controlSize(.small)
                                            Text(dev.verificationUri)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    .padding(8)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                                }

                                if let status = activeStatus, status.authenticated {
                                    let detail = [status.authKind, status.credentialSource, status.accountHint]
                                        .compactMap { $0 }
                                        .joined(separator: " · ")
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            TextField(
                                vm.strings.modelLabel,
                                text: $vm.customModelId,
                                prompt: Text(active.defaultModel.isEmpty ? "gpt-4.1-mini" : active.defaultModel)
                            )
                            .textFieldStyle(.roundedBorder)
                            if !discoveredModels.isEmpty {
                                Menu(vm.language == .zhCN ? "选择模型" : "Pick") {
                                    ForEach(discoveredModels) { model in
                                        Button(model.declaredImageInput == true ? "\(model.id) [Vision]" : model.id) {
                                            vm.customModelId = model.id
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                            if !active.interactivePlan {
                                Button(vm.strings.syncModels, systemImage: "arrow.triangle.2.circlepath") {
                                    syncModels()
                                }
                                .disabled(isSyncingModels || isAuthenticating)
                            }
                        }

                        if active.baseUrl.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                TextField(
                                    vm.strings.baseUrlLabel,
                                    text: $vm.customBaseUrl,
                                    prompt: Text("https://api.example.com/v1")
                                )
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: vm.customBaseUrl) {
                                    resetCredentialDraft()
                                }
                                if let resolved = configPreview?.resolvedEndpoint, !resolved.isEmpty {
                                    Text("\(vm.strings.requestPathPreview): \(resolved)")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                Text(vm.strings.baseUrlHashTip)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        } else {
                            LabeledContent(vm.strings.fixedEndpointLabel) {
                                Text(active.baseUrl)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    } else if active.id == "ollama" || active.id == "lmstudio" {
                        HStack(spacing: 8) {
                            TextField(
                                vm.strings.modelLabel,
                                text: $vm.customModelId,
                                prompt: Text(active.defaultModel)
                            )
                            .textFieldStyle(.roundedBorder)
                            if !discoveredModels.isEmpty {
                                Menu(vm.language == .zhCN ? "选择模型" : "Pick") {
                                    ForEach(discoveredModels) { model in
                                        Button(model.declaredImageInput == true ? "\(model.id) [Vision]" : model.id) {
                                            vm.customModelId = model.id
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                            Button(vm.strings.detectLocalRuntimes, systemImage: "magnifyingglass") {
                                detectLocalRuntimes()
                            }
                            .disabled(isSyncingModels)
                        }
                    }
                }

                if let active = activeProvider {
                    if active.id != "mock" {
                        Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                            .disabled(!vm.canSendPhoto)
                        if !vm.canSendPhoto {
                            Text(vm.language == .zhCN
                                 ? "尚未确认当前模型支持图片输入。可发送文字摘要，或选择已确认支持图片的模型。"
                                 : "Image input is unconfirmed. Send a text summary or choose a verified vision model.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                }

                if let active = activeProvider, let note = active.policyNote, !active.offline {
                    Text(note.text(for: vm.language)).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !vm.providerAdvisories.isEmpty {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(vm.providerAdvisories) { adv in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(adv.title.text(for: vm.language))
                                        .font(.caption.weight(.semibold))
                                    Text(adv.reason.text(for: vm.language))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        Label(vm.strings.policyAdvisoriesTitle, systemImage: "shield")
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isWritingKey || isTesting || isSyncingModels)

            if let feedbackMessage {
                Label(feedbackMessage, systemImage: feedbackIsError ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 4)
            }

            HStack {
                if activeProvider?.interactivePlan == true {
                    Text(vm.language == .zhCN ? "仅在 Agent 中确认发送时连接。" : "Connects only when you confirm in Agent.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Button(vm.strings.testConnection, systemImage: "bolt.horizontal.circle") {
                        runConnectionTest()
                    }
                    .disabled(isTesting || isSyncingModels || isWritingKey || isAuthenticating)
                }

                Spacer()
                Button(vm.strings.done, systemImage: "checkmark") {
                    cancelDevicePoll()
                    Task {
                        guard await saveDraftKeyIfPresent(showSuccessFeedback: false) else { return }
                        vm.refreshAuthStatuses()
                        vm.rememberConnection()
                        vm.showSettingsSheet = false
                    }
                }
                .disabled(isWritingKey || isTesting || isSyncingModels || isAuthenticating)
                .buttonStyle(StudioActionStyle())
            }
        }
        .padding(20)
        .frame(width: 580)
        .tint(StudioStyle.tint)
        .onAppear {
            resetCredentialDraft()
            vm.refreshAuthStatuses()
        }
        .onDisappear {
            cancelDevicePoll()
            apiKeyDraft = ""
        }
    }

    @discardableResult
    private func saveDraftKeyIfPresent(showSuccessFeedback: Bool) async -> Bool {
        guard !isWritingKey else { return false }
        let key = KeychainVault.sanitizeKey(apiKeyDraft)
        guard activeProvider?.acceptsApiKey == true, !key.isEmpty else {
            return true
        }
        guard let preview = configPreview, !preview.resolvedEndpoint.isEmpty else {
            feedbackIsError = true
            feedbackMessage = vm.language == .zhCN ? "请先填写有效的服务端点。" : "Enter a valid service endpoint first."
            return false
        }
        if let hint = preview.keyHint {
            feedbackIsError = true
            feedbackMessage = hint.text(for: vm.language)
            return false
        }
        isWritingKey = true
        defer { isWritingKey = false }
        guard await vm.providerKeys.save(key, for: vm.selectedProviderId, endpoint: credentialEndpoint) else {
            showKeychainError()
            return false
        }
        apiKeyDraft = ""
        hasSavedKey = true
        vm.rememberConnection()
        if showSuccessFeedback {
            feedbackIsError = false
            feedbackMessage = vm.language == .zhCN
                ? "密钥已加密保存至本机钥匙串。"
                : "API key saved securely to local macOS Keychain."
        }
        return true
    }

    private func removeSavedKey() async {
        guard !isWritingKey else { return }
        isWritingKey = true
        defer { isWritingKey = false }
        if await vm.providerKeys.remove(for: vm.selectedProviderId, endpoint: credentialEndpoint) {
            vm.verifiedConnection = nil
            vm.forgetConnection()
            resetCredentialDraft()
            feedbackIsError = false
            feedbackMessage = vm.language == .zhCN ? "已从本机钥匙串移除密钥。" : "Removed key from local Keychain."
        } else {
            showKeychainError()
        }
    }

    private func startBrowserLogin(for providerId: String) {
        cancelDevicePoll()
        isAuthenticating = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let status = try await Task.detached(priority: .userInitiated) {
                    try RustSession.loginProviderViaBrowser(providerId, timeoutSecs: 180)
                }.value
                await MainActor.run {
                    isAuthenticating = false
                    vm.refreshAuthStatuses()
                    if vm.selectedProviderId == providerId { vm.rememberConnection() }
                    feedbackIsError = false
                    feedbackMessage = vm.language == .zhCN
                        ? "已完成 \(status.provider) 网页登录。"
                        : "Signed in to \(status.provider) via browser."
                }
            } catch {
                await MainActor.run {
                    isAuthenticating = false
                    feedbackIsError = true
                    feedbackMessage = vm.providerErrorMessage(error)
                }
            }
        }
    }

    private func startDeviceFlow(for providerId: String) {
        guard providerId == "huggingface", activeProvider?.supportsDeviceOAuth == true else { return }
        cancelDevicePoll()
        isAuthenticating = true
        feedbackMessage = nil
        feedbackIsError = false
        let client = deviceClientID
        devicePollTask = Task {
            defer {
                if !Task.isCancelled { activeDeviceSession = nil; isAuthenticating = false }
            }
            do {
                var session = try await Task.detached { try RustSession.beginHFLogin(clientID: client) }.value
                try Task.checkCancellation()
                guard providerId == vm.selectedProviderId else { return }
                activeDeviceSession = session
                if let url = URL(string: session.verificationUri) { NSWorkspace.shared.open(url) }
                while !Task.isCancelled && Date().timeIntervalSince1970 < Double(session.expiresAt) {
                    try await Task.sleep(for: .seconds(session.intervalSecs))
                    let current = session
                    let result = try await Task.detached { try RustSession.pollHFLogin(current) }.value
                    try Task.checkCancellation()
                    guard providerId == vm.selectedProviderId else { return }
                    if result.status == "pending" {
                        session.intervalSecs = max(5, result.intervalSecs ?? session.intervalSecs)
                        continue
                    }
                    if result.status == "authorized" {
                        let login = try HFLogin(client: client, result: result)
                        guard await vm.providerKeys.saveLogin(login, endpoint: credentialEndpoint) else {
                            showKeychainError()
                            return
                        }
                        try Task.checkCancellation()
                        guard providerId == vm.selectedProviderId else { return }
                        apiKeyDraft = ""
                        hasSavedKey = true
                        vm.rememberConnection()
                        feedbackMessage = vm.language == .zhCN ? "已安全保存登录，下次打开可继续使用。" : "Sign-in saved in Keychain for next time."
                        return
                    }
                    break
                }
                guard !Task.isCancelled else { return }
                feedbackIsError = true
                feedbackMessage = vm.language == .zhCN ? "授权被拒绝或已过期。" : "Authorization declined or expired."
            } catch {
                guard !Task.isCancelled else { return }
                feedbackIsError = true
                feedbackMessage = vm.language == .zhCN ? "请检查公开应用 Client ID 和设备码授权设置。" : "Check the public client ID and device grant settings."
            }
        }
    }

    private func cancelDevicePoll() {
        devicePollTask?.cancel()
        devicePollTask = nil
        activeDeviceSession = nil
        isAuthenticating = false
    }

    private func signOut(providerId: String) {
        do {
            try RustSession.logoutProvider(providerId)
            vm.forgetConnection()
            vm.refreshAuthStatuses()
            feedbackIsError = false
            feedbackMessage = vm.language == .zhCN ? "已清除本机登录凭据。" : "Signed out locally."
        } catch {
            feedbackIsError = true
            feedbackMessage = vm.providerErrorMessage(error)
        }
    }

    private func resetCredentialDraft() {
        apiKeyDraft = ""
        hasSavedKey = activeProvider?.acceptsApiKey == true
            && KeychainVault.hasKey(forProvider: vm.selectedProviderId, endpoint: credentialEndpoint)
    }

    private func showKeychainError() {
        feedbackIsError = true
        feedbackMessage = vm.language == .zhCN ? "无法更新钥匙串。" : "Could not update Keychain."
    }

    private func runConnectionTest() {
        let providerId = vm.selectedProviderId
        let model = vm.customModelId.isEmpty ? nil : vm.customModelId
        let baseUrl = activeProvider?.baseUrl.isEmpty == true && !vm.customBaseUrl.isEmpty
            ? vm.customBaseUrl
            : nil
        let trimmedKey = KeychainVault.sanitizeKey(apiKeyDraft)
        let endpoint = credentialEndpoint
        let acceptsKey = activeProvider?.acceptsApiKey == true

        let destination = vm.currentConnection
        isTesting = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let key = acceptsKey ? (trimmedKey.isEmpty
                    ? try await vm.providerKeys.key(for: providerId, endpoint: endpoint) : trimmedKey) : nil
                let res = try await Task.detached(priority: .userInitiated) {
                    return try RustSession.testProviderConnection(
                        profile: providerId,
                        model: model,
                        baseUrl: baseUrl,
                        apiKey: key
                    )
                }.value
                defer { isTesting = false }
                if vm.currentConnection == destination, let detail = res.discoveredModelsDetail, !detail.isEmpty {
                    vm.imageInputModels = detail
                }
                var autoSavedNote = ""
                if res.ok && acceptsKey && !trimmedKey.isEmpty {
                    guard await vm.providerKeys.save(trimmedKey, for: providerId, endpoint: endpoint) else {
                        showKeychainError()
                        return
                    }
                    apiKeyDraft = ""
                    hasSavedKey = true
                    autoSavedNote = vm.language == .zhCN ? "，密钥已存入本机钥匙串" : ", key saved to local Keychain"
                }
                feedbackIsError = !res.ok
                vm.verifiedConnection = res.ok ? destination : nil
                if res.ok && vm.currentConnection == destination { vm.rememberConnection() }
                feedbackMessage = vm.language == .zhCN
                    ? "连接成功（HTTP \(res.httpStatus)，\(res.latencyMs) ms\(autoSavedNote)）"
                    : "Connected (HTTP \(res.httpStatus), \(res.latencyMs) ms\(autoSavedNote))"
            } catch {
                await MainActor.run {
                    isTesting = false
                    feedbackIsError = true
                    feedbackMessage = vm.providerErrorMessage(error)
                }
            }
        }
    }

    private func syncModels() {
        let providerId = vm.selectedProviderId
        let baseUrl = activeProvider?.baseUrl.isEmpty == true && !vm.customBaseUrl.isEmpty
            ? vm.customBaseUrl
            : nil
        let trimmedKey = KeychainVault.sanitizeKey(apiKeyDraft)
        let endpoint = credentialEndpoint
        let acceptsKey = activeProvider?.acceptsApiKey == true && activeProvider?.publicModelList != true

        isSyncingModels = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let key = acceptsKey ? (trimmedKey.isEmpty
                    ? try await vm.providerKeys.key(for: providerId, endpoint: endpoint) : trimmedKey) : nil
                let models = try await Task.detached(priority: .userInitiated) {
                    return try RustSession.discoverProviderModels(profile: providerId, baseUrl: baseUrl, apiKey: key)
                }.value
                await MainActor.run {
                    isSyncingModels = false
                    guard providerId == vm.selectedProviderId, endpoint == credentialEndpoint else { return }
                    vm.imageInputModels = models
                    feedbackIsError = false
                    feedbackMessage = vm.language == .zhCN
                        ? "已同步 \(models.count) 个可用模型。"
                        : "Synced \(models.count) available models."
                }
            } catch {
                await MainActor.run {
                    isSyncingModels = false
                    feedbackIsError = true
                    feedbackMessage = vm.providerErrorMessage(error)
                }
            }
        }
    }

    private func detectLocalRuntimes() {
        isSyncingModels = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let runtimes = try await Task.detached(priority: .userInitiated) {
                    try RustSession.discoverLocalRuntimes()
                }.value
                await MainActor.run {
                    isSyncingModels = false
                    let running = runtimes.filter(\.running)
                    if let match = running.first(where: { $0.provider == vm.selectedProviderId }) ?? running.first {
                        vm.selectedProviderId = match.provider
                        vm.imageInputModels = match.models
                        if let firstVision = match.models.first(where: { $0.declaredImageInput == true }) ?? match.models.first {
                            vm.customModelId = firstVision.id
                        }
                        feedbackIsError = false
                        feedbackMessage = vm.language == .zhCN
                            ? "检测到本机运行中的 \(match.provider)（\(match.models.count) 个模型）。"
                            : "Detected running local \(match.provider) (\(match.models.count) models)."
                    } else {
                        feedbackIsError = true
                        feedbackMessage = vm.language == .zhCN
                            ? "未检测到运行中的 Ollama（11434）或 LM Studio（1234）。"
                            : "No running Ollama (11434) or LM Studio (1234) server detected."
                    }
                }
            } catch {
                await MainActor.run {
                    isSyncingModels = false
                    feedbackIsError = true
                    feedbackMessage = error.localizedDescription
                }
            }
        }
    }
}

#endif

enum ExportSizeChoice: Hashable {
    case full
    case limit(UInt32)
    case custom

    func maxEdge(input: String) -> UInt32? {
        switch self {
        case .full: return 0 // Only the explicit full-size option passes the FFI sentinel.
        case .limit(let edge): return edge
        case .custom:
            let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let edge = UInt32(text), edge >= 16 else { return nil }
            return edge
        }
    }

    static func outputSize(for project: ProjectInspect, maxEdge: UInt32) -> CGSize {
        project.outputSize(maxEdge: maxEdge)
    }
}

/// Export only the revision saved in the project, independent of comparison and canvas overlays.
public struct ExportSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var format = "jpeg"
    @State private var verification = ExportVerification.standard
    @State private var colorSpace = "srgb"
    @State private var showQueue = false
    @State private var quality = 92.0
    @State private var sizeChoice = ExportSizeChoice.full
    @State private var customEdge = "1600"
    @State private var savedProof: ExportProof?
    @State private var proposedProof: ExportProof?

    @State private var loupe = ExportLoupe()
    @GestureState private var motion: ExportLoupe.Pan?

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var zh: Bool { vm.language == .zhCN }
    private var maxEdge: UInt32? { sizeChoice.maxEdge(input: customEdge) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let project = vm.inspect {
                HStack(spacing: 16) {
                    Label(title, systemImage: "square.and.arrow.up")
                        .font(StudioStyle.heading)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize()
                    Spacer(minLength: 0)
                    if !vm.showExportDecision { otherFormats(project) }
                    Text(verbatim: URL(fileURLWithPath: project.originalPath).lastPathComponent)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if vm.showExportDecision {
                        zoomButton.disabled(savedProof?.image == nil && proposedProof?.image == nil)
                    }
                }
                .padding(.bottom, 20)

                if vm.showExportDecision {
                    versionChoice(project)
                } else {
                    HStack(alignment: .top, spacing: 24) {
                        previewColumn(project)
                        exportOptions.disabled(vm.isExporting)
                    }
                }
            }

            if let error = vm.exportError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.primary)
                    .font(.callout)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .help(error)
                    .padding(.top, 12)
            }

            Divider().padding(.vertical, 16)
            if vm.showExportDecision { versionActions } else { actions }
        }
        .padding(24)
        .frame(width: 620)
        .tint(StudioStyle.tint)
        .interactiveDismissDisabled(vm.isExporting)
        .modifier(ProposalConfirmation(vm: vm, inExport: true))
        .onChange(of: vm.showExportDecision ? vm.draftRecipe : nil) { loupe = ExportLoupe() }
        .task(id: vm.inspect) {
            guard let project = vm.inspect else { return }
            let image = await vm.comparisonPreview(geometry: project.recipe)
            guard !Task.isCancelled else { return }
            savedProof = ExportProof(project: project, recipe: project.recipe, image: image)
        }
        .task(id: vm.showExportDecision ? vm.draftRecipe : nil) {
            guard vm.showExportDecision, let project = vm.inspect else { proposedProof = nil; return }
            let recipe = vm.draftRecipe
            let image = await vm.comparisonPreview(geometry: recipe)
            guard !Task.isCancelled else { return }
            proposedProof = ExportProof(project: project, recipe: recipe, image: image)
        }
    }

    private var title: String {
        if vm.showExportDecision { return zh ? "选择导出版本" : "Choose a Version" }
        return zh ? "导出照片" : "Export Photo"
    }

    @ViewBuilder private func otherFormats(_ project: ProjectInspect) -> some View {
        if let session = vm.lookToolsSession {
            CubeExportButton(session: session, zh: zh).disabled(vm.isExporting)
        }
        Button(zh ? "批量导出…" : "Batch export…") { showQueue = true }
            .disabled(vm.isExporting)
            .sheet(isPresented: $showQueue) {
                BatchExportSheet(zh: zh, paths: [project.projectPath],
                                 format: format.hasSuffix("-hdr") ? "jpeg" : format,
                                 colorSpace: colorSpace, verification: verification, quality: Int(quality),
                                 maxEdge: maxEdge == 0 ? nil : maxEdge).studioSheet()
            }
    }

    private var linked: Bool {
        vm.inspect?.recipe.comparisonGeometry == vm.draftRecipe.comparisonGeometry
    }

    private var zoomButton: some View {
        let title = loupe.magnified ? (zh ? "适合窗口" : "Fit Both") : (zh ? "放大 3×" : "Zoom 3×")
        return Button(title, systemImage: loupe.magnified ? "arrow.down.right.and.arrow.up.left" : "plus.magnifyingglass") {
            loupe.toggle()
        }
        .fixedSize()
        .keyboardShortcut("z", modifiers: [])
        .help(ExportLoupe.hint(zh: zh, linked: linked))
        .accessibilityIdentifier("export.zoom")
    }

    private func proof(_ rendered: ExportProof?, recipe: EditRecipe, width: CGFloat, proposed: Bool = false) -> some View {
        ZStack {
            Color(white: 0.105)
            if let rendered, rendered.project == vm.inspect, rendered.recipe == recipe {
                if let image = rendered.image {
                    if vm.showExportDecision {
                        zoomableImage(image, proposed: proposed)
                    } else {
                        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    }
                } else {
                    Label(zh ? "预览不可用" : "Preview unavailable", systemImage: "photo").foregroundStyle(.white)
                }
            } else {
                ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
            }
        }
        .frame(width: width - 16, height: 204)
        .clipped()
        .padding(8)
        .background(Color(white: 0.105))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.bottom, 6)
    }

    private func zoomableImage(_ image: CGImage, proposed: Bool) -> some View {
        GeometryReader { proxy in
            let fit = ExportLoupe.Fit(image: CGSize(width: image.width, height: image.height), bounds: proxy.size)
            let pan = motion.map { loupe.panned($0, linked: linked) } ?? loupe
            Image(decorative: image, scale: 1)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .scaleEffect(pan.magnified ? ExportLoupe.scale : 1)
                .offset(pan.offset(proposed: proposed))
                .allowsHitTesting(false)
            Color.clear.contentShape(Rectangle())
                .onTapGesture { point in
                    loupe.toggle()
                    guard loupe.magnified else { return }
                    loupe = loupe.panned(fit.center(on: point, proposed: proposed), linked: linked)
                }
                .gesture(DragGesture(minimumDistance: 3)
                    .updating($motion) { value, motion, _ in
                        motion = .init(proposed: proposed, fit: fit, by: value.translation)
                    }
                    .onEnded { value in
                        loupe = loupe.panned(.init(proposed: proposed, fit: fit, by: value.translation), linked: linked)
                    })
                .help(ExportLoupe.hint(zh: zh, linked: linked))
        }
    }

    private func versionChoice(_ project: ProjectInspect) -> some View {
        HStack(alignment: .top, spacing: 16) {
            version(project, proposed: false)
            version(project, proposed: true)
        }
    }

    private func version(_ project: ProjectInspect, proposed: Bool) -> some View {
        let recipe = proposed ? vm.draftRecipe : project.recipe
        let size = project.outputSize(for: recipe, maxEdge: maxEdge ?? 0)
        let saved = zh ? "已保存版本 \(project.currentRevision)" : "Saved revision \(project.currentRevision)"
        let preview = zh ? "当前方案" : "Preview"
        return VStack(alignment: .leading, spacing: 6) {
            proof(proposed ? proposedProof : savedProof, recipe: recipe, width: 278, proposed: proposed)
            HStack {
                Text(proposed ? preview : saved).font(.headline)
                Spacer(minLength: 4)
                if proposed, let look = vm.renderedLook {
                    Text(verbatim: look.badge).font(.callout.monospacedDigit())
                }
            }
            Group {
                if maxEdge != nil {
                    Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px · \(zh ? "sRGB 预览" : "sRGB preview")")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if proposed {
                    Text(zh ? "应用后新增一个版本。" : "Applying creates a new revision.")
                } else {
                    Text(zh ? "保留方案，稍后可继续调整。" : "Keep the preview for later adjustments.")
                }
            }
            .font(.callout)
        }
        .frame(width: 278, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var versionActions: some View {
        HStack(spacing: 12) {
            Button(zh ? "返回预览" : "Cancel", role: .cancel) { vm.showExportSheet = false }
                .keyboardShortcut(.cancelAction)
            Spacer()
            Button(zh ? "使用已保存版本" : "Use Saved Revision") { vm.resolveExport(apply: false) }
                .accessibilityIdentifier("export.saved")
            Button(zh ? "应用方案并继续" : "Apply Preview and Continue") { vm.resolveExport(apply: true) }
                .buttonStyle(StudioActionStyle())
                .disabled(!vm.canApplyForExport)
                .accessibilityIdentifier("export.apply")
        }
    }

    private func previewColumn(_ project: ProjectInspect) -> some View {
        VStack(spacing: 6) {
            proof(savedProof, recipe: project.recipe, width: 224)
            if let maxEdge {
                let size = ExportSizeChoice.outputSize(for: project, maxEdge: maxEdge)
                Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px")
                    .font(.headline.monospacedDigit())
            } else {
                Text(zh ? "待设置尺寸" : "Choose a size").font(.headline)
            }
            Text(zh ? "已保存版本 \(project.currentRevision) · sRGB 预览" : "Saved revision \(project.currentRevision) · sRGB preview")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(width: 224)
        .accessibilityElement(children: .combine)
    }

    private var exportOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(vm.strings.exportFormat, systemImage: "doc").font(.headline)
            Picker(vm.strings.exportFormat, selection: $format) {
                Text("JPEG").tag("jpeg")
                Text("PNG 8").tag("png")
                Text("PNG 16").tag("png16")
                Text("TIFF 16").tag("tiff16")
                Text("TIFF 32").tag("tiff32")
                Text("WebP").tag("webp")
                Text(zh ? "JPEG · HDR 增益图" : "JPEG · HDR gain map").tag("jpeg-hdr")
                Text(zh ? "HEIC · HDR 增益图" : "HEIC · HDR gain map").tag("heic-hdr")
            }
            .pickerStyle(.menu)
            .labelsHidden()

            Group {
                if format == "jpeg" || format.hasSuffix("-hdr") {
                    HStack(spacing: 10) {
                        Text(vm.strings.exportQuality).font(.callout)
                        Slider(value: $quality, in: 1...100, step: 1)
                            .accessibilityLabel(vm.strings.exportQuality)
                        Text(verbatim: "\(Int(quality))").monospacedDigit()
                            .frame(width: 28, alignment: .trailing)
                    }
                } else if format == "tiff32" {
                    Text(zh ? "32 位线性浮点 · 保留超白数据" : "32-bit linear float · extended range")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    let depth = ["png16", "tiff16"].contains(format) ? 16 : 8
                    Text(zh ? "\(depth) 位无损" : "\(depth)-bit lossless")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 24)

            Divider().padding(.vertical, 2)
            if !format.hasSuffix("-hdr") { VerificationPicker(mode: $verification, zh: zh) }
            Label(vm.strings.exportColorSpace, systemImage: "paintpalette").font(.headline)
            Picker(vm.strings.exportColorSpace, selection: $colorSpace) {
                Text("sRGB").tag("srgb")
                Text("Display P3").tag("display-p3")
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Divider().padding(.vertical, 2)
            let label = zh ? "输出尺寸" : "Output size"
            Label(label, systemImage: "aspectratio").font(.headline)
            HStack(spacing: 8) {
                Picker(label, selection: $sizeChoice) {
                    Text(zh ? "原尺寸" : "Full size").tag(ExportSizeChoice.full)
                    ForEach([1024, 2048, 3840] as [UInt32], id: \.self) { edge in
                        Text(zh ? "长边 \(edge) px" : "Long edge \(edge) px").tag(ExportSizeChoice.limit(edge))
                    }
                    Text(zh ? "自定义长边" : "Custom long edge").tag(ExportSizeChoice.custom)
                }
                .labelsHidden()
                if sizeChoice == .custom {
                    TextField(zh ? "长边像素" : "Long edge in pixels", text: $customEdge)
                        .textFieldStyle(.roundedBorder)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 92)
                    Text("px").foregroundStyle(.secondary)
                }
            }

            if maxEdge == nil {
                Label(zh ? "请输入有效的整数，最小为 16 像素。" : "Enter a valid whole number of at least 16 px.",
                      systemImage: "exclamationmark.circle")
                    .foregroundStyle(.primary).font(.caption)
            } else {
                Text(zh ? "保留裁剪比例，小图不会放大。" : "Keeps the edited aspect ratio. No upscaling.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            if vm.isExporting {
                ProgressView().controlSize(.small)
                Text(zh ? "正在导出…" : "Exporting…").foregroundStyle(.secondary)
            } else if vm.exportsSavedWhilePreviewing {
                Text(zh ? "不含当前方案" : "Preview excluded").foregroundStyle(.secondary)
                Button(zh ? "重新选择版本" : "Change Version") { vm.reconsiderExport() }
                    .accessibilityIdentifier("export.reconsider")
            }
            Spacer()
            Button(role: .cancel) {
                vm.showExportSheet = false
            } label: {
                Label(zh ? "取消" : "Cancel", systemImage: "xmark")
            }
            .keyboardShortcut(.cancelAction)
            .disabled(vm.isExporting)

            Button(vm.strings.saveAs, systemImage: "square.and.arrow.up") {
                guard let maxEdge else { return }
                vm.exportPhoto(format: format, colorSpace: colorSpace, quality: UInt8(quality), maxEdge: maxEdge, verification: verification)
            }
            .buttonStyle(StudioActionStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(!vm.canSaveExport || maxEdge == nil)
        }
    }
}

/// Offline Apache-2.0 and third-party attribution notices sheet.
public struct LicensesSheet: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(vm.strings.aboutLicenses, systemImage: "doc.text")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(vm.strings.close, systemImage: "xmark") {
                    vm.showLicensesSheet = false
                }
            }

            ScrollView {
                Text(vm.licenseNotices)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 560, height: 420)
        .tint(StudioStyle.tint)
    }
}
