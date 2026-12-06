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
    @State private var loadingModels = false
    @State private var showPrivacy = false
    private let keys = ProviderKeyStore()

    init(language: AppLanguage, preferredLanguage: Binding<String>, configuration: ProviderConfiguration,
         presets: [ProviderPreset], onSave: @escaping (ProviderConfiguration) -> Void) {
        self.language = language
        self._preferredLanguage = preferredLanguage
        self.presets = presets
        self.onSave = onSave
        self._draft = State(initialValue: configuration)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(language.text("Agent provider", "Agent 服务")) {
                    Picker(language.text("Provider", "服务商"), selection: $draft.profile) {
                        Text(language.text("Local photo advisor", "本地画面顾问")).tag("mock")
                        ForEach(presets.filter { $0.id != "mock" }) { preset in
                            Text(preset.displayName.text(for: language)).tag(preset.id)
                        }
                    }
                    .accessibilityIdentifier("provider.profile")
                    .onChange(of: draft.profile) { _, profile in
                        let preset = presets.first { $0.id == profile }
                        draft.endpoint = preset?.baseUrl ?? ""
                        draft.model = preset?.defaultModel ?? ""
                        key = ""
                    }
                    if !draft.isLocalAdvisor {
                        TextField(language.text("API endpoint", "API 端点"), text: $draft.endpoint)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            .accessibilityIdentifier("provider.endpoint")
                        TextField(language.text("Model", "模型"), text: $draft.model)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("provider.model")
                        if loadingModels {
                            ProgressView(language.text("Loading models…", "正在查找模型…"))
                        } else if !availableModels.isEmpty {
                            Menu(language.text("Choose a model", "选择模型")) {
                                ForEach(availableModels, id: \.self) { model in Button(model) { draft.model = model } }
                            }
                        } else {
                            Button(language.text("Find models", "查找模型")) { Task { await discoverModels() } }
                                .accessibilityIdentifier("provider.find-models")
                            Text(language.text("Contacts this endpoint and uses your key to authenticate.", "会请求此端点，并用你的密钥验证身份。"))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        SecureField(hasKey ? language.text("Key saved in Keychain", "密钥已保存在钥匙串") : "API Key", text: $key)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("provider.key")
                        if hasKey {
                            Button(language.text("Remove saved key", "删除已保存密钥"), role: .destructive) {
                                do { try keys.delete(for: draft); hasKey = false }
                                catch { errorMessage = error.localizedDescription }
                            }
                        }
                    }
                }
                Section(language.text("Interface language", "界面语言")) {
                    Picker(language.text("Language", "语言"), selection: $preferredLanguage) {
                        Text(language.text("System", "跟随系统")).tag("")
                        Text("English").tag("en")
                        Text("简体中文").tag("zh-CN")
                    }
                }
                Section {
                    Button(language.text("Privacy policy", "隐私政策")) { showPrivacy = true }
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
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Save", "保存"), action: save).accessibilityIdentifier("provider.save")
                }
            }
            .task(id: draft.keyAccount) {
                availableModels = []
                hasKey = !draft.isLocalAdvisor && ((try? keys.load(for: draft)) != nil)
            }
            .task {
                notices = await Task.detached { try? RustSession.loadLicenses().notices }.value
            }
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
        }
    }

    private var privacyPolicy: String {
        let name = language == .zhCN ? "PrivacyPolicy-zh-Hans" : "PrivacyPolicy-en"
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let value = try? String(contentsOf: url, encoding: .utf8) else {
            return language.text("The bundled privacy policy is unavailable.", "暂时无法打开内置隐私政策。")
        }
        return value
    }

    private func discoverModels() async {
        guard !loadingModels else { return }
        let selected = draft
        let input = key.trimmingCharacters(in: .whitespacesAndNewlines)
        loadingModels = true
        errorMessage = nil
        defer { loadingModels = false }
        do {
            let token = input.isEmpty ? try keys.load(for: selected) : input
            let models = try await ProviderModelDiscovery().list(selected, key: token)
            if selected.keyAccount == draft.keyAccount { availableModels = models }
        } catch {
            if selected.keyAccount == draft.keyAccount { errorMessage = error.localizedDescription }
        }
    }

    private func save() {
        do {
            draft.endpoint = draft.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            while draft.endpoint.hasSuffix("/") { draft.endpoint.removeLast() }
            draft.model = draft.model.trimmingCharacters(in: .whitespacesAndNewlines)
            try draft.validate()
            let newKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !draft.isLocalAdvisor, !newKey.isEmpty { try keys.save(newKey, for: draft) }
            onSave(draft)
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

struct ExportView: View {
    @Environment(\.dismiss) private var dismiss
    let model: EditorModel
    let language: AppLanguage
    @State private var options = ExportOptions()
    @State private var exported: URL?
    @State private var working = false
    @State private var errorMessage: String?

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
                            Slider(value: $options.quality, in: 10...100, step: 1) {
                                Text(language.text("Quality", "画质"))
                            }
                        }
                    }
                    .disabled(working)
                }
                Section {
                    if working { ProgressView(language.text("Rendering…", "正在渲染…")) }
                    if let exported {
                        ShareLink(item: exported) { Label(language.text("Share or save to Files", "分享或保存到文件"), systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("export.share")
                    } else if !working {
                        Button(language.text("Render export", "生成导出文件")) { Task { await export() } }
                            .accessibilityIdentifier("export.render")
                    }
                    if let errorMessage { Text(errorMessage).foregroundStyle(.orange).font(.footnote) }
                }
            }
            .navigationTitle(language.text("Export", "导出"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(language.text("Close", "关闭")) { dismiss() } } }
            .onChange(of: options) { _, _ in exported = nil }
        }
    }

    private func export() async {
        guard !working else { return }
        working = true
        errorMessage = nil
        defer { working = false }
        do { exported = try await model.export(options) }
        catch { errorMessage = error.localizedDescription }
    }
}

struct HistoryView: View {
    @Environment(\.dismiss) private var dismiss
    let model: EditorModel
    let language: AppLanguage

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.inspection.history.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary(entry)).font(.body)
                        Text(language.text("Revision \(entry.revision)", "版本 \(entry.revision)"))
                            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("history.revision.\(entry.revision)")
                }
            }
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
    }

    private func summary(_ entry: RevisionRecord) -> String {
        if entry.revision == 0 { return language.text("Imported photo", "导入照片") }
        if entry.kind == "undo" { return language.text("Undo", "撤销") }
        if entry.kind == "redo" { return language.text("Redo", "重做") }
        return entry.summary ?? language.text("Applied edit", "已应用编辑")
    }
}
