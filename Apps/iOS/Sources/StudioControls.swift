import SwiftUI

extension EditorModel {
    func scalar(_ id: String) -> Double {
        guard let spec = schema.controls.first(where: { $0.id == id }) else { return 0 }
        return number(spec)
    }

    func stageScalars(_ updates: [String: Double], label: String) {
        var ops = manualDraft?.operations.filter { updates[$0.controlId] == nil } ?? []
        for spec in schema.controls {
            guard let value = updates[spec.id],
                  .number(value) != (inspection.controlValues?[spec.id] ?? spec.defaultValue) else { continue }
            ops.append(.init(op: "set", id: spec.id, value: .number(value)))
        }
        stageGroup(ops, label: label)
    }

    func localDraft(_ slot: Int) -> LocalAdjustmentLayer {
        var recipe = info.recipe
        for op in manualDraft?.operations ?? [] {
            if let path = LocalAdjustmentLayer.paths[op.controlId], let v = op.value?.numberValue {
                recipe[keyPath: path] = v
            }
        }
        return recipe[local: slot]
    }

    func stageLayer(_ layer: LocalAdjustmentLayer, slot: Int, label: String) {
        var target = info.recipe
        target[local: slot] = layer
        let fields = LocalAdjustmentLayer.paths.filter { $0.key.hasPrefix("local.\(slot).") }
        stageScalars(fields.mapValues { target[keyPath: $0] }, label: label)
    }
}

struct StudioControls: View {
    let model: EditorModel
    let language: AppLanguage
    @State private var slot = 1
    @State private var second = false
    @State private var coverage = false
    @State private var sampling = false
    private var zh: Bool { language == .zhCN }
    private var prefix: String { "\(model.activeToolID).\(slot)." }
    private var layer: LocalAdjustmentLayer { model.localDraft(slot) }
    private var title: String {
        switch model.specialty {
        case .local: zh ? "局部图层" : "Local layers"
        case .point: zh ? "点颜色" : "Point color"
        default: zh ? "相框" : "Frame"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            if model.specialty == .frame {
                frameTools
            } else {
                HStack {
                    Picker(title, selection: $slot) {
                        ForEach(1...3, id: \.self) { index in Text("\(index)").tag(index) }
                    }.pickerStyle(.segmented).onChange(of: slot) { second = false }
                    toggle(prefix + "enabled", zh ? "启用" : "Enabled")
                    Button(zh ? "重置" : "Reset") { reset(prefix) }.buttonStyle(.bordered)
                }
                if model.specialty == .local { localTools } else { pointTools }
            }
        }
        .font(.subheadline)
        .sheet(isPresented: $sampling) {
            SamplingSheet(model: model, language: language, slot: slot, second: second)
        }
    }

