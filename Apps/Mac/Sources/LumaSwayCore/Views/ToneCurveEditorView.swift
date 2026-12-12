import SwiftUI

/// Interactive 4-channel (RGB / R / G / B) monotone tone curve canvas
/// styled with minimal chrome (double-click interior node to delete, icon reset).
public struct ToneCurveEditorView: View {
    @Binding var points: [[Double]]
    let accentColor: Color
    let strings: AppStrings
    let onLiveChange: () -> Void
    let onCommit: ([[Double]]) -> Void

    @State private var selectedIndex = 0
    @State private var drag: (before: [[Double]], index: Int)?
    private var selected: Int { min(selectedIndex, max(0, points.count - 1)) }
    private var zh: Bool { strings.lang == .zhCN }

    public init(
        points: Binding<[[Double]]>,
        accentColor: Color = .white,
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
        VStack(spacing: 8) {
            chart
            pointControls
            HStack(spacing: 10) {
                coordinateField(0, title: zh ? "输入" : "Input")
                coordinateField(1, title: zh ? "输出" : "Output")
            }
            .id(selected)
        }
    }

    private var chart: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                Canvas { ctx, size in
                    // 4x4 darkroom grid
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

                    // Reference diagonal
                    var diag = Path()
                    diag.move(to: CGPoint(x: 0, y: size.height))
                    diag.addLine(to: CGPoint(x: size.width, y: 0))
                    ctx.stroke(
                        diag,
                        with: .color(.white.opacity(0.16)),
                        style: StrokeStyle(lineWidth: 1, dash: [3, 4])
                    )

                    let sorted = points.sorted { $0[0] < $1[0] }
                    if sorted.count >= 2 {
                        let samples = (0...96).map { Double($0) / 96 } + sorted.map { $0[0] }
                        let sampled = sampleMonotoneCurve(sorted, inputs: samples.sorted())
                        var curvePath = Path()
                        var areaPath = Path()
                        for (idx, p) in sampled.enumerated() {
                            let pt = CGPoint(x: p.x * size.width, y: (1.0 - p.y) * size.height)
                            if idx == 0 {
                                curvePath.move(to: pt)
                                areaPath.move(to: CGPoint(x: pt.x, y: size.height))
                                areaPath.addLine(to: pt)
                            } else {
                                curvePath.addLine(to: pt)
                                areaPath.addLine(to: pt)
                            }
                        }
                        if let last = sampled.last {
                            areaPath.addLine(to: CGPoint(x: last.x * size.width, y: size.height))
                            areaPath.closeSubpath()
                        }
                        ctx.fill(areaPath, with: .color(.white.opacity(0.06)))
                        ctx.stroke(curvePath, with: .color(accentColor.opacity(0.32)), lineWidth: 5)
                        ctx.stroke(curvePath, with: .color(accentColor), lineWidth: 2)
                    }
                }

