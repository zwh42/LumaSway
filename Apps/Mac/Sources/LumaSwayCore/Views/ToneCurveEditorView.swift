import SwiftUI

/// Interactive tone curve widget backed by LumaSway's Fritsch-Carlson monotone curve.
public struct ToneCurveEditorView: View {
    @Binding var points: [[Double]]
    let strings: AppStrings
    let onLiveChange: () -> Void
    let onCommit: ([[Double]]) -> Void

    @State private var draggedIndex: Int?

    public init(
        points: Binding<[[Double]]>,
        strings: AppStrings,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping ([[Double]]) -> Void
    ) {
        self._points = points
        self.strings = strings
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    // Grid + diagonal reference
                    Canvas { ctx, size in
                        let gridColor = Color.white.opacity(0.08)
                        for i in 1..<4 {
                            let fx = size.width * CGFloat(i) / 4.0
                            let fy = size.height * CGFloat(i) / 4.0
                            var vPath = Path()
                            vPath.move(to: CGPoint(x: fx, y: 0))
                            vPath.addLine(to: CGPoint(x: fx, y: size.height))
                            ctx.stroke(vPath, with: .color(gridColor), lineWidth: 0.5)

                            var hPath = Path()
                            hPath.move(to: CGPoint(x: 0, y: fy))
                            hPath.addLine(to: CGPoint(x: size.width, y: fy))
                            ctx.stroke(hPath, with: .color(gridColor), lineWidth: 0.5)
                        }

                        var diag = Path()
                        diag.move(to: CGPoint(x: 0, y: size.height))
                        diag.addLine(to: CGPoint(x: size.width, y: 0))
                        ctx.stroke(
                            diag,
                            with: .color(.white.opacity(0.18)),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                        )

                        // Curve polyline preview through control points
                        let sorted = points.sorted { $0[0] < $1[0] }
                        if sorted.count >= 2 {
                            var curvePath = Path()
                            for (idx, p) in sorted.enumerated() {
                                let pt = CGPoint(x: p[0] * size.width, y: (1.0 - p[1]) * size.height)
                                if idx == 0 {
                                    curvePath.move(to: pt)
                                } else {
                                    curvePath.addLine(to: pt)
                                }
                            }
                            ctx.stroke(curvePath, with: .color(.orange), lineWidth: 2)
                        }
                    }

                    // Control handles
                    ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                        Circle()
                            .fill(draggedIndex == idx ? Color.orange : Color.white)
                            .stroke(Color.black.opacity(0.75), lineWidth: 1.5)
                            .frame(width: 11, height: 11)
                            .position(x: pt[0] * w, y: (1.0 - pt[1]) * h)
                    }
                }
                .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.1), lineWidth: 0.5))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let nx = Double(min(max(value.location.x / max(w, 1), 0.0), 1.0))
                            let ny = Double(min(max(1.0 - value.location.y / max(h, 1), 0.0), 1.0))

                            if draggedIndex == nil {
                                // Hit-test existing point within 16pt, otherwise insert a new interior point.
                                if let existing = points.enumerated().min(by: { a, b in
                                    hypot(a.element[0] * w - value.location.x, (1 - a.element[1]) * h - value.location.y)
                                        < hypot(b.element[0] * w - value.location.x, (1 - b.element[1]) * h - value.location.y)
                                }),
                                   hypot(existing.element[0] * w - value.location.x, (1 - existing.element[1]) * h - value.location.y) < 16
                                {
                                    draggedIndex = existing.offset
                                } else if points.count < 12 {
                                    var updated = points
                                    updated.append([nx, ny])
                                    updated.sort { $0[0] < $1[0] }
                                    if let newIdx = updated.firstIndex(where: { abs($0[0] - nx) < 1e-6 }) {
                                        points = updated
                                        draggedIndex = newIdx
                                    }
                                }
                            }

                            if let idx = draggedIndex, idx < points.count {
                                var updated = points
                                if idx == 0 {
                                    updated[idx] = [0.0, ny]
                                } else if idx == updated.count - 1 {
                                    updated[idx] = [1.0, ny]
                                } else {
                                    let minX = updated[idx - 1][0] + 0.03
                                    let maxX = updated[idx + 1][0] - 0.03
                                    updated[idx] = [min(max(nx, minX), maxX), ny]
                                }
                                points = updated
                                onLiveChange()
                            }
                        }
                        .onEnded { _ in
                            draggedIndex = nil
                            onCommit(points)
                        }
                )
            }
            .frame(height: 150)

            HStack {
                Text(strings.curveHint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(strings.resetCurve) {
                    points = [[0.0, 0.0], [1.0, 1.0]]
                    onCommit(points)
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}
