# 弄影工作台验收 · Studio workspace checks

2026-12-26 UTC · [研究](../research/studio/README.zh-CN.md) · [Study](../research/studio/README.md) · [Mac 操作](../guides/mac-darkroom.zh-CN.md) · [Mac guide](../guides/mac-darkroom.md) · [iPhone](../../Apps/iOS/README.md)

![弄影图标 · LumaSway](../guides/assets/studio/icon-128.png)

<a id="glass-camera"></a>

## 2026-12-31 · 玻璃相机 / Glass camera

- macOS 26.7.3 arm64，Xcode 27.3。以[两份透明母图](../../assets/brand/camera/README.md)为输入，运行 `swift scripts/render_app_icon.swift` 和 `swift scripts/render_app_icon.swift --check`，七项资源逐字节一致。用 `iconutil -c iconset` 回读 Mac 十档，在黑白背景检查机身和镜头。1024、128 像素档分别与品牌图和本文图标一致。The 16 px version retains the dark body and central lens. The dial loses detail at that size.
- iPhone 默认、深色与灰阶着色模板均为 1024 × 1024 不透明 PNG，支持页图标为 64 × 64。The launcher and site artwork have no CLI or MCP equivalent. The editor, image pipeline and project format are unchanged.
- `xcodebuild build` 编译 Debug，安装到 iPhone 18 Pro 模拟器（iOS 27.2）。两张壁纸下检查默认图标，另从主屏幕切换深色、透明和色调。[主屏幕截屏裁片](../../assets/brand/camera/HomeScreen.png)按这四种外观排列。The glass edge follows the system mask. Clear and Tinted mute lens color while retaining the outline. No physical iPhone was used.
- `./scripts/build_macos_app.sh` 构建本地 0.9.0 (1)，完整替换安装，`codesign --verify --deep --strict /Applications/LumaSway.app` 通过。用 `open /Applications/LumaSway.app` 启动并核对进程。The installed ICNS matched the repository file byte for byte. A build-local Cargo wrapper resolved libgit2’s missing llhttp 9.4 dependency against the installed 9.5 library. No system libraries changed.

## 旧版图标 / Earlier artwork

2026-12-27 · [暮蓝反转片验收](../../assets/brand/slide/README.zh-CN.md) · [Blue-hour slide checks](../../assets/brand/slide/README.md)

## 范围与输入 · Scope and inputs

- **本机构建 / Local builds**　macOS 26.7.3 arm64，Xcode 27.3，Rust 1.100.1。沿用 macOS 15 与 iOS 27 目标。iPhone 18 Pro 和 iPhone 17e 使用 iOS 27.2 模拟器。本节记录发布前的本地测试。These checks preceded distribution and used simulators only.
- **样片 / Inputs**　[《雨后街角》](ios-prototype/README.md)与从同一 JPEG 渲染的铂金黑白版，隔离的 Mac 图库使用 12 个调色版本。另测试 [RAW 样片清单](../../fixtures/raw-corpus.json)中 11 张经 SHA-256 校验的 RAW 和一张中英文长文件名 JPEG。手机用 12 个按小时排序的项目、11 个候选和另一组两个名称相近的旧项目。Both Apple hosts use the same sample. Two simulator libraries cover ordered shortlist and name-collision cases. No personal photos were used.
- **图标 / Identity**　用 `swift scripts/render_app_icon.swift` 生成 macOS 的 10 档 ICNS、品牌 PNG、iPhone 1024 × 1024 不透明主图、深色版、系统着色用灰阶版与网页 64 × 64 图标。用 `iconutil` 回读，1024 档和品牌图逐字节一致。The support site was built in draft mode. The local smoke test returned HTTP 200 for all seven pages and resources including the favicon.
- **入口 / Entry points**　比较图钉、图库筛选和收藏、评分按钮显示、滑轨精调、直方图取样与导出选择属于 Apple 界面状态。Mac 的批量标记撤销通过原有图库标记存储恢复，不改变修图历史。CLI 与 MCP 仍使用 `preset`、`preview`、`inspect` 和 `export` 等现有能力。没有添加新配方字段、渲染顺序、权限、服务商、AI 操作或编码器。Pins and search are transient UI. Device preferences stay out of portable projects. The CLI can render two previews and report the same bins. Interactive wipes and access to Photos require the GUI. The additive Rust and C range query below serves the Mac grid only. It retains the decoder identifiers and the original image pipeline.
- **资源 / Resources**　`scripts/render_studio_sample.sh` 用本地 CLI 分别生成原片和 `platinum-print` 100% 的长边 960 px 预览。iPhone、Mac 脚本和 Mac 商店工程都引用同一对文件。The sample is a display-only pair. Opening the editable Mac demo creates a separate temporary project.

## 复查步骤 · Reproduction

| 入口 / Surface | 操作与期望 / Action and expected result |
| --- | --- |
| Mac 图库 / Library | 拖动首页分界线。导入文件夹，按 P 和 4。核对悬停、常显开关、当前图和文件名下状态。Drag the sample seam, import a folder, pick and rate, then compare hover with always-visible controls. |
| Mac 暗房 / Darkroom | 按 ⌘3 搜 A01，点图钉后试 L03。检查编号、放大对齐、图钉和撤销互不代替。修改构图后 A 清除。Check A01 and L03 on the same frame. Compare A01 at two strengths. Restore A as a preview, or commit B. Pinning never creates a revision. |
| Mac 导出 / Export | ⌘E 核对已存版和方案。按 Z 或点细节看 3×，拖动同步平移。构图不同时两边单独平移。选择已存版、回头改选、取消，检查图钉和方案仍在。Apply once and check that the review appears inside the sheet. Cancel the destination and check that the applied revision stays in history. |
| iPhone 项目 / Projects | 12 个项目中，给 2 至 12 加入候选。两个范围都能找到 12。用 `capri 001` 搜索两个同前缀项目，核对删除提示并取消。Review includes the complete library while the home filter is active. Confirm the exact target and cancel deletion. |
| iPhone 编辑 / Editor | 试 A01，固定 A，打开风格库搜 B01，切换收藏，选择 B，取消固定，取消预览。历史应停在版本 0。Test search, favorite filtering and A/B on a staged look, then cancel both. Check for a single original revision. |
| 两端测量 / Measurements | 核对 32 档、Y/R/G/B、两端边界与百分比。鼠标悬停或手指拖动读数来自当前预览。Verify the channel and bin shares. The near-black and near-white percentages use Y < 2% and Y > 97% in the display preview. |
| iPhone 导出 / Export | 旋转 90° 后并排显示已存的 1120 × 1400 和草稿的 1400 × 1120。轻点任一张图进入只读大图。双击放大到两倍，同构图的风格切换保留位置，切换至旋转前的构图恢复全图。导出已存版再关闭，检查草稿仍在。再次选择应用，复核尺寸和文件体积。Check both orientations and switch between previews at 2×. Opening and closing the preview leaves revision 0 unchanged. Test saved-only export and application separately. Size in bytes is reported for a rendered file. |

