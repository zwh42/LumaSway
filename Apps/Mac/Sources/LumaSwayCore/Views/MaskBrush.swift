import SwiftUI

/// Source pixels and SwiftUI positions both use the top left as origin.
/// Only the Quartz drawing call needs a vertical coordinate transform.
struct MaskBrush {
    let initial: CGImage
    private(set) var image: CGImage
    private var history: [CGImage] = []
    private(set) var strokeCount = 0

    init(_ initial: CGImage) {
        self.initial = initial
        image = initial
    }

    static func blank(width: Int, height: Int) throws -> CGImage {
        let context = try bitmap(width: width, height: height)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { throw VisionMask.Failure.invalidMask }
        return image
    }

    private static func bitmap(width: Int, height: Int) throws -> CGContext {
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw VisionMask.Failure.invalidMask
        }
        return context
    }

    func fitted(in size: CGSize) -> CGRect {
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// Points are retained outside the frame after mouse-down. The bitmap clips the
    /// segment at the actual border rather than painting along a clamped edge.
    mutating func draw(_ points: [CGPoint], diameter: CGFloat, erase: Bool, in size: CGSize) throws {
        let rect = fitted(in: size)
        guard rect.width > 0, rect.height > 0, diameter > 0, let first = points.first, rect.contains(first) else { return }
        let ctx = try Self.bitmap(width: image.width, height: image.height)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let scale = CGFloat(image.width) / rect.width
        ctx.translateBy(x: 0, y: CGFloat(image.height))
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        let gray: CGFloat = erase ? 0 : 1
        if points.allSatisfy({ $0 == first }) {
            ctx.setFillColor(gray: gray, alpha: 1)
            ctx.fillEllipse(in: Self.dot(at: first, diameter: diameter))
        } else {
            ctx.setStrokeColor(gray: gray, alpha: 1)
            ctx.setLineWidth(diameter)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addLines(between: points)
            ctx.strokePath()
        }
        guard let result = ctx.makeImage() else { throw VisionMask.Failure.invalidMask }
        // The source preview is capped at 1600 px. 12 one-channel frames cost at most 31 MB.
        if history.count == 12 { history.removeFirst() }
        history.append(image)
        strokeCount += 1
        image = result
    }

    static func dot(at center: CGPoint, diameter: CGFloat) -> CGRect {
        CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
    }

    var canUndo: Bool { !history.isEmpty }
    mutating func undo() {
        guard let previous = history.popLast() else { return }
        strokeCount -= 1
        image = previous
    }

    mutating func reset() { self = Self(initial) }
}

#if os(macOS)
struct MaskBrushEditor: View {
    @Binding var brush: MaskBrush?
    let original: CGImage
    let zh: Bool
    @State private var erase = false
    @State private var diameter: CGFloat = 28
    @State private var points: [CGPoint] = []
    @State private var cursor: CGPoint?
    @State private var failed = false
    private let size = CGSize(width: 320, height: 310)

    var body: some View {
        if let current = brush {
            HStack(spacing: 8) {
                pane(original, rect: current.fitted(in: size), isMask: false)
                pane(current.image, rect: current.fitted(in: size), isMask: true)
            }
            HStack(spacing: 10) {
                Picker(zh ? "工具" : "Tool", selection: $erase) {
                    Text(zh ? "画笔" : "Brush").tag(false)
                    Text(zh ? "橡皮擦" : "Eraser").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Text(zh ? "大小" : "Size")
                Slider(value: $diameter, in: 2...120, step: 1)
                    .accessibilityLabel(zh ? "笔刷直径" : "Brush diameter")
                    .tint(.primary)
                Text("\(Int(diameter)) pt").monospacedDigit().frame(width: 55, alignment: .trailing)
                Button(zh ? "撤销" : "Undo") { brush?.undo() }
                    .keyboardShortcut("z", modifiers: .command).disabled(!current.canUndo)
                Button(zh ? "复原" : "Reset") { brush?.reset() }
                    .disabled(current.strokeCount == 0)
            }
            .frame(width: 648).controlSize(.small)
            if failed {
                Text(zh ? "无法绘制，请重试。" : "Unable to draw. Try again.").font(.caption)
            }
        }
    }

    private func pane(_ image: CGImage, rect: CGRect, isMask: Bool) -> some View {
        ZStack {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
            Canvas { context, _ in
                context.clip(to: Path(rect))
                if let first = points.first {
                    var line = Path()
                    line.addLines(points)
                    let color = Color(white: erase ? 0 : 1, opacity: isMask ? 1 : 0.55)
                    context.fill(Path(ellipseIn: MaskBrush.dot(at: first, diameter: diameter)), with: .color(color))
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: diameter, lineCap: .round, lineJoin: .round))
                }
                if let cursor {
                    let ring = Path(ellipseIn: MaskBrush.dot(at: cursor, diameter: diameter))
                    context.stroke(ring, with: .color(.black), lineWidth: 3)
                    context.stroke(ring, with: .color(.white), lineWidth: 1)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let p) = phase, rect.contains(p) { cursor = p } else { cursor = nil }
        }
        .gesture(DragGesture(minimumDistance: 0).onChanged { event in
            guard rect.contains(event.startLocation) else { return }
            if points.isEmpty { points.append(event.startLocation) }
            points.append(event.location)
            cursor = event.location
        }.onEnded { event in
            defer { points.removeAll(); cursor = nil }
            guard rect.contains(event.startLocation) else { return }
            if points.isEmpty { points.append(event.startLocation) }
            points.append(event.location)
            do {
                try brush?.draw(points, diameter: diameter, erase: erase, in: size)
                failed = false
            } catch { failed = true }
        })
        .accessibilityLabel(isMask ? (zh ? "灰度蒙版" : "Grayscale mask") : (zh ? "未裁剪原片" : "Uncropped photo"))
    }
}
#endif
