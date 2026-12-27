import SwiftUI

struct PhotoCanvas: View {
    struct Adjustment {
        let id: String
        let title: String
        let scale: ParameterScale
        let value: Double
        let readout: String
        let controls: [ControlSpec]
        let select: ((String) -> Void)?
        let update: (Double) -> Void

        func value(at start: Double, horizontalFraction: Double) -> Double {
            let span = scale.range.upperBound - scale.range.lowerBound
            let requested = start + horizontalFraction * span / 2
            return scale.bounded(requested)
        }
    }

    let image: CGImage
    let original: CGImage?
    let pinned: Bool
    let pinnedLook: ComparisonPin.Look?
    let currentLook: ComparisonPin.Look?
    let label: String
    let language: AppLanguage
    let project: ProjectInspect
    let recipe: EditRecipe
    @Binding var showsHistogram: Bool
    let isScrubFrame: Bool
    let fitForToolPicker: Bool
    let adjustment: Adjustment?
    let onOriginalChanged: (Bool) -> Void
    let onScrubbingChanged: (Bool) -> Void
    var inspectingExport = false

    private enum DragPhase {
        case waiting, ignored, comparing, adjusting(start: Double), choosing(start: Int, highlighted: Int)
    }

    @State private var split: CGFloat = 0.5
    @State private var movedDivider = false
    @State private var zoom: CGFloat = 1
    @State private var position: CGSize = .zero
    @State private var phase: DragPhase = .waiting
    @State private var cameraPoint: CGPoint?
    @GestureState private var pinch: MagnifyGesture.Value?
    @GestureState private var translation: CGSize?
    @GestureState private var holdingOriginal = false
    @AppStorage("ios.didChooseCanvasParameter") private var hasSeenGestureHint = false
    @Environment(\.dynamicTypeSize) private var textSize

    private var highlighted: Int? {
        if case .choosing(_, let index) = phase { return index }
        return nil
    }

    /// Use the recipe that produced this exact frame, including during comparison and interactive edits.
    private var displayedFocus: CGPoint? {
        guard let cameraPoint else { return nil }
        return recipe.projectedFocusPoint(cameraPoint, sourceSize: project.previewSourceSize(scrub: isScrubFrame))
    }

