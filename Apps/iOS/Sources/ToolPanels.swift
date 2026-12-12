import SwiftUI

struct AdjustPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    @AppStorage("ios.starredTools") private var savedTools = ""
    @Binding var showToolbox: Bool

    private var favorites: Set<String> { Set(savedTools.split(separator: ",").map(String.init)) }
    private var currentID: String { model.activeToolID }
    private var toolName: String {
        switch model.specialty {
        case .geometry: language.text("Crop & rotate", "裁切与旋转")
        case .grading: language.text("Color wheels", "分区色轮")
        case .lut: language.text("Custom LUT", "自定义 LUT")
        case .mask: language.text("Grayscale mask", "灰度蒙版")
        case nil: model.activeControl?.kind == "curvePoints" ? language.text("Curves", "曲线")
            : model.activeControl?.label.text(for: language) ?? language.text("Adjust", "调整")
        }
    }

    var body: some View {
        Group {
            if model.showsAdjustmentControls {
                controls
            } else {
                QuickTools(model: model, language: language, favorites: favorites, select: model.selectTool, showingAll: $showToolbox)
            }
        }
        .disabled(model.info.readOnly || model.busy)
    }

    private var controls: some View {
        VStack(spacing: 3) {
            HStack(spacing: 8) {
                Button { showToolbox = true } label: {
                    Image(systemName: "square.grid.2x2")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(Color.studioInk)
                .accessibilityLabel(language.text("Toolbox", "工具箱"))
                .accessibilityIdentifier("adjust.toolbox")
                Spacer(minLength: 2)
                parameterMenu
                Spacer(minLength: 2)
                Button {
                    var updated = favorites
                    if updated.remove(currentID) == nil { updated.insert(currentID) }
                    savedTools = updated.sorted().joined(separator: ",")
                } label: {
                    Image(systemName: favorites.contains(currentID) ? "star.fill" : "star")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .foregroundStyle(Color.studioInk)
                .accessibilityLabel(favorites.contains(currentID) ? language.text("Unstar tool", "取消收藏工具") : language.text("Star tool", "收藏工具"))
                .accessibilityIdentifier("adjust.star")
            }
            .buttonStyle(.plain)
            ScrollView {
                switch model.specialty {
                case .geometry: GeometryControls(model: model, language: language)
                case .lut: lutChooser
                case .mask: maskChooser
                case .grading: GradingWheels(model: model, language: language)
                case nil:
                    if let control = model.activeControl {
                        if let channel = CurveChannel.allCases.first(where: { $0.controlId == control.id }) {
                            CurveTool(model: model, control: control, channel: channel, language: language)
                        } else {
                            scalarTool(control)
                        }
                    }
                }
            }
            .frame(minHeight: model.activeControl?.kind == "curvePoints" && model.specialty == nil
                   ? min(222, max(72, maximumHeight - 94)) : nil,
                   maxHeight: max(72, maximumHeight - 94))
            HStack(spacing: 8) {
                if model.specialty == nil, let control = model.activeControl {
                    Button(language.text("Reset", "重置")) {
                        if control.kind == "number" {
                            model.setNumber(nil, for: control, language: language)
                        } else {
                            model.stage(EditOperationPayload(op: "reset", id: control.id), label: toolName)
                        }
                    }
                }
                Button(language.text("Cancel", "取消")) {
                    model.interactive = false
                    model.manualDraft = nil
                    model.comparison = .result
                    model.showsAdjustmentControls = false
                }
                .accessibilityIdentifier("adjust.cancel")
                Spacer(minLength: 4)
                Button(language.text("Done", "完成")) { Task { await model.commitPreview() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canApplyPreview || model.manualDraft == nil)
                    .accessibilityIdentifier("adjust.apply")
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }

    @ViewBuilder private var parameterMenu: some View {
        let controls = model.canvasControls
        if controls.count > 1 {
            Menu {
                Picker(language.text("Parameter", "参数"), selection: Binding(
                    get: { model.selectedControl }, set: { model.selectCanvasControl($0) }
                )) {
                    ForEach(controls) { Label($0.label.text(for: language), systemImage: $0.parameterSymbol).tag($0.id) }
                }
            } label: {
                HStack(spacing: 4) {
                    if let control = model.activeControl { Image(systemName: control.parameterSymbol) }
                    Text(toolName)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .accessibilityLabel(toolName)
            .accessibilityHint(language.text("Choose a parameter in this draft.", "切换当前草稿中的参数。"))
            .accessibilityIdentifier("adjust.parameter")
        } else {
            Text(toolName).font(.subheadline.weight(.semibold)).multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private func scalarTool(_ control: ControlSpec) -> some View {
        if let scale = control.parameterScale {
            let number = model.number(control)
            let name = control.label.text(for: language)
            let readout = control.formattedNumber(number)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    nudge(control, scale: scale, direction: -1)
                    Text(readout)
                        .font(.title2.weight(.medium).monospacedDigit())
                        .frame(minWidth: 94)
                        .accessibilityIdentifier("adjust.value")
                    nudge(control, scale: scale, direction: 1)
                }
                ParameterSlider(value: Binding(get: { model.number(control) }, set: {
                    model.setNumber($0, for: control, language: language)
                }), scale: scale, label: name, readout: readout, showsNativeTicks: false,
                   onEditingChanged: { model.interactive = $0 })
                    .accessibilityIdentifier("adjust.slider")
                ParameterRuler(scale: scale)
                HStack {
                    Text(control.lowLabel?.text(for: language) ?? control.formattedNumber(scale.range.lowerBound))
                    Spacer()
                    Text(control.highLabel?.text(for: language) ?? control.formattedNumber(scale.range.upperBound))
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func nudge(_ control: ControlSpec, scale: ParameterScale, direction: Double) -> some View {
        let increment = scale.step ?? 1
        let number = model.number(control)
        let next = scale.bounded(number + direction * increment)
        let increase = direction > 0
        return Button {
            scale.signal(from: number, to: next)
            model.setNumber(next, for: control, language: language)
        } label: {
            Image(systemName: increase ? "plus" : "minus")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(.quaternary, in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(abs(next - number) < increment / 1000)
        .accessibilityLabel(increase ? language.text("Increase", "增加") : language.text("Decrease", "减少"))
        .accessibilityIdentifier(increase ? "adjust.increase" : "adjust.decrease")
    }

    private var lutChooser: some View {
        let selected = model.previewLUT
        return VStack(alignment: .leading, spacing: 8) {
            LookImportButton(model: model, language: language, kind: .lut)
            if let selected, let lut = model.info.luts.first(where: { $0.sha256 == selected.sha256 }) {
                HStack {
                    let readout = selected.strength.formatted(.percent.precision(.fractionLength(0)))
                    ParameterSlider(value: Binding(get: { model.previewLUT?.strength ?? 1 }, set: {
                        model.chooseLUT(lut, strength: $0, language: language)
                    }), scale: .strength, label: language.text("LUT strength", "LUT 强度"), readout: readout,
                       onEditingChanged: { model.interactive = $0 })
                    Text(readout).font(.footnote.monospacedDigit())
                }
                Button(language.text("Remove LUT", "移除 LUT"), systemImage: "nosign") { model.chooseLUT(nil, language: language) }
            }
            ForEach(model.info.luts) { record in
                let active = record.sha256 == selected?.sha256
                Button(record.name, systemImage: active ? "checkmark" : "cube") {
                    model.chooseLUT(record, strength: selected?.strength ?? 0.85, language: language)
                }
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var maskChooser: some View {
        let selected = model.previewMask
        return VStack(alignment: .leading, spacing: 8) {
            LookImportButton(model: model, language: language, kind: .mask)
            Text(selected?.inverted == true
                 ? language.text("Black applies all adjustments. White protects the original.", "黑色区域应用所有调色，白色区域保留原片。")
                 : language.text("Match the uncropped photo. White applies all adjustments, black protects the original.",
                                 "蒙版应与未裁切原片对齐。白色区域应用所有调色，黑色区域保留原片。"))
                .font(.footnote).foregroundStyle(.secondary)
            if let selected, let mask = model.info.masks.first(where: { $0.sha256 == selected.sha256 }) {
                Toggle(language.text("Invert mask", "反相蒙版"), isOn: Binding(get: { model.previewMask?.inverted ?? false }, set: {
                    model.chooseMask(mask, inverted: $0, language: language)
                }))
                Button(language.text("Remove mask", "移除蒙版"), systemImage: "nosign") { model.chooseMask(nil, language: language) }
            }
            ForEach(model.info.masks) { record in
                let active = selected?.sha256 == record.sha256
                Button(record.name, systemImage: active ? "checkmark" : "circle.lefthalf.filled") {
                    model.chooseMask(record, language: language)
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GeometryControls: View {
    let model: EditorModel
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(language.text("Rotate 90°", "旋转 90°"), systemImage: "rotate.right") {
                    model.rotateClockwise(label: language.text("Rotate", "旋转"))
                }
                .accessibilityIdentifier("geometry.rotate")
                Button(language.text("Reset crop", "重置裁切"), systemImage: "arrow.counterclockwise") {
                    model.stage(EditOperationPayload(op: "reset", id: "geometry.crop"), label: language.text("Reset crop", "重置裁切"))
                }
            }
            HStack {
                cropButton("1:1", aspect: 1)
                cropButton("4:5", aspect: 4 / 5)
                cropButton("3:2", aspect: 3 / 2)
            }
            HStack {
                Button(language.text("Flip horizontal", "水平翻转"), systemImage: "arrow.left.and.right") {
                    flip("geometry.flipH", current: model.info.recipe.geometryFlipH)
                }
                Button(language.text("Flip vertical", "垂直翻转"), systemImage: "arrow.up.and.down") {
                    flip("geometry.flipV", current: model.info.recipe.geometryFlipV)
                }
            }
        }
        .font(.footnote).buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func flip(_ id: String, current: Bool) {
        let operation = model.manualDraft?.operations.first { $0.controlId == id }
        let flipped: Bool
        if operation?.op == "reset" { flipped = false }
        else if let value = operation?.value?.numberValue { flipped = value >= 0.5 }
        else { flipped = current }
        let label = id == "geometry.flipH" ? language.text("Flip horizontal", "水平翻转") : language.text("Flip vertical", "垂直翻转")
        model.stage(EditOperationPayload(op: "set", id: id, value: .number(flipped ? 0 : 1)), label: label)
    }

    private func cropButton(_ name: String, aspect: Double) -> some View {
        Button {
            model.cropToAspectRatio(aspect, label: language.text("Crop \(name)", "裁切 \(name)"))
        } label: {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(lineWidth: 1.3)
                    .frame(width: 16 * min(1, aspect), height: 16 * min(1, 1 / aspect))
                    .accessibilityHidden(true)
                Text(name).monospacedDigit()
            }
        }
        .accessibilityLabel(name)
    }
}

private struct CurveTool: View {
    let model: EditorModel
    let control: ControlSpec
    let channel: CurveChannel
    let language: AppLanguage
    @State private var selected = 1
    @State private var distribution: (recipe: EditRecipe, stats: ImageStats)?

    private var points: [[Double]] { model.curvePoints(channel) }

    var body: some View {
        let recipe = model.curveInputRecipe(channel)
        let stats = distribution.flatMap { $0.recipe == recipe ? $0.stats : nil }
        VStack(spacing: 3) {
            Picker(language.text("Curve channel", "曲线通道"), selection: Binding(
                get: { channel }, set: { model.selectControl($0.controlId) }
            )) {
                ForEach(CurveChannel.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("adjust.curve.channel")
            Canvas { context, size in
                var grid = Path()
                for division in 1...3 {
                    let x = size.width * CGFloat(division) / 4
                    let y = size.height * CGFloat(division) / 4
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(grid, with: .color(.secondary.opacity(0.25)), lineWidth: 0.6)
                if let stats {
                    let bins = histogram(stats)
                    let peak = bins.max() ?? 0
                    if peak > 0 {
                        let step = size.width / CGFloat(bins.count)
                        var bars = Path()
                        for (index, value) in bins.enumerated() {
                            let height = size.height * CGFloat(value / peak)
                            bars.addRect(CGRect(x: CGFloat(index) * step, y: size.height - height,
                                                width: step, height: height))
                        }
                        context.fill(bars, with: .color(histogramColor.opacity(0.22)))
                    }
                }
                func position(_ pair: [Double]) -> CGPoint {
                    CGPoint(x: pair[0] * size.width, y: (1 - pair[1]) * size.height)
                }
                var line = Path()
                line.move(to: position(points[0]))
                for pair in points.dropFirst() { line.addLine(to: position(pair)) }
                context.stroke(line, with: .color(.studioInk), lineWidth: 1.5)
                for (index, pair) in points.enumerated() {
                    let point = position(pair)
                    let radius: CGFloat = index == indexToEdit ? 4.5 : 3
                    let circle = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
                    context.fill(Path(ellipseIn: circle), with: .color(index == indexToEdit ? .studioInk : .white))
                    context.stroke(Path(ellipseIn: circle), with: .color(.studioInk), lineWidth: 1)
                }
            }
            .frame(height: 78)
            .background(Color.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(stats == nil ? language.text("Curve graph", "曲线图")
                                : language.text("\(channel.label) input histogram and curve", "\(channel.label) 输入直方图与曲线"))
            .accessibilityIdentifier("adjust.curve.histogram")
            HStack {
                Menu(language.text("Point \(indexToEdit + 1)", "点 \(indexToEdit + 1)")) {
                    ForEach(points.indices, id: \.self) { index in
                        Button(language.text("Point \(index + 1)", "点 \(index + 1)")) { selected = index }
                    }
                }
                Spacer()
                Button(language.text("Add", "添加"), action: addPoint).disabled(points.count >= 32)
                Button(language.text("Remove", "删除"), action: removePoint).disabled(!isInterior)
            }
            .font(.footnote).buttonStyle(.bordered)
            if isInterior {
                let previous = points[indexToEdit - 1][0]
                let next = points[indexToEdit + 1][0]
                let margin = min(0.005, (next - previous) / 4)
                let range = min(previous + margin, points[indexToEdit][0])...max(next - margin, points[indexToEdit][0])
                pointSlider(label: language.text("Input", "输入"), component: 0, range: range)
            }
            pointSlider(label: language.text("Output", "输出"), component: 1, range: 0...1)
        }
        .onChange(of: control.id) { _, _ in selected = 1 }
        .task(id: recipe) {
            if let stats = await model.curveInputStats(recipe), !Task.isCancelled {
                distribution = (recipe, stats)
            }
        }
    }

    private func histogram(_ stats: ImageStats) -> [Float] {
        switch channel {
        case .master: zip(zip(stats.histogramR32, stats.histogramG32), stats.histogramB32).map { $0.0.0 + $0.0.1 + $0.1 }
        case .red: stats.histogramR32
        case .green: stats.histogramG32
        case .blue: stats.histogramB32
        }
    }

    private var histogramColor: Color {
        switch channel {
        case .master: .studioInk
        case .red: .red
        case .green: .green
        case .blue: .blue
        }
    }

    private var indexToEdit: Int { min(selected, points.count - 1) }
    private var isInterior: Bool { indexToEdit > 0 && indexToEdit < points.count - 1 }

    private func pointSlider(label: String, component: Int, range: ClosedRange<Double>) -> some View {
        let value = points[indexToEdit][component]
        return HStack {
            Text(label).font(.footnote)
            ParameterSlider(value: Binding(get: { value }, set: { value in
                var updated = points
                updated[indexToEdit][component] = value
                stage(updated)
            }), scale: ParameterScale(range: range), label: label,
               readout: value.formatted(.number.precision(.fractionLength(2))), onEditingChanged: { model.interactive = $0 })
                .accessibilityIdentifier("adjust.curve.\(component)")
            Text(value.formatted(.number.precision(.fractionLength(2))))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func addPoint() {
        var updated = points
        guard let index = (1..<updated.count).max(by: {
            updated[$0][0] - updated[$0 - 1][0] < updated[$1][0] - updated[$1 - 1][0]
        }), updated.count < 32 else { return }
        let left = updated[index - 1]
        let right = updated[index]
        updated.insert([(left[0] + right[0]) / 2, (left[1] + right[1]) / 2], at: index)
        selected = index
        stage(updated)
    }

    private func removePoint() {
        guard isInterior else { return }
        var updated = points
        updated.remove(at: indexToEdit)
        selected = max(0, indexToEdit - 1)
        stage(updated)
    }

    private func stage(_ updated: [[Double]]) {
        let payload = JSONValue.array(updated.map { .array($0.map(JSONValue.number)) })
        model.stage(EditOperationPayload(op: "set", id: control.id, value: payload), label: language.text("Curves", "曲线"))
    }
}

extension JSONValue {
    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }
}
