import AppKit
import SwiftUI

/// Multi-protocol AI provider, Coding Plan, and Web/Device OAuth settings sheet.
public struct AiSettingsSheet: View {
    @Bindable var vm: EditorViewModel
    @State private var apiKeyDraft: String = ""
    @State private var hasSavedKey = false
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
        try? RustSession.previewProviderConfig(
            profile: vm.selectedProviderId,
            baseUrl: vm.customBaseUrl,
            apiKeyDraft: apiKeyDraft
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(vm.strings.aiSettings)
                    .font(.title3.weight(.semibold))
                Spacer()
                if let active = activeProvider, !active.offline {
                    let hasKeychain = !apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let signedIn = (activeStatus?.authenticated == true) || hasKeychain || hasSavedKey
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
                        HStack(spacing: 8) {
                            TextField(
                                vm.strings.modelLabel,
                                text: $vm.customModelId,
                                prompt: Text(active.defaultModel.isEmpty ? "gpt-4.1-mini" : active.defaultModel)
                            )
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
                        VStack(alignment: .leading, spacing: 4) {
                            if active.baseUrl.isEmpty {
                                TextField(vm.strings.baseUrlLabel, text: $vm.customBaseUrl)
                                    .onChange(of: vm.customBaseUrl) {
                                        vm.aiSendPreview = false
                                        discoveredModels = []
                                        resetCredentialDraft()
                                    }
                            } else {
                                LabeledContent(vm.strings.baseUrlLabel, value: active.baseUrl)
                            }
                            if let resolved = configPreview?.resolvedEndpoint, !resolved.isEmpty {
                                Text("\(vm.strings.requestPathPreview): \(resolved)")
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            if active.baseUrl.isEmpty {
                                Text(vm.strings.baseUrlHashTip)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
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
                                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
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

                        if active.acceptsApiKey {
                            SecureField(hasSavedKey
                                        ? (vm.language == .zhCN ? "密钥已存入钥匙串" : "Key saved in Keychain")
                                        : vm.strings.apiKeyLabel, text: $apiKeyDraft)
                            if hasSavedKey {
                                Button(vm.language == .zhCN ? "删除已保存密钥" : "Remove saved key", role: .destructive) {
                                    if KeychainVault.removeKey(forProvider: active.id, endpoint: credentialEndpoint) {
                                        resetCredentialDraft()
                                    } else {
                                        showKeychainError()
                                    }
                                }
                            }
                            if let hint = configPreview?.keyHint {
                                Text(hint.text(for: vm.language))
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                    } else if active.id == "ollama" || active.id == "lmstudio" {
                        HStack(spacing: 8) {
                            TextField(
                                vm.strings.modelLabel,
                                text: $vm.customModelId,
                                prompt: Text(active.defaultModel)
                            )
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

                    if let note = active.policyNote {
                        Text(note.text(for: vm.language))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)

                if !vm.providerAdvisories.isEmpty {
                    DisclosureGroup(vm.strings.policyAdvisoriesTitle) {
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
                    }
                }
            }
            .formStyle(.grouped)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.caption)
                    .foregroundStyle(feedbackIsError ? .orange : .green)
                    .padding(.horizontal, 4)
            }

            Text(vm.strings.privacyNotice)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            HStack {
                Button(vm.strings.testConnection, systemImage: "bolt.horizontal.circle") {
                    runConnectionTest()
                }
                .disabled(isTesting || isAuthenticating)

                Spacer()
                Button(vm.strings.done) {
                    cancelDevicePoll()
                    let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if activeProvider?.acceptsApiKey == true, !key.isEmpty {
                        guard let preview = configPreview, !preview.resolvedEndpoint.isEmpty else {
                            feedbackIsError = true
                            feedbackMessage = vm.language == .zhCN ? "请填写有效的服务端点。" : "Enter a valid service endpoint."
                            return
                        }
                        guard KeychainVault.saveKey(key, forProvider: vm.selectedProviderId, endpoint: credentialEndpoint) else {
                            showKeychainError()
                            return
                        }
                    }
                    vm.refreshAuthStatuses()
                    vm.showSettingsSheet = false
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            resetCredentialDraft()
            vm.refreshAuthStatuses()
        }
        .onDisappear {
            cancelDevicePoll()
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
                    feedbackMessage = error.localizedDescription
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
                    feedbackMessage = error.localizedDescription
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
            feedbackMessage = error.localizedDescription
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
        let baseUrl = vm.customBaseUrl.isEmpty ? nil : vm.customBaseUrl
        let trimmedKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = credentialEndpoint
        let acceptsKey = activeProvider?.acceptsApiKey == true

        isTesting = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let res = try await Task.detached(priority: .userInitiated) {
                    let key = acceptsKey ? (trimmedKey.isEmpty
                        ? KeychainVault.loadKey(forProvider: providerId, endpoint: endpoint) : trimmedKey) : nil
                    return try RustSession.testProviderConnection(
                        profile: providerId,
                        model: model,
                        baseUrl: baseUrl,
                        apiKey: key
                    )
                }.value
                await MainActor.run {
                    isTesting = false
                    if let detail = res.discoveredModelsDetail, !detail.isEmpty {
                        discoveredModels = detail
                    }
                    feedbackIsError = !res.ok
                    feedbackMessage = vm.language == .zhCN
                        ? "连接成功（HTTP \(res.httpStatus)，\(res.latencyMs) ms，鉴权来源：\(res.authSource)）"
                        : "Connected (HTTP \(res.httpStatus), \(res.latencyMs) ms, auth: \(res.authSource))"
                }
            } catch {
                await MainActor.run {
                    isTesting = false
                    feedbackIsError = true
                    feedbackMessage = error.localizedDescription
                }
            }
        }
    }

    private func syncModels() {
        let providerId = vm.selectedProviderId
        let baseUrl = vm.customBaseUrl.isEmpty ? nil : vm.customBaseUrl
        let trimmedKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint = credentialEndpoint
        let acceptsKey = activeProvider?.acceptsApiKey == true

        isSyncingModels = true
        feedbackMessage = nil
        feedbackIsError = false
        Task {
            do {
                let models = try await Task.detached(priority: .userInitiated) {
                    let key = acceptsKey ? (trimmedKey.isEmpty
                        ? KeychainVault.loadKey(forProvider: providerId, endpoint: endpoint) : trimmedKey) : nil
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
                    feedbackMessage = error.localizedDescription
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
            .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(20)
        .frame(width: 560, height: 420)
    }
}
