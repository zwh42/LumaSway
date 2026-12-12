import AppKit
import SwiftUI

extension View {
    func libraryZoomWheel(perform: @escaping (Int) -> Void) -> some View {
        background(LibraryWheelRegion(perform: perform).allowsHitTesting(false))
    }
}

/// A mouse notch is one step. Trackpads report a stream of small point deltas.
struct LibraryWheelSteps {
    private var accumulated: CGFloat = 0
    private var lastTime: TimeInterval = 0

    /// nil passes ordinary scrolling through. Zero consumes a zoom gesture without stepping.
    mutating func step(x: CGFloat, y: CGFloat, modifiers: NSEvent.ModifierFlags, precise: Bool,
                       inverted: Bool, timestamp: TimeInterval, phase: NSEvent.Phase = [],
                       momentum: NSEvent.Phase = []) -> Int? {
        guard !modifiers.intersection([.command, .control]).isEmpty else {
            accumulated = 0
            return nil
        }
        guard momentum.isEmpty, phase.intersection([.ended, .cancelled]).isEmpty else {
            accumulated = 0
            return 0
        }

        // AppKit's positive axes are left and up. Keep physical up/right as zoom in.
        let delta = (abs(x) > abs(y) ? -x : y) * (inverted ? -1 : 1)
        if phase.contains(.began) || timestamp - lastTime > 0.25 || delta * accumulated < 0 || !precise {
            accumulated = 0
        }
        lastTime = timestamp
        guard delta != 0 else { return 0 }
        if precise {
            let threshold: CGFloat = 32
            accumulated += delta
            guard abs(accumulated) >= threshold else { return 0 }
            accumulated.formTruncatingRemainder(dividingBy: threshold)
        }
        return delta > 0 ? 1 : -1
    }
}

private struct LibraryWheelRegion: NSViewRepresentable {
    let perform: (Int) -> Void

    func makeNSView(context: Context) -> Region {
        let region = Region()
        region.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak region] event in
            guard let region, let perform = region.perform,
                  let window = region.window, event.window === window, window.isKeyWindow,
                  window.attachedSheet == nil, NSApp.modalWindow == nil, !region.isHiddenOrHasHiddenAncestor,
                  region.bounds.intersection(region.visibleRect)
                    .contains(region.convert(event.locationInWindow, from: nil)) else { return event }
            guard let step = region.steps.step(
                x: event.scrollingDeltaX, y: event.scrollingDeltaY, modifiers: event.modifierFlags,
                precise: event.hasPreciseScrollingDeltas, inverted: event.isDirectionInvertedFromDevice,
                timestamp: event.timestamp, phase: event.phase, momentum: event.momentumPhase
            ) else { return event }
            if step != 0 { perform(step) }
            return nil
        }
        return region
    }

    func updateNSView(_ region: Region, context: Context) {
        region.perform = context.environment.isEnabled ? perform : nil
    }

    static func dismantleNSView(_ region: Region, coordinator: ()) {
        if let monitor = region.monitor { NSEvent.removeMonitor(monitor) }
        region.monitor = nil
        region.perform = nil
    }

    final class Region: NSView {
        var perform: ((Int) -> Void)?
        var monitor: Any?
        var steps = LibraryWheelSteps()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
