import AppKit
import CoreGraphics
import ImageIO
import SwiftUI

/// SwiftUI tint mapping for photography color labels (Picser / Lightroom / Photo Mechanic style).
public func colorLabelTint(_ label: ColorLabel) -> Color {
    switch label {
    case .none: .secondary
    case .red: .red
    case .yellow: .yellow
    case .green: .green
    case .blue: .blue
    case .purple: .purple
    }
}

/// Fast 64-bin RGB + Luma histogram computed in ~1 ms from a 256px hardware thumbnail
/// so Pixea/ApolloOne-style histograms render immediately during Phase 1 before Rust
/// background fingerprinting completes.
struct QuickHistogramData: Sendable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]
    let luma: [Float]
    let highlightClipPct: Float
    let shadowClipPct: Float

    static func compute(url: URL) -> QuickHistogramData? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
            return nil
        }
        let w = cg.width
        let h = cg.height
        guard w >= 4, h >= 4 else { return nil }

        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ok = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        let bins = 64
        var rBins = [Int](repeating: 0, count: bins)
        var gBins = [Int](repeating: 0, count: bins)
        var bBins = [Int](repeating: 0, count: bins)
        var yBins = [Int](repeating: 0, count: bins)
        var hiClip = 0
        var shdClip = 0
        let total = w * h

        for i in stride(from: 0, to: total * 4, by: 4) {
            let r = Int(rgba[i])
            let g = Int(rgba[i + 1])
            let b = Int(rgba[i + 2])
            let y = (54 * r + 183 * g + 19 * b) >> 8
            rBins[min(bins - 1, r >> 2)] += 1
            gBins[min(bins - 1, g >> 2)] += 1
            bBins[min(bins - 1, b >> 2)] += 1
            yBins[min(bins - 1, y >> 2)] += 1
            if r >= 250 && g >= 250 && b >= 250 { hiClip += 1 }
            if r <= 5 && g <= 5 && b <= 5 { shdClip += 1 }
        }

        // Use the same peak for all four channels.
        let peak = Float(max(1, [rBins, gBins, bBins, yBins].flatMap { $0 }.max() ?? 1))
        let norm: ([Int]) -> [Float] = { arr in
            arr.map { min(1.0, Float($0) / peak) }
        }
        return QuickHistogramData(
            red: norm(rBins),
            green: norm(gBins),
            blue: norm(bBins),
            luma: norm(yBins),
            highlightClipPct: Float(hiClip) / Float(max(1, total)) * 100.0,
            shadowClipPct: Float(shdClip) / Float(max(1, total)) * 100.0
        )
    }
}

/// Both import preview and library review use the current preview file. A card may
/// be reused with the same filenames, so a path alone is not a cache key.
private actor QuickHistogramCache {
    static let shared = QuickHistogramCache()
    private struct Entry {
        let inode: UInt64
        let modified: Date
        let data: QuickHistogramData
    }
    private var storage: [URL: Entry] = [:]

    func histogram(for url: URL) -> QuickHistogramData? {
        guard !Task.isCancelled else { return nil }
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = (info[.systemFileNumber] as? NSNumber)?.uint64Value,
              let modified = info[.modificationDate] as? Date else {
            return QuickHistogramData.compute(url: url)
        }
        if let entry = storage[url], entry.inode == inode, entry.modified == modified {
            return entry.data
        }
        guard let data = QuickHistogramData.compute(url: url) else { return nil }
        if storage.count >= 240 { storage.removeAll(keepingCapacity: true) }
        storage[url] = Entry(inode: inode, modified: modified, data: data)
        return data
    }
}

struct ReviewPreviewHistogram: View {
    let url: URL
    let lang: AppLanguage
    @State private var measurement: (url: URL, data: QuickHistogramData?)?
    private var zh: Bool { lang == .zhCN }

