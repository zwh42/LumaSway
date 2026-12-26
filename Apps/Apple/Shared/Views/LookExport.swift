import SwiftUI
import UniformTypeIdentifiers

struct VerificationPicker: View {
    @Binding var mode: ExportVerification
    let zh: Bool
    var body: some View {
        Picker(zh ? "导出校验" : "Verify export", selection: $mode) {
            Text(zh ? "快速 · 尺寸" : "Quick · size").tag(ExportVerification.quick)
            Text(zh ? "标准 · 色彩与标签" : "Standard · color & tags").tag(ExportVerification.standard)
            Text(zh ? "严格 · 回读像素" : "Strict · read pixels").tag(ExportVerification.strict)
        }.pickerStyle(.menu)
    }
}

private struct CubeDocument: FileDocument {
    static var type: UTType { UTType(filenameExtension: "cube") ?? .data }
    static var readableContentTypes: [UTType] { [type] }
    var bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct CubeExportButton: View {
    let session: RustSession
    let zh: Bool
    @State private var showing = false
    var body: some View {
        Button(zh ? "导出 LUT…" : "Export LUT…") { showing = true }
            .sheet(isPresented: $showing) { CubeSheet(session: session, zh: zh) }
    }
}

private struct CubeSheet: View {
    let session: RustSession
    let zh: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var size: UInt32 = 33
    @State private var strength: Float = 1
    @State private var report: CubeReport?
    @State private var document: CubeDocument?
    @State private var failure: String?
    @State private var saving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("3D LUT · sRGB D65").font(.headline)
                Spacer()
                Button(zh ? "关闭" : "Close") { dismiss() }
            }
            Text(zh ? "使用已保存版本的 HSL、点颜色、分级、曲线、LUT、黑白混合与褪色。强度已计入，重新导入时设为 100%。" :
                    "Uses saved HSL, point colors, grading, curves, LUT, mono and fade. Strength is included. Reimport at 100%.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            Picker(zh ? "网格" : "Grid", selection: $size) {
                ForEach([UInt32(17), 33, 65], id: \.self) { Text("\($0)³") }
            }.pickerStyle(.segmented)
            HStack {
                Text(zh ? "强度" : "Strength")
                Slider(value: $strength, in: 0...1, step: 0.01)
                Text(strength, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            if let report {
                let stats = report.roundTrip
                Text((zh ? "版本 \(report.revision) · 平均 / 最大 ΔE00 " : "Rev \(report.revision) · mean / peak ΔE00 ") +
                     String(format: "%.3f / %.3f", stats.meanDeltaE2000, stats.maxDeltaE2000)).font(.callout)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text((zh ? "包含  " : "Included  ") + (report.included.isEmpty ? (zh ? "无，恒等色表" : "None, identity LUT") : report.included.joined(separator: ", ")))
                        Text((zh ? "忽略  " : "Skipped  ") + (report.skipped.isEmpty ? "—" : report.skipped.joined(separator: ", ")))
                    }.frame(maxWidth: .infinity, alignment: .leading).font(.caption).textSelection(.enabled)
                }.frame(height: 100)
            } else if let failure { Text(failure).font(.callout) }
            else { ProgressView() }
            Button(zh ? "存储 .cube…" : "Save .cube…") { saving = true }
                .disabled(document == nil || report == nil)
        }
        .padding(22)
        #if os(macOS)
        .frame(width: 456, height: 420, alignment: .top)
        #endif
        .task(id: "\(size)/\(strength)") {
            document = nil
            report = nil
            failure = nil
            let engine = session, grid = size, amount = strength
            do {
                try await Task.sleep(for: .milliseconds(180))
                let result = try await Task.detached(priority: .userInitiated) {
                    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".cube")
                    defer { try? FileManager.default.removeItem(at: url) }
                    let summary = try engine.exportCube(to: url, size: grid, strength: amount)
                    return (summary, try Data(contentsOf: url))
                }.value
                guard !Task.isCancelled else { return }
                report = result.0
                document = CubeDocument(result.1)
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
        .fileExporter(isPresented: $saving, document: document, contentType: CubeDocument.type, defaultFilename: "LumaSway-\(size).cube") { result in
            switch result {
            case .success: dismiss()
            case .failure(let error): report = nil; failure = error.localizedDescription
            }
        }
    }
}
