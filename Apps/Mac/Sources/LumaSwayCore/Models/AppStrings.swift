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
    public var basicMode: String { t("基础", "Basic") }
    public var proMode: String { t("专业", "Pro") }
    public var compareSplit: String { t("前后对比", "Compare") }
    public var holdOriginal: String { t("原片", "Original") }
    public var edited: String { t("成片", "Edited") }
    public var aiSettings: String { t("AI 与模型设置", "AI Settings") }
    public var exportPhoto: String { t("导出", "Export") }
    public var aboutLicenses: String { t("许可与致谢", "Licenses") }

    // Empty state
    public var welcomeHeadline: String { t("光影随心，原片无损", "Non-destructive grading, effortless to pro") }
    public var welcomeSubtitle: String {
        t(
            "拖入一张照片（JPEG、PNG、TIFF、WebP）或 .photoproj 项目开始修图。不懂参数也能直接用自然语言或预设出片。",
            "Drop a photo (JPEG, PNG, TIFF, WebP) or a .photoproj bundle to begin. Adjust with plain-language presets, BYOK AI, or precision pro controls."
        )
    }

    // Basic panel
    public var diagnosisTitle: String { t("智能画面诊断", "Smart Diagnosis") }
    public var diagnosisHealthy: String { t("画面曝光与色彩均衡，可直接挑选风格或按喜好微调。", "Exposure and color look balanced. Try a preset or fine-tune to taste.") }
    public var oneClickAutoFix: String { t("一键智能优化", "Auto Enhance") }
    public var aiSectionTitle: String { t("AI 灵感修图", "AI Style Assistant") }
    public var aiPromptPlaceholder: String { t("用白话描述想要的画面，例如：保住天空细节，整体偏冷通透", "Describe the look you want, e.g. Keep sky detail and cool slightly") }
    public var aiSendPreviewToggle: String { t("发送 1024px 去隐私缩略图", "Send scrubbed 1024px preview") }
    public var aiGenerate: String { t("生成建议", "Propose Edit") }
    public var aiThinking: String { t("正在生成可撤销配方…", "Generating recipe…") }
    public var aiStagedTitle: String { t("AI 修图建议（未提交）", "Proposed AI Edit (Preview)") }
    public var strengthLabel: String { t("整体强度", "Strength") }
    public var applyChanges: String { t("应用修改", "Apply") }
    public var discardChanges: String { t("放弃", "Discard") }
    public var presetsTitle: String { t("风格预设", "Style Presets") }
    public var basicSlidersTitle: String { t("基础微调", "Essential Adjustments") }
    public var resetControlHint: String { t("双击滑块恢复默认", "Double-click label to reset") }
    public var resetAll: String { t("全部重置", "Reset All") }

    public var aiQuickChips: [String] {
        lang == .zhCN
            ? ["保住天空层次，画面冷一点", "提亮暗部，通透自然", "温暖日落氛围", "高级感高反差黑白"]
            : ["Keep sky detail and cool slightly", "Lift shadows and brighten", "Warm golden sunset mood", "Crisp high-contrast B&W"]
    }

    // Pro panel
    public var histogramTitle: String { t("亮度直方图", "Luminance Histogram") }
    public var shadowClip: String { t("暗部裁切", "Shadows") }
    public var highlightClip: String { t("高光溢出", "Highlights") }
    public var sectionLight: String { t("光影 · Light", "Light") }
    public var sectionColor: String { t("色彩 · Color", "Color") }
    public var sectionCurve: String { t("主色调曲线 · Tone Curve", "Tone Curve") }
    public var sectionDetailLut: String { t("细节与 3D LUT", "Detail & 3D LUT") }
    public var sectionGeometry: String { t("构图与几何", "Geometry") }
    public var sectionHistory: String { t("修订历史", "Revision History") }
    public var importLut: String { t("导入 .cube LUT", "Import .cube LUT") }
    public var noLutSelected: String { t("未套用 LUT", "None") }
    public var lutStrength: String { t("LUT 强度", "LUT Strength") }
    public var resetCurve: String { t("重置曲线", "Reset Curve") }
    public var curveHint: String { t("点击曲线添加控制点，拖动塑形明暗反差", "Click curve to add point, drag to sculpt tones") }
    public var rotateLeft: String { t("左转 90°", "Rotate Left") }
    public var rotateRight: String { t("右转 90°", "Rotate Right") }
    public var cropOriginal: String { t("原比例", "Original") }

    // Settings & Export
    public var providerLabel: String { t("AI 服务商", "Provider") }
    public var modelLabel: String { t("模型 ID", "Model ID") }
    public var baseUrlLabel: String { t("自定义端点（可选）", "Base URL Override (optional)") }
    public var apiKeyLabel: String { t("API Key（存于系统钥匙串）", "API Key (macOS Keychain)") }
    public var privacyNotice: String {
        t(
            "手动修图完全离线。使用外部 AI 时仅发文字摘要；勾选发送预览图后，仅发送剥离 EXIF/GPS/路径的 1024px sRGB 缩略图。API Key 仅保存在本机钥匙串，不进入项目包。",
            "Manual editing is 100% offline. External AI sends text statistics by default; enabling preview sends only an EXIF/GPS-stripped 1024px sRGB thumbnail. Keys stay in your local Keychain."
        )
    }
    public var exportFormat: String { t("导出格式", "Format") }
    public var exportColorSpace: String { t("色彩空间", "Color Space") }
    public var exportQuality: String { t("JPEG 质量", "JPEG Quality") }
    public var exportMaxEdge: String { t("限制长边像素（0 为原尺寸）", "Max Long Edge px (0 = full)") }
    public var saveAs: String { t("选择位置并导出", "Choose Location & Export") }
    public var close: String { t("关闭", "Close") }
    public var done: String { t("完成", "Done") }
}
