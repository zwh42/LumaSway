import SwiftUI
import ImageIO

struct StudioReferenceView: View {
    let vm: EditorViewModel
    let reference: StudioReference
    let sideBySide: Bool
    @State private var frame: CGImage?
    @State private var failed = false
    private var zh: Bool { vm.language == .zhCN }
    private var label: String {
        switch reference {
        case .revision(let record): "#\(record.revision) · " + (vm.snapshotNames[String(record.revision)] ?? (zh ? "历史版本" : "Revision"))
        case .file(let url): (MacAppleImageDecoder.isRaw(url) ? (zh ? "RAW 参考预览 · " : "RAW reference preview · ") :
                             (zh ? "只读参考 · " : "Reference · ")) + url.lastPathComponent
        }
    }

    var body: some View {
        // Align with the live canvas. The label uses the footer space so that
        // equal-aspect images share the same size and baseline in a comparison.
        GeometryReader { proxy in
            let compact = proxy.size.width < (zh ? 582 : 660)
            let inset: CGFloat = sideBySide && !compact ? 18 : 12
            let footer: CGFloat = sideBySide ? (compact ? 74 : 56) : 34
            VStack(spacing: 0) {
                ZStack {
                    if let frame {
                        Image(decorative: frame, scale: 1).resizable().scaledToFit()
                    } else if failed { Text(zh ? "参考图不可用" : "Reference unavailable") }
                    else { ProgressView().controlSize(.small) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Text(label).font(.caption).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button { vm.studioReference = nil } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.plain).help(zh ? "关闭对照" : "Close reference")
                }
                .frame(height: footer)
            }
            .padding(.top, inset)
            .padding(.horizontal, inset)
        }
        .task(id: reference) {
            frame = nil
            failed = false
            let image: CGImage?
            switch reference {
            case .revision(let record):
                image = await vm.comparisonPreview(geometry: record.recipe)
            case .file(let url):
                image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:1600
                    ] as CFDictionary)
                }.value
            }
            guard !Task.isCancelled else { return }
            frame = image
            failed = image == nil
        }
    }
}
