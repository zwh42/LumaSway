import SwiftUI

/// Color-neutral darkroom canvas with interactive Before/After split curtain and zoom controls.
public struct CanvasView: View {
    @Bindable var vm: EditorViewModel

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        ZStack {
            // Neutral charcoal darkroom surround prevents visual color cast bias.
            Color(red: 0.08, green: 0.08, blue: 0.09)
                .ignoresSafeArea()

            if let edited = vm.renderedImage {
                GeometryReader { geo in
                    let canvasSize = geo.size
                    ZStack {
                        if vm.peekingOriginal, let orig = vm.originalImage {
                            imageView(orig, in: canvasSize)
                        } else if vm.showSplitCompare, let orig = vm.originalImage {
                            splitCompareView(original: orig, edited: edited, in: canvasSize)
                        } else {
                            imageView(edited, in: canvasSize)
                        }
                    }
                    .frame(width: canvasSize.width, height: canvasSize.height)
                }
                .padding(24)

                VStack {
                    if vm.peekingOriginal {
                        badgePill(vm.strings.holdOriginal)
                            .padding(.top, 12)
                    }
                    Spacer()
                    bottomStatusBar
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private func imageView(_ cgImage: CGImage, in size: CGSize) -> some View {
        Image(decorative: cgImage, scale: 1.0)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .scaleEffect(vm.zoomScale)
            .frame(maxWidth: size.width, maxHeight: size.height)
            .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
    }

    private func splitCompareView(original: CGImage, edited: CGImage, in size: CGSize) -> some View {
        let aspect = CGFloat(edited.width) / max(CGFloat(edited.height), 1)
        let fitSize = fittedSize(container: size, aspect: aspect)

        return ZStack {
            Image(decorative: edited, scale: 1.0)
                .resizable()
                .frame(width: fitSize.width, height: fitSize.height)

            Image(decorative: original, scale: 1.0)
                .resizable()
                .frame(width: fitSize.width, height: fitSize.height)
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: fitSize.width * vm.splitPosition)
                }

            // Draggable split curtain line + labels
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: max(0, fitSize.width * vm.splitPosition - 1))
                Rectangle()
                    .fill(.white.opacity(0.9))
                    .frame(width: 2)
                    .overlay {
                        Circle()
                            .fill(.black.opacity(0.75))
                            .stroke(.white, lineWidth: 1.5)
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "chevron.left.and.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                    }
                Spacer(minLength: 0)
            }
            .frame(width: fitSize.width, height: fitSize.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clamped = (value.location.x / max(fitSize.width, 1)).clamped(to: 0.05...0.95)
                        vm.splitPosition = clamped
                    }
            )

            VStack {
                HStack {
                    badgePill(vm.strings.holdOriginal)
                    Spacer()
                    badgePill(vm.strings.edited)
                }
                .padding(10)
                Spacer()
            }
            .frame(width: fitSize.width, height: fitSize.height)
        }
        .scaleEffect(vm.zoomScale)
        .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
    }

    private func fittedSize(container: CGSize, aspect: CGFloat) -> CGSize {
        let containerAspect = container.width / max(container.height, 1)
        if containerAspect > aspect {
            let h = container.height
            return CGSize(width: h * aspect, height: h)
        } else {
            let w = container.width
            return CGSize(width: w, height: w / max(aspect, 0.01))
        }
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.black.opacity(0.65), in: Capsule())
    }

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            if let proj = vm.inspect {
                Text(proj.isRaw ? "RAW" : proj.classification.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(proj.isRaw ? .orange : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))

                Text("\(proj.width) × \(proj.height)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Text("Rev \(proj.currentRevision)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Text(String(format: "%.0f ms", vm.lastRenderMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            Divider().frame(height: 12)

            Button {
                vm.peekingOriginal.toggle()
            } label: {
                Label(
                    vm.peekingOriginal ? vm.strings.edited : vm.strings.holdOriginal,
                    systemImage: "eye"
                )
                .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.peekingOriginal ? .orange : .primary)

            Button {
                vm.showSplitCompare.toggle()
            } label: {
                Label(vm.strings.compareSplit, systemImage: "rectangle.split.2x1")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.showSplitCompare ? .orange : .primary)

            Divider().frame(height: 12)

            HStack(spacing: 6) {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") {
                    vm.zoomScale = max(0.5, vm.zoomScale - 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)

                Text("\(Int(vm.zoomScale * 100))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 40)

                Button("Zoom In", systemImage: "plus.magnifyingglass") {
                    vm.zoomScale = min(3.0, vm.zoomScale + 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)

                Button("Reset Zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
                    vm.zoomScale = 1.0
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
