import SwiftUI

/// Color-neutral darkroom canvas observing ONLY `CanvasFrameStore` for zero sidebar re-renders.
public struct CanvasView: View {
    @Bindable var vm: EditorViewModel
    let canvas: CanvasFrameStore

    public init(vm: EditorViewModel) {
        self.vm = vm
        self.canvas = vm.canvas
    }

    public var body: some View {
        ZStack {
            Color(red: 0.068, green: 0.068, blue: 0.075)
                .ignoresSafeArea()

            if let edited = canvas.renderedImage {
                GeometryReader { geo in
                    let canvasSize = geo.size
                    ZStack {
                        if vm.peekingOriginal, let orig = canvas.originalImage {
                            imageView(orig, in: canvasSize)
                        } else if vm.showSplitCompare, let orig = canvas.originalImage {
                            splitCompareView(original: orig, edited: edited, in: canvasSize)
                        } else {
                            imageView(edited, in: canvasSize)
                        }
                    }
                    .frame(width: canvasSize.width, height: canvasSize.height)
                }
                .padding(.horizontal, 26)
                .padding(.top, 20)
                .padding(.bottom, 64)

                VStack {
                    if vm.peekingOriginal {
                        badgePill(vm.strings.holdOriginal)
                            .padding(.top, 14)
                    }
                    Spacer()
                    floatingHudPill
                        .padding(.bottom, 16)
                }
            }
        }
    }

    private func imageView(_ cgImage: CGImage, in size: CGSize) -> some View {
        Image(decorative: cgImage, scale: 1.0)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(contentMode: .fit)
            .scaleEffect(vm.zoomScale)
            .frame(maxWidth: size.width, maxHeight: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.6), radius: 28, y: 12)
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
                    Rectangle().frame(width: fitSize.width * vm.splitPosition)
                }

            HStack(spacing: 0) {
                Color.clear.frame(width: max(0, fitSize.width * vm.splitPosition - 1))
                Rectangle()
                    .fill(.white.opacity(0.92))
                    .frame(width: 1.5)
                    .overlay {
                        Circle()
                            .fill(Color(red: 0.1, green: 0.1, blue: 0.12).opacity(0.88))
                            .stroke(.white.opacity(0.9), lineWidth: 1.5)
                            .frame(width: 28, height: 28)
                            .overlay {
                                Image(systemName: "chevron.left.and.right")
                                    .font(.system(size: 10, weight: .bold))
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
                        let clamped = min(max(value.location.x / max(fitSize.width, 1), 0.05), 0.95)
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
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.6), radius: 28, y: 12)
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
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.black.opacity(0.68), in: Capsule())
    }

    private var floatingHudPill: some View {
        HStack(spacing: 12) {
            if let proj = vm.inspect {
                Text(proj.isRaw ? "RAW" : proj.classification.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(proj.isRaw ? Color(red: 0.96, green: 0.68, blue: 0.28) : .white.opacity(0.75))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())

                Text("\(proj.width) × \(proj.height)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.68))

                Text("Rev \(proj.currentRevision)")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))

                Text(String(format: "%.1f ms", canvas.lastRenderMs))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(canvas.lastRenderMs < 16 ? .green.opacity(0.85) : .white.opacity(0.45))
            }

            Divider().frame(height: 12).overlay(Color.white.opacity(0.15))

            Button {
                vm.peekingOriginal.toggle()
            } label: {
                Label(
                    vm.peekingOriginal ? vm.strings.edited : vm.strings.holdOriginal,
                    systemImage: "eye"
                )
                .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.peekingOriginal ? Color(red: 0.96, green: 0.68, blue: 0.28) : .white.opacity(0.82))

            Button {
                vm.showSplitCompare.toggle()
            } label: {
                Label(vm.strings.compareSplit, systemImage: "rectangle.split.2x1")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.showSplitCompare ? Color(red: 0.96, green: 0.68, blue: 0.28) : .white.opacity(0.82))

            Divider().frame(height: 12).overlay(Color.white.opacity(0.15))

            HStack(spacing: 7) {
                Button("Zoom Out", systemImage: "minus") {
                    vm.zoomScale = max(0.5, vm.zoomScale - 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.75))

                Text("\(Int(vm.zoomScale * 100))%")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 38)

                Button("Zoom In", systemImage: "plus") {
                    vm.zoomScale = min(3.0, vm.zoomScale + 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.75))

                Button("Reset Zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
                    vm.zoomScale = 1.0
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}
