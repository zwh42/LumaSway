import SwiftUI

/// Color-neutral darkroom canvas observing ONLY `CanvasFrameStore` for zero sidebar re-renders.
public struct CanvasView: View {
    @Bindable var vm: EditorViewModel
    @Environment(\.colorScheme) private var colorScheme
    let canvas: CanvasFrameStore
    @State private var comparison: (request: ComparisonRequest, image: CGImage)?

    private struct ComparisonRequest: Equatable {
        let project: String
        let geometry: EditRecipe
    }

    private var comparisonRequest: ComparisonRequest? {
        guard vm.showSplitCompare, let project = vm.inspect else { return nil }
        var geometry = EditRecipe.neutral
        let draft = vm.draftRecipe
        geometry.geometryRotate90 = draft.geometryRotate90
        geometry.geometryFlipH = draft.geometryFlipH
        geometry.geometryFlipV = draft.geometryFlipV
        geometry.geometryStraighten = draft.geometryStraighten
        geometry.geometryCrop = draft.geometryCrop
        guard geometry != .neutral else { return nil }
        return ComparisonRequest(project: project.projectPath, geometry: geometry)
    }

    private var comparisonImage: CGImage? {
        guard let request = comparisonRequest else { return canvas.originalImage }
        return comparison?.request == request ? comparison?.image : nil
    }

    public init(vm: EditorViewModel) {
        self.vm = vm
        self.canvas = vm.canvas
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let project = vm.inspect {
                let url = URL(fileURLWithPath: project.originalPath)
                HStack(spacing: 8) {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                    Text(verbatim: url.lastPathComponent).font(.headline)
                        .lineLimit(1).truncationMode(.middle)
                        .help(String(format: "Rev %llu · %.1f ms", project.currentRevision, canvas.lastRenderMs))
                    Spacer(minLength: 4)
                    Text(sourceLabel(project, url: url)).font(.caption.weight(.medium))
                    Button(vm.strings.photoInfo, systemImage: "info.circle") { vm.showExifEditor = true }
                        .labelStyle(.iconOnly).buttonStyle(.plain).help(vm.strings.photoInfo)
                    let recipe = vm.peekingOriginal ? EditRecipe.neutral : vm.draftRecipe
                    let frame = recipe.geometryCrop.frame(in: project.pixelSize(after: recipe.geometryRotate90))
                    Text(verbatim: "\(max(1, Int(frame.width.rounded()))) × \(max(1, Int(frame.height.rounded())))")
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .frame(height: 48)
            }
            GeometryReader { geometry in
                let size = geometry.size
                ZStack {
                    if let edited = canvas.renderedImage {
                        if vm.peekingOriginal, let original = canvas.originalImage {
                            imageView(original, in: size)
                        } else if vm.showSplitCompare, let original = comparisonImage {
                            splitCompareView(original: original, edited: edited, in: size)
                        } else {
                            imageView(edited, in: size)
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if vm.peekingOriginal { badgePill(vm.strings.holdOriginal).padding(8) }
                }
            }
            .padding(.horizontal, 16)

            ViewThatFits(in: .horizontal) {
                floatingHudPill
                floatingHudPill.labelStyle(.iconOnly)
            }
            .padding(.vertical, 14)
            .disabled(canvas.renderedImage == nil)
        }
        .background(Color(white: colorScheme == .dark ? 0.09 : 0.89))
        .task(id: comparisonRequest) {
            comparison = nil
            guard let request = comparisonRequest else { return }
            if let image = await vm.comparisonPreview(geometry: request.geometry), !Task.isCancelled {
                comparison = (request, image)
            }
        }
    }

    private func sourceLabel(_ project: ProjectInspect, url: URL) -> String {
        switch project.classification {
        case "mosaicRaw", "linearRaw": return "RAW"
        case "embeddedPreview": return vm.language == .zhCN ? "内嵌预览" : "Embedded preview"
        case "raster" where !url.pathExtension.isEmpty: return url.pathExtension.uppercased()
        default: return project.classification.uppercased()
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
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.6 : 0.18), radius: 28, y: 12)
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
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.6 : 0.18), radius: 28, y: 12)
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
            Button(vm.strings.cropPhoto, systemImage: "crop") { vm.startCropping() }
                .font(.system(size: 11.5, weight: .semibold))
                .buttonStyle(.plain)
                .help(vm.strings.cropPhoto)
                .disabled(vm.inspect?.readOnly != false)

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
            .foregroundStyle(vm.peekingOriginal ? StudioStyle.tint : Color.primary.opacity(0.82))

            Button {
                vm.showSplitCompare.toggle()
            } label: {
                Label(vm.strings.compareSplit, systemImage: "rectangle.split.2x1")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(vm.showSplitCompare ? StudioStyle.tint : Color.primary.opacity(0.82))

            Divider().frame(height: 12)

            HStack(spacing: 7) {
                Button(vm.language == .zhCN ? "缩小" : "Zoom Out", systemImage: "minus") {
                    vm.zoomScale = max(0.5, vm.zoomScale - 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Text("\(Int(vm.zoomScale * 100))%")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(width: 38)

                Button(vm.language == .zhCN ? "放大" : "Zoom In", systemImage: "plus") {
                    vm.zoomScale = min(3.0, vm.zoomScale + 0.25)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Button(vm.language == .zhCN ? "重置缩放" : "Reset Zoom", systemImage: "arrow.up.left.and.arrow.down.right") {
                    vm.zoomScale = 1.0
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.12), radius: 14, y: 6)
    }
}