                // Control points
                ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                    let active = selected == idx
                    Circle()
                        .fill(active ? Color.black : Color.white)
                        .stroke(active ? Color.white : Color.black.opacity(0.85), lineWidth: 1.5)
                        .frame(width: active ? 13 : 10, height: active ? 13 : 10)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                        .position(x: pt[0] * w, y: (1.0 - pt[1]) * h)
                        .accessibilityHidden(true)
                }
            }
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.white.opacity(0.10), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
            .help(zh ? "点按选取或添加控制点，拖动调整，双击删除中间点。" :
                    "Click to select or add a point. Drag to adjust. Double-click an interior point to delete.")
            .gesture(chartGesture(in: geo.size))
            .accessibilityHidden(true)
        }
        .frame(height: 168)
    }

    private var pointControls: some View {
        let title = zh ? "控制点" : "Point"
        let add = zh ? "添加控制点" : "Add point"
        let remove = zh ? "删除控制点" : "Delete point"
        return HStack(spacing: 10) {
            Stepper(value: Binding(get: { selected }, set: { selectedIndex = $0 }),
                    in: 0...max(0, points.count - 1)) {
                Text("\(title) \(selected + 1) / \(points.count)").monospacedDigit()
            }
            .fixedSize()
            .accessibilityLabel(title)
            .accessibilityValue("\(selected + 1) / \(points.count)")
            Spacer(minLength: 0)
            Button(add, systemImage: "plus", action: addPoint)
                .help(add)
                .disabled(points.count >= ToneCurveEditing.limit)
            Button(remove, systemImage: "minus") { removePoint(selected) }
                .help(remove)
                .disabled(selected == 0 || selected == points.count - 1)
            Button(strings.resetCurve, systemImage: "arrow.counterclockwise") {
                selectedIndex = 0
                commit([[0, 0], [1, 1]])
            }
            .help(strings.resetCurve)
            .disabled(points == [[0, 0], [1, 1]])
        }
        .font(.system(size: 12))
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .controlSize(.small)
    }

    @ViewBuilder private func coordinateField(_ axis: Int, title: String) -> some View {
        if points.indices.contains(selected) {
            CurveCoordinateField(title: title, zh: zh, points: points, index: selected, axis: axis,
                                 onCommit: commit)
        }
    }

    private func commit(_ updated: [[Double]]) {
        guard points != updated else { return }
        points = updated
        onCommit(updated)
    }

    private func removePoint(_ index: Int) {
        guard index > 0, index < points.count - 1 else { return }
        var updated = points
        updated.remove(at: index)
        selectedIndex = index - 1
        commit(updated)
    }

    private func addPoint() {
        guard let x = ToneCurveEditing.midpoint(after: selected, in: points),
              let y = sampleMonotoneCurve(points, inputs: [x]).first?.y else { return }
        selectOrInsert(x: x, y: y)
    }

    private func selectOrInsert(x: Double, y: Double) {
        if let hit = points.firstIndex(where: { abs($0[0] - x) <= ToneCurveEditing.epsilon }) {
            selectedIndex = hit
        } else if let change = ToneCurveEditing.inserting(x: x, y: y, in: points) {
            selectedIndex = change.index
            commit(change.points)
        }
    }

    private func chartGesture(in size: CGSize) -> some Gesture {
        func value(_ location: CGPoint) -> CGPoint {
            CGPoint(x: max(0, min(1, location.x / max(1, size.width))),
                    y: max(0, min(1, 1 - location.y / max(1, size.height))))
        }
        let movement = DragGesture(minimumDistance: 3)
            .onChanged { event in
                if drag == nil {
                    let start = value(event.startLocation)
                    if let i = ToneCurveEditing.hit(event.startLocation, size: size, points: points) {
                        drag = (points, i)
                    } else if let change = ToneCurveEditing.inserting(x: start.x, y: start.y, in: points) {
                        drag = (points, change.index)
                        points = change.points
                    }
                }
                guard let drag, points.indices.contains(drag.index) else { return }
                selectedIndex = drag.index
                let location = value(event.location)
                if let next = ToneCurveEditing.dragging(drag.index, to: location, in: points) {
                    points = next
                    onLiveChange()
                }
            }
            .onEnded { _ in
                defer { drag = nil }
                if let drag, drag.before != points { onCommit(points) }
            }

        let single = SpatialTapGesture().onEnded { event in
            if let i = ToneCurveEditing.hit(event.location, size: size, points: points) {
                selectedIndex = i
            } else {
                let p = value(event.location)
                selectOrInsert(x: p.x, y: p.y)
            }
        }
        let double = SpatialTapGesture(count: 2).onEnded { event in
            if let i = ToneCurveEditing.hit(event.location, size: size, points: points) {
                removePoint(i)
            }
        }
        return movement.exclusively(before: double.exclusively(before: single))
    }

    /// Fritsch–Carlson monotone cubic interpolation for smooth visual curve rendering.
    private func sampleMonotoneCurve(_ pts: [[Double]], inputs: [Double]) -> [CGPoint] {
        let n = pts.count
        guard n >= 2 else { return [] }

        var d = Array(repeating: 0.0, count: n - 1)
        var h = Array(repeating: 0.0, count: n - 1)
        for i in 0..<(n - 1) {
            h[i] = max(pts[i + 1][0] - pts[i][0], ToneCurveEditing.epsilon)
            d[i] = (pts[i + 1][1] - pts[i][1]) / h[i]
        }

        var m = Array(repeating: 0.0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) {
            if d[i - 1] * d[i] <= 0 {
                m[i] = 0
            } else {
                m[i] = (d[i - 1] + d[i]) * 0.5
            }
        }
        for i in 0..<(n - 1) {
            if d[i] == 0 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let a = m[i] / d[i]
                let b = m[i + 1] / d[i]
                let s = a * a + b * b
                if s > 9 {
                    let tau = 3.0 / sqrt(s)
                    m[i] = tau * a * d[i]
                    m[i + 1] = tau * b * d[i]
                }
            }
        }

        var out: [CGPoint] = []
        out.reserveCapacity(inputs.count)
        for x in inputs {
            var seg = n - 2
            for i in 0..<(n - 1) {
                if x <= pts[i + 1][0] {
                    seg = i
                    break
                }
            }
            let x0 = pts[seg][0]
            let y0 = pts[seg][1]
            let y1 = pts[seg + 1][1]
            let dx = h[seg]
            let t = min(max((x - x0) / dx, 0.0), 1.0)
            let t2 = t * t
            let t3 = t2 * t
            let h00 = 2 * t3 - 3 * t2 + 1
            let h10 = t3 - 2 * t2 + t
            let h01 = -2 * t3 + 3 * t2
            let h11 = t3 - t2
            let y = min(max(h00 * y0 + h10 * dx * m[seg] + h01 * y1 + h11 * dx * m[seg + 1], 0.0), 1.0)
            out.append(CGPoint(x: x, y: y))
        }
        return out
    }
}

