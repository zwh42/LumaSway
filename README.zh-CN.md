<p align="center">
  <img src="assets/brand/lumasway-icon.png" width="144" height="144" alt="弄影 LumaSway macOS 应用图标" />
</p>

<h1 align="center">弄影 · LumaSway</h1>

<p align="center">
  <strong>基于纯 Rust 跨平台内核的非破坏性 RAW 与多格式照片编辑器：内置可解释独立 Agent Studio、原生 macOS SwiftUI 暗房与《调色第一性原理指南》。</strong>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases"><img src="https://img.shields.io/github/v/release/zwh42/LumaSway?include_prereleases&style=flat-square&color=F59E0B&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/zwh42/LumaSway/actions/workflows/ci.yml"><img src="https://github.com/zwh42/LumaSway/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
  <a href="https://github.com/zwh42/LumaSway/actions/workflows/release-macos.yml"><img src="https://github.com/zwh42/LumaSway/actions/workflows/release-macos.yml/badge.svg" alt="Release macOS App" /></a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111114?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
  <img src="https://img.shields.io/badge/Core-Pure%20Rust%20%2B%20SwiftUI-EA580C?style=flat-square&logo=rust&logoColor=white" alt="Pure Rust + SwiftUI" />
  <img src="https://img.shields.io/badge/Automation-CLI%20%2B%20MCP%20%2B%20Skill-0D9488?style=flat-square" alt="CLI + MCP + Agent Skill" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache--2.0-2563EB?style=flat-square" alt="Apache-2.0 License" /></a>
  <a href="https://github.com/zwh42/LumaSway/stargazers"><img src="https://img.shields.io/github/stars/zwh42/LumaSway?style=flat-square&color=2DD4BF" alt="GitHub Stars" /></a>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases/latest"><strong>下载 macOS 应用 (.dmg)</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/guides/color-grading-first-principles.zh-CN.md"><strong>调色第一性原理指南</strong></a>
  &nbsp;·&nbsp;
  <a href="README.md"><strong>English (default)</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/architecture/architecture.zh-CN.md"><strong>软件架构设计</strong></a>
</p>

---

## 一套纯 Rust 内核，同时服务三类用户

| 摄影爱好者 | 专业玩家 | 外部 AI Agent（CLI & MCP） |
| :--- | :--- | :--- |
| 白话画面诊断（曝光、高光、偏色一目了然） | **58 项专业参数**（Linear Rec.2020 + 感知显示域） | 确定性 `lumasway --json` CLI 与稳定退出码 `0..8` |
| **16 套带版权溯源的摄影风格**（0–100% 强度） | 8 色 HSL 混色器、三段色彩分级、4 通道单调曲线 | 原生 `lumasway mcp`（stdio JSON-RPC 2.0） |
| 独立 **Agent Studio**（展示意图理解、理由与逐项开关） | 去雾、清晰度、纹理、3D `.cube` LUT、颗粒、褪色、拉直 | 内置遵循第一性原理协议的 [Agent Skill](skills/lumasway/SKILL.md) |
| 非破坏性 `.photoproj` 工程包（原片永不改动） | 32 格 RGB+亮度波形直方图与 16 位 TIFF 导出 | `requestId` 幂等重放 + CAS 并发保护 |

---

## 核心亮点

