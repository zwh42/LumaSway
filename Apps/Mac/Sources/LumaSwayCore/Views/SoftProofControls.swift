import SwiftUI
import UniformTypeIdentifiers

struct SoftProofControls: View {
    @Binding var settings: SoftProofSettings
    let zh: Bool
    let canInspect: Bool
    let inspectEDR: () -> Void
    let reportError: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(zh ? "软打样" : "Soft proof", isOn: $settings.enabled)
                .toggleStyle(.switch)
                .font(.headline)
            Picker(zh ? "目标配置" : "Target profile", selection: $settings.target) {
                Text(zh ? "通用 CMYK" : "Generic CMYK").tag(SoftProofSettings.Target.cmyk)
                Text("Display P3").tag(SoftProofSettings.Target.displayP3)
                Text("sRGB").tag(SoftProofSettings.Target.srgb)
                if let custom = settings.custom {
                    Text(verbatim: custom.name).tag(SoftProofSettings.Target.custom)
                }
            }
            .onChange(of: settings.target) { settings.enabled = true }
            Button(zh ? "载入 ICC 或 ICM 文件…" : "Load ICC or ICM file…", action: openProfile)
            Divider()
            Picker(zh ? "转换意图" : "Rendering intent", selection: $settings.intent) {
                Text(zh ? "相对色度" : "Relative colorimetric").tag(SoftProofSettings.Intent.relative)
                Text(zh ? "感知" : "Perceptual").tag(SoftProofSettings.Intent.perceptual)
                Text(zh ? "绝对色度" : "Absolute colorimetric").tag(SoftProofSettings.Intent.absolute)
            }
            Toggle(zh ? "以洋红色标记超出色域的区域" : "Mark out-of-gamut pixels in magenta",
                   isOn: $settings.gamutWarning)
            Text(zh ? "仅模拟编辑后的 sRGB 预览。原片、取色、直方图和导出保持不变。"
                    : "Simulates the edited sRGB preview only. Original, samples, histogram and exports stay unchanged.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button(zh ? "检查已保存版本的 EDR 高光…" : "Inspect EDR highlights of saved edit…", action: inspectEDR)
                .disabled(!canInspect)
        }
        .controlSize(.small)
        .tint(StudioStyle.tint)
        .padding(16)
        .frame(width: 320)
    }

    private func openProfile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["icc", "icm"].compactMap { UTType(filenameExtension: $0) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= SoftProofSettings.Profile.maxBytes, let data = try? Data(contentsOf: url),
              let profile = SoftProofSettings.Profile(name: url.lastPathComponent, data: data) else {
            reportError(zh ? "请选择不超过 32 MiB 的有效 RGB、CMYK 或灰度 ICC 文件。"
                           : "Choose a valid RGB, CMYK or gray ICC file up to 32 MiB.")
            return
        }
        settings.custom = profile
        settings.target = .custom
        settings.enabled = true
    }
}
