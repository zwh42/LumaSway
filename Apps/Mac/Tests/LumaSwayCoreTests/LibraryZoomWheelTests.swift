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
            #expect(next.edge < layout.edge && next.edge >= 88)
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
