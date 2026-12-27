import SwiftUI

/// Display-referred histograms from the existing ImageStats contract. Y is display luma,
/// not sensor exposure. Probe values are fractions of samples, never fractions of the plotted peak.
enum PreviewChannel: String, CaseIterable, Identifiable {
    case composite = "RGB + Y", luma = "Y", red = "R", green = "G", blue = "B"
    var id: Self { self }

    func title(zh: Bool) -> String {
        switch self {
        case .composite: zh ? "全部通道" : "All channels"
        case .luma: zh ? "亮度" : "Luma"
        case .red: zh ? "红色" : "Red"
        case .green: zh ? "绿色" : "Green"
        case .blue: zh ? "蓝色" : "Blue"
        }
    }

    var trace: Color {
        switch self {
        case .composite, .luma: .white
        case .red: Color(red: 1, green: 0.33, blue: 0.31)
        case .green: Color(red: 0.27, green: 0.9, blue: 0.49)
        case .blue: Color(red: 0.26, green: 0.63, blue: 1)
        }
    }

    var channels: [Self] { self == .composite ? [.red, .green, .blue, .luma] : [self] }

    func samples(_ stats: ImageStats) -> [Float] {
        switch self {
        case .luma, .composite: stats.histogramLuma32
        case .red: stats.histogramR32
        case .green: stats.histogramG32
        case .blue: stats.histogramB32
        }
    }

    static func bin(at x: CGFloat, width: CGFloat) -> Int {
        guard width > 0, width.isFinite, x.isFinite else { return 0 }
        return min(31, Int(min(1, max(0, x / width)) * 32))
    }
}

struct PreviewHistogram: View {
    let stats: ImageStats
    let language: AppLanguage
    var source: String? = nil
    var compact = false
    @State private var channel = PreviewChannel.composite
    @State private var bin: Int?
    private var zh: Bool { language == .zhCN }
    private var black: String { (zh ? "Y 近黑 " : "Y near black ") + percent(stats.shadowClipRatio) }
    private var white: String { (zh ? "Y 近白 " : "Y near white ") + percent(stats.highlightClipRatio) }
    private var hint: String {
        zh ? "预览亮度低于 2% 为近黑，高于 97% 为近白。左右移动查看各档采样占比。" :
            "Preview luma below 2% counts as near black, above 97% as near white. Move across the graph for sample shares."
    }

    private func percent(_ value: Float) -> String { String(format: "%.1f%%", value * 100) }

