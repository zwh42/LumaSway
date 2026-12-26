# 弄影（LumaSway）AI 照片编辑器项目立项与开发计划

**项目阶段**　立项升级与内核启动　｜　**版本**　2.0　｜　**资料与本机核查**　2026 年 12 月 6 日　｜　**自有代码许可**　Apache-2.0

面向产品负责人和后续开发 Agent。本文用中文交付，配套详细跨平台软件架构见 [architecture.md](../architecture/architecture.md)。软件界面、用户手册、CLI 参考、Agent Skill 和开发文档均同步提供中文和英文。

**产品命名。** 中文正式名为「弄影」，英文正式名为 **LumaSway**，CLI 命令为全小写的 `lumasway`。「弄影」出自北宋张先“云破月来花弄影”。LumaSway 读作 *LOO-muh sway*，Luma 借用影像中的明暗信号，Sway 取花影轻摇之意。[张先《天仙子》](https://zh.wikisource.org/zh-hans/天仙子_%28張先%29)

**阅读入口**　[产品范围与受众](#scope) · [LightCraft 复用与许可](#upstream) · [RAW、色彩与多格式](#raw) · [跨平台 Rust 深度模块架构](#architecture) · [BYOK 与 Agent 双模式](#providers) · [编辑契约与双层体验](#recipes) · [CLI、MCP 与 Skill](#cli) · [安全与分发](#commerce) · [开源评测与任务拆解](#work) · [验收门槛](#acceptance) · [摄影工作流拓展计划](#photography-roadmap)

<a id="scope"></a>

## 01　立项决定、目标受众与交付边界

**产品定位。** 弄影面向介于随手拍用户和职业摄影师之间的摄影爱好者，提供跨平台、非破坏性的选片与调色。以旅行、风光、街景、建筑与静物为主要场景，用户能从一批照片中挑出想修的几张，然后调整并导出。产品围绕一次拍摄和单图编辑展开。Lightroom 级的专业图库管理、商业交付流程和人像精修均在范围之外。现有的人脸、眼部和疑似闭眼筛选继续作为次级复核工具。核心引擎用纯 Rust 编写，首发 Apple Silicon macOS 与原生 `lumasway` CLI/MCP，后续扩展至 iOS、Windows 和 Android。AI 在 App 内用用户自有 Key 提议可审阅、可微调、可撤销的编辑配方，也可由外部 Agent 通过 CLI、MCP 和 Skill 驱动。

**选片与分类的独立交付要求（2026-12-13）。** 从导入到组照复核，用户不用账户、网络、模型或 Agent 也应能找到相似画面、识别拍摄序列、比较局部细节并筛出候选。现有可选 AI 和平台识别能力单独保留，不计入这条路线的完成度。详见[计算摄影研究与实验计划](computational-photography.zh-CN.md)。

**同一受众的两层编辑深度。** 所有编辑能力在底层共用同一份确定性 `EditRecipe`。常用调整直接可达，想再细调时可从同一张照片展开专业模式（Pro）。
- **基础模式**：提供一键画面诊断（通俗中英文指出过暗、过曝、偏色或偏灰）、风格场景预设（如通透日系、电影冷调、复古胶片、风光和高反差黑白）、自然语言 AI 修图、以及 6 个带白话解释和效果端点的基础滑块与 0–100% 整体强度调节。
- **专业模式**：展开全部精细参数（曝光、对比、高光、阴影、白色、黑色、色温/色调、自然饱和度/饱和度、单调主曲线、锐化、3D `.cube` LUT、裁切/旋转、直方图与过曝警告、键盘快捷键和 16 位 TIFF 导出）。用户随时可查看 AI 或预设具体动了哪些参数，继续手调或整组撤销。

**立项基线 v2.0 · 2026-12-06。** 不兼容老旧系统，采用近一年现代平台基线：macOS 15+（验证机 macOS 26.6.2）、iOS 27+（2026-12-09 按近一年正式发布的大版本更新，[Apple 发布记录](https://support.apple.com/en-us/100100)）、未来 Windows 11+ 与 Android 14+。项目自有代码采用 **Apache-2.0** 许可，详见根目录 [LICENSE](../../LICENSE)。

| 面向谁 | 首版必须跑通的情境 | 可检查的结果 |
| :--- | :--- | :--- |
| 摄影爱好者 | 导入 RAW/JPEG/PNG/WebP/TIFF，看懂白话画面诊断，选风格预设或直接用中文/英文告诉 AI 想要的感觉，拉整体强度滑块、对比前后、撤销并导出。 | 无需懂术语也能在 30 秒内完成修图。原片哈希不变，随时可展开查看精确参数或回退。 |
| 希望精调的摄影爱好者 | 导入多厂商 RAW 与 `.cube` 3D LUT，离线调色、精调单调曲线与黑白场、查看直方图与输入路径、导出 sRGB/P3 JPEG、PNG、WebP 或带 ICC 的 16 位 TIFF。 | 明确区分 RAW 解码与内嵌预览，原片无损，导出含正确方向与 ICC。 |
| 订阅 / Coding Plan 与 BYOK 用户 | 在 App 或 CLI 通过浏览器 PKCE 登录（ChatGPT Codex、OpenRouter）、设备码登录（GitHub Copilot、Kimi Code、Qwen OAuth）或官方 Coding Plan / 开放平台 API Key（智谱 GLM/Z.AI、MiniMax、阿里云百炼、火山方舟、Anthropic、Gemini、DeepSeek、Ollama）发起修图建议。 | 每次请求前清楚展示发送对象、图片与否、参数差异和白话理由，凭据存本机钥匙串或 `0600` `auth.json`，应用或丢弃由用户决定。 |
| 外部 Agent | 无窗口通过 `lumasway` CLI、`lumasway mcp`（stdio JSON-RPC 2.0）和 `skills/lumasway/SKILL.md` 完成发现、分析、规划、预览、校验、应用、撤销与导出。 | 纯本地执行零外部 API 费用，与 GUI 共用同一 Rust 渲染与存储内核，同图同配方结果逐像素一致。 |

**范围优先级。** v1 交付单图 `.photoproj` 项目、非破坏性调整（基础 + 专业双层参数）、3D `.cube` LUT、RAW 与主流光栅格式（JPEG/PNG/TIFF/WebP/BMP，含可选平台 HEIC/AVIF/JXL）、sRGB/Display P3 导出、App 内通用 OpenAI 兼容 BYOK 适配、完整跨平台 Rust CLI、stdio MCP Server、Agent Skill 和中英文双语界面/文档。后续按里程碑推进 `wgpu` GPU 并行渲染管线、macOS SwiftUI 完整界面、iOS/Windows/Android 原生壳、1D/Log LUT 与批量队列。云盘另行立项。弄影只对已有照片提供修图建议与本机配方渲染，禁止接入 AI 生图、生成式填充、移除与扩图。

<a id="upstream"></a>

## 02　LightCraft 复用策略与许可治理

**为什么采用 Apache-2.0 并大量复用 LightCraft。** 实查上游 [LightCraft v0.22.0][S01] 与 [craft-libs][S05] 确认，其核心图像与 RAW 代码全部采用纯 Rust 编写，根许可为 `MIT OR Apache-2.0`，且不含 GPL/LGPL 解码器（如 LibRaw 或 `rawler`，后者为 LGPL-2.1，不利于 iOS 静态链接与商业单文件分发）。LumaSway 自有代码采用 **Apache-2.0**，对所选 LightCraft 与 craft-libs 代码统一选用 **Apache-2.0** 许可条款：专利授权清晰、商标不随代码授权、兼容未来闭源商业 UI 壳或开源核心分发。

**严格排除项。** 绝不引入 ArtCraft 品牌素材（见 [LICENSE-brand.txt](../../LICENSES/lightcraft/LICENSE-brand.txt)）、GPL-3.0 的可选去噪权重（`rawnind-model`）、非 OSI 协议的 SAM 3 权重，以及未经核权的字体或样片。引入 `crates/raw/src/spectral_table.rs` 衍生相机矩阵时保留其 Apache-2.0 与 CIE 1931 CC-BY-4.0 归属声明。

建立独立 Git 仓库，所有上游复用均按固定 commit SHA 登记在 [UPSTREAM.lock.json](../../ThirdParty/UPSTREAM.lock.json)。单文件移植严格遵循“先原样快照提交，后在独立提交中裁剪适配并注明修改头部”的原则。

| 上游对象 | 具体取舍与许可 | 首个可验证交付 |
| :--- | :--- | :--- |
| `lightcraft-color` · `spline.rs` | 原样快照导入并适配到 `lumasway-color`，保留 Fritsch-Carlson 单调样条数学与上游测试（Apache-2.0）。 | 恒等、端点、重复横坐标及非单调输入均通过单元测试。[源文件][S03] |
| `craft-develop` · `lut.rs` | 原样快照导入并适配到 `lumasway-color`，复用 `.cube` 解析与三线性参考采样（Apache-2.0）。 | 以 2³/17³/33³/65³ 覆盖通道顺序、边界、强度混合和非法输入拒绝。[实现][S05] |
| `lightcraft-raw` 与 `craft-image-codecs` | 跨平台纯 Rust RAW 解码首选方案（DNG/ProRAW、ARW、CR2/CR3、NEF、RAF X-Trans、RW2、PEF、ORF），无 GPL/LGPL 污染。通过 `ImageDecoder` 抽象缝隙接入，允许在 Apple 平台为尚未支持的压缩变体挂接可选 `CIRAWFilter` 回退。 | 在多厂商 CC0 样本上区分真 RAW 与内嵌预览，输出 Linear Rec.2020 浮点缓冲。[仓库][S01] |
| `lightcraft-develop` 与 `crates/mcp` | 借鉴稳定参数 ID 表驱动目录与无 async/C 依赖的轻量 stdio MCP 服务器设计，按 LumaSway 双层受众模型扩展中文/英文白话元数据与强度插值规则。 | `lumasway schema`、UI、AI 工具定义与 `lumasway mcp` 全部由 `lumasway-contract` 单源生成。[参数目录][S02] [上游 MCP][S13] |
| `lightcraft-gpu`（后续阶段） | 参考其 `wgpu`（Metal/Vulkan/DX12）与 CPU 双引擎对齐模型，以“单通道误差 ≤ 1/255（显示域 sRGB ≤ 0.002）”作为 GPU 验收门槛。 | CPU 参考渲染先通过全部画质和数值测试，再开启 `wgpu` 加速并跑齐一致性回归。 |
| [Phos 5.0.2][S30]（MIT） | 选片、XMP、对色、局部调整和软打样的设计参考。由弄影独立实现，未引入其源码、模型或素材。 | 更新参考版本时检查[固定文件清单](../../ThirdParty/UPSTREAM.lock.json)，按[联合验收](studio-parity-verification.md)复测原片保护和各入口一致性。 |

<a id="raw"></a>

## 03　RAW、多格式支持与确定性色彩管线

**混合解码架构（跨平台 Rust 主路径 + 可选平台回退）。**
- **Tier 1（全平台一致的 Rust 主路径）**：支持 JPEG、PNG、TIFF（8/16 位）、WebP、BMP、QOI 等通用照片格式，以及通过纯 Rust RAW 引擎解码主流相机 RAW 与 DNG。
- **Tier 2（按平台挂接的可选适配器）**：在 macOS/iOS 侧，当特定压缩变体（如 Nikon Z f NEF HE、压缩 ORF 或新机型）被 Rust 主路径识别为 `EmbeddedPreview` 时，可选走 `CIRAWFilter` 补齐；同时利用系统解码器支持 HEIC，避免在 Rust 核心内捆绑 HEVC 专利代码。Windows（WIC）与 Android（`ImageDecoder`）在相同 trait 缝隙上扩展。

**本机前期苹果探针记录（已核验历史证据）。** 在 Apple Silicon、macOS 26.6.2（25G83）上使用 `CIRAWFilter` 测试了 7 张 CC0 样片（详见 [raw-baseline.zh-CN.md](raw-baseline.zh-CN.md) 与 [raw-corpus.json](../../fixtures/raw-corpus.json)）。其中 Sony ARW、Canon C-RAW、Fuji RAF、Nikon NEF Lossless 与 Apple ProRAW 在 LightCraft v0.22.0 与 Apple 路径均可真 RAW 解码；Nikon NEF HE 与 Olympus ORF 在 LightCraft v0.22.0 回退到内嵌预览，正是混合解码架构需要重点标注和交叉核对的回归用例。注意：仅凭 EV 0 与 +1 亮度变化不足以区分真 RAW 解码与 8 位内嵌预览，必须结合容器元数据、分辨率、位深与独立参考帧交叉判定。

**运行时输入分类（显式状态机）。** 每次解码都返回确定性枚举：`mosaicRaw`、`linearRaw`、`embeddedPreview`、`raster`、`unverified`，同时记录 `decoder`（如 `lumasway-raster`、`lightcraft-raw`、`apple-raw`）、输入 ICC 与有效尺寸。`embeddedPreview` 默认限制为预览导出，CLI 需显式开关放行。

**渲染顺序 v2（32 位浮点 Linear Rec.2020 工作空间）。** 选用 Linear Rec.2020 避免 Display P3 与相机宽色域在调色中途被截断：
1. **输入解码与方向归一化**：应用 EXIF 方向，转入 Linear Rec.2020 `f32`，标记 `sceneReferred`（RAW 为 `true`，光栅图为 `false`）。
2. **白平衡**：RAW 用 `wb.kelvin`（2000–12000 K）与 `wb.tint`（-100..+100）做 Bradford 色适应；光栅图用相对量 `color.warmth`（-100..+100）与 `color.tint`（-100..+100），绝不伪造绝对 Kelvin。
3. **线性曝光**：`rgb *= 2^exposure`（-5..+5 EV）。
4. **影调恢复与塑形**：在线性空间执行保色相的高光（`light.highlights`）、阴影（`light.shadows`）、白色（`light.whites`）、黑色（`light.blacks`）和以 0.18 中灰为轴心的对比度（`light.contrast`）。
5. **色彩与细节**：自然饱和度（`color.vibrance`，保护肤色与高饱和区）、饱和度（`color.saturation`）以及亮度通道非锐化掩模（`detail.sharpness`）。
6. **显示变换（RAW 与光栅图显式分流）**：
   - `sceneReferred == true`（RAW）：执行平滑 Filmic 高光滚降（将 `>1.0` 线性高光柔和压入 `[0, 1]`）再转至目标显示空间，避免硬裁切。
   - `sceneReferred == false`（JPEG/PNG/WebP/TIFF）：跳过 Filmic 二次压暗，仅做柔和色域映射与 sRGB OETF 编码进入显示域 `[0, 1]`。
7. **显示域主曲线（`curve.master`）**：Fritsch-Carlson 单调曲线查表；恒等曲线严格旁路。
8. **显示域 3D LUT（`look.lut`）**：在声明的显示域 sRGB `[0, 1]` 做三线性插值并按强度 `0..1` 线性混合；网格 2–65、文件 ≤32 MiB、红通道最快；强度 0 严格旁路。
9. **几何变换**：先执行 `geometry.rotate90`（0/90/180/270 顺时针），再按**旋转后的归一化 `[0, 1]` 坐标系**应用 `geometry.crop`。
10. **导出编码**：输出目标配置文件（`sRGB` 或 `Display P3`），支持 `--max-edge` 缩放与 `--quality` 参数，写出 JPEG、PNG、WebP 或带 ICC 的 16 位 TIFF。

<a id="architecture"></a>

## 04　跨平台 Rust 深度模块架构（参考《软件设计的哲学》）

按照 John Ousterhout《软件设计的哲学》的**深度模块（Deep Modules）**、**向下拉复杂度（Pull Complexity Downwards）**、**信息隐藏**和**把错误定义到不存在**原则，将全部核心逻辑收敛进单一跨平台 Rust Workspace，Mac/iOS/Windows/Android 仅保留薄原生界面壳：

```text
 macOS + iOS          Android / Windows (planned)     CLI / MCP
      |                         |                        |
 Apple/Shared/Bridge      native bindings                 |
      +----------- C ABI -------+                        |
                   |                                     |
              lumasway-ffi                         lumasway-cli
                   |                                     |
                   +----------- lumasway-app ------------+
                                  Session
                            preview_plan / analyze_project
                                     |
           lumasway-ai --------> lumasway-store
                |                    |
                +----------> lumasway-imaging
                              /            \
                     lumasway-color    lumasway-contract
```

当前以 [C ABI 与安全 Rust 应用层](../architecture/architecture.zh-CN.md) 为准。CLI/MCP 和原生桥接也可直接使用单一模块及可选的 AI 接口。UniFFI 仍是后续可评估的绑定方案。见[多端验收](platform-verification.md)。

| 模块（Crate / 目录） | 层级 | 窄接口职责 | 内部隐藏的复杂度 |
| :--- | :--- | :--- | :--- |
| `crates/lumasway-contract` | L0 | `catalog()`、`presets()`、`validate_plan()`、`apply_plan()`、`blend_plan()`、`canonical_hash()`、`json_schema()` | 中英双语标签与白话提示、基础/专业分级、RAW 与光栅输入约束、曲线点数与去重校验、标量/曲线/离散旋转/LUT 的强度插值规则 |
| `crates/lumasway-color` | L0 | `MonotoneCurve`、`Lut3d`、`ColorSpace`、`display_transform()`、`ciede2000()`、`psnr_ssim()` | 移植自 LightCraft 的单调样条与 craft-libs 的 `.cube` 解析采样、Linear Rec.2020 与 sRGB/P3 矩阵、Bradford 白平衡、Filmic 滚降、色差与画质指标 |
| `crates/lumasway-imaging` | L1 | `decode()`、`analyze()`、`render()`、`export()` | 多格式光栅解码（JPEG/PNG/TIFF/WebP/BMP）与 RAW 缝隙、EXIF 方向、完整浮点管线、直方图/分位数/过曝诊断、多格式导出与 ICC 写入 |
| `crates/lumasway-store` | L2 | `create()`、`open()`、`inspect()`、`import_lut()`、`apply_plan()`、`undo()`、`redo()`、`relink()` | `.photoproj` 目录包、内容寻址 LUT 与历史快照、跨进程排他锁、先查 `requestId` 幂等再做 `baseRevision` CAS、先写 blob 再原子替换 `manifest.json`、遇到未知高版本只读打开 |
| `crates/lumasway-ai` | L2 | `provider_catalog()`、`propose_plan()`、`test_provider_connection()`、`AuthStore` 与 OAuth 登录流 | 单源 `knowledge/provider-catalog.json`、三协议传输（OpenAI Chat Completions / Codex Responses SSE / Anthropic Messages）、浏览器 PKCE 与 RFC 8628 设备码登录、Copilot 会话令牌换取与自动刷新、`0600` 原子 `auth.json`、1024px 去 EXIF/GPS 缩略图脱敏与离线诊断顾问 |
| `crates/lumasway-app` | L3 | `Session`、`preview_plan`、`analyze_project` | 交互预览、缓存复用、版本校验及项目分析 |
| `crates/lumasway-cli` | 入口 | `lumasway` 子命令与 `lumasway mcp` stdio 服务 | `clap` 命令行、统一 JSON 信封、稳定退出码 `0..8`、stdin `--plan -`、无外部运行时依赖的 JSON-RPC 2.0 MCP 服务器 |
| `crates/lumasway-ffi` | 入口 | C ABI 导出不透明 `LumaSwaySession` | 隔离指针、回调、所有权与 panic。Apple 已接入，Android 和 Windows 绑定待实现 |
| `skills/lumasway/SKILL.md` | Agent | 外部 Agent 技能说明 | 教导 Claude Code、Codex、Antigravity 等 Agent 零配置发现、诊断、预览、应用与恢复项目 |
| `Apps/Mac/`、`Apps/iOS/` 等 | UI 壳 | 平台文件选择、画布呈现、系统 Keychain、双语 UI | 不重复实现参数范围、曲线算法、渲染逻辑或文件锁 |

**并发、原子提交与崩溃恢复（定义错误于无形）。** `.photoproj` 是目录包，提交时严格按以下顺序执行：
1. 获取 `.photoproj/.lock` 排他锁。
2. 在 `manifest.currentRevision` 及以前的历史中查找 `requestId`，再做 `baseRevision` CAS。若同 `requestId` 且规范化载荷哈希一致，返回原始提交回执（`idempotentReplay: true`，退出码 0）。若已提交的 `requestId` 对应不同载荷，返回冲突（退出码 6）。
3. 校验 `baseRevision == currentRevision`，不等则返回版本冲突（退出码 6）。
4. 先把新的 `history/rev-NNNNNN.json` 与 LUT 写入并 `fsync`，最后把 `manifest.json.tmp` 原子重命名覆盖 `manifest.json`。若清单更新失败，历史列表和幂等查询会跳过超出当前版本的历史文件。只要基础版本仍然匹配，同一请求即可重试提交。

<a id="providers"></a>

## 05　多协议 AI 接入、网页订阅 / Coding Plan 与外部 Agent（重点持续维护）

在横向调研 OpenCode、Kimi Code、ZCode、pi（`pi-mono`）、oh-my-pi 与 oh-my-opencode（`omo`）之后，项目把大模型订阅、Coding Plan 与网页登录正式列为长期重点维护能力，所有配置统一收口于单一真相源 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json)，并配套双语文档 [AI 订阅与 Coding Plan 接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md) / [English](../guides/ai-providers-and-subscriptions.md) 与自动校验脚本 [verify_provider_catalog.py](../../scripts/verify_provider_catalog.py)：

1. **三线协议 + 正交鉴权引擎（`crates/lumasway-ai`）**：
   - **网页版订阅登录（Browser PKCE 与 RFC 8628 设备码）**：支持 **ChatGPT Plus/Pro（Codex PKCE 网页登录）**、**GitHub Copilot 订阅（设备码 + `/copilot_internal/v2/token` 会话令牌自动换取与刷新）**、**Kimi Code 订阅（中国区/国际区设备码或专用 Key）**、**Qwen OAuth（设备码 + PKCE + 动态 `resource_url`）** 与 **OpenRouter 官方 PKCE 网页登录**。支持本地回环自动回调与 SSH/无头 `--manual` 粘贴回调双模式。
   - **官方 Coding Plan 套餐专用端点**：内置 **智谱 GLM Coding Plan（中国区）/ Z.AI Coding Plan（国际区）**、**MiniMax Coding Plan（中国区/国际区 Anthropic 兼容）**、**阿里云百炼 Coding Plan（中国区/国际区）** 与 **火山引擎方舟 Coding Plan**，与按量开放平台端点严格区分，防止扣错余额。
   - **开放平台 API 与本机离线**：保留并扩展 **GLM**、**DeepSeek**、**MiniMax**、**Kimi**、**OpenAI**、**Anthropic 控制台 API（Messages 协议）**、**Google Gemini**、**OpenRouter**、**Ollama（本地离线）**、**Custom OpenAI-Compatible** 与 **Custom Anthropic-Compatible**。
   - **合规与条款红线**：对明确禁止第三方客户端复用消费级 OAuth 的服务（如 Anthropic Claude Pro/Max、Google Gemini CLI / Antigravity），绝不伪造消费级客户端，而是在目录 `advisories`、CLI 与界面中透明引导走官方 CLI + `lumasway mcp` 外部 Agent 模式或官方 API Key。
2. **持续维护治理机制**：
   - 凭据统一存储于系统 Keychain 或 `0600` 权限原子写入的 `~/.config/lumasway/auth.json`，永不进入日志、命令行参数或 `.photoproj`。
   - 每 30 天或厂商更新端点/条款时执行 `python3 scripts/verify_provider_catalog.py`（静态与 30 天新鲜度门禁）与 `--check-live`（零凭据 TLS/HTTP 可达性探测），并将校验接入 `scripts/verify_repo.py`。
3. **外部 Agent 直接驱动（MCP + CLI + Skill）**：用户无需在弄影里二次填 Key，直接让 Claude Code、Codex、Gemini CLI、OpenCode、pi 或 Antigravity 通过 `lumasway` CLI、`lumasway mcp` 和 `skills/lumasway/SKILL.md` 调用本地引擎修图。

**无状态单轮规划。** AI 修图采用无状态单轮上下文：每次把“当前完整配方 + 图像直方图/分位数与画面诊断 + 带可读名称的本地 LUT 目录 + 可选的当前已渲染 1024px 去元数据预览图 + 用户自然语言意图”发给模型，模型输出结构化 `EditPlan` 和对应语言的白话解释。不把多轮聊天历史塞进 `.photoproj`。

<a id="recipes"></a>

## 06　编辑契约、操作目录与双层体验

所有参数由 `lumasway-contract` 单源声明，包含稳定 ID、层级（`basic` / `pro`）、单位、默认值、合法范围、适用输入（`all` / `rawOnly` / `rasterOnly`）、强度插值模式（`linear` / `curvePoints` / `discrete` / `lutBlend`）和中英文标签与白话解释。

| 操作族 | v1 稳定 ID 与值域 | 受众层级 |
| :--- | :--- | :--- |
| 光影（Light） | `light.exposure`（-5..+5 EV）、`light.contrast`（-100..+100）、`light.highlights`（-100..+100）、`light.shadows`（-100..+100）、`light.whites`（-100..+100）、`light.blacks`（-100..+100） | 前 4 项 Basic，黑白场 Pro |
| 色彩（Color / WB） | RAW：`wb.kelvin`（2000..12000 K）、`wb.tint`（-100..+100）；光栅图：`color.warmth`（-100..+100）、`color.tint`（-100..+100）；通用：`color.vibrance`（-100..+100）、`color.saturation`（-100..+100） | `warmth` / `vibrance` Basic，其余 Pro |
| 曲线与细节 | `curve.master`（2..32 个 `[0, 1]` 控制点，校验层要求 `x` 严格递增，内核层仍保留上游重复点防退化测试）、`detail.sharpness`（0..100） | Pro |
| 风格 LUT | `look.lut`（`{"sha256": "...", "strength": 0.0..1.0}`，可配名称元数据供人/AI 识别） | Basic（经预设）/ Pro（自导 `.cube`） |
| 几何（Geometry） | `geometry.rotate90`（0/90/180/270）、`geometry.crop`（旋转后归一化 `[0,1]` 矩形 `x,y,width,height`，满足 `width>0, height>0, x+width<=1, y+height<=1`） | Basic / Pro |

`EditPlan` 支持 `set` 和 `reset` 两种确定性操作，支持按 `strength`（0.0..1.0）从当前配方平滑插值到目标计划：

```json
{
  "schemaVersion": 1,
  "assetId": "asset-01",
  "baseRevision": 0,
  "requestId": "edit-001",
  "summary": "提亮暗部并压住高光天空，整体偏冷通透",
  "operations": [
    {"op": "set", "id": "light.exposure", "value": 0.35},
    {"op": "set", "id": "light.highlights", "value": -24},
    {"op": "set", "id": "light.shadows", "value": 28},
    {"op": "reset", "id": "look.lut"}
  ]
}
```

<a id="cli"></a>

## 07　业界主流 CLI、MCP 与 Agent Skill 契约

**打包与安装。** macOS 将签名后的 `lumasway` 二进制内置于 `LumaSway.app/Contents/Helpers/lumasway`，提供一键软链至 `/usr/local/bin/lumasway`（对齐 VS Code、Ghostty、Xcode 工具链做法），确保 GUI 与 CLI 共享同一签名包、公证票据和契约版本；Windows 与 Linux 直接分发同源 Rust 原生可执行文件。

| 子命令组 | 能力与接口承诺 |
| :--- | :--- |
| `lumasway schema`、`lumasway doctor`、`lumasway licenses` | 输出完整参数/预设/错误码 JSON Schema、离线环境诊断、离线第三方开源声明与许可文本。 |
| `lumasway project create`、`lumasway project relink`、`lumasway inspect` | 创建项目（支持 `--portable` 拷贝原片）、按原片 SHA-256 重连迁移文件、查看当前完整配方、LUT 列表、输入分类、只读状态及 `--include-stats` 画面诊断。 |
| `lumasway compare`、MCP `compare_grading` | 本地对照当前成片、参考照片和可选候选方案，给出影调分位数、分明暗色相分布及指定区域的 Lab D65 读数。支持计划强度和基线修订校验，比较过程只读。 |
| `lumasway lut import`、`lumasway lut list`、`lumasway preset list`、`lumasway preset apply` | 校验并内容寻址登记 `.cube` LUT（可加 `--name` 便于人与 AI 识别）；列出并应用带 `--strength` 的内置风格预设。 |
| `lumasway recipe validate`、`lumasway recipe apply`、`lumasway history list|undo|redo` | 校验配方或计划；支持 `--dry-run`、`--strength`、`--plan -`（stdin）；幂等 CAS 提交；完整历史列出、撤销与重做。 |
| `lumasway preview`、`lumasway export` | 渲染当前状态或未提交的 `--plan` 预览图；导出 JPEG/PNG/16 位 TIFF/WebP，支持 `--quality`、`--max-edge`、`--color-space srgb|display-p3`、`--overwrite`，永远禁止覆盖原片与项目目录。 |
| `lumasway provider list`、`lumasway provider test`、`lumasway auth login|status|logout`、`lumasway ai plan` | 列出开放平台/Coding Plan/网页 OAuth 服务商与合规提示、零发图连接探测、浏览器 PKCE / 设备码 / stdin 密钥登录与登出、生成不直接提交的 `EditPlan`（支持 `--input-mode summary|preview`、`--allow-media-to <profile>`、`--reference <path>`，离线可用 `--profile mock` 演练）。 |
| `lumasway mcp` | 启动 stdio 换行分隔 JSON-RPC 2.0 MCP 服务器，向 Claude Code / Codex / Antigravity 暴露只读与写入工具，日志只写 stderr。 |

**机器契约与稳定退出码。** `--json` 时 stdout 恰好输出一份 UTF-8 JSON 信封（`schemaVersion`、`ok`、`requestId`、`result` 或 `error{code,message,retryable}`）。退出码定义：`0` 成功、`1` 未预期内部错误、`2` 输入或 Schema 错误、`3` 格式/能力不足或高版本只读项目、`4` 凭据或权限失败、`5` 网络超时或限流、`6` 版本或幂等冲突、`7` 文件或渲染失败、`8` 隐私或媒体授权策略拒绝。

<a id="commerce"></a>

## 08　密钥、隐私、许可与发布

- **密钥隔离**：macOS/iOS 按服务商与端点在系统钥匙串保存 API Key。CLI 支持服务商专用环境变量、命名连接的 `--credential-env`、OAuth 或 stdin 本机存储。密钥绝不落入命令行参数、日志、项目包或模型提示词。
- **隐私边界**：手动修图、本地 CLI 与本地 MCP 100% 离线零外发。AI 图片模式默认发送重编码的长边 1024px sRGB 缩略图，彻底剥离 EXIF、GPS、文件名和本地路径；CLI 发送图片必须显式传入 `--allow-media-to <profile>`。
- **许可与商业分发**：项目自有代码采用 Apache-2.0（见根目录 [LICENSE](../../LICENSE)），随包附带 [THIRD_PARTY_NOTICES](../../THIRD_PARTY_NOTICES) 及 `LICENSES/` 原文，App“关于”页与 `lumasway licenses` 离线可读同一份声明。

<a id="work"></a>

## 09　开源测试评测体系与里程碑任务

**四层开源质量与画质评测体系：**
1. **数学与契约不变量**：LightCraft 单调曲线向量、craft-libs 2³/17³/33³/65³ LUT 向量、恒等旁路、原片 SHA-256 守恒、并发/幂等/崩溃恢复回归。
2. **多厂商开源 CC0 RAW 样本库**：维护 [fixtures/raw-corpus.json](../../fixtures/raw-corpus.json) 与按需下载脚本 `scripts/fetch_raw_corpus.py`，覆盖 `raw.pixls.us` 的 Sony ARW、Canon CR3、Fujifilm RAF（X-Trans）、Nikon NEF（Lossless 与 HE）、Olympus ORF、Apple ProRAW DNG、Google Pixel DNG、Hasselblad DNG、DJI DNG。
3. **多格式与客观画质指标**：在 `lumasway-color` 内置 **CIEDE2000 ΔE**、**PSNR** 和 **SSIM**，结合 ColorChecker Classic 24 色卡校验色彩准确度，并支持对接 **MIT-Adobe FiveK** 通用修图评测流程。
4. **AI 修图质量回归**：20 条中英文自然语言修图用例固定采样温度运行，区分机械合法率（要求 20/20）与摄影复核人方向确认率（要求 ≥18/20）。

| 任务 | 阶段与依赖 | 核心交付 | 状态与完成条件 |
| :--- | :--- | :--- | :--- |
| T01a · 仓库与授权基线 | M0 | 独立仓库、`LICENSE`（Apache-2.0）、架构文档、上游锁定与扩展 RAW 清单 | 已完成并脚本核验 |
| T01b · 上游源码原样快照 | M0 · T01a | 原样导入 LightCraft `spline.rs` 与 craft-libs `lut.rs`，登记 `importedSourceFiles` | 本轮启动，先原样提交再适配 |
| T02 · 契约与双层体验目录 | M0–M1 · T01b | `lumasway-contract`：中英文 Basic/Pro 目录、预设、强度插值、JSON Schema | 本轮实现并通过单元测试 |
| T03 · 色彩引擎与评测指标 | M0–M1 · T01b | `lumasway-color`：单调曲线、3D LUT、Linear Rec.2020、Filmic 分流、CIEDE2000/PSNR/SSIM | 本轮实现并通过数值测试 |
| T04 · 影像引擎与项目存储 | M1 · T02、T03 | `lumasway-imaging`（多格式解码/分析/CPU 渲染/导出）与 `lumasway-store`（锁/幂等/原子提交） | 本轮实现并通过端到端回归 |
| T05 · AI 顾问、CLI、MCP 与 Skill | M1 · T04 | `lumasway-ai`、`lumasway-cli`（含 `lumasway mcp`）与 `skills/lumasway/SKILL.md` | 本轮实现并实跑全链路 |
| T06 · RAW 引擎深化与 `wgpu` 加速 | M2 · T04 | 接入 `lightcraft-raw`（含 Apple `CIRAWFilter` 可选回退）与 `wgpu` GPU 管线，跑齐 10 厂商 CC0 矩阵 | CPU/GPU 显示域误差 ≤0.002 |
| T07 · 跨语言桥接与 macOS 双语 App | M2 · T05、T06 | `lumasway-ffi` 与 `Apps/Mac/` 原生 SwiftUI 双层界面（中英双语、滑块 ≤33ms、内置 CLI） | 干净 Mac 离线/BYOK/VoiceOver 全通 |
| T08 · 跨平台扩展与发布候选 | M3 · T07 | iOS/Windows/Android 探针、多厂商真 Key 与订阅 20 条评测、双语手册、公证打包与回滚流程 | 通过第 10 节全部发布门槛 |
| T09 · 订阅/Coding Plan/网页登录持续维护（重点） | 长期滚动 · T05 | 维护 `knowledge/provider-catalog.json`、三协议传输、PKCE/设备码登录、macOS/iOS 界面与 `verify_provider_catalog.py` 30 天例行复核 | 每次变更过 `cargo test`、`swift test` 与 `verify_repo.py`；受限消费级订阅均明确分流至 MCP |
| T10a–d · 无模型选片与分类 | T04、现有导入目录，T05 仅复用 CLI/MCP | 来源隔离 → 跨组查重与序列保护 → 局部质量比较与组合筛选 → 配额候选 | [§11 任务与实验](#photography-roadmap)，已接通只读清单，真实拍摄评测待补 |
| T11、T12 · 组照调色与构图 | T02–T04，可从手选图启动 | 复用可比样区、光线分类、线段和色彩布局 | 按 §11.4 分项验收。已接通手选组、曝光适配、色彩布局和意图建议，见[首轮实测](macos-ui-verification.md#series-verification)。实拍盲评待补 |

iOS 交互提案与原型见 [弄影 iOS 产品与交互设计](ios-app-design.zh-CN.md) / [English](ios-app-design.md)。原生首版见 [运行说明](../../Apps/iOS/README.zh-CN.md) 和 [iOS 验证记录](ios-verification.md)。

T07 macOS 暗房改版（2026-12-12）从四款编辑器的操作研究出发，后续加入 [Phos][S30] 源码调研，先解决画布、面板、候选与导出的一致性，再完善精调、预设和项目恢复。详见 [调研与实施计划](macos-studio-plan.zh-CN.md) / [English](macos-studio-plan.md)。新增或调整 Mac 控件时，按[界面设计规范](macos-studio-plan.zh-CN.md#mac-ui-rules)核对用色和图标，实测结果归入[本机验收](macos-ui-verification.md#mac-monochrome)。

macOS 主流程为先导入，再从图库挑出要精修的照片。大图默认显示直方图、清晰度、对焦信息和拍摄参数，提供有实测依据的同组推荐。按星级筛选，点爱心加入「已选照片」，从该虚拟文件夹进入暗房。待删除标记只在本次运行有效，完成选片时单独核对原片和配对文件。存储卡和文件夹的导入前预筛另有入口，可分组对照并确认复制。结合 Capture One 的 Importer、Cull 和主 Viewer 研究，具体决策、平台边界与实现验收见 [批量导入与选片设计](batch-import-culling-design.zh-CN.md#capture-one-culling) / [English](batch-import-culling-design.md#capture-one-culling)。

iOS 相机导入作为项目库的次级入口。首个真机目标为 Sony α7C II，利用同一 Wi‑Fi 中的 FTP 发送原始 ARW 和 JPEG，优先用被动模式，也支持 IPv4 主动模式，接收后由用户确认创建项目。真机验收需覆盖同网连接、单张与批量原片、传输中断后重试，以及与存储卡原片逐字节一致。其他品牌按机型与固件逐一验证。 [相机设置与导入流程](../../Apps/iOS/README.zh-CN.md)

<a id="acceptance"></a>

## 10　验收门槛与性能预算

| 验收项 | 实测方法 | 通过条件 |
| :--- | :--- | :--- |
| 原片保护与幂等恢复 | 并发写入、重发相同 `requestId`、同 ID 不同载荷、磁盘故障模拟、高版本项目打开 | 原片 SHA-256 永不变；重放返回历史回执；载荷变更报退出码 6；高版本只读打开不破坏文件 |
| 多格式与色彩一致 | JPEG（sRGB/P3/EXIF 旋转/无 ICC）、PNG、16 位 TIFF、WebP 与 CC0 RAW 矩阵；GUI/CLI 同图同配方比对 | 整数输出逐像素一致；GPU 相对 CPU 在显示域 sRGB `[0, 1]` 最大绝对通道差 ≤0.002；强度 0 与恒等曲线严格旁路 |
| 交互响应与导出预算 | M1 / 16 GB 参考机，24 MP RAW，长边 2048 预览与全尺寸导出 | **GUI 拖动滑块（暖 GPU 纹理）p95 ≤33 ms**；CLI `preview` / 缓存未命中 p95 ≤300 ms；冷开首帧 ≤4 s；16 位 TIFF 全尺寸 ≤20 s、峰值内存 ≤3 GiB |
| 客观画质与 AI 回归 | ColorChecker CIEDE2000 ΔE、SSIM、FiveK 抽样；20 条中英文 AI 用例固定温度测试 | 语法与值域合法率 20/20；摄影复核人确认方向正确 ≥18/20；离线与隐私用例零外发、无 GPS/路径泄露 |
| 批量选片 | 用旅行、风光、街景、建筑或静物样片验证导入、选片、重启恢复和暗房切换。另测导入前同组比较、断点恢复和确认复制 | 导入不自动加入已选，移出已选保留导入记录和项目。文件操作只在用户确认后执行。核对同组推荐、确切星级筛选、爱心与待删除互斥，未删除原片哈希保持一致。永久删除须二次确认。GUI、CLI 与 MCP 复用相同输入时核对共享结果。 [详细场景](batch-import-culling-design.zh-CN.md#capture-one-culling) |
| 无模型选片与分类（T10 发布前） | 禁用模型，分别加载干净目录和含旧 Vision 结果的目录。用同批输入复跑 Mac、CLI、MCP | 模型调用与外发均为零。相同可用输入下推荐与筛选一致，未知可查，锁定片和受保护序列无损。按[专项实验](computational-photography.zh-CN.md)报告准确率、覆盖率与资源开销 |
| Mac 界面一致性 | 用内置样片切换明暗外观、中英文、基础与专业模式，选中 HSL 绿色通道，再检查曝光调整与复原 | 操作状态用黑白灰，同一功能图标一致。彩色信息能对应到照片、测量值、可调颜色或已分配的色标。[复核步骤](macos-ui-verification.md#mac-style-checks) |
| 打包与双语交付 | 干净机器安装运行中英文界面、手册示例、`lumasway` CLI 与 `lumasway mcp` | `lumasway --help`、`schema`、`mcp`、`licenses` 全通，双语文本无漏译与占位符错误 |

**提交故障回归（2026-12-06，macOS 26.6.2 arm64，Rust 1.100.1）。** 在临时栅格项目中用同名目录阻断 `manifest.json.tmp` 写入。历史文件已生成时，提交返回 I/O 错误，当前版本和历史列表仍停在 0。移除故障后，以同一 `requestId` 重试将曝光值 `0.4` 写入版本 1，再次发送返回版本 1 的幂等回执。[存储层回归测试](../../crates/lumasway-store/src/lib.rs)

**ICC 回归（2026-12-06，macOS 26.6.2 arm64，Rust 1.100.1）。** 合成 RGB16 TIFF 验证 sRGB 默认值、Display P3 原色和自定义线性传递曲线。对两个目标色域直接读取 TIFF IFD 和像素，确认三个通道均为无符号 16 位、ICC 标签 34675 的类型为 `UNDEFINED`，编码样本与渲染结果逐值相等。重开图像后，测试色块在 Linear Rec.2020 中的逐通道误差小于 `0.0003`。用附有系统 Display P3 ICC 的合成 PNG 走 CLI，macOS `sips` 分别识别出导出 TIFF 的 sRGB 和 Display P3 配置文件及 16 位样本。[ICC 回归测试](../../crates/lumasway-imaging/tests/icc_color_management.rs)

**参考图仿色验收（2026-12-06，macOS 26.6.2 arm64，Rust 1.100.1，合成栅格与本地 mock）。** 4 个 sRGB 色块验证明暗分段、中性比例和色相分桶。用合成 PNG 执行 CLI 和 stdio MCP 对照，结果一致。全去饱和候选的中间调为中性，过期配方返回退出码 6。用两组色阶生成的 JPEG 跑通双语指南的五条命令，得到 50% 强度候选报告和 PNG 预览，原片字节与项目版本保持一致。本次仿色验收使用栅格图和离线替身响应。 [影像统计](../../crates/lumasway-imaging/src/grading_scope.rs) · [CLI/MCP 共用入口](../../crates/lumasway-cli/src/compare.rs) · [端到端测试](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs) · [AI 提示](../../crates/lumasway-ai/src/lib.rs) · [调色知识库](../../knowledge/grading-styles.json) · [Agent Skill](../../skills/lumasway/SKILL.md) · [双语练习](../guides/color-grading-first-principles.zh-CN.md#reference-grading) / [English](../guides/color-grading-first-principles.md#reference-grading)

**正课核验与成对取样验收（2026-12-06，macOS 26.6.2 arm64，Rust 1.100.1）。** 正课第 2–46 项通过官方字幕逐节定位要点，第 31、32 项另看实际画面。两块黑白合成像素验证线性平均后编码得到 sRGB `≈0.7354`，对应 `L*≈76.07`。用合成 PNG 验证不同位置的样区可以比较，越界矩形返回退出码 2，旧版候选仍返回退出码 6。CLI 和 stdio MCP 的采样报告一致。用两张合成 JPEG 跑通双语示例的当前图、参考图和 50% 强度候选取样，原片字节与项目版本保持一致。 [逐节核验表](../guides/thomas-color-course-audit.md) · [区域取样示例](../guides/color-grading-first-principles.zh-CN.md#paired-sampling) · [影像取样实现](../../crates/lumasway-imaging/src/grading_scope.rs) · [CLI/MCP 共用入口](../../crates/lumasway-cli/src/compare.rs) · [端到端测试](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs)

**仿色取样与 ICC 联合验收（2026-12-06）。** 对 RGB 编码值相同的未标记 PNG 和带 Display P3 ICC 的 PNG 进行成对取样，确认两者在 sRGB 成片上得到不同的 Lab D65 读数。原片哈希和项目版本保持一致。

**多协议订阅、Coding Plan 与 BYOK 工程改造验收（2026-12-06，macOS arm64，本地回环替身服务 + Rust/Swift 实测）。** 新增单一真相源 `knowledge/provider-catalog.json`（28 个服务商含 ChatGPT Codex PKCE、GitHub Copilot 设备流、Kimi Code、Qwen OAuth、OpenRouter PKCE、GLM/Z.AI/MiniMax/百炼/火山方舟 Coding Plan、Anthropic 控制台、Gemini、硅基流动、Groq、xAI、Ollama 与 LM Studio，外加 3 条合规提示）。通过本地回环 HTTP 替身验证 OpenAI Codex Responses SSE + JWT `chatgpt-account-id` + Token 用量统计、Anthropic Messages `x-api-key` + Token 用量、OpenRouter PKCE 换 Key + `0600` 原子 `auth.json` 落盘与零明文泄露、GitHub Copilot 设备流 + `/copilot_internal/v2/token` 会话换取、Kimi Code `X-Msh-Device-Id` / `User-Agent` 探测，以及参考 Cherry Studio / Chatbox / BoltAI / TypingMind / Zed / Cline / Continue 落地的 `#` 原样 URL 路径预览、命名连接配置（`provider profile`）、`/models` 视觉能力推断、本机 Ollama/LM Studio 自动探测与密钥前缀误贴提示。验证 `lumasway auth`、`lumasway provider list|test|models|local|profile`、macOS SwiftUI FFI 桥接及 `verify_provider_catalog.py --check-live` / `verify_repo.py` 全通过。本次网络协议与 OAuth 握手使用本地回环替身服务，线上真实订阅账户仍需按厂商分别核验。 [单一目录](../../knowledge/provider-catalog.json) · [双语指南](../guides/ai-providers-and-subscriptions.zh-CN.md) / [English](../guides/ai-providers-and-subscriptions.md) · [校验脚本](../../scripts/verify_provider_catalog.py)

**原生推理接入与凭据隔离验收（2026-12-07，macOS 26.6.2 arm64）。** Rust 服务商目录、鉴权和请求适配各自独立，App 与 CLI 通过同一内核直接调用服务商。CLI 使用临时凭据文件、合成 Key 和回环 HTTP 服务，验证命名连接只发送引用的凭据、地址改动不会沿用旧凭据、内置服务商拒绝改用其他端点。将凭据文件替换为无效内容后，本机模型查询仍完成且未附带鉴权头。Rust 工作区 68 项、macOS Swift 桥接 1 项及目录与仓库检查均通过。重新构建并替换 `/Applications/LumaSway.app` 后，严格签名校验通过，App 已启动，内置 CLI 返回 `2026.12.07` 目录的 28 个预设。真实账号验证仍按厂商单独记录。 [本地回环测试](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs) · [iOS 验收](ios-verification.md)

**回环凭据用例复测（2026-12-07，macOS arm64）。** CLI 测试明确设置接入连接的阻塞读取模式，并保留请求头超时。Rust 工作区顺序运行 71 项全部通过，包含授权头隔离。 [回环验证](ios-verification.md#loopback-credential-fixture)

**v0.2.1 发布验收（2026-12-08）。** macOS 26.6.2 arm64 上，Rust 工作区 88 项测试通过，Clippy 全目标零警告。macOS Swift 测试在 Debug 和 Release 各通过 9 项。iOS 26.5 模拟器通过 3 项服务商端点、浏览器授权配置及钥匙串隔离回归。服务商目录校验覆盖 29 个配置与 3 项政策提示，仓库来源与文档检查通过。协议测试使用本机替身和合成凭据。CLI 回归覆盖裁剪、旋转、源 EXIF 回读及流式输出。iOS AppStore 专项测试验证内置顾问及外部入口限制。[Mac 安装与导出验收](macos-ui-verification.md) · [iOS 验收](ios-verification.md) · [双语发布说明](../../CHANGELOG.md)

<a id="photography-roadmap"></a>

## 11　摄影工作流拓展计划（2026-12-13）

**目标。** 让摄影爱好者能从一次拍摄中选出值得精修的照片，修好一张后把风格带到同组照片，最后编排、导出并复盘。先验证三个问题：能否缩短选片时间且少漏掉好照片？能否减少逐张重复调色？评片建议能否帮助用户做出具体的编辑或拍摄决定？

**起点与范围。** v0.3.2 已有[同组推荐与 RAW+JPEG 配对](batch-import-culling-design.zh-CN.md)、[题材检索、多图比较、对色和局部调整](../guides/studio-tools.zh-CN.md)、[色彩测量与参考图取样](../guides/color-grading-first-principles.zh-CN.md#paired-sampling)。后续沿用单图 `.photoproj` 和版本化配方，以清单关联多张照片。检索和编排限于用户选定的拍摄、目录或项目。专业图库、商业交付和人像精修仍按[第 01 节](#scope)排除，AI 生图、生成式移除与扩图均不属于产品范围。

**技术路线。** [无模型计算摄影调研](computational-photography.zh-CN.md) / [English](computational-photography.md) 汇总论文、技术文档、开源实现、摄影工程博客和本机复现。先把“拍摄顺序”“画面相似”“技术质量”和“用户取舍”分别记录。举例来说，街拍途中两次经过同一橱窗，时间轴保留两次经过，按图检索能找到两组，行人位置变化单独展示。摄影者决定哪一个瞬间值得留下。

### 11.1　首个贯通场景与近期任务

用一次街拍检验完整流程。用户希望从 786 张照片中挑出 30 张精修，再选 9 张展示，要求色彩克制、保留现场光。系统先给出可替换的候选，用户确认后按光线分组，每组修一张代表作。逐张预览时优先显示偏差较大的照片。最终由用户决定顺序和导出范围。这里的数量是示例，用户可自行指定。

| 优先顺序与依赖 | 首批交付 | 用户保留的决定 |
| :--- | :--- | :--- |
| T10 无模型选片与分类 · T04、现有导入分组 | 在同组清晰度、曝光和对焦证据上，增加重复构图、内容差异与后期潜力提示。分列技术质量、画面变化和推荐理由，支持限定张数、每场景配额及备选帧。 | 可锁定必留片、替换推荐、查看漏选。仅生成候选清单，不自动评级、收藏、移动或删除。 |
| T11 组照一致性调色 · T02–T05、参考图对色 | 从手选照片或 T10 清单开始，按光线分组。每组指定代表作，分开处理共享的风格与逐张曝光、白平衡。输出逐张配方、前后预览和待复核列表。 | 可调整分组、锁定参数、保留刻意差异、跳过单张。确认后按项目写入，可追踪和撤销本批改动。 |
| T12 摄影评片与色彩构图 · T03–T05，可与 T10 并行 | 从主体、构图、光线、色彩、时机和表达评片。先做明暗块面、边缘干扰、点睛色位置与面积、冷暖分布。分别给出画面证据、可预览的编辑建议和下次拍摄建议。 | 可指定纪实、极简等意图并拒绝建议。只有统计量时不推断人物动作、主体身份或叙事。 |

**实现进度（2026-12-14）。** [T10a–d 首轮实现与验收](batch-import-culling-design.zh-CN.md#shoot-review)覆盖独立测量、跨组指纹检索、平移验证、创作序列提示、分区细节与噪声、分类及配额清单。Mac 图库、导入前工作台、CLI、MCP 使用同一 Rust 报告。现阶段保持按需打开，保留原有封面推荐。下一轮先用独立拍摄集校准，再评估尺度和旋转匹配、RAW 传感器通道、精细运动差异、逐张标签修正及模型调用计数。

**按图检索、组照和构图（2026-12-14）。** [操作与契约](../guides/series-review.zh-CN.md)覆盖配色与布局检索、手选同光线项目、指定样区适配、逐项重试和撤销、构图测量及建议预览。[工程验收](macos-ui-verification.md#series-verification)与实拍标注、返工计数和盲评分别记录。下一步用独立实拍组校准并验证自动分组。

**T10 实施顺序。** T10a 先行，T10b 与基础属性筛选可并行。跨帧比较依赖 T10b，最终重排依赖可比测量。

| 任务 | 可独立复核的交付 | 保护条件 |
| --- | --- | --- |
| T10a 来源隔离 | 分离模型与经典测量缓存，重建无模型基线，记录输入类型、区域、尺度、版本和未知原因 | 不沿用模型派生的封面、场景或眼部读数，保留人工标记 |
| T10b 重复与序列识别 | 保序分组之外建立文件副本、相似构图、同机位变化关系。识别连拍、包围、全景、焦点序列与延时候选 | 相似不等于可删除。匹配失败保留原组，创作序列整体复核 |
| T10c 局部质量 | 同区域多尺度锐度、噪声、运动差异、预览剪切与 RAW 通道饱和分列 | 浅景深、剪影和摇摄允许例外，不把缺测计作零分 |
| T10d 分类与清单 | 焦段、时刻、画幅、明暗、配色、留白、线条、相似机位与手动标签可组合、保存、纠正。按锁定、组覆盖、差异和配额生成可替换清单 | 不推断人物身份或语义。未知单列，冲突提示，变更配额无需重新解码 |

T11 可独立从「已选照片」启动。先用用户指定的分组和代表作验证逐张适配，再评估自动分组。对比同一场景的可比样区，保留日落、蓝调时刻和室内暖光之间的差异。T12 先验证同一色卡在不同位置如何影响视觉重心，再扩展至引导线、消失点和裁切候选。审美判断单独标注，避免用单一总分淘汰照片。

### 11.2　建议版本顺序与后续方向

以下为候选排期，尚未承诺版本或发布日期。第 09 节的基础工程和第 10 节的发布门槛继续有效。

| 建议阶段 | 重点 | 进入下一阶段前要验证的结果 |
| :--- | :--- | :--- |
| v0.4 | T10a–b、T10c–d 首批实验与 T12 色彩布局 | 跨组找回副本，分类可复算，同组候选可解释、可替换，评片区分实测与推断，建议可对比。 |
| v0.5 | T11 组照调色 | 跨光线逐张适配，异常可复核，中断后可恢复。 |
| v0.6 | 本地批次与任务调度 | 先由 GUI 和 CLI 独立串联导入、选片、评片、调色、复核和导出。保存阶段结果，重试不重复提交。 |
| v0.7 | 按图检索与局部蒙版 | 扩展 T10d 的颜色、布局和几何检索，加入选区查询。用色距、亮度范围、边缘与笔刷细化蒙版，记录边界误差。 |
| v0.8 | 个人规则与多参考图统计 | 用户手选参考组，查看参数中位数与分位范围，自行保存筛选规则。档案仅存本地，可查看、修正、停用和清除，可绕过偏好探索新风格。 |
| v0.9 | 组照策展与摄影叙事 | 先支持联系表、排序和九宫格，核对重复画面、开场与收尾、色彩节奏和输出顺序，再评估摄影小册子与 PDF。 |
| v1.0 | 完整流程与发布复核 | 用同一批原片复跑从导入到导出的全流程，核对画质、性能、跨入口一致性、失败恢复和双语交付。 |

**2026-12-24 · 多参考图首轮。** [风格对比](../guides/style-review.zh-CN.md)已支持内置风格场景检查、建议强度、局部细节复测、单组参考统计、组照成片检查和本机排序。统计的是成片读数，未反推参考作者的参数。个人筛选规则与自动学习不在本轮范围。[验收与限制](style-review-verification.md)

**计算摄影的后续依赖。** 先用 T10b–c 的配准与变化区验证同曝光降噪，再试包围融合。T11 复用对应样区，T12 复用布局和长线方向。序列识别可先独立交付，合成须另验多输入溯源和失败回退。 持续推进 RAW 解码、色彩准确性和 GPU 性能。优先评估高 ISO 降噪、自动地平线与透视校正、局部蒙版和包围曝光合成。多帧堆栈、焦点合成、全景拼接、延时去闪烁与超分辨率按样片和资源预算逐项立项。用细节损失、重影、边缘伪影、耗时和峰值内存决定是否进入产品。

### 11.3　摄影 Skill、知识库与执行边界

- 以 [LumaSway Skill](../../skills/lumasway/SKILL.md) 为总入口，首批拆分选片、评片、色彩构图和组照调色。每项写明适用场景、输入证据、决策依据、可用 CLI/MCP 工具、保护条件和验收方法。
- 从[调色第一性原理](../guides/color-grading-first-principles.zh-CN.md)与[风格知识库](../../knowledge/grading-styles.json)延伸到曝光与光线、构图与视觉感知、题材选片、组照叙事和输出。双语教材与结构化规则共用来源，沿用已有参数护栏。
- T10–T12 的测量、分类、检索、排序和预览由本地 Rust 与显式规则完成。Skill 可选调用同一契约。不得使用模型补齐缺失值，不依赖 Apple Vision、学习型特征或外部服务。
- 批次清单关联照片标识、输入类型、项目基线版本、代表作、候选差异、用户决定和提交回执。重试跳过已成功项，版本冲突暂停该项复核，撤销时保护后续手动编辑。

### 11.4　近期任务验收方案（部分实测）

| 任务 | 输入与对照 | 验收方法 |
| :--- | :--- | :--- |
| T10a–b | 旧缓存、缺时间、多机错时、A–B–A 副本、重复窗格、焦点包围与全景 | 检查无模型执行、保序和跨组关系。分别报告候选召回、误合并及序列分类 F1。 |
| T10c–d | 夜景噪声、浅景深、摇摄、同色异景与同景异色 | 同覆盖率比较局部清晰偏好一致率。逐类报告精确率、召回率、未知比例与前十检索命中率。 |
| T10 | 旅行、街拍连拍，含 RAW+JPEG、刻意运动模糊和无法分析的帧。摄影者先独立标记必留片。 | 同一选片配额下对照现有推荐，记录用时、必留片召回率、重复率与人工替换数。锁定片不得丢失，配额冲突须提示，无法分析不得判为废片。 |
| T11 | 同一地点日光、室内暖光和夜景，含曝光差异及有意剪影。对照直接复制代表作参数。 | 比较同场景指定样区的亮度与 ΔE00、人工返工张数及盲评偏好。检查锁定值、例外片和剪影。模拟中断、重试、版本冲突和撤销，确认无重复写入或后续编辑丢失。 |
| T12 | 色卡占比相同但点睛色位置不同的合成图、真实街景与仅统计量输入。 | 核对位置及面积，检查建议能否追溯到证据。摄影者逐条标记可采纳、需修改或依据不足。仅预览和拒绝均不改变项目版本。 |

先记录现有流程的基线，再据实测确定效率和审美指标门槛。每次验收记录样片授权、输入路径类型、环境、命令、结果与例外。GUI、CLI 和已有 MCP 入口用同一输入与固定候选复核共享数据、配方及渲染结果，检查原片 SHA-256 不变。平台专属能力列明替代路径。真实拍摄、合成样本与模型替身分开报告。

### 11.5　调研依据

算法选型、局限与对照见[无模型计算摄影研究](computational-photography.zh-CN.md)。下列材料仅用于理解工作流和用户需求。

[photo-skills](https://github.com/konanok/photo-skills) 提供转换、筛选、调色分工的参考。[Color Theory Photography](https://skilldb.dev/skills/photography-skills/color-theory-photography) 启发色彩关系与视觉注意力分析。[Apito 摄影工作流综述](https://apito.ai/en/blog/tools/photo-enhancement-skills-agents-apito/) 提供可复用创作步骤与组照输出案例。[摄影社区讨论](https://www.reddit.com/r/photography/comments/1lkayvc/how_do_you_think_ai_will_help_photographers/) 提出选片、检索与积压照片处理负担，作为待验证的需求线索。以上仅作产品调研，未引入代码、模型、素材或提示词。

## 资料索引

以下源码链接全部锁定至固定 commit SHA：

- **源码与授权**　[LightCraft v0.22.0][S01] · [LightCraft · controls.rs][S02] · [LightCraft · spline.rs][S03] · [LightCraft · Workspace][S04] · [craft-libs · lut.rs][S05] · [craft-libs · Cargo.toml][S06] · [LightCraft · NOTICE][S07] · [ArtCraft · Brand license][S08] · [Apache License 2.0][S09] · [LightCraft · LUT re-export][S26]
- **摄影工作流与暗房**　[Phos 5.0.2][S30] · [官网](https://zenodeng.com/)
- **RAW 与评测**　[LightCraft · RAW sample manifest][S10] · [Apple · CIRAWFilter][S11] · [MIT-Adobe FiveK][S27] · [raw.pixls.us][S29]
- **CLI 与 MCP**　[CLI-Anything][S25] · [CLI-Anything / HARNESS.md][S12] · [LightCraft · MCP][S13]
- **模型平台**　[Z.ai / BigModel][S14] · [BigModel API][S15] · [DeepSeek API][S16] · [MiniMax API][S17] · [Kimi API][S19] · [Apple Keychain][S21] · [App Review][S22] · [Notarizing macOS][S23]

[S01]: https://github.com/storytold/lightcraft/tree/84fad67b66816941bd8b35adf86f60ec5155413c
[S02]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/crates/develop/src/controls.rs
[S03]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/crates/color/src/spline.rs
[S04]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/Cargo.toml
[S05]: https://github.com/storytold/craft-libs/blob/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/crates/develop/src/lut.rs
[S06]: https://github.com/storytold/craft-libs/blob/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/Cargo.toml
[S07]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/NOTICE
[S08]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/docs/brand/LICENSE-brand.txt
[S09]: https://www.apache.org/licenses/LICENSE-2.0
[S10]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/xtask/src/raw_samples.rs
[S11]: https://developer.apple.com/documentation/coreimage/cirawfilter
[S12]: https://github.com/HKUDS/CLI-Anything/blob/34f519533bc175d2fe287ab8316b0dd99bb9cc43/cli-anything-plugin/HARNESS.md
[S13]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/docs/mcp.md
[S14]: https://zcode.z.ai/cn/docs/configuration
[S15]: https://docs.bigmodel.cn/cn/guide/start/quick-start
[S16]: https://api-docs.deepseek.com/zh-cn/quick_start/pricing/
[S17]: https://platform.minimax.cn/docs/api-reference/text-openai-api
[S19]: https://platform.kimi.com/docs/get-api-key
[S21]: https://developer.apple.com/documentation/security/keychain-services
[S22]: https://developer.apple.com/app-store/review/guidelines/
[S23]: https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
[S25]: https://github.com/HKUDS/CLI-Anything
[S26]: https://github.com/storytold/lightcraft/blob/84fad67b66816941bd8b35adf86f60ec5155413c/crates/pipeline/src/lut.rs
[S27]: https://data.csail.mit.edu/graphics/fivek/
[S29]: https://raw.pixls.us/
[S30]: https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04
