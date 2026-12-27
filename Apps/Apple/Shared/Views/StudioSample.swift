import SwiftUI
import ImageIO

enum StudioPhoto {
    static func url(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "jpg") { return url }
        #if SWIFT_PACKAGE && DEBUG
        // A local swift run has no .app resources. Resolve the shared source symlink first.
        let apple = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = name == "rainy-street"
            ? apple.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/planning/ios-prototype")
            : apple.appendingPathComponent("Resources")
        let file = folder.appendingPathComponent(name).appendingPathExtension("jpg")
        if FileManager.default.isReadableFile(atPath: file.path) { return file }
        #endif
        return nil
    }
}

/// Offline, display-only preview from scripts/render_studio_sample.sh. No project is opened on launch.
struct StudioSample: View {
    let language: AppLanguage
    @State private var position: CGFloat = 0.56
    @State private var images: Pair?
    private var zh: Bool { language == .zhCN }

    private struct Pair: Sendable {
        let original: CGImage
        let platinum: CGImage

        static func load() -> Pair? {
            func image(_ name: String) -> CGImage? {
                guard let url = StudioPhoto.url(name),
                      let input = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(input, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }
            guard let original = image("StreetOriginal"), let platinum = image("StreetPlatinum") else { return nil }
            return Pair(original: original, platinum: platinum)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let x = size.width * position
            ZStack(alignment: .leading) {
                if let images {
                    photo(images.platinum, size: size)
                    photo(images.original, size: size)
                        .mask(alignment: .leading) { Rectangle().frame(width: max(0, x)) }
                    Rectangle().fill(.white).frame(width: 1.5)
                        .overlay {
                            Image(systemName: "chevron.left.chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.black)
                                .frame(width: 36, height: 36)
                                .background(.white, in: Circle())
                        }
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .offset(x: x - 0.75)
                } else {
                    Rectangle().fill(.primary.opacity(0.05))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { drag in
                guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                move(to: drag.location.x / max(1, size.width))
            })
            .onTapGesture { point in move(to: point.x / max(1, size.width)) }
        }
        .task {
            let pair = await Task.detached(priority: .userInitiated) { Pair.load() }.value
            guard !Task.isCancelled else { return }
            images = pair
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("library.sampleComparison")
        .accessibilityLabel(zh ? "雨后街角，原片与铂金柔调" : "After the Rain, original and Platinum Print")
        .accessibilityValue((zh ? "原片 " : "Original ") + Double(position).formatted(.percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            move(to: position + (direction == .increment ? 0.1 : -0.1))
        }
        #if os(macOS)
        .focusable()
        .onKeyPress(.leftArrow) { move(to: position - 0.05); return .handled }
        .onKeyPress(.rightArrow) { move(to: position + 0.05); return .handled }
        .help(zh ? "左右拖动或按方向键对比" : "Drag or use the arrow keys to compare")
        #endif
    }

    private func move(to value: CGFloat) {
        position = min(0.94, max(0.06, value))
    }

    private func photo(_ image: CGImage, size: CGSize) -> some View {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
            .frame(width: size.width, height: size.height).clipped()
    }
}
