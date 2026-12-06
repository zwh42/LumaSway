# 弄影（LumaSway）AI 照片编辑器项目立项与开发计划

**项目阶段**　立项与实施规划　｜　**版本**　1.2　｜　**资料与本机核查**　2026 年 12 月 6 日

面向产品负责人和后续开发 Agent。本文用中文交付。软件发布时的用户手册、CLI 参考和开发文档须同时提供中文和英文。

**产品命名。** 中文正式名为「弄影」，英文正式名为 **LumaSway**，CLI 命令为全小写的 `lumasway`。「弄影」出自北宋张先“云破月来花弄影”。LumaSway 读作 *LOO-muh sway*，Luma 借用影像中的明暗信号，Sway 取花影轻摇之意。[张先《天仙子》](https://zh.wikisource.org/zh-hans/天仙子_%28張先%29)

**阅读入口**　[产品范围](#scope) · [LightCraft 复用](#upstream) · [RAW 实测](#raw) · [国产模型与订阅](#providers) · [CLI 契约](#cli) · [Agent 任务表](#work) · [验收门槛](#acceptance)

<a id="scope"></a>

## 01　立项决定与交付边界

**建议立项。** 做一款摄影师可以在 Mac 上亲自微调、也能交给外部 Agent 操作的非破坏性照片编辑器。用自己的品牌和独立仓库，从 LightCraft 移植曲线、复用其 LUT 实现和参数设计。Apple 提供首选 RAW 解码路径。AI 负责提出可审阅的编辑配方，本地引擎负责原图到成片的每一个像素。

**立项基线 v1.2 · 2026-12-06。** 产品负责人决定售价、目标市场和正式最低系统版本。建议先交付 Apple Silicon Mac 上的签名公证下载版及配套 CLI。iOS 首期交付共享内核构建和真机试验，收费 App Store 版本单独排期。

| 面向谁 | 首版必须跑通的情境 | 可检查的结果 |
| :--- | :--- | :--- |
| 摄影师 | 导入 RAW/JPEG 和自己的 `.cube`，离线调色、对比、撤销、重新打开、导出。 | 原片哈希不变，项目恢复，导出含正确 ICC 和方向。 |
| BYOK 用户 | 在 App 内添加自己的 Key，选地区、服务商、模型，输入风格意图或加入参考图，审阅后继续手调。 | 看到发送对象、模型能看到的内容、参数差异和前后图。应用或丢弃由用户决定。 |
| 外部 Agent | 无窗口发现能力，生成或接收配方，预览、校验、应用、导出。已有模型的 Agent 可以直接提交配方。 | 同一项目被 GUI 或 CLI 编辑时得到一致结果。纯本地调用无需配置模型或二次付费。 |

**范围优先级。** v1 交付单图项目、非破坏性调整、3D `.cube`、RAW/JPEG 输入、sRGB JPEG 与带配置文件的 16 位 TIFF 输出、四家通用 API 适配、完整 CLI 和双语文档。随后可做 macOS stdio MCP、1D/Log LUT、批量队列与 iOS 完整界面。生成式移除/扩图、人脸识别、照片云盘和全量 Lightroom 兼容另行立项。

<a id="upstream"></a>

## 02　如何从 LightCraft 开始

建立独立 Git 仓库，按文件选取并保留来源。第一笔上游提交保存所选文件的原样快照，下一笔提交再做裁剪、桥接或移植。基线为 LightCraft `v0.22.0` / `84fad67b66816941bd8b35adf86f60ec5155413c`，其工作区锁定的 craft-libs 为 `b2d2a1e948c43d95aa769d4f0a06fe6b869edc39`。这既支持私有开发，也让后续开发者能追查一处像素差异来自哪次修改。[仓库][S01] [上游依赖][S04]

| 上游对象 | 具体取舍 | 首个可验证交付 |
| :--- | :--- | :--- |
| `lightcraft-color` 的 `MonotoneCurve` | 移植单调曲线构造与采样，并保留上游测试。用薄 Rust 静态库编译曲线表，一次传给 Swift 渲染器，每像素不跨语言调用。 | 恒等、端点、重复横坐标及非单调输入均与固定上游版本对算。 [源文件][S03] |
| `lightcraft-pipeline::lut`、`craft_develop::lut` | LightCraft 文件仅重新导出 API。实际 `.cube` 解析和三线性采样在 craft-libs。复用解析与参考采样，按项目哈希管理 LUT，渲染器可用 GPU 批处理。 | 以 2³/17³/33³/65³ 测试通道顺序、边界、强度和 GPU 误差。两项目分别登记授权。 [入口][S26] [实现][S05] |
| `lightcraft-develop`、CLI/MCP | 沿用稳定参数 ID、范围、功能发现的方法，制作逐项映射表并写明语义差异。仅暴露本产品实现且有实测的操作。 | `lumasway schema`、GUI、模型工具描述均由同一操作目录生成。每个 ID 有样片或数值断言。 [参数目录][S02] [上游 MCP][S13] |
| RAW、桌面 UI、素材 | LightCraft CLI 留作离线对照。Mac 与未来 iOS 使用原生 SwiftUI，用实际样片决定是否给特定机型启用 LightCraft RAW 备用路径。 | 首轮只引入曲线和 LUT 所需代码。每次引入新模块前更新依赖清单、画质与打包记录。 |

每次升级以固定提交比对来源、运行原样/修改后两套数值基准，再更新来源清单和样图。通用修复可自愿向上游提交。独立仓库并未改变所复制代码的作者或分发条件。[许可证及分项说明][S07]

<a id="raw"></a>

## 03　RAW、色彩和 LUT 的质量标准

**本机立项实验。** 在 Apple Silicon、macOS 26.6.2（25G83）上，用 Swift 逐张创建 `CIRAWFilter(imageURL:)`。每张均能按输出图像的完整尺寸写出并重开每通道 16 位 TIFF，另以 EV 0 和 +1 渲染两张长边 512 像素的 sRGB JPEG，七组像素亮度均发生变化。下表列 TIFF 的实际尺寸，iPhone 的方向已应用。LightCraft 列来自此前对同一批文件的 CLI 实测。它们是七个样本的结果，传感器处理路径、精确色彩、细节和其他系统版本仍要分别验收。[Apple 接口][S11] [样本清单][S10]

| 相机及样本编码 | Apple TIFF | LightCraft v0.22.0 输入路径 |
| :--- | :--- | :--- |
| Sony α7 IV · ARW lossless M | 4608 × 3072 | RAW 解码 |
| Canon EOS R6 Mark II · C-RAW | 6000 × 4000 | RAW 解码 |
| Fujifilm X-T5 · RAF | 7728 × 5152 | RAW 解码 |
| Nikon Z f · NEF lossless | 6048 × 4032 | RAW 解码 |
| Nikon Z f · NEF HE | 6048 × 4032 | 内嵌 JPEG 预览 |
| Olympus E-M10 Mark III · ORF | 4608 × 3456 | 内嵌 JPEG 预览 |
| iPhone 12 Pro · Apple ProRAW DNG | 3024 × 4032 | RAW 解码 |

**解码决策。** 用 `CIRAWFilter` 做 Apple 平台第一条路径，JPEG 走 Image I/O 并尊重嵌入 ICC/EXIF 方向。记录解码器、系统 build、压缩变体、输入类型和有效尺寸。分类至少包含 `mosaicRaw`、`linearRaw`、`embeddedPreview`、`raster`、`unverified`。Apple 渲染成功只记 `decoder=appleRaw`，RAW 类型由元数据与独立基准确认。未证实的相机允许试开并显示状态，内嵌预览默认限制为预览导出，CLI 需显式选择。机型白名单精确到压缩模式和系统版本。

**渲染顺序 v1。** 输入识别与方向 → RAW 解码/相机白平衡（JPEG 使用相对色温）→ 扩展线性工作空间与浮点曝光 → 高光、阴影与对比 → 色彩与细节 → 显示变换 → 主曲线与显示域风格 LUT → 裁切/尺寸与导出 ICC。固定工作空间暂定 extended linear sRGB，浮点保留越界值，直至约定输出边界。RAW 解码器已经执行的白平衡、色调或锐化须显式记录和校准，避免重复处理。配方写入 `renderVersion`、解码器标识与 LUT 哈希。跨 OS 色彩差异可追踪。

**LUT 和滤镜。** v1 接收显示域 sRGB 的 3D `.cube`。导入时显示或要求确认输入/输出色彩约定，因为文件通常不足以推断 Log、广色域或相机编码。校验 `LUT_3D_SIZE`、行数、有限数值、`DOMAIN_MIN/MAX`、红通道最快的网格顺序和资源上限。建议网格边长 2–65、文件 ≤32 MiB，边界由版本化 schema 公布。强度 0 为恒等，1 为完整 LUT，混合在声明的 LUT 域执行。1D、混合 shaper+cube、Log 转换首版返回具体原因。滤镜预设保存为参数配方，可引用内容哈希锁定的 LUT。[LUT 源码][S05]

**画质签收。** QA 使用有使用权的色卡、灰阶、肤色、逆光和高 ISO 场景，检查白平衡、暗部色偏、高光恢复、细节、方向和 ICC。对 RAW 路径用元数据、内嵌预览尺寸/内容和独立解码参考交叉核对，尤其复查 Nikon HE、Olympus ORF 与 ProRAW 的基础色调及增益图。GUI/CLI 同机同版本采用同一无损缓冲比对，浮点 GPU 与 CPU 设单独数值容差。记录有效画幅/裁边，使用同一参考变换测色差。原片哈希、输入模式和失效原因进入兼容表。

<a id="architecture"></a>

## 04　macOS 与未来 iOS 的共享架构

```text
Mac SwiftUI       macOS CLI       iOS SwiftUI（后续）
       \              |               /
           EditorKit · CommandCatalog
          /              |              \
    ProjectStore     RenderKit         AIKit
    配方与历史       Core Image        ProviderAdapter
    原子写入         Image I/O         权限策略与请求
                         |
                   UpstreamBridge
               曲线与 LUT · Rust 静态库
```

| 建议目录 | 所有权与接口 |
| :--- | :--- |
| `Apps/Mac/`, `Apps/iOSProbe/` | 文件选择、书签、预览、帮助和应用生命周期。iOS 探针使用系统选择器，将照片副本或经授权的引用交给内核。两平台分别管理授权、内存和取消。 |
| `Packages/EditorKit/`, `Schemas/` | 定义 `Asset`、`EditRecipe`、`EditPlan`、`ProjectRevision`、`CommandCatalog` 和错误码。GUI/CLI/未来 MCP 共用校验、预览、提交、撤销。 |
| `Packages/RenderKit/`, `Native/UpstreamBridge/` | `decode → inspect → render`。Rust 输出 LUT 数据和曲线表，C ABI 写清所有权、长度和释放规则，错误码跨界，Rust panic 不越界。产出 macOS arm64、iOS 真机 arm64 和 Apple Silicon 模拟器 XCFramework 切片。 |
| `Packages/ProjectStore/` | 单图项目包内保存版本化 JSON、历史、LUT 和缩略图，原片默认引用，可选择复制为可携项目。权限令牌保存在本机。源文件迁移后按哈希重连。 |
| `Packages/AIKit/`, `Tools/lumasway/` | 前者管理策略、地区、密钥引用、模型能力与请求，后者基于 Swift ArgumentParser 包装 EditorKit。共享内核只依赖 Foundation/Core Image 等跨 Apple 平台接口。 |

**一致性与恢复。** 跨进程以项目级排他锁加 `baseRevision` 比较并交换提交，使用临时文件与原子替换，把新 revision、操作 ID 和历史放在同一提交内，孤立缓存可重建。相同 `requestId` 和载荷重放返回原结果，ID 相同载荷不同则报冲突。所有写入遵循这一入口。崩溃前后、并发 GUI/CLI 和老格式迁移分别测试。外部链接丢失时保留项目，提示重新定位。

**可携项目的最小协议。** 建议项目包扩展名为 `.photoproj`。根部 `manifest.json` 保存 `formatVersion`、`assetId`、原片内容哈希、当前 revision、配方与历史引用，`assets/luts/<sha256>.cube` 存核验后的 LUT，可携模式另含 `assets/original/`。预览和直方图带渲染版本，可随时重建。绝对路径、访问书签、模型 Key 与用户云端授权都不进入可携数据。遇到较新且不认识的项目格式时只读打开并保留原文件。格式迁移先备份，成功提交后才更新版本。

**移动端约束。** 桌面 CLI 和 AppKit 只存在于 Mac 入口。共享库在进程内工作，iOS 不依赖 shell、外部模型进程或可下载插件。大图采用降采样预览，导出评估分块、峰值内存和后台取消。M0 就构建 iOS 切片，M2 起用真机测试 RAW、JPEG、LUT 和项目往返，系统版本、设备型号及实际兼容项写入矩阵。

<a id="providers"></a>

## 05　App 内 BYOK 与国产 Coding Plan

**两条可交付的入口。** 摄影师在 App 设置中直接录入自己的开放平台 Key，并在编辑器的模型选择器切换模型。外部 Agent 可以使用自身已有的模型，调用纯本地 `lumasway` 完成调整。后者不要求把其宿主工具的 Key 交给本 App，宿主和用户仍遵守各自套餐的用途规则。首版四家通用 API 都有开发任务，订阅按服务商、地区、用途及交互方式逐项核实。

| 服务商 | 首版 App 内普通 API（中国区候选配置） | 订阅渠道与实施决定 |
| :--- | :--- | :--- |
| 智谱 GLM | `https://open.bigmodel.cn/api/paas/v4`。按账户可用型号验证文本、视觉和结构化输出。海外 Z.ai 是独立配置。 | 官方说明 GLM Coding Plan 额度仅限 Coding 场景。修图 App 与其无人值守 CLI 不启用该套餐。 [通用 API][S15] [端点及用途][S14] |
| DeepSeek | `https://api.deepseek.com`。核查日官方表中 `deepseek-flash` 支持图像理解，`deepseek-v4-pro` 仅走文字规划。这一对适合做能力分流回归。 | 本次核实到官方按量 API，未找到适用于此 App 的第一方 Coding Plan 依据。其他云厂商代售或聚合套餐使用独立服务商 ID 和条款。 [模型与计费][S16] |
| MiniMax | `https://api.minimax.cn/v1`。以 `MiniMax-M4` 的图文请求为首个普通 API 候选，适配工具调用和各模型的思考参数限制。 | 中国区当前文档称 M Plan，订阅 Key 与按量 Key 独立，面向个人交互，生产环境建议按量。**首个订阅验证候选**为个人在 App 内交互修图，核实付费第三方客户端适用性及真 Key 后另行启用，CLI 批处理走普通 API。 [通用 API][S17] [M Plan][S24] [FAQ][S18] |
| Kimi / Moonshot | `https://api.moonshot.cn/v1`。普通平台以 `kimi-k3.1-pro` 为候选。对图片输入、响应协议、工具参数逐项验证。 | Kimi Code 公开规则面向个人交互，明确限制非交互自动化，商业集成指向开放平台。App 的商业版本采用普通 API，CLI 无人值守禁用 Kimi Code 订阅。 [通用 API][S19] [社区规范][S20] |

**套餐立项判断。** 首版把“在编辑器里选 GLM、DeepSeek、MiniMax、Kimi”作为验收需求。把“用个人订阅额度支付这次修图请求”作为独立功能，分别记录“可启用、限个人交互、待确认、此用途受限”。后两种状态在发请求前说明原因，提供同厂普通 API 的配置入口。MiniMax 的验证需覆盖三个具体情境，分别为本人在收费 App 内点击修图、外部 Agent 单次调用和无人值守批量运行。分别得出结论，单次成功连接只能证明接口可达。

**供应商配置契约。** `ProviderProfile` 固定 `providerId`、地区、`accountKind`、允许的主机、协议、Keychain 引用和 `modelId`。`CapabilitySnapshot` 记录 text/image/tool/schema、模型快照时间、证据链接、真 Key 测试日期及允许模式 `guiInteractive/cliUnattended`。通用层支持 OpenAI Chat Completions，确有需要时实现 Anthropic Messages 适配器，显式转换图片、工具参数和结束原因。模型列表接口缺失时用随版本发布的清单并允许验证新 ID。模板携带审核过的端点和用途，自定义端点复用同一权限策略。

**界面和验证。** 设置页依次选择服务商、地区、账户类型，填写 Key，选择模型并测试连接。测试说明是否会产生小额调用，发送合成测试输入，只收集脱敏结果。编辑器显示“可看照片 / 仅文字”“按量 / 订阅”“照片将发给谁”。模型、地区或账户计费方式变化后重新确认。401 提示更新 Key，403 提示资格或权限，429 遵循 `Retry-After`，模型下架时保留项目并让用户另选。避免在配额耗尽后自动切换收费账户。

**上线证据。** 每个服务商保留通用 API 的文字配方测试，视觉型另做“看图→配方→实际渲染”，只声明在具体账户、地区和模型上通过的能力。一组重放响应可支撑常规 CI，发布前四家各以授权测试 Key 完成一次真调用。尚缺真 Key 的渠道标记“待验证”，保留开放任务。订阅渠道另记录服务商条款版本、适用交互模式、核查日期、必要时的厂商答复及复核人。

<a id="recipes"></a>

## 06　从自然语言到可撤销的编辑

以“参考某摄影师的风格，保住天空层次，画面冷一点”为例。用户选原图、可选参考照和模型，App 显示可发送的缩略图或数值摘要。模型把意图拆成建议参数及理由，App 用本地引擎预览。用户可比较、减弱强度、移除某项或整组撤销。只有名字时把输出标作模型对风格的文字理解，用户选参考图且实际发送给视觉模型时，才显示“已参考这张照片”。两种模式的结果都能继续手调。

纯文本模型接收提示、当前设置、本地直方图/亮度分位数和可用参数，界面说明视觉限制，可以换视觉模型。视觉模式按需发送去元数据的原图/参考图缩略图，分别取得同意。模型输出只允许 `EditPlan` 中的确定性操作、有限数值及本地 LUT ID，执行器先验证，再预渲染，再显式提交。结构化输出不可用时解析同一 JSON 契约，校验失败可进行一次受限修复，仍失败则保留原状态和可读原因。取消或断网不写入编辑。

| v1 操作族 | 建议稳定 ID 与值域（产品定义） |
| :--- | :--- |
| 亮度与色彩 | `light.exposure` EV −5…+5，`light.contrast/highlights/shadows`、`color.saturation/vibrance` 为 −100…100。RAW `wb.kelvin` 与 `wb.tint` 依解码能力发布，JPEG 用 `color.warmth` 相对量。 |
| 曲线、细节、构图 | `curve.master` 的点在 [0,1]，横坐标递增，`detail.sharpness` 为 0…100，`geometry.crop` 用已校正方向的归一化矩形，`geometry.rotate90` 为整四分之一圈。 |
| 滤镜与配方 | `look.lut` 使用本地 SHA-256 标识和 0…1 的强度。操作目录声明单位、默认值、合法范围、输入类型和渲染顺序。色温不能在不支持的输入上伪装成绝对 Kelvin。 |

示例为拟定的持久化计划格式。`assetId` 由本地提供，`baseRevision` 绑定当前状态。验证失败时整组退回。模型仅提议操作，宿主填入并核对本地身份、revision 和重试标识。

```json
{
  "schemaVersion": 1,
  "assetId": "asset-01",
  "baseRevision": 0,
  "requestId": "edit-001",
  "operations": [
    {"op": "set", "id": "light.exposure", "value": 0.35},
    {"op": "set", "id": "light.highlights", "value": -18}
  ]
}
```

<a id="cli"></a>

## 07　面向 Agent 的 CLI 与可选 MCP

借鉴 CLI-Anything 的三个做法，让命令可发现、让机器读取结构化结果、在真实渲染后端测试完整任务。CLI 是签名的原生可执行文件，直接链接与 GUI 相同的 Swift 包，打开项目时无需启动桌面窗口。`lumasway --help` 面向人，`lumasway schema --json` 面向 Agent。另附可被外部 Agent 读取的双语调用指南、最小配方和恢复示例。[CLI-Anything][S25] [固定版本设计指南][S12]

| 拟定的子命令 | 接口承诺 |
| :--- | :--- |
| `lumasway schema`、`lumasway doctor`、`lumasway project create`、`lumasway inspect` | 发现操作、范围、版本、解码能力、当前 revision，`lumasway doctor` 默认离线、不显示 Key。`lumasway project create` 持久化引用并返回 assetId。 |
| `lumasway lut import`、`lumasway lut list`、`lumasway recipe validate`、`lumasway recipe apply`、`lumasway history list`、`lumasway history undo` | LUT 先校验再登记，`lumasway recipe apply --dry-run` 只给差异，正式提交需匹配 revision，撤销创建新 revision 并保留审计历史。 |
| `lumasway provider list`、`lumasway provider test`、`lumasway model list`、`lumasway ai plan`、`lumasway preview`、`lumasway export` | 本地 `lumasway preview` 可渲染尚未应用的计划。`lumasway ai plan` 返回计划或写入显式目标，不提交，真正发送前检查账户模式与媒体权限。导出默认拒绝覆盖，另设显式覆盖选项。 |

**一条完整工作流。** 下列为拟定接口，供实现者编写端到端测试。假定输入 `input.dng`、已配置的普通 API profile `my-api`、空的输出目录已备妥。Agent 有自己的模型时可从 `lumasway inspect` 取得身份和 revision，自行写入 `plan.json`，跳过 `lumasway ai plan`。CLI 默认无交互、无联网，所需网络操作显式选择。

```sh
lumasway schema --json
lumasway project create --input input.dng --project scene.photoproj --json
lumasway inspect --project scene.photoproj --json
lumasway ai plan --project scene.photoproj --profile my-api --input-mode summary \
  --prompt "Cool the shadows and keep detail in the sky" --out plan.json --json
lumasway recipe validate --project scene.photoproj --plan plan.json --json
lumasway recipe apply --project scene.photoproj --plan plan.json --dry-run --json
lumasway preview --project scene.photoproj --plan plan.json --out proof.jpg --json
lumasway recipe apply --project scene.photoproj --plan plan.json --json
lumasway export --project scene.photoproj --out final.tif --format tiff16 --json
```

**机器契约。** `--json` 时 stdout 恰好一份 UTF-8 JSON，stderr 只写诊断。统一信封含 `schemaVersion`、`ok`、`requestId` 和 `result` 或 `error{code,message,retryable}`。`--plan -` 从 stdin 读配方。成功退出 0，输入/schema 错误 2，格式/能力不足 3，凭据或权限 4，临时服务/限流 5，版本冲突 6，文件或渲染失败 7，套餐用途或隐私策略不允许 8。Agent 按稳定码决定重试，文本可本地化。`lumasway ai plan --input-mode preview` 另需指定如 `--allow-media-to my-api` 的显式授权，绑定本次使用的 profile 和地区，无交互运行永远不弹 GUI。项目本身和原片不能作为导出覆盖目标。

**MCP 路线。** v1 用 CLI 满足 Agent 调用。后续 `lumasway mcp` 通过 stdio 将 `lumasway inspect`、列出参数/LUT、计划校验、预览、应用、撤销和导出映射到同一服务层，所有参数及上下限与 CLI 的 `schemaVersion` 相同。将只读能力和写入能力分别声明，工具列表按当前输入的实际能力生成。 [上游设计][S13]

<a id="commerce"></a>

## 08　密钥、照片与商业分发

**信任边界。** App 通过系统 Keychain 保存用户自有 Key，以 provider、地区、账户及端点标识分隔，删除 profile 时可删除 Key。GUI 和已签名 CLI 验证共享访问权限，无法访问时 CLI 可从调用者显式设定的进程环境或受保护的 stdin 读取一次性密钥。避免命令行明文参数、日志、崩溃报告、项目包或远端托管。Key 永不进入模型提示词。网络端只走已选 HTTPS 主机，跨主机重定向不得转发 Authorization。CLI 在无凭据或 Keychain 锁定时返回结构化错误。[Keychain][S21]

**照片与费用。** 手动模式完全离线。AI 开始前显示服务商、地区、计费方式和待发送的数据，数值摘要也有告知。图片模式默认只提供长边 1024 像素的重编码 sRGB 缩略图，并剔除 GPS、EXIF、文件名、路径及可识别的项目 ID。参考图单独授权，用户可以预览实际传输图像并撤回将来的授权。原图默认保留在本地。取消并不会撤回已经发出的请求或供应商费用。离线演示模型只用合成响应并清楚标记。 [App Review 5.1][S22]

**许可和收费。** LightCraft 主体采用 MIT OR Apache-2.0，部分组件、资产和权重另有条款。建议对所选、确属双许可的代码采用 Apache-2.0，该许可允许修改、商业分发和私有产品。使用独立品牌，自己决定新代码的授权。分发源码和二进制时带上所选许可证、适用的版权/归属通知、上游 NOTICE 中与引入部分有关的内容，修改过的上游文件显著注明已修改。单写一句“感谢 LightCraft”不能履行这些义务。原图、LUT 包、预设、字体和模型权重分别核权，首发仅随包附带自制或已获再分发授权的资源。[LightCraft NOTICE][S07] [品牌条款][S08] [Apache §§4/6][S09] [craft-libs 许可][S06]

**发布路径。** macOS 首发建议 Developer ID 签名、公证与装订票据，发布同版本 CLI、校验值和授权说明，并测试全新机器。未来 iOS 可把本地编辑器做成付费下载，若在 App 内销售数字功能，按目标地区当期规则评估 StoreKit/IAP。BYOK 仅作为外部服务凭据。给审核人员提供无需个人付费 Key 即可体验的本地流程和可验证的 AI 演示安排，提交前复核 2.1、3.1 和 5.1，尤其是第三方 AI 接收个人数据前的明确许可。上游开源授权与苹果商店批准分别成立。[公证][S23] [审核指南][S22]

<a id="docs"></a>

## 09　双语文档、代码注释与归属规范

| 交付物 | 中英文同步要求 |
| :--- | :--- |
| 入口与用户手册 | `README.md`（EN）与 `README.zh-CN.md` 互链。`docs/{en,zh-CN}/` 各含安装、快速开始、RAW 兼容表、LUT/色彩、BYOK、隐私、导出与故障排查。中文文档使用「弄影」，英文文档使用 LumaSway，两种语言的终端示例都使用 `lumasway`。界面文本放 String Catalog，参数 ID 与错误码跨语言稳定。 |
| Agent 与开发指南 | 双语维护 CLI 契约、示例、权限和重试、项目格式、架构、决策记录、上游升级、构建/签名以及发布说明。`AGENTS.md` 指向两种语言的同版本入口。示例从同一组 schema/fixture 生成并在 CI 实际运行。 |
| 注释与引用 | 公共接口使用 Swift DocC `///` 或 Rustdoc `///`，说明单位、色彩域、范围、并发、所有权和错误。内部注释用英文解释必要原因，只有跨语言术语需要时添加中文。算法或移植段落引用原文件、提交和出处。公开行为的两份文档保持完整。 |
| 归属与核查 | `ThirdParty/UPSTREAM.lock.json` 记录项目、URL、SHA、原/目标路径、所选许可证、修改说明与升级负责人。`LICENSES/` 存原文，`THIRD_PARTY_NOTICES` 汇总适用声明。Mac/iOS“关于 → 开源许可”与 `lumasway licenses` 均能离线读取同一份内容。 |

改动上游文件时保留原头部，追加如 `Modified by <product author>, <date>: <specific change>. Upstream: <project>@<SHA>/<path>.`。致谢页可写“本产品的色调曲线衍生自 LightCraft，3D LUT 解析衍生自其依赖 craft-libs。感谢 ArtCraft Team 及项目贡献者。”实际发布时与最终引入的文件一致。英译中的法律说明明确为说明文字，随包保留许可证原文。每个 PR 检查双语页面标识、链接、参数和命令示例，维护者复核关键翻译。

<a id="work"></a>

## 10　实施顺序、资源与任务交接

**建议投入。** 一名熟悉 Swift/图像管线的负责人，一名负责 AI/CLI 的开发者，配摄影画质复核、双语校对和发布测试。初估 12–18 人周，按两名开发者有部分并行时间估算约 7–10 个日历周，M0 原型后用实测数据重估。预算单列测试模型调用、Apple 开发者账户、签名/公证构建、至少一部 iPhone、样片授权与测试存储。收费、预算上限及发布日由产品负责人决定。

| 里程碑 | 建议时间窗 | 可交接成果 |
| :--- | :--- | :--- |
| M0　基线与技术验证 | 第 1 周 | 独立仓库、上游溯源、首个 macOS/iOS 构建、双语术语表、样片矩阵和供应商资格清单。确定最低支持系统和基准机器。 |
| M1　本地闭环 | 第 2–3 周 | Mac 与 CLI 打开同一 RAW/JPEG，导入 LUT，应用曝光/曲线，重开项目并导出。比较输出和失败路径。 |
| M2　AI 修图与移动验证 | 第 3–6 周 | App 内四家普通 API 配置、预览/应用/撤销、纯文字与视觉分流，iPhone 真机运行共享库。订阅候选单独记录结论。 |
| M3　公开测试版与发布候选 | 第 6–10 周 | CLI 契约冻结、双语文档跑通、RAW/隐私/并发回归、四家真调用记录、签名公证包、许可证和回滚流程。 |

Agent 按下表依赖领取任务，先查看输入，再在各自目录提交交付物和验收证据。T01 → T02/T03 → T04 → T05/T06 是首个可演示版本的关键链。T07 可在影像内核开发时并行。

| 任务 | 依赖与负责人 | 实施交付 | 完成条件 |
| :--- | :--- | :--- | :--- |
| T01 · M0 | 仓库与发布负责人 | 输入为两组固定上游 SHA。建立 `ThirdParty/`、`LICENSES/`、`docs/` 和版本策略，登记来源与实际复制的文件。 | 从一份干净检出重建来源清单，逐文件核对许可证、版权与修改记录。无品牌素材进入包。 |
| T02 · M0 | T01 · 内核负责人 | 定义 `Schemas/`、`CommandCatalog`、错误码、配方序列化、迁移规则及三份最小有效/无效示例。 | 同一份契约生成 CLI 能力列表、UI 值域与 AI 可用工具。未知操作、越界数值和不适用输入均有可断言的错误。 |
| T03 · M0–M1 | T01 · 影像负责人 | 在 `Native/UpstreamBridge/` 实现曲线和 LUT 子集、C ABI、macOS/iOS 切片及数值对照。建立七个 RAW 的来源与哈希清单。 | 模拟器和 Mac 可编译并调用同一桥接函数。恒等 LUT、非恒等 LUT、边界和裁剪样例通过。 |
| T04 · M1 | T02、T03 · 影像/内核 | 在 `RenderKit` 接入 Apple RAW、JPEG、ICC 与导出，在 `ProjectStore` 做项目包、revision、原子提交及重开。 | 至少一张 RAW 和一张 JPEG 经真实引擎应用曝光、曲线和 LUT 后导出。非恒等编辑改变像素，原片 SHA 不变，重复提交只生效一次。 |
| T05 · M1–M2 | T04 · Mac 负责人 | 在 `Apps/Mac/` 完成导入、编辑侧栏、前后对比、缩放、LUT 管理、撤销/重做、保存与导出，预留 AI 计划审阅。 | 断网从空项目完成手动修图，重新打开后配方和 LUT 相同，支持键盘操作、VoiceOver 标签、工作中取消和资源缺失提示。 |
| T06 · M1–M3 | T04 · CLI 负责人 | 在 `Tools/lumasway/` 实现第 07 节的本地命令、JSON 信封、冲突恢复、许可证查看和无 GUI 安装指引。 | 外部 Agent 只看 `lumasway --help` 与 schema 即可完成从导入到导出。全新 shell 与含空格路径通过，GUI/CLI 同机无损缓冲一致。 |
| T07 · M0–M2 | T01、T02 · AI 负责人 | 在 `AIKit/Providers/` 建四家普通 API 配置、地区和模式策略表、Keychain 管理、协议适配、能力探测与回放样本。 | 四家均有脱敏契约测试。错误 Key、限流、模型下架、纯文字模型收到图片、受限套餐无人值守场景分别通过测试。 |
| T08 · M2 | T05、T06、T07 · AI/Mac | 交付 App 内模型选择器、数据预览与授权、流式状态、生成配方和应用。CLI 增加 `lumasway ai plan`。用户可单独选择参考图。 | 同一模型生成的同一份计划在 GUI/CLI 可重放。用户可以改动 AI 建议、取消、丢弃、整组撤销。实测请求中无原片路径或 GPS。 |
| T09 · M2 | T03、T04 · iOS 负责人 | `Apps/iOSProbe/` 在真机完成系统选图、RAW/JPEG 读取、套 LUT、导出和打开 Mac 可携项目。记录模型、系统和内存峰值。 | 在 iPhone 低内存或后台中断时保住项目。可携项目返回 Mac 后再次渲染成功，两个入口复用同一内核。 |
| T10 · M2–M3 | T04、T06、T08、T09 · QA | 建立画质、性能、隐私、供应商、并发与迁移证据包，按第 11 节逐项记录实测值、版本和责任人。 | 在指定软硬件上完成 RAW 兼容矩阵、四家真 Key 验收及 CI 回归。未认证能力在 UI/CLI 均不能被列为已支持。 |
| T11 · M0–M3 | T02 · 文档负责人 | 从 M0 建双语术语表，随各命令补齐用户/Agent/开发手册、CLI 速查、FAQ 与迁移指南。 | 验收时取 T05–T10 的真实记录，中文和英文新用户各按对应文档完成一次无开发环境的安装、手动及 AI 修图。 |
| T12 · M3 | T05、T06、T08、T09、T10、T11 · 发布负责人 | 打包同版本 Mac App 和 CLI，核对签名、公证、归属与内置资源，发布版本说明、恢复旧版本和项目备份的操作步骤。 | 在干净 Mac 上安装、公证验证、离线手动编辑、显式联网 AI、许可证和 CLI 均通过。记录已知兼容边界与回退路径。 |

**首周给 Agent 的派工。** 先提交上游快照、许可清单、架构决策和样片哈希，然后用一张 DNG、一张 JPEG、一份恒等和一份非恒等 `.cube` 跑出第一对真实成片。同期冻结 `light.exposure` 与 `look.lut` 两项最小契约，做一个本地模拟模型返回这两项建议。第一个演示验收点是“能从 App 和终端重现同一张改过的照片”。

<a id="acceptance"></a>

## 11　验收计划与发布门槛

下列指标是建议的验收目标。除第 03 节明确说明的样本实验外，产品性能、供应商真 Key、iOS 真机和 App Store 审核都属于后续开发阶段。M0 由负责人登记测试机器、OS、解码版本、输入哈希、预热方法和测量脚本。阈值调整须在架构决策记录中写明原因。

| 项目 | 如何测 | 通过条件 |
| :--- | :--- | :--- |
| 原片保护与项目恢复 | 保存前后、导出失败、磁盘写满、重复请求、GUI 与 CLI 并发各执行一次。 | 原片 SHA-256 始终一致。项目处于某个完整 revision，一次写入胜出，旧 revision 返回冲突，撤销可恢复上一组参数。 |
| 格式与色彩 | 七个 RAW 样本分机型/压缩模式测试，另测 sRGB 与 Display P3 JPEG、带方向标记的竖图、无 ICC JPEG、损坏文件和缺失引用。 | 每个样本都有实际路径、尺寸、预览状态和证据。空白、方向错误、静默预览冒充 RAW 均判失败。无 ICC JPEG 首版假设 sRGB 并显示推定状态。 |
| 控制、LUT 与像素一致性 | 在相同机器、OS、引擎、输出空间比对 GUI/CLI 的无损像素。给 GPU 使用确定性输入色条和 RGB 角点，并用 CPU 上游采样作参照。 | 同配置两入口的整数缓冲逐像素一致。浮点 LUT 在非裁切的 [0,1] 合成网格上最大绝对通道差暂定 0.002，强度 0、恒等曲线严格旁路。允许误差不延伸至通道颠倒、色域或方向异常。 |
| 主观画质与可重复性 | 用授权参考照片和同一色彩管理条件做盲评，保存原片、基准配方、色卡/灰阶以及肤色、亮部、暗部细节裁片。 | 摄影复核人签收首批声明支持的相机和设置。每一版都提交和上版的差异图，明显色偏、肤色断阶、意外剪裁先修复再扩机型。 |
| 响应与内存 | 建议初始参考机 M1、16 GB、24 MP RAW、长边 2048 的暖缓存预览，记录 30 次 p50/p95、冷开首帧与全尺寸导出耗时。 | 初始预算为暖预览 p95 ≤300 ms，冷开可编辑首帧 ≤4 秒，全分辨率 16 位 TIFF ≤20 秒、导出进程峰值 ≤3 GiB。首次加载、模型网络延迟和 iPhone 单独报表。 |
| AI 能力与修图质量 | 四家普通 API 各跑真实账户，建 20 条中英文意图样例，覆盖肤色、天空、黑白、参考图和纯文本。固定模型/输入，检查计划与最终图。 | 合成边界测试拒绝全部非法命令。20 条任务至少 18 条给出可执行且符合方向的修改，由摄影复核人看图确认。结果按模型拆分，显著失效的模型不标为推荐。 |
| 隐私与费用 | 拦截测试环境请求核对 MIME、维度、元数据、主机及媒体授权，用服务端夹具触发 401/403/429、超时、取消、重定向和套餐受限。 | 离线编辑零外发。受限模式零请求。密钥、原片与 GPS 不出现在日志或计划中，账单渠道不被自动替换。任何重试有次数上限，已发送且结果不明的计费请求不自动重发。 |
| 打包、文档与平台 | 在干净 Mac 重放两种语言的文档示例，检查许可证、签名、公证，构建 iOS 真机/模拟器切片并在真机走一遍项目往返。 | 可独立安装和调用 CLI，示例和退出码稳定，二进制归属可离线读，iOS 往返留下设备与结果。所有支持声明均能定位到证据。 |

<a id="risks"></a>

## 12　风险、决策归属与上线顺序

| 会改变项目方向的问题 | 负责人及动作 |
| :--- | :--- |
| 套餐条款改变，或供应商不覆盖付费修图客户端 | AI 负责人维护独立的套餐资格表。先发已验收的同厂普通 API，MiniMax 个人交互走单独验证，不把订阅承诺写入商店文案。 |
| Apple 更新系统后 RAW 外观变化，特定压缩格式回退 | 影像负责人记录 OS/build、解码器和样片，跨正式支持的系统复测。发生回归时限定对应组合，显示真实输入路径，有合格参照才启用备用解码器。 |
| 全量移植成本、Rust 桥接或内存超预算 | 内核负责人把桥限制为曲线与 LUT 表。若移动端切片或性能未达标，评估带来源的 Swift 小范围移植，以相同上游数值用例验收，记录选择。 |
| 上游更新与额外许可义务 | 发布负责人核对锁文件和实际链接的代码、字体、数据、权重，生成组件清单。无法确认再分发权的资产先用自制样本或系统功能替代。 |
| 商店审核、模型费用或第三方照片处理影响商业模式 | 产品负责人决定 Mac 直发定价与 iOS 商店策略，上线前按目标市场复核付款、隐私说明和服务条款。价格与推理费用分开告知用户。 |

**上线顺序。** 先交付无需 Key 的本地编辑与原生 CLI，再让测试用户通过四家普通 API 完成真实修图，然后发布签名公证的 Mac 测试版。iOS 首期验收共享内核、设备内存和项目迁移，待这些数据齐备后再排完整产品。收费方案与最低 OS 在各自里程碑由产品负责人确定。

## 资料索引

源码以正文所列上游版本为基线。服务条款、模型和系统支持均可能更新，正式发布时复核所选地区对应的官方文档。

- **源码与授权**　[LightCraft v0.22.0][S01] · [LightCraft · controls.rs][S02] · [LightCraft · spline.rs][S03] · [LightCraft · Workspace dependencies][S04] · [craft-libs · lut.rs][S05] · [craft-libs · Cargo.toml][S06] · [LightCraft · NOTICE][S07] · [ArtCraft · Brand license][S08] · [Apache License 2.0 §4, §6][S09] · [LightCraft · LUT re-export][S26]
- **RAW 与平台**　[LightCraft · RAW sample manifest][S10] · [Apple · CIRAWFilter][S11] · [Apple · Keychain services][S21] · [Apple · App Review Guidelines][S22] · [Apple · Notarizing macOS software][S23]
- **CLI 与 MCP**　[CLI-Anything · upstream project][S25] · [HKUDS · CLI-Anything / HARNESS.md][S12] · [LightCraft · MCP][S13]
- **模型平台与套餐**　[Z.ai / BigModel · provider configuration][S14] · [BigModel · API quick start][S15] · [DeepSeek · model capabilities and billing][S16] · [MiniMax · OpenAI-compatible API][S17] · [MiniMax · M Plan FAQ][S18] · [Kimi · Developer API][S19] · [Kimi Code · Community Guidelines][S20] · [MiniMax · M Plan overview][S24]

[S01]: https://github.com/storytold/lightcraft/tree/84fad67b66816941bd8b35adf86f60ec5155413c
[S02]: https://github.com/storytold/lightcraft/blob/v0.22.0/crates/develop/src/controls.rs
[S03]: https://github.com/storytold/lightcraft/blob/v0.22.0/crates/color/src/spline.rs
[S04]: https://github.com/storytold/lightcraft/blob/v0.22.0/Cargo.toml
[S05]: https://github.com/storytold/craft-libs/blob/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/crates/develop/src/lut.rs
[S06]: https://github.com/storytold/craft-libs/blob/b2d2a1e948c43d95aa769d4f0a06fe6b869edc39/Cargo.toml
[S07]: https://github.com/storytold/lightcraft/blob/v0.22.0/NOTICE
[S08]: https://github.com/storytold/lightcraft/blob/v0.22.0/docs/brand/LICENSE-brand.txt
[S09]: https://www.apache.org/licenses/LICENSE-2.0
[S10]: https://github.com/storytold/lightcraft/blob/v0.22.0/xtask/src/raw_samples.rs
[S11]: https://developer.apple.com/documentation/coreimage/cirawfilter
[S12]: https://github.com/HKUDS/CLI-Anything/blob/34f519533bc175d2fe287ab8316b0dd99bb9cc43/cli-anything-plugin/HARNESS.md
[S13]: https://github.com/storytold/lightcraft/blob/v0.22.0/docs/mcp.md
[S14]: https://zcode.z.ai/cn/docs/configuration
[S15]: https://docs.bigmodel.cn/cn/guide/start/quick-start
[S16]: https://api-docs.deepseek.com/zh-cn/quick_start/pricing/
[S17]: https://platform.minimax.cn/docs/api-reference/text-openai-api
[S18]: https://platform.minimax.cn/docs/m-plan/faq
[S19]: https://platform.kimi.com/docs/get-api-key
[S20]: https://www.kimi.com/code/docs/en/kimi-code/community-guidelines.html
[S21]: https://developer.apple.com/documentation/security/keychain-services
[S22]: https://developer.apple.com/app-store/review/guidelines/
[S23]: https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
[S24]: https://platform.minimax.cn/docs/m-plan/intro
[S25]: https://github.com/HKUDS/CLI-Anything
[S26]: https://github.com/storytold/lightcraft/blob/v0.22.0/crates/pipeline/src/lut.rs
