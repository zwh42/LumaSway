import SwiftUI

struct LocalLayersPanel: View {
    @Bindable var vm: EditorViewModel
    @Binding var slot: Int
    @Binding var second: Bool
    @State private var showCoverage = false
    @State private var enlarged = false

    private var zh: Bool { vm.language == .zhCN }
    private var prefix: String { "local.\(slot)." }
    private var layer: LocalAdjustmentLayer { vm.draftRecipe[local: slot] }
    private var useB: Bool { second && layer.combine != 0 }
    private var mask: LocalAdjustmentLayer.Mask { useB ? layer.b : layer.a }
    private var maskPrefix: String { prefix + (useB ? "b." : "a.") }

    private var available: Int? {
        if layer == .init() { return slot }
        return LocalAdjustmentLayer.slots.first { vm.draftRecipe[local: $0] == .init() }
    }

    private func create(_ value: LocalAdjustmentLayer, _ name: String) {
        guard let destination = available else { return }
        vm.commitLayer(value, slot: destination, summary: name)
        slot = destination
        second = false
        showCoverage = true
    }

    private func intersect(kind: Double) {
        var next = layer
        next.combine = 3
        next.b = kind == 2 ? MaskStart.luminance.layer.a : MaskStart.hue.layer.a
        vm.commitLayer(next, slot: slot, summary: zh ? "限制蒙版范围" : "Refine selection")
        second = true
        showCoverage = true
    }

