#if os(macOS)
import AppKit
#endif
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Vision requests operate on the already oriented, uncropped renderOriginal frame.
/// No model or Vision observation is needed to replay the resulting project.
enum VisionMask: CaseIterable, Sendable, Identifiable {
    case subject, people, face, manual, current
    var id: Self { self }
    enum Failure: Error { case notFound, invalidMask, encode }

    func title(_ zh: Bool) -> String {
        switch self {
        case .subject: zh ? "主体" : "Subject"
        case .face: zh ? "面部" : "Face"
        case .people: zh ? "人物" : "People"
        case .current: zh ? "续绘" : "Refine"
        case .manual: zh ? "手绘" : "Paint"
        }
    }

    func generate(from original: CGImage) throws -> CGImage {
        let handler = VNImageRequestHandler(cgImage: original, orientation: .up)
        let buffer: CVPixelBuffer
        switch self {
        case .current: throw Failure.invalidMask
        case .manual:
            #if LUMASWAY_MASK_HELPER
            throw Failure.invalidMask
            #else
            return try MaskBrush.blank(width: original.width, height: original.height)
            #endif
        case .subject:
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.notFound }
            buffer = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        case .people, .face:
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            request.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try handler.perform([request])
            guard let result = request.results?.first else { throw Failure.notFound }
            buffer = result.pixelBuffer
        }
        let matte = try Self.coverage(buffer, width: original.width, height: original.height)
        guard self == .face else { return matte }
        let landmarks = VNDetectFaceLandmarksRequest()
        try handler.perform([landmarks])
        return try Self.faces(landmarks.results ?? [], in: matte)
    }

    /// Vision points and Core Graphics paths both use the lower left origin.
    /// Restrict each face to the person matte and keep brows, eyes and lips clear.
    static func faces(_ faces: [VNFaceObservation], in matte: CGImage) throws -> CGImage {
        let w = matte.width, h = matte.height
        let size = CGSize(width: w, height: h)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { throw Failure.invalidMask }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(origin: .zero, size: size))
        for face in faces {
            guard let lm = face.landmarks, let contour = lm.faceContour, contour.pointCount > 4,
                  let left = lm.leftEye, let right = lm.rightEye, let lips = lm.outerLips else { continue }
            let box = VNImageRectForNormalizedRect(face.boundingBox, w, h)
            let edge = max(1, box.width * 0.025)
            let outline = CGMutablePath()
            outline.addLines(between: contour.pointsInImage(imageSize: size))
            outline.addQuadCurve(to: contour.pointsInImage(imageSize: size)[0],
                control: CGPoint(x: box.midX, y: box.maxY + box.height * 0.08))
            outline.closeSubpath()
            ctx.saveGState()
            ctx.addPath(outline)
            ctx.clip()
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            for i in (1...6).reversed() {
                ctx.addPath(outline)
                ctx.setStrokeColor(gray: CGFloat(i - 1) / 6, alpha: 1)
                ctx.setLineWidth(edge * CGFloat(i) / 3)
                ctx.strokePath()
            }
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.setStrokeColor(gray: 0, alpha: 1)
            ctx.setLineWidth(2 * edge)
            for region in [left, right, lips, lm.leftEyebrow, lm.rightEyebrow].compactMap({ $0 }) {
                ctx.addLines(between: region.pointsInImage(imageSize: size))
                ctx.closePath()
                ctx.drawPath(using: .fillStroke)
            }
            ctx.restoreGState()
        }
        guard let dest = ctx.data?.assumingMemoryBound(to: UInt8.self),
              let data = matte.dataProvider?.data, let src = CFDataGetBytePtr(data) else { throw Failure.invalidMask }
        var count = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                dest[i] = min(dest[i], src[y * matte.bytesPerRow + x])
                if dest[i] >= 128 { count += 1 }
            }
        }
        guard count > 8, let result = ctx.makeImage() else { throw Failure.notFound }
        return result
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

    #if !LUMASWAY_MASK_HELPER
    struct Skipped: Error {
        let quality: SelectionQuality
        func message(_ zh: Bool) -> String {
            let reason = quality.explanation(zh) ?? ""
            let share = quality.coverage.formatted(.percent.precision(.fractionLength(1)))
            return zh ? "已跳过自动蒙版。\(reason)（覆盖 \(share)）。请尝试手绘。" :
                "Skipped automatic mask. \(reason) (\(share) coverage). Try painting instead."
        }
    }

    func checkedSelection(from image: CGImage) throws -> CGImage {
        let result = try generate(from: image)
        if self != .manual && self != .current {
            let quality = try RustSession.selectionQuality(result)
            if quality.skip != nil { throw Skipped(quality: quality) }
        }
        return result
    }
    #endif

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

#if !LUMASWAY_MASK_HELPER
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
            ForEach(VisionMask.allCases.filter { $0 != .current || vm.inspect?.recipe.lookMask != nil }) { kind in
                Button {
                    guard let original = vm.canvas.originalImage, let project = vm.inspect else { return }
                    request = Request(kind: kind, original: original, revision: project.currentRevision)
                } label: {
                    Text(kind.title(zh)).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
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
            let input = original, mode = kind, session = vm.lookToolsSession
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    if mode == .current, let session {
                        return try session.currentMask(width: input.width, height: input.height)
                    }
                    return try mode.checkedSelection(from: input)
                }.value
                if !Task.isCancelled { brush = MaskBrush(result) }
            } catch let error as VisionMask.Skipped {
                failure = error.message(zh)
            } catch VisionMask.Failure.notFound {
                failure = zh ? "未检测到清晰的目标。" : "No clear subject detected."
            } catch {
                failure = zh ? "本机识别失败，可导入灰度 PNG。" : "Detection failed. Import a grayscale PNG instead."
            }
        }
    }
}
#endif
#endif
