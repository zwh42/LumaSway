# 弄影 iOS 原型 · LumaSway iOS prototype

[在浏览器中打开原型 / Open in a browser](index.html) · [中文设计提案](../ios-app-design.zh-CN.md) · [English design proposal](../ios-app-design.md)

直接打开 `index.html` 即可使用。默认显示一条 Agent 候选，试试切换原片、取消勾选某项操作，或选择「基于此方案继续」后输入「再自然一点」。也可先应用一项手动调整，再回到对话中重生成旧候选。

Open `index.html` directly. The prototype starts with an Agent proposal. Compare against the original, disable an operation, or choose **Continue from proposal** and type “Make it more natural.” Apply a manual adjustment to see how an outdated proposal can be regenerated.

点画布对比区右侧的柱状图按钮，可展开 RGB 直方图。图表随原片、修改前、手调预览和 Agent 方案切换。 / Open the RGB histogram with the bar chart button beside the comparison controls. It follows the original, before frame, manual preview, and Agent proposal.

## 演示素材 / Sample asset

[雨后街角 / After the rain](rainy-street.jpg) 由内置 ImageGen 生成，并转换为 1120 × 1400 JPEG。设计原型和 macOS、iOS 应用共用这张示例照片。 / Generated with built-in ImageGen and converted to a 1120 × 1400 JPEG. The prototype and the macOS and iOS apps share this sample photo.

> Use case: photorealistic-natural. Make a single portrait 4:5 sample photo for a premium iPhone photo-editing design prototype. Quiet roadside on the Italian coast after light rain, pale terracotta and warm ivory stucco buildings, stone arch and green shutters, with one anonymous adult cyclist wearing a dark moss jacket crossing in the middle distance. Warm sunlight grazes the architecture, softly overcast sky above, cool shadows and muted wet stone in the foreground. Carefully framed editorial travel photograph, real lens and documentary texture, sympathetic colors, subtle tonal separation, no artificial vignette. Strong depth and an open upper wall, the cyclist around 62% of frame height. Original scene, no text, no watermarks, no interface, no borders.

## 验证 / Verification

2026-12-06 · macOS 26.6.2 arm64 · Chrome 158.0.8127.108 (isolated profile) · Browser prototype with scripted Agent replies

- 使用演示 JPEG，在 1280 × 900、390 × 844 和 320 × 667 浏览器视口检查画布、控件溢出、中文与英文。检查可访问性树中的对比、编辑入口、发送与应用等控件标签。 / Checked the canvas, layout, and Chinese and English in browser viewports of 1280 × 900, 390 × 844, and 320 × 667. Verified accessible names for comparison, editor modes, send, and apply in the browser tree.
- 跑通前后对比、逐项选择、0% 禁用应用、按候选追问、手动编辑使候选过期、重新生成、应用、撤销、风格预览与导出入口。脚本与控制台检查通过。 / Verified comparison, operation toggles, disabled Apply at zero strength, follow-up, stale proposal recovery, apply, undo, look preview, and the export entry. The browser interaction and console checks passed.
- 验证直方图默认收起，展开后在原片、修改前与候选方案间切换时更新，手动调参后重算。英文紧凑视口展开图表后，底部操作栏仍可用。 / Verified that the collapsed-by-default histogram follows comparison and manual adjustments. The bottom controls remained visible with the English histogram open at the compact viewport size.
- 扫描命中的功能小字调至 12 CSS px，照片标题调至 22 CSS px，桌面背景改用冷灰。Impeccable 完整扫描为 0 项，无豁免。Chrome 回归覆盖上述三种视口与同一演示 JPEG。 / Increased the flagged text to 12 CSS px and the photo title to 22 CSS px, and switched the desktop background to cool gray. The full Impeccable scan returned zero findings with no exceptions. Chrome regression checks used the same three viewports and sample JPEG.
- 原型通过浏览器滤镜近似展示色调变化，回复来自本地脚本。原生 iOS、Rust 渲染、外部模型请求和系统导出仍属于 [后续阶段](../ios-app-design.zh-CN.md#implementation-and-acceptance)。 / The prototype uses browser filters and scripted replies. Native iOS, Rust rendering, model requests, and system export belong to the [implementation stages](../ios-app-design.md#implementation-and-acceptance).
