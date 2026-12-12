import CoreTransferable
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum LearningSource: String, Identifiable, Sendable {
    case pair, tutorial
    var id: String { rawValue }
}

/// Decode the provider's file while its URL is valid. Never retain the file or its metadata.
struct LearnLookInput: Transferable, Sendable {
    enum Failure: Error {
        case unreadable, tooLarge, tooSmall, writeFailed

        func message(_ language: AppLanguage) -> String {
            switch self {
            case .unreadable:
                language.text("Choose a readable photo such as JPEG, HEIC, PNG or TIFF.", "请选择可读取的照片，如 JPEG、HEIC、PNG 或 TIFF。")
            case .tooLarge:
                language.text("Choose a photo up to 100 MB and 100 megapixels.", "请选择不超过 100 MB 和 1 亿像素的照片。")
            case .tooSmall:
                language.text("The short edge must be at least 24 pixels.", "照片短边至少需要 24 像素。")
            case .writeFailed:
                language.text("Couldn’t prepare a temporary copy. Check available storage.", "无法生成临时副本，请检查可用空间。")
            }
        }
    }

    let image: CGImage

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try await load(received.file)
        }
    }

    @concurrent
    static func load(_ url: URL) async throws -> Self {
        try Task.checkCancellation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else { throw Failure.unreadable }
        guard size <= 100_000_000 else { throw Failure.tooLarge }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw Failure.unreadable }
        guard width <= 100_000_000 / height else { throw Failure.tooLarge }
        guard let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ] as CFDictionary) else { throw Failure.unreadable }
        return try await prepare(photo)
    }

    @concurrent
    static func prepare(_ photo: CGImage) async throws -> Self {
        try Task.checkCancellation()
        let scale = min(1, 1600 / CGFloat(max(photo.width, photo.height)))
        let width = Int((CGFloat(photo.width) * scale).rounded())
        let height = Int((CGFloat(photo.height) * scale).rounded())
        guard min(width, height) >= 24 else { throw Failure.tooSmall }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw Failure.unreadable
        }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(frame)
        context.interpolationQuality = .high
        context.draw(photo, in: frame)
        guard let image = context.makeImage() else { throw Failure.unreadable }
        return Self(image: image)
    }

    /// The two anonymous PNGs exist only for the duration of the local engine call.
    @MainActor
    static func withPair(_ before: Self, _ after: Self, use: (URL, URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let first = folder.appending(path: "before.png")
        let second = folder.appending(path: "after.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        defer { try? FileManager.default.removeItem(at: folder) }
        try await before.write(to: first)
        try await after.write(to: second)
        try Task.checkCancellation()
        try await use(first, second)
    }

    @concurrent
    private func write(to url: URL) async throws {
        try Task.checkCancellation()
        guard let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.writeFailed
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw Failure.writeFailed }
    }
}

struct LearnLookSheet: View {
    let model: EditorModel
    let language: AppLanguage
    let source: LearningSource

    private enum Side: String { case before, after }
    private let textLimit = 16 * 1024
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var before: LearnLookInput?
    @State private var after: LearnLookInput?
    @State private var selectedSide = Side.before
    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var tutorial = ""
    @State private var operation: Task<Void, Never>?
    @State private var issue: String?

    private var title: String {
        switch source {
        case .pair: language.text("Before and after", "修前修后")
        case .tutorial: language.text("Learn from a tutorial", "从文字教程学习")
        }
    }

