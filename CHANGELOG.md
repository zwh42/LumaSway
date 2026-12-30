# Changelog · 更新记录

## v0.9.1

### A vintage camera in clear glass · 玻璃里的复古相机

- Look for a silver and black rangefinder in the Dock and Finder. The iPhone icon also supports Dark, Clear and Tinted appearances. Your photos, edits and albums stay as they were.
- 在 Mac 的程序坞和访达里，认准玻璃里的银黑旁轴相机。iPhone 图标也适配深色、透明和色调外观。照片、编辑记录和相册保持不变。
- [Icon previews · 图标预览](https://github.com/zwh42/LumaSway/blob/v0.9.1/assets/brand/camera/README.md)

## v0.9.0

### Quick Collection and Canon previews · 快速收藏与佳能预览

- Pick a local album in the Mac library. Press Q to collect one photo or a selection. Press again to remove it. Album membership is separate from hearts, ratings and editing history.
- Mac 图库支持自建收藏相册，选中一张或多张照片后按 Q 加入，再按即可移出。收藏与爱心、星级、编辑历史分开保存。
- For Canon CR3 files, prefer a larger complete JPEG by pixel count. The Mac review viewer can use embedded detail up to 4096 pixels on the long edge, while full RAW editing stays separate.
- 佳能 CR3 优先使用像素更多的完整内嵌 JPEG。Mac 快速预览长边最高 4096 像素，完整 RAW 编辑流程保持独立。
- [Guide](https://github.com/zwh42/LumaSway/blob/v0.9.0/docs/guides/portable-looks.md) · [双端使用说明](https://github.com/zwh42/LumaSway/blob/v0.9.0/docs/guides/portable-looks.zh-CN.md) · [Lap workflow credit / 致谢](https://github.com/zwh42/LumaSway/blob/v0.9.0/THIRD_PARTY_NOTICES)

## v0.8.0

### Match your camera and align a shoot · 机内直出与双机校时

- Preview editable tone and color adjustments from an embedded camera JPEG while continuing to work on the full RAW. Review the result locally before applying. 在完整 RAW 上参考机内 JPEG 生成可调整的明暗和色彩方案，本机预览后再决定是否应用。
- Four built-in FilmSim LUTs by Sébastien Guyader (CC0 1.0) travel with your project. 内置 Provia Std、Classic Chrome、Velvia Vivid v2 和 Acros，选用后随项目保存。
- Pair two photos taken at the same instant to align two camera models during culling. Reset anytime without changing EXIF. 以同一时刻的两张照片对齐两种机型的选片时间，可恢复，不改 EXIF。
- [Mac and iPhone guide](https://github.com/zwh42/LumaSway/blob/v0.8.0/docs/guides/portable-looks.md) · [双端指南](https://github.com/zwh42/LumaSway/blob/v0.8.0/docs/guides/portable-looks.zh-CN.md) · [Credits / 致谢](https://github.com/zwh42/LumaSway/blob/v0.8.0/THIRD_PARTY_NOTICES)

## v0.7.0

### Try two looks on the same photo · 在同一张照片上比较两种风格

- Pin one look with its strength, try a second and drag the divider across the image. Return to the first treatment without adding a revision. Search the catalog by code or name and keep favorites close at hand. [Mac guide](https://github.com/zwh42/LumaSway/blob/v0.7.0/docs/guides/mac-darkroom.md) · [iPhone guide](https://github.com/zwh42/LumaSway/blob/v0.7.0/Apps/iOS/README.md)
- 固定第一套风格和强度，试用另一套，拖动分界线比较同一处细节。切回第一套时，强度随之恢复，试用过程不写入修订。可按编号、名称查找风格，收藏常用款。[Mac 指南](https://github.com/zwh42/LumaSway/blob/v0.7.0/docs/guides/mac-darkroom.zh-CN.md) · [iPhone 指南](https://github.com/zwh42/LumaSway/blob/v0.7.0/Apps/iOS/README.zh-CN.md)
- On Mac, review picks in the grid, fine-tune a slider from the keyboard and inspect the export preview up close. On iPhone, swipe on the photo to adjust a setting at fit scale, then zoom in to pan and inspect your work.
- Mac 可在网格里选片，用键盘细调滑杆，放大检查导出预览。iPhone 上照片适屏时可在画面上滑动调节，放大后拖动只平移照片。
- The new blue-hour slide icon appears on both platforms. The sample on the start screen lets you try a split comparison without opening your library. This update keeps the existing project format.
- 两端换用暮蓝反转片图标。打开应用就能在样片上拖动分界线，无需先授权读取照片。本次更新沿用现有项目格式。
- GitHub downloads are for Apple silicon Macs and include the CLI and MCP server. The Mac App Store edition uses the offline advisor. The iPhone 0.1.6 and Mac 0.7.0 store releases follow separate Apple reviews.
- GitHub 下载包面向 Apple 芯片 Mac，含命令行工具和 MCP 服务。Mac 商店版使用离线照片顾问。iPhone 0.1.6 与 Mac 0.7.0 的上架时间分别取决于 Apple 审核进度。

## v0.6.0

### Compare looks and check a series · 风格对比与组照检查

- [Compare looks](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/style-review.md) on Mac and iPhone, preview adaptive strengths, check local detail, rank candidates and compare a series against a private reference set. CLI and MCP share the same measurements. Automatic selections now flag unsuitable masks.
- Mac 和 iPhone 新增[风格对比](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/style-review.zh-CN.md)，支持建议强度、局部细节、偏好排序和参考组检查。CLI 与 MCP 使用相同测量。自动选区会提示不适合使用的蒙版。
- [Export an sRGB LUT](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/look-tools.md) with an interpolation report, save 16-bit PNG and choose an export verification level. Paint feathered masks, sample connected colors and refine face selections. Two new controls adjust mid-scale texture and luminance noise.
- [导出 sRGB 色表](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/look-tools.zh-CN.md)并查看插值误差，支持 16 位 PNG 和三档导出校验。用羽化画笔、相连颜色取样和面部选区调整蒙版。新增中频纹理和多尺度亮度降噪。

- [Review proposals](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/proposal-review.md) with protection points and save personal photo skills. Improve interpolation for nonuniform 3DL tables. The Mac App Store advisor runs offline. GitHub downloads include the CLI and MCP server.
- 通过[保护点复测候选](https://github.com/zwh42/LumaSway/blob/v0.6.0/docs/guides/proposal-review.zh-CN.md)，保存个人摄影技能。改进非等距 3DL 色表插值。Mac 商店版使用离线照片顾问，GitHub 下载版提供 CLI 和 MCP 服务。
- **Compatibility** · Saving a nonzero value for either new detail control upgrades the project to format 3. Older versions may open it read-only and cannot render the new effects.
- **兼容性** · 保存非零的多尺度降噪或中频纹理会把项目升级到格式 3。旧版可能只能读取项目，无法还原这两项效果。

## v0.5.0

### Photography skills and 100 editable looks · 摄影技能与 100 套可调风格

- Choose a photo skill, review the proposed steps and add your own instructions. Adding a draft never sends a request or attaches a photo. Switch tasks without losing notes on separate lines. [Workflow examples](https://github.com/zwh42/LumaSway/blob/v0.5.0/docs/guides/portable-looks.md)
- 从明暗校正、电影配色、参考图追色、自然肤色、组照基准和细节与降噪中选一项，预览步骤，再加入草稿。切换时保留另起一行的补充要求。加入草稿不会发送请求或附加照片。[操作示例](https://github.com/zwh42/LumaSway/blob/v0.5.0/docs/guides/portable-looks.zh-CN.md)

- Explore 32 original outdoor and city looks on Mac and iPhone. Batch import presets, including single-look RapidRAW files, and convert more RawTherapee PP3 curves. Conversion is approximate. The CLI and MCP share the catalog. [Credits](https://github.com/zwh42/LumaSway/blob/v0.5.0/THIRD_PARTY_NOTICES)
- 新增「户外光影」和「城市微光」共 32 套原创风格。Mac 和 iPhone 可批量导入预设，支持单套 RapidRAW 文件，扩展 RawTherapee PP3 曲线近似转换。CLI 和 MCP 共用相同目录。[来源和致谢](https://github.com/zwh42/LumaSway/blob/v0.5.0/THIRD_PARTY_NOTICES)

- Improved local mask previews on Mac and adjustment controls on iPhone. GitHub downloads target Apple silicon. The iPhone source includes storefront-specific connection and photo sharing controls. App Store availability follows separate Apple reviews.
- 优化 Mac 局部蒙版预览和 iPhone 强度控制。GitHub 提供 Apple 芯片 Mac 下载包和 iPhone 源码。iPhone 连接方式及附图权限取决于店面，商店版本由 Apple 分别审核。

## v0.4.0

**Refine the light. Keep the moment.**

**修光影，留真景。**

### Reference-guided editing · 参考图修图

- Open a photo, press ⌘L on Mac and choose **Match Reference** or **Before & After**. One finished photo gives you slider directions. A pair with the same framing helps estimate which settings changed. Review each adjustment and change the strength before applying. [Mac and CLI guide](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/ai-providers-and-subscriptions.md#vision-reference)
- 在 Mac 打开照片，按 ⌘L，选择「参考图对色」或「修前修后」。一张成片可参考参数调节方向，同一构图的修前修后图可帮助估算调整量。逐项预览、调节强度后再应用。[Mac 和 CLI 使用说明](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/ai-providers-and-subscriptions.zh-CN.md#vision-reference)

- AI suggests edits to your photo. LumaSway renders the recipe locally and does not generate images with AI. Advice without slider values stays in the conversation and leaves your preview unchanged.
- AI 只提修图建议，不生成图片。弄影在本机根据原片和配方渲染。没有明确数值的建议只在对话里展示，不会改动当前预览。

- Choose local analysis or explicitly share metadata-stripped previews with a compatible vision model. The CLI accepts `ai plan --reference` and optional `--reference-before`. Model and endpoint permissions are checked before sharing previews.
- 默认可在本机分析。选用视觉模型时，授权后仅发送移除元数据的图片预览和分析所需信息。CLI 支持 `ai plan --reference` 和可选的 `--reference-before`，传图前检查模型与端点权限。

- On iPhone, **Agent → Match a reference** supports one photo or a pair without a model. The vision option appears on eligible builds with preview permission. This GitHub release ships iOS source and macOS Apple Silicon downloads. [iPhone guide](https://github.com/zwh42/LumaSway/blob/v0.4.0/Apps/iOS/README.md)
- iPhone 的「Agent → 参考图修图」支持单图和双图，无需配置模型即可本机分析。适用版本开启照片预览权限后，可切换至视觉模型。本次 GitHub 发布包括 iOS 源码和适用于 Apple Silicon 的 Mac 下载包。[iPhone 使用说明](https://github.com/zwh42/LumaSway/blob/v0.4.0/Apps/iOS/README.zh-CN.md)

### More changes since v0.3.2 · 其他更新

- The provider catalog adds Hugging Face, Vercel AI Gateway and OpenCode Console. iPhone settings offer one-time key entry and controls for saved credentials.
- 服务商目录新增 Hugging Face、Vercel AI Gateway 和 OpenCode Console。iPhone 支持单次输入密钥和管理已保存的凭据。

- Agent can propose all 202 recipe parameters across JPEG and full RAW, including local layers, point color, repair, imported masks and frames. [Live iPhone tests](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/planning/ios-verification.md#iphone-glm-live) cover preview, export, undo and redo. The iPhone app can save a new copy directly to Photos.
- Agent 支持 JPEG 和完整 RAW 合计 202 个配方参数，覆盖局部图层、点颜色、修复、已导入蒙版和相框。[真机联网测试](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/planning/ios-verification.md#iphone-glm-live)覆盖预览、导出、撤销和重做。iPhone 可直接将成片保存为相册新副本。

- On iPhone, swipe through a single strip of coded thumbnails, starting with [A01–A10 and B01–B10](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/color-grading-first-principles.md#featured-looks). The 20 new editable recipes bring the shared Mac, iPhone, CLI and MCP catalog to 68.
- iPhone 风格面板改为连续横滑，用编号区分系列，从 [A01–A10 和 B01–B10](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/color-grading-first-principles.zh-CN.md#featured-looks) 开始。两组各 10 款可编辑配方，iPhone、Mac、CLI 与 MCP 共用的目录增至 68 款。

- [Sample colors and export a series](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/studio-probes.md) with pinned readings, targeted HSL, white balance picking, named snapshots, a reference view, full-size inspection and a resumable export queue on Mac. Film mixing and repair controls share the same recipe across Mac, iPhone, CLI and MCP.
- Mac 新增[画面取样与批量导出](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/studio-probes.zh-CN.md)，支持固定读数、定向 HSL、白平衡吸管、命名快照、参考图对照、原尺寸查看和导出续跑。Mac、iPhone、CLI 与 MCP 共用胶片效果和污点修复配方。

- iPhone now puts photo import front and center, pairs comparison icons with labels and supports direct curve editing. The iOS source includes [BYOK setup and preview permissions](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/research/ios-byok.md).
- iPhone 首页突出选照片，原片对比加入图标，曲线支持直接拖动。iOS 源码包含[自带密钥接入和预览授权](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/research/ios-byok.zh-CN.md)。

- [Find frames by reference and grade a series](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/series-review.md) with control locks, previews and guarded undo. Composition advice now cites measured color placement or bright edges. The bundled Mac CLI and MCP share Apple RAW and HEIC decoding with the app.
- [按图检索、评片与组照调色](https://github.com/zwh42/LumaSway/blob/v0.4.0/docs/guides/series-review.zh-CN.md)支持锁定参数、逐张预览和安全撤销。构图建议标出点睛色或亮边依据。Mac 配套 CLI 和 MCP 与 App 共用 Apple RAW 和 HEIC 解码。

## v0.3.2

- Studio search supports case-insensitive bilingual terms. Soft proofing preserves sRGB and estimates gamut loss from a relative RGB round trip for every rendering intent. Includes all studio features from the v0.3.0 and v0.3.1 source tags.
- 工具搜索支持中英文和忽略大小写匹配。软打样保留 sRGB 原样显示，各渲染意图统一用相对色度往返偏差估计超色域风险。安装包包含 v0.3.0 和 v0.3.1 源码标签的暗房更新。

### v0.3.0 studio update · 暗房更新

- Find tools by name or ID with ⇧⌘K. Paint a coverage mask, inspect EDR highlights, or export a verified JPEG/HEIC gain map on Mac. Fixed a crash when visual review detected a subject at the right or bottom edge.
- 按 ⇧⌘K 搜索工具或参数 ID。Mac 支持手绘蒙版、检查 EDR 高光、导出并回读验证 JPEG 和 HEIC 增益图。修复主体靠近画面右侧或下方时可能导致选片扫描崩溃的问题。

- [Studio tools](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/studio-tools.md) add cross-scene matching, three point colors and three local layers, manual lens correction and linear TIFF32. Mac adds synchronized comparison, Vision masks and ICC proofing. Import now merges ratings into existing XMP.
- [暗房工具](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/studio-tools.zh-CN.md)新增参考图对色、三组点颜色、三层局部调整、手动镜头校正和线性浮点 TIFF。Mac 新增同步对比、Vision 蒙版和 ICC 软打样。导入评级时合并现有 XMP。

- The [Mac App Store configuration](https://github.com/zwh42/LumaSway/blob/v0.3.2/distribution/mac-app-store/README.md) adds sandboxed file access, an on-device photo advisor and bilingual privacy and license windows. Direct downloads retain the CLI and external model connections.
- [Mac 商店版配置](https://github.com/zwh42/LumaSway/blob/v0.3.2/distribution/mac-app-store/README.md#zh)新增沙盒文件授权、本机照片顾问、双语隐私政策与许可窗口。直接下载版保留 CLI 和外部模型接入。

- On Mac, [Review](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.md#review) (⇧⌘I) follows the current collection and search. Pick, rate, mark for deletion or enter the darkroom from any filter. The first mark on a project-only photo adds its location to the library. Esc restores the filtered grid and sidebar. **Marked for Deletion** stays in the sidebar even when empty. Press ⌘Delete there to review all marked files. Permanent deletion requires a second confirmation.
- Mac 上按 ⇧⌘I [选片](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.zh-CN.md#review)会保留当前分类和搜索条件。各个筛选入口都能加爱心、评星、标记删除或进入暗房。只有项目记录的照片首次标记时会自动加入图库。按 Esc 返回原筛选网格并展开左栏。「待删除」常驻左栏，清空后显示 0，按 ⌘Delete 可核对全部待删除文件。永久删除还需二次确认。

- [Mac selection and shortcuts](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.md#selection) now include Shift-click for a range, ⌘-click to add or remove photos and ⌘A or Ctrl+A for the filtered grid. Apply picks, ratings or deletion marks to the selection. Before import, Select All includes only expanded groups. The **Review** and **Studio** menus list shortcuts for each workspace.
- [Mac 多选和快捷键](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.zh-CN.md#selection)支持按住 Shift 点按连续选择，⌘ 点按逐张增减，⌘A 或 Ctrl+A 全选筛选结果。可批量加爱心、评星或标记待删除。导入前全选只包含已展开组中的照片。「选片」和「暗房」菜单列出各自的快捷键。

- In the grid and large preview, slightly smaller icons still scale with the photo and keep their full click targets. Gold stars show ratings, a red heart marks a pick and a red bin with a clock shows pending deletion. Picks and deletion marks animate briefly unless Reduce Motion is on.
- 网格和大图上的选片图标略微缩小，仍随照片放大，点击范围不变。金黄色星星表示评分，红心表示已选，带小钟的红色垃圾桶表示待删除。点爱心和垃圾桶时有短暂动效，支持系统「减弱动态效果」设置。

- Check **Focus & RGB Histogram** to show recorded camera focus points and a color histogram at the lower left of each preview.
- 勾选「对焦点与 RGB 直方图」，即可查看相机记录的对焦点和每张预览图左下角的彩色直方图。

- [Connect Agent](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/ai-providers-and-subscriptions.md) now offers a model chooser, key-free CC Switch and MCP configuration, limited offline ACP text sessions and validation of pasted adjustments. Twelve former subscription or coding profiles moved to policy notices. Existing credentials remain available for local removal. Provider requests reject retired routes and block credential echoes in tested responses.
- [接入 Agent](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/ai-providers-and-subscriptions.zh-CN.md)新增模型选择、无密钥 CC Switch 与 MCP 配置、受限离线 ACP 文字会话和外部方案校验。原 12 个订阅及编程套餐入口改为政策提示，已有凭据可在本机清除。增加停用端点检查和响应密钥回显拦截。

- The preset gallery adds 32 original recipes for a total of 48 in ten categories. Each includes references and guidance. On Mac, click the Agent robot (⌘L) to estimate editable adjustments from aligned before/after photos or a written tutorial. Save the selected settings in My Presets and open the manual controls after applying.
- 预设库新增 32 套原创配方，共 48 套，按十类整理，附使用建议与参考出处。在 Mac 点机器人图标（⌘L），从同一构图的修前修后照片或文字教程估算可编辑参数。勾选后存入「我的预设」，应用后可继续手动微调。

- Import compatible XMP, ACV and PP3 settings, 1D or 3D CUBE, 3DL, CSP or Hald CLUT PNG tables, and grayscale PNG/TIFF masks. Embedded adaptive masks and profile-dependent looks cannot be reproduced. Extended LUTs and masks upgrade the project to format 2. Copy projects first if older readers are needed.
- 支持导入 XMP、ACV、PP3 中的兼容参数，1D 或 3D CUBE、3DL、CSP、Hald CLUT PNG 查找表，以及灰度 PNG/TIFF 蒙版。内嵌自适应蒙版和依赖配置文件的外观无法还原。导入扩展 LUT 或蒙版会将项目升级为格式 2，需要兼容旧版时请先复制项目。

- **Photo Info** shows metering and other shooting details. Readable Sony, Nikon or Fujifilm camera AF records appear as a square, separate from detected eyes and subjects. Use `photo-info`, `preset learn`, `preset import`, `lut import` or `mask import` from the CLI. [Photo Info, presets and MCP examples](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/portable-looks.md)
- **拍摄信息**展示测光及其他拍摄参数。部分索尼、尼康和富士照片可显示相机记录的对焦点，方框与眼睛、主体检测标记分开。CLI 提供 `photo-info`、`preset learn`、`preset import`、`lut import` 和 `mask import`。[拍摄信息、预设及 MCP 示例](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/portable-looks.zh-CN.md)

- Mac now opens in the photo library. Browse imports, folders and photo types in the sidebar, check import progress and press ⇧⌘L to revisit imports. Double-click a photo or select it and click **Enter Darkroom**. Switch photos in the left filmstrip and open Agent from the right tool rail with a click or ⌘L.
- Mac 启动后进入图库，左栏可按导入状态、文件夹和照片类型浏览。导入时显示进度，按 ⇧⌘L 可查看已导入照片。双击照片或选中后点「进入暗房」开始编辑。左侧缩略图带可切图，右侧工具栏新增 Agent 按钮，也可按 ⌘L 打开。
- Choose **Import Photos…** or drop photos into the Mac library to group them by subject with on-device Apple Vision. Originals stay in place. Open a single photo to edit it first, then choose **Add to Library** to classify it. The packaged macOS CLI and MCP support the same labels through `ingest scan --classify` and `ingest_scan_and_group` with `classify: true`.
- 在 Mac 上点「导入照片…」或把照片拖入图库，弄影会记录原片位置，用 Apple Vision 在本机按题材自动分类。也可以先打开单张照片修图，稍后点「加入图库」再分类。macOS 发行包中的 CLI 和 MCP 可通过 `ingest scan --classify` 和 `ingest_scan_and_group` 的 `classify: true` 获取同样的题材标签。
- Use repeated `--file` flags with `lumasway ingest scan` or pass `selectedFiles` to MCP `ingest_scan_and_group` to restrict RAW and JPEG pairing to the selected files.
- `lumasway ingest scan` 支持重复指定 `--file`，MCP 的 `ingest_scan_and_group` 支持 `selectedFiles`，只在所选文件中配对 RAW 和 JPEG。

- Mac menus, editing and export use monochrome labels and SF Symbols. The active tool inverts with the appearance. Panel backgrounds, slider tracks and highlights use neutral tones. Image data, channel swatches and photo labels retain their colors.
- Mac 菜单、编辑和导出统一使用黑白文字与单色系统图标，选中工具随明暗外观反色显示。面板背景、滑轨和选中提示统一使用黑白灰，图像数据、通道色样和照片色标保留颜色。

- The Mac library provides access to a sample and recent projects. The inspector has a collapsible preview histogram, direct numeric entry, color wheels and searchable looks rendered on the photo. Pan, compare, preview past revisions and resolve proposals before export. Fractional strengths survive project reloads exactly. MCP export now accepts `colorSpace` for sRGB or Display P3. [Mac guide](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.md)
- Mac 新增最近项目、可折叠的预览直方图、精确输入、色轮数值控制和可搜索的实图预设。画布能定点缩放、平移、对比，历史版本可只读预览。导出前明确处理候选，部分强度的配方重开后保持原精度。MCP 导出支持用 `colorSpace` 指定 sRGB 或 Display P3。[Mac 操作指南](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/guides/mac-darkroom.zh-CN.md)

- On iPhone, tap a shortcut below the photo, or open the searchable tool grid while keeping the entire composition in view. Starred tools appear first. Export is in the bottom bar.
- iPhone 打开照片后，可从底部直选常用工具。展开工具网格时仍能看见整张照片，可按类别或名称查找。收藏的工具排在快捷栏前面，导出在底栏右侧。

- On iPhone, the white library opens directly to photos. Exposure, white balance and straightening have graduated scales, fine steps and haptic feedback. Requires iOS 27 or later. [iOS guide](https://github.com/zwh42/LumaSway/blob/v0.3.2/Apps/iOS/README.md)
- iPhone 白色首页直接显示照片。曝光、白平衡和水平校正提供带刻度的滑块、逐步微调和触感反馈。最低支持 iOS 27。[iOS 使用说明](https://github.com/zwh42/LumaSway/blob/v0.3.2/Apps/iOS/README.zh-CN.md)

- On Mac, open **Card & Folder Import** from the File menu to detect mounted SD cards (`DCIM`), pair RAW+JPEG shots, and group photos locally by shooting order and classical visual similarity (zero LLM) with instant slider regrouping, sharpness cover recommendations, collapsed stack strips, manual merge/split, Loupe filmstrip, synchronized 2× side-by-side compare, keyboard culling, collision-safe copy, and `.xmp` sidecars. Synced with `lumasway ingest scan|regroup|copy` and MCP tools `ingest_scan_and_group`, `ingest_regroup_catalog`, and `ingest_copy_batch`. [Design & Research](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/planning/batch-import-culling-design.md)
- Mac 端通过「文件」菜单打开「存储卡与文件夹导入」，可自动监听 SD 卡热插拔与 `DCIM` 目录、RAW+JPEG 自动配对、纯本地按拍摄顺序与多维经典视觉指纹毫秒级实时分组（连拍/包围曝光/相似场景/单张）、512px 清晰度封面推荐、堆叠折叠条、手动合并/拆分、大图与同组同步 2× 对比、纯键盘标旗评星、防覆盖只读拷贝与 `.xmp` 侧车导出；CLI (`lumasway ingest scan|regroup|copy`) 与 MCP 同源同步。[调研与设计](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/planning/batch-import-culling-design.zh-CN.md)

- Mac culling now centers the detected eye as you step through a burst and lets you pin a reference frame in group comparison. The workflow draws on Anicrop Studio and Sift. [Anicrop Studio](https://github.com/R4ksh4/AnicropStudio) · [Sift](https://github.com/kinyokun/sift)
- Mac 连拍选片新增逐帧眼部居中查焦和同组对比参考帧固定，交互参考 Anicrop Studio 与 Sift。 [Anicrop Studio](https://github.com/R4ksh4/AnicropStudio) · [Sift](https://github.com/kinyokun/sift)

- Culling shows local highlight and shadow readings and separate eye sharpness. Possible closed eyes in single-person bursts and local exposure warnings are available as review filters. macOS, CLI and MCP share cover ranking. [Research and thresholds](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/planning/batch-import-culling-design.md#objective-culling)
- 选片新增对焦区高光与暗部读数、独立眼部锐度，并支持筛选单人连拍疑似闭眼和曝光异常。macOS、CLI 与 MCP 共用推荐逻辑。 [调研与阈值](https://github.com/zwh42/LumaSway/blob/v0.3.2/docs/planning/batch-import-culling-design.zh-CN.md#objective-culling)
- The Mac home and workspace show task titles. In Card & Folder Import, open one photo to review its folder, toggle the filmstrip with `T`, and show favorites only with `⇧P`. [Flipic Lens](https://github.com/xmasdong/flipic)
- Mac 首页与工作台改用功能标题。「存储卡与文件夹导入」可从单张照片进入目录，`T` 切换缩略图带，`⇧P` 切换仅看保留。 [Flipic Lens](https://github.com/xmasdong/flipic)

- iPhone editors can star frequently used tools, inspect a look on their own photo at different strengths, and grade shadows, midtones and highlights in one revision. The expand button hides the controls for a closer look. [iOS guide](https://github.com/zwh42/LumaSway/blob/v0.3.2/Apps/iOS/README.md)
- iPhone 编辑器支持收藏工具、用当前照片预览风格并查看强度对应的配方。阴影、中间调和高光可用色轮一起调整，一次撤销。点展开箭头可收起工具查看照片。[iOS 使用说明](https://github.com/zwh42/LumaSway/blob/v0.3.2/Apps/iOS/README.zh-CN.md)

- On iPhone, swipe vertically on the photo to select a parameter and horizontally to adjust it. Save several adjustments as one revision, or scrub the strength of a look. Pinch and double-tap zoom around the chosen detail.
- 在 iPhone 的照片上纵滑选参数、横拖改值，多项调整可以一起保存和撤销。风格预览也支持横拖调强度，双指或双击可围绕所选细节放大。

## v0.2.3

### English

- Look for an ink-wash camera with a red shutter button in the Mac Dock and on the iPhone Home Screen. The README and support site source include the same artwork.
- This release includes macOS Apple Silicon downloads and the iOS icon in source. Editing, CLI and MCP behavior is unchanged.

### 简体中文

- Mac 程序坞和 iPhone 主屏幕上的弄影图标换成了水墨相机，米色纸面上点缀着一枚红色快门。项目主页和支持站点源码中的图标也已同步。
- 本次提供 Apple Silicon Mac 下载包，iOS 图标随源码提供。修图、CLI 和 MCP 功能保持不变。

## v0.2.2

### English

- The iOS camera inbox prepares portable projects for supported Sony ARW and JPEG originals while you select photos. The project card shows the camera thumbnail until the editor renders the full image. Original bytes and the initial recipe are preserved.
- Passive FTP tests on an iOS 26.5 simulator measured an 8.8–12.7× improvement from send to library entry for two pinned Sony ARW files. Confirming a prepared selection took about 1 ms. See [the timing and verification record](https://github.com/zwh42/LumaSway/blob/v0.2.2/docs/planning/ios-verification.md#sony-相机导入耗时--sony-camera-import-latency) for the benchmark scope and first editable frame timings.
- This GitHub release includes the iOS source update and macOS Apple Silicon downloads.

### 简体中文

- iOS 相机收件箱在选片时为支持的 Sony ARW 和 JPEG 准备可移植项目。项目卡片先显示相机缩略图，首次打开编辑器时再渲染完整图像。原片字节和初始配方保持一致。
- 在 iOS 26.5 模拟器上通过被动 FTP 发送两张固定 Sony ARW 样片，从发送到入库提速 8.8～12.7 倍。后台准备完毕后，确认入库约需 1 毫秒。测试范围与编辑首帧耗时见[验收记录](https://github.com/zwh42/LumaSway/blob/v0.2.2/docs/planning/ios-verification.md#sony-相机导入耗时--sony-camera-import-latency)。
- 此 GitHub 版本包含 iOS 源码更新和 Apple Silicon Mac 下载包。

## v0.2.1

This release includes the changes since v0.1.1 and fixes compilation of the rule-of-thirds crop guide on the macOS 15 build runner. / 本版包含 v0.1.1 以来的功能更新，并修复了三分法裁剪辅助线在 macOS 15 构建环境中的编译问题。

### English

- On Mac, open the bundled *After the rain* photo to try the workspace. Crop with a fixed or free aspect ratio, position a subject with composition guides, and rotate in 90° steps. Crop and rotation share one undo step. Choose System, Light or Dark appearance from the toolbar.
- Photo Info lets you choose which of 11 EXIF fields to write to JPEG, PNG, WebP and 16-bit TIFF. The selection travels with the project, including exports from the CLI and MCP. GPS and maker notes stay out of exports. AI requests omit the export EXIF fields.
- Agent Studio streams provider output below the prompt. Provider connections add proxy support, loopback OAuth callback handling and improved compatibility with reasoning models and Coding Plan endpoints.
- Use `lumasway analyze` to inspect tones, color and scopes, or `lumasway compare` to compare a grade with a reference photo and sample matching regions. The bilingual grading guide includes 16 examples and four runnable color chart exercises.
- The CLI can read original EXIF with `inspect --include-exif` and show model output with `ai plan --stream`. The final JSON proposal remains on stdout. MCP project inspection also accepts `includeExif`.
- The iOS `AppStore` configuration ships the on-device advisor and bilingual privacy resources. Development configurations retain external provider access.
- The source release includes the native iPhone editor with Photos, Files and local FTP import, versioned edits and export. The downloadable app and standalone CLI target Apple Silicon Macs running macOS 15 or later.

### 简体中文

- 在 Mac 上打开内置的《雨后街角》即可试用工作台。裁剪支持自由或固定比例、构图辅助线和 90° 旋转，一次撤销可还原整次取景。工具栏可选择跟随系统、浅色或深色外观。
- 在「照片信息」中选择要写入 JPEG、PNG、WebP 和 16 位 TIFF 的 EXIF 字段，共 11 项。设置随项目保存，CLI 和 MCP 导出也会沿用。GPS 和厂商私有标签不随导出复制，AI 请求会移除配方中的导出 EXIF 字段。
- Agent Studio 在输入框下方实时显示服务商输出。服务商连接支持代理，改进了本机 OAuth 浏览器回调、推理模型和 Coding Plan 端点兼容性。
- 用 `lumasway analyze` 查看影调、颜色和示波器，用 `lumasway compare` 对照参考图并比较对应样区。双语调色指南新增 16 个场景示例和四个可复现的色卡练习。
- CLI 可用 `inspect --include-exif` 读取原片 EXIF，用 `ai plan --stream` 查看模型实时输出，最终方案 JSON 仍从标准输出读取。MCP 项目检查支持 `includeExif`。
- iOS 的 `AppStore` 构建内置本机顾问和双语隐私资源，开发构建可使用外部服务商。
- 源码包含原生 iPhone 编辑器，支持从照片、文件和局域网 FTP 导入，保存编辑历史并导出。可下载安装的 App 和独立 CLI 适用于 macOS 15 及以上的 Apple Silicon Mac。

## v0.2.0

Source tag for the features listed in v0.2.1. The hosted macOS build stopped at the crop guide compilation step. / 此源码标签包含 v0.2.1 所列功能。macOS 托管构建在裁剪辅助线编译阶段停止。

## v0.1.1

- Imported raster images now use their embedded RGB or grayscale ICC profile. JPEG, PNG, WebP, and 16-bit TIFF exports embed the selected sRGB or Display P3 profile.
- A failed `.photoproj` manifest update can be retried with the same request ID. Repeating a committed request returns its original revision.

- 栅格图导入时使用嵌入的 RGB 或灰度 ICC。JPEG、PNG、WebP 和 16 位 TIFF 导出会嵌入所选的 sRGB 或 Display P3 配置文件。
- `.photoproj` 清单更新失败后，可用原请求 ID 重试。重复发送已提交的请求仍会返回其原始版本。
