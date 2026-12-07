# 弄影（LumaSway）软件架构设计

[English](architecture.md) · [返回中文主页](../../README.zh-CN.md) · [调色第一性原理指南](../guides/color-grading-first-principles.zh-CN.md) · [AI 订阅与 Coding Plan 接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md)

**版本** 2.1 · **日期** 2026-12-06 · **许可协议** Apache-2.0

本文档定义 **弄影（LumaSway）** 的跨平台软件架构。整体设计遵循 John Ousterhout《软件设计的哲学》核心原则（深度模块、信息隐藏、将复杂性下沉、把错误从接口中消除），并在严格核验开源许可的前提下，有选择地复用纯 Rust 开源影像项目 [LightCraft](https://github.com/storytold/lightcraft)（`MIT OR Apache-2.0`）与 [craft-libs](https://github.com/storytold/craft-libs)（`MIT OR Apache-2.0`）的成熟算法模块。

---

## 1. 架构目标与核心约束

1. **跨平台单一内核**：首发支持 Apple Silicon macOS（macOS 15+）与原生 `lumasway` CLI/MCP，同时为 iOS 18+、Windows 11+ 与 Android 14+ 保持统一的 Rust 内核边界。色彩科学、配方契约、非破坏性工程存储、AI 编排与参数校验全部下沉到 `crates/`，各平台仅保留轻量原生 UI 壳。
2. **深度模块优于浅包装**：每个 crate 暴露小而稳定的接口，隐藏底层复杂度。调用方（SwiftUI、CLI、MCP、未来 Kotlin/WinUI）绝不重复实现参数范围裁剪、曲线单调插值、文件锁、隐私脱敏或色彩空间矩阵。
3. **双层受众统一契约**：摄影爱好者通过白话画面诊断、16 套带版权溯源的摄影风格预设、自然语言 Agent 工作室与整体强度滑块（`0–100%`）修图；专业玩家使用全部 58 项参数（含去雾、清晰度、纹理、8 色 HSL、三段色彩分级、4 通道色调曲线、3D `.cube` LUT、暗角/颗粒/褪色、16 位 TIFF 导出）。两者共享同一份版本化 `EditRecipe`。
4. **多协议 AI、订阅/Coding Plan 与外部 Agent 接入（长期重点维护）**：
   - **应用内与 CLI 多协议接入**：由单一真相源 [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json) 驱动，内置三种线协议（`OpenAiChatCompletions`、`OpenAiCodexResponses` SSE、`AnthropicMessages`）、浏览器 PKCE 网页登录（ChatGPT Plus/Pro Codex、OpenRouter）、RFC 8628 设备码登录（GitHub Copilot 会话换取、Kimi Code、Qwen OAuth）、官方 Coding Plan（智谱 GLM/Z.AI、MiniMax、阿里云百炼、火山引擎方舟）、开放平台 API（Anthropic 控制台、Gemini、OpenAI、GLM、DeepSeek、MiniMax、Kimi、OpenRouter）与本机 Ollama。详见 [AI 订阅与 Coding Plan 接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md)。
   - **外部 Agent 无头驱动**：针对厂商条款禁止第三方复用消费级 OAuth 的服务（如 Anthropic Claude Pro/Max、Google Gemini CLI / Antigravity），以及任意外部多模态 Agent，直接通过 `lumasway --json` CLI、`lumasway mcp`（stdio JSON-RPC 2.0）与 [skills/lumasway/SKILL.md](../../skills/lumasway/SKILL.md) 操控本地引擎。
5. **清晰可分发的商业友好许可**：LumaSway 自有代码采用 **Apache-2.0**；上游纯 Rust 依赖均采用 Apache-2.0 兼容许可，不引入 GPL/LGPL 解码器（如 LibRaw 或 `rawler`）。

---

## 2. 分层深度模块拓扑

```text
+---------------------------------------------------------------------------+
| 表现层与自动化入口（薄原生壳，零影像与存储业务逻辑）                          |
|  macOS SwiftUI   iOS SwiftUI   Windows UI   Android UI   lumasway CLI/MCP |
+---------------------------+-----------------------------------------------+
                            | C ABI / UniFFI（零拷贝 RGBA 移交）或直接 Rust 调用
+---------------------------v-----------------------------------------------+
| L3: lumasway-ffi (panic 安全 FFI + 三级金字塔) | lumasway-cli (clap + MCP) |
+--------------------+---------------------------+------------+-------------+
| L2: lumasway-store | L2: lumasway-ai                        |             |
|  .photoproj 工程包  |  单源目录 + 3 协议 + PKCE/设备码 OAuth  |             |
|  CAS + requestId   |  0600 凭据存储、自动刷新、隐私脱敏、离线顾问 |             |
+--------------------+----------------------------------------+             |
| L1: lumasway-imaging                                                      |
|  多格式解码（纯 Rust 栅格/RAW + 可选系统 RAW/HEIC 适配接口）                  |
|  Linear Rec.2020 线性域 + 显示域 58 项参数 CPU 参考管线 + 32 格 RGB 直方图   |
+--------------------+------------------------------------------------------+
| L0: lumasway-color | L0: lumasway-contract                                |
|  MonotoneCurve     |  58 项参数目录（Basic + Pro，中英双语）                 |
|  Lut3d (.cube)     |  EditRecipe / EditPlan / 强度混合 / 规范哈希            |
|  4096 项 sRGB LUT  |  16 套带版权溯源的摄影风格知识库                        |
|  8色HSL & 三段分级  |  ErrorCode 与 JSON Schema                             |
|  CIEDE2000 / SSIM  |                                                      |
+--------------------+------------------------------------------------------+
```

---

## 3. 精确渲染管线顺序与色彩数学

工作色彩空间为 **32 位浮点 Linear Rec.2020（D65）**，与现代场景参考（Scene-Referred）管线一致，避免调色中过早截断 Display P3 色域：

1. 按 EXIF 方向转正，并将栅格像素按嵌入的 RGB 或灰度 ICC 转换到 Linear Rec.2020。未带配置文件的栅格图按 sRGB 处理。嵌入配置文件损坏或不受支持时返回解码错误。RAW 后端提供场景参考的工作像素。
2. **Stage A（线性光域逐像素光影与基础色彩）**：
   - 白平衡（RAW 使用 `wb.kelvin`/`wb.tint`，栅格使用相对 `color.temperature`/`color.tint`）与线性曝光 `2^exposure`。
   - 亮度保持的高光/阴影平滑蒙版、白/黑色阶、`light.dehaze` 大气去雾偏移、以 `0.18` 中灰为支点的 `light.contrast` 对比度。
   - 保护高饱和区域与肤色的 `color.vibrance` 与 `color.saturation`。
3. **Stage B（线性光域空间细节，中性时零开销跳过）**：
   - 仅作用于亮度通道的 `light.clarity`（中频微反差）、`light.texture`（高频质感）、`detail.sharpness`（锐化）与保边 `detail.denoise`（降噪）。
4. **Stage C（显示域变换、二级调色与暗房收尾）**：
   - 使用预计算 4096 项 sRGB LUT（最大误差 `< 5e-5`）进入感知均匀显示域（RAW 先经胶片高光软滚降，栅格跳过避免二次色调映射）。
   - **8 色 HSL 混色器**（红/橙/黄/绿/青/蓝/紫/品红的色相/饱和度/明度）→ **三段色彩分级**（阴影/中间调/高光 + 平衡）→ **4 通道单调色调曲线**（Master/R/G/B，Fritsch-Carlson 保单调样条）→ **3D `.cube` LUT** → **褪色 / 暗角 / 确定性坐标哈希胶片颗粒**。
5. **Stage D（几何变换与导出）**：
   - 执行 `rotate90`、`flipH`/`flipV`、自动内切缩放的双线性 `straighten` 及归一化 `crop`。
   - JPEG、PNG、TIFF 和 WebP 嵌入与目标色域对应的 sRGB 或 Display P3 ICC。TIFF 每个像素写入三个无符号 16 位样本，ICC 存在 IFD 标签 34675 中。

---

## 4. 实时交互性能架构（macOS 零卡顿设计）

针对大分辨率修图滑块拖动的实时响应，采用四层解耦优化：

1. **后台合并渲染队列（`CoalescingRenderWorker`）**：所有 FFI 渲染移出 `@MainActor`，在独立 `.userInteractive` 队列按「最新优先」丢弃过期拖动帧，主线程零阻塞。
2. **状态隔离（`CanvasFrameStore`）**：画布像素与延迟读数独立观察，刷新画布时不触发右侧参数栏或左侧 Agent 聊天区的 SwiftUI 重排。
3. **FFI 零拷贝 `CGImage` 移交**：Rust 直接返回 RGBA8 缓冲区指针，Swift 通过 `CGDataProvider` 零拷贝接管并在图像释放时回调 `lumasway_buffer_free`。
4. **三级分辨率金字塔 + 4096 项 sRGB LUT**：拖动滑块渲染 `768px` 交互层（实测 p50 约 `4.8 ms`），松手停顿 `110 ms` 后自动无感升级为 `1600px` 精修层（实测 `1200px` p50 约 `11.5 ms`），导出时走全分辨率。

---

## 5. 非破坏性工程包（`.photoproj`）与并发幂等协议

- 原片永不修改；所有编辑落盘为 `.photoproj` 目录包内的不可变历史快照（`history/rev-NNNNNN.json`）与内容寻址 LUT 资源。
- 跨进程文件锁保护写入；写入严格遵循 **先检 `requestId` 幂等重放，再检 `baseRevision` CAS 乐观锁，最后写历史 + 原子重命名 `manifest.json`**。
- 原子替换 `manifest.json` 后，历史版本才算提交。幂等查询和 `history list` 只读取到 `manifest.currentRevision`。若历史已写入而清单更新失败，且 `baseRevision` 仍是当前版本，可用同一 `requestId` 重试提交。提交后再次发送相同请求会重放原回执。
- 遇到更高未知版本格式时自动只读打开并拒绝覆写（退出码 `3`）。

---

## 6. CLI、MCP 与评测基线

- **CLI 契约**：`--json` 输出严格单对象 JSON，固定退出码 `0–8`，支持 `--plan -` 标准输入管道。
- **MCP 服务器** `lumasway mcp` 提供换行分隔的 JSON-RPC 2.0 stdio 服务，支持发现、诊断、校验、提交、撤销/重做和导出。`compare_grading` 和 CLI 的 `compare` 共用本地 sRGB 成片测量，可对照当前配方、参考图和未提交方案，也能在各自画面坐标下取样并读取 Lab D65。 [参考图仿色练习](../guides/color-grading-first-principles.zh-CN.md#reference-grading)
- **画质与算法验证**：内置 `CIEDE2000 ΔE`、`PSNR`、`SSIM` 指标与多厂商 CC0 RAW 样片清单（[fixtures/raw-corpus.json](../../fixtures/raw-corpus.json)）。
