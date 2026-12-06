import SwiftUI

/// Enthusiast-friendly Basic Mode tab with Zen elevated Smart Diagnosis and 7 tactile plain-language sliders.
public struct BasicPanelView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            diagnosisCard
            essentialSlidersCard
        }
    }

    private var diagnosisCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(vm.strings.diagnosisTitle, systemImage: "sparkles.rectangle.stack")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button(vm.strings.oneClickAutoFix, systemImage: "wand.and.stars") {
                    vm.runOneClickAutoEnhance()
                }
                .font(.system(size: 11.5, weight: .semibold))
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
                .controlSize(.small)
            }

            if let stats = vm.stats, !stats.diagnoses.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(stats.diagnoses) { item in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: item.severity == "high" ? "exclamationmark.triangle.fill" : "info.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(item.severity == "high" ? Color(red: 0.96, green: 0.68, blue: 0.28) : .white.opacity(0.5))
                                .padding(.top, 2)
                            Text(item.message.text(for: vm.language))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.74))
                                .lineSpacing(2)
                        }
                    }
                }
            } else {
                Text(vm.strings.diagnosisHealthy)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineSpacing(2)
            }
        }
        .padding(13)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
    }

    private var essentialSlidersCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(vm.strings.basicSlidersTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(vm.strings.resetControlHint)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.36))
            }

            basicSlider("light.exposure", value: $vm.draftRecipe.lightExposure, range: -5...5, fmt: "%+.2f EV", style: .centeredNeutral)
            basicSlider("light.contrast", value: $vm.draftRecipe.lightContrast, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.highlights", value: $vm.draftRecipe.lightHighlights, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.shadows", value: $vm.draftRecipe.lightShadows, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
            basicSlider("light.dehaze", value: $vm.draftRecipe.lightDehaze, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)

            if vm.inspect?.isRaw != true {
                basicSlider("color.warmth", value: $vm.draftRecipe.colorWarmth, range: -100...100, fmt: "%+.0f", style: .warmth)
            }

            basicSlider("color.vibrance", value: $vm.draftRecipe.colorVibrance, range: -100...100, fmt: "%+.0f", style: .centeredNeutral)
        }
        .padding(13)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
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
            title: spec?.plainLabel.text(for: vm.language) ?? id,
            hint: spec?.hint.text(for: vm.language) ?? "",
            lowLabel: spec?.lowLabel?.text(for: vm.language),
            highLabel: spec?.highLabel?.text(for: vm.language),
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
