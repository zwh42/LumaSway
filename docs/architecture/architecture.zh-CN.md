# 弄影（LumaSway）软件架构设计

[English](architecture.md) · [返回中文主页](../../README.zh-CN.md) · [调色第一性原理指南](../guides/color-grading-first-principles.zh-CN.md) · [AI 订阅与 Coding Plan 接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md)

**更新日期** 2026-12-21 · **许可协议** Apache-2.0

本文档定义 **弄影（LumaSway）** 的跨平台软件架构。整体设计遵循 John Ousterhout《软件设计的哲学》核心原则（深度模块、信息隐藏、将复杂性下沉、把错误从接口中消除），并在严格核验开源许可的前提下，有选择地复用纯 Rust 开源影像项目 [LightCraft](https://github.com/storytold/lightcraft)（`MIT OR Apache-2.0`）与 [craft-libs](https://github.com/storytold/craft-libs)（`MIT OR Apache-2.0`）的成熟算法模块。

---

## 1. 架构目标与核心约束

1. **跨平台单一内核**：首发支持 Apple Silicon macOS（macOS 15+）与原生 `lumasway` CLI/MCP，同时为 iOS 27+、Windows 11+ 与 Android 14+ 保持统一的 Rust 内核边界。色彩科学、配方契约、非破坏性工程存储、AI 编排与参数校验全部下沉到 `crates/`，各平台仅保留轻量原生 UI 壳。
2. **深度模块优于浅包装**：每个 crate 暴露小而稳定的接口，隐藏底层复杂度。调用方（SwiftUI、CLI、MCP、未来 Kotlin/WinUI）绝不重复实现参数范围裁剪、曲线单调插值、文件锁、隐私脱敏或色彩空间矩阵。
3. **基础与专业模式共用契约。** 100 套预设、自然语言建议和手调都写入同一份版本化 `EditRecipe`。预览时可选择调整项并控制整体强度。应用后可以继续调节 HSL、分级、曲线、1D/3D LUT、灰度蒙版等对应控件。
4. **模型和外部 Agent 的权限边界**
   - [服务商目录](../../knowledge/provider-catalog.json)区分可用连接和政策提示。弄影只提供目录允许的官方开放 API、OpenRouter 网页授权、本机顾问和模型、可信自定义端点。订阅授权限制见[调研报告](../research/agent-integrations.zh-CN.md)。
   - 外部宿主可用 `lumasway mcp --catalog-only` 查询参数和预设或解析文字。受限 `lumasway acp` 仅接收文字教程。二者均不需要模型密钥。完整 `lumasway mcp` 可读写项目，限可信环境。Mac 粘贴的参数先按当前照片和版本校验，预览后再提交。
5. **清晰可分发的商业友好许可**：LumaSway 自有代码采用 **Apache-2.0**；上游纯 Rust 依赖均采用 Apache-2.0 兼容许可，不引入 GPL/LGPL 解码器（如 LibRaw 或 `rawler`）。

---

## 2. 分层深度模块拓扑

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

### 代码归属与端口

图中展示编辑主路径。两个入口还可调用独立的底层能力和可选的 `ai`。离线 [应用层](../../crates/lumasway-app/src/lib.rs) 只依赖契约、色彩、影像和存储，单独构建无需模型连接。CLI 和 MCP 可用项目快照预览，无需为一次操作创建常驻会话。Swift 经 [C ABI](../../crates/lumasway-ffi/include/lumasway_ffi.h) 持有不透明的 [Session](../../crates/lumasway-app/src/session.rs)，共享原图、工作图、交互图与诊断缓存。候选先核对照片和版本，按强度混合。写入时存储层在锁内重新检查并处理幂等重放。

| 位置 | 放在这里的代码 | 不能放在这里的代码 |
| --- | --- | --- |
| L0 `contract`、`color` | 参数、单位、版本、配方校验与色彩数学 | 文件选择器、系统 SDK、服务商策略 |
| L1 `imaging` | 解码、分析、渲染、导出和隔离的平台后端 | 项目历史、入口参数解析 |
| L2 `store`、`ai` | 工程事务、资源与历史，或可选的模型和协议适配 | GUI 状态、跨语言指针 |
| L3 `app` | 多模块编辑流程、会话与缓存 | 外部连接、平台分支、命令行或 C 类型 |
| 入口 `ffi`、`cli` | ABI 所有权和错误转换，或命令、MCP 与 JSON 信封 | 重写配方、预览算法或项目事务 |
| [Apple 共用源码](../../Apps/Apple/Shared) | Bridge、Models、State、Views、Vision、Security | 依赖另一端的应用入口、导航或生命周期 |

SwiftPM 从 `Apps/Mac/Sources/LumaSwayCore/Shared` 目录链接读取公共文件，iOS 和 Mac 商店项目由 XcodeGen 直接收录公共目录。共用源码随各自目标编译，继续使用各端的编译条件。不要把商店构建的能力限制放到界面可见性上。钥匙串、授权界面和相册许可留在平台侧。Swift 视图不得导入 CLumaSway 或管理原始缓冲区。

### 接入新平台

1. 先用 [Rust 接口测试](../../crates/lumasway-app/tests/workflows.rs) 验证项目、候选和原片保护。Android 和 Windows 分别在 `Apps/Android` 与 `Apps/Windows` 接入本机文件访问及 C 绑定。当前只提供 Rust 库，JNI、Windows 打包和图形端仍待实现。
2. 光栅优先走共享解码。原生补充解码器传入已转正的 Linear Rec.2020 RGBA32F 帧，按 [来源映射](../../crates/lumasway-imaging/src/platform_frame.rs) 区分光栅、线性 RAW 与内嵌预览。保存的标识和尺寸必须匹配。平台间移交建议用带原片的便携项目，目标端缺少对应解码器时应保留项目并提示用户在原平台导出。
3. 绑定分别释放普通字符串、私密字符串、RGBA 缓冲区和会话。回调上下文在同步调用返回前保持有效。核对 C 结构布局、空指针、取消、错误和跨端同图输出。现有自动检查只比较导出名称，需另做编译、链接与运行验证。

[项目约束](../../AGENTS.md) · [依赖检查](../../scripts/verify_architecture.py) · [多端验证记录](../planning/platform-verification.md)

### 拍摄信息与 RAW 解码

[Rust 解码器](../../crates/lumasway-imaging/src/lib.rs)读取 JPEG、PNG、TIFF、WebP、BMP 和 QOI。RAW 文件先尝试调用方提供的 `RawDecoder`。若仅栅格回退成功，则标为 `EmbeddedPreview`。Mac 直接下载版的 CLI/MCP 可调用同目录中的 `lumasway-decode` 解码系统支持的 RAW 和 HEIC。仅复制 CLI 时仍受 Rust 格式支持限制。与 Mac 共用 `ApplePhotoSource`，经本机管道读取扩展线性 Rec.2020 浮点像素。以每张图实际返回的解码器与输入分类为准。

[拍摄信息读取器](../../crates/lumasway-imaging/src/photo_metadata.rs)无需去马赛克即可读取相机记录。CLI `photo-info`、MCP `photo_info`、Apple 界面和批量选片读取同一组允许的字段，排除 GPS、机主姓名和序列号。可识别的 [MakerNote](../../crates/lumasway-imaging/src/maker_note.rs) 包括 Sony FocusLocation、Nikon AFInfo2 0400/0401 和 Fujifilm FocusPixel。坐标 `focusPointNorm` 从转正后原片的左上角起算，显示时跟随几何变换。EXIF 主体位置和图像检测结果单独处理，缺失的相机对焦点保持未知。

### 选片缩略图

[选片内核](../../crates/lumasway-imaging/src/ingest.rs)与 [Mac 缩略图](../../Apps/Mac/Sources/LumaSwayCore/Bridge/MacAppleImageDecoder.swift)共用 JPEG 标记解析。原生端从 [C 头文件](../../crates/lumasway-ffi/include/lumasway_ffi.h)调用 `lumasway_ingest_embedded_jpeg_range`，借出最多 16 MiB 的文件前缀。返回值为相对于输入的字节偏移与字节长度。长度为零表示没有候选。调用同步完成，没有文件访问、回调、指针转移或取消入口。调用方保留输入并负责校验图像，原始元数据留在本地。

Mac 仅为 CR3、NEF、ORF 和 RAF 的小图读取前 8 MiB。ImageIO 按 JPEG 色彩配置缩放。方向或比例不符、长度不足、读取失败时走原有系统路径。放大检视、项目分类、RAW 解码和导出均独立于这项优化。`ingest scan` 和 MCP 的选片接口继续使用原有配对与分析，不传出预览文件。见[同源回归](../planning/studio-workspace-verification.md)。

### 可编辑预设

[调色知识库](../../knowledge/grading-styles.json)记录十四类共 100 套独立编写的配方、场景、使用提示和参考资料。以下三种本地输入生成同一契约下的调整操作，共用预览和校验。

- [预设转换](../../crates/lumasway-contract/src/import_preset.rs)读取不超过 2 MiB 的 XMP、ACV、PP3 中的兼容全局参数，跳过或拒绝无法处理的局部蒙版与配置文件。不同软件的渲染可能有差异。
- [文字教程](../../crates/lumasway-ai/src/tutorial.rs)解析最多 16 KiB 的中英文 UTF-8 内容，按输入类型查找可用数值控件并标注估算项。
- [修前修后](../../crates/lumasway-imaging/src/learn_look.rs)对齐采样两张同构图的成片，使用 CPU 渲染器试算参数，并报告这对照片上 sRGB 通道的平均绝对误差。全局估算无法唯一确定作者的操作顺序或局部修饰。

Apple 应用将本机预设库与照片项目分开保存。`EditRecipe::preset_operations` 取勾选项在当前强度下的调色数值与曲线，排除参考图、教程原文、几何、EXIF 和项目资源。CLI `preset learn` 与 MCP `learn_preset` 返回绑定目标照片及版本的操作计划。[实操示例](../guides/portable-looks.zh-CN.md)

---

[风格对比](../guides/style-review.zh-CN.md)由安全应用层基于当前配方和会话预览分级执行，测量与蒙版检查在影像层。同步 C 入口 `lumasway_session_style_review_json` 与 `lumasway_mask_quality_json` 返回调用方负责释放的 JSON。Apple 壳保留本机统计与偏好，CLI 和完整 MCP 把数据返回给调用方。配方格式不变。

## 3. CPU 渲染顺序

[渲染器](../../crates/lumasway-imaging/src/lib.rs)在显示变换前使用 32 位浮点 Linear Rec.2020（D65）。[控件目录](../../crates/lumasway-contract/src/lib.rs)公布 `renderOrder`。运行 `lumasway schema --json` 可查当前契约。本次 `schemaVersion` 为 1、`renderVersion` 为 3，共 63 项控件，包含 `metadata.exif`。

1. 按 EXIF 方向转正，按嵌入的 RGB 或灰度 ICC 将栅格像素转换到 Linear Rec.2020。无配置文件时按 sRGB 处理，损坏或不支持的嵌入配置文件返回解码错误。RAW 后端提供场景参考的工作像素。
2. 应用按亮度归一化的白平衡增益。`MosaicRaw` 和 `LinearRaw` 使用 `wb.kelvin` 与 `wb.tint`，栅格和内嵌预览使用相对的 `color.warmth` 与 `color.tint`。线性曝光乘数为 `2^light.exposure`。
3. 调整高光与阴影、白色与黑色、以 0.18 中灰为支点的对比度，再调自然饱和度和饱和度。去雾参与色阶、反差与色彩计算。空间细节步骤处理清晰度、纹理、锐化和降噪。
4. 对场景参考输入应用胶片式高光滚降，转换到所选 sRGB 或 Display P3 并编码。依次执行八色 HSL、三段色彩分级、主曲线和红绿蓝通道曲线。
5. 在上述显示域对 `look.lut` 输入按定义域归一化并限幅。1D 表逐通道线性插值，3D 表三线性插值。按 LUT 自身 `strength`（0–1）混合，0 时旁路。依次应用褪色、暗角与确定性颗粒，再限幅。
6. 对齐已转正的未裁剪原片，按像素中心取样 `look.mask`。分辨率不同时使用双线性插值。覆盖率为 `m`，反相取 `1 - m`，整套调色和未调色的显示图按 `原图 + m × (调色图 - 原图)` 混合。方案整体强度达到 0.5 时切换到目标蒙版，低于 0.5 时沿用之前的选择。
7. 依次执行顺时针 90° 步进旋转、水平翻转、垂直翻转、拉直、归一化裁切及可选的缩放。JPEG、PNG、TIFF 和 WebP 嵌入与目标色域对应的 ICC。TIFF 每个像素写入三个无符号 16 位样本，ICC 存在 IFD 标签 34675 中。

---

## 4. 实时交互性能架构（macOS 零卡顿设计）

针对大分辨率修图滑块拖动的实时响应，采用四层解耦优化：

1. **后台合并渲染队列（`CoalescingRenderWorker`）**：所有 FFI 渲染移出 `@MainActor`，在独立 `.userInteractive` 队列按「最新优先」丢弃过期拖动帧，主线程零阻塞。
2. **状态隔离（`CanvasFrameStore`）**：画布像素与延迟读数独立观察，刷新画布时不触发右侧参数栏或 Agent 对话区的 SwiftUI 重排。
3. **FFI 零拷贝 `CGImage` 移交**：Rust 直接返回 RGBA8 缓冲区指针，Swift 通过 `CGDataProvider` 零拷贝接管并在图像释放时回调 `lumasway_buffer_free`。
4. **三级分辨率金字塔 + 4096 项 sRGB LUT**：拖动滑块渲染 `768px` 交互层（实测 p50 约 `4.8 ms`），松手停顿 `110 ms` 后自动无感升级为 `1600px` 精修层（实测 `1200px` p50 约 `11.5 ms`），导出时走全分辨率。

---

## 5. 非破坏性工程包（`.photoproj`）与并发幂等协议

- 原片保持不变，编辑写入不可变历史快照 `history/rev-NNNNNN.json`。关联项目引用外部原片，便携项目在 `assets/original/` 保存副本。
- 新项目 `formatVersion` 为 1。导入[蒙版](../../crates/lumasway-store/src/mask.rs)或[需要扩展读取器的 LUT](../../crates/lumasway-store/src/lut_asset.rs) 后升至 2。兼容旧版的常规 3D Cube 可保留版本 1。项目格式与方案契约、渲染器分别编号。
- LUT 保留原始文件字节，路径为 `assets/luts/<sha256>.<ext>`，每个文件最多 32 MiB。1D 表 2–65,536 点，3D 表每边 2–65 点，Hald PNG 支持 2–8 级。
- 不透明灰度 PNG/TIFF 蒙版接受 8 或 16 位，最大 128 MiB 和 6400 万像素，与转正后未裁剪原片的宽高比允许约 1% 误差。路径 `assets/masks/<sha256>.png` 的摘要对应移除元数据并标准化后的 PNG。
- 资源登记独立于提交配方。验证文件后发布资源并更新清单，放弃预览或撤销调整都会保留资源及项目版本。`RenderAssets` 为预览、分析与导出提供启用的资源，缺少启用的资源时渲染报错。
- 跨进程文件锁保护写入；写入严格遵循 **先检 `requestId` 幂等重放，再检 `baseRevision` CAS 乐观锁，最后写历史 + 原子重命名 `manifest.json`**。
- 原子替换 `manifest.json` 后，历史版本才算提交。幂等查询和 `history list` 只读取到 `manifest.currentRevision`。若历史已写入而清单更新失败，且 `baseRevision` 仍是当前版本，可用同一 `requestId` 重试提交。提交后再次发送相同请求会重放原回执。
- 遇到更高未知版本格式时自动只读打开并拒绝覆写（退出码 `3`）。

---

## 6. CLI、MCP 与评测基线

- **CLI 契约**：`--json` 输出严格单对象 JSON，固定退出码 `0–8`，支持 `--plan -` 标准输入管道。
- **MCP 服务器** `lumasway mcp` 提供换行分隔的 JSON-RPC 2.0 stdio 服务，支持发现、诊断、校验、提交、撤销/重做和导出。`compare_grading` 和 CLI 的 `compare` 共用本地 sRGB 成片测量，可对照当前配方、参考图和未提交方案，也能在各自画面坐标下取样并读取 Lab D65。 [参考图仿色练习](../guides/color-grading-first-principles.zh-CN.md#reference-grading)
- **画质与算法验证**：内置 `CIEDE2000 ΔE`、`PSNR`、`SSIM` 指标与多厂商 CC0 RAW 样片清单（[fixtures/raw-corpus.json](../../fixtures/raw-corpus.json)）。

## 相机工具与便携色表

共享成像层负责 JPEG 提取与目录校时。应用层使用项目原片和配方拟合候选。存储层校验并登记内置 Hald 资源。新增同步 C 接口 `lumasway_session_import_film`，调用期间借用 UTF-8 标识，返回 JSON 或错误须用 `lumasway_string_free` 释放。匹配与重分组沿用现有入口。
