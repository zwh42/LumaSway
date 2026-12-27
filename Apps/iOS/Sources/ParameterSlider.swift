import SwiftUI
import UIKit

/// Detents describe the editing gesture. They never change recipe precision.
struct ParameterScale {
    let range: ClosedRange<Double>
    var step: Double?
    var reference: Double?
    var tickInterval: Double?

    static let strength = ParameterScale(range: 0...1, tickInterval: 0.25)

    var ticks: [Double] {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return [] }
        let interval = tickInterval ?? span / 4
        guard interval > 0 else { return [range.lowerBound, range.upperBound] }
        var marks = [range.lowerBound, range.upperBound]
        if let reference, range.contains(reference) { marks.append(reference) }
        let count = Int(ceil(span / interval))
        if count >= 1 {
            for index in 1...count {
                let mark = range.lowerBound + Double(index) * interval
                if range.contains(mark) { marks.append(mark) }
            }
        }
        marks.sort()
        let epsilon = span * 1e-9
        var deduplicated: [Double] = []
        for mark in marks where deduplicated.last.map({ abs($0 - mark) > epsilon }) ?? true {
            deduplicated.append(mark)
        }
        return deduplicated
    }

    func bounded(_ proposed: Double) -> Double {
        let anchor = reference.flatMap { range.contains($0) ? $0 : nil } ?? range.lowerBound
        guard proposed.isFinite else { return anchor }
        let snapped: Double
        if let step, step > 0 {
            snapped = anchor + ((proposed - anchor) / step).rounded() * step
        } else {
            snapped = proposed
        }
        let clamped = min(range.upperBound, max(range.lowerBound, snapped))
        return clamped == 0 ? 0 : clamped
    }

    enum Detent { case reference, limit }

    @MainActor private static let limitFeedback = UIImpactFeedbackGenerator(style: .light)
    @MainActor private static let referenceFeedback = UISelectionFeedbackGenerator()

    func detent(from previous: Double, to next: Double) -> Detent? {
        guard previous != next else { return nil }
        if next == range.lowerBound || next == range.upperBound { return .limit }
        if let reference, (previous < reference && next >= reference) || (previous > reference && next <= reference) {
            return .reference
        }
        return nil
    }

    @MainActor func signal(from previous: Double, to next: Double) {
        switch detent(from: previous, to: next) {
        case .limit: Self.limitFeedback.impactOccurred(intensity: 0.65)
        case .reference: Self.referenceFeedback.selectionChanged()
        case nil: break
        }
    }
}

struct ParameterSlider: View {
    @Binding var value: Double
    let scale: ParameterScale
    let label: String
    let readout: String
    var showsNativeTicks = true
    var onEditingChanged: (Bool) -> Void = { _ in }

    var body: some View {
        Slider(value: Binding(get: { value }, set: { proposed in
            let next = scale.bounded(proposed)
            guard next != value else { return }
            scale.signal(from: value, to: next)
            value = next
        }), in: scale.range, neutralValue: scale.reference, label: {
            Text(label)
        }, ticks: {
            SliderTickContentForEach(showsNativeTicks ? scale.ticks : [], id: \.self) { SliderTick($0) }
        }, onEditingChanged: onEditingChanged)
        .labelsHidden()
        .accessibilityValue(readout)
        .accessibilityAdjustableAction { direction in
            let increment = scale.step ?? (scale.range.upperBound - scale.range.lowerBound) / 100
            let next = scale.bounded(value + (direction == .increment ? increment : -increment))
            guard next != value else { return }
            scale.signal(from: value, to: next)
            value = next
        }
    }
}

