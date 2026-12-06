import SwiftUI

/// Pro Mode panel: live 16-bin luminance histogram + clipping indicators, collapsible Light, Color,
/// Tone Curve, Detail + 3D LUT, Geometry, and Revision History sections.
public struct ProPanelView: View {
    @Bindable var vm: EditorViewModel

    @State private var expandLight = true
    @State private var expandColor = true
    @State private var expandCurve = true
    @State private var expandDetail = false
    @State private var expandGeometry = false
    @State private var expandHistory = false
    @State private var lutStrengthDraft: Double = 0.85

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let stats = vm.stats {
                histogramCard(stats)
            }

            DisclosureGroup(vm.strings.sectionLight, isExpanded: $expandLight) {
                VStack(spacing: 10) {
                    proSlider("light.exposure", value: $vm.draftRecipe.lightExposure, range: -5...5, fmt: "%+.2f EV")
                    proSlider("light.contrast", value: $vm.draftRecipe.lightContrast, range: -100...100, fmt: "%+.0f")
                    proSlider("light.highlights", value: $vm.draftRecipe.lightHighlights, range: -100...100, fmt: "%+.0f")
                    proSlider("light.shadows", value: $vm.draftRecipe.lightShadows, range: -100...100, fmt: "%+.0f")
                    proSlider("light.whites", value: $vm.draftRecipe.lightWhites, range: -100...100, fmt: "%+.0f")
                    proSlider("light.blacks", value: $vm.draftRecipe.lightBlacks, range: -100...100, fmt: "%+.0f")
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))

            Divider().opacity(0.2)

            DisclosureGroup(vm.strings.sectionColor, isExpanded: $expandColor) {
                VStack(spacing: 10) {
                    if vm.inspect?.isRaw != true {
                        proSlider("color.warmth", value: $vm.draftRecipe.colorWarmth, range: -100...100, fmt: "%+.0f")
                        proSlider("color.tint", value: $vm.draftRecipe.colorTint, range: -100...100, fmt: "%+.0f")
                    }
                    proSlider("color.vibrance", value: $vm.draftRecipe.colorVibrance, range: -100...100, fmt: "%+.0f")
                    proSlider("color.saturation", value: $vm.draftRecipe.colorSaturation, range: -100...100, fmt: "%+.0f")
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))

            Divider().opacity(0.2)

            DisclosureGroup(vm.strings.sectionCurve, isExpanded: $expandCurve) {
                ToneCurveEditorView(
                    points: $vm.draftRecipe.curveMaster,
                    strings: vm.strings,
                    onLiveChange: { vm.scheduleLiveRender() },
                    onCommit: { vm.commitCurve($0) }
                )
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))

            Divider().opacity(0.2)

            DisclosureGroup(vm.strings.sectionDetailLut, isExpanded: $expandDetail) {
                VStack(alignment: .leading, spacing: 10) {
                    proSlider("detail.sharpness", value: $vm.draftRecipe.detailSharpness, range: 0...100, fmt: "%.0f")

                    HStack {
                        Text("3D .cube LUT")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Button(vm.strings.importLut, systemImage: "square.and.arrow.down") {
                            vm.importLutPanel()
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if let luts = vm.inspect?.luts, !luts.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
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

                            if let active = vm.draftRecipe.lookLut {
                                HStack {
                                    Text(vm.strings.lutStrength)
                                        .font(.caption)
                                    Spacer()
                                    Text("\(Int(lutStrengthDraft * 100))%")
                                        .font(.caption.monospacedDigit())
                                }
                                Slider(
                                    value: $lutStrengthDraft,
                                    in: 0...1,
                                    onEditingChanged: { editing in
                                        if !editing {
                                            vm.selectLut(sha256: active.sha256, strength: lutStrengthDraft)
                                        }
                                    }
                                )
                                .controlSize(.small)
                                .onChange(of: lutStrengthDraft) {
                                    vm.draftRecipe.lookLut?.strength = lutStrengthDraft
                                    vm.scheduleLiveRender()
                                }
                            }
                        }
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))

            Divider().opacity(0.2)

            DisclosureGroup(vm.strings.sectionGeometry, isExpanded: $expandGeometry) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button(vm.strings.rotateLeft, systemImage: "rotate.left") {
                            vm.rotate(deltaClockwise: 270)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(vm.strings.rotateRight, systemImage: "rotate.right") {
                            vm.rotate(deltaClockwise: 90)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack(spacing: 6) {
                        cropButton(vm.strings.cropOriginal, ratio: nil)
                        cropButton("16:9", ratio: 16.0 / 9.0)
                        cropButton("3:2", ratio: 3.0 / 2.0)
                        cropButton("4:3", ratio: 4.0 / 3.0)
                        cropButton("1:1", ratio: 1.0)
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))

            Divider().opacity(0.2)

            DisclosureGroup(vm.strings.sectionHistory, isExpanded: $expandHistory) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(vm.history.reversed()) { rev in
                        HStack {
                            Text("Rev \(rev.revision)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(rev.revision == vm.inspect?.currentRevision ? .orange : .secondary)
                            Text(rev.summary ?? rev.kind)
                                .font(.caption2)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline.weight(.semibold))
        }
        .onAppear {
            if let s = vm.draftRecipe.lookLut?.strength {
                lutStrengthDraft = s
            }
        }
    }

    private func proSlider(_ id: String, value: Binding<Double>, range: ClosedRange<Double>, fmt: String) -> some View {
        PlainSliderRow(
            spec: vm.controlSpec(for: id),
            language: vm.language,
            usePlainLabel: false,
            value: value,
            range: range,
            format: fmt,
            onLiveChange: { vm.scheduleLiveRender() },
            onCommit: { vm.commitScalarChange(id: id, value: $0) },
            onReset: { vm.resetControl(id: id) }
        )
    }

    private func cropButton(_ title: String, ratio: Double?) -> some View {
        Button(title) {
            vm.applyCropAspectRatio(ratio)
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
    }

    private func histogramCard(_ stats: ImageStats) -> some View {
        let maxBin = max(stats.histogramLuma16.max() ?? 0.01, 0.01)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(vm.strings.histogramTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%@ %.1f%% · %@ %.1f%%",
                            vm.strings.shadowClip, stats.shadowClipRatio * 100,
                            vm.strings.highlightClip, stats.highlightClipRatio * 100))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(stats.highlightClipRatio > 0.05 ? .orange : .secondary)
            }

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(stats.histogramLuma16.enumerated()), id: \.offset) { idx, bin in
                    let norm = CGFloat(bin / maxBin)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(idx == 0 ? Color.blue.opacity(0.6) : (idx == 15 ? Color.orange.opacity(0.85) : Color.white.opacity(0.65)))
                        .frame(height: max(3, norm * 48))
                }
            }
            .frame(height: 50, alignment: .bottom)
        }
        .padding(10)
        .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.08), lineWidth: 0.5))
    }
}
