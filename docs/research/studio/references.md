# 对照清单 · Product references

2026-12-26 UTC · [分析与取样](README.zh-CN.md) · [Study and sampling](README.md)

观察名单中 34 组面向使用者的产品或素材，Lightroom 三端合并计一组，Luminar 与 Neo 合并计一组。下表区分公开界面、项目说明、操作手册和个人反馈。仓库链接指向维护中的资料，包含尚未发布的演示。仅凭截图无法判断性能、触感、稳定性或无障碍表现。没有安装竞品、购买订阅或导入第三方样式。

The 34 entries group the three Lightroom editions together and count Luminar and Neo once. Public screens, manuals, project descriptions and customer accounts have different evidentiary weight. Repository demos can precede a release. Screenshots provide no evidence of speed, feel, reliability or accessibility. This review used public material only. No third-party looks, code or graphics ship with the changes.

## 开源与本地工具 · Open and local tools

| 对象与证据 · Product and evidence | 观察 · Observation | 对弄影的取舍 · Decision for LumaSway |
| --- | --- | --- |
| RapidRAW [图库](https://github.com/CyberTimon/RapidRAW/blob/assets/.github/assets/library_view.jpg) · [编辑](https://github.com/CyberTimon/RapidRAW/blob/assets/.github/assets/editor_view.jpg) | 密集网格把文件名贴在图边，进入编辑后保留缩略图带。Dense tiles keep names at the edge. A strip stays in view in the editor. | 保留完整画幅，文字下移，操作按需出现。Keep uncropped frames and put names below them. |
| [RapidRAW-Presets](https://github.com/CyberTimon/RapidRAW-Presets) | 预设素材目录，不能据此推断交互。A collection cannot establish editor behavior. | 不打包外部预设，保留本地导入与来源。Local import and provenance stay separate. |
| [RawTherapee 编辑器](https://rawpedia.pixls.us/editor/) | 快照、历史和编辑区并存。Snapshots and history coexist with live controls. | 把比较锚点和写入的版本分开。An A frame has no revision number. |
| Lightcraft [预设](https://github.com/storytold/lightcraft/blob/main/docs/images/presets-mixer.jpg) · [暗房](https://github.com/storytold/lightcraft/blob/main/docs/images/hero-tetons.jpg) | 预设清单与调整栏并排，窄屏下画布会受挤压。Side-by-side panels compete for width. | 复用同一列，保留列表选项。Swap tools in one column and keep a list option. |
| Lumen RAW [图库](https://github.com/hety0211/lumen-raw/blob/main/docs/screenshots/library-grid-en.png) · [预设](https://github.com/hety0211/lumen-raw/blob/main/docs/screenshots/presets-en.png) | 文件树、缩略图与选中信息分区，强度靠近风格。Library details follow the selection. Amount is next to the look. | 弄影把唯一一条强度滑杆放在应用旁，避免滚出视野。Keep one amount control beside Apply. |
| [OpenStill 操作说明](https://github.com/haon-v2/OpenStill#library-and-catalog) | 比较时保留基准，切换候选，同步缩放。Comparison holds a reference while paging through candidates. | 借用固定参照的动作，对同一张照片固定 A。Hold A for one composition. |
| Wenjun6326 [Studio 示例](https://github.com/Wenjun6326/ai-photography-post-processing/blob/main/docs/images/studio-overview.png) · [说明](https://github.com/Wenjun6326/ai-photography-post-processing) | 合成演示图带中央分界和两侧参数。Synthetic demo with a central wipe and two control banks. | 保留分界，测量归属标明当前侧。Keep the wipe and label the measured side. |
| RawLab [Mac 编辑器](https://github.com/dancancer/RawLab/blob/main/docs/images/readme/hero-mac-en.jpg) | 左侧两列缩图，右侧色阶图、滑杆与数值。Two thumbnail columns face a histogram and numerical controls. | 把两列用于同图风格，参数可直接输入。Use two columns for looks on the current frame. |
| Phos（原 RawForge）[对照](https://github.com/Zenodeng/Phos/blob/main/.github/readme/en-compare-sm.webp) · [调整](https://github.com/Zenodeng/Phos/blob/main/.github/readme/en-auto-sm.webp) | 两张照片分别标明角色，调整时保留底部胶片带。Labeled choices in Compare, filmstrip while editing. | 将角色和编号结合，原片与 A 分开。Display the role alongside the look code. |
| darktable 开发手册 [快照](https://docs.darktable.org/usermanual/development/en/module-reference/utility-modules/darkroom/snapshots/) · [示波器](https://docs.darktable.org/usermanual/development/en/module-reference/utility-modules/shared/scopes/) | 快照可做局部对照，直方图有不同显示方式。Wipes and scope modes support detailed inspection. | 当前只保留一个预览帧，通道共用核心读数。Retain one preview and reuse measured bins. |
| [ART 手册](https://artraweditor.github.io/Reference) | 多个局部工具使用一致的蒙版操作。The local tools share mask conventions. | 延用现有蒙版和参数，不按风格另建一套。Keep one mask workflow across looks. |

## 编辑与追色 · Editing and matching

| 对象与证据 · Product and evidence | 观察 · Observation | 对弄影的取舍 · Decision for LumaSway |
| --- | --- | --- |
| Lightroom [桌面](https://helpx.adobe.com/lightroom/desktop/edit-photos/presets.html) · [Classic](https://helpx.adobe.com/lightroom-classic/desktop/manage-catalogs-and-files/photos.html) · [移动](https://helpx.adobe.com/lightroom/mobile/search-and-filter-photos/filter-photos-and-videos.html) | 桌面有预设缩略图，Classic 用虚拟副本，移动端有图库筛选。Thumbnail presets, virtual copies and library filters address different tasks. | 风格预览与项目检索分开。Keep library search independent of look search. |
| [Adobe Camera Raw](https://helpx.adobe.com/camera-raw/desktop/using/make-color-tonal-adjustments-camera.html) | 调光时结合通道分布与溢出警告。Tonal adjustments use histograms and clipping indicators. | 只报已有的预览读数。Label near-black and near-white as display luma. |
| [Photoshop 历史快照](https://helpx.adobe.com/photoshop/desktop/get-started/set-up-toolbars-panels/create-work-snapshots.html) | 可为中间状态保留参照。Intermediate history states can be captured. | 固定 A 不写项目。Pinning never saves a project version. |
| Capture One [前后比较](https://support.captureone.com/hc/en-us/articles/360008828758-Comparing-images-with-the-Before-After-feature) · [分组选片](https://support.captureone.com/hc/en-us/articles/360002486418-Navigating-image-selections) | 分界看同图，成组选不同照片。Compare an edit with a wipe or inspect a set. | 同图固定和多图选片保持两个入口。Separate a pinned edit from multi-photo review. |
| Darkroom [编辑](https://darkroom.co/help/edit/edit-view) · [历史](https://darkroom.co/help/edit/history) | 编辑、原片快看和历史用于不同时间尺度。Temporary inspection and history serve different time scales. | 按住快看不会销毁 A。Peeking preserves A. |
| [Luminar Neo 预设](https://support.skylum.com/presets/browsing-and-applying-presets) | 分组、预览、应用。Collections, previews and application are distinct steps. | 类别和收藏交叉筛选。Intersect category and favorites. |
| [Nitro Photo 手册](https://www.gentlemencoders.com/nitro/user-manual/index.html) | 浏览、编辑和筛选共享照片上下文。Browse, edit and filter within one library context. | 从选片回到原有候选与文件名。Keep selection and filenames visible. |
| [Photomator](https://www.pixelmator.com/photomator/) | 照片图库和文件工作流并行。Photos and files are both entry paths. | 继续保留系统照片、文件与批量导入。Retain the native picker and file paths. |
| [Apple 照片](https://support.apple.com/guide/photos/editing-basics-pht304c2ace6/mac) | 查看原片与复原操作分开。Seeing the original and reverting are different actions. | 取消固定、放弃草稿、撤销分别命名。Separate Unpin, Discard and Undo. |
| [Snapseed 编辑堆栈](https://support.google.com/snapseed/answer/6155543/stacks) | 可回访工具，复用编辑。Tools can be revisited and edits reused. | 保留从风格进入配方的路径。Keep the recipe available at preview strength. |
| [Polarr](https://support.polarr.com/hc/en-us/articles/360043492891-Creating-and-saving-Polarr-filters) | 滤镜可保存复用。Saved filters support reuse. | 用收藏记录 ID，避免复制配方。Store IDs rather than recipe copies. |
| [醒图 · 中国区商店](https://apps.apple.com/cn/app/id1500526240?see-all=reviews) | 个别用户提出单排横滑不适合找大量素材。A customer flagged single-row navigation at scale. | 快速横滑与全库网格并存。Pair the fast strip with a full gallery. |
| [VSCO 整理预设](https://support.vsco.co/en/articles/12698510-how-to-organize-your-presets-tools-and-recipes) | 收藏、排序和隐藏各有用途。Favoriting, ordering and hiding are distinct tasks. | 保留稳定编号，本轮做收藏与检索。Keep codes stable while filtering. |
| [像素蛋糕 PixCake](https://www.pixcakeai.com/guide/64518) | 风格程度与组照同步分别操作。Amount and batch synchronization have different scopes. | 保留弄影自己的强度单位和逐张审阅。Keep the existing strength contract and frame review. |
| [Evoto 工作流模板](https://support.evoto.ai/workflow-templates/) | 模板能串起导入、筛选、编辑和交付。Templates span ingestion through delivery. | 优先确认实际交付的版本，不自动提交。Expose the saved revision before exporting. |

## 选片及看图 · Review and culling

| 对象与证据 · Product and evidence | 观察 · Observation | 对弄影的取舍 · Decision for LumaSway |
| --- | --- | --- |
| [Anicrop Studio](https://github.com/R4ksh4/AnicropStudio) | 针对焦点和眼部提供局部检视。Focus and eye detail support portrait review. | 保留需要时开启的对焦点辅助。Keep focus overlays optional. |
| sift [网格](https://github.com/kinyokun/sift/blob/main/docs/readme/v019/grid-zh.webp) · [说明](https://github.com/kinyokun/sift) | 常驻的是决定与筛选线索。Small marks expose decisions in the grid. | 未悬停只留文件名和已有判断，不改 RAW。Show marks at rest without writing to RAW. |
| Flipic Lens [实图](https://github.com/xmasdong/flipic/blob/main/docs/shots/inspect-suite-en.webp) · [键盘](https://github.com/xmasdong/flipic) | 大图占主位，可快速检查细节。An image-first viewer supports quick checks. | 标记手势与打开编辑分开。Keep mark targets out of the open gesture. |
| [digiKam 灯箱](https://docs.digikam.org/en/light_table/lighttable_overview.html) | 并排评估相似帧。Compare similar images together. | 延用独立多图灯箱。Retain the multi-photo light table. |
| [Photo Mechanic](https://docs.camerabits.com/support/solutions/articles/48001142232) | 在接触表或预览中切换标记。Tags work in contact sheets and previews. | 保留键盘与常显评分按钮选项。Keep shortcuts and an always-on control option. |
| [Narrative Select](https://narrative.so/select) | 组图与人物细节有独立入口。Groups and face checks serve different decisions. | 将推荐皇冠和用户红心分开。Separate a recommendation from a user pick. |
| [FastRawViewer 曝光](https://www.fastrawviewer.com/usermanual17/exposure) | RAW 与预览过曝含义不同。RAW clipping and display clipping have different meanings. | 标明亮度阈值与预览阶段。State the preview stage and luma thresholds. |
| [Aftershoot](https://aftershoot.com/blog/how-to-cull-photos-quickly-with-aftershoot/) | 初筛后还需人工复核。Automation still leaves a review step. | 保留逐组核对与删除确认。Require explicit confirmation for removal. |

## 其余技术参照 · Engineering context

下面 13 项用于核对边界，未计入 34 组。链接仅指向公开说明。没有执行上游脚本或接入第三方服务。These 13 references informed scope only and are excluded from the 34. No third-party skill or service was run.

- **编辑入口与协议 · Hosts**　[craft-libs](https://github.com/storytold/craft-libs) · [OpenStill-MCP](https://github.com/haon-v2/OpenStill-MCP) · [darktable-mcp](https://github.com/w1ne/darktable-mcp) · [lightroom-mcp](https://github.com/varunkumar/lightroom-mcp) · [CLI-Anything](https://github.com/HKUDS/CLI-Anything)。把查看状态留在客户端，写入继续走原有配方。Keep display state local and commit through the existing recipe.
- **摄影工作流 · Photo workflows**　[Adobe 批量编辑](https://github.com/adobe/skills/blob/main/plugins/creative-cloud/adobe-for-creativity/skills/adobe-batch-edit-photos/SKILL.md) · [lightroom-style](https://github.com/Wyyyyuu/lightroom-style) · [photo-editing-craft](https://github.com/aipiratesMunich/photo-editing-craft) · [photo-skills](https://github.com/konanok/photo-skills)。沿用手动确认，不把本地偏好传给模型。Local preferences stay out of requests.
- **成像 · Imaging**　[LUT-Estimator](https://github.com/kinn00kinn/LUT-Estimator) · [hdrplus-python](https://github.com/amonod/hdrplus-python) · [imageproc](https://github.com/image-rs/imageproc) · [Hugin](https://hugin.sourceforge.io/docs/manual/Hugin_Preview_tab.html)。当前目标是读懂既有渲染，未改变 LUT、HDR 或投影算法。LUT, HDR and projection math are unchanged.
