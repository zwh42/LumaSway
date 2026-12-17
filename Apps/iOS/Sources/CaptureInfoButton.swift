import SwiftUI

/// Keep the AF box a fixed screen size, even while the photograph is magnified.
enum CameraFocusViewport {
    static func location(_ point: CGPoint, image: CGSize, viewport: CGSize, scale: CGFloat, offset: CGSize) -> CGPoint? {
        guard image.width > 0, image.height > 0, viewport.width > 0, viewport.height > 0,
              (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
        let fit = min(viewport.width / image.width, viewport.height / image.height) * scale
        let x = viewport.width / 2 + (point.x - 0.5) * image.width * fit + offset.width
        let y = viewport.height / 2 + (point.y - 0.5) * image.height * fit + offset.height
        guard (0...viewport.width).contains(x), (0...viewport.height).contains(y) else { return nil }
        return CGPoint(x: x, y: y)
    }
}

struct CaptureInfoButton: View {
    let project: ProjectInspect
    let language: AppLanguage
    @Binding var cameraPoint: CGPoint?
    @Binding var showsHistogram: Bool
    let pointVisibleInCrop: Bool

    @State private var showingInfo = false
    @State private var capture: IngestPhotoMetadata?
    @State private var fileSize: Int?
    @State private var readFailed = false

    private var title: String { language.text("Capture details", "拍摄信息") }
    private var original: URL {
        if project.portable {
            return URL(fileURLWithPath: project.projectPath, isDirectory: true).appending(path: project.originalPath)
        }
        return URL(fileURLWithPath: project.originalPath)
    }

    var body: some View {
        Button { showingInfo = true } label: {
            Image(systemName: cameraPoint == nil ? "info.circle" : "info.circle.fill")
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .photoGlass(in: Circle(), interactive: true)
        .accessibilityLabel(title)
        .accessibilityIdentifier("editor.captureInfo")
        .sheet(isPresented: $showingInfo) {
            NavigationStack {
                List {
                    Toggle(language.text("Show RGB histogram", "显示 RGB 直方图"), isOn: $showsHistogram)
                        .accessibilityIdentifier("editor.histogram")
                    if let capture {
                        focusSection(capture)
                        Section(language.text("Original photo", "原片记录")) {
                            ForEach(capture.captureRows(language)) { row in
                                LabeledContent(row.title, value: row.value)
                                    .monospacedDigit()
                            }
                        }
                    } else if readFailed {
                        Text(language.text("Couldn’t read the original’s capture details.", "无法读取原片的拍摄信息。"))
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView(language.text("Reading capture details…", "正在读取拍摄信息…"))
                    }
                    Section(language.text("Source", "输入来源")) {
                        LabeledContent(language.text("File", "文件"), value: original.lastPathComponent)
                        if let fileSize {
                            LabeledContent(language.text("File size", "文件大小"),
                                           value: fileSize.formatted(.byteCount(style: .file)))
                        }
                        LabeledContent(language.text("Decoded size", "解码尺寸"),
                                       value: "\(project.width) × \(project.height) px")
                        LabeledContent(language.text("Decoder", "解码器"), value: project.decoder)
                    }
                }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(language.text("Done", "完成")) { showingInfo = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .task(id: original) {
                guard capture == nil else { return }
                readFailed = false
                let url = original
                let (result, size) = await Task.detached(priority: .userInitiated) {
                    let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    return (try? RustSession.photoMetadata(at: url), size)
                }.value
                guard !Task.isCancelled else { return }
                capture = result
                fileSize = size
                readFailed = result == nil
            }
        }
    }

    @ViewBuilder
    private func focusSection(_ metadata: IngestPhotoMetadata) -> some View {
        Section {
            if let point = metadata.cameraFocusPoint {
                Toggle(language.text("Show camera AF point", "显示相机对焦点"), isOn: Binding(
                    get: { cameraPoint != nil },
                    set: { cameraPoint = $0 ? point : nil }
                ))
                .accessibilityIdentifier("editor.showCameraFocus")
                if cameraPoint != nil && !pointVisibleInCrop {
                    Text(language.text("The AF point is outside the current crop.", "对焦点在当前裁切范围外。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text(language.text("No camera AF point available.", "原片没有可读取的相机对焦点。"))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
