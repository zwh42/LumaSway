#if os(macOS)
import AppKit
#endif
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Both Vision requests operate on the already oriented, uncropped renderOriginal frame.
/// No model or Vision observation is needed to replay the resulting project.
enum VisionMask: CaseIterable, Sendable, Identifiable {
    case subject, people, manual
    var id: Self { self }
    enum Failure: Error { case notFound, invalidMask, encode }

    func title(_ zh: Bool) -> String {
        switch self {
        case .subject: zh ? "主体" : "Subject"
        case .people: zh ? "人物" : "People"
        case .manual: zh ? "手绘" : "Paint"
        }
    }

    func generate(from original: CGImage) throws -> CGImage {
        let handler = VNImageRequestHandler(cgImage: original, orientation: .up)
        let buffer: CVPixelBuffer
        switch self {
        case .manual:
            return try MaskBrush.blank(width: original.width, height: original.height)
        case .subject:
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.notFound }
            buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        case .people:
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([request])
            guard let result = request.results?.first else { throw Failure.notFound }
            buffer = result.pixelBuffer
        }
        return try Self.coverage(buffer, width: original.width, height: original.height)
    }

    /// Treat values as linear coverage, bypassing any display gamma or ICC conversion.
    static func coverage(_ source: CVPixelBuffer, width: Int, height: Int) throws -> CGImage {
        let w = CVPixelBufferGetWidth(source), h = CVPixelBufferGetHeight(source)
        let row = CVPixelBufferGetBytesPerRow(source), format = CVPixelBufferGetPixelFormatType(source)
        guard w > 0, h > 0, width > 0, height > 0,
              CVPixelBufferLockBaseAddress(source, .readOnly) == kCVReturnSuccess else { throw Failure.invalidMask }
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(source) else { throw Failure.invalidMask }
        let gray = CGColorSpaceCreateDeviceGray()
        guard let image = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                    space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let bytes = image.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.invalidMask }
        var peak: UInt8 = 0
        for y in 0..<h {
            let line = base.advanced(by: y * row)
            for x in 0..<w {
                let value: UInt8
                switch format {
                case kCVPixelFormatType_OneComponent8:
                    value = line.load(fromByteOffset: x, as: UInt8.self)
                case kCVPixelFormatType_OneComponent32Float:
                    let probability = line.load(fromByteOffset: x * 4, as: Float.self)
                    guard probability.isFinite else { throw Failure.invalidMask }
                    value = UInt8((min(1, max(0, probability)) * 255).rounded())
                default: throw Failure.invalidMask
                }
                bytes[y * w + x] = value
                peak = max(peak, value)
            }
        }
        guard peak >= 128 else { throw Failure.notFound }
        guard let mask = image.makeImage() else { throw Failure.invalidMask }
        if w == width && h == height { return mask }
        guard let resized = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw Failure.invalidMask }
        resized.interpolationQuality = .high
        resized.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let output = resized.makeImage() else { throw Failure.invalidMask }
        return output
    }

    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.encode
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encode }
        return data as Data
    }
}

#if os(macOS)
struct VisionMaskView: View {
    let vm: EditorViewModel
    private struct Request: Identifiable {
        let id = UUID()
        let kind: VisionMask
        let original: CGImage
        let revision: UInt64
    }
    @State private var request: Request?
    private var zh: Bool { vm.language == .zhCN }

