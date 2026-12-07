import SwiftUI

/// Full Pro Mode darkroom inspector:
/// - Real 32-bin multi-channel RGB + Luminance Histogram
/// - Light & Presence (Exposure, Contrast, Highlights, Shadows, Whites, Blacks, Dehaze, Clarity, Texture)
/// - White Balance & Color (Warmth, Tint, Vibrance, Saturation)
/// - 8-Band HSL Color Mixer with color dot selectors
/// - 3-Way Color Grading (Shadows / Midtones / Highlights Hue & Amount + Balance)
/// - 4-Channel Monotone Tone Curves (RGB / R / G / B)
/// - Film & Effects (Vignette, Grain, Fade)
/// - Detail & 3D LUT (Sharpness, Denoise, .cube LUT)
/// - Geometry (Rotate 90°, Flip H/V, Free Straighten, Aspect Crop)
/// - Revision History.
public struct ProPanelView: View {
    @Bindable var vm: EditorViewModel

    @State private var expandLight = true
    @State private var expandColor = false
    @State private var expandHsl = false
    @State private var expandGrading = false
    @State private var expandCurve = false
    @State private var expandEffects = false
    @State private var expandDetail = false
    @State private var expandGeometry = false
    @State private var expandHistory = false

    @State private var selectedHslBand: HslBandKey = .orange
    @State private var selectedGradingZone: GradingZone = .shadows
    @State private var selectedCurveChannel: CurveChannel = .master
    @State private var lutStrengthDraft: Double = 0.85

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let stats = vm.stats {
                rgbHistogramCard(stats)
                    .environment(\.colorScheme, .dark)
            }

            adjustmentSection(vm.strings.sectionLight, icon: "sun.max", isExpanded: $expandLight) {
                VStack(spacing: 11) {
                    proSlider("light.exposure", value: $vm.draftRecipe.lightExposure, range: -5...5, fmt: "%+.2f EV")
                    proSlider("light.contrast", value: $vm.draftRecipe.lightContrast, range: -100...100)
                    proSlider("light.highlights", value: $vm.draftRecipe.lightHighlights, range: -100...100)
                    proSlider("light.shadows", value: $vm.draftRecipe.lightShadows, range: -100...100)
                    proSlider("light.whites", value: $vm.draftRecipe.lightWhites, range: -100...100)
                    proSlider("light.blacks", value: $vm.draftRecipe.lightBlacks, range: -100...100)
                }
            }

            adjustmentSection(vm.strings.sectionColor, icon: "drop", isExpanded: $expandColor) {
                VStack(spacing: 11) {
                    if vm.inspect?.isRaw != true {
                        proSlider("color.warmth", value: $vm.draftRecipe.colorWarmth, range: -100...100, style: .warmth)
                        proSlider("color.tint", value: $vm.draftRecipe.colorTint, range: -100...100, style: .tint)
                    }
                    proSlider("color.vibrance", value: $vm.draftRecipe.colorVibrance, range: -100...100)
                    proSlider("color.saturation", value: $vm.draftRecipe.colorSaturation, range: -100...100)
                }
            }

            adjustmentSection(vm.strings.sectionHsl, icon: "slider.horizontal.3", isExpanded: $expandHsl) {
                hslMixerContent
            }

            adjustmentSection(vm.strings.sectionGrading, icon: "circle.hexagongrid", isExpanded: $expandGrading) {
                colorGradingContent
            }

            adjustmentSection(vm.strings.sectionCurve, icon: "point.topleft.down.to.point.bottomright.curvepath", isExpanded: $expandCurve) {
                toneCurveContent
            }

