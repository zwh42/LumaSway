import SwiftUI

extension InspectorTab {
    public var symbol: String {
        switch self {
        case .basic: "slider.horizontal.3"
        case .pro: "dial.medium"
        case .presets: "camera.filters"
        case .color: "paintpalette"
        case .curves: "point.topleft.down.to.point.bottomright.curvepath"
        case .geometry: "crop"
        case .analysis: "chart.xyaxis.line"
        case .history: "clock.arrow.circlepath"
        }
    }

    public func title(_ language: AppLanguage) -> String {
        let zh = language == .zhCN
        return switch self {
        case .basic: zh ? "基础" : "Basic"
        case .pro: zh ? "专业" : "Pro"
        case .presets: zh ? "预设" : "Presets"
        case .color: zh ? "色彩" : "Color"
        case .curves: zh ? "曲线" : "Curves"
        case .geometry: zh ? "几何" : "Crop"
        case .analysis: zh ? "分析" : "Scopes"
        case .history: zh ? "历史" : "History"
        }
    }
}

public struct InspectorSidebarView: View {
    @Bindable var vm: EditorViewModel
    private var showHistogram: Bool { vm.histogramExpanded }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var preferredAdjustments: InspectorTab = .basic
    @State private var expandColorSection = true
    @State private var expandLightSection = true
    @State private var expandPresenceSection = true
    @State private var expandRepair = false
    @State private var expandFilm = false
    @State private var expandDetailSection = false
    @State private var expandLocalSection = false
    @State private var localSlot = 1
    @State private var editSecondMask = false
    @State private var selectedHslBand: HslBandKey = .orange
    @State private var selectedCurveChannel: CurveChannel = .master
    @State private var selectedZone: GradingZone = .shadows
    @State private var adjustmentToReveal: String?

    private var zh: Bool { vm.language == .zhCN }
    private var activeTool: InspectorTab { vm.inspectorTab }
    private var adjusts: Bool { activeTool == .basic || activeTool == .pro }

    public init(vm: EditorViewModel) { self.vm = vm }

    public var body: some View {
        HStack(spacing: 0) {
            if vm.showAgentStudio {
                AgentStudioView(vm: vm)
            } else {
                toolPanel
            }
            Divider()
            toolRail
        }
        .background(StudioStyle.panel)
        .onChange(of: activeTool, initial: true) { _, tool in
            if adjusts { preferredAdjustments = tool }
            if vm.manualControlID == nil && adjustmentToReveal == nil { selectEditedChannels() }
        }
        .onChange(of: vm.activeTurnId) { previous, next in
            if previous != nil && next == nil && vm.manualControlID == nil { selectEditedChannels() }
        }
        .onChange(of: vm.manualControlID, initial: true) { _, id in
            guard let id else { return }
            vm.manualControlID = nil
            revealAdjustment(id)
        }
        .onChange(of: vm.analysisVisible, initial: true) { _, visible in
            if visible && vm.analysisEnvelope == nil && !vm.isAnalyzing {
                vm.refreshAnalysis(includeScopes: true)
            }
        }
    }

    private var toolPanel: some View {
        VStack(spacing: 0) {
            histogramPanel
            CanvasProbePanel(vm: vm)
            Divider()
            toolHeaderBar
                .padding(.horizontal, 14)
                .frame(height: 48)
            Divider()
            if vm.canAdjust, let saved = vm.inspect?.recipe {
                let edits = vm.controls.filter { ManualAdjustment.isModified($0.id, in: saved) }
                if !edits.isEmpty {
                    modifiedMenu(edits)
                    Divider()
                }
            }
            ScrollViewReader { scroll in
                ScrollView {
                    activeToolBody
                        .disabled(!vm.canAdjust && activeTool != .presets && activeTool != .history && activeTool != .analysis)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .environment(\.revealedControl, adjustmentToReveal)
                }
                .task(id: adjustmentToReveal) {
                    guard let id = adjustmentToReveal else { return }
                    // A cross-tool jump creates a new NSScrollView. Allow its initial
                    // layout to finish before positioning a previously collapsed row.
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled else { return }
                    scroll.scrollTo(id, anchor: .center)
                    try? await Task.sleep(for: .milliseconds(1400))
                    if !Task.isCancelled { adjustmentToReveal = nil }
                }
            }
            .id(activeTool)
        }
    }

