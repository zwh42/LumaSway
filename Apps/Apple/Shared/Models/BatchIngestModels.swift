import CoreGraphics
import Foundation

public enum GroupingPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case burstSessions = "burst-sessions"
    case tight
    case balanced
    case broad
    case custom

    public var id: String { rawValue }

    public static var selectableCases: [GroupingPreset] { [.burstSessions, .tight, .balanced, .broad] }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.burstSessions, .zhCN): "每次连拍"
        case (.tight, .zhCN): "紧凑"
        case (.balanced, .zhCN): "均衡"
        case (.broad, .zhCN): "大段"
        case (.custom, .zhCN): "自定义"
        case (.burstSessions, .en): "Bursts"
        case (.tight, .en): "Tight"
        case (.balanced, .en): "Balanced"
        case (.broad, .en): "Broad"
        case (.custom, .en): "Custom"
        }
    }

    public func defaultOptions() -> GroupingOptions {
        switch self {
        case .burstSessions:
            GroupingOptions(
                preset: .burstSessions,
                maxTimeGapSecs: 4,
                burstTimeGapSecs: 1.2,
                similarityThreshold: 0.80,
                adaptiveTimeGap: true,
                detectBrackets: true,
                preserveShootingOrder: true,
                respectCameraBurstSequences: true
            )
        case .tight:
            GroupingOptions(
                preset: .tight,
                maxTimeGapSecs: 15,
                burstTimeGapSecs: 2,
                similarityThreshold: 0.76,
                adaptiveTimeGap: true,
                detectBrackets: true,
                preserveShootingOrder: true,
                respectCameraBurstSequences: true
            )
        case .balanced, .custom:
            GroupingOptions(
                preset: self,
                maxTimeGapSecs: 120,
                burstTimeGapSecs: 3,
                similarityThreshold: 0.64,
                adaptiveTimeGap: true,
                detectBrackets: true,
                preserveShootingOrder: true,
                respectCameraBurstSequences: false
            )
        case .broad:
            GroupingOptions(
                preset: .broad,
                maxTimeGapSecs: 600,
                burstTimeGapSecs: 5,
                similarityThreshold: 0.52,
                adaptiveTimeGap: false,
                detectBrackets: true,
                preserveShootingOrder: true,
                respectCameraBurstSequences: false
            )
        }
    }
}

public struct GroupingOptions: Codable, Equatable, Sendable {
    public var preset: GroupingPreset
    public var maxTimeGapSecs: Double
    public var burstTimeGapSecs: Double
    public var similarityThreshold: Float
    public var adaptiveTimeGap: Bool
    public var detectBrackets: Bool
    public var preserveShootingOrder: Bool
    public var respectCameraBurstSequences: Bool

    public init(
        preset: GroupingPreset = .balanced,
        maxTimeGapSecs: Double = 120,
        burstTimeGapSecs: Double = 3,
        similarityThreshold: Float = 0.64,
        adaptiveTimeGap: Bool = true,
        detectBrackets: Bool = true,
        preserveShootingOrder: Bool = true,
        respectCameraBurstSequences: Bool = false
    ) {
        self.preset = preset
        self.maxTimeGapSecs = maxTimeGapSecs
        self.burstTimeGapSecs = burstTimeGapSecs
        self.similarityThreshold = similarityThreshold
        self.adaptiveTimeGap = adaptiveTimeGap
        self.detectBrackets = detectBrackets
        self.preserveShootingOrder = preserveShootingOrder
        self.respectCameraBurstSequences = respectCameraBurstSequences
    }
}

public struct ScanOptions: Codable, Equatable, Sendable {
    public var recursive: Bool
    public var pairRawJpeg: Bool
    public var findDuplicates: Bool?
    public var metadataOnly: Bool
    public var grouping: GroupingOptions

    public init(
        recursive: Bool = true,
        pairRawJpeg: Bool = true,
        metadataOnly: Bool = false,
        findDuplicates: Bool = false,
        grouping: GroupingOptions = GroupingOptions()
    ) {
        self.recursive = recursive
        self.pairRawJpeg = pairRawJpeg
        self.findDuplicates = findDuplicates
        self.metadataOnly = metadataOnly
        self.grouping = grouping
    }
}

