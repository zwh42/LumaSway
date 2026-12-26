import SwiftUI
import UniformTypeIdentifiers

/// Serialize reference decoding across sheets. Discard cancelled work before starting a new batch.
private actor LookComparisonWorker {
    static let shared = LookComparisonWorker()

    func compare(_ session: RustSession, request: StyleRequest, urls: [URL], checkSeries: Bool) throws -> (StyleReview, [String: CGImage]) {
        try Task.checkCancellation()
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        var input = request
        if checkSeries { input.series = urls.map(\.path) }
        else { input.references = urls.map(\.path) }
        let report = try session.styleReview(input)
        var images: [String: CGImage] = [:]
        for item in report.candidates {
            try Task.checkCancellation()
            let recipe = try session.previewPlan(item.plan, strength: item.strength).recipe
            images[item.id] = try session.renderPreview(recipe: recipe, maxEdge: 512)
        }
        return (report, images)
    }
}

struct StyleReviewSheet: View {
    let session: RustSession
    let project: ProjectInspect
    let presets: [SmartPreset]
    let language: AppLanguage
    let initial: String?
    let preview: (SmartPreset, Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("lookReference.v1") private var profileData = Data()
    @AppStorage("lookRanks.v1") private var savedData = Data()
    @State private var ids: [String] = []
    @State private var note = ""
    @State private var search = ""
    @State private var picker = false
    @State private var importer = false
    @AppStorage("useLookReference.v1") private var active = true
    @State private var checkingSeries = false
    @State private var seriesResults: [String] = []
    @State private var report: StyleReview?
    @State private var images: [String: CGImage] = [:]
    @State private var errorText: String?
    @State private var busy = false
    @State private var job: Task<Void, Never>?
    @State private var details = false
    @State private var preferences = false
    @State private var didSave = false
    private var zh: Bool { language == .zhCN }
    private var archive: [LookPreference] {
        (try? JSONDecoder().decode([LookPreference].self, from: savedData)) ?? []
    }
    private func name(_ id: String) -> String { presets.first { $0.id == id }?.name.text(for: language) ?? id }
    private func percent(_ x: Double) -> String { x.formatted(.percent.precision(.fractionLength(1))) }
    private func number(_ x: Double?) -> String { x?.formatted(.number.precision(.fractionLength(3))) ?? "—" }

    private func message(_ code: String) -> String {
        switch code {
        case "brightScene": zh ? "画面偏亮，低调风格可能压暗过多" : "Bright scene for a low-key look"
        case "darkScene": zh ? "画面偏暗，高调风格可能放大噪点" : "Dark scene for a high-key look"
        case "extremeKey": zh ? "亮度偏离中间调" : "Unusually bright or dark"
        case "wideRange": zh ? "反差已大" : "High contrast already"
        case "narrowRange": zh ? "反差较小" : "Little contrast to soften"
        case "missingContrast": zh ? "原有冷暖对比较弱" : "Little warm–cool separation"
        case "littleColor": zh ? "原有色彩较少" : "Little original color"
        case "highColor": zh ? "已有较多高饱和区域" : "Vivid areas already present"
        case "balanced": zh ? "影调与彩度较均衡，减轻调整" : "Balanced light and color, lighter touch"
        case "highlights": zh ? "近白区域增多" : "More near-white pixels"
        case "shadows": zh ? "近黑区域增多" : "More near-black pixels"
        case "saturation": zh ? "高饱和区域增多" : "More saturated pixels"
        case "median": zh ? "中间亮度" : "Median light"
        case "spread": zh ? "反差" : "Contrast"
        case "chroma": zh ? "彩度" : "Chroma"
        case "warm": zh ? "暖区" : "Warm area"
        case "cool": zh ? "冷区" : "Cool area"
        default: code
        }
    }

    private func deviations(_ codes: [String]) -> String {
        if codes.isEmpty { return zh ? "在参考范围内" : "Within reference ranges" }
        return codes.map {
            message(String($0.prefix(while: { $0 != "." }))) + ($0.hasSuffix(".low") ? " ↓" : " ↑")
        }.joined(separator: " · ")
    }

    private func reload(references: [URL] = [], save: Bool = false, checkSeries: Bool = false) {
        job?.cancel()
        busy = true
        didSave = false
        errorText = nil
        let input = StyleRequest(presets: ids,
            profile: (references.isEmpty || checkSeries) && active ? try? JSONDecoder().decode(StyleProfile.self, from: profileData) : nil,
            preference: save ? LookPreference(order: ids, reason: note) : nil)
        job = Task {
            do {
                let (result, frames) = try await LookComparisonWorker.shared.compare(session, request: input, urls: references, checkSeries: checkSeries)
                try Task.checkCancellation()
                guard result.matches(project) else {
                    throw BridgeError.rustError(zh ? "版本已变化，请重新打开。" : "Version changed. Reopen comparison.")
                }
                if checkSeries {
                    seriesResults = result.series.map { item in
                        references[item.index].lastPathComponent + " · " + deviations(item.outside)
                    }
                } else if !references.isEmpty, let profile = result.profile {
                    seriesResults = []
                    profileData = try JSONEncoder().encode(profile)
                    active = true
                }
                if let preference = result.preference {
                    savedData = try JSONEncoder().encode([preference] + archive)
                    didSave = true
                }
                report = result
                images = frames
            } catch {
                guard !Task.isCancelled else { return }
                if references.isEmpty { report = nil; images = [:] }
                if checkSeries && zh { errorText = "请选择最多 20 张可读取的成片。 " + error.localizedDescription }
                else { errorText = zh && !references.isEmpty ? "请选 8–20 张不同且可读取的参考图。原档案保留。 " + error.localizedDescription : error.localizedDescription }
            }
            busy = false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(zh ? "风格对比" : "Compare looks").font(.system(.title2, design: .serif).weight(.medium))
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button(zh ? "完成" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding()
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(zh ? "以已应用版本为准。先比较建议强度，再进入预览微调。" :
                            "Compare suggested strengths on the saved version. Fine-tune a look in preview.")
                        .font(.callout).foregroundStyle(.secondary)
                    if let errorText {
                        Text(errorText).font(.callout)
                        Button(zh ? "重试对比" : "Retry comparison") { reload() }
                    }
                    HStack {
                        Button(zh ? "选择风格" : "Choose looks", systemImage: "slider.horizontal.3") { picker = true }
                            .accessibilityIdentifier("look.chooseComparison")
                        Spacer()
                        Text("\(ids.count) / 4").monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let report, report.matches(project) {
                        let columns = Array(repeating: GridItem(.flexible(), alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                            ForEach(ids, id: \.self) { id in
                                if let item = report.candidates.first(where: { $0.id == id }) {
                                    card(item)
                                }
                            }
                        }
                        Divider()
                        DisclosureGroup(zh ? "亮度、色彩与局部细节" : "Light, color and local detail", isExpanded: $details) {
                            measurements(report)
                        }
                    }
                    referenceControls
                    Divider()
                    preferenceControls
                }
                .padding().disabled(busy)
            }
        }
        .tint(.primary)
        #if os(macOS)
        .frame(width: 650, height: 660)
        #endif
        .onAppear {
            guard ids.isEmpty else { return }
            let seed = [initial, "fuji-classic-chrome", "atlas-night-ferry"].compactMap { $0 }
            for id in seed where ids.count < 2 && !ids.contains(id) && presets.contains(where: { $0.id == id }) { ids.append(id) }
            reload()
        }
        .onChange(of: project.currentRevision) { reload() }
        .onChange(of: project.assetId) { dismiss() }
        .onDisappear { job?.cancel() }
        .sheet(isPresented: $picker) { catalog }
        .fileImporter(isPresented: $importer, allowedContentTypes: [.jpeg, .png, .tiff, .webP, .bmp],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): reload(references: urls, checkSeries: checkingSeries)
            case .failure(let error): errorText = error.localizedDescription
            }
        }
    }