    var body: some View {
        let histogram = measurement?.url == url ? measurement?.data : nil
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(zh ? "预览直方图" : "Preview Histogram", systemImage: "chart.bar.xaxis")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(url.pathExtension.uppercased()).font(.caption).foregroundStyle(.secondary)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13))
                if let histogram {
                    histogramCanvas(histogram)
                        .padding(.horizontal, 4).padding(.top, 6).padding(.bottom, 2)
                        .accessibilityHidden(true)
                } else if measurement?.url == url {
                    Text(zh ? "暂无预览数据" : "Preview unavailable").font(.caption).foregroundStyle(.white)
                } else {
                    ProgressView().controlSize(.mini).environment(\.colorScheme, .dark)
                }
            }
            .frame(height: 76)

            if let h = histogram {
                HStack {
                    Text(String(format: zh ? "近黑 %.1f%%" : "Near black %.1f%%", h.shadowClipPct))
                    Spacer(minLength: 4)
                    if h.highlightClipPct > 5 || h.shadowClipPct > 12 {
                        Image(systemName: "exclamationmark.triangle")
                            .accessibilityLabel(zh ? "裁切警告" : "Clipping warning")
                    }
                    Text(String(format: zh ? "近白 %.1f%%" : "Near white %.1f%%", h.highlightClipPct))
                }
                .font(.caption.monospacedDigit())
                .help(zh ? "预览图中接近纯黑和纯白的像素比例" : "Share of near-black and near-white pixels in the preview")
            }
        }
        .task(id: url) {
            let data = await QuickHistogramCache.shared.histogram(for: url)
            guard !Task.isCancelled else { return }
            measurement = (url, data)
        }
    }

    private func histogramCanvas(_ data: QuickHistogramData) -> some View {
        Canvas { ctx, size in
            let channels: [([Float], Color, Double)] = [
                (data.red, .red, 0.42),
                (data.green, .green, 0.42),
                (data.blue, .blue, 0.42),
                (data.luma, .white, 0.28)
            ]
            for (bins, color, opacity) in channels where bins.count > 1 {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                let step = size.width / CGFloat(bins.count - 1)
                for (i, v) in bins.enumerated() {
                    let x = CGFloat(i) * step
                    let y = size.height * (1.0 - CGFloat(v))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                ctx.fill(path, with: .color(color.opacity(opacity)))
            }
        }
    }
}

/// Pixea + ApolloOne + Picser inspired right-hand Loupe Inspector:
/// Live RGB+Luma histogram, full EXIF & Sony AF telemetry, color label picker, and triage breakdown.
struct LoupeHistogramInspectorView: View {
    let item: IngestPhotoItem
    let flag: CullFlag
    let rating: Int
    let colorLabel: ColorLabel
    let lang: AppLanguage
    let isBackgroundAnalyzing: Bool
    @Binding var showFocus: Bool
    let onSetColorLabel: (ColorLabel) -> Void

    private var zh: Bool { lang == .zhCN }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ReviewPreviewHistogram(url: item.previewURL, lang: lang)

                Divider()

                Label(zh ? "拍摄信息" : "Photo Info", systemImage: "camera")
                    .font(.system(size: 12, weight: .semibold))
                CaptureInfoDetails(metadata: item.metadata, language: lang, showFocus: $showFocus,
                                   bytes: item.totalBytes, includesAnalysis: true, paired: item.isRawJpegPair)
                Divider()