public struct VisualFingerprint: Codable, Equatable, Sendable {
    public struct Evidence: Codable, Equatable, Sendable {
        public let width, height: Int
        public let edges: String
        public let detail, noise: [UInt8]
    }
    public var evidence: Evidence? = nil
    public let phash: UInt64
    public let dhash: UInt64
    public let spatialLab: [Float]
    public let colorHist: [Float]
    public let sharpnessScore: Float
    public let exposureScore: Float
    public let technicalScore: Float
    public let meanLuma: Float
    public let highlightClipPct: Float
    public let shadowClipPct: Float
    public let aspectRatio: Float
    public let isPortrait: Bool
    public let fingerprintSource: String
    public let hasVisualFeatures: Bool
}

public enum CameraReleaseMode: String, Codable, Equatable, Sendable {
    case normal
    case continuous
    case exposureBracketing = "exposure-bracketing"
    case wbBracketing = "wb-bracketing"
    case droBracketing = "dro-bracketing"
    case other
}

public enum QualityIssueKind: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case outOfFocus = "out-of-focus"
    case motionBlur = "motion-blur"
    case unclearSubject = "unclear-subject"
    case exposureIssue = "exposure-issue"
    case possibleClosedEyes = "possible-closed-eyes"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .outOfFocus: "viewfinder.trianglebadge.exclamationmark"
        case .motionBlur: "aqi.medium"
        case .unclearSubject: "person.crop.circle.badge.questionmark"
        case .exposureIssue: "sun.max.trianglebadge.exclamationmark"
        case .possibleClosedEyes: "eye.slash"
        }
    }

    public func shortLabel(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.outOfFocus, .zhCN): "失焦"
        case (.motionBlur, .zhCN): "模糊"
        case (.unclearSubject, .zhCN): "主体不明"
        case (.exposureIssue, .zhCN): "曝光异常"
        case (.possibleClosedEyes, .zhCN): "疑似闭眼"
        case (.outOfFocus, .en): "Soft AF"
        case (.motionBlur, .en): "Blur"
        case (.unclearSubject, .en): "No Subject"
        case (.exposureIssue, .en): "Exposure"
        case (.possibleClosedEyes, .en): "Possible Closed Eyes"
        }
    }
}

public enum IssueSeverity: String, Codable, Equatable, Comparable, Sendable {
    case warning
    case critical

    public static func < (lhs: IssueSeverity, rhs: IssueSeverity) -> Bool {
        lhs == .warning && rhs == .critical
    }
}

public struct QualityIssue: Codable, Equatable, Hashable, Sendable {
    public let kind: QualityIssueKind
    public let severity: IssueSeverity
    public let confidence: Float
    public let reasonZh: String
    public let reasonEn: String
    public let source: String

    public init(
        kind: QualityIssueKind,
        severity: IssueSeverity,
        confidence: Float,
        reasonZh: String,
        reasonEn: String,
        source: String
    ) {
        self.kind = kind
        self.severity = severity
        self.confidence = confidence
        self.reasonZh = reasonZh
        self.reasonEn = reasonEn
        self.source = source
    }

    public func reason(_ lang: AppLanguage) -> String { lang == .zhCN ? reasonZh : reasonEn }
}

public struct FocusExposure: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable {
        case cameraAf = "camera-af"
        case saliency
    }

    public let source: Source
    public let highlightClipPct: Float
    public let shadowClipPct: Float
}

public struct EyeDetail: Codable, Equatable, Sendable {
    public let sharpness: Float
    public let openness: [Float]?
}

public struct QualityTriage: Codable, Equatable, Sendable {
    public var focusRoiSharpness: Float
    public var maxGridSharpness: Float
    public var medianGridSharpness: Float
    public var groupRelativeSharpness: Float?
    public var motionBlurScore: Float
    public var subjectClarityScore: Float
    public var subjectBoxNorm: [Float]?
    public var inspectPointNorm: [Float]?
    public var eyePointNorm: [Float]?
    public var eyeDetail: EyeDetail? = nil
    public var focusExposure: FocusExposure? = nil
    public var shallowDofProtected: Bool
    public var faceCount: UInt32?
    public var issues: [QualityIssue]
    public var maxSeverity: IssueSeverity?
    public var analysisSource: String

