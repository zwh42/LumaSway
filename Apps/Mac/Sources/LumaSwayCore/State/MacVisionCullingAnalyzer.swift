import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
@preconcurrency import Vision

/// On-device Apple Silicon Vision refinement engine (macOS 15+, 100% offline, zero-LLM).
///
/// Augments Rust's deterministic `QualityTriage` with:
/// - Face & eye landmark localization (`VNDetectFaceLandmarksRequest` + `VNDetectFaceCaptureQualityRequest`)
/// - Foreground subject mask isolation (`VNGenerateForegroundInstanceMaskRequest`) for bokeh-safe focus scoring
/// - Attention saliency (`VNGenerateAttentionBasedSaliencyImageRequest`)
/// - macOS 15 native utility/throwaway detection (`CalculateImageAestheticsScoresRequest`)
public enum MacVisionCullingAnalyzer {
    private static let analysisMaxEdge: Int = 1024

    public struct ItemRefinement: Sendable {
        public let itemId: String
        public let triage: QualityTriage
    }

    /// Refine a batch of items concurrently on background threads, reporting progress as items finish.
    public static func refineBatch(
        items: [IngestPhotoItem],
        maxConcurrency: Int = 4,
        onBatchUpdate: @escaping @MainActor @Sendable ([ItemRefinement], Int, Int) async -> Void
    ) async {
        let total = items.count
        guard total > 0 else { return }

        let limit = max(1, min(maxConcurrency, ProcessInfo.processInfo.activeProcessorCount))
        var completed = 0
        var pendingBatch: [ItemRefinement] = []
        pendingBatch.reserveCapacity(8)

        await withTaskGroup(of: ItemRefinement?.self) { group in
            var nextIdx = 0

            func enqueueNext() {
                guard nextIdx < total, !Task.isCancelled else { return }
                let item = items[nextIdx]
                nextIdx += 1
                group.addTask(priority: .utility) {
                    guard !Task.isCancelled else { return nil }
                    let refined = await refineSingle(item: item)
                    return ItemRefinement(itemId: item.id, triage: refined)
                }
            }

            for _ in 0..<min(limit, total) {
                enqueueNext()
            }

            for await result in group {
                if Task.isCancelled { break }
                completed += 1
                if let result {
                    pendingBatch.append(result)
                }
                if pendingBatch.count >= 4 || completed == total {
                    let flush = pendingBatch
                    pendingBatch.removeAll(keepingCapacity: true)
                    await onBatchUpdate(flush, completed, total)
                }
                enqueueNext()
            }
        }
    }

    /// Refine a single photo item using local Apple Vision requests on a fast hardware thumbnail.
    public static func refineSingle(item: IngestPhotoItem) async -> QualityTriage {
        var triage = item.triage
        guard let cgImage = loadOrientedPreviewCGImage(url: item.previewURL, maxEdge: analysisMaxEdge) else {
            return triage
        }
        guard let gray = extractGrayscaleBuffer(from: cgImage) else {
            return triage
        }

        guard !Task.isCancelled else { return triage }
        // 1. Run synchronous VNImageRequestHandler requests (Faces, Foreground Mask, Attention Saliency).
        let faceLandmarksReq = VNDetectFaceLandmarksRequest()
        let faceQualityReq = VNDetectFaceCaptureQualityRequest()
        let fgMaskReq = VNGenerateForegroundInstanceMaskRequest()
        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        // Perform independently so an unsupported mask on an abstract frame never aborts face/saliency.
        try? handler.perform([faceLandmarksReq, faceQualityReq, saliencyReq])
        guard !Task.isCancelled else { return triage }
        try? handler.perform([fgMaskReq])

        guard !Task.isCancelled else { return triage }
        // 2. macOS 15 native aesthetics / utility-shot check.
        var isUtilityShot = false
        var aestheticsScore: Float?
        if let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: cgImage) {
            isUtilityShot = aesthetics.isUtility
            aestheticsScore = aesthetics.overallScore
        }

        // Remove any prior apple-vision issues so re-running is idempotent.
        triage.issues.removeAll { $0.source == "apple-vision" }

