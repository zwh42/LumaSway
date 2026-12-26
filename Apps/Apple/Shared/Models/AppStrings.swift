import Foundation

/// Shared bilingual strings for macOS and iOS.
public struct AppStrings: Sendable {
    public let lang: AppLanguage

    public init(_ lang: AppLanguage) {
        self.lang = lang
    }

    private func t(_ zh: String, _ en: String) -> String {
        lang == .zhCN ? zh : en
    }

    public var appearance: String { t("外观", "Appearance") }
    public var appTitle: String { t("弄影 · LumaSway", "LumaSway · 弄影") }
    public var openPhoto: String { t("打开照片", "Open Photo") }
    public var openProject: String { t("打开项目", "Open Project") }
    public var batchImport: String { t("存储卡与文件夹导入", "Card & Folder Import") }
    var reviewDiagnostics: String { t("对焦点与 RGB 直方图", "Focus & RGB Histogram") }
    public var reviewPhotos: String { t("选片", "Review") }
    public var pickedPhotos: String { t("已选照片", "Picks") }
    public var pickPhoto: String { t("加入已选", "Add to Picks") }
    public var unpickPhoto: String { t("移出已选", "Remove from Picks") }
    public var importPhotos: String { t("导入照片…", "Import Photos…") }
    public var addToLibrary: String { t("加入图库", "Add to Library") }
    public var photoLibrary: String { t("照片图库", "Photo Library") }
    public var importedPhotos: String { t("已导入照片", "Imported Photos") }
    public var viewImports: String { t("查看已导入照片", "View Imported Photos") }
    public var enterDarkroom: String { t("进入暗房", "Enter Darkroom") }
    public var batchImportFromCard: String { t("从 SD 卡批量导入", "Import from SD Card") }
    public var backToDarkroom: String { t("返回暗房", "Back to Darkroom") }
    public var backToHome: String { t("返回图库", "Back to Library") }
    public var loadDemo: String { t("打开示例照片", "Open Sample Photo") }
    public var undo: String { t("撤销", "Undo") }
    public var redo: String { t("重做", "Redo") }
    #if os(macOS) && LUMASWAY_LOCAL_ADVISOR_ONLY
    public var agentPanelToggle: String { agentStudioTitle }
    public var privacyPolicy: String { t("隐私政策", "Privacy Policy") }
    public var thirdPartyNotices: String { t("第三方声明", "Third-Party Notices") }
    #else
    public var agentPanelToggle: String { t("AI 调色师", "AI Studio") }
    #endif
    public var basicMode: String { t("基础", "Basic") }
    public var proMode: String { t("专业", "Pro") }
    public var presetsMode: String { t("预设", "Presets") }
    public var analysisMode: String { t("分析", "Scopes") }
    public var compareSplit: String { t("前后对比", "Compare") }
    public var holdOriginal: String { t("原片", "Original") }
    public var edited: String { t("成片", "Edited") }
    public var aiSettings: String { t("接入 AI 模型", "Connect AI Model") }
    public var exportPhoto: String { t("导出", "Export") }
    public var aboutLicenses: String { t("许可与致谢", "Licenses") }

    // Empty state
    public var welcomeHeadline: String { t("光影随心，原片无损", "Quiet darkroom. Precision control.") }
    public var darkroomTitle: String { t("照片暗房", "Photo Darkroom") }
    public var demoTitle: String { t("雨后街角", "After the Rain") }
    public var welcomeSubtitle: String {
        t("拖入照片开始调色，或打开 .photoproj 项目继续编辑。", "Drop a photo to start editing, or open a .photoproj project to pick up where you left off.")
    }

