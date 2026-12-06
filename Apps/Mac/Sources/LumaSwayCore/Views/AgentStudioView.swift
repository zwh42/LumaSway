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
        .background(Color(red: 0.105, green: 0.107, blue: 0.12))
    }

    private var studioHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))

            VStack(alignment: .leading, spacing: 1) {
                Text(vm.strings.agentStudioTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(activeProviderBadge)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.48))
                    .lineLimit(1)
            }

            Spacer()

            Button(vm.strings.aiSettings, systemImage: "slider.horizontal.3") {
                vm.showSettingsSheet = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.65))
            .help(vm.strings.aiSettings)

            if !vm.agentTurns.isEmpty {
                Button(vm.strings.clearThread, systemImage: "trash") {
                    vm.clearAgentThread()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.55))
                .help(vm.strings.clearThread)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var activeProviderBadge: String {
        let pName = vm.providers.first(where: { $0.id == vm.selectedProviderId })?.displayName.text(for: vm.language) ?? vm.selectedProviderId
        if vm.selectedProviderId == "mock" {
            return vm.language == .zhCN ? "\(pName) · 离线零费用" : "\(pName) · Offline"
        }
        return vm.aiSendPreview
            ? "\(pName) · 1024px Vision"
            : "\(pName) · Histogram Only"
    }

    private var emptyPromptGuide: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(vm.strings.agentEmptyTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(vm.strings.agentEmptySubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineSpacing(3)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.07), lineWidth: 0.75))

            Text(vm.language == .zhCN ? "快速风格灵感（点击即生成完整推理与动作清单）" : "Quick Style Prompts")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.48))

            VStack(spacing: 7) {
                ForEach(vm.strings.aiQuickChips, id: \.self) { chip in
                    Button {
                        vm.aiPrompt = chip
                        vm.requestAiProposal()
                    } label: {
                        HStack {
                            Image(systemName: "wand.and.stars.inverse")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
                            Text(chip)
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.88))
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.35))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .disabled(!vm.hasProject || vm.isGeneratingAI)
                }
            }
        }
    }

    private var composerArea: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Picker(vm.strings.providerLabel, selection: $vm.selectedProviderId) {
                    ForEach(vm.providers) { p in
                        Text(p.displayName.text(for: vm.language)).tag(p.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Spacer()

                if vm.selectedProviderId != "mock" {
                    Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                }
            }

            TextField(vm.strings.aiPromptPlaceholder, text: $vm.aiPrompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .lineLimit(2...5)
                .padding(10)
                .background(Color.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.11), lineWidth: 0.75))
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
                .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
                .controlSize(.small)
                .disabled(!vm.hasProject || vm.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isGeneratingAI)
            }
        }
        .padding(14)
        .background(Color(red: 0.095, green: 0.097, blue: 0.11))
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
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.22, green: 0.22, blue: 0.25), in: RoundedRectangle(cornerRadius: 12))
            }

            // Agent Structured Reasoning Card
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(turn.providerLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    statusPill
                }

                // 1. Intent Understanding & Diagnosis
                VStack(alignment: .leading, spacing: 4) {
                    Label(vm.strings.intentHeader, systemImage: "brain.head.profile")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(red: 0.96, green: 0.70, blue: 0.30))
                    Text(turn.intentUnderstanding)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineSpacing(3)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))

                // 2. Style Knowledge Base Citations
                if !turn.citations.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Label(vm.strings.sourcesHeader, systemImage: "book.closed")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.58))
                        ForEach(turn.citations) { cite in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cite.styleName.text(for: vm.language))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.88))
                                ForEach(cite.sources) { src in
                                    Text("· \(src.author) — \(src.title) (\(src.url))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.white.opacity(0.48))
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                }

                // 3. Per-Action List with Rationale & Selective Checkbox
                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        "\(vm.strings.actionsHeader) (\(turn.enabledOperationIds.count)/\(turn.plan.operations.count))",
                        systemImage: "checklist"
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))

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
                        .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
                        .controlSize(.small)
                        .disabled(turn.enabledOperationIds.isEmpty)
                    }
                }
            }
            .padding(13)
            .background(
                turn.status == .staged
                    ? Color(red: 0.145, green: 0.14, blue: 0.15)
                    : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14).stroke(
                    turn.status == .staged
                        ? Color(red: 0.96, green: 0.66, blue: 0.26).opacity(0.55)
                        : Color.white.opacity(0.07),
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
                .foregroundStyle(Color(red: 0.98, green: 0.72, blue: 0.30))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.16), in: Capsule())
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
                .foregroundStyle(.white.opacity(0.4))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.06), in: Capsule())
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
                    .foregroundStyle(isEnabled ? Color(red: 0.96, green: 0.68, blue: 0.28) : .white.opacity(0.3))
            }
            .buttonStyle(.plain)
            .disabled(turn.status != .staged)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isEnabled ? .white : .white.opacity(0.4))
                    Text(valText)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isEnabled ? Color(red: 0.98, green: 0.72, blue: 0.34) : .white.opacity(0.35))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                }
                if let reason = op.reason, !reason.isEmpty {
                    Text(reason)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(isEnabled ? 0.62 : 0.32))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
