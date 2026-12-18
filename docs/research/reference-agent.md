# Agent 参考图修图 · Reference-guided editing

2026-12-18 · [使用与授权](../guides/ai-providers-and-subscriptions.zh-CN.md#vision-reference) · [Usage and consent](../guides/ai-providers-and-subscriptions.md#vision-reference)

## 调研与取舍 / Evidence and decisions

- **从成片学什么。** [PIXLS.US 的对色讨论](https://discuss.pixls.us/t/the-new-feature-in-darktable-color-mapping-between-images/31492)关注同一物体的可比颜色。[B 站曲线与色轮实操](https://www.bilibili.com/opus/702722109356376101)用示波器和参考视图拆开明暗与色彩。单张参考时比较影调、色彩关系和质感，优先保护主体、肤色与场景固有色。Compare analogous materials and tonal roles. Different subjects can have different color distributions.
- **为何保留修前图。** [Lightroom 社区讨论](https://www.reddit.com/r/Lightroom/comments/10pb5kv/)区分有配方的文件与只剩像素的导出图。[GitHub 的 LUT Estimator](https://github.com/kinn00kinn/LUT-Estimator)用对齐前后图估计全局映射。遮罩与修饰可能只影响部分像素，一张照片也无法覆盖所有颜色。弄影复用自己的[拟合器](../../crates/lumasway-imaging/src/learn_look.rs)，给出可调参数和误差。Aligned pairs constrain global edits. A fit cannot identify every original slider, mask or color mapping.
- **如何落到动作。** [MonetGPT](https://arxiv.org/abs/2505.06176)研究以程序化操作修图和视觉反馈。[Adobe Research 的 RetouchIQ 介绍](https://research.adobe.com/news/teaching-an-ai-agent-to-retouch-photos-retouchiq-at-cvpr-2026/)将编辑意图映射到结构化计划和参数。本实现每次确认只请求一轮候选，由用户核对本机预览。The model proposes parameter settings. The shared renderer and reviewer evaluate the result locally. No third-party code, presets, weights or photos were imported.

## 输入与输出 / Contract

[参考证据](../../crates/lumasway-ai/src/reference.rs)与[协议适配](../../crates/lumasway-ai/src/transport.rs)共用固定顺序。第 1 张是当前已应用版本。第 2 张是单张成片，或第 2、3 张分别是修前和修后。每张 JPEG 的长边至多 1024 px。统计包括亮度分位、平均 sRGB 和两端溢出比例。双图用 48 × 48 网格检查构图、明暗和边缘对应。通过拟合质量门槛时提供从中性起点估算的控件值与 sRGB 平均绝对误差。无法可靠拟合时明确告知模型，要求检查错配、解释不确定性。无关画面返回空计划是提示要求，不能保证模型一定识别。

The target always comes first. A pair describes the change from image 2 to image 3. The model adapts that change to image 1 as individual absolute `set` or `reset` operations with reasons. [Control locks](../../crates/lumasway-ai/src/edit_scope.rs) exclude geometry, lens correction, frame, repair, imported mask changes and EXIF here. The usual input-class rules, value checks, revision checks and rendering order apply. The user can adjust strength, disable individual edits or discard the proposal. Only Apply writes the edit.

单张成片不等于“当前照片修后应该逐像素长这样”。例如暖色橱窗与冷色街景并存时，可通过压低高光、略冷的暗部分级和保留暖色点缀来移植关系。即使相同的色差也可能源自照明、相机或材质。可以先在 50% 强度检查白墙是否偏色，再检查深色衣料是否失去纹理。

## 方向与数值 / Direction and amount

仅知道调节方向时，模型可以将参数 ID、方向和画面依据放入 `directions`，保留空的 `operations`。Rust 检查参数是否可用、是否锁定、是否已经到达边界。对有数值的操作，以校验后的目标和当前已应用值计算方向。相同控件的方向冲突时以数值为准。只读建议独立展示，不能直接提交。

When a slider value is uncertain, Agent can return advice only. An increase is relative to the applied recipe. A setting of −20 is an increase from −40. The shared engine filters unsupported, duplicate, locked and impossible hints. Only validated operations can enter a recipe. [Shared UI](../../Apps/Mac/Sources/LumaSwayCore/Views/ReferenceAdviceList.swift)

## 验收 / Verification

macOS 26.7.3 arm64, Xcode 27.3, iOS 27.2 simulator, deployment target 27.0 per [Apple release history](https://support.apple.com/en-us/100100). Inputs were the bundled rainy street sample, its local renders and synthetic images. No live provider accounts, uploaded personal photos or aesthetic blind review.

- **真实像素、本机估计 / Local fit.** A local +0.60 EV render of `docs/planning/ios-prototype/rainy-street.jpg` compared with the JPEG through `lumasway preset learn --before … --after …` produced +0.55 EV plus compensation. Sampled sRGB MAE fell from 22.90 to 1.12 out of 255. This measures the reference pair, not transfer quality on another photo. The automated test with two PNG renders also checks the sign after swapping the pair.
- **Rust / CLI / MCP.** `cargo test --workspace --locked` passed 251 tests, with the Metal hardware and downloaded RAW corpus tests ignored. Loopback adapters checked order and byte counts for Chat Completions, Responses and Messages. Adapter coverage does not enable retired providers. Missing or mismatched consent, mock, and identical pairs were rejected. MCP remains local through `match_reference`, `learn_preset` and `compare_grading`. No remote MCP permission was added.
- **Mac 与 CLI 替身 / Mac and CLI loopback.** Run `python3 scripts/test_ios_provider_stub.py`, then set `LUMASWAY_REFERENCE_STUB` to its printed loopback URL for `swift test --package-path Apps/Mac` after building release CLI and FFI. 166 Swift Testing cases and 8 XCTest cases passed. The separate portrait corpus check was skipped. [Workflow test](../../Apps/Mac/Tests/LumaSwayCoreTests/StudioWorkflowTests.swift) compares the Mac view model and CLI on the same demo project and references. Both received the fixed +0.25 EV operation at the same asset and revision, with no commit. This is a transport fixture, independent of the +0.60 EV fit test.
- **iPhone 模拟器 / Simulator.** [Hosted tests](../../Apps/iOS/Tests/EditorTests.swift) ran against the same fixture. The server checked image counts, JPEG signatures and absence of EXIF. Replacing a selection invalidated approval. Protected temporary files were removed. The real Photos picker, a physical phone and live model quality remain unverified.
