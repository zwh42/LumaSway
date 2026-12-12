import SwiftUI

struct LibraryDeletionSheet: View {
    let vm: EditorViewModel
    let onFinish: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmPermanent = false

    private var deletion: LibraryDeletion { vm.deletion }
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        let items = deletion.pending
        let files = items.reduce(0) { $0 + $1.files.count }
        let failed = items.contains { $0.failure != nil }
        VStack(alignment: .leading, spacing: 14) {
            Label(zh ? "如何处理标记删除的照片？" : "What should happen to the marked photos?",
                  systemImage: "trash")
                .font(StudioStyle.heading)
            Text(zh ? "\(items.count) 张照片 · \(files) 个文件（含配对文件）" :
                    "Photos: \(items.count)  ·  Files including companions: \(files)")
                .font(.headline.monospacedDigit())
            if vm.library.collection == .marked, !vm.library.query.isEmpty, items.count > vm.library.visible.count {
                let hidden = items.count - vm.library.visible.count
                Label(zh ? "清单包含搜索结果之外的 \(hidden) 张照片。" :
                        "Includes \(hidden) outside the current search results.",
                      systemImage: "magnifyingglass")
            }
            Text(zh ? "移到废纸篓或永久删除会移除下列磁盘原片和导入记录。项目文件保留，依赖原片的项目可能无法打开。" :
                    "Trash or permanent deletion removes the listed originals from disk and their imports from the library. Projects stay in place, but linked originals may no longer open.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { item in
                        row(item)
                    }
                }
            }
            if deletion.isRunning {
                ProgressView(zh ? "正在处理原片…" : "Processing originals…").controlSize(.small)
            } else if failed {
                Label(zh ? "部分操作未完成。列表只显示剩余文件和待处理的记录。" :
                        "Some actions failed. Only remaining files and outstanding records are listed.",
                      systemImage: "exclamationmark.triangle")
            }
            Divider()
            HStack(spacing: 10) {
                Button(zh ? "继续选片" : "Continue Review", systemImage: "arrow.backward") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                if files > 0 {
                    Button(zh ? "永久删除…" : "Delete Permanently…") { confirmPermanent = true }
                    Button(zh ? "移到废纸篓" : "Move to Trash", systemImage: "trash") {
                        apply(.moveToTrash)
                    }
                } else if !items.isEmpty {
                    Button(zh ? "重试移除记录" : "Retry Removing Records") { apply(.moveToTrash) }
                }
                Button(zh ? "保留原片" : "Keep Originals") { apply(.keepUntouched) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .help(zh ? "清除剩余删除标记，保留磁盘上的原片" : "Clear remaining marks and leave files in place")
            }
        }
        .disabled(deletion.isRunning)
        .padding(22)
        .frame(width: 650, height: 460)
        .studioSheet()
        .interactiveDismissDisabled(deletion.isRunning)
        .alert(zh ? "永久删除 \(files) 个文件？" : "Permanently delete \(files) files?",
               isPresented: $confirmPermanent) {
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
            Button(zh ? "永久删除" : "Delete Permanently", role: .destructive) {
                apply(.permanentlyDelete)
            }
        } message: {
            Text(zh ? "这会直接从磁盘删除清单中 \(items.count) 张照片的原片和配对文件，跳过废纸篓。此操作无法撤销。" :
                    "The listed original files and companions will be deleted from disk without going to Trash. This cannot be undone.")
        }
    }

    private func row(_ mark: LibraryDeletion.Mark) -> some View {
        HStack(spacing: 12) {
            if let preview = mark.files.last {
                AsyncIngestThumbnail(url: preview.url, maxEdge: 160, sourceVersion: preview.cacheVersion)
                    .id(preview)
                    .frame(width: 62, height: 56)
                    .clipShape(.rect(cornerRadius: 4))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: mark.entry.displayName).fontWeight(.medium)
                ForEach(mark.files) { file in
                    Text(verbatim: file.id)
                        .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = mark.failure {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button(zh ? "取消标记" : "Unmark", systemImage: "minus.circle") {
                if let photo = vm.library.photos.first(where: { $0.imported?.primaryPath == mark.id }) {
                    vm.toggleDeletion(photo)
                } else {
                    deletion.unmark(mark.id)
                }
            }
            .buttonStyle(.borderless)
            .fixedSize()
        }
    }

    private func apply(_ action: RejectedDeletionAction) {
        Task {
            if await deletion.apply(action, to: vm.favoriteLibrary, language: vm.language) {
                dismiss()
                onFinish()
            }
        }
    }
}