    private func reading(_ index: Int) -> String {
        channel.channels.map { item in
            let bins = item.samples(stats)
            return item.rawValue + " " + (bins.indices.contains(index) ? percent(bins[index]) : "—")
        }.joined(separator: "  ")
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 4) {
            graph.frame(height: 82)
            HStack(spacing: 4) {
                Text(black)
                Spacer(minLength: 0)
                channelMenu
                Spacer(minLength: 0)
                Text(white).multilineTextAlignment(.trailing)
            }
            .font(.system(size: 11).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.88)
            .foregroundStyle(.secondary)
        }
        .help(hint)
        #else
        if compact {
            HStack(spacing: 8) {
                graph.frame(height: 60)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(black)
                    Text(white)
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Color.studioDetail)
                .fixedSize()
                channelMenu.font(.caption)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(height: 68)
        } else {
            VStack(spacing: 0) {
                graph.frame(height: 56)
                HStack(spacing: 4) {
                    Text(black)
                    Spacer(minLength: 0)
                    channelMenu
                    Spacer(minLength: 0)
                    Text(white).multilineTextAlignment(.trailing)
                }
                .font(.caption.monospacedDigit())
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .minimumScaleFactor(0.8).lineLimit(1)
                .foregroundStyle(Color.studioDetail)
            }
        }
        #endif
    }

    private var channelMenu: some View {
        Menu {
            Picker(zh ? "直方图通道" : "Histogram channel", selection: $channel) {
                ForEach(PreviewChannel.allCases) { item in
                    Text(item.title(zh: zh)).tag(item)
                        .accessibilityIdentifier("histogram.channel." + item.rawValue)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(channel.rawValue).fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.primary)
            #if os(iOS)
            .frame(minWidth: 48, minHeight: 44)
            #else
            .frame(minHeight: 18)
            #endif
            .contentShape(Rectangle())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        #endif
        .accessibilityLabel(zh ? "直方图通道" : "Histogram channel")
        .accessibilityValue(channel.title(zh: zh))
        .accessibilityIdentifier("histogram.channels")
    }

    private var graph: some View {
        GeometryReader { proxy in
            Canvas { context, size in plot(in: &context, size: size) }
                .background(Color(white: 0.085))
                .overlay(alignment: .top) {
                    if let bin {
                        Text("\(bin + 1)/32   " + reading(bin))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(.white)
                            .padding(.vertical, 3).frame(maxWidth: .infinity)
                            .background(.black.opacity(0.72))
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let source, bin == nil {
                        Text(source).font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.black.opacity(0.65), in: .rect(cornerRadius: 4))
                            .padding(3).allowsHitTesting(false)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
                .contentShape(Rectangle())
                #if os(macOS)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): bin = PreviewChannel.bin(at: point.x, width: proxy.size.width)
                    case .ended: bin = nil
                    }
                }
                #else
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { bin = PreviewChannel.bin(at: $0.location.x, width: proxy.size.width) }
                    .onEnded { _ in bin = nil })
                #endif
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((source.map { $0 + ", " } ?? "") + (zh ? "预览直方图，" : "Preview histogram, ") + black + ", " + white)
        .accessibilityValue(bin.map { "\($0 + 1)/32  " + reading($0) } ?? channel.title(zh: zh))
        .accessibilityHint(hint)
        .accessibilityAdjustableAction { direction in
            bin = direction == .increment ? min(31, (bin ?? -1) + 1) : max(0, (bin ?? 32) - 1)
        }
        .accessibilityAction(named: zh ? "结束取样" : "Clear reading") { bin = nil }
        .accessibilityIdentifier("editor.histogram.data")
    }

    private func plot(in context: inout GraphicsContext, size: CGSize) {
        let step = size.width / 32
        let height = size.height
        for i in 1...3 {
            let x = step * CGFloat(i * 8)
            context.fill(Path(CGRect(x: x, y: 0, width: 0.7, height: height)), with: .color(.white.opacity(0.17)))
        }
        let peak = max(Float(0.001), channel.channels.compactMap { $0.samples(stats).max() }.max() ?? 0)
        for item in channel.channels {
            let samples = item.samples(stats)
            guard samples.count == 32 else { continue }
            var outline = Path()
            for (i, fraction) in samples.enumerated() {
                let y = height - CGFloat(fraction / peak) * (height - 5)
                let x = CGFloat(i) * step
                if i == 0 { outline.move(to: CGPoint(x: x, y: y)) }
                outline.addLine(to: CGPoint(x: x + step * 0.5, y: y))
                if i == 31 { outline.addLine(to: CGPoint(x: size.width, y: y)) }
            }
            var area = outline
            area.addLine(to: CGPoint(x: size.width, y: height))
            area.addLine(to: CGPoint(x: 0, y: height))
            area.closeSubpath()
            context.blendMode = .screen
            let opacity = channel == .composite ? (item == .luma ? 0.08 : 0.33) : 0.48
            context.fill(area, with: .color(item.trace.opacity(opacity)))
            context.stroke(outline, with: .color(item.trace.opacity(channel == .composite ? 0.72 : 1)), lineWidth: 1.15)
        }
        if let bin {
            let rect = CGRect(x: CGFloat(bin) * step, y: 0, width: step, height: height)
            context.fill(Path(rect), with: .color(.white.opacity(0.21)))
            context.fill(Path(CGRect(x: rect.midX, y: 0, width: 1, height: height)), with: .color(.white))
        }
    }
}