        // --- A. Face & Eye Focus Analysis ---
        let faceObservations = faceLandmarksReq.results ?? []
        triage.faceCount = UInt32(faceObservations.count)
        triage.eyePointNorm = nil
        triage.eyeDetail = nil
        let primaryFace = faceObservations.max(by: {
            ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
        })
        let primaryFaceQuality: Float? = (faceQualityReq.results ?? [])
            .max(by: {
                ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
            })?
            .faceCaptureQuality

        var detectedSubjectBox: [Float]? = triage.subjectBoxNorm
        var detectedInspectPoint: [Float]? = triage.inspectPointNorm
        var visionDetectedClearSubject = false
        var subjectSharpness: Float?
        var backgroundSharpness: Float?

        if let face = primaryFace, (face.boundingBox.width * face.boundingBox.height) >= 0.004 {
            let faceRectTL = visionRectToTopLeft(face.boundingBox)
            detectedSubjectBox = [
                Float(faceRectTL.minX),
                Float(faceRectTL.minY),
                Float(faceRectTL.width),
                Float(faceRectTL.height)
            ]
            visionDetectedClearSubject = true

            let eyeCenterTL = extractEyeCenterTopLeft(face: face, faceRectTL: faceRectTL)
            let af = item.metadata.focusPointNorm
            let afPoint = af.flatMap { point -> CGPoint? in
                guard point.count == 2 else { return nil }
                return CGPoint(x: Double(point[0]), y: Double(point[1]))
            }
            if let afPoint, faceRectTL.insetBy(dx: -0.08, dy: -0.08).contains(afPoint) {
                detectedInspectPoint = af
            } else {
                detectedInspectPoint = [Float(eyeCenterTL.x), Float(eyeCenterTL.y)]
            }

            let eyePadX = max(0.04, faceRectTL.width * 0.35)
            let eyePadY = max(0.035, faceRectTL.height * 0.24)
            let eyeRect = CGRect(
                x: max(0, eyeCenterTL.x - eyePadX),
                y: max(0, eyeCenterTL.y - eyePadY),
                width: min(1.0, eyePadX * 2.0),
                height: min(1.0, eyePadY * 2.0)
            )
            let eyeSharp = computeRectSharpness(gray: gray, rectTL: eyeRect)
            let faceSharp = computeRectSharpness(gray: gray, rectTL: faceRectTL)
            let chosenFaceSharp = max(eyeSharp, faceSharp)
            subjectSharpness = chosenFaceSharp
            triage.focusRoiSharpness = chosenFaceSharp

            // Keep the eye measurement separate from the wider face/focus score.
            let eyes = eyeRegions(face: face, faceRectTL: faceRectTL, image: gray)
            let eye = afPoint.flatMap { point in eyes.first { $0.rect.contains(point) } } ?? eyes.first
            if let eye {
                triage.eyePointNorm = [Float(eye.rect.midX), Float(eye.rect.midY)]
                if eye.canMeasureSharpness {
                    let ratios = eyes.compactMap(\.openness)
                    // Some Vision revisions report yaw but omit pitch for landmark observations.
                    let pitchIsAcceptable = face.pitch.map { abs($0.doubleValue) <= 0.40 } ?? true
                    let nearFrontal = abs(face.yaw?.doubleValue ?? .infinity) <= 0.40
                        && pitchIsAcceptable
                    triage.eyeDetail = EyeDetail(
                        sharpness: computeRectSharpness(gray: gray, rectTL: eye.rect),
                        openness: nearFrontal && ratios.count == 2 ? ratios : nil
                    )
                }
            }
        }

