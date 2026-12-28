import SwiftUI

struct ReviewRules: View {
    let items: [IngestPhotoItem]
    let language: AppLanguage
    let count: Int
    let tags: Set<String>
    @Binding var settings: ReviewSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(language.text("Target \(settings.options.limit)", "目标 \(settings.options.limit) 张"),
                            value: $settings.options.limit, in: 1...max(1, count))
                    Picker(language.text("Grouping", "分组"), selection: $settings.grouping) {
                        ForEach(GroupingPreset.selectableCases) { Text($0.title(language)).tag($0) }
                    }
                    ClockAlignmentButton(items: items, zh: language == .zhCN) { ids in
                        settings.clockAnchors = ids.isEmpty ? nil : ids
                    }
                    Picker(language.text("Per group", "每组上限"), selection: $settings.options.perGroup) {
                        Text(language.text("Unlimited", "不限")).tag(nil as Int?)
                        ForEach([1,2,3,5,10], id: \.self) { Text("\($0)").tag(Optional($0)) }
                    }
                    Picker(language.text("Detail area", "细节区域"), selection: $settings.options.cell) {
                        Text(language.text("Whole image", "全图")).tag(nil as Int?)
                        ForEach(0..<16, id: \.self) { i in
                            Text(language.text("Row \(i/4+1) · Column \(i%4+1)", "第 \(i/4+1) 行 · 第 \(i%4+1) 列")).tag(Optional(i))
                        }
                    }
                } footer: {
                    Text(language.text("Locks take priority. Matching frames may fall short of the target.",
                                       "优先保留锁定片。符合条件的照片可能少于目标张数。"))
                }
                Section(language.text("Require all tags", "同时符合以下条件")) {
                    Button(language.text("Clear filters", "清空筛选")) { settings.options.tags = [] }
                        .disabled(settings.options.tags.isEmpty)
                    ForEach(tags.union(settings.options.tags).sorted(), id: \.self) { key in
                        Toggle(ShootReport.label(key, zh: language == .zhCN), isOn: Binding(
                            get: { settings.options.tags.contains(key) },
                            set: { enabled in
                                settings.options.tags.removeAll { $0 == key }
                                if enabled { settings.options.tags.append(key) }
                            }))
                    }
                }
            }
            .navigationTitle(language.text("Review rules", "选片条件"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(language.text("Done", "完成")) { dismiss() }
            }
        }
    }
}

struct ReviewInspection: View {
    let item: IngestPhotoItem
    let result: ReviewResult
    let language: AppLanguage
    @Binding var settings: ReviewSettings
    let project: MobileProject?
    let quick: QuickAlbums
    let open: (MobileProject) -> Void
    let match: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var flag: CullFlag {
        if settings.options.locked.contains(item.id) { return .picked }
        if settings.options.excluded.contains(item.id) { return .rejected }
        return .unflagged
    }