    private var frameTools: some View {
        let labels = [zh ? "无" : "Off", zh ? "等宽" : "Even", "1:1", "4:5", "5:4", "9:16", "2:1", "16:9"]
        let current = Int(model.scalar("frame.style"))
        return VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                ForEach(labels.indices, id: \.self) { i in
                    Button {
                        if i == 0 { reset("frame.") }
                        else {
                            var fields = ["frame.style": Double(i)]
                            if current == 0 { fields["frame.inset"] = 5 }
                            model.stageScalars(fields, label: title)
                        }
                    } label: {
                        Text(labels[i]).frame(maxWidth: .infinity, minHeight: 40)
                            .background(.primary.opacity(current == i ? 0.18 : 0.05), in: .rect(cornerRadius: 10))
                    }.buttonStyle(.plain).accessibilityAddTraits(i == current ? .isSelected : [])
                        .accessibilityIdentifier("frame.style.\(i)")
                }
            }
            if current != 0 {
                slider("frame.inset", zh ? "留白" : "Inset")
                slider("frame.tone", zh ? "灰度" : "Tone")
                let size = model.displayFrame.image
                Text(zh ? "保留整张照片 · 预览 \(size.width) × \(size.height)" : "Full photo · Preview \(size.width) × \(size.height)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var localTools: some View {
        let mask = second && layer.combine != 0 ? "b." : "a."
        let path = prefix + mask
        let kind = Int(model.scalar(path + "kind"))
        HStack {
            Menu(zh ? "蒙版操作" : "Mask actions", systemImage: "square.3.layers.3d") {
                Section(zh ? "替换当前图层" : "Replace this layer") {
                    ForEach(MaskStart.allCases, id: \.self) { start in
                        Button(start.label(zh)) {
                            second = false
                            model.stageLayer(start.layer, slot: slot, label: start.label(zh))
                        }
                    }
                }
                Button(zh ? "反相选区" : "Invert selection") {
                    model.stageLayer(layer.invertedSelection, slot: slot, label: title)
                }
                if let free = LocalAdjustmentLayer.slots.first(where: { $0 != slot && model.localDraft($0) == .init() }) {
                    Button(zh ? "复制到图层 \(free)" : "Duplicate to layer \(free)") {
                        model.stageLayer(layer, slot: free, label: title)
                        slot = free
                    }
                }
            }
            Spacer()
            Toggle(zh ? "查看选区" : "Show mask", isOn: $coverage).fixedSize()
        }
        if coverage {
            CoverageView(model: model, slot: slot, language: language)
        }
        if layer.enabled == 0 {
            Text(zh ? "启用此层或选用蒙版起点后可查看效果。" : "Enable this layer or choose a starting mask to see the effect.")
                .font(.caption).foregroundStyle(.secondary)
        }
        slider(prefix + "exposure", zh ? "曝光" : "Exposure")
        slider(prefix + "warmth", zh ? "冷暖" : "Warmth")
        slider(prefix + "saturation", zh ? "饱和度" : "Saturation")
        slider(prefix + "opacity", zh ? "不透明度" : "Opacity")
        Divider()
        choice(prefix + "combine", zh ? "组合" : "Combine", ["A", "A + B", "A − B", "A ∩ B"])
        if layer.combine != 0 {
            Picker(zh ? "选区" : "Selection", selection: $second) {
                Text("A").tag(false)
                Text("B").tag(true)
            }.pickerStyle(.segmented)
        }
        choice(path + "kind", zh ? "类型" : "Shape", zh ? ["线性","径向","亮度","色相","矩形"] :
                ["Linear","Radial","Luminance","Hue","Rectangle"])
        toggle(path + "invert", zh ? "反相" : "Invert")
        if kind == 0 || kind == 1 || kind == 4 {
            Button(zh ? "在原图上定位" : "Position on original", systemImage: "scope") { sampling = true }
            slider(path + "x", "X")
            slider(path + "y", "Y")
            slider(path + "angle", zh ? "方向" : "Angle")
            if kind != 0 { slider(path + "stretch", zh ? "纵向比例" : "Vertical scale") }
        } else {
            slider(path + "center", zh ? "范围中心" : "Range center")
        }
        slider(path + "radius", zh ? "范围" : "Radius")
        slider(path + "feather", zh ? "羽化" : "Feather")
    }

    @ViewBuilder private var pointTools: some View {
        HStack {
            let r = model.scalar(prefix + "red"), g = model.scalar(prefix + "green"), b = model.scalar(prefix + "blue")
            if r == 255 && g == 0 && b == 0 {
                Label(zh ? "默认红色" : "Default red", systemImage: "circle.dotted")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Circle().fill(Color(red: r / 255, green: g / 255, blue: b / 255)).frame(width: 24, height: 24)
                    .accessibilityLabel(String(format: "sRGB %.0f %.0f %.0f", r, g, b))
            }
            Button(zh ? "从画面取色" : "Sample photo", systemImage: "eyedropper") { sampling = true }
        }
        ForEach(model.schema.controls.filter { $0.id.hasPrefix(prefix) && !$0.id.hasSuffix(".enabled") }) { spec in
            slider(spec.id, spec.label.text(for: language))
        }
    }

    private func reset(_ prefix: String) {
        var updates = [String: Double]()
        for spec in model.schema.controls where spec.id.hasPrefix(prefix) { updates[spec.id] = spec.defaultValue?.numberValue }
        model.stageScalars(updates, label: title)
    }

    private func toggle(_ id: String, _ name: String) -> some View {
        Toggle(name, isOn: Binding(get: { model.scalar(id) == 1 },
            set: { model.stageScalars([id: $0 ? 1 : 0], label: title) })).fixedSize().accessibilityIdentifier(id)
    }

    private func choice(_ id: String, _ name: String, _ items: [String]) -> some View {
        HStack {
            Text(name)
            Spacer()
            Picker(name, selection: Binding(get: { Int(model.scalar(id)) }, set: {
                model.stageScalars([id: Double($0)], label: title)
                if id.hasSuffix(".combine") { second = $0 != 0 }
            })) {
                ForEach(items.indices, id: \.self) { i in Text(items[i]).tag(i) }
            }.accessibilityIdentifier(id)
        }
    }

    @ViewBuilder private func slider(_ id: String, _ name: String) -> some View {
        if let spec = model.schema.controls.first(where: { $0.id == id }),
           let lower = spec.min, let upper = spec.max, let step = spec.step, step > 0 {
            VStack(spacing: 0) {
                HStack {
                    Text(name)
                    Spacer()
                    Text(spec.formattedNumber(model.scalar(id)))
                        .monospacedDigit()
                }
                Slider(value: Binding(get: { model.scalar(id) }, set: { model.stageScalars([id: $0], label: title) }),
                       in: lower...upper, step: step, onEditingChanged: { model.interactive = $0 })
                    .accessibilityLabel(name).accessibilityIdentifier(id)
            }
        }
    }
}

private struct CoverageView: View {
    let model: EditorModel
    let slot: Int
    let language: AppLanguage
    private struct Input: Equatable { let project: String; let slot: Int; let recipe: EditRecipe }
    @State private var result: (input: Input, image: CGImage?)?
    var body: some View {
        let input = Input(project: model.info.projectPath, slot: slot,
                          recipe: model.displayFrame.recipe.maskPreviewRecipe(slot: slot))
        VStack {
            // Keep the slider below the mask stationary while the next sample renders.
            ZStack {
                if let result, result.input == input {
                    if let image = result.image {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    } else {
                        Text(language.text("No preview", "暂无预览"))
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(height: 145)
            Text(language.text("Combined selection before opacity", "合成选区 · 未计入不透明度")).font(.caption)
        }.task(id: input) {
            let session = model.session
            do {
                try await Task.sleep(for: .milliseconds(100))
                let image = try await Task.detached { try session.localMaskCoverage(recipe: input.recipe, slot: input.slot) }.value
                if !Task.isCancelled { result = (input, image) }
            } catch { if !Task.isCancelled { result = (input, nil) } }
        }
    }
}
