import SwiftUI

/// PNG can be either a Hald table or a coverage map. The photographer chooses
/// the interpretation before opening the file, even if its dimensions fit both.
struct LookImportsView: View {
    @Bindable var vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }
    private var currentMask: MaskRef? { vm.draftRecipe.lookMask }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                if vm.readingLook {
                    ProgressView().controlSize(.small)
                } else {
                    Text(zh ? "导入" : "Import").foregroundStyle(.secondary)
                }
                ForEach(LookFile.allCases) { kind in
                    let title = kind.title(zh)
                    Button { vm.chooseLook(kind) } label: {
                        Label(title, systemImage: kind.symbol)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .help(kind.help(zh))
                    .accessibilityLabel((zh ? "导入" : "Import ") + title)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .controlSize(.small)
            .disabled(!vm.canAdjust || vm.readingLook || vm.isGeneratingAI)

            VisionMaskView(vm: vm)
            if let masks = vm.inspect?.masks, !masks.isEmpty {
                maskPicker(masks).disabled(!vm.canAdjust)
            }
            if let id = vm.activeTurn?.citations.first?.styleId,
               let preset = vm.galleryPresets.first(where: { $0.id == id && $0.category == "imported" }) {
                Button { vm.showAgentStudio = true } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "info.circle")
                        Text(preset.description.text(for: vm.language))
                            .multilineTextAlignment(.leading)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                    }
                    .font(.callout)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(zh ? "查看转换详情与调整项" : "Review conversion details and edits")
            }
        }
    }

    private func maskPicker(_ masks: [MaskRecord]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StudioGlyph(name: AdjustmentIcon.symbol(for: "look.mask"))
                Picker(zh ? "调色蒙版" : "Adjustment mask", selection: Binding(
                    get: { currentMask?.sha256 ?? "" },
                    set: { vm.selectMask(sha256: $0.isEmpty ? nil : $0) }
                )) {
                    Text(zh ? "无蒙版" : "No mask").tag("")
                    ForEach(masks) { mask in
                        Text("\(mask.name) · \(mask.width)×\(mask.height)").tag(mask.sha256)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                if let mask = currentMask {
                    Toggle(zh ? "反相" : "Invert", isOn: Binding(
                        get: { mask.inverted },
                        set: { vm.selectMask(sha256: mask.sha256, inverted: $0) }
                    ))
                }
            }
            .controlSize(.small)
            if let mask = currentMask {
                Text(mask.inverted
                     ? (zh ? "黑色应用全部调色，白色保留原片。" : "Black applies all edits. White keeps the original.")
                     : (zh ? "白色应用全部调色，黑色保留原片。" : "White applies all edits. Black keeps the original."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
