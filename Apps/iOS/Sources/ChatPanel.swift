import SwiftUI

struct ChatPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let maximumHeight: CGFloat?
    let typing: FocusState<Bool>.Binding
    let onSettings: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.externalProvidersAllowed) private var externalProvidersAllowed
    @State private var showSteps = false
    @State private var startWithPair = false
    @State private var awaitingConsent: AgentRequest?
    @State private var showTimeout = false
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
            if !typing.wrappedValue {
                referenceTools
                if model.candidateIsStaged || model.lastAgentSteps != nil { pinnedSteps }
            }
            timeline
                .frame(height: typing.wrappedValue ? 0 : nil)
                .clipped().accessibilityHidden(typing.wrappedValue)
            if let output = model.liveOutput, !typing.wrappedValue {
                liveOutputLine(output)
            }
            if connected {
                composer.layoutPriority(1)
            } else if externalProvidersAllowed && !model.candidateIsStaged {
                Button(action: onSettings) {
                    let title = ProviderConfiguration.region == .mainland
                          ? language.text("Connect mainland API · BYOK", "接入国内模型 · BYOK")
                          : language.text("Connect API key · BYOK", "接入 API Key · BYOK")
                    ViewThatFits(in: .horizontal) {
                        Label(title, systemImage: "key.fill").fixedSize()
                        Text(language.text("Connect API key", "接入 API Key"))
                            .font(.headline).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.body.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel(title)
                }
                .buttonStyle(.borderedProminent).tint(.studioInk)
                .accessibilityIdentifier("chat.provider")
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 5)
        .frame(maxHeight: maximumHeight.map { $0 + (starterHeight == nil ? 110 : 160) })
        .task(id: model.reviewInput) { await model.checks.refresh(model.reviewInput, session: model.session) }
        .sheet(isPresented: $showSteps) { stepsSheet }
        .task(id: SetupCheck(configuration: configuration, revision: model.settingsRevision)) {
            setup = nil
            let current = configuration
            let result = await Task.detached(priority: .userInitiated) {
                current.modelSetup { ProviderKeyStore().contains(for: $0) }
            }.value
            if !Task.isCancelled { setup = result }
        }
        .modifier(AgentPrivacyCover())
        .sheet(item: $learningSource) { [startWithPair] source in
            LearnLookSheet(model: model, language: language, source: source,
                           visionAvailable: connected && configuration.canAttachPhoto,
                           canConfigure: externalProvidersAllowed, includeBefore: startWithPair)
        }
        .alert(language.text("Save as a look", "存为风格"), isPresented: $namingLook) {
            TextField(language.text("Look name", "风格名称"), text: $lookName)
            Button(language.text("Cancel", "取消"), role: .cancel) {}
            Button(language.text("Save", "保存")) {
                let name = String(lookName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                Task {
                    if await model.saveProposal(named: name, language: language) { savedName = name }
                }
            }
            .disabled(lookName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(language.text("Save the selected color and tone adjustments at this strength to the start of Looks.",
                               "按当前强度将勾选的调色参数保存到「风格」最前面。"))
        }
        .onChange(of: configuration) { _, _ in
            oneTimeInput = ""
            awaitingConsent = nil
            inputIssue = nil
        }
        .onChange(of: phase) { _, phase in
            if phase == .background {
                oneTimeInput = ""
                model.sendPhoto = false
                awaitingConsent = nil
            }
        }
        .onChange(of: model.timedOutRequest?.id, initial: true) { _, id in
            showTimeout = id != nil
        }
        .alert(language.text("Request timed out", "请求超时"), isPresented: $showTimeout,
               presenting: model.timedOutRequest) { _ in
            Button(language.text("Retry with 120 seconds", "延长至 120 秒并重试")) {
                retryWithLongerWait()
            }
            .accessibilityIdentifier("chat.timeout.retry")
            Button(language.text("Cancel", "取消"), role: .cancel) { model.declineTimeoutRetry() }
                .accessibilityIdentifier("chat.timeout.cancel")
        } message: { request in
            Text(timeoutExplanation(request))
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
        .sheet(item: $awaitingConsent, onDismiss: {
            oneTimeInput = ""
            inputIssue = nil
        }) { request in
            sendConsent(request)
                .onDisappear { model.discardApproval(request.id) }
        }
    }

    // Reserve all three rows on portrait phones. Short windows can still scroll.
    private var starterHeight: CGFloat? {
        guard model.turns.isEmpty, !typing.wrappedValue, externalProvidersAllowed,
              model.lastAgentSteps == nil, let maximumHeight, maximumHeight >= 210 else { return nil }
        return min(244, maximumHeight)
    }

    private var minimumTimelineHeight: CGFloat? {
        // In portrait, protect the local proposal title and its Save look action
        // from the bottom-anchored timeline. Short windows and large text scroll.
        guard model.candidateIsStaged, !connected, heightClass != .compact,
              let maximumHeight, maximumHeight >= 244 else { return starterHeight }
        return 244
    }

    private var timeline: some View {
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
                                if turn.state == .discarded && turn.plan.baseRevision == model.info.currentRevision {
                                    Button(language.text("Revisit this version", "重新预览此版")) { model.revisit(turn) }
                                }
                                Text(turn.explanation).font(.footnote).foregroundStyle(Color.studioDetail)
                                ReferenceAdviceList(directions: turn.directions, controls: model.schema.controls, language: language)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if let pending = model.pendingPrompt {
                        chatMessage(pending)
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(model.waitingLonger
                                 ? language.text("Retrying · up to 120 seconds", "正在重试，最多等待 120 秒")
                                 : language.text("Preparing proposal…", "正在生成方案…")).font(.footnote)
                            Spacer()
                            Button(language.text("Stop", "停止")) { model.cancelRequest() }
                                .font(.footnote.weight(.semibold)).padding(.vertical, 12)
                                .accessibilityIdentifier("chat.stop")
                        }
                        .foregroundStyle(Color.studioDetail)
                    }
                    if let issue = model.providerIssue { providerIssue(issue) }
                    Color.clear.frame(height: 1).id("latest")
                }
                .padding(.top, 9).padding(.bottom, 2)
            }
            .scrollIndicators(textSize.isAccessibilitySize ? .visible : .hidden)
            .scrollDismissesKeyboard(.interactively)
            .frame(minHeight: minimumTimelineHeight, maxHeight: maximumHeight.map { $0 + (connected ? 0 : 78) })
            .accessibilityIdentifier("chat.timeline")
            .defaultScrollAnchor(model.turns.isEmpty ? .top : .bottom, for: .initialOffset)
            // A completed review can expand above the actions, especially at large text sizes.
            .defaultScrollAnchor(model.turns.isEmpty ? .top : .bottom, for: .sizeChanges)
            .onChange(of: model.currentCandidate?.id) { _, _ in
                savedName = nil
                proxy.scrollTo("latest", anchor: .bottom)
            }
            .onChange(of: model.pendingPrompt) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
            .onChange(of: model.providerIssue) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
        }
    }

    private var examples: [AppStrings.EditExample] {
        let regular = AppStrings(language).editExamples
        guard ProviderConfiguration.region == .mainland else { return regular }
        let parameters = AppStrings.EditExample(
            id: "parameters", icon: "slider.horizontal.3", title: language.text("Photo settings", "摄影参数建议"),
            prompt: language.text(
                "Use the image statistics and current edit to suggest up to three adjustments to exposure, highlights, shadows or white balance. Explain each one. Preserve highlight detail and avoid guessing about subjects.",
                "结合画面统计和当前调色参数，从曝光、高光、阴影、白平衡中选出最多三项值得调整的参数，逐项说明原因。保留高光细节，不猜测画面主体。"))
        return [parameters] + regular.dropLast()
    }

    private var starter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(AppStrings(language).agentEmptyTitle).font(.headline)
                .accessibilityIdentifier("chat.slogan")
            Text(language.text("Edits start from your original. No AI image generation.", "只修原片，不用 AI 生图。"))
                .font(.footnote).foregroundStyle(Color.studioDetail)
                .accessibilityIdentifier("chat.photoOnly")
            if externalProvidersAllowed {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 8)], spacing: 8) {
                    ForEach(examples) { example in
                        idea(example)
                    }
                }
            } else {
                Text(language.text("Agent is unavailable for this version or App Store region.",
                                   "此版本或 App Store 地区暂不支持 Agent。"))
                    .font(.subheadline).foregroundStyle(Color.studioDetail)
                    .accessibilityIdentifier("chat.unavailable")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func idea(_ example: AppStrings.EditExample) -> some View {
        Button {
            model.prompt = example.prompt
            if !connected { onSettings() } else { typing.wrappedValue = true }
        } label: {
            Label(example.title, systemImage: example.icon)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        }
        .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
        .accessibilityHint(Text(example.prompt))
        .accessibilityIdentifier("chat.suggest-\(example.id)")
    }

    private func chatMessage(_ message: String) -> some View {
        Text(message).font(.subheadline)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 10))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func candidateCard(_ candidate: AgentCandidate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let header = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout())
            header {
                Label(status(candidate), systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.studioInk)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("chat.proposal")
                if candidate.state == .staged || candidate.state == .applied {
                    if !textSize.isAccessibilitySize { Spacer(minLength: 4) }
                    Button {
                        lookName = ""
                        namingLook = true
                    } label: {
                        Label(language.text("Save look", "存为风格"), systemImage: "bookmark")
                            .foregroundStyle(Color.studioInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .disabled(!model.canSaveProposal)
                    .accessibilityIdentifier("chat.saveLook")
                }
            }
            if let savedName {
                Text(language.text("Saved “\(savedName)” to Looks.", "已将「\(savedName)」存入风格。"))
                    .font(.footnote).foregroundStyle(Color.studioDetail)
            }
            if candidate.generatedByAI { generatedLabel }
            Text(cardSummary(candidate)).font(.footnote).foregroundStyle(Color.studioDetail)
                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            ReferenceAdviceList(directions: candidate.directions, controls: model.schema.controls, language: language)
            switch candidate.state {
            case .staged:
                if configuration.isMainland && candidate.generatedByAI && candidate.id == model.currentCandidate?.id {
                    parameterReadings
                }
                if let input = model.reviewInput {
                    ReviewSummary(checks: model.checks, input: input, zh: language == .zhCN,
                        useStrength: model.updateStrength, refine: connected ? {
                            model.draftReview(candidate, language: language, focus: $0)
                            typing.wrappedValue = true
                        } : nil)
                        .disabled(model.pendingPrompt != nil)
                }
                strength(candidate)
                ViewThatFits(in: .horizontal) {
                    HStack { discardButton; Spacer(); applyButton }
                    VStack { discardButton; applyButton }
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

    // Use rendered recipe differences, including the user's strength and toggles.
    // Never extract numbers from provider prose.
    @ViewBuilder private var parameterReadings: some View {
        let readings = model.proposalChanges.filter {
            if case .number = $0.before, case .number = $0.after { return true }
            return false
        }
        if !readings.isEmpty {
            Button { showSteps = true } label: {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(readings.prefix(3)) { change in
                        let spec = model.schema.controls.first { $0.id == change.id }
                        let name = spec?.label.text(for: language) ?? change.id
                        let unit = change.id == "light.exposure" ? " EV" : ""
                        LabeledContent(name, value: change.before.shortDisplay + " → " + change.after.shortDisplay + unit)
                            .monospacedDigit()
                    }
                }
                .font(.footnote).frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(language.text("Review all steps and adjust each one", "查看全部步骤并逐项调整"))
            .accessibilityIdentifier("chat.parameterReadings")
        }
    }

    private var generatedLabel: some View {
        Text(language.text("AI-generated suggestion", "AI 生成建议"))
            .font(.footnote.weight(.medium)).foregroundStyle(Color.studioDetail)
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
        PreviewStrengthSlider(language: language,
                              value: Binding(get: { candidate.strength }, set: model.updateStrength),
                              label: language.text("Proposal strength", "方案强度"), identifier: "chat.strength",
                              onEditingChanged: { model.interactive = $0 })
    }

    private var discardButton: some View {
        Button(action: model.discardCandidate) {
            Text(language.text("Discard", "放弃")).font(.footnote.weight(.medium)).foregroundStyle(Color.studioInk)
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
            ForEach(Array(candidate.plan.operations.enumerated()), id: \.offset) { index, operation in
                let control = model.schema.controls.first { $0.id == operation.controlId }
                let label = control?.label.text(for: language) ?? operation.controlId
                let hint = candidate.directions.first { $0.id == operation.controlId && $0.previewed }
                let change = changes.first { $0.id == operation.controlId }
                Divider()
                HStack(spacing: 8) {
                    Toggle(isOn: Binding(get: { candidate.enabled.contains(operation.controlId) },
                                         set: { _ in model.toggleOperation(operation) })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(index + 1). \(hint?.title(label, language: language) ?? label)").font(.subheadline)
                            if let reason = hint?.reason ?? operation.reason, !reason.isEmpty {
                                Text(reason).font(.caption).foregroundStyle(.secondary)
                            }
                            if let change {
                                Text("\(change.before.shortDisplay) → \(change.after.shortDisplay)")
                                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch).controlSize(.mini)
                    if let control, ["number", "curvePoints"].contains(control.kind) {
                        Button {
                            showSteps = false
                            Task { await model.openManual(control.id, from: candidate.id, label: label) }
                        } label: {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language.text("Adjust \(label)", "手调\(label)"))
                        .accessibilityIdentifier("chat.manual.\(control.id)")
                    }
                }
            }
        }
    }

    private var referenceTools: some View {
        HStack(spacing: 4) {
            if externalProvidersAllowed {
                PhotoSkillPicker(skills: model.schema.photoSkills, language: language, prompt: $model.prompt,
                                 hasReference: model.references != nil && model.sendPhoto && configuration.canAttachPhoto,
                                 connected: connected)
            }
            ProtectionButton(checks: model.checks, session: model.session, project: model.info,
                             zh: language == .zhCN, prompt: $model.prompt)
            referenceButton(pair: false)
            referenceButton(pair: true)
            Button {
                learningSource = .tutorial
            } label: {
                Image(systemName: "text.alignleft").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(language.text("Text tutorial", "文字教程"))
            .accessibilityIdentifier("chat.learn.tutorial")
            // Keep Apply as the sole primary action while reviewing a local tutorial or reference.
            if connected || (externalProvidersAllowed && model.candidateIsStaged) {
                Button(action: onSettings) {
                    Image(systemName: "gearshape").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("Agent settings", "Agent 设置"))
                .accessibilityIdentifier("chat.provider")
            }
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .disabled(model.pendingPrompt != nil || model.busy || model.info.readOnly)
    }

    private func referenceButton(pair: Bool) -> some View {
        let title = pair ? language.text("Before & after", "修前修后") : language.text("Reference", "参考成片")
        let icon = pair ? "photo.on.rectangle.angled" : "photo"
        return Button {
            startWithPair = pair
            learningSource = .reference
        } label: {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: icon).fixedSize()
                Image(systemName: icon)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.primary.opacity(0.055), in: .rect(cornerRadius: 13))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(pair ? "chat.learn.pair" : "chat.learn.reference")
    }

    private var pinnedSteps: some View {
        let staged = model.candidateIsStaged
        let ids = staged ? model.currentCandidate?.filteredPlan.operations.map(\.controlId) ?? []
                         : model.lastAgentSteps?.steps.map(\.id) ?? []
        let names = ids.prefix(3).map { id in
            model.schema.controls.first { $0.id == id }?.label.text(for: language) ?? id
        }
        return HStack(spacing: 8) {
            Button { showSteps = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "list.number").font(.system(size: 19))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.text("Edit steps · \(ids.count)", "方案步骤 · \(ids.count)"))
                            .font(.subheadline.weight(.semibold))
                        if !names.isEmpty && !textSize.isAccessibilitySize {
                            Text(names.joined(separator: language == .zhCN ? "、" : ", "))
                                .font(.caption).foregroundStyle(Color.studioDetail)
                        }
                    }
                    .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("chat.details")
            .accessibilityHint(names.joined(separator: language == .zhCN ? "、" : ", "))
            if connected { followButton }
        }
    }

    private var stepsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let candidate = model.currentCandidate, candidate.state == .staged {
                        Text(candidate.explanation).font(.subheadline)
                        operationList(candidate)
                            .task(id: model.proposalDetailsRequest) { await model.prepareProposalDetails() }
                    } else if let record = model.lastAgentSteps {
                        Text(record.applied
                             ? language.text("Last applied proposal", "上次应用的方案")
                             : language.text("Previous preview · not applied", "上次预览的方案 · 未应用"))
                            .font(.subheadline.weight(.semibold))
                        ForEach(Array(record.steps.enumerated()), id: \.offset) { index, step in
                            let control = model.schema.controls.first { $0.id == step.id }
                            let label = control?.label.text(for: language) ?? step.id
                            Divider()
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("\(index + 1). \(label)")
                                    Text("\(step.before) → \(step.after)").font(.callout.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let control, ["number", "curvePoints"].contains(control.kind), model.isApplicable(control) {
                                    Button {
                                        showSteps = false
                                        model.revisitControl(control.id)
                                    } label: {
                                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(language.text("Adjust \(label)", "手调\(label)"))
                                    .accessibilityIdentifier("chat.manual.\(control.id)")
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding()
            }
            .navigationTitle(language.text("Edit steps", "方案步骤"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { showSteps = false }
                        .accessibilityIdentifier("chat.steps.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var needsSkillReference: Bool {
        model.schema.photoSkills.contains { $0.id == "match" && $0.remainder(in: model.prompt) != nil }
            && !(model.references != nil && model.sendPhoto && configuration.canAttachPhoto)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if typing.wrappedValue {
                HStack {
                    Button(language.text("Done", "完成"), systemImage: "keyboard.chevron.compact.down") {
                        typing.wrappedValue = false
                    }
                    .accessibilityIdentifier("chat.collapse")
                    Spacer()
                    Text("\(model.prompt.count) / 2000").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).frame(minHeight: 44)
            }
            TextEditor(text: $model.prompt)
                .scrollContentBackground(.hidden)
                .font(.body).focused(typing)
                .onChange(of: model.prompt) { _, value in
                    if value.count > 2000 { model.prompt = String(value.prefix(2000)) }
                }
                .overlay(alignment: .topLeading) {
                    if model.prompt.isEmpty {
                        Text(language.text("Describe your edit…", "说说你想怎么修…"))
                            .foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 8)
                .frame(minHeight: 52, maxHeight: typing.wrappedValue ? .infinity : 60)
                .accessibilityLabel(language.text("Describe your edit", "说说你想怎么修"))
                .accessibilityIdentifier("chat.prompt")
            HStack(spacing: 6) {
                Button {
                    typing.wrappedValue = false
                    showSecurity = true
                } label: {
                    Image(systemName: "lock.shield").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("Security & Privacy", "安全与隐私"))
                .accessibilityIdentifier("chat.security")
                if configuration.canAttachPhoto {
                    Button { model.sendPhoto.toggle() } label: {
                        Image(systemName: model.sendPhoto ? "photo.fill" : "photo")
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(language.text("Attach preview", "附加预览"))
                    .accessibilityAddTraits(model.sendPhoto ? .isSelected : [])
                    .accessibilityIdentifier("chat.attach")
                    if model.sendPhoto {
                        let count = model.references.map { $0.before == nil ? 2 : 3 } ?? 1
                        Text(language.text("\(count) attached", "已附 \(count) 张预览")).font(.caption)
                    }
                }
                Spacer(minLength: 0)
                Button {
                    if needsSkillReference {
                        typing.wrappedValue = false
                        startWithPair = false
                        learningSource = .reference
                    } else {
                        send()
                    }
                } label: {
                    Image(systemName: needsSkillReference ? "photo.badge.plus" : "arrow.up.circle.fill").font(.system(size: 32))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(needsSkillReference ? language.text("Choose reference", "选择参考成片") : language.text("Send", "发送"))
                .accessibilityIdentifier("chat.send")
                .disabled(model.pendingPrompt != nil || model.info.readOnly || model.busy ||
                          model.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .buttonStyle(.plain).foregroundStyle(Color.studioInk).padding(.horizontal, 5)
        }
        .background(Color(uiColor: .systemBackground), in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.13)))
    }

    private func liveOutputLine(_ output: AgentOutputTail) -> some View {
        TimelineView(.periodic(from: output.start, by: 0.2)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(output.start)))
            let tail = output.text
            HStack(spacing: 6) {
                Text(language.text("\(seconds)s", "\(seconds) 秒")).monospacedDigit()
                Text(verbatim: tail.isEmpty ? AppStrings(language).streamingWaitingFirstToken : tail)
                    .lineLimit(1).truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("chat.live.output")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .textSelection(.disabled)
            .allowsHitTesting(false)
        }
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

    private func timeoutExplanation(_ request: AgentRequest) -> String {
        let reason = model.providerIssue?.message ?? ""
        let media: String
        if request.references != nil {
            media = language.text("the same request with its preview and reference images", "原请求、照片预览和参考图")
        } else if request.attachPreview {
            media = language.text("the same request with its photo preview", "原请求和照片预览")
        } else {
            media = language.text("the same request without photos", "原请求（不附照片）")
        }
        return language.text(
            "\(reason)\n\nResend \(media) and wait up to 120 seconds this time? The provider may count both requests toward your usage.",
            "\(reason)\n\n是否重新发送\(media)，仅这一次将等待上限延长至 120 秒？两次请求都可能消耗额度。"
        )
    }

    private func retryWithLongerWait() {
        do {
            guard connected, let request = try model.prepareExtendedRetry(configuration: configuration, language: language) else {
                model.declineTimeoutRetry()
                model.providerIssue = ProviderIssue(message: language.text(
                    "The request changed. Review it before sending again.",
                    "请求内容或设置已变化，请检查后重新发送。"))
                return
            }
            if request.configuration.requiresConfirmation {
                awaitingConsent = request
            } else {
                model.send(configuration: configuration, language: language, approved: request)
            }
        } catch {
            model.providerIssue = ProviderIssue.from(error, language: language)
        }
    }

    private func send() {
        typing.wrappedValue = false
        guard externalProvidersAllowed else { return }
        guard connected else { onSettings(); return }
        do {
            guard let request = try model.prepareAgentRequest(configuration: configuration, language: language) else { return }
            if AgentSendPermission.allows(configuration) {
                model.send(configuration: configuration, language: language, approved: request)
                return
            }
            awaitingConsent = request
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
                if request.configuration.isMainland {
                    Section(language.text("Only this request", "仅授权本次请求")) {
                        Text(request.input).accessibilityIdentifier("chat.consent.prompt")
                        LabeledContent(language.text("JPEG previews", "JPEG 预览数量"), value: String(request.photoCount))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(language.text("JPEG previews", "JPEG 预览数量"))
                            .accessibilityValue(Text(String(request.photoCount)))
                            .accessibilityIdentifier("chat.consent.photos")
                        Text(language.text("The provider may charge for this request. You review suggested adjustments on this iPhone before applying them.",
                                           "服务商可能按用量计费。调色建议在本机预览，由你决定是否应用。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if !request.configuration.usesOneTimeKey {
                    Section(language.text("Remember this choice", "记住本次授权")) {
                        Text(language.text("After a successful request, Send will share your message, edit data and any proposal you attach with this model. Reset access in Security & Privacy.",
                                           "首次发送成功后，点发送即可向这个模型提交消息、编辑数据和你附上的方案。可在安全与隐私中重置授权。"))
                        if request.configuration.canAttachPhoto {
                            Text(language.text("This includes photo previews and references you explicitly attach. No photo is attached automatically.",
                                               "授权包含你主动附加的照片预览和参考图。不会自动附加照片。"))
                        }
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
                        if request.attachPreview && request.configuration.isMainland {
                            consentPhoto(model.attachmentImage, language.text("Current edit", "当前照片"))
                        }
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
                            awaitingConsent = nil
                        } catch {
                            inputIssue = language.text("Check the key and its issuer.", "请核对密钥和所属服务商。")
                        }
                    } label: {
                        Text(request.configuration.requiresConfirmation
                             ? language.text("Agree and send once", "同意并仅发送本次")
                             : language.text("Agree and send", "同意并发送"))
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
                    Button(language.text("Cancel", "取消")) { awaitingConsent = nil }
                        .accessibilityIdentifier("chat.consent.cancel")
                }
            }
        }
    }
}
