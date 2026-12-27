import Foundation
import Photos
import SwiftUI
import UIKit

struct AgentSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let language: AppLanguage
    @Binding var preferredLanguage: String
    let presets: [ProviderPreset]
    let onSave: (ProviderConfiguration) -> Void
    @State private var chooseAPI: Bool
    @State private var draft: ProviderConfiguration
    @State private var key = ""
    @State private var hasKey = false
    @State private var errorMessage: String?
    @State private var notices: String?
    @State private var availableModels: [DiscoveredModel] = []
    @State private var modelSearch: UUID?
    @State private var showPrivacy = false
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    @State private var showCameraHelp = false
    #endif
    @State private var deviceLogin = false
    @State private var openRouterLogin: OpenRouterCodeLogin?
    @State private var authorizedKeyReady = false
    @State private var pendingLogin: HFLogin?
    private let keys = ProviderKeyStore()
    @Environment(\.scenePhase) private var phase
    @State private var mode = KeyProtection.everyUse
    @State private var saving = false
    @State private var confirmDelete = false
    @State private var legacy = false

    init(language: AppLanguage, preferredLanguage: Binding<String>, configuration: ProviderConfiguration,
         presets: [ProviderPreset], startWithAPI: Bool = false, onSave: @escaping (ProviderConfiguration) -> Void) {
        self.language = language
        self._preferredLanguage = preferredLanguage
        self.presets = presets
        _chooseAPI = State(initialValue: startWithAPI)
        self.onSave = onSave
        var initial = configuration
        if initial.hasFixedEndpoint, let preset = initial.preset {
            initial.endpoint = preset.baseUrl
        }
        self._draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if !presets.isEmpty {
                    providerSection
                    Section {
                        NavigationLink {
                            AgentPrivacyView(configuration: draft, language: language, onRemove: resetCredentialDraft)
                        } label: {
                            Label(language.text("Security & Privacy", "安全与隐私"), systemImage: "lock.shield")
                        }
                        .accessibilityIdentifier("provider.security")
                    }
                }
                #endif
                Section(language.text("Interface language", "界面语言")) {
                    Picker(language.text("Language", "语言"), selection: $preferredLanguage) {
                        Text(language.text("System", "跟随系统")).tag("")
                        Text("English").tag("en")
                        Text("简体中文").tag("zh-CN")
                    }
                }
                Section {
                    Button(language.text("Privacy policy", "隐私政策")) { showPrivacy = true }
                    #if LUMASWAY_LOCAL_ADVISOR_ONLY
                    Button(language.text("Camera import help", "相机导入帮助")) { showCameraHelp = true }
                        .accessibilityIdentifier("support.camera-help")
                    #endif
                    if let value = Bundle.main.object(forInfoDictionaryKey: "LumaSwaySupportURL") as? String,
                       let url = URL(string: value), url.scheme == "https" {
                        Link(language.text("Help and support", "帮助与支持"), destination: url)
                    }
                    if let value = Bundle.main.object(forInfoDictionaryKey: "LumaSwayAppFilingNumber") as? String,
                       !value.isEmpty, let registry = URL(string: "https://beian.miit.gov.cn/") {
                        Link(value, destination: registry)
                    }
                    DisclosureGroup(language.text("Licenses and credits", "许可与鸣谢")) {
                        Text(notices ?? "Apache-2.0").font(.footnote).textSelection(.enabled)
                    }
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.orange).font(.footnote) }
            }
            .modifier(AgentPrivacyCover())
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .navigationTitle(language.text("Settings", "设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("Close", "关闭")) { dismiss() }.disabled(saving) }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if !presets.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.text("Save", "保存"), action: save)
                            .disabled(!canSave || saving || modelSearch != nil)
                            .accessibilityIdentifier("provider.save")
                    }
                }
                #endif
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            .navigationDestination(isPresented: $chooseAPI) {
                ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile)
            }
            .onChange(of: draft.selectedModel) { _, _ in
                draft.photoOption = nil
                if !availableModels.isEmpty { draft.updateImageInput(from: availableModels) }
            }
            .task(id: draft.keyAccount) {
                hasKey = draft.requiresKey && draft.preset?.mobileGroup != nil && keys.contains(for: draft)
                mode = .everyUse
                legacy = false
                if hasKey {
                    do { mode = try keys.protection(for: draft) ?? .everyUse }
                    catch {
                        legacy = true
                        errorMessage = ProviderIssue.from(error, language: language).message
                    }
                }
            }
            .onChange(of: phase) { _, phase in
                if phase == .background {
                    key = ""
                    authorizedKeyReady = false
                    pendingLogin = nil
                    clearModelSearch()
                }
            }
            .onDisappear { if modelSearch != nil || saving { AgentAccess.lock() } }
            .task(id: modelSearch) {
                if let modelSearch { await discoverModels(modelSearch) }
            }
            #endif
            .task {
                notices = await Task.detached { try? RustSession.loadLicenses().notices }.value
            }
            #if LUMASWAY_LOCAL_ADVISOR_ONLY
            .sheet(isPresented: $showCameraHelp) { CameraImportHelpView(language: language) }
            #endif
            .sheet(isPresented: $showPrivacy) {
                NavigationStack {
                    ScrollView {
                        Text(privacyPolicy).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                    .navigationTitle(language.text("Privacy policy", "隐私政策"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(language.text("Done", "完成")) { showPrivacy = false }
                        }
                    }
                }
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            .sheet(isPresented: $deviceLogin, onDismiss: finishSignIn) {
                DeviceAuthorizationView(language: language) { login in
                    guard eligible, draft.canAuthorizeDevice else { return }
                    pendingLogin = login
                    key = login.access
                    authorizedKeyReady = true
                }
            }
            .sheet(item: $openRouterLogin, onDismiss: finishSignIn) { login in
                OpenRouterAuthorizationView(language: language, login: login) { apiKey in
                    guard eligible, draft.canAuthorizeOpenRouter, !draft.usesOneTimeKey else { return }
                    key = apiKey
                    authorizedKeyReady = true
                }
            }
            #endif
        }
    }

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    @ViewBuilder private var providerSection: some View {
        Section(language.text("Agent provider", "Agent 服务")) {
            NavigationLink {
                ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile)
            } label: {
                LabeledContent(language.text("Provider", "服务商"), value: providerName)
            }
            .accessibilityIdentifier("provider.profile")
            if requiresEligibility && !draft.isUnconfigured {
                Toggle(isOn: Binding(get: { draft.eligibleAccount == true }, set: {
                    draft.eligibleAccount = $0
                    if !$0 { AgentAccess.lock(); clearModelSearch() }
                })) {
                    Text(language.text("I’m 18 or older and authorized to use this service in my region.",
                                       "我已满 18 岁，且有权在所在地区使用此服务。"))
                        .font(.subheadline)
                }
                .accessibilityIdentifier("provider.eligible")
            }
            if draft.canAuthorizeDevice {
                Button(language.text("Sign in with device code", "通过设备码登录"), systemImage: "person.badge.key") {
                    deviceLogin = true
                }
                .disabled(!eligible)
                .accessibilityIdentifier("provider.hf.authorize")
            }
            if draft.canAuthorizeOpenRouter && !draft.usesOneTimeKey {
                Button(language.text("Authorize with OpenRouter", "通过 OpenRouter 授权"), action: authorizeOpenRouter)
                    .disabled(!eligible)
                    .accessibilityIdentifier("provider.openrouter.authorize")
            }
            if !draft.isUnconfigured {
                if draft.preset?.mobileGroup != nil {
                    providerFields
                } else {
                    Text(ProviderIssue.from(ProviderConfigurationError.profile, language: language).message)
                        .foregroundStyle(.secondary)
                }
            }
        }
        if draft.isUnconfigured {
            Section {
                Button { chooseAPI = true } label: {
                    Label(language.text("Connect API key · BYOK", "接入 API Key · BYOK"), systemImage: "key.fill")
                }
                .accessibilityIdentifier("provider.services")
            } footer: {
                Text(ProviderConfiguration.region == .mainland
                     ? language.text("Use a personal API key for a listed mainland service. Review every request. Your provider may charge for usage.",
                                     "使用下列中国大陆服务商的个人 API 密钥。每次发送前确认，服务商可能按用量计费。")
                     : language.text("Choose your provider. OpenRouter supports browser authorization and Hugging Face supports device codes. Review sharing on your first send.",
                                   "选择服务商。OpenRouter 支持网页授权，Hugging Face 支持设备码登录。首次发送时确认共享范围。"))
            }
        }
    }
    #endif

    private var requiresEligibility: Bool {
        #if LUMASWAY_REVIEWED_BYOK
        true
        #else
        ProviderConfiguration.region == .mainland
        #endif
    }

    private var eligible: Bool { !requiresEligibility || draft.eligibleAccount == true }

    private var suggestedIssuer: ProviderPreset? {
        let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = MobileAPI.issuer(of: token), id != draft.profile else { return nil }
        return presets.first { $0.id == id && MobileAPI.available($0) }
    }

    private var keyIssue: String? {
        guard draft.requiresKey, !key.isEmpty else { return nil }
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && (draft.model.contains(trimmed) || draft.endpoint.contains(trimmed)) {
            return language.text("Keep the key out of the model and endpoint fields.", "请勿将密钥填入模型或端点。")
        }
        if requiresEligibility, let issuer = MobileAPI.issuer(of: trimmed), issuer != draft.profile {
            if let match = suggestedIssuer {
                return language.text("This key looks like a key for \(match.displayName.text(for: language)).",
                                     "密钥格式与\(match.displayName.text(for: language))匹配。")
            }
            return language.text("This key type isn’t available in this version.", "此版本暂不支持这种密钥。")
        }
        if trimmed.hasPrefix("st-"), ["bailian", "bailian-sg"].contains(draft.profile) {
            return language.text("For a temporary key, turn on Enter a key for each request.", "百炼临时密钥请开启「仅本次使用」。")
        }
        guard let preview = try? RustSession.previewProviderConfig(profile: draft.profile, apiKeyDraft: trimmed) else {
            return language.text("Check the key format.", "请检查密钥格式。")
        }
        return preview.keyHint?.text(for: language)
    }

    private var canSave: Bool {
        if draft.isUnconfigured || !eligible { return false }
        let hasModel = !draft.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || draft.preset?.defaultModel.isEmpty == false
        return hasModel && keyIssue == nil && (!draft.requiresKey || draft.usesOneTimeKey || hasKey || !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var providerName: String {
        if draft.isUnconfigured { return language.text("Select a provider", "选择服务商") }
        return draft.preset?.displayName.text(for: language) ?? language.text("Previous provider", "原服务商")
    }

    @ViewBuilder private var providerFields: some View {
        if draft.hasFixedEndpoint {
            LabeledContent(language.text("API endpoint", "API 端点"), value: draft.endpoint)
                .accessibilityIdentifier("provider.fixed-endpoint")
        } else {
            TextField(language.text("API endpoint", "API 端点"),
                      text: Binding(get: { draft.endpoint }, set: updateEndpoint))
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .accessibilityIdentifier("provider.endpoint")
        }
        if draft.requiresKey {
            Toggle(language.text("Enter a key for each request", "仅本次使用，每次发送时输入密钥"), isOn: Binding(
                get: { draft.usesOneTimeKey }, set: { enabled in
                    draft.oneTimeKey = enabled ? true : nil
                    draft.photoOption = nil
                    AgentAccess.lock()
                    key = ""
                    authorizedKeyReady = false
                    pendingLogin = nil
                    clearModelSearch()
                }))
                .accessibilityIdentifier("provider.one-time")
        }
        if draft.preset?.interactivePlan == true, let note = draft.preset?.policyNote {
            Text(note.text(for: language)).font(.footnote).foregroundStyle(.secondary)
        }
        if draft.usesOneTimeKey {
            Text(language.text("Enter a dedicated or short-lived key when you confirm sending. Nothing is saved. Any previously saved key stays unused until you switch back or delete it.",
                               "发送确认时输入专用或短期密钥，本次凭据不保存。以前保存的密钥会保留，切回保存模式后可使用或删除。"))
                .font(.footnote).foregroundStyle(.secondary)
        } else if draft.requiresKey {
            credentialFields
            Picker(language.text("Key protection", "密钥保护"), selection: $mode) {
                ForEach(KeyProtection.allCases, id: \.self) { value in Text(value.title(language)).tag(value) }
            }
            .accessibilityIdentifier("provider.protection")
            Text(protectionText).font(.footnote).foregroundStyle(.secondary)
            if legacy { Text(AgentSecurityError.migration.message(language)).font(.footnote) }
        }
        LabeledContent(language.text("Model", "模型")) {
            if draft.isMainland {
                Text(draft.selectedModel).accessibilityIdentifier("provider.fixed-model")
            } else {
                TextField(language.text("Model ID", "模型 ID"), text: $draft.model)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("provider.model")
            }
        }
        if draft.isMainland {
            Text(language.text("Fixed mainland API and model. Review the recipient and attachments every time. Your provider may charge for usage.",
                               "中国大陆版固定直连所选服务商和模型。每次发送前核对接收方和附件，服务商可能按用量计费。"))
                .font(.footnote).foregroundStyle(.secondary)
        } else if draft.preset?.interactivePlan == true {
            Text(language.text("Use your plan’s model ID. Connects only when you confirm in Agent.",
                               "请填写套餐内的模型 ID。仅在 Agent 中确认发送时连接。"))
                .font(.footnote).foregroundStyle(.secondary)
        } else if draft.usesOneTimeKey && draft.preset?.publicModelList != true {
            Text(language.text("Enter a model ID manually. No saved key will be used for discovery.", "请手填模型 ID，不会使用已保存的密钥查找模型。"))
                .font(.footnote).foregroundStyle(.secondary)
        } else if modelSearch != nil {
            ProgressView(language.text("Loading models…", "正在查找模型…"))
        } else if !availableModels.isEmpty {
            NavigationLink {
                ModelPicker(language: language, models: availableModels.map(\.id), selection: $draft.model)
            } label: {
                Label(language.text("Choose a model", "选择模型"), systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("provider.choose-model")
        } else {
            Button(language.text("Find models", "查找模型"), systemImage: "magnifyingglass") { modelSearch = UUID() }
                .disabled(!eligible || keyIssue != nil || (draft.preset?.publicModelList != true && draft.requiresKey && !hasKey && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityIdentifier("provider.find-models")
            Text(draft.preset?.publicModelList == true
                 ? language.text("Public model list. No key, message or photo is sent.", "查询公开模型列表，不发送密钥、对话或照片。")
                 : draft.requiresKey
                 ? language.text("Model lookup uses your key and sends no photo data.", "查找模型会使用你的密钥，不发送照片数据。")
                 : language.text("Model lookup sends no photo data.", "查找模型不发送照片数据。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        Toggle(language.text("Allow photo previews", "允许附加照片预览"), isOn: Binding(
            get: { draft.canAttachPhoto }, set: { draft.setPhotoPermission($0) }))
            .accessibilityIdentifier("provider.photo-permission")
            .disabled(draft.imageInput != true || modelSearch != nil)
        Text(photoExplanation)
            .font(.footnote).foregroundStyle(.secondary)
            .accessibilityIdentifier("provider.photo-support")
    }

    private var photoExplanation: String {
        switch draft.imageInput {
        case true:
            language.text("This model accepts images. To share a preview, tap the photo icon before sending. Turning this on sends nothing.",
                          "此模型支持图片输入。开启不会上传照片，仅发送你主动附加的预览。")
        case false:
            language.text("Previews are unavailable for this connection and model. You can send a text summary.",
                          "当前连接与模型未开放图片预览，仍可发送文字摘要。")
        case nil:
            draft.usesOneTimeKey && draft.preset?.publicModelList != true
                ? language.text("Image input is unconfirmed. Choose a verified model to enable previews.",
                                "尚未确认图片输入能力，请选择已确认支持图片的模型。")
                : language.text("Image input is unconfirmed. Use Find models or choose a verified model. Text summaries are available.",
                                "尚未确认图片输入能力。请查找模型或选择已确认支持图片的模型。仍可发送文字摘要。")
        }
    }

    private var protectionText: String {
        switch mode {
        case .everyUse: language.text("Authenticate with Face ID, Touch ID or your passcode whenever the saved key is read.",
                                      "每次读取已保存的密钥时，使用面容 ID、触控 ID 或锁屏密码验证。")
        case .fiveMinutes: language.text("Reuse authentication for up to five minutes. Locking, switching services or backgrounding ends the session.",
                                         "最多复用 5 分钟的身份验证。锁屏、切换服务商或转入后台后重新验证。")
        case .currentBiometrics: language.text("No passcode fallback. Changing enrolled biometrics invalidates this key. Keep a recovery option.",
                                               "仅使用当前面容或指纹，不能改用锁屏密码。重新录入后密钥失效，请保留恢复方式。")
        }
    }

    private var credentialFields: some View {
        Group {
            if hasKey && !legacy {
                Label(language.text("Saved in Keychain. Reused when you reopen the app.",
                                    "已存入本机钥匙串，重开应用后自动使用。"), systemImage: "lock.shield")
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("provider.key.saved")
            }
            SecureField(hasKey ? language.text("New API key (optional)", "新密钥（留空沿用原密钥）") :
                    language.text("API key", "API 密钥"), text: Binding(get: { key }, set: {
                        key = $0
                        authorizedKeyReady = false
                        pendingLogin = nil
                    }))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .privacySensitive()
            .accessibilityIdentifier("provider.key")
            .onChange(of: key) { _, _ in clearModelSearch() }
            if let hint = keyIssue {
                Label(hint, systemImage: "exclamationmark.triangle").font(.footnote)
                if let issuer = suggestedIssuer {
                    Button(language.text("Switch to \(issuer.displayName.text(for: language))",
                                         "切换至\(issuer.displayName.text(for: language))")) {
                        let input = key
                        selectProfile(issuer.id)
                        key = input
                    }
                    .accessibilityIdentifier("provider.switch-issuer")
                }
            }
            Text(language.text(
                "Save a dedicated key in this iPhone’s Keychain to reuse it next time. Requests may incur charges. Never paste keys into chat.",
                "点「保存」将专用密钥存入本机钥匙串，下次无需重新输入。服务商可能按调用计费，请勿把密钥贴进对话。"
            ))
            .font(.footnote).foregroundStyle(.secondary)
            if let note = draft.preset?.policyNote, ["huggingface", "vercel", "opencode", "gemini", "openai", "openrouter", "volcengine", "qianfan", "bailian", "bailian-sg"].contains(draft.profile) {
                Text(note.text(for: language)).font(.footnote).foregroundStyle(.secondary)
            }
            if authorizedKeyReady {
                Text(language.text("Tap Save to keep this authorized key.", "点按「保存」以保留已授权的密钥。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if hasKey {
                Button(language.text("Remove saved key", "删除已保存密钥"), role: .destructive) {
                    confirmDelete = true
                }
                .accessibilityIdentifier("provider.key.remove")
                .confirmationDialog(language.text("Remove this local key? The provider copy stays active.", "删除本机密钥？服务商端的密钥仍然有效。"),
                                    isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button(language.text("Remove", "删除"), role: .destructive) {
                        do {
                            try keys.delete(for: draft)
                            resetCredentialDraft()
                        } catch { errorMessage = ProviderIssue.from(error, language: language).message }
                    }
                }
            }
        }
    }

    private func authorizeOpenRouter() {
        guard eligible, draft.canAuthorizeOpenRouter else { return }
        do { openRouterLogin = try OpenRouterCodeLogin.begin() }
        catch {
            errorMessage = language.text("Couldn’t start OpenRouter authorization.", "无法发起 OpenRouter 授权。")
        }
    }

    private func selectProfile(_ id: String) {
        guard draft.profile != id else { return }
        guard let preset = presets.first(where: { $0.id == id && $0.mobileGroup == .openAPI }) else { return }
        let mainland = ProviderConfiguration.region == .mainland
        draft = ProviderConfiguration(profile: id, endpoint: preset.baseUrl, model: preset.defaultModel,
                                      oneTimeKey: mainland ? true : nil, mainland: mainland ? true : nil)
        resetCredentialDraft()
    }

    private func updateEndpoint(_ value: String) {
        let previous = draft.keyAccount
        draft.endpoint = value
        if draft.keyAccount != previous { draft.photoOption = nil; resetCredentialDraft() }
    }

    private func resetCredentialDraft() {
        AgentAccess.lock()
        mode = .everyUse
        legacy = false
        key = ""
        hasKey = false
        authorizedKeyReady = false
        pendingLogin = nil
        clearModelSearch()
    }

    private func clearModelSearch() {
        availableModels = []
        modelSearch = nil
        errorMessage = nil
    }

    private var privacyPolicy: String {
        let name = language == .zhCN ? "PrivacyPolicy-zh-Hans" : "PrivacyPolicy-en"
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let value = try? String(contentsOf: url, encoding: .utf8) else {
            return language.text("The bundled privacy policy is unavailable.", "暂时无法打开内置隐私政策。")
        }
        return value
    }

    private func discoverModels(_ search: UUID) async {
        guard eligible, keyIssue == nil else { clearModelSearch(); return }
        let selected = draft
        let input = key.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        defer { if modelSearch == search { modelSearch = nil } }
        do {
            let models = try await AgentConnection().models(selected, draft: input, language: language, grant: AgentAccess.generation)
            guard !Task.isCancelled, modelSearch == search else { return }
            guard draft.keyAccount == selected.keyAccount else { return }
            availableModels = models
            draft.updateImageInput(from: models)
            if models.isEmpty {
                errorMessage = language.text("Enter a model ID for this endpoint.", "请为此端点手动输入模型 ID。")
            }
        } catch let error as AgentSecurityError {
            if !Task.isCancelled { errorMessage = error.message(language) }
        } catch let error as ProviderConfigurationError {
            guard !Task.isCancelled, modelSearch == search else { return }
            errorMessage = ProviderIssue.from(error, language: language).message
        } catch {
            guard !Task.isCancelled, modelSearch == search else { return }
            errorMessage = language.text("Couldn’t list models. Check the endpoint and key, or enter a model ID.",
                                         "无法获取模型列表。请检查端点和密钥，或手动输入模型 ID。")
        }
    }

    private func finishSignIn() {
        guard authorizedKeyReady, !saving, !draft.usesOneTimeKey, phase == .active else { return }
        authorizedKeyReady = false
        save()
    }

    private func save() {
        do {
            draft.endpoint = draft.requestEndpoint
            draft.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
            try draft.validate()
            if draft.model.isEmpty, !draft.isUnconfigured { draft.model = draft.preset?.defaultModel ?? "" }
            guard canSave else { return }
            let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            let selected = draft
            let login = pendingLogin
            let grant = AgentAccess.generation
            saving = true
            Task {
                defer { saving = false }
                do {
                    if selected.requiresKey && !selected.usesOneTimeKey {
                        try await keys.save(newKey, for: selected, mode: mode, language: language, grant: grant, login: login)
                    }
                    guard phase != .background else { return }
                    key = ""
                    pendingLogin = nil
                    onSave(selected)
                    dismiss()
                } catch { errorMessage = ProviderIssue.from(error, language: language).message }
            }
        } catch { errorMessage = ProviderIssue.from(error, language: language).message }
    }
}

private struct DeviceAuthorizationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var client = Bundle.main.object(forInfoDictionaryKey: "LumaSwayHFClientID") as? String ?? ""
    @State private var session: DeviceLoginSession?
    @State private var operation: UUID?
    @State private var problem: String?
    let language: AppLanguage
    let onAuthorized: (HFLogin) -> Void

    private var clientID: String { client.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                if let session {
                    Section(language.text("Device code", "设备码")) {
                        Text(session.userCode).font(.title2.monospaced()).textSelection(.enabled).privacySensitive()
                        if let url = URL(string: session.verificationUri) {
                            Link(language.text("Open Hugging Face", "打开 Hugging Face"), destination: url)
                        }
                        Text(language.text("Enter this code on huggingface.co. Check the app name and inference permission. Return here after approving. Saving replaces this connection’s previous key in Keychain.",
                                           "在 huggingface.co 输入此代码，核对应用名称和推理权限。完成授权后返回这里。保存会替换本机钥匙串中此连接的原有密钥。"))
                        Button(language.text("Check and save sign-in", "检查授权并保存登录")) { operation = UUID() }
                            .disabled(operation != nil)
                    }
                } else {
                    Section(language.text("Public OAuth app", "公开 OAuth 应用")) {
                        TextField("Client ID", text: $client)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .disabled(operation != nil).accessibilityIdentifier("provider.hf.client")
                        Text(language.text("Use a public Hugging Face OAuth app with device flow and inference-api. Never enter a token or client secret here. You can also cancel and use a fine-grained inference token in Settings.",
                                           "使用支持设备码和 inference-api 的 Hugging Face 公开应用。这里仅填写 Client ID，切勿填写密钥或令牌。也可取消并在设置中直接填写仅有推理权限的令牌。"))
                            .font(.footnote).foregroundStyle(.secondary)
                        Link(language.text("Registration instructions", "查看注册说明"),
                             destination: URL(string: "https://huggingface.co/docs/hub/en/oauth")!)
                        Button(language.text("Get device code", "获取设备码")) { operation = UUID() }
                            .disabled(!RustSession.validPublicClientID(clientID) || operation != nil)
                            .accessibilityIdentifier("provider.hf.begin")
                    }
                }
                if operation != nil { ProgressView(language.text("Waiting for authorization…", "等待授权…")) }
                if let problem { Text(problem).foregroundStyle(.secondary) }
            }
            .modifier(AgentPrivacyCover())
            .navigationTitle("Hugging Face")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { operation = nil; session = nil; dismiss() }
                        .accessibilityIdentifier("provider.hf.cancel")
                }
            }
            .onChange(of: phase) { _, phase in if phase == .background { operation = nil } }
            .task(id: operation) { if let operation { await perform(operation) } }
        }
    }

    private func perform(_ id: UUID) async {
        problem = nil
        defer { if operation == id { operation = nil } }
        do {
            try await ProviderConfiguration.checkBeforeConnection()
            let grant = AgentAccess.generation
            try AgentAccess.check(grant)
            if var active = session {
                while operation == id {
                    guard Date().timeIntervalSince1970 < Double(active.expiresAt) else { break }
                    try await Task.sleep(for: .seconds(active.intervalSecs))
                    try await ProviderConfiguration.checkBeforeConnection()
                    try AgentAccess.check(grant)
                    guard operation == id, phase == .active else { return }
                    let current = active
                    let result = try await Task.detached { try RustSession.pollHFLogin(current) }.value
                    try AgentAccess.check(grant)
                    guard operation == id, phase == .active else { return }
                    if result.status == "pending" {
                        active.intervalSecs = max(5, result.intervalSecs ?? active.intervalSecs)
                        session = active
                        continue
                    }
                    if result.status == "authorized" {
                        onAuthorized(try HFLogin(client: active.clientId, result: result))
                        session = nil
                        dismiss()
                        return
                    }
                    break
                }
                session = nil
                problem = language.text("Authorization declined or expired. Request a new code.", "授权被拒绝或已过期，请重新获取设备码。")
            } else {
                let value = clientID
                let challenge = try await Task.detached { try RustSession.beginHFLogin(clientID: value) }.value
                try AgentAccess.check(grant)
                guard operation == id, phase == .active else { return }
                session = challenge
            }
        } catch {
            if !Task.isCancelled && operation == id {
                session = nil
                problem = language.text("Authorization failed. Check the public client ID, device flow and inference permission.",
                                        "授权失败。请检查公开应用的 Client ID、设备码登录和推理权限。")
            }
        }
    }
}

private struct OpenRouterAuthorizationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @Environment(\.scenePhase) private var phase
    @State private var request: UUID?
    @State private var failed = false
    let language: AppLanguage
    let login: OpenRouterCodeLogin
    let onAuthorized: (String) -> Void

    private var enteredCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(language.text("Authorize LumaSway in your browser, then copy the one-time code back here.",
                                       "在浏览器中授权弄影，再复制一次性授权码并粘贴到这里。"))
                    Text(language.text("Suggested limit US$5 for 30 days. You can edit both in OpenRouter. After saving, check the actual limits in Security & Privacy.",
                                       "建议总额度 5 美元，有效期 30 天，可在 OpenRouter 修改。保存后可在「安全与隐私」查询实际限额。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Link(language.text("Open OpenRouter", "打开 OpenRouter"), destination: login.authorizationURL)
                        .accessibilityIdentifier("provider.openrouter.browser")
                }
                Section {
                    Text(language.text("Verification saves this login in Keychain and replaces any previous key for this connection.",
                                       "验证成功后将登录保存到本机钥匙串，并替换此连接原有的密钥。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    SecureField(language.text("Authorization code", "一次性授权码"), text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("provider.openrouter.code")
                        .disabled(request != nil)
                    if request != nil {
                        ProgressView(language.text("Verifying code…", "正在验证授权码…"))
                    } else {
                        Button(language.text("Verify and save", "验证并保存")) { request = UUID() }
                            .disabled(enteredCode.isEmpty)
                            .accessibilityIdentifier("provider.openrouter.verify")
                    }
                    if failed {
                        Text(language.text("OpenRouter couldn’t verify this code. Copy the code again or restart authorization.",
                                           "OpenRouter 无法验证此授权码。请重新复制授权码或重新发起授权。"))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .modifier(AgentPrivacyCover())
            .navigationTitle(language.text("OpenRouter authorization", "OpenRouter 授权"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { dismiss() }
                        .accessibilityIdentifier("provider.openrouter.cancel")
                }
            }
            .onChange(of: phase) { _, phase in
                if phase == .background { code = ""; request = nil }
            }
            .task(id: request) {
                if request != nil { await redeem() }
            }
        }
    }

    private func redeem() async {
        failed = false
        defer { request = nil }
        do {
            let key = try await login.redeem(enteredCode)
            onAuthorized(key)
            dismiss()
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

#if LUMASWAY_LOCAL_ADVISOR_ONLY
private struct CameraImportHelpView: View {
    private struct SupportDocument: Decodable {
        let app: String
        let schemaVersion: Int
        let help: [String: String]
    }

    @Environment(\.dismiss) private var dismiss
    @State private var guidance: String?
    let language: AppLanguage

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(guidance ?? language.text(
                    "Connect the camera and iPhone to the same Wi-Fi network and allow Local Network access in Settings. If a transfer stops, reopen the receiver and resend the affected files.",
                    "请将相机与 iPhone 接入同一 Wi‑Fi，并在设置中允许本地网络访问。传输中断后可重新开启接收，再从相机重发受影响的文件。"
                ))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .accessibilityIdentifier("support.camera-guidance")
            }
            .navigationTitle(language.text("Camera import help", "相机导入帮助"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                }
            }
        }
        .task { await updateGuidance() }
    }

    private func updateGuidance() async {
        guard let url = URL(string: "https://api.kachaapp.cn/lumasway/v1/support.json") else { return }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
              data.count <= 4096, let document = try? JSONDecoder().decode(SupportDocument.self, from: data),
              document.app == "com.lumasway.ios", document.schemaVersion == 1,
              let updated = document.help[language == .zhCN ? "zh-Hans" : "en"],
              !updated.isEmpty, !Task.isCancelled else { return }
        guidance = updated
    }
}
#endif

private struct ModelPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let language: AppLanguage
    let models: [String]
    @Binding var selection: String

    var body: some View {
        let terms = search.split(whereSeparator: { $0.isWhitespace }).map { MobileAPI.normalized(String($0)) }
        let matches = models.filter { model in
            let name = MobileAPI.normalized(model)
            return terms.allSatisfy { name.contains($0) }
        }
        List(matches, id: \.self) { model in
            Button {
                selection = model
                dismiss()
            } label: {
                HStack {
                    Text(model).foregroundStyle(.primary)
                    Spacer()
                    if model == selection { Image(systemName: "checkmark") }
                }
                .frame(minHeight: 44)
            }
        }
        .overlay { if matches.isEmpty { ContentUnavailableView.search } }
        .navigationTitle(language.text("Choose a model", "选择模型"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: language.text("Model ID", "模型 ID"))
        .textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}

private struct ProviderPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let language: AppLanguage
    let presets: [ProviderPreset]
    let selected: String
    let onSelect: (String) -> Void

    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var apis: [ProviderPreset] { presets.filter { $0.mobileGroup == .openAPI && !$0.baseUrl.isEmpty } }
    private var featured: [ProviderPreset] {
        if ProviderConfiguration.region == .mainland { return apis }
        return ["deepseek", "glm", "openrouter", "kimi", "minimax"].compactMap { id in apis.first { $0.id == id } }
    }

    private var custom: [ProviderPreset] { presets.filter { $0.mobileGroup == .openAPI && $0.baseUrl.isEmpty } }

    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    Label(language.text("Bring your own API key", "用自己的 API Key"), systemImage: "key.fill")
                        .font(.headline)
                    Text(language.text("Choose from \(apis.count) endpoints. Check the issuer and region before entering your key.",
                                       "可选 \(apis.count) 个端点。请按密钥签发方和区域选择，选好后再填密钥。"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                apiSection(ProviderConfiguration.region == .mainland
                           ? language.text("Mainland China · fixed models", "中国大陆 · 固定模型")
                           : language.text("Popular", "常用服务"), featured)
                apiSection(language.text("Agent plans · interactive only", "Agent 套餐 · 仅限交互使用"),
                           apis.filter(\.interactivePlan))
                apiSection(language.text("More providers and regions", "更多服务商与区域"),
                           apis.filter { !$0.interactivePlan && !featured.contains($0) })
                apiSection(language.text("Custom endpoints", "自定义端点"), custom)
            } else {
                let matches = MobileAPI.results(apis + custom, query: query)
                if matches.isEmpty {
                    ContentUnavailableView {
                        Label(language.text("No matching providers", "没有匹配的服务商"), systemImage: "magnifyingglass")
                    } description: {
                        Text(language.text("Try a provider, region or model. Enter keys only in the secure field.",
                                           "试试服务商、区域或模型名称。密钥请仅填在安全输入框内。"))
                    }
                } else {
                    apiSection(language.text("\(matches.count) matches", "\(matches.count) 个匹配结果"), matches)
                }
            }
        }
        .navigationTitle("BYOK")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: language.text("Provider, region, model or domain", "服务商、区域、模型或域名"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private func apiSection(_ title: String, _ entries: [ProviderPreset]) -> some View {
        if !entries.isEmpty {
            Section(title) { ForEach(entries) { row($0) } }
        }
    }

    private func row(_ preset: ProviderPreset, name: String? = nil) -> some View {
        Button {
            onSelect(preset.id)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(name ?? preset.displayName.text(for: language)).foregroundStyle(.primary)
                    if ProviderConfiguration.region == .mainland {
                        Text(preset.defaultModel + (preset.supportsVision
                             ? language.text(" · Optional preview", " · 可选预览") : language.text(" · Summary only", " · 仅摘要")))
                            .font(.caption).foregroundStyle(.secondary)
                    } else if preset.interactivePlan {
                        Text(preset.supportsVision
                             ? language.text("Image input with ", "图片输入 · ") + preset.defaultModel
                             : language.text("Text and photo statistics only", "仅文字和照片统计"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if preset.mobileGroup == .openAPI, let host = URL(string: preset.baseUrl)?.host {
                        Text([MobileAPI.regionLabel(preset.region, language), host].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: preset.id == selected ? "checkmark" : "chevron.right")
                    .font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(preset.id == selected ? .isSelected : [])
        .accessibilityIdentifier("provider.option.\(preset.id)")
    }
}

/// Read-only. Comparing these frames must not pick a version, apply a proposal or change output settings.
private struct ExportInspection: View {
    let project: ProjectInspect
    let savedImage: CGImage?
    let draft: EditorFrame?
    let language: AppLanguage
    let outputEdge: UInt32
    @State var showDraft: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private func versionButton(_ title: String, draft: Bool) -> some View {
        let selected = showDraft == draft
        return Button { showDraft = draft } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.vertical, 4)
                .foregroundStyle(selected ? Color(uiColor: .systemBackground) : Color.studioInk)
                .background(selected ? Color.studioInk : Color.studioSurface, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        let saved = language.text("Saved \(project.currentRevision)", "已存 \(project.currentRevision)")
        let current = language.text("Draft", "草稿")
        let sameFraming = project.recipe.comparisonGeometry == draft?.recipe.comparisonGeometry
        let recipe = showDraft ? draft?.recipe : project.recipe
        VStack(spacing: 12) {
            if let image = showDraft ? draft?.image : savedImage, let recipe {
                PhotoCanvas(image: image, original: nil, pinned: false, pinnedLook: nil, currentLook: nil,
                            label: showDraft ? current : saved, language: language, project: project,
                            recipe: recipe, showsHistogram: .constant(false), isScrubFrame: false,
                            fitForToolPicker: false, adjustment: nil, onOriginalChanged: { _ in },
                            onScrubbingChanged: { _ in }, inspectingExport: true)
                    // Keep the same detail in view across tone changes. Fit again after a change in projection.
                    .id(!sameFraming && showDraft)
                let size = project.outputSize(for: recipe, maxEdge: outputEdge)
                Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Color.studioDetail)
                    .lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal, 12)
                    .accessibilityIdentifier("export.inspection.dimensions")
            } else {
                ContentUnavailableView(language.text("Preview unavailable", "暂时无法预览"), systemImage: "photo")
            }
            if savedImage != nil && draft != nil {
                if typeSize.isAccessibilitySize {
                    // Native segmented labels stay at the default size even at maximum text size.
                    HStack(spacing: 8) {
                        versionButton(saved, draft: false)
                        versionButton(current, draft: true)
                    }
                    .padding(.horizontal)
                } else {
                    Picker(language.text("Preview version", "预览版本"), selection: $showDraft) {
                        Text(saved).tag(false)
                        Text(current).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    .frame(maxWidth: 360, minHeight: 44)
                    .padding(.horizontal)
                    .accessibilityIdentifier("export.inspection.version")
                }
            }
        }
        .padding(.bottom, 8)
        .navigationTitle(language.text("sRGB preview", "sRGB 预览"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Hand the system share sheet the encoded file, keeping the temporary directory alive while it is presented.
private struct PhotoFileShare: UIViewControllerRepresentable {
    let output: StagedPhotoExport

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [output.file], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ExportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var labelHeight: CGFloat = 24
    let model: EditorModel
    let language: AppLanguage
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Binding var options: ExportOptions
    let applyDraft: () -> Void
    private enum ExportVersion: Hashable { case saved, draft }
    @State private var inspection: ExportVersion?
    @State private var chosenRevision: UInt64?
    @State private var exported: StagedPhotoExport?
    @State private var exportTask: Task<Void, Never>?
    @State private var savingPhoto = false
    @State private var savedToPhotos = false
    @State private var stopping = false
    private enum Destination { case size, photos, files, share }
    private enum SystemSheet: String, Identifiable {
        case files, share
        var id: String { rawValue }
    }
    @State private var systemSheet: SystemSheet?
    @State private var savedFilename: String?
    @State private var errorMessage: String?

    private var working: Bool { exportTask != nil }
    private var choosingVersion: Bool { model.hasUnappliedEdits && chosenRevision != model.info.currentRevision }

    private var compactHeight: Bool { verticalSizeClass == .compact }
    private var outputEdge: UInt32 { model.embeddedPreview ? 1600 : options.longestEdge }

    @ViewBuilder private var versionComparison: some View {
        if compactHeight && !dynamicTypeSize.isAccessibilitySize {
            GeometryReader { bounds in
                ScrollView {
                    HStack(alignment: .center, spacing: 24) {
                        versionPrints(height: min(210, max(116, bounds.size.height - 84)))
                        VStack(alignment: .leading, spacing: 10) {
                            versionTitle
                            versionNotice
                            versionActions
                        }
                        .frame(width: min(320, bounds.size.width * 0.41))
                    }
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .frame(minHeight: bounds.size.height)
                }
            }
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: dynamicTypeSize.isAccessibilitySize ? 12 : 18) {
                        if !dynamicTypeSize.isAccessibilitySize { versionTitle }
                        versionPrints()
                        versionNotice
                        if compactHeight { versionActions }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 12 : 24)
                }
                .clipped()
                if !compactHeight {
                    versionActions
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(.regularMaterial)
                }
            }
        }
    }

    private var versionTitle: some View {
        Text(language.text("Choose your edit", "选择导出版本"))
            .font(.system(compactHeight ? .title2 : .title, design: .serif, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }

    private func versionPrints(height: CGFloat? = nil) -> some View {
        // A change in crop or orientation needs to stay visible on both sides at once.
        HStack(alignment: .top, spacing: 14) {
            versionPrint(model.exportPreview, size: model.info.outputSize(maxEdge: outputEdge),
                         title: language.text("Applied revision \(model.info.currentRevision)", "已应用版本 \(model.info.currentRevision)"),
                         saved: true, height: height)
            let draft = model.currentDraftFrame
            versionPrint(draft?.image, size: draft.map { model.info.outputSize(for: $0.recipe, maxEdge: outputEdge) },
                         title: language.text("Current draft", "当前草稿"), saved: false, height: height)
        }
    }

    private var versionNotice: some View {
        Text(language.text("Apply to save a new revision, or keep your draft.",
                           "应用会新增版本。用已存版会保留草稿。"))
            .font(.footnote)
            .foregroundStyle(Color.studioDetail)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("export.draftNotice")
    }

    private var versionActions: some View {
        let saved = model.info.currentRevision
        let large = dynamicTypeSize.isAccessibilitySize
        let applyTitle = language.text("Apply draft and continue", "应用草稿并继续")
        let savedTitle = language.text("Use saved revision \(saved)", "使用已保存版本 \(saved)")
        return VStack(spacing: 8) {
            Button {
                applyDraft()
                dismiss()
            } label: {
                Text(large ? language.text("Apply draft", "应用草稿") : applyTitle)
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityLabel(applyTitle)
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.studioInk)
            .disabled(!model.canApplyPreview || model.currentDraftFrame == nil)
            .accessibilityIdentifier("export.applyDraft")
            Button {
                chosenRevision = saved
            } label: {
                Text(large ? language.text("Use saved", "用已存版") : savedTitle)
                    .font(.body.weight(.semibold)).foregroundStyle(Color.studioInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(savedTitle)
            .accessibilityIdentifier("export.useSaved")
        }
    }

    private func versionPrint(_ image: CGImage?, size: CGSize?, title: String, saved: Bool, height: CGFloat?) -> some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let shortTitle = saved ? language.text("Saved \(model.info.currentRevision)", "已存 \(model.info.currentRevision)")
                               : language.text("Draft", "草稿")
        return VStack(alignment: .leading, spacing: 5) {
            Button { inspection = saved ? .saved : .draft } label: {
                Group {
                    if let height {
                        Color.studioSurface.frame(height: height)
                    } else {
                        Color.studioSurface
                            .aspectRatio(large ? 1 : 0.74, contentMode: .fit)
                    }
                }
                .overlay {
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        Image(systemName: "photo").font(.title).foregroundStyle(Color.studioDetail)
                    }
                }
                .clipShape(.rect(cornerRadius: 6))
                .overlay(alignment: .bottomTrailing) {
                    if image != nil {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(.black.opacity(0.65), in: Circle())
                            .padding(7)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(image == nil)
            .accessibilityLabel(language.text("Enlarge \(title)", "放大查看\(title)"))
            .accessibilityIdentifier(saved ? "export.inspect.saved" : "export.inspect.draft")
            .padding(.bottom, 6)
            Text(large ? shortTitle : title)
                .font((large ? Font.caption : .subheadline).weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title)
                .accessibilityIdentifier(saved ? "export.revision" : "export.draftRevision")
            if let size {
                let pixels = "\(Int(size.width)) × \(Int(size.height)) px"
                Text(verbatim: large ? "\(Int(size.width)) ×\n\(Int(size.height)) px" : pixels)
                    .font((large ? Font.caption2 : .caption).monospacedDigit()).foregroundStyle(Color.studioDetail)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(pixels)
                    .accessibilityIdentifier(saved ? "export.dimensions" : "export.draftDimensions")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // With the embedded JPEG there are no format controls. Give that space to the actual frame.
    private var showsFullPreview: Bool {
        model.embeddedPreview && model.exportPreview != nil && !compactHeight && !dynamicTypeSize.isAccessibilitySize
    }

    @ViewBuilder private func exportThumbnail(expanded: Bool = false) -> some View {
        if let preview = model.exportPreview {
            Button { inspection = .saved } label: {
                Image(decorative: preview, scale: 1)
                    .resizable().scaledToFit()
                    .frame(width: expanded ? nil : 82, height: expanded ? nil : 92)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 24, height: 24).background(.black.opacity(0.72), in: Circle())
                            .padding(5)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(working)
            .accessibilityLabel(language.text("Enlarge saved preview", "放大已保存版本"))
            .accessibilityIdentifier("export.inspect.output")
        }
    }

    private var exportSummary: some View {
        let size = model.info.outputSize(maxEdge: outputEdge)
        let revision = model.info.currentRevision
        let large = dynamicTypeSize.isAccessibilitySize
        let name = language.text("Applied revision \(revision)", "已应用版本 \(revision)")
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                           : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            if large {
                HStack(spacing: 12) {
                    exportThumbnail()
                    Text(language.text("Saved \(revision)", "已存 \(revision)"))
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel(name)
                        .accessibilityIdentifier("export.revision")
                }
            } else {
                exportThumbnail()
            }
            VStack(alignment: .leading, spacing: 5) {
                if !large {
                    Text(name).font(.headline).accessibilityIdentifier("export.revision")
                }
                Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px")
                    .font((large ? Font.caption : .subheadline).monospacedDigit())
                    .accessibilityIdentifier("export.dimensions")
                if model.embeddedPreview {
                    embeddedLimit
                } else if model.exportPreview != nil {
                    Text(language.text("sRGB preview", "sRGB 预览")).font(.footnote).foregroundStyle(Color.studioDetail)
                }
                fileFootprint
            }
        }
        .padding(.vertical, 4)
    }

    private var embeddedLimit: some View {
        Text(language.text("Embedded preview · up to 1600 px · JPEG / sRGB",
                           "内嵌预览 · 最长边 1600 px · JPEG / sRGB"))
            .font(.footnote).foregroundStyle(Color.studioDetail)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var embeddedSummary: some View {
        let size = model.info.outputSize(maxEdge: outputEdge)
        let revision = model.info.currentRevision
        let layout = dynamicTypeSize > .large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(language.text("Applied revision \(revision)", "已应用版本 \(revision)"))
                        .font(.headline)
                        .accessibilityIdentifier("export.revision")
                    Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px")
                        .font(.subheadline.monospacedDigit())
                        .accessibilityIdentifier("export.dimensions")
                }
                if dynamicTypeSize <= .large { Spacer(minLength: 0) }
                fileFootprint
            }
            embeddedLimit
            if model.hasUnappliedEdits {
                chooseAnotherVersion
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var fileFootprint: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        if let bytes = exported?.byteCount {
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            let exact = language.text("\(bytes.formatted()) bytes", "\(bytes.formatted()) 字节")
            VStack(alignment: .leading, spacing: 2) {
                Text(formatted).font(.footnote.weight(.semibold).monospacedDigit())
                Text(exact).font(.caption.monospacedDigit()).foregroundStyle(Color.studioDetail)
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(language.text("File size \(exact)", "文件大小 \(exact)"))
            .accessibilityIdentifier("export.fileSize")
        } else {
            Button { export(to: .size) } label: {
                Group {
                    if large {
                        Text(language.text("Check size", "查看大小")).font(.caption.weight(.semibold))
                    } else {
                        Label(language.text("Check file size", "查看文件大小"), systemImage: "doc.text.magnifyingglass")
                            .font(.footnote.weight(.semibold))
                    }
                }
                .foregroundStyle(Color.studioInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.studioSurface, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(working)
            .accessibilityLabel(language.text("Check file size", "查看文件大小"))
            .accessibilityHint(language.text("Render a temporary file without saving it.", "生成临时文件，不存入照片或文件。"))
            .accessibilityIdentifier("export.render")
        }
    }

    @ViewBuilder private var chooseAnotherVersion: some View {
        if model.hasUnappliedEdits {
            let choose = language.text("Choose another version", "重新选择版本")
            Button {
                chosenRevision = nil
                exported = nil
                savedToPhotos = false
                savedFilename = nil
                errorMessage = nil
            } label: {
                if dynamicTypeSize.isAccessibilitySize {
                    Text(language.text("Change version", "重新选择版本"))
                        .font(.caption)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .accessibilityLabel(choose)
                } else if showsFullPreview {
                    Label(choose, systemImage: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.medium))
                } else { Text(choose) }
            }
            .disabled(working)
            .accessibilityIdentifier("export.chooseVersion")
        }
    }

    private var fileSettings: some View {
        GeometryReader { bounds in
            // Keep the form and its scroll position alive while rotating with an export open.
            let layout = compactHeight ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            let height = compactHeight ? bounds.size.height : bounds.size.height * 0.7
            layout {
                Group {
                    if showsFullPreview {
                        exportThumbnail(expanded: true)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                    } else {
                        fileOptions
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Leave room to scroll the form even with a draft notice, a large font and an error.
                ViewThatFits(in: .vertical) {
                    actionPanel.fixedSize(horizontal: false, vertical: true)
                    ScrollView { actionPanel }.frame(height: height)
                }
                .frame(maxHeight: height)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: compactHeight ? min(360, bounds.size.width * 0.45) : nil,
                       height: compactHeight ? bounds.size.height : nil)
                .background(.regularMaterial)
                .overlay(alignment: compactHeight ? .leading : .top) { Divider() }
            }
        }
        .background {
            if let image = model.exportPreview { PhotoBackdrop(image: image) }
            else { Color.studioSurface.ignoresSafeArea() }
        }
    }

    private var fileOptions: some View {
        Form {
            Section {
                exportSummary
                chooseAnotherVersion
            }
            if !model.embeddedPreview {
                Section {
                    Picker(language.text("Format", "格式"), selection: $options.format) {
                        ForEach(ExportOptions.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .accessibilityLabel(language.text("Format", "格式"))
                    .accessibilityValue(options.format.label)
                    .accessibilityIdentifier("export.format")
                    Picker(language.text("Longest edge", "最长边"), selection: $options.longestEdge) {
                        Text(language.text("Full size", "原尺寸")).tag(UInt32(0))
                        ForEach([UInt32(4096), 2048, 1600], id: \.self) { Text("\($0) px").tag($0) }
                    }
                    .accessibilityIdentifier("export.longestEdge")
                    Picker(language.text("Color space", "色域"), selection: $options.wideGamut) {
                        Text("sRGB").tag(false)
                        Text("Display P3").tag(true)
                    }
                    .accessibilityIdentifier("export.colorSpace")
                    if options.format.gainMap || options.format == .tiff32 {
                        Text(language.text("Linear float master or HDR gain map. Gain maps require highlights above SDR white.",
                                           "线性浮点母版或 HDR 增益图。增益图需要超出 SDR 白点的高光。")).font(.footnote)
                    }
                    if options.format == .jpeg || options.format.gainMap {
                        let quality = language.text("Quality", "画质")
                        let percentage = (options.quality / 100).formatted(.percent.precision(.fractionLength(0)))
                        VStack(alignment: .leading, spacing: 3) {
                            LabeledContent(quality) {
                                Text(percentage).monospacedDigit().foregroundStyle(Color.studioDetail)
                            }
                            ParameterSlider(value: $options.quality,
                                            scale: ParameterScale(range: 10...100, step: 1, tickInterval: 10),
                                            label: quality, readout: percentage)
                                .accessibilityIdentifier("export.quality")
                        }
                    }
                    if !options.format.gainMap {
                        VerificationPicker(mode: $options.verification, zh: language == .zhCN)
                    }
                    CubeExportButton(session: model.session, zh: language == .zhCN)
                } header: {
                    Text(language.text("File", "文件")).foregroundStyle(Color.studioInk)
                }
                .disabled(working)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var actionPanel: some View {
        VStack(spacing: 10) {
            if showsFullPreview {
                embeddedSummary
                Divider()
            }
            if model.hasUnappliedEdits {
                let notice = language.text("Revision \(model.info.currentRevision) · Draft excluded",
                                           "版本 \(model.info.currentRevision) · 不含草稿")
                Text(dynamicTypeSize.isAccessibilitySize ? language.text("Draft excluded", "不含草稿") : notice)
                    .font((dynamicTypeSize.isAccessibilitySize ? Font.caption : .footnote).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(notice)
                    .accessibilityIdentifier("export.savedOnly")
            }
            if let savedFilename, errorMessage == nil {
                Label(language.text("Saved \(savedFilename)", "已存储 \(savedFilename)"), systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1).truncationMode(.middle)
                    .accessibilityIdentifier("export.saved-file")
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("export.error")
            }
            exportActions
        }
        .controlSize(.large)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    var body: some View {
        NavigationStack {
            Group {
                if choosingVersion { versionComparison }
                else { fileSettings }
            }
            .navigationDestination(item: $inspection) { initial in
                ExportInspection(project: model.info, savedImage: model.exportPreview,
                                 draft: choosingVersion ? model.currentDraftFrame : nil,
                                 language: language, outputEdge: outputEdge, showDraft: initial == .draft)
            }
            .navigationTitle(choosingVersion && dynamicTypeSize.isAccessibilitySize
                             ? language.text("Choose edit", "选择版本") : language.text("Export", "导出"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Close", "关闭")) {
                        exported = nil
                        dismiss()
                    }
                    .disabled(working)
                }
            }
            .onChange(of: options) { _, _ in
                exported = nil
                savedToPhotos = false
                savedFilename = nil
                errorMessage = nil
            }
            .onDisappear { exportTask?.cancel() }
        }
        .interactiveDismissDisabled(working)
        .sheet(item: $systemSheet) { sheet in
            if let exported {
                switch sheet {
                case .files:
                    FileCopyPicker(file: exported.file, onSaved: { savedFilename = $0 }, onDismiss: { systemSheet = nil })
                case .share:
                    PhotoFileShare(output: exported)
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    @ViewBuilder
    private func actionLabel(_ title: String, short: String? = nil, systemImage: String, primary: Bool = false) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            Text(short ?? title)
                .font((primary ? Font.caption : .caption2).weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityLabel(title)
        } else {
            // The last standard text sizes can outgrow half a row before accessibility sizing begins.
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: systemImage).fixedSize()
                if let short { Label(short, systemImage: systemImage).fixedSize() }
                Text(short ?? title).lineLimit(1).minimumScaleFactor(0.85)
            }
            .frame(minHeight: labelHeight)
            .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private var exportActions: some View {
        if working {
            if savingPhoto {
                ProgressView(language.text("Saving to Photos…", "正在保存到照片…"))
            } else {
                ProgressView(stopping ? language.text("Stopping export…", "正在停止导出…") :
                                 language.text("Rendering…", "正在渲染…"))
                Button(language.text("Stop export", "停止导出"), action: stop)
                    .buttonStyle(.bordered)
                    .disabled(stopping)
                    .accessibilityIdentifier("export.stop")
            }
        } else {
            if savedToPhotos {
                Label(language.text("Saved to Photos", "已保存到照片"), systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("export.saved-photos")
            } else {
                Button { export(to: .photos) } label: {
                    actionLabel(language.text("Save to Photos", "保存到照片"),
                                short: language.text("Save photo", "保存到照片"), systemImage: "photo.badge.plus", primary: true)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.studioInk)
                .foregroundStyle(Color(uiColor: .systemBackground))
                .accessibilityIdentifier("export.save-photos")
            }

            let layout = compactHeight
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { export(to: .files) } label: {
                    actionLabel(language.text("Save to Files", "存储到文件"),
                                short: language.text("Files", "文件"), systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("export.save-files")
                Button { export(to: .share) } label: {
                    actionLabel(language.text("Share", "分享"), systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("export.share")
            }
            .buttonStyle(.glass)
        }
    }

    private func export(to destination: Destination) {
        guard !working, !choosingVersion, systemSheet == nil else { return }
        if destination == .files { savedFilename = nil }
        let settings = options
        errorMessage = nil
        exportTask = Task {
            defer {
                exportTask = nil
                stopping = false
                savingPhoto = false
            }
            do {
                if destination == .photos {
                    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    try Task.checkCancellation()
                    guard status == .authorized || status == .limited else {
                        errorMessage = language.text(
                            "Allow adding photos in Settings, or choose Save to Files or Share.",
                            "请在系统设置中允许添加照片，也可以直接选「存储到文件」或「分享」。")
                        return
                    }
                }
                let output = try await model.export(settings, reusing: exported)
                try Task.checkCancellation()
                guard settings == options, !choosingVersion else { return }
                exported = output
                switch destination {
                case .size: return
                case .files: systemSheet = .files; return
                case .share: systemSheet = .share; return
                case .photos: break
                }
                // PhotoKit commits atomically. Keep the staged original for Files and Share.
                savingPhoto = true
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: output.file, options: nil)
                }
                savedToPhotos = true
            } catch StoreExport.Conflict.changedRevision, HDRGainMap.Failure.changedRevision {
                errorMessage = language.text("The saved version changed. Reopen the project and review it before exporting.",
                                             "已保存版本已变化。请重新打开项目，核对后再导出。")
            } catch HDRGainMap.Failure.noHeadroom {
                errorMessage = language.text("No extended highlights. Choose a standard format.", "没有超出 SDR 白点的高光，请选择常规格式。")
            } catch is CancellationError {
            } catch {
                if savingPhoto {
                    errorMessage = language.text("Couldn’t save this export to Photos. Save to Files or try JPEG.",
                                                 "无法保存到照片。请存储到文件或尝试 JPEG 格式。")
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func stop() {
        stopping = true
        exportTask?.cancel()
    }
}

struct HistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [RevisionRecord] = []
    @State private var pageRequest: UUID?
    @State private var failedPage: UInt64?
    let model: EditorModel
    let language: AppLanguage

    var body: some View {
        NavigationStack {
            List {
                if model.hasDraftHistory {
                    Label(model.manualDraft?.summary ?? language.text("Draft start", "本轮调整前"),
                          systemImage: "pencil")
                        .accessibilityIdentifier("history.draft")
                } else if model.hasUnappliedEdits {
                    Label(language.text("Preview only. Apply or discard the draft before changing saved versions.",
                                        "正在预览草稿。应用或放弃后，可撤销或重做已保存的版本。"),
                          systemImage: "eye")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("history.draft")
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary(entry)).font(.body)
                        Text(language.text("Revision \(entry.revision)", "版本 \(entry.revision)"))
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("history.revision.\(entry.revision)")
                }
                if pageRequest != nil {
                    ProgressView(language.text("Loading history…", "正在加载历史…"))
                } else if let failedPage {
                    Text(language.text("Couldn’t load edit history.", "无法加载编辑历史。"))
                        .foregroundStyle(.secondary)
                    Button(language.text("Retry", "重试")) { Task { await loadPage(through: failedPage) } }
                } else if let earliest = entries.last?.revision, earliest > 0 {
                    Button(language.text("Load earlier edits", "加载更早的编辑")) {
                        Task { await loadPage(through: earliest - 1) }
                    }
                    .accessibilityIdentifier("history.load-earlier")
                }
            }
            .scrollContentBackground(.hidden)
            .background { PhotoBackdrop(image: model.displayFrame.image) }
            .navigationTitle(language.text("Edit history", "编辑历史"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("Close", "关闭")) { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { Task { await model.stepBack() } } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!model.canUndoStep)
                        .accessibilityLabel(language.text("Undo", "撤销")).accessibilityIdentifier("history.undo")
                    Button { Task { await model.stepForward() } } label: { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!model.canRedoStep)
                        .accessibilityLabel(language.text("Redo", "重做")).accessibilityIdentifier("history.redo")
                }
            }
        }
        .task(id: model.info.currentRevision) {
            entries = Array(model.inspection.history.reversed())
            failedPage = nil
            if entries.last?.revision != 0 {
                await loadPage(through: model.info.currentRevision)
            }
        }
    }

    private func loadPage(through newest: UInt64) async {
        let current = model.info.currentRevision
        let request = UUID()
        pageRequest = request
        defer { if pageRequest == request { pageRequest = nil } }
        failedPage = nil
        do {
            let page = try await model.readHistoryPage(through: newest, limit: 24)
            guard pageRequest == request, current == model.info.currentRevision, !Task.isCancelled else { return }
            if newest == current {
                entries = Array(page.reversed())
            } else {
                entries.append(contentsOf: page.reversed())
            }
        } catch {
            guard pageRequest == request, current == model.info.currentRevision, !Task.isCancelled else { return }
            failedPage = newest
        }
    }

    private func summary(_ entry: RevisionRecord) -> String {
        if entry.revision == 0 { return language.text("Imported photo", "导入照片") }
        if entry.kind == "undo" { return language.text("Undo", "撤销") }
        if entry.kind == "redo" { return language.text("Redo", "重做") }
        return entry.summary ?? language.text("Applied edit", "已应用编辑")
    }
}