    var body: some View {
        HStack(spacing: 6) {
            StudioGlyph(name: AdjustmentIcon.symbol(for: "look.mask"))
            Text(zh ? "蒙版" : "Mask").foregroundStyle(.secondary)
            ForEach(VisionMask.allCases) { kind in
                Button {
                    guard let original = vm.canvas.originalImage, let project = vm.inspect else { return }
                    request = Request(kind: kind, original: original, revision: project.currentRevision)
                } label: {
                    Text(kind.title(zh)).frame(maxWidth: .infinity)
                }
                .accessibilityLabel((zh ? "生成蒙版 · " : "Generate mask · ") + kind.title(zh))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .controlSize(.small)
        .disabled(!vm.canAdjust || vm.readingLook || vm.isGeneratingAI || vm.canvas.originalImage == nil)
        .sheet(item: $request) { job in
            VisionMaskPreview(vm: vm, kind: job.kind, original: job.original, revision: job.revision)
        }
    }
}

private struct VisionMaskPreview: View {
    let vm: EditorViewModel
    let kind: VisionMask
    let original: CGImage
    let revision: UInt64
    @Environment(\.dismiss) private var dismiss
    @State private var brush: MaskBrush?
    private var activeKind: VisionMask { failure == nil || brush == nil ? kind : .manual }
    private var mask: CGImage? {
        guard let brush, activeKind != .manual || brush.strokeCount > 0 else { return nil }
        return brush.image
    }
    @State private var failure: String?
    @State private var busy = false
    @State private var saveError: String?
    private var zh: Bool { vm.language == .zhCN }
    private var name: String { activeKind.title(zh) + (zh ? "蒙版" : " mask") + ".png" }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(activeKind.title(zh) + (zh ? "蒙版" : " mask")).font(.title3.bold())
            if brush != nil {
                MaskBrushEditor(brush: $brush, original: original, zh: zh).disabled(busy)
                Text(zh ? "在原片或蒙版上涂抹。白色应用全部调色，黑色保留原片。应用后可反相或移除。"
                        : "Paint on the photo or mask. White applies all edits. Black preserves the original. Invert or remove after applying.")
                    .font(.caption).foregroundStyle(.secondary).frame(width: 648, alignment: .leading)
            } else {
                HStack(spacing: 8) {
                    Image(decorative: original, scale: 1).resizable().scaledToFit().frame(width: 320, height: 310)
                    Group {
                        if let failure {
                            VStack {
                                Text(failure).multilineTextAlignment(.center)
                                Button(zh ? "从空白蒙版开始" : "Start with a blank mask") {
                                    if let blank = try? MaskBrush.blank(width: original.width, height: original.height) {
                                        brush = MaskBrush(blank)
                                    }
                                }
                            }
                        } else {
                            ProgressView(zh ? "正在准备蒙版…" : "Preparing mask…")
                        }
                    }.frame(width: 320, height: 310)
                }
            }
            if let saveError {
                Text(saveError).font(.caption).frame(width: 548, alignment: .leading)
            }
            HStack {
                Button(zh ? "存储 PNG…" : "Save PNG…") {
                    guard let mask else { return }
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.png]
                    panel.nameFieldStringValue = name
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    let path = url.resolvingSymlinksInPath().standardizedFileURL.path
                    guard let project = vm.inspect, vm.canvas.originalImage === original,
                          let file = vm.canvas.originalFile,
                          path.caseInsensitiveCompare(file.resolvingSymlinksInPath().standardizedFileURL.path) != .orderedSame,
                          !path.lowercased().hasPrefix(URL(filePath: project.projectPath).resolvingSymlinksInPath().standardizedFileURL.path.lowercased() + "/") else {
                        saveError = zh ? "请另选项目外的文件，保留原片。" : "Choose a separate file outside the project."
                        return
                    }
                    do {
                        try VisionMask.png(mask).write(to: url, options: .atomic)
                        saveError = nil
                    } catch { saveError = error.localizedDescription }
                }.disabled(mask == nil || busy)
                Spacer()
                Button(zh ? "取消" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
                Button(zh ? "应用蒙版" : "Apply mask") {
                    guard let mask, !busy else { return }
                    busy = true
                    Task {
                        defer { busy = false; dismiss() }
                        guard vm.canvas.originalImage === original, vm.inspect?.currentRevision == revision,
                              vm.canAdjust, !vm.readingLook, !vm.isGeneratingAI else {
                            vm.errorMessage = zh ? "照片已更改，请重新生成蒙版。" : "The photo changed. Generate the mask again."
                            return
                        }
                        do {
                            let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
                            defer { try? FileManager.default.removeItem(at: dir) }
                            let file = dir.appending(path: name)
                            try VisionMask.png(mask).write(to: file, options: .atomic)
                            await vm.importLook(.mask, at: file)
                        } catch { vm.errorMessage = error.localizedDescription }
                    }
                }.keyboardShortcut(.defaultAction).disabled(mask == nil || busy)
            }
        }
        .padding(20)
        .interactiveDismissDisabled(busy)
        .task {
            let input = original, mode = kind
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try mode.generate(from: input)
                }.value
                if !Task.isCancelled { brush = MaskBrush(result) }
            } catch VisionMask.Failure.notFound {
                failure = zh ? "未检测到清晰的目标。" : "No clear subject detected."
            } catch {
                failure = zh ? "本机识别失败，可导入灰度 PNG。" : "Detection failed. Import a grayscale PNG instead."
            }
        }
    }
}
#endif