    private var trimmed: String { tutorial.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool {
        switch source {
        case .pair: before != nil && after != nil
        case .tutorial: !trimmed.isEmpty && trimmed.utf8.count <= textLimit
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                switch source {
                case .pair:
                    Section {
                        reference(.before, input: before)
                        reference(.after, input: after)
                    } header: {
                        Text(language.text("Choose two versions of the same photo", "选择同一张照片的两个版本"))
                    } footer: {
                        Text(language.text("Match the framing. Global adjustments are estimates. Local edits and masks can’t be recovered.",
                                           "请选择构图一致的照片。仅估算全局调色，无法还原局部修饰与蒙版。"))
                    }
                case .tutorial: instructions
                }
                Section {
                    Label(source == .pair
                          ? language.text("Analysis runs on this device. Temporary previews are deleted after analysis. Neither photo is sent to an AI provider.",
                                          "在本机分析，两张照片均不会发送给 AI 服务商。分析结束后会删除临时预览。")
                          : language.text("Your text is parsed on this device. It stays out of the chat and isn’t sent to an AI provider.",
                                          "在本机解析。教程原文不会写入对话，也不会发送给 AI 服务商。"),
                          systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .disabled(operation != nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(language.text("Cancel", "取消")) { operation?.cancel(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if operation != nil {
                        ProgressView().accessibilityLabel(language.text("Preparing preview", "正在准备预览"))
                    } else {
                        Button(language.text("Preview", "预览"), action: preview)
                            .disabled(!ready || model.busy || model.info.readOnly)
                            .accessibilityIdentifier("learn.preview")
                    }
                }
            }
            .photosPicker(isPresented: $showPhotos, selection: $selectedPhoto, matching: .images, preferredItemEncoding: .current)
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                selectedPhoto = nil
                select(selectedSide) {
                    guard let photo = try await item.loadTransferable(type: LearnLookInput.self) else {
                        throw LearnLookInput.Failure.unreadable
                    }
                    return photo
                }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url):
                    select(selectedSide) { try await LearnLookInput.load(url) }
                case .failure(let error):
                    if (error as? CocoaError)?.code != .userCancelled { issue = error.localizedDescription }
                }
            }
            .alert(language.text("Preview unavailable", "暂时无法预览"), isPresented: Binding(
                get: { issue != nil }, set: { if !$0 { issue = nil } }
            )) {
                Button(language.text("OK", "好"), role: .cancel) { issue = nil }
            } message: { Text(issue ?? "") }
        }
        .onDisappear { operation?.cancel() }
    }

    private func reference(_ side: Side, input: LearnLookInput?) -> some View {
        let name = side == .before ? language.text("Before", "修前") : language.text("After", "修后")
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                  : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Group {
                if let input {
                    Image(decorative: input.image, scale: 1).resizable().scaledToFit()
                } else {
                    Image(systemName: "photo").font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 106, height: 96)
            .background(.quaternary, in: .rect(cornerRadius: 8))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.headline)
                    .accessibilityValue(input == nil ? language.text("Empty", "待选择") : language.text("Selected", "已选择"))
                HStack(spacing: 16) {
                    Button {
                        selectedSide = side
                        showPhotos = true
                    } label: {
                        Text(language.text("Photos", "照片")).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(language.text("\(name) from Photos", "从照片选择\(name)图"))
                    .accessibilityIdentifier("learn.\(side.rawValue).photos")
                    Button {
                        selectedSide = side
                        showFiles = true
                    } label: {
                        Text(language.text("Files", "文件")).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(language.text("\(name) from Files", "从文件选择\(name)图"))
                    .accessibilityIdentifier("learn.\(side.rawValue).files")
                }
                if side == .before {
                    Button {
                        select(.before) { try await LearnLookInput.prepare(model.attachmentImage) }
                    } label: {
                        Text(language.text("Use applied version", "用当前已应用版本"))
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("learn.before.current")
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
        }
    }

    private var instructions: some View {
        Section {
            TextEditor(text: $tutorial)
                .frame(minHeight: 175)
                .autocorrectionDisabled()
                .accessibilityLabel(language.text("Tutorial text", "教程原文"))
                .accessibilityIdentifier("learn.tutorial.text")
            if trimmed.isEmpty {
                Button(language.text("Use example", "填入示例")) {
                    tutorial = language.text("Exposure +0.3 EV\nHighlights -25\nShadows +18\nVibrance +10",
                                             "曝光 +0.3 EV\n高光 -25\n阴影 +18\n自然饱和度 +10")
                }
                .accessibilityIdentifier("learn.example")
            }
        } header: {
            Text(language.text("Paste the settings from a tutorial", "粘贴教程中的调色参数"))
        } footer: {
            if trimmed.utf8.count > textLimit {
                Label(language.text("Shorten the text to 16 KB or less.", "请将文字缩短到 16 KB 以内。"),
                      systemImage: "exclamationmark.triangle")
            } else {
                Text(language.text("Include numeric values, for example Highlights −25. Review the suggested adjustments before applying.",
                                   "请保留参数和数值，例如「高光 -25」。可以先预览建议，再决定是否应用。"))
            }
        }
    }

    private func select(_ side: Side, read: @escaping @MainActor () async throws -> LearnLookInput) {
        perform {
            let input = try await read()
            try Task.checkCancellation()
            if side == .before { before = input } else { after = input }
        }
    }

    private func preview() {
        guard ready else { return }
        perform {
            switch source {
            case .pair:
                guard let before, let after else { return }
                try await LearnLookInput.withPair(before, after) { first, second in
                    try await model.learnPair(before: first, after: second, language: language)
                }
            case .tutorial:
                try await model.learnTutorial(trimmed, language: language)
            }
            try Task.checkCancellation()
            dismiss()
        }
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard operation == nil else { return }
        operation = Task {
            defer { operation = nil }
            do {
                try Task.checkCancellation()
                try await work()
            } catch is CancellationError {
            } catch let failure as LearnLookInput.Failure {
                issue = failure.message(language)
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }
}
