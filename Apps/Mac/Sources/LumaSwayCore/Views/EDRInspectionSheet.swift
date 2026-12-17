import SwiftUI

struct EDRDisplay: Equatable {
    let available: CGFloat
    let potential: CGFloat
    var supported: Bool { potential > 1 }
}

/// Measure the sheet's own screen, including after a move to another display.
/// EDR headroom can change after an HDR surface appears or brightness changes.
private struct ScreenProbe: NSViewRepresentable {
    @Binding var display: EDRDisplay?

    final class Probe: NSView {
        var receive: ((EDRDisplay) -> Void)?
        private var monitor: Task<Void, Never>?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            monitor?.cancel()
            guard window != nil else { return }
            monitor = Task { [weak self] in
                while !Task.isCancelled, self?.window != nil {
                    // During initial attachment a sheet may not have a screen yet.
                    if let screen = self?.window?.screen {
                        self?.receive?(EDRDisplay(available: screen.maximumExtendedDynamicRangeColorComponentValue,
                                                  potential: screen.maximumPotentialExtendedDynamicRangeColorComponentValue))
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {
        view.receive = { if display != $0 { display = $0 } }
    }
}

struct EDRInspectionSheet: View {
    let vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var display: EDRDisplay?
    @State private var frame: EDRFrame?
    @State private var showSDR = false
    @State private var failure: String?
    private var zh: Bool { vm.language == .zhCN }
    private var revision: UInt64? {
        guard display?.supported == true else { return nil }
        return vm.inspect?.currentRevision
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(zh ? "EDR 高光检查" : "EDR highlight inspection").font(.headline)
                Spacer()
                if frame != nil {
                    Picker(zh ? "动态范围" : "Dynamic range", selection: $showSDR) {
                        Text(zh ? "SDR 底图" : "SDR base").tag(true)
                        Text(zh ? "EDR 高光" : "EDR highlights").tag(false)
                    }.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Button(zh ? "完成" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let display, !display.supported {
                ContentUnavailableView(zh ? "当前屏幕不支持 EDR" : "This display does not support EDR",
                                       systemImage: "display",
                                       description: Text(zh ? "将窗口移到支持 HDR 的屏幕后再查看。"
                                                            : "Move this window to an HDR-capable display."))
            } else if let failure {
                ContentUnavailableView(failure, systemImage: "exclamationmark.triangle")
            } else if let frame, let display, frame.revision == revision {
                Image(decorative: showSDR ? frame.base : frame.image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .allowedDynamicRange(showSDR ? .standard : .high)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                Text(String(format: zh ? "版本 %llu  ·  EDR 通道峰值 %.2f×  ·  当前屏幕余量 %.2f×"
                                       : "Rev %llu  ·  EDR channel peak %.2f×  ·  Display headroom %.2f×",
                            frame.revision, frame.peak, Double(display.available)))
                    .monospacedDigit()
                if display.available <= 1 {
                    Text(zh ? "当前没有额外亮度余量，屏幕暂时只能显示标准动态范围。"
                            : "No extra brightness is available. The display is currently limited to SDR.")
                }
            } else {
                ProgressView(zh ? "正在准备线性预览…" : "Preparing linear preview…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(zh ? "使用同一已保存版本的 Display P3 底图与线性高光预览，最长边 1440 像素。1× 为参考白。"
                    : "Display P3 base and linear preview of the saved edit, up to 1440 px. Reference white is 1×.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(minWidth: 480, idealWidth: 760, minHeight: 330, idealHeight: 520)
        .background(ScreenProbe(display: $display))
        .task(id: revision) {
            frame = nil
            failure = nil
            guard let revision else { return }
            do {
                let result = try await vm.edrPreview(revision: revision)
                if !Task.isCancelled { frame = result }
            } catch {
                guard !Task.isCancelled else { return }
                if case HDRGainMap.Failure.noHeadroom = error {
                    failure = zh ? "预览中没有超过参考白的高光。" : "No highlights exceed reference white in this preview."
                } else {
                    failure = zh ? "无法生成 EDR 预览。请检查项目并重试。" : "EDR preview failed. Check the project and retry."
                }
            }
        }
    }
}
