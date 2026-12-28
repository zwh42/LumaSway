import SwiftUI
import UniformTypeIdentifiers
import ImageIO

enum LessonMode: CaseIterable, Identifiable {
    case match, pair, tutorial
    var id: Self { self }
    var symbol: String {
        switch self {
        case .match: "photo"
        case .pair: "photo.on.rectangle.angled"
        case .tutorial: "text.alignleft"
        }
    }
    func title(_ zh: Bool) -> String {
        switch self {
        case .match: zh ? "参考成片" : "Reference"
        case .pair: zh ? "修前修后" : "Before & After"
        case .tutorial: zh ? "文字教程" : "Tutorial"
        }
    }
}

struct LearnLookSheet: View {
    @Bindable var vm: EditorViewModel
    @State var mode: LessonMode
    @State private var before: URL?
    @State private var after: URL?
    @State private var reference: URL?
    @State private var matchMode: RustSession.MatchMode = .full
    @State private var protectSkin = false
    @State private var text = ""
    @State private var problem: String?
    @State private var vision = false
    @State var instruction = ""
    private var useVision: Bool {
        #if LUMASWAY_LOCAL_ADVISOR_ONLY
        false
        #else
        vision && vm.canSendPhoto && mode != .tutorial
        #endif
    }
    @Environment(\.dismiss) private var dismiss
    private var zh: Bool { vm.language == .zhCN }
    private var cleanText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var input: EditorViewModel.Lesson? {
        switch mode {
        case .match:
            guard let reference else { return nil }
            return .match(reference: reference, mode: matchMode, protectSkin: protectSkin)
        case .pair:
            guard let before, let after else { return nil }
            return .pair(before: before, after: after)
        case .tutorial:
            return cleanText.isEmpty ? nil : .tutorial(cleanText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                AgentRobotIcon(size: 22)
                Text(zh ? "拆解调色" : "Learn a look").font(.title3.weight(.semibold))
                Spacer()
                Picker(zh ? "来源" : "Source", selection: $mode) {
                    ForEach(LessonMode.allCases) { kind in Text(kind.title(zh)).tag(kind) }
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            if mode != .tutorial && vm.canSendPhoto {
                Picker(zh ? "处理方式" : "Process with", selection: $vision) {
                    Text(zh ? "本机拆解" : "On Mac").tag(false)
                    Text(zh ? "视觉模型" : "Vision model").tag(true)
                }.pickerStyle(.segmented)
            }
            #endif
            if mode == .match {
                matchSettings
            } else if mode == .pair {
                Text(zh ? "选择同一构图的两张照片，估算全局调色。裁剪、修饰或局部蒙版可能影响结果。"
                        : "Use two aligned versions of one photo. Cropping, retouching and local masks can affect the estimated global adjustments.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    ReferenceSlot(title: zh ? "修前" : "Before", url: $before, zh: zh)
                    Button(zh ? "交换照片" : "Swap photos", systemImage: "arrow.left.arrow.right") {
                        (before, after) = (after, before)
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .help(zh ? "交换照片" : "Swap photos")
                    ReferenceSlot(title: zh ? "修后" : "After", url: $after, zh: zh)
                }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if !useVision {
                    Text(zh ? "两张参考图仅在本机处理。" : "Both references stay on this Mac.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                #endif
            } else {
                Text(zh ? "粘贴教程，每项用逗号或换行分隔。本机可识别数值和常用调色用语。"
                        : "Paste a tutorial with commas or line breaks between edits. Local parsing supports values and common editing terms.")
                    .fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $text)
                    .font(.body).scrollContentBackground(.hidden)
                    .padding(8).frame(height: 144)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.22)))
                    .accessibilityLabel(mode.title(zh))
                HStack {
                    Button(zh ? "填入示例" : "Try example") {
                        text = zh ? "曝光 +0.35，高光 -30，提亮阴影，整体偏暖，橙色饱和度 -10，清晰度 +8"
                                  : "Exposure +0.35, Highlights -30, lift shadows, warmer, Orange Saturation -10, Clarity +8"
                    }.buttonStyle(.borderless).foregroundStyle(.primary).disabled(!cleanText.isEmpty)
                    Spacer()
                    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                    Text(zh ? "复杂描述可放入 Agent 输入框，确认后发送。" : "Review complex instructions in Agent before sending.")
                        .font(.callout).foregroundStyle(.secondary)
                    #endif
                }
            }
            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            if useVision {
                let target = vm.currentConnection
                TextField(zh ? "补充要求（可选），如保留肤色" : "Optional instructions, e.g. preserve skin tones", text: $instruction)
                VStack(alignment: .leading, spacing: 4) {
                    Label(target.model, systemImage: StudioStyle.modelSymbol).font(.headline)
                    Text(target.endpoint).textSelection(.enabled).lineLimit(3).truncationMode(.middle)
                    Text(mode == .pair
                         ? (zh ? "发送当前照片、修前和修后图的预览，以及本机估算的参数。"
                               : "Send previews of the current, before and after photos with locally estimated settings.")
                         : (zh ? "发送当前照片和参考成片的预览。" : "Send previews of the current photo and finished reference."))
                    Text(zh ? "JPEG 长边最多 1024 像素，移除元数据。附上要求、当前配方和画面统计。仅生成可逐项调整的方案。"
                            : "JPEGs up to 1024 px without metadata, plus instructions, current settings and photo statistics. Review each suggested adjustment before applying.")
                }
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if mode != .tutorial && !vm.canSendPhoto {
                Text(zh ? "选择已确认支持图片输入的模型后，可用视觉模型拆解。"
                        : "Choose a model with verified image input to use vision here.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            #endif
            if let problem {
                Text(problem).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Divider()
            HStack(spacing: 10) {
                if vm.readingLook { ProgressView().controlSize(.small) }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if mode == .tutorial {
                    Button(zh ? "交给 AI 解读…" : "Interpret with AI…") {
                        let instruction = zh
                            ? "从以下教程中提取调色动作，保留明确给出的数值，为其余描述估算可手调的参数。请说明未能还原的步骤。"
                            : "Extract editable adjustments from this tutorial. Keep explicit values and estimate the rest. Explain any unsupported steps."
                        vm.prepareAIDraft(instruction + "\n" + cleanText)
                        dismiss()
                    }
                    .disabled(cleanText.isEmpty || cleanText.utf8.count > 16384 || cleanText.utf8.contains(0))
                }
                #endif
                Spacer()
                Button(zh ? "取消" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if !useVision {
                    Button(zh ? "本机拆解并预览" : "Preview on Mac") { preview() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(input == nil)
                }
                #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                if useVision {
                    let count = mode == .pair ? 3 : 2
                    Button(zh ? "发送 \(count) 张预览" : "Send \(count) previews") {
                        guard let finished = mode == .pair ? after : reference else { return }
                        let request = mode == .pair
                            ? (zh ? "把修前到修后的调色变化拆成动作，适配当前照片。" : "Adapt the before-to-after edits to my current photo as individual adjustments.")
                            : (zh ? "参考成片的风格，为当前照片逐项调色。" : "Match the finished reference with individual edits to my current photo.")
                        vm.requestReferenceProposal(after: finished, before: mode == .pair ? before : nil,
                                                    prompt: request + "\n" + instruction)
                        dismiss()
                    }
                    .buttonStyle(StudioActionStyle())
                    .disabled(input == nil || vm.isGeneratingAI || !vm.canAdjust)
                    .accessibilityIdentifier("agent.reference.send")
                }
                #endif
            }
        }
        .padding(22).frame(width: 544, alignment: .leading)
        .disabled(vm.readingLook)
        .interactiveDismissDisabled(vm.readingLook)
        .onAppear {
            if let url = vm.referencePhotoURL, ReferenceSlot.formats.contains(url.pathExtension.lowercased()) {
                reference = url
            }
        }
        .onChange(of: mode) { problem = nil }
        .onChange(of: before) { problem = nil }
        .onChange(of: after) { problem = nil }
        .onChange(of: reference) { problem = nil }
        .onChange(of: matchMode) { problem = nil }
        .onChange(of: protectSkin) { problem = nil }
        .onChange(of: text) { problem = nil }
    }

    @ViewBuilder private var matchSettings: some View {
        Text(zh ? "选择一张修好的照片，可来自不同场景。预览时可调整强度或逐项关闭。"
                : "Choose a finished photo from any scene. Adjust strength or disable individual edits in preview.")
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(zh ? "当前照片" : "Current photo").font(.headline)
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.045))
                    if let image = vm.canvas.renderedImage {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10)).frame(height: 150)
                Text(zh ? "保留构图" : "Composition preserved").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            ReferenceSlot(title: zh ? "参考图" : "Reference", url: $reference, zh: zh)
        }
        if !useVision {
            if vm.inspect?.isRaw == true {
                Button(zh ? "匹配机内直出并预览" : "Preview camera JPEG match", systemImage: "camera") {
                    preview(.camera(protectSkin: protectSkin))
                }
                .help(zh ? "读取当前 RAW 的内嵌 JPEG，离线估算明暗和色彩" : "Estimate tone and color offline from this RAW’s embedded JPEG")
            }
            Picker(zh ? "匹配" : "Match", selection: $matchMode) {
                Text(zh ? "色彩" : "Color").tag(RustSession.MatchMode.color)
                Text(zh ? "影调" : "Tone").tag(RustSession.MatchMode.tone)
                Text(zh ? "色彩和影调" : "Color and tone").tag(RustSession.MatchMode.full)
            }.pickerStyle(.segmented)
            Toggle(zh ? "减小近似肤色区域的偏色" : "Limit color shifts in skin-like tones", isOn: $protectSkin)
        }
    }

    private func preview(_ camera: EditorViewModel.Lesson? = nil) {
        guard let input = camera ?? input else { return }
        problem = nil
        Task {
            do {
                try await vm.learnPreset(input)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

private struct ReferenceSlot: View {
    let title: String
    @Binding var url: URL?
    let zh: Bool
    @State private var image: CGImage?
    @State private var targeted = false
    static let formats = ["jpg", "jpeg", "png", "tif", "tiff", "webp", "bmp", "qoi"]

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            Button {
                let picker = NSOpenPanel()
                picker.title = title
                picker.allowedContentTypes = Self.formats.compactMap { UTType(filenameExtension: $0) }
                if picker.runModal() == .OK { url = picker.url }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.045))
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        VStack(spacing: 7) {
                            Image(systemName: "photo.badge.plus").font(.title2)
                            Text(zh ? "选择或拖放照片" : "Choose or drop a photo").font(.callout)
                        }.foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(targeted ? StudioStyle.tint : Color.secondary.opacity(0.24)))
                .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity).frame(height: 150)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(url?.lastPathComponent ?? "")
            .dropDestination(for: URL.self) { urls, _ in
                guard let file = urls.first, file.isFileURL, Self.formats.contains(file.pathExtension.lowercased()) else { return false }
                url = file
                return true
            } isTargeted: { targeted = $0 }
            Text(url?.lastPathComponent ?? "JPEG · PNG · TIFF · WebP · BMP · QOI")
                .lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .task(id: url) {
            image = nil
            guard let url else { return }
            let result = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 500,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ] as CFDictionary)
            }.value
            if !Task.isCancelled { image = result }
        }
    }
}

struct SaveLookButton: View {
    @Bindable var vm: EditorViewModel
    let turn: AgentTurn
    @State private var naming = false
    @State private var name = ""
    private var zh: Bool { vm.language == .zhCN }
    private var title: String { zh ? "存为预设" : "Save Preset" }

    var body: some View {
        Button(title, systemImage: "bookmark") { name = ""; naming = true }
            .disabled(turn.enabledOperationIds.isEmpty)
            .help(title)
            .alert(title, isPresented: $naming) {
                TextField(zh ? "预设名称" : "Preset name", text: $name)
                Button(zh ? "取消" : "Cancel", role: .cancel) {}
                Button(zh ? "保存" : "Save") {
                    do { try vm.savePreset(turnID: turn.id, name: name) }
                    catch { vm.errorMessage = error.localizedDescription }
                }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 80)
            } message: {
                Text(zh ? "按当前强度保存已勾选的调色参数。照片、教程、构图、LUT 和蒙版均不会存入预设。"
                        : "Save selected color settings at this strength. Photos, tutorial text, geometry, LUTs and masks are excluded.")
            }
    }
}
