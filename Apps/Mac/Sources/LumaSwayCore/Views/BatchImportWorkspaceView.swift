import AVFoundation
import AppKit
import SwiftUI

private extension TriageFilter {
    var reviewSymbol: String {
        switch self {
        case .all: "photo.on.rectangle"
        case .issuesOnly: "exclamationmark.triangle"
        case .passedOnly: "checkmark.circle"
        case .outOfFocus: QualityIssueKind.outOfFocus.symbolName
        case .motionBlur: QualityIssueKind.motionBlur.symbolName
        case .unclearSubject: QualityIssueKind.unclearSubject.symbolName
        case .exposureIssue: QualityIssueKind.exposureIssue.symbolName
        case .possibleClosedEyes: QualityIssueKind.possibleClosedEyes.symbolName
        }
    }
}

private extension GroupKindFilter {
    var reviewSymbol: String {
        switch self {
        case .all: "rectangle.3.group"
        case .burst: GroupKind.burst.symbolName
        case .bracket: GroupKind.bracket.symbolName
        case .similar: GroupKind.similar.symbolName
        case .single: GroupKind.single.symbolName
        }
    }
}

private extension CullSortOrder {
    var reviewSymbol: String {
        switch self {
        case .captureTime: "clock"
        case .fileSizeDesc: "doc"
        case .sharpnessDesc: "viewfinder"
        }
    }
}

/// Dedicated non-LLM SD card batch import, chronological + visual grouping, and fast culling studio.
public struct BatchImportWorkspaceView: View {
    @Bindable var vm: EditorViewModel
    @State private var keyMonitor: Any?
    @State private var scrollMonitor: Any?
    @State private var lastSwipeTime: CFAbsoluteTime = 0
    @State private var isPointerOverLoupe = false
    @AppStorage("libraryFocusAndHistogram") private var showDiagnostics = false
    @State private var compareInfoID: String?
    @State private var viewImportsAfterDismiss = false
    @State private var showShootReview = false
    @State private var loupeScale: CGFloat = 1.0
    @State private var loupeGestureBaseScale: CGFloat = 1.0
    @State private var loupeOffset: CGSize = .zero
    @State private var loupeDragStartOffset: CGSize = .zero
    @State private var scrollTargetGroupId: String?

    private var batch: BatchImportViewModel { vm.batchImport }
    private var sd: SDCardVolumeMonitor { vm.sdMonitor }
    private var lang: AppLanguage { vm.language }
    private var zh: Bool { lang == .zhCN }

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    @ViewBuilder private func duplicateResults(_ report: DuplicateCheck) -> some View {
        let items = batch.itemIndex
        Menu(zh ? "文件副本 · \(report.sets.count) 组" : "File copies · \(report.sets.count) sets") {
            ForEach(report.sets.indices, id: \.self) { index in
                Section(zh ? "第 \(index + 1) 组" : "Set \(index + 1)") {
                    ForEach(report.sets[index].indices, id: \.self) { offset in
                        let part = report.sets[index][offset]
                        if let item = items[part.itemId] {
                            let url = part.companion ? (item.companionURL ?? item.primaryURL) : item.primaryURL
                            let label = "\(url.deletingLastPathComponent().lastPathComponent)/\(url.lastPathComponent)"
                            Button(part.companion ? "\(label) · JPEG" : label) { batch.selectItem(item) }
                                .help(url.path)
                                .disabled(!batch.matchesFilter(item) || !batch.groupKindFilter.matches(batch.group(containing: item.id)?.kind ?? .single))
                        }
                    }
                }
            }
        }
        .disabled(report.sets.isEmpty)
        if !report.unreadable.isEmpty {
            Text(zh ? "\(report.unreadable.count) 个文件为空或无法读取" :
                    "\(report.unreadable.count) empty or unreadable files").font(.caption)
        }
    }