## 成片与操作 · Captured views

| Mac | iPhone |
| --- | --- |
| 首页 [中文](../guides/assets/studio/welcome-zh-Hans.jpg) · [English](../guides/assets/studio/welcome-en-US.jpg) | 首页 [中文](../guides/assets/studio/phone-start-zh-CN.jpg) · [English](../guides/assets/studio/phone-start-en.jpg) · [风格库](../guides/assets/studio/phone-gallery-zh-CN.jpg) · [Gallery](../guides/assets/studio/phone-gallery-en.jpg) |
| 批量选片 [中文](../guides/assets/studio/batch-zh-Hans.jpg) · [English](../guides/assets/studio/batch-en-US.jpg) | [横屏直方图 · Histogram](../guides/assets/studio/phone-histogram-zh.jpg) · [横屏风格 · Looks](../guides/assets/studio/phone-looks-en.jpg) |
| 风格 A / B [中文](../guides/assets/studio/presets-zh-Hans.png) · [English](../guides/assets/studio/presets-en-US.png) | [同款两档强度 · Strengths](../guides/assets/studio/phone-compare-zh.jpg) · [风格对比](../guides/assets/studio/phone-looks-zh-CN.jpg) |

- Mac 导出前选版本 [中文](../guides/assets/studio/export-zh-Hans.jpg) · [English](../guides/assets/studio/export-en-US.jpg)
- Mac 联动放大 [同一扇窗](../guides/assets/studio/detail-zh-Hans.jpg) · [Shared pan](../guides/assets/studio/detail-en-US.jpg)
- Mac 已存版 [改选入口](../guides/assets/studio/saved-zh-Hans.jpg) · [Change Version](../guides/assets/studio/saved-en-US.jpg)
- Mac 导出后[核对版本、像素和文件大小](../guides/assets/studio/receipt-zh-Hans.jpg) · [Risk check before applying +3 EV](../guides/assets/studio/risk-en-US.jpg)
- iPhone 导出前选版本 [中文](../guides/assets/studio/phone-version-zh-CN.jpg) · [English](../guides/assets/studio/phone-version-en.jpg)
- 放大核对 [切换构图](../guides/assets/studio/phone-zoom-zh-CN.jpg) · [Compare color at the same zoom](../guides/assets/studio/phone-zoom-en.jpg)
- iPhone [直接选择去向](../guides/assets/studio/phone-export-zh-CN.jpg) · [查看实际大小](../guides/assets/studio/phone-size-zh-CN.jpg) · [Saved file](../guides/assets/studio/phone-receipt-en.jpg) · [System share sheet](../guides/assets/studio/phone-share-en.jpg)
- RAW [打开时显示缩略图来源](../guides/assets/studio/phone-opening-en.jpg) · [内嵌预览与文件大小](../guides/assets/studio/phone-embedded-zh-CN.jpg) · [Saved preview with a draft excluded](../guides/assets/studio/phone-embedded-en.jpg)
- iPhone 17e 最大字号 [原片不可解码时的提示](../guides/assets/studio/phone-decoder-zh-CN.jpg) · [内嵌 JPEG、限制与体积](../guides/assets/studio/phone-embedded-large-zh-CN.jpg)
- iPhone [增强对比度](../guides/assets/studio/phone-contrast-zh-CN.jpg) · [横屏放大核对](../guides/assets/studio/phone-wide-zoom-zh.jpg)
- 最大字号 [风格对比](../guides/assets/studio/phone-accessible-look-zh-CN.jpg) · [Choosing a revision](../guides/assets/studio/phone-accessible-version-en.jpg) · [大图切换](../guides/assets/studio/phone-accessible-zoom-zh-CN.jpg) · [Inspect versions](../guides/assets/studio/phone-accessible-zoom-en.jpg)

常规字号调至最大一档时，[中文](../guides/assets/studio/phone-large-zh-CN.jpg)和[英文](../guides/assets/studio/phone-large-en.jpg)都能看到缩写后的「文件」按钮。The label shortens only when the full wording does not fit.

导出时保留草稿，最大字号的[中文界面](../guides/assets/studio/phone-accessible-saved-zh-CN.jpg)与[英文界面](../guides/assets/studio/phone-accessible-saved-en.jpg)都要看得清文件将使用的版本。At the largest Dynamic Type size, the saved version, output dimensions, preview color space, size check and change of revision all fit above the destination buttons.

横屏[比较 L03 和原片](../guides/assets/studio/phone-wide-version-en.jpg)，选择已存版，核对[文件与保存操作](../guides/assets/studio/phone-wide-actions-en.jpg)。再选草稿，[PNG 设置保留](../guides/assets/studio/phone-retained-en.jpg)。In the landscape export test the selected format survives a change of revision. Starting a new export uses the usual defaults.

Mac 画面来自真实 SwiftUI 视图与本地内核，隔离图库、隐藏外接卷。复看中英两版 1440 × 900 和小窗口 880 × 632。iPhone 画面来自模拟器的 UI 测试。文档中的部分图像已缩小或转成 JPEG。Screens were captured from native builds. The Mac fixture used the SwiftUI views, a separate home and a local sample library. These captures do not show personal data.

