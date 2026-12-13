import SwiftUI

/// Histogram samples follow the displayed file. The AF point can also depend on
/// the original RAW when a companion JPEG supplies the preview.
struct ReviewSource: Equatable, Sendable {
    let url: URL
    var companion: URL?
    var files: [LibraryDeletion.File] = []

    static func preview(of photo: LibraryPhoto) -> Self {
        Self(url: photo.previewURL, files: photo.previewFiles.filter { $0.url.path == photo.previewURL.path })
    }

    static func capture(of photo: LibraryPhoto) -> Self {
        let paired = photo.isRawJpegPair && photo.primaryURL != photo.previewURL
        return Self(url: photo.primaryURL, companion: paired ? photo.previewURL : nil, files: photo.previewFiles)
    }

    fileprivate func currentFiles() -> [LibraryDeletion.File]? {
        let urls = [url, companion].compactMap { $0 }
        return try? urls.map { try LibraryDeletion.File($0.path, checkParents: false) }
    }

    private static let captures = MeasurementCache<IngestPhotoMetadata>()
    private static let histograms = MeasurementCache<QuickHistogramData>()

    func metadata() async -> IngestPhotoMetadata? {
        await Self.captures.read(self) {
            guard let companion else { return try? RustSession.photoMetadata(at: url) }
            // Rust applies orientation and checks the camera model and manual
            // focus before accepting a RAW coordinate for a companion preview.
            let catalog = try? RustSession.ingestScan(
                sourceDir: url.deletingLastPathComponent(),
                options: ScanOptions(recursive: false, pairRawJpeg: true, metadataOnly: true),
                selectedFiles: [url, companion]
            )
            return catalog?.items.first { $0.previewURL == companion }?.metadata
        }
    }

    func histogram() async -> QuickHistogramData? {
        await Self.histograms.read(self) { QuickHistogramData.compute(url: url) }
    }
}

/// Keep synchronous reads off the main actor and bounded to one at a time
/// per measurement. A reused card path must never inherit the previous data.
private actor MeasurementCache<Value: Sendable> {
    private var entries: [[LibraryDeletion.File]: Value] = [:]

    func read(_ source: ReviewSource, compute: @Sendable () -> Value?) -> Value? {
        guard !Task.isCancelled, let files = source.currentFiles(),
              source.files.isEmpty || source.files == files else { return nil }
        if let value = entries[files] { return value }
        guard let value = compute(), !Task.isCancelled, files == source.currentFiles() else { return nil }
        if entries.count >= 240 { entries.removeAll(keepingCapacity: true) }
        entries[files] = value
        return value
    }
}

struct LibraryFocusThumbnail: View {
    let photo: LibraryPhoto
    let maxEdge: Int
    let enabled: Bool
    var metadata: IngestPhotoMetadata?
    @State private var capture: (source: ReviewSource, point: CGPoint?)?

    var body: some View {
        let source = ReviewSource.capture(of: photo)
        let request = enabled && photo.isAvailable && metadata == nil ? source : nil
        let point = capture?.source == request ? capture?.point : nil
        AsyncIngestThumbnail(
            url: photo.previewURL, maxEdge: maxEdge, sourceVersion: photo.previewFiles.last?.cacheVersion ?? "",
            cameraFocusPoint: metadata?.cameraFocusPoint ?? point, showFocusOverlay: enabled
        )
        .task(id: request) {
            guard let request else { return }
            // Skip cells passing quickly through the lazy grid.
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }
            let focus = await request.metadata()?.cameraFocusPoint
            if !Task.isCancelled { capture = (request, focus) }
        }
    }
}

struct ReviewHistogramOverlay: View {
    let source: ReviewSource
    let language: AppLanguage
    @State private var measurement: (source: ReviewSource, data: QuickHistogramData)?

    var body: some View {
        GeometryReader { proxy in
            if let measurement, measurement.source == source {
                let width = min(190, proxy.size.width * 0.48, max(42, proxy.size.width * 0.40))
                let inset: CGFloat = proxy.size.width >= 320 ? 12 : 6
                PreviewHistogramPlot(data: measurement.data, showLuma: false)
                    .padding(3)
                    .frame(width: width, height: min(width * 0.4, proxy.size.height * 0.32))
                    .background(Color(white: 0.10).opacity(0.82), in: .rect(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.28)))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(language == .zhCN ? "预览 RGB 直方图" : "Preview RGB histogram")
                    .accessibilityValue(String(
                        format: language == .zhCN ? "近黑 %.1f%%，近白 %.1f%%" : "Near black %.1f%%, near white %.1f%%",
                        measurement.data.shadowClipPct, measurement.data.highlightClipPct
                    ))
                    .padding(inset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .allowsHitTesting(false)
        .task(id: source) {
            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled, let data = await source.histogram(), !Task.isCancelled else { return }
            measurement = (source, data)
        }
    }
}
