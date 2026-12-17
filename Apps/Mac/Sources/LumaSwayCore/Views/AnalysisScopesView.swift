import CoreGraphics
import SwiftUI

/// Native Zen darkroom Analysis & Scopes Inspector:
/// - Single-photo & Dual-photo Reference Comparison modes
/// - Tonal Key & Adams 11-zone exposure distribution + Warmth / CCT
/// - OKLab dominant palette & focal accent swatches
/// - 36-bin Hue Wheel + Color Harmony classification
/// - Shadows / Midtones / Highlights CIE Lab bias & Split-Tone separation
/// - 6D Aesthetic Radar (overlaid Current vs Reference in Compare mode)
/// - Broadcast Scopes (Luma Waveform, RGB Parade, CbCr Vectorscope with 123° skin line)
/// - Verified Portrait Skin-Tone diagnostics
/// - Composition Orientation Rose, Rule-of-Thirds CoM, 3x3 brightness grid & Horizon Straighten.
public struct AnalysisScopesView: View {
    @Bindable var vm: EditorViewModel
    @State private var matchingReference = false
    @State private var gradingSeries = false
    @State private var intent = "documentary"

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    private var activeAnalysis: PhotoAnalysisData? {
        switch vm.analysisMode {
        case .current, .compare:
            return vm.analysisEnvelope?.analysis
        case .reference:
            return vm.referenceCompare?.reference
        }
    }

