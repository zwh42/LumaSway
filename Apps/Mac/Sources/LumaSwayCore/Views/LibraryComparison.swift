import SwiftUI

/// Snapshot the grid order even when a background library refresh is in flight.
struct LibraryComparison: Identifiable {
    static let counts = 2...4
    let id = UUID()
    let photos: [LibraryPhoto]

    init?(_ photos: [LibraryPhoto]) {
        guard Self.counts.contains(photos.count) else { return nil }
        self.photos = photos
    }
}

/// One normalized position keeps mixed portrait and landscape previews linked.
struct ComparisonViewport: Equatable {
    private(set) var zoom: CGFloat = 1
    private(set) var center = CGPoint(x: 0.5, y: 0.5)

    mutating func setZoom(_ value: CGFloat) {
        zoom = min(6, max(1, value))
        center = constrained(center)
    }

    func panned(by delta: CGSize, in cell: CGSize) -> Self {
        guard cell.width > 0, cell.height > 0 else { return self }
        var result = self
        result.center = constrained(CGPoint(x: center.x - delta.width / cell.width / zoom,
                                            y: center.y - delta.height / cell.height / zoom))
        return result
    }

    private func constrained(_ point: CGPoint) -> CGPoint {
        let edge = 0.5 / zoom
        return CGPoint(x: min(1 - edge, max(edge, point.x)), y: min(1 - edge, max(edge, point.y)))
    }
}

struct LibraryComparisonSheet: View {
    let selection: LibraryComparison
    let zh: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var viewport = ComparisonViewport()
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(zh ? "原片预览对比" : "Compare Source Previews").font(.headline)
                Spacer()
                Button(zh ? "缩小" : "Zoom Out", systemImage: "minus") {
                    viewport.setZoom(viewport.zoom - 0.5)
                }.labelStyle(.iconOnly).disabled(viewport.zoom == 1)
                Text(String(format: "%.1f×", viewport.zoom)).monospacedDigit()
                Button(zh ? "放大" : "Zoom In", systemImage: "plus") {
                    viewport.setZoom(viewport.zoom + 0.5)
                }.labelStyle(.iconOnly).disabled(viewport.zoom == 6)
                Button(zh ? "适合窗口" : "Fit") { viewport = ComparisonViewport() }
                Divider().frame(height: 16)
                Button(zh ? "完成" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(12)
            GeometryReader { bounds in
                let columns = selection.photos.count == 4 ? 2 : selection.photos.count
                let rows = selection.photos.count == 4 ? 2 : 1
                let cell = CGSize(width: bounds.size.width / CGFloat(columns),
                                  height: bounds.size.height / CGFloat(rows))
                VStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<columns, id: \.self) { col in
                                pane(selection.photos[row * columns + col], size: cell)
                                    .frame(width: cell.width, height: cell.height)
                            }
                        }
                    }
                }
            }
            Text(zh ? "双击切换 2×，放大后拖动任意照片可同步平移" :
                    "Double-click for 2×. When zoomed, drag any photo to pan all views.")
                .font(.caption).foregroundStyle(.secondary).padding(8)
        }
        .frame(minWidth: 600, idealWidth: 1000, minHeight: 380, idealHeight: 640)
        .background(StudioStyle.panel)
        .tint(StudioStyle.tint)
    }

    private func pane(_ photo: LibraryPhoto, size: CGSize) -> some View {
        let active = viewport.panned(by: drag, in: size)
        return VStack(spacing: 0) {
            HStack {
                Text(verbatim: photo.displayName).lineLimit(1).truncationMode(.middle)
                    .help(photo.primaryURL.path)
                Spacer(minLength: 4)
                Text(photo.isRawJpegPair ? "RAW + JPEG" : photo.typeName)
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(8)
            Color(white: 0.09)
                .overlay {
                    if photo.isAvailable {
                        AsyncIngestThumbnail(
                            url: photo.previewURL, maxEdge: active.zoom > 1 ? 3200 : 1600,
                            sourceVersion: photo.previewFiles.last?.cacheVersion ?? "",
                            progressiveHighRes: active.zoom > 1, focusPoint: active.center,
                            zoomScale: active.zoom
                        )
                    } else {
                        Label(zh ? "原片离线" : "Original Offline", systemImage: "externaldrive.badge.questionmark")
                            .foregroundStyle(.white)
                    }
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { viewport.setZoom(viewport.zoom > 1 ? 1 : 2) }
                .gesture(DragGesture().updating($drag) { value, state, _ in
                    state = value.translation
                }.onEnded { value in
                    viewport = viewport.panned(by: value.translation, in: size)
                })
                .libraryZoomWheel { viewport.setZoom(viewport.zoom + CGFloat($0) * 0.5) }
        }.padding(1)
    }
}