            adjustmentSection(vm.strings.sectionEffects, icon: "camera.filters", isExpanded: $expandEffects) {
                VStack(spacing: 11) {
                    proSlider("light.dehaze", value: $vm.draftRecipe.lightDehaze, range: -100...100)
                    proSlider("detail.clarity", value: $vm.draftRecipe.detailClarity, range: -100...100)
                    proSlider("detail.texture", value: $vm.draftRecipe.detailTexture, range: -100...100)

                    proSlider("effects.vignette", value: $vm.draftRecipe.effectsVignette, range: -100...100)
                    proSlider("effects.grain", value: $vm.draftRecipe.effectsGrain, range: 0...100, fmt: "%.0f", style: .fillFromStart)
                    proSlider("effects.fade", value: $vm.draftRecipe.effectsFade, range: 0...100, fmt: "%.0f", style: .fillFromStart)
                }
            }

            adjustmentSection(vm.strings.sectionDetailLut, icon: "viewfinder", isExpanded: $expandDetail) {
                detailAndLutContent
            }

            adjustmentSection(vm.strings.sectionGeometry, icon: "crop.rotate", isExpanded: $expandGeometry) {
                geometryContent
            }

            adjustmentSection(vm.strings.sectionHistory, icon: "clock.arrow.circlepath", isExpanded: $expandHistory) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(vm.history.reversed()) { rev in
                        HStack {
                            Text("Rev \(rev.revision)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(rev.revision == vm.inspect?.currentRevision ? StudioStyle.tint : Color.primary.opacity(0.48))
                            Text(rev.summary ?? rev.kind)
                                .font(.system(size: 11))
                                .foregroundStyle(Color.primary.opacity(0.82))
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }
        }
        .onAppear {
            if let s = vm.draftRecipe.lookLut?.strength {
                lutStrengthDraft = s
            }
        }
    }

    // MARK: - 8-Band HSL Color Mixer

