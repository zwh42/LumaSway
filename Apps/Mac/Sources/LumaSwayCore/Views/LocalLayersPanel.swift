import SwiftUI

struct LocalLayersPanel: View {
    @Bindable var vm: EditorViewModel
    @Binding var slot: Int
    @Binding var second: Bool
    @State private var showCoverage = false

    private var zh: Bool { vm.language == .zhCN }
    private var prefix: String { "local.\(slot)." }
    private var layer: LocalAdjustmentLayer { vm.draftRecipe[local: slot] }
    private var useB: Bool { second && layer.combine != 0 }
    private var mask: LocalAdjustmentLayer.Mask { useB ? layer.b : layer.a }
    private var maskPrefix: String { prefix + (useB ? "b." : "a.") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                Toggle(zh ? "预览合成蒙版" : "Preview combined mask", isOn: $showCoverage)
                    .toggleStyle(.checkbox)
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
                       titles: zh ? ["线性渐变", "径向渐变", "亮度范围", "色相范围"] : ["Linear", "Radial", "Luminance", "Hue"])
                toggle(zh ? "反相" : "Invert", id: maskPrefix + "invert", value: mask.invert)
            }
            if mask.kind < 2 {
                if let image = vm.canvas.originalImage {
                    maskLocator(image)
                    Text(zh ? "在原图上拖动蒙版中心" : "Drag the mask center on the uncropped photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ManualSlider(vm: vm, id: maskPrefix + "x", shortTitle: zh ? "水平位置" : "Position X")
                ManualSlider(vm: vm, id: maskPrefix + "y", shortTitle: zh ? "垂直位置" : "Position Y")
                if mask.kind == 0 {
                    ManualSlider(vm: vm, id: maskPrefix + "angle", shortTitle: zh ? "方向" : "Direction")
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

    private func maskLocator(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let size = proxy.size
                    let guide = mask.guide(in: size)
                    ZStack {
                        guide.stroke(.black, lineWidth: 3)
                        guide.stroke(.white, lineWidth: 1)
                    }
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
            .frame(maxWidth: .infinity, maxHeight: 145)
            .accessibilityHidden(true) // X and Y rows expose equivalent keyboard and VoiceOver controls.
    }
}

/// Refresh only after a brief pause in the gesture. Never display a stale selection.
private struct MaskCoveragePreview: View {
    let vm: EditorViewModel
    let slot: Int
    private struct Request: Equatable {
        let project: String?
        let slot: Int
        let recipe: EditRecipe
    }
    @State private var result: (Request, CGImage?)?

    var body: some View {
        let request = Request(project: vm.inspect?.projectPath, slot: slot, recipe: vm.draftRecipe)
        let zh = vm.language == .zhCN
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                if let result, result.0 == request {
                    if let image = result.1 {
                        Image(decorative: image, scale: 1)
                            .resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Text(zh ? "无法预览蒙版" : "Mask preview unavailable")
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            Text(zh ? "白色表示选中，黑色表示保护。显示裁剪前的范围。" :
                "White selects, black protects. Shown before cropping.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
        if kind == 1 {
            let dx = radius * size.width, dy = radius * size.height
            path.addEllipse(in: CGRect(x: p.x - dx, y: p.y - dy, width: 2 * dx, height: 2 * dy))
        } else {
            let radians = angle * .pi / 180
            let dx = -sin(radians) * size.width * 2, dy = cos(radians) * size.height * 2
            path.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
            path.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
        }
        return path
    }
}