    private var source: String {
        if item.isRaw {
            return item.fingerprint.fingerprintSource == "raw-embedded-preview"
                ? language.text("RAW · embedded preview", "RAW · 内嵌预览") : "RAW"
        }
        return item.extensionName.uppercased()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ReviewThumbnail(item: item, edge: item.extensionName.lowercased() == "cr3" ? 3072 : 1600)
                        .frame(height: 280)
                    Picker(language.text("Decision", "选择"), selection: Binding(
                        get: { flag }, set: { settings.mark(item.id, as: $0) }
                    )) {
                        Text(language.text("Lock", "锁定")).tag(CullFlag.picked)
                        Text(language.text("Auto", "自动")).tag(CullFlag.unflagged)
                        Text(language.text("Exclude", "排除")).tag(CullFlag.rejected)
                    }.pickerStyle(.segmented).accessibilityIdentifier("review.mark")
                    Text(source + " · " + (result.groups[item.id]?.label(language) ?? ""))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if result.copies.contains(item.id) {
                        Label(language.text("Identical file found", "发现内容相同的文件"), systemImage: "doc.on.doc")
                    }
                    if let frame = result.frames[item.id] {
                        evidence(frame)
                    }
                    if let hit = result.hits[item.id] {
                        Text(language.text("Color \(hit.colorPct)% · Layout \(hit.layoutPct)%",
                                           "配色 \(hit.colorPct)% · 布局 \(hit.layoutPct)%"))
                    }
                    Button {
                        match()
                        dismiss()
                    } label: {
                        Label(language.text("Find similar photos", "查找相似照片"), systemImage: "photo.on.rectangle")
                    }.buttonStyle(.glass)
                        .disabled(item.fingerprint.evidence == nil || !item.fingerprint.hasVisualFeatures)
                        .accessibilityIdentifier("review.match")
                    if let project {
                        Button(language.text("Open in editor", "进入编辑")) {
                            dismiss()
                            open(project)
                        }.buttonStyle(.glassProminent).accessibilityIdentifier("review.edit")
                    }
                }.padding()
            }
            .navigationTitle(item.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let project {
                    ToolbarItem(placement: .topBarLeading) {
                        let included = quick.target.members.contains(project.reviewID)
                        let name = quick.target.title(language == .zhCN)
                        Button { quick.toggle([project.reviewID]) } label: {
                            Label(included ? language.text("Remove from \(name)", "从「\(name)」移出") :
                                    language.text("Add to \(name)", "加入「\(name)」"),
                                  systemImage: included ? "bookmark.fill" : "bookmark")
                        }.accessibilityIdentifier("review.collect")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }.accessibilityIdentifier("review.done")
                }
            }
        }
    }

    @ViewBuilder private func evidence(_ frame: ShootReport.Frame) -> some View {
        Text(ShootReport.label(frame.reason, zh: language == .zhCN)).font(.headline)
        if !frame.tags.isEmpty {
            Text(frame.tags.map { ShootReport.label($0, zh: language == .zhCN) }.joined(separator: " · "))
        }
        let detail = frame.detail.map(String.init) ?? "—"
        let noise = frame.noise.map(String.init) ?? "—"
        Text(language.text("Preview detail \(detail) · Noise \(noise)", "预览细节 \(detail) · 噪声 \(noise)"))
            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
        if let id = frame.alternativeId, let alternative = result.items[id], result.settings == settings {
            HStack {
                ReviewThumbnail(item: alternative, edge: 240).frame(width: 82, height: 68)
                VStack(alignment: .leading) {
                    Text(alternative.displayName).font(.caption)
                    Button(language.text("Replace with this frame", "用这张替换")) {
                        settings.mark(item.id, as: .rejected)
                        settings.mark(id, as: .picked)
                        dismiss()
                    }.accessibilityIdentifier("review.replace")
                }
            }
        }
    }
}

struct ReviewCopyView: View {
    let initial: ReviewImport
    let language: AppLanguage
    let opener: ProjectOpener
    let refresh: () async -> Void
    let save: ([String]) -> Void
    let back: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var receipt: ReviewImport?
    @State private var copying: Task<Void, Never>?
    @State private var index = 0

    var body: some View {
        List {
            Section {
                ForEach(initial.files) { item in
                    HStack {
                        ReviewThumbnail(item: item, edge: 160).frame(width: 60, height: 50)
                        VStack(alignment: .leading) {
                            Text(item.displayName)
                            if let error = receipt?.failures[item.id] {
                                Text(error).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if receipt?.completed[item.id] != nil {
                            Spacer()
                            Image(systemName: "checkmark.circle").accessibilityLabel(language.text("Imported", "已导入"))
                        }
                    }
                }
            } header: {
                Text(language.text("Only these files will be copied. Originals stay in place.",
                                   "仅复制下列文件，原片保留在原处。"))
            }
        }
        .navigationTitle(language.text("Confirm import", "确认导入"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if receipt == nil {
                    Button(language.text("Back", "返回"), action: back).disabled(copying != nil)
                } else {
                    Button(language.text("Close", "关闭")) { dismiss() }.disabled(copying != nil)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack {
                if let copying {
                    ProgressView("\(index) / \(initial.files.count)")
                    Button(language.text("Stop after this file", "停止后续导入")) { copying.cancel() }
                } else {
                    let done = receipt?.completed.count ?? 0
                    let pending = initial.files.count - done
                    if receipt != nil {
                        Text(language.text("Imported \(done) of \(initial.files.count)", "已导入 \(done) 张，共 \(initial.files.count) 张"))
                    }
                    if pending > 0 {
                        Button(receipt == nil ? language.text("Import \(pending) photos", "导入 \(pending) 张")
                               : language.text("Retry remaining \(pending)", "重试剩余 \(pending) 张"), action: start)
                            .buttonStyle(.glassProminent)
                    }
                    if let receipt, done > 0 {
                        Button(language.text("Show imported photos", "查看已导入照片")) {
                            save(initial.files.compactMap { receipt.completed[$0.id]?.reviewID })
                        }.buttonStyle(.glass)
                    }
                }
            }.frame(maxWidth: .infinity).padding().background(.regularMaterial)
        }
        .interactiveDismissDisabled(copying != nil)
    }

    private func start() {
        guard copying == nil else { return }
        copying = Task {
            var batch = receipt ?? initial
            await batch.copy(using: opener) { index = $0 }
            receipt = batch
            await refresh()
            copying = nil
        }
    }
}
