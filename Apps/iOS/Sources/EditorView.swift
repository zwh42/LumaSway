import SwiftUI

struct EditorView: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let onSettings: () -> Void
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("ios.starredTools") private var savedTools = ""
    @State private var presentation: Presentation?
    @State private var showToolbox = false
    @State private var canvasOnly = false
    @State private var comparing = false
    @State private var reference: (recipe: EditRecipe, image: CGImage)?

    private var splitRecipe: EditRecipe? {
        comparing && model.displayedComparison == .result ? model.splitReference : nil
    }
    @FocusState private var typing: Bool

    private var favoriteTools: Set<String> { Set(savedTools.split(separator: ",").map(String.init)) }

    enum Presentation: String, Identifiable {
        case history, export
        var id: Self { self }
    }

    var body: some View {
        GeometryReader { proxy in
            let request = model.previewRequest
            let choosingTool = showToolbox && model.mode == .adjust
            let canvasHeight = choosingTool
                ? max(72, proxy.size.height * (1 - Toolbox.openFraction) - 64)
                : accessibleCanvasHeight(in: proxy.size.height)
            Group {
                if proxy.size.width >= 600, proxy.size.width > proxy.size.height,
                   model.mode == .adjust, !canvasOnly, !choosingTool {
                    HStack(spacing: 8) {
                        VStack(spacing: 4) {
                            toolbar
                            canvas(height: nil, choosingTool: false)
                            if model.showsHistogram, let stats = model.displayFrame.stats {
                                HistogramView(stats: stats, language: language)
                            }
                            modeButtons
                        }
                        VStack(spacing: 0) {
                            comparisonBar
                            tools(maxHeight: min(398, proxy.size.height - 68))
                        }
                        .frame(width: min(380, proxy.size.width * 0.51))
                        .photoGlass(in: .rect(cornerRadius: 26))
                    }
                } else {
                    VStack(spacing: 0) {
                        if !isAccessibleComposition { toolbar.padding(.bottom, 6) }
                        canvas(height: canvasHeight, choosingTool: choosingTool)
                        if choosingTool { Spacer(minLength: 0) }
                        if !canvasOnly && !choosingTool {
                            VStack(spacing: 0) {
                                if !isAccessibleComposition { comparisonBar }
                                if model.showsHistogram, let stats = model.displayFrame.stats, !typing {
                                    HistogramView(stats: stats, language: language)
                                        .padding(.horizontal, 12).padding(.bottom, 6)
                                }
                                tools(maxHeight: toolHeight(in: proxy.size.height))
                            }
                            .photoGlass(in: .rect(cornerRadius: 26))
                            .padding(.horizontal, 8)
                            .padding(.top, 6)
                            modeButtons
                                .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 3)
                        }
                    }
                }
            }
            .task(id: request) { await model.render(request) }
        }
        .background {
            if canvasOnly {
                Color.white.ignoresSafeArea()
            } else {
                PhotoBackdrop(image: model.displayFrame.image)
            }
        }
        .task(id: splitRecipe) {
            guard let recipe = splitRecipe else { reference = nil; return }
            do {
                let image = try await model.comparisonImage(for: recipe)
                if !Task.isCancelled { reference = (recipe, image) }
            } catch {
                guard !Task.isCancelled else { return }
                comparing = false
                model.errorMessage = error.localizedDescription
            }
        }
        .task(priority: .utility) { await model.prepareEditHistory() }
        .onDisappear { model.stopInteractivePreview() }
        .onChange(of: model.mode) { _, mode in if mode != .adjust { showToolbox = false } }
        .sheet(isPresented: $showToolbox) {
            Toolbox(model: model, language: language, currentID: model.showsAdjustmentControls ? model.activeToolID : nil,
                    favorites: favoriteTools, select: model.selectTool)
        }
        .sheet(item: $presentation) { sheet in
            switch sheet {
            case .history: HistoryView(model: model, language: language)
            case .export: ExportView(model: model, language: language)
            }
        }
        .alert(language.text("Edit unavailable", "暂时无法编辑"), isPresented: errorBinding) {
            Button(language.text("OK", "好"), role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private func canvas(height canvasHeight: CGFloat?, choosingTool: Bool) -> some View {
        PhotoCanvas(image: model.displayFrame.image,
                    original: !choosingTool && splitRecipe == reference?.recipe ? reference?.image : nil,
                    label: frameLabel, language: language,
                    project: model.info, recipe: model.displayFrame.recipe, showsHistogram: $model.showsHistogram,
                    isScrubFrame: model.lastRenderedRequest?.interactive == true,
                    fitForToolPicker: choosingTool, adjustment: canvasAdjustment, onOriginalChanged: { model.isHoldingOriginal = $0 },
                    onScrubbingChanged: { model.interactive = $0 })
            .frame(height: canvasHeight)
            .frame(maxWidth: .infinity, maxHeight: canvasHeight == nil ? .infinity : nil)
            .clipped()
            .accessibilityHidden(isAccessibleComposition)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var isAccessibleComposition: Bool {
        textSize.isAccessibilitySize && model.mode == .chat && typing
    }

    private func accessibleCanvasHeight(in height: CGFloat) -> CGFloat? {
        guard textSize.isAccessibilitySize && !canvasOnly else { return nil }
        return isAccessibleComposition ? 0 : min(132, height * 0.20)
    }

    private func toolHeight(in height: CGFloat) -> CGFloat {
        if model.mode == .adjust, model.specialty == nil, model.activeControl?.kind == "curvePoints" {
            return min(398, max(260, height * 0.5))
        }
        if textSize.isAccessibilitySize { return height }
        if model.mode == .adjust && model.specialty != nil {
            return max(194, min(340, height * 0.52))
        }
        if model.mode == .looks { return max(128, min(270, height * 0.42)) }
        if model.mode == .adjust { return max(130, min(202, height * 0.33)) }
        return max(112, min(255, height * 0.36))
    }

    private var sourceLabel: String {
        if model.embeddedPreview { return language.text("Embedded preview", "内嵌预览") }
        if model.isRaw { return "RAW" }
        if model.info.classification == "unverified" { return language.text("Unverified input", "未验证输入") }
        let ext = URL(fileURLWithPath: model.info.originalPath).pathExtension.uppercased()
        return ext == "JPG" ? "JPEG" : ext
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            iconButton("chevron.left", language.text("Projects", "项目"), "editor.back") { onClose() }
                .photoGlass(in: Circle(), interactive: true)
                .disabled(model.busy)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.project.name).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text(sourceLabel).font(.caption2.monospaced().weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityIdentifier("editor.source")
            }
            Spacer(minLength: 2)
            HStack(spacing: 0) {
                if model.mode == .adjust && !canvasOnly {
                    iconButton("arrow.uturn.backward", language.text("Undo", "撤销"), "editor.undo") {
                        Task { await model.stepBack() }
                    }.disabled(!model.canUndoStep)
                    iconButton("arrow.uturn.forward", language.text("Redo", "重做"), "editor.redo") {
                        Task { await model.stepForward() }
                    }.disabled(!model.canRedoStep)
                }
                iconButton(canvasOnly ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           canvasOnly ? language.text("Show editing tools", "显示编辑工具") : language.text("View photo only", "只看照片"),
                           "editor.focus") {
                    typing = false
                    canvasOnly.toggle()
                }
                .accessibilityAddTraits(canvasOnly ? .isSelected : [])
                iconButton("clock.arrow.circlepath", language.text("Edit history", "编辑历史"), "editor.history") {
                    typing = false
                    presentation = .history
                }
            }
            .photoGlass(in: Capsule())
            Button {
                typing = false
                presentation = .export
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(language.text("Export", "导出"))
            .buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.small)
            .tint(.studioInk)
            .foregroundStyle(.white)
            .accessibilityIdentifier("editor.export")
            .disabled(model.busy)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func iconButton(_ symbol: String, _ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium)).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func compareTitle(_ comparison: Comparison) -> String {
        switch comparison {
        case .original: language.text("Original", "原片")
        case .before: language.text("Before", "修改前")
        case .result: model.mode == .chat && model.candidateIsStaged ? language.text("Proposal", "方案") : language.text("Current", "当前")
        }
    }

    private var frameLabel: String {
        if splitRecipe != nil { return language.text("Split view", "滑动对比") }
        if model.displayedComparison != .result { return compareTitle(model.displayedComparison) }
        if model.mode == .chat, model.candidateIsStaged { return language.text("Proposal preview", "方案预览") }
        if model.mode == .adjust, model.manualDraft != nil { return language.text("Manual preview", "手动预览") }
        if model.mode == .looks, model.presetDraft != nil { return language.text("Look preview", "风格预览") }
        return language.text("Applied", "已应用")
    }

    private var comparisonBar: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    frameStatus
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) { comparisonButtons }
                    }
                    .accessibilityIdentifier("compare.choices")
                }
            } else {
                HStack(spacing: 0) {
                    frameStatus.lineLimit(2).minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 4)
                    comparisonButtons
                }
            }
        }
        .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 4)
    }

    private var frameStatus: some View {
        Text(frameLabel).font(.subheadline.weight(.medium))
            .foregroundStyle(frameLabel == language.text("Applied", "已应用") ? Color.secondary : Color.studioInk)
            .accessibilityIdentifier("editor.frame-status")
    }

    @ViewBuilder private var comparisonButtons: some View {
        ForEach(Comparison.allCases) { comparison in
            comparisonButton(compareTitle(comparison),
                             symbol: comparison == .original ? "photo" : comparison == .before ? "clock" : "checkmark.circle",
                             selected: model.displayedComparison == comparison && splitRecipe == nil,
                             id: "compare.\(comparison.rawValue)") {
                comparing = false
                model.comparison = comparison
            }
        }
        comparisonButton(language.text("Split", "对比"), symbol: "rectangle.split.2x1",
                         selected: splitRecipe != nil, id: "compare.split") {
            model.comparison = .result
            comparing.toggle()
        }
        .accessibilityHint(language.text("Drag the divider to compare original and edited.", "左右拖动分界线，对比原片和修改后。"))
    }

    private func comparisonButton(_ title: String, symbol: String, selected: Bool, id: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                Text(title).font(.footnote.weight(selected ? .semibold : .medium)).fixedSize()
            }
            .padding(.horizontal, 5)
            .frame(minWidth: 51, minHeight: 49)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.studioInk : .clear, in: .rect(cornerRadius: 15))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var canvasAdjustment: PhotoCanvas.Adjustment? {
        guard !comparing, !canvasOnly, !showToolbox, model.displayedComparison == .result, !model.busy, !model.info.readOnly else { return nil }
        if model.mode == .looks, model.presetDraft != nil {
            return PhotoCanvas.Adjustment(id: "look.strength", title: language.text("Look strength", "风格强度"),
                                          scale: ParameterScale(range: 0...1, step: 0.01), value: model.presetStrength,
                                          readout: model.presetStrength.formatted(.percent.precision(.fractionLength(0))),
                                          controls: [], select: nil) { model.presetStrength = $0 }
        }
        guard model.mode == .adjust, model.showsAdjustmentControls, model.specialty == nil, let control = model.activeControl, control.kind == "number",
              let scale = control.parameterScale else { return nil }
        let number = model.number(control)
        return PhotoCanvas.Adjustment(id: control.id, title: control.label.text(for: language),
                                      scale: scale, value: number,
                                      readout: control.formattedNumber(number), controls: model.canvasControls,
                                      select: model.selectCanvasControl) {
            model.setNumber($0, for: control, language: language)
        }
    }

    @ViewBuilder private func tools(maxHeight: CGFloat) -> some View {
        switch model.mode {
        case .looks:
            LooksPanel(model: model, language: language, maximumHeight: maxHeight)
        case .adjust:
            AdjustPanel(model: model, language: language, maximumHeight: maxHeight, showToolbox: $showToolbox)
        case .chat:
            ChatPanel(model: model, language: language, configuration: configuration,
                      maximumHeight: textSize.isAccessibilitySize ? nil : (typing ? max(70, maxHeight - 38) : maxHeight),
                      typing: $typing,
                      onSettings: { typing = false; onSettings() })
        }
    }

    @ViewBuilder private func modeIcon(_ mode: EditorMode) -> some View {
        switch mode {
        case .looks: Image(systemName: "square.on.square")
        case .adjust: Image(systemName: "slider.horizontal.3")
        case .chat: AgentRobotIcon(size: 21)
        }
    }

    private var modeButtons: some View {
        HStack(spacing: 0) {
            ForEach(EditorMode.allCases) { mode in
                let selected = mode == model.mode
                Button {
                    typing = false
                    if selected && mode == .adjust && !model.busy && !model.info.readOnly {
                        showToolbox = true
                    } else {
                        model.mode = mode
                    }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            modeIcon(mode)
                            Text(mode.title(language)).fixedSize()
                        }
                        VStack(spacing: 3) {
                            modeIcon(mode).font(.system(size: 20, weight: .medium))
                            Text(mode.title(language)).font(.footnote.weight(selected ? .semibold : .regular))
                        }
                    }
                    .font(.body.weight(selected ? .semibold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .background(selected ? Color.white.opacity(0.86) : .clear, in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title(language))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("mode.\(mode.rawValue)")
            }
        }
        .padding(4)
        .photoGlass(in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

struct HistogramView: View {
    let stats: ImageStats
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 10) {
            Canvas { context, size in
                let channels = [stats.histogramR32, stats.histogramG32, stats.histogramB32]
                let peak = max(0.001, channels.flatMap { $0 }.max() ?? 0)
                let colors: [Color] = [.red.opacity(0.9), .green.opacity(0.78), .blue.opacity(0.88)]
                let column = size.width / 32
                for (channel, bins) in channels.enumerated() {
                    for (bin, count) in bins.enumerated() {
                        let height = CGFloat(count / peak) * size.height
                        let bar = CGRect(x: CGFloat(bin) * column + CGFloat(channel) * column / 3,
                                         y: size.height - height, width: column / 4, height: height)
                        context.fill(Path(bar), with: .color(colors[channel]))
                    }
                }
            }
            .frame(height: 43)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("RGB").font(.caption.weight(.semibold))
                Text(language.text("Near black", "近黑") + " " + Double(stats.shadowClipRatio).formatted(.percent.precision(.fractionLength(1))))
                Text(language.text("Near white", "近白") + " " + Double(stats.highlightClipRatio).formatted(.percent.precision(.fractionLength(1))))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(7)
        .background(Color.white.opacity(0.35), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("editor.histogram.data")
    }
}