struct ParameterRuler: View {
    let scale: ParameterScale
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let isRightToLeft = direction == .rightToLeft
        Canvas { context, size in
            let span = scale.range.upperBound - scale.range.lowerBound
            guard span > 0, let interval = scale.tickInterval, interval > 0 else { return }
            func tick(at value: Double, height: CGFloat, width: CGFloat, opacity: Double) {
                let fraction = (value - scale.range.lowerBound) / span
                let x = (isRightToLeft ? 1 - fraction : fraction) * size.width
                let rect = CGRect(x: x - width / 2, y: 0, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(.primary.opacity(opacity)))
            }
            let minorInterval = interval / 5
            let steps = Int(floor(span / minorInterval + 1e-9))
            for index in 0...steps {
                let value = min(scale.range.upperBound, scale.range.lowerBound + Double(index) * minorInterval)
                let major = index.isMultiple(of: 5)
                tick(at: value, height: major ? 5 : 2.5, width: 1, opacity: major ? 0.55 : 0.25)
            }
            if let reference = scale.reference, scale.range.contains(reference) {
                tick(at: reference, height: 8, width: 2, opacity: 0.85)
            }
        }
        .frame(height: 8).padding(.horizontal, 17)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

extension ControlSpec {
    var parameterScale: ParameterScale? {
        guard let min, let max, min < max else { return nil }
        let interval: Double = switch unit {
        case "EV": 1
        case "K": 1000
        case "degrees": max > 90 ? 90 : 15
        default: 25
        }
        return ParameterScale(range: min...max, step: step, reference: defaultValue?.numberValue, tickInterval: interval)
    }

    var parameterSymbol: String {
        switch id {
        case "light.exposure": "plusminus.circle"
        case "light.contrast": "circle.lefthalf.filled"
        case "light.highlights": "sun.max"
        case "light.shadows": "moon"
        case "light.whites": "circle"
        case "light.blacks": "circle.fill"
        case "light.dehaze": "cloud.fog"
        case "wb.kelvin", "color.warmth": "thermometer.medium"
        case "wb.tint", "color.tint": "eyedropper"
        case "color.vibrance": "camera.filters"
        case "color.saturation": "drop.halffull"
        case "detail.sharpness": "triangle"
        case "detail.texture", "detail.bandTexture": "square.grid.3x3"
        case "detail.clarity": "viewfinder"
        case "detail.denoise", "detail.waveletDenoise": "square.dotted"
        case "grading.balance": "scale.3d"
        case "effects.vignette": "circle.dashed.inset.filled"
        case _ where id.hasPrefix("repair."): "bandage"
        case "film.bloom": "sun.haze"
        case "film.halation": "sun.max"
        case _ where id.hasPrefix("film."): "circle.lefthalf.filled"
        case "effects.grain": "aqi.medium"
        case "effects.fade": "circle.dotted"
        case "geometry.straighten": "level"
        default:
            switch id.split(separator: ".").last {
            case "hue": "swatchpalette"
            case "sat": "drop.halffull"
            case "lum": "sun.min"
            default: "slider.horizontal.3"
            }
        }
    }

    func formattedNumber(_ value: Double) -> String {
        let digits = id.hasPrefix("repair.") ? 3 : step.map { $0 < 0.1 ? 2 : ($0 < 1 ? 1 : 0) } ?? 0
        let threshold = pow(10.0, Double(-digits)) / 2
        let normalized = abs(value) < threshold ? 0.0 : value
        let signed = (min ?? 0) < 0
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(digits))
        let number = normalized.formatted(signed ? format.sign(strategy: .always(includingZero: false)) : format)
        switch unit {
        case "EV", "K": return "\(number) \(unit)"
        case "degrees": return "\(number)°"
        case "percent": return "\(number)%"
        default: return number
        }
    }
}

/// The readout moves above the track at accessibility sizes, leaving the whole width for scrubbing.
struct PreviewStrengthSlider: View {
    let language: AppLanguage
    @Binding var value: Double
    let label: String
    let identifier: String
    let onEditingChanged: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let readout = value.formatted(.percent.precision(.fractionLength(0)))
        let title = Text(language.text("Strength", "强度")).font(.footnote)
            .accessibilityHidden(true)
        let slider = ParameterSlider(value: $value, scale: .strength, label: label, readout: readout,
                                     onEditingChanged: onEditingChanged)
            .accessibilityIdentifier(identifier)
        let percentage = Text(readout).font(.footnote.monospacedDigit())
            .fixedSize().frame(minWidth: 38, alignment: .trailing)
            .accessibilityHidden(true)
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HStack { title; Spacer(); percentage }
                slider
            }
        } else {
            HStack { title; slider; percentage }
        }
    }
}
