<h1 align="center">弄影 · LumaSway</h1>

<p align="center">
  <strong>修光影，留真景。</strong><br>
  弄影是一款开源的 Mac RAW 与 JPEG 照片编辑器。AI 只提修图建议，不生成图片。<br>
  离线选片，把喜欢的色调带到整组照片。调整单独保存，原片保持不变。
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases/latest"><strong>下载 Mac 版</strong></a> · <a href="#try">试修示例照片</a> · <a href="docs/guides/mac-darkroom.zh-CN.md">暗房指南</a> · <a href="README.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases"><img src="https://img.shields.io/github/v/release/zwh42/LumaSway?include_prereleases&style=flat-square&color=F59E0B&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111114?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache--2.0-2563EB?style=flat-square" alt="Apache-2.0 License" /></a>
</p>

![同一构图，左侧固定 A01，右侧预览 L03 铂金柔调，旁边可继续挑选预设](docs/guides/assets/studio/presets-zh-Hans.png)

[匹配机内直出、四款内置 FilmSim 胶片和双机校时](docs/guides/portable-looks.zh-CN.md)

[摄影技能与预设导入](docs/guides/portable-looks.zh-CN.md) · 在 Agent 中选择摄影技能，审阅步骤后加入草稿。Mac 与 iPhone 共用 100 套内置配方，支持批量导入 RapidRAW 与 RawTherapee 预设。

[快速收藏与佳能 CR3 大图预览](docs/guides/portable-looks.zh-CN.md)

## 选片、调色与导出

- **连拍里，哪张对焦最准？** 导入时按连拍分组，RAW + JPEG 配对只算一张。在图库里并排放大 2–4 张，同步查看同一处细节，按 `P` 留下喜欢的画面。[选片与比较](docs/guides/studio-tools.zh-CN.md)
- **想让整组街拍有相似的色调？** 挑一张满意的照片作参考，选择只匹配色彩，或连同影调一起匹配。也可以用同一张照片的修前、修后版本估算出一套可编辑预设，下次拍摄接着用。[制作自己的预设](docs/guides/portable-looks.zh-CN.md)
- **同组照片怎样保留光线差异？** 以一张成片为代表作，锁定参数，逐张对比后再写入。[按图检索、构图评片与组照调色](docs/guides/series-review.zh-CN.md)
- **想压暗天空，又怕前景太暗？** 用线性渐变蒙版单独调整天空，再用曲线或 HSL 微调明暗和颜色。也可以[让 AI 提建议](docs/guides/ai-providers-and-subscriptions.zh-CN.md)，逐项查看参数后再决定是否应用。[局部调整](docs/guides/studio-tools.zh-CN.md)
- **同一张照片，发到网上还是留给后期？** 从保存的版本导出 sRGB JPEG 分享，或导出 16 位 TIFF 继续精修。回到 `.photoproj` 项目还能重新调整。[裁切与构图](docs/guides/crop-and-photo-info.zh-CN.md) · [导出设置](docs/guides/mac-darkroom.zh-CN.md)

<a id="try"></a>

## 用《雨后街角》试一次调色

1. 在空图库拖动样片上的分界线，或从「打开」菜单选择「打开示例照片」进入暗房。
2. 按 ⌘3 搜索 `A01`，点缩略图。等预览就绪，点照片下方的图钉固定 A。搜索 `L03`，比较两张小样。拖动分界线看墙面的层次和骑车人的轮廓。
3. 喜欢右边就点「应用 B」。若更喜欢左边，点「用 A」回到原来的强度，再点「应用」。按 ⌘E 导出 JPEG。固定的 A 只在本次编辑中保留。

[这轮改版的竞品与评价研究](docs/research/studio/README.zh-CN.md) · 图中为当前源码构建，已发布版本可能有所不同。

想知道下一张该怎么调？从[调色案例练习](docs/guides/grading-examples.zh-CN.md)挑一个相似场景，或读[调色第一性原理指南](docs/guides/color-grading-first-principles.zh-CN.md)。

## 安装与快速开始（macOS 15+ Apple Silicon）

