import SwiftUI

/// Full-height AI Colorist panel in the right inspector.
/// Displays transparent reasoning for every turn:
/// 1) Intent Understanding & Photo Diagnosis
/// 2) Referenced Photography Knowledge Base Sources
/// 3) Per-Action List with Rationale and Individual Checkbox Toggles
/// Strength and commit controls remain next to the active preview on the canvas.
public struct AgentStudioView: View {
    @Bindable var vm: EditorViewModel

    @State private var showSteps = false
    @State private var lesson: LessonMode?

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            studioHeader
            #if LUMASWAY_LOCAL_ADVISOR_ONLY
            Text(vm.strings.privacyNotice)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.bottom, 10)
                .accessibilityIdentifier("advisor.offline")
            #else
            AgentConnectionNotice(vm: vm)
            #endif
            HStack(spacing: 8) {
                if let session = vm.probeSession, let project = vm.inspect {
                    ProtectionButton(checks: vm.checks, session: session, project: project,
                        pins: vm.probePins.compactMap { project.recipe.projectedFocusPoint($0, sourceSize: project.previewSourceSize(scrub: true)) },
                        zh: vm.language == .zhCN, prompt: $vm.aiPrompt)
                }
                #if !LUMASWAY_MAC_APP_STORE
                WindowAgentButton(vm: vm)
                #endif
                Group {
                lessonButton(.match)
                lessonButton(.pair)
                Button(LessonMode.tutorial.title(vm.language == .zhCN), systemImage: LessonMode.tutorial.symbol) {
                    lesson = .tutorial
                }.labelStyle(.iconOnly).help(LessonMode.tutorial.title(vm.language == .zhCN))
                }.disabled(!vm.canAdjust)
            }
            .controlSize(.regular)
            .disabled(vm.isGeneratingAI || vm.readingLook)
            .padding(.horizontal, 14).padding(.bottom, 12)
            .sheet(item: $lesson) { mode in
                LearnLookSheet(vm: vm, mode: mode, instruction: mode == .match && vm.isMatchDraft ? vm.aiPrompt : "")
            }
            if let record = vm.lastAgentSteps { pinnedSteps(record) }
            Divider().overlay(Color.white.opacity(0.08))

            ScrollViewReader { proxy in
                ScrollView {
                    if vm.agentTurns.isEmpty {
                        emptyPromptGuide
                            .padding(16)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(vm.agentTurns) { turn in
                                AgentTurnCard(vm: vm, turn: turn)
                                    .id(turn.id)
                            }
                        }
                        .padding(14)
                    }
                }
                .onChange(of: vm.agentTurns.count) {
                    if let last = vm.agentTurns.last {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))
            composerArea
        }
        .background(StudioStyle.panel)
    }

    private func pinnedSteps(_ record: AgentStepRecord) -> some View {
        let zh = vm.language == .zhCN
        let title = zh ? "方案步骤 · \(record.steps.count)" : "Edit steps · \(record.steps.count)"
        let names = record.steps.prefix(3).map { vm.controlSpec(for: $0.id)?.plainLabel.text(for: vm.language) ?? $0.id }
        return Button { showSteps = true } label: {
            HStack {
                Image(systemName: "list.number")
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(names.joined(separator: zh ? "、" : ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, 15).padding(.bottom, 12)
        .accessibilityIdentifier("agent.steps")
        .popover(isPresented: $showSteps, arrowEdge: .leading) {
            VStack(alignment: .leading) {
                Text(title).font(StudioStyle.heading)
                Text(record.applied ? (zh ? "上次应用的方案" : "Last applied proposal") :
                    (zh ? "预览方案 · 未应用" : "Preview · not applied")).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 9) {
                        ForEach(Array(record.steps.enumerated()), id: \.offset) { index, step in
                            let name = vm.controlSpec(for: step.id)?.plainLabel.text(for: vm.language) ?? step.id
                            Divider()
                            HStack {
                                Text("\(index + 1). \(name)")
                                Spacer()
                                Text("\(step.before) → \(step.after)").monospacedDigit()
                                if ManualAdjustment.target(for: step.id) != nil {
                                    Button(zh ? "手调" : "Adjust", systemImage: "slider.horizontal.3") {
                                        showSteps = false
                                        vm.openManualControl(step.id)
                                    }
                                    .labelStyle(.iconOnly)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: min(380, CGFloat(record.steps.count) * 50))
            }
            .padding(16).frame(width: 360)
        }
    }

    private func lessonButton(_ mode: LessonMode) -> some View {
        Button { lesson = mode } label: {
            Label(mode.title(vm.language == .zhCN), systemImage: mode.symbol)
                .frame(maxWidth: .infinity)
        }
    }

    private var studioHeader: some View {
        HStack(spacing: 9) {
            AgentRobotIcon(size: 19)
            Text(vm.strings.agentStudioTitle).font(StudioStyle.heading)
            Spacer()
            Button(vm.strings.close, systemImage: "xmark") { vm.showAgentStudio = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(vm.strings.close)
            if !vm.agentTurns.isEmpty {
                Button(vm.strings.clearThread, systemImage: "trash") { vm.clearAgentThread() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(vm.strings.clearThread)
            }
        }
        .padding(.horizontal, 17)
        .frame(height: 54)
    }

    private var emptyPromptGuide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(vm.strings.agentEmptyTitle, systemImage: "camera.filters").font(.headline)
            Text(vm.strings.agentEmptySubtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)

            ForEach(vm.strings.aiQuickChips, id: \.self) { chip in
                Button {
                    vm.aiPrompt = chip
                    if !vm.usingInteractivePlan { vm.requestAiProposal() }
                } label: {
                    HStack(spacing: 8) {
                        Text(chip).font(.callout)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!vm.hasProject || vm.isGeneratingAI)
                Divider()
            }
        }
    }

    private var composerArea: some View {
        VStack(alignment: .leading, spacing: 9) {
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            Button {
                vm.showSettingsSheet = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: StudioStyle.modelSymbol).foregroundStyle(StudioStyle.tint)
                    Text(vm.providers.first { $0.id == vm.selectedProviderId }?.displayName.text(for: vm.language) ?? vm.selectedProviderId)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.callout)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(vm.strings.aiSettings)
            .accessibilityValue(vm.providers.first { $0.id == vm.selectedProviderId }?.displayName.text(for: vm.language) ?? vm.selectedProviderId)
            .help(vm.strings.aiSettings)

            if vm.canSendPhoto {
                Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }
            #endif

            PhotoSkillPicker(skills: vm.photoSkills, language: vm.language, prompt: $vm.aiPrompt,
                             hasReference: false)
                .disabled(vm.isGeneratingAI || !vm.hasProject)
            Button { vm.editingAgentPrompt = true } label: {
                Text(vm.aiPrompt.isEmpty ? vm.strings.aiPromptPlaceholder : vm.aiPrompt)
                    .foregroundStyle(vm.aiPrompt.isEmpty ? Color.secondary : Color.primary)
                    .multilineTextAlignment(.leading).lineLimit(4)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .topLeading)
                    .padding(10)
                    .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 12))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("agent.compose")

            HStack {
                Button(vm.strings.oneClickAutoFix, systemImage: "wand.and.stars") {
                    vm.runOneClickAutoEnhance()
                }
                .font(.system(size: 11.5, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.hasProject || vm.isGeneratingAI)

                Spacer()

                Button {
                    if vm.isMatchDraft { lesson = .match } else { vm.requestAiProposal() }
                } label: {
                    HStack(spacing: 5) {
                        if vm.isGeneratingAI {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.circle")
                        }
                        Text(vm.isMatchDraft ? LessonMode.match.title(vm.language == .zhCN) : vm.strings.aiGenerate)
                    }
                    .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(StudioActionStyle())
                .controlSize(.small)
                .disabled(!vm.hasProject || vm.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isGeneratingAI)
            }

            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            AgentStatusLine(vm: vm)
            #endif
        }
        .padding(14)
        .background(StudioStyle.panel)
    }

}

struct AgentPromptEditor: View {
    @Bindable var vm: EditorViewModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                AgentRobotIcon(size: 22)
                Text(vm.strings.agentStudioTitle).font(StudioStyle.heading)
                Spacer()
                Button(vm.strings.done) { vm.editingAgentPrompt = false }
                    .keyboardShortcut(.cancelAction)
            }
            TextEditor(text: $vm.aiPrompt)
                .font(.system(size: 17))
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(16)
                .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 14))
                .accessibilityLabel(vm.strings.aiPromptPlaceholder)
                .accessibilityIdentifier("agent.prompt")
            HStack {
                PhotoSkillPicker(skills: vm.photoSkills, language: vm.language, prompt: $vm.aiPrompt, hasReference: false)
                Spacer()
                if vm.isMatchDraft {
                    Text(vm.language == .zhCN ? "点完成，再选择参考成片。" : "Choose Done, then Reference.")
                        .foregroundStyle(.secondary)
                } else {
                    Button(vm.strings.aiGenerate, systemImage: "arrow.up.circle") {
                        vm.editingAgentPrompt = false
                        vm.requestAiProposal()
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(StudioActionStyle())
                    .disabled(vm.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isGeneratingAI || !vm.hasProject || vm.windowAgent.locked)
                }
            }
        }
        .padding(24).background(StudioStyle.panel)
        .onAppear { focused = true }
    }
}