    private var interactiveCanvas: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let scale = fitForToolPicker ? 1 : min(5, max(1, zoom * (pinch?.magnification ?? 1)))
            let offset = fitForToolPicker ? .zero : displayOffset(scale: scale, viewport: viewport)
            let bounds = photoBounds(in: viewport, scale: scale, offset: offset)
            let divider = bounds.minX + bounds.width * split
            photo(image, viewport: viewport, scale: scale, offset: offset)
                .overlay {
                    if let original {
                        photo(original, viewport: viewport, scale: scale, offset: offset)
                            .mask(alignment: .leading) { Rectangle().frame(width: divider) }
                        dividerOverlay(bounds: bounds, x: divider)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .gesture(pinchGesture(in: viewport))
                .simultaneousGesture(drag(in: viewport, bounds: bounds))
                .simultaneousGesture(originalHold, including: !inspectingExport && original == nil ? .all : .subviews)
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in
                    let target: CGFloat = zoom == 1 ? 2 : 1
                    position = anchoredPosition(scale: target, focus: tap.location, viewport: viewport)
                    zoom = target
                })
                .overlay {
                    if let point = displayedFocus,
                       let marker = CameraFocusViewport.location(point, image: CGSize(width: image.width, height: image.height),
                                                                 viewport: viewport, scale: scale, offset: offset) {
                        Rectangle().stroke(.black, lineWidth: 3.5)
                            .overlay { Rectangle().stroke(.white, lineWidth: 1.5) }
                            .frame(width: 24, height: 24)
                            .position(marker)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let adjustment, zoom == 1, pinch == nil {
                        readout(adjustment)
                            .padding(10).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .bottom) {
                    if !hasSeenGestureHint, zoom == 1, pinch == nil, case .waiting = phase,
                       let adjustment, adjustment.controls.count > 1, !textSize.isAccessibilitySize, viewport.height > 155 {
                        Text(language.text("↕ Choose a parameter   ↔ Adjust", "上下滑选参数   左右滑调数值"))
                            .font(.caption.weight(.medium)).foregroundStyle(.primary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .photoGlass(in: Capsule()).padding(8)
                            .allowsHitTesting(false).accessibilityHidden(true)
                            .task {
                                try? await Task.sleep(for: .seconds(4))
                                if !Task.isCancelled { hasSeenGestureHint = true }
                            }
                    }
                }
        }
    }

    var body: some View {
        interactiveCanvas
        .clipShape(.rect(cornerRadius: 5))
        .onChange(of: holdingOriginal) { _, active in
            if active { endDrag() }
            onOriginalChanged(active)
        }
        .onChange(of: translation != nil) { _, active in
            if !active { endDrag() }
        }
        .onChange(of: adjustment?.id) { _, _ in endDrag() }
        .onDisappear {
            if holdingOriginal { onOriginalChanged(false) }
            endDrag()
        }
        .sensoryFeedback(trigger: highlighted) { previous, next in
            previous != nil && next != nil ? .selection : nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(canvasLabel)
        .accessibilityValue(canvasValue)
        .accessibilityAdjustableAction(adjustCanvas)
        .accessibilityAction(named: Text(language.text("Fit photo", "适合画布"))) {
            zoom = 1
            position = .zero
        }
        .accessibilityIdentifier(inspectingExport ? "export.inspection.canvas" : "editor.canvas")
        .overlay(alignment: .topTrailing) {
            if !inspectingExport && !fitForToolPicker && original == nil {
                CaptureInfoButton(project: project, language: language, cameraPoint: $cameraPoint,
                                  showsHistogram: $showsHistogram, pointVisibleInCrop: displayedFocus != nil)
                    .id(project.originalSha256)
                    .padding(8)
            }
        }
        .onChange(of: original != nil) { _, showing in
            if showing { split = 0.5; movedDivider = false }
        }
        .onChange(of: project.originalSha256) { cameraPoint = nil }
    }

    private var canvasLabel: String {
        guard original != nil else { return label }
        if pinned {
            let a = pinnedLook?.description ?? language.text("Pinned", "固定")
            let b = currentLook?.description ?? language.text("Current", "当前")
            return "A, \(a). B, \(b)"
        }
        return language.text("Before grading, same framing. Current edit.", "调色前，同构图。当前编辑。")
    }

    private var canvasValue: String {
        guard original != nil else { return Double(zoom).formatted(.percent.precision(.fractionLength(0))) }
        let percentage = Int((split * 100).rounded())
        if pinned { return "A \(percentage)%" }
        return language.text("Before \(percentage)%", "调色前 \(percentage)%")
    }

    private func adjustCanvas(_ direction: AccessibilityAdjustmentDirection) {
        if original != nil {
            split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
            movedDivider = true
            return
        }
        switch direction {
        case .increment: zoom = min(5, zoom + 0.5)
        case .decrement: zoom = max(1, zoom - 0.5)
        @unknown default: return
        }
        if zoom == 1 { position = .zero }
    }

    private func photo(_ frame: CGImage, viewport: CGSize, scale: CGFloat, offset: CGSize) -> some View {
        Image(decorative: frame, scale: 1, orientation: .up)
            .resizable().scaledToFit()
            .frame(width: viewport.width, height: viewport.height)
            .scaleEffect(scale)
            .offset(x: offset.width, y: offset.height)
            .frame(width: viewport.width, height: viewport.height)
    }

    private func photoBounds(in viewport: CGSize, scale: CGFloat, offset: CGSize) -> CGRect {
        let factor = min(viewport.width / CGFloat(image.width), viewport.height / CGFloat(image.height)) * scale
        let width = CGFloat(image.width) * factor
        let height = CGFloat(image.height) * factor
        let rect = CGRect(x: (viewport.width - width) / 2 + offset.width,
                          y: (viewport.height - height) / 2 + offset.height, width: width, height: height)
        let visible = rect.intersection(CGRect(origin: .zero, size: viewport))
        return visible.isNull ? .zero : visible
    }

    private func dividerOverlay(bounds: CGRect, x: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 2, height: bounds.height)
                .shadow(color: .black, radius: 1).position(x: x, y: bounds.midY)
            Image(systemName: "arrow.left.and.right").font(.system(size: 15, weight: .bold))
                .foregroundStyle(.black).frame(width: 36, height: 36)
                .background(.white, in: Circle()).shadow(radius: 3)
                .position(x: min(bounds.maxX - 16, max(bounds.minX + 16, x)), y: bounds.midY)
            if bounds.height > 100 {
                HStack(spacing: 0) {
                    splitTag(left: true, room: split * bounds.width)
                    Spacer(minLength: 0)
                    splitTag(left: false, room: (1 - split) * bounds.width)
                }
                .frame(width: max(0, bounds.width - 16))
                .position(x: bounds.midX, y: bounds.minY + 21)
            }
            if !movedDivider, bounds.height > 170, bounds.width > 180 {
                comparisonTag(language.text("↔ Drag to compare", "↔ 左右滑动对比"))
                    .position(x: bounds.midX, y: bounds.maxY - 22)
            }
        }
    }

