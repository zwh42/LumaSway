import SwiftUI

/// The live preview and the inspector share the selected photo and its camera
/// metadata. Group recommendations are advisory and never change a user mark.
struct LibraryReviewInspector: View {
    let photo: LibraryPhoto
    let result: LibraryReviewResult?
    let fallbackMetadata: IngestPhotoMetadata?
    let running: Bool
    let language: AppLanguage
    @Binding var showFocus: Bool
    let goToRecommendation: () -> Void

    private var zh: Bool { language == .zhCN }
    private var metadata: IngestPhotoMetadata? { result?.item.metadata ?? fallbackMetadata }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if photo.isAvailable {
                    ReviewPreviewHistogram(url: photo.previewURL, lang: language)
                        .id(photo.sourceFiles)
                    Divider()
                    if let result, result.groupCount > 1, result.recommendedID != nil {
                        recommendation(result)
                        Divider()
                    }
                    focusAndQuality
                    Divider()
                    capture
                } else {
                    Label(zh ? "原片离线" : "Original Offline", systemImage: "externaldrive.badge.questionmark")
                        .fontWeight(.semibold)
                    Text(zh ? "连接原片所在的设备后可查看直方图和对焦信息。" :
                            "Reconnect the original to see the histogram and focus information.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .background(StudioStyle.panel)
    }

    private func recommendation(_ review: LibraryReviewResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                let title = review.isRecommended ? (zh ? "本组推荐" : "Recommended") : (zh ? "同组比较" : "In This Group")
                Label(title, systemImage: review.isRecommended ? "crown" : "rectangle.stack")
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Text(zh ? "同组 \(review.groupCount) 张" : "\(review.groupCount) photos")
                    .foregroundStyle(.secondary)
            }
            if let guidance = review.guidance(language) {
                Text(guidance).fixedSize(horizontal: false, vertical: true)
            }
            if !review.isRecommended {
                Button(zh ? "查看推荐照片" : "View Recommendation", systemImage: "crown", action: goToRecommendation)
                    .labelStyle(.titleAndIcon)
                    .controlSize(.small)
            }
        }
    }

    private var focusAndQuality: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(zh ? "对焦与清晰度" : "Focus and Detail", systemImage: "viewfinder")
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Toggle(zh ? "显示标记" : "Overlays", isOn: $showFocus)
                    .toggleStyle(.checkbox).controlSize(.small)
                    .help(zh ? "显示相机对焦点和检测框" : "Show camera focus and detected subjects")
            }

            if let metadata {
                if let point = metadata.cameraFocusPoint {
                    Label(String(format: zh ? "相机对焦点  X %.0f%% · Y %.0f%%" : "Camera AF  X %.0f%% · Y %.0f%%",
                                 point.x * 100, point.y * 100), systemImage: "square")
                } else {
                    Text(zh ? "未读到相机对焦点" : "No camera AF point recorded").foregroundStyle(.secondary)
                }
            }

            if let item = result?.item, item.fingerprint.hasVisualFeatures {
                let triage = item.triage
                if showFocus {
                    HStack(spacing: 12) {
                        if triage.subjectBoxNorm != nil {
                            Label(zh ? "检测主体" : "Detected subject", systemImage: "rectangle.dashed")
                        }
                        if triage.eyePointNorm != nil {
                            Label(zh ? "眼睛" : "Eye", systemImage: "circle")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                if item.fingerprint.fingerprintSource == "raw-embedded-preview" {
                    Text(zh ? "以下测量基于 RAW 内嵌预览" : "Measured on the embedded RAW preview")
                        .font(.caption).foregroundStyle(.secondary)
                }
                score(metadata?.cameraFocusPoint == nil ? (zh ? "局部锐度" : "Local sharpness") :
                        (zh ? "对焦区锐度" : "AF sharpness"), triage.focusRoiSharpness)
                if let eye = triage.eyeDetail {
                    score(zh ? "眼部锐度" : "Eye sharpness", eye.sharpness)
                }
                score(zh ? "运动模糊风险" : "Motion blur risk", triage.motionBlurScore)
                if let local = triage.focusExposure {
                    let title = local.source == .cameraAf ? (zh ? "对焦区" : "AF area") : (zh ? "显著区" : "Salient area")
                    Text(String(format: zh ? "%@近黑 %.1f%% · 近白 %.1f%%" : "%@ · Near black %.1f%% · white %.1f%%",
                                title, local.shadowClipPct, local.highlightClipPct))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let issue = triage.primaryIssue {
                    Label(issue.reason(language), systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(running ? (zh ? "正在分析清晰度…" : "Analyzing detail…") :
                        (zh ? "没有可用的清晰度数据" : "No sharpness data available"))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func score(_ title: String, _ value: Float) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.secondary).fixedSize()
            ProgressView(value: Double(value), total: 100)
                .progressViewStyle(.linear)
                .controlSize(.small)
                .accessibilityHidden(true)
            Text(String(format: "%.0f / 100", value)).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(zh ? "拍摄信息" : "Photo Info", systemImage: "camera")
                .fontWeight(.semibold)
            if let metadata {
                let settings = [
                    metadata.focalLengthMm.map { String(format: "%.5g mm", $0) },
                    metadata.fNumber.map { String(format: "f/%.3g", $0) },
                    metadata.exposureTime,
                    metadata.iso.map { "ISO \($0)" }
                ].compactMap { $0 }
                if !settings.isEmpty {
                    Text(settings.joined(separator: "  ·  ")).fontWeight(.medium)
                } else {
                    Text(zh ? "未读到曝光参数" : "No exposure settings available").foregroundStyle(.secondary)
                }
                if let camera = metadata.cameraModel ?? metadata.cameraMake { Text(camera) }
                if let lens = metadata.lensModel { Text(lens).foregroundStyle(.secondary) }

                let rows = metadata.captureRows(language)
                if !rows.isEmpty {
                    DisclosureGroup(zh ? "全部拍摄参数" : "All Camera Settings") {
                        ForEach(rows) { row in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(row.title).foregroundStyle(.secondary).layoutPriority(1)
                                Spacer(minLength: 0)
                                Text(row.value).multilineTextAlignment(.trailing).textSelection(.enabled)
                            }
                            .accessibilityElement(children: .combine)
                            .padding(.top, 3)
                        }
                    }
                    .padding(.top, 2)
                }
            } else {
                Text(running ? (zh ? "正在读取拍摄信息…" : "Reading camera settings…") :
                        (zh ? "未读到拍摄信息" : "No camera settings available"))
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
