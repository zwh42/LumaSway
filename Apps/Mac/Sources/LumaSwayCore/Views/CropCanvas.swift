import SwiftUI

struct CropCanvas: View {
    let image: CGImage
    let source: CGSize
    @Binding var rect: CropRect
    let lockedRatio: Double?
    let guide: CompositionGuide
    let language: AppLanguage

    private enum DragTarget { case move, corner(CropCorner) }
    @State private var dragStart: (CropRect, DragTarget)?
    @State private var pinchStart: CropRect?

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / source.width, geo.size.height / source.height)
            let size = CGSize(width: source.width * scale, height: source.height * scale)
            Image(decorative: image, scale: 1).resizable()
                .overlay {
                    Canvas { context, canvasSize in draw(context, size: canvasSize) }
                        .allowsHitTesting(false)
                }
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(drag(size: size, scale: scale))
                .gesture(MagnifyGesture().onChanged { value in
                    if pinchStart == nil { pinchStart = rect }
                    let anchor = CGPoint(x: value.startAnchor.x, y: value.startAnchor.y)
                    if let pinchStart {
                        rect = pinchStart.magnified(by: value.magnification, around: anchor, in: source)
                    }
                }.onEnded { _ in pinchStart = nil })
                .help(language == .zhCN ? "拖动框内取景，拖四角或捏合缩放。" : "Drag inside to move, drag a corner to resize, or pinch to zoom.")
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func drag(size: CGSize, scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1).onChanged { value in
            if dragStart == nil {
                let bounds = rect.frame(in: size)
                let p = value.startLocation
                let radius = min(18, bounds.width / 2.5, bounds.height / 2.5)
                if let corner = CropCorner.allCases.first(where: { corner in
                    let handle = corner.point(in: bounds)
                    return abs(handle.x - p.x) <= radius && abs(handle.y - p.y) <= radius
                }) {
                    dragStart = (rect, .corner(corner))
                } else if bounds.contains(p) {
                    dragStart = (rect, .move)
                }
            }
            guard let (start, target) = dragStart else { return }
            let delta = value.translation
            switch target {
            case .move: rect = start.moved(dx: delta.width / size.width, dy: delta.height / size.height)
            case .corner(let corner):
                rect = start.resized(corner, delta: CGSize(width: delta.width / scale, height: delta.height / scale),
                                     in: source, ratio: lockedRatio)
            }
        }.onEnded { _ in dragStart = nil }
    }

    private func draw(_ context: GraphicsContext, size: CGSize) {
        let bounds = rect.frame(in: size)
        var mask = Path(CGRect(origin: .zero, size: size))
        mask.addRect(bounds)
        context.fill(mask, with: .color(.black.opacity(0.64)), style: FillStyle(eoFill: true))
        let layout = guide.geometry(for: bounds.width / bounds.height)
        func map(_ p: CGPoint) -> CGPoint {
            CGPoint(x: bounds.minX + bounds.width * p.x, y: bounds.minY + bounds.height * p.y)
        }
        var lines = Path()
        for (a, b) in layout.lines { lines.move(to: map(a)); lines.addLine(to: map(b)) }
        context.stroke(lines, with: .color(.black.opacity(0.8)), style: StrokeStyle(lineWidth: 2.4, dash: [5, 4]))
        context.stroke(lines, with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        for p in layout.points {
            let c = map(p)
            let ring = Path(ellipseIn: CGRect(x: c.x - 3.3, y: c.y - 3.3, width: 6.6, height: 6.6))
            context.fill(ring, with: .color(.black.opacity(0.7)))
            context.stroke(ring, with: .color(.white), lineWidth: 1.5)
        }
        context.stroke(Path(bounds), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
        let len = min(15, bounds.width / 3, bounds.height / 3)
        var handles = Path()
        for corner in CropCorner.allCases {
            let p = corner.point(in: bounds)
            handles.move(to: CGPoint(x: p.x + (corner.isLeft ? len : -len), y: p.y))
            handles.addLine(to: p)
            handles.addLine(to: CGPoint(x: p.x, y: p.y + (corner.isTop ? len : -len)))
        }
        context.stroke(handles, with: .color(.black.opacity(0.8)), lineWidth: 5)
        context.stroke(handles, with: .color(.white), lineWidth: 3)
    }
}