- **《调色第一性原理指南》（人类教材 + Agent 决策协议）**：告别盲目套预设，从光学线性与人眼对数感知、亚当斯分区、主色调/聚焦色/辅助色功能理论出发，一路抽丝剥茧映射到精确 LumaSway 参数与防翻车护栏（[简体中文](docs/guides/color-grading-first-principles.zh-CN.md) · [English](docs/guides/color-grading-first-principles.md)）。
- **macOS 照片暗房**支持拖放照片与项目。打开内置《雨后街角》即可试用。工具栏的「外观」可选跟随系统、浅色或深色，重开后保留选择。磨砂侧栏和中性灰画布随外观切换，画布支持分屏对比（`\`）。用 `⌘L` 收起 AI 调色师，或用 `⌘,` 接入 AI 模型。生成时，输入区下方单行跟随最新输出。右侧提供基础、专业、预设和分析四栏，包含曝光、颜色混合器、色调曲线及示波器。
- 在画布下方点 **裁剪** 可按比例重新取景、旋转 90°，并切换三分或黄金构图辅助线。点照片名称旁的 **ⓘ** 可查看、编辑 EXIF。[操作与点位示例](docs/guides/crop-and-photo-info.zh-CN.md)
- **零卡顿实时渲染管线**：后台合并渲染队列（`CoalescingRenderWorker`）、画布状态隔离（`CanvasFrameStore`）、FFI 零拷贝 `CGDataProvider`、4096 项 sRGB LUT 与三级分辨率金字塔，在 Apple Silicon 上实测 **`768px` 拖动 p50 约 `4.8 ms`**、**`1200px` 精修 p50 约 `11.5 ms`**，主线程零阻塞。
- **16 套带完整版权溯源的摄影风格知识库**：覆盖胶片、电影、日系、风光、黑白五大类，完整保留摄影师/教程/视频出处，统一驱动预设库与 AI RAG 推理（[knowledge/grading-styles.json](knowledge/grading-styles.json)）。
- **多协议网页订阅、Coding Plan 与隐私优先 BYOK（长期重点维护）**：本地修图、CLI 与 MCP 零网络请求；Agent Studio 与 `lumasway` 支持网页浏览器 PKCE / 设备码订阅登录（ChatGPT Plus/Pro Codex、GitHub Copilot、Kimi Code、Qwen OAuth、OpenRouter）、官方 Coding Plan 专用端点（智谱 GLM/Z.AI、MiniMax、阿里云百炼、火山引擎方舟）、开放平台 API（Anthropic 控制台、Gemini、OpenAI、GLM、DeepSeek、MiniMax、Kimi、Ollama/自定义）及离线顾问（`mock`），统一由 [knowledge/provider-catalog.json](knowledge/provider-catalog.json) 驱动（[接入与维护指南](docs/guides/ai-providers-and-subscriptions.zh-CN.md)）。上传 1024px 脱敏预览需显式授权。

---

## 安装与快速开始（macOS 15+ Apple Silicon）

每个版本提供 DMG 安装包、App 的 ZIP 压缩包、独立 CLI 和 SHA-256 校验文件。[版本更新记录](CHANGELOG.md)

用 `gh workflow run release-macos.yml --ref main -f verify_only=true` 可在 GitHub 的 macOS 15 环境构建并校验发行包，此模式无需创建 Release。

### 方式一：直接下载 GitHub Releases 安装包

1. 前往 [GitHub Releases](https://github.com/zwh42/LumaSway/releases/latest) 下载 `LumaSway-<version>-macos-arm64.dmg`。
2. 将 `LumaSway.app` 拖入「应用程序（`/Applications`）」。
3. 当前开源自动构建采用本地自签名，首次打开前如遇 Gatekeeper 提示，请执行一次：
   ```sh
   xattr -cr /Applications/LumaSway.app
   ```
4. 可选：将内置 CLI 软链接到 `PATH`：
   ```sh
   ln -sf /Applications/LumaSway.app/Contents/Helpers/lumasway /usr/local/bin/lumasway
   ```

### 方式二：从源码本地构建

需要 macOS 15+、Rust 工具链（`cargo`、`rustc`）与 Xcode / Swift 6。

```sh
# 运行 Rust 全量测试（色彩、契约、影像、存储、AI、CLI、MCP、FFI）
cargo test --workspace

# 构建 LumaSway.app（内置 AppIcon.icns 与 Contents/Helpers/lumasway CLI）
./scripts/build_macos_app.sh

# 运行 Swift FFI 桥接测试与拖动延迟基准，然后启动应用
swift test --package-path Apps/Mac
open build/LumaSway.app
```

---

## iOS

原生 iPhone App 复用 Rust 内核。构建、运行与模拟器测试见 [iOS 开发说明](Apps/iOS/README.zh-CN.md) · [English](Apps/iOS/README.md)。

## 无头 CLI 与 MCP 服务器

```sh
# 创建非破坏性工程（原片只读不变）
lumasway project create --input photo.jpg --project scene.photoproj --json