    public init(
        focusRoiSharpness: Float = 50,
        maxGridSharpness: Float = 50,
        medianGridSharpness: Float = 50,
        groupRelativeSharpness: Float? = nil,
        motionBlurScore: Float = 0,
        subjectClarityScore: Float = 50,
        subjectBoxNorm: [Float]? = nil,
        inspectPointNorm: [Float]? = nil,
        eyePointNorm: [Float]? = nil,
        shallowDofProtected: Bool = false,
        faceCount: UInt32? = nil,
        issues: [QualityIssue] = [],
        maxSeverity: IssueSeverity? = nil,
        analysisSource: String = "rust-core"
    ) {
        self.focusRoiSharpness = focusRoiSharpness
        self.maxGridSharpness = maxGridSharpness
        self.medianGridSharpness = medianGridSharpness
        self.groupRelativeSharpness = groupRelativeSharpness
        self.motionBlurScore = motionBlurScore
        self.subjectClarityScore = subjectClarityScore
        self.subjectBoxNorm = subjectBoxNorm
        self.inspectPointNorm = inspectPointNorm
        self.eyePointNorm = eyePointNorm
        self.shallowDofProtected = shallowDofProtected
        self.faceCount = faceCount
        self.issues = issues
        self.maxSeverity = maxSeverity
        self.analysisSource = analysisSource
    }

    public var hasIssues: Bool { !issues.isEmpty }
    public var isCritical: Bool { maxSeverity == .critical }
    public func hasIssue(_ kind: QualityIssueKind) -> Bool { issues.contains { $0.kind == kind } }

    public var hasBulkRejectIssue: Bool {
        issues.contains { $0.kind != .possibleClosedEyes && $0.source != "rust-core-focus-exposure" }
    }

    public var primaryIssue: QualityIssue? {
        issues.max { a, b in
            if a.severity != b.severity { return a.severity < b.severity }
            return a.confidence < b.confidence
        }
    }
}

public struct IngestPhotoMetadata: Codable, Equatable, Sendable {
    public let captureTimeIso: String?
    public let captureEpochMs: Int64?
    public let clockOffsetMs: Int64?
    public let timeSource: String
    public let cameraMake: String?
    public let cameraModel: String?
    public let lensModel: String?
    public let focalLengthMm: Float?
    public let fNumber: Float?
    public let exposureTime: String?
    public let exposureTimeSecs: Float?
    public let exposureBiasEv: Float?
    public let iso: UInt32?
    public let width: UInt32?
    public let height: UInt32?
    public let orientation: UInt16?
    public let releaseMode: CameraReleaseMode?
    public let burstSequenceNumber: UInt32?
    public let burstId: String?
    public let focusPointNorm: [Float]?
    public let makerNoteVendor: String?
    // Raw EXIF codes are shared by CLI, single-photo, and review imports.
    // Every addition is optional so existing review sessions still decode.
    public let meteringMode: Int?
    public let sonyMeteringMode: Int?
    public let exposureProgram: Int?
    public let exposureMode: Int?
    public let whiteBalance: Int?
    public let lightSource: Int?
    public let flash: Int?
    public let focalLength35mm: Int?
    public let colorSpace: Int?
    public let sceneCaptureType: Int?
    public let sensingMethod: Int?
    public let lensMake: String?
    public let offsetTime: String?
    public let focusMode: String?
    public let focusPointSource: String?
    public let subjectDistanceM: Float?
    public let digitalZoomRatio: Float?
    public let subjectPointNorm: [Float]?
    public let focusFrameSize: [Int]?
    public let subjectArea: [Int]?

    /// The engine already applied EXIF orientation. Never substitute a detected eye,
    /// a subject annotation, or the zoom target for the camera's recorded AF point.
    public var cameraFocusPoint: CGPoint? { Self.normalizedPoint(focusPointNorm) }

