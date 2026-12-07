import Foundation

/// Centralized bilingual (Simplified Chinese / English) strings for the macOS app.
public struct AppStrings: Sendable {
    public let lang: AppLanguage

    public init(_ lang: AppLanguage) {
        self.lang = lang
    }

    private func t(_ zh: String, _ en: String) -> String {
        lang == .zhCN ? zh : en
    }

    public var appTitle: String { t("弄影 · LumaSway", "LumaSway · 弄影") }
    public var openPhoto: String { t("打开照片", "Open Photo") }
    public var openProject: String { t("打开项目", "Open Project") }
    public var loadDemo: String { t("载入示例图体验", "Try Built-in Demo") }
    public var undo: String { t("撤销", "Undo") }
    public var redo: String { t("重做", "Redo") }
    public var agentPanelToggle: String { t("AI 调色师", "AI Studio") }
    public var basicMode: String { t("基础", "Basic") }
    public var proMode: String { t("专业", "Pro") }
    public var presetsMode: String { t("预设", "Presets") }
    public var analysisMode: String { t("分析", "Scopes") }
    public var compareSplit: String { t("前后对比", "Compare") }
    public var holdOriginal: String { t("原片", "Original") }
    public var edited: String { t("成片", "Edited") }
    public var aiSettings: String { t("模型与密钥", "AI Settings") }
    public var exportPhoto: String { t("导出", "Export") }
    public var aboutLicenses: String { t("许可与致谢", "Licenses") }

    // Empty state
    public var welcomeHeadline: String { t("光影随心，原片无损", "Quiet darkroom. Precision control.") }
    public var welcomeSubtitle: String {
        t(
            "拖入一张照片（JPEG、PNG、TIFF、WebP）或 .photoproj 项目开始修图。左侧与 AI 调色师对话，右侧在基础、专业与 16 套胶片/电影预设之间自由切换。",
            "Drop a photo or .photoproj bundle to start. Converse with the AI Colorist on the left, or fine-tune with 58 pro controls and 16 film/cinema presets on the right."
        )
    }

    // Dedicated Agent Studio
    public var agentStudioTitle: String { t("AI 调色师工作台", "AI Colorist Studio") }
    public var agentEmptyTitle: String { t("告诉我你想要的画面氛围", "Describe the mood you envision") }
    public var agentEmptySubtitle: String {
        t(
            "支持中文或英文自然语言，也可以直接点选下方风格灵感。每次执行都会完整说明意图理解、参考的调色知识库来源，以及每一项动作的原因。",
            "Write in English or Chinese, or pick a curated look below. Every proposal explains how your intent was understood, cites grading sources, and justifies each action."
        )
    }
    public var intentHeader: String { t("意图理解与画面判断", "Intent & Photo Diagnosis") }
    public var sourcesHeader: String { t("参考调色知识库", "Style Knowledge Sources") }
    public var actionsHeader: String { t("拟执行动作与原因", "Planned Actions & Why") }
    public var aiPromptPlaceholder: String { t("描述想要的风格或问题，例如：调成王家卫港风霓虹，或保住天空层次让肤色通透…", "Describe a style or fix, e.g. Kodak Portra 400 look, or recover sky highlights…") }
    public var aiSendPreviewToggle: String { t("发送 1024px 去隐私图", "Send 1024px scrubbed preview") }
    public var aiGenerate: String { t("生成方案", "Propose") }
    public var strengthLabel: String { t("方案强度", "Strength") }
    public var applyChanges: String { t("应用所选动作", "Apply Selected") }
    public var discardChanges: String { t("放弃", "Discard") }
    public var appliedBadge: String { t("已应用", "Applied") }
    public var discardedBadge: String { t("已放弃", "Discarded") }
    public var clearThread: String { t("清空对话", "Clear") }
    public var askAgentToAdapt: String { t("让 AI 按此图微调", "Adapt with AI") }
    public var previewStyle: String { t("预览套用", "Preview") }

    public var aiQuickChips: [String] {
        lang == .zhCN
            ? ["王家卫港风复古霓虹", "柯达 Portra 400 暖胶片", "黑金赛博城市夜景", "日系空气感滨田英明风", "好莱坞青橙电影感", "保住天空层次，画面冷一点"]
            : ["Kodak Portra 400 warm film", "CineStill 800T tungsten night", "Cinematic Teal & Orange", "Japanese Airy Daylight", "Morandi muted minimal", "Recover sky & cool shadows"]
    }

