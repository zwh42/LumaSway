import SwiftUI

/// Full Pro Mode darkroom inspector:
/// - Real 32-bin multi-channel RGB + Luminance Histogram
/// - Light & Presence (Exposure, Contrast, Highlights, Shadows, Whites, Blacks, Dehaze, Clarity, Texture)
/// - White Balance & Color (Warmth, Tint, Vibrance, Saturation)
/// - 8-Band HSL Color Mixer with color dot selectors
/// - 3-Way Color Grading (Shadows / Midtones / Highlights Hue & Amount + Balance)
/// - 4-Channel Monotone Tone Curves (RGB / R / G / B)
/// - Film & Effects (Vignette, Grain, Fade)
/// - Detail & LUT (Sharpness, Denoise, LUT)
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
    @State private var selectedCurveChannel: CurveChannel = .master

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
                    ManualSlider(vm: vm, id: "light.exposure")
                    ManualSlider(vm: vm, id: "light.contrast")
                    ManualSlider(vm: vm, id: "light.highlights")
                    ManualSlider(vm: vm, id: "light.shadows")
                    ManualSlider(vm: vm, id: "light.whites")
                    ManualSlider(vm: vm, id: "light.rolloff")
                    ManualSlider(vm: vm, id: "light.blacks")
                }
            }

            adjustmentSection(vm.strings.sectionColor, icon: "drop", isExpanded: $expandColor) {
                VStack(spacing: 11) {
                    ForEach(ManualAdjustment.color(raw: vm.inspect?.isRaw == true), id: \.self) { id in
                        ManualSlider(vm: vm, id: id)
                    }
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
                    ManualSlider(vm: vm, id: "light.dehaze")
                    ManualSlider(vm: vm, id: "detail.clarity")
                    ManualSlider(vm: vm, id: "detail.texture")

                    ManualSlider(vm: vm, id: "effects.vignette")
                    ManualSlider(vm: vm, id: "effects.grain")
                    ManualSlider(vm: vm, id: "effects.fade")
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
        .disabled(!vm.canAdjust)
    }

    // MARK: - 8-Band HSL Color Mixer

    private var hslMixerContent: some View {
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
                            ChannelSwatch(color: InspectorSidebarView.hslColor(band), selected: isSelected, diameter: 14)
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

            ManualSlider(vm: vm, id: "\(prefix).hue")
            ManualSlider(vm: vm, id: "\(prefix).sat")
            ManualSlider(vm: vm, id: "\(prefix).lum")
        }
    }

    // MARK: - 3-Way Color Grading

    private var colorGradingContent: some View {
        ColorGradingWheelView(vm: vm)
    }

    // MARK: - 4-Channel Tone Curves

    private var toneCurveContent: some View {
        let accent = InspectorSidebarView.curveChannelColor(selectedCurveChannel)

        return VStack(spacing: 10) {
            ToneCurveEditorView(
                points: $vm.draftRecipe[selectedCurveChannel],
                accentColor: accent,
                sourceHistogram: vm.stats?.curveHistogram(selectedCurveChannel) ?? [],
                strings: vm.strings,
                onLiveChange: { vm.requestInteractiveRender() },
                onCommit: { vm.commitCurve(channel: selectedCurveChannel, points: $0) }
            )
            .id(selectedCurveChannel.controlId)

            HStack(spacing: 12) {
                ForEach(CurveChannel.allCases) { ch in
                    let isSelected = selectedCurveChannel == ch
                    let dotColor = InspectorSidebarView.curveChannelColor(ch)
                    Button {
                        selectedCurveChannel = ch
                    } label: {
                        ChannelSwatch(color: dotColor, selected: isSelected, diameter: 22)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ch.label)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .help(ch.label)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Detail & LUT

    private var detailAndLutContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            ManualSlider(vm: vm, id: "detail.sharpness")
            ManualSlider(vm: vm, id: "detail.denoise")
            ManualSlider(vm: vm, id: "detail.waveletDenoise")
            ManualSlider(vm: vm, id: "detail.bandTexture")

            Divider().overlay(Color.white.opacity(0.06))

            HStack {
                Label("LUT", systemImage: "cube")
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

            FilmChooser(zh: vm.language == .zhCN) { film in
                Task { await vm.previewFilm(film) }
            }.disabled(vm.readingLook || !vm.canAdjust || vm.isGeneratingAI)

            if let luts = vm.inspect?.luts, !luts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button(vm.strings.noLutSelected, systemImage: "nosign") {
                                vm.selectLut(sha256: nil, strength: 0)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .tint(vm.draftRecipe.lookLut == nil ? StudioStyle.tint : .secondary)

                            ForEach(luts) { lut in
                                Button(lut.name, systemImage: vm.draftRecipe.lookLut?.sha256 == lut.sha256 ? "checkmark" : "cube") {
                                    vm.selectLut(sha256: lut.sha256, strength: vm.draftRecipe.lookLut?.strength ?? 0.85)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .tint(vm.draftRecipe.lookLut?.sha256 == lut.sha256 ? StudioStyle.tint : .secondary)
                            }
                        }
                    }

                    LUTStrengthSlider(vm: vm)
                }
            }
        }
    }

    // MARK: - Geometry

    private var geometryContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            ManualSlider(vm: vm, id: "geometry.straighten")
            LensCorrectionControls(vm: vm)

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
                .tint(vm.draftRecipe.geometryFlipH ? StudioStyle.tint : .secondary)

                Button(vm.strings.flipV, systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                    vm.toggleFlip(horizontal: false)
                }
                .tint(vm.draftRecipe.geometryFlipV ? StudioStyle.tint : .secondary)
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
                Label(vm.strings.histogramTitle, systemImage: "chart.bar.xaxis")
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
}
