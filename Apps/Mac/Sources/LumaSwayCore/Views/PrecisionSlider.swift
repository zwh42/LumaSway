import SwiftUI

public enum SliderTrackStyle: Sendable {
    case centeredNeutral
    case fillFromStart
    case tonal
    case dehaze
    case warmth
    case tint
    case saturation
    case vibrance
    case rainbowHue
    case colorAccent(Color)
    case hslHue(left: Color, center: Color, right: Color)
    case hslSaturation(Color)
    case hslLuminance(Color)
}

/// Pointer, keyboard, VoiceOver and numeric entry share one catalogue step and display scale.
struct PrecisionScale {
    let range: ClosedRange<Double>
    let step: Double
    private let numericFormat: String
    private let suffix: String
    private let multiplier: Double

    init(range: ClosedRange<Double>, step: Double?, format: String, unit: String? = nil) {
        self.range = range
        let fallback = min(1, (range.upperBound - range.lowerBound) / 100)
        self.step = step.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? max(fallback, 0.000001)
        let pieces = format.split(separator: "f", maxSplits: 1, omittingEmptySubsequences: false)
        numericFormat = String(pieces[0]) + "f"
        if pieces.count == 2, !pieces[1].isEmpty {
            suffix = pieces[1].replacingOccurrences(of: "%%", with: "%")
        } else {
            suffix = switch unit {
            case "percent": "%"
            case "degrees": "°"
            case "K", "EV": " " + (unit ?? "")
            default: ""
            }
        }
        multiplier = range == 0...1 && suffix == "%" ? 100 : 1
    }

    func normalized(_ value: Double) -> CGFloat {
        let span = max(0.000001, range.upperBound - range.lowerBound)
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    func value(at fraction: CGFloat) -> Double {
        snapped(range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound))
    }

    func snapped(_ value: Double) -> Double {
        let clamped = min(range.upperBound, max(range.lowerBound, value))
        let ticks = ((clamped - range.lowerBound) / step).rounded()
        // Avoid exposing floating-point cancellation such as 0.3500000000000005 EV to the recipe.
        let rounded = ((range.lowerBound + ticks * step) * 1e10).rounded() / 1e10
        return min(range.upperBound, max(range.lowerBound, rounded))
    }

    func number(_ value: Double) -> String {
        let fmt = value == 0 ? numericFormat.replacingOccurrences(of: "+", with: "") : numericFormat
        let scaled = value * multiplier
        let formatted = String(format: fmt, scaled)
        // A blended plan may land between UI ticks. Keep that precision visible
        // and leave the underlying value alone until the user makes an edit.
        guard let displayed = Double(formatted), abs(scaled - displayed) > 1e-7 else { return formatted }
        var precise = String(format: numericFormat.contains("+") ? "%+.4f" : "%.4f", scaled)
        while precise.hasSuffix("0") { precise.removeLast() }
        if precise.hasSuffix(".") { precise.removeLast() }
        return precise
    }

    func display(_ value: Double) -> String {
        number(value) + suffix
    }

    func parse(_ text: String) -> Double? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = suffix.trimmingCharacters(in: .whitespaces)
        if !unit.isEmpty && raw.uppercased().hasSuffix(unit) {
            raw.removeLast(unit.count)
            raw = raw.trimmingCharacters(in: .whitespaces)
        }
        raw = raw.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: ",", with: ".")
        guard let number = Double(raw), number.isFinite, range.contains(number / multiplier) else { return nil }
        return snapped(number / multiplier)
    }
}

/// A scrub previews many positions, then submits at most one edit on release.
struct PrecisionScrub {
    private(set) var origin: Double?

    private(set) var fine = false

    mutating func beginIfNeeded(at value: Double, fine: Bool = false) {
        guard origin == nil else { return }
        origin = value
        self.fine = fine
    }

    // Lock the gain when the drag starts. Option-drag is relative even away from the thumb.
    func target(scale: PrecisionScale, location: CGFloat, translation: CGFloat,
                trackWidth: CGFloat) -> Double {
        let width = max(1, trackWidth)
        guard fine, let origin else { return scale.value(at: location / width) }
        if translation == 0 { return origin }
        return scale.value(at: scale.normalized(origin) + translation / (width * 10))
    }

    mutating func finish(at value: Double) -> Bool {
        defer { origin = nil; fine = false }
        guard let origin else { return false }
        return origin != value
    }
}

public struct PrecisionSliderRow: View {
    let title: String
    let symbol: String
    let hint: String
    let lowLabel: String?
    let highLabel: String?
    let scale: PrecisionScale
    @Binding var value: Double
    let defaultValue: Double
    let explicitValue: Bool
    let language: AppLanguage?
    let trackStyle: SliderTrackStyle
    let onLiveChange: () -> Void
    let onCommit: (Double) -> Void
    let onReset: () -> Void