    private func card(_ item: StyleReview.Candidate) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let frame = images[item.id] {
                Image(decorative: frame, scale: 1).resizable().scaledToFit()
                    .frame(maxWidth: .infinity).frame(height: 146).background(.black.opacity(0.06))
            }
            Text(name(item.id)).font(.headline)
            Text(item.reasons.isEmpty ? (zh ? "场景匹配" : "Scene fits") : item.reasons.map(message).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            if !item.risks.isEmpty {
                Label(item.risks.map(message).joined(separator: " · "), systemImage: "exclamationmark.triangle").font(.caption)
            }
            if let outside = item.outside { Text(deviations(outside)).font(.caption) }
            Button {
                guard let preset = presets.first(where: { $0.id == item.id }),
                      let report, report.matches(project) else { return }
                preview(preset, item.strength)
                dismiss()
            } label: {
                Text((zh ? "预览 " : "Preview ") + item.strength.formatted(.percent))
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("look.preview.\(item.id)")
        }
    }

    private var catalog: some View {
        VStack {
            HStack {
                Text(zh ? "选择 1–4 个风格" : "Choose 1–4 looks").font(.headline)
                Spacer()
                Button(zh ? "对比" : "Compare") { picker = false }.disabled(ids.isEmpty)
            }
            TextField(zh ? "搜索内置风格" : "Search built-in looks", text: $search).textFieldStyle(.roundedBorder)
            List {
                ForEach((report?.fits ?? presets.map { StyleReview.Fit(id: $0.id, cautions: []) }).filter {
                    search.isEmpty || name($0.id).localizedCaseInsensitiveContains(search)
                }) { fit in
                    let selected = ids.contains(fit.id)
                    Button {
                        if selected { ids.removeAll { $0 == fit.id } } else { ids.append(fit.id) }
                        note = ""
                    } label: {
                        HStack {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading) {
                                Text(name(fit.id))
                                Text(fit.cautions.isEmpty ? (zh ? "未发现明显冲突" : "No obvious conflict") :
                                        fit.cautions.map(message).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(!selected && ids.count >= 4)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }.padding()
        .interactiveDismissDisabled(ids.isEmpty)
        #if os(macOS)
        .frame(width: 460, height: 490)
        #endif
        .onDisappear { search = ""; reload() }
    }

    private func measurements(_ report: StyleReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(zh ? "最长边 512 像素的 sRGB 预览。细节值是局部明暗变化，噪声也会影响读数。— 表示缺测。"
                 : "512 px sRGB preview. Detail measures local variation, including noise. A dash means unavailable.")
            if let mask = report.mask {
                Text((zh ? "已用蒙版覆盖 " : "Active mask coverage ") + percent(mask.coverage))
                if let reason = mask.explanation(zh) { Text(reason) }
            } else {
                Text(zh ? "没有可对齐的整体蒙版，仅比较明暗区域。" : "No aligned look mask. Only tonal regions are compared.")
            }
            metrics(zh ? "当前版本" : "Current", report.before)
            ForEach(report.candidates) { item in metrics(name(item.id), item.after) }
        }.font(.caption).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
    }

    private func metrics(_ title: String, _ m: StyleReview.Measure) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).bold()
            Text(zh ? "中间亮度 \(percent(m.median)) · 反差 \(percent(m.spread)) · 彩度 \(number(m.chroma))" :
                    "Median \(percent(m.median)) · Contrast \(percent(m.spread)) · Chroma \(number(m.chroma))")
            Text(zh ? "冷区 \(percent(m.cool)) · 暖区 \(percent(m.warm)) · 近白 \(percent(m.white)) · 近黑 \(percent(m.black))" :
                    "Cool \(percent(m.cool)) · Warm \(percent(m.warm)) · Near white \(percent(m.white)) · Near black \(percent(m.black))")
            Text(zh ? "暗部 / 亮部细节  \(number(m.detail.shadows)) / \(number(m.detail.highlights))" :
                    "Shadow / highlight detail  \(number(m.detail.shadows)) / \(number(m.detail.highlights))")
            if m.detail.inside != nil || m.detail.outside != nil {
                Text((zh ? "选区内 / 外细节  " : "Inside / outside detail  ") + number(m.detail.inside) + " / " + number(m.detail.outside))
            }
        }
    }

    private var referenceControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(zh ? "参考组" : "Reference set").font(.headline)
            Text(zh ? "选 8–20 张光线相近的成片。仅在本机保留一组统计值，重新选择成功后替换。箭头表示低于或高于中间 50% 的范围。" :
                    "Choose 8–20 photos in similar light. Only statistics are kept locally. A new set replaces the previous one on success. Arrows mark values outside the middle 50%.")
                .font(.caption).foregroundStyle(.secondary)
            Button(zh ? "从文件选择参考图" : "Choose reference files", systemImage: "photo.stack") { checkingSeries = false; importer = true }
            if !profileData.isEmpty {
                Toggle(zh ? "对照本机参考组" : "Compare with local references", isOn: Binding(get: { active }, set: {
                    active = $0; reload()
                }))
                if let p = report?.profile, let outside = report?.outside {
                    Text((zh ? "当前版本 · \(p.count) 张参考图  " : "Current · \(p.count) references  ") + deviations(outside)).font(.callout)
                    Button(zh ? "检查组照（最多 20 张）" : "Check series (up to 20 files)", systemImage: "square.stack") {
                        checkingSeries = true
                        importer = true
                    }
                    ForEach(seriesResults.indices, id: \.self) { i in
                        Text(seriesResults[i]).font(.caption).textSelection(.enabled)
                    }
                    DisclosureGroup(zh ? "参考范围与中位数" : "Ranges and medians") {
                        band("median", p.median)
                        band("spread", p.spread)
                        band("chroma", p.chroma)
                        band("warm", p.warm)
                        band("cool", p.cool)
                    }.font(.caption)
                }
                Button(zh ? "删除参考组" : "Delete reference set", systemImage: "trash") {
                    profileData = Data(); seriesResults = []; reload()
                }
            }
        }
    }

    private func band(_ key: String, _ b: StyleProfile.Band) -> some View {
        LabeledContent(message(key), value: "\(number(b.p25)) – \(number(b.p75))  (\(number(b.p50)))")
            .monospacedDigit()
    }

    private var preferenceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(zh ? "偏好排序" : "Your ranking").font(.headline)
            if ids.count > 1 {
                Text(zh ? "将最喜欢的风格上移至第一位。仅在本机保存顺序和理由，不会自动套用。" :
                        "Move your favorite to the top. Only the order and note are saved locally. No automatic edits.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(ids, id: \.self) { id in
                    let i = ids.firstIndex(of: id) ?? 0
                    HStack {
                        Text("\(i + 1). \(name(id))")
                        Spacer()
                        if i > 0 {
                            Button(zh ? "上移" : "Move up", systemImage: "arrow.up") {
                                ids.swapAt(i, i - 1); didSave = false
                            }.accessibilityLabel((zh ? "上移 " : "Move up ") + name(id))
                        }
                    }
                }
                TextField(zh ? "喜欢的理由（可选）" : "Why this look? (optional)", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder).onChange(of: note) { didSave = false }
                Button(didSave ? (zh ? "已保存" : "Saved") : (zh ? "保存排序" : "Save ranking")) { reload(save: true) }
                    .disabled(didSave || report == nil || note.unicodeScalars.count > 500)
                if note.unicodeScalars.count > 500 { Text(zh ? "请缩短到 500 字以内。" : "Limit notes to 500 characters.") }
            } else {
                Text(zh ? "选择至少两种风格即可排序。" : "Select at least two looks to rank them.").font(.caption)
            }
            let saved = archive
            if !saved.isEmpty {
                DisclosureGroup(zh ? "已存排序（\(saved.count)）" : "Saved rankings (\(saved.count))", isExpanded: $preferences) {
                    ForEach(saved.indices, id: \.self) { index in
                        let item = saved[index]
                        VStack(alignment: .leading) {
                            Text(item.order.map(name).joined(separator: " › ")).bold()
                            if !item.reason.isEmpty { Text(item.reason) }
                            HStack {
                                Button(zh ? "重新比较" : "Compare again") {
                                    ids = item.order; note = item.reason; reload()
                                }
                                Spacer()
                                Button(zh ? "删除" : "Delete", systemImage: "trash") {
                                    var updated = saved
                                    updated.remove(at: index)
                                    if let data = try? JSONEncoder().encode(updated) { savedData = data; didSave = false }
                                }
                            }
                        }.padding(.vertical, 6)
                    }
                }
            }
        }
    }
}