    // Dedicated Agent Studio
    #if os(macOS) && LUMASWAY_LOCAL_ADVISOR_ONLY
    public var agentStudioTitle: String { t("照片顾问", "Photo Advisor") }
    public var aiPromptPlaceholder: String { t("例如，稍微提亮，保留天空层次", "Try brightening the photo while protecting the sky") }
    public var askAgentToAdapt: String { t("让照片顾问微调", "Adapt with Photo Advisor") }
    public var aiQuickChips: [String] {
        lang == .zhCN
            ? ["高反差黑白", "暖色胶片", "低饱和柔和色调", "保住天空层次，画面冷一点"]
            : ["High-contrast black and white", "Warm film", "Soft, muted colors", "Protect the sky and cool the scene"]
    }
    public var diagnosisHealthy: String { t("曝光与色彩均衡。可以试试预设，或打开照片顾问。", "Exposure and color look balanced. Try a preset or open Photo Advisor.") }
    #else
    public var agentStudioTitle: String { t("AI 调色师", "AI Colorist") }
    #endif
    public var agentEmptyTitle: String { t("修光影，留真景。", "Refine the light. Keep the moment.") }
    var photoEditsOnly: String {
        t("弄影只修原片，不支持 AI 生图。试试「提亮阴影，保留天空层次」。",
          "LumaSway edits existing photos only. AI image generation is unavailable. Try “Lift shadows and preserve sky detail.”")
    }
    public var agentEmptySubtitle: String {
        t(
            "AI 只提修图建议，不生成图片。选择风格或描述想调整的地方，在本机预览效果。",
            "AI suggests edits only. No AI image generation. Choose a look or describe an edit to preview it locally."
        )
    }
    public var intentHeader: String { t("意图理解与画面判断", "Intent & Photo Diagnosis") }
    public var sourcesHeader: String { t("参考调色知识库", "Style Knowledge Sources") }
    public var actionsHeader: String { t("拟执行动作与原因", "Planned Actions & Why") }
    #if !(os(macOS) && LUMASWAY_LOCAL_ADVISOR_ONLY)
    public var aiPromptPlaceholder: String {
        t("例如，提亮逆光下的脸，保留发丝边缘的亮光", "Try lifting shadows on a backlit face while keeping the rim light.")
    }
    #endif
    public var aiSendPreviewToggle: String { t("附上本次预览图（去除 EXIF）", "Send 1024px scrubbed preview") }
    public var aiGenerate: String { t("生成方案", "Propose") }
    public var modelOutputStreamTitle: String { t("模型输出 Token", "Model Token Output") }
    public var streamingWaitingFirstToken: String { t("正在连接模型，等待首个 token…", "Connecting, waiting for first token…") }
    public var streamingInProgress: String { t("实时生成中", "Streaming") }
    public var streamingCompleted: String { t("已完成", "Done") }
    public var tokenUsageTitle: String { t("Token 消耗", "Tokens") }
    public var tokenLastLabel: String { t("本次", "Last") }
    public var tokenSessionLabel: String { t("累计", "Total") }
    public var tokenInputShort: String { t("入", "In") }
    public var tokenOutputShort: String { t("出", "Out") }
    public var resetTokenUsageHelp: String { t("清零本次会话 Token 统计", "Reset session token counter") }
    public var strengthLabel: String { t("方案强度", "Strength") }
    public var applyChanges: String { t("应用所选动作", "Apply Selected") }
    public var discardChanges: String { t("放弃", "Discard") }
    public var appliedBadge: String { t("已应用", "Applied") }
    public var discardedBadge: String { t("已放弃", "Discarded") }
    public var clearThread: String { t("清空对话", "Clear") }
    public var previewStyle: String { t("预览套用", "Preview") }

    #if !(os(macOS) && LUMASWAY_LOCAL_ADVISOR_ONLY)
    public var askAgentToAdapt: String { t("让 AI 按此图微调", "Adapt with AI") }
    struct EditExample: Identifiable {
        let id: String
        let icon: String
        let title: String
        let prompt: String
    }