#if !LUMASWAY_LOCAL_ADVISOR_ONLY
// Keep token-driven updates local to this row while the transcript and canvas stay still.
struct AgentStatusLine: View {
    @Bindable var vm: EditorViewModel
    @State private var showUsage = false

    var body: some View {
        HStack(spacing: 6) {
            if vm.isGeneratingAI {
                Image(systemName: "ellipsis").accessibilityHidden(true)
                // Only the visible tail needs layout. Newlines from SSE chunks share the same baseline.
                let tail = vm.streamingOutputText.suffix(240)
                    .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                if tail.isEmpty {
                    Text(vm.strings.streamingWaitingFirstToken)
                } else {
                    Text(verbatim: tail)
                        .textSelection(.disabled)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(vm.strings.modelOutputStreamTitle)
                        .accessibilityValue(tail)
                }
            } else if let last = vm.lastTokenUsage {
                Text("\(vm.strings.tokenLastLabel) \(last.totalTokens.formatted()) tok")
            }
            Spacer(minLength: 0)
            if vm.sessionTotalTokens > 0 {
                Button {
                    showUsage.toggle()
                } label: {
                    Label("\(vm.strings.tokenSessionLabel) \(vm.sessionTotalTokens.formatted()) tok",
                          systemImage: "chart.bar")
                }
                .fixedSize()
                .buttonStyle(.borderless)
                .help(vm.strings.tokenUsageTitle)
                .popover(isPresented: $showUsage) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(vm.strings.tokenUsageTitle, systemImage: "chart.bar").font(.headline)
                        if let last = vm.lastTokenUsage {
                            Text("\(vm.strings.tokenLastLabel) · \(vm.strings.tokenInputShort) \(last.inputTokens) · \(vm.strings.tokenOutputShort) \(last.outputTokens)")
                        }
                        Text("\(vm.strings.tokenSessionLabel) · \(vm.strings.tokenInputShort) \(vm.sessionInputTokens) · \(vm.strings.tokenOutputShort) \(vm.sessionOutputTokens)")
                        Button(vm.strings.resetTokenUsageHelp, systemImage: "arrow.counterclockwise") {
                            showUsage = false
                            vm.resetTokenUsageStats()
                        }
                    }
                    .padding()
                }
            }
        }
        .font(.caption.monospacedDigit())
        .lineLimit(1)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 17, alignment: .leading)
    }
}

