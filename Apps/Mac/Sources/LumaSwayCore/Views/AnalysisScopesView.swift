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
    }

    // MARK: - Top Mode & Reference Toolbar

    private var modeToolbarCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 4) {
                modePill(.current, title: vm.strings.analysisCurrent)
                modePill(.reference, title: vm.strings.analysisReference)
                modePill(.compare, title: vm.strings.analysisCompare)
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
                .help(vm.strings.refreshAnalysis)
                .disabled(vm.isAnalyzing)
            }

            if let url = vm.referencePhotoURL {
                HStack(spacing: 5) {
                    Image(systemName: "link")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color(red: 0.36, green: 0.78, blue: 0.96))
                    Text(url.lastPathComponent)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(11)
        .background(cardBackground)
    }

    private func modePill(_ mode: AnalysisDisplayMode, title: String) -> some View {
        let active = vm.analysisMode == mode
        return Button(title) {
            vm.analysisMode = mode
        }
        .font(.system(size: 11, weight: active ? .semibold : .medium))
        .foregroundStyle(active ? .black : .white.opacity(0.72))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4.5)
        .background(active ? Color(red: 0.96, green: 0.68, blue: 0.28) : Color.clear, in: Capsule())
        .buttonStyle(.plain)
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
            .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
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
                Label(vm.strings.diffCardTitle, systemImage: "square.split.2x1")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(cmp.reference.tonal.label.text(for: vm.language))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 0.36, green: 0.78, blue: 0.96))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color(red: 0.36, green: 0.78, blue: 0.96).opacity(0.14), in: Capsule())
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
                            .fill(Color(red: 0.36, green: 0.78, blue: 0.96))
                            .frame(width: 4.5, height: 4.5)
                            .padding(.top, 5)
                        Text(line.text(for: vm.language))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineSpacing(2)
                    }
                }
            }

            Button(vm.strings.matchReferenceWithAi, systemImage: "sparkles") {
                vm.askAiToMatchReference()
            }
            .font(.system(size: 11.5, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.95, green: 0.62, blue: 0.22))
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
        .background(cardBackground)
    }

    private func deltaChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.48))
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
                Text(vm.strings.tonalCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(tonal.label.text(for: vm.language))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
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
                            .foregroundStyle(.white.opacity(0.4))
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
                        .foregroundStyle(.white.opacity(0.56))
                    Spacer()
                    if let cct = tonal.approxCctKelvin {
                        Text("≈\(cct) K")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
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
            Text(vm.strings.paletteCardTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)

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
                                        .background(Color(red: 0.96, green: 0.68, blue: 0.28), in: Capsule())
                                }
                            }
                            Text(String(format: "%.0f%% · H%.0f° S%.0f%%", sw.weight * 100, sw.hsl.first ?? 0, (sw.hsl.count > 1 ? sw.hsl[1] : 0) * 100))
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.5))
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
                Text(vm.strings.hueWheelCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(harmony.label.text(for: vm.language)) · \(Int(round(harmony.score * 100)))%")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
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

                    // Golden mean-hue needle
                    if harmony.chromaticRatio >= 0.15, let meanHue = harmony.meanHueDegrees {
                        let rad = (Double(meanHue) - 90.0) * .pi / 180.0
                        var line = Path()
                        line.move(to: CGPoint(x: cx, y: cy))
                        line.addLine(to: CGPoint(x: cx + cos(rad) * (radius - 2), y: cy + sin(rad) * (radius - 2)))
                        ctx.stroke(line, with: .color(Color(red: 0.96, green: 0.68, blue: 0.28)), lineWidth: 1.8)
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
                        .foregroundStyle(.white.opacity(0.48))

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
                Text(vm.strings.zoneBiasCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(String(format: vm.language == .zhCN ? "分离 %.1f" : "Split %.1f", bias.splitToneDistance))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color(red: 0.96, green: 0.68, blue: 0.28))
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
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            Spacer()
            Text(String(format: "%.0f%%", entry.share * 100))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.5))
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
                Text(vm.strings.radarCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if reference != nil {
                    HStack(spacing: 8) {
                        legendDot(color: Color(red: 0.96, green: 0.68, blue: 0.28), text: vm.strings.analysisCurrent)
                        legendDot(color: Color(red: 0.36, green: 0.78, blue: 0.96), text: vm.strings.analysisReference)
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
                    let cyan = Color(red: 0.36, green: 0.78, blue: 0.96)
                    ctx.fill(refPath, with: .color(cyan.opacity(0.18)))
                    ctx.stroke(refPath, with: .color(cyan), lineWidth: 1.5)
                }

                let curPath = radarPolygon(axes: current, cx: cx, cy: cy, radius: r)
                let amber = Color(red: 0.96, green: 0.68, blue: 0.28)
                ctx.fill(curPath, with: .color(amber.opacity(0.24)))
                ctx.stroke(curPath, with: .color(amber), lineWidth: 1.8)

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
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text("\(ax.value)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.88))
                        if let delta, delta != 0 {
                            Text(String(format: "%+d", delta))
                                .font(.system(size: 9).monospacedDigit())
                                .foregroundStyle(Color(red: 0.36, green: 0.78, blue: 0.96))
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

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.6))
        }
    }

    // MARK: - Broadcast Scopes (Waveform / RGB Parade / Vectorscope)

    private func broadcastScopesCard(_ scopes: BroadcastScopesData) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(vm.strings.scopesCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
            }

            Picker("Scope", selection: $vm.selectedScopeKind) {
                Text(vm.strings.scopeWaveform).tag(BroadcastScopeKind.waveform)
                Text(vm.strings.scopeParade).tag(BroadcastScopeKind.parade)
                Text(vm.strings.scopeVectorscope).tag(BroadcastScopeKind.vectorscope)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(red: 0.05, green: 0.052, blue: 0.06))

                switch vm.selectedScopeKind {
                case .waveform:
                    if let cg = Self.makeWaveformImage(
                        b64: scopes.lumaWaveformB64,
                        cols: Int(scopes.waveformCols),
                        bins: Int(scopes.waveformBins),
                        tint: (68, 212, 128)
                    ) {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .padding(4)
                    }
                case .parade:
                    if let cg = Self.makeParadeImage(scopes: scopes) {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .interpolation(.medium)
                            .padding(4)
                    }
                case .vectorscope:
                    ZStack {
                        if let cg = Self.makeVectorscopeImage(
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
            ctx.stroke(skinLine, with: .color(Color(red: 0.96, green: 0.68, blue: 0.28).opacity(0.75)), lineWidth: 1.1)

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
                ctx.draw(Text(lbl).font(.system(size: 8, weight: .semibold)).foregroundColor(col.opacity(0.8)), at: CGPoint(x: tx + 8, y: ty))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Verified Portrait Skin-Tone Card

    private func skinToneCard(_ skin: SkinToneAnalysisData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(vm.strings.skinCardTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text(skin.inNaturalRange ? (vm.language == .zhCN ? "自然暖区" : "Natural") : (vm.language == .zhCN ? "注意偏色" : "Check Cast"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(skin.inNaturalRange ? .green : Color(red: 0.96, green: 0.68, blue: 0.28))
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
                            .foregroundStyle(.white.opacity(0.5))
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

    private func compositionCard(_ comp: CompositionAnalysisData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(vm.strings.structureCardTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)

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
                            ctx.fill(wedge, with: .color(Color(red: 0.96, green: 0.68, blue: 0.28).opacity(0.75)))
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
                                            .foregroundStyle(lv > 0.55 ? .black.opacity(0.75) : .white.opacity(0.8))
                                    )
                            }
                        }

                        if comp.visualCenter.count == 2 {
                            GeometryReader { geo in
                                Circle()
                                    .fill(Color(red: 0.96, green: 0.68, blue: 0.28))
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
                    .foregroundStyle(.white.opacity(0.54))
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
                            .foregroundStyle(.white.opacity(0.48))
                    }
                    Spacer()
                    if abs(angle) >= 0.4 && vm.analysisMode == .current {
                        Button(vm.strings.applyHorizonStraighten, systemImage: "level") {
                            vm.applyDetectedHorizonStraighten()
                        }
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

    private static func makeWaveformImage(
        b64: String,
        cols: Int,
        bins: Int,
        tint: (UInt8, UInt8, UInt8)
    ) -> CGImage? {
        guard let raw = Data(base64Encoded: b64), cols > 0, bins > 0, raw.count >= cols * bins else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: cols * bins * 4)
        for row in 0..<bins {
            let srcBin = bins - 1 - row
            for col in 0..<cols {
                let v = raw[srcBin * cols + col]
                let dst = (row * cols + col) * 4
                if v > 0 {
                    rgba[dst] = tint.0
                    rgba[dst + 1] = tint.1
                    rgba[dst + 2] = tint.2
                    rgba[dst + 3] = v
                }
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: cols, height: bins)
    }

    private static func makeParadeImage(scopes: BroadcastScopesData) -> CGImage? {
        let cols = Int(scopes.paradeCols)
        let bins = Int(scopes.paradeBins)
        guard cols > 0, bins > 0,
              let rData = Data(base64Encoded: scopes.paradeRB64),
              let gData = Data(base64Encoded: scopes.paradeGB64),
              let bData = Data(base64Encoded: scopes.paradeBB64),
              rData.count >= cols * bins,
              gData.count >= cols * bins,
              bData.count >= cols * bins else {
            return nil
        }
        let totalW = cols * 3
        var rgba = [UInt8](repeating: 0, count: totalW * bins * 4)
        let planes: [(Data, (UInt8, UInt8, UInt8))] = [
            (rData, (235, 88, 80)),
            (gData, (118, 206, 98)),
            (bData, (82, 154, 240))
        ]
        for (k, (plane, tint)) in planes.enumerated() {
            for row in 0..<bins {
                let srcBin = bins - 1 - row
                for col in 0..<cols {
                    let v = plane[srcBin * cols + col]
                    if v == 0 { continue }
                    let dst = (row * totalW + k * cols + col) * 4
                    rgba[dst] = tint.0
                    rgba[dst + 1] = tint.1
                    rgba[dst + 2] = tint.2
                    rgba[dst + 3] = v
                }
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: totalW, height: bins)
    }

    private static func makeVectorscopeImage(b64: String, size: Int) -> CGImage? {
        guard let raw = Data(base64Encoded: b64), size > 0, raw.count >= size * size else {
            return nil
        }
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let half = Double(size) * 0.5
        for y in 0..<size {
            for x in 0..<size {
                let v = raw[y * size + x]
                if v == 0 { continue }
                let u = (Double(x) - half) / max(1.0, half - 2.0)
                let cr = (half - Double(y)) / max(1.0, half - 2.0)
                // Reconstruct approximate RGB hue from BT.601 Cb/Cr at neutral Y=0.62
                let r = (0.62 + 1.402 * cr * 0.5).clamped(to: 0.15...1.0)
                let g = (0.62 - 0.344 * u * 0.5 - 0.714 * cr * 0.5).clamped(to: 0.15...1.0)
                let b = (0.62 + 1.772 * u * 0.5).clamped(to: 0.15...1.0)
                let dst = (y * size + x) * 4
                rgba[dst] = UInt8((r * 255.0).rounded())
                rgba[dst + 1] = UInt8((g * 255.0).rounded())
                rgba[dst + 2] = UInt8((b * 255.0).rounded())
                rgba[dst + 3] = v
            }
        }
        return makeRgbaCGImage(bytes: rgba, width: size, height: size)
    }

    private static func makeRgbaCGImage(bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else {
            return nil
        }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