    var editExamples: [EditExample] {
        [
            EditExample(id: "light", icon: "sun.max", title: t("提亮照片", "Brighten photo"),
                        prompt: t("把暗部提亮一点，保留亮处的细节。",
                                  "Lift the shadows a little and keep highlight detail.")),
            EditExample(id: "twilight", icon: "building.2", title: t("蓝调夜景", "Blue hour"),
                        prompt: t("稍微压低高光，让暮色的蓝更深，保留路灯的暖黄。",
                                  "Lower highlights slightly, deepen the twilight blues and keep the streetlights warm.")),
            EditExample(id: "portrait", icon: "person.crop.circle", title: t("逆光人像", "Backlit portrait"),
                        prompt: t("提亮脸上的阴影，保持肤色自然，保留发丝边缘的亮光。",
                                  "Lift facial shadows while keeping skin tones natural and the rim light in the hair.")),
            EditExample(id: "mono", icon: "circle.lefthalf.filled", title: t("黑白胶片", "B&W film"),
                        prompt: t("调成黑白，稍微拉开中间调的反差，保留暗部层次，加一点细颗粒。",
                                  "Convert to black and white, boost midtone contrast slightly, retain shadow detail and add fine grain.")),
            EditExample(id: "warm", icon: "sun.horizon", title: t("落日暖调", "Golden hour"),
                        prompt: t("让夕阳照到的亮部偏暖一点，别让阴影也变橙。",
                                  "Warm the sunlit highlights slightly and keep orange out of the shadows.")),
            EditExample(id: "clean", icon: "mountain.2", title: t("云层细节", "Cloud detail"),
                        prompt: t("压低天空的高光，让云层纹理更清楚，保持前景明亮。",
                                  "Lower sky highlights to reveal cloud texture and keep the foreground bright."))
        ]
    }

    public var aiQuickChips: [String] { editExamples.map(\.prompt) }

    public var diagnosisHealthy: String { t("曝光与色彩均衡。可以试试预设，或打开 AI 调色师。", "Exposure and color look balanced. Try a curated style or ask the AI Studio.") }
    #endif

    // Basic panel
    public var diagnosisTitle: String { t("智能画面诊断", "Smart Diagnosis") }
    public var oneClickAutoFix: String { t("一键智能优化", "Auto Enhance") }
    public var basicSlidersTitle: String { t("调整", "Adjustments") }
    public var resetControlHint: String { t("双击标签复原", "Double-click label to reset") }
    public var resetAll: String { t("全部重置", "Reset All") }

    // Pro panel
    public var histogramTitle: String { t("RGB 与亮度直方图", "RGB & Luma Histogram") }
    public var shadowClip: String { t("暗部", "Shd") }
    public var highlightClip: String { t("高光", "Hi") }
    public var sectionLight: String { t("光线", "Light") }
    public var sectionColor: String { t("颜色", "Color") }
    public var sectionHsl: String { t("颜色混合器 · HSL", "Color Mixer · HSL") }
    public var sectionGrading: String { t("颜色分级", "Color Grading") }
    public var sectionCurve: String { t("色调曲线", "Tone Curve") }
    public var sectionEffects: String { t("效果", "Effects") }
    public var sectionDetailLut: String { t("细节与 LUT", "Detail & LUT") }
    public var sectionGeometry: String { t("裁剪与旋转", "Crop & Rotate") }
    public var sectionHistory: String { t("修订历史", "Revision History") }
    public var importLut: String { t("导入 LUT", "Import LUT") }
    public var noLutSelected: String { t("无 LUT", "None") }
    public var lutStrength: String { t("LUT 强度", "LUT Strength") }
    public var resetCurve: String { t("重置此通道", "Reset Channel") }
    public var curveHint: String { t("点击添加控制点，拖动塑形", "Click to add point, drag to shape") }
    public var rotateLeft: String { t("左转 90°", "Left 90°") }
    public var rotateRight: String { t("右转 90°", "Right 90°") }
    public var flipH: String { t("水平翻转", "Flip H") }
    public var flipV: String { t("垂直翻转", "Flip V") }
    public var photoInfo: String { t("照片信息 · EXIF", "Photo Info · EXIF") }
    public var cropPhoto: String { t("裁剪", "Crop") }
    public var cropOriginal: String { t("原比例", "Orig") }

