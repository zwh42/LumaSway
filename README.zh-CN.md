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

## 面向摄影爱好者

弄影服务介于随手拍用户和职业摄影师之间的摄影爱好者。从一批照片中挑出想修的几张，按需精调，再导出成片。旅行、风光、街景、建筑与静物是主要场景。职业图库管理与人像精修在产品范围之外。 [产品范围](docs/planning/project-plan.zh-CN.md#scope)

| 快速调整 | 按需精调 | Agent 入口（CLI & MCP） |
| :--- | :--- | :--- |
| 白话画面诊断（曝光、高光、偏色一目了然） | 共享 **63 项控件**，涵盖调色、几何和 EXIF | 确定性 `lumasway --json` CLI 与稳定退出码 `0..8` |
| **48 套附来源的摄影风格**（0–100% 强度） | 8 色 HSL 混色器、三段色彩分级、4 通道单调曲线 | 原生 `lumasway mcp`（stdio JSON-RPC 2.0） |
| 独立 **Agent Studio**（展示意图理解、理由与逐项开关） | 去雾、清晰度、纹理、1D/3D LUT、灰度蒙版、颗粒、褪色、拉直 | 内置遵循第一性原理协议的 [Agent Skill](skills/lumasway/SKILL.md) |
| 非破坏性 `.photoproj` 工程包（原片永不改动） | 32 格 RGB+亮度波形直方图与 16 位 TIFF 导出 | `requestId` 幂等重放 + CAS 并发保护 |

---

## 核心亮点

[从选片到交付](docs/guides/studio-tools.zh-CN.md)涵盖 EXIF 筛选、多图对比、对色、点颜色、局部调整、光学校正和 ICC 软打样。

- **《调色第一性原理指南》（人类教材 + Agent 决策协议）**：告别盲目套预设，从光学线性与人眼对数感知、亚当斯分区、主色调/聚焦色/辅助色功能理论出发，一路抽丝剥茧映射到精确 LumaSway 参数与防翻车护栏（[简体中文](docs/guides/color-grading-first-principles.zh-CN.md) · [English](docs/guides/color-grading-first-principles.md)）。
- **导入照片。** Mac 图库默认显示「所有照片」。点「导入照片…」或拖入照片、文件夹，原片留在原处。按 ⇧⌘L 查看「已导入照片」。Apple Vision 在本机后台分类，一张照片可同时出现在「街景」和「建筑」等题材下。
- **选片精修。** 点「选片」（⇧⌘I），用 ← / → 浏览当前分类或搜索结果，按 Esc 返回原网格并展开左栏。点爱心或按 `P` 把照片加入「已选照片」，再点一次即可移出。在任意分类中双击可用的照片都能进入暗房。从「已选照片」进入时，缩略图带只显示挑出的照片。
- **比较照片。** 勾选底栏「对焦点与 RGB 直方图」，每张预览图左下角会显示红、绿、蓝三通道的分布。能读到相机对焦点时，画面上还会出现方框。大图另有清晰度和拍摄参数。同组有至少两张可实测的照片时，弄影会标出推荐帧并说明理由。
- **[多选和快捷键](docs/guides/mac-darkroom.zh-CN.md#selection)。** 在图库网格按 Shift 点按连续选择，⌘ 点按逐张增减，⌘A 或 Ctrl+A 全选当前筛选结果。按 4 统一评四星，按 ⌘D 取消选择。单选时按 ⇧P 加爱心并跳到下一张。菜单栏「选片」和「暗房」列出相应快捷键。
- **放大和标记。** 按住 ⌘ 或 Control 滚动缩放，⌘0 复原。照片上方的垃圾桶、五颗星和爱心随图缩放。点星星或按 `1–5` 评星，按 `0` 清除星级。左栏可按确切星级筛选。按 `Delete` 或 `X` 切换待删除，标记只在本次运行有效。「待删除」常驻左栏，清空后显示 0。点「删除全部」或按 ⌘Delete，核对全部原片和配对文件后再确认。[选片与文件操作](docs/guides/mac-darkroom.zh-CN.md#review)
- **「打开照片」**（⌘O）可直接编辑单张照片。「未导入」中的照片首次加爱心、评星或标记删除时，弄影会把照片位置加入图库，保留已有调整。也可直接点「加入图库」开始分类。
- **从存储卡导入。** 从「打开」或「文件」菜单进入「存储卡与文件夹导入」，可按连拍或相似画面分组，配对 RAW 和 JPEG，按 `C` 同组对比并固定参考帧。`P` 保留、`X` 跳过、`U` 待定只决定导入范围。要拔卡后继续修，点「确认导入…」选择复制到本地。导入后再用爱心选片。CLI 和 MCP 也支持分组与复制。[调研与快捷键](docs/planning/batch-import-culling-design.zh-CN.md#capture-one-culling)
- **macOS 照片暗房**支持拖放和最近项目。从「打开」菜单选「打开示例照片」试用《雨后街角》，按 ⌘1 / ⌘2 在基础与专业之间切换，⌘3 用自己的照片预览和收藏风格。按住照片看原片，双击定点缩放，按 ⌥⌘I 收起检查器。点右侧「历史」下方的 Agent 或按 ⌘L 打开 AI 调色师，⌘, 接入模型。候选方案可调强度、选择调整项、应用或放弃。⌘8 回看历史，⌘E 导出已保存版本。更多菜单可选语言和明暗外观。[操作与导出示例](docs/guides/mac-darkroom.zh-CN.md) · [调研与计划](docs/planning/macos-studio-plan.zh-CN.md)
- 在画布下方点 **裁剪** 可按比例重新取景、旋转 90°，并切换三分或黄金构图辅助线。点大图左下角的**拍摄信息**，查看测光、曝光和可读取的相机对焦点。点照片名称旁的 **ⓘ** 可查看、编辑 EXIF。[操作与点位示例](docs/guides/crop-and-photo-info.zh-CN.md)
- **零卡顿实时渲染管线**：后台合并渲染队列（`CoalescingRenderWorker`）、画布状态隔离（`CanvasFrameStore`）、FFI 零拷贝 `CGDataProvider`、4096 项 sRGB LUT 与三级分辨率金字塔，在 Apple Silicon 上实测 **`768px` 拖动 p50 约 `4.8 ms`**、**`1200px` 精修 p50 约 `11.5 ms`**，主线程零阻塞。
- **48 套内置预设**分为胶片、电影、日系、风光、单色、街头建筑、旅行、人像、夜景和美食静物十类。可以从[蓝调时刻、窗边食光或蓝晒印相](docs/guides/color-grading-first-principles.zh-CN.md#scene-presets)开始。预设库与 AI 顾问共用同一份[配方与来源记录](knowledge/grading-styles.json)。点预设详情可查阅参考教程和摄影社区原文。配方由弄影独立编写。
- **制作自己的预设**。按 ⌘L 打开机器人图标的 Agent，拖入同一张照片的修前与修后版本，或粘贴中英文调色步骤。在本机预览估算结果，选择调整项，存入「我的预设」。应用后点调整项旁的「手动微调」可继续编辑。
- **导入外部风格**。在 ⌘3 预设面板导入 XMP、ACV、PP3 的兼容全局调整，或选择 CUBE、3DL、CSP、Hald CLUT PNG 和灰度 PNG/TIFF 蒙版。[格式限制和实操示例](docs/guides/portable-looks.zh-CN.md)
- **[接入大模型与外部 Agent](docs/guides/ai-providers-and-subscriptions.zh-CN.md)**。Mac 按 ⌘L 可选本机模型、官方 API、OpenRouter 网页授权或兼容服务。使用 CC Switch 等宿主时，可复制只读的 MCP 目录配置。离线 ACP 入口可解析文字教程。社区 OAuth 和缺少调色授权依据的编程套餐仅作政策提示。

---

## 安装与快速开始（macOS 15+ Apple Silicon）

[Mac 商店版配置](distribution/mac-app-store/README.md#zh)使用本机顾问和沙盒文件授权。以下直接下载版提供外部模型接入和命令行工具。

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
# 直接读取原片拍摄信息，包括可用的对焦点坐标
lumasway photo-info photo.jpg --json

# 创建非破坏性工程（原片只读不变）
lumasway project create --input photo.jpg --project scene.photoproj --json

# 查看当前配方、32 格 RGB+亮度直方图、亮度分位与自动诊断
lumasway inspect --project scene.photoproj --include-stats --json

# 运行只读全套照片分析（11 分区影调、OKLab 色卡与点睛色、色环和谐度、分区 Lab 色偏、肤色、地平线与示波器）
lumasway analyze --project scene.photoproj --include-scopes --json
lumasway analyze --file photo.jpg --json

# 用本地参考图比较成片（含 6D 雷达差、分区 Lab ΔE00 与可选 --samples 指定样区）
lumasway compare --project scene.photoproj --reference reference.jpg --json

# 从文字生成候选并预览，保留当前版本
lumasway preset learn --project scene.photoproj --text '曝光 +0.3，高光 -25' --lang zh --out lesson.json --json
lumasway preview --project scene.photoproj --plan lesson.json --strength 0.7 --out trial.png --json

# 按强度（0..1）应用风格预设
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# 扫描 SD 卡或文件夹并按每次连拍（Sony MakerNote + 时序/视觉）分组与本地初筛质检，随后批量只读落盘
lumasway ingest scan --source /Volumes/SDCARD --preset burst-sessions --out catalog.json --json
# 只读取选定文件。要将 RAW 和 JPEG 配成一张，请同时列出两者。
lumasway ingest scan --source ./shoot --file A.ARW --file A.JPG --file B.JPG --fast --json
# 仅限 macOS。按元数据分组，另读缩略图识别题材。
lumasway ingest scan --source ./shoot --fast --classify --json
lumasway ingest regroup --catalog catalog.json --preset tight --out tight.json --json
# 保留现有分组，刷新质检和推荐封面
lumasway ingest regroup --catalog tight.json --preserve-groups --out reviewed.json --json
# 查看分组封面，再核对有实测数据的照片的清晰度和曝光
jq '.groups[] | select(.itemIds | length > 1) | {itemIds, recommendedCoverId}' reviewed.json
jq '.items[] | select(.fingerprint.hasVisualFeatures) | {id, displayName, sharpness: .fingerprint.sharpnessScore, focus: .triage.focusRoiSharpness, focusExposure: .triage.focusExposure, groupRelativeSharpness: .triage.groupRelativeSharpness}' reviewed.json
lumasway ingest copy --catalog tight.json --dest ~/Pictures/Shoot --layout by-date-and-group --scope all --json

# 导出带嵌入式 Display P3 ICC 的 16 位 TIFF
lumasway export --project scene.photoproj --out final.tif --format tiff16 --color-space display-p3 --json
```

也可以在 MCP 的 `ingest_scan_and_group` 传入 `{"source":"./shoot","selectedFiles":["A.ARW","A.JPG","B.JPG"],"metadataOnly":true}`。与 CLI 的 `--file` 一样，所选文件必须直接位于来源文件夹中。省略列表会扫描目录，空数组会选中零张。

仅有元数据的组也可能有封面 ID。图库只在推荐帧和至少一张同组照片的 `fingerprint.hasVisualFeatures` 均为 `true` 时显示推荐。CLI 和 MCP 不操作 Mac 图库或删除原片。自动化可单独生成选片清单。假如要选的照片在 `tight.json` 中的 ID 为 `photo-00001`，将 `[{"itemId":"photo-00001","flag":"picked","rating":4}]` 保存为 `picks.json`，运行 `lumasway ingest copy --catalog tight.json --decisions picks.json --scope picked-only --reference-only --dest ./review --json`。MCP 的 `ingest_copy_batch` 会重扫来源目录，请用同一目录的最新完整扫描结果填入 `decisions`，并传入 `"scope":"picked-only"` 和 `"referenceOnly":true`。两者只写清单，原片和 Mac 图库保持不变。

macOS 的 CLI 和 MCP 默认关闭题材识别。启用时加 `--classify`，或在 `ingest_scan_and_group` 传入 `{"source":"./shoot","metadataOnly":true,"classify":true}`。请将发行包中的 `lumasway-scenes` 和 `lumasway` 放在同一目录。App 构建脚本会同时生成两者。每张照片的 `items[].scenes` 返回英文标签数组，如 `["street","architecture"]`。空数组表示没有可靠匹配，未请求分析或该照片无法分析时省略此字段。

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
| [原生界面设计规范](DESIGN.md) | macOS 和 iPhone 的布局与交互。[Mac 黑白配色、图标与数据用色](docs/planning/macos-studio-plan.zh-CN.md#mac-ui-rules) · [界面验收](docs/planning/macos-ui-verification.md#mac-style-checks) · [设计参考来源](ThirdParty/README.md) |
| [调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md) | **人类学习与 AI Agent 决策核心教材**：光学与人眼感知、亚当斯分区、主/聚焦/辅助三色理论、主观风格到精确参数拆解与护栏。 |
| [AI 接入指南](docs/guides/ai-providers-and-subscriptions.zh-CN.md) / [English](docs/guides/ai-providers-and-subscriptions.md) | [调研报告](docs/research/agent-integrations.zh-CN.md)涵盖官方 SDK、服务条款、密钥保护、CC Switch、MCP 与 ACP。 |
| [拍摄信息与可编辑预设](docs/guides/portable-looks.zh-CN.md) / [English](docs/guides/portable-looks.md) | 从修前修后、文字、XMP 和曲线制作预设，使用 LUT 和灰度蒙版，附 CLI 与 MCP 演练。 |
| [调色案例练习](docs/guides/grading-examples.zh-CN.md) / [English](docs/guides/grading-examples.md) | 16 个拍摄场景和四个可跟做的色卡练习。 |
| [调色知识库与预设来源](knowledge/grading-styles.json) | 48 套预设的参数、使用场景、注意事项、参考资料与方法论。 |
| [储卫民色彩课逐节核验](docs/guides/thomas-color-course-audit.md) | 45 节正课和先导片的原课定位及双语练习。 |
| [SD 卡批量导入与零大模型分组选片（中文）](docs/planning/batch-import-culling-design.zh-CN.md) / [English](docs/planning/batch-import-culling-design.md) | Capture One 选片交互调研、弄影的轻量选片设计、本地分组与 CLI/MCP 契约。 |
| [软件架构设计（中文）](docs/architecture/architecture.zh-CN.md) / [English](docs/architecture/architecture.md) | 深度模块 Rust 架构、Linear Rec.2020 + 显示域管线、混合 RAW 策略、`.photoproj` 协议与 CLI/MCP 契约。 |
| [Agent 技能说明](skills/lumasway/SKILL.md) | 供外部 Agent 通过 CLI 或 MCP 按第一性原理驱动 `lumasway` 的即用型 Skill。 |
| [完整项目计划 v2.0](docs/planning/project-plan.zh-CN.md) | 产品受众和范围、LightCraft 复用、BYOK 与外部 Agent、里程碑与验收门槛。 |
| [RAW 样本与评测基线](docs/planning/raw-baseline.zh-CN.md)与 [样本清单](fixtures/raw-corpus.json) | 多厂商 CC0 RAW 样片哈希与画质定量指标（CIEDE2000、PSNR、SSIM）。 |
| [上游来源说明](ThirdParty/README.md)与 [固定版本清单](ThirdParty/UPSTREAM.lock.json) | 上游项目的固定提交、文件哈希、设计参考和源码引入记录。 |

---

## 开源许可与版权声明

- 弄影（LumaSway）自有代码采用 **Apache License 2.0** 协议开源（[LICENSE](LICENSE)）。

### 参考项目

- [Phos](https://zenodeng.com/)（Zeno，[5.0.2 固定源码](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04)，MIT）为弄影的选片调度、XMP 合并、参考图对色、点颜色、复合蒙版和 ICC 软打样提供了设计参考。实现范围和差异见[联合验收记录](docs/planning/studio-parity-verification.md)。
- macOS 选片工作台参考了 Anicrop Studio 的眼部特写和相机对焦框，以及 Sift 的多窗格对比和快速切换预览，并借鉴了 Flipic Lens 从单张照片开始浏览的流程。 [Anicrop Studio（R4ksh4）](https://github.com/R4ksh4/AnicropStudio) · [Sift（kinyokun）](https://github.com/kinyokun/sift) · [Flipic Lens（xmasdong）](https://github.com/xmasdong/flipic)
- 第三方致谢、许可文件与上游溯源记录详见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)、[ThirdParty/README.md](ThirdParty/README.md) 与 [knowledge/grading-styles.json](knowledge/grading-styles.json)。
