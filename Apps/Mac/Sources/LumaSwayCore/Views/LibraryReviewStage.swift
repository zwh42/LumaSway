import SwiftUI

/// Keep the review selection in the library so filters, the grid and the darkroom
/// filmstrip all refer to the same photos, including selections across folders.
struct LibraryReviewStage<MarkControls: View, PhotoMenu: View>: View {
    let vm: EditorViewModel
    let photo: LibraryPhoto
    @Binding var showFocus: Bool
    @Binding var showInfo: Bool
    let showDiagnostics: Bool
    let markControls: (PhotoMarkLayout) -> MarkControls
    let photoMenu: (LibraryPhoto) -> PhotoMenu
    let focusStage: () -> Void
    @State private var capture: (source: ReviewSource, metadata: IngestPhotoMetadata?)?
    @State private var detection: (photo: LibraryPhoto, triage: QualityTriage)?
    @State private var shortlist: IngestCatalog?
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero

    private var library: LibraryBrowser { vm.library }
    private var zoomed: Bool { library.previewScale > 1 }
    private var zh: Bool { vm.language == .zhCN }
    private var recommendation: String { zh ? "本组推荐" : "Recommended" }

    private struct Scope: Equatable {
        let photos: [LibraryPhoto]
        let snapshot: Int
    }

