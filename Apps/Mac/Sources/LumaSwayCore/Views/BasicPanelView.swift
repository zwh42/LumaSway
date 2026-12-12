import SwiftUI

extension Binding where Value == Double? {
    func withFallback(_ fallback: Double) -> Binding<Double> {
        Binding<Double>(get: { wrappedValue ?? fallback }, set: { wrappedValue = $0 })
    }
}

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
            Label(vm.language == .zhCN ? "原片诊断" : "Original diagnosis", systemImage: "stethoscope")
                .font(.headline)

            if let stats = vm.stats, !stats.diagnoses.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(stats.diagnoses) { item in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: item.severity == "high" ? "exclamationmark.triangle" : "info.circle")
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
        VStack(alignment: .leading, spacing: 5) {
            Label(vm.strings.sectionLight, systemImage: "sun.max")
                .font(.headline)
            ForEach(ManualAdjustment.light.prefix(4), id: \.self) { id in
                ManualSlider(vm: vm, id: id)
            }

            Divider().padding(.vertical, 6)
            Label(vm.strings.sectionColor, systemImage: "drop")
                .font(.headline)
            ManualSlider(vm: vm, id: vm.inspect?.isRaw == true ? "wb.kelvin" : "color.warmth")
            ManualSlider(vm: vm, id: "color.vibrance")
        }
    }
}