    private var activeScopes: BroadcastScopesData? {
        switch vm.analysisMode {
        case .current, .compare:
            return vm.analysisEnvelope?.scopes
        case .reference:
            return vm.referenceCompare?.referenceScopes
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            modeToolbarCard

            if vm.isAnalyzing && activeAnalysis == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(vm.language == .zhCN ? "正在运行色彩与示波器分析…" : "Running photographic analysis…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(13)
                .background(cardBackground)
            } else if vm.analysisMode == .reference && vm.referenceCompare == nil {
                emptyReferenceCard
            } else if let analysis = activeAnalysis {
                if vm.analysisMode == .compare, let cmp = vm.referenceCompare {
                    referenceDiffCard(cmp)
                } else if vm.analysisMode == .compare {
                    emptyReferenceCard
                }

                if let layout = analysis.composition.colorLayout {
                    layoutCard(layout, analysis: analysis)
                }
                tonalZonesCard(analysis.tonal)
                paletteCard(analysis.palette)
                hueWheelHarmonyCard(analysis.harmony, palette: analysis.palette)
                zoneBiasCard(analysis.zoneBias)
                radarCard(
                    current: analysis.radar,
                    reference: vm.analysisMode == .compare ? vm.referenceCompare?.reference.radar : nil,
                    deltas: vm.analysisMode == .compare ? vm.referenceCompare?.diff.radarDeltas : nil
                )
                if let scopes = activeScopes {
                    broadcastScopesCard(scopes)
                }
                if let skin = analysis.skin {
                    skinToneCard(skin)
                }
                compositionCard(analysis.composition)
            }
        }
        // Only the scope cards have a fixed dark surface. Sheets follow the window.
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $gradingSeries) {
            if let project = vm.inspect {
                SeriesGradeSheet(project: project, controls: vm.controls, lang: vm.language)
            }
        }
        .sheet(isPresented: $matchingReference) { LearnLookSheet(vm: vm, mode: .match) }
    }

    // MARK: - Top Mode & Reference Toolbar

    private var modeToolbarCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 4) {
                modePill(.current, title: vm.strings.analysisCurrent, icon: "photo")
                modePill(.reference, title: vm.strings.analysisReference, icon: "photo.on.rectangle")
                modePill(.compare, title: vm.strings.analysisCompare, icon: "square.split.2x1")
            }
            .padding(3)
            .background(Color.black.opacity(0.28), in: Capsule())

            HStack(spacing: 8) {
                Button(vm.strings.pickReference, systemImage: "photo.on.rectangle.angled") {
                    vm.pickReferencePhotoPanel()
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.bordered)
                .controlSize(.small)

                if vm.referencePhotoURL != nil {
                    Button(vm.strings.clearReference, systemImage: "xmark.circle") {
                        vm.clearReferencePhoto()
                    }
                    .font(.system(size: 11))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer()

                Button {
                    vm.refreshAnalysis(includeScopes: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(vm.strings.refreshAnalysis)
                .help(vm.strings.refreshAnalysis)
                .disabled(vm.isAnalyzing)
            }

            if let project = vm.inspect {
                Button(vm.language == .zhCN ? "以当前项目为代表作调色" : "Grade a series from this project",
                       systemImage: "square.stack") { gradingSeries = true }
                    .controlSize(.small)
                    .disabled(!vm.canAdjust || vm.isGeneratingAI || vm.draftRecipe != project.recipe)
            }

            if let url = vm.referencePhotoURL {
                Button(vm.language == .zhCN ? "固定参考图到画布" : "Pin reference beside canvas",
                       systemImage: "rectangle.split.2x1") { vm.studioReference = .file(url) }
                    .controlSize(.small)
                HStack(spacing: 5) {
                    Image(systemName: "link")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white)
                    Text(url.lastPathComponent)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button(LessonMode.match.title(vm.language == .zhCN)) { matchingReference = true }
                        .controlSize(.small)
                        .disabled(!vm.canAdjust || vm.isGeneratingAI || vm.readingLook)
                }
            }
        }
        .padding(11)
        .background(cardBackground)
    }

    private func modePill(_ mode: AnalysisDisplayMode, title: String, icon: String) -> some View {
        let active = vm.analysisMode == mode
        return Button {
            vm.analysisMode = mode
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Image(systemName: icon).font(.system(size: 11, weight: .medium))
                    Text(title)
                }
                .fixedSize()
                Text(title)
            }
            .font(.system(size: 11, weight: active ? .semibold : .medium))
            .lineLimit(1)
            .foregroundStyle(active ? .black : .white.opacity(0.8))
            .frame(maxWidth: .infinity, minHeight: 25)
            .background(active ? Color.white : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var emptyReferenceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(vm.strings.noReferenceHint)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.62))
                .lineSpacing(2)
            Button(vm.strings.pickReference, systemImage: "photo.badge.plus") {
                vm.pickReferencePhotoPanel()
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(.black)
            .controlSize(.small)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
    }

    // MARK: - Reference Diff Summary Card

    private func referenceDiffCard(_ cmp: ReferenceCompareEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                sectionHeading(vm.strings.diffCardTitle, icon: "square.split.2x1")
                Spacer()
                Text(cmp.reference.tonal.label.text(for: vm.language))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.white.opacity(0.14), in: Capsule())
            }

            HStack(spacing: 8) {
                deltaChip(
                    title: vm.language == .zhCN ? "明度差" : "ΔLuma",
                    value: String(format: "%+.0f%%", cmp.diff.meanLumaDelta * 100)
                )
                deltaChip(
                    title: vm.language == .zhCN ? "冷暖差" : "ΔWarm",
                    value: String(format: "%+.0f", cmp.diff.warmthDelta)
                )
                deltaChip(
                    title: vm.language == .zhCN ? "分离差" : "ΔSplit",
                    value: String(format: "%+.1f", cmp.diff.splitToneDelta)
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(cmp.diff.highlights.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: 6) {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4.5, height: 4.5)
                            .padding(.top, 5)
                        Text(line.text(for: vm.language))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineSpacing(2)
                    }
                }
            }

            #if !LUMASWAY_LOCAL_ADVISOR_ONLY
            Button(vm.strings.matchReferenceWithAi, systemImage: "sparkles") {
                vm.askAiToMatchReference()
            }
            .font(.system(size: 11.5, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(.black)
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .trailing)
            #endif
        }
        .padding(12)
        .background(cardBackground)
    }

    private func deltaChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.64))
            Text(value)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.9))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Tonal Key & Adams 11 Zones

    private func tonalZonesCard(_ tonal: TonalAnalysisData) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeading(vm.strings.tonalCardTitle, icon: "sun.max")
                Spacer()
                Text(tonal.label.text(for: vm.language))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
            }

            Text(tonal.description.text(for: vm.language))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.64))
                .lineSpacing(2)

            // 11-zone exposure bars (Zone 0..10)
            let maxZone = max(tonal.zones.max() ?? 0.01, 0.01)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(tonal.zones.enumerated()), id: \.offset) { idx, val in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(Color.white.opacity(0.22 + 0.65 * Double(idx) / 10.0))
                            .frame(height: max(3, CGFloat(val / maxZone) * 38))
                        Text("\(idx)")
                            .font(.system(size: 8.5).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.64))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 54, alignment: .bottom)
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .padding(.bottom, 4)
            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))

            // Warmth pointer bar + key telemetry
            VStack(spacing: 4) {
                GeometryReader { geo in
                    let norm = CGFloat((tonal.warmthScore + 100.0) / 200.0).clamped(to: 0...1)
                    ZStack(alignment: .leading) {
                        LinearGradient(
                            colors: [
                                Color(red: 0.28, green: 0.56, blue: 0.92),
                                Color.white.opacity(0.24),
                                Color(red: 0.96, green: 0.66, blue: 0.26)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(height: 4)
                        .clipShape(Capsule())

                        Circle()
                            .fill(.white)
                            .frame(width: 8, height: 8)
                            .offset(x: norm * max(0, geo.size.width - 8))
                    }
                }
                .frame(height: 8)

                HStack {
                    Text(String(format: "μ %.0f%% · σ %.0f%% · Span %.0f%%", tonal.meanLuma * 100, tonal.stdLuma * 100, tonal.lumaSpan * 100))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.64))
                    Spacer()
                    if let cct = tonal.approxCctKelvin {
                        Text("≈\(cct) K")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - OKLab Palette & Focal Accents

    private func paletteCard(_ swatches: [PaletteSwatchData]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionHeading(vm.strings.paletteCardTitle, icon: "paintpalette")

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(swatches.prefix(8)) { sw in
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(colorFromSrgb(sw.srgb))
                            .frame(width: 24, height: 24)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.white.opacity(0.18), lineWidth: 0.6))

                        VStack(alignment: .leading, spacing: 1.5) {
                            HStack(spacing: 4) {
                                Text(sw.hex)
                                    .font(.system(size: 10.5, weight: .semibold).monospaced())
                                    .foregroundStyle(.white.opacity(0.9))
                                if sw.isAccent {
                                    Text(vm.language == .zhCN ? "点睛" : "Focal")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.white, in: Capsule())
                                }
                            }
                            Text(String(format: "%.0f%% · H%.0f° S%.0f%%", sw.weight * 100, sw.hsl.first ?? 0, (sw.hsl.count > 1 ? sw.hsl[1] : 0) * 100))
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.64))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                    .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - 36-Bin Hue Wheel & Color Harmony

    private func hueWheelHarmonyCard(_ harmony: ColorHarmonyData, palette: [PaletteSwatchData]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                sectionHeading(vm.strings.hueWheelCardTitle, icon: "circle.dotted")
                Spacer()
                Text("\(harmony.label.text(for: vm.language)) · \(Int(round(harmony.score * 100)))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
            }

            HStack(spacing: 12) {
                Canvas { ctx, size in
                    let cx = size.width * 0.5
                    let cy = size.height * 0.5
                    let radius = min(cx, cy) - 4
                    let innerR = radius * 0.60
                    let maxBin = max(harmony.hueHist36.max() ?? 1, 1e-4)

                    for i in 0..<min(36, harmony.hueHist36.count) {
                        let frac = Double(harmony.hueHist36[i] / maxBin)
                        let a0 = Angle.degrees(Double(i * 10) - 90 + 1.2)
                        let a1 = Angle.degrees(Double((i + 1) * 10) - 90 - 1.2)
                        var p = Path()
                        p.addArc(center: CGPoint(x: cx, y: cy), radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
                        p.addArc(center: CGPoint(x: cx, y: cy), radius: innerR, startAngle: a1, endAngle: a0, clockwise: true)
                        p.closeSubpath()
                        let col = Color(hue: (Double(i) * 10.0 + 5.0) / 360.0, saturation: 0.72, brightness: 0.78)
                        ctx.fill(p, with: .color(col.opacity(0.14 + 0.86 * frac)))
                    }

                    // Dominant palette dots inside the wheel
                    for sw in palette.prefix(8) where sw.hsl.count >= 2 && sw.hsl[1] >= 0.08 {
                        let rad = (Double(sw.hsl[0]) - 90.0) * .pi / 180.0
                        let dist = innerR * 0.82 * CGFloat(sw.hsl[1])
                        let pt = CGPoint(x: cx + cos(rad) * dist, y: cy + sin(rad) * dist)
                        let dotR: CGFloat = sw.isAccent ? 4.5 : 3.5
                        let rect = CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)
                        ctx.fill(Path(ellipseIn: rect), with: .color(colorFromSrgb(sw.srgb)))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.85)), lineWidth: 1)
                    }

                    // The neutral needle stays visible over every hue.
                    if harmony.chromaticRatio >= 0.15, let meanHue = harmony.meanHueDegrees {
                        let rad = (Double(meanHue) - 90.0) * .pi / 180.0
                        var line = Path()
                        line.move(to: CGPoint(x: cx, y: cy))
                        line.addLine(to: CGPoint(x: cx + cos(rad) * (radius - 2), y: cy + sin(rad) * (radius - 2)))
                        ctx.stroke(line, with: .color(.black.opacity(0.7)), lineWidth: 3)
                        ctx.stroke(line, with: .color(.white), lineWidth: 1.5)
                    }
                }
                .frame(width: 112, height: 112)

                VStack(alignment: .leading, spacing: 5) {
                    Text(harmony.description.text(for: vm.language))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineSpacing(2)

                    Text(String(format: vm.language == .zhCN ? "有色像素 %.0f%% · 均值饱和 %.0f%%" : "Chromatic %.0f%% · Mean Sat %.0f%%", harmony.chromaticRatio * 100, harmony.meanSaturation * 100))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.64))

                    if !harmony.keyHues.isEmpty {
                        Text(harmony.keyHues.map { "\(Int(round($0)))°" }.joined(separator: " / "))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - Zone Color Bias (CIE Lab)

    private func zoneBiasCard(_ bias: ZoneColorBiasData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeading(vm.strings.zoneBiasCardTitle, icon: "drop")
                Spacer()
                Text(String(format: vm.language == .zhCN ? "分离 %.1f" : "Split %.1f", bias.splitToneDistance))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)
            }

            if let sh = bias.shadows {
                zoneBiasRow(title: vm.language == .zhCN ? "阴影" : "Shadows", entry: sh)
            }
            if let mid = bias.midtones {
                zoneBiasRow(title: vm.language == .zhCN ? "中间调" : "Midtones", entry: mid)
            }
            if let hi = bias.highlights {
                zoneBiasRow(title: vm.language == .zhCN ? "高光" : "Highlights", entry: hi)
            }
            zoneBiasRow(title: vm.language == .zhCN ? "整体" : "Overall", entry: bias.overall)
        }
        .padding(12)
        .background(cardBackground)
    }

    private func zoneBiasRow(title: String, entry: ZoneBiasEntryData) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 4)
                .fill(colorFromHex(entry.hex))
                .frame(width: 18, height: 18)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.2), lineWidth: 0.5))
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
                .frame(width: 58, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.castLabel.text(for: vm.language))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.75))
                if entry.labD65.count == 3 {
                    Text(String(format: "L%.0f a%+.1f b%+.1f", entry.labD65[0], entry.labD65[1], entry.labD65[2]))
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.64))
                }
            }
            Spacer()
            Text(String(format: "%.0f%%", entry.share * 100))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.64))
        }
    }

    // MARK: - 6D Aesthetic Radar

    private func radarCard(
        current: [RadarAxisData],
        reference: [RadarAxisData]?,
        deltas: [RadarDeltaData]?
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                sectionHeading(vm.strings.radarCardTitle, icon: "hexagon")
                Spacer()
                if reference != nil {
                    HStack(spacing: 8) {
                        radarLegend(vm.strings.analysisCurrent, reference: false)
                        radarLegend(vm.strings.analysisReference, reference: true)
                    }
                }
            }

            Canvas { ctx, size in
                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let r = min(cx, cy) - 24
                let count = current.count
                guard count >= 3 else { return }

                for ring in 1...3 {
                    let rr = r * CGFloat(ring) / 3.0
                    var p = Path()
                    for i in 0..<count {
                        let a = Double(i) / Double(count) * 2 * .pi - .pi / 2
                        let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    p.closeSubpath()
                    ctx.stroke(p, with: .color(.white.opacity(0.11)), lineWidth: 0.7)
                }

                for i in 0..<count {
                    let a = Double(i) / Double(count) * 2 * .pi - .pi / 2
                    var spoke = Path()
                    spoke.move(to: CGPoint(x: cx, y: cy))
                    spoke.addLine(to: CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
                    ctx.stroke(spoke, with: .color(.white.opacity(0.08)), lineWidth: 0.7)
                }

                if let reference, reference.count == count {
                    let refPath = radarPolygon(axes: reference, cx: cx, cy: cy, radius: r)
                    ctx.stroke(refPath, with: .color(.white.opacity(0.7)), style: radarStroke(reference: true))
                }

                let curPath = radarPolygon(axes: current, cx: cx, cy: cy, radius: r)
                ctx.fill(curPath, with: .color(.white.opacity(0.14)))
                ctx.stroke(curPath, with: .color(.white), style: radarStroke(reference: false))

                for (i, ax) in current.enumerated() {
                    let a = Double(i) / Double(count) * 2 * .pi - .pi / 2
                    let lx = cx + cos(a) * (r + 14)
                    let ly = cy + sin(a) * (r + 14)
                    let txt = Text(ax.label.text(for: vm.language))
                        .font(.system(size: 9))
                        .foregroundColor(.white.opacity(0.66))
                    ctx.draw(txt, at: CGPoint(x: lx, y: ly), anchor: .center)
                }
            }
            .frame(height: 176)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                ForEach(Array(current.enumerated()), id: \.offset) { idx, ax in
                    let delta = deltas != nil && idx < (deltas?.count ?? 0) ? deltas?[idx].delta : nil
                    HStack(spacing: 3) {
                        Text(ax.label.text(for: vm.language))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.64))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text("\(ax.value)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.88))
                        if let delta, delta != 0 {
                            Text(String(format: "%+d", delta))
                                .font(.system(size: 9).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    private func radarPolygon(axes: [RadarAxisData], cx: CGFloat, cy: CGFloat, radius: CGFloat) -> Path {
        var path = Path()
        for (i, ax) in axes.enumerated() {
            let a = Double(i) / Double(axes.count) * 2 * .pi - .pi / 2
            let rr = radius * CGFloat(ax.value) / 100.0
            let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    private func radarStroke(reference: Bool) -> StrokeStyle {
        StrokeStyle(lineWidth: reference ? 1.5 : 1.8, dash: reference ? [4, 3] : [])
    }

    private func radarLegend(_ text: String, reference: Bool) -> some View {
        HStack(spacing: 4) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 2))
                path.addLine(to: CGPoint(x: 12, y: 2))
            }
            .stroke(.white.opacity(reference ? 0.7 : 1), style: radarStroke(reference: reference))
            .frame(width: 12, height: 4)
            Text(text).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: - Broadcast Scopes (Waveform / RGB Parade / Vectorscope)

    private func broadcastScopesCard(_ scopes: BroadcastScopesData) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                sectionHeading(vm.strings.scopesCardTitle, icon: "waveform")
                Spacer()
            }

            Picker(vm.strings.scopesCardTitle, selection: $vm.selectedScopeKind) {
                Text(vm.strings.scopeWaveform).tag(BroadcastScopeKind.waveform)
                Text(vm.strings.scopeParade).tag(BroadcastScopeKind.parade)
                Text(vm.strings.scopeVectorscope).tag(BroadcastScopeKind.vectorscope)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(white: 0.05))

                switch vm.selectedScopeKind {
                case .waveform:
                    if let cg = ScopeImages.makeWaveformImage(
                        b64: scopes.lumaWaveformB64,
                        cols: Int(scopes.waveformCols),
                        bins: Int(scopes.waveformBins),
                        tint: (255, 255, 255)
                    ) {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .padding(4)
                    }
                case .parade:
                    if let cg = ScopeImages.makeParadeImage(scopes: scopes) {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .padding(4)
                    }
                case .vectorscope:
                    ZStack {
                        if let cg = ScopeImages.makeVectorscopeImage(
                            b64: scopes.vectorscopeB64,
                            size: Int(scopes.vectorscopeSize)
                        ) {
                            Image(decorative: cg, scale: 1.0)
                                .resizable()
                                .interpolation(.medium)
                                .aspectRatio(1, contentMode: .fit)
                                .padding(6)
                        }
                        vectorscopeGraticule(skinLineDeg: Double(scopes.skinLineDegrees))
                    }
                }
            }
            .frame(height: vm.selectedScopeKind == .vectorscope ? 176 : 108)
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
        }
        .padding(12)
        .background(cardBackground)
    }

    private func vectorscopeGraticule(skinLineDeg: Double) -> some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height) - 12
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let r = side * 0.5

            ctx.stroke(
                Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(0.14)),
                lineWidth: 0.8
            )
            var cross = Path()
            cross.move(to: CGPoint(x: cx - r, y: cy))
            cross.addLine(to: CGPoint(x: cx + r, y: cy))
            cross.move(to: CGPoint(x: cx, y: cy - r))
            cross.addLine(to: CGPoint(x: cx, y: cy + r))
            ctx.stroke(cross, with: .color(.white.opacity(0.10)), lineWidth: 0.6)

            // 123° I-line skin-tone reference axis
            let rad = skinLineDeg * .pi / 180.0
            var skinLine = Path()
            skinLine.move(to: CGPoint(x: cx, y: cy))
            skinLine.addLine(to: CGPoint(x: cx + cos(rad) * r, y: cy - sin(rad) * r))
            ctx.stroke(skinLine, with: .color(Color.white.opacity(0.75)), lineWidth: 1.1)

            // Standard 75% Rec.601 targets (u = Cb/128, v = Cr/128)
            let targets: [(String, Double, Double, Color)] = [
                ("R", -0.252, 0.746, .red),
                ("Mg", 0.494, 0.625, .pink),
                ("B", 0.746, -0.121, .blue),
                ("Cy", 0.252, -0.746, .cyan),
                ("G", -0.494, -0.625, .green),
                ("Yl", -0.746, 0.121, .yellow)
            ]
            for (lbl, u, v, col) in targets {
                let tx = cx + CGFloat(u) * r
                let ty = cy - CGFloat(v) * r
                ctx.stroke(
                    Path(CGRect(x: tx - 3.5, y: ty - 3.5, width: 7, height: 7)),
                    with: .color(col.opacity(0.75)),
                    lineWidth: 1
                )
                ctx.draw(Text(lbl).font(.system(size: 8, weight: .semibold)).foregroundColor(.white), at: CGPoint(x: tx + 7, y: ty), anchor: .leading)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Verified Portrait Skin-Tone Card

    private func skinToneCard(_ skin: SkinToneAnalysisData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeading(vm.strings.skinCardTitle, icon: "person.crop.circle")
                Spacer()
                Label(
                    skin.inNaturalRange ? (vm.language == .zhCN ? "自然暖区" : "Natural") : (vm.language == .zhCN ? "注意偏色" : "Check Cast"),
                    systemImage: skin.inNaturalRange ? "checkmark.circle" : "exclamationmark.triangle"
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
            }

            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(colorFromHex(skin.hex))
                    .frame(width: 28, height: 28)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.22), lineWidth: 0.6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%@ · %.1f%% · H %.0f° / S %.0f%%", skin.hex, skin.pixelRatio * 100, skin.hueDegrees, skin.saturation * 100))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.88))
                    if skin.labD65.count == 3 {
                        Text(String(format: "Lab (%.0f, %+.1f, %+.1f)", skin.labD65[0], skin.labD65[1], skin.labD65[2]))
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.64))
                    }
                }
            }

            Text(skin.note.text(for: vm.language))
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.65))
                .lineSpacing(2)
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - Composition, Orientation Rose & Horizon Tilt

    private func layoutCard(_ layout: ColorLayout, analysis: PhotoAnalysisData) -> some View {
        let zh = vm.language == .zhCN
        let source = vm.analysisMode == .reference ? (zh ? "参考图" : "Reference") :
            (vm.activeTurn == nil ? (zh ? "当前" : "Current") : (zh ? "候选" : "Proposal"))
        return VStack(alignment: .leading, spacing: 9) {
            sectionHeading(zh ? "色彩构图 · " + source : "Color layout · " + source, icon: "viewfinder")
            HStack(spacing: 12) {
                GeometryReader { geo in
                    ZStack {
                        ForEach(0..<9, id: \.self) { i in
                            let value = Double(analysis.composition.brightnessGrid3x3[i])
                            Rectangle().fill(Color(white: value))
                                .frame(width: geo.size.width / 3 - 1, height: geo.size.height / 3 - 1)
                                .position(x: (CGFloat(i % 3) + 0.5) * geo.size.width / 3,
                                          y: (CGFloat(i / 3) + 0.5) * geo.size.height / 3)
                        }
                        ForEach(layout.accents.indices, id: \.self) { i in
                            let a = layout.accents[i]
                            Text(String(i + 1)).font(.caption2.bold()).foregroundStyle(.white)
                                .frame(width: 14, height: 14).background(.black, in: Circle())
                                .overlay(Circle().stroke(.white, lineWidth: 1))
                                .position(x: a.center[0] * geo.size.width, y: a.center[1] * geo.size.height)
                        }
                    }
                }.frame(width: 94, height: 72).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(String(format: zh ? "暖 %.1f%% · 冷 %.1f%%" : "Warm %.1f%% · Cool %.1f%%",
                                layout.warmRatio * 100, layout.coolRatio * 100))
                    Text(zh ? "亮区占比（边缘 / 内部）" : "Bright area (edge / inner)")
                    Text(String(format: "%.1f%% / %.1f%%", layout.borderBrightRatio * 100, layout.interiorBrightRatio * 100))
                }.monospacedDigit()
            }.padding(.vertical, 4)
            ForEach(layout.accents.indices, id: \.self) { i in
                let a = layout.accents[i]
                Text(String(format: zh ? "%d · 色相 %d° · 面积 %.2f%% · 位置 %.0f%%, %.0f%%" :
                            "%d · Hue %d° · %.2f%% area · at %.0f%%, %.0f%%",
                            i+1, a.hueDegrees, a.areaRatio*100, a.center[0]*100, a.center[1]*100))
            }
            if vm.analysisMode != .reference && vm.activeTurn == nil {
                if let tip = layout.advice.first(where: { $0.intent == intent }) {
                    Picker(zh ? "意图" : "Intent", selection: $intent) {
                        Text(zh ? "纪实" : "Documentary").tag("documentary")
                        Text(zh ? "极简" : "Minimal").tag("minimal")
                    }.pickerStyle(.segmented).labelsHidden()
                    if let op = tip.operation, case .number(let value) = op.value {
                        Text(tip.edit.text(for: vm.language))
                        let label = op.controlId == "light.highlights" ? (zh ? "高光" : "Highlights") : (zh ? "饱和度" : "Saturation")
                        Button((zh ? "预览" : "Preview ") + label + String(format: " %+.0f", value)) {
                            vm.previewComposition(intent: intent)
                        }.disabled(!vm.canAdjust || vm.isGeneratingAI || vm.isAnalyzing || vm.draftRecipe != vm.inspect?.recipe)
                    }
                    Text(tip.nextShot.text(for: vm.language)).foregroundStyle(.secondary)
                } else {
                    Text(zh ? "没有明显的边缘亮块或小色块，暂不建议调整。" :
                            "No distinct bright border or small color patch to review.").foregroundStyle(.secondary)
                }
            }
        }.font(.caption).fixedSize(horizontal: false, vertical: true).padding(12).background(cardBackground)
    }

    private func compositionCard(_ comp: CompositionAnalysisData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeading(vm.strings.structureCardTitle, icon: "viewfinder")

            HStack(spacing: 12) {
                // 12-bin edge orientation rose
                Canvas { ctx, size in
                    let cx = size.width * 0.5
                    let cy = size.height * 0.5
                    let r = min(cx, cy) - 4
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                        with: .color(.white.opacity(0.12)),
                        lineWidth: 0.7
                    )
                    let maxO = max(comp.orientations12.max() ?? 0.01, 0.01)
                    for (i, val) in comp.orientations12.enumerated() {
                        let rr = 4 + CGFloat(val / maxO) * (r - 6)
                        let deg = Double(i * 15)
                        for offset in [-90.0, 90.0] {
                            var wedge = Path()
                            wedge.move(to: CGPoint(x: cx, y: cy))
                            wedge.addArc(
                                center: CGPoint(x: cx, y: cy),
                                radius: rr,
                                startAngle: .degrees(deg + offset - 5),
                                endAngle: .degrees(deg + offset + 5),
                                clockwise: false
                            )
                            wedge.closeSubpath()
                            ctx.fill(wedge, with: .color(Color.white.opacity(0.75)))
                        }
                    }
                }
                .frame(width: 78, height: 78)

                // Rule-of-thirds visual center of mass + 3x3 brightness grid
                VStack(alignment: .leading, spacing: 5) {
                    ZStack {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1.5), count: 3), spacing: 1.5) {
                            ForEach(0..<min(9, comp.brightnessGrid3x3.count), id: \.self) { idx in
                                let lv = Double(comp.brightnessGrid3x3[idx])
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.white.opacity(0.08 + lv * 0.45))
                                    .frame(height: 16)
                                    .overlay(
                                        Text("\(Int(round(lv * 100)))")
                                            .font(.system(size: 8).monospacedDigit())
                                            .foregroundStyle(lv > 0.65 ? .black : .white)
                                    )
                            }
                        }

                        if comp.visualCenter.count == 2 {
                            GeometryReader { geo in
                                Circle()
                                    .fill(Color.black)
                                    .frame(width: 7, height: 7)
                                    .overlay(Circle().stroke(.white, lineWidth: 1))
                                    .position(
                                        x: CGFloat(comp.visualCenter[0]) * geo.size.width,
                                        y: CGFloat(comp.visualCenter[1]) * geo.size.height
                                    )
                            }
                        }
                    }
                    .frame(height: 52)

                    Text(
                        String(
                            format: vm.language == .zhCN ? "主导线 %d° · 对称 %.0f%% · 噪点 %.1f" : "Dominant %d° · Sym %.0f%% · Noise %.1f",
                            comp.dominantAngleDegrees,
                            comp.horizontalSymmetry * 100,
                            comp.noiseSigma
                        )
                    )
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.64))
                }
            }

            if let angle = comp.horizonAngleDegrees {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(format: vm.language == .zhCN ? "地平线倾角 %+.1f°" : "Horizon Tilt %+.1f°", angle))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                        Text(String(format: vm.language == .zhCN ? "置信度 %.0f%%" : "Confidence %.0f%%", comp.horizonConfidence * 100))
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.64))
                    }
                    Spacer()
                    if abs(angle) >= 0.4 && vm.analysisMode == .current {
                        Button(vm.strings.applyHorizonStraighten, systemImage: "level") {
                            vm.applyDetectedHorizonStraighten()
                        }
                        .disabled(!vm.canAdjust)
                        .font(.system(size: 10.5, weight: .semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(12)
        .background(cardBackground)
    }

    // MARK: - Helpers & Bitmap Scope Builders

    private func sectionHeading(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(.white)
        .accessibilityAddTraits(.isHeader)
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color.white.opacity(0.045))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
    }

    private func colorFromSrgb(_ srgb: [Float]) -> Color {
        guard srgb.count == 3 else { return .gray }
        return Color(red: Double(srgb[0]), green: Double(srgb[1]), blue: Double(srgb[2]))
    }

    private func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return .gray }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
