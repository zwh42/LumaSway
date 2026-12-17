import AppKit
import SwiftUI

struct SeriesGradeSheet: View {
    let project: ProjectInspect
    let controls: [ControlSpec]
    let lang: AppLanguage
    @Environment(\.dismiss) private var dismiss
    @State private var paths: [String] = []
    @State private var cell: Int?
    @State private var locks = Set<String>()
    @State private var rows: [SeriesReport.Row] = []
    @State private var skipped = Set<String>()
    @State private var saved: [SeriesRequest.Entry] = []
    @State private var receipts: [String: SeriesReport.Row] = [:]
    @State private var pending: SeriesRequest?
    @State private var busy = false
    @State private var failure: String?
    @State private var showQueue = false
    @State private var recovering = false
    private var zh: Bool { lang == .zhCN }
    private var journal: SeriesJournal { SeriesJournal(reference: project.projectPath) }
    private var selected: [SeriesRequest.Entry] {
        rows.compactMap { skipped.contains($0.project) ? nil : $0.entry }
    }
    private var availableLocks: [ControlSpec] {
        let ids = Set(rows.flatMap { $0.entry?.plan.operations.map(\.controlId) ?? [] }).union(locks)
        return controls.filter { ids.contains($0.id) && $0.id != "light.exposure" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(zh ? "组照调色" : "Grade a series").font(.title2.bold())
                Text(URL(fileURLWithPath: project.projectPath).lastPathComponent + " · r\(project.currentRevision)")
                    .foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(zh ? "批量导出…" : "Batch export…") { showQueue = true }
                    .sheet(isPresented: $showQueue) {
                        BatchExportSheet(zh: zh, paths: [project.projectPath] +
                            (recovering ? saved.map { $0.project } : paths.filter { !skipped.contains($0) })
                            .filter { $0 != project.projectPath }).studioSheet()
                    }
                if busy { ProgressView().controlSize(.small) }
                Button(zh ? "关闭" : "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(zh ? "选取同一光线下的项目。只共享代表作已调整的影调、色彩、曲线和效果，保留各自白平衡、裁切和局部调整。" :
                    "Choose projects in the same light. Share edited tone, color, curves and effects. Keep individual white balance, crops and local edits.")
                .foregroundStyle(.secondary)
            HStack {
                Button(zh ? "选择项目…" : "Choose projects…") { choose() }
                if !saved.isEmpty {
                    Button(zh ? "上次确认的清单" : "Last confirmed group") {
                        recovering = true
                        rows = []
                        receipts = [:]
                        failure = nil
                    }
                }
                Spacer()
                if !recovering {
                    Picker(zh ? "曝光" : "Exposure", selection: $cell) {
                        Text(zh ? "各自保留" : "Keep individual").tag(nil as Int?)
                        ForEach(0..<16, id: \.self) { i in
                            Text(zh ? "匹配第 \(i/4+1) 行 \(i%4+1) 列" :
                                    "Match row \(i/4+1), col \(i%4+1)").tag(Optional(i))
                        }
                    }.fixedSize().onChange(of: cell) { plan() }
                    if !availableLocks.isEmpty {
                        Menu(zh ? "锁定参数 · \(locks.count)" : "Locks · \(locks.count)") {
                            Button(zh ? "同步全部已调整项" : "Sync all edited settings") {
                                locks.removeAll()
                                plan()
                            }
                            ForEach(["light", "curve", "hsl", "grading", "color", "effects", "film"], id: \.self) { key in
                                let ids = Set(availableLocks.filter { $0.id.hasPrefix(key + ".") }.map(\.id))
                                if !ids.isEmpty {
                                    let names = ["light":"光线","curve":"曲线","hsl":"HSL","grading":"分级","color":"颜色","effects":"效果","film":"胶片与黑白"]
                                    let name = zh ? names[key] ?? key : key.capitalized
                                    let count = ids.subtracting(locks).count
                                    Button((count == 0 ? (zh ? "同步 " : "Sync ") : (zh ? "保留各自 " : "Keep ")) +
                                           name + " · \(count)/\(ids.count)") {
                                        if count == 0 { locks.subtract(ids) } else { locks.formUnion(ids) }
                                        plan()
                                    }
                                }
                            }
                            Divider()
                            ForEach(availableLocks) { c in
                                Toggle(c.label.text(for: lang), isOn: Binding(get: { locks.contains(c.id) }, set: { on in
                                    if on { locks.insert(c.id) } else { locks.remove(c.id) }
                                    plan()
                                }))
                            }
                        }.fixedSize()
                    }
                }
            }
            if let failure { Text(failure).textSelection(.enabled) }
            if recovering {
                Text(zh ? "重试会跳过已写入的版本。撤销只处理仍停在本批版本的项目。" :
                        "Retry skips committed requests. Undo only affects projects still at this batch revision.")
            } else {
                Text(zh ? "仅在两图 4×4 网格的同一格对应相同景物时匹配曝光。按调整后的样区色差从大到小复核。" :
                        "Match exposure only for corresponding cells in the 4×4 grids. Review largest residual sample differences first.")
                    .font(.callout)
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if recovering {
                        ForEach(saved, id: \.project) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.project).textSelection(.enabled)
                                Text(changes(entry)).foregroundStyle(.secondary)
                                receipt(entry.project)
                            }
                            Divider()
                        }
                    } else {
                        ForEach(rows.indices, id: \.self) { index in
                            review(rows[index])
                            Divider()
                        }
                    }
                }
            }.overlay {
                if !recovering && rows.isEmpty && !busy && failure == nil {
                    Text(zh ? "选择一个或多个 .photoproj 项目，先对比前后预览。" :
                            "Choose one or more .photoproj projects to compare before and after previews.").foregroundStyle(.secondary)
                }
            }
            HStack {
                if recovering {
                    Button(zh ? "清除本机清单" : "Forget saved group") {
                        do {
                            try FileManager.default.removeItem(at: journal.file)
                            saved = []
                            recovering = false
                            paths = []
                        } catch { failure = error.localizedDescription }
                    }
                    Spacer()
                    Button(zh ? "撤销本批…" : "Undo group…") { pending = SeriesRequest(action: "undo", entries: saved) }
                    Button(zh ? "重试写入…" : "Retry…") { pending = SeriesRequest(action: "apply", entries: saved) }
                } else {
                    Text(zh ? "已勾选 \(selected.count) 个项目" : "\(selected.count) projects selected")
                    Spacer()
                    Button(zh ? "确认写入…" : "Apply selected…") {
                        pending = SeriesRequest(action: "apply", entries: selected)
                    }.buttonStyle(.borderedProminent).disabled(selected.isEmpty)
                }
            }
        }
        .padding(20).frame(width: 790, height: 570).disabled(busy)
        .interactiveDismissDisabled(busy)
        .onAppear {
            do { saved = try journal.read() } catch { failure = error.localizedDescription }
        }
        .alert(zh ? "确认项目版本变更" : "Confirm revision changes",
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { request in
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
            Button(request.action == "undo" ? (zh ? "撤销" : "Undo") : (zh ? "写入" : "Apply")) { run(request) }
        } message: { request in
            let count = request.entries?.count ?? 0
            Text(request.action == "undo" ? (zh ? "检查并撤销 \(count) 个项目中的本批改动。" :
                    "Check and undo this batch in \(count) projects.") :
                    (zh ? "为 \(count) 个项目写入版本，并替换此代表作上次的本机清单。保留原片。" :
                        "Commit revisions in \(count) projects and replace the last local group for this reference. Originals stay unchanged."))
        }
    }

    private func review(_ row: SeriesReport.Row) -> some View {
        HStack(spacing: 12) {
            if row.entry != nil {
                Toggle(zh ? "写入" : "Apply", isOn: Binding(get: { !skipped.contains(row.project) }, set: { on in
                    if on { skipped.remove(row.project) } else { skipped.insert(row.project) }
                })).labelsHidden()
            }
            preview(row.beforeJpeg, zh ? "当前" : "Before")
            preview(row.afterJpeg, zh ? "候选" : "After")
            VStack(alignment: .leading, spacing: 4) {
                Text(URL(fileURLWithPath: row.project).lastPathComponent).font(.headline).help(row.project)
                if let message = row.error { Text(message).textSelection(.enabled) }
                if let entry = row.entry { Text(changes(entry)).font(.caption) }
                if row.status == "unchanged" { Text(zh ? "无改动" : "Unchanged") }
                if let before = row.deltaBefore, let after = row.deltaAfter {
                    Text(String(format: "ΔE00  %.2f → %.2f", before, after)).monospacedDigit()
                }
                if row.exposure == "insufficient-evidence" || row.exposure == "no-improvement" {
                    Label(zh ? "未确认改善，保留原曝光" : "No reliable improvement. Exposure kept.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                }
            }
        }
    }

    private func changes(_ entry: SeriesRequest.Entry) -> String {
        (zh ? "覆盖 \(entry.plan.operations.count) 项 · " : "\(entry.plan.operations.count) changes · ") +
        "r\(entry.plan.baseRevision) · " + entry.plan.operations.map { op in
            let name = controls.first { $0.id == op.controlId }?.label.text(for: lang) ?? op.controlId
            return name + " " + (op.value?.shortDisplay ?? "") + (op.controlId == "light.exposure" ? " EV" : "")
        }.joined(separator: " · ")
    }

    @ViewBuilder private func receipt(_ path: String) -> some View {
        if let row = receipts[path] {
            let labels = ["applied":"已写入", "replayed":"已写入，未重复提交", "undone":"已撤销", "conflict":"版本冲突，已跳过","error":"未完成"]
            Text([zh ? labels[row.status] ?? row.status : row.status.capitalized, row.revision.map { "r\($0)" }, row.error]
                .compactMap { $0 }.joined(separator: " · ")).textSelection(.enabled)
        }
    }

    @ViewBuilder private func preview(_ data: String?, _ title: String) -> some View {
        if let data, let bytes = Data(base64Encoded: data), let image = NSImage(data: bytes) {
            VStack {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 148, height: 114)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    static func projectPicker() -> NSOpenPanel {
        let panel = NSOpenPanel()
        // Finder can present .photoproj as a package or as a plain folder.
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        return panel
    }

    private func choose() {
        let panel = Self.projectPicker()
        panel.message = zh ? "选择同一光线下的 .photoproj 项目" : "Choose .photoproj projects in the same light"
        guard panel.runModal() == .OK else { return }
        guard panel.urls.allSatisfy({ $0.pathExtension.lowercased() == "photoproj" }) else {
            failure = zh ? "请只选择 .photoproj 项目。原选择已保留。" :
                "Choose only .photoproj projects. Your previous selection is unchanged."
            return
        }
        paths = panel.urls.map(\.path)
        recovering = false
        skipped = []
        locks = []
        plan()
    }

    private func plan() {
        guard !paths.isEmpty else { return }
        rows = []
        run(SeriesRequest(reference: project.projectPath, targets: paths, batchId: UUID().uuidString,
                          locks: locks.sorted(), matchCell: cell, previews: true))
    }

    private func run(_ request: SeriesRequest) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                if let entries = request.entries {
                    if !recovering { try journal.save(entries) }
                    saved = entries
                    recovering = true
                    receipts = [:]
                }
                let result = try await Task.detached(priority: .userInitiated) {
                    try RustSession.series(request, confirm: request.action != "plan")
                }.value
                if request.action == "plan" {
                    guard result.referenceRevision == project.currentRevision, result.referenceAssetId == project.assetId else {
                        failure = zh ? "代表作已变更，请重新打开项目。" : "Reference changed. Reopen the project."
                        return
                    }
                    rows = result.rows
                } else {
                    for row in result.rows { receipts[row.project] = row }
                }
            } catch { failure = error.localizedDescription }
        }
    }
}
