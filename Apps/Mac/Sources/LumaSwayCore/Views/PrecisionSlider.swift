import SwiftUI

public enum SliderTrackStyle: Sendable {
    case centeredNeutral
    case fillFromStart
    case warmth
    case tint
    case rainbowHue
    case colorAccent(Color)
}

/// Custom Pixelmator Pro × Zen tactile slider:
/// slim rounded gradient track, zero-origin center tick, crisp white thumb, and zero main-thread jank.
public struct PrecisionSliderRow: View {
    let title: String
    let hint: String
    let lowLabel: String?
    let highLabel: String?
    let step: Double
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let format: String
    let trackStyle: SliderTrackStyle
    let onLiveChange: () -> Void
    let onCommit: (Double) -> Void
    let onReset: () -> Void

    @State private var isDragging = false

    public init(
        title: String,
        hint: String = "",
        lowLabel: String? = nil,
        highLabel: String? = nil,
        step: Double? = nil,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double = 0,
        format: String = "%+.0f",
        trackStyle: SliderTrackStyle = .centeredNeutral,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping (Double) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.title = title
        self.hint = hint
        self.lowLabel = lowLabel
        self.highLabel = highLabel
        self.step = step ?? (range.upperBound - range.lowerBound) / 100
        self._value = value
        self.range = range
        self.defaultValue = defaultValue
        self.format = format
        self.trackStyle = trackStyle
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
        self.onReset = onReset
    }

    private var isModified: Bool {
        abs(value - defaultValue) > 1e-3
    }

    private var normalizedValue: CGFloat {
        let span = max(range.upperBound - range.lowerBound, 1e-6)
        return CGFloat(((value - range.lowerBound) / span).clamped(to: 0...1))
    }

    private var normalizedDefault: CGFloat {
        let span = max(range.upperBound - range.lowerBound, 1e-6)
        return CGFloat(((defaultValue - range.lowerBound) / span).clamped(to: 0...1))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isModified ? Color.primary : Color.primary.opacity(0.82))
                    .onTapGesture(count: 2) { onReset() }
                    .help(hint)

                if isModified {
                    Circle()
                        .fill(StudioStyle.tint)
                        .frame(width: 4, height: 4)
                }

                Spacer()

                Text(displayValue)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(isModified ? StudioStyle.tint : Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isModified ? Color.primary.opacity(0.08) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .onTapGesture(count: 2) { onReset() }
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let knobX = normalizedValue * width
                let zeroX = normalizedDefault * width

                ZStack(alignment: .leading) {
                    // Base track
                    trackBackground
                        .frame(height: 3)
                        .clipShape(Capsule())

                    // Active fill segment
                    switch trackStyle {
                    case .centeredNeutral:
                        let left = min(zeroX, knobX)
                        let segW = max(abs(knobX - zeroX), 0)
                        Capsule()
                            .fill(StudioStyle.tint.opacity(0.88))
                            .frame(width: segW, height: 3)
                            .offset(x: left)

                        // Subtle center notch
                        Rectangle()
                            .fill(Color.primary.opacity(0.35))
                            .frame(width: 1, height: 9)
                            .offset(x: zeroX - 0.5)

                    case .fillFromStart:
                        Capsule()
                            .fill(StudioStyle.tint.opacity(0.88))
                            .frame(width: max(knobX, 2), height: 3)

                    case .colorAccent(let accent):
                        let left = min(zeroX, knobX)
                        let segW = max(abs(knobX - zeroX), 0)
                        Capsule()
                            .fill(accent.opacity(0.85))
                            .frame(width: segW, height: 3)
                            .offset(x: left)
                        Rectangle()
                            .fill(Color.primary.opacity(0.35))
                            .frame(width: 1, height: 9)
                            .offset(x: zeroX - 0.5)

                    case .warmth, .tint, .rainbowHue:
                        Rectangle()
                            .fill(Color.primary.opacity(0.4))
                            .frame(width: 1, height: 9)
                            .offset(x: zeroX - 0.5)
                    }

                    // Tactile white thumb
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                        .overlay(Circle().stroke(Color.black.opacity(0.18), lineWidth: 0.5))
                        .frame(width: isDragging ? 14 : 12, height: isDragging ? 14 : 12)
                        .offset(x: min(max(knobX - 6.5, 0), width - 13))
                }
                .frame(height: 21)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            isDragging = true
                            let ratio = Double((gesture.location.x / width).clamped(to: 0...1))
                            let mapped = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                            value = mapped
                            onLiveChange()
                        }
                        .onEnded { _ in
                            isDragging = false
                            onCommit(value)
                        }
                )
            }
            .frame(height: 21)

            if let lowLabel, let highLabel {
                HStack {
                    Text(lowLabel)
                    Spacer()
                    Text(highLabel)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .help(hint)
        .focusable()
        .onKeyPress(.leftArrow) { adjust(by: -step); return .handled }
        .onKeyPress(.rightArrow) { adjust(by: step); return .handled }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: { newValue in
                value = newValue
                onCommit(newValue)
            }), in: range, step: step) { Text(title) }
                .accessibilityValue(displayValue)
                .accessibilityHint(hint)
        }
    }

    private var displayValue: String {
        let number = format.contains("%%") && range == 0...1 ? value * 100 : value
        return String(format: format, number)
    }

    private func adjust(by amount: Double) {
        let adjusted = (value + amount).clamped(to: range)
        guard adjusted != value else { return }
        value = adjusted
        onCommit(adjusted)
    }

    @ViewBuilder
    private var trackBackground: some View {
        switch trackStyle {
        case .centeredNeutral, .fillFromStart, .colorAccent:
            Color.primary.opacity(0.17)
        case .warmth:
            LinearGradient(
                colors: [
                    Color(red: 0.25, green: 0.52, blue: 0.92).opacity(0.75),
                    Color.white.opacity(0.18),
                    Color(red: 0.96, green: 0.68, blue: 0.24).opacity(0.85)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .tint:
            LinearGradient(
                colors: [
                    Color(red: 0.28, green: 0.78, blue: 0.48).opacity(0.75),
                    Color.white.opacity(0.18),
                    Color(red: 0.88, green: 0.34, blue: 0.72).opacity(0.8)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        case .rainbowHue:
            LinearGradient(
                colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                startPoint: .leading,
                endPoint: .trailing
            )
            .opacity(0.82)
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