#endif

private struct AgentTurnCard: View {
    @Bindable var vm: EditorViewModel
    let turn: AgentTurn
    private var preset: SmartPreset? {
        guard turn.id.hasPrefix("preset-"), let id = turn.citations.first?.styleId else { return nil }
        return vm.galleryPresets.first { $0.id == id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // User Prompt Bubble
            HStack {
                Spacer(minLength: 28)
                Text(preset?.name.text(for: vm.language) ?? turn.userPrompt)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(StudioStyle.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
            }

            // Agent Structured Reasoning Card
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(preset == nil ? turn.providerLabel : vm.strings.presetsMode)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.55))
                    Spacer()
                    statusPill
                }

                if let u = turn.usage {
                    HStack(spacing: 6) {
                        Image(systemName: "number.circle")
                            .font(.system(size: 9.5))
                            .foregroundStyle(StudioStyle.tint)
                        Text("\(vm.strings.tokenUsageTitle): \(vm.strings.tokenInputShort) \(u.inputTokens.formatted()) · \(vm.strings.tokenOutputShort) \(u.outputTokens.formatted()) · \(vm.strings.tokenSessionLabel) \(u.totalTokens.formatted()) tok")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(Color.primary.opacity(0.62))
                    }
                }

                // 1. Intent Understanding & Diagnosis
                VStack(alignment: .leading, spacing: 4) {
                    Label(preset?.category == "imported"
                          ? (vm.language == .zhCN ? "预设转换" : "Preset conversion") : vm.strings.intentHeader,
                          systemImage: preset?.category == "imported" ? "camera.filters" : "brain.head.profile")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(StudioStyle.tint)
                    Text(preset?.description.text(for: vm.language) ?? turn.intentUnderstanding)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.primary.opacity(0.88))
                        .lineSpacing(3)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))

                if turn.status == .staged, let input = vm.reviewInput {
                    ReviewSummary(checks: vm.checks, input: input, zh: vm.language == .zhCN,
                        useStrength: { vm.updateTurnStrength(turnId: turn.id, strength: $0) },
                        refine: { vm.draftReview(turn, focus: $0) })
                        .disabled(vm.isGeneratingAI)
                } else if turn.status == .discarded, turn.plan.baseRevision == vm.inspect?.currentRevision {
                    Button(vm.language == .zhCN ? "重新预览此版" : "Revisit this version") {
                        vm.restoreProposal(turn)
                    }.disabled(vm.isGeneratingAI)
                }

                // 2. Style Knowledge Base Citations
                if turn.citations.contains(where: { !$0.sources.isEmpty }) {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(vm.strings.sourcesHeader, systemImage: "book.closed")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.primary.opacity(0.58))
                        ForEach(turn.citations) { cite in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cite.styleName.text(for: vm.language))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color.primary.opacity(0.88))
                                ForEach(cite.sources) { src in
                                    Text("· \(src.author) — \(src.title) (\(src.url))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .help("\(src.author) · \(src.title)\n\(src.url)")
                                }
                            }
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                }

                ReferenceAdviceList(directions: turn.directions, controls: vm.controls, language: vm.language)
                if turn.status != .advice {
                    // 3. Per-Action List with Rationale & Selective Checkbox
                    VStack(alignment: .leading, spacing: 6) {
                        Label(
                            "\(vm.strings.actionsHeader) (\(turn.enabledOperationIds.count)/\(turn.plan.operations.count))",
                            systemImage: "checklist"
                        )
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.75))

                        ForEach(turn.plan.operations) { op in
                            actionRow(op)
                        }
                    }
                }

                if turn.status != .discarded && turn.status != .advice {
                    HStack {
                        SaveLookButton(vm: vm, turn: turn)
                        #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                        if turn.id.hasPrefix("pair-") || turn.id.hasPrefix("tutorial-") || turn.id.hasPrefix("match-") {
                            Button(vm.language == .zhCN ? "AI 细化…" : "Refine with AI…", systemImage: "text.bubble") {
                                vm.prepareAIRefinement(turn)
                            }
                            .disabled(vm.isGeneratingAI || turn.enabledOperationIds.isEmpty)
                            .help(vm.language == .zhCN ? "将已选参数放入 Agent 输入框" : "Draft an Agent prompt with the selected values")
                        }
                        #endif
                    }
                    .controlSize(.small)
                }

            }
            .padding(13)
            .background(
                turn.status == .staged
                    ? StudioStyle.tint.opacity(0.08)
                    : Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14).stroke(
                    turn.status == .staged
                        ? StudioStyle.tint.opacity(0.34)
                        : Color.primary.opacity(0.06),
                    lineWidth: turn.status == .staged ? 1.0 : 0.6
                )
            )
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch turn.status {
        case .advice:
            Text(vm.language == .zhCN ? "仅供参考" : "Advice only")
                .font(.caption).foregroundStyle(.secondary)
        case .staged:
            Label(vm.language == .zhCN ? "实时预览中" : "Live Preview", systemImage: "eye")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(StudioStyle.tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(StudioStyle.tint.opacity(0.14), in: Capsule())
        case .applied(let rev):
            Label("\(vm.strings.appliedBadge) · Rev \(rev)", systemImage: "checkmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.10), in: Capsule())
        case .discarded:
            Label(vm.strings.discardedBadge, systemImage: "xmark")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private func actionRow(_ op: EditOperationPayload) -> some View {
        let isEnabled = turn.enabledOperationIds.contains(op.controlId)
        let spec = vm.controlSpec(for: op.controlId)
        let name = spec?.plainLabel.text(for: vm.language) ?? op.controlId
        let hint = turn.directions.first { $0.id == op.controlId && $0.previewed }
        let label = hint?.title(spec?.label.text(for: vm.language) ?? name, language: vm.language) ?? name
        let recipe = turn.appliedRecipe ?? vm.draftRecipe
        let live = ManualAdjustment.binding(for: op.controlId, recipe: .constant(recipe))?.wrappedValue
        let valText: String
        if turn.status != .discarded, isEnabled, turn.strength < 1, let live {
            valText = JSONValue.number(live).shortDisplay
        } else {
            valText = op.op == "reset" ? (vm.language == .zhCN ? "复原" : "Reset") : (op.value?.shortDisplay ?? "")
        }

        return HStack(alignment: .top, spacing: 8) {
            Button {
                vm.toggleOperation(turnId: turn.id, controlId: op.controlId)
            } label: {
                Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .foregroundStyle(isEnabled ? StudioStyle.tint : Color.primary.opacity(0.3))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityAddTraits(isEnabled ? .isSelected : [])
            .disabled(turn.status != .staged)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isEnabled ? Color.primary : Color.primary.opacity(0.4))
                    Text(valText)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isEnabled ? StudioStyle.tint : Color.primary.opacity(0.35))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                }
                if let reason = preset == nil ? op.reason : spec?.hint.text(for: vm.language), !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.primary.opacity(isEnabled ? 0.62 : 0.32))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if turn.appliedRecipe != nil, isEnabled, ManualAdjustment.target(for: op.controlId) != nil {
                Spacer(minLength: 0)
                Button(vm.language == .zhCN ? "手动微调" : "Fine-tune", systemImage: "slider.horizontal.3") {
                    vm.openManualControl(op.controlId)
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
                .help(vm.language == .zhCN ? "手动微调" : "Fine-tune")
                .disabled(!vm.canAdjust)
            }
        }
        .padding(.vertical, 3)
    }
}
