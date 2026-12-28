import SwiftUI

/// A temporary shortlist over a snapshot. Changing locks never writes library or card marks.
struct ShootReviewSheet: View {
    private let open: (IngestPhotoItem) -> Void
    private let apply: ([String], ShootReviewOptions) -> Void
    private let versions: [String: String]
    private let libraryMode: Bool
    private let omitted: Int
    let zh: Bool
    let catalog: IngestCatalog
    private let items: [String: IngestPhotoItem]
    @Environment(\.dismiss) private var dismiss
    @State private var options: ShootReviewOptions
    @State private var anchors: [String]?
    @State private var aligned: IngestCatalog?
    private struct Request: Equatable {
        let options: ShootReviewOptions
        let anchors: [String]?
    }
    @State private var report: ShootReport?
    @State private var failure: String?
    @State private var page = 0
    @State private var busy = false
    // Only rule names are saved. A photo ID belongs to one scan.
    @AppStorage("review.savedTags.v1") private var savedTags = ""

    init(batch: BatchImportViewModel, catalog: IngestCatalog, zh: Bool) {
        self.libraryMode = false
        self.omitted = 0
        self.versions = ["": batch.thumbnailVersion]
        self.open = { item in
            batch.resetAllFilters()
            batch.viewMode = .loupe
            batch.selectItem(item)
        }
        self.apply = { batch.showShortlist($0, options: $1) }
        self.catalog = catalog
        self.zh = zh
        self.items = Dictionary(uniqueKeysWithValues: catalog.items.map { ($0.id, $0) })
        let locked = catalog.items.filter { batch.flag(for: $0.id) == .picked }.map(\.id)
        let excluded = catalog.items.filter { batch.flag(for: $0.id) == .rejected }.map(\.id)
        _options = State(initialValue: batch.shortlistOptions ?? ShootReviewOptions(limit: min(30, max(1, catalog.items.count)),
                                                         locked: locked, excluded: excluded))
    }

