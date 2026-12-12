import AppKit
import SwiftUI

/// Adds kept photos to the library and separates optional file actions from review marks.
struct ReviewSettlementSheet: View {
    @Bindable var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showPermanentDeleteConfirm = false
    @State private var showSkippedFileActions = false

    private var batch: BatchImportViewModel { vm.batchImport }
    private var lang: AppLanguage { vm.language }
    private var zh: Bool { lang == .zhCN }

    var body: some View {
        let favCount = batch.pickedCount
        let delItems = batch.rejectedItems
        let delCount = delItems.count
        let delFileCount = delItems.reduce(0) { $0 + ($1.isRawJpegPair ? 2 : 1) }
        let delBytes = delItems.reduce(UInt64(0)) { $0 + $1.totalBytes }
        let pendingCount = batch.unflaggedCount

        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label(zh ? "确认导入" : "Review Import", systemImage: "square.and.arrow.down")
                        .font(.title3.weight(.semibold))
                    Text(
                        zh
                            ? "保留的照片会加入「已导入照片」。导入后点爱心选出要精修的照片。"
                            : "Kept photos go to Imported Photos. Click the heart there to add picks."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(zh ? "继续浏览" : "Keep Browsing", systemImage: "arrow.backward") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Card 1: Favorites -> Import into LumaSway (default path references only)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(
                                zh ? "保留 \(favCount) 张" : "Keep \(favCount)",
                                systemImage: CullFlag.picked.reviewSymbol
                            )
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            Spacer()
                            if favCount == 0 {
                                Text(zh ? "先将照片标为「保留」" : "Mark photos as Keep first")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if favCount > 0 {
                            Picker("", selection: Bindable(batch).favoriteImportMode) {
                                Text(zh ? "仅记录原片位置，查看时需连接来源设备" : "Reference originals (keep the source connected)")
                                    .tag(FavoriteImportMode.referencePathsOnly)
                                Text(zh ? "复制原片到本地文件夹，之后可离线查看" : "Copy to a local folder for offline viewing")
                                    .tag(FavoriteImportMode.copyFilesToFolder)
                            }
                            .pickerStyle(.radioGroup)
                            .labelsHidden()
                            .font(.system(size: 12))

                            if batch.favoriteImportMode == .copyFilesToFolder {
                                HStack(spacing: 8) {
                                    Text(batch.destinationURL.path)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button(zh ? "选择目录…" : "Choose…", systemImage: "folder") {
                                        batch.chooseDestinationFolderPanel()
                                    }
                                    .controlSize(.small)
                                }
                                .padding(.leading, 20)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(
                                zh ? "跳过 \(delCount) 张" : "Skip \(delCount)",
                                systemImage: CullFlag.rejected.reviewSymbol
                            )
                            .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            if batch.rejectedDeletionAction == .keepUntouched {
                                Text(zh ? "留在原处" : "Leave in place")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if delCount > 0 {
                            DisclosureGroup(
                                zh ? "跳过照片的文件操作" : "File Actions for Skipped Photos",
                                isExpanded: $showSkippedFileActions
                            ) {
                                Picker("", selection: Bindable(batch).rejectedDeletionAction) {
                                    Text(zh ? "留在原处" : "Leave in place")
                                        .tag(RejectedDeletionAction.keepUntouched)
                                    Text(zh ? "移到废纸篓" : "Move to Trash")
                                        .tag(RejectedDeletionAction.moveToTrash)
                                    Text(zh ? "永久删除" : "Permanently Delete")
                                        .tag(RejectedDeletionAction.permanentlyDelete)
                                }
                                .pickerStyle(.radioGroup)
                                .labelsHidden()
                                .padding(.top, 6)

                                if batch.rejectedDeletionAction == .permanentlyDelete {
                                    Label(
                                        zh ? "将直接删除 \(delFileCount) 个文件（含配对），无法恢复。"
                                            : "\(delFileCount) files, including pairs, will be permanently deleted.",
                                        systemImage: "exclamationmark.triangle.fill"
                                    )
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                                    .padding(.top, 6)
                                }
                            }
                            .font(.caption)
                            .onChange(of: showSkippedFileActions) { _, expanded in
                                if !expanded { batch.rejectedDeletionAction = .keepUntouched }
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

                    // Card 3: Pending / Unflagged -> Completely Untouched
                    HStack(spacing: 10) {
                        Image(systemName: CullFlag.unflagged.reviewSymbol)
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(zh ? "待定 \(pendingCount) 张" : "Pending \(pendingCount)")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(
                                zh
                                    ? "待定照片留在原处。预筛进度已保存，可稍后继续。"
                                    : "Pending photos stay in place. You can resume later."
                            )
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

                }
            }

            Divider()

            HStack {
                Button(zh ? "稍后再处理" : "Later", systemImage: "clock") {
                    batch.saveSessionProgress()
                    dismiss()
                }
                .liquidGlassSecondaryButton()
                Spacer()
                let deleting = delCount > 0 && batch.rejectedDeletionAction == .permanentlyDelete
                let trashing = delCount > 0 && batch.rejectedDeletionAction == .moveToTrash
                Button {
                    if deleting {
                        showPermanentDeleteConfirm = true
                    } else {
                        Task { await batch.settleReview(lang: lang) }
                    }
                } label: {
                    Label(
                        confirmTitle(count: favCount, deleting: deleting, trashing: trashing),
                        systemImage: deleting || trashing ? "trash" : "square.and.arrow.down"
                    )
                }
                .labelStyle(.titleAndIcon)
                .liquidGlassProminentButton(tint: StudioStyle.tint)
                .disabled(favCount == 0 && !deleting && !trashing)
            }
        }
        .padding(20)
        .alert(
            zh ? "确认永久删除 \(delCount) 项照片？" : "Permanently delete \(delCount) photos?",
            isPresented: $showPermanentDeleteConfirm
        ) {
            Button(zh ? "取消" : "Cancel", role: .cancel) {}
            Button(zh ? "永久删除（不可恢复）" : "Permanently Delete", role: .destructive) {
                Task { await batch.settleReview(lang: lang) }
            }
        } message: {
            Text(
                zh
                    ? "将从磁盘彻底删除这 \(delCount) 项（含配对共 \(delFileCount) 个文件，约 \(ByteCountFormatter.string(fromByteCount: Int64(delBytes), countStyle: .file))），不经过废纸篓且无法恢复。保留的 \(favCount) 张会加入「已导入照片」，待定的 \(pendingCount) 张保持不动。"
                    : "This permanently erases \(delCount) items (\(delFileCount) files) without Trash and cannot be undone. Your \(favCount) kept photos will be imported and \(pendingCount) pending photos remain untouched."
            )
        }
    }

    private func confirmTitle(count: Int, deleting: Bool, trashing: Bool) -> String {
        if deleting {
            if count == 0 { return zh ? "永久删除…" : "Permanently Delete…" }
            return zh ? "导入 \(count) 张并永久删除跳过的照片…" : "Import \(count) & Delete Skipped Photos…"
        }
        if trashing {
            if count == 0 { return zh ? "移到废纸篓" : "Move to Trash" }
            return zh ? "导入 \(count) 张并将跳过的照片移到废纸篓" : "Import \(count) & Trash Skipped Photos"
        }
        return zh ? "确认导入 \(count) 张" : "Import \(count)"
    }
}
