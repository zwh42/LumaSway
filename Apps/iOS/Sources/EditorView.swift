import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @Bindable var model: EditorModel
    let language: AppLanguage
    let configuration: ProviderConfiguration
    let onSettings: () -> Void
    let onClose: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var presentation: Presentation?
    @State private var showLutImporter = false
    @State private var adjustSpecialty: AdjustPanel.Specialty?
    @FocusState private var typing: Bool

    enum Presentation: String, Identifiable {
        case history, export
        var id: Self { self }
    }

    var body: some View {
        GeometryReader { proxy in
            let request = model.previewRequest
            VStack(spacing: 0) {
                if !isAccessibleComposition { toolbar }
                PhotoCanvas(image: model.displayFrame.image, label: frameLabel, language: language,
                            adjustment: canvasAdjustment, onOriginalChanged: { model.isHoldingOriginal = $0 },
                            onScrubbingChanged: { model.interactive = $0 })
                    .frame(height: accessibleCanvasHeight(in: proxy.size.height))
                    .frame(maxWidth: .infinity, maxHeight: textSize.isAccessibilitySize ? nil : .infinity)
                    .clipped()
                    .accessibilityHidden(isAccessibleComposition)
                    .padding(.horizontal, 12)
                if !isAccessibleComposition { comparisonBar }
                if model.showsHistogram, let stats = model.displayFrame.stats, !typing {
                    HistogramView(stats: stats, language: language).padding(.horizontal, 12).padding(.bottom, 8)
                }
                Divider()
                tools(maxHeight: toolHeight(in: proxy.size.height))
                Divider()
                modeBar
            }
            .task(id: request) { await model.render(request) }
        }
        .background(Color.filmCanvas)
        .task(priority: .utility) { await model.prepareEditHistory() }
        .onDisappear { model.stopInteractivePreview() }
        .onChange(of: model.mode) { _, _ in adjustSpecialty = nil }
        .sheet(item: $presentation) { sheet in
            switch sheet {
            case .history: HistoryView(model: model, language: language)
            case .export: ExportView(model: model, language: language)
            }
        }
        .fileImporter(isPresented: $showLutImporter,
                      allowedContentTypes: [UTType(filenameExtension: "cube") ?? .plainText]) { result in
            switch result {
            case .success(let url): Task { await model.importLUT(url) }
            case .failure(let error): model.errorMessage = error.localizedDescription
            }
        }
        .alert(language.text("Edit unavailable", "暂时无法编辑"), isPresented: errorBinding) {
            Button(language.text("OK", "好"), role: .cancel) { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private var isAccessibleComposition: Bool {
        textSize.isAccessibilitySize && model.mode == .chat && typing
    }

    private func accessibleCanvasHeight(in height: CGFloat) -> CGFloat? {
        guard textSize.isAccessibilitySize else { return nil }
        return isAccessibleComposition ? 0 : min(132, height * 0.20)
    }

    private func toolHeight(in height: CGFloat) -> CGFloat {
        if textSize.isAccessibilitySize { return height }
        if model.mode == .adjust && model.activeControl?.kind == "curvePoints" {
            return max(194, min(340, height * 0.52))
        }
        return max(112, min(255, height * 0.36))
    }

    private var title: String {
        model.project.name == "rainy-street" ? language.text("After the rain", "雨后街角") : model.project.name
    }

    private var sourceLabel: String {
        if model.embeddedPreview { return language.text("Embedded preview", "内嵌预览") }
        if model.isRaw { return "RAW" }
        if model.info.classification == "unverified" { return language.text("Unverified input", "未验证输入") }
        let ext = URL(fileURLWithPath: model.info.originalPath).pathExtension.uppercased()
        return ext == "JPG" ? "JPEG" : ext
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            iconButton("chevron.left", language.text("Projects", "项目"), "editor.back") { onClose() }
                .disabled(model.busy)
            Spacer(minLength: 5)
            VStack(spacing: 2) {
                Text(title).font(.headline).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text(sourceLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityIdentifier("editor.source")
            }
            Spacer(minLength: 5)
            iconButton("clock.arrow.circlepath", language.text("Edit history", "编辑历史"), "editor.history") {
                typing = false
                presentation = .history
            }
            iconButton("square.and.arrow.up", language.text("Export", "导出"), "editor.export") {
                typing = false
                presentation = .export
            }
            .foregroundStyle(Color.filmAccent)
            .disabled(model.busy)
        }
        .padding(.horizontal, 7)
        .frame(minHeight: 54)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func iconButton(_ symbol: String, _ label: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).frame(width: 44, height: 44)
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
                    HStack(spacing: 4) {
                        frameStatus
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        histogramButton
                    }
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) { comparisonButtons }
                    }
                    .accessibilityIdentifier("compare.choices")
                }
            } else {
                HStack(spacing: 0) {
                    frameStatus.layoutPriority(1)
                    Spacer(minLength: 4)
                    comparisonButtons
                    histogramButton
                }
            }
        }
        .padding(.leading, 14).padding(.trailing, 4)
    }

    private var frameStatus: some View {
        Text(frameLabel).font(.caption.weight(.medium))
            .foregroundStyle(frameLabel == language.text("Applied", "已应用") ? Color.secondary : Color.filmAccent)
            .accessibilityIdentifier("editor.frame-status")
    }

    private var comparisonButtons: some View {
        ForEach(Comparison.allCases) { comparison in
            let selected = model.displayedComparison == comparison
            Button { model.comparison = comparison } label: {
                Text(compareTitle(comparison)).font(.caption)
                    .fixedSize(horizontal: textSize.isAccessibilitySize, vertical: false)
                    .underline(selected)
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .padding(.horizontal, 5).frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("compare.\(comparison.rawValue)")
        }
    }

    private var histogramButton: some View {
        iconButton("chart.bar.xaxis", language.text("RGB histogram", "RGB 直方图"), "editor.histogram") {
            typing = false
            model.showsHistogram.toggle()
        }
        .foregroundStyle(model.showsHistogram ? Color.filmAccent : Color.secondary)
        .accessibilityAddTraits(model.showsHistogram ? .isSelected : [])
    }

    private var canvasAdjustment: PhotoCanvas.Adjustment? {
        guard model.mode == .adjust, adjustSpecialty == nil, model.displayedComparison == .result,
              !model.busy, !model.info.readOnly, let control = model.activeControl, control.kind == "number",
              let lower = control.min, let upper = control.max, lower < upper else { return nil }
        return PhotoCanvas.Adjustment(id: control.id, range: lower...upper, step: control.step ?? 1,
                                      value: model.number(control)) {
            model.setNumber($0, for: control, language: language)
        }
    }

    @ViewBuilder private func tools(maxHeight: CGFloat) -> some View {
        switch model.mode {
        case .looks:
            LooksPanel(model: model, language: language, maximumHeight: maxHeight)
        case .adjust:
            AdjustPanel(model: model, language: language, maximumHeight: maxHeight,
                        importLUT: { showLutImporter = true }, specialty: $adjustSpecialty)
        case .chat:
            ChatPanel(model: model, language: language, configuration: configuration,
                      maximumHeight: textSize.isAccessibilitySize ? nil : (typing ? max(70, maxHeight - 38) : maxHeight),
                      typing: $typing,
                      onSettings: { typing = false; onSettings() })
        }
    }

    private var modeBar: some View {
        HStack(spacing: 8) {
            ForEach(EditorMode.allCases) { mode in
                let selected = mode == model.mode
                Button {
                    typing = false
                    model.mode = mode
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.icon).font(.system(size: 17, weight: .medium))
                        Text(mode.title(language)).font(.caption.weight(selected ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(selected ? Color.filmAccent : Color.secondary)
                    .background(selected ? Color.filmAccent.opacity(0.13) : .clear, in: .rect(cornerRadius: 9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("mode.\(mode.rawValue)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.filmPanel)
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
        .background(Color.filmPanel, in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("editor.histogram.data")
    }
}
