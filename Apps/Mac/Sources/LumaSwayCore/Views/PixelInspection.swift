import SwiftUI

/// Source-pixel coordinates. Quantize the pan offset so adjacent tiles always
/// share one exact device-pixel boundary, also on a Retina display.
struct PixelViewport {
    let origin: CGPoint
    let tiles: [CGRect]

    init(image: CGSize, viewport: CGSize, pan: CGSize, tile: Int = 512) {
        func offset(_ side: CGFloat, _ space: CGFloat, _ move: CGFloat) -> CGFloat {
            let edge = max(0, (side - space) / 2)
            return ((space - side) / 2 + min(edge, max(-edge, move))).rounded()
        }
        let point = CGPoint(x: offset(image.width, viewport.width, pan.width),
                            y: offset(image.height, viewport.height, pan.height))
        origin = point
        let bounds = CGRect(origin: .zero, size: image)
        let visible = bounds.intersection(CGRect(origin: CGPoint(x: -point.x, y: -point.y), size: viewport))
        guard !visible.isEmpty, tile > 0 else { tiles = []; return }
        var rects: [CGRect] = []
        for y in stride(from: Int(visible.minY) / tile * tile, to: Int(ceil(visible.maxY)), by: tile) {
            for x in stride(from: Int(visible.minX) / tile * tile, to: Int(ceil(visible.maxX)), by: tile) {
                rects.append(bounds.intersection(CGRect(x: x, y: y, width: tile, height: tile)))
            }
        }
        tiles = rects
    }
}

struct PixelInspection: View {
    let session: RustSession
    let recipe: EditRecipe
    let classification: String
    let zh: Bool
    @State private var frame: CGImage?
    @State private var error: String?
    @State private var pan = CGSize.zero
    @GestureState private var movement = CGSize.zero
    @Environment(\.displayScale) private var scale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(zh ? "100% 像素检查" : "100% pixel inspection").font(StudioStyle.heading)
                Text(classification + " · sRGB").foregroundStyle(.secondary)
                Spacer()
                if let frame {
                    Text("\(frame.width) × \(frame.height)").monospacedDigit()
                    Button(zh ? "居中" : "Center") { pan = .zero }
                }
                Button(zh ? "关闭" : "Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            ZStack {
                Color(white: 0.12)
                if let frame { photo(frame) }
                else if let error { Text(error).foregroundStyle(.white).textSelection(.enabled) }
                else { ProgressView(zh ? "正在渲染原尺寸…" : "Rendering at full size…").colorScheme(.dark) }
            }.clipped()
            Text(zh ? "拖动查看细节。每个图像像素对应一个屏幕像素。" :
                    "Drag to inspect. One image pixel per display pixel.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16).frame(width: 840, height: 580)
        .task {
            do {
                let image = try await Task.detached(priority: .userInitiated) { [session, recipe] in
                    try session.renderPreview(recipe: recipe, maxEdge: 0)
                }.value
                if !Task.isCancelled { frame = image }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func photo(_ image: CGImage) -> some View {
        GeometryReader { geo in
            let size = CGSize(width: image.width, height: image.height)
            let window = CGSize(width: geo.size.width * scale, height: geo.size.height * scale)
            let offset = CGSize(width: pan.width + movement.width * scale, height: pan.height + movement.height * scale)
            let view = PixelViewport(image: size, viewport: window, pan: offset)
            Canvas { context, _ in
                context.scaleBy(x: 1 / scale, y: 1 / scale)
                context.translateBy(x: view.origin.x, y: view.origin.y)
                for rect in view.tiles {
                    if let piece = image.cropping(to: rect) {
                        context.draw(Image(decorative: piece, scale: 1).interpolation(.none), in: rect)
                    }
                }
            }.contentShape(Rectangle())
                .gesture(DragGesture().updating($movement) { event, state, _ in
                    state = event.translation
                }.onEnded { event in
                    let moved = CGSize(width: pan.width + event.translation.width * scale,
                                       height: pan.height + event.translation.height * scale)
                    let final = PixelViewport(image: size, viewport: window, pan: moved)
                    pan = CGSize(width: final.origin.x - (window.width - size.width) / 2,
                                 height: final.origin.y - (window.height - size.height) / 2)
                })
        }
    }
}