    // Presets categories
    public func categoryLabel(_ cat: String) -> String {
        switch (cat, lang) {
        case ("all", .zhCN): "全部"
        case ("imported", .zhCN): "我的预设"
        case ("imported", .en): "My Presets"
        case ("ins", .zhCN): "INS 风"
        case ("ins", .en): "Insta"
        case ("outdoors", .zhCN): "户外光影"
        case ("outdoors", .en): "Outdoor Light"
        case ("city-light", .zhCN): "城市微光"
        case ("city-light", .en): "City Light"
        case ("photographers", .zhCN): "摄影师"
        case ("photographers", .en): "Photographers"
        case ("film", .zhCN): "胶片"
        case ("cinematic", .zhCN): "电影"
        case ("japanese", .zhCN): "日系"
        case ("landscape", .zhCN): "风光"
        case ("portrait", .zhCN): "人像"
        case ("travel", .zhCN): "旅行"
        case ("street", .zhCN): "街头建筑"
        case ("still-life", .zhCN): "美食静物"
        case ("night", .zhCN): "夜景"
        case ("portrait", .en): "Portrait"
        case ("travel", .en): "Travel"
        case ("street", .en): "Street & Architecture"
        case ("still-life", .en): "Food & Still Life"
        case ("night", .en): "Night"
        case ("monochrome", .zhCN): "单色"
        case ("all", .en): "All"
        case ("film", .en): "Film"
        case ("cinematic", .en): "Cinema"
        case ("japanese", .en): "Japanese"
        case ("landscape", .en): "Landscape"
        case ("monochrome", .en): "Mono"
        default: cat
        }
    }

    // Settings & Export
    public var providerLabel: String { t("AI 服务商", "AI Provider") }
    public var modelLabel: String { t("模型 ID", "Model ID") }
    public var baseUrlLabel: String { t("自定义端点", "Custom Base URL") }
    public var fixedEndpointLabel: String { t("接口地址", "Endpoint") }
    public var apiKeyLabel: String { t("API Key", "API Key") }
    public var apiKeyPlaceholder: String { t("请直接粘贴 API Key（仅加密存于本机钥匙串）", "Paste API key here (stored locally in Keychain)") }
    public var apiKeySavedPlaceholder: String { t("重开后自动使用，留空沿用原密钥", "Reused after restart. Leave blank to keep it.") }
    public var saveKeyButton: String { t("保存密钥", "Save Key") }
    public var removeKeyButton: String { t("删除", "Remove") }
    public var apiKeyLocalOnlyNote: String {
        t(
            "密钥保存在本机钥匙串。连接测试、模型列表和推理会向所选端点发送凭据。只填入该端点专用的密钥。",
            "Stored in local Keychain. Connection tests, model lists and inference send credentials to the selected endpoint. Use a key issued for that endpoint."
        )
    }
    public var missingApiKeyPrompt: String {
        t(
            "请先在上方输入框粘贴 API Key，再点击「保存密钥」或「测试连接」。",
            "Paste your API key in the field above first, then click Save Key or Test Connection."
        )
    }
    public var keySavedBadge: String { t("已存本机钥匙串", "Saved in Keychain") }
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
        case ("codingPlan", .zhCN): "Agent 套餐"
        case ("openPlatformApi", .zhCN): "开放平台 API"
        case ("local", .zhCN): "本机离线"
        case ("offline", .zhCN): "离线顾问"
        case ("webSubscriptionOAuth", .en): "Web OAuth"
        case ("codingPlan", .en): "Agent plan"
        case ("openPlatformApi", .en): "Open API"
        case ("local", .en): "Local"
        case ("offline", .en): "Offline"
        default: category ?? ""
        }
    }
    public var privacyNotice: String {
        #if os(macOS) && LUMASWAY_LOCAL_ADVISOR_ONLY
        t("照片顾问根据画面统计和调色规则在本机生成方案，无需联网或接入大模型。",
          "Photo Advisor uses local image analysis and editing rules. It works offline without a language model.")
        #else
        t(
            "手动修图和离线顾问在本机运行。连接模型后，生成方案会发送提示词、调色参数和图像分析摘要。勾选发图后还会发送去除 EXIF 的最长边 1024 像素预览。图像内容仍可能包含个人信息。",
            "Manual edits and the offline advisor stay on this device. Model requests send your prompt, settings and photo analysis. An optional preview strips EXIF and fits within 1024 pixels. Visible content can still be personal."
        )
        #endif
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
