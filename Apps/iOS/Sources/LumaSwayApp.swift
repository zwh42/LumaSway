import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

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

extension EnvironmentValues {
    @Entry var externalProvidersAllowed = ProviderConfiguration.allowsExternalProviders
}

struct LibraryView: View {
    private enum SettingsDestination: Identifiable {
        case general, providers
        var id: Self { self }
    }

    @State private var agentRegion = ProviderConfiguration.region
    private var externalProvidersAllowed: Bool { agentRegion != .unavailable }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("ios.language") private var preferredLanguage = ""
    @AppStorage("ios.agent") private var providerData = Data()
    @State private var schema: SchemaDocument?
    @AppStorage("ios.agent.cn") private var mainlandProviderData = Data()
    private var providers: [ProviderPreset] { (try? ProviderConfiguration.catalog.get().providers) ?? [] }
    @State private var projects: [MobileProject] = []
    @State private var editor: EditorModel?
    @State private var singlePhoto: PhotosPickerItem?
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
    @AppStorage("ios.review.shortlist.v1") private var shortlistData = Data()
    @State private var onlyShortlist = false
    @State private var quick = QuickAlbums()
    @State private var onlyQuick = false
    @State private var projectQuery = ""
    @FocusState private var searchingProjects: Bool
    @State private var review: ReviewSource?

    @State private var chooseFolder = false
    @State private var showCamera = false
    @State private var settings: SettingsDestination?
    @AppStorage("ios.library.modelTipDismissed") private var modelTipDismissed = false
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

    private var shortlisted: [MobileProject] {
        guard let ids = try? JSONDecoder().decode(Set<String>.self, from: shortlistData) else { return [] }
        return projects.filter { ids.contains($0.reviewID) }
    }

    private var loading: Bool { refreshing || openRequest != nil || projectTransfer != nil }

    private var canRestoreIncomingProject: Bool {
        !incomingProjectCopies.isEmpty && scenePhase == .active && schema != nil && editor == nil && !loading &&
        review == nil && !chooseFolder && settings == nil && !showCamera && !showingProjectCopy && !showFiles && !showRawPicker && !showLimitedPhotoAccess &&
        projectConfirmation == nil && errorMessage == nil
    }

    private var language: AppLanguage {
        AppLanguage(rawValue: preferredLanguage) ?? (locale.identifier.hasPrefix("zh") ? .zhCN : .en)
    }

    private var configuration: ProviderConfiguration {
        externalProvidersAllowed ? ProviderConfiguration.effective(saved: agentRegion == .mainland ? mainlandProviderData : providerData) : ProviderConfiguration()
    }