    public var body: some View {
        HSplitView {
            if batch.showSourceSidebar {
                leftControlSidebar
                    .frame(minWidth: 276, idealWidth: 304, maxWidth: 360, maxHeight: .infinity)
            }

            centerCullingStage
                .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .top) {
            if let toast = batch.statusToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.primary)
                    Text(toast)
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule()
                .padding(.top, 12)
            } else if let err = batch.scanError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.primary)
                    Text(err)
                        .font(.system(size: 12))
                        .lineLimit(2)
                    Button {
                        batch.scanError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .liquidGlassCapsule()
                .padding(.top, 12)
            }
        }
        .sheet(isPresented: Bindable(batch).showSettlementSheet, onDismiss: finishImportSheet) {
            ImportSheet(vm: vm, viewImports: $viewImportsAfterDismiss) {
                ReviewSettlementSheet(vm: vm)
            }
        }
        .sheet(isPresented: $showShootReview) {
            if let catalog = batch.catalog { ShootReviewSheet(batch: batch, catalog: catalog, zh: zh) }
        }
        .sheet(isPresented: Bindable(batch).showImportSheet, onDismiss: finishImportSheet) {
            ImportSheet(vm: vm, viewImports: $viewImportsAfterDismiss) {
                BatchImportDestinationSheet(vm: vm)
            }
        }
        .onAppear {
            sd.refresh()
            if showDiagnostics { batch.showFocusOverlay = true }
            installKeyboardShortcuts()
        }
        .onDisappear {
            removeKeyboardShortcuts()
        }
    }

    private func finishImportSheet() {
        guard viewImportsAfterDismiss else { return }
        viewImportsAfterDismiss = false
        vm.showLibrary(imported: true)
    }

    // MARK: - Left Sidebar (SD Cards, Local Grouping Controls, Group Timeline)

    private var leftControlSidebar: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    sourcesSection
                    Divider()
                    groupingControlsSection
                    if batch.catalog != nil {
                        Divider()
                        triageSummarySection
                    }
                    if !batch.allGroups.isEmpty {
                        Divider()
                        groupTimelineSection
                    }
                }
                .padding(14)
            }
        }
        .background(StudioStyle.panel)
    }

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(zh ? "SD 卡与照片源" : "SD Cards & Sources", systemImage: "sdcard")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    sd.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.borderless)
                .help(zh ? "刷新挂载卷" : "Refresh mounted volumes")
            }

            if sd.volumes.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sdcard")
                        .foregroundStyle(.tertiary)
                    Text(zh ? "未检测到已插入的 SD 卡或移动硬盘" : "No SD card or removable drive detected")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            } else {
                VStack(spacing: 6) {
                    ForEach(sd.volumes) { vol in
                        let isSelected = batch.sourceURL?.standardizedFileURL == vol.volumeURL.standardizedFileURL
                        HStack(spacing: 8) {
                            Image(systemName: vol.hasDCIM ? "sdcard" : "externaldrive")
                                .foregroundStyle(vol.hasDCIM ? StudioStyle.tint : .secondary)
                                .font(.system(size: 15))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(vol.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    if vol.hasDCIM {
                                        Text("DCIM")
                                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(StudioStyle.tint.opacity(0.2), in: Capsule())
                                            .foregroundStyle(StudioStyle.tint)
                                    }
                                }
                                if !vol.capacitySummary.isEmpty {
                                    Text(vol.capacitySummary)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if vol.isRemovable {
                                Button {
                                    do {
                                        try sd.eject(vol)
                                    } catch {
                                        batch.scanError = error.localizedDescription
                                    }
                                } label: {
                                    Image(systemName: "eject")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.borderless)
                                .help(zh ? "安全弹出" : "Eject safely")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? StudioStyle.tint.opacity(0.16) : Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isSelected ? StudioStyle.tint.opacity(0.6) : .clear, lineWidth: 1)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                        .onTapGesture {
                            batch.scan(volume: vol)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    batch.chooseReviewSourcePanel(lang: lang)
                } label: {
                    Label(zh ? "打开照片或文件夹…" : "Open Photo or Folder…", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if batch.sourceURL != nil {
                    Button {
                        batch.rescanIfLoaded()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(batch.isScanning)
                    .help(zh ? "重新扫描当前目录" : "Rescan current source")
                }
            }

            if let source = batch.sourceURL {
                VStack(alignment: .leading, spacing: 3) {
                    Text(source.path)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if let summary = batch.catalog?.summary {
                        Text(
                            zh
                                ? "\(summary.totalItems) 项 · \(summary.groupCount) 组 · RAW+JPG 配对 \(summary.rawJpegPairs)"
                                : "\(summary.totalItems) items · \(summary.groupCount) groups · \(summary.rawJpegPairs) RAW+JPG pairs"
                        )
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(StudioStyle.tint)
                    }
                }
            }
        }
    }

    private var groupingControlsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(zh ? "本地智能分组" : "Local Grouping", systemImage: "rectangle.3.group")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(batch.enableVisionRefinement ? "Vision" : (zh ? "无模型" : "Model-free"))
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(StudioStyle.tint.opacity(0.16), in: Capsule())
                    .foregroundStyle(StudioStyle.tint)
            }

            if let catalog = batch.catalog {
                ClockAlignmentButton(items: catalog.items, zh: zh) { ids in
                    batch.sortOrder = .captureTime
                    batch.triggerInstantRegroup(clockAnchors: ids)
                }
            }

            Picker(
                zh ? "分组粒度" : "Preset",
                selection: Binding(
                    get: { batch.groupingPreset == .custom ? .balanced : batch.groupingPreset },
                    set: { batch.applyPreset($0) }
                )
            ) {
                ForEach(GroupingPreset.selectableCases) { preset in
                    Text(preset.title(lang)).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            // Max Time Gap slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(zh ? "拍摄时间间隔上限" : "Max Time Gap", systemImage: "timer")
                        .font(.system(size: 11))
                    Spacer()
                    Text(formatGapLabel(batch.maxTimeGapSecs))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { log10(max(2.0, batch.maxTimeGapSecs)) },
                        set: { newLog in
                            batch.maxTimeGapSecs = round(pow(10.0, newLog))
                            batch.onGroupingParameterChanged()
                        }
                    ),
                    in: log10(2.0)...log10(600.0)
                )
                .controlSize(.small)
            }

            // Visual Content Similarity slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(zh ? "画面内容相似度" : "Visual Similarity", systemImage: "square.on.square")
                        .font(.system(size: 11))
                    Spacer()
                    Text("\(Int((batch.similarityThreshold * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(batch.similarityThreshold) },
                        set: { val in
                            batch.similarityThreshold = Float(val)
                            batch.onGroupingParameterChanged()
                        }
                    ),
                    in: 0.40...0.92
                )
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: Binding(
                    get: { batch.respectCameraBurstSequences },
                    set: { batch.respectCameraBurstSequences = $0; batch.onGroupingParameterChanged() }
                )) {
                    Text(zh ? "按相机连拍序列硬切分（Sony A7C II 等）" : "Split by camera burst sequence (Sony AF)")
                        .font(.system(size: 11))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: Binding(
                    get: { batch.adaptiveTimeGap },
                    set: { batch.adaptiveTimeGap = $0; batch.onGroupingParameterChanged() }
                )) {
                    Text(zh ? "自适应时间边界（连拍/漫步自动切分）" : "Adaptive log-time boundary")
                        .font(.system(size: 11))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: Binding(
                    get: { batch.detectBrackets },
                    set: { batch.detectBrackets = $0; batch.onGroupingParameterChanged() }
                )) {
                    Text(zh ? "按亮度差异识别可能的包围曝光" : "Group possible exposure brackets")
                        .font(.system(size: 11))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: Binding(
                    get: { batch.pairRawJpeg },
                    set: { batch.pairRawJpeg = $0; batch.rescanIfLoaded() }
                )) {
                    Text(zh ? "合并同名 RAW + JPEG 配对" : "Pair matching RAW + JPEG")
                        .font(.system(size: 11))
                }
                .toggleStyle(.checkbox)
            }

            Toggle(zh ? "下次扫描核对文件副本" : "Check copies on next scan",
                   isOn: Bindable(batch).findDuplicates)
                .font(.caption).toggleStyle(.checkbox)
                .help(zh ? "逐个读取同大小文件，按 SHA-256 比较。点击重新扫描生效。" :
                        "Read equal-size files and compare SHA-256 on the next scan. Use Rescan to run now.")
            if let report = batch.catalog?.duplicateCheck {
                duplicateResults(report)
            }
            if let cat = batch.catalog {
                HStack(spacing: 6) {
                    Image(systemName: "bolt")
                        .font(.system(size: 9))
                        .foregroundStyle(StudioStyle.tint)
                    Text(
                        zh
                            ? String(format: "实时重分组 %.1f ms · pHash+dHash+色彩网格", batch.lastRegroupMs)
                            : String(format: "Regrouped in %.1f ms · pHash+dHash+Color", batch.lastRegroupMs)
                    )
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                }
                .padding(.top, 2)
                if cat.summary.cameraBurstItems > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.metering.spot")
                            .font(.system(size: 10))
                            .foregroundStyle(StudioStyle.tint)
                        Text(
                            zh
                                ? "已识别相机连拍序列 \(cat.summary.cameraBurstItems) 张"
                                : "Detected \(cat.summary.cameraBurstItems) camera burst-sequence frames"
                        )
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(StudioStyle.tint)
                    }
                }
                if cat.summary.burstGroupCount > 0 || cat.summary.bracketGroupCount > 0 {
                    Text(
                        zh
                            ? "连拍 \(cat.summary.burstGroupCount) · 亮度差异 \(cat.summary.bracketGroupCount) · 相似 \(cat.summary.similarGroupCount) · 单张 \(cat.summary.singleGroupCount)"
                            : "Burst \(cat.summary.burstGroupCount) · Luma variation \(cat.summary.bracketGroupCount) · Scene \(cat.summary.similarGroupCount) · Single \(cat.summary.singleGroupCount)"
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var triageSummarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(zh ? "本地初筛质检" : "Quality Triage", systemImage: "viewfinder.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if batch.isRefiningVision {
                    HStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Vision \(batch.visionCompletedCount)/\(batch.visionTotalCount)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                } else if batch.isBackgroundAnalyzing {
                    HStack(spacing: 4) {
                        if !batch.isBackgroundPaused {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text("\(batch.visualCompletedCount)/\(batch.visualTotalCount)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Button {
                            batch.toggleBackgroundPause()
                        } label: {
                            Image(systemName: batch.isBackgroundPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 8.5))
                        }
                        .buttonStyle(.borderless)
                        .help(batch.isBackgroundPaused ? (zh ? "继续后台分析" : "Resume background analysis") : (zh ? "暂停后台分析" : "Pause background analysis"))
                    }
                } else {
                    Text(batch.enableVisionRefinement ? "Rust + Vision" : "Rust Core")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.16), in: Capsule())
                        .foregroundStyle(.primary)
                }
            }

            if batch.isRefiningVision {
                ProgressView(value: batch.visionProgress)
                    .controlSize(.small)
                    .tint(StudioStyle.tint)
            } else if batch.isBackgroundAnalyzing {
                ProgressView(value: batch.visualProgress)
                    .controlSize(.small)
                    .tint(StudioStyle.tint)
            }

            if batch.pendingVisualRegroupReady {
                Button {
                    batch.applyPendingVisualRegroup(lang: lang)
                } label: {
                    Label(
                        zh ? "视觉指纹已就绪 · 应用精细分组" : "Visual Fingerprints Ready · Apply Grouping",
                        systemImage: "sparkles.rectangle.stack"
                    )
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioStyle.tint)
                .controlSize(.small)
            }

            // Quick triage filter chips
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                triageFilterChip(.issuesOnly, label: zh ? "全部异常" : "Issues", count: batch.flaggedIssueCount)
                triageFilterChip(.passedOnly, label: zh ? "通过初筛" : "Passed", count: batch.passedTriageCount)
                triageFilterChip(.outOfFocus, label: zh ? "疑似失焦" : "Soft AF", count: batch.outOfFocusCount)
                triageFilterChip(.motionBlur, label: zh ? "模糊/抖动" : "Blur", count: batch.motionBlurCount)
                triageFilterChip(.unclearSubject, label: zh ? "主体不明" : "No Subject", count: batch.unclearSubjectCount)
                triageFilterChip(.exposureIssue, label: zh ? "曝光异常" : "Exposure", count: batch.allItems.filter { $0.triage.hasIssue(.exposureIssue) }.count)
                if batch.enableVisionRefinement {
                    triageFilterChip(.possibleClosedEyes, label: zh ? "疑似闭眼" : "Possible Closed Eyes", count: batch.allItems.filter { $0.triage.hasIssue(.possibleClosedEyes) }.count)
                }
                if batch.triageFilter != .all {
                    Button {
                        batch.triageFilter = .all
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9.5))
                            Text(zh ? "显示全部" : "Show All")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }

            Toggle(isOn: Binding(
                get: { batch.enableVisionRefinement },
                set: { batch.enableVisionRefinement = $0 }
            )) {
                Text(zh ? "Apple Vision 题材与人眼精筛" : "Vision subjects & eye detail")
                    .font(.system(size: 11))
            }
            .toggleStyle(.checkbox)

            HStack(spacing: 6) {
                Button {
                    batch.rejectFlaggedIssues(criticalOnly: true, lang: lang)
                } label: {
                    Label(
                        zh ? "跳过严重异常 (\(batch.criticalIssueCount))" : "Skip Critical Issues (\(batch.criticalIssueCount))",
                        systemImage: "xmark.circle"
                    )
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(batch.criticalIssueCount == 0)
                .help(zh ? "将未保留的严重异常照片标为跳过，原片仍留在原处" : "Mark unkept photos with critical issues as skipped and leave them in place")

                if batch.canUndoBulkReject {
                    Button(zh ? "撤销" : "Undo", systemImage: "arrow.uturn.backward") {
                        batch.undoLastBulkReject(lang: lang)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Menu {
                        Button(zh ? "批量标为跳过 (\(batch.bulkRejectIssueCount))" : "Bulk Mark as Skipped (\(batch.bulkRejectIssueCount))", systemImage: "forward.end.circle") {
                            batch.rejectFlaggedIssues(criticalOnly: false, lang: lang)
                        }
                        .disabled(batch.bulkRejectIssueCount == 0)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 13))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
        }
    }

    private func triageFilterChip(_ filter: TriageFilter, label: String, count: Int) -> some View {
        let active = batch.triageFilter == filter
        return Button {
            batch.triageFilter = active ? .all : filter
        } label: {
            HStack(spacing: 4) {
                StudioGlyph(name: filter.reviewSymbol, size: 11)
                Text(label)
                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                    .lineLimit(2)
                Spacer(minLength: 2)
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .fixedSize()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .foregroundStyle(active ? StudioStyle.onTint : (count > 0 ? Color.primary : .secondary))
            .background(active ? StudioStyle.tint : Color.primary.opacity(0.06), in: .rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var groupTimelineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(zh ? "拍摄顺序 (\(batch.visibleGroups.count))" : "Timeline (\(batch.visibleGroups.count))", systemImage: "clock")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(zh ? "展开" : "Expand", systemImage: "chevron.down") { batch.expandAllGroups() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
                Button(zh ? "折叠" : "Collapse", systemImage: "chevron.right") { batch.collapseAllGroups() }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10))
            }

            LazyVStack(spacing: 4) {
                ForEach(batch.visibleGroups, id: \.group.id) { entry in
                    let group = entry.group
                    let isSelected = batch.activeGroupId == group.id
                    let pickedInGroup = group.itemIds.filter { batch.flag(for: $0) == .picked }.count
                    HStack(spacing: 8) {
                        Image(systemName: group.kind.symbolName)
                            .font(.system(size: 11))
                            .foregroundStyle(Color.primary)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(String(format: "#%02d", group.index))
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(group.reviewLabel(lang, members: entry.items))
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                            }
                            if !group.timeRangeLabel.isEmpty {
                                Text(group.timeRangeLabel)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if pickedInGroup > 0 {
                            Text("\(pickedInGroup)/\(group.itemIds.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.18), in: Capsule())
                                .foregroundStyle(.primary)
                        } else {
                            Text("\(group.itemIds.count)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        isSelected ? StudioStyle.tint.opacity(0.16) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7))
                    .onTapGesture {
                        batch.selectGroup(group)
                        scrollTargetGroupId = group.id
                    }
                }
            }
        }
    }

    // MARK: - Center Culling Stage

    private var centerCullingStage: some View {
        VStack(spacing: 0) {
            cullingTopToolbar
            Divider()
            if batch.viewMode == .grid && batch.gridSelection.ids.count > 1 {
                gridSelectionBar
                Divider()
            }

            ZStack {
                Color(nsColor: .underPageBackgroundColor)

                if batch.isScanning, let reading = batch.importProgress {
                    VStack(alignment: .leading, spacing: 16) {
                        Label(batch.sourceDisplayName, systemImage: "folder")
                            .foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                        PhotoImportProgressView(progress: reading, language: lang)
                    }
                    .frame(width: 320)
                } else if batch.catalog == nil {
                    emptySourceState
                } else if batch.allItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 40, weight: .ultraLight))
                            .foregroundStyle(.secondary)
                        Text(zh ? "该目录中未找到受支持的照片文件" : "No supported photos found in this source")
                            .font(.headline)
                        Text(zh ? "支持 RAW（ARW/CR3/NEF/RAF/DNG/ORF/RW2）与 JPEG/HEIC/PNG/TIFF/WebP" : "Supports RAW (ARW/CR3/NEF/RAF/DNG/ORF/RW2) and JPEG/HEIC/PNG/TIFF/WebP")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if batch.visibleItems.isEmpty && batch.reachedEndPromptVisible {
                    reviewEndBanner
                } else if batch.visibleItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 36, weight: .ultraLight))
                            .foregroundStyle(.secondary)
                        Text(zh ? "当前筛选条件下没有照片" : "No photos match the current filter")
                            .font(.headline)
                        Button(zh ? "显示全部照片" : "Show All Photos", systemImage: "photo.on.rectangle") {
                            batch.resetAllFilters()
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    switch batch.viewMode {
                    case .grid:
                        groupedGridView
                    case .loupe:
                        loupeAndFilmstripView
                    case .compare:
                        groupCompareView
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .onChange(of: batch.activeFilter) { batch.reachedEndPromptVisible = false }
        .onChange(of: batch.viewMode == .grid ? batch.gridOrder : []) {
            batch.reconcileGridSelection()
        }
    }

    private var gridSelectionBar: some View {
        let count = batch.gridSelection.ids.count
        return HStack(spacing: 10) {
            Text(zh ? "已选择 \(count) 张" : "\(count) selected").monospacedDigit()
            Spacer(minLength: 0)
            ForEach([CullFlag.picked, .rejected, .unflagged], id: \.self) { mark in
                Button(mark.reviewTitle(lang), systemImage: mark.reviewSymbol) {
                    batch.applyReviewFlag(mark)
                }
                .help(reviewStateHelp(for: mark))
            }
            Button(zh ? "取消选择" : "Deselect", systemImage: "xmark.circle") {
                batch.deselectAllGridItems()
            }.help(zh ? "取消选择  ⌘D" : "Deselect  ⌘D")
        }
        .controlSize(.small).font(.callout)
        .padding(.horizontal, 12).padding(.vertical, 5)
    }

    private var cullingTopToolbar: some View {
        HStack(spacing: 10) {
            reviewIcon(
                zh ? "照片来源（S）" : "Photo Sources (S)",
                symbol: "sidebar.left",
                active: batch.showSourceSidebar
            ) {
                batch.showSourceSidebar.toggle()
            }

            if !batch.allItems.isEmpty {
                reviewIcon(zh ? "打开照片或文件夹…" : "Open Photo or Folder…", symbol: "folder") {
                    batch.chooseReviewSourcePanel(lang: lang)
                }

                Picker(zh ? "导入预览" : "Import Preview", selection: Bindable(batch).viewMode) {
                    Label(zh ? "大图" : "Review", systemImage: "photo").tag(CullViewMode.loupe)
                    Label(zh ? "分组" : "Groups", systemImage: "square.grid.2x2").tag(CullViewMode.grid)
                    Label(zh ? "对比" : "Compare", systemImage: "rectangle.split.2x1").tag(CullViewMode.compare)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)

                filterMenu
                reviewIcon(zh ? "无模型选片与分类" : "Model-free shortlist and tags", symbol: "checklist", active: batch.shortlistIDs != nil) {
                    showShootReview = true
                }
                .disabled(batch.isScanning || batch.isBackgroundAnalyzing)
            }

            Spacer(minLength: 0)

            if !batch.allItems.isEmpty {
                analysisControl
                reviewOptionsMenu
                Button(zh ? "确认导入…" : "Review Import…", systemImage: "square.and.arrow.down") {
                    batch.openSettlementSheet()
                }
                .buttonStyle(.borderedProminent)
                .help(zh ? "核对要导入的照片和文件操作" : "Review photos to import and file actions")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(StudioStyle.panel)
    }

    private var filterMenu: some View {
        let hasFilters = batch.shortlistIDs != nil || batch.activeFilter != .all || batch.groupKindFilter != .all
            || batch.triageFilter != .all || batch.smartFilter != .all
            || batch.colorLabelFilter != nil || batch.minStarFilter > 0
        let title = zh ? "筛选与排序" : "Filter and Sort"
        return Menu {
            if batch.shortlistIDs != nil {
                Button(zh ? "退出候选筛选" : "Leave shortlist") { batch.shortlistIDs = nil }
            }
            Picker(zh ? "标记" : "Mark", selection: Bindable(batch).activeFilter) {
                Label(zh ? "全部（\(batch.allItems.count)）" : "All (\(batch.allItems.count))", systemImage: "photo.on.rectangle").tag(CullFilter.all)
                Label(zh ? "保留（\(batch.pickedCount)）" : "Keep (\(batch.pickedCount))", systemImage: CullFlag.picked.reviewSymbol).tag(CullFilter.picked)
                Label(zh ? "待定（\(batch.unflaggedCount)）" : "Pending (\(batch.unflaggedCount))", systemImage: CullFlag.unflagged.reviewSymbol).tag(CullFilter.unflagged)
                Label(zh ? "跳过（\(batch.rejectedCount)）" : "Skip (\(batch.rejectedCount))", systemImage: CullFlag.rejected.reviewSymbol).tag(CullFilter.rejected)
                Label(zh ? "已评星（\(batch.ratedCount)）" : "Rated (\(batch.ratedCount))", systemImage: "star").tag(CullFilter.rated)
            }
            Picker(zh ? "最低星级" : "Minimum Rating", selection: Bindable(batch).minStarFilter) {
                Text(zh ? "不限星级" : "Any Rating").tag(0)
                ForEach(1...5, id: \.self) { star in
                    Text(String(repeating: "★", count: star)).tag(star)
                }
            }
            Picker(zh ? "初筛质检" : "Quality Triage", selection: Bindable(batch).triageFilter) {
                ForEach(TriageFilter.allCases.filter { batch.enableVisionRefinement || $0 != .possibleClosedEyes }) { filter in
                    Label(filter.title(lang), systemImage: filter.reviewSymbol).tag(filter)
                }
            }
            Picker(zh ? "照片类型" : "Photo Type", selection: Bindable(batch).smartFilter) {
                ForEach(SmartPhotoFilter.allCases.filter { batch.enableVisionRefinement || ($0 != .people && $0 != .detectedEyes) }) { filter in
                    Label(filter.title(lang), systemImage: filter.symbolName).tag(filter)
                }
            }
            Picker(zh ? "颜色标签" : "Color Label", selection: Bindable(batch).colorLabelFilter) {
                Text(zh ? "不限颜色" : "Any Color").tag(ColorLabel?.none)
                ForEach(ColorLabel.taggedCases) { color in
                    Text(color.title(lang)).tag(Optional(color))
                }
            }
            Picker(zh ? "分组类型" : "Group Type", selection: Bindable(batch).groupKindFilter) {
                ForEach(GroupKindFilter.allCases) { kind in
                    Label(kind.title(lang), systemImage: kind.reviewSymbol).tag(kind)
                }
            }
            Divider()
            Picker(zh ? "排序" : "Sort By", selection: Bindable(batch).sortOrder) {
                ForEach(CullSortOrder.allCases) { order in
                    Label(order.title(lang), systemImage: order.reviewSymbol).tag(order)
                }
            }
            Button(zh ? "重置全部筛选" : "Reset All Filters", systemImage: "arrow.counterclockwise") {
                batch.resetAllFilters()
            }
        } label: {
            Label(title, systemImage: hasFilters ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .labelStyle(.iconOnly)
                .foregroundStyle(hasFilters ? StudioStyle.tint : .primary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(title)
    }

    @ViewBuilder private var analysisControl: some View {
        if batch.isBackgroundAnalyzing {
            let title = batch.isBackgroundPaused
                ? (zh ? "继续质检" : "Resume Analysis")
                : (zh ? "暂停质检" : "Pause Analysis")
            let completed = batch.isRefiningVision ? batch.visionCompletedCount : batch.visualCompletedCount
            let total = batch.isRefiningVision ? batch.visionTotalCount : batch.visualTotalCount
            let stage = batch.isRefiningVision ? (zh ? "主体分析" : "Vision") : (zh ? "画质分析" : "Quality")
            Button {
                batch.toggleBackgroundPause()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: batch.isBackgroundPaused ? "play.fill" : "pause.fill")
                    ViewThatFits(in: .horizontal) {
                        Text("\(stage)  \(completed)/\(total)")
                        Text("\(completed)/\(total)")
                    }
                    .monospacedDigit()
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("\(stage) · \(completed)/\(total) · \(title)")
            .help("\(stage) · \(title)")
        } else if batch.pendingVisualRegroupReady {
            reviewIcon(zh ? "应用视觉分组" : "Apply Visual Groups", symbol: "sparkles", active: true) {
                batch.applyPendingVisualRegroup(lang: lang)
            }
        }
    }

    private var reviewOptionsMenu: some View {
        let title = zh ? "预筛选项" : "Preselection Options"
        return Menu {
            Toggle(vm.strings.reviewDiagnostics, isOn: Binding(get: { showDiagnostics }, set: { enabled in
                showDiagnostics = enabled
                batch.showFocusOverlay = enabled
            }))
            Toggle(isOn: Bindable(batch).autoAdvanceOnMark) {
                Label(zh ? "保留或跳过后下一张" : "Advance After Keep or Skip", systemImage: "arrow.right")
            }
            Button(zh ? "每组选推荐照片" : "Pick Recommended Photo per Group", systemImage: "crown") {
                batch.pickAllRecommendedCovers(lang: lang)
            }
            .disabled(batch.allGroups.isEmpty)
            Button(zh ? "清空标记" : "Reset Marks", systemImage: "arrow.counterclockwise") {
                batch.clearAllMarks()
            }
            .disabled(batch.decisions.isEmpty)
            Divider()
            Button(zh ? "导入到文件夹…" : "Import to Folder…", systemImage: "square.and.arrow.down") {
                batch.prepareImportSheet()
            }
            Button(zh ? "快捷键" : "Keyboard Shortcuts", systemImage: "keyboard") {
                batch.showShortcuts = true
            }
        } label: {
            Label(title, systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(title)
        .popover(isPresented: Bindable(batch).showShortcuts, arrowEdge: .bottom) {
            keyboardShortcuts
        }
    }

    private var emptySourceState: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(StudioStyle.tint)
                .accessibilityHidden(true)
            Text(zh ? "选择导入来源" : "Choose an Import Source")
                .font(StudioStyle.heading)
                .accessibilityAddTraits(.isHeader)
            Text(zh ? "从存储卡或文件夹预筛要导入的照片。导入后，在图库点爱心选出要精修的照片。" :
                    "Choose what to import from a card or folder. Then use the heart in the library to pick photos for editing.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 420)

            HStack(spacing: 10) {
                Button(zh ? "打开照片或文件夹…" : "Open Photo or Folder…", systemImage: "folder") {
                    batch.chooseReviewSourcePanel(lang: lang)
                }
                .buttonStyle(.borderedProminent)

                if !sd.volumes.isEmpty {
                    Menu {
                        ForEach(sd.volumes, id: \.volumeURL) { card in
                            Button(card.name, systemImage: card.hasDCIM ? "sdcard" : "externaldrive") {
                                batch.scan(volume: card)
                            }
                        }
                    } label: {
                        Label(zh ? "外接设备" : "Devices", systemImage: "externaldrive")
                    }
                    .fixedSize()
                }
            }
            .controlSize(.large)
        }
        .padding(24)
    }

    // MARK: - View Mode 1: Chronological Grouped Grid

    private var groupedGridView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(batch.visibleGroups, id: \.group.id) { entry in
                        groupSectionCard(group: entry.group, items: entry.items)
                            .id(entry.group.id)
                    }
                }
                .padding(16)
            }
            .onChange(of: scrollTargetGroupId) { _, target in
                if let target {
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    scrollTargetGroupId = nil
                }
            }
            .onChange(of: batch.scrollRequestGroupId) { _, target in
                if let target {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        proxy.scrollTo(target, anchor: .top)
                    }
                    batch.scrollRequestGroupId = nil
                }
            }
        }
    }

    private func groupSectionCard(group: PhotoGroup, items: [IngestPhotoItem]) -> some View {
        let collapsed = batch.collapsedGroupIds.contains(group.id)
        let pickedCount = items.filter { batch.flag(for: $0.id) == .picked }.count
        let issueCount = items.filter { $0.triage.hasIssues }.count

        return VStack(alignment: .leading, spacing: 10) {
            // Group Header
            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        batch.toggleGroupCollapsed(group.id)
                    }
                } label: {
                    Image(systemName: collapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                }
                .buttonStyle(.plain)

                Text(String(format: "#%02d", group.index))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)

                Label(group.reviewLabel(lang, members: items), systemImage: group.kind.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.primary)

                if let srcBadge = group.burstSourceBadge(lang) {
                    Text(srcBadge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.16), in: Capsule())
                        .foregroundStyle(.primary)
                }

                if !group.timeRangeLabel.isEmpty {
                    Text(group.timeRangeLabel)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Text("·  \(group.reason(lang))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                if issueCount > 0 {
                    Label(zh ? "\(issueCount) 异常" : "\(issueCount) flagged", systemImage: "exclamationmark.triangle")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.16), in: Capsule())
                        .foregroundStyle(.primary)
                }

                if pickedCount > 0 {
                    Label(zh ? "已入选 \(pickedCount)" : "\(pickedCount) picked", systemImage: CullFlag.picked.reviewSymbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                if items.count >= 2 {
                    Button {
                        batch.pickRecommendedBest(in: group)
                    } label: {
                        Label(zh ? "选最清晰" : "Pick Best", systemImage: "crown")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button {
                        batch.selectGroup(group)
                        batch.viewMode = .compare
                    } label: {
                        Label(zh ? "对比" : "Compare", systemImage: "rectangle.split.2x1")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Menu {
                    Button(zh ? "全选本组 (入选)" : "Pick All in Group", systemImage: "checkmark.circle") {
                        batch.pickAll(in: group)
                    }
                    Button(zh ? "跳过本组待定照片" : "Skip Pending Photos in Group", systemImage: "forward.end.circle") {
                        batch.rejectUnpicked(in: group)
                    }
                    Divider()
                    Button(zh ? "与上一组合并" : "Merge with Previous Group", systemImage: "arrow.up.square") {
                        batch.mergeGroupWithPrevious(group.id, lang: lang)
                    }
                    .disabled(!batch.canMergeWithPrevious(group.id))
                    Button(zh ? "与下一组合并" : "Merge with Next Group", systemImage: "arrow.down.square") {
                        batch.mergeGroupWithNext(group.id, lang: lang)
                    }
                    .disabled(!batch.canMergeWithNext(group.id))
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(StudioStyle.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        batch.activeGroupId == group.id ? StudioStyle.tint.opacity(0.45) : .primary.opacity(0.08),
                        lineWidth: 1
                    )
            )

            if collapsed {
                collapsedStackStrip(group: group, items: items)
            } else {
                let columns = [GridItem(.adaptive(minimum: 184, maximum: 230), spacing: 12)]
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(items) { item in
                        photoGridTile(
                            item: item,
                            isRecommendedCover: group.kind != .bracket && items.count >= 2 && group.recommendedCoverId == item.id
                        )
                    }
                }
            }
        }
    }

    /// Collapsed group visual stack summary (Lightroom/Capture One style cover + mini peek strip).
    private func collapsedStackStrip(group: PhotoGroup, items: [IngestPhotoItem]) -> some View {
        let cover = items.first(where: { batch.flag(for: $0.id) == .picked })
            ?? items.first(where: { $0.id == group.recommendedCoverId })
            ?? items.first
        let peekItems = items.filter { $0.id != cover?.id }.prefix(3)

        return HStack(spacing: 12) {
            if let cover {
                ZStack(alignment: .bottomLeading) {
                    AsyncIngestThumbnail(url: cover.previewURL, maxEdge: 320, sourceVersion: batch.thumbnailVersion)
                        .frame(width: 124, height: 84)
                        .background(Color.black.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    if group.kind != .bracket && cover.id == group.recommendedCoverId && items.count >= 2 {
                        Label(zh ? "封面" : "Cover", systemImage: "crown.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.92), in: Capsule())
                            .foregroundStyle(.black)
                            .padding(5)
                    }
                }
                .onTapGesture {
                    batch.selectItem(cover)
                    withAnimation(.easeInOut(duration: 0.16)) {
                        batch.toggleGroupCollapsed(group.id)
                    }
                }
            }

            HStack(spacing: 6) {
                ForEach(Array(peekItems)) { mini in
                    AsyncIngestThumbnail(url: mini.previewURL, maxEdge: 160, sourceVersion: batch.thumbnailVersion)
                        .frame(width: 68, height: 52)
                        .background(Color.black.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .opacity(batch.flag(for: mini.id) == .rejected ? 0.35 : 0.88)
                }
                if items.count > 4 {
                    Text("+\(items.count - 4)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 38, height: 52)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 5))
                }
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    batch.toggleGroupCollapsed(group.id)
                }
            } label: {
                Label(zh ? "展开全部 (\(items.count))" : "Expand (\(items.count))", systemImage: "chevron.down")
                    .font(.system(size: 11))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func photoGridTile(item: IngestPhotoItem, isRecommendedCover: Bool) -> some View {
        let isSelected = batch.gridSelection.ids.contains(item.id)
        let flag = batch.flag(for: item.id)

        return VStack(spacing: 0) {
            ZStack {
                Color.black.opacity(0.24)
                AsyncIngestThumbnail(url: item.previewURL, maxEdge: 560, sourceVersion: batch.thumbnailVersion,
                                     cameraFocusPoint: item.metadata.cameraFocusPoint, showFocusOverlay: showDiagnostics)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            .frame(height: 150)
            .overlay { histogram(for: item) }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                guard NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty else { return }
                batch.selectItem(item)
                openItemInDarkroom(item)
            }
            // Read modifiers on mouse-up, before the double-click timeout.
            .simultaneousGesture(TapGesture().onEnded { selectGridTile(item) })
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) {
                    if item.isRawJpegPair || item.isRaw {
                        badgePill(item.isRawJpegPair ? "RAW+JPG" : item.extensionName)
                    }
                    if isRecommendedCover {
                        HStack(spacing: 2) {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 8))
                            Text(zh ? "推荐" : "Best")
                        }
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.9), in: Capsule())
                        .foregroundStyle(.black)
                    }
                }
                .padding(6)
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                    if item.fingerprint.hasVisualFeatures {
                        sharpnessBadge(item.effectiveSharpnessScore)
                            .help(sharpnessTooltip(for: item))
                    }
                    if item.fingerprint.highlightClipPct > 8.0 || item.fingerprint.shadowClipPct > 15.0 {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark")
                            .font(.system(size: 10))
                            .padding(3)
                            .background(Color.black.opacity(0.82), in: Circle())
                            .foregroundStyle(.white)
                            .help(
                                zh
                                    ? String(format: "高光裁切 %.1f%% · 暗部裁切 %.1f%%", item.fingerprint.highlightClipPct, item.fingerprint.shadowClipPct)
                                    : String(format: "Highlight clip %.1f%% · Shadow clip %.1f%%", item.fingerprint.highlightClipPct, item.fingerprint.shadowClipPct)
                            )
                    }
                }
                .padding(6)
            }
            .overlay(alignment: .bottomTrailing) {
                if !item.triage.issues.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(Array(item.triage.issues.prefix(showDiagnostics ? 1 : 2)), id: \.self) { issue in
                            triageIssuePill(issue)
                        }
                    }
                    .padding(6)
                    .help(item.triage.issues.map { $0.reason(lang) }.joined(separator: "\n"))
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { selectGridTile(item) }

                HStack {
                    Menu {
                        ForEach([CullFlag.picked, .rejected, .unflagged], id: \.self) { mark in
                            Button(mark.reviewTitle(lang), systemImage: mark.reviewSymbol) {
                                batch.applyReviewFlag(mark, at: item)
                            }
                        }
                    } label: {
                        Label(flag.reviewTitle(lang), systemImage: flag.reviewSymbol)
                            .foregroundStyle(flag == .picked ? StudioStyle.tint : .secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Spacer(minLength: 4)
                    if batch.colorLabel(for: item.id) != .none {
                        let label = batch.colorLabel(for: item.id)
                        Circle().fill(colorLabelTint(label)).frame(width: 9, height: 9)
                            .accessibilityLabel(label.title(lang))
                    }
                    if batch.rating(for: item.id) > 0 {
                        let stars = batch.rating(for: item.id)
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill").foregroundStyle(PhotoMarkInk.gold)
                            Text(String(stars))
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(LibraryCollection.stars(stars).title(lang))
                    }
                    photoMetadataMenu(item, iconOnly: true)
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isSelected
                        ? StudioStyle.tint
                        : (flag == .picked ? Color.primary.opacity(0.55) : Color.primary.opacity(0.1)),
                    lineWidth: isSelected ? 2.5 : 1
                )
        )
        .shadow(color: .black.opacity(isSelected ? 0.25 : 0.08), radius: isSelected ? 8 : 3, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction { batch.selectItem(item) }
        .contextMenu {
            ForEach([CullFlag.picked, .rejected, .unflagged], id: \.self) { mark in
                Button(mark.reviewTitle(lang), systemImage: mark.reviewSymbol) {
                    batch.applyReviewFlag(mark, at: item)
                }
            }
            photoMetadataOptions(item)
            Divider()
            if batch.canSplitGroup(atItemId: item.id) {
                Button(zh ? "从此照片拆分出新分组" : "Split New Group Here", systemImage: "arrow.triangle.branch") {
                    batch.splitGroup(atItemId: item.id, lang: lang)
                }
                Divider()
            }
            Button(zh ? "在暗房中精修此照片" : "Edit in Darkroom", systemImage: StudioStyle.darkroomSymbol) {
                openItemInDarkroom(item)
            }
            Button(zh ? "在 Finder 中显示原片" : "Reveal Original in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([item.primaryURL])
            }
        }
    }

    private func selectGridTile(_ item: IngestPhotoItem) {
        let modifiers = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        batch.selectGridItem(item.id, extending: modifiers.contains(.shift), toggling: modifiers.contains(.command))
    }

    // MARK: - Single Photo Review

    private var loupeAndFilmstripView: some View {
        let items = batch.visibleItems
        return VStack(spacing: 0) {
            if let item = batch.selectedItem {
                let position = items.firstIndex { $0.id == item.id }
                loupeHeader(item: item, position: position ?? 0, count: items.count)
                Divider()

                HStack(spacing: 0) {
                    loupePhoto(item)
                    if batch.showLoupeInspector {
                        Divider()
                        LoupeHistogramInspectorView(
                            item: item,
                            flag: batch.flag(for: item.id),
                            rating: Int(batch.rating(for: item.id)),
                            colorLabel: batch.colorLabel(for: item.id),
                            lang: lang,
                            isBackgroundAnalyzing: batch.isBackgroundAnalyzing,
                            showFocus: Bindable(batch).showFocusOverlay,
                            onSetColorLabel: { batch.setColorLabel($0, for: item.id) }
                        )
                        .frame(width: 260)
                    }
                }
                .overlay(alignment: .top) {
                    if batch.reachedEndPromptVisible {
                        reviewEndBanner
                            .padding(8)
                    }
                }

                Divider()
                photoDecisionBar(item)
                if batch.showFilmstrip {
                    Divider()
                    filmstrip(items, selectedID: item.id)
                }
            }
        }
    }

    private func loupeHeader(item: IngestPhotoItem, position: Int, count: Int) -> some View {
        HStack(spacing: 8) {
            Text(item.displayName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.displayName)
            Text("\(position + 1) / \(count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()

            Spacer(minLength: 4)

            reviewIcon(zh ? "上一张（←）" : "Previous Photo (←)", symbol: "chevron.left") {
                batch.selectPreviousPhoto()
            }
            .disabled(position == 0)
            reviewIcon(zh ? "下一张（→）" : "Next Photo (→)", symbol: "chevron.right") {
                batch.selectNextPhoto()
            }
            .disabled(position + 1 >= count)

            Divider().frame(height: 14)

            reviewIcon(
                zh ? "对焦框（F）" : "Focus Overlay (F)",
                symbol: "viewfinder",
                active: batch.showFocusOverlay
            ) {
                batch.showFocusOverlay.toggle()
            }
            reviewIcon(
                batch.loupeZoomed
                    ? (zh ? "适应画面（Z）" : "Fit Photo (Z)")
                    : (zh ? "2.2× 居中查焦（Z）" : "2.2× Focus Zoom (Z)"),
                symbol: batch.loupeZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass",
                active: batch.loupeZoomed
            ) {
                batch.loupeZoomed.toggle()
            }
            reviewIcon(zh ? "缩略图带（T）" : "Filmstrip (T)", symbol: "film", active: batch.showFilmstrip) {
                batch.showFilmstrip.toggle()
            }
            Button {
                batch.showLoupeInspector.toggle()
            } label: {
                Label(zh ? "拍摄信息" : "Photo Info", systemImage: "info.circle")
                    .font(.system(size: 12, weight: .medium))
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .foregroundStyle(batch.showLoupeInspector ? StudioStyle.onTint : StudioStyle.tint)
                    .background(batch.showLoupeInspector ? StudioStyle.tint : Color.primary.opacity(0.06),
                                in: .rect(cornerRadius: 7))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(batch.showLoupeInspector ? .isSelected : [])
            .help(zh ? "拍摄信息与直方图（I）" : "Photo Info and Histogram (I)")
            DarkroomButton(language: lang) {
                openItemInDarkroom(item)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(StudioStyle.panel)
    }

    @ViewBuilder private func histogram(for item: IngestPhotoItem) -> some View {
        if showDiagnostics {
            ReviewHistogramOverlay(source: ReviewSource(url: item.previewURL), language: lang)
        }
    }

    private func loupePhoto(_ item: IngestPhotoItem) -> some View {
        let desiredEdge = loupeScale > 1.2 ? 4800 : 3200
        return AsyncIngestThumbnail(
            url: item.previewURL,
            maxEdge: desiredEdge, sourceVersion: batch.thumbnailVersion,
            progressiveHighRes: true,
            triage: item.triage,
            cameraFocusPoint: item.metadata.cameraFocusPoint,
            showFocusOverlay: batch.showFocusOverlay,
            focusPoint: item.focusInspectPoint,
            zoomScale: loupeScale,
            panOffset: loupeOffset
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
        .background(Color(nsColor: .underPageBackgroundColor))
        .contentShape(Rectangle())
        .clipped()
        .overlay { histogram(for: item) }
        .onHover { isPointerOverLoupe = $0 }
        .onDisappear { isPointerOverLoupe = false }
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    loupeScale = max(1, min(4, loupeGestureBaseScale * value.magnification))
                    batch.loupeZoomed = loupeScale > 1.05
                    if !batch.loupeZoomed {
                        loupeOffset = .zero
                        loupeDragStartOffset = .zero
                    }
                }
                .onEnded { _ in
                    if !batch.loupeZoomed { loupeScale = 1 }
                    loupeGestureBaseScale = loupeScale
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard batch.loupeZoomed else { return }
                    loupeOffset = CGSize(
                        width: loupeDragStartOffset.width + value.translation.width,
                        height: loupeDragStartOffset.height + value.translation.height
                    )
                }
                .onEnded { _ in loupeDragStartOffset = loupeOffset }
        )
        .onTapGesture(count: 2) { openItemInDarkroom(item) }
        .onChange(of: batch.loupeZoomed, initial: true) { _, zoomed in
            if zoomed && loupeScale <= 1.05 {
                loupeScale = 2.2
                loupeGestureBaseScale = loupeScale
            } else if !zoomed && loupeScale > 1.05 {
                loupeScale = 1
                loupeGestureBaseScale = 1
            }
            if !zoomed {
                loupeOffset = .zero
                loupeDragStartOffset = .zero
            }
        }
        .onChange(of: item.id) {
            loupeOffset = .zero
            loupeDragStartOffset = .zero
        }
        .task(id: "\(batch.thumbnailVersion)#\(item.id)#\(desiredEdge)") {
            await preloadAdjacentLoupeFrames(around: item.id, maxEdge: desiredEdge)
        }
    }

    private func photoDecisionBar(_ item: IngestPhotoItem) -> some View {
        HStack(spacing: 10) {
            reviewStateButtons(for: item, advance: true)
            Spacer(minLength: 0)
            if let issue = item.triage.primaryIssue {
                triageIssuePill(issue)
                    .lineLimit(1)
                    .help(issue.reason(lang))
            }
            photoMetadataMenu(item)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(StudioStyle.panel)
    }

    private func reviewStateButtons(for item: IngestPhotoItem, advance: Bool) -> some View {
        let current = batch.flag(for: item.id)
        return HStack(spacing: 5) {
            ForEach([CullFlag.picked, .rejected, .unflagged], id: \.self) { mark in
                let isSelected = current == mark
                Button {
                    batch.setFlag(mark, for: item.id, advanceIfEnabled: advance && mark != .unflagged)
                } label: {
                    Label(mark.reviewTitle(lang), systemImage: mark.reviewSymbol)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .frame(minHeight: 27)
                        .background(isSelected ? StudioStyle.tint : .clear, in: .rect(cornerRadius: 5))
                        .foregroundStyle(isSelected ? StudioStyle.onTint : .primary)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .help(reviewStateHelp(for: mark))
            }
        }
    }

    private func reviewStateHelp(for mark: CullFlag) -> String {
        switch mark {
        case .picked: zh ? "保留待导入（P 或 ↑）" : "Keep for import (P or ↑)"
        case .rejected: zh ? "跳过，原片仍留在原处（X 或 ↓）" : "Skip and leave the original in place (X or ↓)"
        case .unflagged: zh ? "留待稍后决定（U）" : "Leave undecided (U)"
        }
    }

    private func photoMetadataMenu(_ item: IngestPhotoItem, iconOnly: Bool = false) -> some View {
        let title = zh ? "星级与色标" : "Rating and Color Label"
        return Menu {
            photoMetadataOptions(item)
        } label: {
            if iconOnly {
                Label(title, systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            } else {
                Label(title, systemImage: "tag")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(title)
        .help(title)
    }

    @ViewBuilder
    private func photoMetadataOptions(_ item: IngestPhotoItem) -> some View {
        Picker(zh ? "星级" : "Rating", selection: Binding(
            get: { batch.rating(for: item.id) },
            set: { batch.applyReviewRating($0, at: item) }
        )) {
            Text(zh ? "无星级" : "Unrated").tag(UInt8(0))
            ForEach(1...5, id: \.self) { rating in
                Text(String(repeating: "★", count: rating)).tag(UInt8(rating))
            }
        }
        Picker(zh ? "色标" : "Color Label", selection: Binding(
            get: { batch.colorLabel(for: item.id) },
            set: { batch.applyReviewLabel($0, at: item) }
        )) {
            ForEach(ColorLabel.allCases) { label in
                Text(label.title(lang)).tag(label)
            }
        }
    }

    private func filmstrip(_ items: [IngestPhotoItem], selectedID: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(items) { item in
                        filmstripTile(item, selected: item.id == selectedID)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }
            .scrollIndicators(.never)
            .frame(height: 70)
            .background(StudioStyle.panel)
            .onChange(of: selectedID, initial: true) {
                proxy.scrollTo(selectedID, anchor: .center)
            }
        }
    }

    private func filmstripTile(_ item: IngestPhotoItem, selected: Bool) -> some View {
        let flag = batch.flag(for: item.id)
        return Button {
            batch.selectItem(item)
        } label: {
            AsyncIngestThumbnail(url: item.previewURL, maxEdge: 200, sourceVersion: batch.thumbnailVersion)
                .frame(width: 78, height: 56)
                .background(.black.opacity(0.24))
                .overlay(alignment: .bottomLeading) {
                    if flag != .unflagged {
                        Image(systemName: flag.reviewSymbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(3)
                            .background(.black.opacity(0.72), in: Circle())
                            .padding(3)
                    }
                }
                .clipShape(.rect(cornerRadius: 5))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(selected ? StudioStyle.tint : .primary.opacity(0.12), lineWidth: selected ? 2 : 1)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(item.displayName)
        .accessibilityLabel(item.displayName)
        .accessibilityValue(flag.reviewTitle(lang))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var reviewEndBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal")
                .foregroundStyle(.primary)
            Text(
                zh
                    ? "已浏览到最后一张 · 保留 \(batch.pickedCount) · 跳过 \(batch.rejectedCount) · 待定 \(batch.unflaggedCount)"
                    : "Reached last photo · Keep \(batch.pickedCount) · Skip \(batch.rejectedCount) · Pending \(batch.unflaggedCount)"
            )
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            Button(zh ? "立即处理结果" : "Finish & Apply", systemImage: "checkmark") {
                batch.openSettlementSheet()
            }
            .liquidGlassProminentButton(tint: StudioStyle.tint)
            .controlSize(.small)
            Button {
                batch.reachedEndPromptVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .liquidGlassCapsule()
    }

    // MARK: - Side-by-side comparison

    private var groupCompareView: some View {
        let photos = batch.compareItems
        let referenceID = batch.activeCompareReference?.id
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                if let group = batch.selectedGroup {
                    let index = batch.itemIndex
                    let name = group.reviewLabel(lang, members: group.itemIds.compactMap { index[$0] })
                    Label(
                        zh ? "第 \(group.index) 组 · \(name)" : "Group \(group.index) · \(name)",
                        systemImage: group.kind.symbolName
                    )
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                }

                Spacer(minLength: 0)
                comparisonNavigationButton(-1, title: zh ? "组内上一张（←）" : "Previous in Group (←)", symbol: "chevron.left")
                comparisonNavigationButton(1, title: zh ? "组内下一张（→）" : "Next in Group (→)", symbol: "chevron.right")
                Divider().frame(height: 14)
                reviewIcon(zh ? "上一组（[）" : "Previous Group ([)", symbol: "chevron.left.2") {
                    batch.selectPreviousGroup()
                }
                reviewIcon(zh ? "下一组（]）" : "Next Group (])", symbol: "chevron.right.2") {
                    batch.selectNextGroup()
                }
                Divider().frame(height: 14)
                reviewIcon(zh ? "对焦框（F）" : "Focus Overlay (F)", symbol: "viewfinder", active: batch.showFocusOverlay) {
                    batch.showFocusOverlay.toggle()
                }
                reviewIcon(
                    batch.compareZoomed ? (zh ? "适应画面（Z）" : "Fit Photos (Z)") : (zh ? "同步放大（Z）" : "Zoom Both (Z)"),
                    symbol: batch.compareZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass",
                    active: batch.compareZoomed
                ) {
                    batch.compareZoomed.toggle()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(StudioStyle.panel)

            Divider()
            HStack(spacing: 12) {
                ForEach(photos) { item in
                    comparePane(item, isReference: item.id == referenceID, canPin: photos.count == 2)
                }
            }
            .padding(12)
            .frame(maxHeight: .infinity)

            if photos.count == 1 {
                Text(zh ? "本组只有一张可见照片" : "One photo is visible in this group")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
        }
    }

    private func comparisonNavigationButton(_ offset: Int, title: String, symbol: String) -> some View {
        let neighbor = batch.comparisonNeighbor(offset)
        return reviewIcon(title, symbol: symbol) {
            if let neighbor { batch.selectItem(neighbor) }
        }
        .disabled(neighbor == nil)
    }

    private func comparePane(_ item: IngestPhotoItem, isReference: Bool, canPin: Bool) -> some View {
        let isCandidate = batch.comparisonCandidate?.id == item.id
        let title = isReference ? (zh ? "固定参考" : "Pinned Reference")
            : (isCandidate ? (zh ? "当前照片" : "Current Photo") : (zh ? "对照照片" : "Comparison Photo"))
        let pinTitle = isReference ? (zh ? "取消固定" : "Unpin") : (zh ? "固定为参考" : "Pin Reference")
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isCandidate || isReference ? StudioStyle.tint : .secondary)
                    Text(item.displayName)
                        .font(.subheadline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(item.displayName)
                }
                Spacer(minLength: 0)
                if canPin || isReference {
                    Button(pinTitle, systemImage: isReference ? "pin.fill" : "pin") {
                        batch.toggleCompareReference(item.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(pinTitle)
                }
                reviewIcon(zh ? "拍摄信息" : "Photo Info", symbol: "info.circle", active: compareInfoID == item.id) {
                    compareInfoID = item.id
                }
                .popover(isPresented: Binding(get: { compareInfoID == item.id }, set: { if !$0 { compareInfoID = nil } })) {
                    ScrollView {
                        CaptureInfoDetails(metadata: item.metadata, language: lang, showFocus: Bindable(batch).showFocusOverlay,
                                           bytes: item.totalBytes, includesAnalysis: true, paired: item.isRawJpegPair)
                            .padding(12)
                    }
                    .frame(width: 284, height: 356)
                    .background(StudioStyle.panel)
                }
                photoMetadataMenu(item, iconOnly: true)
            }
            .padding(8)

            AsyncIngestThumbnail(
                url: item.previewURL,
                maxEdge: batch.compareZoomed ? 3600 : 2048, sourceVersion: batch.thumbnailVersion,
                progressiveHighRes: true,
                triage: item.triage,
                cameraFocusPoint: item.metadata.cameraFocusPoint,
                showFocusOverlay: batch.showFocusOverlay,
                focusPoint: item.focusInspectPoint,
                zoomScale: batch.compareZoomed ? 2.2 : 1.0
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.24))
            .contentShape(.rect)
            .clipped()
            .overlay { histogram(for: item) }
            .onTapGesture(count: 2) { openItemInDarkroom(item) }
            .onTapGesture {
                if !isReference { batch.selectItem(item) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let issue = item.triage.primaryIssue {
                    triageIssuePill(issue)
                        .help(issue.reason(lang))
                        .padding(8)
                }
            }

            HStack(spacing: 0) {
                reviewStateButtons(for: item, advance: false)
                Spacer(minLength: 0)
            }
            .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 10))
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isCandidate ? StudioStyle.tint : .primary.opacity(0.12), lineWidth: isCandidate ? 2 : 1)
                .allowsHitTesting(false)
        }
    }

    private var keyboardShortcuts: some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
            shortcutRow(zh ? "⇧点按 / ⇧← →" : "⇧Click / ⇧← →", zh ? "在分组中连续选择" : "Extend a range in Groups")
            shortcutRow(zh ? "⌘点按" : "⌘Click", zh ? "加选或移除单张" : "Add or remove a photo")
            shortcutRow("⌘A / ⌃A", zh ? "全选筛选后已展开的照片" : "Select all expanded, filtered photos")
            shortcutRow("⌘D / ⇧⌘A", zh ? "取消选择" : "Deselect all")
            shortcutRow("⌘I", zh ? "反选" : "Invert selection")
            shortcutRow("← / →", zh ? "上一张 / 下一张" : "Previous / next photo")
            shortcutRow("[ / ]", zh ? "上一组 / 下一组" : "Previous / next group")
            shortcutRow("P / ↑", zh ? "保留" : "Keep")
            shortcutRow("X / ↓", zh ? "跳过" : "Skip")
            shortcutRow("U", zh ? "改回待定" : "Clear mark")
            shortcutRow("⇧P", zh ? "切换仅看保留" : "Toggle kept photos only")
            shortcutRow("1–5 / 0", zh ? "评星 / 清除星级" : "Rate / clear rating")
            shortcutRow("6–9", zh ? "颜色标签" : "Color labels")
            shortcutRow("Esc", zh ? "返回分组并显示照片来源" : "Show groups and source sidebar")
            shortcutRow("S", zh ? "照片来源与分组" : "Sources and grouping")
            shortcutRow("T", zh ? "缩略图带" : "Toggle filmstrip")
            shortcutRow("I / F / Z", zh ? "照片信息 / 对焦框 / 查焦" : "Info / focus overlay / focus zoom")
            shortcutRow("E / G / C", zh ? "大图 / 分组 / 对比" : "Review / groups / compare")
            shortcutRow(zh ? "空格" : "Space", zh ? "切换大图和分组" : "Toggle review and groups")
        }
        .padding(16)
    }

    private func shortcutRow(_ keys: String, _ title: String) -> some View {
        GridRow {
            Text(keys).font(.system(.caption, design: .monospaced))
            Text(title).font(.caption)
        }
    }

    private func reviewIcon(
        _ title: String, symbol: String, active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            StudioGlyph(name: symbol)
                .frame(width: 24, height: 24)
                .background(active ? StudioStyle.tint : .clear, in: .rect(cornerRadius: 5))
                .foregroundStyle(active ? StudioStyle.onTint : .primary)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(title)
    }

    private func openItemInDarkroom(_ item: IngestPhotoItem) {
        vm.openPhoto(at: item.primaryURL)
    }

    private func formatGapLabel(_ secs: Double) -> String {
        if secs < 60 {
            return zh ? "\(Int(secs)) 秒" : "\(Int(secs))s"
        }
        let mins = secs / 60.0
        if mins == floor(mins) {
            return zh ? "\(Int(mins)) 分钟" : "\(Int(mins))m"
        }
        return zh ? String(format: "%.1f 分钟", mins) : String(format: "%.1fm", mins)
    }

    private func sharpnessBadge(_ score: Float) -> some View {
        let value = Int(score.rounded())
        let label = zh ? "锐 \(value)" : "F \(value)"
        return badgePill(label)
            .accessibilityLabel(zh ? "锐度 \(value)" : "Sharpness \(value)")
    }

    private func sharpnessTooltip(for item: IngestPhotoItem) -> String {
        var parts: [String] = []
        if zh {
            parts.append("主体/对焦锐度 \(Int(item.triage.focusRoiSharpness.rounded()))/100 · 主体明确度 \(Int(item.triage.subjectClarityScore.rounded()))/100")
            if let rel = item.triage.groupRelativeSharpness {
                parts.append("本组相对锐度 \(Int((rel * 100).rounded()))%")
            }
            if item.triage.shallowDofProtected {
                parts.append("已开启大光圈浅景深保护")
            }
            if item.metadata.cameraFocusPoint != nil {
                parts.append("含相机对焦点坐标")
            }
        } else {
            parts.append("Focus ROI \(Int(item.triage.focusRoiSharpness.rounded()))/100 · Subject clarity \(Int(item.triage.subjectClarityScore.rounded()))/100")
            if let rel = item.triage.groupRelativeSharpness {
                parts.append("Group-relative sharpness \(Int((rel * 100).rounded()))%")
            }
            if item.triage.shallowDofProtected {
                parts.append("Shallow-DOF bokeh protection active")
            }
            if item.metadata.cameraFocusPoint != nil {
                parts.append("Camera AF coordinates available")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func triageIssuePill(_ issue: QualityIssue) -> some View {
        let critical = issue.severity == .critical
        return HStack(spacing: 3) {
            Image(systemName: issue.kind.symbolName)
                .font(.system(size: 8.5, weight: .semibold))
            Text(issue.kind.shortLabel(lang))
                .font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(critical ? Color.white : .black.opacity(0.78), in: Capsule())
        .foregroundStyle(critical ? Color.black : .white)
        .accessibilityElement(children: .combine)
        .accessibilityValue(critical ? (zh ? "严重异常" : "Critical") : (zh ? "提醒" : "Warning"))
    }

    private func badgePill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.black.opacity(0.72), in: Capsule())
            .foregroundStyle(.white)
    }

    // MARK: - Pro Single-Key Keyboard Shortcuts

    private func installKeyboardShortcuts() {
        removeKeyboardShortcuts()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard canHandleReviewEvent(event), !batch.showShortcuts,
                  !(event.window?.firstResponder is NSTextView) else { return event }
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let key = event.charactersIgnoringModifiers?.lowercased()
            if batch.viewMode == .grid && !batch.allItems.isEmpty {
                if key == "a" && (mods == .command || mods == .control) {
                    batch.selectAllGridItems()
                    return nil
                }
                if (key == "d" && mods == .command) || (key == "a" && mods == [.shift, .command]) {
                    batch.deselectAllGridItems()
                    return nil
                }
                if key == "i" && mods == .command {
                    batch.invertGridSelection()
                    return nil
                }
                if mods == .shift && (123...126).contains(event.keyCode) {
                    let backward = event.keyCode == 123 || event.keyCode == 126
                    batch.moveInGrid(by: backward ? -1 : 1, extending: true)
                    return nil
                }
            }
            guard mods.isEmpty || (mods == .shift && key == "p") else { return event }
            if key == "s" {
                batch.showSourceSidebar.toggle()
                return nil
            }
            guard !batch.allItems.isEmpty else { return event }

            // Arrow keys and Space use hardware key codes.
            switch event.keyCode {
            case 53: // Escape
                batch.returnToGroups()
                return nil
            case 123: // Left Arrow
                batch.navigateReviewPhoto(-1)
                return nil
            case 124: // Right Arrow
                batch.navigateReviewPhoto(1)
                return nil
            case 126: // Up Arrow: keep
                batch.applyReviewFlag(.picked)
                return nil
            case 125: // Down Arrow: skip
                batch.applyReviewFlag(.rejected)
                return nil
            case 49: // Space
                batch.viewMode = (batch.viewMode == .loupe) ? .grid : .loupe
                return nil
            default:
                break
            }

            guard let chars = key, chars.count == 1 else {
                return event
            }

            switch chars {
            case "p" where event.modifierFlags.contains(.shift):
                batch.activeFilter = batch.activeFilter == .picked ? .all : .picked
                return nil
            case "p":
                batch.applyReviewFlag(.picked)
                return nil
            case "x":
                batch.applyReviewFlag(.rejected)
                return nil
            case "u":
                batch.applyReviewFlag(.unflagged)
                return nil
            case "0", "1", "2", "3", "4", "5":
                if let star = UInt8(chars) { batch.applyReviewRating(star) }
                return nil
            case "6":
                batch.applyReviewLabel(.red)
                return nil
            case "7":
                batch.applyReviewLabel(.yellow)
                return nil
            case "8":
                batch.applyReviewLabel(.green)
                return nil
            case "9":
                batch.applyReviewLabel(.blue)
                return nil
            case "[":
                batch.selectPreviousGroup()
                return nil
            case "]":
                batch.selectNextGroup()
                return nil
            case "g":
                batch.viewMode = .grid
                return nil
            case "e":
                batch.viewMode = .loupe
                return nil
            case "c":
                batch.viewMode = (batch.viewMode == .compare) ? .loupe : .compare
                return nil
            case "t" where batch.viewMode == .loupe:
                batch.showFilmstrip.toggle()
                return nil
            case "i" where batch.viewMode == .loupe:
                batch.showLoupeInspector.toggle()
                return nil
            case "f":
                batch.showFocusOverlay.toggle()
                return nil
            case "z" where batch.viewMode != .grid:
                withAnimation(.easeInOut(duration: 0.16)) { batch.toggleReviewZoom() }
                return nil
            default:
                return event
            }
        }

        // Pixea/qView-style trackpad two-finger horizontal swipe in Loupe mode (when not zoomed).
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard batch.viewMode == .loupe,
                  isPointerOverLoupe,
                  canHandleReviewEvent(event),
                  !batch.showShortcuts,
                  !batch.loupeZoomed,
                  loupeScale <= 1.05,
                  !batch.allItems.isEmpty,
                  event.momentumPhase == [] else {
                return event
            }
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            if abs(dx) > 18 && abs(dx) > abs(dy) * 1.6 {
                let now = CFAbsoluteTimeGetCurrent()
                if now - lastSwipeTime > 0.24 {
                    lastSwipeTime = now
                    if dx < 0 {
                        batch.selectNextPhoto()
                    } else {
                        batch.selectPreviousPhoto()
                    }
                    return nil
                }
            }
            return event
        }
    }

    private func canHandleReviewEvent(_ event: NSEvent) -> Bool {
        guard let window = event.window, window.isKeyWindow, window.isMainWindow,
              window.attachedSheet == nil, window.sheetParent == nil else { return false }
        return NSApp.modalWindow == nil && !batch.showImportSheet && !batch.showSettlementSheet
            && vm.showBatchImport && !vm.isOpening && !vm.isImporting && !batch.isScanning
    }

    private func removeKeyboardShortcuts() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    /// Preload ±2 adjacent Loupe frames into `IngestThumbnailCache` (fast tier + crisp Retina tier for ±1).
    private func preloadAdjacentLoupeFrames(around itemId: String, maxEdge: Int) async {
        let list = batch.visibleItems
        guard let index = list.firstIndex(where: { $0.id == itemId }) else { return }
        let version = batch.thumbnailVersion
        let cache = IngestThumbnailCache.shared
        for delta in [1, -1, 2, -2] {
            guard !Task.isCancelled else { return }
            let target = index + delta
            guard list.indices.contains(target) else { continue }
            _ = await cache.loadImage(url: list[target].previewURL, maxEdge: 1600,
                                      sourceVersion: version, priority: .prefetch)
        }
        // Avoid decoding large RAW files while arrow keys are repeating.
        try? await Task.sleep(for: .milliseconds(160))
        for target in [index + 1, index - 1] where list.indices.contains(target) {
            guard !Task.isCancelled else { return }
            _ = await cache.loadImage(url: list[target].previewURL, maxEdge: maxEdge, forceFullDecode: true,
                                      sourceVersion: version, priority: .prefetch)
        }
    }
}

/// Crisp ImageIO thumbnail & progressive Retina 4K Loupe image view backed by `IngestThumbnailCache`.
/// In `progressiveHighRes` mode, renders an instant 1600px preview first (never 160x120 EXIF stamps),
/// then seamlessly upgrades in place to tack-sharp 3200px–4800px full-stream decode for Retina focus checks.
struct AsyncIngestThumbnail: View {
    let url: URL
    let maxEdge: Int
    var sourceVersion: String = ""
    var progressiveHighRes: Bool = false
    var triage: QualityTriage? = nil
    var cameraFocusPoint: CGPoint? = nil
    var showFocusOverlay: Bool = false
    var focusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    var zoomScale: CGFloat = 1.0
    var panOffset: CGSize = .zero
    @State private var image: NSImage?
    @State private var loadedURLPath: String = ""
    @State private var failedURLPath: String?

    // The same path on a reinserted card can point to a different image.
    private var sourceKey: String { "\(sourceVersion)#\(url.path)" }

    var body: some View {
        Group {
            if let displayImage {
                if zoomScale > 1.0 {
                    GeometryReader { geometry in
                        let fitted = AVMakeRect(
                            aspectRatio: displayImage.size,
                            insideRect: CGRect(origin: .zero, size: geometry.size)
                        )
                        preview(displayImage)
                            .frame(width: fitted.width, height: fitted.height)
                            .scaleEffect(zoomScale)
                            .position(
                                x: geometry.size.width * 0.5 + (0.5 - focusPoint.x) * fitted.width * zoomScale + panOffset.width,
                                y: geometry.size.height * 0.5 + (0.5 - focusPoint.y) * fitted.height * zoomScale + panOffset.height
                            )
                    }
                    .clipped()
                } else {
                    preview(displayImage)
                }
            } else if failedURLPath == sourceKey {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(sourceVersion)#\(url.path)#\(maxEdge)#\(progressiveHighRes ? 1 : 0)") {
            let targetPath = sourceKey
            failedURLPath = nil
            defer {
                if !Task.isCancelled && displayImage == nil { failedURLPath = targetPath }
            }
            let isSamePhoto = loadedURLPath == targetPath

            if progressiveHighRes {
                // Fast check for full-res cache hit first -> zero flicker!
                if let hiHit = IngestThumbnailCache.shared.cachedImage(for: url, maxEdge: maxEdge, forceFullDecode: true, sourceVersion: sourceVersion) {
                    self.image = hiHit
                    self.loadedURLPath = targetPath
                    return
                }
                // Stage 1: instant crisp 1600px preview while full Retina decode runs
                if !isSamePhoto {
                    if let fastHit = IngestThumbnailCache.shared.cachedImage(for: url, maxEdge: 1600, forceFullDecode: false, sourceVersion: sourceVersion) {
                        self.image = fastHit
                        self.loadedURLPath = targetPath
                    } else if let fastLoaded = await IngestThumbnailCache.shared.loadImage(url: url, maxEdge: 1600, forceFullDecode: false, sourceVersion: sourceVersion, priority: .loupe),
                              !Task.isCancelled {
                        self.image = fastLoaded
                        self.loadedURLPath = targetPath
                    }
                }
                // Stage 2: crisp full-stream Retina 3200px–4800px decode (essential for RAW & focus zoom!)
                if let crisp = await IngestThumbnailCache.shared.loadImage(url: url, maxEdge: maxEdge, forceFullDecode: true, sourceVersion: sourceVersion, priority: .loupe),
                   !Task.isCancelled {
                    self.image = crisp
                    self.loadedURLPath = targetPath
                }
            } else {
                if let cached = IngestThumbnailCache.shared.cachedImage(for: url, maxEdge: maxEdge, forceFullDecode: false, sourceVersion: sourceVersion) {
                    self.image = cached
                    self.loadedURLPath = targetPath
                    return
                }
                let loaded = await IngestThumbnailCache.shared.loadImage(url: url, maxEdge: maxEdge, forceFullDecode: false, sourceVersion: sourceVersion)
                if !Task.isCancelled {
                    self.image = loaded
                    self.loadedURLPath = targetPath
                }
            }
        }
    }

    private var displayImage: NSImage? {
        let cache = IngestThumbnailCache.shared
        return cache.cachedImage(for: url, maxEdge: maxEdge, forceFullDecode: progressiveHighRes, sourceVersion: sourceVersion)
            ?? (loadedURLPath == sourceKey ? image : nil)
            ?? (progressiveHighRes ? cache.cachedImage(for: url, maxEdge: 1600, sourceVersion: sourceVersion) : nil)
    }

    private func preview(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .overlay {
                if showFocusOverlay {
                    if let triage { FocusAndSubjectOverlayView(triage: triage) }
                    if let cameraFocusPoint { CameraFocusMark(point: cameraFocusPoint) }
                }
            }
    }
}

/// Detected subjects and eyes get their own shapes. Only the camera gets a square.
private struct FocusAndSubjectOverlayView: View {
    let triage: QualityTriage

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let hasFocusIssue = triage.hasIssue(.outOfFocus) || triage.hasIssue(.motionBlur)

            ZStack(alignment: .topLeading) {
                // Subject / face bounding box (dashed frame)
                if let box = triage.subjectBoxNorm, box.count == 4 {
                    let rx = CGFloat(box[0]) * w
                    let ry = CGFloat(box[1]) * h
                    let rw = CGFloat(box[2]) * w
                    let rh = CGFloat(box[3]) * h
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(
                            .white,
                            style: StrokeStyle(lineWidth: 1.4, dash: hasFocusIssue ? [2, 2] : [6, 3])
                        )
                        .shadow(color: .black, radius: 1)
                        .frame(width: max(12, rw), height: max(12, rh))
                        .position(x: rx + rw * 0.5, y: ry + rh * 0.5)
                }

                if let eye = IngestPhotoMetadata.normalizedPoint(triage.eyePointNorm) {
                    let size: CGFloat = max(18, min(32, min(w, h) * 0.08))
                    Circle()
                        .strokeBorder(.white, lineWidth: 1.6)
                        .frame(width: size * 0.55, height: size * 0.55)
                        .shadow(color: .black.opacity(0.75), radius: 2)
                        .position(x: eye.x * w, y: eye.y * h)
                }

            }
            .allowsHitTesting(false)
        }
    }


}

/// Non-destructive SD card batch copy sheet with folder layouts, RAW+JPEG pairing, XMP sidecars & manifest.
struct BatchImportDestinationSheet: View {
    @Bindable var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    private var batch: BatchImportViewModel { vm.batchImport }
    private var lang: AppLanguage { vm.language }
    private var zh: Bool { lang == .zhCN }

    var body: some View {
        let matched = batch.itemsMatchingImportScope(batch.importScope)
        let totalBytes = matched.reduce(UInt64(0)) { $0 + $1.totalBytes }
        let fileCount = matched.reduce(0) { $0 + ($1.isRawJpegPair ? 2 : 1) }

        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label(zh ? "批量导入照片到本地" : "Batch Import Photos to Disk", systemImage: "square.and.arrow.down")
                        .font(.title3.weight(.semibold))
                    Text(zh ? "将副本加入「已导入照片」，来源文件留在原处。" : "Copies appear in Imported Photos. Originals stay in place.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(zh ? "关闭" : "Close", systemImage: "xmark") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            Form {
                Picker(zh ? "导入范围" : "Import Scope", selection: Bindable(batch).importScope) {
                    ForEach(ImportScope.allCases) { scope in
                        Text(scope.title(lang)).tag(scope)
                    }
                }

                Picker(zh ? "目录整理方式" : "Folder Organization", selection: Bindable(batch).importLayout) {
                    ForEach(ImportLayout.allCases) { layout in
                        Text(layout.title(lang)).tag(layout)
                    }
                }

                LabeledContent(zh ? "目标文件夹" : "Destination") {
                    HStack {
                        Text(batch.destinationURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(zh ? "更改…" : "Choose…", systemImage: "folder") {
                            batch.chooseDestinationFolderPanel()
                        }
                    }
                }

                Toggle(
                    zh ? "增量去重：跳过目标已存在的相同文件（SHA-256 校验）" : "Skip existing identical files (SHA-256 verified)",
                    isOn: Bindable(batch).skipExisting
                )
                Toggle(
                    zh ? "为已标旗/评星照片生成 .xmp 侧车文件（兼容 Lightroom / Capture One）" : "Write .xmp sidecars for flagged/rated photos",
                    isOn: Bindable(batch).writeXmpSidecars
                )
                Toggle(
                    zh ? "保存分组与选片清单（lumasway-cull.json）" : "Save grouping & culling manifest (lumasway-cull.json)",
                    isOn: Bindable(batch).writeCullManifest
                )
            }
            .formStyle(.grouped)

            // Live estimate summary
            HStack(spacing: 14) {
                Label(
                    zh
                        ? "预计导入 \(matched.count) 项（含配对共 \(fileCount) 个文件 · \(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file))）"
                        : "Planned: \(matched.count) items (\(fileCount) files · \(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)))",
                    systemImage: "doc.on.doc"
                )
                .font(.system(size: 12, weight: .medium))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

            HStack {
                Spacer()
                Button {
                    batch.runBatchImport(lang: lang)
                } label: {
                    Label(zh ? "导入 \(matched.count) 张" : "Import \(matched.count)", systemImage: "square.and.arrow.down")
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.borderedProminent)
                .disabled(matched.isEmpty)
            }
        }
        .padding(20)
    }
}