[本机教程方案 / Local tutorial](../guides/assets/studio/phone-tutorial-en.jpg) · 预览本机方案时让「应用方案」成为唯一的主操作。允许外部服务但还未连接时，设置入口收进同一排工具中的齿轮。未连接账号也可看步骤、存为风格或应用。When a connection is available but has not been set up, reviewing a tutorial keeps settings in the toolbar. The local preview can be applied without a provider.

## 独立评审与第二轮 · Independent review and second pass

第一版完成构建、安装和启动检查后，由未参与实现的独立评审查看两端截图、操作和代码。结论是交片风险仍然太高。下表列出据此重做的部分。A fresh reviewer inspected the first installed draft, screenshots and source without contributing to the implementation. The reviewer was an independent agent. Photographer usability testing is still needed.

| 影响 / Priority | 发现与改动 / Finding and resolution |
| --- | --- |
| P0 · 丢失草稿 | iPhone 从草稿返回、切换模式时可应用、放弃或继续编辑。已存历史在处理草稿前只读。手调接力取消后仍能找回待确认方案。A pending proposal retains its normal review. The visible manual edit takes precedence. |
| P0 · 导错版本 | 旧摘要虽然显示正确的已存尺寸，用户仍可能导出错误构图。改成两张预览和各自的像素尺寸，可放大切换核对同一区域。仅用已存版时，底部持续显示不含草稿。A saved-only export leaves the draft in place. The alternative commits first, then reopens export. |
| P1 · 比较后难以选回 A | 风格编号和强度随 A、B 显示。恢复前核对项目、原片、版本、构图和风格。Mac 恢复勾选项，手机复原同一风格和强度，仍需应用。Other pins are visual only. Holding the photograph reveals the original. An unpinned split aligns the original tones to the current crop. |
| P1 · 数据读错 | 直方图标出 sRGB 预览来源。双图读取右侧，软打样前测量，单色通道也按 Y 算近黑近白。曲线输入分布单列。A pure-red fixture distinguishes luma from channel extremes. The readings cannot establish sensor clipping. |
| P1 · 误判包围曝光 | 同图多种亮度会被推断成一组。仅相机元数据能触发包围曝光标签，其他显示亮度差异，均无最佳帧皇冠。相机标记分支用合成元数据验证。The 12 JPEG variants produced a 97% match and 14% luma spread. No real AEB sequence was verified. |
| P1 · 批量误标 | 在网格提示张数，分别保留各张的星级与标记。⌘Z 可撤销最后一批，后写入和同路径换片均有保护。Failed writes, stale deletions and mixed ratings were tested. References created by a first mark remain in the library. |
| P2 · 画布空间与识读 | 网格诊断、大图直方图和 F 对焦标记分开控制。补齐点颜色空槽、当前通道和色轮名称。手机普通调节移除嵌套滚动，横屏左右分栏，直方图有紧凑版。The gallery fits portrait images and uses its own thumbnail size. Phone controls keep the image visible during adjustment. |
| 识别度 / Identity | 工作台初版采用朱红折带 S。后续按用户选择，改用带哑光短标的暮蓝反转片。The [slide](../../assets/brand/slide/README.md) succeeds the folded S. Its coral accent stays outside the grading controls. |

## 改动位置 · Change map

- [共享模型](../../Apps/Apple/Shared/Models)、[视图](../../Apps/Apple/Shared/Views) 与 [导出校验](../../Apps/Apple/Shared/Bridge/StoreExport.swift) · `LookBrowser`, `PhotoFrame`, `EditorModels`, `ComparisonPin`, `PreviewHistogram`, `StudioSample`, `PhotoSkillPicker`, `PointColorPanel`, `ProposalReview`.
- [Mac](../../Apps/Mac/Sources/LumaSwayCore) · [编辑菜单](../../Apps/Mac/Sources/LumaSwayApp/LumaSwayApp.swift)、 `State` 下的编辑器、图库、标记与分组，`Views` 下的首页、选片、画布、预设、控制面板、快捷键、[导出放大](../../Apps/Mac/Sources/LumaSwayCore/Views/ExportProof.swift)与辅助功能。See [Mac tests](../../Apps/Mac/Tests/LumaSwayCoreTests) for selection, persistence, geometry and precision controls.
- [iPhone](../../Apps/iOS/Sources) · `LumaSwayApp`, `ProjectLibrary`, `EditorModel`, `EditorView`, `EditorSheets`, `LooksPanel`, `LooksBrowser`, `PhotoCanvas`, `PhotoGlass`, `PortableProject`, `ParameterSlider`, `ChatPanel`, `Toolbox`, `ToolPanels`, `StudioControls`, `CameraImportSheet`, `CaptureInfoButton`. [Hosted tests](../../Apps/iOS/Tests) · [UI tests](../../Apps/iOS/UITests/EditorUITests.swift)
- [选片](../../crates/lumasway-imaging/src/ingest.rs) · [C 头文件](../../crates/lumasway-ffi/include/lumasway_ffi.h)、[C 适配](../../crates/lumasway-ffi/src/ingest.rs)与[接口测试](../../crates/lumasway-ffi/src/tests.rs)、[Mac 读取](../../Apps/Mac/Sources/LumaSwayCore/Bridge/MacAppleImageDecoder.swift)、[缩略图验证](../../Apps/Mac/Tests/LumaSwayCoreTests/ThumbnailCacheTests.swift)、[中英文架构](../architecture/architecture.zh-CN.md)与[目标记录](platform-verification.md)。
- 资源与构建 / Packaging · [图标源](../../scripts/render_app_icon.swift), [样片源](../../scripts/render_studio_sample.sh), [Apple 资源](../../Apps/Apple/Resources), [iOS 工程](../../Apps/iOS/project.yml), [Mac 商店工程](../../distribution/mac-app-store/project.yml), [本机打包](../../scripts/build_macos_app.sh), [商店截图脚本](../../scripts/capture_mac_store.sh), AppIcon, favicon, brand PNG. 说明同步至双语 README、暗房指南、iPhone 设计与验收、[DESIGN.md](../../DESIGN.md)、[服务商指南](../guides/ai-providers-and-subscriptions.zh-CN.md)和[研究目录](../research/studio/README.md)。

