import SwiftUI

/// The graph owns its touches. A drag edits the same anchor until the finger lifts,
/// even when it moves over another point or outside the graph.
struct CurveTool: View {
    let model: EditorModel
    let channel: CurveChannel
    let language: AppLanguage
    @State private var selected: Int?
    @State private var drag: (index: Int, origin: CGPoint)?
    @GestureState private var touching = false
    @State private var distribution: (recipe: EditRecipe, stats: ImageStats)?

    private var points: [[Double]] { model.curvePoints(channel) }
    private var active: Int? { selected.flatMap { points.indices.contains($0) ? $0 : nil } }
    private var canDelete: Bool { active.map { $0 > 0 && $0 < points.count - 1 } ?? false }
    private var accent: Color {
        switch channel {
        case .master: .studioInk
        case .red: .red
        case .green: Color(red: 0, green: 0.52, blue: 0.23)
        case .blue: .blue
        }
    }

    private var readout: String {
        guard let active else { return language.text("Tap to add · Drag to adjust · Double-tap to delete", "点按加点 · 拖动调整 · 双击删除") }
        let point = points[active]
        let x = Int((point[0] * 255).rounded())
        let y = Int((point[1] * 255).rounded())
        return language.text("Input \(x) → Output \(y)", "输入 \(x) → 输出 \(y)")
    }