    static func normalizedPoint(_ values: [Float]?) -> CGPoint? {
        guard let values, values.count == 2, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return CGPoint(x: Double(values[0]), y: Double(values[1]))
    }

    public var shortTimeLabel: String {
        guard let iso = captureTimeIso, iso.count >= 19 else { return "--:--:--" }
        let start = iso.index(iso.startIndex, offsetBy: 11)
        let end = iso.index(iso.startIndex, offsetBy: 19)
        return String(iso[start..<end])
    }

    public var dateLabel: String {
        guard let iso = captureTimeIso, iso.count >= 10 else { return "" }
        return String(iso.prefix(10))
    }

    public var telemetrySummary: String {
        var parts: [String] = []
        if let f = focalLengthMm { parts.append(String(format: "%.0fmm", f)) }
        if let ap = fNumber { parts.append(String(format: "f/%.1f", ap)) }
        if let exp = exposureTime { parts.append(exp) }
        if let iso { parts.append("ISO \(iso)") }
        if let ev = exposureBiasEv, abs(ev) >= 0.05 {
            parts.append(String(format: "%+.1fEV", ev))
        }
        if let seq = burstSequenceNumber, seq > 0 {
            parts.append("Burst #\(seq)")
        }
        return parts.joined(separator: " · ")
    }
}

public struct IngestPhotoItem: Codable, Identifiable, Equatable, Sendable {
    public internal(set) var id: String
    public let primaryPath: String
    public let companionPath: String?
    public let displayName: String
    public let stem: String
    public let extensionName: String
    public let isRaw: Bool
    public let isRawJpegPair: Bool
    public let totalBytes: UInt64
    public let sequenceNumber: UInt64?
    public var metadata: IngestPhotoMetadata
    public var fingerprint: VisualFingerprint
    public var triage: QualityTriage

    enum CodingKeys: String, CodingKey {
        case id, primaryPath, companionPath, displayName, stem
        case extensionName = "extension"
        case isRaw, isRawJpegPair, totalBytes, sequenceNumber, metadata, fingerprint, triage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        primaryPath = try c.decode(String.self, forKey: .primaryPath)
        companionPath = try c.decodeIfPresent(String.self, forKey: .companionPath)
        displayName = try c.decode(String.self, forKey: .displayName)
        stem = try c.decode(String.self, forKey: .stem)
        extensionName = try c.decode(String.self, forKey: .extensionName)
        isRaw = try c.decode(Bool.self, forKey: .isRaw)
        isRawJpegPair = try c.decode(Bool.self, forKey: .isRawJpegPair)
        totalBytes = try c.decode(UInt64.self, forKey: .totalBytes)
        sequenceNumber = try c.decodeIfPresent(UInt64.self, forKey: .sequenceNumber)
        metadata = try c.decode(IngestPhotoMetadata.self, forKey: .metadata)
        fingerprint = try c.decode(VisualFingerprint.self, forKey: .fingerprint)
        triage = try c.decodeIfPresent(QualityTriage.self, forKey: .triage) ?? QualityTriage()
    }

    public var primaryURL: URL { URL(fileURLWithPath: primaryPath) }
    public var companionURL: URL? { companionPath.map { URL(fileURLWithPath: $0) } }

    /// Fastest URL for thumbnail/preview rendering (companion JPEG first when paired).
    public var previewURL: URL { companionURL ?? primaryURL }

    /// The eye is the inspection target when available. Camera AF stays available for the overlay.
    public var focusInspectPoint: CGPoint {
        for point in [triage.eyePointNorm, triage.inspectPointNorm, metadata.focusPointNorm] {
            if let normalized = IngestPhotoMetadata.normalizedPoint(point) { return normalized }
        }
        return CGPoint(x: 0.5, y: 0.5)
    }

    /// Best local focus score to display (focus ROI sharpness when analyzed, else global sharpness).
    public var effectiveSharpnessScore: Float {
        fingerprint.hasVisualFeatures ? triage.focusRoiSharpness : fingerprint.sharpnessScore
    }
}

public enum GroupKind: String, Codable, Sendable {
    case burst
    case bracket
    case similar
    case single