## 本轮实测 · Recorded checks

**环境说明 / Build environment.** Homebrew 的 Cargo 启动时缺少 `libllhttp.9.4.dylib`。本机已安装的 9.5 与 libgit2 引用的版本不一致。仅在本轮临时路径编译 llhttp 9.4.4，用 Cargo 启动脚本限定动态库搜索路径。跨目标使用本机 Rust 标准库源码和临时 `-Zbuild-std=std,panic_abort`，Android 和 Windows 目标用 Clang、对应 AR 和仅编译标志。未改系统库、仓库依赖或用户全局环境。The temporary build shim supplied a missing host dependency to Cargo. Neither the shim nor llhttp is bundled in the app.

| 分类 / Class | 输入、操作和结果 / Inputs, operation and outcome |
| --- | --- |
| Rust | `cargo test --locked --workspace` · 285 通过，两项忽略。设置 `LUMASWAY_RAW_CORPUS` 为校验过的样片目录后执行 `cargo test --locked -p lumasway-imaging -- --ignored` · 另两项通过。Local-only FFI suite passed all 9 tests. `cargo clippy --locked --workspace --all-targets -- -D warnings` passed. Cargo warns about future compatibility of `block 0.1.6`. |
| 分层与跨目标 / Cross-checks | `cargo check --locked --target <target> -p lumasway-app -p lumasway-ffi -p lumasway-cli` 通过 `aarch64-linux-android` 与 `x86_64-pc-windows-gnu`。Compilation checks only. No native Windows or Android build, link or runtime claim. |
| Mac 原生 / Native | `swift test --package-path Apps/Mac --no-parallel` · XCTest 9 通过。Swift Testing 报告 193 项，其中 192 项执行通过，1 项可选本机钥匙串持久化跳过。Use `LUMASWAY_CULL_PORTRAITS`, `LUMASWAY_CULL_CLI`, `LUMASWAY_RAW_CORPUS` and `LUMASWAY_REFERENCE_STUB` for the fixture run. The reference endpoint was the loopback stub. |
| Mac 交付 / Delivery | 真实 SwiftUI 中英文窗口中用 AppKit 按 Z、拖动左图、点击右图。调整 0.15 EV、暗部 +12、高光 −24、自然饱和度 +15 到版本 4。固定 A01 后试 L03，只导出已存版。选址后的同一保存方法与安装包内 CLI 的 JPEG 92、原尺寸、sRGB 输出逐字节一致，711,300 字节，SHA-256 为 `d70a22a4cb875c5377d2e2d3acf6c5e3add7578cf36e70803c308fae67c93e97`。+3 EV 的确认对话框出现在导出窗口上方，确认前仍是版本 4。The isolated harness supplied a temporary destination directly. It did not automate the system save dialog or click Show in Finder. |
| 版本冲突 / Concurrent changes | Mac 在临时文件渲染前后各检查一次项目、原片、版本和配方。两会话实测中途提交后旧文件内容不变，渲染前的冲突不进入编码。窗口命令在导出面板打开时拒绝新方案。iPhone 同样在发布前检查版本，失配时保留旋转草稿。A reused file must pass the same checks. This is a native handoff safeguard. CLI and MCP continue to render committed project data. |
| Mac 菜单 / Keyboard | 从 12 张隔离样片里取前三张，星级从 4、0、0 改为 3、3、3。在系统搜索框键入 A01 后使用原生撤销，清空文字，三张仍为三星。回到图库用 ⌘Z 恢复 4、0、0 和爱心。暗房撤销 0.15 EV 后可重做。The isolated AppKit harness exercised a real field editor and menu, Chinese keyboard events and English menu dispatch. |
| Mac 商店配置 / Store configuration | 本机 `build` 模式编译成功，但校验拒绝 `get-task-allow`，未剥离的二进制也含 `ring_core_` 标识。复现[既有记录](mac-store-verification.md)。改用 `xcodebuild archive`，手动临时签名，`CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO`，本地号 910033。六轮归档均通过原有 `distribution/mac-app-store/verify.py` 和资源逐字节比较。纯本机配置通过 XCTest 9 项，Swift Testing 187 项中 186 项通过，1 项可选钥匙串测试跳过。The sandboxed arm64 archive passed the original verifier. This local archive has no distribution signature and was never submitted. |
| Mac 本机安装 / Installation | 在仓库根目录运行 `./scripts/build_macos_app.sh`。正常退出旧版后用完整应用包替换 `/Applications/LumaSway.app`，`codesign --verify --deep --strict /Applications/LumaSway.app` 通过。`open /Applications/LumaSway.app` 启动成功，核对运行路径、图标与可执行文件。The installed bundle was locally signed. NSWorkspace resolved the new icon. The bundled CLI reported version 0.6.0 and reproduced the mixed RAW scan and the Files JPEG. |
| iPhone 商店配置 / Store variants | 在 17e 隔离模拟器用 `ENABLE_TESTABILITY=YES` 测试 `AppStore` 与 `AppStoreBYOK`。两组各五项通过。两者均测试风格浏览与收藏、固定 A、连续输入编号、旋转草稿下的已存构图，以及本机方案的手调接力。另验证纯本机版没有外部连接入口和传输能力，支持 BYOK 的版本在商店地区未知时隐藏服务并忽略已保存配置。The built Info.plist and both localized strings include the Face ID purpose only for the BYOK edition of these two configurations. Both configurations used simulator test builds. No credential, live model request, store submission or production entitlement was needed. |
| 设置与同意 / Settings and consent | 中英文检查搜索、设备码取消、OpenRouter 授权码表单取消、Coding Plan 与普通 API 的区分、服务受限地区、账号未配置时的参考图入口和照片授权。专用模拟器用随机测试值检查保存、重启、读取和移除，确认页面取消后未发送。超时与重试用 Debug 内置响应。All 14 additional UI checks passed. The sign-in forms were cancelled before verification. No external authorization or live inference was exercised. |
| iPhone 设备构建 / Device build | `xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -configuration AppStoreBYOK -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`，并在 `AppStore` 配置复测。两包均为 arm64，最低 27.0，SDK 27.3，沿用工程内 0.1.5 (23)。两张 768 × 960 样片逐字节相同，无测试用原图。`assetutil --info` 读回三套不透明的 1024 × 1024 资源，默认、深色为 RGB，可着色版为灰阶。Both unsigned builds contain the three expected icon variants. Neither build was installed on an iPhone or uploaded. The submitted archive was untouched. |
| iPhone 交互 / UI | iPhone 18 Pro 上 17 项主流程和额外 20 项回归均通过。覆盖收藏、对比、强度恢复、草稿、版本、直方图、曲线、缩放、裁切、横屏、手调接力、连续调节与本机教程。The saved-only choice, commit and reopen, and format retention were exercised. Two more runs covered granting and revoking add-only Photos access on the simulator. |
| 界面覆盖 / UI coverage | 按 `EditorUITests.swift` 的方法名去重，检查分批运行的 XCTest 日志。两款机型、三种构建配置和多轮修改合计 87 项，按各自最后一次运行统计均通过。下方四个相机传输用例另计。These passes span different builds, fixtures and configurations. They do not constitute one run of the entire suite on a single binary. |
| 风格检索 / Look search | 横屏测试的两次失败录像中，输入 `L03` 后只剩 `L`。让搜索栏保留正在输入的文字，在最后一次输入后等 90 毫秒再筛选和滚动，清空立即生效。17e 和 18 Pro 连续清空并输入 `L03`、`B01`、`A01` 两轮，逐次核对搜索词和风格。Two separate tests exercise rapid code changes and reopening the gallery with `l03 platinum` still selected as the search term. The landscape test passed again in 39.5 seconds. |
| 导入与重试 / Imports | iPhone 18 Pro 的「我的 iPhone」中同选《雨后街角》、无效 JPEG 和索尼 α7C II 的 ARW。显示 3 张中导入 2 张并指出文件名。用有效 JPEG 替换专用测试目录里的坏文件，重试只导入 1 张，留在项目库。选取前先等系统「浏览」标签出现。The first run stayed in the system Recents tab. The test now waits for the Files tabs and confirms the destination folder. Both valid source files remained byte-identical. |
| 相册与删除 / Photos and deletion | 用 `SetFile` 把演示照片副本的创建和修改时间设为 2027-03-21，再用 `xcrun simctl addmedia` 放入隔离模拟器。只改修改时间时系统选片器按创建日显示，无法匹配测试样片。单选后调曝光、应用和核对文件体积通过，多选后留在项目库通过。取消删除保留版本 1，确认删除并重启后原有项目仍可用。Both native Photos picker workflows used a controlled JPEG. Deletion tests used generated projects only. |
| RAW 预览与取消 / Opening | 14 MP 索尼项目出现缩略图，测试点击取消时已进入编辑器。改用 24 MP 佳能 CR3 与 40 MP 富士 RAF，打开已存项目时核对来源、取消、重开和 RAW 标识，原片与清单不变。深色样片下原有底部来源提示难辨，已移到进度旁，佳能样片复测通过。The smaller file finished opening before the simulated tap. The two larger samples completed the cancellation and retry workflow without slowing down decoding for the test. |
| 尼康项目 / Nikon projects | 同一份 Z f NEF 的已编辑预览为 1600 × 1067，版本 1。先取消，再确认创建完整 RAW 项目，版本 0。重新打开预览项目仍显示内嵌预览与版本 1。从「文件」恢复同一原片的 6048 × 4032 RAW 副本，显示版本 1。测试前后两份项目均相同。A first setup used the wrong fixture directory name for the older card. The rerun used the documented name. Both fixtures were created on iOS 27.2. This checks project isolation, not backward compatibility with an older OS. |
| 内嵌预览 / Embedded JPEG | 尼康内嵌项目旋转草稿后选择已存版本 1。核对横向成片与「不含草稿」，放大至 2× 后重新选择版本，退出时预览项目保持不变。In portrait the image uses the space normally reserved for format settings. The thumbnail remains available in landscape and at accessibility sizes. |
| 不兼容原片模拟 / Synthetic failure | 在专用模拟器复制项目清单与历史，将解码器保留为 `apple-raw`。测试输入为 128 字节 RAF 头与完整《雨后街角》JPEG，偏移与长度写在 84、88 字节，SHA-256 为 `0d55765541741f8b14157eededae03f7e12888f0910208df078d4e60793de940`。没有感光数据。先关闭中文提示回图库，再选择新建内嵌预览，确认只允许 sRGB JPEG，1120 × 1400，702,040 字节。原项目逐文件比对相同。Used `TEST_RUNNER_IOS_QA_INCOMPATIBLE_RAW_PROJECT` and `TEST_RUNNER_IOS_QA_INCOMPATIBLE_HAS_PREVIEW=1`. Scoped the retry to the alert after the system exposed two matching elements. This exercises a decoder failure on iOS 27.2. No older OS was used. |
| 从「文件」恢复 / Recovery from Files | 同一模拟输入做成可携带副本，17e 以英文常规字号及最大字号打开，确认已恢复后关闭创建预览提示，再从最近项目重开。原片、清单、历史三份文件在原目录、外部副本与恢复项目中逐字节一致。恢复时自动建立空的 `assets/luts` 和 `assets/masks`，逐目录比对会报告这两项。The first screen of the alert now explains what happens to the original. At the largest English text size, scroll for the rest of the explanation. The Chinese recovery test scrolls down to the original after creating a preview in the single-column layout. |
| 大项目恢复 / Large restore | 用刚导入的 4608 × 3072 索尼 ARW 项目副本，按 `EditorPerformanceTests` 的方式构造 6,500 次修订，曝光轮流取 ±0.5 EV。17e 从「文件」打开，中途取消后重试。项目数在取消后不变，再次打开能看到版本 6500，加载更早记录可见版本 6453。All 6,503 input files matched by SHA-256 before and after. The RAW file was real. The edit history was synthetic. |
| 文件 / Files | 在 iPhone 17e 的「我的 iPhone」新建两个空文件夹。实存 JPEG 与 CLI 按原尺寸、sRGB、画质 92 生成的文件均为 703,895 字节，SHA-256 为 `4162d4205c22d17d46fb073e878b23cf86385506fa7d58743bd6e6d1470ee01a`。重启后再次比对。保存版本 1 的项目副本，重开编辑至版本 2，外部副本的原片和清单逐字节不变。The initial test read too early after picker dismissal. Waiting for complete file contents fixed the timing issue. The picker must show the new folder title before tapping Save. As the test directory filled up, a new folder fell below the rows exposed by Files. The test now scrolls the grid before checking its title. Both tests passed together in repeated runs using fresh folders. The last run used the direct Files action without a size check and the CLI inside the installed Mac app. |
| 文件大小与去向 / Destinations | 直接保存至「文件」后检查文件名。连续两次取消，未误报存储成功。查看大小后由应用重新使用同一份成片，改选 PNG 时丢弃旧结果。手动移除测试会话的临时成片后发现 URL 缓存仍有文件大小，现改为重新读取文件属性，重建与并发变更测试均通过。打开系统分享预览，核对 JPEG 缩略图，未选择接收方。The share preview displayed 704 KB for the 703,895-byte JPEG. Nothing was sent. The document picker and Photos permissions were exercised only in isolated simulators. |
| 可复现资源 / Reproduction | 在空输出目录重跑图标和样片脚本，三个 iPhone PNG、Mac ICNS、品牌图、favicon、两张 768 × 960 样片均与工作区逐字节相同。The unmasked phone masters contain no alpha. The desktop master was read back through `iconutil`. |
| 调研 / Study | 两份只读的本地分页样本经 `review_counts.py` 重计，与 `counts.json` 逐字节相同。手工复核 55 条检索、6 条撤销对比、90 条输出命中，以及 100 条交互和 129 条性能相关的关键词上下文。Public review excerpts and identifiers are excluded from the repository. Topic sets overlap. The script counts each unordered pair once per review. A separate set-intersection pass reproduced all 21 pairs by app, region and rating. |
| iPhone 内核与本机替身 / Hosted | iOS 27.2 模拟器，`-only-testing:LumaSwayTests -skip-testing:LumaSwayTests/EditorPerformanceTests`。115 项中 108 项通过，7 项因真实模型、地区、公共服务或外部 Wi-Fi 设备条件跳过。校验 11 张 RAW、8 项 CLI 导出摘要、JPEG 和 ARW 可用控件、超时及重试。The provider, including retry, was a loopback stub. Two optional Apple Photos permission flows used the isolated simulator library. |
| iPhone 版面 / Adaptation | 在 17e 上复核 12 个历史项目和 11 个候选。横竖图长标题、菜单和删除确认在普通双栏和最大字号单栏均通过。最大字号的中英文 Agent 调整、相机与导入、风格库、比较强度、草稿选择和重复取消文件选择器通过。Two runs under host contention timed out at launch or render. Isolated reruns passed. Tests check filter height, the full width of the strength track and tile bounds as well as the action targets. |
| 辅助功能 / Accessibility | 分别用中英文检查项目、相机、调节、风格带、风格库、本机方案、导出版本、放大核对与导出设置。在 17e 同一构建、两种语言共 18 屏上，XCTest 在普通对比度下报告 65 次动态字号提示和 29 次对比度提示，增强对比度下分别为 65 和 14 次。包含重复控件和系统控件。可读名称、文字裁切、点击区域和特征四项均无报告，新增断言防止这四类问题被忽略。单独将字号调至最大，检查强度操作区四个按钮以及放大核对切换按钮，点击区域均至少 44 × 44 pt，且不重叠。Dynamic Type and contrast warnings remain. VoiceOver on a physical device is untested. |
| 原生、CLI 与 MCP / Parity | `python3 scripts/verify_proposal_review.py` 的 20 个离线用例通过。裁切、曲线、LUT 与负曝光组合一致。`python3 scripts/verify_style_review.py` 验证风格对照、回放、无效输入与原片保护。The same street photo and eight generated color ramps went through the native library, CLI and MCP. Neither test scores aesthetic quality. |
| 相机模拟传输 / Camera loopback | iPhone 17e 隔离模拟器，`TEST_RUNNER_CAMERA_IMPORT_UI=1` 和 `TEST_RUNNER_CAMERA_IMPORT_ARW_PATH` 指向已校验的索尼 ARW，同级为佳能 CR3。另用 JPEG 和损坏样片。`CameraTransferUITests` 中后台后重试、停止后重试未完成项、导入选中项并重开、记住连接设置后再清除共四项通过。The simulator used a loopback listener. No physical camera, Wi-Fi transfer or external sender was tested. |
| iPhone 性能 / Timings | `EditorPerformanceTests` 在 18 Pro 模拟器两轮各 17 项通过。启用 `TEST_RUNNER_IOS_QA_RAW_IMPORT_BENCHMARK=1` 和 `TEST_RUNNER_IOS_QA_SCRUB_PHASES=1`。下表分列六轮风格切换测量。Two runs included the whole suite. The other four measured a subset. |

