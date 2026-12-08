import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

extension Color {
    static let filmCanvas = Color(red: 20 / 255, green: 20 / 255, blue: 19 / 255)
    static let filmPanel = Color(red: 29 / 255, green: 29 / 255, blue: 27 / 255)
    static let filmAccent = Color(red: 234 / 255, green: 200 / 255, blue: 139 / 255)
}

extension Image.Orientation {
    init(_ orientation: CGImagePropertyOrientation) {
        self = switch orientation {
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
}

@main struct LumaSwayApp: App {
    init() {
        _ = CameraImportSheet.stagingRoot
        _ = PortableProject.stagingRoot
    }

    var body: some Scene {
        WindowGroup { LibraryView() }
    }
}

private enum ProjectSource {
    case local(LocalPhotoSource)
    case batch([LocalPhotoSource])
    case recent(MobileProject)
    case fullRAW(MobileProject)
    case embeddedPreview(MobileProject)

    var isBatch: Bool {
        if case .batch = self { return true }
        return false
    }
}

private enum ProjectConfirmation {
    case delete(MobileProject)
    case createFullRAW(MobileProject)
}

private struct ProjectOpenRequest: Identifiable {
    let id = UUID()
    let source: ProjectSource
    let projectThumbnail: CGImage?
}

private struct OpeningPhotoPreview {
    enum Source {
        case camera(RawEmbeddedPreview.Frame)
        case project(CGImage)
    }

    let requestID: UUID
    let source: Source
}

private enum ProjectTransfer {
    case restoring, preparingCopy, cancelling

    func status(in language: AppLanguage) -> String {
        switch self {
        case .restoring: language.text("Restoring project…", "正在恢复项目…")
        case .preparingCopy: language.text("Preparing project copy…", "正在准备项目副本…")
        case .cancelling: language.text("Cancelling…", "正在取消…")
        }
    }
}

struct LibraryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("ios.language") private var preferredLanguage = ""
    @AppStorage("ios.agent") private var providerData = Data()
    @State private var schema: SchemaDocument?
    @State private var providers: [ProviderPreset] = []
    @State private var projects: [MobileProject] = []
    @State private var editor: EditorModel?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var rawPickerItems: [PhotosPickerItem] = []
    @State private var showRawPicker = false
    @State private var showLimitedPhotoAccess = false
    @State private var photoAccessRetry: ProjectSource?
    @State private var photoOriginalError: PhotoOriginalError?
    @State private var showFiles = false
    @State private var selectingProjectFile = false
    @State private var showingProjectCopy = false
    @State private var projectCopy: URL?
    @State private var incomingProjectCopies: [URL] = []
    @State private var projectTransfer: ProjectTransfer?
    @State private var projectTransferTask: Task<Void, Never>?
    @State private var showCamera = false
    @State private var showSettings = false
    @State private var refreshing = false
    @State private var openRequest: ProjectOpenRequest?
    @State private var openingPreview: OpeningPhotoPreview?
    @State private var retrySource: ProjectSource?
    @State private var errorMessage: String?
    @State private var errorTitle: String?
    @State private var projectConfirmation: ProjectConfirmation?
    @State private var batchProcessed = 0
    @State private var batchImported = 0
    @State private var batchSummary: String?
    private let library = ProjectLibrary.application
    @State private var opener = ProjectOpener(library: .application)

    private var loading: Bool { refreshing || openRequest != nil || projectTransfer != nil }

    private var canRestoreIncomingProject: Bool {
        !incomingProjectCopies.isEmpty && scenePhase == .active && schema != nil && editor == nil && !loading &&
        !showSettings && !showCamera && !showingProjectCopy && !showFiles && !showRawPicker && !showLimitedPhotoAccess &&
        projectConfirmation == nil && errorMessage == nil
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: preferredLanguage) ?? (locale.identifier.hasPrefix("zh") ? .zhCN : .en)
    }

    private var configuration: ProviderConfiguration {
        ProviderConfiguration.effective(saved: providerData)
    }

