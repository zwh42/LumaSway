import SwiftUI

struct LooksPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(language.text("Looks", "风格")).font(.subheadline.weight(.semibold))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.schema.presets) { preset in
                        Button {
                            selected = preset.id
                            model.selectPreset(preset, name: preset.name.text(for: language))
                        } label: {
                            Text(preset.name.text(for: language)).font(.footnote.weight(.medium))
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 11).frame(minHeight: 44)
                                .background(selected == preset.id ? Color.filmAccent.opacity(0.17) : Color.filmCanvas,
                                            in: .rect(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == preset.id ? .isSelected : [])
                        .accessibilityIdentifier("look.\(preset.id)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            if let preset = model.schema.presets.first(where: { $0.id == selected }) {
                Text(preset.description.text(for: language)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                strengthSlider
            }
            HStack {
                Button(language.text("Cancel", "取消")) {
                    selected = nil
                    model.presetDraft = nil
                }
                .buttonStyle(.bordered)
                .disabled(model.presetDraft == nil)
                Spacer()
                Button(language.text("Apply look", "应用风格")) {
                    Task { await model.commitPreview(); selected = nil }
                }
                .buttonStyle(.borderedProminent).foregroundStyle(Color.filmCanvas)
                .disabled(!model.canApplyPreview || model.presetDraft == nil)
                .accessibilityIdentifier("look.apply")
            }
        }
        .padding(12)
        .frame(maxHeight: maximumHeight)
        .background(Color.filmPanel)
        .disabled(model.info.readOnly)
        .onAppear {
            selected = model.schema.presets.first(where: { $0.name.text(for: language) == model.presetDraft?.summary })?.id
        }
    }

    private var strengthSlider: some View {
        HStack {
            Text(language.text("Strength", "强度")).font(.footnote)
            Slider(value: Binding(get: { model.presetStrength }, set: {
                model.presetStrength = $0
                model.comparison = .result
            }), in: 0...1, onEditingChanged: { model.interactive = $0 })
                .accessibilityLabel(language.text("Look strength", "风格强度"))
            Text(model.presetStrength.formatted(.percent.precision(.fractionLength(0))))
                .font(.footnote.monospacedDigit()).frame(minWidth: 39, alignment: .trailing)
        }
    }
}