                // 2. Color Labels (Picser / Photo Mechanic style)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(zh ? "颜色标签" : "Color Label", systemImage: "tag")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("6–9")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 8) {
                        ForEach(ColorLabel.taggedCases) { label in
                            let selected = colorLabel == label
                            Button {
                                onSetColorLabel(label)
                            } label: {
                                Circle()
                                    .fill(colorLabelTint(label))
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.white, lineWidth: selected ? 2.2 : 0)
                                    )
                                    .scaleEffect(selected ? 1.15 : 1.0)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(label.title(lang))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .help(label.title(lang))
                        }
                        if colorLabel != .none {
                            Button {
                                onSetColorLabel(colorLabel)
                            } label: {
                                Label(zh ? "清除" : "Clear", systemImage: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                Divider()

                // 4. Local Quality Triage Breakdown
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(zh ? "初筛质检" : "Quality Triage", systemImage: "viewfinder.circle")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !item.fingerprint.hasVisualFeatures && isBackgroundAnalyzing {
                            Text(zh ? "后台分析中…" : "Analyzing…")
                                .font(.system(size: 9.5))
                                .foregroundStyle(StudioStyle.tint)
                        }
                    }

                    if item.fingerprint.hasVisualFeatures {
                        VStack(alignment: .leading, spacing: 6) {
                            scoreBar(
                                label: zh ? "对焦 ROI 锐度" : "Focus ROI",
                                value: item.triage.focusRoiSharpness
                            )
                            if let eye = item.triage.eyeDetail {
                                scoreBar(label: zh ? "眼部锐度" : "Eye Sharpness", value: eye.sharpness)
                                if let ratios = eye.openness, ratios.count == 2 {
                                    infoRow(zh ? "双眼开合比" : "Eye Opening", String(format: "%.2f / %.2f", ratios[0], ratios[1]))
                                }
                            }
                            infoRow(
                                zh ? "预览近白 / 近黑" : "Preview Near White / Black",
                                String(format: "%.1f%% / %.1f%%", item.fingerprint.highlightClipPct, item.fingerprint.shadowClipPct)
                            )
                            if let local = item.triage.focusExposure {
                                let label = local.source == .cameraAf
                                    ? (zh ? "AF 区近白 / 近黑" : "AF Region Near White / Black")
                                    : (zh ? "显著区近白 / 近黑" : "Salient Region Near White / Black")
                                infoRow(label, String(format: "%.1f%% / %.1f%%", local.highlightClipPct, local.shadowClipPct))
                            }
                            scoreBar(
                                label: zh ? "主体明确度" : "Subject Clarity",
                                value: item.triage.subjectClarityScore
                            )
                            if let rel = item.triage.groupRelativeSharpness {
                                infoRow(
                                    zh ? "同组相对锐度" : "Group Peer",
                                    "\(Int((rel * 100).rounded()))%"
                                )
                            }
                            if let faces = item.triage.faceCount, faces > 0 {
                                infoRow(zh ? "识别人脸" : "Faces", "\(faces)")
                            }
                            if item.triage.shallowDofProtected {
                                Label(
                                    zh ? "浅景深保护生效（背景虚化不误报）" : "Shallow-DOF bokeh protected",
                                    systemImage: "checkmark.shield"
                                )
                                .font(.system(size: 10))
                                .foregroundStyle(.primary)
                            }
                        }

                        if item.triage.issues.isEmpty {
                            Label(zh ? "初筛未发现异常" : "No issues detected in initial triage", systemImage: "checkmark.circle")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.primary)
                        } else {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(item.triage.issues, id: \.self) { iss in
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: iss.kind.symbolName)
                                            .font(.system(size: 10, weight: iss.severity == .critical ? .bold : .regular))
                                            .foregroundStyle(.primary)
                                            .accessibilityHidden(true)
                                            .padding(.top, 1)
                                        Text(iss.reason(lang))
                                            .font(.system(size: 10.5, weight: iss.severity == .critical ? .semibold : .regular))
                                            .foregroundStyle(.primary.opacity(0.9))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        Color.primary.opacity(iss.severity == .critical ? 0.12 : 0.05),
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                }
                            }
                        }
                    } else {
                        Text(zh ? "已秒速加载原图与 EXIF，视觉锐度与主体分析正在后台队列中完成。" : "Preview & EXIF ready immediately; focus & subject triage is running in the background.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
        }
        .background(StudioStyle.panel)
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(key)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.system(size: 10.5, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
    }

    private func scoreBar(label: String, value: Float) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            ProgressView(value: Double(value), total: 100.0)
                .tint(StudioStyle.tint)
            Text("\(Int(value.rounded()))")
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 24, alignment: .trailing)
        }
    }
}