    var body: some View {
        ZStack {
            if let editor {
                EditorView(model: editor, language: language, configuration: configuration,
                           onSettings: { showSettings = true }, onClose: closeEditor)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if !incomingProjectCopies.isEmpty {
                            Text(language.text("Return to Projects to open the copy from Files.",
                                               "返回项目库后打开「文件」中的项目副本。"))
                                .font(.footnote)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.filmPanel)
                                .accessibilityIdentifier("editor.incoming-project")
                        }
                    }
            } else if let preview = openingPreview, preview.requestID == openRequest?.id {
                photoLoadingView(preview.source)
            } else {
                projectList
            }
        }
        .background(Color.filmCanvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(.filmAccent)
        .task { await loadMetadata() }
        .onOpenURL { url in
            guard PortableProject.isProjectURL(url), !incomingProjectCopies.contains(url) else { return }
            incomingProjectCopies.append(url)
        }
        .onChange(of: canRestoreIncomingProject) { _, ready in
            if ready { restoreProject(incomingProjectCopies.removeFirst(), openInEditor: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { discardTransientImageCaches() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            discardTransientImageCaches()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            startImporting(items.map(LocalPhotoSource.photos))
            pickerItems = []
        }
        .onChange(of: rawPickerItems) { _, items in
            guard let item = items.first else { return }
            startOpening(.local(.rawOriginal(item)))
            rawPickerItems = []
        }
        .photosPicker(isPresented: $showRawPicker, selection: $rawPickerItems, maxSelectionCount: 1,
                      matching: .images, preferredItemEncoding: .current, photoLibrary: .shared())
        .task(id: openRequest?.id) {
            if let request = openRequest { await open(request) }
        }
        .fileImporter(isPresented: $showFiles,
                      allowedContentTypes: selectingProjectFile ? [PortableProject.contentType] : [.image],
                      allowsMultipleSelection: !selectingProjectFile) { result in
            switch result {
            case .success(let urls):
                if selectingProjectFile {
                    if let url = urls.first { restoreProject(url) }
                } else {
                    startImporting(urls.map { .file($0, scoped: true) })
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    if selectingProjectFile {
                        reportProjectTransferError(error, title: language.text("Couldn’t restore project", "项目恢复失败"))
                    } else {
                        errorMessage = error.localizedDescription
                    }
                }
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
            CameraImportSheet(language: language, opener: opener) { imported in
                projects.append(contentsOf: imported)
                projects.sort { $0.modified > $1.modified }
            }
        }
        .sheet(isPresented: $showingProjectCopy, onDismiss: discardProjectCopy) {
            if let projectCopy {
                FileCopyPicker(file: projectCopy, onDismiss: { showingProjectCopy = false })
            }
        }
        .sheet(isPresented: $showLimitedPhotoAccess, onDismiss: {
            if let photoAccessRetry {
                self.photoAccessRetry = nil
                startOpening(photoAccessRetry)
            }
        }) {
            LimitedPhotoAccessPicker { identifiers in
                if case .local(.rawOriginal(let item))? = retrySource,
                   let identifier = item.itemIdentifier, identifiers.contains(identifier) {
                    photoAccessRetry = retrySource
                }
                showLimitedPhotoAccess = false
            }
            .interactiveDismissDisabled()
        }
        .alert(importErrorTitle, isPresented: errorBinding) {
            if photoOriginalError == .limitedSelectionRequired {
                Button(language.text("Manage Photos Access", "管理相册访问")) { showLimitedPhotoAccess = true }
                    .accessibilityIdentifier("library.manage-photo-access")
            } else if photoOriginalError == .permissionRequired {
                Button(language.text("Open Settings", "打开系统设置")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else if case .embeddedPreview? = retrySource, let retrySource {
                Button(language.text("Create Preview Project", "创建预览项目")) { startOpening(retrySource) }
                    .accessibilityIdentifier("library.create-embedded-preview")
            } else if let retrySource {
                Button(retrySource.isBatch ? language.text("Retry failed photos", "重试失败的照片")
                       : language.text("Retry", "重试")) { startOpening(retrySource) }
                    .accessibilityIdentifier("library.retry")
            }
            Button(language.text("Close", "关闭"), role: .cancel) {
                errorMessage = nil
                errorTitle = nil
                if retrySource?.isBatch != true { retrySource = nil }
            }
        } message: { Text(errorMessage ?? "") }
    }

    private func photoLoadingView(_ source: OpeningPhotoPreview.Source) -> some View {
        let (image, orientation, status, label, identifier): (CGImage, Image.Orientation, String, String, String) = switch source {
        case .camera(let frame):
            (frame.image, .init(frame.orientation), language.text("Decoding RAW…", "正在解码 RAW…"),
             language.text("Camera-embedded preview", "相机内嵌预览"), "library.raw-import-preview")
        case .project(let thumbnail):
            (thumbnail, .up, language.text("Opening photo…", "正在打开照片…"),
             language.text("Saved project thumbnail", "已保存的项目缩略图"), "library.project-thumbnail-preview")
        }
        return VStack(spacing: 10) {
            HStack {
                ProgressView(status)
                    .accessibilityIdentifier("library.loading")
                Spacer()
                Button(language.text("Cancel", "取消"), action: cancelOpening)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("library.cancel-opening")
            }
            .font(.subheadline)
            Image(decorative: image, scale: 1, orientation: orientation)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: {
            if !$0 {
                errorMessage = nil
                errorTitle = nil
                photoOriginalError = nil
            }
        })
    }

    private var importErrorTitle: String {
        errorTitle ?? (retrySource?.isBatch == true ? language.text("Import incomplete", "批量导入未完成")
            : language.text("Couldn’t open photo", "照片打开失败"))
    }

    private var projectList: some View {
        let language = self.language
        let accessibility = dynamicTypeSize.isAccessibilitySize
        let imports = accessibility ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        let recentHeader = accessibility ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        let columns = accessibility ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 144), spacing: 12)]
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                Text(language.text("LumaSway", "弄影"))
                    .font(.largeTitle.weight(.semibold)).tracking(-1.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(language.text("Settings", "设置"))
                .accessibilityIdentifier("library.settings")
            }
            imports {
                PhotosPicker(selection: $pickerItems, selectionBehavior: .ordered, matching: .images,
                             preferredItemEncoding: .current) {
                    Label(language.text("Photos", "照片"), systemImage: "photo.on.rectangle.angled")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color.filmCanvas)
                .accessibilityIdentifier("library.photos")
                Button {
                    selectingProjectFile = false
                    showFiles = true
                } label: {
                    Label(language.text("Files", "文件"), systemImage: "folder")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("library.files")
                Menu {
                    Button { showRawPicker = true } label: {
                        Label(language.text("RAW original from Photos…", "相册 RAW 原片…"), systemImage: "camera.aperture")
                    }
                    .accessibilityIdentifier("library.raw-original")
                    Button {
                        selectingProjectFile = true
                        showFiles = true
                    } label: {
                        Label(language.text("Restore Project…", "恢复项目…"), systemImage: "folder.badge.plus")
                    }
                    .accessibilityIdentifier("library.restore-project")
                    Button { showCamera = true } label: {
                        Label(language.text("From camera", "从相机导入"), systemImage: "camera")
                    }
                    .accessibilityIdentifier("library.camera-import")
                } label: {
                    if accessibility {
                        Label(language.text("More", "更多导入"), systemImage: "ellipsis")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    } else {
                        Image(systemName: "ellipsis")
                            .frame(minHeight: 32)
                            .frame(width: 28)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(language.text("More import options", "更多导入方式"))
                .accessibilityIdentifier("library.more-import")
            }
            .font(.subheadline.weight(.semibold))
            .disabled(loading || schema == nil)
            if loading {
                HStack {
                    ProgressView(openingMessage)
                        .accessibilityIdentifier("library.loading")
                    Spacer()
                    if openRequest != nil {
                        Button(language.text("Cancel", "取消"), action: cancelOpening)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("library.cancel-opening")
                    } else if projectTransfer != nil {
                        Button(language.text("Cancel", "取消"), action: cancelProjectTransfer)
                            .frame(minHeight: 44)
                            .disabled(projectTransfer == .cancelling)
                            .accessibilityIdentifier("library.cancel-transfer")
                    }
                }
                .font(.footnote)
            }
            if let batchSummary {
                VStack(alignment: .leading, spacing: 0) {
                    Text(batchSummary).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("library.batch-result")
                    if let retrySource, retrySource.isBatch {
                        Button { startOpening(retrySource) } label: {
                            Text(language.text("Retry failed photos", "重试失败的照片"))
                                .font(.footnote)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(loading)
                        .accessibilityIdentifier("library.batch-retry")
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if projects.isEmpty {
                        sampleTile
                    } else {
                        recentHeader {
                            Text(language.text("Recent projects", "最近项目"))
                                .font(.headline).accessibilityAddTraits(.isHeader)
                            if !accessibility { Spacer() }
                            Button(action: openSample) {
                                Text(language.text("Try sample", "试用样片"))
                                    .font(.footnote).frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                                .buttonStyle(.plain)
                                .disabled(loading || schema == nil)
                                .accessibilityIdentifier("library.sample")
                        }
                        LazyVGrid(columns: columns, spacing: 18) {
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
        .alert(projectConfirmationTitle, isPresented: projectConfirmationBinding, presenting: projectConfirmation) { action in
            switch action {
            case .delete(let project):
                Button(language.text("Delete", "删除"), role: .destructive) { removeProject(project) }
            case .createFullRAW(let project):
                Button(language.text("Create Project", "创建项目")) { startOpening(.fullRAW(project)) }
            }
            Button(language.text("Cancel", "取消"), role: .cancel) {}
        } message: { action in
            switch action {
            case .delete(let project):
                Text(language.text(
                    "This permanently deletes “\(projectName(project))”, its edits, and its imported copy from LumaSway.",
                    "将从弄影永久删除「\(projectName(project))」、其编辑记录与导入副本。"
                ))
            case .createFullRAW:
                Text(language.text(
                    "Start a new project from the camera original. The embedded preview project keeps its edits.",
                    "从相机原片开始一个新项目。内嵌预览项目会保留已有编辑。"
                ))
            }
        }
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
            startOpening(.local(.file(source, scoped: false)))
        }
    }

    private func recentTile(_ project: MobileProject, latest: Bool) -> some View {
        let sourceLabel: String? = switch project.source {
        case .raw: "RAW"
        case .embeddedPreview: language.text("Embedded preview", "内嵌预览")
        case .other: nil
        }
        return RecentProjectButton(project: project, title: projectName(project), sourceLabel: sourceLabel) { thumbnail in
            startOpening(.recent(project), projectThumbnail: thumbnail)
        }
        .accessibilityIdentifier(latest ? "library.latest" : "library.recent.\(project.id.lastPathComponent)")
        .overlay(alignment: .bottomTrailing) {
            Menu {
                if project.canCreateFullRAWProject {
                    Button { projectConfirmation = .createFullRAW(project) } label: {
                        Label(language.text("Create Full RAW Project…", "用完整 RAW 创建项目…"), systemImage: "photo.badge.plus")
                    }
                    .accessibilityIdentifier("library.create-full-raw")
                }
                Button { saveProjectCopy(project) } label: {
                    Label(language.text("Save Project Copy…", "保存项目副本…"), systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("library.save-project-copy")
                Button(role: .destructive) { projectConfirmation = .delete(project) } label: {
                    Label(language.text("Delete Project", "删除项目"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(language.text("Actions for \(projectName(project))", "「\(projectName(project))」的项目操作"))
            .accessibilityIdentifier(latest ? "library.latest-actions" : "library.actions.\(project.id.lastPathComponent)")
        }
        .disabled(loading || schema == nil)
    }

    private func projectName(_ project: MobileProject) -> String {
        project.name == "rainy-street" ? language.text("After the rain", "雨后街角") : project.name
    }

    private var projectConfirmationTitle: String {
        switch projectConfirmation {
        case .delete: language.text("Delete Project?", "删除项目？")
        case .createFullRAW: language.text("Create Full RAW Project?", "创建完整 RAW 项目？")
        case nil: ""
        }
    }

    private var projectConfirmationBinding: Binding<Bool> {
        Binding(get: { projectConfirmation != nil }, set: { if !$0 { projectConfirmation = nil } })
    }

    private func removeProject(_ project: MobileProject) {
        guard !loading else { return }
        refreshing = true
        batchSummary = nil
        retrySource = nil
        Task {
            defer { refreshing = false }
            do {
                try await opener.remove(project)
                projects.removeAll { $0.id == project.id }
            } catch {
                errorTitle = language.text("Couldn’t delete project", "项目删除失败")
                errorMessage = error.localizedDescription
            }
        }
    }

    private func restoreProject(_ url: URL, openInEditor: Bool = false) {
        guard !loading else { return }
        projectTransfer = .restoring
        batchSummary = nil
        projectTransferTask = Task {
            var projectToOpen: MobileProject?
            defer {
                finishProjectTransfer()
                if let projectToOpen { startOpening(.recent(projectToOpen)) }
            }
            do {
                let (restored, needsRAWDecoder) = try await opener.restoreProject(url)
                guard !Task.isCancelled else {
                    await opener.discardImport(restored)
                    return
                }
                projects.updateRecent(restored.id, with: restored)
                batchSummary = language.text("Project restored", "已恢复项目")
                if needsRAWDecoder {
                    offerEmbeddedPreview(for: restored, title: language.text("RAW project restored", "已恢复 RAW 项目"))
                } else if openInEditor, incomingProjectCopies.isEmpty {
                    projectToOpen = restored
                }
            } catch {
                guard !Task.isCancelled else { return }
                reportProjectTransferError(error, title: language.text("Couldn’t restore project", "项目恢复失败"))
            }
        }
    }

    private func saveProjectCopy(_ project: MobileProject) {
        guard !loading else { return }
        projectTransfer = .preparingCopy
        projectTransferTask = Task {
            defer { finishProjectTransfer() }
            do {
                let copy = try await opener.prepareProjectCopy(project)
                guard !Task.isCancelled else {
                    await opener.discardProjectCopy(copy)
                    return
                }
                projectCopy = copy
                showingProjectCopy = true
            } catch {
                guard !Task.isCancelled else { return }
                reportProjectTransferError(error, title: language.text("Couldn’t save project copy", "项目副本保存失败"))
            }
        }
    }

    private func cancelProjectTransfer() {
        guard let projectTransferTask else { return }
        projectTransfer = .cancelling
        projectTransferTask.cancel()
    }

    private func finishProjectTransfer() {
        projectTransferTask = nil
        projectTransfer = nil
    }

    private func discardProjectCopy() {
        guard let projectCopy else { return }
        self.projectCopy = nil
        Task { await opener.discardProjectCopy(projectCopy) }
    }

    private func reportProjectTransferError(_ error: Error, title: String) {
        retrySource = nil
        errorTitle = title
        errorMessage = (error as? ProjectTransferError)?.message(in: language) ?? error.localizedDescription
    }

    private func offerEmbeddedPreview(for project: MobileProject, title: String) {
        photoOriginalError = nil
        retrySource = .embeddedPreview(project)
        errorTitle = title
        errorMessage = language.text(
            "This iOS version can’t decode the RAW original. If the file contains a readable camera preview, you can use it to start a separate project. The RAW project keeps its original and edits.",
            "当前 iOS 版本无法解码 RAW 原片。如果原片含有可读取的相机内嵌预览，可用它另建项目。RAW 项目会保留原片与已有编辑。"
        )
    }

    private func loadMetadata() async {
        let library = self.library
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                let providers = ProviderConfiguration.allowsExternalProviders
                    ? try ProviderConfiguration.catalog.get().providers : []
                return (try RustSession.loadSchema(), providers, try library.list())
            }.value
            schema = data.0
            providers = data.1
            projects = data.2
        } catch { errorMessage = error.localizedDescription }
    }

    private func discardTransientImageCaches() {
        let activeEditor = editor
        Task {
            await opener.discardWarmProject()
            await activeEditor?.discardCachedPreviews()
        }
    }

    private func closeEditor() {
        guard let closingEditor = editor else { return }
        closingEditor.cancelRequest()
        let snapshot = closingEditor.resumeSnapshot()
        let project = closingEditor.project
        let currentProjects = projects
        let library = self.library
        refreshing = true
        editor = nil
        Task {
            if scenePhase == .active, let snapshot { await opener.remember(snapshot) }
            await closingEditor.finishThumbnailUpdate()
            projects = await Task.detached(priority: .userInitiated) {
                library.refresh(project, in: currentProjects)
            }.value
            refreshing = false
        }
    }

    private func startOpening(_ source: ProjectSource, projectThumbnail: CGImage? = nil) {
        guard schema != nil, !loading else { return }
        errorMessage = nil
        errorTitle = nil
        photoOriginalError = nil
        retrySource = nil
        batchSummary = nil
        batchProcessed = 0
        batchImported = 0
        openRequest = ProjectOpenRequest(source: source, projectThumbnail: projectThumbnail)
    }

    private func startImporting(_ sources: [LocalPhotoSource]) {
        guard let first = sources.first else { return }
        startOpening(sources.count == 1 ? .local(first) : .batch(sources))
    }

    private var openingMessage: String {
        if let projectTransfer { return projectTransfer.status(in: language) }
        if case .batch(let sources) = openRequest?.source {
            let index = min(batchProcessed + 1, sources.count)
            return language.text("Importing \(index) of \(sources.count)…", "正在导入第 \(index) 张，共 \(sources.count) 张…")
        }
        if case .fullRAW = openRequest?.source {
            return language.text("Decoding the RAW original…", "正在解码 RAW 原片…")
        }
        if case .embeddedPreview = openRequest?.source {
            return language.text("Reading the camera preview…", "正在读取相机内嵌预览…")
        }
        return openRequest == nil ? language.text("Refreshing projects…", "正在刷新项目…")
            : language.text("Opening photo…", "正在打开照片…")
    }

    private func batchResult(total: Int) -> String {
        language.text("Imported \(batchImported) of \(total)", "已导入 \(batchImported) 张，共 \(total) 张")
    }

    private func cancelOpening() {
        if case .batch(let sources) = openRequest?.source {
            batchSummary = batchResult(total: sources.count)
        }
        openRequest = nil
    }

    private func open(_ request: ProjectOpenRequest) async {
        guard let schema else { return }
        defer {
            if openingPreview?.requestID == request.id { openingPreview = nil }
            if openRequest?.id == request.id { openRequest = nil }
        }
        do {
            let project: OpenProject
            switch request.source {
            case .local(let source):
                project = try await source.withFile { url, scoped in
                    try await importFile(url, scoped: scoped, requestID: request.id)
                }
            case .batch(let sources):
                await openBatch(sources, requestID: request.id)
                return
            case .recent(let recent):
                project = try await reopen(recent, request: request)
            case .fullRAW(let preview):
                project = try await opener.createFullRAWProject(from: preview)
            case .embeddedPreview(let raw):
                project = try await opener.createEmbeddedPreviewProject(from: raw)
            }
            guard !Task.isCancelled, openRequest?.id == request.id else {
                switch request.source {
                case .local, .fullRAW, .embeddedPreview: await opener.discardImport(project.project)
                case .batch, .recent: break
                }
                return
            }
            editor = EditorModel(project, schema: schema, library: library)
        } catch {
            guard !Task.isCancelled, openRequest?.id == request.id else { return }
            retrySource = request.source
            switch request.source {
            case .fullRAW:
                errorTitle = language.text("Couldn’t create full RAW project", "无法创建完整 RAW 项目")
                if case .rawDecoderUnavailable? = error as? ProjectTransferError {
                    retrySource = nil
                }
            case .embeddedPreview:
                retrySource = nil
                errorTitle = language.text("Couldn’t create preview project", "无法创建预览项目")
            case .recent(let recent) where recent.source == .raw:
                if case .rawDecoderUnavailable? = error as? ProjectTransferError {
                    offerEmbeddedPreview(for: recent, title: language.text("RAW decoder unavailable", "RAW 解码器不可用"))
                    return
                }
            default:
                break
            }
            photoOriginalError = error as? PhotoOriginalError
            errorMessage = (error as? ProjectTransferError)?.message(in: language)
                ?? photoOriginalError?.message(in: language)
                ?? error.localizedDescription
        }
    }

    private func openBatch(_ sources: [LocalPhotoSource], requestID: UUID) async {
        let failed = await LocalPhotoBatch.run(sources, opener: opener, isCurrent: { openRequest?.id == requestID }) {
            processed, project in
            batchProcessed = processed
            if let project {
                batchImported += 1
                projects.insert(project, at: 0)
            }
        }
        guard !Task.isCancelled, openRequest?.id == requestID else { return }
        let summary = batchResult(total: sources.count)
        batchSummary = summary
        if !failed.isEmpty {
            retrySource = .batch(failed.map(\.source))
            let filenames = failed.prefix(3).map { failure in
                failure.filename.map {
                    String($0.components(separatedBy: .newlines).joined(separator: " ").prefix(96))
                } ?? language.text("Photo \(failure.index + 1)", "第 \(failure.index + 1) 张照片")
            }
            var details = filenames.joined(separator: "\n")
            let remaining = failed.count - filenames.count
            if remaining > 0 {
                details += "\n" + language.text("And \(remaining) more", "另有 \(remaining) 张")
            }
            errorMessage = summary + "\n\n" + language.text("Couldn’t import", "未能导入") + "\n" + details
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
            openingPreview = OpeningPhotoPreview(requestID: requestID, source: .camera(frame))
        }
        defer { thumbnail.cancel(); publish.cancel() }
        return try await opener.importFile(url, scoped: scoped)
    }

    private func reopen(_ project: MobileProject, request: ProjectOpenRequest) async throws -> OpenProject {
        let publish = Task {
            // Fast reopens can go directly to the canvas without flashing a loading image.
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            let thumbnail = if let image = request.projectThumbnail { image }
                else { await ProjectLibrary.loadThumbnail(at: project.thumbnail) }
            guard let thumbnail, !Task.isCancelled, openRequest?.id == request.id else { return }
            openingPreview = OpeningPhotoPreview(requestID: request.id, source: .project(thumbnail))
        }
        defer { publish.cancel() }
        return try await opener.resume(project)
    }
}

private struct LimitedPhotoAccessPicker: UIViewControllerRepresentable {
    let onDismiss: @MainActor ([String]) -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(onDismiss: onDismiss)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private var presentedPicker = false
        private let onDismiss: @MainActor ([String]) -> Void

        init(onDismiss: @escaping @MainActor ([String]) -> Void) {
            self.onDismiss = onDismiss
            super.init(nibName: nil, bundle: nil)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !presentedPicker else { return }
            presentedPicker = true
            guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited else {
                onDismiss([])
                return
            }
            Task {
                let identifiers = await PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self)
                onDismiss(identifiers)
            }
        }
    }
}

private struct RecentProjectButton: View {
    let project: MobileProject
    let title: String
    let sourceLabel: String?
    let onOpen: (CGImage?) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var thumbnail: CGImage?

    private var updatedDate: Text {
        Text(project.modified, format: .dateTime.month(.abbreviated).day().hour().minute())
    }

    var body: some View {
        Button { onOpen(thumbnail) } label: {
            VStack(alignment: .leading, spacing: 7) {
                thumbnailTile
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                    updatedDate
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.trailing, 44)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(sourceLabel.map { Text("\(Text(verbatim: $0)) · \(updatedDate)") } ?? updatedDate)
        .task(id: project.modified) {
            let loaded = await ProjectLibrary.loadThumbnail(at: project.thumbnail)
            if !Task.isCancelled { thumbnail = loaded }
        }
    }

    private var thumbnailTile: some View {
        Rectangle().fill(Color.filmPanel)
            .frame(height: 132)
            .overlay {
                if let thumbnail {
                    GeometryReader { geometry in
                        Image(decorative: thumbnail, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                } else {
                    Image(systemName: "photo")
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let sourceLabel {
                    Text(verbatim: sourceLabel)
                        .font(.caption)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.8), in: .rect(cornerRadius: 4))
                        .padding(6)
                }
            }
            .clipShape(.rect(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}
