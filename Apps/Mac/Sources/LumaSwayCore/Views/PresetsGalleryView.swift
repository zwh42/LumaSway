import SwiftUI

/// 16-Style Photography Grading Knowledge Base Gallery with categories, mood swatches,
/// explicit source attribution, live preview, and 1-click "Adapt with AI".
public struct PresetsGalleryView: View {
    @Bindable var vm: EditorViewModel
    @State private var selectedCategory: String = "all"

    private let categories = ["all", "film", "cinematic", "japanese", "landscape", "monochrome"]

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var filteredPresets: [SmartPreset] {
        if selectedCategory == "all" {
            return vm.presets
        }
        return vm.presets.filter { $0.category == selectedCategory }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(categories, id: \.self) { cat in
                        Button(vm.strings.categoryLabel(cat)) {
                            selectedCategory = cat
                        }
                        .font(.system(size: 11.5, weight: selectedCategory == cat ? .semibold : .regular))
                        .foregroundStyle(selectedCategory == cat ? StudioStyle.tint : Color.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            selectedCategory == cat
                                ? StudioStyle.tint.opacity(0.20)
                                : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(spacing: 10) {
                ForEach(filteredPresets) { preset in
                    presetCard(preset)
                }
            }
        }
    }

    private func presetCard(_ preset: SmartPreset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(categorySwatch(preset.category))
                    .frame(width: 9, height: 9)

                Text(preset.name.text(for: vm.language))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.primary)

                Spacer()

                Text("\(preset.operations.count) ops")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(Color.primary.opacity(0.4))
            }

            Text(preset.description.text(for: vm.language))
                .font(.system(size: 11.5))
                .foregroundStyle(Color.primary.opacity(0.65))
                .lineSpacing(2)

            if let firstSource = preset.sources.first {
                Text(
                    vm.language == .zhCN
                        ? "参考来源：\(firstSource.author) · \(firstSource.title)"
                        : "Source: \(firstSource.author) · \(firstSource.title)"
                )
                .font(.system(size: 10))
                .foregroundStyle(Color.primary.opacity(0.38))
                .lineLimit(1)
            }

            HStack(spacing: 8) {
                Button(vm.strings.previewStyle, systemImage: "eye") {
                    vm.stagePresetIntoAgent(preset)
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(vm.strings.askAgentToAdapt, systemImage: "sparkles") {
                    vm.askAgentToAdaptPreset(preset)
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.borderedProminent)
                .tint(StudioStyle.tint)
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 0.6))
    }

    private func categorySwatch(_ cat: String) -> Color {
        switch cat {
        case "film": Color(red: 0.94, green: 0.68, blue: 0.34)
        case "cinematic": Color(red: 0.22, green: 0.72, blue: 0.78)
        case "japanese": Color(red: 0.56, green: 0.80, blue: 0.96)
        case "landscape": Color(red: 0.36, green: 0.76, blue: 0.48)
        default: Color.white.opacity(0.75)
        }
    }
}