        // --- B. Foreground Instance Mask Subject & Bokeh Separation ---
        var foregroundCoverage: Float = 0
        var foregroundEdgeClipped = false
        if let maskObs = fgMaskReq.results?.first, !maskObs.allInstances.isEmpty,
           let maskBuffer = try? maskObs.generateScaledMaskForImage(
               forInstances: maskObs.allInstances,
               from: handler
           ) {
            let maskStats = analyzeForegroundMask(gray: gray, maskBuffer: maskBuffer)
            foregroundCoverage = maskStats.coverage
            foregroundEdgeClipped = maskStats.edgeClipped

            if maskStats.coverage >= 0.018 && maskStats.coverage <= 0.90 {
                visionDetectedClearSubject = true
                if primaryFace == nil, let bbox = maskStats.boundingBoxTL {
                    detectedSubjectBox = [
                        Float(bbox.minX),
                        Float(bbox.minY),
                        Float(bbox.width),
                        Float(bbox.height)
                    ]
                    if item.metadata.focusPointNorm == nil {
                        detectedInspectPoint = [Float(bbox.midX), Float(bbox.midY)]
                    }
                }
                if primaryFace == nil, let fgSharp = maskStats.foregroundSharpness {
                    if item.metadata.focusPointNorm != nil {
                        triage.focusRoiSharpness = max(triage.focusRoiSharpness, fgSharp)
                    } else {
                        triage.focusRoiSharpness = fgSharp
                    }
                    subjectSharpness = triage.focusRoiSharpness
                }
                backgroundSharpness = maskStats.backgroundSharpness
            }
        }

        // --- C. Attention Saliency Fallback ---
        let salientRects = saliencyReq.results?.first?.salientObjects ?? []
        if !visionDetectedClearSubject, let topSalient = salientRects.first {
            let tl = visionRectToTopLeft(topSalient.boundingBox)
            let area = Float(tl.width * tl.height)
            if area >= 0.025 && area <= 0.80 {
                detectedSubjectBox = [Float(tl.minX), Float(tl.minY), Float(tl.width), Float(tl.height)]
                if item.metadata.focusPointNorm == nil {
                    detectedInspectPoint = [Float(tl.midX), Float(tl.midY)]
                }
            }
        }

        triage.subjectBoxNorm = detectedSubjectBox
        triage.inspectPointNorm = detectedInspectPoint

        // --- D. Bokeh Protection & Refined Out-of-Focus / Unclear-Subject Verdicts ---
        let bgRef = backgroundSharpness ?? triage.medianGridSharpness
        if let subjSharp = subjectSharpness {
            if subjSharp >= 38.0 && subjSharp >= bgRef * 1.28 {
                triage.shallowDofProtected = true
                // Clear false-positive Rust blur/OOF alerts when Vision confirms a sharp foreground subject!
                triage.issues.removeAll {
                    $0.source == "rust-core" && ($0.kind == .outOfFocus || $0.kind == .motionBlur)
                }
            } else if !triage.shallowDofProtected {
                let faceLowQuality = (primaryFaceQuality ?? 1.0) < 0.24
                let backFocused = (bgRef >= 46.0 || triage.maxGridSharpness >= 50.0)
                    && subjSharp < max(bgRef, triage.maxGridSharpness) * 0.56
                    && subjSharp < 36.0
                let softEyes = primaryFace != nil && subjSharp < 27.0 && (faceLowQuality || triage.maxGridSharpness >= 32.0)

                if backFocused || softEyes {
                    triage.issues.removeAll { $0.source == "rust-core" && $0.kind == .outOfFocus }
                    let severity: IssueSeverity = (subjSharp < 22.0 || (softEyes && faceLowQuality)) ? .critical : .warning
                    let subjectZh = primaryFace != nil ? "人眼/面部" : "前景主体"
                    let subjectEn = primaryFace != nil ? "Face/eye" : "Foreground subject"
                    let reasonZh = backFocused
                        ? "\(subjectZh)失焦（锐度 \(Int(subjSharp.rounded()))），清晰焦点落在背景（\(Int(max(bgRef, triage.maxGridSharpness).rounded()))）"
                        : "\(subjectZh)对焦偏软（锐度 \(Int(subjSharp.rounded()))/100）"
                    let reasonEn = backFocused
                        ? "\(subjectEn) is out of focus (\(Int(subjSharp.rounded()))), while background is sharper (\(Int(max(bgRef, triage.maxGridSharpness).rounded())))"
                        : "\(subjectEn) appears soft (\(Int(subjSharp.rounded()))/100)"
                    triage.issues.append(
                        QualityIssue(
                            kind: .outOfFocus,
                            severity: severity,
                            confidence: min(0.96, max(0.55, (50.0 - subjSharp) / 45.0)),
                            reasonZh: reasonZh,
                            reasonEn: reasonEn,
                            source: "apple-vision"
                        )
                    )
                }
            }
        }