    private var histogramPanel: some View {
        let stats = vm.peekingOriginal ? vm.stats : vm.canvas.previewStats
        let stage = vm.peekingOriginal ? vm.strings.holdOriginal :
            vm.activeTurnId == nil ? (zh ? "当前预览" : "Current") : (zh ? "候选" : "Proposal")
        return VStack(spacing: 6) {
            Button {
                vm.histogramExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    StudioGlyph(name: "chart.bar.xaxis")
                    Text(zh ? "直方图" : "Histogram").fontWeight(.semibold)
                    Spacer(minLength: 4)
                    Text(stage).foregroundStyle(.secondary)
                    Image(systemName: showHistogram ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 12))
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showHistogram ? (zh ? "展开" : "Expanded") : (zh ? "折叠" : "Collapsed"))
            if showHistogram {
                Group {
                    if let stats {
                        compactHistogramHeader(stats)
                    } else {
                        RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05))
                    }
                }
                .frame(height: 76)
                HStack {
                    Label(clipRatio(stats?.shadowClipRatio), systemImage: "circle.lefthalf.filled")
                        .accessibilityLabel(vm.strings.shadowClip + " " + clipRatio(stats?.shadowClipRatio))
                        .help(vm.strings.shadowClip)
                    Spacer()
                    Text("RGB · L").fontWeight(.medium)
                    Spacer()
                    Label(clipRatio(stats?.highlightClipRatio), systemImage: "circle.righthalf.filled")
                        .accessibilityLabel(vm.strings.highlightClip + " " + clipRatio(stats?.highlightClipRatio))
                        .help(vm.strings.highlightClip)
                }
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, showHistogram ? 10 : 6)
    }

    private func clipRatio(_ value: Float?) -> String {
        value.map { String(format: "%.1f%%", $0 * 100) } ?? "—"
    }

    private func compactHistogramHeader(_ stats: ImageStats) -> some View {
        let maxVal = max(
            stats.histogramR32.max() ?? 0.01,
            stats.histogramG32.max() ?? 0.01,
            stats.histogramB32.max() ?? 0.01,
            stats.histogramLuma32.max() ?? 0.01,
            0.01
        )
        let shadowClip = stats.shadowClipRatio > 0.04
        let highlightClip = stats.highlightClipRatio > 0.04

        return ZStack {
            Canvas { ctx, size in
                // Subtle quarter vertical reference lines
                for i in 1..<4 {
                    let x = size.width * CGFloat(i) / 4.0
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(line, with: .color(.white.opacity(0.05)), lineWidth: 0.5)
                }

                let waves: [([Float], Color, Color)] = [
                    (stats.histogramR32, Color(red: 0.96, green: 0.28, blue: 0.26).opacity(0.32), Color(red: 1.0, green: 0.36, blue: 0.32).opacity(0.75)),
                    (stats.histogramG32, Color(red: 0.28, green: 0.88, blue: 0.42).opacity(0.28), Color(red: 0.34, green: 0.94, blue: 0.48).opacity(0.70)),
                    (stats.histogramB32, Color(red: 0.26, green: 0.56, blue: 0.98).opacity(0.34), Color(red: 0.38, green: 0.66, blue: 1.0).opacity(0.78)),
                    (stats.histogramLuma32, Color.white.opacity(0.16), Color.white.opacity(0.72))
                ]
                for (bins, fill, stroke) in waves {
                    guard bins.count > 1 else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for (idx, v) in bins.enumerated() {
                        let x = CGFloat(idx) / CGFloat(bins.count - 1) * size.width
                        let y = size.height - CGFloat(v / maxVal) * (size.height - 5)
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    ctx.fill(path, with: .color(fill))
                    ctx.stroke(path, with: .color(stroke), lineWidth: 0.9)
                }
            }
            .frame(height: 76)

            // Subtle corner clipping indicator dots (no verbose text clutter)
            VStack {
                HStack {
                    Circle()
                        .fill(Color.white.opacity(shadowClip ? 1 : 0.14))
                        .frame(width: 5, height: 5)
                        .help(String(format: "%@ %.1f%%", vm.strings.shadowClip, stats.shadowClipRatio * 100))
                    Spacer()
                    Circle()
                        .fill(Color.white.opacity(highlightClip ? 1 : 0.14))
                        .frame(width: 5, height: 5)
                        .help(String(format: "%@ %.1f%%", vm.strings.highlightClip, stats.highlightClipRatio * 100))
                }
                Spacer()
            }
            .padding(6)
        }
        .background(Color(white: 0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.white.opacity(0.09), lineWidth: 0.7)
        )
        .environment(\.colorScheme, .dark)
        .help(
            String(
                format: "%@ %.1f%% · %@ %.1f%%",
                vm.strings.shadowClip, stats.shadowClipRatio * 100,
                vm.strings.highlightClip, stats.highlightClipRatio * 100
            )
        )
    }

    private var toolHeaderBar: some View {
        HStack(spacing: 8) {
            if adjusts {
                HStack(spacing: 2) {
                    ForEach([InspectorTab.basic, .pro]) { mode in
                        let selected = activeTool == mode
                        let title = mode == .basic ? vm.strings.basicMode : vm.strings.proMode
                        Button { vm.selectTool(mode) } label: {
                            HStack(spacing: 5) {
                                StudioGlyph(name: mode.symbol, size: 12)
                                Text(title).lineLimit(1)
                            }
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? StudioStyle.onTint : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 25)
                            .background(selected ? StudioStyle.tint : .clear, in: .rect(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(title)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(title + (mode == .basic ? "  ⌘1" : "  ⌘2"))
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 8))
                .frame(maxWidth: 154)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(vm.strings.basicSlidersTitle)
            } else {
                Label(activeTool.title(vm.language), systemImage: activeTool.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(StudioStyle.heading)
            }
            Spacer(minLength: 2)
            if adjusts {
                Button(vm.strings.oneClickAutoFix, systemImage: "wand.and.stars") { vm.runOneClickAutoEnhance() }
                    .disabled(!vm.canAdjust || vm.isGeneratingAI)
                    .help(vm.strings.oneClickAutoFix)
            }
            if adjusts || activeTool == .history {
                Button(vm.strings.resetAll, systemImage: "arrow.counterclockwise") { vm.resetAllControls() }
                    .disabled(!vm.canAdjust || vm.draftRecipe == .neutral)
                    .help(vm.strings.resetAll)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var toolRail: some View {
        let changed = Set(vm.controls.compactMap { spec in
            ManualAdjustment.isModified(spec.id, in: vm.draftRecipe) ? ManualAdjustment.target(for: spec.id) : nil
        })
        return VStack(spacing: 4) {
            ForEach(InspectorTab.allCases.filter { $0 != .pro }) { tool in
                let isAdjust = tool == .basic
                let selected = !vm.showAgentStudio && (isAdjust ? adjusts : activeTool == tool)
                let title = isAdjust ? (zh ? "调整" : "Adjust") : tool.title(vm.language)
                railButton(title, symbol: tool.symbol, selected: selected, changed: changed.contains(isAdjust ? .pro : tool)) {
                    vm.selectTool(isAdjust ? preferredAdjustments : tool)
                }
            }
            railButton("Agent", symbol: nil, selected: vm.showAgentStudio,
                       help: vm.strings.agentPanelToggle + "  ⌘L") {
                vm.showAgentStudio.toggle()
            }
            Spacer(minLength: 4)
            Divider().frame(width: 32)
            Button {
                vm.showExifEditor = true
            } label: {
                Image(systemName: "info.circle").font(.system(size: 16)).frame(width: 40, height: 34)
            }
            .buttonStyle(.plain)
            .disabled(vm.activeTurnId != nil)
            .help(vm.strings.photoInfo)
            .accessibilityLabel(vm.strings.photoInfo)
        }
        .padding(.vertical, 10)
        .frame(width: 62)
        .background(Color.primary.opacity(0.025))
    }

    private func railButton(
        _ title: String, symbol: String?, selected: Bool, changed: Bool = false,
        help: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: selected ? .medium : .regular))
                        .frame(height: 19)
                } else {
                    AgentRobotIcon(size: 19)
                }
                Text(title).font(.system(size: 10.5, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? StudioStyle.onTint : Color.primary.opacity(0.84))
            .frame(width: 52, height: 49)
            .background(selected ? StudioStyle.tint : .clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) {
                if changed {
                    Circle().fill(selected ? StudioStyle.onTint : StudioStyle.tint)
                        .frame(width: 4, height: 4).padding(6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(changed ? (zh ? "有调整" : "Modified") : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func modifiedMenu(_ controls: [ControlSpec]) -> some View {
        Menu {
            ForEach(controls) { control in
                Button(control.label.text(for: vm.language)) { revealAdjustment(control.id) }
            }
        } label: {
            Label(zh ? "已调整 \(controls.count) 项 · 定位参数" : "\(controls.count) edited · Go to control",
                  systemImage: "list.bullet")
                .font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .frame(height: 28)
        .padding(.horizontal, 14)
        .accessibilityIdentifier("inspector.modified")
        .help(zh ? "选择已调整的参数并继续精调" : "Select an edited control to fine-tune it")
    }

    private func revealAdjustment(_ id: String) {
        guard let tool = ManualAdjustment.target(for: id) else { return }
        if ManualAdjustment.light.contains(id) { expandLightSection = true }
        if ManualAdjustment.color(raw: vm.inspect?.isRaw == true).contains(id) { expandColorSection = true }
        if ManualAdjustment.effects.contains(id) { expandPresenceSection = true }
        if id.hasPrefix("repair."), let slot = Int(id.split(separator: ".")[1]) {
            vm.repairSlot = slot
            expandRepair = true
        }
        if ManualAdjustment.film.contains(id) { expandFilm = true }
        if ManualAdjustment.detail.contains(id) { expandDetailSection = true }
        if id.hasPrefix("local."), let slot = Int(id.split(separator: ".")[1]) {
            localSlot = slot
            editSecondMask = id.contains(".b.")
            expandLocalSection = true
        }
        if let band = HslBandKey.allCases.first(where: { id.hasPrefix("hsl.\($0.rawValue).") }) {
            selectedHslBand = band
        }
        if let zone = GradingZone.allCases.first(where: { id.hasPrefix("grading.\($0.rawValue).") }) {
            selectedZone = zone
        }
        if let channel = CurveChannel.allCases.first(where: { $0.controlId == id }) {
            selectedCurveChannel = channel
        }
        adjustmentToReveal = id
        vm.selectTool(tool)
    }

    /// Preserve the photographer's chosen channel when it still carries edits.
    private func selectEditedChannels() {
        let recipe = vm.draftRecipe
        if recipe[local: localSlot] == .init(),
           let slot = LocalAdjustmentLayer.slots.first(where: { recipe[local: $0] != .init() }) {
            localSlot = slot
            editSecondMask = false
        }
        if !recipe.hsl[selectedHslBand].isModified,
           let band = HslBandKey.allCases.first(where: { recipe.hsl[$0].isModified }) { selectedHslBand = band }
        if recipe.grading[selectedZone] == GradingWheel(),
           let zone = GradingZone.allCases.first(where: { recipe.grading[$0] != GradingWheel() }) { selectedZone = zone }
        if recipe[selectedCurveChannel] == EditRecipe.neutral[selectedCurveChannel],
           let channel = CurveChannel.allCases.first(where: { recipe[$0] != EditRecipe.neutral[$0] }) { selectedCurveChannel = channel }
        if ManualAdjustment.detail.contains(where: { ManualAdjustment.isModified($0, in: recipe) }) {
            expandDetailSection = true
        }
    }

    // MARK: - Active Tool Content

    @ViewBuilder
    private var activeToolBody: some View {
        switch activeTool {
        case .basic:
            BasicPanelView(vm: vm)
        case .pro:
            adjustToolContent
        case .color:
            colorToolContent
        case .curves:
            curvesToolContent
        case .presets:
            presetsAndLutToolContent
        case .geometry:
            geometryToolContent
        case .analysis:
            AnalysisScopesView(vm: vm)
                .padding(6)
                .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .history:
            RevisionHistoryView(vm: vm)
        }
    }

    // MARK: - Full adjustments

    private var adjustToolContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            compactSection(zh ? "蒙版与局部调整" : "Masks & Local Adjustments", icon: "square.on.circle", isExpanded: $expandLocalSection) {
                LocalLayersPanel(vm: vm, slot: $localSlot, second: $editSecondMask)
            }

            // Light
            compactSection(vm.strings.sectionLight, icon: "sun.max", isExpanded: $expandLightSection) {
                VStack(spacing: 4) {
                    ForEach(ManualAdjustment.light, id: \.self) { id in
                        ManualSlider(vm: vm, id: id)
                    }
                }
            }

            compactSection(vm.strings.sectionColor, icon: "drop", isExpanded: $expandColorSection) {
                VStack(spacing: 4) {
                    ForEach(ManualAdjustment.color(raw: vm.inspect?.isRaw == true), id: \.self) { id in
                        ManualSlider(vm: vm, id: id)
                    }
                }
            }

            // Presence & Effects
            compactSection(vm.strings.sectionEffects, icon: "square.3.layers.3d", isExpanded: $expandPresenceSection) {
                VStack(spacing: 4) {
                    ForEach(ManualAdjustment.effects, id: \.self) { id in
                        ManualSlider(vm: vm, id: id)
                    }
                }
            }

            compactSection(zh ? "污点修复" : "Spot repair", icon: "bandage", isExpanded: $expandRepair) {
                VStack(spacing: 4) {
                    RepairSlotPicker(vm: vm)
                    Button(zh ? "在照片上取样" : "Sample on photo") {
                        vm.showSplitCompare = false
                        vm.pointColorSlot = nil
                        vm.probeTool = .repair
                        vm.probeHint = nil
                    }.disabled(!vm.canAdjust)
                    ForEach(ManualAdjustment.repairFields, id: \.self) { field in
                        ManualSlider(vm: vm, id: "repair.\(vm.repairSlot)." + field)
                    }
                }
            }
            compactSection(zh ? "黑白混合" : "Black & white mix", icon: "circle.lefthalf.filled", isExpanded: $expandFilm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(zh ? "先调高黑白强度，再按原色调整灰阶。" : "Raise the mix first, then adjust gray levels by source color.")
                        .font(.caption).foregroundStyle(.secondary)
                    ForEach(ManualAdjustment.film, id: \.self) { id in ManualSlider(vm: vm, id: id) }
                }
            }

            // Detail (Sharpness & Denoise)
            compactSection(
                vm.language == .zhCN ? "细节" : "Detail",
                icon: "viewfinder",
                isExpanded: $expandDetailSection
            ) {
                VStack(spacing: 4) {
                    ForEach(ManualAdjustment.detail, id: \.self) { id in
                        ManualSlider(vm: vm, id: id)
                    }
                }
            }
        }
    }

    // MARK: 2. Color (8-Swatch Direct HSL + Interactive 2D 3-Way Color Wheels)

    private var colorToolContent: some View {
        let prefix = "hsl.\(selectedHslBand.rawValue)"

        return VStack(alignment: .leading, spacing: 14) {
            // HSL Mixer
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    StudioGlyph(name: "circle.grid.cross", size: 14)
                    Text("HSL")
                        .font(.system(size: 12, weight: .semibold))
                    Text(selectedHslBand.label(for: vm.language))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                    if vm.draftRecipe.hsl[selectedHslBand].isModified {
                        Button {
                            vm.resetControls(["\(prefix).hue", "\(prefix).sat", "\(prefix).lum"],
                                             summary: zh ? "复原 HSL 色段" : "Reset HSL band")
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(zh ? "重置当前色相通道" : "Reset selected color band")
                        .help(vm.language == .zhCN ? "重置当前色相通道" : "Reset selected color band")
                    }
                }

                // 8 large tactile clickable color dots
                HStack(spacing: 4) {
                    ForEach(HslBandKey.allCases) { band in
                        let selected = selectedHslBand == band
                        let modified = vm.draftRecipe.hsl[band].isModified
                        Button {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                                selectedHslBand = band
                            }
                        } label: {
                            VStack(spacing: 3) {
                                ChannelSwatch(color: Self.hslColor(band), selected: selected, diameter: 16)

                                Circle()
                                    .fill(modified ? Color.primary.opacity(0.85) : Color.clear)
                                    .frame(width: 3.5, height: 3.5)
                            }
                            .frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.plain)
                        .help(band.label(for: vm.language))
                        .accessibilityLabel(band.label(for: vm.language))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }

                // Only the swatches represent the active channel color.
                VStack(spacing: 4) {
                    ManualSlider(vm: vm, id: "\(prefix).hue", shortTitle: zh ? "色相" : "Hue")
                    ManualSlider(vm: vm, id: "\(prefix).sat", shortTitle: zh ? "饱和度" : "Saturation")
                    ManualSlider(vm: vm, id: "\(prefix).lum", shortTitle: zh ? "明度" : "Luminance")
                }
            }

            Divider().opacity(0.45)

            PointColorPanel(vm: vm)

            Divider().opacity(0.45)

            // Interactive 2D 3-Way Color Grading Wheels
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    StudioGlyph(name: "circle.hexagongrid", size: 14)
                    Text(vm.language == .zhCN ? "色轮" : "Color Wheels")
                        .font(.system(size: 12, weight: .semibold))
                }
                ColorGradingWheelView(vm: vm, selection: $selectedZone)
            }
        }
    }

    // MARK: - Tone curves

    private var curvesToolContent: some View {
        let accent = Self.curveChannelColor(selectedCurveChannel)

        return VStack(spacing: 12) {
            ToneCurveEditorView(
                points: $vm.draftRecipe[selectedCurveChannel],
                accentColor: accent,
                sourceHistogram: vm.stats?.curveHistogram(selectedCurveChannel) ?? [],
                strings: vm.strings,
                onLiveChange: { vm.requestInteractiveRender() },
                onCommit: { vm.commitCurve(channel: selectedCurveChannel, points: $0) }
            )
            .id(selectedCurveChannel.controlId)

            HStack(spacing: 14) {
                ForEach(CurveChannel.allCases) { ch in
                    let isSelected = selectedCurveChannel == ch
                    let isMod = ManualAdjustment.isModified(ch.controlId, in: vm.draftRecipe)
                    let dotColor = Self.curveChannelColor(ch)

                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            selectedCurveChannel = ch
                        }
                    } label: {
                        VStack(spacing: 4) {
                            ChannelSwatch(color: dotColor, selected: isSelected, diameter: 23)

                            Circle()
                                .fill(isMod ? StudioStyle.tint : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(ch.label)
                    .accessibilityLabel(ch.label)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
        }
    }

    // MARK: 4. Presets and imported looks

    private var presetsAndLutToolContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            LookImportsView(vm: vm).id("look.mask")
            VStack(alignment: .leading, spacing: 8) {
                if let luts = vm.inspect?.luts, !luts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            Button(vm.strings.noLutSelected, systemImage: "nosign") {
                                vm.selectLut(sha256: nil, strength: 0)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(vm.draftRecipe.lookLut == nil ? StudioStyle.tint : .secondary)

                            ForEach(luts) { lut in
                                Button(lut.name, systemImage: vm.draftRecipe.lookLut?.sha256 == lut.sha256 ? "checkmark" : "cube") {
                                    vm.selectLut(sha256: lut.sha256, strength: vm.draftRecipe.lookLut?.strength ?? 0.85)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .tint(vm.draftRecipe.lookLut?.sha256 == lut.sha256 ? StudioStyle.tint : .secondary)
                            }
                        }
                    }

                    LUTStrengthSlider(vm: vm).id("look.lut")
                }
            }
            .disabled(!vm.canAdjust)
            Divider().opacity(0.45)
            PresetsGalleryView(vm: vm)
                .disabled(vm.inspect?.readOnly == true || vm.isGeneratingAI)
        }
    }

    // MARK: 5. Geometry (Icon-First Crop / Rotate / Flip / Straighten)

    private var geometryToolContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Primary Crop button
            Button {
                vm.startCropping()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "crop")
                        .font(.system(size: 13, weight: .semibold))
                    Text(vm.strings.cropPhoto)
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
            }
            .liquidGlassSecondaryButton(tint: StudioStyle.tint)
            .disabled(vm.inspect?.readOnly != false)
            .id("geometry.crop")

            // Icon-only Rotate & Flip bar
            HStack(spacing: 6) {
                geometryIconButton("rotate.left", help: vm.strings.rotateLeft, active: false) {
                    vm.rotate(deltaClockwise: 270)
                }
                geometryIconButton("rotate.right", help: vm.strings.rotateRight, active: false) {
                    vm.rotate(deltaClockwise: 90)
                }.id("geometry.rotate90")
                geometryIconButton(
                    "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    help: vm.strings.flipH,
                    active: vm.draftRecipe.geometryFlipH
                ) {
                    vm.toggleFlip(horizontal: true)
                }.id("geometry.flipH")
                geometryIconButton(
                    "arrow.up.and.down.righttriangle.up.righttriangle.down",
                    help: vm.strings.flipV,
                    active: vm.draftRecipe.geometryFlipV
                ) {
                    vm.toggleFlip(horizontal: false)
                }.id("geometry.flipV")
            }

            ManualSlider(vm: vm, id: "geometry.straighten")
            Divider()
            PhotoFrameControls(vm: vm)
            Divider()
            LensCorrectionControls(vm: vm)
        }
    }

    private func geometryIconButton(_ symbol: String, help: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? StudioStyle.tint : Color.primary.opacity(0.84))
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? StudioStyle.tint.opacity(0.18) : Color.primary.opacity(0.06))
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func compactSection<Content: View>(
        _ title: String,
        icon: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    isExpanded.wrappedValue.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    StudioGlyph(name: icon, size: 14)
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.86))
                    Spacer()
                    Image(systemName: isExpanded.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.38))
                }
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                content()
            }
        }
    }

    // MARK: - Color Palettes

    static func hslColor(_ band: HslBandKey) -> Color {
        switch band {
        case .red: Color(red: 0.92, green: 0.27, blue: 0.27)
        case .orange: Color(red: 0.96, green: 0.56, blue: 0.20)
        case .yellow: Color(red: 0.94, green: 0.82, blue: 0.22)
        case .green: Color(red: 0.28, green: 0.80, blue: 0.42)
        case .aqua: Color(red: 0.20, green: 0.80, blue: 0.82)
        case .blue: Color(red: 0.26, green: 0.54, blue: 0.96)
        case .purple: Color(red: 0.62, green: 0.38, blue: 0.92)
        case .magenta: Color(red: 0.90, green: 0.30, blue: 0.66)
        }
    }

    static func curveChannelColor(_ ch: CurveChannel) -> Color {
        switch ch {
        case .master: Color(white: 0.92)
        case .red: Color(red: 0.94, green: 0.28, blue: 0.28)
        case .green: Color(red: 0.30, green: 0.84, blue: 0.44)
        case .blue: Color(red: 0.28, green: 0.56, blue: 0.98)
        }
    }
}

/// Preserve the channel color inside the swatch. Selection has its own neutral ring.
struct ChannelSwatch: View {
    let color: Color
    let selected: Bool
    let diameter: CGFloat

    var body: some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(.primary.opacity(0.17), lineWidth: 0.6))
            .frame(width: diameter, height: diameter)
            .padding(3)
            .overlay {
                if selected { Circle().strokeBorder(StudioStyle.tint, lineWidth: 1.6) }
            }
    }
}
