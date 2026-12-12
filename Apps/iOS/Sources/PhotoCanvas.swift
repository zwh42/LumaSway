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
    let label: String
    let language: AppLanguage
    let project: ProjectInspect
    let recipe: EditRecipe
    let isScrubFrame: Bool
    let fitForToolPicker: Bool
    let adjustment: Adjustment?
    let onOriginalChanged: (Bool) -> Void
    let onScrubbingChanged: (Bool) -> Void

    private enum DragPhase {
        case waiting, ignored, adjusting(start: Double), choosing(start: Int, highlighted: Int)
    }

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

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let scale = fitForToolPicker ? 1 : min(5, max(1, zoom * (pinch?.magnification ?? 1)))
            let offset = fitForToolPicker ? .zero : displayOffset(scale: scale, viewport: viewport)
            Image(decorative: image, scale: 1, orientation: .up)
                .resizable().scaledToFit()
                .frame(width: viewport.width, height: viewport.height)
                .scaleEffect(scale)
                .offset(x: offset.width, y: offset.height)
                .frame(width: viewport.width, height: viewport.height)
                .contentShape(Rectangle())
                .gesture(pinchGesture(in: viewport))
                .simultaneousGesture(drag(in: viewport))
                .simultaneousGesture(originalHold)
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
        .accessibilityLabel(label)
        .accessibilityValue(Double(zoom).formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: zoom = min(5, zoom + 0.5)
            case .decrement: zoom = max(1, zoom - 0.5)
            @unknown default: return
            }
            if zoom == 1 { position = .zero }
        }
        .accessibilityAction(named: Text(language.text("Fit photo", "适合画布"))) {
            zoom = 1
            position = .zero
        }
        .accessibilityIdentifier("editor.canvas")
        .overlay(alignment: .topTrailing) {
            if !fitForToolPicker {
                CaptureInfoButton(project: project, language: language, cameraPoint: $cameraPoint,
                                  pointVisibleInCrop: displayedFocus != nil)
                    .id(project.originalSha256)
                    .padding(8)
            }
        }
        .onChange(of: project.originalSha256) { cameraPoint = nil }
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

    private func drag(in viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($translation) { value, state, _ in state = value.translation }
            .onChanged { value in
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
