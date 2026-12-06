# 弄影 · LumaSway

**基于纯 Rust 跨平台内核（Apache-2.0）的非破坏性 RAW 与多格式照片编辑器：内置从第一性原理出发的调色指南、可解释独立 Agent Studio、原生 macOS SwiftUI 应用、CLI 与 stdio MCP 服务器。**

[English (default)](README.md) · 简体中文 · [调色第一性原理指南](docs/guides/color-grading-first-principles.zh-CN.md) · [软件架构设计](docs/architecture/architecture.zh-CN.md)

---

## 为什么做「弄影」

市面上的修图工具往往走向两个极端：要么把一切藏在黑盒滤镜后，要么把几十个专业滑块直接抛给新手。弄影用同一套确定性 Rust 内核同时服务三类用户：

- **摄影爱好者**：白话画面诊断、16 套保留完整版权溯源的摄影风格预设（支持 0–100% 强度调节），以及独立的 **Agent Studio（BYOK 自带 API Key）**——清楚说明它如何理解你的意图、参考了哪些风格理论、每一步为什么要调，并支持逐项勾选后再应用。
- **专业玩家**：基于 Linear Rec.2020 与感知显示域双阶段管线的 58 项专业参数，完整涵盖去雾、清晰度、纹理、8 色 HSL 混色器、三段色彩分级、Master/R/G/B 四通道单调色调曲线、3D `.cube` LUT、胶片颗粒、褪色、自动内切拉直、32 格 RGB+亮度波形直方图与 16 位 TIFF 导出。
- **外部 AI Agent**：通过 `lumasway --json` CLI、`lumasway mcp`（stdio JSON-RPC 2.0）和内置 [Agent Skill](skills/lumasway/SKILL.md) 直接无头修图，所有决策遵循第一性原理协议与安全护栏。

---

## 核心特性

- **《调色第一性原理指南》（人类教材 + Agent 决策协议）**：从光学线性与人眼对数感知、亚当斯分区曝光、Thomas 看看世界「主色调 / 聚焦色 / 辅助色」功能理论、标准 6 步工作流，一路抽丝剥茧映射到精确 LumaSway 参数与防翻车护栏（[简体中文](docs/guides/color-grading-first-principles.zh-CN.md) · [English](docs/guides/color-grading-first-principles.md)）。
- **丝滑流畅的原生 macOS 应用（macOS 15+）**：参考 Zen 与 Pixelmator Pro 的三栏暗房布局（左侧独立 Agent Studio `Cmd+L`、中央悬浮 HUD 画布与左右分屏对比、右侧 Basic/Pro/Presets 参数面板）。采用 FFI 零拷贝 `CGDataProvider`、后台合并渲染队列、4096 项 sRGB LUT 与三级分辨率金字塔（Apple Silicon 实测 `768px` 交互拖动 p50 约 `4.8 ms`，主线程零阻塞）。
- **16 套带完整版权溯源的摄影风格知识库**：覆盖胶片、电影、日系、风光、黑白五大类，完整记录摄影师/教程/视频来源、调色思路与避坑要点，统一驱动预设库与 AI RAG 推理（[knowledge/grading-styles.json](knowledge/grading-styles.json)）。
- **非破坏性与跨平台架构**：原片永不修改，所有编辑落盘为可移植的 `.photoproj` 工程包，具备内容寻址 LUT、原子提交与幂等 `requestId`。纯 Rust 内核（`crates/`）首发 macOS，后续通过 FFI/UniFFI 扩展至 iOS 18+、Windows 11+ 与 Android 14+。
- **隐私优先的 AI 机制**：本地修图、CLI 与 MCP 零网络请求；应用内 BYOK 支持 OpenAI 兼容接口（智谱 GLM、DeepSeek、MiniMax、Kimi、OpenAI、OpenRouter、Ollama/自定义）及离线诊断顾问（`mock`），发送 1024px 脱敏预览图需用户显式授权。

---

## 快速开始（macOS 15+，Apple Silicon）

### 环境要求
- Rust 工具链（`cargo`、`rustc`）
- Xcode / Swift 6 工具链（用于构建 macOS 原生应用）

### 构建与启动

```sh
# 1. 运行 Rust 全量测试（色彩、契约、影像、存储、AI、CLI、MCP、FFI）
cargo test --workspace

# 2. 构建中英双语 macOS SwiftUI 应用（内置 Contents/Helpers/lumasway CLI）
./scripts/build_macos_app.sh

# 3. 启动应用
open build/LumaSway.app
```

### 外部 Agent 使用 CLI 与 MCP

```sh
# 创建非破坏性工程（原片保持只读不变）
lumasway project create --input photo.jpg --project scene.photoproj --json

# 查看当前配方、32 格直方图、亮度分位与自动诊断
lumasway inspect --project scene.photoproj --include-stats --json

# 按强度（0..1）应用风格预设
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# 导出 16 位 TIFF 或网页 JPEG
lumasway export --project scene.photoproj --out final.tif --format tiff16 --json
```

在任意支持 MCP 的客户端中配置 `lumasway mcp`：

```json
{
  "mcpServers": {
    "lumasway": {
      "command": "lumasway",
      "args": ["mcp"]
    }
  }
}
```

---

## 文档与溯源导航

| 文档入口 | 面向受众与内容 |
| :--- | :--- |
| [调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md) | **人类学习与 AI Agent 决策核心教材**：光学与人眼感知、亚当斯分区、主/聚焦/辅助三色理论、标准 6 步工作流、主观风格到精确参数拆解与护栏。 |
| [调色知识库与预设来源](knowledge/grading-styles.json) | 16 套摄影风格预设与方法论参考文献，保留完整作者/出处版权链接，驱动预设库与 AI RAG。 |
| [软件架构设计（中文）](docs/architecture/architecture.zh-CN.md) / [English](docs/architecture/architecture.md) | 深度模块 Rust 架构、Linear Rec.2020 + 显示域渲染管线、混合 RAW 策略、`.photoproj` 协议与 CLI/MCP 契约。 |
| [Agent 技能说明](skills/lumasway/SKILL.md) | 供外部 Agent 通过 CLI 或 MCP 按第一性原理驱动 `lumasway` 的即用型 Skill。 |
| [完整项目计划 v2.0](docs/planning/project-plan.zh-CN.md) | 双层受众定位、LightCraft 复用策略、BYOK 与外部 Agent 双模式、里程碑与验收门槛。 |
| [Agent 工作约定](AGENTS.md)与 [M0/M1 交接](docs/planning/m0-handoff.md) | 跨入口约束、已锁定决策与当前实现状态。 |
| [RAW 样本与评测基线](docs/planning/raw-baseline.zh-CN.md)与 [样本清单](fixtures/raw-corpus.json) | 多厂商 CC0 RAW 样片哈希与画质定量指标（CIEDE2000、PSNR、SSIM）。 |
| [上游来源说明](ThirdParty/README.md)与 [固定版本清单](ThirdParty/UPSTREAM.lock.json) | LightCraft、craft-libs 与 CLI-Anything 的精确提交、哈希与已导入源码记录。 |

---

## 开源许可与版权声明

- 弄影（LumaSway）自有代码采用 **Apache License 2.0** 协议开源（[LICENSE](LICENSE)）。
- 第三方致谢、许可文件与上游溯源记录详见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)、[ThirdParty/README.md](ThirdParty/README.md) 与 [knowledge/grading-styles.json](knowledge/grading-styles.json)。
