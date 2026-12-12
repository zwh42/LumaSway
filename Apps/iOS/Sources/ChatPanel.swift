import SwiftUI

struct ChatPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let maximumHeight: CGFloat?
    let typing: FocusState<Bool>.Binding
    let onSettings: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var expanded = false
    @State private var confirmAttachment = false
    @State private var awaitingConsent: AgentRequest?
    @State private var showSendConsent = false
    @State private var learningSource: LearningSource?
    @State private var namingLook = false
    @State private var lookName = ""
    @State private var savedName: String?
    @State private var setup: ProviderConfiguration.ModelSetup?

    private struct SetupCheck: Equatable {
        let configuration: ProviderConfiguration
        let revision: UInt
    }

    var body: some View {
        VStack(spacing: 7) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        if model.turns.isEmpty && model.pendingPrompt == nil { starter }
                        ForEach(model.turns) { turn in
                            chatMessage(turn.prompt)
                            if turn.id == model.currentCandidate?.id { candidateCard(turn) }
                            else {
                                VStack(alignment: .leading, spacing: 4) {
                                    if turn.generatedByAI { generatedLabel }
                                    Text(turn.explanation).font(.footnote).foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if let pending = model.pendingPrompt {
                            chatMessage(pending)
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(language.text("Preparing proposal…", "正在生成方案…")).font(.footnote)
                                Spacer()
                                Button(language.text("Stop", "停止")) { model.cancelRequest() }
                                    .font(.footnote.weight(.semibold)).padding(.vertical, 12)
                                    .accessibilityIdentifier("chat.stop")
                            }
                            .foregroundStyle(.secondary)
                        }
                        if let issue = model.providerIssue { providerIssue(issue) }
                        Color.clear.frame(height: 1).id("latest")
                    }
                    .padding(.top, 9).padding(.bottom, 2)
                }
                .scrollIndicators(textSize.isAccessibilitySize ? .visible : .hidden)
                .scrollDismissesKeyboard(.interactively)
                .frame(maxHeight: maximumHeight)
                .accessibilityIdentifier("chat.timeline")
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .onChange(of: model.currentCandidate?.id) { _, _ in
                    expanded = false
                    savedName = nil
                    proxy.scrollTo("latest", anchor: .bottom)
                }
                .onChange(of: model.pendingPrompt) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
                .onChange(of: model.providerIssue) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
            }
            composer
                .layoutPriority(1)
            if textSize.isAccessibilitySize { providerLabel }
            else { context }
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 5)
        .frame(maxHeight: maximumHeight.map { $0 + 110 })
        .task(id: SetupCheck(configuration: configuration, revision: model.settingsRevision)) {
            let current = configuration
            let result = await Task.detached(priority: .userInitiated) {
                current.modelSetup { ProviderKeyStore().contains(for: $0) }
            }.value
            if !Task.isCancelled { setup = result }
        }
        .sheet(item: $learningSource) { source in
            LearnLookSheet(model: model, language: language, source: source)
        }
        .alert(language.text("Save as a look", "存为风格"), isPresented: $namingLook) {
            TextField(language.text("Look name", "风格名称"), text: $lookName)
            Button(language.text("Cancel", "取消"), role: .cancel) {}
            Button(language.text("Save", "保存")) {
                let name = String(lookName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                if model.saveProposal(named: name, language: language) { savedName = name }
            }
            .disabled(lookName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(language.text("Save the selected color and tone adjustments at this strength to Looks → My Presets.",
                               "按当前强度将勾选的调色参数保存至「风格 → 我的预设」。"))
        }
        .sheet(isPresented: $showSendConsent, onDismiss: {
            if let request = awaitingConsent { model.discardApproval(request.id) }
            awaitingConsent = nil
        }) {
            if let request = awaitingConsent { sendConsent(request) }
        }
        .sheet(isPresented: $confirmAttachment) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 14) {
                    Image(decorative: model.attachmentImage, scale: 1, orientation: .up)
                        .resizable().scaledToFit().frame(maxHeight: 345)
                        .accessibilityLabel(language.text("Photo preview", "照片预览"))
                    Text(language.text("Send a preview up to 1024 px to \(configuration.host). Location and camera metadata are removed.",
                                       "将向 \(configuration.host) 发送最长边 1024 px 的预览。预览会移除位置和相机元数据。"))
                        .font(.subheadline)
                    Button(language.text("Attach for this request", "仅本次附加")) {
                        model.sendPhoto = true
                        confirmAttachment = false
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("chat.attach.confirm")
                    Spacer()
                }
                .padding(18)
                .navigationTitle(language.text("Attach preview", "附加预览"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { confirmAttachment = false }
                } }
            }
        }
    }

    private var starter: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let diagnosis = model.inspection.stats?.diagnoses.first {
                Text(diagnosis.message.text(for: language)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            } else {
                Text(language.text("What would you like to change?", "你想让这张照片有什么变化？"))
                    .font(.subheadline.weight(.medium))
            }
            ViewThatFits(in: .horizontal) {
                HStack { suggestion(lightSuggestion); suggestion(monoSuggestion) }
                VStack(alignment: .leading) { suggestion(lightSuggestion); suggestion(monoSuggestion) }
            }
            ViewThatFits(in: .horizontal) {
                HStack { learningActions }
                VStack(alignment: .leading) { learningActions }
            }
            .font(.footnote.weight(.medium)).buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lightSuggestion: String { language.text("Lift the shadows", "提亮阴影") }
    private var monoSuggestion: String { language.text("Try black and white", "试试黑白") }

    private func suggestion(_ prompt: String) -> some View {
        Button(prompt) { model.prompt = prompt; send() }
            .font(.footnote.weight(.medium)).buttonStyle(.bordered)
            .accessibilityIdentifier(prompt == lightSuggestion ? "chat.suggest-light" : "chat.suggest-mono")
    }

    private func chatMessage(_ message: String) -> some View {
        Text(message).font(.subheadline)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 10))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func candidateCard(_ candidate: AgentCandidate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(status(candidate), systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.studioInk)
                    .accessibilityIdentifier("chat.proposal")
                if candidate.state == .staged || candidate.state == .applied {
                    Spacer(minLength: 4)
                    Button {
                        lookName = ""
                        namingLook = true
                    } label: {
                        Label(language.text("Save look", "存为风格"), systemImage: "bookmark")
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .disabled(!model.canSaveProposal)
                    .accessibilityIdentifier("chat.saveLook")
                }
            }
            if let savedName {
                Text(language.text("Saved “\(savedName)” to My Presets.", "已将「\(savedName)」存入我的预设。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if candidate.generatedByAI { generatedLabel }
            Text(cardSummary(candidate)).font(.footnote).foregroundStyle(.secondary)
                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            switch candidate.state {
            case .staged:
                strength(candidate)
                if textSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 5) {
                        detailsToggle(candidate)
                        followButton
                        discardButton
                        applyButton
                    }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack { detailsToggle(candidate); discardButton; Spacer(minLength: 5); applyButton }
                        VStack(alignment: .leading, spacing: 5) { detailsToggle(candidate); HStack { discardButton; applyButton } }
                    }
                }
                if expanded {
                    Text(candidate.explanation).font(.footnote).foregroundStyle(.secondary)
                    operationList(candidate)
                        .task(id: model.proposalDetailsRequest) { await model.prepareProposalDetails() }
                }
            case .stale:
                Button(language.text("Regenerate", "重新生成")) {
                    if let source = candidate.learningSource { learningSource = source }
                    else { model.prompt = candidate.prompt; send() }
                }
                    .buttonStyle(.bordered).accessibilityIdentifier("chat.regenerate")
            default: EmptyView()
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.42), in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.studioInk.opacity(0.19)))
    }

    private var generatedLabel: some View {
        Text(language.text("AI-generated suggestion", "AI 生成建议"))
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
    }

    private func cardSummary(_ candidate: AgentCandidate) -> String {
        if candidate.state == .stale {
            return language.text("The photo has changed. Regenerate from the current revision.", "照片已有新的编辑，可在当前版本上重新生成。")
        }
        if candidate.learningSource != nil { return candidate.explanation }
        return candidate.plan.operations.first { candidate.enabled.contains($0.controlId) }?.reason
            ?? candidate.plan.summary ?? candidate.explanation
    }

    private func status(_ candidate: AgentCandidate) -> String {
        switch candidate.state {
        case .staged: language.text("Agent proposal", "Agent 方案")
        case .applied: language.text("Proposal applied", "方案已应用")
        case .discarded: language.text("Proposal discarded", "方案已放弃")
        case .stale: language.text("Based on an earlier revision", "基于旧编辑")
        case .undone: language.text("Proposal undone", "方案已撤销")
        }
    }

    private func strength(_ candidate: AgentCandidate) -> some View {
        let label = Text(language.text("Strength", "强度")).font(.footnote)
            .accessibilityHidden(true)
        let slider = ParameterSlider(value: Binding(get: { candidate.strength }, set: model.updateStrength),
                                     scale: .strength, label: language.text("Proposal strength", "方案强度"),
                                     readout: candidate.strength.formatted(.percent.precision(.fractionLength(0))),
                                     onEditingChanged: { model.interactive = $0 })
            .accessibilityIdentifier("chat.strength")
        let value = Text(candidate.strength.formatted(.percent.precision(.fractionLength(0))))
            .font(.footnote.monospacedDigit()).frame(minWidth: 38, alignment: .trailing)
            .accessibilityHidden(true)
        return Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { label; Spacer(); value }
                    slider
                }
            } else {
                HStack { label; slider; value }
            }
        }
    }

    private func detailsToggle(_ candidate: AgentCandidate) -> some View {
        Button {
            expanded.toggle()
        } label: {
            Label(language.text("\(candidate.enabled.count) edits", "\(candidate.enabled.count) 项调整"),
                  systemImage: expanded ? "chevron.up" : "chevron.down")
                .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: false)
                .padding(.vertical, 8).frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .font(.footnote).buttonStyle(.plain).accessibilityIdentifier("chat.details")
    }

    private var discardButton: some View {
        Button(action: model.discardCandidate) {
            Text(language.text("Discard", "放弃")).font(.footnote)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.discard")
    }

    private var applyButton: some View {
        Button {
            Task { await model.commitPreview() }
        } label: {
            Text(language.text("Apply proposal", "应用方案"))
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : nil)
                .foregroundStyle(model.canApplyPreview ? Color.white : Color.secondary)
                .background(model.canApplyPreview ? Color.studioInk : Color.primary.opacity(0.07), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canApplyPreview)
        .accessibilityIdentifier("chat.apply")
    }

    private func operationList(_ candidate: AgentCandidate) -> some View {
        let changes = model.proposalChanges
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(candidate.plan.operations) { operation in
                let control = model.schema.controls.first { $0.id == operation.controlId }
                let label = control?.label.text(for: language) ?? operation.controlId
                let change = changes.first { $0.id == operation.controlId }
                Divider()
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { candidate.enabled.contains(operation.controlId) },
                                         set: { _ in model.toggleOperation(operation) })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label).font(.footnote)
                            if let change {
                                Text("\(change.before.shortDisplay) → \(change.after.shortDisplay)")
                                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch).controlSize(.mini)
                    if let control, ["number", "curvePoints"].contains(control.kind) {
                        Button { Task { await model.openManual(control.id, from: candidate.id, label: label) } } label: {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language.text("Adjust \(label)", "手调\(label)"))
                        .accessibilityIdentifier("chat.manual.\(control.id)")
                    }
                }
            }
        }
    }

    @ViewBuilder private var learningActions: some View {
        Button(language.text("Before & after", "修前修后"), systemImage: "rectangle.split.2x1") {
            typing.wrappedValue = false
            learningSource = .pair
        }
        .accessibilityIdentifier("chat.learn.pair")
        Button(language.text("Text tutorial", "文字教程"), systemImage: "text.alignleft") {
            typing.wrappedValue = false
            learningSource = .tutorial
        }
        .accessibilityIdentifier("chat.learn.tutorial")
    }

    private var composer: some View {
        HStack(spacing: 5) {
            if !model.turns.isEmpty {
                Menu {
                    learningActions
                } label: {
                    Image(systemName: "plus.circle").frame(width: 44, height: 44).contentShape(Circle())
                }
                .accessibilityLabel(language.text("Learn a look", "学习风格"))
                .accessibilityIdentifier("chat.learn")
                .disabled(model.pendingPrompt != nil || model.busy || model.info.readOnly)
            }
            if configuration.canAttachPhoto {
                Button {
                    if model.sendPhoto { model.sendPhoto = false }
                    else { typing.wrappedValue = false; confirmAttachment = true }
                } label: {
                    Image(systemName: model.sendPhoto ? "photo.fill" : "photo")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Color.studioInk)
                .accessibilityLabel(language.text("Attach preview", "附加预览"))
                .accessibilityAddTraits(model.sendPhoto ? .isSelected : [])
                .accessibilityIdentifier("chat.attach")
            }
            TextField(textSize.isAccessibilitySize ? language.text("Your edit", "编辑要求") :
                        language.text("Describe your edit…", "说说你想怎么修…"),
                      text: $model.prompt, axis: .vertical)
                .font(.body).lineLimit(1...3).focused(typing)
                .padding(.leading, configuration.canAttachPhoto ? 0 : 11)
                .accessibilityLabel(language.text("Describe your edit", "说说你想怎么修"))
                .accessibilityIdentifier("chat.prompt")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.studioInk)
            .accessibilityLabel(language.text("Send", "发送"))
            .accessibilityIdentifier("chat.send")
            .disabled(model.pendingPrompt != nil || model.info.readOnly || model.busy ||
                      model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .background(Color.white, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.13)))
    }

    private func providerIssue(_ issue: ProviderIssue) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(issue.message)
                .font(.footnote).foregroundStyle(.orange)
                .accessibilityIdentifier("chat.provider.issue")
            switch issue.recovery {
            case .settings:
                Button(language.text("Provider settings", "服务商设置"), action: onSettings)
                    .accessibilityIdentifier("chat.provider.settings")
            case .retry(let input) where model.pendingPrompt == nil && model.prompt == input:
                Button(language.text("Retry", "重试"), action: send)
                    .accessibilityIdentifier("chat.provider.retry")
            default: EmptyView()
            }
        }
        .buttonStyle(.bordered)
        .font(.footnote.weight(.medium))
    }

    private var context: some View {
        ViewThatFits(in: .horizontal) {
            HStack { providerLabel; Spacer(minLength: 6); followButton }
            VStack(alignment: .leading, spacing: 0) { providerLabel; followButton }
        }
    }

    private var providerStatus: String {
        switch setup {
        case .offlineAdvisor:
            language.text("No language model · Offline advisor", "未接入大模型 · 离线顾问")
        case .missingKey:
            language.text("No API key saved", "未保存 API 密钥")
        case .needsSetup:
            language.text("Model setup incomplete", "大模型配置未完成")
        case .configured:
            configuration.host + (model.sendPhoto ? language.text(" · Preview attached", " · 已附预览")
                                                : language.text(" · Summary", " · 项目摘要"))
        case nil:
            language.text("Checking settings…", "正在检查设置…")
        }
    }

    @ViewBuilder private var providerLabel: some View {
        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        Text(language.text("No language model · Offline advisor", "未接入大模型 · 离线顾问"))
            .font(.footnote.weight(.medium))
            .accessibilityIdentifier("chat.offline")
        #else
        Button(action: onSettings) {
            HStack(spacing: 5) {
                Text(providerStatus)
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.leading)
                if setup != .configured {
                    Text(language.text("Set up", "设置")).font(.caption.weight(.semibold)).underline()
                } else {
                    Image(systemName: "chevron.right").font(.caption2)
                }
            }
            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("chat.provider")
        #endif
    }

    @ViewBuilder private var followButton: some View {
        if model.candidateIsStaged {
            Button {
                model.followUp.toggle()
                typing.wrappedValue = model.followUp
            } label: {
                Text(model.followUp ? language.text("Proposal attached", "已附上当前方案") : language.text("Continue from proposal", "基于此方案继续"))
                    .font(.caption.weight(.medium))
                    .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: false)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(model.followUp ? Color.studioInk : Color.primary)
            .accessibilityAddTraits(model.followUp ? .isSelected : [])
            .accessibilityIdentifier("chat.follow")
        }
    }

    private func send() {
        typing.wrappedValue = false
        if configuration.isLocalAdvisor {
            model.send(configuration: configuration, language: language)
            return
        }
        if setup == .missingKey || setup == .needsSetup { onSettings(); return }
        do {
            guard let request = try model.prepareAgentRequest(configuration: configuration, language: language) else { return }
            awaitingConsent = request
            showSendConsent = true
        } catch {
            model.providerIssue = ProviderIssue.from(error, language: language)
        }
    }

    private func sendConsent(_ request: AgentRequest) -> some View {
        NavigationStack {
            Form {
                Section(language.text("Recipient", "接收方")) {
                    Text(request.configuration.requestEndpoint).textSelection(.enabled)
                }
                Section(language.text("Data sent with this request", "本次发送的数据")) {
                    Text(language.text(
                        "Your message, edit recipe, photo statistics and diagnoses, available editing controls and LUT metadata. Your saved key authenticates with the provider.",
                        "你的消息、调色配方、画面统计与诊断、可用控制项和 LUT 信息。已保存的密钥用于向服务商验证身份。"
                    ))
                    Text(request.attachPreview
                         ? language.text("Includes the selected JPEG preview up to 1024 px, with location and camera metadata removed.", "包含选中的 JPEG 预览，最长边 1024 px，已移除位置和相机元数据。")
                         : language.text("Photo preview is off for this request.", "本次未附加照片预览。"))
                }
                if let proposal = request.proposal {
                    Section(language.text("Attached proposal", "所附方案")) {
                        if let summary = proposal.summary, !summary.isEmpty {
                            Text(summary).accessibilityIdentifier("chat.consent.proposal")
                        }
                        LabeledContent(language.text("Strength", "强度"),
                                       value: proposal.strength.formatted(.percent.precision(.fractionLength(0))))
                        if proposal.operations.isEmpty {
                            Text(language.text("No operations enabled", "未启用任何操作"))
                        }
                        ForEach(Array(proposal.operations.enumerated()), id: \.offset) { _, operation in
                            let control = model.schema.controls.first { $0.id == operation.controlId }
                            let label = control?.label.text(for: language) ?? operation.controlId
                            Text(label)
                        }
                    }
                }
                Section {
                    Text(language.text("The provider processes these data under its own privacy terms.", "服务商按自己的隐私条款处理这些数据。"))
                        .foregroundStyle(.secondary)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Divider()
                    Button {
                        model.send(configuration: configuration, language: language, approved: request)
                        showSendConsent = false
                    } label: {
                        Text(language.text("Agree and send once", "同意并仅发送本次"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("chat.consent.send")
                }
                .background(.bar)
            }
            .navigationTitle(language.text("Send to an AI provider", "发送至 AI 服务商"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { showSendConsent = false }
                        .accessibilityIdentifier("chat.consent.cancel")
                }
            }
        }
    }
}
