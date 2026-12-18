import SwiftUI

struct ChatPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let maximumHeight: CGFloat?
    let typing: FocusState<Bool>.Binding
    let onSettings: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.externalProvidersAllowed) private var externalProvidersAllowed
    @State private var expanded = false
    @State private var confirmAttachment = false
    @State private var awaitingConsent: AgentRequest?
    @State private var showSendConsent = false
    @State private var oneTimeInput = ""
    @State private var inputIssue: String?
    @State private var showSecurity = false
    @Environment(\.scenePhase) private var phase
    @State private var learningSource: LearningSource?
    @State private var namingLook = false
    @State private var lookName = ""
    @State private var savedName: String?
    @State private var setup: ProviderConfiguration.ModelSetup?

    private struct SetupCheck: Equatable {
        let configuration: ProviderConfiguration
        let revision: UInt
    }

    private var connected: Bool {
        externalProvidersAllowed && configuration.requiresKey && setup == .configured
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
                                    ReferenceAdviceList(directions: turn.directions, controls: model.schema.controls, language: language)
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
                        if !connected && !model.turns.isEmpty {
                            Menu {
                                referenceButton
                                localLessons
                            } label: {
                                Label(language.text("Learn another look", "继续学习风格"), systemImage: "plus.circle")
                                    .frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("chat.learn")
                        }
                        if let issue = model.providerIssue { providerIssue(issue) }
                        Color.clear.frame(height: 1).id("latest")
                    }
                    .padding(.top, 9).padding(.bottom, 2)
                }
                .scrollIndicators(textSize.isAccessibilitySize ? .visible : .hidden)
                .scrollDismissesKeyboard(.interactively)
                .frame(maxHeight: maximumHeight.map { $0 + (connected ? 0 : 78) })
                .accessibilityIdentifier("chat.timeline")
                .defaultScrollAnchor(model.turns.isEmpty ? .top : .bottom, for: .initialOffset)
                .onChange(of: model.currentCandidate?.id) { _, _ in
                    expanded = false
                    savedName = nil
                    proxy.scrollTo("latest", anchor: .bottom)
                }
                .onChange(of: model.pendingPrompt) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
                .onChange(of: model.providerIssue) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
            }
            if connected {
                composer.layoutPriority(1)
                if textSize.isAccessibilitySize { providerLabel }
                else { context }
            } else if externalProvidersAllowed {
                Button(action: onSettings) {
                    Label(language.text("Connect API key · BYOK", "接入 API Key · BYOK"), systemImage: "key.fill")
                        .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(.studioInk)
                .accessibilityIdentifier("chat.provider")
            }
        }
        .padding(.horizontal, 13)
        .padding(.bottom, 5)
        .frame(maxHeight: maximumHeight.map { $0 + 110 })
        .task(id: SetupCheck(configuration: configuration, revision: model.settingsRevision)) {
            setup = nil
            let current = configuration
            let result = await Task.detached(priority: .userInitiated) {
                current.modelSetup { ProviderKeyStore().contains(for: $0) }
            }.value
            if !Task.isCancelled { setup = result }
        }
        .modifier(AgentPrivacyCover())
        .sheet(item: $learningSource) { source in
            LearnLookSheet(model: model, language: language, source: source,
                           visionAvailable: connected && configuration.canAttachPhoto,
                           canConfigure: externalProvidersAllowed)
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
            Text(language.text("Save the selected color and tone adjustments at this strength to the start of Looks.",
                               "按当前强度将勾选的调色参数保存到「风格」最前面。"))
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                oneTimeInput = ""
                model.sendPhoto = false
                confirmAttachment = false
                showSendConsent = false
            }
        }
        .sheet(isPresented: $showSecurity) {
            NavigationStack {
                AgentPrivacyView(configuration: configuration, language: language) {
                    model.settingsRevision &+= 1
                    model.cancelRequest()
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.text("Done", "完成")) { showSecurity = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showSendConsent, onDismiss: {
            oneTimeInput = ""
            inputIssue = nil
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
                        model.sendPhoto = configuration.canAttachPhoto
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
        VStack(alignment: .leading, spacing: 10) {
            Text(AppStrings(language).agentEmptyTitle).font(.headline)
                .accessibilityIdentifier("chat.slogan")
            Text(language.text("Edits start from your original. No AI image generation.", "只修原片，不用 AI 生图。"))
                .font(.footnote).foregroundStyle(.secondary)
                .accessibilityIdentifier("chat.photoOnly")
            referenceButton
                .buttonStyle(.bordered).font(.subheadline.weight(.medium))
            if externalProvidersAllowed {
                if !connected {
                    Text(language.text("DeepSeek, GLM, OpenRouter, Kimi, MiniMax and more. Review before sending.",
                                       "支持 DeepSeek、GLM、OpenRouter、Kimi、MiniMax 等。选好示例，确认后再发送。"))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 8)], spacing: 8) {
                    idea("light", "sun.max", "Brighten photo", "提亮照片",
                         "Brighten the photo a little. Lift the shadows and protect highlight detail.",
                         "把照片调亮一点，提亮暗部，保留高光细节。")
                    idea("press", "newspaper", "News reportage", "法新社风格",
                         "Give the photo a natural AFP-style news look. Keep colors true and contrast restrained. Preserve the scene.",
                         "参考法新社新闻纪实照片的自然色彩，适度增强层次，保留真实肤色和现场光线，不改变画面内容。")
                    idea("portrait", "person.crop.circle", "Natural skin", "自然肤色",
                         "Keep skin tones natural, soften harsh contrast and avoid blown highlights.",
                         "让人像肤色更自然，柔化生硬反差，避免面部过曝。")
                    idea("mono", "circle.lefthalf.filled", "B&W film", "黑白胶片",
                         "Try black and white film with gentle grain and detailed shadows.",
                         "调成黑白胶片风格，保留暗部层次，加入轻微颗粒。")
                    idea("warm", "sun.horizon", "Golden hour", "落日暖调",
                         "Create warm late-afternoon light without turning the shadows orange.",
                         "调出傍晚阳光的暖调，避免暗部偏橙。")
                    idea("clean", "mountain.2", "Clear skies", "通透风景",
                         "Clear a little haze and preserve natural sky color and cloud detail.",
                         "轻微去雾，让风景更通透，保留天空原色和云层细节。")
                }
            } else {
                Text(language.text("Agent is unavailable for this version or App Store region.",
                                   "此版本或 App Store 地区暂不支持 Agent。"))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("chat.unavailable")
            }
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { localLessons }
                VStack(alignment: .leading) { localLessons }
            }
            .font(.subheadline.weight(.medium)).buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func idea(_ id: String, _ icon: String, _ en: String, _ zh: String,
                      _ promptEN: String, _ promptZH: String) -> some View {
        Button {
            model.prompt = language.text(promptEN, promptZH)
            if !connected { onSettings() } else { typing.wrappedValue = true }
        } label: {
            Label(language.text(en, zh), systemImage: icon)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        }
        .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
        .accessibilityIdentifier("chat.suggest-\(id)")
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
                Text(language.text("Saved “\(savedName)” to Looks.", "已将「\(savedName)」存入风格。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if candidate.generatedByAI { generatedLabel }
            Text(cardSummary(candidate)).font(.footnote).foregroundStyle(.secondary)
                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            ReferenceAdviceList(directions: candidate.directions, controls: model.schema.controls, language: language)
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
        case .advice: language.text("Advice only", "仅供参考")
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
                let hint = candidate.directions.first { $0.id == operation.controlId && $0.previewed }
                let change = changes.first { $0.id == operation.controlId }
                Divider()
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { candidate.enabled.contains(operation.controlId) },
                                         set: { _ in model.toggleOperation(operation) })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(hint?.title(label, language: language) ?? label).font(.footnote)
                            if let hint, !hint.reason.isEmpty {
                                Text(hint.reason).font(.caption).foregroundStyle(.secondary)
                            }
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

    private var referenceButton: some View {
        Button {
            typing.wrappedValue = false
            learningSource = .reference
        } label: {
            Label(language.text("Match a reference", "参考图修图"), systemImage: "photo.on.rectangle.angled")
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .disabled(model.pendingPrompt != nil || model.busy || model.info.readOnly)
        .accessibilityIdentifier("chat.learn.reference")
    }

    @ViewBuilder private var localLessons: some View {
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
            if !model.turns.isEmpty || configuration.canAttachPhoto {
                Menu {
                    referenceButton
                    localLessons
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
        case .missingKey:
            language.text("No API key saved", "未保存 API 密钥")
        case .needsSetup:
            language.text("Model setup incomplete", "大模型配置未完成")
        case .configured:
            if let refs = model.references {
                configuration.host + (refs.before == nil ? language.text(" · 2 previews", " · 2 张预览") : language.text(" · 3 previews", " · 3 张预览"))
            } else {
                configuration.host + (model.sendPhoto ? language.text(" · Preview attached", " · 已附预览")
                                                : language.text(" · Summary", " · 项目摘要"))
            }
        case nil:
            language.text("Checking settings…", "正在检查设置…")
        }
    }

    private var providerLabel: some View {
        HStack(spacing: 4) {
            Button { showSecurity = true } label: {
                Image(systemName: "lock.shield").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(language.text("Security & Privacy", "安全与隐私"))
            .accessibilityIdentifier("chat.security")
            Button(action: onSettings) {
                Label(providerStatus, systemImage: "key.fill")
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.plain).accessibilityIdentifier("chat.provider")
        }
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
        guard externalProvidersAllowed else { return }
        guard connected else { onSettings(); return }
        do {
            guard let request = try model.prepareAgentRequest(configuration: configuration, language: language) else { return }
            awaitingConsent = request
            showSendConsent = true
        } catch {
            model.providerIssue = ProviderIssue.from(error, language: language)
        }
    }

    private func consentPhoto(_ image: CGImage, _ name: String) -> some View {
        VStack {
            Image(decorative: image, scale: 1).resizable().scaledToFit().frame(height: 82)
            Text(name).font(.caption)
        }.frame(maxWidth: .infinity)
    }

    private func sendConsent(_ request: AgentRequest) -> some View {
        NavigationStack {
            Form {
                Section(language.text("Recipient", "接收方")) {
                    if let preset = request.configuration.preset {
                        LabeledContent(preset.displayName.text(for: language),
                                       value: request.configuration.model.isEmpty ? preset.defaultModel : request.configuration.model)
                    }
                    Text(request.configuration.requestEndpoint).textSelection(.enabled)
                }
                if request.configuration.usesOneTimeKey {
                    Section(language.text("Only for this request", "仅供本次请求使用")) {
                        SecureField(language.text("One-time or dedicated API key", "临时或专用 API 密钥"), text: $oneTimeInput)
                            .privacySensitive().textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("chat.consent.key")
                        Text(language.text("This key is not saved. Only the issuer can expire or revoke it.",
                                           "本次输入不会保存，密钥的有效期与撤销由服务商控制。"))
                            .font(.footnote).foregroundStyle(.secondary)
                        if let inputIssue { Text(inputIssue).font(.footnote) }
                    }
                }
                Section(language.text("Data sent with this request", "本次发送的数据")) {
                    Text(language.text(
                        "Your message, edit settings including local selections and point colors, photo statistics, diagnoses, available controls, LUT hashes and mask numbers. Existing export EXIF fields stay on device. Your key authenticates with the provider.",
                        "发送你的消息、编辑参数（含局部选区和点颜色）、画面统计与诊断、可用控件、LUT 哈希和蒙版编号。已有导出 EXIF 字段保留在本机。密钥用于验证身份。"
                    ))
                    if let refs = request.references {
                        HStack(alignment: .top) {
                            consentPhoto(model.attachmentImage, language.text("Applied", "当前"))
                            if let before = refs.before { consentPhoto(before.image, language.text("Before", "修前")) }
                            consentPhoto(refs.after.image, language.text("After", "修后"))
                        }
                        Text(language.text("Each JPEG is at most 1024 px with metadata removed. Includes reference statistics and any estimated adjustments.",
                                           "每张 JPEG 长边最多 1024 像素，已移除元数据。附上参考图统计和可估算的调色参数。"))
                    } else {
                        Text(request.attachPreview
                         ? language.text("Includes the selected JPEG preview up to 1024 px, with location and camera metadata removed.", "包含选中的 JPEG 预览，最长边 1024 px，已移除位置和相机元数据。")
                         : language.text("Photo preview is off for this request.", "本次未附加照片预览。"))
                    }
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
                        do {
                            let connection = request.configuration.usesOneTimeKey
                                ? try AgentConnection(singleUse: request, input: oneTimeInput) : AgentConnection()
                            oneTimeInput = ""
                            model.send(configuration: configuration, language: language, approved: request, connection: connection)
                            showSendConsent = false
                        } catch {
                            inputIssue = language.text("Check the key and its issuer.", "请核对密钥和所属服务商。")
                        }
                    } label: {
                        Text(language.text("Agree and send once", "同意并仅发送本次"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .disabled(request.configuration.usesOneTimeKey && oneTimeInput.isEmpty)
                    .accessibilityIdentifier("chat.consent.send")
                }
                .background(.bar)
            }
            .modifier(AgentPrivacyCover())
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
