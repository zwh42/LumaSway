import SwiftUI

struct PhotoFrameControls: View {
    @Bindable var vm: EditorViewModel
    private var zh: Bool { vm.language == .zhCN }
    private var frame: PhotoFrame { vm.draftRecipe.framing }

    var body: some View {
        let labels = [zh ? "无" : "Off", zh ? "等宽" : "Even", "1:1", "4:5", "5:4", "9:16", "2:1", "16:9"]
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(zh ? "相框" : "Frame", systemImage: "rectangle.inset.filled")
                Spacer()
                Button {
                    vm.resetControls(["frame.style", "frame.inset", "frame.tone"],
                                     summary: zh ? "重置相框" : "Reset frame")
                } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain).disabled(vm.draftRecipe.frame == nil)
                .help(zh ? "重置相框" : "Reset frame")
                .accessibilityLabel(zh ? "重置相框" : "Reset frame")
            }
            .font(.callout.weight(.medium))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                ForEach(labels.indices, id: \.self) { index in
                    let active = index == frame.style
                    Button {
                        guard !active else { return }
                        vm.chooseFrame(index, label: labels[index])
                    } label: {
                        Text(labels[index]).font(.caption.monospacedDigit())
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundStyle(active ? Color(nsColor: .windowBackgroundColor) : Color.primary)
                            .background(active ? Color.primary : Color.primary.opacity(0.07),
                                        in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }.id("frame.style")
            if frame.style != 0 {
                ManualSlider(vm: vm, id: "frame.inset")
                ManualSlider(vm: vm, id: "frame.tone")
                Text(zh ? "保留完整画面，长边不变。" : "Fits the entire photo within the same long edge.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(!vm.canAdjust)
    }
}
