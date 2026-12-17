import PhotosUI
import SwiftUI

struct MobileAnalysis: View {
    let model: EditorModel
    let language: AppLanguage
    @State private var edr = false
    @State private var page = 0
    @State private var result: SessionAnalyzeEnvelope?
    @State private var scope = BroadcastScopeKind.waveform
    @State private var photo: PhotosPickerItem?
    @State private var files = false
    @State private var reference: LearnLookInput?
    @State private var comparison: ReferenceCompareEnvelope?
    @State private var mode = RustSession.MatchMode.full
    @State private var strength = 1.0
    @State private var protect = true
    @State private var failure: String?
    @State private var working = false
    @State private var notes: [String] = []
    private var zh: Bool { language == .zhCN }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(zh ? "评片" : "Review", selection: $page) {
                Text(zh ? "构图" : "Layout").tag(0)
                Text(zh ? "色彩" : "Color").tag(1)
                Text(zh ? "示波器" : "Scopes").tag(2)
                Text(zh ? "对色" : "Match").tag(3)
            }.pickerStyle(.segmented)
            Text((zh ? "已保存版本" : "Saved revision") + " · r\(model.info.currentRevision)").foregroundStyle(.secondary)
            if let failure { Text(failure) }
            if page == 3 { match }
            else if let result {
                switch page {
                case 0: composition(result.analysis.composition)
                case 1: colors(result.analysis)
                default:
                    if let scopes = result.scopes { plots(scopes) }
                    if !model.embeddedPreview {
                        Button(zh ? "检查 HDR 高光" : "Inspect HDR highlights") { edr = true }
                            .sheet(isPresented: $edr) { HighlightSheet(model: model, language: language) }
                    }
                }
            } else if failure == nil { ProgressView() }
            if model.hasAnalysisPreview {
                Divider()
                ForEach(model.displayFrame.changes) { change in
                    Text(change.id + " · " + change.after.shortDisplay)
                }
                Button(zh ? "清除预览" : "Clear preview") { model.stageAnalysis([], label: "") }
            }
        }.font(.footnote)
        .task(id: model.info.currentRevision) {
            let session = model.session, recipe = model.info.recipe
            result = nil
            comparison = nil
            reference = nil
            do {
                let value = try await Task.detached { try session.analyze(recipe: recipe) }.value
                if !Task.isCancelled { result = value }
            } catch { failure = error.localizedDescription }
        }
        .onChange(of: photo) {
            guard let photo else { return }
            load { try await photo.loadTransferable(type: LearnLookInput.self) }
        }
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            load { try await LearnLookInput.load(result.get()) }
        }
    }

    @ViewBuilder private func composition(_ c: CompositionAnalysisData) -> some View {
        Text(String(format: zh ? "清晰度 %.2f · 噪声 %.3f · 对称性 %.2f" : "Sharpness %.2f · Noise %.3f · Symmetry %.2f",
                    c.sharpnessScore, c.noiseSigma, c.horizontalSymmetry)).monospacedDigit()
        if let angle = c.horizonAngleDegrees {
            Button(String(format: zh ? "拉直地平线 %+.1f°" : "Straighten horizon %+.1f°", -angle)) {
                model.stageAnalysis([.init(op: "set", id: "geometry.straighten", value: .number(max(-45, min(45, -Double(angle)))))],
                                 label: zh ? "地平线" : "Horizon")
            }.buttonStyle(.bordered)
        }
        if let layout = c.colorLayout {
            HStack {
                grid(c.brightnessGrid3x3.map(Double.init), zh ? "明度" : "Luma", .white)
                grid(layout.warmGrid, zh ? "暖色" : "Warm", .orange)
                grid(layout.coolGrid, zh ? "冷色" : "Cool", .cyan)
            }
            Text(String(format: zh ? "边缘亮区 %.1f%% · 内部亮区 %.1f%%" : "Bright border %.1f%% · Interior %.1f%%",
                        layout.borderBrightRatio * 100, layout.interiorBrightRatio * 100))
            ForEach(layout.accents.indices, id: \.self) { i in
                let a = layout.accents[i]
                if a.center.count == 2 {
                    HStack {
                        Circle().fill(Color(hue: Double(a.hueDegrees) / 360, saturation: 0.8, brightness: 0.9)).frame(width: 12)
                        Text(String(format: zh ? "点睛色 %.1f%% · 位置 %.0f%%, %.0f%%" : "Accent %.1f%% · At %.0f%%, %.0f%%",
                                    a.areaRatio * 100, a.center[0] * 100, a.center[1] * 100))
                    }
                }
            }
            ForEach(layout.advice, id: \.intent) { item in
                Divider()
                Text(item.intent == "documentary" ? (zh ? "纪实" : "Documentary") : (zh ? "极简" : "Minimal")).font(.headline)
                Text(item.edit.text(for: language))
                Text((zh ? "下次拍摄 · " : "Next shot · ") + item.nextShot.text(for: language)).foregroundStyle(.secondary)
                if let op = item.operation {
                    Button(zh ? "预览建议" : "Preview suggestion") {
                        model.stageAnalysis([op], label: item.edit.text(for: language))
                    }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func grid(_ values: [Double], _ label: String, _ tint: Color) -> some View {
        VStack {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: 3), spacing: 1) {
                ForEach(values.indices, id: \.self) { i in
                    tint.opacity(min(1, max(0, values[i]))).aspectRatio(1.3, contentMode: .fit)
                }
            }.background(.black).clipShape(.rect(cornerRadius: 6))
            Text(label)
        }
    }

    @ViewBuilder private func colors(_ a: PhotoAnalysisData) -> some View {
        Text(a.tonal.label.text(for: language)).font(.headline)
        Text(a.tonal.description.text(for: language))
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(a.tonal.zones.indices, id: \.self) { i in
                VStack {
                    Color.primary.frame(height: max(1, CGFloat(a.tonal.zones[i]) * 90))
                    Text("\(i)")
                }
            }
        }
        Text(a.harmony.label.text(for: language)).font(.headline)
        Text(a.harmony.description.text(for: language))
        ForEach(a.palette.indices, id: \.self) { i in
            let p = a.palette[i]
            if p.srgb.count == 3 {
                HStack {
                    Color(red: Double(p.srgb[0]), green: Double(p.srgb[1]), blue: Double(p.srgb[2])).frame(width: 45, height: 22)
                    Text(p.hex).monospaced().textSelection(.enabled)
                    if p.isAccent { Text(zh ? "点睛色" : "Accent") }
                    Spacer()
                    Text(p.weight.formatted(.percent.precision(.fractionLength(1))))
                }
            }
        }
        let tones = [a.zoneBias.shadows, a.zoneBias.midtones, a.zoneBias.highlights]
        ForEach(tones.indices, id: \.self) { i in
            if let t = tones[i] {
                LabeledContent((zh ? ["阴影","中间调","高光"] : ["Shadows","Midtones","Highlights"])[i],
                               value: t.castLabel.text(for: language) + " · " + t.hex)
            }
        }
        ForEach(a.radar) { axis in
            ProgressView(axis.label.text(for: language) + " · \(axis.value)", value: Double(axis.value), total: 100)
        }
        if let skin = a.skin { Text(skin.note.text(for: language)) }
    }

    @ViewBuilder private func plots(_ s: BroadcastScopesData) -> some View {
        Picker(zh ? "示波器" : "Scopes", selection: $scope) {
            Text(zh ? "亮度波形" : "Luma").tag(BroadcastScopeKind.waveform)
            Text("RGB").tag(BroadcastScopeKind.parade)
            Text(zh ? "矢量" : "Vector").tag(BroadcastScopeKind.vectorscope)
        }.pickerStyle(.segmented)
        let image: CGImage? = switch scope {
        case .waveform: ScopeImages.makeWaveformImage(b64: s.lumaWaveformB64, cols: Int(s.waveformCols),
                                                       bins: Int(s.waveformBins), tint: (255,255,255))
        case .parade: ScopeImages.makeParadeImage(scopes: s)
        case .vectorscope: ScopeImages.makeVectorscopeImage(b64: s.vectorscopeB64, size: Int(s.vectorscopeSize))
        }
        if let image {
            Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 180)
                .background(.black, in: .rect(cornerRadius: 10))
        }
    }

    @ViewBuilder private var match: some View {
        let zh = self.zh
        HStack {
            PhotosPicker(selection: $photo, matching: .images) { Label(zh ? "参考照片" : "Reference", systemImage: "photo") }
            Button { files = true } label: { Label(zh ? "文件" : "Files", systemImage: "folder") }
            if working { ProgressView() }
        }.buttonStyle(.bordered).disabled(working)
        if let reference, let comparison {
            Image(decorative: reference.image, scale: 1).resizable().scaledToFit().frame(height: 100)
            ForEach(comparison.diff.highlights.indices, id: \.self) { i in
                Text(comparison.diff.highlights[i].text(for: language))
            }
            ForEach(comparison.diff.zoneDeltas) { d in
                Text(d.zone + String(format: " · ΔE00 %.2f", d.deltaE2000))
            }
            Picker(zh ? "匹配" : "Match", selection: $mode) {
                Text(zh ? "色彩" : "Color").tag(RustSession.MatchMode.color)
                Text(zh ? "影调" : "Tone").tag(RustSession.MatchMode.tone)
                Text(zh ? "两者" : "Both").tag(RustSession.MatchMode.full)
            }.pickerStyle(.segmented).disabled(working)
            Toggle(zh ? "保护肤色" : "Protect skin tones", isOn: $protect).disabled(working)
            Text((zh ? "强度 " : "Strength ") + strength.formatted(.percent))
            Slider(value: $strength, in: 0.01...1).disabled(working)
            Button(zh ? "生成对色预览" : "Preview match") { preview(reference) }.buttonStyle(.bordered).disabled(working)
            ForEach(notes.indices, id: \.self) { i in Text(notes[i]) }
        }
    }

    private func load(_ read: @escaping @MainActor () async throws -> LearnLookInput?) {
        working = true
        failure = nil
        notes = []
        Task {
            defer { working = false; photo = nil }
            do {
                guard let input = try await read() else { throw LearnLookInput.Failure.unreadable }
                let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
                defer { try? FileManager.default.removeItem(at: file) }
                try await input.write(to: file)
                let session = model.session, recipe = model.info.recipe
                comparison = try await Task.detached { try session.compareReference(recipe: recipe, referenceURL: file, includeScopes: false) }.value
                reference = input
            } catch { failure = error.localizedDescription }
        }
    }

    private func preview(_ input: LearnLookInput) {
        let revision = model.info.currentRevision, session = model.session
        let mode = self.mode, protect = self.protect, strength = self.strength
        working = true
        failure = nil
        model.busy = true
        Task {
            defer { working = false; model.busy = false }
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                try await input.write(to: file)
                let look = try await Task.detached {
                    try session.matchLook(reference: file, mode: mode, strength: strength, protectSkin: protect, language: language)
                }.value
                guard model.info.currentRevision == revision, model.specialty == .analysis, model.mode == .adjust else { return }
                notes = [look.summary] + look.warnings
                model.busy = false
                model.stageAnalysis(look.operations, label: look.summary)
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct HighlightSheet: View {
    let model: EditorModel
    let language: AppLanguage
    @State private var frame: EDRFrame?
    @State private var message: String?
    var body: some View {
        VStack {
            if let frame {
                Image(decorative: frame.image, scale: 1).resizable().scaledToFit().allowedDynamicRange(.high)
                Text(String(format: "r%llu · %.2f × SDR", frame.revision, frame.peak))
            } else if let message { Text(message) } else { ProgressView() }
        }.presentationDragIndicator(.visible).task {
            do { frame = try await EDRInspection.shared.render(session: model.session, revision: model.info.currentRevision) }
            catch HDRGainMap.Failure.noHeadroom {
                message = language.text("No highlights above SDR white.", "没有超出 SDR 白点的高光。")
            } catch { message = error.localizedDescription }
        }
    }
}