    var body: some View {
        let recipe = model.curveInputRecipe(channel)
        let stats = distribution.flatMap { $0.recipe == recipe ? $0.stats : nil }
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Picker(language.text("Curve channel", "曲线通道"), selection: Binding(
                    get: { channel }, set: { model.selectControl($0.controlId) }
                )) {
                    ForEach(CurveChannel.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("adjust.curve.channel")
                Button { if let active { removePoint(at: active) } } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("Delete point", "删除控制点"))
                .disabled(!canDelete)
                .accessibilityIdentifier("adjust.curve.delete")
            }
            GeometryReader { geometry in
                let size = geometry.size
                Canvas { context, size in
                    draw(in: &context, size: size, stats: stats)
                }
                .overlay {
                    // SwiftUI Canvas clips paths at its edges. Draw handles in the outer inset.
                    let anchors = points
                    ForEach(anchors.indices, id: \.self) { i in
                        let point = anchors[i]
                        Circle()
                            .fill(i == active ? accent : Color.white)
                            .stroke(i == active ? .white : accent, lineWidth: 2)
                            .frame(width: i == active ? 16 : 12, height: i == active ? 16 : 12)
                            .position(x: point[0] * size.width, y: (1 - point[1]) * size.height)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle().inset(by: -10))
                .gesture(edit(in: size))
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { event in
                    guard let index = ToneCurveEditing.hit(event.location, size: size, points: points, radius: 22) else { return }
                    finishDrag()
                    removePoint(at: index)
                })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(stats == nil ? language.text("Curve graph", "曲线图")
                                    : language.text("\(channel.label) input histogram and curve", "\(channel.label) 输入直方图与曲线"))
                .accessibilityValue(readout)
                .accessibilityAdjustableAction { direction in
                    nudge(axis: 1, step: direction == .increment ? 1 : -1)
                }
                .accessibilityActions {
                    Button(language.text("Add midpoint", "添加中点"), action: addMidpoint)
                    Button(language.text("Previous anchor", "上一个控制点")) { selected = max(0, (active ?? 1) - 1) }
                    Button(language.text("Next anchor", "下一个控制点")) { selected = min(points.count - 1, (active ?? -1) + 1) }
                    Button(language.text("Increase input", "增大输入")) { nudge(axis: 0, step: 1) }
                    Button(language.text("Decrease input", "减小输入")) { nudge(axis: 0, step: -1) }
                }
                .accessibilityIdentifier("adjust.curve.histogram")
            }
            .padding(10)
            .background(.white.opacity(0.85), in: .rect(cornerRadius: 14))
            Text(readout).font(.footnote.monospacedDigit().weight(.medium))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .onChange(of: touching) { _, down in if !down { finishDrag() } }
        .onDisappear { finishDrag() }
        .onChange(of: points.count) { _, count in if count == 2 && drag == nil { selected = nil } }
        .task(id: recipe) {
            if let stats = await model.curveInputStats(for: channel), !Task.isCancelled {
                distribution = (recipe, stats)
            }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, stats: ImageStats?) {
        let anchors = points
        if let stats, let area = CurveHistogram.area(stats.curveHistogram(channel), in: size) {
            context.fill(area, with: .color(accent.opacity(0.16)))
        }
        for i in 0...8 {
            let x = size.width * CGFloat(i) / 8
            let y = size.height * CGFloat(i) / 8
            var grid = Path()
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(grid, with: .color(.black.opacity(i.isMultiple(of: 2) ? 0.21 : 0.11)), lineWidth: 0.8)
        }
        if let active, touching {
            let x = anchors[active][0] * size.width
            let y = (1 - anchors[active][1]) * size.height
            var guides = Path()
            guides.move(to: CGPoint(x: x, y: 0))
            guides.addLine(to: CGPoint(x: x, y: size.height))
            guides.move(to: CGPoint(x: 0, y: y))
            guides.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(guides, with: .color(accent.opacity(0.5)), lineWidth: 1)
        }
        var diagonal = Path()
        diagonal.move(to: CGPoint(x: 0, y: size.height))
        diagonal.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(diagonal, with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        func position(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: x * size.width, y: (1 - y) * size.height)
        }
        let samples = (0...128).map { Double($0) / 128 } + anchors.map { $0[0] }
        let line = ToneCurveEditing.sample(anchors, inputs: samples.sorted()).map { position($0.x, $0.y) }
        var path = Path()
        path.addLines(line)
        context.stroke(path, with: .color(accent), lineWidth: 2.3)
    }

    private func edit(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { event in
                guard size.width > 0, size.height > 0 else { return }
                var anchors = points
                if drag == nil {
                    let start = CGPoint(x: min(size.width, max(0, event.startLocation.x)),
                                        y: min(size.height, max(0, event.startLocation.y)))
                    let x = start.x / size.width
                    let y = 1 - start.y / size.height
                    let index: Int
                    if let hit = ToneCurveEditing.hit(start, size: size, points: anchors, radius: 22) {
                        index = hit
                    } else if let nearest = anchors.indices.min(by: { abs(anchors[$0][0] - x) < abs(anchors[$1][0] - x) }),
                              anchors.count == ToneCurveEditing.limit || abs(anchors[nearest][0] - x) * size.width < 5 {
                        // A vertical grab at an existing input should move it, never silently fail.
                        index = nearest
                        anchors[index][1] = y
                    } else if let inserted = ToneCurveEditing.inserting(x: x, y: y, in: anchors) {
                        index = inserted.index
                        anchors = inserted.points
                    } else { return }
                    selected = index
                    drag = (index, CGPoint(x: anchors[index][0], y: anchors[index][1]))
                }
                guard let drag else { return }
                let target = CGPoint(x: drag.origin.x + event.translation.width / size.width,
                                     y: min(1, max(0, drag.origin.y - event.translation.height / size.height)))
                guard let moved = Self.move(drag.index, to: target, in: anchors) else { return }
                if moved.index != drag.index {
                    self.drag = (moved.index, drag.origin)
                    selected = moved.index
                }
                if moved.points != points {
                    model.interactive = true
                    stage(moved.points)
                }
            }
            .onEnded { _ in finishDrag() }
    }

    /// A finger can travel across other anchors without getting pinned against a neighbor.
    /// Keep their coordinates intact and reinsert the moving anchor in input order.
    static func move(_ index: Int, to target: CGPoint, in points: [[Double]]) -> (index: Int, points: [[Double]])? {
        guard points.indices.contains(index) else { return nil }
        guard index > 0, index < points.count - 1 else {
            return ToneCurveEditing.dragging(index, to: target, in: points).map { (index, $0) }
        }
        var others = points
        let old = others.remove(at: index)
        let gap = 1.0 / 1024
        var x = min(others[others.count - 1][0] - gap, max(others[0][0] + gap, target.x))
        if let neighbor = others.first(where: { abs($0[0] - x) < gap }) {
            x = neighbor[0] + (old[0] < neighbor[0] ? -gap : gap)
        }
        if x > others[0][0], x < others[others.count - 1][0],
           let result = ToneCurveEditing.inserting(x: x, y: target.y, in: others) {
            return result
        }
        return ToneCurveEditing.dragging(index, to: target, in: points).map { (index, $0) }
    }

    private func finishDrag() {
        guard drag != nil else { return }
        drag = nil
        model.interactive = false
    }

    private func nudge(axis: Int, step: Double) {
        guard let active else { return }
        var pair = points[active]
        pair[axis] = min(1, max(0, pair[axis] + step / 255))
        if let updated = ToneCurveEditing.dragging(active, to: CGPoint(x: pair[0], y: pair[1]), in: points) {
            stage(updated)
        }
    }

    private func addMidpoint() {
        guard let x = ToneCurveEditing.midpoint(after: active ?? 0, in: points),
              let y = ToneCurveEditing.sample(points, inputs: [x]).first?.y,
              let change = ToneCurveEditing.inserting(x: x, y: y, in: points) else { return }
        selected = change.index
        stage(change.points)
    }

    private func removePoint(at index: Int) {
        var updated = points
        guard index > 0, index < updated.count - 1 else { return }
        updated.remove(at: index)
        selected = nil
        stage(updated)
    }

    private func stage(_ updated: [[Double]]) {
        let payload = JSONValue.array(updated.map { .array($0.map(JSONValue.number)) })
        model.stage(EditOperationPayload(op: "set", id: channel.controlId, value: payload), label: language.text("Curves", "曲线"))
    }
}
