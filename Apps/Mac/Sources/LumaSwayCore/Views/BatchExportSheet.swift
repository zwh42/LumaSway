import AppKit
import SwiftUI

struct ExportJobRequest: Encodable, Sendable {
    var action: String
    var job: String
    var projects: [String]?
    var format: String?
    var colorSpace: String?
    var verification: String?
    var quality: Int?
    var maxEdge: UInt32?
    var index: Int?
}

struct ExportJobReport: Decodable, Sendable {
    let job, format, colorSpace: String
    let quality: Int
    let maxEdge: UInt32?
    let rows: [Row]
    struct Row: Decodable, Sendable, Identifiable {
        var id: Int { index }
        let index: Int
        let revision: UInt64
        let project, out, status, classification: String
        let error: String?
    }
}

// The sheet can close while the runner works. Rust owns all durable state.
@MainActor @Observable
final class ExportQueue {
    static let shared = ExportQueue()
    private(set) var report: ExportJobReport?
    private(set) var running = false
    private(set) var activeIndex: Int?
    var stopping = false
    var error: String?

    func start(_ request: ExportJobRequest) {
        guard !running else { return }
        stopping = false
        error = nil
        running = true
        Task {
            defer { running = false; stopping = false; activeIndex = nil }
            do {
                if request.action == "status" || request.action == "create" {
                    report = try await perform(request)
                    if request.action == "status" { return }
                }
                guard let current = report, current.job == request.job || request.action == "create" else { return }
                let retry = request.action == "retry"
                for row in current.rows where retry ? row.status == "failed" : ["pending", "publishing"].contains(row.status) {
                    if stopping { break }
                    activeIndex = row.index
                    report = try await perform(ExportJobRequest(action: retry ? "retry" : "run", job: current.job, index: row.index))
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func perform(_ req: ExportJobRequest) async throws -> ExportJobReport {
        try await Task.detached(priority: .utility) { try RustSession.exportJob(req) }.value
    }

    func clear() {
        if !running { report = nil; error = nil }
    }
}

struct BatchExportSheet: View {
    let zh: Bool
    @State var paths: [String]
    @State var format = "jpeg"
    @State var colorSpace = "srgb"
    @State var verification = ExportVerification.standard
    @State var quality = 92
    @State var maxEdge: UInt32?
    @State private var queue = ExportQueue.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(zh ? "批量导出" : "Batch export", systemImage: "square.and.arrow.up.on.square")
                    .font(StudioStyle.heading)
                Spacer()
                Button(zh ? "打开任务文件夹…" : "Open job folder…") { openJob() }.disabled(queue.running)
                Button(queue.running ? (zh ? "后台继续" : "Continue in background") : (zh ? "关闭" : "Close")) {
                    dismiss()
                }.keyboardShortcut(.cancelAction)
            }
            if let report = queue.report {
                progress(report)
            } else {
                Text(zh ? "每张照片使用入队时的已保存版本。原片和项目保留在原位置。" :
                        "Each photo uses its saved revision at queue time. Originals and projects stay in place.")
                HStack {
                    Picker(zh ? "格式" : "Format", selection: $format) {
                        ForEach(["jpeg", "png", "png16", "webp", "tiff16", "tiff32"], id: \.self) { Text($0.uppercased()) }
                    }
                    Picker(zh ? "色域" : "Space", selection: $colorSpace) {
                        Text("sRGB").tag("srgb")
                        Text("Display P3").tag("display-p3")
                    }
                    Picker(zh ? "长边" : "Long edge", selection: $maxEdge) {
                        Text(zh ? "原尺寸" : "Full").tag(UInt32?.none)
                        ForEach(Array(Set([1600, 2048, 3840] + [maxEdge].compactMap { $0 })).sorted(), id: \.self) { n in
                            Text("\(n) px").tag(Optional(n))
                        }
                    }
                }
                VerificationPicker(mode: $verification, zh: zh)
                if format == "jpeg" {
                    Stepper((zh ? "JPEG 质量 " : "JPEG quality ") + String(quality), value: $quality, in: 1...100)
                }
                List(paths, id: \.self) { path in
                    HStack {
                        Text(path).lineLimit(1).truncationMode(.middle).help(path)
                        Spacer()
                        Button { paths.removeAll { $0 == path } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).help(zh ? "移出队列" : "Remove from queue")
                    }
                }
                HStack {
                    Button(zh ? "添加项目…" : "Add projects…") { add() }
                    Spacer()
                    Button(zh ? "导出 \(paths.count) 张到新文件夹…" : "Export \(paths.count) to new folder…") { create() }
                        .buttonStyle(.borderedProminent).disabled(paths.isEmpty || queue.running)
                }
            }
            if let error = queue.error { Text(error).textSelection(.enabled).lineLimit(3) }
        }.padding(20).frame(width: 690, height: 480)
    }

    @ViewBuilder private func progress(_ job: ExportJobReport) -> some View {
        let done = job.rows.filter { $0.status == "done" }.count
        let failed = job.rows.filter { $0.status == "failed" }.count
        let labels = ["pending":"等待", "publishing":"待核对", "done":"完成", "failed":"失败"]
        HStack {
            Text("\(done) / \(job.rows.count) · " + (zh ? "失败 \(failed)" : "\(failed) failed")).monospacedDigit()
            ProgressView(value: Double(done + failed), total: Double(job.rows.count))
            Text(job.format.uppercased() + " · " + job.colorSpace)
        }
        Button(job.job) { NSWorkspace.shared.open(URL(fileURLWithPath: job.job)) }
            .buttonStyle(.link).lineLimit(1).truncationMode(.middle)
        List(job.rows) { row in
            VStack(alignment: .leading) {
                HStack {
                    Text(URL(fileURLWithPath: row.project).lastPathComponent).lineLimit(1).help(row.project)
                    Text("r\(row.revision) · \(row.classification)").foregroundStyle(.secondary)
                    Spacer()
                    Text(URL(fileURLWithPath: row.out).lastPathComponent)
                    Text(row.index == queue.activeIndex ? (zh ? "导出中" : "Running") :
                            (zh ? labels[row.status] ?? row.status : row.status.capitalized))
                }
                if let reason = row.error { Text(reason).font(.caption).textSelection(.enabled) }
            }
        }
        HStack {
            if queue.running {
                Button(zh ? "当前照片完成后停止" : "Stop after current photo") { queue.stopping = true }.disabled(queue.stopping)
            } else {
                Button(zh ? "新建任务" : "New job") { queue.clear() }
                Spacer()
                Button(zh ? "只重试失败项" : "Retry failed") {
                    queue.start(.init(action: "retry", job: job.job))
                }.disabled(failed == 0)
                Button(zh ? "继续未完成项" : "Resume pending") {
                    queue.start(.init(action: "run", job: job.job))
                }.disabled(done + failed == job.rows.count).buttonStyle(.borderedProminent)
            }
        }
    }

    private func add() {
        let panel = SeriesGradeSheet.projectPicker()
        guard panel.runModal() == .OK else { return }
        guard panel.urls.allSatisfy({ $0.pathExtension.lowercased() == "photoproj" }) else {
            queue.error = zh ? "请选择 .photoproj 项目。" : "Choose .photoproj projects."
            return
        }
        for url in panel.urls where !paths.contains(url.path) { paths.append(url.path) }
        queue.error = nil
    }

    private func create() {
        let panel = NSSavePanel()
        panel.nameFieldLabel = zh ? "新文件夹" : "New folder"
        panel.nameFieldStringValue = zh ? "弄影成片" : "LumaSway exports"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        queue.start(.init(action: "create", job: url.path, projects: paths, format: format,
                          colorSpace: colorSpace, verification: verification.rawValue, quality: quality, maxEdge: maxEdge))
    }

    private func openJob() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        queue.start(.init(action: "status", job: url.path))
    }
}