    @ViewBuilder private func splitTag(left: Bool, room: CGFloat) -> some View {
        if room >= 50 {
            let side = left ? "A" : "B"
            let look = left ? pinnedLook : currentLook
            let fallback = left ? language.text("Pinned", "固定") : language.text("Current", "当前")
            let aligned = left ? language.text("Before · aligned", "调色前 · 同构图") : language.text("Edited", "修改后")
            ViewThatFits(in: .horizontal) {
                comparisonTag(pinned ? "\(side) · \(look?.badge ?? fallback)" : aligned)
                if pinned, let look { comparisonTag("\(side)  \(look.amount)") }
                if pinned { comparisonTag(side) }
                Color.clear.frame(width: 0, height: 0)
            }
            .frame(width: room - 12, alignment: left ? .leading : .trailing)
        }
    }

    private func comparisonTag(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.black.opacity(0.65), in: Capsule()).fixedSize()
    }

    @ViewBuilder private func readout(_ adjustment: Adjustment) -> some View {
        switch phase {
        case .adjusting:
            HStack(spacing: 8) {
                Text(adjustment.title)
                Text(adjustment.readout).monospacedDigit().foregroundStyle(Color.studioInk)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .photoGlass(in: Capsule())
        case .choosing(_, let index) where adjustment.controls.indices.contains(index):
            let neighbors = max(0, index - 1)...min(index + 1, adjustment.controls.count - 1)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(neighbors, id: \.self) { row in
                    let selected = row == index
                    HStack(spacing: 7) {
                        Image(systemName: selected ? "circle.fill" : "circle").font(.system(size: 6))
                        Text(adjustment.controls[row].label.text(for: language))
                            .font(selected ? .subheadline.bold() : .caption)
                    }
                    .foregroundStyle(selected ? Color.primary : .secondary)
                }
            }
            .padding(10)
            .photoGlass(in: .rect(cornerRadius: 11))
        default: EmptyView()
        }
    }

    private var originalHold: some Gesture {
        LongPressGesture(minimumDuration: 0.28, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($holdingOriginal) { phase, state, _ in
                if case .second(true, _) = phase { state = true }
            }
    }

    private func pinchGesture(in viewport: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value }
            .onChanged { _ in
                endDrag()
                if translation != nil { phase = .ignored }
            }
            .onEnded { value in
                let scale = min(5, max(1, zoom * value.magnification))
                position = anchoredPosition(scale: scale, focus: value.startLocation, viewport: viewport)
                zoom = scale
            }
    }

    private func drag(in viewport: CGSize, bounds: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($translation) { value, state, _ in state = value.translation }
            .onChanged { value in
                if original != nil, pinch == nil, bounds.width > 0 {
                    if case .waiting = phase {
                        let handle = bounds.minX + bounds.width * split
                        if zoom == 1 || abs(value.startLocation.x - handle) < 28 { phase = .comparing }
                    }
                    if case .comparing = phase {
                        split = min(1, max(0, (value.location.x - bounds.minX) / bounds.width))
                        movedDivider = true
                    }
                    return
                }
                guard zoom == 1, pinch == nil, !holdingOriginal, let adjustment else { return }
                tune(value.translation, adjustment: adjustment, viewport: viewport)
            }
            .onEnded { value in
                if zoom > 1, pinch == nil, !holdingOriginal, case .waiting = phase {
                    position = limited(position: combined(position, value.translation), scale: zoom, viewport: viewport)
                } else if zoom == 1, pinch == nil, !holdingOriginal, let index = highlighted,
                          let adjustment, adjustment.controls.indices.contains(index) {
                    let selected = adjustment.controls[index].id
                    if selected != adjustment.id {
                        adjustment.select?(selected)
                        hasSeenGestureHint = true
                    }
                }
                endDrag()
            }
    }

    private func tune(_ movement: CGSize, adjustment: Adjustment, viewport: CGSize) {
        if case .waiting = phase {
            let horizontal = abs(movement.width)
            let vertical = abs(movement.height)
            if horizontal > vertical * 1.25 {
                phase = .adjusting(start: adjustment.value)
                onScrubbingChanged(true)
            } else if vertical > horizontal * 1.25, adjustment.controls.count > 1,
                      let start = adjustment.controls.firstIndex(where: { $0.id == adjustment.id }) {
                phase = .choosing(start: start, highlighted: start)
            } else {
                phase = .ignored
            }
        }
        switch phase {
        case .adjusting(let start):
            let fraction = movement.width / max(1, viewport.width)
            let value = adjustment.value(at: start, horizontalFraction: Double(fraction))
            if value != adjustment.value {
                adjustment.scale.signal(from: adjustment.value, to: value)
                adjustment.update(value)
            }
        case .choosing(let start, let previous):
            let stride = min(56, max(32, viewport.height / 6))
            let offset = Int((-movement.height / stride).rounded())
            let next = min(adjustment.controls.count - 1, max(0, start + offset))
            if next != previous { phase = .choosing(start: start, highlighted: next) }
        default: break
        }
    }

    private func endDrag() {
        if case .adjusting = phase { onScrubbingChanged(false) }
        phase = .waiting
    }

    private func displayOffset(scale: CGFloat, viewport: CGSize) -> CGSize {
        if let pinch {
            return anchoredPosition(scale: scale, focus: pinch.startLocation, viewport: viewport)
        }
        if zoom > 1, !holdingOriginal, case .waiting = phase, let translation {
            return limited(position: combined(position, translation), scale: scale, viewport: viewport)
        }
        return limited(position: position, scale: scale, viewport: viewport)
    }

    private func anchoredPosition(scale: CGFloat, focus: CGPoint, viewport: CGSize) -> CGSize {
        let ratio = scale / zoom
        let result = CGSize(width: position.width * ratio + (focus.x - viewport.width / 2) * (1 - ratio),
                            height: position.height * ratio + (focus.y - viewport.height / 2) * (1 - ratio))
        return limited(position: result, scale: scale, viewport: viewport)
    }

    private func limited(position: CGSize, scale: CGFloat, viewport: CGSize) -> CGSize {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        guard width > 0, height > 0 else { return .zero }
        let fit = min(viewport.width / width, viewport.height / height)
        let maxX = max(0, (width * fit * scale - viewport.width) / 2)
        let maxY = max(0, (height * fit * scale - viewport.height) / 2)
        return CGSize(width: min(maxX, max(-maxX, position.width)),
                      height: min(maxY, max(-maxY, position.height)))
    }

    private func combined(_ first: CGSize, _ second: CGSize) -> CGSize {
        CGSize(width: first.width + second.width, height: first.height + second.height)
    }
}
