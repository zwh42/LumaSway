import SwiftUI

extension EditRecipe {
    /// The eyedropper sees the shared post-HSL input of all three points.
    /// Retain geometry so a zoomed, cropped or flipped canvas stays registered.
    var pointSamplingRecipe: EditRecipe {
        var input = self
        input.pointColors = nil
        input.grading = Self.neutral.grading
        input.curveMaster = Self.neutral.curveMaster
        input.curveRed = Self.neutral.curveRed
        input.curveGreen = Self.neutral.curveGreen
        input.curveBlue = Self.neutral.curveBlue
        input.lookLut = nil
        input.lookMask = nil
        input.effectsFade = 0
        input.filmSettings.mono = 0
        input.effectsGrain = 0
        input.effectsVignette = 0
        return input
    }
}

#if os(macOS)
extension CanvasViewport {
    /// CGImage cropping uses top-left coordinates, just like the SwiftUI tap.
    func pointColor(at tap: CGPoint, in preview: CGImage) -> PointColor? {
        guard visible.contains(tap), frame.width > 0, frame.height > 0 else { return nil }
        let x = floor((tap.x - frame.minX) * CGFloat(preview.width) / frame.width)
        let y = floor((tap.y - frame.minY) * CGFloat(preview.height) / frame.height)
        return PointColor.sample(x: x, y: y, in: preview)
    }
}
#endif

extension PointColor {
    static func sample(x: CGFloat, y: CGFloat, in preview: CGImage) -> PointColor? {
        guard let pixel = preview.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return PointColor(red: Double(bytes[0]), green: Double(bytes[1]), blue: Double(bytes[2]))
    }
}

#if os(macOS)
struct PointColorPanel: View {
    @Bindable var vm: EditorViewModel
    @Environment(\.revealedControl) private var revealed
    @State private var slot = 1
    @State private var rgbExpanded = false
    @State private var rangeExpanded = false

    private var point: PointColor { vm.draftRecipe[point: slot] }
    private var prefix: String { "point.\(slot)." }
    private var zh: Bool { vm.language == .zhCN }
    private var picking: Bool { vm.pointColorSlot == slot }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                StudioGlyph(name: "eyedropper", size: 14)
                Text(zh ? "点颜色" : "Point Color").font(.system(size: 12, weight: .semibold))
                Spacer()
                if point == PointColor() {
                    Text(zh ? "默认红色 · 可取色" : "Default red · ready to sample")
                        .foregroundStyle(.secondary)
                } else {
                    Toggle(zh ? "启用" : "Enabled", isOn: Binding(
                        get: { point.enabled == 1 },
                        set: { vm.commitScalarChange(id: prefix + "enabled", value: $0 ? 1 : 0) }
                    ))
                    .toggleStyle(.checkbox)
                    .id(prefix + "enabled")
                    Button {
                        vm.pointColorSlot = nil
                        let ids = vm.controls.filter { $0.id.hasPrefix(prefix) }.map(\.id)
                        vm.resetControls(ids, summary: zh ? "复原点颜色 \(slot)" : "Reset point color \(slot)")
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .help(zh ? "复原此点颜色" : "Reset this point color")
                    .accessibilityLabel(zh ? "复原此点颜色" : "Reset this point color")
                }
            }
            HStack(spacing: 8) {
                ForEach(PointColor.slots, id: \.self) { index in
                    swatch(index)
                }
                Spacer(minLength: 0)
                Button {
                    vm.pointColorSlot = picking ? nil : slot
                } label: {
                    Label(picking ? (zh ? "取消" : "Cancel") : (zh ? "取色" : "Sample"), systemImage: "eyedropper")
                }
                .accessibilityIdentifier("point.sample")
                .help(zh ? "从 HSL 调整后的画布取色" : "Pick from the canvas after HSL, before grading")
            }
            if picking {
                Text(zh ? "点击画布取色。当前显示 HSL 调整后的图像。" :
                        "Click the canvas to sample the image after HSL, before grading.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            DisclosureGroup(isExpanded: $rgbExpanded) {
                ManualSlider(vm: vm, id: prefix + "red", shortTitle: zh ? "红" : "Red")
                ManualSlider(vm: vm, id: prefix + "green", shortTitle: zh ? "绿" : "Green")
                ManualSlider(vm: vm, id: prefix + "blue", shortTitle: zh ? "蓝" : "Blue")
            } label: {
                Text(verbatim: String(format: "sRGB   %.0f   %.0f   %.0f", point.red, point.green, point.blue))
                    .monospacedDigit()
            }
            DisclosureGroup(zh ? "选取范围 · OKLCH" : "Selection range · OKLCH", isExpanded: $rangeExpanded) {
                ManualSlider(vm: vm, id: prefix + "hueRange", shortTitle: zh ? "色相范围" : "Hue range")
                ManualSlider(vm: vm, id: prefix + "chromaRange", shortTitle: zh ? "彩度范围" : "Chroma range")
                ManualSlider(vm: vm, id: prefix + "lightnessRange", shortTitle: zh ? "明度范围" : "Lightness range")
            }
            VStack(spacing: 4) {
                ManualSlider(vm: vm, id: prefix + "hue", shortTitle: zh ? "色相偏移" : "Hue shift")
                ManualSlider(vm: vm, id: prefix + "chroma", shortTitle: zh ? "彩度" : "Chroma")
                ManualSlider(vm: vm, id: prefix + "lightness", shortTitle: zh ? "明度" : "Lightness")
            }
            .id(slot)
        }
        .font(.system(size: 11))
        .onChange(of: revealed, initial: true) { _, id in
            guard let id, let index = PointColor.slots.first(where: { id.hasPrefix("point.\($0).") }) else { return }
            vm.pointColorSlot = nil
            slot = index
            if id.hasSuffix("Range") { rangeExpanded = true }
            if ["red", "green", "blue"].contains(where: { id.hasSuffix("." + $0) }) { rgbExpanded = true }
        }
        .onChange(of: vm.canAdjust) { _, allowed in if !allowed { vm.pointColorSlot = nil } }
        .onDisappear { vm.pointColorSlot = nil }
    }

    private func swatch(_ index: Int) -> some View {
        let sample = vm.draftRecipe[point: index]
        let selected = index == slot
        let label = zh ? "点颜色 \(index)" : "Point color \(index)"
        return Button {
            vm.pointColorSlot = sample == PointColor() && vm.canAdjust && vm.pointColorSlot != index ? index : nil
            slot = index
        } label: {
            HStack(spacing: 3) {
                if sample == PointColor() {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 17, weight: selected ? .semibold : .regular))
                        .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.48))
                } else {
                    ChannelSwatch(color: Color(.sRGB, red: sample.red / 255, green: sample.green / 255,
                                               blue: sample.blue / 255), selected: selected, diameter: 14)
                }
                Text(verbatim: "\(index)").monospacedDigit()
            }
            .frame(minHeight: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(sample.enabled == 1 ? 1 : 0.55)
        .accessibilityLabel(label)
        .accessibilityValue(sample == PointColor() ? (zh ? "默认红色" : "Default red") :
            String(format: "sRGB %.0f %.0f %.0f", sample.red, sample.green, sample.blue))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(sample == PointColor() ? label + (zh ? " · 点击后从画布取色" : " · Sample from canvas") : label)
    }
}
#endif
