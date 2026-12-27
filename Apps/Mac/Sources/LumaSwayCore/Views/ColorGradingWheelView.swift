import SwiftUI

/// Direct interactive 2D 3-Way Color Grading Wheel (Shadows / Midtones / Highlights)
/// for macOS darkroom editing: drag the puck directly inside the color spectrum to set
/// Hue (angle) + Amount (radius) simultaneously, or double-click to reset the active zone.
public struct ColorGradingWheelView: View {
    @Bindable var vm: EditorViewModel
    private let selection: Binding<GradingZone>?
    @State private var localZone: GradingZone = .shadows
    private var selectedZone: GradingZone {
        get { selection?.wrappedValue ?? localZone }
        nonmutating set {
            if let selection { selection.wrappedValue = newValue }
            else { localZone = newValue }
        }
    }
    @State private var isDragging = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(vm: EditorViewModel, selection: Binding<GradingZone>? = nil) {
        self.vm = vm
        self.selection = selection
    }

    private var activeHue: Double {
        vm.draftRecipe.grading[selectedZone].hue
    }

    private var activeSat: Double {
        vm.draftRecipe.grading[selectedZone].sat
    }

    public var body: some View {
        let swatchColor = Color(
            hue: activeHue / 360.0,
            saturation: max(0.12, activeSat / 100.0),
            brightness: 0.94
        )
        let zh = vm.language == .zhCN

        VStack(spacing: 10) {
            // Compact icon-led zone selector with live color-dot indicators
            HStack(spacing: 5) {
                ForEach(GradingZone.allCases) { zone in
                    let isSelected = selectedZone == zone
                    let wheel = vm.draftRecipe.grading[zone]
                    let hasTint = wheel.sat > 0
                    let dotColor = Color(
                        hue: wheel.hue / 360.0,
                        saturation: min(1.0, max(0.35, wheel.sat / 100.0)),
                        brightness: 0.96
                    )

                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            selectedZone = zone
                        }
                    } label: {
                        HStack(spacing: 5) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 4) {
                                    Image(systemName: zoneSymbol(zone))
                                        .font(.system(size: 11, weight: .medium))
                                        .accessibilityHidden(true)
                                    Text(zone.label(for: vm.language))
                                }.fixedSize()
                                Text(zone.label(for: vm.language)).fixedSize()
                                Text(zoneShortLabel(zone))
                            }
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            if hasTint {
                                Circle()
                                    .fill(dotColor)
                                    .frame(width: 6, height: 6)
                                    .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 0.5))
                            } else if wheel.hue != 0 {
                                Circle().frame(width: 4, height: 4)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? StudioStyle.onTint : Color.primary.opacity(0.9))
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? StudioStyle.tint : Color.primary.opacity(0.07))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(isSelected ? StudioStyle.tint.opacity(0.45) : Color.clear, lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(zone.label(for: vm.language))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help(zone.label(for: vm.language))
                }
            }

            // Interactive 2D Color Wheel
            ZStack {
                wheelCanvas(swatchColor: swatchColor)
                    .frame(width: 156, height: 156)

                // Top-right micro reset icon when zone is tinted
                if activeSat != 0 || activeHue != 0 {
                    VStack {
                        HStack {
                            Spacer()
                            Button {
                                vm.resetColorGradingZone(selectedZone)
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 26, height: 26)
                                    .background(Color.primary.opacity(0.08), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(zh ? "重置当前色轮" : "Reset active wheel")
                            .help(zh ? "重置当前色轮" : "Reset active wheel")
                        }
                        Spacer()
                    }
                    .frame(width: 178, height: 156)
                }
            }
            .frame(maxWidth: .infinity)

            let prefix = "grading.\(selectedZone.rawValue)"
            ManualSlider(vm: vm, id: prefix + ".hue", shortTitle: zh ? "色相" : "Hue")
            ManualSlider(vm: vm, id: prefix + ".sat", shortTitle: zh ? "染色强度" : "Amount")
            ManualSlider(vm: vm, id: "grading.balance")
        }
    }

    private func wheelCanvas(swatchColor: Color) -> some View {
        let angle = activeHue / 360.0 * 2.0 * .pi
        let fraction = min(1.0, max(0.0, activeSat / 100.0))
        let spectrumColors = (0...12).map {
            Color(hue: Double($0) / 12.0, saturation: 0.88, brightness: 0.90)
        }

        return GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2.0 - 8.0
            let center = CGPoint(x: geo.size.width / 2.0, y: geo.size.height / 2.0)
            let puckOffset = CGSize(
                width: cos(angle) * radius * fraction,
                height: sin(angle) * radius * fraction
            )

            ZStack {
                // Full color spectrum disc
                Circle()
                    .fill(AngularGradient(colors: spectrumColors, center: .center))

                // Soft neutral center wash so 0% sat sits at neutral gray/white
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(white: 0.24, opacity: 0.96),
                                Color(white: 0.24, opacity: 0.58),
                                Color(white: 0.24, opacity: 0.0)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: radius
                        )
                    )

                // Subtle 50% dashed guide ring & outer rim
                Circle()
                    .stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 0.7, dash: [2.5, 3]))
                    .frame(width: radius, height: radius)
                Circle()
                    .strokeBorder(Color.white.opacity(0.22), lineWidth: 1.0)

                // Cardinal degree ticks (12 clock positions)
                ForEach(0..<12, id: \.self) { index in
                    Capsule()
                        .fill(Color.white.opacity(index.isMultiple(of: 3) ? 0.72 : 0.34))
                        .frame(width: 1, height: index.isMultiple(of: 3) ? 5 : 3)
                        .offset(y: -(radius - 4))
                        .rotationEffect(.degrees(Double(index) * 30))
                }

                // Vector tether from center to puck when tinted
                if fraction > 0.01 {
                    Path { path in
                        path.move(to: CGPoint(x: radius, y: radius))
                        path.addLine(to: CGPoint(
                            x: radius + puckOffset.width,
                            y: radius + puckOffset.height
                        ))
                    }
                    .stroke(Color.white.opacity(0.65), lineWidth: 1.2)
                }

                // Center anchor dot
                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 4, height: 4)

                // Draggable color puck
                Circle()
                    .fill(fraction > 0.01 ? swatchColor : Color.white.opacity(0.85))
                    .frame(width: isDragging ? 18 : 15, height: isDragging ? 18 : 15)
                    .overlay(Circle().stroke(Color.white, lineWidth: 2.2))
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                    .offset(puckOffset)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: isDragging)
            }
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { drag in
                        isDragging = true
                        movePuck(drag.location, center: center, radius: radius)
                        vm.requestInteractiveRender()
                    }
                    .onEnded { drag in
                        isDragging = false
                        movePuck(drag.location, center: center, radius: radius)
                        vm.commitColorGradingWheel(zone: selectedZone, hue: activeHue, sat: activeSat)
                    }
                    .exclusively(before:
                        SpatialTapGesture(count: 2).onEnded { _ in vm.resetColorGradingZone(selectedZone) }
                            .exclusively(before: SpatialTapGesture().onEnded { tap in
                                movePuck(tap.location, center: center, radius: radius)
                                vm.commitColorGradingWheel(zone: selectedZone, hue: activeHue, sat: activeSat)
                            })
                    )
            )
            .help(vm.language == .zhCN ? "拖动调整颜色，双击复原" : "Drag to tint. Double-click to reset.")
        }
    }

    private func movePuck(_ location: CGPoint, center: CGPoint, radius: CGFloat) {
        guard radius > 0 else { return }
        let dx = location.x - center.x
        let dy = location.y - center.y
        let dist = hypot(dx, dy)
        let turn = atan2(dy, dx) / (2 * .pi)
        if dist >= 1.5 {
            vm.draftRecipe.grading[selectedZone].hue = ((turn < 0 ? turn + 1 : turn) * 360).rounded()
        }
        vm.draftRecipe.grading[selectedZone].sat = (min(1, dist / radius) * 100).rounded()
    }

    private func zoneSymbol(_ zone: GradingZone) -> String {
        switch zone {
        case .shadows: "moon"
        case .midtones: "circle.lefthalf.filled"
        case .highlights: "sun.max"
        }
    }

    private func zoneShortLabel(_ zone: GradingZone) -> String {
        switch (zone, vm.language) {
        case (.shadows, .zhCN): "暗部"
        case (.midtones, .zhCN): "中间"
        case (.highlights, .zhCN): "高光"
        case (.shadows, .en): "Shad"
        case (.midtones, .en): "Mid"
        case (.highlights, .en): "High"
        }
    }
}