# 查看当前配方、32 格 RGB+亮度直方图、亮度分位与自动诊断
lumasway inspect --project scene.photoproj --include-stats --json

# 运行只读全套照片分析（11 分区影调、OKLab 色卡与点睛色、色环和谐度、分区 Lab 色偏、肤色、地平线与示波器）
lumasway analyze --project scene.photoproj --include-scopes --json
lumasway analyze --file photo.jpg --json

# 用本地参考图比较成片（含 6D 雷达差、分区 Lab ΔE00 与可选 --samples 指定样区）
lumasway compare --project scene.photoproj --reference reference.jpg --json

# 按强度（0..1）应用风格预设
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# 导出带嵌入式 Display P3 ICC 的 16 位 TIFF
lumasway export --project scene.photoproj --out final.tif --format tiff16 --color-space display-p3 --json
```

用 `inspect --include-exif` 读取原片标签。用 `ai plan --stream` 将实时输出写到标准错误流，最终方案 JSON 仍从标准输出读取。[裁剪与 EXIF 命令示例](docs/guides/crop-and-photo-info.zh-CN.md)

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
| [调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md) | **人类学习与 AI Agent 决策核心教材**：光学与人眼感知、亚当斯分区、主/聚焦/辅助三色理论、主观风格到精确参数拆解与护栏。 |
| [AI 订阅与 Coding Plan 接入指南（中文）](docs/guides/ai-providers-and-subscriptions.zh-CN.md) / [English](docs/guides/ai-providers-and-subscriptions.md) | **长期重点维护模块**：OpenCode / Kimi Code / ZCode / pi / oh-my-pi / omo 横向调研、浏览器 PKCE 与设备码网页登录、Coding Plan 专用端点、合规边界与 30 天例行维护手册（[服务商目录](knowledge/provider-catalog.json)）。 |
| [调色案例练习](docs/guides/grading-examples.zh-CN.md) / [English](docs/guides/grading-examples.md) | 16 个拍摄场景和四个可跟做的色卡练习。 |
| [调色知识库与预设来源](knowledge/grading-styles.json) | 16 套摄影风格预设与方法论参考文献，保留完整作者/出处版权链接，驱动预设库与 AI RAG。 |
| [储卫民色彩课逐节核验](docs/guides/thomas-color-course-audit.md) | 45 节正课和先导片的原课定位及双语练习。 |
| [软件架构设计（中文）](docs/architecture/architecture.zh-CN.md) / [English](docs/architecture/architecture.md) | 深度模块 Rust 架构、Linear Rec.2020 + 显示域管线、混合 RAW 策略、`.photoproj` 协议与 CLI/MCP 契约。 |
| [Agent 技能说明](skills/lumasway/SKILL.md) | 供外部 Agent 通过 CLI 或 MCP 按第一性原理驱动 `lumasway` 的即用型 Skill。 |
| [完整项目计划 v2.0](docs/planning/project-plan.zh-CN.md) | 双层受众定位、LightCraft 复用策略、BYOK 与外部 Agent 双模式、里程碑与验收门槛。 |
| [RAW 样本与评测基线](docs/planning/raw-baseline.zh-CN.md)与 [样本清单](fixtures/raw-corpus.json) | 多厂商 CC0 RAW 样片哈希与画质定量指标（CIEDE2000、PSNR、SSIM）。 |
| [上游来源说明](ThirdParty/README.md)与 [固定版本清单](ThirdParty/UPSTREAM.lock.json) | LightCraft、craft-libs 与 CLI-Anything 的精确提交、哈希与已导入源码记录。 |

---

## 开源许可与版权声明

- 弄影（LumaSway）自有代码采用 **Apache License 2.0** 协议开源（[LICENSE](LICENSE)）。
- 第三方致谢、许可文件与上游溯源记录详见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)、[ThirdParty/README.md](ThirdParty/README.md) 与 [knowledge/grading-styles.json](knowledge/grading-styles.json)。
