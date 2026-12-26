import SwiftUI

enum PaintTool: String, CaseIterable {
    case brush, erase, sample, protect, subtract, intersect
    var sampling: Bool { self != .brush && self != .erase }
    func title(_ zh: Bool) -> String {
        switch self {
        case .brush: zh ? "画笔" : "Paint"
        case .erase: zh ? "擦除" : "Erase"
        case .sample: zh ? "取色相加" : "Add color"
        case .protect: zh ? "保护取色（替换）" : "Protect color (replace)"
        case .subtract: zh ? "取色减去" : "Subtract color"
        case .intersect: zh ? "取色相交" : "Intersect color"
        }
    }
    var blend: String {
        switch self {
        case .sample, .brush: "add"
        case .erase, .subtract: "subtract"
        default: rawValue
        }
    }
}

struct PaintControls: View {
    let zh: Bool
    @Binding var tool: PaintTool
    @Binding var diameter: CGFloat
    @Binding var feather: Double
    @Binding var tolerance: Double
    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Picker(zh ? "工具" : "Tool", selection: $tool) {
                    ForEach(PaintTool.allCases, id: \.self) { Text($0.title(zh)).tag($0) }
                }.pickerStyle(.menu).labelsHidden().fixedSize()
                if tool.sampling {
                    Text(zh ? "容差" : "Range")
                    Slider(value: $tolerance, in: 0...1).accessibilityLabel(zh ? "取色容差" : "Color tolerance")
                    Text(tolerance, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                } else {
                    Slider(value: $diameter, in: 2...120, step: 1).accessibilityLabel(zh ? "笔刷直径" : "Diameter")
                    Text("\(Int(diameter)) pt").monospacedDigit()
                }
            }
            if tool.sampling {
                Text(zh ? "点按原片选择相连的近似颜色。保护取色会替换蒙版，黑色区域保留原片。" :
                    "Tap the photo for connected colors. Protect replaces the mask. Black areas keep the original.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    Text(zh ? "羽化" : "Feather")
                    Slider(value: $feather, in: 0...1).accessibilityLabel(zh ? "羽化" : "Feather")
                    Text(feather, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
            }
        }.tint(.primary)
    }
}

/// Source pixels and SwiftUI positions both use the top left as origin.
/// Rasterization and color sampling share the CLI’s normalized working coordinates.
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

    mutating func draw(_ points: [CGPoint], diameter: CGFloat, erase: Bool, in size: CGSize) throws {
        try apply(points, in: size, tool: erase ? .erase : .brush, diameter: diameter,
                  feather: 0, tolerance: 0, source: nil)
    }

    mutating func apply(_ points: [CGPoint], in size: CGSize, tool: PaintTool, diameter: CGFloat,
                        feather: Double, tolerance: Double, source: CGImage?) throws {
        let rect = fitted(in: size)
        guard rect.width > 0, rect.height > 0, diameter > 0, let first = points.first, rect.contains(first) else { return }
        let w = image.width, h = image.height
        let ctx = try Self.bitmap(width: w, height: h)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let gray = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw VisionMask.Failure.invalidMask }
        func point(_ p: CGPoint) -> [CGFloat] { [(p.x - rect.minX) / rect.width, (p.y - rect.minY) / rect.height] }
        var mark: [String: Any] = ["blend": tool.blend]
        var rgba: CFData?
        if tool.sampling {
            guard let source, source.width == w, source.height == h, source.bitsPerPixel == 32,
                  source.bytesPerRow == 4 * w, let data = source.dataProvider?.data,
                  CFDataGetLength(data) >= 4 * w * h else { throw VisionMask.Failure.invalidMask }
            rgba = data
            mark["tool"] = "sample"
            mark["point"] = point(first)
            mark["tolerance"] = tolerance
        } else {
            mark["tool"] = "brush"
            mark["points"] = points.map(point)
            mark["radius"] = min(2, diameter / (2 * min(rect.width, rect.height)))
            mark["feather"] = feather
        }
        guard try RustSession.paintMask(width: w, height: h, rgba: rgba, gray: gray, mark: mark),
              let result = ctx.makeImage() else { throw VisionMask.Failure.invalidMask }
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
    @State private var tool = PaintTool.brush
    @State private var feather = 0.35
    @State private var tolerance = 0.28
    @State private var overlay = true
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
                PaintControls(zh: zh, tool: $tool, diameter: $diameter, feather: $feather, tolerance: $tolerance)
                Toggle(zh ? "叠加" : "Overlay", isOn: $overlay)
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
            if overlay && !isMask, let brush {
                Image(decorative: brush.image, scale: 1).resizable().scaledToFit().opacity(0.35)
            }
            Canvas { context, _ in
                context.clip(to: Path(rect))
                if !tool.sampling, let first = points.first {
                    var line = Path()
                    line.addLines(points)
                    let color = Color(white: tool == .erase ? 0 : 1, opacity: isMask ? 1 : 0.55)
                    context.fill(Path(ellipseIn: MaskBrush.dot(at: first, diameter: diameter)), with: .color(color))
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: diameter, lineCap: .round, lineJoin: .round))
                }
                if let cursor {
                    let ring = Path(ellipseIn: MaskBrush.dot(at: cursor, diameter: tool.sampling ? 10 : diameter))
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
            guard (!tool.sampling || !isMask), rect.contains(event.startLocation) else { return }
            if points.isEmpty { points.append(event.startLocation) }
            points.append(event.location)
            cursor = event.location
        }.onEnded { event in
            defer { points.removeAll(); cursor = nil }
            guard (!tool.sampling || !isMask), rect.contains(event.startLocation) else { return }
            if points.isEmpty { points.append(event.startLocation) }
            points.append(event.location)
            do {
                try brush?.apply(points, in: size, tool: tool, diameter: diameter, feather: feather, tolerance: tolerance, source: original)
                failed = false
            } catch { failed = true }
        })
        .accessibilityLabel(isMask ? (zh ? "灰度蒙版" : "Grayscale mask") : (zh ? "未裁剪原片" : "Uncropped photo"))
    }
}
#endif
