import SwiftUI

struct MobileReview: View {
    let source: ReviewSource
    let projects: [MobileProject]
    let language: AppLanguage
    let opener: ProjectOpener
    let quick: QuickAlbums
    let refresh: () async -> Void
    let save: ([String]) -> Void
    let open: (MobileProject) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scan: ShootLibrary?
    @State private var settings = ReviewSettings()
    @State private var result: ReviewResult?
    @State private var failure: String?
    @State private var retry = 0
    @State private var progress: (done: Int, total: Int)?
    @State private var scope = Scope.all
    @State private var rules = false
    @State private var focus: IngestPhotoItem?
    @State private var batch: ReviewImport?

    private enum Scope { case all, shortlist, matches }
    private var folder: Bool { source.folder != nil }
    private var ready: Bool { result?.settings == settings && failure == nil }

    var body: some View {
        NavigationStack {
            Group {
                if let batch {
                    ReviewCopyView(initial: batch, language: language, opener: opener,
                                   refresh: refresh, save: save, back: { self.batch = nil })
                } else {
                    overview
                        .navigationTitle(folder ? language.text("Folder review", "文件夹预选") : language.text("Review", "选片"))
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(language.text("Close", "关闭")) { dismiss() }
                            }
                            ToolbarItem(placement: .primaryAction) {
                                Button(language.text("Rules", "条件"), systemImage: "slider.horizontal.3") { rules = true }
                                    .disabled(scan == nil)
                                    .accessibilityIdentifier("review.rules")
                            }
                        }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(.studioInk)
        .task(id: retry) {
            guard scan == nil else { return }
            failure = nil
            do {
                progress = nil
                let input = try await source.scan(projects, in: opener.library) { done, total in
                    guard total > 0, done % max(1, total / 100) == 0 || done == total else { return }
                    Task { @MainActor in
                        if done >= (progress?.done ?? 0) { progress = (done, total) }
                    }
                }
                try Task.checkCancellation()
                settings.options.limit = min(30, max(1, input.catalog.items.count))
                scan = input
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
        .task(id: Request(loaded: scan != nil, settings: settings, retry: retry)) {
            guard let scan, !scan.catalog.items.isEmpty else { return }
            let request = settings
            failure = nil
            do {
                try await Task.sleep(for: .milliseconds(120))
                let update = try await ReviewResult.measure(scan.catalog, settings: request)
                try Task.checkCancellation()
                result = update
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
        .sheet(isPresented: $rules) {
            ReviewRules(items: result?.catalog.items ?? scan?.catalog.items ?? [], language: language, count: scan?.catalog.items.count ?? 0,
                        tags: Set(result?.report.frames.flatMap(\.tags) ?? []), settings: $settings)
                .tint(.studioInk)
        }
        .sheet(item: $focus) { item in
            if let result {
                ReviewInspection(item: item, result: result, language: language, settings: $settings,
                                 project: folder ? nil : projects.first { $0.reviewID == item.id },
                                 quick: quick, open: open, match: { settings.reference(item.id); scope = .matches })
                    .tint(.studioInk)
            }
        }
    }

    private struct Request: Equatable {
        let loaded: Bool
        let settings: ReviewSettings
        let retry: Int
    }

    @ViewBuilder private var overview: some View {
        if let failure {
            ContentUnavailableView {
                Label(language.text("Review unavailable", "暂时无法选片"), systemImage: "photo.badge.exclamationmark")
            } description: {
                Text(failure)
            } actions: {
                Button(language.text("Retry", "重试")) { retry += 1 }
            }
        } else if scan?.catalog.items.isEmpty == true {
            ContentUnavailableView(language.text("No photos here", "未找到照片"), systemImage: "folder",
                                   description: Text(language.text("Choose the folder containing the files.", "请选择直接存放照片的文件夹。")))
        } else if let result {
            gallery(result)
        } else {
            let title = language.text("Reviewing originals on this iPhone…", "正在本机分析原片…")
            if let progress, progress.done < progress.total {
                ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                    Text(title)
                } currentValueLabel: {
                    Text("\(progress.done) / \(progress.total)").monospacedDigit()
                }.padding(28)
            } else {
                ProgressView(title)
            }
        }
    }

    private func gallery(_ result: ReviewResult) -> some View {
        let report = result.report
        let count = report.selectedIds.count
        let visible = switch scope {
        case .all: result.catalog.items
        case .shortlist: report.selectedIds.compactMap { result.items[$0] }
        case .matches: (report.referenceHits ?? []).compactMap { result.items[$0.itemId] }
        }
        return VStack(spacing: 8) {
            Picker(language.text("View", "查看"), selection: $scope) {
                Text(language.text("All", "全部") + " \(result.items.count)").tag(Scope.all)
                Text(language.text("Picks", "候选") + " \(count)").tag(Scope.shortlist)
                if settings.options.referenceId != nil {
                    Text(language.text("Similar", "相似")).tag(Scope.matches)
                }
            }.pickerStyle(.segmented).padding(.horizontal)
            if let id = settings.options.referenceId, let ref = result.items[id] {
                HStack {
                    ReviewThumbnail(item: ref, edge: 160).frame(width: 48, height: 44)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(language.text("Reference", "参考图") + " · " + ref.displayName)
                    Picker(language.text("Color weight", "配色权重"), selection: $settings.options.colorWeight) {
                        ForEach([0,25,50,75,100], id: \.self) { value in
                            Text(language.text("Color \(value)%", "配色 \(value)%")).tag(Optional(value))
                        }
                    }
                    Spacer()
                    Button(language.text("Clear reference", "清除参考图"), systemImage: "xmark.circle") {
                        scope = .all
                        settings.reference(nil)
                    }.labelStyle(.iconOnly).frame(width: 44, height: 44)
                }.padding(.horizontal)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(language.text("Originals · \(result.catalog.groups.count) groups · Target \(settings.options.limit)",
                                       "原片 · \(result.catalog.groups.count) 组 · 目标 \(settings.options.limit) 张"))
                        .foregroundStyle(.secondary)
                    if let missing = scan?.missing, !missing.isEmpty {
                        DisclosureGroup(language.text("Unavailable · \(missing.count)", "无法读取 · \(missing.count)")) {
                            Text(missing.joined(separator: "\n"))
                        }
                    }
                    if report.sequences.contains(where: { $0.kind != "burst" }) {
                        Text(language.text("Review sequences together. Lock any frames to include them.", "拍摄序列留待整组复核。可逐张锁定加入候选。"))
                    }
                    if report.truncated { Text(language.text("Only partial matches are shown.", "仅显示部分相似关系。")) }
                    if visible.isEmpty {
                        Text(language.text("No matches. Check the rules or lock a frame in All.", "暂无结果，请调整条件或在「全部」中锁定照片。"))
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 12, alignment: .top)], spacing: 16) {
                        ForEach(visible) { item in
                            tile(item, result: result)
                        }
                    }
                }.font(.footnote).padding(.horizontal)
            }
            if !ready {
                ProgressView().frame(minHeight: 48)
            } else if !report.conflicts.isEmpty {
                Label(language.text("Locks exceed a quota. Raise the limit or unlock photos.", "锁定片超过总数或每组上限。请提高上限或解锁照片。"),
                      systemImage: "exclamationmark.triangle").font(.footnote).padding(.horizontal)
            } else {
                Button {
                    if folder {
                        batch = ReviewImport(files: report.selectedIds.compactMap { result.items[$0] })
                    } else { save(report.selectedIds) }
                } label: {
                    Text(folder ? language.text("Review import · \(count)", "核对导入 · \(count) 张")
                         : language.text("Save shortlist · \(count)", "保存候选 · \(count) 张"))
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.glassProminent).disabled(count == 0).padding(.horizontal)
                .accessibilityIdentifier("review.continue")
            }
        }
    }

    private func tile(_ item: IngestPhotoItem, result: ReviewResult) -> some View {
        let selected = result.selected.contains(item.id)
        return Button { focus = item } label: {
            VStack(alignment: .leading, spacing: 4) {
                ReviewThumbnail(item: item, edge: 500)
                    .aspectRatio(1.3, contentMode: .fit)
                    .overlay(alignment: .topLeading) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").font(.title3)
                                .foregroundStyle(.white, .black).padding(6)
                                .accessibilityLabel(language.text("Shortlisted", "已入选"))
                        }
                    }
                Text(item.displayName).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                if result.copies.contains(item.id) {
                    Label(language.text("Identical file", "存在副本"), systemImage: "doc.on.doc")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if scope == .matches, let hit = result.hits[item.id] {
                    Text(language.text("Match \(hit.scorePct)%", "相似度 \(hit.scorePct)%"))
                } else if let frame = result.frames[item.id] {
                    Text(ShootReport.label(frame.reason, zh: language == .zhCN)).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("review.photo.\(item.id)")
    }
}

struct ReviewThumbnail: View {
    let item: IngestPhotoItem
    let edge: Int
    @State private var image: CGImage?
    @State private var loaded = false

    var body: some View {
        RoundedRectangle(cornerRadius: 10).fill(Color.studioSurface)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else if loaded { Image(systemName: "photo.badge.exclamationmark") }
                else { ProgressView() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .task(id: item.id) {
                image = nil
                loaded = false
                let frame = await ShootLibrary.preview(item, edge: edge)
                guard !Task.isCancelled else { return }
                image = frame
                loaded = true
            }
            .accessibilityHidden(true)
    }
}
