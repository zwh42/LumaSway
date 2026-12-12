import Foundation
import SwiftUI

struct AgentSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let language: AppLanguage
    @Binding var preferredLanguage: String
    let presets: [ProviderPreset]
    let onSave: (ProviderConfiguration) -> Void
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
         presets: [ProviderPreset], onSave: @escaping (ProviderConfiguration) -> Void) {
        self.language = language
        self._preferredLanguage = preferredLanguage
        self.presets = presets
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
                Section(language.text("Agent provider", "Agent 服务")) {
                    NavigationLink {
                        ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile)
                    } label: {
                        LabeledContent(language.text("Provider", "服务商"), value: providerName)
                    }
                    .accessibilityIdentifier("provider.profile")
                    if draft.canAuthorizeOpenRouter {
                        Button(language.text("Authorize with OpenRouter", "通过 OpenRouter 授权"), action: authorizeOpenRouter)
                            .accessibilityIdentifier("provider.openrouter.authorize")
                    }
                    if !draft.isLocalAdvisor {
                        if draft.preset?.mobileGroup != nil {
                            providerFields
                        } else {
                            Text(ProviderIssue.from(ProviderConfigurationError.profile, language: language).message)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if draft.isLocalAdvisor {
                    Section {
                        NavigationLink {
                            ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile,
                                           groups: [.local], showOfflineAdvisor: false)
                        } label: {
                            Label(language.text("Model on this device", "本机模型"), systemImage: "iphone")
                        }
                        .accessibilityIdentifier("provider.local-models")
                        NavigationLink {
                            ProviderPicker(language: language, presets: presets, selected: draft.profile, onSelect: selectProfile,
                                           groups: [.openAPI])
                        } label: {
                            Label(language.text("API providers", "开放 API"), systemImage: "network")
                        }
                        .accessibilityIdentifier("provider.services")
                    } header: {
                        Text(language.text("No language model configured", "尚未接入大模型"))
                    } footer: {
                        Text(language.text(
                            "The advisor, Before & after and Text tutorial work offline. Local models require a service already running on this device. For another service, choose it and enter its own API key. You’ll review each request before sending.",
                            "离线顾问、修前修后和文字教程均可直接使用。本机模型需要在这台设备上已有运行中的服务。使用其他服务时，请选择对应服务并填入专用 API 密钥。每次发送前均需你确认。"
                        ))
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
            .navigationTitle(language.text("Settings", "设置"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(language.text("Close", "关闭")) { dismiss() } }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Save", "保存"), action: save).accessibilityIdentifier("provider.save")
                }
                #endif
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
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

    private var providerName: String {
        if draft.isLocalAdvisor { return language.text("Local photo advisor", "本地画面顾问") }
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
        TextField(language.text("Model", "模型"), text: $draft.model)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .accessibilityIdentifier("provider.model")
        if modelSearch != nil {
            ProgressView(language.text("Loading models…", "正在查找模型…"))
        } else if !availableModels.isEmpty {
            Menu(language.text("Choose a model", "选择模型")) {
                ForEach(availableModels, id: \.self) { model in Button(model) { draft.model = model } }
            }
        } else {
            Button(language.text("Find models", "查找模型")) { modelSearch = UUID() }
                .accessibilityIdentifier("provider.find-models")
            Text(draft.requiresKey
                 ? language.text("Model lookup uses your key and sends no photo data.", "查找模型会使用你的密钥，不发送照片数据。")
                 : language.text("Model lookup sends no photo data.", "查找模型不发送照片数据。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        if draft.requiresKey {
            credentialFields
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
            Text(language.text(
                "Only use an API key you’re authorized to use. Keep it out of chat and tutorial text.",
                "只使用你有权使用的 API 密钥。请勿将密钥粘贴到对话或教程中。"
            ))
            .font(.footnote).foregroundStyle(.secondary)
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
        do { openRouterLogin = try OpenRouterCodeLogin.begin() }
        catch {
            errorMessage = language.text("Couldn’t start OpenRouter authorization.", "无法发起 OpenRouter 授权。")
        }
    }

    private func selectProfile(_ id: String) {
        guard draft.profile != id else { return }
        let preset = presets.first { $0.id == id }
        draft = ProviderConfiguration(profile: id, endpoint: id == "mock" ? "" : preset?.baseUrl ?? "",
                                      model: id == "mock" ? "" : preset?.defaultModel ?? "")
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
            let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if draft.requiresKey, !newKey.isEmpty { try keys.save(newKey, for: draft) }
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

private struct ProviderPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let language: AppLanguage
    let presets: [ProviderPreset]
    let selected: String
    let onSelect: (String) -> Void
    var groups = MobileProviderGroup.allCases
    var showOfflineAdvisor = true

    private var localAdvisorName: String { language.text("Local photo advisor", "本地画面顾问") }
    private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            ForEach(groups, id: \.self) { group in
                let matches = presets.filter { preset in
                    preset.mobileGroup == group && matchesSearch(preset.displayName.text(for: language), id: preset.id)
                }
                let showAdvisor = showOfflineAdvisor && group == .local && matchesSearch(localAdvisorName, id: "mock")
                if !matches.isEmpty || showAdvisor {
                    Section(group.title(language)) {
                        if showAdvisor { row(localAdvisorName, id: "mock") }
                        ForEach(matches) { preset in row(preset.displayName.text(for: language), id: preset.id) }
                    }
                }
            }
        }
        .navigationTitle(language.text("Providers", "服务商"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: language.text("Search providers", "搜索服务商"))
    }

    private func matchesSearch(_ name: String, id: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query) || id.localizedCaseInsensitiveContains(query)
    }

    private func row(_ title: String, id: String) -> some View {
        Button {
            onSelect(id)
            dismiss()
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if id == selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(id == selected ? .isSelected : [])
        .accessibilityIdentifier("provider.option.\(id)")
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
                        if options.format == .jpeg {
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
                if !dynamicTypeSize.isAccessibilitySize {
                    Section { exportActions }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        exportActions
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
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
            .onChange(of: options) { _, _ in exported = nil }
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
            ProgressView(stopping ? language.text("Stopping export…", "正在停止导出…") :
                             language.text("Rendering…", "正在渲染…"))
            Button(language.text("Stop export", "停止导出"), action: stop)
                .disabled(stopping)
                .accessibilityIdentifier("export.stop")
        } else if let exported {
            Button {
                showingFiles = true
            } label: {
                Label(language.text("Save to Files", "存储到文件"), systemImage: "folder")
            }
            .accessibilityIdentifier("export.save-files")
            ShareLink(item: exported, preview: SharePreview(exported.file.lastPathComponent)) {
                Label(language.text("Share", "分享"), systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("export.share")
        } else {
            Button(language.text("Render export", "生成导出文件"), action: export)
                .accessibilityIdentifier("export.render")
        }
        if let errorMessage { Text(errorMessage).foregroundStyle(.orange).font(.footnote) }
    }

    private func export() {
        guard !working else { return }
        let settings = options
        errorMessage = nil
        exportTask = Task {
            defer {
                exportTask = nil
                stopping = false
            }
            do {
                let output = try await model.export(settings)
                try Task.checkCancellation()
                exported = output
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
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
                    Button { Task { await model.undo() } } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!model.info.canUndo || model.busy || model.info.readOnly)
                        .accessibilityLabel(language.text("Undo", "撤销")).accessibilityIdentifier("history.undo")
                    Button { Task { await model.redo() } } label: { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!model.info.canRedo || model.busy || model.info.readOnly)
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
