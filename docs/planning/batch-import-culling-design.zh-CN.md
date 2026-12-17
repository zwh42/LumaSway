# 批量导入（SD 卡）与非大模型初步分组选片 · 竞品深度调研与设计方案

**日期**：2026-12-10（升级 Sony 连拍序列硬切分与本地初筛质检）  
**适用端**：macOS 端（弄影 LumaSway）、跨平台 Rust 核心 (`lumasway-imaging`)、`lumasway` CLI 与 `lumasway mcp`  
**核心约束**：**完全不使用大模型（Zero-LLM）**，全部基于本地确定性 EXIF / Sony MakerNote 元数据 + 经典计算机视觉特征 + macOS 15 端侧 Apple Vision 精筛 + 高性能多线程并行处理。

[English](batch-import-culling-design.md) · [当前产品范围](project-plan.zh-CN.md#scope) · [Capture One 选片调研与弄影取舍](#capture-one-culling)

[无模型计算摄影计划](computational-photography.zh-CN.md) · 下文记录的非大模型流程包含可选 Apple Vision。T10 新路线独立验证完全不调用模型的分组、分类和选片。

---

<a id="shoot-review"></a>

## 2026-12-14 · T10b–d 无模型选片报告

[操作与示例](../guides/studio-tools.zh-CN.md) · [Rust 内核](../../crates/lumasway-imaging/src/ingest/review.rs) · [研究计划](computational-photography.zh-CN.md)

**入口与边界。** `ingest review`、`ingest_review_catalog`、C ABI `lumasway_ingest_review_json` 和 Mac 的图库及导入前清单共用报告 v1。报告只读目录，不打开其中的路径，不读取题材、Vision 精筛或原推荐分。Mac 展示缩略图时另需读取预览。图库将各文件夹的扫描编号映射到本次图库标识，保留组界。跨文件夹可以查相似，不能拼接拍摄序列。原有 SHA-256 核对仍须在扫描时显式启用。

| 报告字段 | 判读方法与首轮规则 |
| --- | --- |
| `frames` | 每张给出标识、预览来源、标签、细节、噪声、技术分、原因及可用备选。长边至多 512 像素，短边小于 48 时弃判。在 4×4 区域中，用对角 Haar 响应的绝对中位数估计噪声，两个尺度梯度的较小值取第 95 百分位，再减三倍噪声。细节和噪声均以 8 位预览灰度为单位。未指定区域时用 16 块排序后第 13 个细节值和第 9 个噪声值。细节低于 6 则技术分为空。局部细节按 100d/(d+32) 压缩，占 75%，预览曝光占 25%。仅为预选启发式，不衡量审美。 |
| `links` | pHash、dHash、亮度布局分桶加时间邻域，每帧最多复核 6 个前序候选。超过预算时 `truncated` 为真。24×24 四方向边缘在横纵各 ±6 格内做平移搜索。匹配须有足够覆盖、边缘一致度至少 68.5% 且领先次优至少 2.5 个百分点。未对齐但指纹分达 82% 的仅提示相似。位移从左图到右图，变化格按左图行优先 0–15 编号。相同预览来源、尺度、整格映射误差不超过一个边缘格时才给出对应细节，排除最大变化格。 |
| `sequences` | 保留连拍与包围分组。新增提示要求 EXIF 时间、同目录、相机型号与焦距字段一致及连续配准。三帧同向移动提示全景，三帧近静止且细节峰移动提示焦点堆栈，五帧近静止且间隔至少约一秒、偏差不超过 10% 提示延时。允许多标签。缺字段相等不能证明同一机身，跟拍、自动对焦和定时连拍均可能误报。 |
| `selectedIds`、`conflicts` | 锁定、组覆盖、补充画面、相似备选依次处理，同分保留目录顺序。锁定超额只返回锁定项。包围与推测的创作序列默认整组留待人工处理。经过文件核对的相同主文件只自动选一张，伴生 JPEG 不参与此限制。视觉相似项仍可补足配额。所有结果不自动写回。 |

**标签。** `portrait / landscape / square` 指画幅。`long-lens / wide-angle` 仅按 35 mm 等效焦距 ≥85 / 1–28 mm 判断。`low-key / high-key` 按预览均值 <0.32 / >0.68 判断。`warm / cool / warm-accent` 使用 OKLab b 轴和空间格数量。`open-top / vertical-lines` 反映上部边缘稀疏或竖向边缘偏多。`clipped / noisy` 提示近白 ≥2%、近黑 ≥15% 之一或噪声估计 ≥6。`unknown`、`similar` 和 `burst / bracket / panorama / focus-stack / time-lapse` 支持组合检索。以上均为实验阈值。

**验证。** macOS 26.7.3 arm64，工作区 0.3.2。改动涉及 Rust ingest 与 review、CLI/MCP、FFI 与头文件、Swift 桥接、图库与导入状态、清单视图、双语说明及测试。运行 `cargo clippy --locked --workspace --all-targets -- -D warnings`、`cargo test --locked --workspace`（223 通过，跳过 Metal 与外部 RAW 语料两项）、`swift test --package-path Apps/Mac`（152 通过）。A–B–A 样片按 2 张配额返回 01、02，01 与 03 边缘一致度 100%。覆盖 CLI/MCP 全报告及 Mac Swift/FFI 的完整扫描、后台补测与跨文件夹同名编号。合成图测试平移、周期纹理、噪声与模糊，模拟元数据和细节峰测试序列保护与冲突。未以真实拍摄集校准。

**目录压力测试。** 将三条样片记录循环扩充并分配独立编号，每项单独成组，关闭副本核对。单次 release CLI `ingest review --catalog many.json --limit 30 --json`，含 JSON 读写。1,000 项约 0.07 秒、峰值约 48 MiB，10,000 项约 0.53 秒、377 MiB，均触发候选截断。仅代表重复记录的机器输出，未测读卡、真实扫描、Mac 界面延迟或 p95。

**缺口。** 尚未验证模型调用计数、真实拍摄召回率、旋转与透视、原尺寸焦区或传感器通道余量。标记来自预览，未做语义判断或自动合成。iOS 无批量工作台，使用桌面端。界面验证包括 Swift 状态与桥接测试和[安装后图库实测](macos-ui-verification.md)。

## 2026-12-13 · T10a 与 T10b 首批实现

**无模型选片与跨组查重。** Mac 图库和导入选片默认关闭「Apple Vision 题材与人眼精筛」，开关仅在本次运行生效。打开「存储卡与文件夹导入」的来源侧栏，勾选「下次扫描核对文件副本」，再选择目录或重新扫描。展开「文件副本」定位照片。只对同大小文件追加完整读取，按 SHA-256 判断副本。RAW 和伴生 JPEG 分开列出，不改变分组、评级或原片。

CLI 扫描默认不请求题材。对旧目录使用 `--model-free`，筛选时忽略 scenes，重分组时清除题材和混合测量，重算组内提示及封面。加 `--preserve-groups` 可保留分组。Vision 可能覆盖原始锐度和问题列表，丢失可信来源的项标为 `unknown-rescan-required`，不会按 JSON 中的路径打开文件。需要时从原片重新扫描。Mac 在当前会话关闭 Vision 时先恢复已保存的 Rust 读数。暗房中主动发起的蒙版与 AI 编辑不受此开关控制。

```sh
lumasway ingest scan --source ./shoot --find-duplicates --out scan.json --json
lumasway ingest filter --catalog scan.json --model-free --query 35mm --json
lumasway ingest regroup --catalog scan.json --model-free --preserve-groups --out clean.json --json
```

MCP 的 `ingest_scan_and_group` 传 `findDuplicates: true`，`ingest_filter_catalog` 和 `ingest_regroup_catalog` 传 `modelFree: true`。即使使用 `--fast`，显式查重仍会读取同大小文件。未查重时省略 `duplicateCheck`，已查时 `sets` 列出匹配的 `itemId` 和 `companion`，`unreadable` 列出空文件或读取失败项。结果只代表扫描时的文件内容。

## 01　竞品深度调研：底层算法与上层交互

初版调研覆盖插卡导入、分组、初筛和精修交接。表格保留了当时的原型参考。当前取舍见[选片设计](#capture-one-culling)。

| 竞品 / 方案 | 定位 | 底层算法与技术路径 | 上层交互与工作流亮点 | 可借鉴点与取舍 |
| :--- | :--- | :--- | :--- | :--- |
| **Photo Mechanic** | 职业新闻/婚礼高速插卡与选片标杆 | 直接提取 RAW 内嵌 JPEG（不做全量解拜耳）；RAW+JPEG 同名配对作为单一逻辑单元；基于流式校验与并发复制实现零卡顿导入与增量去重。 | `Cmd+G` 插卡导入，自动发现 `DCIM` 卷；支持按日期/模板归档与跳过已导入文件；纯键盘极速选片（`P`/`X`/`U`、`1–5`、`Z` 1:1 对焦检查、自动跳下一张）；写标准 `.xmp` 侧车文件。 | **全部核心交互必须吸收**：自动识别 SD 卡 `DCIM`、RAW+JPEG 自动配对、不解全尺寸 RAW 即秒出预览、纯键盘选片与 `.xmp` 互通。 |
| **Adobe Lightroom Classic** | 综合 DAM + 调色标杆（Auto-Stack / Assisted Culling） | 按拍摄时间自动堆叠（`DateTimeOriginal` 间隔阈值）；视觉相似堆叠（内容/构图相似度）；清晰度/对焦质量打分并自动把最佳帧置顶作堆叠封面。 | 调节时间间隔或相似度滑块时**实时预览预计分组数**（打破黑盒焦虑）；每组自动高亮推荐封面；始终保留人工一键覆盖权。 | **必须吸收**：指纹缓存 + 滑块实时重分组（毫秒级零重读）；每组推荐最佳封面帧但绝不强制替用户做艺术决定。 |
| **Capture One** | 专业 RAW 工作流，覆盖导入前与入库后选片 | 官方确认按内容相似度分组，具体特征和聚类方法未公开。 | Importer 和 Cull 提供 Grid、Viewer 和可调相似分组。按星级或色标可自动推进。主 Viewer 另有固定参考帧功能。 | 借鉴快速预览、分组总览、连续翻片与固定参考帧。取舍见下文。 |
| **Narrative Select** | 人工主导的辅助选片工具 | 本地快速 RAW 预览读取 + 局部清晰度/锐度评估 + 场景分组。 | **Scenes 分组视图** + 清晰度红/黄/绿直观角标；突出“算法整理排序，人类做最终审美裁决”。 | **必须吸收**：克制透明的技术指标角标（清晰度分值 + 过曝/欠曝裁切提示），不喧宾夺主。 |
| **FastRawViewer** | 极速 RAW 审片与曝光检查 | 极速提取 TIFF/CR3/RAF 内嵌 JPEG 预览 + 实时高光/阴影裁切比例 + 边缘锐度指标。 | 零延迟切图，底部清晰展示焦距、光圈、快门、ISO、曝光裁切与清晰度数据。 | **必须吸收**：Rust 层原生支持 TIFF/EXIF、Canon CR3 (`PRVW`) 与 Fujifilm RAF 内嵌 JPEG 极速提取，无需启动重型 RAW 解码。 |
| **digiKam** | 开源本地 DAM | 按拍摄时间/连拍/文件名分组；基于 OpenCV Haar 小波视觉指纹 + 汉明距离做相似图检索。 | 开源透明、完全离线、支持时间与视觉双重维度。 | 验证了纯经典视觉哈希（无大模型）在本地高速相似检测上的实用性。 |
| **Photomator / Apple Photos** | Apple 生态原生体验 | 原生 `ImageIO` / `CGImageSource` 缩略图硬解 + `NSWorkspace` 挂载卷监控 + 硬件/时间戳连拍堆叠。 | 插卡体验轻盈流畅，符合 macOS 原生材质与交互直觉，支持流畅 120fps 网格滚动。 | **必须吸收**：macOS 端结合 `NSWorkspace` 自动监控 SD 卡热插拔 + `CGImageSource` 异步缩略图缓存。 |
| **PhotoTOC / Cooper et al.** | 经典学术时序事件聚类算法 | **自适应对数时间间隔（Adaptive Log-Time-Gap）**：在 $\log(\Delta t + 1)$ 尺度上将相邻两张照片的时间差与局部滑动窗口均值对比，自动适应“连拍 0.2s”与“漫步 30s”的不同节奏，再结合颜色/视觉特征做时序连续切分。 | 解决固定时间阈值在“高密度连拍”和“松散扫街”混合场景下顾此失彼的问题。 | **核心算法支柱**：把经典时序自适应边界与多维视觉指纹融合，严格保留摄影师的拍摄顺序记忆。 |

---

<a id="capture-one-culling"></a>

### Capture One 选片交互深度调研

2026-12-11 查阅 Capture One 官方帮助、教程和 16.9.2 发行说明，以桌面版为范围。用 Capture One 23（16.0）和 16.1 发行说明追溯选片工作台与自动推进的版本差异。下表记录公开可证的交互，分组算法细节、吞吐量与交互延迟仍是待实测项。 [官方选片教程](https://support.captureone.com/hc/en-us/articles/8227534844573-Faster-Culling) · [16.0 发行说明](https://support.captureone.com/hc/en-us/articles/7619202722589-Capture-One-23-16-0-release-notes) · [16.9.2 发行说明](https://support.captureone.com/hc/en-us/articles/41060823649053-Capture-One-16-9-2-release-notes)

| 用户决策 | Capture One 的交互 | 对弄影的启发 |
| --- | --- | --- |
| 这批照片要导入哪些 | 从卡或目录打开 **Importer**，可用全选和缩略图勾选控制本次入库范围，提交时按钮给出导入数量。已在 Catalog 或 Session 里的照片从工具栏进入 **Cull**，用星级、色标和筛选整理。导入勾选只出现在 Importer。 [导入说明](https://support.captureone.com/hc/en-us/articles/360002492617-Importing-images-into-a-Catalog) · [Cull 说明](https://support.captureone.com/hc/en-us/articles/7185822431645-Culling-images) | 把当前正在看的照片、用户标记和接下来要入库或复制的照片区分开。完成时给出范围和数量。 |
| 这一组有哪些可以比 | Grid 默认用于扫全局，可调缩略图大小、排序和筛选。**Group Overview** 按内容相似度归组。阈值低时同组更宽松，阈值高时同组更严格。Viewer 可开关分组，显示组内张数，没有相似照片时显示单张。 [Cull 说明](https://support.captureone.com/hc/en-us/articles/7185822431645-Culling-images) | 保留拍摄顺序，默认自动归组。需要纠偏时才打开分组设置，明确显示组数和照片数。 |
| 连续翻片时怎么保持节奏 | 两个窗口都可在 Grid 和 Viewer 之间切换，并在看图时评星或加色标。自 16.1 起，两处都响应 **Select Next When**，可按设置在评星或加色标后推进。主 Viewer 还支持一次翻过一个已选组的张数，便于成批复核。 [16.1 发行说明](https://support.captureone.com/hc/en-us/articles/9341571775645-Capture-One-23-16-1-0-release-notes) · [按集合导航](https://support.captureone.com/hc/en-us/articles/360002486418-Navigating-image-selections) | 一套可见的主标记兼容鼠标和键盘。自动推进应可关，筛选后推进沿用标记前的可见顺序。 |
| 最后两张怎么比较 | **主 Viewer** 的 Multi View 可显示多张选中图。Pro / Studio 的 **Compare Variant** 可将一张固定在 Viewer，其余候选随选择更新，参考帧可换可清除。Studio 支持多个参考帧。这些是主 Viewer 的能力。 [Viewer 概览](https://support.captureone.com/hc/en-us/articles/360002468897-The-Viewer-overview) · [Compare Variant](https://support.captureone.com/hc/en-us/articles/360002481017-Compare-Variant-Pro-Studio) | 从大图直接比较同组候选，一个参考帧足以持续比较构图、动作或光线。给当前候选清楚的操作焦点。 |
| 怎样兼顾速度和细节 | Importer 与 Cull 优先显示相机内嵌预览，进暗房后 RAW 渲染可能在颜色和质感上有差异。主 Viewer 提供 100% / 适应窗口切换、多图联动检查及可选的 Focus Mask。 [预览差异](https://support.captureone.com/hc/en-us/articles/30895306664477-Why-do-my-images-look-dull-or-different-after-importing-into-Capture-One) · [放大与平移](https://support.captureone.com/hc/en-us/articles/360002473237-Viewing-a-magnified-image) · [Focus Mask](https://support.captureone.com/hc/en-us/articles/360002615478-Checking-focus-and-sharpness) | 优先出图并标明来源。按需放大相机对焦点、主体或用户指定位置。显示的细节来自当前可用预览。 |
| 怎样复核自动提示 | 星级和色标可组成筛选或 Smart Album。16.8 的 **Assisted Review（Beta）** 在 Library 中生成可筛选的技术问题标签。16.9 增加 Viewer 中逐脸叠层。裁决仍由用户做出。 [Cull 说明](https://support.captureone.com/hc/en-us/articles/7185822431645-Culling-images) · [Assisted Review](https://support.captureone.com/hc/en-us/articles/35841394167837-Assisted-Review-Beta) · [16.9 发行说明](https://support.captureone.com/hc/en-us/articles/39723944605725-Capture-One-16-9-release-notes) | 保留可解释的通用提示，例如可能模糊或高光裁切。提示只引导复核，收藏、跳过和最终取舍由用户操作。 |

### 面向摄影爱好者的选片设计

弄影服务介于随手拍用户和职业摄影师之间的摄影爱好者。他们会从相机带回一批 RAW 或 JPEG，希望快速挑出值得修的照片。优先用旅行、风光、街景、建筑和静物验证流程。基本操作可以用鼠标直接完成，也能用几枚快捷键连续处理。Lightroom Classic 的图库、智能收藏、多套标记和专业工作流属于竞品覆盖范围，弄影以一个文件夹或一次拍摄的选片任务为规模。已有的人脸、眼部与疑似闭眼筛选保留在次级入口。通用选片流程以非人像场景为验收重点。表情打分与人像精修在产品范围之外。 [Lightroom Classic 比对流程](https://helpx.adobe.com/lightroom-classic/desktop/viewing-photos/browse-compare-photos.html) · [Lightroom Classic 辅助选片](https://helpx.adobe.com/lightroom-classic/desktop/organize-photos-in-lightroom-classic/assisted-culling.html)

**按当前范围选片。** 从题材、照片类型、文件夹、星级、「未导入」或「待删除」等入口点「选片」（⇧⌘I），保持当前筛选和搜索范围。点爱心或按 `P` 加入左栏「已选照片」，再次操作可移出。这个虚拟文件夹在本机保存原片路径。任意分类都能双击可用的照片进入暗房，缩略图带沿用当前范围。

**对照预览。** 勾选底栏「对焦点与 RGB 直方图」，在网格和大图中显示相机记录的焦点方框，以及每张预览图左下角的红、绿、蓝通道分布。没有可读坐标就省略方框。切换照片或来源文件变化时，不能沿用上一张的读数。

**图库大图。** 默认显示预览直方图、清晰度、对焦信息和拍摄参数。按 `I` 切换信息，`F` 切换对焦框，`Z` 放大查焦。将当前范围内的可用照片按所在目录分别送入 Rust 分组。对多张同组照片，依据对焦区域锐度、全图清晰度、预览曝光及异常判定标出推荐帧和理由。每组至少有两张可实测的照片才显示推荐。推荐不改变爱心或星级。

**连续选择与逐张增减。** 按住 Shift 点按选择连续范围，⌘ 点按逐张增减。手势参考 [Lightroom Classic 快捷键](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html)和 [Capture One 手册第 72 页](https://support.captureone.com/hc/en-us/article_attachments/360015202018#page=72)。弄影在 Mac 上同时支持 ⌘A 和 Ctrl+A。图库全选当前分类和搜索命中的全部照片，包括需要滚动才能看到的结果。导入前的分组网格只按展开组内的显示顺序选择，排除筛选隐藏和折叠的照片。⌘D 或 ⇧⌘A 取消选择，⌘I 反选。

**批量标记。** 勾号表示临时选区。在图库按 P 或 X 给选区内可操作的照片补齐对应标记，若已全部标记则清除。按 U 清除两类标记，保留星级。单选时按住 Shift 再按 P、X、U 或 0–5 可标记后前进，参考 [Lightroom Classic 的键盘操作](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html)。导入前的 P、X、U 分别表示保留、跳过、待定，⇧P 切换仅看保留。「选片」菜单随当前工作区切换，「暗房」菜单集中列出编辑操作。[Mac 操作示例与快捷键](../guides/mac-darkroom.zh-CN.md#selection)

**图库标记。** 网格和大图上方从左到右依次为垃圾桶、五颗星、爱心。按钮使用浅色半透明底，按住 ⌘ 或 Control 滚动时随图缩放。点星星或按 `1–5` 评分，按 `0` 清除星级。左栏按确切星级筛选。按 `Delete` 或 `X` 切换待删除标记，和爱心互斥。原片离线或显示便携项目副本时不能新增删除标记。待删除标记仅在本次运行有效。「待删除」常驻左栏，清空后显示 0。在这里点「删除全部」或按 ⌘Delete，与「完成选片」共用全量文件清单，提示搜索隐藏的数量。可以继续选片、保留文件或移到废纸篓。永久删除另需确认，无法恢复。取消爱心只会移出「已选照片」。

**导入前预筛。** 如果需要先比较连拍或将卡上的照片复制到本地，从「打开」或「文件」菜单进入「存储卡与文件夹导入」。此处的「保留」只决定导入范围。导入后再到图库中挑出要精修的照片。

1. **先看图。** 从存储卡、文件夹或一张照片进入。默认打开大图，依拍摄顺序翻片。网格用于跳到别组，缩略图带可按需打开。优先读伴随 JPEG 或机内预览，RAW 解码来源单独标识。预览缺失或介质断开时说明状态，可继续看已可用的片子。后台分析不可打断看图或改动标记。
2. **再决定。** 主界面突出「保留」「跳过」及「待定」状态。当前状态用文字、图标与选中样式标明。保留和跳过可按设置自动推进，待定用于清除当前标记。评星和色标独立于主标记。当标注使当前照片移出筛选结果时，沿原有可见顺序更新浏览位置。星级、色标、EXIF、直方图和高级筛选放在次级入口。
3. **相似时才比。** 同组先看两张，可固定一张后逐张替换候选，单张组仍能走完主流程。用同尺度放大并支持人工定位。优先根据用户指定的位置、相机 AF 或通用主体区域查焦，缺少可用信息时从画面中央开始。分组阈值和手动拆并从次级入口提供，重分组按照片身份保留标记和当前帧。推荐封面只代表一个查看起点。包围曝光、运动拖影、浅景深和夜景按拍摄意图复核。
4. **确认后交接。** 「确认导入…」列明各状态的数量，用户确认后导入保留照片，并按需复制。也可以从导入工作台直接进暗房。跳过与待定默认留在原处。处理跳过照片的文件需要展开次级入口并确认。RAW+JPEG 配对作为一个选片项，复制时保留两份原片。关闭工作台后恢复同目录的标记和位置。

### 后续实现的验收场景

- 在同一类型下混合已导入照片和只有项目的照片，搜索并进入选片，检查可见范围、首次标记后的项目关联、评级变化及返回位置。切换有无相机对焦点的样片，放大网格和大图，检查顶部按钮与左下角直方图。
- 导入三张照片，确认新照片都未加入已选。在网格和大图各加入一张，从「已选照片」进暗房只看这两张。返回图库移出一张并重启，检查剩余一张、导入总数和原片哈希。
- 用两个目录的连拍样片验证分组边界、推荐理由及无测量时的状态。核对星级筛选、爱心与待删除互斥、取消操作和重启后待删除标记清空。用临时副本核对成对文件清单和二次确认。
- 用风光包围曝光、街景连拍、建筑单张和静物浅景深组成同一批目录样片，至少包含一对 RAW+JPEG 和一张无法提供内嵌预览的照片。从指定照片开始，完成翻片、修改标记、按保留筛选、固定参考帧、继续浏览和恢复进度。只有用户确认后才复制所列照片。记录原片哈希和复制清单。
- 检查后台结果到达、相似度调整、待定筛选中标记消失以及介质断开时的焦点和计数。确认同尺度比较可检查非人像细节。质量提示不会设置用户标记，无法测量时显示状态。把首张可看、热态翻片和确认复制分别计时，记录样片、介质和平台。
- 用同一批输入核对 macOS 与 `lumasway ingest scan|regroup|copy`、已有 MCP 工具的分组顺序、配对、通用质检和确认复制结果。大图、固定参考帧、焦点视口、断点与介质通知作为 macOS 操作记录。iOS 的系统照片选择和相机接收沿用各自入口。

**调研与文档验证 · 2026-12-11。** 更新本设计的中英文版、项目计划、`DESIGN.md` 和双语 README。Capture One 结论来自官方资料。macOS 26.7.3 arm64 / Xcode 27.2 使用内置街景样片 `rainy-street.jpg` 验证 README 的 `ingest scan`、`regroup`、`regroup --preserve-groups`、`jq` 与 `copy` 示例。结果为一张一组，局部曝光与组内相对锐度在此输入上为空，复制件和源文件的 SHA-256 一致。仓库校验通过。`./scripts/build_macos_app.sh` 构建 0.2.2，完整替换 `/Applications/LumaSway.app`，已通过严格验签和启动检查。上列设计场景用于未来的交互实现验收。

### macOS 轻量选片实测 · 2026-12-11

- macOS 26.7.3（25G342）arm64、Xcode 27.2。以 Ted Wakabayashi 的公版 Yosemite 风光照片和仓库内置的生成街景《雨后街角》分别制作三张亮度略有差异的 JPEG。待安装 Release App 从风光目录进入第一张，从街景单张进入第二张，均默认显示大图。两组都验证了双图固定和切换，街景组另验证了同步放大。 [Yosemite 样片出处](https://commons.wikimedia.org/wiki/File:Tunnel_view,_Yosemite.jpg) · [街景样片出处](ios-prototype/README.md)
- 风光组实际标记保留、跳过和待定各一张。完成面板默认将跳过的文件留在原处。暂停后重开，计数保持一致。街景组给待定帧设置三星和蓝色标签，色标可筛到该帧，待定状态保持。筛选菜单可见人脸、眼部和疑似闭眼选项，街景眼部筛选显示空结果。Swift 回归覆盖人脸、眼部及疑似闭眼的匹配，并用独立人像样片覆盖真实 Vision 测量。
- 对相同两组 JPEG，macOS、`lumasway ingest scan --preset balanced` 与 MCP `ingest_scan_and_group` 的成员和顺序一致，均为每组三张。CLI 与 MCP 的质检及推荐封面也一致，浮点字段按相对误差 `1e-6`、绝对误差 `1e-8` 比较。主标记控件、固定帧及过滤入口属于 macOS 界面。六张测试 JPEG 和两份源样片的 SHA-256 保持一致。
- 变更覆盖 macOS 选片工作台、状态模型、标记与筛选显示、结算面板和 Swift 回归。Swift 17 项、Rust 工作区 104 项与仓库校验均通过。`./scripts/build_macos_app.sh` 重新构建 0.2.2，完整替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict`，经 `open` 启动。安装版与构建版的可执行文件 SHA-256 一致。

---

## 02　弄影（LumaSway）非大模型底层算法设计

第 02、03 节包含原型、共享契约与既有实测。部分旧版文案与四窗格对比保留为历史记录。当前交互与验收以[面向摄影爱好者的选片设计](#capture-one-culling)为准。

全部核心分析与分组逻辑下沉至 `crates/lumasway-imaging/src/ingest.rs`（纯 Rust + `rayon` 并行，零大模型、零网络、跨平台共享，供 macOS FFI / CLI / MCP 同源调用）。

### 2.1 阶段一：极速扫描、RAW+JPEG 配对与轻量元数据提取
1. **介质扫描**：递归扫描 SD 卡（优先识别 `DCIM` 与常见相机目录，若 `DCIM` 为空则自动回退扫描整个目录；跳过 `.Trashes` / `._*` 隐藏元数据文件与非图像文件）。
2. **RAW + JPEG 同名配对**（默认开启）：同一目录下同文件主干（不区分扩展名大小写，如 `DSC01024.ARW` + `DSC01024.JPG`）合并为单个逻辑 `IngestPhotoItem`：
   - 编辑与导入时以 RAW 为主文件、JPEG 为伴随文件（批量复制时成对拷贝）；
   - 指纹提取优先读取伴随 JPEG（或 RAW 内嵌 JPEG 预览），速度提升 **10–30 倍**。
   - **纯 Rust RAW 内嵌预览精确解析**：支持 Fujifilm RAF 偏移头、Canon CR3 `PRVW` 盒以及通用 TIFF/EXIF RAW（ARW/NEF/CR2/DNG/ORF/RW2/PEF）的**完整 JPEG Marker 分段遍历器**（准确跳过 APP1 内嵌 EXIF 小缩略图，避免提前截断全尺寸预览），并自动继承外层 RAW EXIF `Orientation` 标签以保证竖拍构图与方向判断不出错。
3. **拍摄顺序精确排序与相机 MakerNote 硬件连拍解析（`crates/lumasway-imaging/src/maker_note.rs`）**：
   - 优先级：`EXIF DateTimeOriginal`（含 `SubSecTimeOriginal` 毫秒） → `DateTimeDigitized` → `DateTime` → 文件系统 `mtime`；同时提取 `ExposureBiasValue`（EV 曝光补偿）、快门秒数与机身/镜头/焦距/光圈/ISO 参数；
   - **纯 Rust 解析 Sony MakerNote（覆盖 Sony A7C II / `ILCE-7CM2` 等全系 Alpha 机型，兼容 `.ARW` / `.JPG` / `.HIF`）**：读取非加密 IFD 标签 `0xB049`（`ReleaseMode`：单拍/连拍/包围曝光）、`0xB04A`（`SequenceNumber`：本次快门按压的 1-based 连拍帧号，松手再拍重置回 `1`）与 `0x2027`（`FocusLocation`：经 EXIF Orientation 纠正的相机合焦点归一化坐标）；
   - 同秒连拍排序：`拍摄时间(ms) → 文件名末尾序号 → 硬件 SequenceNumber → 字典序`，保证高速连拍顺序稳定且不跨组倒序。

### 2.2 阶段二：零大模型多维视觉指纹（`VisualFingerprint`）
每张图在 Rust `rayon` 线程池中并行提取 4 组正交经典特征（256px 指纹图 + 512px 清晰度分析图）：

1. **64-bit 2D DCT 感知哈希（`pHash`，63 有效 AC 位）**：
   - 缩至 32×32 灰度图，执行 2D 离散余弦变换（DCT-II），取左上 8×8 低频系数（跳过 DC 分量 [0,0]），以中位数为阈值生成 63 位 AC 指纹，并对随机基线（约 50% 汉明匹配）做线性标定，使无关画面相似度降至 `< 0.25`、构图一致画面稳定在 `0.70–1.00`。
2. **64-bit 双向梯度差分哈希（`dHash`）**：
   - 32 位水平梯度（9×4）+ 32 位垂直梯度（4×9），同样按随机基线标定，对机位微移、横竖构图切换和边缘结构高度敏感。
3. **4×4 线性光感知 OKLab 空间色彩网格（`spatialLab`，48 维）**：
   - 将图像划分为 4×4 空间网格，先在**线性光空间**求每格 RGB 均值，再通过 Björn Ottosson 精确公式转为感知均匀的 OKLab `(L, a, b)`（仅 16 次 `cbrt` 运算）；
   - 通过色度加权欧氏距离的指数核 $\exp(-3.8 \cdot \bar{d}_{\text{OKLab}})$ 计算空间色彩相似度，彻底消除未中心化余弦相似度在亮部场景下动态范围被压缩的问题。
4. **24 维全局色相-亮度直方图（`colorHist`）**：
   - 16 阶饱和度加权色相直方图 + 8 阶亮度分布直方图（L1 归一化），以直方图交集（Histogram Intersection）衡量整体配色与曝光氛围一致性。

综合视觉内容相似度：
$$\text{sim}_{\text{visual}}(a, b) = 0.34 \cdot \text{sim}_{\text{pHash}} + 0.22 \cdot \text{sim}_{\text{dHash}} + 0.28 \cdot \text{sim}_{\text{spatialOKLab}} + 0.16 \cdot \text{sim}_{\text{colorHist}}$$
再叠加轻量摄影意图修正：
- 横竖幅切换（方向翻转）：$-0.10$ 软惩罚（防止横拍与竖拍误合）；
- EXIF 焦距跳变超过 1.6 倍（如 24mm 切 85mm）：$-0.06$ 软惩罚；
- 机身/镜头型号改变（双机位拍摄）：$-0.08$ 软惩罚。

### 2.3 阶段三：多维度本地初筛质检（失焦 / 模糊 / 主体不明）与推荐封面
在 1024px 分析图上产出结构化 `QualityTriage`（Rust 跨平台核心 + macOS 15 端侧 `Vision` 异步精筛，绝不自动删除原片）：
- **对焦点 / 主体区域局部锐度与浅景深保护**：优先在 Sony `0x2027 FocusLocation` 坐标 ROI（或显著主体框）测 Tenengrad + Laplacian 锐度，并结合 6×6 空间锐度网格区分「背景虚化的大光圈好片（`shallowDofProtected`）」与「跑焦到背景的失焦片（`out-of-focus`）」。
- **连拍组内相对锐度比（`groupRelativeSharpness`）**：在同一次连拍或相似场景组内，将每帧已测量的对焦 ROI 锐度与本组最佳帧对比，低于 `48%`（严重）/ `65%`（警告）自动标出失焦并附带百分比原因。
- **模糊 / 手抖检测（`motion-blur`）**：结合全图最高网格锐度、4 方向梯度各向异性以及焦距安全快门风险（如 `1/15s @ 85mm`）识别全图模糊或手抖拖影。
- **主体明确度检测（`unclear-subject`）**：Rust 层基于 16×16 线性光 OKLab 色彩对比 + 局部边缘密度显著性图（熵 + 峰值比 + 对比度）识别平坦误拍与杂乱无主体画面；macOS 端通过 `MacVisionCullingAnalyzer`（`VNDetectFaceLandmarksRequest` + `VNDetectFaceCaptureQualityRequest` + `VNGenerateForegroundInstanceMaskRequest` + `VNGenerateAttentionBasedSaliencyImageRequest` + macOS 15 `CalculateImageAestheticsScoresRequest`）在前景主体/人眼区域复核锐度并识别无意义废片。
- **推荐封面**：综合对焦区域、全图锐度和曝光，按技术问题降低优先级，输出每组 `recommendedCoverId`。权重与读数见[摄影选片的技术指标](#objective-culling)。

### 2.4 阶段四：保序时序 + 内容混合分组算法（支持毫秒级实时重分组）
严格按拍摄顺序扫描，结合固定间隔阈值、**Platt/Cooper 自适应对数时间边界**与**长序列单链漂移保护**：

1. **计算局部时间节奏**：对每个相邻间隔 $\Delta t_i \ge 0$，计算 $g_i = \ln(\Delta t_i + 1)$ 及其局部窗口（左右各 4 帧）均值 $\bar{g}_i$ 与标准差 $\sigma_i$。当开启 `adaptiveTimeGap` 且 $\Delta t_i > \max(T_{\text{burst}}, 8\text{s})$ 且 $g_i > \bar{g}_i + 1.35 \cdot \max(\sigma_i, 0.55)$ 时，标记为**自适应时间跃变**。
2. **分组判定规则**（当前照片 $x_i$ 与当前组 $G$ 的末帧 $x_{\text{last}}$ 及锚帧 $x_{\text{anchor}}$ 比较，$\text{sim} = \max(\text{sim}(x_i, x_{\text{last}}), 0.92 \cdot \text{sim}(x_i, x_{\text{anchor}}))$）：
   - **硬时间切断**：若双帧均有有效时间戳且 $\Delta t_i > T_{\text{max}}$（用户滑块 `maxTimeGapSecs`），直接开新组。
   - **连拍锁（Burst Lock）**：若双帧均有有效时间戳、$\Delta t_i \le T_{\text{burst}}$（默认 3.0s）且 $\text{sim} \ge \max(0.45, S_{\text{thresh}} - 0.10)$，保持在同组（适配高速连拍中主体快速移动）。
   - **包围曝光识别（Bracket / AEB）**：若 $\Delta t_i \le 5.0\text{s}$、构图结构相似（`pHash`/`dHash` 结构相似度 $\ge 0.68$）且亮度差 $|\Delta L| \ge 0.08$ 或 EXIF 曝光补偿跳变 $|\Delta \text{EV}| \ge 0.33$，归入同组并标记为 `bracket`。
   - **长序列漂移防线**：非连拍组超过 3 张后，要求新帧与首张锚帧仍保持底线相似（防止边走边拍的“单链传导”把整段漫步误合并成一大组）。
   - **自适应时间边界**：若触发自适应时间跃变，仅当视觉内容极高度相似（$\text{sim} \ge \min(0.92, S_{\text{thresh}} + 0.12)$）时才延续同组，否则切分新组。
   - **常规内容连续性**：在 $T_{\text{burst}} < \Delta t_i \le T_{\text{max}}$ 之间，若 $\text{sim} \ge S_{\text{thresh}}$ 且通过漂移防线则归入当前组，否则开启新组。
3. **四档一键预设**（切换后无需重扫 SD 卡，直接复用缓存指纹 `< 2 ms` 完成重分组）：
   - **每次连拍（`burst-sessions`）**：`respectCameraBurstSequences = true`, `maxTimeGapSecs = 4`, `burstTimeGapSecs = 1.2`, `similarityThreshold = 0.80`。启用 Sony 硬件连拍序列硬边界（递增 `SequenceNumber` 无视摇拍背景强锁同组，重置回 `1` 或单拍 `0` 强制切分）；macOS 导入时检测到相机连拍序列会自动切换此模式。
   - **紧凑（`tight`）**：`respectCameraBurstSequences = true`, `maxTimeGapSecs = 15`, `burstTimeGapSecs = 2`, `similarityThreshold = 0.76`, `adaptiveTimeGap = true`
   - **场景均衡（`balanced`，CLI 默认）**：`maxTimeGapSecs = 120`, `burstTimeGapSecs = 3`, `similarityThreshold = 0.64`, `adaptiveTimeGap = true`
   - **大段落（`broad`）**：`maxTimeGapSecs = 600`, `burstTimeGapSecs = 5`, `similarityThreshold = 0.52`, `adaptiveTimeGap = false`
4. **分组语义标签（纯规则，无大模型）**：
   - `burst`（连拍）：组内 ≥2 张且中位间隔 ≤ 2.5s
   - `bracket`（包围曝光）：组内 ≥2 张、短间隔、构图一致且亮度跨度 ≥ 0.10 或 EV 跨度 ≥ 0.5
   - `similar`（相似场景）：组内 ≥2 张、内容与拍摄顺序连续
   - `single`（独立画面）：单张
5. **非破坏性防覆盖批量落盘**：
   - 仅从 SD 卡只读复制；开启增量去重时通过字节长度 + SHA-256 跳过已存在的相同文件；
   - 若目标目录已存在**同名但内容不同**的文件（例如 `100MSDCF/DSC0001.JPG` 与 `101MSDCF/DSC0001.JPG` 平铺到同一目录），自动为原片与伴随 JPEG 同步生成 `_2` / `_3` 防冲突后缀，绝不静默覆盖任何照片。

---

## 03　macOS 上层交互与跨入口（CLI / MCP）设计

### 3.1 macOS 交互架构
- **自动发现 SD 卡与热插拔横幅**：`SDCardVolumeMonitor` 通过 `NSWorkspace.didMountNotification`（`NSWorkspace.volumeURLUserInfoKey`）与 `mountedVolumeURLs` 实时监听可移动存储卷，自动检测 `DCIM` 目录、容量与已就绪状态；应用运行期间插入新 SD 卡会弹出轻量提示横幅，一键进入「存储卡与文件夹导入」，支持安全弹出（Eject）。
- **图库与导入。** 点「导入照片…」或把照片、文件夹拖入图库，弄影会记录原片位置。只有项目记录的照片列在「未导入」。点「加入图库」或首次加爱心、评星、标记删除时，弄影会记录照片位置，保留原项目。按 ⇧⌘L 打开「已导入照片」。按题材、类型或文件夹筛选，点「选片」（⇧⌘I）浏览当前结果。按 ← / → 翻片、`P` 加入或移出「已选照片」，按 Esc 返回原筛选网格并显示左栏。双击或点「进入暗房」开始编辑。[操作示例](../guides/mac-darkroom.zh-CN.md)
- **自动分类。** 直接导入和确认导入的保留照片都会在本机后台分类。Apple Vision 分析缩略图，RAW+JPEG 配对优先读取 JPEG。同一张照片可出现在多个题材下，选片标记、连拍分组和调整保持不变。App 把结果缓存在 `library-scenes-v1.json`，刷新时检查原片和配对文件是否变化。没有可靠匹配的照片列入「未识别题材」，分析失败的照片列入「无法分析」，刷新时重试。
- **指定文件。** 只选同一目录内的部分照片时，用 `lumasway ingest scan --source ./shoot --file A.ARW --file A.JPG --fast --json` 或在 `ingest_scan_and_group` 传入 `{"source":"./shoot","selectedFiles":["A.ARW","A.JPG"],"metadataOnly":true}`。先限定文件再配对。CLI 和 MCP 返回目录数据，Mac 图库与「已选照片」由 App 维护。
- **导入前预筛。** 在「存储卡与文件夹导入」中打开文件夹或 SD 卡后从大图开始。按 `P` / `↑` 保留，`X` / `↓` 跳过，`U` 改回待定。每个目录的标记和进度保存在 `cull-sessions.json`。点「确认导入…」核对以下操作。
  1. **保留。** 默认在 `favorite-library.json` 记录原片路径。选择复制时，按实际目标路径入库，拔卡后仍可查看本地副本。读取、复制和保存分别显示进度，配对的 RAW 与 JPEG 按一张计。结束时点「查看已导入照片」返回图库。
  2. **跳过。** 默认留在原处。展开文件操作后可选移到废纸篓或永久删除。永久删除需再次确认，RAW 和配对 JPEG 同时处理。
  3. **待定。** 仍留在原目录。
- **两阶段非阻塞导入与后台分析（秒开选片，零卡顿）**：
  - **阶段一（秒开导入，`metadataOnly: true`）**：仅并发读取 EXIF、文件大小与 Sony MakerNote（`0xB049`/`0xB04A`/`0x2027`），**不做像素解码**，百张连拍可在百毫秒级直接呈现缩略图、完成 Sony 连拍序列分组并开放选片；
  - **阶段二（后台静默流式分析，`analyze_items_visual_batch` + `MacVisionCullingAnalyzer`）**：按 10 张小分片在低优先级后台计算视觉指纹、Rust 局部质检与 Apple Vision 人脸/眼部/前景主体精筛，绝不阻塞看图、缩放或覆盖用户标旗；支持暂停/继续，非硬件连拍的精细视觉分组就绪后以轻量按钮提示用户按需应用。
- **专业看图与多维筛片体验（吸收 Pixea / Picser / ApolloOne / qView / 看图-轻松找照片精华）**：
  - **大图实时直方图与 EXIF 面板（`I`）**：毫秒级 64 阶 RGB+亮度直方图、完整焦距/光圈/快门/ISO/EV/Sony 连拍序号与合焦点坐标、质量质检详情；
  - **顺滑手势与 0ms 预加载**：大图支持双指捏合缩放（1×–4×）、放大拖拽平移、双指左右轻扫切图与相邻 ±2 帧后台预加载；
  - **照片来源（`S`）**：按需显示存储卡、分组设置与时间轴；
  - **颜色标签与多维找照片**：支持 `6–9` 颜色标签（红/黄/绿/蓝/紫，同步写入 `.xmp` `xmp:Label`）、按「人物（Vision 人脸）」「大文件 ≥20MB」「连拍/相似重复」「仅看 RAW」「异常片」筛选，以及按拍摄顺序 / 文件大小 / 对焦锐度排序；
  - **多格式支持**：RAW（ARW/CR3/NEF/RAF/DNG/ORF/RW2/PEF）+ JPEG / Sony 10-bit `.HIF` / HEIC / WebP / AVIF / JPEG XL / PNG / TIFF。
  - 已挂载的存储卡可从左栏「外接设备」进入。拖入导入工作台可以预筛，拖入图库会直接导入。
- **三视图极速选片与人工纠偏**：
  1. **分组网格（Grouped Grid）**：按拍摄顺序展示每组卡片、时间段、类型角标（连拍/包围曝光/相似/单张）、推荐最佳封面角标、清晰度分值与裁切警告；折叠组时展示 Lightroom/Capture One 风格的**堆叠封面预览条**（封面 + 3 张微缩预览）；支持一键「每组选最清晰」「全选本组」「淘汰未标记」，以及**手动与上一组/下一组合并**、**从任意照片拆分新组**；支持按标记状态、分组类型与最低星级筛选。
  2. **看图选片（Loupe + Filmstrip）**：大图预览、`Z` 一键 2.2× 居中查焦、顶部显示文件名与浏览位置，底部显示标记、星级及缩略图带。按 `I` 打开 EXIF 和直方图。
  3. **同组对比（Side-by-Side Compare）**：同组 2–4 张并排展示，支持 **`Z` 同步 2.2× 居中查焦**、清晰度条与综合分对比，直接逐张标旗标星或进入暗房精修。
- **导入工作台快捷键。** `P` 保留、`X` 跳过、`U` 待定、`1–5` 星级、`0` 清星、`←/→` 切图、`[/]` 切组并自动滚动、`G` 网格、`E/Space` 大图、`C` 同组对比、`Z` 放大查对焦（大图与对比均适用），支持「标记后自动下一张」开关。
- **非破坏性批量落盘**：从 SD 卡只读复制到目标目录（支持按日期+分组/按分组/按日期/平铺 4 种目录结构）、SHA-256 增量去重与同名异内容自动防覆盖、RAW+JPEG 成对拷贝、可选写出标准 `.xmp` 侧车与 `lumasway-cull.json` 清单，并支持一键打开选中照片直接进入暗房精修（含 macOS 原生 `CIRAWFilter` RAW 解码支持）。

### 3.2 CLI 与 MCP 同源契约及平台例外说明
- `lumasway ingest scan --source <DIR> [--fast] [--classify] [--preset burst-sessions|tight|balanced|broad] [--respect-camera-bursts true|false] [--max-time-gap <S>] [--burst-gap <S>] [--similarity <0..1>] [--no-adaptive-time-gap] [--no-detect-brackets] [--no-preserve-order] [--no-pair-raw-jpeg] [--out <CATALOG.json>] --json`
- **题材标签。** 运行 `lumasway ingest scan --source ./shoot --fast --classify --json` 或在 `ingest_scan_and_group` 传入 `{"source":"./shoot","metadataOnly":true,"classify":true}`。分类默认关闭。启用后，即使只按元数据分组，也会另读缩略图。macOS 发行包中的 CLI 调用同目录的 `lumasway-scenes`，与 App 共用[分析器](../../Apps/Mac/Sources/LumaSwayCore/State/LibrarySceneAnalyzer.swift)。其他平台或缺少该程序时，请求分类会报错。`items[].scenes` 数组的标签包括 `landscape`、`street`、`architecture`、`people`、`animals`、`plants`、`food`、`stillLife`。空数组表示没有可靠匹配，未请求分析或该照片分析失败时省略字段。重分组会保留已有标签。
- `lumasway ingest regroup --catalog <CATALOG.json> [--preset burst-sessions|tight|balanced|broad] [--respect-camera-bursts true|false] [--max-time-gap <S>] [--burst-gap <S>] [--similarity <0..1>] [--no-adaptive-time-gap] [--no-detect-brackets] [--no-preserve-order] [--out <UPDATED.json>] --json`
- `lumasway ingest copy (--source <DIR> | --catalog <CATALOG.json>) --dest <DIR> [--layout flat|by-date|by-group|by-date-and-group] [--decisions <JSON>] [--scope all|picked-only|unrejected] [--no-pair-raw-jpeg] [--no-skip-existing] [--no-xmp] [--no-manifest] [--reference-only] [--dry-run] --json`
- 自动化可将扫描结果的 `items[].id` 填到决策的 `itemId`，单独生成清单。CLI 使用 `--decisions picks.json --scope picked-only --reference-only`。MCP 的 `ingest_copy_batch` 传入 `decisions` 数组、`"scope":"picked-only"` 和 `"referenceOnly":true`。评分沿用 `decisions[].rating`，推荐封面见 `groups[].recommendedCoverId`。只有元数据时的封面 ID 不能证明已测量，应核对 `items[].fingerprint.hasVisualFeatures`。CLI 和 MCP 不更改 Mac 图库，也不删除原片。[清单示例](../../README.zh-CN.md)
- MCP 工具：`ingest_scan_and_group`、`ingest_regroup_catalog`、`ingest_copy_batch`（支持 `preset: "burst-sessions"` 与 `respectCameraBurstSequences`，输出包含 `triage` 与 `metadata.burstSequenceNumber` / `focusPointNorm`）。
- **平台例外说明**：`NSWorkspace` 挂载卷自动热插拔监控、`ImageIO`/`CIRAWFilter` 原生缩略图/RAW 硬件解码与 Apple Vision（`MacVisionCullingAnalyzer` 人眼/前景掩码/美学废片精筛）属于 macOS 壳层能力；无头 CLI/MCP 通过直接传入 SD 卡挂载路径（如 `--source /Volumes/EOS_DIGITAL`）或本地目录实现完全一致的 Sony MakerNote 连拍分组、Rust 核心质检（失焦/模糊/主体不明/组内相对锐度）、重分组与批量落盘。

### 原型记录 · 人像与连拍选片

- 在大图或同组对比按 `Z`，每张照片分别把检测到的人眼放在视口中央。缺少眼部坐标时依次使用相机对焦点、分析得到的主体位置或画面中央。按 `F` 可查看相机对焦方框、眼部圆圈和虚线主体框。辅助线统一采用白线和黑色阴影，有失焦或运动模糊提示时，对焦方框改为虚线。
- 按 `C` 进入同组对比，点图钉可把一张参考帧固定在首格，其余窗格随翻片更新。大图按当前缩放尺寸预取相邻预览。待定筛选下，标记导致当前照片移出列表时，沿标记前的可见顺序前进并保存新位置。
- Rust 将已测量的照片与同组最佳帧比较。人眼坐标用于视图居中和叠层，独立的眼部测量参与单人连拍推荐。
- `lumasway ingest regroup --catalog catalog.json --preserve-groups --out reviewed.json --json` 与 MCP `ingest_regroup_catalog` 的 `preserveGroups: true` 均在现有分组内刷新质检与推荐。可选字段 `triage.eyePointNorm` 是转正预览中的左上原点归一化坐标，范围为 `[0, 1]`。人眼坐标由 macOS Apple Vision 提供。CLI 和 MCP 可复用已有目录的质检数据，也可直接运行 Rust 相机 AF 与显著区域分析。视口居中及固定参考帧是 macOS 交互。

逐帧眼部居中和相机对焦框参考 Anicrop Studio。弄影从 Sift 的独立对比窗格借鉴了固定参考帧的交互，并参考其快速切图流程，按当前缩放尺寸预取相邻照片。 [Anicrop Studio](https://github.com/R4ksh4/AnicropStudio/blob/66d9f8e3f70cb7daf02d2c9f3035a273605cba80/README.md) · [Sift](https://github.com/kinyokun/sift/blob/b9c8477b68aebd5bf312f867c5140e6701c1851f/README.en.md) · [固定版本清单](../../ThirdParty/UPSTREAM.lock.json)

### 导入前的大图预筛

在 Mac 的「存储卡与文件夹导入」中选择或拖入照片或文件夹。也可以用存储卡捷径直接扫描对应卡片。从照片进入时，工作台打开照片所在文件夹并定位到所选帧，选择配对 JPEG 也能定位到对应的 RAW+JPEG。已有标记会随目录恢复。如果当前筛选隐藏了所选帧，工作台清除筛选条件并保留排序。

方向键翻片，`⇧P` 切换仅看保留，`T` 切换缩略图带，`S` 打开来源和分组，`I` 打开直方图与 EXIF，`F` 显示对焦框。顶部保留文件名、位置和浏览操作，保留、跳过、待定和评星集中在照片下方。筛选、排序和批量操作从工具栏菜单打开。系统「关于」面板显示中英文名称。 [Flipic Lens](https://github.com/xmasdong/flipic/blob/4ee1dd4b6a09412926860afcb22e73f73d6d4522/README.md)

CLI 与 MCP 使用同一目录运行 `lumasway ingest scan --source <目录> --json` 或 `ingest_scan_and_group`。从所选帧进入、缩略图带和视图快捷键是 macOS 工作台交互。iOS 继续使用系统照片选择器。

<a id="objective-culling"></a>

### 摄影选片的技术指标

2026-12-11 使用 AI 辅助检索 `photo culling subject eye sharpness exposure duplicates`、`focus measure operators noise` 和 `eye aspect ratio facial landmarks`。以厂商官方工作流核对摄影师能看到或筛选的指标，以原始研究核对测量局限。商业文档描述工具的功能，缺少跨题材的摄影师行为统计和独立准确率评测。

| 摄影师复核的内容 | 来源与弄影的取舍 |
| --- | --- |
| 主体、眼睛和清晰面 | Lightroom 分别提供主体锐度和眼部锐度，Capture One 提供相似分组和人脸 100% 检视。梯度锐度受噪声、对比度和测量窗口影响，优先比较同组照片。弄影保留主体局部锐度、运动模糊与浅景深判断，并显示独立眼部锐度。 [Adobe Lightroom](https://helpx.adobe.com/lightroom/desktop/organize-photos/assisted-culling.html) · [Capture One](https://support.captureone.com/hc/en-us/articles/7185822431645-Culling-images) · [Pertuz 等，2013](https://doi.org/10.1016/j.patcog.2012.11.011) |
| 闭眼与瞬间 | Lightroom 可筛选睁眼，Aftershoot 按题材调整闭眼筛选。Soukupová 和 Čech 用眼睑高宽比估计开合，并在视频中利用时间序列确认眨眼。弄影测量单人正面双眼的几何比例，只在同一次连拍有双眼较明显睁开的参考帧时提示疑似闭眼。 [Adobe Lightroom](https://helpx.adobe.com/lightroom/desktop/organize-photos/assisted-culling.html) · [Aftershoot](https://support.aftershoot.com/en/articles/10570203-aftershoot-culling-genres) · [Soukupová 和 Čech，2016](https://cmp.felk.cvut.cz/ftp/articles/cech/Soukupova-CVWW-2016.pdf) |
| 高光和暗部细节 | Adobe 通过直方图或 RGB 读数检查裁切。弄影在相机 AF 或显著区域统计三个 8 位通道同时 ≥250 的近白像素、同时 ≤5 的近黑像素，单位为百分比。局部近白 ≥30% 或近黑 ≥50% 时提示复核。读数基于转正预览，RAW 恢复余量需要在暗房查看。 [Adobe Lightroom Classic](https://helpx.adobe.com/lightroom-classic/desktop/process-and-develop-photos/image-tone-color.html) |
| 连拍取舍与题材 | Capture One 用画面相似度建立对比组。Aftershoot 的运动流程更重视主体清晰，某些人像题材允许有意闭眼。弄影使用现有拍摄时间、相机连拍序列与视觉相似度分组，保留各帧供摄影师判断神态、动作和构图。 [Capture One](https://support.captureone.com/hc/en-us/articles/7185822431645-Culling-images) · [Aftershoot](https://support.aftershoot.com/en/articles/10570203-aftershoot-culling-genres) |

推荐的基础分由对焦区域锐度（60%）、全图锐度（15%）和曝光（25%）组成。已分析成员都有同来源的局部读数时优先使用局部曝光，包围曝光组采用全图分。单人连拍的已分析成员都有眼部锐度时，眼部锐度占对焦分的 45%。当双眼开合比都 ≤0.13，且分别不超过同组睁眼参考的 60% 时发出复核提示。参考帧双眼开合比均须 ≥0.20。所有已分析成员都有开合读数时，该提示才会降低封面优先级。疑似闭眼和局部曝光提示可筛选、可复核，批量淘汰跳过这两种提示。ISO、光圈、快门与焦距可辅助解释画面和模糊风险。上述阈值和权重是弄影的初始启发式规则，真实场景准确率仍需摄影师标注样本验证。

macOS 大图右侧的初筛质检显示读数。CLI 和 MCP 的目录包含可选的 `triage.focusExposure`（`source`、`highlightClipPct`、`shadowClipPct`）和 `triage.eyeDetail`（`sharpness` 0–100、可选的 `openness` 双眼高宽比）。Rust 扫描提供曝光读数，macOS Apple Vision 提供眼部测量。CLI/MCP 可以复用已有测量数据，旧目录可继续刷新，若要补测曝光可重新执行完整扫描。iOS 的相机传输与项目库尚无批量选片工作台。

### 验收记录 · 2026-12-11

- 环境为 Apple Silicon、macOS 26.7.3（25G342）、Xcode 27.2。取 NASA 的 Eileen Collins 人像，经裁切与水平偏移生成五张 JPEG，给第 2 号帧施加高斯模糊。macOS Apple Vision 在预期区域内定位了各帧的人眼，模糊帧的对焦锐度低于清晰帧。macOS 桥接与 `lumasway ingest regroup --preserve-groups` 对同一份含 Vision 数据的目录产出完全一致的结果，覆盖分组成员、顺序、质检和推荐封面。CLI 与 MCP 端到端用例也对同一目录比对了完整 JSON。 [人像来源](https://scikit-image.org/docs/0.25.x/api/skimage.data.html#skimage.data.astronaut)
- `cargo test --locked --workspace` 通过 102 项。设置 `LUMASWAY_CULL_PORTRAITS` 与 `LUMASWAY_CULL_CLI` 启用人像对照后，`swift test --package-path Apps/Mac` 通过 14 项。macOS 状态测试覆盖待定筛选自动推进、保存断点、结束提示和固定对比参考帧。
- CLI 扫描与刷新另用固定 Sony α7C II ARW、Canon EOS R6 Mark II CR3 样片检查了内嵌预览路径。原始人像、五张测试 JPEG 与两张 RAW 的 SHA-256 均与测试前一致。 [RAW 样片清单](../../fixtures/raw-corpus.json)
- 变更涉及 Rust 导入内核、CLI/MCP/FFI、macOS 选片状态与大图/对比视口及相应测试。眼部放大和固定帧属于 macOS 工作台交互。本轮验证范围为本机目录与上述样片。
- 安装版将这五张 JPEG 加载为一组连拍。大图放大后切图，目视确认人眼仍位于视口中心。将 portrait-3 固定后翻片，首格保留参考帧，其余窗格更新。在待定筛选中标记后自动跳到 portrait-2，待定数从 5 降至 4，随后清除测试标记。使用 `./scripts/build_macos_app.sh` 重建并安装到 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict` 验签及 `open` 启动检查。
- 保留评价体系的复测沿用原有 Vision 人脸／眼区和前景／相机 AF 锐度公式及连拍组内告警阈值。对同一组五张经 Vision 分析的 JPEG，仅移除视口眼部坐标后，评分、问题标记和推荐封面完全一致。Rust 回归同时验证了警告与严重阈值，Rust 工作区与 macOS Swift 测试全数通过。 复测构建已替换本机 App，并通过签名校验及重新启动检查。
- 溯源验收在中英文 README 和更新记录列出两项参考，在第三方声明记录对应提交。安装版 App 的声明资源与随附 CLI 的 `lumasway licenses --json` 输出均与仓库声明逐字一致。仓库校验和 8 项 CLI/MCP 端到端测试通过。

### 技术指标验收 · 2026-12-11

- 环境为 macOS 26.7.3（25G342）arm64、Xcode 27.2、Rust 1.100.1。用三张 320 × 240 合成 BMP 运行 `lumasway ingest scan --preset burst-sessions` 和已安装 App 的批量导入。测试帧的全图近白像素为 1.6%，显著区近白为 28.6%，两端一致。CLI 推荐局部无裁切的帧。Swift 状态回归覆盖两种新筛选和批量淘汰的复核提示保护。
- 五张公开 NASA 人像派生 JPEG 中，Vision 返回双眼开合读数，独立眼部锐度能区分清晰帧与高斯模糊帧。Swift FFI 和 `ingest regroup --preserve-groups` 对同一份含 Vision 数据的目录输出一致。合成眼部数据用于闭眼阈值、推荐更换、旧目录回退与 CLI/MCP JSON 一致性测试。五张 JPEG 原始字节校验一致。 [人像来源](https://scikit-image.org/docs/0.25.x/api/skimage.data.html#skimage.data.astronaut)
- 固定 Sony α7C II ARW 和 Canon EOS R6 Mark II CR3 均走内嵌预览，Sony 样片在相机 AF 区返回读数。两份文件与样片目录 SHA-256 一致。本次 JPEG、合成 BMP 和两张 RAW 的实测覆盖功能链路，闭眼检测的跨题材准确率待标注样本验证。 [RAW 样片清单](../../fixtures/raw-corpus.json)
- `cargo test --locked --workspace` 通过 104 项，启用人像用例后 `swift test --package-path Apps/Mac` 通过 15 项，仓库校验通过。改动涉及 `ingest.rs`、macOS 的选片模型、Vision 分析、工作台及大图检查器、Swift 和 CLI/MCP 回归，以及双语说明与示例。
- 使用 `./scripts/build_macos_app.sh` 重建并完整替换 `/Applications/LumaSway.app`。安装版通过 `codesign --verify --deep --strict`，经 `open` 重新启动，内置 CLI 报告 `0.2.2`。

### 大图选片界面验收 · 2026-12-11

- macOS 26.7.3（25G342）arm64、Xcode 27.2。安装版首页与选片工作台无品牌标题，系统「关于」显示「弄影 · LumaSway」。从系统打开面板选择五张人像 JPEG 中的 `portrait-3.jpg`，定位到第 4 张。右方向键进入第 5 张，`T` 切换缩略图带，`S` 和 `I` 打开来源及直方图，`P` 标记后以 `⇧P` 筛到 1 张，`C` 打开同组对比。测试标记已清除，五张 JPEG 的 SHA-256 一致。
- 同一目录以 `lumasway ingest scan --source <目录> --fast --json` 读出 5 张、1 组。16 项 Swift 测试通过，包括配对 JPEG 定位、恢复已有标记、与 CLI 的目录结果对照。8 项 CLI/MCP 端到端测试及 `python3 scripts/verify_repo.py` 通过。
- 改动覆盖 macOS 的 `LumaSwayApp.swift`、`AppStrings.swift`、首页、主工作区、选片工作区、结算和收藏库、打开入口与选片状态、`BatchIngestTests.swift`，并同步双语说明和第三方设计参考。用 `./scripts/build_macos_app.sh` 构建并完整替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict` 并经 `open` 启动。

### T10a / T10b 首批验收 · 2026-12-13

macOS 26.7.3 arm64，0.3.2 工作区。改动涉及 Rust ingest、CLI 与 MCP、FFI、Mac 选片状态与界面、桥接、测试和中英文说明。执行 `cargo test --locked --workspace`（216 通过，2 忽略）、`swift test --package-path Apps/Mac`（152 通过）及 `python3 scripts/verify_repo.py`（通过）。

- 仓库样片副本。按[研究中的 A–B–A 步骤](computational-photography.zh-CN.md)添加 `--find-duplicates`。Mac Swift/FFI 测试与 CLI、MCP 均保留三个 single，只有 01 和 03 同属副本组。另用同大小异内容、重复伴生 JPEG、不同 RAW、空文件作 Rust 合成对照。CLI 与 MCP 实跑前后 SHA-256 不变。比较 JSON 文件与 MCP 时按原字段 f32 精度归一化。
- 模拟旧目录。注入 people 与混合来源，开启无模型筛选后题材命中从 1 降为 0，污染项重分组后要求重扫。Mac 测试核对默认关闭、切换后复位筛选及保留组成员。未做真实卡吞吐、运行时模型调用计数、逐控件手动验收或跨设备测试。iOS 暂无批量工作台，可用桌面入口。