    public var symbolName: String {
        switch self {
        case .burst: "square.stack.3d.forward.dottedline"
        case .bracket: "camera.metering.multispot"
        case .similar: "rectangle.stack"
        case .single: "photo"
        }
    }

    public func shortBadge(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.burst, .zhCN): "连拍"
        case (.bracket, .zhCN): "包围曝光"
        case (.similar, .zhCN): "相似场景"
        case (.single, .zhCN): "单张"
        case (.burst, .en): "Burst"
        case (.bracket, .en): "Bracket"
        case (.similar, .en): "Scene"
        case (.single, .en): "Single"
        }
    }
}

public struct PhotoGroup: Codable, Identifiable, Equatable, Sendable {
    public internal(set) var id: String
    public let index: Int
    public let kind: GroupKind
    public let labelZh: String
    public let labelEn: String
    public let reasonZh: String
    public let reasonEn: String
    public internal(set) var itemIds: [String]
    public internal(set) var recommendedCoverId: String
    public let startTimeIso: String?
    public let endTimeIso: String?
    public let durationSecs: Double
    public let avgSimilarity: Float
    public let cameraSummary: String?
    public let burstSource: String?
    public let approxFps: Float?

    public func label(_ lang: AppLanguage) -> String { lang == .zhCN ? labelZh : labelEn }
    public func reason(_ lang: AppLanguage) -> String { lang == .zhCN ? reasonZh : reasonEn }

    public func burstSourceBadge(_ lang: AppLanguage) -> String? {
        guard let burstSource else { return nil }
        if burstSource.contains("sony") {
            return lang == .zhCN ? "Sony 连拍序列" : "Sony Sequence"
        }
        if burstSource.contains("sequence") || burstSource == "burst-id" {
            return lang == .zhCN ? "相机连拍序列" : "Camera Sequence"
        }
        return nil
    }

    public var timeRangeLabel: String {
        let s = startTimeIso.flatMap { $0.count >= 19 ? String($0.dropFirst(11).prefix(8)) : nil }
        let e = endTimeIso.flatMap { $0.count >= 19 ? String($0.dropFirst(11).prefix(8)) : nil }
        switch (s, e) {
        case (let a?, let b?) where a != b: return "\(a) – \(b)"
        case (let a?, _): return a
        default: return ""
        }
    }
}

public struct IngestSummary: Codable, Equatable, Sendable {
    public let totalFilesFound: Int
    public let totalItems: Int
    public let rawJpegPairs: Int
    public let rawItems: Int
    public let rasterItems: Int
    public let visualFingerprintedItems: Int
    public let metadataOnlyItems: Int
    public let totalBytes: UInt64
    public let groupCount: Int
    public let burstGroupCount: Int
    public let bracketGroupCount: Int
    public let similarGroupCount: Int
    public let singleGroupCount: Int
    public let hasDcimStructure: Bool
    public let cameraBurstItems: Int
    public let flaggedIssueItems: Int
    public let outOfFocusItems: Int
    public let motionBlurItems: Int
    public let unclearSubjectItems: Int

    public init(
        totalFilesFound: Int,
        totalItems: Int,
        rawJpegPairs: Int,
        rawItems: Int,
        rasterItems: Int,
        visualFingerprintedItems: Int,
        metadataOnlyItems: Int,
        totalBytes: UInt64,
        groupCount: Int,
        burstGroupCount: Int,
        bracketGroupCount: Int,
        similarGroupCount: Int,
        singleGroupCount: Int,
        hasDcimStructure: Bool,
        cameraBurstItems: Int = 0,
        flaggedIssueItems: Int = 0,
        outOfFocusItems: Int = 0,
        motionBlurItems: Int = 0,
        unclearSubjectItems: Int = 0
    ) {
        self.totalFilesFound = totalFilesFound
        self.totalItems = totalItems
        self.rawJpegPairs = rawJpegPairs
        self.rawItems = rawItems
        self.rasterItems = rasterItems
        self.visualFingerprintedItems = visualFingerprintedItems
        self.metadataOnlyItems = metadataOnlyItems
        self.totalBytes = totalBytes
        self.groupCount = groupCount
        self.burstGroupCount = burstGroupCount
        self.bracketGroupCount = bracketGroupCount
        self.similarGroupCount = similarGroupCount
        self.singleGroupCount = singleGroupCount
        self.hasDcimStructure = hasDcimStructure
        self.cameraBurstItems = cameraBurstItems
        self.flaggedIssueItems = flaggedIssueItems
        self.outOfFocusItems = outOfFocusItems
        self.motionBlurItems = motionBlurItems
        self.unclearSubjectItems = unclearSubjectItems
    }
}