    private var hslMixerContent: some View {
        let accent = hslColor(selectedHslBand)
        let prefix = "hsl.\(selectedHslBand.rawValue)"

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                ForEach(HslBandKey.allCases) { band in
                    let isSelected = selectedHslBand == band
                    let isMod = vm.draftRecipe.hsl[band].isModified
                    Button {
                        selectedHslBand = band
                    } label: {
                        VStack(spacing: 3) {
                            Circle()
                                .fill(hslColor(band))
                                .frame(width: isSelected ? 18 : 14, height: isSelected ? 18 : 14)
                                .overlay(
                                    Circle().stroke(Color.primary, lineWidth: isSelected ? 2 : 0)
                                )
                            Circle()
                                .fill(isMod ? Color.primary.opacity(0.85) : Color.clear)
                                .frame(width: 3, height: 3)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(isSelected ? Color.primary.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(band.label(for: vm.language))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help(band.label(for: vm.language))
                }
            }

            proSlider("\(prefix).hue", value: $vm.draftRecipe.hsl[selectedHslBand].hue, range: -100...100, style: .colorAccent(accent))
            proSlider("\(prefix).sat", value: $vm.draftRecipe.hsl[selectedHslBand].sat, range: -100...100, style: .colorAccent(accent))
            proSlider("\(prefix).lum", value: $vm.draftRecipe.hsl[selectedHslBand].lum, range: -100...100, style: .colorAccent(accent))
        }
    }

    private func hslColor(_ band: HslBandKey) -> Color {
        switch band {
        case .red: Color(red: 0.92, green: 0.28, blue: 0.28)
        case .orange: Color(red: 0.96, green: 0.56, blue: 0.20)
        case .yellow: Color(red: 0.94, green: 0.82, blue: 0.24)
        case .green: Color(red: 0.30, green: 0.78, blue: 0.42)
        case .aqua: Color(red: 0.22, green: 0.78, blue: 0.80)
        case .blue: Color(red: 0.28, green: 0.54, blue: 0.96)
        case .purple: Color(red: 0.62, green: 0.38, blue: 0.92)
        case .magenta: Color(red: 0.90, green: 0.32, blue: 0.68)
        }
    }

    // MARK: - 3-Way Color Grading

    private var colorGradingContent: some View {
        let prefix = "grading.\(selectedGradingZone.rawValue)"
        let wheelHue = vm.draftRecipe.grading[selectedGradingZone].hue
        let swatch = Color(hue: wheelHue / 360.0, saturation: 0.75, brightness: 0.92)

        return VStack(alignment: .leading, spacing: 11) {
            Picker("Zone", selection: $selectedGradingZone) {
                ForEach(GradingZone.allCases) { zone in
                    Text(zone.label(for: vm.language)).tag(zone)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            proSlider("\(prefix).hue", value: $vm.draftRecipe.grading[selectedGradingZone].hue, range: 0...360, fmt: "%.0f°", style: .rainbowHue)
            proSlider("\(prefix).sat", value: $vm.draftRecipe.grading[selectedGradingZone].sat, range: 0...100, fmt: "%.0f", style: .colorAccent(swatch))
            Divider().overlay(Color.white.opacity(0.06))
            proSlider("grading.balance", value: $vm.draftRecipe.grading.balance, range: -100...100)
        }
    }

    // MARK: - 4-Channel Tone Curves

    private var toneCurveContent: some View {
        let accent: Color = switch selectedCurveChannel {
        case .master: StudioStyle.tint
        case .red: Color(red: 0.95, green: 0.32, blue: 0.32)
        case .green: Color(red: 0.30, green: 0.84, blue: 0.45)
        case .blue: Color(red: 0.32, green: 0.58, blue: 0.98)
        }

        return VStack(alignment: .leading, spacing: 10) {
            Picker("Channel", selection: $selectedCurveChannel) {
                ForEach(CurveChannel.allCases) { ch in
                    Text(ch.label).tag(ch)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ToneCurveEditorView(
                points: $vm.draftRecipe[selectedCurveChannel],
                accentColor: accent,
                strings: vm.strings,
                onLiveChange: { vm.requestInteractiveRender() },
                onCommit: { vm.commitCurve(channel: selectedCurveChannel, points: $0) }
            )
        }
    }

    // MARK: - Detail & 3D LUT

    private var detailAndLutContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            proSlider("detail.sharpness", value: $vm.draftRecipe.detailSharpness, range: 0...100, fmt: "%.0f", style: .fillFromStart)
            proSlider("detail.denoise", value: $vm.draftRecipe.detailDenoise, range: 0...100, fmt: "%.0f", style: .fillFromStart)

            Divider().overlay(Color.white.opacity(0.06))

            HStack {
                Text("3D .cube LUT")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.85))
                Spacer()
                Button(vm.strings.importLut, systemImage: "square.and.arrow.down") {
                    vm.importLutPanel()
                }
                .font(.system(size: 11))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let luts = vm.inspect?.luts, !luts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button(vm.strings.noLutSelected) {
                                vm.selectLut(sha256: nil, strength: 0)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(vm.draftRecipe.lookLut == nil ? .orange : .secondary)

                            ForEach(luts) { lut in
                                Button(lut.name) {
                                    lutStrengthDraft = vm.draftRecipe.lookLut?.strength ?? 0.85
                                    vm.selectLut(sha256: lut.sha256, strength: lutStrengthDraft)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .tint(vm.draftRecipe.lookLut?.sha256 == lut.sha256 ? .orange : .secondary)
                            }
                        }
                    }

                    if let active = vm.draftRecipe.lookLut {
                        PrecisionSliderRow(
                            title: vm.strings.lutStrength,
                            value: $lutStrengthDraft,
                            range: 0...1,
                            defaultValue: 0,
                            format: "%.2f",
                            trackStyle: .fillFromStart,
                            onLiveChange: {
                                vm.draftRecipe.lookLut?.strength = lutStrengthDraft
                                vm.requestInteractiveRender()
                            },
                            onCommit: { vm.selectLut(sha256: active.sha256, strength: $0) },
                            onReset: {
                                lutStrengthDraft = 0
                                vm.selectLut(sha256: active.sha256, strength: 0)
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Geometry

    private var geometryContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            proSlider("geometry.straighten", value: $vm.draftRecipe.geometryStraighten, range: -45...45, fmt: "%+.1f°")

            HStack(spacing: 6) {
                Button(vm.strings.rotateLeft, systemImage: "rotate.left") { vm.rotate(deltaClockwise: 270) }
                Button(vm.strings.rotateRight, systemImage: "rotate.right") { vm.rotate(deltaClockwise: 90) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(spacing: 6) {
                Button(vm.strings.flipH, systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                    vm.toggleFlip(horizontal: true)
                }
                .tint(vm.draftRecipe.geometryFlipH ? .orange : .secondary)

                Button(vm.strings.flipV, systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                    vm.toggleFlip(horizontal: false)
                }
                .tint(vm.draftRecipe.geometryFlipV ? .orange : .secondary)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(vm.strings.cropPhoto, systemImage: "crop") { vm.startCropping() }
                .disabled(vm.inspect?.readOnly != false)
        }
    }

    // MARK: - Multi-Channel RGB + Luminance Histogram

    private func rgbHistogramCard(_ stats: ImageStats) -> some View {
        let maxVal = max(
            stats.histogramR32.max() ?? 0.01,
            stats.histogramG32.max() ?? 0.01,
            stats.histogramB32.max() ?? 0.01,
            stats.histogramLuma32.max() ?? 0.01,
            0.01
        )

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(vm.strings.histogramTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.75))
                Spacer()
                Text(String(format: "%@ %.1f%% · %@ %.1f%%",
                            vm.strings.shadowClip, stats.shadowClipRatio * 100,
                            vm.strings.highlightClip, stats.highlightClipRatio * 100))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(stats.highlightClipRatio > 0.05 ? StudioStyle.tint : Color.primary.opacity(0.45))
            }

            Canvas { ctx, size in
                let waves: [([Float], Color, Color)] = [
                    (stats.histogramR32, Color.red.opacity(0.22), Color.red.opacity(0.65)),
                    (stats.histogramG32, Color.green.opacity(0.20), Color.green.opacity(0.60)),
                    (stats.histogramB32, Color.blue.opacity(0.24), Color.blue.opacity(0.70)),
                    (stats.histogramLuma32, Color.white.opacity(0.14), Color.white.opacity(0.75))
                ]
                for (bins, fill, stroke) in waves {
                    guard bins.count > 1 else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for (idx, v) in bins.enumerated() {
                        let x = CGFloat(idx) / CGFloat(bins.count - 1) * size.width
                        let y = size.height - CGFloat(v / maxVal) * (size.height - 4)
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    ctx.fill(path, with: .color(fill))
                    ctx.stroke(path, with: .color(stroke), lineWidth: 1)
                }
            }
            .frame(height: 62)
        }
        .padding(11)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 0.6))
    }

    // MARK: - Helpers

    private func adjustmentSection<Content: View>(
        _ title: String, icon: String,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        DisclosureGroup(isExpanded: isExpanded) {
            content()
                .padding(.top, 10)
        } label: {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(Color.primary.opacity(0.92))
        }
        .padding(12)
        .background(Color.primary.opacity(0.042), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.075), lineWidth: 0.6))
    }

    private func proSlider(
        _ id: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        fmt: String = "%+.0f",
        style: SliderTrackStyle = .centeredNeutral
    ) -> some View {
        let spec = vm.controlSpec(for: id)
        return PrecisionSliderRow(
            title: spec?.label.text(for: vm.language) ?? id,
            hint: spec?.hint.text(for: vm.language) ?? "",
            step: spec?.step,
            value: value,
            range: range,
            defaultValue: 0,
            format: fmt,
            trackStyle: style,
            onLiveChange: { vm.requestInteractiveRender() },
            onCommit: { vm.commitScalarChange(id: id, value: $0) },
            onReset: { vm.resetControl(id: id) }
        )
    }
}
