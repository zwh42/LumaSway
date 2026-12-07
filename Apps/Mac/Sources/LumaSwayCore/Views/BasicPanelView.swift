import SwiftUI

/// Enthusiast-friendly Basic Mode tab with Zen elevated Smart Diagnosis and 7 tactile plain-language sliders.
public struct BasicPanelView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            essentialSlidersCard
            diagnosisCard
        }
    }

    private var diagnosisCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(vm.strings.diagnosisTitle, systemImage: "sparkles.rectangle.stack")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer()
                Button(vm.strings.oneClickAutoFix, systemImage: "wand.and.stars") {
                    vm.runOneClickAutoEnhance()
                }
                .font(.system(size: 11.5, weight: .semibold))
                .buttonStyle(.borderedProminent)
                .tint(StudioStyle.tint)
                .controlSize(.small)
            }

            if let stats = vm.stats, !stats.diagnoses.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(stats.diagnoses) { item in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: item.severity == "high" ? "exclamationmark.triangle.fill" : "info.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(item.severity == "high" ? StudioStyle.tint : Color.primary.opacity(0.5))
                                .padding(.top, 2)
                            Text(item.message.text(for: vm.language))
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.primary.opacity(0.74))
                                .lineSpacing(2)
                        }
                    }
                }
            } else {
                Text(vm.strings.diagnosisHealthy)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.primary.opacity(0.62))
                    .lineSpacing(2)
            }
        }
        .padding(13)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08), lineWidth: 0.6))
    }

    private var essentialSlidersCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(vm.strings.sectionLight, systemImage: "sun.max")
                .font(.headline)
            basicSlider("light.exposure", value: $vm.draftRecipe.lightExposure, range: -5...5, fmt: "%+.2f EV", style: .centeredNeutral)
            basicSlider("light.contrast", value: $vm.draftRecipe.lightContrast, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.highlights", value: $vm.draftRecipe.lightHighlights, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.shadows", value: $vm.draftRecipe.lightShadows, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.dehaze", value: $vm.draftRecipe.lightDehaze, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)

            Divider()
            Label(vm.strings.sectionColor, systemImage: "drop")
                .font(.headline)
            if vm.inspect?.isRaw != true {
                basicSlider("color.warmth", value: $vm.draftRecipe.colorWarmth, range: -100...100, fmt: "%+.0f", style: .warmth)
            }

            basicSlider("color.vibrance", value: $vm.draftRecipe.colorVibrance, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
        }
        .padding(.horizontal, 4)
    }

    private func basicSlider(
        _ id: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        fmt: String,
        style: SliderTrackStyle
    ) -> some View {
        let spec = vm.controlSpec(for: id)
        return PrecisionSliderRow(
            title: spec?.label.text(for: vm.language) ?? id,
            hint: [spec?.hint.text(for: vm.language), vm.strings.resetControlHint].compactMap { $0 }.joined(separator: " "),
            step: spec?.step,
            value: value,
            range: range,
            defaultValue: 0,
            format: fmt,
            trackStyle: style,
            onLiveChange: { vm.requestInteractiveRender() },
            onCommit: { vm.commitScalarChange(id: id, value: $0) },
            onReset: { vm.resetControl(id: id) }
        )
    }
}
