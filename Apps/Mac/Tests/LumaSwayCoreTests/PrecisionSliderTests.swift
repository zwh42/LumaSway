@testable import LumaSwayCore
import Testing

@Test func sliderScrubQuantizesBeforePreviewAndCommitsOnce() {
    let scale = PrecisionScale(range: -5...5, step: 0.05, format: "%+.2f", unit: "EV")
    var scrub = PrecisionScrub()
    var value = 0.0
    for fraction in [0.51, 0.533, 0.535, 0.5351] {
        scrub.beginIfNeeded(at: value)
        value = scale.value(at: fraction)
    }
    #expect(value == 0.35)
    #expect(scale.display(value) == "+0.35 EV")
    let first = scrub.finish(at: value)
    let duplicate = scrub.finish(at: value)
    #expect(first && !duplicate)
    scrub.beginIfNeeded(at: 0.35)
    scrub.beginIfNeeded(at: -0.8)
    let returnedToStart = scrub.finish(at: 0.35)
    #expect(!returnedToStart)
    #expect(scale.value(at: -0.2) == -5)
    #expect(scale.value(at: 1.4) == 5)
}

@Test func sliderEntryHonorsCatalogStepsAndRejectsInvalidNumbers() {
    let exposure = PrecisionScale(range: -5...5, step: 0.05, format: "%+.2f EV", unit: "EV")
    #expect(exposure.display(0) == "0.00 EV")
    #expect(exposure.parse(" −1,27 EV ") == -1.25)
    #expect(exposure.parse("0.32") == 0.3)
    for bad in ["", " ", "nan", "inf", "--1", "5.01", "-6", "3%%", "2000 K"] {
        #expect(exposure.parse(bad) == nil)
    }

    let raw = PrecisionScale(range: 2000...12000, step: 50, format: "%.0f", unit: "K")
    #expect(raw.normalized(5500) == 0.35)
    #expect(raw.display(5500) == "5500 K")
    #expect(raw.parse("5580K") == 5600)
    #expect(raw.parse("13000 K") == nil)
    #expect(raw.snapped(1960) == 2000)

    let degrees = PrecisionScale(range: -45...45, step: 0.5, format: "%+.1f°", unit: "degrees")
    #expect(degrees.parse("-4.4°") == -4.5)
    #expect(degrees.display(-4.5) == "-4.5°")
}

@Test func sliderEntryKeepsPercentageAndFractionScalesDistinct() {
    let amount = PrecisionScale(range: 0...1, step: nil, format: "%.0f%%")
    #expect(amount.display(0.63) == "63%")
    #expect(amount.parse("63") == 0.63)
    #expect(amount.parse("63%") == 0.63)
    #expect(amount.parse("100.1%") == nil)

    let contrast = PrecisionScale(range: -100...100, step: 1, format: "%+.0f", unit: "percent")
    #expect(contrast.parse("-40%") == -40)
    #expect(contrast.display(63) == "+63%")
    #expect(contrast.display(0) == "0%")

    let lut = PrecisionScale(range: 0...1, step: nil, format: "%.2f")
    #expect(lut.parse("0.63") == 0.63)
    #expect(lut.parse("63") == nil)
    #expect(lut.display(0.5) == "0.50")
}

@Test func fineDragIsRelativeAndCannotJumpWhenOptionIsReleased() {
    let scale = PrecisionScale(range: -5...5, step: 0.05, format: "%+.2f", unit: "EV")
    var scrub = PrecisionScrub()
    scrub.beginIfNeeded(at: 0.5, fine: true)
    #expect(scrub.target(scale: scale, location: 35, translation: 0, trackWidth: 200) == 0.5)
    #expect(scrub.target(scale: scale, location: 45, translation: 10, trackWidth: 200) == 0.55)
    scrub.beginIfNeeded(at: 0.55, fine: false)
    #expect(scrub.target(scale: scale, location: 15, translation: -20, trackWidth: 200) == 0.4)
    #expect(scrub.target(scale: scale, location: -3000, translation: -3000, trackWidth: 200) == -5)
    let committed = scrub.finish(at: 0.4)
    #expect(committed && !scrub.fine)
    scrub.beginIfNeeded(at: 0.4)
    #expect(scrub.target(scale: scale, location: 50, translation: -40, trackWidth: 200) == -2.5)
}