    // Basic panel
    public var diagnosisTitle: String { t("智能画面诊断", "Smart Diagnosis") }
    public var diagnosisHealthy: String { t("曝光与色彩基础均衡，可以直接挑选风格预设或让左侧 AI 调色师出谋划策。", "Exposure and color look balanced. Try a curated style or ask the AI Studio.") }
    public var oneClickAutoFix: String { t("一键智能优化", "Auto Enhance") }
    public var basicSlidersTitle: String { t("基础核心微调", "Essential Adjustments") }
    public var resetControlHint: String { t("双击标签复原", "Double-click label to reset") }
    public var resetAll: String { t("全部重置", "Reset All") }

    // Pro panel
    public var histogramTitle: String { t("RGB 与亮度直方图", "RGB & Luma Histogram") }
    public var shadowClip: String { t("暗部", "Shd") }
    public var highlightClip: String { t("高光", "Hi") }
    public var sectionLight: String { t("光影与通透 · Light", "Light & Presence") }
    public var sectionColor: String { t("白平衡与色彩 · Color", "White Balance & Color") }
    public var sectionHsl: String { t("HSL 八色混色器 · Color Mixer", "HSL Color Mixer") }
    public var sectionGrading: String { t("三向色彩分级 · Color Grading", "Color Grading") }
    public var sectionCurve: String { t("四通道曲线 · Tone Curves", "Tone Curves (RGB)") }
    public var sectionEffects: String { t("胶片质感与暗角 · Effects", "Film & Effects") }
    public var sectionDetailLut: String { t("细节与 3D LUT", "Detail & 3D LUT") }
    public var sectionGeometry: String { t("几何与构图 · Geometry", "Geometry & Crop") }
    public var sectionHistory: String { t("修订历史", "Revision History") }
    public var importLut: String { t("导入 .cube", "Import .cube") }
    public var noLutSelected: String { t("无 LUT", "None") }
    public var lutStrength: String { t("LUT 强度", "LUT Strength") }
    public var resetCurve: String { t("重置此通道", "Reset Channel") }
    public var curveHint: String { t("点击添加控制点，拖动塑形", "Click to add point, drag to shape") }
    public var rotateLeft: String { t("左转 90°", "Rotate L") }
    public var rotateRight: String { t("右转 90°", "Rotate R") }
    public var flipH: String { t("水平翻转", "Flip H") }
    public var flipV: String { t("垂直翻转", "Flip V") }
    public var cropOriginal: String { t("原比例", "Orig") }

    // Presets categories
    public func categoryLabel(_ cat: String) -> String {
        switch (cat, lang) {
        case ("all", .zhCN): "全部"
        case ("film", .zhCN): "胶片"
        case ("cinematic", .zhCN): "电影"
        case ("japanese", .zhCN): "日系人像"
        case ("landscape", .zhCN): "风光夜景"
        case ("monochrome", .zhCN): "黑白"
        case ("all", .en): "All"
        case ("film", .en): "Film"
        case ("cinematic", .en): "Cinema"
        case ("japanese", .en): "Portrait"
        case ("landscape", .en): "Landscape"
        case ("monochrome", .en): "Mono"
        default: cat
        }
    }