### 复测说明 · Interpreting the simulator runs

- 在专用模拟器上将 `TEST_RUNNER_IOS_ACCESSIBILITY_AUDIT=1` 传给 xcodebuild，分别运行 `EditorUITests/testChinesePrimaryScreensAccessibilityAudit` 与 `testEnglishPrimaryScreensAccessibilityAudit`。每次保留画面和逐项报告。同一标签在多屏出现会重复计数。用 `xcrun simctl ui "$UDID" increase_contrast enabled` 复跑。The opt-in audit records every warning, including system controls. It does not turn an audit with findings into an accessibility certification.
- 另以 `xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large` 和 `TEST_RUNNER_IOS_ACCESSIBILITY_WORKFLOW=1` 运行中英文字号用例，完成后恢复模拟器原设置。Review screenshots as well as the reported frames. A button may be hittable even if part of it sits behind the bottom panel.
- 横屏测试 `testLandscapeVersionChoiceKeepsFileSettingsThroughApply` 在 iPhone 17e 和 18 Pro 单独运行约 39–43 秒。两次混跑时分别用时 937 秒和 938 秒，XCTest 多次等待动画完成通知，每次约 60 秒。等待时对进程的一次采样显示主线程停在系统事件循环。所有这些运行的版本、尺寸与 PNG 设置断言均通过。The same test on 18 Pro took 42.3 seconds with the updated direct destinations. Two long runs included repeated waits for an animation notification. The sample is insufficient to attribute the waits to the editor or the test runner. These are automation timings, not measured touch latency on a device.

