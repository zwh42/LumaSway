import AppKit
import SwiftUI

/// Multi-protocol AI provider, Coding Plan, and Web/Device OAuth settings sheet.
public struct AiSettingsSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var apiKeyDraft: String = ""
    @State private var revealApiKey: Bool = false
    @State private var hasSavedKey = false
    @State private var isWritingKey = false
    @State private var isAuthenticating: Bool = false
    @State private var isTesting: Bool = false
    @State private var isSyncingModels: Bool = false
    @State private var discoveredModels: [DiscoveredModel] = []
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
                    let signedIn = (activeStatus?.authenticated == true) || hasDraftKey || hasSavedKey
                    Text(signedIn ? vm.strings.signedInBadge : vm.strings.notSignedInBadge)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            (signedIn ? Color.green : Color.secondary).opacity(0.18),
                            in: Capsule()
                        )
                        .foregroundStyle(signedIn ? .green : .secondary)
                }
            }

            Form {
                Picker(vm.strings.providerLabel, selection: $vm.selectedProviderId) {
                    ForEach(vm.providers) { p in
                        let badge = vm.strings.providerCategoryLabel(p.category)
                        Text(badge.isEmpty
                             ? "\(p.displayName.text(for: vm.language)) (\(p.region))"
                             : "[\(badge)] \(p.displayName.text(for: vm.language))")
                            .tag(p.id)
                    }
                }
                .onChange(of: vm.selectedProviderId) {
                    cancelDevicePoll()
                    discoveredModels = []
                    feedbackMessage = nil
                    resetCredentialDraft()
                    vm.refreshAuthStatuses()
                }

                if let active = activeProvider {
                    if !active.offline {
                        if active.acceptsApiKey {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Text(vm.strings.apiKeyLabel)
                                        .font(.subheadline.weight(.medium))
                                    if hasSavedKey {
                                        Label(vm.strings.keySavedBadge, systemImage: "lock.shield.fill")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.14), in: Capsule())
                                    }
                                    Spacer()
                                    if hasSavedKey {
                                        Button(vm.strings.removeKeyButton, role: .destructive) {
                                            Task { await removeSavedKey() }
                                        }
                                        .controlSize(.small)
                                    }
                                }

                                HStack(spacing: 6) {
                                    Group {
                                        if revealApiKey {
                                            TextField(
                                                "",
                                                text: $apiKeyDraft,
                                                prompt: Text(hasSavedKey ? vm.strings.apiKeySavedPlaceholder : vm.strings.apiKeyPlaceholder)
                                            )
                                        } else {
                                            SecureField(
                                                "",
                                                text: $apiKeyDraft,
                                                prompt: Text(hasSavedKey ? vm.strings.apiKeySavedPlaceholder : vm.strings.apiKeyPlaceholder)
                                            )
                                        }
                                    }
                                    .labelsHidden()
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))
                                    .onSubmit {
                                        Task { await saveDraftKeyIfPresent(showSuccessFeedback: true) }
                                    }

                                    Button {
                                        revealApiKey.toggle()
                                    } label: {
                                        Image(systemName: revealApiKey ? "eye.slash" : "eye")
                                    }
                                    .buttonStyle(.borderless)
                                    .help(vm.language == .zhCN ? "显示或隐藏输入内容" : "Show or hide key")

                                    Button(vm.strings.saveKeyButton) {
                                        Task { await saveDraftKeyIfPresent(showSuccessFeedback: true) }
                                    }
                                    .disabled(!hasDraftKey || isAuthenticating)
                                }

                                if let hint = configPreview?.keyHint {
                                    Text(hint.text(for: vm.language))
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }

                                Label(vm.strings.apiKeyLocalOnlyNote, systemImage: "lock.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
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
                                        .disabled(isAuthenticating)
                                    }
                                    if activeStatus?.credentialSource == "authStore" {
                                        Button(vm.strings.signOutProvider, role: .destructive) {
                                            signOut(providerId: active.id)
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
                                            Button(vm.strings.copyCode) {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(dev.userCode, forType: .string)
                                            }
                                            if let url = URL(string: dev.verificationUriComplete ?? dev.verificationUri) {
                                                Button(vm.strings.openVerificationPage) {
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
                                        Button(model.supportsVision ? "\(model.id) [Vision]" : "\(model.id) [Text]") {
                                            vm.customModelId = model.id
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                            Button(vm.strings.syncModels) {
                                syncModels()
                            }
                            .disabled(isSyncingModels || isAuthenticating)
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
                                    vm.aiSendPreview = false
                                    discoveredModels = []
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
                                        Button(model.supportsVision ? "\(model.id) [Vision]" : "\(model.id) [Text]") {
                                            vm.customModelId = model.id
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                            Button(vm.strings.detectLocalRuntimes) {
                                detectLocalRuntimes()
                            }
                            .disabled(isSyncingModels)
                        }
                    }
                }

                if let active = activeProvider {
                    if !active.offline {
                        Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                            .disabled(!active.supportsVision)
                        if !active.supportsVision {
                            Text(vm.language == .zhCN
                                 ? "当前服务商默认仅支持文本摘要模式（不发送预览图）。"
                                 : "This provider uses histogram & color summary mode only (no preview image upload).")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                }

                if activeProvider?.policyNote != nil || !vm.providerAdvisories.isEmpty {
                    DisclosureGroup(vm.strings.policyAdvisoriesTitle) {
                        VStack(alignment: .leading, spacing: 8) {
                            if let note = activeProvider?.policyNote {
                                Text(note.text(for: vm.language))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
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
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isWritingKey || isTesting || isSyncingModels)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.caption)
                    .foregroundStyle(feedbackIsError ? .orange : .green)
                    .padding(.horizontal, 4)
            }

            HStack {
                Button(vm.strings.testConnection, systemImage: "bolt.horizontal.circle") {
                    runConnectionTest()
                }
                .disabled(isTesting || isSyncingModels || isWritingKey || isAuthenticating)

                Spacer()
                Button(vm.strings.done) {
                    cancelDevicePoll()
                    Task {
                        guard await saveDraftKeyIfPresent(showSuccessFeedback: false) else { return }
                        vm.refreshAuthStatuses()
                        vm.showSettingsSheet = false
                    }
                }
                .disabled(isWritingKey || isTesting || isSyncingModels)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear {
            resetCredentialDraft()
            vm.refreshAuthStatuses()
        }
        .onDisappear {
            cancelDevicePoll()
            apiKeyDraft = ""
            revealApiKey = false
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
        isWritingKey = true
        defer { isWritingKey = false }
        guard await vm.providerKeys.save(key, for: vm.selectedProviderId, endpoint: credentialEndpoint) else {
            showKeychainError()
            return false
        }
        apiKeyDraft = ""
        revealApiKey = false
        hasSavedKey = true
        if showSuccessFeedback {
            feedbackIsError = false
            feedbackMessage = vm.language == .zhCN
                ? "密钥已加密保存至本机钥匙串（仅本机可用，绝不上传）。"
                : "API key saved securely to local macOS Keychain."
        }
        return true
    }

    private func removeSavedKey() async {
        guard !isWritingKey else { return }
        isWritingKey = true
        defer { isWritingKey = false }
        if await vm.providerKeys.remove(for: vm.selectedProviderId, endpoint: credentialEndpoint) {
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
        cancelDevicePoll()
        isAuthenticating = true
        feedbackMessage = nil
        feedbackIsError = false
        devicePollTask = Task {
            do {
                let session = try await Task.detached(priority: .userInitiated) {
                    try RustSession.startDeviceLogin(providerId)
                }.value
                await MainActor.run {
                    activeDeviceSession = session
                    if let url = URL(string: session.verificationUriComplete ?? session.verificationUri) {
                        NSWorkspace.shared.open(url)
                    }
                }
                var interval = max(UInt64(1), session.intervalSecs)
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(interval))
                    let outcome = try await Task.detached(priority: .userInitiated) {
                        try RustSession.pollDeviceLogin(providerId, session: session)
                    }.value
                    switch outcome.status {
                    case "authorized":
                        await MainActor.run {
                            activeDeviceSession = nil
                            isAuthenticating = false
                            vm.refreshAuthStatuses()
                            feedbackIsError = false
                            feedbackMessage = vm.language == .zhCN
                                ? "已完成 \(providerId) 设备登录。"
                                : "Signed in to \(providerId)."
                        }
                        return
                    case "pending":
                        interval = max(UInt64(1), outcome.intervalSecs ?? interval)
                    case "expired":
                        await MainActor.run {
                            activeDeviceSession = nil
                            isAuthenticating = false
                            feedbackIsError = true
                            feedbackMessage = vm.language == .zhCN
                                ? "设备授权码已过期，请重新获取。"
                                : "Device authorization code expired. Try again."
                        }
                        return
                    default:
                        await MainActor.run {
                            activeDeviceSession = nil
                            isAuthenticating = false
                            feedbackIsError = true
                            feedbackMessage = outcome.detail ?? "Authorization denied."
                        }
                        return
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    activeDeviceSession = nil
                    isAuthenticating = false
                }
            } catch {
                await MainActor.run {
                    activeDeviceSession = nil
                    isAuthenticating = false
                    feedbackIsError = true
                    feedbackMessage = vm.providerErrorMessage(error)
                }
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
        revealApiKey = false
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
                if let detail = res.discoveredModelsDetail, !detail.isEmpty {
                    discoveredModels = detail
                }
                var autoSavedNote = ""
                if res.ok && acceptsKey && !trimmedKey.isEmpty {
                    guard await vm.providerKeys.save(trimmedKey, for: providerId, endpoint: endpoint) else {
                        showKeychainError()
                        return
                    }
                    apiKeyDraft = ""
                    revealApiKey = false
                    hasSavedKey = true
                    autoSavedNote = vm.language == .zhCN ? "，密钥已存入本机钥匙串" : ", key saved to local Keychain"
                }
                feedbackIsError = !res.ok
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
        let acceptsKey = activeProvider?.acceptsApiKey == true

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
                    discoveredModels = models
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
                        discoveredModels = match.models
                        if let firstVision = match.models.first(where: \.supportsVision) ?? match.models.first {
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

/// Export configuration sheet supporting JPEG, PNG, 16-bit TIFF, WebP, sRGB, and Display P3.
public struct ExportSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var format: String = "jpeg"
    @State private var colorSpace: String = "srgb"
    @State private var quality: Double = 92
    @State private var maxEdgeText: String = "0"

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(vm.strings.exportPhoto)
                .font(.title3.weight(.semibold))

            Form {
                Picker(vm.strings.exportFormat, selection: $format) {
                    Text("JPEG (8-bit)").tag("jpeg")
                    Text("PNG (Lossless)").tag("png")
                    Text("TIFF (16-bit)").tag("tiff16")
                    Text("WebP (Lossless)").tag("webp")
                }

                Picker(vm.strings.exportColorSpace, selection: $colorSpace) {
                    Text("sRGB").tag("srgb")
                    Text("Display P3").tag("display-p3")
                }

                if format == "jpeg" {
                    HStack {
                        Text(vm.strings.exportQuality)
                        Slider(value: $quality, in: 60...100, step: 1)
                        Text("\(Int(quality))")
                            .monospacedDigit()
                            .frame(width: 34)
                    }
                }

                TextField(vm.strings.exportMaxEdge, text: $maxEdgeText)
            }
            .formStyle(.grouped)

            HStack {
                Button(vm.strings.close, role: .cancel) {
                    vm.showExportSheet = false
                }
                Spacer()
                Button(vm.strings.saveAs, systemImage: "square.and.arrow.up") {
                    let edge = UInt32(maxEdgeText.trimmingCharacters(in: .whitespaces)) ?? 0
                    vm.exportPhoto(
                        format: format,
                        colorSpace: colorSpace,
                        quality: UInt8(quality),
                        maxEdge: edge
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
        }
        .padding(20)
        .frame(width: 440)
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
                Text(vm.strings.aboutLicenses)
                    .font(.title3.weight(.semibold))
                Spacer()
                Button(vm.strings.close) {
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
    }
}
