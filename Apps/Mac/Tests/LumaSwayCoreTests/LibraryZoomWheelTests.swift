import AppKit
import Testing
@testable import LumaSwayCore

@Test func libraryZoomChangesOneColumnAtATime() {
    for width: CGFloat in [476, 639, 963.5, 1280, 2560, 5120] {
        var layout = LibraryGridLayout(width: width, size: LibraryGridLayout.defaultSize)
        for _ in 1..<layout.columns {
            let next = LibraryGridLayout(width: width, size: layout.size(stepping: 1))
            #expect(next.columns == layout.columns - 1)
            #expect(next.edge > layout.edge)
            layout = next
        }
        #expect(layout.columns == 1)
        for _ in 1..<layout.maximumColumns {
            let next = LibraryGridLayout(width: width, size: layout.size(stepping: -1))
            #expect(next.columns == layout.columns + 1)
            #expect(next.edge < layout.edge && next.edge >= LibraryGridLayout.minimumEdge)
            layout = next
        }
        #expect(layout.columns == layout.maximumColumns)
    }
}

@Test func libraryZoomWheelPassesThroughOrdinaryScrolling() {
    var wheel = LibraryWheelSteps()
    for flags: NSEvent.ModifierFlags in [[], .shift, .option] {
        #expect(wheel.step(x: 0, y: 1, modifiers: flags, precise: false, inverted: false, timestamp: 0) == nil)
    }
}

@Test func libraryZoomWheelUsesTheDominantPhysicalAxis() {
    var wheel = LibraryWheelSteps()
    for flags: NSEvent.ModifierFlags in [.command, .control] {
        for inverted in [false, true] {
            let sign: CGFloat = inverted ? -1 : 1
            #expect(wheel.step(x: 1, y: 3 * sign, modifiers: flags, precise: false, inverted: inverted, timestamp: 0) == 1)
            #expect(wheel.step(x: 0, y: -sign, modifiers: flags, precise: false, inverted: inverted, timestamp: 0) == -1)
            #expect(wheel.step(x: -sign, y: 0, modifiers: flags, precise: false, inverted: inverted, timestamp: 0) == 1)
            #expect(wheel.step(x: 5 * sign, y: 1, modifiers: flags, precise: false, inverted: inverted, timestamp: 0) == -1)
        }
    }
}

@Test func libraryZoomWheelAccumulatesWithinOneGestureOnly() {
    var wheel = LibraryWheelSteps()
    func scroll(_ delta: CGFloat, at time: TimeInterval, phase: NSEvent.Phase = [], momentum: NSEvent.Phase = []) -> Int? {
        wheel.step(x: 0, y: delta, modifiers: .control, precise: true, inverted: false,
                   timestamp: time, phase: phase, momentum: momentum)
    }
    #expect(scroll(18, at: 0) == 0)
    #expect(scroll(18, at: 0.01) == 1)
    #expect(scroll(31, at: 0.02, phase: .began) == 0)
    #expect(scroll(-18, at: 0.03) == 0)
    #expect(scroll(-18, at: 0.04) == -1)
    #expect(scroll(-80, at: 0.05, momentum: .changed) == 0)
    #expect(scroll(-30, at: 0.06) == 0)
    #expect(scroll(-30, at: 1) == 0)
    #expect(scroll(-5, at: 1.01, phase: .ended) == 0)
    #expect(scroll(-5, at: 1.02) == 0)
}

@Test func photoMarkTargetsScaleWithoutCrowdingTheRating() {
    let smallest = PhotoMarkLayout(width: LibraryGridLayout.minimumEdge)
    #expect(smallest.diameter >= 30 && smallest.iconSize > 13)
    var previous = smallest
    for width: CGFloat in [192, 260, 360, 480, 600] {
        let layout = PhotoMarkLayout(width: width)
        #expect(layout.diameter > previous.diameter)
        #expect(layout.iconSize > previous.iconSize)
        #expect(layout.starSize > previous.starSize)
        previous = layout
    }

    for width: CGFloat in [LibraryGridLayout.minimumEdge, 186, 230, 340, 630, 1240, 2560] {
        for scale: CGFloat? in [nil, 1, 1.25, 2.2, 4, 6] {
            let layout = PhotoMarkLayout(width: width, previewScale: scale)
            // Includes both gaps and the horizontal padding of the five-star control.
            let required = 2 * (layout.diameter + layout.inset) + 5 * layout.starWidth + 16
            #expect(required <= width + 0.001)
            #expect(layout.diameter <= 88 && layout.starWidth >= 16)
            #expect(layout.faceDiameter < layout.diameter && layout.faceDiameter >= 25)
            #expect(layout.iconSize < layout.diameter * 0.5)
            #expect(layout.starSize < layout.starWidth * 0.65)
        }
    }

    for width: CGFloat in [340, 630, 1240] {
        let fit = PhotoMarkLayout(width: width, previewScale: 1)
        let zoomed = PhotoMarkLayout(width: width, previewScale: 2.2)
        #expect(zoomed.iconSize > fit.iconSize && zoomed.starWidth > fit.starWidth)
    }
}