    var body: some View {
        let measured = library.analysis.result(for: photo)
        let vision = vm.batchImport.enableVisionRefinement
        let result = measured?.displayingFocus(vision && detection?.photo == photo ? detection?.triage : nil)
        let detailSource = vision && measured?.item.fingerprint.hasVisualFeatures == true ? photo : nil
        let source = ReviewSource.capture(of: photo)
        let metadata = result?.item.metadata ?? (capture?.source == source ? capture?.metadata : nil)
        // Space is a quick look at just this frame. Only Review compares the whole filter.
        let scope = Scope(photos: library.presentation == .review ? library.visible : [photo],
                          snapshot: library.snapshotID)
        VStack(spacing: 0) {
            controls
            Divider()
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        image(result, metadata: metadata)
                        if let result, result.groupCount > 1 {
                            Divider()
                            groupStrip(result)
                        }
                    }
                    if showInfo {
                        Divider()
                        LibraryReviewInspector(
                            photo: photo, result: result, fallbackMetadata: metadata,
                            running: library.analysis.running, language: vm.language, showFocus: $showFocus
                        ) {
                            if let id = result?.recommendedID { select(id) }
                        }
                        .frame(width: geometry.size.width < 690 ? 244 : 270)
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { shortlist != nil }, set: { if !$0 { shortlist = nil } })) {
            if let shortlist { ShootReviewSheet(library: library, catalog: shortlist, zh: zh) }
        }
        .task(id: scope) {
            await library.analysis.analyze(scope.photos, startingAt: photo.id)
        }
        .task(id: photo.id) {
            let photos = library.visible
            guard let index = photos.firstIndex(where: { $0.id == photo.id }) else { return }
            for adjacent in [index + 1, index - 1, index + 2, index - 2] where photos.indices.contains(adjacent) {
                guard !Task.isCancelled else { return }
                let neighbor = photos[adjacent]
                guard neighbor.isAvailable else { continue }
                _ = await IngestThumbnailCache.shared.loadImage(
                    url: neighbor.previewURL, maxEdge: 1600,
                    sourceVersion: neighbor.previewFiles.last?.cacheVersion ?? "", priority: .prefetch
                )
            }
        }
        .task(id: detailSource) {
            detection = nil
            guard let detailSource, let item = measured?.item else { return }
            // Let fast arrow-key navigation settle before running Apple Vision.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let details = await MacVisionCullingAnalyzer.refineSingle(item: item)
            if !Task.isCancelled { detection = (detailSource, details) }
        }
        .task(id: photo) {
            offset = .zero
            capture = nil
            guard photo.isAvailable, result == nil else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, library.analysis.result(for: photo) == nil else { return }
            let info = await source.metadata()
            if !Task.isCancelled { capture = (source, info) }
        }
        .onChange(of: zoomed) { offset = .zero }
    }

    private func select(_ id: String) {
        guard library.visible.contains(where: { $0.id == id }) else { return }
        library.selection = id
        focusStage()
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Text(verbatim: photo.displayName).fontWeight(.medium).lineLimit(1)
                .truncationMode(.middle).help(photo.primaryURL.path)
            Text(photo.isRawJpegPair ? "RAW + JPEG" : photo.typeName)
                .font(.caption.weight(.medium)).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 0)
            control(zh ? "上一张  ←" : "Previous  ←", symbol: "chevron.left") { library.move(by: -1) }
                .disabled(library.visible.first?.id == photo.id)
            control(zh ? "下一张  →" : "Next  →", symbol: "chevron.right") { library.move(by: 1) }
                .disabled(library.visible.last?.id == photo.id)
            Divider().frame(height: 16)
            if library.presentation == .review {
                control(zh ? "无模型选片与分类" : "Model-free shortlist and tags", symbol: "checklist") {
                    shortlist = library.analysis.shortlistCatalog(for: library.visible)
                }.disabled(library.analysis.running || !library.analysis.hasCompletedReview)
            }
            control(zh ? "对焦框  F" : "Focus Overlay  F", symbol: "viewfinder", active: showFocus) { showFocus.toggle() }
            control(zh ? "放大查焦  Z\n按住 ⌘ 或 ⌃ 滚动缩放，⌘0 适合窗口" :
                        "Focus Zoom  Z\nScroll with ⌘ or ⌃ to zoom. Press ⌘0 to fit.",
                    symbol: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass",
                    active: zoomed) { library.toggleFocusZoom() }
            if zoomed {
                Text(String(format: "%.2f×", library.previewScale)).monospacedDigit().fixedSize()
            }
            control(zh ? "拍摄信息与直方图  I" : "Photo Info and Histogram  I", symbol: "info.circle",
                    active: showInfo) { showInfo.toggle() }
        }
        .padding(.horizontal, 14).frame(height: 40)
        .background(StudioStyle.panel)
    }

    private func control(_ title: String, symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            focusStage()
            action()
        } label: {
            Image(systemName: symbol).frame(width: 28, height: 26)
                .foregroundStyle(active ? StudioStyle.onTint : StudioStyle.tint)
                .background(active ? StudioStyle.tint : Color.primary.opacity(0.055), in: .rect(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title).help(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func image(_ result: LibraryReviewResult?, metadata: IngestPhotoMetadata?) -> some View {
        let item = result?.item
        let measured = item?.fingerprint.hasVisualFeatures == true ? item : nil
        return ZStack {
            Color(white: 0.09)
            if photo.isAvailable {
                AsyncIngestThumbnail(
                    url: photo.previewURL, maxEdge: zoomed ? 4800 : 3200,
                    sourceVersion: photo.previewFiles.last?.cacheVersion ?? "", progressiveHighRes: true,
                    triage: measured?.triage, cameraFocusPoint: metadata?.cameraFocusPoint,
                    showFocusOverlay: showFocus,
                    focusPoint: metadata?.cameraFocusPoint ?? measured?.focusInspectPoint ?? CGPoint(x: 0.5, y: 0.5),
                    zoomScale: library.previewScale,
                    panOffset: CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { vm.editPhoto(photo) }
                .simultaneousGesture(TapGesture().onEnded { focusStage() })
                .gesture(DragGesture().updating($drag) { value, state, _ in
                    if zoomed { state = value.translation }
                }.onEnded { value in
                    if zoomed {
                        offset.width += value.translation.width
                        offset.height += value.translation.height
                    }
                })
            } else {
                Label(zh ? "原片离线" : "Original Offline", systemImage: "externaldrive.badge.questionmark")
            }
        }
        .clipped()
        .contextMenu { photoMenu(photo) }
        .libraryZoomWheel { vm.zoom(by: $0) }
        .overlay(alignment: .bottomLeading) {
            if showDiagnostics && photo.isAvailable {
                ReviewHistogramOverlay(source: .preview(of: photo), language: vm.language)
            }
        }
        .overlay {
            GeometryReader { geometry in
                let layout = PhotoMarkLayout(width: geometry.size.width, previewScale: library.previewScale)
                VStack(alignment: .leading, spacing: 6) {
                    markControls(layout)
                    if library.quick.target.members.contains(photo.id) {
                        badge(library.quick.target.title(zh), symbol: "bookmark.fill")
                            .lineLimit(1).padding(.leading, layout.inset)
                            .allowsHitTesting(false)
                    }
                    if result?.isRecommended == true {
                        badge(recommendation, symbol: "crown.fill").padding(.leading, layout.inset)
                    }
                    if let issue = measured?.triage.primaryIssue {
                        badge(issue.kind.shortLabel(vm.language), symbol: "exclamationmark.triangle")
                            .help(issue.reason(vm.language))
                            .padding(.leading, layout.inset)
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func badge(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(.white).background(.black.opacity(0.74), in: Capsule())
    }

    private func groupStrip(_ result: LibraryReviewResult) -> some View {
        HStack(spacing: 12) {
            Label("\(result.groupTitle(vm.language)) · \(result.groupCount)", systemImage: result.groupKind.symbolName)
                .font(.caption).foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(result.groupPhotos) { member in
                            let recommended = member.id == result.recommendedID
                            let marked = library.isMarked(member)
                            Button { select(member.id) } label: {
                                LibraryThumbnail(photo: member, language: vm.language, edge: 52, selected: member.id == photo.id)
                                    .frame(width: 52, height: 52)
                                    .overlay(alignment: .topLeading) {
                                        if marked {
                                            Image(systemName: "trash.fill")
                                                .font(.system(size: 12))
                                                .foregroundStyle(PhotoMarkInk.red)
                                                .overlay(alignment: .bottomTrailing) { PendingDeletionClock(size: 12) }
                                                .frame(width: 22, height: 22)
                                                .photoControlSurface(height: 22)
                                        } else if recommended {
                                            Image(systemName: "crown.fill").font(.caption2).padding(3)
                                                .foregroundStyle(.white).background(.black.opacity(0.76), in: Circle())
                                        }
                                    }
                            }
                            .buttonStyle(.plain).id(member.id)
                            .contextMenu { photoMenu(member) }
                            .accessibilityAddTraits(member.id == photo.id ? .isSelected : [])
                            .accessibilityLabel(member.displayName + (recommended ? " · " + recommendation : ""))
                            .accessibilityValue(marked ? LibraryCollection.marked.title(vm.language) : "")
                            .help(member.displayName)
                        }
                    }
                    .padding(.horizontal, 3)
                }
                .scrollIndicators(.hidden)
                .onChange(of: photo.id, initial: true) { proxy.scrollTo(photo.id) }
            }
        }
        .padding(.horizontal, 12).frame(height: 64).background(StudioStyle.panel)
    }
}