    private var maskActions: some View {
        HStack(spacing: 5) {
            ForEach([MaskStart.linear, .radial, .rectangle], id: \.self) { start in
                Button(start.label(zh)) { create(start.layer, start.label(zh)) }
                    .disabled(available == nil)
            }
            Spacer(minLength: 0)
            Menu {
                Section(zh ? "新建蒙版" : "New mask") {
                    ForEach(MaskStart.allCases.prefix(5), id: \.self) { start in
                        Button(start.label(zh)) { create(start.layer, start.label(zh)) }
                    }
                }.disabled(available == nil)
                Section(zh ? "场景起点 · 手动定位" : "Starting shapes · position manually") {
                    ForEach(MaskStart.allCases.dropFirst(5), id: \.self) { start in
                        Button(start.label(zh)) { create(start.layer, start.label(zh)) }
                    }
                }.disabled(available == nil)
                if layer != .init() {
                    Section(zh ? "当前蒙版" : "Selected mask") {
                        if layer.combine == 0 && layer.b == .init() {
                            Button(zh ? "与亮度范围相交" : "Intersect with luminance") { intersect(kind: 2) }
                            Button(zh ? "与色相范围相交" : "Intersect with hue") { intersect(kind: 3) }
                        }
                        Button(zh ? "反相整个选区" : "Invert selection") {
                            vm.commitLayer(layer.invertedSelection, slot: slot, summary: zh ? "反相选区" : "Invert selection")
                            showCoverage = true
                        }
                        Button(zh ? "复制蒙版" : "Duplicate mask") {
                            create(layer, zh ? "复制蒙版" : "Duplicate mask")
                        }.disabled(available == nil)
                        Button(zh ? "复制并反相" : "Duplicate and invert") {
                            create(layer.invertedSelection, zh ? "复制并反相" : "Duplicate and invert")
                        }.disabled(available == nil)
                        Button(zh ? "仅重置调整" : "Reset adjustments only") {
                            vm.resetControls(["exposure", "warmth", "saturation", "opacity"].map { prefix + $0 },
                                             summary: zh ? "重置局部调整" : "Reset local adjustments")
                        }
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .fixedSize()
            .accessibilityLabel(zh ? "蒙版操作" : "Mask actions")
            .help(zh ? "场景起点与蒙版操作" : "Starting shapes and mask actions")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            maskActions
            if available == nil {
                Text(zh ? "三层已占用。复原一层后可新建。" : "All layers in use. Reset one to add another.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Picker(zh ? "图层" : "Layer", selection: Binding(get: { slot }, set: { slot = $0; second = false })) {
                ForEach(LocalAdjustmentLayer.slots, id: \.self) { index in
                    let active = vm.draftRecipe[local: index].enabled == 1
                    Text((zh ? "图层 \(index)" : "Layer \(index)") + (active ? " •" : ""))
                        .tag(index)
                        .accessibilityValue(active ? (zh ? "已启用" : "Enabled") : (zh ? "已停用" : "Off"))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                toggle(zh ? "启用本层" : "Enable layer", id: prefix + "enabled", value: layer.enabled)
                Spacer()
                Button(zh ? "复原本层" : "Reset layer", systemImage: "arrow.counterclockwise") {
                    let ids = vm.controls.map(\.id).filter { $0.hasPrefix(prefix) }
                    vm.resetControls(ids, summary: zh ? "复原图层 \(slot)" : "Reset layer \(slot)")
                    second = false
                }
                .disabled(layer == .init())
                .buttonStyle(.borderless)
            }
            if layer != .init() {
                if layer.enabled == 0 {
                    Text(zh ? "本层已停用，启用后可预览效果。" : "Enable this layer to preview its effect.")
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 4) {
                    ManualSlider(vm: vm, id: prefix + "exposure", shortTitle: zh ? "曝光" : "Exposure")
                    ManualSlider(vm: vm, id: prefix + "warmth", shortTitle: zh ? "冷暖" : "Warmth")
                    ManualSlider(vm: vm, id: prefix + "saturation", shortTitle: zh ? "饱和度" : "Saturation")
                    ManualSlider(vm: vm, id: prefix + "opacity", shortTitle: zh ? "不透明度" : "Opacity")
                }
                Divider()
                HStack {
                    Toggle(zh ? "预览合成蒙版" : "Preview combined mask", isOn: $showCoverage)
                        .toggleStyle(.checkbox)
                    Spacer()
                    Button(zh ? "放大" : "Enlarge", systemImage: "arrow.up.left.and.arrow.down.right") {
                        enlarged = true
                    }.labelStyle(.iconOnly).disabled(vm.canvas.originalImage == nil)
                }
                .sheet(isPresented: $enlarged) {
                    VStack(spacing: 12) {
                        HStack {
                            Text(zh ? "图层 \(slot) · 选区叠加" : "Layer \(slot) · Selection overlay").font(.headline)
                            Spacer()
                            Button(zh ? "完成" : "Done") { enlarged = false }.keyboardShortcut(.defaultAction)
                        }
                        if let image = vm.canvas.originalImage {
                            maskLocator(image, large: true)
                        }
                        Text(zh ? "白色叠加显示裁切前选区。位置修改会记入历史。" :
                             "White overlay shows the selection before cropping. Position changes enter history.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding().frame(width: min(820, (NSScreen.main?.visibleFrame.width ?? 1000) - 100),
                                     height: min(680, (NSScreen.main?.visibleFrame.height ?? 800) - 100))
                }
                if showCoverage {
                    MaskCoveragePreview(vm: vm, slot: slot)
                }
                choice(zh ? "组合方式" : "Combine", id: prefix + "combine", value: layer.combine,
                       titles: zh ? ["仅 A", "A 加 B", "A 减 B", "A 与 B 相交"] : ["A only", "A plus B", "A minus B", "A intersect B"])
                if layer.combine != 0 {
                    Picker(zh ? "编辑蒙版" : "Edit mask", selection: $second) {
                        Text(zh ? "蒙版 A" : "Mask A").tag(false)
                        Text(zh ? "蒙版 B" : "Mask B").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                maskControls.id(maskPrefix)
            }
        }
        .controlSize(.small)
        .font(.system(size: 12))
        .tint(StudioStyle.tint)
    }

    private var maskControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                choice(zh ? "类型" : "Type", id: maskPrefix + "kind", value: mask.kind,
                       titles: zh ? ["线性渐变", "径向渐变", "亮度范围", "色相范围", "矩形"] : ["Linear", "Radial", "Luminance", "Hue", "Rectangle"])
                toggle(zh ? "反相" : "Invert", id: maskPrefix + "invert", value: mask.invert)
            }
            if mask.kind < 2 || mask.kind == 4 {
                if let image = vm.canvas.originalImage {
                    maskLocator(image)
                    Button(zh ? "在主画布上定位" : "Position on canvas") {
                        vm.maskPositionSlot = slot
                        vm.maskPositionSecond = useB
                        vm.pointColorSlot = nil
                        vm.showSplitCompare = false
                        vm.probeHint = nil
                        vm.probeTool = .mask
                    }.disabled(!vm.canAdjust)
                    Text(zh ? "在原图上拖动蒙版中心" : "Drag the mask center on the uncropped photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ManualSlider(vm: vm, id: maskPrefix + "x", shortTitle: zh ? "水平位置" : "Position X")
                ManualSlider(vm: vm, id: maskPrefix + "y", shortTitle: zh ? "垂直位置" : "Position Y")
                ManualSlider(vm: vm, id: maskPrefix + "angle", shortTitle: zh ? "方向" : "Direction")
                if mask.kind != 0 {
                    ManualSlider(vm: vm, id: maskPrefix + "stretch", shortTitle: zh ? "纵向比例" : "Vertical scale")
                }
            } else {
                if mask.kind == 3 {
                    HStack {
                        Circle().fill(Color(hue: mask.center, saturation: 1, brightness: 1)).frame(width: 12, height: 12)
                        Text("\(Int((mask.center * 360).rounded()))°").monospacedDigit()
                    }
                }
                ManualSlider(vm: vm, id: maskPrefix + "center",
                             shortTitle: mask.kind == 3 ? (zh ? "中心色相" : "Hue center") : (zh ? "中心亮度" : "Luminance"))
            }
            ManualSlider(vm: vm, id: maskPrefix + "radius", shortTitle: widthTitle)
            ManualSlider(vm: vm, id: maskPrefix + "feather", shortTitle: zh ? "羽化" : "Feather")
        }
    }

    private var widthTitle: String {
        switch mask.kind {
        case 0: zh ? "渐变半宽" : "Half-width"
        case 4: zh ? "半宽" : "Half-width"
        case 1: zh ? "半径" : "Radius"
        default: zh ? "容差" : "Tolerance"
        }
    }

    private func toggle(_ title: String, id: String, value: Double) -> some View {
        Toggle(title, isOn: Binding(get: { value == 1 }, set: {
            vm.commitScalarChange(id: id, value: $0 ? 1 : 0)
        }))
        .toggleStyle(.checkbox)
        .accessibilityIdentifier(id)
        .id(id)
    }

    private func choice(_ title: String, id: String, value: Double, titles: [String]) -> some View {
        Picker(title, selection: Binding(get: { Int(value) }, set: {
            vm.commitScalarChange(id: id, value: Double($0))
            if id == prefix + "combine" { second = $0 != 0 }
        })) {
            ForEach(titles.indices, id: \.self) { Text(titles[$0]).tag($0) }
        }
        .accessibilityIdentifier(id)
        .id(id)
    }

    private func maskLocator(_ image: CGImage, large: Bool = false) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    let guide = mask.guide(in: size)
                    ZStack {
                        if large {
                            MaskCoveragePreview(vm: vm, slot: slot, overlay: true)
                        }
                        if mask.kind < 2 || mask.kind == 4 {
                            guide.stroke(.black, lineWidth: 3)
                            guide.stroke(.white, lineWidth: 1)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(mask.kind < 2 || mask.kind == 4)
                    .contentShape(Rectangle())
                    .clipped()
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let point = LocalAdjustmentLayer.Mask.position(drag.location, in: size)
                            var draft = layer
                            if useB { draft.b.x = point.x; draft.b.y = point.y }
                            else { draft.a.x = point.x; draft.a.y = point.y }
                            vm.draftRecipe[local: slot] = draft
                            vm.requestInteractiveRender()
                        }
                        .onEnded { drag in
                            let point = LocalAdjustmentLayer.Mask.position(drag.location, in: size)
                            vm.commitMaskCenter(slot: slot, second: useB, x: point.x, y: point.y)
                        })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: large ? .infinity : 145)
            .accessibilityHidden(true) // X and Y rows expose equivalent keyboard and VoiceOver controls.
    }
}

/// Refresh only after a brief pause in the gesture. Never display a stale selection.
private struct MaskCoveragePreview: View {
    let vm: EditorViewModel
    let slot: Int
    var overlay = false
    private struct Request: Equatable {
        let project: String?
        let slot: Int
        let recipe: EditRecipe
    }
    @State private var result: (Request, CGImage?)?

    var body: some View {
        let request = Request(project: vm.inspect?.projectPath, slot: slot,
                              recipe: vm.draftRecipe.maskPreviewRecipe(slot: slot))
        let zh = vm.language == .zhCN
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                if let result, result.0 == request {
                    if let image = result.1 {
                        if overlay {
                            Color.white.opacity(0.55).mask {
                                Image(decorative: image, scale: 1).resizable().luminanceToAlpha()
                            }
                        } else {
                            Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                        }
                    } else {
                        Text(zh ? "无法预览蒙版" : "Mask preview unavailable")
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: overlay ? nil : 112)
            if !overlay {
                Text(zh ? "白色表示选中，黑色表示保护。显示裁剪前的范围。" :
                "White selects, black protects. Shown before cropping.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: request) {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            let image = await vm.localMaskPreview(recipe: request.recipe, slot: request.slot)
            guard !Task.isCancelled else { return }
            result = (request, image)
        }
    }
}

extension LocalAdjustmentLayer.Mask {
    static func position(_ point: CGPoint, in size: CGSize) -> CGPoint {
        func ratio(_ v: CGFloat, _ length: CGFloat) -> CGFloat {
            (100 * min(1, max(0, v / max(1, length)))).rounded() / 100
        }
        return CGPoint(x: ratio(point.x, size.width), y: ratio(point.y, size.height))
    }

    /// Source-normalized guides show the selected component, not a second rendering of coverage.
    func guide(in size: CGSize) -> Path {
        let p = CGPoint(x: x * size.width, y: y * size.height)
        var path = Path()
        path.addEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
        if kind == 1 || kind == 4 {
            let dx = radius * size.width, dy = radius * scaleY * size.height
            let rect = CGRect(x: -dx, y: -dy, width: 2 * dx, height: 2 * dy)
            let radians = angle * .pi / 180
            let transform = CGAffineTransform(a: cos(radians), b: sin(radians) * size.height / max(1, size.width),
                                              c: -sin(radians) * size.width / max(1, size.height), d: cos(radians),
                                              tx: p.x, ty: p.y)
            if kind == 4 { path.addRect(rect, transform: transform) }
            else { path.addEllipse(in: rect, transform: transform) }
        } else {
            let radians = angle * .pi / 180
            let dx = -sin(radians) * size.width * 2, dy = cos(radians) * size.height * 2
            path.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
            path.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
        }
        return path
    }
}