    private enum Focus { case track, number }
    @FocusState private var focused: Focus?
    @State private var scrub = PrecisionScrub()
    @State private var isHovering = false
    @State private var entry: String?
    @State private var selection: TextSelection?
    @Environment(\.locale) private var locale
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        title: String,
        controlID: String = "",
        hint: String = "",
        lowLabel: String? = nil,
        highLabel: String? = nil,
        step: Double? = nil,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        defaultValue: Double = 0,
        explicitValue: Bool = false,
        format: String = "%+.0f",
        unit: String? = nil,
        language: AppLanguage? = nil,
        trackStyle: SliderTrackStyle = .centeredNeutral,
        onLiveChange: @escaping () -> Void,
        onCommit: @escaping (Double) -> Void,
        onReset: @escaping () -> Void
    ) {
        self.title = title
        self.symbol = AdjustmentIcon.symbol(for: controlID)
        self.hint = hint
        self.lowLabel = lowLabel
        self.highLabel = highLabel
        self.scale = PrecisionScale(range: range, step: step, format: format, unit: unit)
        self._value = value
        self.defaultValue = defaultValue
        self.explicitValue = explicitValue
        self.language = language
        self.trackStyle = trackStyle
        self.onLiveChange = onLiveChange
        self.onCommit = onCommit
        self.onReset = onReset
    }

    private var zh: Bool {
        if let language { return language == .zhCN }
        return locale.language.languageCode?.identifier == "zh"
    }

    private var isModified: Bool { explicitValue || abs(value - defaultValue) > 1e-7 }
    private var invalid: Bool { entry.map { scale.parse($0) == nil } ?? false }
    private var dragging: Bool { scrub.origin != nil }
    private var trackHint: String {
        let instruction = zh ? "按住 ⌥ 拖动可慢调，双击复原。" :
            "Option-drag for fine adjustments. Double-click to reset."
        return (hint.isEmpty ? title : hint) + "\n" + instruction
    }

    private var resetTitle: String { zh ? "复原\(title)" : "Reset \(title)" }

    public var body: some View {
        VStack(spacing: -4) {
            HStack(spacing: 4) {
                HStack(spacing: 6) {
                    StudioGlyph(name: symbol, size: 12)
                        .foregroundStyle(.primary.opacity(isModified || dragging ? 1 : 0.78))
                    Text(title)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: reset)
                .help(hint.isEmpty ? title : hint)
                .accessibilityHidden(true)

                if scrub.fine {
                    Text("⌥ 1/10")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                } else if invalid {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.primary)
                        .font(.caption)
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                } else if isModified {
                    Button(action: reset) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(resetTitle)
                    .accessibilityLabel(resetTitle)
                }
                numericField
            }
            track
            if let lowLabel, let highLabel {
                HStack {
                    Text(lowLabel)
                    Spacer()
                    Text(highLabel)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 3)
            }
        }
        .onHover { isHovering = $0 }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled {
                cancelEntry()
                scrub = PrecisionScrub()
            }
        }
        .opacity(isEnabled ? 1 : 0.6)
    }

    private var numericField: some View {
        let limits = "\(scale.display(scale.range.lowerBound)) … \(scale.display(scale.range.upperBound))"
        let text = Binding<String>(get: { entry ?? scale.display(value) }, set: { entry = $0 })
        return TextField(title, text: text, selection: $selection)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.trailing)
            .font(.system(size: 12, weight: isModified || dragging ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .frame(width: scale.display(value).count > 8 ? 96 : 78, height: 24)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.primary.opacity(focused == .number ? 0.085 : (isHovering ? 0.055 : 0)))
                    .overlay {
                        if focused == .number {
                            RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(StudioStyle.tint, lineWidth: invalid ? 2 : 1)
                        }
                    }
            }
            .focused($focused, equals: .number)
            .onChange(of: focused) { previous, next in
                if next == .number {
                    let editable = scale.number(value)
                    entry = editable
                    selection = TextSelection(range: editable.startIndex..<editable.endIndex)
                } else if previous == .number {
                    finishEntry()
                }
            }
            .onChange(of: value) { _, _ in
                // A newly selected recipe supersedes any incomplete numeric input.
                if focused == .number { cancelEntry() }
            }
            .onSubmit {
                guard !invalid else { return }
                finishEntry()
                focused = .track
            }
            .onExitCommand(perform: cancelEntry)
            .help((zh ? "输入数值，按回车确认 " : "Enter a value and press Return ") + limits)
            .accessibilityLabel(title)
            .accessibilityHint(invalid ? (zh ? "超出范围 " : "Invalid value ") + limits : limits)
    }

    private func finishEntry() {
        defer { entry = nil }
        guard isEnabled, let entry, entry != scale.number(value), let next = scale.parse(entry) else { return }
        commit(next)
    }

    private func cancelEntry() {
        entry = nil
        focused = nil
    }

    private func reset() {
        cancelEntry()
        onReset()
    }

    private func commit(_ target: Double) {
        let next = scale.snapped(target)
        guard next != value else { return }
        value = next
        onCommit(next)
    }

    private var track: some View {
        GeometryReader { geometry in
            let inset: CGFloat = 7
            let width = max(1, geometry.size.width - inset * 2)
            let thumb = width * scale.normalized(value)
            let origin = width * scale.normalized(defaultValue)
            let hovered = isHovering || focused == .track || dragging
            let diameter: CGFloat = hovered ? 13 : 11
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(contrast == .increased ? 0.48 : 0.24))
                    .frame(width: width, height: 2)
                Canvas { context, size in
                    for i in 1..<10 {
                        let major = i == 5
                        guard major || hovered else { continue }
                        let height: CGFloat = major ? 8 : 5
                        let x = width * CGFloat(i) / 10
                        let tick = CGRect(x: x - 0.5, y: (size.height - height) / 2, width: 1, height: height)
                        context.fill(Path(tick), with: .color(.primary.opacity(major ? 0.36 : 0.22)))
                    }
                }
                .frame(width: width, height: 16).allowsHitTesting(false)

                activeSegment(from: origin, to: thumb)
                if origin > 0 && origin < width {
                    Capsule()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 1, height: 10)
                        .offset(x: origin - 0.5)
                }
                Circle()
                    .fill(hovered || isModified ? StudioStyle.onTint : .white)
                    .overlay {
                        Circle().strokeBorder(
                            hovered || isModified ? StudioStyle.tint : Color.black.opacity(0.35),
                            lineWidth: hovered || isModified ? 2 : 1
                        )
                    }
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                    .offset(x: thumb - diameter / 2)
            }
            .frame(width: width, height: 24)
            .padding(.horizontal, inset)
            .contentShape(Rectangle())
            .gesture(scrubGesture(width: width, inset: inset))
        }
        .frame(height: 24)
        .focusable()
        .focused($focused, equals: .track)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { key in
            let delta = key.key == .leftArrow || key.key == .downArrow ? -scale.step : scale.step
            commit(value + delta * (key.modifiers.contains(.shift) ? 10 : 1))
            return .handled
        }
        .onKeyPress(.return) { focused = .number; return .handled }
        .help(trackHint)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { value }, set: commit), in: scale.range, step: scale.step) { Text(title) }
                .accessibilityValue(scale.display(value))
                .accessibilityHint(hint)
                .accessibilityAction(named: Text(resetTitle), reset)
        }
    }

    private func scrubGesture(width: CGFloat, inset: CGFloat) -> some Gesture {
        func target(_ gesture: DragGesture.Value) -> Double {
            scrub.target(scale: scale, location: gesture.location.x - inset,
                         translation: gesture.translation.width, trackWidth: width)
        }
        let drag = DragGesture(minimumDistance: 3)
            .onChanged { gesture in
                if !dragging {
                    cancelEntry()
                    focused = .track
                    scrub.beginIfNeeded(at: value, fine: NSEvent.modifierFlags.contains(.option))
                }
                let next = target(gesture)
                guard next != value else { return }
                value = next
                onLiveChange()
            }
            .onEnded { gesture in
                let final = target(gesture)
                if value != final {
                    value = final
                    onLiveChange()
                }
                if scrub.finish(at: final) { onCommit(final) }
            }
        // Resolve tap count before applying a single click. Neither click of a reset edits the recipe.
        let taps = SpatialTapGesture(count: 2).onEnded { _ in reset() }
            .exclusively(before: SpatialTapGesture().onEnded { gesture in
                cancelEntry()
                focused = .track
                commit(scale.value(at: (gesture.location.x - inset) / width))
            })
        return drag.exclusively(before: taps)
    }

    private func activeSegment(from origin: CGFloat, to thumb: CGFloat) -> some View {
        // Track and selection are always neutral. Hue information belongs to the
        // wheel and channel swatches, including when a color style is supplied.
        let start: CGFloat = switch trackStyle {
        case .fillFromStart: 0
        default: origin
        }
        return Capsule()
            .fill(StudioStyle.tint)
            .frame(width: abs(thumb - start), height: 3)
            .offset(x: min(start, thumb))
    }
}
