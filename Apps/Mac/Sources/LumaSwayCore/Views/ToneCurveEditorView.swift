import SwiftUI

/// Interactive 4-channel (RGB / R / G / B) monotone tone curve canvas
/// styled with minimal chrome (double-click interior node to delete, icon reset).
public struct ToneCurveEditorView: View {
    @Binding var points: [[Double]]
    let accentColor: Color
    let sourceHistogram: [Float]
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
        sourceHistogram: [Float] = [],
        strings: AppStrings,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping ([[Double]]) -> Void
    ) {
        self._points = points
        self.accentColor = accentColor
        self.sourceHistogram = sourceHistogram
        self.strings = strings
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
    }

    public var body: some View {
        VStack(spacing: 8) {
            if !sourceHistogram.isEmpty {
                Text(zh ? "原片直方图" : "Source histogram")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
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
                    if let area = CurveHistogram.area(sourceHistogram, in: size) {
                        ctx.fill(area, with: .color(accentColor.opacity(0.29)))
                    }
                    drawToneGuides(in: &ctx, size: size)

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
                        let sampled = ToneCurveEditing.sample(sorted, inputs: samples.sorted())
                        var curvePath = Path()
                        for (idx, p) in sampled.enumerated() {
                            let pt = CGPoint(x: p.x * size.width, y: (1.0 - p.y) * size.height)
                            if idx == 0 { curvePath.move(to: pt) }
                            else { curvePath.addLine(to: pt) }
                        }
                        ctx.stroke(curvePath, with: .color(.black.opacity(0.55)), lineWidth: 3)
                        ctx.stroke(curvePath, with: .color(.white), lineWidth: 1.35)
                    }
                }

                // Control points
                ForEach(Array(points.enumerated()), id: \.offset) { idx, pt in
                    let active = selected == idx
                    Circle()
                        .fill(active ? Color.white : Color(white: 0.07))
                        .stroke(active ? Color.black : Color.white.opacity(0.9), lineWidth: 1.3)
                        .frame(width: active ? 15 : 12, height: active ? 15 : 12)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                        .position(x: pt[0] * w, y: (1.0 - pt[1]) * h)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .help(zh ? "点按选取或添加控制点，拖动调整，双击删除中间点。" :
                    "Click to select or add a point. Drag to adjust. Double-click an interior point to delete.")
            .gesture(chartGesture(in: geo.size))
            .accessibilityHidden(true)
        }
        .frame(height: 190)
        .padding(9)
        .background(Color(white: 0.055), in: RoundedRectangle(cornerRadius: 9))
    }

    private func drawToneGuides(in ctx: inout GraphicsContext, size: CGSize) {
        let names = zh ? ["黑色", "阴影", "中间调", "高光", "白色"]
                       : ["Blacks", "Shadows", "Midtones", "Highlights", "Whites"]
        for (i, name) in names.enumerated() {
            let x = size.width * CGFloat(i) / 4
            var guide = Path()
            guide.move(to: CGPoint(x: x, y: 0))
            guide.addLine(to: CGPoint(x: x, y: size.height))
            ctx.stroke(guide, with: .color(accentColor.opacity(0.38)), lineWidth: 0.8)
            let end = i >= 3
            let origin = CGPoint(x: x + (end ? -4 : 4), y: end ? size.height - 29 : 3)
            let anchor: UnitPoint = end ? .topTrailing : .topLeading
            let percent = Text("\(i * 25)%").font(.system(size: 10, weight: .semibold))
            ctx.draw(percent.foregroundColor(.white.opacity(0.72)), at: origin, anchor: anchor)
            if zh || size.width >= 224 {
                let label = Text(name).font(.system(size: 9, weight: .medium))
                ctx.draw(label.foregroundColor(.white.opacity(0.56)),
                         at: CGPoint(x: origin.x, y: origin.y + 12), anchor: anchor)
            }
        }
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
              let y = ToneCurveEditing.sample(points, inputs: [x]).first?.y else { return }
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
