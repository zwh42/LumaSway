import SwiftUI

extension CompositionGuide {
    var symbol: String {
        switch self {
        case .automatic: "wand.and.stars"
        case .center: "plus.viewfinder"
        case .thirds: "grid"
        case .golden: "rectangle.split.3x3"
        case .triangle: "arrow.down.right"
        case .reversedTriangle: "arrow.down.left"
        case .hidden: "eye.slash"
        }
    }
}

/// One transform for both previews. Zoom is relative to fit, independent of the render pyramid.
struct CanvasViewport {
    static let zoomRange: ClosedRange<CGFloat> = 1...6
    let bounds: CGSize
    let image: CGSize
    let scale: CGFloat
    let pan: CGSize
    let frame: CGRect

    init(bounds: CGSize, image: CGSize, scale: CGFloat, pan: CGSize = .zero) {
        self.bounds = bounds
        self.image = image
        self.scale = min(max(scale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let fit = min(bounds.width / max(1, image.width), bounds.height / max(1, image.height))
        let w = image.width * fit * self.scale
        let h = image.height * fit * self.scale
        let dx = max(0, (w - bounds.width) / 2)
        let dy = max(0, (h - bounds.height) / 2)
        self.pan = CGSize(width: min(dx, max(-dx, pan.width)), height: min(dy, max(-dy, pan.height)))
        self.frame = CGRect(x: (bounds.width - w) / 2 + self.pan.width,
                            y: (bounds.height - h) / 2 + self.pan.height, width: w, height: h)
    }

    var visible: CGRect { frame.intersection(CGRect(origin: .zero, size: bounds)) }

    func panned(by translation: CGSize) -> Self {
        Self(bounds: bounds, image: image, scale: scale,
             pan: CGSize(width: pan.width + translation.width, height: pan.height + translation.height))
    }

    func zoomed(to newScale: CGFloat, at anchor: CGPoint) -> Self {
        let target = min(max(newScale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let ratio = target / scale
        let x = anchor.x - bounds.width / 2
        let y = anchor.y - bounds.height / 2
        return Self(bounds: bounds, image: image, scale: target,
                    pan: CGSize(width: x + (pan.width - x) * ratio, height: y + (pan.height - y) * ratio))
    }

    /// Keep the handle inside the visible image even while inspecting its far edges.
    func divider(at fraction: CGFloat) -> CGFloat {
        visible.minX + fraction * visible.width
    }

    func fraction(at x: CGFloat) -> CGFloat {
        min(0.95, max(0.05, (x - visible.minX) / max(1, visible.width)))
    }
}

public struct CanvasView: View {
    @Bindable var vm: EditorViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let canvas: CanvasFrameStore
    @State private var comparison: (request: ComparisonRequest, image: CGImage)?
    @State private var guide: CompositionGuide = .hidden
    @State private var showingProof = false
    @State private var showingEDR = false
    @State private var proofFrame: (request: SoftProofRequest, image: CGImage)?

    @State private var pointFrame: (request: ComparisonRequest, image: CGImage)?

    private var pointRequest: ComparisonRequest? {
        guard vm.pointColorSlot != nil, vm.canAdjust, let project = vm.inspect else { return nil }
        return ComparisonRequest(project: project.projectPath, geometry: vm.draftRecipe.pointSamplingRecipe)
    }

    private var canvasImage: CGImage? {
        if vm.peekingOriginal { return canvas.originalImage }
        guard let request = pointRequest else { return canvas.renderedImage }
        return pointFrame?.request == request ? pointFrame?.image : nil
    }

    private var proofRequest: SoftProofRequest? {
        guard vm.proofSettings.enabled, !vm.showSplitCompare, vm.pointColorSlot == nil, !vm.peekingOriginal,
              let image = canvas.renderedImage else { return nil }
        return SoftProofRequest(image: image, settings: vm.proofSettings)
    }

    private var proofImage: CGImage? {
        guard let request = proofRequest, let proofFrame, proofFrame.request == request else { return nil }
        return proofFrame.image
    }
    @State private var pan = CGSize.zero
    @GestureState private var dragging: DragGesture.Value?
    @GestureState private var pinching: MagnifyGesture.Value?
    @GestureState private var holding = false
    @State private var temporaryPeek = false

    private struct ComparisonRequest: Equatable {
        let project: String
        let geometry: EditRecipe
    }

    private var comparisonRequest: ComparisonRequest? {
        guard vm.pointColorSlot == nil, vm.showSplitCompare, let project = vm.inspect else { return nil }
        guard vm.comparisonPin == nil else { return nil }
        let geometry = canvas.renderedRecipe.comparisonGeometry
        guard geometry != .neutral else { return nil }
        return ComparisonRequest(project: project.projectPath, geometry: geometry)
    }

    private var comparisonImage: CGImage? {
        guard vm.pointColorSlot == nil, vm.showSplitCompare, !vm.peekingOriginal else { return nil }
        if let pin = vm.comparisonPin {
            guard let path = vm.inspect?.projectPath, pin.matches(path: path, recipe: canvas.renderedRecipe) else { return nil }
            return pin.image
        }
        guard let request = comparisonRequest else { return canvas.originalImage }
        return comparison?.request == request ? comparison?.image : nil
    }

    private var zh: Bool { vm.language == .zhCN }
    private var editLabel: String {
        if pointRequest != nil { return zh ? "点颜色 · HSL 后取样" : "Point color · After HSL" }
        if proofImage != nil { return zh ? "软打样" : "Soft proof" }
        return vm.activeTurnId == nil ? (zh ? "当前编辑" : "Current edit") : (zh ? "候选预览" : "Proposal")
    }

    public init(vm: EditorViewModel) {
        self.vm = vm
        self.canvas = vm.canvas
    }

    public var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < (zh ? 622 : 700)
            let inset: CGFloat = compact ? 12 : 18
            let footer: CGFloat = compact ? 74 : 56
            let bounds = CGSize(width: max(1, proxy.size.width - 2 * inset),
                                height: max(1, proxy.size.height - footer - inset))
            let image = canvasImage
            let pixels = CGSize(width: image?.width ?? 1, height: image?.height ?? 1)
            let layout = CanvasViewport(bounds: bounds, image: pixels, scale: vm.zoomScale, pan: pan)

            VStack(spacing: 0) {
                if let url = canvas.originalFile, let project = vm.inspect {
                    CaptureInfoStage(url: url, language: vm.language,
                                     recipe: vm.peekingOriginal ? .neutral : canvas.renderedRecipe,
                                     sourceSize: project.previewSourceSize(scrub: !vm.peekingOriginal && !canvas.isHiRes)) { point in
                        if let image {
                            stage(image, layout: layout, focus: point)
                        } else {
                            ProgressView().controlSize(.small)
                                .frame(width: bounds.width, height: bounds.height)
                        }
                    }
                } else if let image {
                    stage(image, layout: layout, focus: nil)
                } else {
                    ProgressView().controlSize(.small)
                        .frame(width: bounds.width, height: bounds.height)
                }
                if compact {
                    VStack(spacing: 4) {
                        controls(layout, slider: false)
                        HStack { status; Spacer(); dimensions }
                    }
                    .frame(height: footer)
                } else {
                    HStack(spacing: 8) {
                        status.frame(maxWidth: .infinity, alignment: .leading)
                        controls(layout, slider: proxy.size.width >= (zh ? 730 : 808))
                        dimensions.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(height: footer)
                }
            }
            .padding(.top, inset)
            .padding(.horizontal, inset)
        }
        .background(Color(white: colorScheme == .dark ? 0.075 : 0.895))
        .onChange(of: vm.inspect?.projectPath) { _, _ in
            pan = .zero
            vm.splitPosition = 0.5
        }
        .onChange(of: vm.zoomScale) { _, scale in
            if scale == 1 { pan = .zero }
        }
        .onChange(of: holding) { _, held in
            if held && !vm.peekingOriginal {
                temporaryPeek = true
                vm.peekingOriginal = true
            } else if !held {
                finishPeek()
            }
        }
        .onDisappear { finishPeek() }
        .onChange(of: vm.probeTool) { _, tool in
            if tool != .off { vm.proofSettings.enabled = false }
        }
        .onChange(of: vm.pointColorSlot != nil || vm.showSplitCompare || vm.proofSettings.enabled) { _, exclusive in
            if exclusive { vm.probeTool = .off; vm.probeHint = nil }
        }
        .task(id: pointRequest) {
            pointFrame = nil
            guard let request = pointRequest else { return }
            let image = await vm.comparisonPreview(geometry: request.geometry)
            guard !Task.isCancelled, request == pointRequest else { return }
            if let image {
                pointFrame = (request, image)
            } else {
                vm.pointColorSlot = nil
                vm.errorMessage = zh ? "无法生成点颜色取样预览。" : "Couldn’t render the point color sample preview."
            }
        }
        .sheet(isPresented: $showingEDR) { EDRInspectionSheet(vm: vm) }
        .task(id: proofRequest) {
            proofFrame = nil
            guard let request = proofRequest else { return }
            let frame = await SoftProofRenderer.shared.render(request)
            guard !Task.isCancelled, request == proofRequest else { return }
            if let frame {
                proofFrame = (request, frame)
            } else {
                vm.proofSettings.enabled = false
                showingProof = false
                vm.errorMessage = zh ? "无法使用当前配置进行软打样。请更换 ICC 或关闭色域警告。"
                                     : "Soft proof failed. Choose another profile or turn off the gamut warning."
            }
        }
        .task(id: comparisonRequest) {
            comparison = nil
            guard let request = comparisonRequest else { return }
            let image = await vm.comparisonPreview(geometry: request.geometry)
            guard !Task.isCancelled, request == comparisonRequest else { return }
            if let image {
                comparison = (request, image)
            } else {
                vm.showSplitCompare = false
                vm.errorMessage = zh ? "无法生成同构图的原片预览。" : "Couldn’t render the original with this framing."
            }
        }
    }

    private func finishPeek() {
        if temporaryPeek {
            vm.peekingOriginal = false
            temporaryPeek = false
        }
    }

    private func stage(_ image: CGImage, layout: CanvasViewport, focus: CGPoint?) -> some View {
        let original = comparisonImage
        let split = original != nil
        let view = transformed(layout, split: split, drag: dragging, pinch: pinching)
        let rect = view.frame
        let position = dividerPosition(layout, split: split, drag: dragging)
        let x = view.divider(at: position)

        return ZStack {
            Image(decorative: proofImage ?? image, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: rect.width, height: rect.height)
                .overlay(alignment: .leading) {
                    if let original {
                        Image(decorative: original, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: rect.width, height: rect.height)
                            .frame(width: max(0, x - rect.minX), alignment: .leading)
                            .clipped()
                    }
                }
                .overlay {
                    if let focus { CameraFocusMark(point: focus) }
                }
                .position(x: rect.midX, y: rect.midY)

            if guide != .hidden { guideOverlay(in: rect) }
            if split {
                splitHandle(at: x, within: view.visible)
                if view.visible.height > 110 {
                    let left = x - view.visible.minX, right = view.visible.maxX - x
                    if left > 54 {
                        splitLabel(left: true, width: left - 18)
                            .position(x: view.visible.minX + left / 2, y: view.visible.minY + 23)
                    }
                    if right > 54 {
                        splitLabel(left: false, width: right - 18)
                            .position(x: view.visible.maxX - right / 2, y: view.visible.minY + 23)
                    }
                }
            }
        }
        .frame(width: view.bounds.width, height: view.bounds.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3)
            .updating($dragging) { event, state, _ in state = event }
            .onEnded { event in
                guard !holding else { return }
                vm.splitPosition = dividerPosition(layout, split: split, drag: event)
                pan = transformed(layout, split: split, drag: event, pinch: nil).pan
            })
        .simultaneousGesture(MagnifyGesture()
            .updating($pinching) { event, state, _ in state = event }
            .onEnded { event in
                setView(transformed(layout, split: split, drag: nil, pinch: event))
            })
        .simultaneousGesture(SpatialTapGesture().onEnded { event in
            guard let slot = vm.pointColorSlot, !vm.peekingOriginal,
                  let request = pointRequest, request == pointFrame?.request,
                  let sample = view.pointColor(at: event.location, in: image) else { return }
            vm.acceptPointColor(sample, slot: slot)
        })
        .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { event in
            guard layout.visible.contains(event.location) else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                setView(layout.zoomed(to: layout.scale > 1 ? 1 : 2, at: event.location))
            }
        })
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.3, maximumDistance: 3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($holding) { event, state, _ in
                if case .second(true, _) = event { state = true }
            })
        .overlay {
            if let project = vm.inspect, !vm.peekingOriginal, vm.pointColorSlot == nil, !split, !vm.proofSettings.enabled {
                CanvasProbeOverlay(vm: vm, frame: rect, project: project).id(project.projectPath)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(vm.peekingOriginal ? vm.strings.holdOriginal : split ? vm.strings.compareSplit : editLabel)
        .accessibilityHint(zh ? "双击缩放，拖动平移，按住查看原片。" : "Double-click to zoom, drag to pan, hold to see the original.")
        .accessibilityAction(named: Text(zh ? "向左平移" : "Pan left")) { pan = layout.panned(by: CGSize(width: 80, height: 0)).pan }
        .accessibilityAction(named: Text(zh ? "向右平移" : "Pan right")) { pan = layout.panned(by: CGSize(width: -80, height: 0)).pan }
        .accessibilityAction(named: Text(zh ? "向上平移" : "Pan up")) { pan = layout.panned(by: CGSize(width: 0, height: 80)).pan }
        .accessibilityAction(named: Text(zh ? "向下平移" : "Pan down")) { pan = layout.panned(by: CGSize(width: 0, height: -80)).pan }
    }

    private func movesDivider(_ layout: CanvasViewport, split: Bool, start: CGPoint) -> Bool {
        split && (layout.scale == 1 || abs(start.x - layout.divider(at: vm.splitPosition)) <= 18)
    }

    private func dividerPosition(_ layout: CanvasViewport, split: Bool, drag: DragGesture.Value?) -> CGFloat {
        guard let drag, movesDivider(layout, split: split, start: drag.startLocation) else { return vm.splitPosition }
        return layout.fraction(at: drag.location.x)
    }

    private func transformed(_ layout: CanvasViewport, split: Bool, drag: DragGesture.Value?,
                             pinch: MagnifyGesture.Value?) -> CanvasViewport {
        if let pinch {
            let point = CGPoint(x: pinch.startAnchor.x * layout.bounds.width, y: pinch.startAnchor.y * layout.bounds.height)
            return layout.zoomed(to: layout.scale * pinch.magnification, at: point)
        }
        if let drag, !holding, !movesDivider(layout, split: split, start: drag.startLocation) {
            return layout.panned(by: drag.translation)
        }
        return layout
    }

    private func setView(_ layout: CanvasViewport) {
        pan = layout.pan
        vm.zoomScale = layout.scale
    }

    private func guideOverlay(in rect: CGRect) -> some View {
        Canvas { context, _ in
            let geometry = guide.geometry(for: rect.width / max(1, rect.height))
            func point(_ unit: CGPoint) -> CGPoint {
                CGPoint(x: rect.minX + unit.x * rect.width, y: rect.minY + unit.y * rect.height)
            }
            var path = Path()
            for (a, b) in geometry.lines {
                path.move(to: point(a))
                path.addLine(to: point(b))
            }
            context.stroke(path, with: .color(.black.opacity(0.5)), lineWidth: 1.7)
            context.stroke(path, with: .color(.white.opacity(0.9)), lineWidth: 0.8)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var alignedBefore: String { zh ? "调色前 · 同构图" : "Before · aligned" }

    private func splitLabel(left: Bool, width: CGFloat) -> some View {
        let letter = left ? "A" : "B"
        let look = left ? vm.comparisonPin?.look : vm.renderedLook
        let fallback = left ? (zh ? "固定" : "Pinned") : (zh ? "当前" : "Current")
        let pinned = vm.comparisonPin != nil
        return ViewThatFits(in: .horizontal) {
            if pinned {
                comparisonLabel("\(letter) · \(look?.badge ?? fallback)")
                if let look { comparisonLabel("\(letter)  \(look.amount)") }
                comparisonLabel(letter)
            } else {
                comparisonLabel(left ? alignedBefore : editLabel)
            }
            Color.clear.frame(width: 0, height: 0)
        }
        .frame(width: width, alignment: left ? .leading : .trailing)
    }

    private func comparisonLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.black.opacity(0.66), in: Capsule())
            .fixedSize().allowsHitTesting(false).accessibilityHidden(true)
    }

    private var dividerLabel: String {
        guard let pin = vm.comparisonPin else { return alignedBefore }
        let a = pin.look?.description ?? (zh ? "固定" : "Pinned")
        let b = vm.renderedLook?.description ?? editLabel
        return "A, \(a). B, \(b). " + (zh ? "A 占比" : "A visible")
    }

    private func splitHandle(at x: CGFloat, within visible: CGRect) -> some View {
        Rectangle()
            .fill(.white)
            .frame(width: 1.5, height: visible.height)
            .overlay {
                Image(systemName: "chevron.left.chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.black.opacity(0.72), in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 1))
            }
            .shadow(color: .black.opacity(0.45), radius: 2)
            .position(x: x, y: visible.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(dividerLabel)
            .accessibilityValue("\(Int((vm.splitPosition * 100).rounded()))%")
            .accessibilityAdjustableAction { direction in
                vm.splitPosition = min(0.95, max(0.05, vm.splitPosition + (direction == .increment ? 0.05 : -0.05)))
            }
    }

    private var status: some View {
        let split = vm.pointColorSlot == nil && vm.showSplitCompare && !vm.peekingOriginal
        let left = vm.comparisonPin == nil ? (zh ? "调色前" : "Before") : "A"
        let label = vm.peekingOriginal ? vm.strings.holdOriginal : split ? "\(left)  |  \(editLabel)" : editLabel
        return HStack(spacing: 6) {
            if (split && comparisonImage == nil) || (proofRequest != nil && proofImage == nil) {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: vm.peekingOriginal ? "eye.fill" : split ? "rectangle.split.2x1" : "photo")
                    .accessibilityHidden(true)
            }
            if vm.activeTurnId == nil && vm.canRestorePinnedLook {
                Button(zh ? "用 A" : "Use A") { vm.restorePinnedLook() }
                    .controlSize(.small)
                    .help(zh ? "取回 A 的风格和强度，仅作预览" : "Restore A’s look and strength as a preview")
            } else {
                Text(label).lineLimit(1).minimumScaleFactor(0.9)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(vm.peekingOriginal || vm.activeTurnId != nil ? StudioStyle.tint : Color.primary.opacity(0.70))
    }

    @ViewBuilder private var dimensions: some View {
        if let project = vm.inspect {
            let recipe = vm.peekingOriginal ? EditRecipe.neutral : vm.draftRecipe
            let frame = recipe.geometryCrop.frame(in: project.pixelSize(after: recipe.geometryRotate90))
            let size = recipe.framing.layout(CGSize(width: max(1, frame.width.rounded()), height: max(1, frame.height.rounded()))).canvas
            let width = Int(size.width), height = Int(size.height)
            Text(verbatim: "\(width) × \(height) px")
                .font(.system(size: 11).monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(.primary.opacity(0.70))
                .help(String(format: "Rev %llu · %.1f ms", project.currentRevision, canvas.lastRenderMs))
        }
    }

    private func controls(_ layout: CanvasViewport, slider: Bool) -> some View {
        let center = CGPoint(x: layout.bounds.width / 2, y: layout.bounds.height / 2)
        let fit = zh ? "适配" : "Fit"
        let scale = transformed(layout, split: false, drag: nil, pinch: pinching).scale
        let zoomTitle = scale == 1 ? fit : String(format: "%.2f×", scale)
        let zoomHint = zh ? "相对适配大小的倍率，点击恢复适配" : "Zoom relative to fit. Click to fit the photo."
        return HStack(spacing: 3) {
            tool("crop", title: vm.strings.cropPhoto) { vm.startCropping() }
                .disabled(vm.inspect?.readOnly != false || vm.activeTurnId != nil || vm.peekingOriginal)
            guideMenu
            tool("printer", title: zh ? "软打样" : "Soft proof", active: proofRequest != nil) {
                showingProof.toggle()
            }
            .disabled(vm.showSplitCompare)
            .popover(isPresented: $showingProof) {
                SoftProofControls(settings: $vm.proofSettings, zh: zh,
                                  canInspect: vm.activeTurnId == nil && !vm.isExporting && vm.hasProject,
                                  inspectEDR: {
                    showingProof = false
                    showingEDR = true
                }) { message in
                    showingProof = false
                    vm.errorMessage = message
                }
            }
            separator
            tool(vm.comparisonPin == nil ? "pin" : "pin.fill", title: vm.pinTitle + "   A",
                 active: vm.comparisonPin != nil) {
                vm.toggleComparisonPin()
            }
            .accessibilityIdentifier("compare.pin")
            .disabled(vm.comparisonPin == nil && !vm.canPinPreview)
            tool("rectangle.split.2x1", title: vm.strings.compareSplit, active: vm.showSplitCompare && !vm.peekingOriginal) {
                vm.showSplitCompare = vm.peekingOriginal || !vm.showSplitCompare
                vm.peekingOriginal = false
            }
            separator
            tool("minus", title: zh ? "缩小" : "Zoom out") {
                setView(layout.zoomed(to: layout.scale - 0.25, at: center))
            }.disabled(layout.scale <= 1)
            if slider {
                Slider(value: Binding(get: { scale }, set: { setView(layout.zoomed(to: $0, at: center)) }),
                       in: CanvasViewport.zoomRange)
                    .controlSize(.small)
                    .frame(width: 76)
                    .accessibilityLabel(zh ? "相对适配倍率" : "Zoom relative to fit")
            }
            tool("plus", title: zh ? "放大" : "Zoom in") {
                setView(layout.zoomed(to: layout.scale + 0.25, at: center))
            }.disabled(layout.scale >= CanvasViewport.zoomRange.upperBound)
            Button { setView(layout.zoomed(to: 1, at: center)) } label: {
                HStack(spacing: 4) {
                    if scale == 1 { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    Text(zoomTitle)
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .frame(width: 48, height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(zoomHint)
            .accessibilityValue(zoomTitle)
            .help(zoomHint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .liquidGlassCapsule()
        .disabled(canvas.renderedImage == nil)
    }

    private var separator: some View {
        Divider().frame(height: 15).padding(.horizontal, 3)
    }

    private var guideMenu: some View {
        let label = zh ? "构图辅助线" : "Composition guides"
        return Menu {
            Picker(label, selection: $guide) {
                ForEach(CompositionGuide.allCases, id: \.self) { option in
                    Label(option.label(vm.language), systemImage: option.symbol).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            toolGlyph("grid", active: guide != .hidden)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .accessibilityLabel(label)
        .accessibilityValue(guide.label(vm.language))
        .help("\(label) · \(guide.label(vm.language))")
    }

    private func tool(_ symbol: String, title: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolGlyph(symbol, active: active) }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(title)
    }

    private func toolGlyph(_ symbol: String, active: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? StudioStyle.onTint : Color.primary.opacity(0.84))
            .frame(width: 28, height: 28)
            .background(active ? StudioStyle.tint : Color.clear, in: Circle())
            .contentShape(Rectangle())
    }
}
