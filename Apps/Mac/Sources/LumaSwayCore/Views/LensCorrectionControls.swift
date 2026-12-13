import SwiftUI

struct LensCorrectionControls: View {
    @Bindable var vm: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text(vm.language == .zhCN ? "镜头与透视" : "Lens & Perspective")
                .font(.headline)
            ManualSlider(vm: vm, id: "lens.distortion")
            ManualSlider(vm: vm, id: "lens.vignette")
            ManualSlider(vm: vm, id: "lens.vertical")
            ManualSlider(vm: vm, id: "lens.horizontal")
            Text(vm.language == .zhCN
                ? "按原片方向校正，画面自动缩放以避免黑边。"
                : "Uses the original orientation and zooms to avoid empty edges.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!vm.canAdjust)
    }
}