- 在 17e、18 Pro 上分别测试常规的最大字号和辅助功能的最大字号。最初「查看文件大小」能点但只露半个按钮，英文 Share 和两种语言的「存储到文件」也分别出现换行。改用自适应标题，确认两个去向按钮等高、完整可点、无交叠，并核对可读名称、版本选择与查看大小操作的上下边界。Testing two sizes caught different failures. At the last standard size the file label wrapped. At the accessibility maximum, the export summary was partially hidden.
- 模拟器授权添加照片和拒绝两种情况下均检查导出。授权、分享预览与实际文件写入使用不同用例。The same control can be counted on several screens. Increased Contrast still flagged system Close and Done buttons, three look codes in both languages, and two Chinese labels in the local proposal. The library contents changed as new files were added. Warning counts across runs are not directly comparable.

## 同一份 RAW 的交付复核 · One RAW through four export paths

[小屏的文件设置](../guides/assets/studio/phone-limits-en.jpg) · [iPhone 预览与实际体积](../guides/assets/studio/phone-raw-p3-en.jpg) · [Mac 导出完成](../guides/assets/studio/raw-p3-mac-zh-Hans.jpg)

- **输入**　[样片清单](../../fixtures/raw-corpus.json)的 `canon-r6m2-craw`，SHA-256 `409eb724212abde94e18fbd3170abf3264951fab13384c36cbf6fb4f22ea4201`。使用同一个 6000 × 4000、`apple-raw`、版本 0 项目的副本。原片和清单前后相同。
- **操作**　格式 JPEG，长边 1600 px，画质 92，标准校验。iPhone 先核对 sRGB 文件体积，再换 Display P3，确认旧值消失。重新查看大小后从系统「文件」选择器存储，读回 ICC 描述、像素尺寸与字节数。Mac 使用隔离的原生窗口、实际导出面板与选址后的保存方法。命令行为 `lumasway export --project "$project" --out "$new_file" --format jpeg --quality 92 --max-edge 1600 --color-space display-p3 --verification standard --json`。另用 MCP `export_image`，参数名为 `maxEdge`、`colorSpace`。
- **结果**　四条路径得到 1600 × 1067 的 Display P3 JPEG。Mac 界面、安装包内 CLI 和 MCP 均为 553,976 字节，SHA-256 `32dbeca46f4dfdc9be13bd2225f2b852b608ab8f51d07cc1b5a85d9f18f6db28`。18 Pro 模拟器连续两次、17e 模拟器一次，三份文件均为 553,489 字节，SHA-256 `8c825978f149561879087a691173c0c29c463b6c76d16117274d1152a25cfcc8`。
- **差异定位**　把同一个 [ApplePhotoSource.swift](../../Apps/Apple/Shared/Bridge/ApplePhotoSource.swift) 分别编译给 macOS 26.7.3 和 iOS 27.2 模拟器，调用 `configuredRaw` 与 `LinearRenderJob.render`。两端的 CIRAWFilter 解码器版本均为 8。对比进入 Rust 前两组线性 Rec.2020 RGBA32F 的 7,200 万个 RGB 分量，平均绝对差为 0.000072。固定同一 Mac 的 Rust 库，用 `lumasway_session_open_with_linear_frame` 分别读入两组像素，再以 `lumasway_session_export_checked` 重新导出，分别逐字节复现两端文件。
- **范围**　The four exports used the same revision and settings. Replaying the two system-rendered frames through one host exporter reproduced the two files exactly. ImageMagick reported a normalized mean absolute error of 0.001624 and a peak difference of 11/255 for the final JPEGs. The difference was already present before the editing engine. This finding covers one RAW on this Mac and two simulator models. It does not establish device parity.