        // Subject clarity refinement
        if visionDetectedClearSubject && !(isUtilityShot && foregroundCoverage < 0.03) {
            let visionBoost: Float = primaryFace != nil ? 78.0 : (foregroundEdgeClipped ? 58.0 : 72.0)
            triage.subjectClarityScore = max(triage.subjectClarityScore, visionBoost)
            triage.issues.removeAll { $0.source == "rust-core" && $0.kind == .unclearSubject }
        } else if !visionDetectedClearSubject {
            let noSalient = salientRects.isEmpty
            let lowAesthetics = (aestheticsScore ?? 0.0) < -0.25
            if isUtilityShot || (noSalient && triage.subjectClarityScore < 42.0) || (lowAesthetics && triage.subjectClarityScore < 38.0) {
                triage.issues.removeAll { $0.source == "rust-core" && $0.kind == .unclearSubject }
                let severity: IssueSeverity = (isUtilityShot && (noSalient || triage.subjectClarityScore < 35.0)) ? .critical : .warning
                triage.subjectClarityScore = min(triage.subjectClarityScore, isUtilityShot ? 16.0 : 25.0)
                let reasonZh = isUtilityShot
                    ? "Apple Vision 判定为无明确主体或误拍废片（未识别前景主体）"
                    : "Apple Vision 未识别到清晰前景主体，画面主体不明"
                let reasonEn = isUtilityShot
                    ? "Apple Vision flagged as utility/throwaway frame with no clear foreground subject"
                    : "No distinct foreground subject detected by Apple Vision"
                triage.issues.append(
                    QualityIssue(
                        kind: .unclearSubject,
                        severity: severity,
                        confidence: isUtilityShot ? 0.88 : 0.68,
                        reasonZh: reasonZh,
                        reasonEn: reasonEn,
                        source: "apple-vision"
                    )
                )
            }
        }

