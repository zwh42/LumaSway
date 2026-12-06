import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension Color {
    static let filmCanvas = Color(red: 20 / 255, green: 20 / 255, blue: 19 / 255)
    static let filmPanel = Color(red: 29 / 255, green: 29 / 255, blue: 27 / 255)
    static let filmAccent = Color(red: 234 / 255, green: 200 / 255, blue: 139 / 255)
}

@main struct LumaSwayApp: App {
    init() { _ = CameraImportSheet.stagingRoot }

    var body: some Scene {
        WindowGroup { LibraryView() }
    }
}

private enum ProjectSource {
    case photos(PhotosPickerItem)
    case file(URL, scoped: Bool)
    case recent(MobileProject)

    var createsProject: Bool {
        if case .recent = self { return false }
        return true
    }
}

private struct ProjectOpenRequest: Identifiable {
    let id = UUID()
    let source: ProjectSource
}

private struct OpeningRAWPreview {
    let requestID: UUID
    let frame: RawEmbeddedPreview.Frame
}

struct LibraryView: View {
    @Environment(\.locale) private var locale
    @AppStorage("ios.language") private var preferredLanguage = ""
    @AppStorage("ios.agent") private var providerData = Data()
    @State private var schema: SchemaDocument?
    @State private var providers: [ProviderPreset] = []
    @State private var projects: [MobileProject] = []
    @State private var editor: EditorModel?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showFiles = false
    @State private var showCamera = false
    @State private var showSettings = false
    @State private var refreshing = false
    @State private var openRequest: ProjectOpenRequest?
    @State private var openingRAWPreview: OpeningRAWPreview?
    @State private var retrySource: ProjectSource?
    @State private var errorMessage: String?
    private let library = ProjectLibrary.application
    @State private var opener = ProjectOpener(library: .application)

    private var loading: Bool { refreshing || openRequest != nil }

    private var language: AppLanguage {
        AppLanguage(rawValue: preferredLanguage) ?? (locale.identifier.hasPrefix("zh") ? .zhCN : .en)
    }

    private var configuration: ProviderConfiguration {
        (try? JSONDecoder().decode(ProviderConfiguration.self, from: providerData)) ?? ProviderConfiguration()
    }

    var body: some View {
        ZStack {
            if let editor {
                EditorView(model: editor, language: language, configuration: configuration,
                           onSettings: { showSettings = true }, onClose: closeEditor)
            } else if let preview = openingRAWPreview, preview.requestID == openRequest?.id {
                rawLoadingView(preview.frame)
            } else {
                projectList
            }
        }
        .background(Color.filmCanvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.filmAccent)
        .task { await loadMetadata() }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            startOpening(.photos(item))
            pickerItem = nil
        }
        .task(id: openRequest?.id) {
            if let request = openRequest { await open(request) }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            switch result {
            case .success(let url): startOpening(.file(url, scoped: true))
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { errorMessage = error.localizedDescription }
            }
        }
        .sheet(isPresented: $showSettings) {
            AgentSettingsView(
                language: language, preferredLanguage: $preferredLanguage, configuration: configuration,
                presets: providers
            ) { value in
                if configuration != value { editor?.sendPhoto = false; editor?.cancelRequest() }
                providerData = (try? JSONEncoder().encode(value)) ?? Data()
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraImportSheet(language: language, opener: opener, onImport: loadMetadata)
        }
        .alert(language.text("Couldn’t open photo", "照片打开失败"), isPresented: errorBinding) {
            if let retrySource {
                Button(language.text("Retry", "重试")) { startOpening(retrySource) }
                    .accessibilityIdentifier("library.retry")
            }
            Button(language.text("Close", "关闭"), role: .cancel) {
                errorMessage = nil
                retrySource = nil
            }
        } message: { Text(errorMessage ?? "") }
    }

