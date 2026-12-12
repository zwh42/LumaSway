import SwiftUI

/// Keep options, progress and the result in the same sheet. Wait until it has
/// dismissed before switching from review to the library.
struct ImportSheet<Options: View>: View {
    let vm: EditorViewModel
    @Binding var viewImports: Bool
    @ViewBuilder let options: () -> Options
    @Environment(\.dismiss) private var dismiss

    private var batch: BatchImportViewModel { vm.batchImport }
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        Group {
            if let progress = batch.importProgress {
                PhotoImportProgressView(progress: progress, language: vm.language)
                    .frame(width: 360)
            } else if let result = batch.lastSettlementReport {
                summary(result)
            } else {
                options()
            }
        }
        .frame(width: 600, height: 500)
        .studioSheet()
        .interactiveDismissDisabled(batch.isSettling || batch.isCopying)
    }

    private func summary(_ result: ReviewSettlementReport) -> some View {
        let count = result.favoritesAdded + result.favoritesUpdated
        let success = result.errors.isEmpty
        return VStack(alignment: .leading, spacing: 16) {
            Label(
                success ? (zh ? "处理完成" : "Import Complete") : (zh ? "部分操作未完成" : "Some Actions Failed"),
                systemImage: success ? "checkmark.circle" : "exclamationmark.triangle"
            )
            .font(.headline)
            Spacer(minLength: 0)
            if count > 0 {
                HStack(spacing: 8) {
                    ForEach(vm.favoriteLibrary.entries.prefix(min(4, count))) { photo in
                        AsyncIngestThumbnail(url: photo.previewURL, maxEdge: 320)
                            .frame(width: 128, height: 88)
                            .background(Color.black.opacity(0.08), in: .rect(cornerRadius: 6))
                            .clipShape(.rect(cornerRadius: 6))
                    }
                }
                Text(zh ? "已导入 \(count) 张照片" : "Imported \(count) \(count == 1 ? "photo" : "photos")")
                    .font(StudioStyle.heading)
                Text(zh ? "新增 \(result.favoritesAdded) 张，更新 \(result.favoritesUpdated) 张" :
                        "\(result.favoritesAdded) added, \(result.favoritesUpdated) updated")
                    .foregroundStyle(.secondary)
                if batch.lastCopyReport == nil {
                    Text(zh ? "已记录原片位置。查看照片时，请保持来源设备连接。" :
                            "Originals are referenced in place. Keep the source connected to view them.")
                        .foregroundStyle(.secondary)
                }
            }
            if let copy = batch.lastCopyReport {
                HStack {
                    Text(zh ? "复制 \(copy.copiedFiles) 个文件，跳过相同文件 \(copy.skippedExistingFiles) 个" :
                            "\(copy.copiedFiles) files copied, \(copy.skippedExistingFiles) identical files skipped")
                    Button(zh ? "在访达中打开" : "Show in Finder", systemImage: "folder") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: copy.destinationDir))
                    }
                    .help(copy.destinationDir)
                }
                .font(.callout)
            }
            if result.trashedItems > 0 || result.permanentlyDeletedItems > 0 || result.pendingUntouchedCount > 0 {
                Text(zh ? "移到废纸篓 \(result.trashedItems) 张 · 永久删除 \(result.permanentlyDeletedItems) 张 · 待定 \(result.pendingUntouchedCount) 张未动" :
                        "\(result.trashedItems) trashed · \(result.permanentlyDeletedItems) permanently deleted · \(result.pendingUntouchedCount) pending untouched")
                    .font(.callout)
            }
            if !success {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(result.errors.indices, id: \.self) { index in
                            Text(result.errors[index]).font(.callout).textSelection(.enabled)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            Divider()
            HStack {
                Spacer()
                Button(zh ? "返回预筛" : "Back to Import Preview", systemImage: "arrow.backward") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if count > 0 {
                    Button(vm.strings.viewImports, systemImage: StudioStyle.importedPhotosSymbol) {
                        viewImports = true
                        dismiss()
                    }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
        .padding(24)
    }
}
