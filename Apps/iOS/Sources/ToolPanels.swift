import SwiftUI

struct AdjustPanel: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let maximumHeight: CGFloat
    @AppStorage("ios.starredTools") private var savedTools = ""
    @Binding var showToolbox: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var favorites: Set<String> { Set(savedTools.split(separator: ",").map(String.init)) }
    private var currentID: String { model.activeToolID }
    private var toolName: String {
        switch model.specialty {
        case .local: language.text("Local layers", "局部图层")
        case .frame: language.text("Frame", "相框")
        case .point: language.text("Point color", "点颜色")
        case .analysis: language.text("Analysis & match", "评片与对色")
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
                    .layoutPriority(1)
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
            .font(.system(size: 21))
            if model.specialty == nil, let control = model.activeControl,
               let channel = CurveChannel.allCases.first(where: { $0.controlId == control.id }) {
                CurveTool(model: model, channel: channel, language: language)
                    .id(channel)
                    .frame(height: max(150, maximumHeight - 104))
            } else if model.specialty == nil, let control = model.activeControl {
                scalarTool(control)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    switch model.specialty {
                    case .frame, .local, .point: StudioControls(model: model, language: language).id(model.specialty)
                    case .analysis: MobileAnalysis(model: model, language: language)
                    case .geometry: GeometryControls(model: model, language: language)
                    case .lut: lutChooser
                    case .mask: maskChooser
                    case .grading: GradingWheels(model: model, language: language)
                    case nil: EmptyView()
                    }
                }
                .frame(maxHeight: max(72, maximumHeight - 94))
            }
            HStack(spacing: 8) {
                if model.specialty == nil, let control = model.activeControl {
                    Button(language.text("Reset", "重置"), systemImage: "arrow.counterclockwise") {
                        if control.kind == "number" {
                            model.setNumber(nil, for: control, language: language)
                        } else {
                            model.stage(EditOperationPayload(op: "reset", id: control.id), label: toolName)
                        }
                    }
                }
                Button(language.text("Cancel", "取消"), systemImage: "xmark") {
                    model.interactive = false
                    model.discardManualDraft()
                    model.comparison = .result
                    model.showsAdjustmentControls = false
                }
                .accessibilityIdentifier("adjust.cancel")
                Spacer(minLength: 4)
                Button(language.text("Done", "完成"), systemImage: "checkmark") { Task { await model.commitPreview() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canApplyPreview)
                    .accessibilityIdentifier("adjust.apply")
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule)
            .font(.subheadline.weight(.semibold))
            .labelStyle(AdjustmentActionLabel(large: textSize.isAccessibilitySize))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }

    private struct AdjustmentActionLabel: LabelStyle {
        let large: Bool

        func makeBody(configuration: Configuration) -> some View {
            if large {
                configuration.title.frame(minHeight: 36)
            } else {
                Label(configuration).labelStyle(.titleAndIcon)
            }
        }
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
                    if !textSize.isAccessibilitySize, let control = model.activeControl {
                        Image(systemName: control.parameterSymbol)
                    }
                    Text(toolName)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .medium))
                }
                .font(.subheadline.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(minHeight: 44)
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
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        .frame(minWidth: 94, minHeight: 44)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            model.setNumber(nil, for: control, language: language)
                        }
                        .accessibilityHint(language.text("Double-tap the number to reset this adjustment.", "双击数值重置这一项。"))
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
                .font(.caption).foregroundStyle(Color.studioDetail)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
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
            FilmChooser(zh: language == .zhCN) { film in
                Task { await model.previewFilm(film, language: language) }
            }.disabled(model.busy || model.info.readOnly)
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
            PaintMaskButton(model: model, language: language)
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

    @State private var cropEditor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(language.text("Crop & guides", "自由裁切与辅助线"), systemImage: "crop") {
                Task {
                    if await model.prepareCurrentPreview(), model.specialty == .geometry { cropEditor = true }
                }
            }
            .disabled(model.displayedComparison != .result)
            .sheet(isPresented: $cropEditor) { MobileCrop(model: model, language: language, recipe: model.displayFrame.recipe) }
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

extension JSONValue {
    var numberValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }
}