    private func rawLoadingView(_ frame: RawEmbeddedPreview.Frame) -> some View {
        VStack(spacing: 10) {
            HStack {
                ProgressView(language.text("Decoding RAW…", "正在解码 RAW…"))
                    .accessibilityIdentifier("library.loading")
                Spacer()
                Button(language.text("Cancel", "取消")) { openRequest = nil }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("library.cancel-opening")
            }
            .font(.subheadline)
            Image(decorative: frame.image, scale: 1, orientation: swiftUIOrientation(frame.orientation))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            Text(language.text("Camera-embedded preview", "相机内嵌预览"))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("library.raw-import-preview")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private func swiftUIOrientation(_ orientation: CGImagePropertyOrientation) -> Image.Orientation {
        switch orientation {
        case .up: .up
        case .upMirrored: .upMirrored
        case .down: .down
        case .downMirrored: .downMirrored
        case .left: .left
        case .leftMirrored: .leftMirrored
        case .right: .right
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private var projectList: some View {
        let language = self.language
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                Text(language.text("LumaSway", "弄影"))
                    .font(.system(size: 39, weight: .semibold)).tracking(-1.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language.text("Settings", "设置"))
                .accessibilityIdentifier("library.settings")
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current) {
                    Label(language.text("Photos", "照片"), systemImage: "photo.on.rectangle.angled")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color.filmCanvas)
                .accessibilityIdentifier("library.photos")
                Button { showFiles = true } label: {
                    Label(language.text("Files", "文件"), systemImage: "folder")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("library.files")
                Menu {
                    Button { showCamera = true } label: {
                        Label(language.text("From camera", "从相机导入"), systemImage: "camera")
                    }
                    .accessibilityIdentifier("library.camera-import")
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(minHeight: 32)
                        .frame(width: 28)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(language.text("More import options", "更多导入方式"))
                .accessibilityIdentifier("library.more-import")
            }
            .font(.subheadline.weight(.semibold))
            .disabled(loading || schema == nil)
            if loading {
                HStack {
                    ProgressView(openRequest == nil
                                 ? language.text("Refreshing projects…", "正在刷新项目…")
                                 : language.text("Opening photo…", "正在打开照片…"))
                        .accessibilityIdentifier("library.loading")
                    Spacer()
                    if openRequest != nil {
                        Button(language.text("Cancel", "取消")) { openRequest = nil }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("library.cancel-opening")
                    }
                }
                .font(.footnote)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if projects.isEmpty {
                        sampleTile
                    } else {
                        HStack {
                            Text(language.text("Recent projects", "最近项目"))
                                .font(.headline).accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button(action: openSample) {
                                Text(language.text("Try sample", "试用样片"))
                                    .font(.footnote).frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                                .buttonStyle(.plain)
                                .disabled(loading || schema == nil)
                                .accessibilityIdentifier("library.sample")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 12)], spacing: 18) {
                            ForEach(projects) { project in
                                recentTile(project, latest: project.id == projects.first?.id)
                            }
                        }
                    }
                }
                .padding(.bottom, 15)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private var sampleTile: some View {
        Button(action: openSample) {
            VStack(alignment: .leading, spacing: 11) {
                Image(uiImage: UIImage(named: "rainy-street.jpg") ?? UIImage())
                    .resizable().scaledToFill()
                    .frame(height: 318)
                    .frame(maxWidth: .infinity)
                    .clipShape(.rect(cornerRadius: 14))
                    .accessibilityHidden(true)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(language.text("After the rain", "雨后街角")).font(.headline)
                        Text(language.text("Edit sample photo", "编辑演示照片")).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.subheadline).foregroundStyle(Color.filmAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading || schema == nil)
        .accessibilityIdentifier("library.sample")
    }

    private func openSample() {
        if let source = Bundle.main.url(forResource: "rainy-street", withExtension: "jpg") {
            startOpening(.file(source, scoped: false))
        }
    }

    private func recentTile(_ project: MobileProject, latest: Bool) -> some View {
        Button { startOpening(.recent(project)) } label: {
            VStack(alignment: .leading, spacing: 7) {
                Group {
                    if let image = UIImage(contentsOfFile: project.thumbnail.path) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Rectangle().fill(Color.filmPanel).overlay(Image(systemName: "photo"))
                    }
                }
                .frame(height: 132).frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: 9))
                .accessibilityHidden(true)
                Text(project.name == "rainy-street" ? language.text("After the rain", "雨后街角") : project.name)
                    .font(.subheadline.weight(.medium)).lineLimit(1)
                Text(project.modified, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading || schema == nil)
        .accessibilityIdentifier(latest ? "library.latest" : "library.recent.\(project.id.lastPathComponent)")
    }

    private func loadMetadata() async {
        let library = self.library
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                (try RustSession.loadSchema(), try RustSession.loadProviders(), try library.list())
            }.value
            schema = data.0
            providers = data.1
            projects = data.2
        } catch { errorMessage = error.localizedDescription }
    }

    private func closeEditor() {
        editor?.cancelRequest()
        refreshing = true
        editor = nil
        Task {
            await loadMetadata()
            refreshing = false
        }
    }

    private func startOpening(_ source: ProjectSource) {
        guard schema != nil, !loading else { return }
        errorMessage = nil
        retrySource = nil
        openRequest = ProjectOpenRequest(source: source)
    }

    private func open(_ request: ProjectOpenRequest) async {
        guard let schema else { return }
        defer {
            if openingRAWPreview?.requestID == request.id { openingRAWPreview = nil }
            if openRequest?.id == request.id { openRequest = nil }
        }
        do {
            let project: OpenProject
            switch request.source {
            case .photos(let item):
                guard let transfer = try await item.loadTransferable(type: PickedPhoto.self) else {
                    throw CocoaError(.fileReadUnknown)
                }
                defer { try? FileManager.default.removeItem(at: transfer.file.deletingLastPathComponent()) }
                project = try await importFile(transfer.file, scoped: false, requestID: request.id)
            case .file(let url, let scoped):
                project = try await importFile(url, scoped: scoped, requestID: request.id)
            case .recent(let recent):
                project = try await opener.resume(recent)
            }
            guard !Task.isCancelled, openRequest?.id == request.id else {
                if request.source.createsProject { await opener.discardImport(project.project) }
                return
            }
            editor = EditorModel(project, schema: schema, library: library)
        } catch {
            guard !Task.isCancelled, openRequest?.id == request.id else { return }
            retrySource = request.source
            errorMessage = error.localizedDescription
        }
    }

    private func importFile(_ url: URL, scoped: Bool, requestID: UUID) async throws -> OpenProject {
        guard AppleImageDecoder.isRaw(url) else { return try await opener.importFile(url, scoped: scoped) }

        let thumbnail = Task.detached(priority: .userInitiated) {
            let accessed = scoped && url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            return RawEmbeddedPreview.thumbnail(url, maxEdge: 1200)
        }
        let publish = Task {
            guard let frame = await thumbnail.value, !Task.isCancelled, openRequest?.id == requestID else { return }
            openingRAWPreview = OpeningRAWPreview(requestID: requestID, frame: frame)
        }
        defer { thumbnail.cancel(); publish.cancel() }
        return try await opener.importFile(url, scoped: scoped)
    }
}
