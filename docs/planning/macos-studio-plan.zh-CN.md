# 弄影 macOS 暗房改版计划

2026-12-12 · T07 · [界面设计规范](#mac-ui-rules) · [English](macos-studio-plan.md) · [总计划](project-plan.zh-CN.md#work) · [验证记录](macos-ui-verification.md)

## 目标和范围

旅行归来有两条高频路径。单张照片从打开到完成首次调整，用户应该能一直看到画面、正在看的版本和下一步。选片用户应当能回到已有项目，无需重新导入原片。已有 T02–T05 的参数目录、非破坏性存储、预览和导出是基础。沿用 macOS 15+ 与本机 SwiftUI、AppKit、Rust FFI，保留 T06 的 RAW 矩阵和性能验收，单张 JPEG 不代表发布达标。本次不引入图库索引服务、生成式功能、云同步、新滤镜或新授权方式。

## 调研依据和取舍

| 参考 | 核查路径、观察 | 对弄影的决定 |
| --- | --- | --- |
| Darkroom | 本机 7.7.1（77102）中文图库的侧栏、排序、方形/原比例缩略图和「视图」菜单。菜单将适配、实际大小、工具、照片条带、直方图和历史分开。未浏览私人原片。[编辑器](https://darkroom.co/help/edit/edit-view)、[快捷键](https://darkroom.co/help/app/keyboard-shortcuts)、[历史](https://darkroom.co/help/edit/history)另有按住查看原片、缩放和可逆历史说明。 | 保留可辨识的原片/编辑/候选状态。按任务分组命令，允许暂时隐藏面板。已有选片条带只在选片内使用。适配预览单独标识，避免把预览倍数写成原图像素倍率。 |
| Polarr Pro Photo Editor | 本机 5.11.11，从打开样本进入 1466 × 2000 竖图，观察中性画布、右侧按色彩/光效/质感折叠的数值条、两翼工具、底部缩略图。切到左侧胶片分类后看到滤镜网格。[官方说明](https://support.polarr.com/hc/en-us/articles/10464583915917-What-is-Polarr-Pro-Photo-Editor)用于区分 Pro 产品。 | 借鉴分组和直接调值。冷暖、色偏采用单色细轨道和方向明确的图标，文字放在稳定背景上。预设用当前照片与真实参数出图。避免让大块彩色背景影响判断。 |
| Luminar | [中国区 Mac 商店](https://apps.apple.com/cn/app/id1584373150?mt=12)、[桌面编辑手册](https://support.skylum.com/editing-tools/start-editing-with-edit-view)、[预设](https://support.skylum.com/presets/browsing-and-applying-presets)、[Mac 键盘](https://support.skylum.com/something-useful/keyboard-shortcut-keys)说明工具收藏、回访调整、预设分类与收藏、按住比较和顶部导出。 | 预设支持搜索和单独收藏，已改工具有标记。保留预览、调强度、确认提交三步。保留弄影已有反斜杠分割比较，避免快捷键迁移成本。 |
| Nitro Photo | [Mac 商店](https://apps.apple.com/cn/app/nitro-photo/id1591292532?platform=mac)、[开发者手册](https://www.gentlemencoders.com/nitro/user-manual/index.html)提供大图复核、直方图显隐、滑块复位与数字输入、双图比较等路径。[新版说明](https://support.gentlemencoders.com/2026/11/)记录了为纵向空间调整底栏的决定。后二款以官方资料为据。 | 直方图高度设上限并可折叠，优先让首屏容纳基础调节。区分同一张图的前后对比和选片时两张照片的对比。不引入专业目录或笔刷系统。 |
| [RawLab v0.18.0](https://github.com/dancancer/RawLab/releases/tag/v0.18.0) | 观察暗房助手如何复测候选、决定何时纠偏，以及桌面端如何交还窗口控制权。 | Mac 和 iPhone 在本机对照保护点，用户决定是否再次请求模型。Mac 窗口协作需由用户确认应用。见[验收记录](proposal-review-verification.md)。 |
| [Phos 5.0.2](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04) | 核对了缩略图调度、XMP 写回、参考图匹配、点颜色、蒙版和 ICC 软打样的源码。 | 调色与配方由 Rust 统一执行，Mac 负责交互与系统色彩管理。见[联合验收](studio-parity-verification.md)。 |
| Apple | [工具栏](https://developer.apple.com/design/human-interface-guidelines/toolbars)、[无障碍](https://developer.apple.com/design/human-interface-guidelines/accessibility)、[色彩](https://developer.apple.com/design/human-interface-guidelines/color)、[布局](https://developer.apple.com/design/human-interface-guidelines/layout)。 | 原生窗口和菜单保留系统层级。图标有名称、提示与选中反馈，数值用等宽数字，目标至少 24 pt。兼顾明暗外观、减少透明度与动态效果，警告要有文字。 |

调研覆盖公开行为、已安装应用的界面层级和 Phos、RawLab 的公开源码，不导入竞品代码、图标、样片或配方。样片沿用仓库授权的《雨后街角》。风格名、归属和参数由现有知识库与契约提供。

<a id="import-model"></a>

## 导入了什么

2026-12-12 · 核对各产品的官方说明。图库能否找到照片、原片存在哪里、调整保存在哪里，是三个独立问题。

| 产品 | 导入前后发生什么 | 对弄影的启发 |
| --- | --- | --- |
| Darkroom | [系统照片图库](https://darkroom.co/help/manage/icloud-library)中已授权的照片和相册可以直接浏览。[外部文件](https://darkroom.co/help/app/shortcuts-automation)通过导入加入 Apple 照片。[Mac 侧栏](https://darkroom.co/help/guide/interface-overview)按来源、编辑状态和媒体类型组织照片，双击或点编辑打开。 | 采用侧栏集合与网格共用选择的交互。弄影的照片来源限于用户导入的文件和已有项目。 |
| Lightroom Classic | [目录](https://helpx.adobe.com/lightroom-classic/desktop/technical-support/workflow-issues/catalog-issues/catalog-faq-lightroom.html)记录位置、评分、关键字和调整。[从硬盘导入](https://helpx.adobe.com/in/lightroom-classic/desktop/import-photos/import-photos-video-catalog.html)可保留原位、复制、移动或转 DNG。 | 分开处理建索引和复制。直接导入登记原位，存储卡需要留副本时在「存储卡与文件夹导入」中确认复制。 |
| Apple 照片 | [默认复制到图库，也支持引用外部文件](https://support.apple.com/en-euro/guide/photos/pht1ed9b966d/12.0/mac/27)。外部文件改名、移动或断开后，引用可能失效。 | 导入框提示来源依赖。离线状态可见，移除导入记录保留文件和编辑项目。 |

**弄影的边界。** 「所有照片」是导入记录与已知项目的并集。「未导入」只列有项目却没有导入记录的照片，用户可直接续修或点「加入图库」。同一原片路径共用一个条目。导入保存路径和配对信息。图库「选片」直接浏览已导入照片，点爱心将准备精修的照片加入独立的「已选照片」。移出已选只取消标记。暗房另存版本化配方。Apple 解码创建的便携项目还会保存原片副本。[操作示例](../guides/mac-darkroom.zh-CN.md)

**选片判断。** 大图默认显示预览直方图、清晰度、对焦信息和拍摄参数。当前范围的已导入照片按目录分别分组。同组至少有两张可实测的照片才显示推荐和理由。用户可按确切星级筛选，爱心和待删除互斥。待删除仅本次运行有效。「完成选片」列出原片和配对文件供核对。永久删除需再次确认，无法撤销。

**题材来自弄影的本机分析。** [Vision 图像分类](https://developer.apple.com/documentation/vision/classifying-images-for-categorization-and-search)和[人脸检测](https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest)只处理已导入照片的缩略图。缓存只存文件标识与题材，不记录人脸框或身份。题材允许重叠，不会生成选片标记或编辑版本。界面和 macOS 发行包的 CLI/MCP 复用[分析器](../../Apps/Apple/Shared/Vision/LibrarySceneAnalyzer.swift)。[机器接口](batch-import-culling-design.zh-CN.md)

## 现状走查

在 macOS 26.7.3 arm64、弄影 0.2.2、1920 × 974 窗口试用内置 1120 × 1400 JPEG。欢迎页左侧约 826 pt，四个动作宽度不一，示例操作横跨照片。编辑器左侧约 410 pt 的空闲对话区、右侧约 420 pt 的调节区同时占位。直方图容器约 434 pt 高，实际绘图仅 64 pt。工具只靠小图标识别。缩放显示 100% 实际为适配窗口，放大后无法拖看边缘。代码检查另发现以下阻断项。

- 快捷键和侧栏各持有工具状态，基础/专业无法可靠切换。原片统计用于当前直方图，切换文件后在途分析和渲染可能晚到。
- 未应用的候选只修改草稿。导出读已提交版本，关闭对话栏后没有明确的处理入口。选片中仍能触发后台项目的菜单命令。
- 预设仅用同类色片，类别写死。新建项目路径随机，恢复旧项目要手找文件夹。Apple 解码的项目重开要核对平台路径。导出长边输入错误会悄然回到原尺寸。

## 设计和实施顺序

| 顺序 | 改动及负责区域 | 可验收的行为 |
| --- | --- | --- |
| P0.1 状态与数据 | EditorViewModel、CanvasFrameStore。让发布的预览和统计使用同一请求。分离原图统计，切项目清理过期帧、分析和候选。保留候选的资产与基础修订标识。 | 曝光改变后直方图跟随，原片诊断保持不变。预览、放弃不写历史。应用只新增一个版本。候选期间手调与导出有明确保护。 |
| P0.2 窗口和命令 | MainWorkspaceView、App 菜单、InspectorSidebarView。图库工具栏提供选片、打开和导入。暗房居中显示文档信息，右侧为撤销/重做、面板和导出。Agent 入口在右侧工具栏「历史」下方。检查器可隐藏、可调宽，小窗优先保证画面。统一工具状态。 | 880 × 580 起不丢入口，常规 1220 × 770 首屏可调光影，宽窗不拉伸图表。⌘1/2/3 可从任一工具到基础/专业/预设。选片时隐藏项目不可被误操作。 |
| P0.3 参数区 | InspectorSidebarView、PrecisionSlider。固定色彩中性背景，短直方图带来源与裁切读数，分层展示光影、白平衡、颜色、效果、细节，曲线、三向色轮、几何、历史、分析保持可达。 | 读数和单位清晰，键盘、双击复位、精确输入、一次拖动只提交一次，尊重契约步距。RAW 与光栅白平衡分别路由。 |
| P1.1 画布 | CanvasView。适配、围绕焦点放大、平移、捏合、原片快看、分割对比和构图参考。状态、控制和图像分层，候选有常驻强度、应用、放弃。 | 缩放和平移不露出额外空白，分割同步两侧几何变换。倍率注明相对适配，辅助线与比较都不写入配方。 |
| P1.2 风格 | PresetsGalleryView。现有 Rust previewPlan + 小图渲染，按项目与版本失效，异步限量、懒加载。分类来自目录，搜索、收藏与来源可达。 | 切换预设保留图库选中位置，缩略图反映照片内容，搜索无结果能恢复。收藏只记本机预设 ID。 |
| P1.3 图库与恢复 | WelcomeView、LibraryGrid、项目打开路径。左栏按导入状态、已选、星级、题材、文件夹及照片类型分类，展示导入进度与结果。最近项目仅记成功打开的项目，演示除外。 | 分类期间可双击，或单击选中后点「进入暗房」。空格预览。返回图库后保留分类与选择，重开对应项目保留历史。可清除记录且不删除文件。验证 Apple 平台解码重开。 |
| P1.4 输出 | ExportSheet。预览已提交版本、长边预设及自定义、目标尺寸、格式/颜色空间、进度和错误。JPEG 独有质量项。 | 非数字或越界输入不可导出。取消不改配方。同项目用打包 CLI 与 GUI 导出比对。 |
| P2 收尾 | 复核选片入口、状态反馈、中英文、外观和已有工具兼容，更新设计规范、双语说明及验收。 | 用样片实跑，按实际结果标明未测项。保留裁剪、EXIF、收藏、选片、LUT、离线顾问与分析入口。 |

<a id="mac-ui-rules"></a>

## macOS 界面设计规范

[全局设计规范](../../DESIGN.md#mac-color) · [English](macos-studio-plan.md#mac-ui-rules) · [实机验收记录](macos-ui-verification.md#mac-monochrome)

适用于弄影在 Mac 上自行绘制的首页、暗房、选片、AI 面板、设置和导出界面。**先判断颜色表达什么。** 如果只想告诉用户哪个工具被选中、哪个值改过了，使用黑白灰。若颜色本身是观察或编辑对象，则保留它。系统菜单高亮、权限提示和文件面板沿用 macOS 外观。

### 颜色与状态

| 场景 | 设计要求 | 检查示例 |
| --- | --- | --- |
| 文字、图标和背景 | 浅色用黑字，深色用白字。次要说明、禁用项和悬停反馈只调明度。检查器和弹窗底色保持不透明中性灰。 | 切换明暗外观后，标题、输入值、背景、图标和按钮都不带绿色或其他品牌色。 |
| 选中、修改与警告 | 工具栏和基础／专业切换用黑白反转。改动用圆点和复原图标标识。焦点用描边，错误用符号配合文字说明。 | 从专业切到基础时，曝光值仍可读，当前模式与已改动标记可分别辨认。 |
| 照片上的选片标记 | 评分用金黄色实心星，已选照片用红心。红色空心垃圾桶在标记后变为实心并带时钟角标。缩小图标时保留点击范围。 | 在网格和大图中点爱心或垃圾桶，检查短暂动效。开启系统「减弱动态效果」后，仍可凭实心图形和时钟辨认标记。 |
| 照片及测量结果 | 保留照片、RGB 直方图、提取色板和冷暖分析的颜色。注明测量对应的原片、当前预览或候选。 | 改变曝光后，当前预览直方图随画面更新，原片诊断仍指向原片。 |
| 调色工具与照片标签 | HSL 色样、曲线通道、色轮和照片色标可以呈色。选中状态另用中性描边、形状或勾选表示。 | 选中绿色 HSL 通道时，色样保持绿色，外围用黑环或白环，标签和背景保持中性。 |
| 滑轨与光晕 | 当前色温、饱和度等滑轨使用灰阶。固定渐变和跟随选中通道的同色光晕不代表图像数据。 | 只切换 HSL 通道时，滑轨和面板不染色，照片不产生新版本。 |

**以后何时可以给滑轨或色样周围加颜色？** 只有该颜色能表达可复核的图像属性或实际调色结果时才使用。设计说明要写清数据来源、取样范围和更新时机。例如，根据当前预览统计出的色相分布可以显示在滑轨旁。切换照片或配方后应刷新对应数据，等待中、数据失效或不可用时隐藏图层或回退到灰阶。即使去掉数据层，用户仍应能辨认选中状态。此例是后续设计条件，当前版本未实现这类滑轨。

### 图标、排版与布局

- **同一功能使用同一符号。** 菜单、工具栏、功能分组、参数行和主要操作优先选用简洁的单色 SF Symbols。按控件 ID 选图标，切换语言或基础／专业模式时保持一致。曝光用 `plusminus.circle`，阴影用 `moon`。RAW 色温和栅格冷暖共用 `thermometer.medium`，各自保留 K 和相对值的单位。
- **图文成组对齐。** 右侧工具栏图标为 16 pt。参数和分组图标为 12–14 pt，放在 17 pt 宽的固定列中。标题用系统衬线体，工具和说明用系统无衬线体，数值用等宽数字。纯图标按钮提供本地化名称和帮助，已有相邻文字的装饰图标避免重复朗读。
- **优先保留照片空间。** 面板间距采用 4、8、12、16 pt，避免重复卡框和阴影。展开的直方图绘图区高 76 pt。Agent 与编辑工具共用右侧面板，左侧保留同一分类的缩略图带。切换面板保留当前项目、配方和画布状态。

### 开发与复核

[StudioStyle.swift](../../Apps/Mac/Sources/LumaSwayCore/Views/StudioStyle.swift) 统一管理明暗配色与参数图标。`DESIGN.md` 的 `primary` 对应 `StudioStyle.tint`，反色前景用 `onTint`，面板底色用 `panel`。新增数值参数时同步检查 `AdjustmentIcon` 和 [StudioStyleTests.swift](../../Apps/Mac/Tests/LumaSwayCoreTests/StudioStyleTests.swift)。在仓库根目录运行 `swift test --package-path Apps/Mac --filter 'monochromeSelection|studioSymbols'`，再按[界面复核步骤](macos-ui-verification.md#mac-style-checks)检查实际窗口。

## 验证与回退

1. 先跑 Mac Swift 测试，再核对 Rust 工作区、服务商目录与仓库检查。覆盖缩放边界、滑块量化、候选、当前统计、最近项目、导出尺寸和原片保护。测试输入用仓库样片或临时生成的独立文件。
2. 样片走图库 → 暗房 → 调光 → 预设 → 比较 → 应用 → 撤销/重做 → 导出。检查中英文和宽窄窗口，观察工具栏、检查器、缩略图与选择状态。用独立测试图库检查加入和移出「已选照片」、重启后的数量及暗房缩略图带范围，不访问存储卡或写入用户图库。
3. 使用同一 .photoproj 执行内置 CLI 的 inspect、export，并核对源图 SHA-256、修订、输出像素。GUI 专用的窗格、悬停、缩放、构图线、已选照片、预设收藏与最近列表不进入 CLI/MCP。共享操作沿用既有 Rust 契约和 MCP 工具。
4. 运行 ./scripts/build_macos_app.sh。成功后正常退出旧版，完整替换 /Applications/LumaSway.app，检查严格深度签名、启动与内置 CLI。构建失败保留旧包。将证据写入验收记录。未做的真机 VoiceOver、性能矩阵与多厂商 RAW 测试保持待验。
