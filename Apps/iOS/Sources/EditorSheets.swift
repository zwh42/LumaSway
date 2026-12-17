import Foundation
import Photos
import SwiftUI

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
    @State private var availableModels: [String] = []
    @State private var modelSearch: UUID?
    @State private var showPrivacy = false
    #if LUMASWAY_LOCAL_ADVISOR_ONLY
    @State private var showCameraHelp = false
    #endif
    @State private var openRouterLogin: OpenRouterCodeLogin?
    @State private var authorizedKeyReady = false
    private let keys = ProviderKeyStore()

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
            .navigationTitle(language.text("Settings", "设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("Close", "关闭")) { dismiss() } }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if !presets.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.text("Save", "保存"), action: save)
                            .disabled(!canSave)
                            .accessibilityIdentifier("provider.save")
                    }
                }
                #endif
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            .navigationDestination(isPresented: $chooseAPI) {
                ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile)
            }
            .task(id: draft.keyAccount) {
                hasKey = draft.requiresKey && draft.preset?.mobileGroup != nil && keys.contains(for: draft)
            }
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
            .sheet(item: $openRouterLogin) { login in
                OpenRouterAuthorizationView(language: language, login: login) { apiKey in
                    guard draft.canAuthorizeOpenRouter else { return }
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
            #if LUMASWAY_REVIEWED_BYOK
            if !draft.isUnconfigured {
                Toggle(isOn: Binding(get: { draft.eligibleAccount == true }, set: {
                    draft.eligibleAccount = $0
                    if !$0 { clearModelSearch() }
                })) {
                    Text(language.text("I’m 18 or older and authorized to use this service in my region.",
                                       "我已满 18 岁，且有权在所在地区使用此服务。"))
                        .font(.subheadline)
                }
                .accessibilityIdentifier("provider.eligible")
            }
            #endif
            if draft.canAuthorizeOpenRouter {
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
                Text(language.text("Choose the service that issued your key. You can also authorize OpenRouter. You review every request before sending.",
                                   "选择密钥所属的服务商，也可以通过 OpenRouter 授权。每次发送前由你确认。"))
            }
        }
    }
    #endif

    private var eligible: Bool {
        #if LUMASWAY_REVIEWED_BYOK
        draft.eligibleAccount == true
        #else
        true
        #endif
    }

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
        #if LUMASWAY_REVIEWED_BYOK
        if let issuer = MobileAPI.issuer(of: trimmed), issuer != draft.profile {
            if let match = suggestedIssuer {
                return language.text("This key looks like a key for \(match.displayName.text(for: language)).",
                                     "密钥格式与\(match.displayName.text(for: language))匹配。")
            }
            return language.text("This key type isn’t available in this version.", "此版本暂不支持这种密钥。")
        }
        #endif
        return (try? RustSession.previewProviderConfig(profile: draft.profile, apiKeyDraft: trimmed))?
            .keyHint?.text(for: language)
    }

    private var canSave: Bool {
        if draft.isUnconfigured || !eligible { return false }
        let hasModel = !draft.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || draft.preset?.defaultModel.isEmpty == false
        return hasModel && keyIssue == nil && (!draft.requiresKey || hasKey || !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
        if draft.requiresKey { credentialFields }
        LabeledContent(language.text("Model", "模型")) {
            TextField(language.text("Model ID", "模型 ID"), text: $draft.model)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("provider.model")
        }
        if modelSearch != nil {
            ProgressView(language.text("Loading models…", "正在查找模型…"))
        } else if !availableModels.isEmpty {
            NavigationLink {
                ModelPicker(language: language, models: availableModels, selection: $draft.model)
            } label: {
                Label(language.text("Choose a model", "选择模型"), systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("provider.choose-model")
        } else {
            Button(language.text("Find models", "查找模型"), systemImage: "magnifyingglass") { modelSearch = UUID() }
                .disabled(!eligible || keyIssue != nil || (draft.requiresKey && !hasKey && key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityIdentifier("provider.find-models")
            Text(draft.requiresKey
                 ? language.text("Model lookup uses your key and sends no photo data.", "查找模型会使用你的密钥，不发送照片数据。")
                 : language.text("Model lookup sends no photo data.", "查找模型不发送照片数据。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var credentialFields: some View {
        Group {
            SecureField(hasKey ? language.text("Key saved in Keychain", "密钥已保存在钥匙串") :
                    language.text("API key", "API 密钥"), text: Binding(get: { key }, set: {
                        key = $0
                        authorizedKeyReady = false
                    }))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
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
                "Use a dedicated key for this provider. Save keeps it in this iPhone’s Keychain. The provider may charge for requests. Never paste keys into chat.",
                "请用该服务商的专用密钥。保存后密钥仅存于这台 iPhone 的钥匙串。服务商可能按调用计费，请勿把密钥贴进对话。"
            ))
            .font(.footnote).foregroundStyle(.secondary)
            if let note = draft.preset?.policyNote, ["gemini", "openai", "openrouter", "volcengine", "qianfan", "bailian", "bailian-sg"].contains(draft.profile) {
                Text(note.text(for: language)).font(.footnote).foregroundStyle(.secondary)
            }
            if authorizedKeyReady {
                Text(language.text("Tap Save to keep this authorized key.", "点按「保存」以保留已授权的密钥。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if hasKey {
                Button(language.text("Remove saved key", "删除已保存密钥"), role: .destructive) {
                    do {
                        try keys.delete(for: draft)
                        hasKey = false
                        clearModelSearch()
                    } catch { errorMessage = ProviderIssue.from(error, language: language).message }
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
        draft = ProviderConfiguration(profile: id, endpoint: preset.baseUrl, model: preset.defaultModel)
        resetCredentialDraft()
    }

    private func updateEndpoint(_ value: String) {
        let previous = draft.keyAccount
        draft.endpoint = value
        if draft.keyAccount != previous { resetCredentialDraft() }
    }

    private func resetCredentialDraft() {
        key = ""
        hasKey = false
        authorizedKeyReady = false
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
            let token = selected.requiresKey ? (input.isEmpty ? try keys.load(for: selected) : input) : nil
            let models = try await ProviderModelDiscovery().list(selected, key: token)
            guard !Task.isCancelled, modelSearch == search else { return }
            availableModels = models
            if models.isEmpty {
                errorMessage = language.text("Enter a model ID for this endpoint.", "请为此端点手动输入模型 ID。")
            }
        } catch let error as ProviderConfigurationError {
            guard !Task.isCancelled, modelSearch == search else { return }
            errorMessage = ProviderIssue.from(error, language: language).message
        } catch {
            guard !Task.isCancelled, modelSearch == search else { return }
            errorMessage = language.text("Couldn’t list models. Check the endpoint and key, or enter a model ID.",
                                         "无法获取模型列表。请检查端点和密钥，或手动输入模型 ID。")
        }
    }

    private func save() {
        do {
            draft.endpoint = draft.requestEndpoint
            draft.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
            try draft.validate()
            if draft.model.isEmpty, !draft.isUnconfigured { draft.model = draft.preset?.defaultModel ?? "" }
            guard canSave else { return }
            let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if draft.requiresKey {
                if hasKey, let saved = try keys.load(for: draft), !saved.isEmpty,
                   draft.model.contains(saved) || draft.endpoint.contains(saved) {
                    errorMessage = language.text("Keep the key out of the model and endpoint fields.", "请勿将密钥填入模型或端点。")
                    return
                }
                if !newKey.isEmpty { try keys.save(newKey, for: draft) }
            }
            key = ""
            onSave(draft)
            dismiss()
        } catch { errorMessage = ProviderIssue.from(error, language: language).message }
    }
}

private struct OpenRouterAuthorizationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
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
                    Link(language.text("Open OpenRouter", "打开 OpenRouter"), destination: login.authorizationURL)
                        .accessibilityIdentifier("provider.openrouter.browser")
                }
                Section {
                    SecureField(language.text("Authorization code", "一次性授权码"), text: $code)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("provider.openrouter.code")
                        .disabled(request != nil)
                    if request != nil {
                        ProgressView(language.text("Verifying code…", "正在验证授权码…"))
                    } else {
                        Button(language.text("Verify code", "验证授权码")) { request = UUID() }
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
            .navigationTitle(language.text("OpenRouter authorization", "OpenRouter 授权"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { dismiss() }
                        .accessibilityIdentifier("provider.openrouter.cancel")
                }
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
        ["deepseek", "glm", "openrouter", "kimi", "minimax"].compactMap { id in apis.first { $0.id == id } }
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
                apiSection(language.text("Popular", "常用服务"), featured)
                apiSection(language.text("More providers and regions", "更多服务商与区域"),
                           apis.filter { !featured.contains($0) })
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

struct ExportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let model: EditorModel
    let language: AppLanguage
    @State private var options = ExportOptions()
    @State private var exported: StagedPhotoExport?
    @State private var exportTask: Task<Void, Never>?
    @State private var savingPhoto = false
    @State private var savedToPhotos = false
    @State private var stopping = false
    @State private var showingFiles = false
    @State private var errorMessage: String?

    private var working: Bool { exportTask != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(language.text("Applied revision", "已应用版本"), value: String(model.info.currentRevision))
                    if model.hasUnappliedEdits {
                        Text(language.text("Apply any draft edits before exporting them.", "如需导出草稿，请先应用调整。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.embeddedPreview {
                        Text(language.text("Embedded preview · up to 1600 px · JPEG / sRGB", "内嵌预览 · 最长边 1600 px · JPEG / sRGB"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !model.embeddedPreview {
                    Section(language.text("File", "文件")) {
                        Picker(language.text("Format", "格式"), selection: $options.format) {
                            ForEach(ExportOptions.Format.allCases) { Text($0.label).tag($0) }
                        }
                        .accessibilityIdentifier("export.format")
                        Picker(language.text("Color space", "色域"), selection: $options.wideGamut) {
                            Text("sRGB").tag(false)
                            Text("Display P3").tag(true)
                        }
                        Picker(language.text("Longest edge", "最长边"), selection: $options.longestEdge) {
                            Text(language.text("Full size", "原尺寸")).tag(UInt32(0))
                            ForEach([UInt32(4096), 2048, 1600], id: \.self) { Text("\($0) px").tag($0) }
                        }
                        if options.format.gainMap || options.format == .tiff32 {
                            Text(language.text("Linear float master or HDR gain map. Gain maps require highlights above SDR white.",
                                               "线性浮点母版或 HDR 增益图。增益图需要超出 SDR 白点的高光。")).font(.footnote)
                        }
                        if options.format == .jpeg || options.format.gainMap {
                            let quality = language.text("Quality", "画质")
                            let percentage = (options.quality / 100).formatted(.percent.precision(.fractionLength(0)))
                            VStack(alignment: .leading, spacing: 3) {
                                LabeledContent(quality) { Text(percentage).monospacedDigit() }
                                ParameterSlider(value: $options.quality,
                                                scale: ParameterScale(range: 10...100, step: 1, tickInterval: 10),
                                                label: quality, readout: percentage)
                                    .accessibilityIdentifier("export.quality")
                            }
                        }
                    }
                    .disabled(working)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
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
            .scrollContentBackground(.hidden)
            .background { PhotoBackdrop(image: model.displayFrame.image) }
            .navigationTitle(language.text("Export", "导出"))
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
                errorMessage = nil
            }
            .onDisappear { exportTask?.cancel() }
        }
        .interactiveDismissDisabled(working)
        .sheet(isPresented: $showingFiles) {
            if let exported {
                FileCopyPicker(file: exported.file) { showingFiles = false }
            }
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
                Button { export(toPhotos: true) } label: {
                    Label(language.text("Save to Photos", "保存到照片"), systemImage: "photo.badge.plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.studioInk)
                .foregroundStyle(Color(uiColor: .systemBackground))
                .accessibilityIdentifier("export.save-photos")
            }

            if let exported {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Button { showingFiles = true } label: {
                        Label(language.text("Save to Files", "存储到文件"), systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("export.save-files")
                    ShareLink(item: exported, preview: SharePreview(exported.file.lastPathComponent)) {
                        Label(language.text("Share", "分享"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("export.share")
                }
                .buttonStyle(.glass)
            } else {
                Button { export(toPhotos: false) } label: {
                    Label(language.text("Render export", "生成导出文件"), systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("export.render")
            }
        }
    }

    private func export(toPhotos: Bool) {
        guard !working else { return }
        let settings = options
        errorMessage = nil
        exportTask = Task {
            defer {
                exportTask = nil
                stopping = false
                savingPhoto = false
            }
            do {
                if toPhotos {
                    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    try Task.checkCancellation()
                    guard status == .authorized || status == .limited else {
                        errorMessage = language.text(
                            "Allow adding photos in Settings, or render a file to save or share.",
                            "请在系统设置中允许添加照片，或生成导出文件后存储或分享。")
                        return
                    }
                }
                let output: StagedPhotoExport
                if let exported {
                    output = exported
                } else {
                    output = try await model.export(settings)
                    try Task.checkCancellation()
                    exported = output
                }
                guard toPhotos else { return }
                // PhotoKit commits atomically. Keep the staged original for Files and Share.
                savingPhoto = true
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: output.file, options: nil)
                }
                savedToPhotos = true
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
