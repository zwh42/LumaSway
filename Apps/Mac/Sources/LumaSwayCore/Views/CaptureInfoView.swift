import SwiftUI

/// Keep the inspector and the AF overlay open across photos. Both read the exact same
/// record and neither changes the recipe. A late result never appears on a new frame.
struct CaptureInfoStage<Content: View>: View {
    let url: URL
    let language: AppLanguage
    var recipe: EditRecipe = .neutral
    var sourceSize: CGSize?
    @ViewBuilder let content: (CGPoint?) -> Content

    @State private var expanded = false
    @State private var showFocus = false
    @State private var result: (url: URL, metadata: IngestPhotoMetadata?, bytes: UInt64?)?

    private var zh: Bool { language == .zhCN }
    private var title: String { zh ? "拍摄信息" : "Photo Info" }

    var body: some View {
        let record = result?.url == url ? result : nil
        let point = record?.metadata?.cameraFocusPoint
        let projected = point.flatMap { af in
            if let sourceSize { return recipe.projectedFocusPoint(af, sourceSize: sourceSize) }
            return af
        }
        content(showFocus ? projected : nil)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    if expanded {
                        panel(record?.metadata, bytes: record?.bytes, loading: record == nil,
                              outsideCrop: point != nil && projected == nil)
                    }
                    Button {
                        expanded.toggle()
                    } label: {
                        Label(title, systemImage: "info.circle")
                            .font(.system(size: 12, weight: .medium))
                            .labelStyle(.titleAndIcon)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .foregroundStyle(expanded ? StudioStyle.onTint : StudioStyle.tint)
                            .background(expanded ? StudioStyle.tint : StudioStyle.panel, in: Capsule())
                            .overlay(Capsule().strokeBorder(.primary.opacity(0.14)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(zh ? "查看原片的拍摄参数和对焦点" : "View the original camera settings and focus point")
                    .accessibilityAddTraits(expanded ? .isSelected : [])
                }
                .padding(12)
            }
            .task(id: expanded || showFocus ? url : nil) {
                guard expanded || showFocus else { return }
                if result?.url == url, result?.metadata != nil { return }
                result = nil
                // Avoid starting an original-file read for each skipped photo during key repeat.
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled else { return }
                let source = url
                let data = await Task.detached(priority: .userInitiated) {
                    let info = try? RustSession.photoMetadata(at: source)
                    let bytes = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    return (info, bytes.flatMap(UInt64.init(exactly:)))
                }.value
                guard !Task.isCancelled else { return }
                result = (source, data.0, data.1)
            }
    }

    private func panel(_ metadata: IngestPhotoMetadata?, bytes: UInt64?, loading: Bool, outsideCrop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: url.lastPathComponent)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).truncationMode(.middle)
                .help(url.lastPathComponent)
            Divider()
            if let metadata {
                let details = CaptureInfoDetails(metadata: metadata, language: language,
                                                 showFocus: $showFocus, bytes: bytes, outsideCrop: outsideCrop)
                ViewThatFits(in: .vertical) {
                    details.fixedSize(horizontal: false, vertical: true)
                    ScrollView { details.padding(.trailing, 6) }
                }
            } else if loading {
                ProgressView().controlSize(.small)
            } else {
                Text(zh ? "无法读取原片的拍摄信息。" : "Couldn’t read the original photo’s metadata.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: 300, alignment: .leading)
        .background(StudioStyle.panel, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.14)))
        .frame(maxHeight: 398, alignment: .bottomLeading)
    }
}

/// The same readout appears in the review inspector, Compare, library and darkroom.
struct CaptureInfoDetails: View {
    let metadata: IngestPhotoMetadata
    let language: AppLanguage
    @Binding var showFocus: Bool
    var bytes: UInt64?
    var outsideCrop = false
    var includesAnalysis = false
    var paired = false

    private var zh: Bool { language == .zhCN }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $showFocus) {
                Label(includesAnalysis ? (zh ? "对焦点与检测框" : "Focus and detections")
                      : (zh ? "显示相机对焦点" : "Show camera AF point"), systemImage: "viewfinder")
            }
            .toggleStyle(.checkbox)
            .tint(StudioStyle.tint)
            .disabled(!includesAnalysis && metadata.cameraFocusPoint == nil && !showFocus)

            if metadata.cameraFocusPoint == nil {
                Text(zh ? "未读到相机记录的对焦点。" : "No camera AF coordinates available.")
                    .foregroundStyle(.secondary)
            } else if outsideCrop {
                Text(zh ? "对焦点在当前画面之外。按住照片查看原片。" :
                        "The AF point is outside this crop. Hold the photo to see the original.")
                    .foregroundStyle(.secondary)
            }
            if includesAnalysis && showFocus {
                Text(zh ? "方框为相机对焦点，圆圈和虚线框分别为检测到的眼睛和主体。" :
                         "Square for camera AF, circle for a detected eye, dashed box for a detected subject.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            ForEach(metadata.captureRows(language)) { row in
                valueRow(row.title, row.value)
            }
            if let bytes {
                valueRow(paired ? (zh ? "合计大小" : "Pair size") : (zh ? "文件大小" : "File size"),
                         ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file))
            }
        }
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func valueRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: title).foregroundStyle(.secondary).layoutPriority(1)
            Spacer(minLength: 0)
            Text(verbatim: value)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A fixed visual locator, independent of any AF region dimensions or analysis scores.
struct CameraFocusMark: View {
    let point: CGPoint

    var body: some View {
        GeometryReader { proxy in
            let size = min(32, max(18, min(proxy.size.width, proxy.size.height) * 0.08))
            RoundedRectangle(cornerRadius: 3)
                .stroke(.black.opacity(0.82), lineWidth: 3.5)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white, lineWidth: 1.6))
                .frame(width: size, height: size)
                .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .clipped()
    }
}