    init(library: LibraryBrowser, catalog: IngestCatalog, zh: Bool) {
        self.libraryMode = true
        self.catalog = catalog
        self.zh = zh
        self.omitted = max(0, library.visible.count - catalog.items.count)
        let map = Dictionary(uniqueKeysWithValues: catalog.items.map { ($0.id, $0) })
        self.items = map
        let photos = library.visible.filter { map[$0.id] != nil }
        versions = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0.previewFiles.last?.cacheVersion ?? "") })
        self.open = { item in library.selection = item.id }
        self.apply = { ids, _ in library.selectShortlist(ids) }
        let locked = photos.filter { library.isPicked($0) }.map(\.id)
        let excluded = photos.filter { library.isMarked($0) }.map(\.id)
        _options = State(initialValue: ShootReviewOptions(limit: min(30, max(1, photos.count)),
                                                         locked: locked, excluded: excluded))
    }

    private func name(_ key: String) -> String {
        ShootReport.label(key, zh: zh)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(zh ? "无模型选片" : "Model-free review").font(.title2.bold())
                if libraryMode {
                    ClockAlignmentButton(items: aligned?.items ?? catalog.items, zh: zh) { pair in
                        anchors = pair.isEmpty ? nil : pair
                    }.disabled(busy)
                }
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                if let report {
                    Button(libraryMode ? (zh ? "在网格选中" : "Select in grid") : (zh ? "仅显示候选" : "Show shortlist")) {
                        apply(report.selectedIds, options)
                        dismiss()
                    }.disabled(busy || report.selectedIds.isEmpty || !report.conflicts.isEmpty)
                }
                Button(zh ? "关闭" : "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if libraryMode {
                Text(zh ? "爱心已锁定，待删除已排除。仅改变网格选择。未纳入 \(omitted) 张离线或不可读照片。" :
                        "Picks locked, deletion marks excluded. Only grid selection changes. Offline or unreadable omissions: \(omitted).")
                    .foregroundStyle(.secondary)
            } else {
                Text(zh ? "保留片已锁定，跳过片已排除。这里的调整仅用于本次预选，不改原片或标记。" :
                        "Keep marks start locked, skipped photos start excluded. Changes here only affect this shortlist.")
                    .foregroundStyle(.secondary)
            }
            controls
            if let id = options.referenceId {
                HStack {
                    Text((zh ? "参考图 · " : "Reference · ") + (items[id]?.displayName ?? id)).lineLimit(1)
                    Spacer()
                    Picker(zh ? "配色权重" : "Color weight", selection: $options.colorWeight) {
                        ForEach([0,25,50,75,100], id: \.self) { Text("\($0)%").tag(Optional($0)) }
                    }.fixedSize()
                    Button(zh ? "清除参考图" : "Clear reference") {
                        options.referenceId = nil
                        options.colorWeight = nil
                    }
                }
            }
            if let failure { Text(failure).textSelection(.enabled) }
            if let report {
                summary(report)
                pages(report).disabled(busy)
            } else { Spacer() }
        }
        .padding(20).frame(width: 780, height: 570)
        .task(id: Request(options: options, anchors: anchors)) {
            let pair = anchors
            let request = options
            let input = catalog
            busy = true
            failure = nil
            do {
                try await Task.sleep(for: .milliseconds(130))
                let updated = try await Task.detached(priority: .userInitiated) {
                    let corrected = try pair.map { try RustSession.ingestRegroup(catalog: input, grouping: input.grouping, clockAnchors: $0) }
                    return (corrected, try RustSession.reviewShoot(corrected ?? input, options: request))
                }.value
                guard !Task.isCancelled else { return }
                aligned = updated.0
                report = updated.1
            } catch {
                guard !Task.isCancelled else { return }
                report = nil
                failure = error.localizedDescription
            }
            busy = false
        }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Stepper(zh ? "目标 \(options.limit) 张" : "Target \(options.limit)",
                    value: $options.limit, in: 1...max(1, items.count))
            Picker(zh ? "每组" : "Per group", selection: $options.perGroup) {
                Text(zh ? "不限" : "Any").tag(nil as Int?)
                ForEach([1,2,3,5,10], id: \.self) { Text(String($0)).tag(Optional($0)) }
            }.fixedSize()
            Picker(zh ? "细节" : "Detail", selection: $options.cell) {
                Text(zh ? "全图分区" : "All regions").tag(nil as Int?)
                ForEach(0..<16, id: \.self) { i in
                    Text(zh ? "第 \(i/4+1) 行 · \(i%4+1) 列" : "Row \(i/4+1) · Col \(i%4+1)").tag(Optional(i))
                }
            }.fixedSize()
            Spacer()
            Menu(zh ? "分类 · \(options.tags.count)" : "Tags · \(options.tags.count)") {
                Button(zh ? "保存这组分类条件" : "Save tag combination") {
                    savedTags = options.tags.joined(separator: ",")
                }.disabled(options.tags.isEmpty)
                Button(zh ? "使用保存的条件" : "Load saved tags") {
                    options.tags = savedTags.split(separator: ",").map(String.init)
                }.disabled(savedTags.isEmpty)
                Button(zh ? "移除已保存条件" : "Forget saved tags") { savedTags = "" }.disabled(savedTags.isEmpty)
                Button(zh ? "清除条件" : "Clear filters") { options.tags = [] }
                Divider()
                ForEach(Array(Set(report?.frames.flatMap(\.tags) ?? []).union(options.tags)).sorted(), id: \.self) { tag in
                    Toggle(name(tag), isOn: Binding(get: { options.tags.contains(tag) }, set: { active in
                        if active { options.tags.append(tag) } else { options.tags.removeAll { $0 == tag } }
                    }))
                }
            }.fixedSize()
        }
    }

    @ViewBuilder private func summary(_ report: ShootReport) -> some View {
        if !report.conflicts.isEmpty {
            Label(zh ? "锁定片超过总数或每组上限。已保留锁定片，暂停补选。" :
                    "Locks exceed a quota. Locked photos remain, automatic additions paused.", systemImage: "exclamationmark.triangle")
        }
        if report.sequences.contains(where: { $0.kind != "burst" }) {
            Text(zh ? "创作序列留待整组复核。可在分类浏览中手动锁定。" :
                    "Capture sequences are held for review. Lock individual frames in Browse.")
                .font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Text(zh ? "候选 \(report.selectedIds.count) / \(options.limit)" :
                    "Shortlist \(report.selectedIds.count) / \(options.limit)").monospacedDigit()
            if !options.tags.isEmpty { Text(options.tags.map(name).joined(separator: " + ")).lineLimit(1) }
            Text(zh ? "证据不足 \(report.frames.filter { $0.quality == nil }.count)" :
                    "Unknown \(report.frames.filter { $0.quality == nil }.count)").foregroundStyle(.secondary)
            Spacer()
            if report.truncated { Text(zh ? "相似搜索已限制候选数" : "Similarity search capped").font(.caption) }
        }
        Picker("", selection: $page) {
            Text(zh ? "候选" : "Shortlist").tag(0)
            Text(options.referenceId == nil ? (zh ? "分类浏览" : "Browse") : (zh ? "按图检索" : "By reference")).tag(1)
            Text(zh ? "相似画面" : "Matches").tag(2)
            Text(zh ? "拍摄序列" : "Sequences").tag(3)
            Text(zh ? "证据不足" : "Unknown").tag(4)
        }.pickerStyle(.segmented).labelsHidden()
    }

    @ViewBuilder private func pages(_ report: ShootReport) -> some View {
        let required = Set(options.tags)
        let filtered = report.frames.filter { required.isSubset(of: $0.tags) }
        let include = Set(filtered.map(\.id))
        let frames = Dictionary(uniqueKeysWithValues: report.frames.map { ($0.id, $0) })
        let links = report.links.filter { include.contains($0.from) || include.contains($0.to) }
        let sequences = report.sequences.filter { !include.isDisjoint(with: $0.itemIds) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                switch page {
                case 2:
                    if links.isEmpty { empty }
                    ForEach(links.indices, id: \.self) { index in
                        let link = links[index]
                        HStack {
                            thumbnail(link.from)
                            thumbnail(link.to)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(link.crossGroup ? (zh ? "跨组相似" : "Across groups") : (zh ? "组内相似" : "Within group"))
                                Text(zh ? "指纹 \(link.similarityPct)%" : "Fingerprint \(link.similarityPct)%")
                                if let a = link.alignment {
                                    Text(zh ? "边缘一致 \(a.agreementPct)% · 重叠 \(a.overlapPct)%" :
                                            "Edge agreement \(a.agreementPct)% · overlap \(a.overlapPct)%")
                                    if let pair = link.comparison {
                                        Text(zh ? "对应区域细节 · 左 \(pair.fromDetail) / 右 \(pair.toDetail)" :
                                                "Matched detail · left \(pair.fromDetail) / right \(pair.toDetail)")
                                            .help(zh ? "4×4 区域编号从 0 开始 · \(pair.fromCell) → \(pair.toCell)" :
                                                    "4×4 cells, zero-based · \(pair.fromCell) → \(pair.toCell)")
                                    }
                                    if let c = a.changedCell {
                                        Text(zh ? "左图变化区 · 第 \(c/4+1) 行 \(c%4+1) 列" :
                                                "Left change · row \(c/4+1), col \(c%4+1)")
                                    }
                                } else { Text(zh ? "未验证对齐" : "Alignment unverified") }
                            }.font(.callout)
                        }
                        Divider()
                    }
                case 3:
                    if sequences.isEmpty { empty }
                    ForEach(sequences.indices, id: \.self) { i in
                        let s = sequences[i]
                        Text("\(name(s.kind)) · \(s.itemIds.count)").font(.headline)
                        ScrollView(.horizontal) {
                            LazyHStack { ForEach(s.itemIds, id: \.self) { thumbnail($0) } }
                        }
                        Divider()
                    }
                default:
                    let hits = Dictionary(uniqueKeysWithValues: (report.referenceHits ?? []).map { ($0.itemId, $0) })
                    let rows = page == 0 ? report.selectedIds.compactMap { frames[$0] } :
                        (page == 1 ? report.referenceHits?.compactMap { frames[$0.itemId] } ?? filtered :
                            filtered.filter { $0.quality == nil })
                    if rows.isEmpty { empty }
                    ForEach(rows) { f in
                        HStack(spacing: 12) {
                            thumbnail(f.itemId)
                            VStack(alignment: .leading, spacing: 5) {
                                if page == 1, let hit = hits[f.itemId] {
                                    Text(zh ? "相似 \(hit.scorePct)% · 配色 \(hit.colorPct)% · 布局 \(hit.layoutPct)%" :
                                            "Match \(hit.scorePct)% · Color \(hit.colorPct)% · Layout \(hit.layoutPct)%").font(.headline)
                                } else { Text(name(f.reason)).font(.headline) }
                                Text(f.tags.map(name).joined(separator: " · ")).lineLimit(2)
                                let detail = f.detail.map(String.init) ?? "—"
                                let noise = f.noise.map(String.init) ?? "—"
                                Text(zh ? "细节 \(detail) · 噪声 \(noise) · \(f.source)" :
                                        "Detail \(detail) · noise \(noise) · \(f.source)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if items[f.id]?.fingerprint.evidence != nil {
                                Button {
                                    options.referenceId = f.id
                                    options.colorWeight = options.colorWeight ?? 50
                                    page = 1
                                } label: { Image(systemName: "photo.on.rectangle") }
                                .accessibilityLabel(zh ? "以此图检索" : "Find by reference")
                                .help(zh ? "按配色和布局检索，不改变候选清单" : "Search by palette and layout without changing the shortlist")
                            }
                            if let alt = f.alternativeId, !options.locked.contains(f.id) {
                                Button(zh ? "换备选" : "Swap") {
                                    set(f.id, lock: false)
                                    set(alt, lock: true)
                                }.help(items[alt]?.displayName ?? alt)
                            }
                            Button(options.locked.contains(f.id) ? (zh ? "解锁" : "Unlock") : (zh ? "锁定" : "Lock")) {
                                set(f.id, lock: options.locked.contains(f.id) ? nil : true)
                            }
                            Button(options.excluded.contains(f.id) ? (zh ? "恢复" : "Restore") : (zh ? "排除" : "Exclude")) {
                                set(f.id, lock: options.excluded.contains(f.id) ? nil : false)
                            }
                        }
                        Divider()
                    }
                }
            }
        }
    }

    private var empty: some View {
        Text(zh ? "暂无匹配。可清除分类条件，或查看证据不足的照片。" :
                "No matches. Clear filters or review photos with insufficient evidence.")
            .foregroundStyle(.secondary).padding(.vertical)
    }

    private func set(_ id: String, lock: Bool?) {
        options.locked.removeAll { $0 == id }
        options.excluded.removeAll { $0 == id }
        if let lock {
            if lock { options.locked.append(id) } else { options.excluded.append(id) }
        }
    }

    private func thumbnail(_ id: String) -> some View {
        Button {
            guard let item = items[id] else { return }
            open(item)
            dismiss()
        } label: {
            VStack {
                if let item = items[id] {
                    AsyncIngestThumbnail(url: item.previewURL, maxEdge: 320, sourceVersion: versions[id] ?? versions[""] ?? "")
                        .frame(width: 126, height: 76).clipped()
                    Text(item.displayName).lineLimit(1).truncationMode(.middle).font(.caption)
                }
            }.frame(width: 132)
        }.buttonStyle(.plain).help(zh ? "在大图中查看" : "Open in review")
    }
}