    // Settings & Export
    public var providerLabel: String { t("AI 服务商与订阅", "AI Provider / Subscription") }
    public var modelLabel: String { t("模型 ID", "Model ID") }
    public var baseUrlLabel: String { t("自定义端点（可选）", "Base URL Override (optional)") }
    public var apiKeyLabel: String { t("API / Coding Plan 密钥（存于钥匙串）", "API / Coding Plan Key (Keychain)") }
    public var signInWithBrowser: String { t("网页浏览器登录", "Sign in with Browser") }
    public var signInWithDeviceCode: String { t("获取网页设备登录码", "Sign in with Device Code") }
    public var signingInStatus: String { t("正在等待浏览器授权…", "Waiting for browser authorization…") }
    public var signOutProvider: String { t("退出登录", "Sign Out") }
    public var testConnection: String { t("测试连接", "Test Connection") }
    public var syncModels: String { t("拉取模型列表", "Sync Models") }
    public var detectLocalRuntimes: String { t("检测本机 Ollama / LM Studio", "Detect Local Runtimes") }
    public var requestPathPreview: String { t("实际请求路径", "Request path") }
    public var baseUrlHashTip: String { t("提示：末尾加 `#` 可禁用自动补全路径", "Tip: append `#` to use the URL verbatim") }
    public var copyCode: String { t("复制授权码", "Copy Code") }
    public var openVerificationPage: String { t("打开授权网页", "Open Verification Page") }
    public var signedInBadge: String { t("已登录", "Signed In") }
    public var notSignedInBadge: String { t("未登录", "Not Signed In") }
    public var policyAdvisoriesTitle: String { t("厂商订阅政策与 MCP 建议", "Subscription Policies & MCP Advice") }
    public func providerCategoryLabel(_ category: String?) -> String {
        switch (category, lang) {
        case ("webSubscriptionOAuth", .zhCN): "网页订阅登录"
        case ("codingPlan", .zhCN): "Coding Plan 套餐"
        case ("openPlatformApi", .zhCN): "开放平台 API"
        case ("local", .zhCN): "本机离线"
        case ("offline", .zhCN): "离线顾问"
        case ("webSubscriptionOAuth", .en): "Web OAuth"
        case ("codingPlan", .en): "Coding Plan"
        case ("openPlatformApi", .en): "Open API"
        case ("local", .en): "Local"
        case ("offline", .en): "Offline"
        default: category ?? ""
        }
    }
    public var privacyNotice: String {
        t(
            "手动修图与离线风格顾问 100% 离线零外发。使用外部 AI 或网页订阅登录时默认仅发直方图摘要；开启发图后仅发送剥离 EXIF/GPS/路径的 1024px 缩略图。密钥与 OAuth 会话仅存于本机钥匙串与 0600 权限凭据文件。",
            "Manual grading and Offline Style Advisor make zero network requests. External AI and subscription sign-ins send histogram summaries by default; preview mode sends only an EXIF/GPS-stripped 1024px thumbnail. Keys and OAuth sessions stay local."
        )
    }
    public var exportFormat: String { t("导出格式", "Format") }
    public var exportColorSpace: String { t("色彩空间", "Color Space") }
    public var exportQuality: String { t("JPEG 质量", "JPEG Quality") }
    public var exportMaxEdge: String { t("限制长边像素（0 为原尺寸）", "Max Long Edge px (0 = full)") }
    public var saveAs: String { t("选择位置并导出", "Choose Location & Export") }
    public var close: String { t("关闭", "Close") }
    public var done: String { t("完成", "Done") }

    // Analysis & Scopes panel
    public var analysisCurrent: String { t("当前图", "Current") }
    public var analysisReference: String { t("参考图", "Reference") }
    public var analysisCompare: String { t("双图对比", "Compare") }
    public var pickReference: String { t("选择参考图…", "Pick Reference…") }
    public var clearReference: String { t("清除参考", "Clear") }
    public var refreshAnalysis: String { t("刷新", "Refresh") }
    public var tonalCardTitle: String { t("影调与 11 分区曝光", "Tonal Key & 11 Zones") }
    public var paletteCardTitle: String { t("OKLab 主色卡与点睛色", "OKLab Palette & Accents") }
    public var hueWheelCardTitle: String { t("色环与色相关系", "Hue Wheel & Harmony") }
    public var zoneBiasCardTitle: String { t("分区 Lab 色彩倾向", "Zone Lab Color Bias") }
    public var radarCardTitle: String { t("六维色彩雷达", "6D Aesthetic Radar") }
    public var scopesCardTitle: String { t("广播级示波器", "Broadcast Scopes") }
    public var skinCardTitle: String { t("人像肤色诊断", "Portrait Skin Tone") }
    public var structureCardTitle: String { t("构图方向与地平线", "Composition & Horizon") }
    public var diffCardTitle: String { t("双图定量差异", "Reference Delta") }
    public var matchReferenceWithAi: String { t("让 AI 参考此图调色", "Match Reference with AI") }
    public var applyHorizonStraighten: String { t("按检测角度拉直", "Straighten Horizon") }
    public var scopeWaveform: String { t("亮度波形", "Waveform") }
    public var scopeParade: String { t("RGB 分量", "RGB Parade") }
    public var scopeVectorscope: String { t("矢量示波器", "Vectorscope") }
    public var noReferenceHint: String {
        t("点上方「选择参考图…」加载磁盘照片，可查看参考图全套图表并与当前成片定量对比。", "Click Pick Reference to analyze any local photo and compare tone, Lab casts, and radar against your edit.")
    }
}
