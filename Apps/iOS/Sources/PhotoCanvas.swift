import SwiftUI

struct PhotoCanvas: View {
    struct Adjustment {
        let id: String
        let range: ClosedRange<Double>
        let step: Double
        let value: Double
        let update: (Double) -> Void

        func value(at start: Double, horizontalFraction: Double) -> Double {
            let span = range.upperBound - range.lowerBound
            let requested = start + horizontalFraction * span / 2
            let snapped = (requested - range.lowerBound) / step
            return min(range.upperBound, max(range.lowerBound, range.lowerBound + snapped.rounded() * step))
        }
    }

    let image: CGImage
    let label: String
    let language: AppLanguage
    let adjustment: Adjustment?
    let onOriginalChanged: (Bool) -> Void
    let onScrubbingChanged: (Bool) -> Void

    private enum ScrubPhase {
        case waiting, ignored, adjusting(start: Double)
    }

    @State private var zoom: CGFloat = 1
    @State private var position: CGSize = .zero
    @State private var scrub: ScrubPhase = .waiting
    @GestureState private var magnification: CGFloat = 1
    @GestureState private var translation: CGSize? = nil
    @GestureState private var holdingOriginal = false

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let scale = min(5, max(1, zoom * magnification))
            let travel = zoom > 1 && !holdingOriginal ? translation ?? .zero : .zero
            let offset = limited(position: combined(position, travel), scale: scale, viewport: viewport)
            Image(decorative: image, scale: 1, orientation: .up)
                .resizable().scaledToFit()
                .frame(width: viewport.width, height: viewport.height)
                .scaleEffect(scale)
                .offset(x: offset.width, y: offset.height)
                .frame(width: viewport.width, height: viewport.height)
                .contentShape(Rectangle())
                .gesture(pinch(in: viewport))
                .simultaneousGesture(drag(in: viewport))
                .simultaneousGesture(originalHold)
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    zoom = zoom == 1 ? 2 : 1
                    position = .zero
                })
        }
        .background(.black.opacity(0.3))
        .clipShape(.rect(cornerRadius: 5))
        .onChange(of: holdingOriginal) { _, active in
            if active { endScrub() }
            onOriginalChanged(active)
        }
        .onChange(of: translation != nil) { _, active in
            if !active { endScrub() }
        }
        .onChange(of: adjustment?.id) { _, _ in endScrub() }
        .onDisappear {
            if holdingOriginal { onOriginalChanged(false) }
            endScrub()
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
    }

    private var originalHold: some Gesture {
        LongPressGesture(minimumDuration: 0.28, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($holdingOriginal) { phase, state, _ in
                if case .second(true, _) = phase { state = true }
            }
    }

    private func pinch(in viewport: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($magnification) { value, state, _ in state = value.magnification }
            .onChanged { _ in endScrub() }
            .onEnded { value in
                zoom = min(5, max(1, zoom * value.magnification))
                position = limited(position: position, scale: zoom, viewport: viewport)
            }
    }

    private func drag(in viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($translation) { value, state, _ in state = value.translation }
            .onChanged { value in
                guard zoom == 1, magnification == 1, !holdingOriginal, let adjustment else { return }
                scrub(value.translation, adjustment: adjustment, viewport: viewport)
            }
            .onEnded { value in
                if zoom > 1, !holdingOriginal {
                    let origin = limited(position: position, scale: zoom, viewport: viewport)
                    position = limited(position: combined(origin, value.translation), scale: zoom, viewport: viewport)
                }
                endScrub()
            }
    }

    private func scrub(_ movement: CGSize, adjustment: Adjustment, viewport: CGSize) {
        if case .waiting = scrub {
            guard abs(movement.width) > abs(movement.height) * 1.2 else { scrub = .ignored; return }
            scrub = .adjusting(start: adjustment.value)
            onScrubbingChanged(true)
        }
        guard case .adjusting(let start) = scrub else { return }
        let fraction = movement.width / max(1, viewport.width)
        let value = adjustment.value(at: start, horizontalFraction: Double(fraction))
        if value != adjustment.value { adjustment.update(value) }
    }

    private func endScrub() {
        if case .adjusting = scrub { onScrubbingChanged(false) }
        scrub = .waiting
    }

    private func limited(position: CGSize, scale: CGFloat, viewport: CGSize) -> CGSize {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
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
