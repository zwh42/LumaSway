import SwiftUI

/// Enthusiast-friendly Basic Mode panel: Smart Diagnosis, Natural-Language AI, Visual Presets,
/// and 6 plain-language sliders with double-click reset.
public struct BasicPanelView: View {
    @Bindable var vm: EditorViewModel
    @State private var stagedStrengthDraft: Double = 1.0

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            diagnosisCard
            aiAssistantCard
            if let staged = vm.stagedProposal {
                stagedProposalCard(staged)
            }
            presetsSection
            essentialSlidersSection
        }
    }

    private var diagnosisCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(vm.strings.diagnosisTitle, systemImage: "sparkles.rectangle.stack")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(vm.strings.oneClickAutoFix, systemImage: "wand.and.stars") {
                    vm.runOneClickAutoEnhance()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }

            if let stats = vm.stats, !stats.diagnoses.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(stats.diagnoses) { item in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: item.severity == "high" ? "exclamationmark.triangle.fill" : "info.circle.fill")
                                .font(.caption)
                                .foregroundStyle(item.severity == "high" ? .orange : .secondary)
                                .padding(.top, 2)
                            Text(item.message.text(for: vm.language))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text(vm.strings.diagnosisHealthy)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.08), lineWidth: 0.5))
    }

    private var aiAssistantCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(vm.strings.aiSectionTitle, systemImage: "bubble.left.and.text.bubble.right")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Picker(vm.strings.providerLabel, selection: $vm.selectedProviderId) {
                    ForEach(vm.providers) { provider in
                        Text(provider.displayName.text(for: vm.language))
                            .tag(provider.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 150)
            }

            TextField(vm.strings.aiPromptPlaceholder, text: $vm.aiPrompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.callout)
                .lineLimit(2...4)
                .padding(8)
                .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.12), lineWidth: 0.5))

            // Quick plain-language intent chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(vm.strings.aiQuickChips, id: \.self) { chip in
                        Button(chip) {
                            vm.aiPrompt = chip
                            vm.requestAiProposal()
                        }
                        .font(.caption2)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }

            HStack {
                if vm.selectedProviderId != "mock" {
                    Toggle(vm.strings.aiSendPreviewToggle, isOn: $vm.aiSendPreview)
                        .toggleStyle(.checkbox)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(vm.language == .zhCN ? "离线演练 · 零网络请求" : "Offline demo · zero network")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    vm.requestAiProposal()
                } label: {
                    if vm.isGeneratingAI {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(vm.strings.aiGenerate)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(vm.aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isGeneratingAI)
            }
        }
        .padding(12)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.08), lineWidth: 0.5))
    }

    private func stagedProposalCard(_ staged: StagedProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(staged.title, systemImage: "checkmark.seal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Text(staged.providerLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(staged.summary)
                .font(.caption)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(vm.strings.strengthLabel)
                        .font(.caption.weight(.medium))
                    Spacer()
                    Text("\(Int(staged.strength * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $stagedStrengthDraft, in: 0...1)
                    .tint(.orange)
                    .onChange(of: stagedStrengthDraft) {
                        vm.updateStagedStrength(stagedStrengthDraft)
                    }
                    .onAppear {
                        stagedStrengthDraft = staged.strength
                    }
                    .onChange(of: staged.plan.requestId) {
                        stagedStrengthDraft = staged.strength
                    }
            }

            if !staged.changes.isEmpty {
                Text(
                    staged.changes
                        .compactMap { vm.controlSpec(for: $0.id)?.plainLabel.text(for: vm.language) ?? $0.id }
                        .joined(separator: " · ")
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack {
                Button(vm.strings.discardChanges, role: .cancel) {
                    vm.discardStagedProposal()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(vm.strings.applyChanges) {
                    vm.applyStagedProposal()
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.45), lineWidth: 1))
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(vm.strings.presetsTitle)
                .font(.subheadline.weight(.semibold))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(vm.presets) { preset in
                    Button {
                        vm.stagePreset(preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.name.text(for: vm.language))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(preset.description.text(for: vm.language))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.08), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var essentialSlidersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(vm.strings.basicSlidersTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(vm.strings.resetControlHint)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            PlainSliderRow(
                spec: vm.controlSpec(for: "light.exposure"),
                language: vm.language,
                usePlainLabel: true,
                value: $vm.draftRecipe.lightExposure,
                range: -5...5,
                format: "%+.2f EV",
                onLiveChange: { vm.scheduleLiveRender() },
                onCommit: { vm.commitScalarChange(id: "light.exposure", value: $0) },
                onReset: { vm.resetControl(id: "light.exposure") }
            )

            PlainSliderRow(
                spec: vm.controlSpec(for: "light.contrast"),
                language: vm.language,
                usePlainLabel: true,
                value: $vm.draftRecipe.lightContrast,
                range: -100...100,
                format: "%+.0f",
                onLiveChange: { vm.scheduleLiveRender() },
                onCommit: { vm.commitScalarChange(id: "light.contrast", value: $0) },
                onReset: { vm.resetControl(id: "light.contrast") }
            )

            PlainSliderRow(
                spec: vm.controlSpec(for: "light.highlights"),
                language: vm.language,
                usePlainLabel: true,
                value: $vm.draftRecipe.lightHighlights,
                range: -100...100,
                format: "%+.0f",
                onLiveChange: { vm.scheduleLiveRender() },
                onCommit: { vm.commitScalarChange(id: "light.highlights", value: $0) },
                onReset: { vm.resetControl(id: "light.highlights") }
            )

            PlainSliderRow(
                spec: vm.controlSpec(for: "light.shadows"),
                language: vm.language,
                usePlainLabel: true,
                value: $vm.draftRecipe.lightShadows,
                range: -100...100,
                format: "%+.0f",
                onLiveChange: { vm.scheduleLiveRender() },
                onCommit: { vm.commitScalarChange(id: "light.shadows", value: $0) },
                onReset: { vm.resetControl(id: "light.shadows") }
            )

            if vm.inspect?.isRaw != true {
                PlainSliderRow(
                    spec: vm.controlSpec(for: "color.warmth"),
                    language: vm.language,
                    usePlainLabel: true,
                    value: $vm.draftRecipe.colorWarmth,
                    range: -100...100,
                    format: "%+.0f",
                    onLiveChange: { vm.scheduleLiveRender() },
                    onCommit: { vm.commitScalarChange(id: "color.warmth", value: $0) },
                    onReset: { vm.resetControl(id: "color.warmth") }
                )
            }

            PlainSliderRow(
                spec: vm.controlSpec(for: "color.vibrance"),
                language: vm.language,
                usePlainLabel: true,
                value: $vm.draftRecipe.colorVibrance,
                range: -100...100,
                format: "%+.0f",
                onLiveChange: { vm.scheduleLiveRender() },
                onCommit: { vm.commitScalarChange(id: "color.vibrance", value: $0) },
                onReset: { vm.resetControl(id: "color.vibrance") }
            )
        }
    }
}

/// Shared accessible slider row displaying either plain-language enthusiast labels or pro labels.
public struct PlainSliderRow: View {
    let spec: ControlSpec?
    let language: AppLanguage
    let usePlainLabel: Bool
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String
    let onLiveChange: () -> Void
    let onCommit: (Double) -> Void
    let onReset: () -> Void

    public init(
        spec: ControlSpec?,
        language: AppLanguage,
        usePlainLabel: Bool,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: String,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping (Double) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.spec = spec
        self.language = language
        self.usePlainLabel = usePlainLabel
        self._value = value
        self.range = range
        self.format = format
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
        self.onReset = onReset
    }

    public var body: some View {
        let title = (usePlainLabel ? spec?.plainLabel : spec?.label)?.text(for: language) ?? (spec?.id ?? "")
        let hint = spec?.hint.text(for: language) ?? ""

        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .onTapGesture(count: 2) { onReset() }
                    .help(hint)
                Spacer()
                Text(String(format: format, value))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(abs(value) > 1e-4 ? .orange : .secondary)
            }

            Slider(
                value: $value,
                in: range,
                onEditingChanged: { editing in
                    if !editing {
                        onCommit(value)
                    }
                }
            )
            .controlSize(.small)
            .onChange(of: value) {
                onLiveChange()
            }
            .accessibilityLabel(title)

            if usePlainLabel, let low = spec?.lowLabel, let high = spec?.highLabel {
                HStack {
                    Text(low.text(for: language))
                    Spacer()
                    Text(high.text(for: language))
                }
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
            }
        }
    }
}