/// Preserve imported coordinates at full precision. The Rust contract accepts
/// 2…32 points with strictly increasing inputs and unrestricted output order.
enum ToneCurveEditing {
    static let limit = 32
    static let epsilon = 1e-9

    static func hit(_ location: CGPoint, size: CGSize, points: [[Double]]) -> Int? {
        func distance(_ index: Int) -> CGFloat {
            let point = points[index]
            return hypot(point[0] * size.width - location.x, (1 - point[1]) * size.height - location.y)
        }
        guard let nearest = points.indices.min(by: { distance($0) < distance($1) }),
              distance(nearest) <= 10 else { return nil }
        return nearest
    }

    static func midpoint(after index: Int, in points: [[Double]]) -> Double? {
        guard points.count >= 2, points.count < limit else { return nil }
        let left = min(index, points.count - 2)
        let gaps = points.indices.dropLast()
        let widest = gaps.max { points[$0 + 1][0] - points[$0][0] < points[$1 + 1][0] - points[$1][0] }
        for i in [left, widest ?? left] where gaps.contains(i) {
            let x = (points[i][0] + points[i + 1][0]) / 2
            if x > points[i][0] + epsilon, x + epsilon < points[i + 1][0] { return x }
        }
        return nil
    }

    static func inserting(x: Double, y: Double, in points: [[Double]]) -> (index: Int, points: [[Double]])? {
        guard points.count < limit else { return nil }
        let index = points.firstIndex { $0[0] >= x } ?? points.count
        var result = points
        result.insert([x, y], at: index)
        guard let valid = replacing(index, x: x, y: y, in: result) else { return nil }
        return (index, valid)
    }

    static func replacing(_ index: Int, x: Double, y: Double, in points: [[Double]]) -> [[Double]]? {
        guard points.indices.contains(index), (0...1).contains(x), (0...1).contains(y),
              index == 0 || x > points[index - 1][0] + epsilon,
              index == points.count - 1 || x + epsilon < points[index + 1][0] else { return nil }
        var updated = points
        updated[index] = [x, y]
        return updated
    }

    static func dragging(_ index: Int, to location: CGPoint, in points: [[Double]]) -> [[Double]]? {
        guard points.indices.contains(index) else { return nil }
        let current = points[index][0]
        var x = current
        if index > 0 && index < points.count - 1 {
            let lower = min(current, points[index - 1][0] + 2 * epsilon)
            let upper = max(current, points[index + 1][0] - 2 * epsilon)
            x = min(max(location.x, lower), upper)
        }
        return replacing(index, x: x, y: location.y, in: points)
    }

    static func coordinate(_ text: String) -> Double? {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), (0...1).contains(value) else { return nil }
        return value
    }
}

private struct CurveCoordinateField: View {
    let title: String
    let zh: Bool
    let points: [[Double]]
    let index: Int
    let axis: Int
    let onCommit: ([[Double]]) -> Void
    @State private var draft: String?
    @FocusState private var editing: Bool

    private var value: Double { points[index][axis] }

    private var candidate: [[Double]]? {
        guard let draft, let number = ToneCurveEditing.coordinate(draft) else { return nil }
        let p = points[index]
        return ToneCurveEditing.replacing(index, x: axis == 0 ? number : p[0],
                                          y: axis == 1 ? number : p[1], in: points)
    }

    var body: some View {
        let invalid = draft != nil && candidate == nil
        let hint = axis == 0
            ? (zh ? "输入值在 0 到 1 之间，需按控制点顺序严格递增。" : "Input must be between 0 and 1 and increase from point to point.")
            : (zh ? "输出值在 0 到 1 之间。" : "Output must be between 0 and 1.")
        VStack(alignment: .leading, spacing: 4) {
            Text("\(title) · 0–1").font(.caption).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(title, text: Binding(get: { draft ?? String(value) }, set: { draft = $0 }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12).monospacedDigit())
                .focused($editing)
                .onSubmit {
                    guard !invalid else { return }
                    apply()
                    editing = false
                }
                .onChange(of: editing) { _, active in if !active { apply() } }
                .onChange(of: points) { draft = nil }
                .onExitCommand { draft = nil; editing = false }
                .overlay(alignment: .trailing) {
                    if invalid {
                        Image(systemName: "exclamationmark.circle").padding(.trailing, 4)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel(title)
                .accessibilityHint(hint)
                .help(hint)
        }
    }

    private func apply() {
        defer { draft = nil }
        if let candidate, candidate != points { onCommit(candidate) }
    }
}