        triage.maxSeverity = triage.issues.map(\.severity).max()
        triage.analysisSource = "rust-core+apple-vision"
        return triage
    }

    // MARK: - Image & Sharpness Helpers

    private struct GrayscaleBuffer {
        let width: Int
        let height: Int
        let luma: [Float]
    }

    private struct MaskStats {
        let coverage: Float
        let edgeClipped: Bool
        let boundingBoxTL: CGRect?
        let foregroundSharpness: Float?
        let backgroundSharpness: Float?
    }

    private static func loadOrientedPreviewCGImage(url: URL, maxEdge: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceShouldCacheImmediately: false
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }

    private static func extractGrayscaleBuffer(from cgImage: CGImage) -> GrayscaleBuffer? {
        let w = cgImage.width
        let h = cgImage.height
        guard w >= 16, h >= 16 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        let inv: Float = 1.0 / 255.0
        let luma = bytes.map { Float($0) * inv }
        return GrayscaleBuffer(width: w, height: h, luma: luma)
    }

    private static func visionRectToTopLeft(_ rect: CGRect) -> CGRect {
        let x = max(0.0, min(1.0, rect.origin.x))
        let y = max(0.0, min(1.0, 1.0 - rect.origin.y - rect.size.height))
        let w = max(0.0, min(1.0 - x, rect.size.width))
        let h = max(0.0, min(1.0 - y, rect.size.height))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private static func extractEyeCenterTopLeft(face: VNFaceObservation, faceRectTL: CGRect) -> CGPoint {
        let centers: [CGPoint] = [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { eye in
            guard let points = eye?.normalizedPoints, !points.isEmpty else { return nil }
            let x = points.reduce(0.0) { $0 + $1.x } / Double(points.count)
            let y = points.reduce(0.0) { $0 + $1.y } / Double(points.count)
            return CGPoint(x: x, y: y)
        }
        guard !centers.isEmpty else {
            return CGPoint(x: faceRectTL.midX, y: faceRectTL.minY + faceRectTL.height * 0.35)
        }
        let x = centers.reduce(0.0) { $0 + $1.x } / Double(centers.count)
        let y = centers.reduce(0.0) { $0 + $1.y } / Double(centers.count)
        let imageX = face.boundingBox.origin.x + x * face.boundingBox.width
        let imageY = 1.0 - (face.boundingBox.origin.y + y * face.boundingBox.height)
        return CGPoint(x: max(0.02, min(0.98, imageX)), y: max(0.02, min(0.98, imageY)))
    }

    private struct EyeRegion {
        let rect: CGRect
        let canMeasureSharpness: Bool
        let openness: Float?
    }

    private static func eyeRegions(face: VNFaceObservation, faceRectTL: CGRect, image: GrayscaleBuffer) -> [EyeRegion] {
        [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { landmark in
            guard let points = landmark?.normalizedPoints, points.count >= 3,
                  let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
            let width = (maxX - minX) * faceRectTL.width
            guard width * Double(image.width) >= 8 else { return nil }
            let cx = faceRectTL.minX + (minX + maxX) * 0.5 * faceRectTL.width
            let cy = faceRectTL.maxY - (minY + maxY) * 0.5 * faceRectTL.height
            let halfWidth = width * 0.75
            let halfHeight = max(width * Double(image.width) / Double(image.height) * 0.30,
                                 (maxY - minY) * faceRectTL.height * 0.75)
            let rect = CGRect(x: cx - halfWidth, y: cy - halfHeight, width: halfWidth * 2, height: halfHeight * 2)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !rect.isEmpty else { return nil }
            let pixelPoints = points.map {
                CGPoint(
                    x: $0.x * faceRectTL.width * Double(image.width),
                    y: $0.y * faceRectTL.height * Double(image.height)
                )
            }
            return EyeRegion(
                rect: rect,
                canMeasureSharpness: width * Double(image.width) >= 16,
                openness: Self.eyeOpenness(points: pixelPoints)
            )
        }
    }

    /// Measure the eyelid spread perpendicular to the longest eye axis, in image pixels.
    static func eyeOpenness(points: [CGPoint]) -> Float? {
        guard points.count >= 6 else { return nil }
        var axis = CGPoint.zero
        var widthSquared: CGFloat = 0
        for (i, start) in points.enumerated() {
            for end in points.dropFirst(i + 1) {
                let dx = end.x - start.x
                let dy = end.y - start.y
                let distanceSquared = dx * dx + dy * dy
                if distanceSquared > widthSquared {
                    axis = CGPoint(x: dx, y: dy)
                    widthSquared = distanceSquared
                }
            }
        }
        guard widthSquared >= 16 * 16 else { return nil }
        let spread = points.map { axis.x * $0.y - axis.y * $0.x }
        guard let low = spread.min(), let high = spread.max() else { return nil }
        let ratio = Float((high - low) / widthSquared)
        return (0...0.65).contains(ratio) ? ratio : nil
    }

    /// Tenengrad + Laplacian sharpness inside a normalized top-left rectangle, matching Rust calibration.
    private static func computeRectSharpness(gray: GrayscaleBuffer, rectTL: CGRect) -> Float {
        let w = gray.width
        let h = gray.height
        let x0 = max(1, min(w - 2, Int(floor(rectTL.minX * Double(w)))))
        let y0 = max(1, min(h - 2, Int(floor(rectTL.minY * Double(h)))))
        let x1 = max(x0 + 1, min(w - 1, Int(ceil(rectTL.maxX * Double(w)))))
        let y1 = max(y0 + 1, min(h - 1, Int(ceil(rectTL.maxY * Double(h)))))

        var tenSum: Double = 0
        var lapSum: Double = 0
        var cnt: Int = 0
        let luma = gray.luma

        for y in y0..<y1 {
            let row = y * w
            for x in x0..<x1 {
                let idx = row + x
                let tl = luma[idx - w - 1]
                let tc = luma[idx - w]
                let tr = luma[idx - w + 1]
                let ml = luma[idx - 1]
                let mc = luma[idx]
                let mr = luma[idx + 1]
                let bl = luma[idx + w - 1]
                let bc = luma[idx + w]
                let br = luma[idx + w + 1]

                let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
                let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)
                let lap = tc + bc + ml + mr - 4.0 * mc
                tenSum += Double(gx * gx + gy * gy)
                lapSum += Double(lap * lap)
                cnt += 1
            }
        }
        let norm = Double(max(1, cnt))
        let tenRms = Float(sqrt(tenSum / norm))
        let lapRms = Float(sqrt(lapSum / norm))
        let energy = tenRms * 0.65 + lapRms * 1.45
        return max(0, min(100, 100.0 * (1.0 - exp(-energy * 5.2))))
    }

    private static func analyzeForegroundMask(gray: GrayscaleBuffer, maskBuffer: CVPixelBuffer) -> MaskStats {
        CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }

        let mw = CVPixelBufferGetWidth(maskBuffer)
        let mh = CVPixelBufferGetHeight(maskBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(maskBuffer)
        let pixelFormat = CVPixelBufferGetPixelFormatType(maskBuffer)
        guard let base = CVPixelBufferGetBaseAddress(maskBuffer), mw > 4, mh > 4 else {
            return MaskStats(coverage: 0, edgeClipped: false, boundingBoxTL: nil, foregroundSharpness: nil, backgroundSharpness: nil)
        }

        let isFloat32 = pixelFormat == kCVPixelFormatType_OneComponent32Float
        let w = gray.width
        let h = gray.height
        let luma = gray.luma

        var fgTen: Double = 0
        var fgLap: Double = 0
        var fgCnt: Int = 0
        var bgTen: Double = 0
        var bgLap: Double = 0
        var bgCnt: Int = 0
        var minX = w
        var minY = h
        var maxX = 0
        var maxY = 0
        var edgeTouches = 0

        // Stride by 2px for ultra-fast mask evaluation (~1ms on Apple Silicon).
        for y in stride(from: 1, to: h - 1, by: 2) {
            let my = min(mh - 1, (y * mh) / h)
            let maskRowPtr = base.advanced(by: my * bytesPerRow)
            let row = y * w
            for x in stride(from: 1, to: w - 1, by: 2) {
                let mx = min(mw - 1, (x * mw) / w)
                let isFg: Bool
                if isFloat32 {
                    let val = maskRowPtr.assumingMemoryBound(to: Float.self)[mx]
                    isFg = val >= 0.5
                } else {
                    let val = maskRowPtr.assumingMemoryBound(to: UInt8.self)[mx]
                    isFg = val >= 128
                }

                let idx = row + x
                let tl = luma[idx - w - 1]
                let tc = luma[idx - w]
                let tr = luma[idx - w + 1]
                let ml = luma[idx - 1]
                let mc = luma[idx]
                let mr = luma[idx + 1]
                let bl = luma[idx + w - 1]
                let bc = luma[idx + w]
                let br = luma[idx + w + 1]

                let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl)
                let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr)
                let lap = tc + bc + ml + mr - 4.0 * mc
                let g2 = Double(gx * gx + gy * gy)
                let l2 = Double(lap * lap)

                if isFg {
                    fgTen += g2
                    fgLap += l2
                    fgCnt += 1
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                    if x <= 4 || x >= w - 5 || y <= 4 || y >= h - 5 {
                        edgeTouches += 1
                    }
                } else {
                    bgTen += g2
                    bgLap += l2
                    bgCnt += 1
                }
            }
        }

        let totalSampled = max(1, fgCnt + bgCnt)
        let coverage = Float(fgCnt) / Float(totalSampled)
        guard fgCnt >= 24 else {
            return MaskStats(coverage: coverage, edgeClipped: false, boundingBoxTL: nil, foregroundSharpness: nil, backgroundSharpness: nil)
        }

        let scoreFor: (Double, Double, Int) -> Float = { t, l, c in
            let n = Double(max(1, c))
            let energy = Float(sqrt(t / n)) * 0.65 + Float(sqrt(l / n)) * 1.45
            return max(0, min(100, 100.0 * (1.0 - exp(-energy * 5.2))))
        }

        let fgSharp = scoreFor(fgTen, fgLap, fgCnt)
        let bgSharp = bgCnt >= 24 ? scoreFor(bgTen, bgLap, bgCnt) : nil
        let bbox = CGRect(
            x: Double(minX) / Double(w),
            y: Double(minY) / Double(h),
            width: Double(max(1, maxX - minX)) / Double(w),
            height: Double(max(1, maxY - minY)) / Double(h)
        )
        let edgeClipped = Double(edgeTouches) > Double(fgCnt) * 0.12

        return MaskStats(
            coverage: coverage,
            edgeClipped: edgeClipped,
            boundingBoxTL: bbox,
            foregroundSharpness: fgSharp,
            backgroundSharpness: bgSharp
        )
    }
}