public struct DuplicateCheck: Codable, Equatable, Sendable {
    public struct Component: Codable, Equatable, Sendable {
        public let itemId: String
        public let companion: Bool
    }
    public var sets: [[Component]]
    public var unreadable: [Component]

    mutating func remove(_ ids: Set<String>) {
        sets = sets.map { $0.filter { !ids.contains($0.itemId) } }.filter { $0.count > 1 }
        unreadable.removeAll { ids.contains($0.itemId) }
    }
}

public struct IngestCatalog: Codable, Equatable, Sendable {
    public let schemaVersion: String
    public let sourceDir: String
    public let grouping: GroupingOptions
    public let summary: IngestSummary
    public var items: [IngestPhotoItem]
    public var duplicateCheck: DuplicateCheck?
    public var groups: [PhotoGroup]
    public let elapsedMs: UInt64
}

public enum CullFlag: String, Codable, Sendable {
    case unflagged
    case picked
    case rejected

    func reviewTitle(_ language: AppLanguage) -> String {
        switch (self, language) {
        case (.picked, .zhCN): "保留"
        case (.rejected, .zhCN): "跳过"
        case (.unflagged, .zhCN): "待定"
        case (.picked, .en): "Keep"
        case (.rejected, .en): "Skip"
        case (.unflagged, .en): "Pending"
        }
    }

    var reviewSymbol: String {
        switch self {
        case .picked: "checkmark.circle"
        case .rejected: "forward.end.circle"
        case .unflagged: "clock"
        }
    }
}

public enum ColorLabel: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case none
    case red
    case yellow
    case green
    case blue
    case purple

    public var id: String { rawValue }

    public static var taggedCases: [ColorLabel] { [.red, .yellow, .green, .blue, .purple] }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.none, .zhCN): "无颜色"
        case (.red, .zhCN): "红色"
        case (.yellow, .zhCN): "黄色"
        case (.green, .zhCN): "绿色"
        case (.blue, .zhCN): "蓝色"
        case (.purple, .zhCN): "紫色"
        case (.none, .en): "None"
        case (.red, .en): "Red"
        case (.yellow, .en): "Yellow"
        case (.green, .en): "Green"
        case (.blue, .en): "Blue"
        case (.purple, .en): "Purple"
        }
    }
}

public struct CullDecision: Codable, Equatable, Sendable {
    public var itemId: String
    public var flag: CullFlag
    public var rating: UInt8
    public var colorLabel: ColorLabel

    public init(
        itemId: String,
        flag: CullFlag = .unflagged,
        rating: UInt8 = 0,
        colorLabel: ColorLabel = .none
    ) {
        self.itemId = itemId
        self.flag = flag
        self.rating = rating
        self.colorLabel = colorLabel
    }
}

public enum ImportLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case byDateAndGroup = "by-date-and-group"
    case byGroup = "by-group"
    case byDate = "by-date"
    case flat

    public var id: String { rawValue }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.byDateAndGroup, .zhCN): "按日期与分组 (YYYY-MM-DD/Group-001)"
        case (.byGroup, .zhCN): "按分组子目录 (Group-001)"
        case (.byDate, .zhCN): "按拍摄日期 (YYYY-MM-DD)"
        case (.flat, .zhCN): "全部平铺到目标目录"
        case (.byDateAndGroup, .en): "By Date & Group (YYYY-MM-DD/Group-001)"
        case (.byGroup, .en): "By Group Folder (Group-001)"
        case (.byDate, .en): "By Capture Date (YYYY-MM-DD)"
        case (.flat, .en): "Flat into Destination"
        }
    }
}

