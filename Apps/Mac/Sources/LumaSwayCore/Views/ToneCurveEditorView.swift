import SwiftUI

/// Interactive 4-channel (RGB / R / G / B) monotone tone curve canvas.
public struct ToneCurveEditorView: View {
    @Binding var points: [[Double]]
    let accentColor: Color
    let strings: AppStrings
    let onLiveChange: () -> Void
    let onCommit: ([[Double]]) -> Void

    @State private var draggedIndex: Int?

    public init(
        points: Binding<[[Double]]>,
        accentColor: Color = Color(red: 0.96, green: 0.68, blue: 0.28),
        strings: AppStrings,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping ([[Double]]) -> Void
    ) {
        self._points = points
        self.accentColor = accentColor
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
                    Canvas { ctx, size in
                        let gridColor = Color.white.opacity(0.07)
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
                            with: .color(.white.opacity(0.16)),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                        )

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
                            ctx.stroke(curvePath, with: .color(accentColor), lineWidth: 2)
                        }
                    }

                    ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                        Circle()
                            .fill(draggedIndex == idx ? accentColor : Color.white)
                            .stroke(Color.black.opacity(0.8), lineWidth: 1.5)
                            .frame(width: 11, height: 11)
                            .position(x: pt[0] * w, y: (1.0 - pt[1]) * h)
                    }
                }
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.09), lineWidth: 0.6))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let nx = Double(min(max(value.location.x / max(w, 1), 0.0), 1.0))
                            let ny = Double(min(max(1.0 - value.location.y / max(h, 1), 0.0), 1.0))

                            if draggedIndex == nil {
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
            .frame(height: 146)

            HStack {
                Text(strings.curveHint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.42))
                Spacer()
                Button(strings.resetCurve) {
                    points = [[0.0, 0.0], [1.0, 1.0]]
                    onCommit(points)
                }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}