    var body: some View {
        ZStack {
            if let editor {
                EditorView(model: editor, language: language, configuration: configuration,
                           onSettings: { settings = configuration.isUnconfigured ? .providers : .general }, onClose: closeEditor)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if !incomingProjectCopies.isEmpty {
                            Text(language.text("Return to Projects to open the copy from Files.",
                                               "返回项目库后打开「文件」中的项目副本。"))
                                .font(.footnote)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.studioSurface)
                                .accessibilityIdentifier("editor.incoming-project")
                        }
                    }
            } else if let preview = openingPreview, preview.requestID == openRequest?.id {
                photoLoadingView(preview.source)
            } else {
                projectList
            }
        }
        .background(Color.white.ignoresSafeArea())
        .preferredColorScheme(.light)
        .tint(.studioInk)
        .environment(\.externalProvidersAllowed, externalProvidersAllowed)
        .task { await loadMetadata() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await ProviderConfiguration.monitorStorefront { region in
                guard agentRegion != region else { return }
                AgentAccess.lock()
                if agentRegion != .unavailable { AgentSendPermission.reset() }
                AgentActivity.shared.clear()
                settings = nil
                editor?.sendPhoto = false
                editor?.cancelRequest()
                editor?.providerIssue = nil
                agentRegion = region
            }
        }
        .onOpenURL { url in
            guard PortableProject.isProjectURL(url), !incomingProjectCopies.contains(url) else { return }
            incomingProjectCopies.append(url)
        }
        .onChange(of: canRestoreIncomingProject) { _, ready in
            if ready { restoreProject(incomingProjectCopies.removeFirst(), openInEditor: true) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                AgentAccess.lock(background: true)
                editor?.cancelRequest()
                discardTransientImageCaches()
            } else if phase == .active { AgentAccess.resume() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            AgentAccess.lock(background: true)
            editor?.cancelRequest()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if scenePhase == .active { AgentAccess.resume() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            discardTransientImageCaches()
        }
        .onChange(of: singlePhoto) { _, item in
            guard let item else { return }
            singlePhoto = nil
            startOpening(.local(.photos(item)))
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            startOpening(.batch(items.map(LocalPhotoSource.photos)))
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
        .fileImporter(isPresented: $chooseFolder, allowedContentTypes: [.folder]) { result in
            do { review = ReviewSource(folder: try result.get()) }
            catch where (error as? CocoaError)?.code == .userCancelled { }
            catch { errorMessage = error.localizedDescription }
        }
        .sheet(item: $review) { source in
            MobileReview(source: source, projects: projects, language: language, opener: opener, quick: quick,
                         refresh: { onlyShortlist = false; onlyQuick = false; await loadMetadata() }, save: { ids in
                shortlistData = (try? JSONEncoder().encode(ids)) ?? Data()
                onlyQuick = false
                onlyShortlist = true
                review = nil
            }) { project in
                review = nil
                startOpening(.recent(project))
            }
        }
        .sheet(item: $settings, onDismiss: { editor?.settingsRevision &+= 1 }) { destination in
            AgentSettingsView(
                language: language, preferredLanguage: $preferredLanguage, configuration: configuration,
                presets: externalProvidersAllowed ? providers : [], startWithAPI: destination == .providers && externalProvidersAllowed
            ) { value in
                guard agentRegion == ProviderConfiguration.region, externalProvidersAllowed,
                      value.isUnconfigured || (try? value.validate()) != nil else { return }
                if configuration != value { AgentAccess.lock(); editor?.sendPhoto = false; editor?.cancelRequest() }
                let data = (try? JSONEncoder().encode(value)) ?? Data()
                if agentRegion == .mainland { mainlandProviderData = data } else { providerData = data }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraImportSheet(language: language, opener: opener) { imported in
                if !imported.isEmpty { onlyShortlist = false; onlyQuick = false }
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
            openingHeader(status, preview: (label, identifier))
                .padding(.top, 14)
            Image(decorative: image, scale: 1, orientation: orientation)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background { PhotoBackdrop(image: image, orientation: orientation) }
    }

    // Keep the source on the light edge of the backdrop. The photo itself can be almost black.
    private func openingHeader(_ status: String, preview: (label: String, id: String)? = nil) -> some View {
        let large = dynamicTypeSize.isAccessibilitySize
        return HStack(spacing: 12) {
            ProgressView()
                .tint(.studioInk)
                .accessibilityLabel(status)
                .accessibilityIdentifier("library.loading")
            VStack(alignment: .leading, spacing: 2) {
                Text(status)
                    .font((large ? Font.caption : .subheadline).weight(.semibold))
                    .accessibilityHidden(true)
                if let preview {
                    Text(preview.label)
                        .font(large ? .caption2 : .footnote)
                        .foregroundStyle(Color.studioDetail)
                        .accessibilityIdentifier(preview.id)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if openRequest != nil || projectTransfer != nil {
                let cancel = language.text("Cancel", "取消")
                Button {
                    if openRequest != nil { cancelOpening() } else { cancelProjectTransfer() }
                } label: {
                    Group {
                        if large {
                            Image(systemName: "xmark").font(.system(size: 17, weight: .medium))
                        } else {
                            Text(cancel).font(.subheadline.weight(.medium)).padding(.horizontal, 16)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Capsule())
                    .photoGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .disabled(projectTransfer == .cancelling)
                .accessibilityLabel(cancel)
                .accessibilityIdentifier(openRequest != nil ? "library.cancel-opening" : "library.cancel-transfer")
            }
        }
        .foregroundStyle(Color.studioInk)
        .frame(minHeight: 48)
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
        let recentHeader = accessibility ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        let columns = accessibility || projects.count == 1 ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 144), spacing: 12)]
        return VStack(alignment: .leading, spacing: 12) {
            if loading { openingHeader(openingMessage) }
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
                VStack(alignment: .leading, spacing: 12) {
                    if projects.isEmpty && schema != nil && !loading && !accessibility {
                        firstPrint
                    }
                    importControls
                    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
                    if externalProvidersAllowed && !modelTipDismissed && configuration.isUnconfigured && !providers.isEmpty {
                        modelSetupTip
                    }
                    #endif
                    if projects.isEmpty && accessibility {
                        firstPrint
                    } else if !projects.isEmpty {
                        recentHeader {
                            Text(language.text("Continue editing", "继续编辑"))
                                .font(.title3.bold()).accessibilityAddTraits(.isHeader)
                            if !accessibility { Spacer() }
                            Button { review = ReviewSource() } label: {
                                Label(projectQuery.isEmpty ? language.text("Review", "选片") : language.text("Review all", "全部选片"),
                                      systemImage: "checkmark.circle")
                                    .font(.subheadline.weight(.medium))
                                    .frame(minHeight: 44)
                            }
                            .disabled(loading || schema == nil)
                            .accessibilityIdentifier("library.review")
                        }
                        .padding(.top, 4)
                        let picks = shortlisted
                        let collected = projects.filter { quick.target.members.contains($0.reviewID) }
                        quickHeader(count: collected.count)
                        if !onlyQuick && !picks.isEmpty {
                            Picker(language.text("Show projects", "显示项目"), selection: $onlyShortlist) {
                                Text(language.text("All", "全部")).tag(false)
                                Text(language.text("Shortlist", "候选") + " · \(picks.count)").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("library.shortlist")
                        }
                        let recent = onlyQuick ? collected : (onlyShortlist && !picks.isEmpty ? picks : projects)
                        if projects.count > 1 || !projectQuery.isEmpty { projectSearch }
                        let visible = recent.matchingProjectNames(projectQuery)
                        if onlyQuick && collected.isEmpty {
                            ContentUnavailableView {
                                Label(language.text("Empty collection", "相册里还没有照片"), systemImage: "bookmark")
                            } description: {
                                Text(language.text("Tap a bookmark on a project to collect it.", "轻点项目上的书签即可收藏。"))
                            } actions: {
                                Button(language.text("Show all projects", "显示全部项目")) {
                                    onlyQuick = false
                                    projectQuery = ""
                                }
                            }
                        } else if visible.isEmpty {
                            ContentUnavailableView {
                                Label(language.text("No matching projects", "没有匹配的项目"), systemImage: "magnifyingglass")
                            } actions: {
                                Button(language.text("Show all projects", "显示全部项目")) {
                                    projectQuery = ""
                                    onlyShortlist = false
                                    onlyQuick = false
                                    searchingProjects = false
                                }
                            }
                        } else {
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(visible) { project in
                                    recentTile(project, latest: project.id == projects.first?.id)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 15)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .onChange(of: projects.isEmpty) { if projects.isEmpty { projectQuery = "" } }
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
                    "This permanently deletes “\(project.name)”, its edits, and its imported copy from LumaSway.",
                    "将从弄影永久删除「\(project.name)」、其编辑记录与导入副本。"
                ))
            case .createFullRAW:
                Text(language.text(
                    "Start a new project from the camera original. The embedded preview project keeps its edits.",
                    "从相机原片开始一个新项目。内嵌预览项目会保留已有编辑。"
                ))
            }
        }
    }

    #if !LUMASWAY_LOCAL_ADVISOR_ONLY
    private var modelSetupTip: some View {
        HStack(spacing: 0) {
            Button { settings = .providers } label: {
                HStack(spacing: 12) {
                    AgentRobotIcon(size: 26)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(language.text("Connect an AI model", "接入大模型"))
                                .font(.subheadline.bold())
                            Image(systemName: "chevron.forward")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        Text(language.text("Use your own API key to edit with words.",
                                           "用自己的 API Key，让 AI 帮你调色。"))
                            .font(.footnote)
                            .foregroundStyle(Color.studioDetail)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("library.connect-model")
            Button { modelTipDismissed = true } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(language.text("Dismiss model setup tip", "关闭模型接入提示"))
            .accessibilityIdentifier("library.dismiss-model-tip")
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(uiColor: .separator), lineWidth: 0.5))
    }
    #endif

    private var firstPrint: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(language.text("Start with a photo", "从一张照片开始"))
                    .font(.system(.title, design: .serif, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if !dynamicTypeSize.isAccessibilitySize { settingsButton }
            }
            Text(language.text("Drag to compare. Your originals stay unchanged.", "拖动分界线看效果，调色保留原片。"))
                .font(.subheadline).foregroundStyle(Color.studioDetail)
                .fixedSize(horizontal: false, vertical: true)
            StudioSample(language: language)
                .containerRelativeFrame(.vertical) { length, _ in min(426, max(135, length * 0.41)) }
                .clipShape(.rect(cornerRadius: 12))
                .padding(.top, 12)
            HStack {
                Text(language.text("Original", "原片"))
                Spacer()
                Text(language.text("Platinum Print", "铂金柔调"))
            }
            .font(.caption.weight(.medium)).foregroundStyle(Color.studioDetail)
            .accessibilityHidden(true)
        }
        .padding(.bottom, 12)
    }

    private var projectSearch: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(dynamicTypeSize.isAccessibilitySize ? language.text("Search", "搜索") :
                        language.text("Search projects", "搜索项目名称"), text: $projectQuery)
                .frame(minHeight: 44)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { searchingProjects = false }
                .focused($searchingProjects)
                .accessibilityLabel(language.text("Search projects", "搜索项目名称"))
                .accessibilityIdentifier("library.search")
            if !projectQuery.isEmpty {
                Button { projectQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(language.text("Clear search", "清除搜索"))
                .accessibilityIdentifier("library.search.clear")
            }
        }
        .font(.subheadline)
        .padding(.leading, 14)
        .padding(.trailing, projectQuery.isEmpty ? 12 : 0)
        .frame(minHeight: 44)
        .background(Color.studioSurface, in: .rect(cornerRadius: 13))
        .padding(.bottom, 4)
    }

    private var settingsButton: some View {
        Button { settings = .general } label: {
            Image(systemName: "gearshape")
                .font(.title3)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 46, height: 46)
                .background(Color.studioSurface, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.text("Settings", "设置"))
        .accessibilityIdentifier("library.settings")
    }

    private var importControls: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let shortcuts = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        let unavailable = loading || schema == nil
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                photoImport.disabled(unavailable)
                if !projects.isEmpty || large || loading || schema == nil { settingsButton }
            }
            shortcuts {
                batchImport
                fileImport
                wirelessImport
                moreImports
            }
            .padding(.vertical, 8)
            .padding(.horizontal, large ? 16 : 4)
            .background(projects.isEmpty ? Color.clear : Color.studioSurface, in: .rect(cornerRadius: 20))
            .disabled(unavailable)
        }
        .buttonStyle(.plain)
    }

    private var photoImport: some View {
        let language = self.language
        return PhotosPicker(selection: $singlePhoto, matching: .images, preferredItemEncoding: .current) {
            Label(language.text("Open photo", "导入照片"), systemImage: "plus")
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(.white)
                .background(Color.studioInk, in: .rect(cornerRadius: 28))
                .contentShape(Rectangle())
        }
        .accessibilityHint(language.text("Choose one photo to start editing.", "从相册选一张，直接开始修图。"))
        .accessibilityIdentifier("library.photos")
    }

    private var wirelessImport: some View {
        Button { showCamera = true } label: {
            LibraryShortcut(title: language.text("Wi-Fi", "无线导入"), symbol: "wifi")
        }
        .accessibilityLabel(language.text("Wi-Fi import", "无线导入"))
        .accessibilityHint(language.text("Receive photos from a camera or FTP device on this Wi-Fi.",
                                         "接收同一 Wi-Fi 下相机或其他 FTP 设备发送的照片。"))
        .accessibilityIdentifier("library.wireless-import")
    }

    private var fileImport: some View {
        Button {
            selectingProjectFile = false
            showFiles = true
        } label: {
            LibraryShortcut(title: language.text("Files", "文件"), symbol: "folder")
        }
        .accessibilityIdentifier("library.files")
    }

    private var batchImport: some View {
        let language = self.language
        return PhotosPicker(selection: $pickerItems, selectionBehavior: .ordered, matching: .images,
                     preferredItemEncoding: .current) {
            LibraryShortcut(title: language.text("Batch", "批量导入"), symbol: "photo.stack")
        }
        .accessibilityLabel(language.text("Batch import", "批量导入"))
        .accessibilityIdentifier("library.batch")
    }

    private var moreImports: some View {
        Menu {
            Button { chooseFolder = true } label: {
                Label(language.text("Review a folder…", "文件夹预选…"), systemImage: "folder.badge.gearshape")
            }.accessibilityIdentifier("library.review-folder")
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
        } label: {
            LibraryShortcut(title: language.text("More", "更多"), symbol: "ellipsis.circle")
        }
        .accessibilityLabel(language.text("More import options", "更多导入方式"))
        .accessibilityIdentifier("library.more-import")
    }

    private func quickHeader(count: Int) -> some View {
        HStack {
            Button {
                onlyShortlist = false
                onlyQuick.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: onlyQuick ? "bookmark.fill" : "bookmark")
                    Text(verbatim: quick.target.title(language == .zhCN)).lineLimit(1)
                    Text(verbatim: "· \(count)").monospacedDigit()
                    if onlyQuick { Image(systemName: "xmark.circle.fill") }
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
            .accessibilityAddTraits(onlyQuick ? .isSelected : [])
            .accessibilityIdentifier("quick.filter")
            Spacer()
            QuickAlbumMenu(albums: quick, zh: language == .zhCN) {
                onlyQuick = false
                onlyShortlist = false
            }
        }
    }

    private func quickButton(_ project: MobileProject) -> some View {
        let included = quick.target.members.contains(project.reviewID)
        let title = quick.target.title(language == .zhCN)
        return Button { quick.toggle([project.reviewID]) } label: {
            Image(systemName: included ? "bookmark.fill" : "bookmark")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 30, height: 30).background(.black.opacity(0.65), in: Circle())
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(included ? language.text("Remove \(project.name) from \(title)", "从「\(title)」移出\(project.name)") :
                            language.text("Add \(project.name) to \(title)", "把\(project.name)加入「\(title)」"))
        .accessibilityValue(included ? "1" : "0")
        .accessibilityIdentifier("quick.toggle.\(project.reviewID)")
    }

    private func recentTile(_ project: MobileProject, latest: Bool) -> some View {
        let sourceLabel: String? = switch project.source {
        case .raw: "RAW"
        case .embeddedPreview: language.text("Embedded preview", "内嵌预览")
        case .other: nil
        }
        return RecentProjectButton(project: project, title: project.name, sourceLabel: sourceLabel,
                                   editTitle: language.text("Open to edit", "打开编辑"), featured: projects.count == 1) { thumbnail in
            startOpening(.recent(project), projectThumbnail: thumbnail)
        }
        .accessibilityIdentifier(latest ? "library.latest" : "library.recent.\(project.id.lastPathComponent)")
        .overlay(alignment: .topTrailing) { quickButton(project) }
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
            .accessibilityLabel(language.text("Actions for \(project.name)", "「\(project.name)」的项目操作"))
            .accessibilityIdentifier(latest ? "library.latest-actions" : "library.actions.\(project.id.lastPathComponent)")
        }
        .disabled(loading || schema == nil)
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
                quick.replace(project.reviewID)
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
                onlyShortlist = false
                onlyQuick = false
                projects.updateRecent(restored.id, with: restored)
                batchSummary = language.text("Project restored", "已恢复项目")
                if needsRAWDecoder {
                    offerEmbeddedPreview(for: restored, afterRestore: true)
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

    private func offerEmbeddedPreview(for project: MobileProject, afterRestore: Bool = false) {
        photoOriginalError = nil
        retrySource = .embeddedPreview(project)
        if afterRestore {
            errorTitle = language.text("RAW project restored", "已恢复 RAW 项目")
            errorMessage = language.text(
                "Your original and edits are intact. This device can’t decode the RAW file. Try its embedded preview if available.",
                "原片和编辑已保留。本机无法解码原片，可尝试内嵌预览。"
            )
        } else {
            errorTitle = language.text("Can’t decode this RAW file", "本机无法解码 RAW")
            errorMessage = language.text(
                "Your original and edits stay intact. If available, the embedded preview opens in a new project.",
                "原片和编辑不变。如有内嵌预览，可另建项目。"
            )
        }
    }

    private func loadMetadata() async {
        let library = self.library
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                (try RustSession.loadSchema(), try library.list())
            }.value
            schema = data.0
            projects = data.1
            #if targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-ui-test-open-jpeg"),
               let url = Bundle.main.url(forResource: "rainy-street", withExtension: "jpg") {
                startOpening(.local(.file(url, scoped: false)))
            }
            #endif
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
        switch source {
        case .recent: break
        case .batch, .local, .embeddedPreview, .fullRAW: onlyShortlist = false; onlyQuick = false
        }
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
                    offerEmbeddedPreview(for: recent)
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

private struct LibraryShortcut: View {
    let title: String
    let symbol: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let layout = large ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 7))
        return layout {
            Image(systemName: symbol).font(.title2).frame(minWidth: 32, minHeight: 30)
            Text(title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(large ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: large ? 44 : 60, alignment: large ? .leading : .center)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }
}

private struct RecentProjectButton: View {
    let project: MobileProject
    let title: String
    let sourceLabel: String?
    let editTitle: String
    let featured: Bool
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
                        .truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                    ViewThatFits(in: .horizontal) {
                        updatedDate.fixedSize()
                        Text(project.modified, format: .dateTime.month(.abbreviated).day())
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption).foregroundStyle(Color.studioDetail)
                }
                .frame(minHeight: 44, alignment: .leading)
                .padding(.trailing, 44)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityHint(Text(verbatim: editTitle))
        .accessibilityValue(sourceLabel.map { Text("\(Text(verbatim: $0)) · \(updatedDate)") } ?? updatedDate)
        .task(id: project.modified) {
            let loaded = await ProjectLibrary.loadThumbnail(at: project.thumbnail)
            if !Task.isCancelled { thumbnail = loaded }
        }
    }

    private var thumbnailTile: some View {
        Rectangle().fill(Color.studioSurface)
            .frame(height: featured ? 198 : 132)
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
                    // Source type must stay readable over both highlights and shadows.
                    Text(verbatim: sourceLabel)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .foregroundStyle(Color.studioInk)
                        .background(Color(uiColor: .systemBackground), in: Capsule())
                        .padding(6)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityHidden(true)
    }
}