public enum ImportScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case pickedOnly = "picked-only"
    case unrejected = "unrejected"
    case all

    public var id: String { rawValue }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.pickedOnly, .zhCN): "仅导入保留照片"
        case (.unrejected, .zhCN): "导入保留和待定照片"
        case (.all, .zhCN): "导入全部扫描照片"
        case (.pickedOnly, .en): "Kept Photos Only"
        case (.unrejected, .en): "Kept and Pending Photos"
        case (.all, .en): "All Scanned Photos"
        }
    }
}

public struct BatchCopyRequest: Codable, Sendable {
    public let destinationDir: String
    public let layout: ImportLayout
    public let scope: ImportScope
    public let skipExisting: Bool
    public let writeXmpSidecars: Bool
    public let writeCullManifest: Bool
    public let referenceOnly: Bool
    public let dryRun: Bool
    public let catalog: IngestCatalog
    public let decisions: [CullDecision]

    public init(
        destinationDir: String,
        layout: ImportLayout,
        scope: ImportScope,
        skipExisting: Bool,
        writeXmpSidecars: Bool,
        writeCullManifest: Bool,
        referenceOnly: Bool = false,
        dryRun: Bool = false,
        catalog: IngestCatalog,
        decisions: [CullDecision]
    ) {
        self.destinationDir = destinationDir
        self.layout = layout
        self.scope = scope
        self.skipExisting = skipExisting
        self.writeXmpSidecars = writeXmpSidecars
        self.writeCullManifest = writeCullManifest
        self.referenceOnly = referenceOnly
        self.dryRun = dryRun
        self.catalog = catalog
        self.decisions = decisions
    }
}

public struct CopiedItemRecord: Codable, Equatable, Sendable {
    public let itemId: String
    public let groupId: String
    public let sourcePrimary: String
    public let destPrimary: String
    public let sourceCompanion: String?
    public let destCompanion: String?
    public let xmpPath: String?
    public let status: String
    public let bytesCopied: UInt64
}

public struct BatchCopyReport: Codable, Equatable, Sendable {
    public let destinationDir: String
    public let dryRun: Bool
    public let selectedItems: Int
    public let copiedFiles: Int
    public let skippedExistingFiles: Int
    public let failedFiles: Int
    public let xmpWritten: Int
    public let totalBytesCopied: UInt64
    public let manifestPath: String?
    public let records: [CopiedItemRecord]
    public let errors: [String]
}

public struct RemovableMediaVolume: Identifiable, Equatable, Sendable {
    public let id: String
    public let volumeURL: URL
    public let scanURL: URL
    public let name: String
    public let hasDCIM: Bool
    public let isRemovable: Bool
    public let totalCapacityBytes: Int64?
    public let availableCapacityBytes: Int64?

    public var capacitySummary: String {
        guard let total = totalCapacityBytes, total > 0 else { return "" }
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        if let avail = availableCapacityBytes {
            let used = max(0, total - avail)
            return "\(fmt.string(fromByteCount: used)) / \(fmt.string(fromByteCount: total))"
        }
        return fmt.string(fromByteCount: total)
    }
}

public enum CullViewMode: String, CaseIterable, Identifiable, Sendable {
    case grid
    case loupe
    case compare

    public var id: String { rawValue }
}

public enum CullFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case picked
    case unflagged
    case rejected
    case rated

    public var id: String { rawValue }
}

public enum SmartPhotoFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case people
    case detectedEyes = "detected-eyes"
    case largeFiles = "large-files"
    case duplicatesAndSimilar = "duplicates-similar"
    case rawOnly = "raw-only"

    public var id: String { rawValue }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.all, .zhCN): "全部照片"
        case (.people, .zhCN): "检测到人脸"
        case (.detectedEyes, .zhCN): "检测到眼部"
        case (.largeFiles, .zhCN): "大文件 (≥20MB)"
        case (.duplicatesAndSimilar, .zhCN): "连拍/相似重复"
        case (.rawOnly, .zhCN): "仅看 RAW"
        case (.all, .en): "All Photos"
        case (.people, .en): "Detected Faces"
        case (.detectedEyes, .en): "Detected Eyes"
        case (.largeFiles, .en): "Large (≥20MB)"
        case (.duplicatesAndSimilar, .en): "Bursts / Similar"
        case (.rawOnly, .en): "RAW Only"
        }
    }

    public var symbolName: String {
        switch self {
        case .all: "photo.on.rectangle"
        case .people: "person.2"
        case .detectedEyes: "eye"
        case .largeFiles: "internaldrive"
        case .duplicatesAndSimilar: "square.on.square"
        case .rawOnly: "camera.aperture"
        }
    }
}

