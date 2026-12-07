import SwiftUI

/// Dedicated full-height left AI Colorist Studio panel.
/// Displays transparent reasoning for every turn:
/// 1) Intent Understanding & Photo Diagnosis
/// 2) Referenced Photography Knowledge Base Sources
/// 3) Per-Action List with Rationale and Individual Checkbox Toggles
/// 4) Interactive 0..100% Strength Dial + Apply / Discard.
public struct AgentStudioView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            studioHeader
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
        .background(StudioSurface())
    }

    private var studioHeader: some View {
        HStack(spacing: 9) {
            Image(systemName: "sparkles")
                .foregroundStyle(StudioStyle.tint)
            Text(vm.strings.agentStudioTitle).font(StudioStyle.heading)
            Spacer()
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
            Text(vm.strings.agentEmptyTitle).font(.headline)
            Text(vm.strings.agentEmptySubtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 10)

            ForEach(vm.strings.aiQuickChips, id: \.self) { chip in
                Button {
                    vm.aiPrompt = chip
                    vm.requestAiProposal()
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

            let selectedPreset = vm.providers.first(where: { $0.id == vm.selectedProviderId })
            if vm.selectedProviderId != "mock" && selectedPreset?.supportsVision != false {
                Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            TextField(vm.strings.aiPromptPlaceholder, text: $vm.aiPrompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .lineLimit(2...5)
                .padding(10)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.68), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.11), lineWidth: 0.75))
                .onSubmit {
                    vm.requestAiProposal()
                }

            HStack {
                Button(vm.strings.oneClickAutoFix, systemImage: "sparkle") {
                    vm.runOneClickAutoEnhance()
                }
                .font(.system(size: 11.5, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!vm.hasProject || vm.isGeneratingAI)

                Spacer()

                Button {
                    vm.requestAiProposal()
                } label: {
                    HStack(spacing: 5) {
                        if vm.isGeneratingAI {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                        }
                        Text(vm.strings.aiGenerate)
                    }
                    .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioStyle.tint)
                .controlSize(.small)
                .disabled(!vm.hasProject || vm.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isGeneratingAI)
            }

            AgentStatusLine(vm: vm)
        }
        .padding(14)
        .background(.thinMaterial)
    }

}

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
                    Text("\(vm.strings.tokenSessionLabel) \(vm.sessionTotalTokens.formatted()) tok")
                }
                .fixedSize()
                .buttonStyle(.borderless)
                .help(vm.strings.tokenUsageTitle)
                .popover(isPresented: $showUsage) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(vm.strings.tokenUsageTitle).font(.headline)
                        if let last = vm.lastTokenUsage {
                            Text("\(vm.strings.tokenLastLabel) · \(vm.strings.tokenInputShort) \(last.inputTokens) · \(vm.strings.tokenOutputShort) \(last.outputTokens)")
                        }
                        Text("\(vm.strings.tokenSessionLabel) · \(vm.strings.tokenInputShort) \(vm.sessionInputTokens) · \(vm.strings.tokenOutputShort) \(vm.sessionOutputTokens)")
                        Button(vm.strings.resetTokenUsageHelp) {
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

private struct AgentTurnCard: View {
    @Bindable var vm: EditorViewModel
    let turn: AgentTurn
    @State private var strengthDraft: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // User Prompt Bubble
            HStack {
                Spacer(minLength: 28)
                Text(turn.userPrompt)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(StudioStyle.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
            }

            // Agent Structured Reasoning Card
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(turn.providerLabel)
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
                    Label(vm.strings.intentHeader, systemImage: "brain.head.profile")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(StudioStyle.tint)
                    Text(turn.intentUnderstanding)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.primary.opacity(0.88))
                        .lineSpacing(3)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))

                // 2. Style Knowledge Base Citations
                if !turn.citations.isEmpty {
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
                                        .foregroundStyle(Color.primary.opacity(0.48))
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
                }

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

                // 4. Interactive Strength & Apply/Discard when Staged
                if turn.status == .staged {
                    Divider().overlay(Color.white.opacity(0.08))

                    PrecisionSliderRow(
                        title: vm.strings.strengthLabel,
                        value: $strengthDraft,
                        range: 0...1,
                        defaultValue: 1.0,
                        format: "%.0f%%",
                        trackStyle: .fillFromStart,
                        onLiveChange: { vm.updateTurnStrength(turnId: turn.id, strength: strengthDraft) },
                        onCommit: { vm.updateTurnStrength(turnId: turn.id, strength: $0) },
                        onReset: {
                            strengthDraft = 1.0
                            vm.updateTurnStrength(turnId: turn.id, strength: 1.0)
                        }
                    )

                    HStack(spacing: 8) {
                        Button(vm.strings.discardChanges, role: .cancel) {
                            vm.discardTurn(id: turn.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        Button(vm.strings.applyChanges, systemImage: "checkmark") {
                            vm.applyTurn(id: turn.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioStyle.tint)
                        .controlSize(.small)
                        .disabled(turn.enabledOperationIds.isEmpty)
                    }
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
        .onAppear {
            strengthDraft = turn.strength
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        switch turn.status {
        case .staged:
            Text(vm.language == .zhCN ? "实时预览中" : "Live Preview")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(StudioStyle.tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(StudioStyle.tint.opacity(0.14), in: Capsule())
        case .applied(let rev):
            Text("\(vm.strings.appliedBadge) · Rev \(rev)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.14), in: Capsule())
        case .discarded:
            Text(vm.strings.discardedBadge)
                .font(.system(size: 10))
                .foregroundStyle(Color.primary.opacity(0.4))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.06), in: Capsule())
        }
    }

    private func actionRow(_ op: EditOperationPayload) -> some View {
        let isEnabled = turn.enabledOperationIds.contains(op.controlId)
        let spec = vm.controlSpec(for: op.controlId)
        let label = spec?.plainLabel.text(for: vm.language) ?? op.controlId
        let valText = op.op == "reset" ? "Reset" : (op.value?.shortDisplay ?? "")

        return HStack(alignment: .top, spacing: 8) {
            Button {
                vm.toggleOperation(turnId: turn.id, controlId: op.controlId)
            } label: {
                Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(isEnabled ? StudioStyle.tint : Color.primary.opacity(0.3))
            }
            .buttonStyle(.plain)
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
                if let reason = op.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.primary.opacity(isEnabled ? 0.62 : 0.32))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