## 从选片到暗房 · From grid to editor

将 11 张 RAW 和 1 张 JPEG 拖入隔离的 Mac 图库。计时从接收文件夹到 12 个可见条目的 560 像素缓存全部命中，每 50 毫秒检查一次。两次结果为 **895 毫秒、844 毫秒**。这是应用内缓存就绪时间，文件系统缓存和主机负载未固定。第二次进入佳能 CR3 的暗房，确认 `apple-raw` 为 6000 × 4000。调整到版本 4，固定 A01，改试 L03，再恢复 A01，版本仍为 4。The grid tracks display readiness at the requested size. The editor reopened the original file through the platform RAW decoder. Switching between staged looks left the project revision intact.

| 长边 / Long edge | 五张候选串行耗时 / Embedded, ms | 同进程 ImageIO 对照 / Control, ms | RGB 每通道平均绝对差 / Mean absolute error, 0–255 |
| ---: | ---: | ---: | ---: |
| 160 | 350.6 / 125.1 | 259.7 / 121.6 | 0–3.446 |
| 560 | 271.6 / 226.1 | 603.4 / 288.5 | 0–1.392 |
| 1120 | 202.9 / 159.9 | 237.0 / 208.8 | 0 |

- 每列斜杠分隔两轮。每轮按 560、160、1120 顺序执行。每种尺寸先用 `embeddedGridThumbnail` 读取佳能 CR3、尼康 NEF 两种压缩、奥林巴斯 ORF 和富士 RAF，再用 ImageIO 对原文件请求相同长边的内嵌缩略图。15 组尺寸全部相同。转换到同一 8 位 sRGB 位图后逐通道比较。160 档直接读取没有耗时优势。Small previews can differ due to sampling. Timings are sequential, order-dependent observations on this host. They cannot predict a speedup on a different catalog.
- 新接口 `lumasway_ingest_embedded_jpeg_range` 只返回调用方内存中的字节区间。Mac 从文件头最多读 8 MiB，检查 JPEG、尺寸、方向和宽高比。缺失或不符则沿用系统读取。超出网格尺寸或要求完整解码时绕过这条路径。[测试](../../Apps/Mac/Tests/LumaSwayCoreTests/ThumbnailCacheTests.swift)覆盖错扩展名、损坏文件、过小预览和方向冲突。This is a platform thumbnail adapter. No new recipe operation, command, or MCP tool is required.
- 对同一文件夹执行 `lumasway ingest scan --source "$FOLDER" --json` 与 MCP 的 `ingest_scan_and_group`。改动前后及重新构建后均返回 12 张、11 组，除 `elapsedMs` 外逐字段相同。Both routes retain the shared JPEG marker parser and grouping behavior.

