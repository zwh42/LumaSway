import SwiftUI

struct EditorView: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let onSettings: () -> Void
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.useOpaquePhotoControls) private var opaqueControls
    @AppStorage("ios.starredTools") private var savedTools = ""
    @State private var presentation: Presentation?
    @State private var lookFilter = PresetGalleryFilter()
    @State private var showToolbox = false
    @State private var canvasOnly = false
    @State private var comparing = false
    @State private var pin: ComparisonPin?
    @State private var reference: (recipe: EditRecipe, image: CGImage)?
    @State private var draftDestination: Destination?
    @State private var reviewDestination: Destination?
    @State private var exportOptions = ExportOptions()
    @State private var applyForExport = false
    @State private var resolvingDraft = false

    private var splitRecipe: EditRecipe? {
        comparing && pin == nil && model.displayedComparison == .result ? model.splitReference : nil
    }

    private var comparisonFrame: CGImage? {
        guard comparing, model.displayedComparison == .result else { return nil }
        if let pin {
            return pin.matches(path: model.info.projectPath, recipe: model.displayFrame.recipe) ? pin.image : nil
        }
        guard let splitRecipe, reference?.recipe == splitRecipe else { return nil }
        return reference?.image
    }

    private var canRestoreLook: Bool {
        guard let pin else { return false }
        return model.pinnedLook(pin) != nil
    }

    private var restoreAction: (() -> Void)? {
        guard canRestoreLook else { return nil }
        return { restorePinnedLook() }
    }

    private func restorePinnedLook() {
        guard let pin, model.restorePinnedLook(pin, language: language) else { return }
        self.pin = nil
        comparing = false
    }

    private var comparisonGeometry: EditRecipe? {
        guard model.displayedComparison == .result, model.lastRenderedRequest == model.previewRequest,
              !model.interactive else { return nil }
        return model.splitReference
    }

    private var canPin: Bool {
        !model.busy && !model.interactive && model.displayedComparison == .result &&
        model.lastRenderedRequest == model.previewRequest
    }

    private func togglePin() {
        if pin != nil {
            pin = nil
            comparing = false
        } else if canPin {
            pin = ComparisonPin(image: model.displayFrame.image, projectPath: model.info.projectPath,
                                recipe: model.displayFrame.recipe, look: model.renderedLook)
            comparing = true
        }
    }
    @FocusState private var typing: Bool

    private var favoriteTools: Set<String> { Set(savedTools.split(separator: ",").map(String.init)) }

    enum Presentation: String, Identifiable {
        case history, export, looks
        var id: Self { self }
    }

    private enum Destination {
        case projects, mode(EditorMode), export

        var mode: EditorMode? {
            if case .mode(let mode) = self { return mode }
            return nil
        }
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
                   !canvasOnly, !choosingTool, !composing {
                    landscape(proxy.size)
                } else {
                    VStack(spacing: 0) {
                        if !composing {
                            toolbar.padding(.bottom, 6)
                            canvas(height: canvasHeight, choosingTool: choosingTool)
                        }
                        if choosingTool { Spacer(minLength: 0) }
                        if !canvasOnly && !choosingTool {
                            VStack(spacing: 0) {
                                if model.mode != .chat { comparisonBar }
                                if model.showsHistogram, let stats = model.displayFrame.stats, !typing {
                                    PreviewHistogram(stats: stats, language: language, source: histogramSource)
                                        .padding(.horizontal, 12)
                                }
                                tools(maxHeight: toolHeight(in: proxy.size.height))
                            }
                            .photoGlass(in: .rect(cornerRadius: 26))
                            .padding(.horizontal, 8)
                            .padding(.top, 6)
                            if !composing {
                                modeButtons
                                    .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 3)
                            }
                        }
                    }
                }
            }
            .task(id: request) { await model.render(request) }
        }
        .background {
            if canvasOnly || composing {
                Color(uiColor: .systemBackground).ignoresSafeArea()
            } else {
                PhotoBackdrop(image: model.displayFrame.image)
            }
        }
        .onChange(of: comparisonGeometry) { _, geometry in
            // Peeking briefly shows the untransformed original. Do not discard A during that gesture.
            if let pin, let geometry, pin.geometry != geometry || pin.projectPath != model.info.projectPath {
                self.pin = nil
                comparing = false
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
        .onChange(of: model.mode) { _, mode in if mode != .adjust { showToolbox = false }; comparing = false; typing = false }
        .sheet(isPresented: $showToolbox) {
            Toolbox(model: model, language: language, currentID: model.showsAdjustmentControls ? model.activeToolID : nil,
                    favorites: favoriteTools, select: model.selectTool)
        }
        .disabled(resolvingDraft)
        .sheet(item: $presentation, onDismiss: {
            guard applyForExport else { return }
            applyForExport = false
            Task { await commitAndContinue(to: .export) }
        }) { sheet in
            switch sheet {
            case .looks: LooksBrowser(model: model, language: language, filter: $lookFilter)
            case .history: HistoryView(model: model, language: language)
            case .export: ExportView(model: model, language: language, options: $exportOptions) { applyForExport = true }
            }
        }
        .alert(language.text("Apply this draft before leaving?", "离开前要应用草稿吗？"),
               isPresented: Binding(get: { draftDestination != nil },
                                    set: { if !$0 { draftDestination = nil } }),
               presenting: draftDestination) { destination in
            Button(language.text("Apply and continue", "应用并继续")) {
                Task { await commitAndContinue(to: destination) }
            }
            .disabled(!model.canApplyPreview)
            Button(language.text("Discard draft", "放弃草稿"), role: .destructive) {
                model.discardUnappliedEdits(returningTo: destination.mode)
                proceed(to: destination)
            }
            Button(language.text("Keep editing", "继续编辑"), role: .cancel) {}
        } message: { _ in
            Text(language.text("Applying saves an edit in History. Your original stays unchanged.",
                               "应用后会在历史中保存一个版本，原片保持不变。"))
        }
        .alert(language.text("Apply these changes?", "确认应用这组调整？"),
               isPresented: Binding(get: { model.checks.pending != nil }, set: { if !$0 { model.checks.pending = nil } }),
               presenting: model.checks.pending) { input in
            Button(language.text("Back to preview", "返回预览"), role: .cancel) { reviewDestination = nil }
            Button(language.text("Apply anyway", "确认应用")) {
                let destination = reviewDestination
                reviewDestination = nil
                Task { await commitAndContinue(to: destination, approved: input) }
            }
        } message: { _ in Text(model.checks.result?.reasons(language == .zhCN) ?? "") }
        .alert(language.text("Edit unavailable", "暂时无法编辑"), isPresented: errorBinding) {
            Button(language.text("OK", "好"), role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private func landscape(_ size: CGSize) -> some View {
        let separateGraph = model.mode != .chat && !textSize.isAccessibilitySize && size.height >= 342
            && !(model.mode == .adjust && model.activeControl?.kind == "curvePoints")
        let graphHeight: CGFloat = separateGraph && model.showsHistogram ? 68 : 0
        return HStack(spacing: 8) {
            VStack(spacing: 4) {
                toolbar
                canvas(height: nil, choosingTool: false)
                if !separateGraph, model.showsHistogram, let stats = model.displayFrame.stats {
                    PreviewHistogram(stats: stats, language: language, source: histogramSource, compact: true)
                }
                modeButtons
            }
            VStack(spacing: 0) {
                if model.mode != .chat { comparisonBar }
                if separateGraph, model.showsHistogram, let stats = model.displayFrame.stats {
                    PreviewHistogram(stats: stats, language: language, source: histogramSource, compact: true)
                        .padding(.horizontal, 12)
                }
                tools(maxHeight: min(398, size.height - 64 - graphHeight))
            }
            .frame(width: min(380, size.width * 0.51))
            .photoGlass(in: .rect(cornerRadius: 26))
        }
    }

    private func request(_ destination: Destination) {
        guard !resolvingDraft, !model.busy else { return }
        typing = false
        model.interactive = false
        // A fresh export starts with the defaults. The same export can return after committing a draft.
        if case .export = destination { exportOptions = ExportOptions() }
        guard let owner = model.draftMode, destination.mode != owner else {
            proceed(to: destination)
            return
        }
        if model.mode != owner { model.mode = owner }
        model.comparison = .result
        if case .export = destination {
            // A manual handoff may have left a staged proposal behind it. Bring the owning preview
            // forward so the export comparison can never show a different draft or a blank card.
            proceed(to: destination)
        } else {
            draftDestination = destination
        }
    }

    private func proceed(to destination: Destination) {
        switch destination {
        case .projects: onClose()
        case .mode(let mode): model.mode = mode
        case .export: presentation = .export
        }
    }

    /// Continue only after the requested revision is committed, including the normal proposal checks.
    private func commitAndContinue(to destination: Destination?, approved: ReviewInput? = nil) async {
        guard !resolvingDraft, model.canApplyPreview else { return }
        resolvingDraft = true
        defer { resolvingDraft = false }
        await model.commitPreview(approved: approved)
        if model.checks.pending != nil {
            reviewDestination = destination
            return
        }
        guard let destination, model.errorMessage == nil, !model.busy, !model.hasUnappliedEdits else { return }
        proceed(to: destination)
    }

    private func canvas(height canvasHeight: CGFloat?, choosingTool: Bool) -> some View {
        PhotoCanvas(image: model.displayFrame.image,
                    original: choosingTool ? nil : comparisonFrame, pinned: pin != nil,
                    pinnedLook: pin?.look, currentLook: pin == nil ? nil : model.renderedLook,
                    label: frameLabel, language: language,
                    project: model.info, recipe: model.displayFrame.recipe, showsHistogram: $model.showsHistogram,
                    isScrubFrame: model.lastRenderedRequest?.interactive == true,
                    fitForToolPicker: choosingTool, adjustment: canvasAdjustment, onOriginalChanged: { model.isHoldingOriginal = $0 },
                    onScrubbingChanged: { model.interactive = $0 })
            .frame(height: canvasHeight)
            .frame(maxWidth: .infinity, maxHeight: canvasHeight == nil ? .infinity : nil)
            .clipped()
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var composing: Bool {
        model.mode == .chat && typing
    }

    private func accessibleCanvasHeight(in height: CGFloat) -> CGFloat? {
        guard textSize.isAccessibilitySize && !canvasOnly else { return nil }
        if model.mode == .adjust, model.specialty == nil, model.activeControl?.kind != "curvePoints" {
            // Numeric controls have a measured intrinsic height. Give the entire remainder to the photograph.
            return nil
        }
        let fraction = model.mode == .chat && model.candidateIsStaged ? 0.19 : 0.29
        return min(246, height * fraction)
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
        if model.mode == .adjust { return min(256, max(226, height * 0.34)) }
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
        let showGraphControl = model.mode == .chat && !canvasOnly && (model.showsHistogram || comparing)
        return HStack(spacing: showGraphControl ? 5 : 8) {
            iconButton("chevron.left", language.text("Projects", "项目"), "editor.back") { request(.projects) }
                .photoGlass(in: Circle(), interactive: true)
                .disabled(model.busy)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.project.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    .minimumScaleFactor(0.86).truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                Text(sourceLabel).font(.caption.monospaced().weight(.medium)).foregroundStyle(Color.studioInk)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .accessibilityIdentifier("editor.source")
            }
            .accessibilityShowsLargeContentViewer {
                Text(model.project.name + " · " + sourceLabel)
            }
            Spacer(minLength: 2)
            HStack(spacing: 0) {
                if model.mode == .chat && !canvasOnly {
                    iconButton("rectangle.split.2x1", language.text("Split", "分屏"), "compare.split", action: toggleComparison)
                        .accessibilityAddTraits(comparing ? .isSelected : [])
                }
                if showGraphControl { histogramButton }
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
            Button { request(.export) } label: {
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
        .padding(.horizontal, showGraphControl ? 6 : 12)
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
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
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
        if comparing && model.displayedComparison == .result {
            return pin != nil ? language.text("A / B", "A / B") : language.text("Split view", "滑动对比")
        }
        if model.displayedComparison != .result { return compareTitle(model.displayedComparison) }
        if model.mode == .chat, model.candidateIsStaged { return language.text("Proposal preview", "方案预览") }
        if model.mode == .adjust, model.manualDraft != nil { return language.text("Manual preview", "手动预览") }
        if model.mode == .looks, model.presetDraft != nil { return language.text("Look preview", "风格预览") }
        return language.text("Applied", "已应用")
    }

    private var histogramSource: String {
        let stage: String
        switch model.displayedComparison {
        case .original: stage = language.text("Original", "原片")
        case .before: stage = language.text("Before", "修改前")
        case .result: stage = comparing ? (pin != nil ? "B" : language.text("Edited", "修改后")) : ""
        }
        return (stage.isEmpty ? "" : stage + " · ") + language.text("sRGB preview", "sRGB 预览")
    }

    private func controlInk(_ selected: Bool) -> Color {
        selected && opaqueControls ? Color(uiColor: .systemBackground) : .studioInk
    }

    private func controlFill(_ selected: Bool) -> Color {
        guard selected else { return .clear }
        return opaqueControls ? .studioInk : .white.opacity(0.86)
    }

    private var histogramButton: some View {
        iconButton("chart.bar.xaxis", language.text("Histogram", "直方图"), "histogram.toggle") {
            model.showsHistogram.toggle()
        }
        .foregroundStyle(controlInk(model.showsHistogram))
        .background(controlFill(model.showsHistogram), in: .rect(cornerRadius: 14))
        .accessibilityAddTraits(model.showsHistogram ? .isSelected : [])
    }

    private var comparisonBar: some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 2) {
                if model.mode == .looks, let id = model.selectedPresetID,
                   let preset = model.galleryPresets.first(where: { $0.id == id }) {
                    Text(preset.galleryName(language))
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                        .accessibilityIdentifier("look.activeName")
                    frameStatus.font(.caption).lineLimit(1)
                } else {
                    frameStatus.font(.subheadline.weight(.medium)).lineLimit(2)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityShowsLargeContentViewer()
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.mode == .adjust {
                iconButton("arrow.uturn.backward", language.text("Undo", "撤销"), "editor.undo") {
                    Task { await model.stepBack() }
                }.disabled(!model.canUndoStep)
                iconButton("arrow.uturn.forward", language.text("Redo", "重做"), "editor.redo") {
                    Task { await model.stepForward() }
                }.disabled(!model.canRedoStep)
                Divider().frame(height: 24).padding(.horizontal, 4)
            }
            histogramButton
            if model.mode == .looks {
                comparisonButton(language.text("Browse", "风格库"), symbol: "square.grid.2x2",
                                 selected: false, id: "look.browse") { presentation = .looks }
            }
            if canRestoreLook && model.presetDraft == nil {
                restoreButton
            }
            comparisonButton(pin == nil ? language.text("Pin A", "固定 A") : language.text("Unpin", "取消固定"),
                             symbol: pin == nil ? "pin" : "pin.fill", selected: pin != nil,
                             id: "compare.pin", action: togglePin)
                .disabled(pin == nil && !canPin)
                .accessibilityHint(language.text("Keep this preview on the left as you edit the right side.",
                                                 "左侧固定这张预览，右侧继续调整。"))
            comparisonButton(language.text("Split", "分屏"), symbol: "rectangle.split.2x1",
                             selected: comparing, id: "compare.split", action: toggleComparison)
                .accessibilityHint(language.text("Drag the divider. Tap again to close.", "拖动分界线，轻点对比退出。"))
        }
        .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 5)
    }

    private var restoreButton: some View {
        comparisonButton(language.text("Use A", "用 A"), symbol: "arrow.uturn.backward",
                         selected: false, id: "compare.restore", action: restorePinnedLook)
            .disabled(!canPin)
            .accessibilityHint(language.text("Restore A as a preview without saving.", "恢复为预览，不写入历史。"))
    }

    private func toggleComparison() {
        model.comparison = .result
        comparing.toggle()
    }

    private var frameStatus: some View {
        let draft = model.displayedComparison == .result && !comparing && model.hasUnappliedEdits
        return Text(textSize.isAccessibilitySize && draft ? language.text("Draft", "草稿") : frameLabel)
            .accessibilityLabel(frameLabel)
            .foregroundStyle(frameLabel == language.text("Applied", "已应用") ? Color.studioDetail : Color.studioInk)
            .accessibilityIdentifier("editor.frame-status")
    }

    private func comparisonButton(_ title: String, symbol: String, selected: Bool, id: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 17, weight: selected ? .semibold : .regular))
                if !textSize.isAccessibilitySize {
                    Text(title).font(.caption.weight(selected ? .semibold : .medium)).fixedSize()
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .padding(.horizontal, 4)
            .frame(minWidth: 46, minHeight: 46)
            .foregroundStyle(controlInk(selected))
            .background(controlFill(selected), in: .rect(cornerRadius: 14))
            .overlay { if selected {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Color.studioInk.opacity(0.14), lineWidth: 0.8)
            } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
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
            LooksPanel(model: model, language: language, maximumHeight: maxHeight,
                       splitPinned: comparing && pin != nil, restore: restoreAction,
                       canRestore: canPin)
        case .adjust:
            AdjustPanel(model: model, language: language, maximumHeight: maxHeight, showToolbox: $showToolbox)
        case .chat:
            ChatPanel(model: model, language: language, configuration: configuration,
                      maximumHeight: textSize.isAccessibilitySize || typing ? nil : maxHeight,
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
                    } else if !selected {
                        request(.mode(mode))
                    }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            modeIcon(mode)
                            Text(mode.title(language)).fixedSize()
                        }
                        VStack(spacing: 3) {
                            modeIcon(mode).font(.system(size: 20, weight: .medium))
                            Text(mode.title(language))
                                .font((textSize.isAccessibilitySize ? Font.caption : .footnote)
                                      .weight(selected ? .semibold : .regular))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .padding(.horizontal, 5)
                        }
                    }
                    .font(.body.weight(selected ? .semibold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(controlInk(selected))
                    .background(controlFill(selected), in: Capsule())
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
    }
}