struct AdjustPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    let importLUT: () -> Void
    @Binding var specialty: Specialty?

    enum Specialty { case geometry, lut }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(language.text("Light and color", "光影与色彩")).font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    model.showAdvanced.toggle()
                    if !model.showAdvanced {
                        specialty = nil
                        model.selectControl("light.exposure")
                    }
                } label: {
                    Label(model.showAdvanced ? language.text("Basic", "基础") : language.text("Pro", "专业"),
                          systemImage: model.showAdvanced ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold)).frame(minHeight: 40)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.filmAccent)
                .accessibilityIdentifier("adjust.pro")
            }
            controlChooser
            ScrollView {
                switch specialty {
                case .geometry: GeometryControls(model: model, language: language)
                case .lut: lutChooser
                case nil:
                    if let control = model.activeControl {
                        if control.kind == "curvePoints" {
                            if let channel = CurveChannel.allCases.first(where: { $0.controlId == control.id }) {
                                CurveTool(model: model, control: control, channel: channel, language: language)
                            }
                        } else {
                            scalarTool(control)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: max(64, maximumHeight - 108))
            HStack(spacing: 8) {
                Button(language.text("Reset", "重置")) {
                    guard let control = model.activeControl else { return }
                    let label = control.kind == "curvePoints" ? language.text("Curves", "曲线") : control.label.text(for: language)
                    model.stage(EditOperationPayload(op: "reset", id: control.id), label: label)
                }
                .buttonStyle(.bordered)
                .disabled(specialty != nil)
                Button(language.text("Cancel", "取消")) { model.manualDraft = nil }
                    .buttonStyle(.bordered).disabled(model.manualDraft == nil)
                Spacer(minLength: 4)
                Button(language.text("Done", "完成")) { Task { await model.commitPreview() } }
                    .buttonStyle(.borderedProminent).foregroundStyle(Color.filmCanvas)
                    .disabled(!model.canApplyPreview || model.manualDraft == nil)
                    .accessibilityIdentifier("adjust.apply")
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 13).padding(.bottom, 10)
        .background(Color.filmPanel)
        .disabled(model.info.readOnly)
    }

    private var controlChooser: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                if model.controls.contains(where: { $0.id == CurveChannel.master.controlId }) {
                    controlButton(CurveChannel.master.controlId, title: language.text("Curves", "曲线"),
                                  selected: model.activeControl?.kind == "curvePoints")
                }
                ForEach(model.controls.filter { $0.kind != "curvePoints" }) { control in
                    let name = model.showAdvanced ? control.label : control.plainLabel
                    controlButton(control.id, title: name.text(for: language), selected: model.selectedControl == control.id)
                }
                if model.showAdvanced {
                    Button { specialty = .geometry; model.manualDraft = nil } label: {
                        chip(language.text("Crop and rotate", "裁切与旋转"), selected: specialty == .geometry)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("control.geometry")
                    Button { specialty = .lut; model.manualDraft = nil } label: { chip("LUT", selected: specialty == .lut) }
                        .buttonStyle(.plain).accessibilityIdentifier("control.lut")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func controlButton(_ id: String, title: String, selected: Bool) -> some View {
        let current = specialty == nil && selected
        return Button {
            specialty = nil
            model.selectControl(id)
        } label: {
            chip(title, selected: current)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("control.\(id)")
    }

    private func chip(_ title: String, selected: Bool) -> some View {
        Text(title).font(.footnote.weight(selected ? .semibold : .regular)).fixedSize()
            .padding(.horizontal, 10).frame(minHeight: 44)
            .foregroundStyle(selected ? Color.filmAccent : Color.primary)
            .background(selected ? Color.filmAccent.opacity(0.12) : Color.filmCanvas, in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private func scalarTool(_ control: ControlSpec) -> some View {
        if let lower = control.min, let upper = control.max, lower < upper {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(control.label.text(for: language)).font(.footnote.weight(.semibold))
                    Spacer()
                    Text(format(model.number(control), unit: control.unit))
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.filmAccent)
                        .accessibilityIdentifier("adjust.value")
                }
                Slider(value: Binding(get: { model.number(control) }, set: {
                    model.setNumber($0, for: control, language: language)
                }), in: lower...upper, step: control.step ?? 1, onEditingChanged: { model.interactive = $0 })
                    .accessibilityLabel(control.label.text(for: language))
                    .accessibilityIdentifier("adjust.slider")
                HStack {
                    Text(control.lowLabel?.text(for: language) ?? "")
                    Spacer()
                    Text(control.highLabel?.text(for: language) ?? "")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var lutChooser: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button(action: importLUT) { Label(language.text("Import .cube", "导入 .cube"), systemImage: "plus") }
                .buttonStyle(.bordered)
            ForEach(model.info.luts) { record in
                Button(record.name) { model.chooseLUT(record, language: language) }.buttonStyle(.bordered)
            }
            if model.info.recipe.lookLut != nil {
                Button(language.text("Remove LUT", "移除 LUT")) { model.chooseLUT(nil, language: language) }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func format(_ value: Double, unit: String) -> String {
        let precision = unit == "EV" ? 2 : 0
        let number = value.formatted(.number.precision(.fractionLength(precision)).sign(strategy: .always(includingZero: false)))
        return unit == "EV" || unit == "K" ? "\(number) \(unit)" : number
    }
}

private struct GeometryControls: View {
    let model: EditorModel
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(language.text("Rotate 90°", "旋转 90°")) {
                    let prior = model.manualDraft?.operations.first(where: { $0.controlId == "geometry.rotate90" })?.value
                    let angle = prior?.numberValue ?? Double(model.info.recipe.geometryRotate90)
                    model.stage(EditOperationPayload(op: "set", id: "geometry.rotate90", value: .number((angle + 90).truncatingRemainder(dividingBy: 360))),
                                label: language.text("Rotate", "旋转"))
                }
                Button(language.text("Reset crop", "重置裁切")) {
                    model.stage(EditOperationPayload(op: "reset", id: "geometry.crop"), label: language.text("Reset crop", "重置裁切"))
                }
            }
            HStack {
                Button("1:1") { crop(aspect: 1, name: "1:1") }
                Button("4:5") { crop(aspect: 4 / 5, name: "4:5") }
                Button("3:2") { crop(aspect: 3 / 2, name: "3:2") }
            }
            HStack {
                Button(language.text("Flip horizontal", "水平翻转")) {
                    flip("geometry.flipH", current: model.info.recipe.geometryFlipH)
                }
                Button(language.text("Flip vertical", "垂直翻转")) {
                    flip("geometry.flipV", current: model.info.recipe.geometryFlipV)
                }
            }
        }
        .font(.footnote).buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func flip(_ id: String, current: Bool) {
        let value = model.manualDraft?.operations.first(where: { $0.controlId == id })?.value?.numberValue
        let flipped = value.map { $0 >= 0.5 } ?? current
        let label = id == "geometry.flipH" ? language.text("Flip horizontal", "水平翻转") : language.text("Flip vertical", "垂直翻转")
        model.stage(EditOperationPayload(op: "set", id: id, value: .number(flipped ? 0 : 1)), label: label)
    }

    private func crop(aspect: Double, name: String) {
        let rotated = model.info.recipe.geometryRotate90 % 180 == 90
        let original = Double(model.info.width) / Double(model.info.height)
        let source = rotated ? 1 / original : original
        let width = min(1, aspect / source)
        let height = min(1, source / aspect)
        let value: JSONValue = .object([
            "x": .number((1 - width) / 2), "y": .number((1 - height) / 2),
            "width": .number(width), "height": .number(height)
        ])
        model.stage(EditOperationPayload(op: "set", id: "geometry.crop", value: value), label: language.text("Crop \(name)", "裁切 \(name)"))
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
                context.stroke(line, with: .color(.filmAccent), lineWidth: 1.5)
                for (index, pair) in points.enumerated() {
                    let point = position(pair)
                    let circle = CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: circle), with: .color(index == indexToEdit ? .white : .filmAccent))
                }
            }
            .frame(height: 78)
            .background(Color.filmCanvas)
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
        case .master: .white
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
            Slider(value: Binding(get: { value }, set: { value in
                var updated = points
                updated[indexToEdit][component] = value
                stage(updated)
            }), in: range, onEditingChanged: { model.interactive = $0 })
                .accessibilityLabel(label).accessibilityIdentifier("adjust.curve.\(component)")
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

private extension JSONValue {
    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }
}