1. 在 [GitHub Releases](https://github.com/zwh42/LumaSway/releases/latest) 下载同一版本的 DMG 与 `SHA256SUMS.txt`。用 `shasum -a 256` 计算 DMG 的摘要，逐字核对清单中对应的值。如果不一致，请停止安装。
2. 打开 DMG，将 `LumaSway.app` 拖入「应用程序」。
3. GitHub 版采用临时签名，未经 Apple 公证。若 macOS 提示无法验证开发者，请先阅读 [Apple 的说明](https://support.apple.com/zh-cn/102445)，确认来源可信后再打开。[Mac App Store](https://apps.apple.com/app/id6844073233) 另有沙盒版。

<details>
<summary>构建源码与验证发行包</summary>

可选：将内置 CLI 软链接到 `PATH`：
   ```sh
   ln -sf /Applications/LumaSway.app/Contents/Helpers/lumasway /usr/local/bin/lumasway
   ```

[Mac 商店版配置](distribution/mac-app-store/README.md#zh)使用本机顾问和沙盒文件授权。GitHub 直接下载版提供外部模型接入和命令行工具。

每个版本提供 DMG 安装包、App 的 ZIP 压缩包、独立 CLI 和 SHA-256 校验文件。[版本更新记录](CHANGELOG.md)

用 `gh workflow run release-macos.yml --ref main -f verify_only=true` 可在 GitHub 的 macOS 15 环境构建并校验发行包，此模式无需创建 Release。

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

</details>

---

## iOS

**自带 API Key 修图。** 在支持地区，iPhone 0.1.2 提供 17 个开放平台配置和 10 个交互套餐配置，含区域选项。使用已保存的密钥首次发送时确认授权，后续可直接发送，在「方案步骤」里查看每项改动。[全部端点与使用条件](docs/research/ios-byok.zh-CN.md)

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

**无模型选片与跨组查重。** 在图库选片或导入预览中点清单按钮，按画面属性筛选、比较相似帧、复核序列并限定张数。[操作和命令示例](docs/guides/studio-tools.zh-CN.md)。 Mac 图库和导入选片默认关闭「Apple Vision 题材与人眼精筛」，开关仅在本次运行生效。打开「存储卡与文件夹导入」的来源侧栏，勾选「下次扫描核对文件副本」，再选择目录或重新扫描。展开「文件副本」定位照片。只对同大小文件追加完整读取，按 SHA-256 判断副本。RAW 和伴生 JPEG 分开列出，不改变分组、评级或原片。

```sh
lumasway ingest scan --source ./shoot --find-duplicates --out scan.json --json
lumasway ingest review --catalog scan.json --limit 30 --per-group 2 --json
lumasway ingest filter --catalog scan.json --model-free --query 35mm --json
lumasway ingest regroup --catalog scan.json --model-free --preserve-groups --out clean.json --json
```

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
| [风格对比](docs/guides/style-review.zh-CN.md) | 比较预设建议强度和局部细节，保存偏好，用本机参考组检查组照。 |
| [候选复测与定向微调](docs/guides/proposal-review.zh-CN.md) | 在 Mac 和 iPhone 标记保护点，比较强度与前后读数，按需起草一次微调。 |
| [LUT 导出、蒙版与细节](docs/guides/look-tools.zh-CN.md) | 羽化画笔、取色保护、面部选区、多尺度降噪、色表往返误差和 16 位 PNG 校验。 |
| [原生界面设计规范](DESIGN.md) | macOS 和 iPhone 的布局与交互。[Mac 黑白配色、图标与数据用色](docs/planning/macos-studio-plan.zh-CN.md#mac-ui-rules) · [界面验收](docs/planning/macos-ui-verification.md#mac-style-checks) · [设计参考来源](ThirdParty/README.md) |
| [调色第一性原理指南（中文）](docs/guides/color-grading-first-principles.zh-CN.md) / [English](docs/guides/color-grading-first-principles.md) | **人类学习与 AI Agent 决策核心教材**：光学与人眼感知、亚当斯分区、主/聚焦/辅助三色理论、主观风格到精确参数拆解与护栏。 |
| [Agent 套餐](docs/research/agent-plans.zh-CN.md) | Mac 与 iPhone 上支持的个人套餐、图片输入及使用限制。 |
| [AI 接入指南](docs/guides/ai-providers-and-subscriptions.zh-CN.md) / [English](docs/guides/ai-providers-and-subscriptions.md) | [调研报告](docs/research/agent-integrations.zh-CN.md)涵盖官方 SDK、服务条款、密钥保护、CC Switch、MCP 与 ACP。 |
| [拍摄信息与可编辑预设](docs/guides/portable-looks.zh-CN.md) / [English](docs/guides/portable-looks.md) | 从修前修后、文字、XMP 和曲线制作预设，使用 LUT 和灰度蒙版，附 CLI 与 MCP 演练。 |
| [调色案例练习](docs/guides/grading-examples.zh-CN.md) / [English](docs/guides/grading-examples.md) | 16 个拍摄场景和四个可跟做的色卡练习。 |
| [调色知识库与预设来源](knowledge/grading-styles.json) | 100 套预设的参数、使用场景、注意事项、参考资料与方法论。 |
| [储卫民色彩课逐节核验](docs/guides/thomas-color-course-audit.md) | 45 节正课和先导片的原课定位及双语练习。 |
| [SD 卡批量导入与零大模型分组选片（中文）](docs/planning/batch-import-culling-design.zh-CN.md) / [English](docs/planning/batch-import-culling-design.md) | Capture One 选片交互调研、弄影的轻量选片设计、本地分组与 CLI/MCP 契约。 |
| [多端验收记录](docs/planning/platform-verification.md) | 平台能力、分层检查、跨端编译与运行验证范围。 |
| [软件架构设计（中文）](docs/architecture/architecture.zh-CN.md) / [English](docs/architecture/architecture.md) | 深度模块 Rust 架构、Linear Rec.2020 + 显示域管线、混合 RAW 策略、`.photoproj` 协议与 CLI/MCP 契约。 |
| [Agent 技能说明](skills/lumasway/SKILL.md) | 供外部 Agent 通过 CLI 或 MCP 按第一性原理驱动 `lumasway` 的即用型 Skill。 |
| [完整项目计划 v2.0](docs/planning/project-plan.zh-CN.md) | 产品受众和范围、LightCraft 复用、BYOK 与外部 Agent、里程碑与验收门槛。 |
| [RAW 样本与评测基线](docs/planning/raw-baseline.zh-CN.md)与 [样本清单](fixtures/raw-corpus.json) | 多厂商 CC0 RAW 样片哈希与画质定量指标（CIEDE2000、PSNR、SSIM）。 |
| [上游来源说明](ThirdParty/README.md)与 [固定版本清单](ThirdParty/UPSTREAM.lock.json) | 上游项目的固定提交、文件哈希、设计参考和源码引入记录。 |

---

## 开源许可与版权声明

- 弄影（LumaSway）自有代码采用 **Apache License 2.0** 协议开源（[LICENSE](LICENSE)）。

### 参考项目

- 感谢 dancancer 与 [RawLab](https://github.com/dancancer/RawLab) 社区贡献者。固定取样、[v0.18.0 暗房助手](https://github.com/dancancer/RawLab/releases/tag/v0.18.0)的候选复测和桌面窗口协作为弄影提供了设计参考。详见[独立实现与验收记录](docs/planning/proposal-review-verification.md)。
- [Phos](https://zenodeng.com/)（Zeno，[5.0.2 固定源码](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04)，MIT）为弄影的选片调度、XMP 合并、参考图对色、点颜色、复合蒙版和 ICC 软打样提供了设计参考。实现范围和差异见[联合验收记录](docs/planning/studio-parity-verification.md)。
- macOS 选片工作台参考了 Anicrop Studio 的眼部特写和相机对焦框，以及 Sift 的多窗格对比和快速切换预览，并借鉴了 Flipic Lens 从单张照片开始浏览的流程。 [Anicrop Studio（R4ksh4）](https://github.com/R4ksh4/AnicropStudio) · [Sift（kinyokun）](https://github.com/kinyokun/sift) · [Flipic Lens（xmasdong）](https://github.com/xmasdong/flipic)
- 第三方致谢、许可文件与上游溯源记录详见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)、[ThirdParty/README.md](ThirdParty/README.md) 与 [knowledge/grading-styles.json](knowledge/grading-styles.json)。