## Mac 滚过风格后再调强度 · Mac strength changes with pending thumbnails

独立评审指出，风格强度改变时主线程还会计算候选并记录步骤。为定位延迟，用优化编译的 `LumaSwayCore` 和发布版 Rust 静态库测了两段时间。第一段是主线程调用 `updateTurnStrength` 至返回。第二段从同一起点到 `CanvasFrameStore` 收到对应配方的新帧，包含第一段时间。另用[工作流测试](../../Apps/Mac/Tests/LumaSwayCoreTests/StudioWorkflowTests.swift)的 `cancellingGalleryRequestsKeepsThePinnedLookAndLastStrength` 检验最终状态，不以墙钟时间决定测试成败。

- **输入与步骤**　SwiftPM Release 加 `-Xswiftc -enable-testing`，隔离目录。打开佳能 CR3，确认 `apple-raw`、6000 × 4000、版本 0。开直方图，固定 A01，选 L03。每批依次设置 18、29、43、61、87、72、55、37%，每次等待相同配方的新帧。每批结束等精细渲染。先做十批对照，再做十批压力测试。压力组在每批开始时，对目录中接下来八个风格并发调用 `presetThumbnail`，2 毫秒后全部取消，随即开始调节。
- **比较口径**　每格是三轮独立进程的 p95 毫秒数。每轮 80 次调整，按耗时升序取第 76 项。每次核对直方图宽度、A 的图像身份与 B 的强度。最后恢复 A01 并核对版本仍为 0。压力测试直接调用模型，故意让多个请求重叠。正常图库在滚动停止 60 毫秒后逐张请求，没有模拟实际手势频率。每轮主机负载、文件缓存和调度情况不同。

| 测量 · p95 ms | 调整前 / Before | 调整后 / After |
| --- | ---: | ---: |
| 无缩略图请求，画布收到帧 / Control, model frame | 8.94 · 9.13 · 9.82 | 8.33 · 8.93 · 12.96 |
| 取消队列，主线程调用 / Cancellation, synchronous call | 0.53 · 0.63 · 0.57 | 0.52 · 0.72 · 0.75 |
| 取消队列，画布收到帧 / Cancellation, model frame | 35.50 · 51.04 · 54.35 | 13.08 · 16.42 · 19.45 |

画布等待缩略图的时间值得优先处理。原先脱离调用方的任务取消后可能仍在出图。现在每个编辑器单独排队，在计算配方和出图前各检查一次取消。已经进入同步渲染的单张仍会完成。更改不触及像素算法或历史。没有证据表明主线程保存步骤是这次延迟的主要原因。

This stress probe exercised a 24 MP camera original with the histogram on and A pinned. Eight concurrent gallery requests per batch were cancelled before a sequence of strength changes. The normal grid requests visible tiles serially. Each number covers 80 adjustments in one fresh process. The synchronous return times remained low. A per-editor actor now skips cancelled work before planning and rendering each thumbnail. This probe ends at the matching model frame. It excludes display presentation, GUI drag latency and the 110 ms delay before the final high-resolution request. It does not certify the hardware target in the project plan.

## iPhone 退出风格库后调曝光 · iPhone exposure after browsing looks

[回归用例](../../Apps/iOS/Tests/EditorPerformanceTests.swift)使用佳能 6000 × 4000 RAW、直方图与固定 A。每批发起 8 张风格缩略图，2 毫秒后取消请求，连续调整曝光 8 次，结束后等待精细预览。共 10 批。核对每次结果的请求标识、直方图与参照图身份，最后核对项目版本。Each measurement ends at the model frame. It excludes display synchronization, gesture latency and screen refresh.

| 轮次 / Run | 首次 p95 · 10 | 连续调整 p50 · 80 | 连续调整 p95 · 80 | 松手后 p95 · 10 |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 19.46 | 4.22 | 17.35 | 64.95 |
| 2 | 278.41 | 64.89 | 142.53 | 311.51 |
| 3 | 224.30 | 86.58 | 154.60 | 306.76 |
| 4 | 231.61 | 67.91 | 168.50 | 284.53 |
| 5 | 89.55 | 6.23 | 25.96 | 242.76 |
| 6 | 22.63 | 4.39 | 18.15 | 58.42 |

单位为毫秒。80 个样本包含 10 次首帧。10 个样本的 p95 取该轮最大值。第 2 至 4 轮与其他高负载任务同时进行，实测抖动明显。测试断言的是结果可用和状态正确，手机真机的热状态、流畅度和功耗仍待验证。All times are milliseconds. Simulator load varied sharply. No physical-device latency or frame-rate claim is made.
