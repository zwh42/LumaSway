import SwiftUI

struct GradingWheels: View {
    let model: EditorModel
    let language: AppLanguage
    @State private var band = Band.shadows
    @Environment(\.dynamicTypeSize) private var textSize

    enum Band: String, CaseIterable {
        case shadows, midtones, highlights
        func title(_ language: AppLanguage) -> String {
            switch self {
            case .shadows: language.text("Shadows", "阴影")
            case .midtones: language.text("Midtones", "中间调")
            case .highlights: language.text("Highlights", "高光")
            }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker(language.text("Tonal range", "影调范围"), selection: $band) {
                ForEach(Band.allCases, id: \.self) { Text($0.title(language)).tag($0) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: band)
            .accessibilityIdentifier("grade.band")
            if let hue = spec("hue"), let saturation = spec("sat") {
                let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
                layout {
                    wheel(hue: hue, saturation: saturation)
                        .frame(width: 104, height: 104)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(language.text("Color wheel hue", "色轮色相"))
                        .accessibilityValue("\(Int(model.number(hue).rounded()))°")
                        .accessibilityAdjustableAction { direction in
                            let step = hue.step ?? 1
                            let value = model.number(hue) + (direction == .increment ? step : -step)
                            let bounded = min(hue.max ?? 360, max(hue.min ?? 0, value))
                            model.stageGrade([.init(op: "set", id: hue.id, value: .number(bounded))], language: language)
                        }
                        .accessibilityIdentifier("grade.wheel")
                    VStack(alignment: .leading, spacing: 2) {
                        slider(hue, name: language.text("Hue", "色相"), suffix: "°")
                        slider(saturation, name: language.text("Saturation", "饱和度"), suffix: "%")
                    }
                }
            }
        }
        .padding(.horizontal, 3).padding(.vertical, 6)
    }

    private func spec(_ suffix: String) -> ControlSpec? {
        model.schema.controls.first { $0.id == "grading.\(band.rawValue).\(suffix)" }
    }

    private func slider(_ spec: ControlSpec, name: String, suffix: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int(model.number(spec).rounded()))\(suffix)").monospacedDigit().foregroundStyle(Color.studioInk)
            }
            .font(.caption.weight(.medium))
            if let scale = spec.parameterScale {
                ParameterSlider(value: Binding(get: { model.number(spec) }, set: { value in
                    model.stageGrade([EditOperationPayload(op: "set", id: spec.id, value: .number(value))], language: language)
                }), scale: scale, label: name, readout: spec.formattedNumber(model.number(spec)),
                   onEditingChanged: { model.interactive = $0 })
                    .accessibilityIdentifier("grade.\(spec.id)")
            }
        }
    }

    private func wheel(hue: ControlSpec, saturation: ControlSpec) -> some View {
        let hueMax = hue.max ?? 360
        let satMax = saturation.max ?? 100
        let angle = model.number(hue) / hueMax * 2 * .pi
        let fraction = model.number(saturation) / satMax
        let colors = (0...12).map { Color(hue: Double($0) / 12, saturation: 0.9, brightness: 0.92) }
        return GeometryReader { geometry in
            let radius = min(geometry.size.width, geometry.size.height) / 2 - 6
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            ZStack {
                Circle().fill(AngularGradient(colors: colors, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center,
                                             startRadius: 0, endRadius: radius))
                Circle().strokeBorder(.black.opacity(0.15), lineWidth: 0.75)
                Circle().stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 0.75, dash: [2, 3]))
                    .frame(width: radius, height: radius)
                ForEach(0..<12) { index in
                    Capsule().fill(.white.opacity(index.isMultiple(of: 3) ? 0.95 : 0.65))
                        .frame(width: 1, height: index.isMultiple(of: 3) ? 6 : 3)
                        .offset(y: -(radius - 4)).rotationEffect(.degrees(Double(index) * 30))
                }
                Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 12, height: 12)
                    .background(Circle().stroke(.black, lineWidth: 2))
                    .offset(x: cos(angle) * radius * fraction, y: sin(angle) * radius * fraction)
            }
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                guard radius > 0 else { return }
                let dx = drag.location.x - center.x
                let dy = drag.location.y - center.y
                let distance = hypot(dx, dy)
                let turn = atan2(dy, dx) / (2 * .pi)
                let currentHue = model.number(hue)
                let currentSaturation = model.number(saturation)
                let degrees = distance < 1 ? currentHue : ((turn < 0 ? turn + 1 : turn) * hueMax).rounded()
                let amount = (min(1, distance / radius) * satMax).rounded()
                model.interactive = true
                guard degrees != currentHue || amount != currentSaturation else { return }
                saturation.parameterScale?.signal(from: currentSaturation, to: amount)
                model.stageGrade([.init(op: "set", id: hue.id, value: .number(degrees)),
                                  .init(op: "set", id: saturation.id, value: .number(amount))], language: language)
            }.onEnded { _ in model.interactive = false })
        }
        .onDisappear { model.interactive = false }
    }
}