public enum CullSortOrder: String, CaseIterable, Identifiable, Sendable {
    case captureTime = "capture-time"
    case fileSizeDesc = "file-size-desc"
    case sharpnessDesc = "sharpness-desc"

    public var id: String { rawValue }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.captureTime, .zhCN): "拍摄顺序"
        case (.fileSizeDesc, .zhCN): "文件大小"
        case (.sharpnessDesc, .zhCN): "对焦锐度"
        case (.captureTime, .en): "Capture Time"
        case (.fileSizeDesc, .en): "File Size"
        case (.sharpnessDesc, .en): "Sharpness"
        }
    }
}

public enum TriageFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case issuesOnly = "issues-only"
    case outOfFocus = "out-of-focus"
    case motionBlur = "motion-blur"
    case unclearSubject = "unclear-subject"
    case exposureIssue = "exposure-issue"
    case possibleClosedEyes = "possible-closed-eyes"
    case passedOnly = "passed-only"

    public var id: String { rawValue }

    public func matches(_ triage: QualityTriage) -> Bool {
        switch self {
        case .all: true
        case .issuesOnly: triage.hasIssues
        case .outOfFocus: triage.hasIssue(.outOfFocus)
        case .motionBlur: triage.hasIssue(.motionBlur)
        case .unclearSubject: triage.hasIssue(.unclearSubject)
        case .exposureIssue: triage.hasIssue(.exposureIssue)
        case .possibleClosedEyes: triage.hasIssue(.possibleClosedEyes)
        case .passedOnly: !triage.hasIssues
        }
    }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.all, .zhCN): "全部状态"
        case (.issuesOnly, .zhCN): "仅看异常片"
        case (.outOfFocus, .zhCN): "疑似失焦"
        case (.motionBlur, .zhCN): "模糊/抖动"
        case (.unclearSubject, .zhCN): "主体不明"
        case (.exposureIssue, .zhCN): "曝光异常"
        case (.possibleClosedEyes, .zhCN): "疑似闭眼"
        case (.passedOnly, .zhCN): "初筛通过"
        case (.all, .en): "All Quality"
        case (.issuesOnly, .en): "Issues Only"
        case (.outOfFocus, .en): "Out of Focus"
        case (.motionBlur, .en): "Motion Blur"
        case (.unclearSubject, .en): "Unclear Subject"
        case (.exposureIssue, .en): "Exposure Issues"
        case (.possibleClosedEyes, .en): "Possible Closed Eyes"
        case (.passedOnly, .en): "Passed Triage"
        }
    }
}

public enum GroupKindFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case burst
    case bracket
    case similar
    case single

    public var id: String { rawValue }

    public func matches(_ kind: GroupKind) -> Bool {
        switch self {
        case .all: true
        case .burst: kind == .burst
        case .bracket: kind == .bracket
        case .similar: kind == .similar
        case .single: kind == .single
        }
    }

    public func title(_ lang: AppLanguage) -> String {
        switch (self, lang) {
        case (.all, .zhCN): "全部分组"
        case (.burst, .zhCN): "仅看连拍"
        case (.bracket, .zhCN): "仅看包围曝光"
        case (.similar, .zhCN): "仅看相似场景"
        case (.single, .zhCN): "仅看独立单张"
        case (.all, .en): "All Groups"
        case (.burst, .en): "Bursts Only"
        case (.bracket, .en): "Brackets Only"
        case (.similar, .en): "Similar Scenes"
        case (.single, .en): "Singles Only"
        }
    }
}
