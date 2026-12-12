import SwiftUI

struct PhotoImportProgressView: View {
    let progress: PhotoImportProgress
    let language: AppLanguage
    private var zh: Bool { language == .zhCN }

    private var title: String {
        switch progress.phase {
        case .reading where progress.total == 0:
            zh ? "正在查找照片…" : "Finding photos…"
        case .reading where progress.completed == progress.total:
            zh ? "正在整理分组…" : "Grouping photos…"
        case .reading:
            zh ? "正在读取照片…" : "Reading photos…"
        case .copying where progress.completed == progress.total:
            zh ? "正在完成复制…" : "Finishing copy…"
        case .copying:
            zh ? "正在复制照片…" : "Copying photos…"
        case .saving:
            zh ? "正在保存到「已导入照片」…" : "Saving to Imported Photos…"
        case .trashing:
            zh ? "正在移到废纸篓…" : "Moving to Trash…"
        case .deleting:
            zh ? "正在永久删除…" : "Deleting permanently…"
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if progress.total > 0 {
                    Text(zh ? "\(progress.completed) / \(progress.total) 张" : "\(progress.completed) / \(progress.total)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            if progress.total > 0 {
                ProgressView(value: Double(progress.completed), total: Double(progress.total))
                    .accessibilityLabel(title)
            } else {
                ProgressView().progressViewStyle(.linear).accessibilityLabel(title)
            }
        }
        .tint(StudioStyle.tint)
    }
}
