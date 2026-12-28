# macOS 工作台验收 · Workspace verification

[2026-12-26 · 图标、工作台与风格对照 / Studio and comparison checks](studio-workspace-verification.md)

<a id="mac-style-checks"></a>

## 2026-12-28 · 快速收藏 / Quick Collection

[0.9.0 回归](quick-album-verification.md) · 本机安装版，中文界面，使用《雨后街角》。从侧栏选择样片所在文件夹，按 Q 后收藏数量从 0 变为 1。筛选快速收藏，仅显示该样片。再按 Q 计数回到 0，出现空相册指引。返回所有照片，图库总数与爱心计数均未改变。The sidebar exposed the album menu and Q help. This check covered the installed Chinese library and its empty state. English, appearance switching and all HSL controls were outside this smoke test.

## 界面复核步骤 / Mac UI checklist

[全局规范](../../DESIGN.md#mac-color) · [Mac 设计规则](macos-studio-plan.zh-CN.md#mac-ui-rules) · [Mac design rules](macos-studio-plan.md#mac-ui-rules)

以下是复测方法。每轮单独记录实测范围、系统、窗口尺寸、样片和未测项。/ Record the actual coverage, OS, window size, sample and remaining gaps separately for each run.

| 检查 / Check | 通过条件 / Expected result |
| --- | --- |
| 使用《雨后街角》切换明暗、中英文和 ⌘1 / ⌘2。检查普通、悬停、禁用和选中项。 / Switch appearances, languages and modes. | 同一参数的图标、名称与数值可辨，选中和已改动可分别判断。背景和反馈不染色。 / Keep symbols consistent, states distinct and surfaces neutral. |
| 按 ⌘4 切换 HSL 橙色与绿色，移开指针。 / Switch between orange and green in HSL and move the pointer away. | 描边保持黑白。通道切换不改照片或版本，滑轨和背景不带同色光晕。 / The ring stays neutral. No glow, image change or revision is introduced. |
| 修改曝光、切换模式再复原。 / Change exposure, switch modes and reset. | 当前预览直方图随预览更新，原片诊断保持原始来源。复原值和单位可读。 / The histogram tracks the preview while original diagnosis stays tied to the input. |
| 若新增与图像数据关联的彩色图层，换图、改配方并测试无数据情况。 / For new data-driven layers, switch photos, edit the recipe and test unavailable data. | 明确来源，旧数据不残留，缺数据时隐藏或退回灰阶。隐藏图层仍能辨认选中项。 / Verify provenance, invalidation, neutral fallback and independent selection. |

[Mac 商店版签名、导出和重启验收 / Mac App Store sandbox verification](mac-store-verification.md)

<a id="mask-refresh"></a>

## 2026-12-19 · 调节时的蒙版预览 / Mask refresh while adjusting

macOS 26.7.3 arm64，Xcode 27.3，内置《雨后街角》。修改 `LocalAdjustmentLayer.swift`、`LocalLayersPanel.swift` 和 `LocalLayerTests.swift`。与 [iOS](ios-verification.md) 共用蒙版预览输入，图层曝光、冷暖、饱和度和不透明度变化不再触发选区重绘。Mask geometry, combination, project, layer selection and upstream image adjustments still invalidate the preview. The iOS mask area reserves 145 pt while loading.

运行 `swift test --package-path Apps/Mac -c release --filter 'maskPreview|localLayer|sceneMask|slider|monochromeSelection|studioSymbols|previewStatisticsAndProposal|convertedPresets|tutorialPreview|referenceMatchPreviews'`，14 项通过。The composite mask pixels matched the full recipe byte for byte. Mac Apply and Save Preset already depend on the selected operations, independently of frame delivery. 本轮为模型测试和代码检查，未逐窗口复测明暗外观与拖动。CLI/MCP 无界面刷新状态，配方及输出契约未变。

<a id="iphone-glm-live"></a>

## 2026-12-18 · 光晕与柔光 / Halation and bloom

[真机实网证据 / iPhone live run](ios-verification.md#iphone-glm-live). `crates/lumasway-ai/src/lib.rs` 使用控件目录中的中英文说明区分光晕和柔光，避免在显式 ID 列表中重复强调单个效果。`edit_scope.rs` 区分高光柔光与全局高光。共同提示词和限制适用于 Mac、iPhone 和 CLI，未修改渲染或界面布局。On macOS 26.7.3 with Xcode 27.3, `cargo test --workspace --locked` passed 239 tests with 2 ignored. The earlier Swift regression run passed 161 Swift Testing tests and 8 XCTest cases, with 1 skipped. Rebuilt the final Rust changes with `./scripts/build_macos_app.sh`. 正常退出原版，整体替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict`，用 `open` 重新启动并核实进程和内置 CLI 0.3.2。No additional live calls from Mac or UI layout checks for this change.

<a id="agent-control-coverage"></a>

## 2026-12-17 · Agent 全目录验证 / Agent control catalog

[跨端输入、实网和替身记录 / Cross-platform results](ios-verification.md#agent-control-coverage) · [使用示例](../guides/ai-providers-and-subscriptions.zh-CN.md) · [Examples](../guides/ai-providers-and-subscriptions.md)

- **Mac** — macOS 26.7.3, Xcode 27.3. Updated `AgentConnections.swift`, `AgentConnectionOptions.swift`, `EditorModels.swift` and `AgentConnectionTests.swift` for typed values and reset operations. 用 `swift test --package-path Apps/Mac` 验证 161 项 Swift Testing 通过，9 项 XCTest 中 1 项条件跳过，零失败。用临时测试回放智谱街景配方，验证粘贴解析、RustSession 和 PNG 一致性。本轮未对 Mac 窗口做逐控件点击或多尺寸截图验收。
- **CLI / MCP** — `cargo test --workspace --locked` passed 238 tests, 2 ignored. Used the same JPEG and Sony RAW with `recipe validate`, `recipe apply --dry-run`, `preview`, `recipe apply`, `export` and MCP `validate_plan`, `apply_plan` (dry run), `preview_plan`, `undo_project`, `redo_project`. 同一配方预览和导出的 PNG 字节一致，预览不新增版本，撤销及重做恢复对应配方，原片哈希不变。MCP writes previews only to new files outside the project. Tests in `e2e_cli_and_mcp.rs` cover the preview tool.

- **本机更新 / Installed app** — `./scripts/build_macos_app.sh` built 0.3.2 (1). 正常退出旧版，完整替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict /Applications/LumaSway.app`，用 `open /Applications/LumaSway.app` 启动并确认进程。All 202 control IDs from the installed CLI matched the live test inventory. Ran `python3 scripts/verify_provider_catalog.py`, `python3 scripts/verify_repo.py` and `git diff --check`.

## 2026-12-17 · 画面取样、修复与批量导出 / Studio tools

[操作与请求示例](../guides/studio-probes.zh-CN.md) · [Guide and examples](../guides/studio-probes.md) · macOS 26.7.3 arm64, Rust 1.100.1, iOS 27.2 Simulator. RawLab 15f9e4bf 为设计参考。未引入上游实现或素材。 / Design reference only, recorded in ThirdParty/UPSTREAM.lock.json and THIRD_PARTY_NOTICES.

- **范围 / Files**　共享实现位于 contract 和 imaging 的 film、repair，color 的 spaces，store 的 probe、delivery、snapshot、series。CLI main、MCP、FFI 与两份 C 头同步。Mac 增加 CanvasProbe、PixelInspection、RevisionSnapshot、StudioReferenceView 和 BatchExportSheet，调整历史、组照、画布、检查器和 EDRInspection。iOS 在 EditorModel、ParameterSlider 复用同一配方。测试入口为 e2e_cli_and_mcp、StudioProbeTests、EDRInspectionTests、EditorTests。
- **自动化 / Automated**　`LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked --workspace -- --include-ignored --test-threads=1` 通过 236 项，含 Metal 对照、11 份 RAW 的元数据与对焦检查、CLI 与 MCP 取样、命名、冲突、模拟发布中断、同名保护和仅重试失败。另通过 `cargo clippy --locked --workspace --all-targets -- -D warnings`、`python3 scripts/verify_repo.py`、`git diff --check`。Cargo 另有 block 0.1.6 的未来兼容提示。
- **Mac**　`swift test --package-path Apps/Mac` 通过 160 项。StudioProbeTests 使用《雨后街角》核对 Swift 桥接与 CLI 的读数及 HSL 操作，叠加柔光、光晕、黑白混合、修复后冻结版本。恢复初版、重放和撤销均通过，长边 512 PNG 与单张 CLI 输出字节一致。另验证裁切、相框、镜头、四向旋转的坐标往返和边界分块。EDRInspectionTests 核对同版本 SDR 与半浮点 EDR 的尺寸、位深、峰值及临时文件清理。
- **iOS 模拟器 / Simulator**　`xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -destination 'platform=iOS Simulator,id=F95C4E87-3B11-41DC-9456-EDFFC2AC4369' -parallel-testing-enabled NO -only-testing:LumaSwayTests/EditorTests/testFilmControlsRoundTripThroughDraft LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools" CODE_SIGN_IDENTITY=- test` 通过。使用工作区已有的 build-std 工具链，检查 11 个胶片与 18 个修复控件和六项草稿值。未测真机。
- **入口差异 / Boundaries**　固定标记、屏幕对照、100% 查看和手势只在 Mac 操作，机器端用 probe、compare、snapshot、recipe、export、batch-export 和对应 MCP 工具。100% 对整帧渲染结果分块显示，未验证超大照片内存上限。iOS 未增加上述画布手势、快照和导出队列。HDR 增益图仍使用原有单张导出，未做实屏亮度测量。DCP、镜头数据库、传感器去马赛克与专用捕获锐化不在本次验证范围。
- **Mac 界面实测 / Live UI**　1220 × 770，浅色中文，使用菜单「打开示例照片」创建的临时《雨后街角》项目。在暖墙与天空固定两点，墙面向下拖 45 pt。仅新增 r1，红、橙、黄饱和度分别 −6、−23、−1。墙面 L*/C* 从 73.1/50.2 到 72.4/38.9，天空维持 77.1/9.4，与包内 CLI 对同一版本的读数一致。100% 查看为 1120 × 1400。命名 r0「原片 · 暖墙」后 CLI snapshot list 可见。另实测修复、清除与白平衡吸管，后者在同一坐标与 CLI 同为冷暖 −5、色调 −15。未覆盖深色、英文及所有尺寸。
- **导出 / Export**　Mac 批量导出 r1，全尺寸 sRGB JPEG，质量 92，与同项目 `lumasway export --format jpeg --quality 92` 字节相同。使用包内 CLI 运行双语指南中的脚本，a 为示例 JPEG，b 为 `target/ios-raw-corpus/arw-sony-a7c2-aps-c.arw`，识别为 linearRaw / apple-raw。b 在 r1 设置 film.mono 40、orange −12、bloom 20、halation 15 和 repair.1.sourceX 0.7、opacity 1。长边 1600 的单图和批量 PNG 的 SHA-256 均为 `ae739a80137c9003720340b30e52b21fd82cb3bc81cc8288de88c701b1e9a1d6`。原片哈希不变。这是单份 RAW 的渲染验证。

## 2026-12-12 · 多选、选片图标和菜单快捷键 / Multiple selection and keyboard commands

[图库和暗房快捷键](../guides/mac-darkroom.zh-CN.md) · [Keyboard shortcuts](../guides/mac-darkroom.md)

- **界面 / UI**　在下节的 macOS 26.7.3 arm64、Swift 6.4.2 和 19 张隔离图库样片上测试。中文深色 1220 × 770，合成键鼠事件，检查原生菜单与辅助功能树。图标和底板缩小约 16%，点按范围保持不变。用同一张 Sony ARW 的 2.2 倍大图连续截取画面，点亮红心的红色区域宽度先增至 35 像素再回到 29 像素，标记删除时由 28 增至 37 再回到 31 像素，最终显示带小钟的实心垃圾桶。勾选、红心、待删除和金色星级可分辨。系统「减弱动态效果」启用时禁用位移动画，该系统偏好未在实机切换。 / The grid and loupe retain their hit areas. Frame samples confirmed motion and settling of both red symbols. Reduce Motion is handled in code.
- **选择 / Selection**　冷启动即按 ⌘A 与 Ctrl+A 均选中 19 张，JPEG 分类只选中 6 张。先点第 1 张、Shift 点第 4 张、⌘ 点第 2 张，得到 3 张。在这 3 张上验证 P、X、U、数字和右方括号，点击选区内的垃圾桶可统一标记。另验 ⇧→、⌘D、⇧⌘A、⌘I、⇧3、⇧P、⇧X、⌃⌘S、⌘F、空格、E、Z、Esc。搜索输入时键入 X 或 0、全选文字和退格均未触发照片操作。隐藏侧栏后直接 ⌘F 能展开并聚焦搜索。 / Selection is limited to the visible results. A range minus one photo produced a three-photo batch. Text editing remained local to search. Esc restored the sidebar and filter in four zoomed previews.
- **导入和暗房 / Import and darkroom**　通过「存储卡与文件夹导入」打开 18 份本机副本，G 分组，⌘A、Ctrl+A、⌘D、⌘I、⇧→、P、X、U、4、E、Esc，核对菜单切换、所选数量和保留／跳过状态。另在独立测试应用打开《雨后街角》副本，核对暗房菜单、G、Z、R、⌘[ 和 ⌘]、⇧⌘R 及 ⇧⌘E，取消导出。中文输入法下输入文字及 ⌘] 未改变版本。 / Imported from a test folder and exercised the shortcuts for preselection, zoom, crop, rotation, reset and export. The original demo hash was unchanged. No physical card or file deletion was exercised.
- **范围与回归 / Scope and regression**　修改 Apps/Mac 的图库、预筛与批量标记状态、图标、菜单、快捷键及焦点处理，新增 LibrarySelectionTests、LibraryMarkActionTests、StudioShortcutTests，扩充 BatchIngestTests 和 LibraryZoomWheelTests，同步双语使用说明、设计和更新记录。沿用下节的环境变量和命令，Debug、Release 均通过 111 项 Swift Testing 和 9 项 XCTest，包含预筛与 CLI 的样片核对。 / Both configurations passed 120 tests each. Selection state, menu commands and icon motion are Mac UI features. The CLI and MCP still take explicit scope and decisions as below. No recipe, rendering or permanent deletion semantics changed.
- **评分持久化与同图核对 / Saved decisions**　复测时发现冷启动后第一次按数字键可能未写入评分，已让图库直接处理数字键，与菜单共用标记逻辑。无需展开菜单，连续 Shift+1、Shift+2、Shift+3 后三张的保存值分别为 1、2、3，活动照片移至第 4 张。再次选中前三张并统一评为四星，在搜索框输入 0 不影响星级。用下节同一批输入和命令，将这三张的爱心和四星决定传给 CLI 与 MCP，双方均只引用三张、复制零份。19 个输入的 SHA-256 与测试前一致。 / Verified the saved file after rating and advancing, then matched three four-star picks across both automation paths. All 19 input hashes matched.
- **打包和安装 / Installation**　从根目录运行 `./scripts/build_macos_app.sh`。用同版可执行文件和独立用户目录在中文深色、英文浅色各冷启动一次，不打开菜单直接多选并按 2、3、4，每次都核对三张的持久化值。另在 880 × 620 英文浅色窗口检查 19 张全选计数和底栏。正常退出、整包替换，运行 `codesign --verify --deep --strict /Applications/LumaSway.app`、`diff -qr build/LumaSway.app /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app`，核对「选片」菜单和常驻「待删除 0」。 / The installed app matched the signed build and launched. Cold starts in both appearances saved all three ratings without first opening a menu.

## 2026-12-12 · 各分类选片与预览测量 / Review across collections

[选片操作](../guides/mac-darkroom.zh-CN.md#review) · [Review controls](../guides/mac-darkroom.md#review)

- **输入与环境 / Inputs**　macOS 26.7.3 arm64、Swift 6.4.2。独立包标识和用户目录，1220 × 770 中文深色、880 × 618 英文浅色。用一张 Sony α7C II ARW、五份《雨后街角》JPEG、六份方向测试 HEIC、六份 astronaut.png 和另一个只建关联项目的 JPEG。19 份临时文件的 SHA-256 均未改变。 / Tested native windows with an isolated library, 18 imports and one linked project. All input hashes matched.
- **界面 / Controls**　用合成鼠标、按键和辅助功能事件验证缩放、点击垃圾桶和爱心、评星和清零。RAW 显示焦点 (50%, 50%)，未记录焦点的 JPEG 不显示相机方框。勾选后网格和大图显示预览 RGB 直方图，按 F 可临时隐藏焦点。题材与类型筛选保留，首次给未导入项目评星只加入该照片。在「待删除」打开暗房、返回并取消最后一个标记，左栏仍显示 0。 / Verified scaled targets, review scope, one-photo registration and editing from the deletion queue. Picks and ratings survived relaunch.
- **返回 / Esc**　RAW 筛选中交替从「选片」和「查看大图」进入，放大至 2.20×、隐藏左栏后按 Esc，连续四次都回到同一分类的网格并显示左栏。另在「存储卡与文件夹导入」用本机文件夹预筛，核对大图、分组及双图对比的直方图，从大图和对比按 Esc 返回分组及来源栏。 / Four keyboard checks restored the filtered grid and sidebar. Preselection returned to the group grid with its source sidebar. No physical card swap or actual Trash operation was tested.
- **回归 / Regression**　设置 `LUMASWAY_CULL_PORTRAITS="$PWD/target/cull-verification/portraits"`、`LUMASWAY_CULL_CLI="$PWD/target/release/lumasway"` 及 `LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus"`，运行 `swift test --package-path Apps/Mac` 及其 `-c release` 版本，分别通过 98 项 Swift Testing 和 8 项 XCTest。包含五颗星布局边界、替换同名文件、RAW 配对方向冲突、混合配对与独立文件、离线清理及便携项目换卡模拟。 / Both builds passed 106 tests each, including simulated file replacement, independent namesakes, orientation and portable copy checks. Visual RAW coverage was limited to the Sony file.
- **改动 / Changes**　`Apps/Mac` 的应用菜单、双语文案、`EditorViewModel`、`FavoritePhotoLibrary`、`PhotoLibraryIndex`、`LibraryBrowser`、删除及分析、图库、大图和预筛视图、`PhotoMarkLayout`、`LibraryPhotoDiagnostics`、直方图组件及 [布局](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryZoomWheelTests.swift)、[测量](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryPhotoDiagnosticsTests.swift)、[范围](../../Apps/Mac/Tests/LumaSwayCoreTests/PhotoLibraryIndexTests.swift)、[分组](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryReviewAnalysisTests.swift) 测试。同步设计、双语 README、指南、选片方案和更新记录。 / Updated the native library, preselection views, tests and bilingual documentation.
- **同图核对 / Parity**　用安装包内的 `lumasway` 在同一批 18 份副本上比对 `ingest scan --source <dir> --out checked.json --json` 与 `ingest_scan_and_group`，忽略耗时和浮点舍入后目录一致。对 ARW 和 JPEG 比对 `photo-info <file> --json` 与 `photo_info`，结果与界面一致。该目录里选中的两张分别为四星和五星，将对应决定传给 `ingest copy --scope picked-only --reference-only` 和 `ingest_copy_batch`，都引用两张、复制零份。两个关联项目的 `inspect --project` 与 `inspect_project` 都返回第 0 版且配方一致。 / CLI and MCP agreed on grouping, AF, picks and the saved recipes. The preview RGB plot uses macOS ImageIO. There is no identical headless overlay, sidebar, keyboard handling or library deletion command. Automation uses explicit decisions and file references.
- **安装 / Installation**　从根目录运行 `./scripts/build_macos_app.sh` 构建 0.2.3，正常退出并整包替换。运行 `codesign --verify --deep --strict /Applications/LumaSway.app` 和 `diff -qr build/LumaSway.app /Applications/LumaSway.app` 均通过。用 `open /Applications/LumaSway.app` 启动，确认复选框与「待删除 0」可见。另用独立目录和签名的同版可执行文件，在英文浅色窄窗口复测 Esc 返回、清空标记和常驻入口。 / The signed installation matched the build and launched successfully. The previous session’s temporary queue cleared on restart without deleting files.

## 2026-12-12 · 图库缩放与批量删除 / Library zoom and deletion review

[使用说明](../guides/mac-darkroom.zh-CN.md#review) · [Controls](../guides/mac-darkroom.md#review)

- **范围 / Scope**　macOS 26.7.3 arm64、Swift 6.4.2。独立用户目录、独立测试包标识，1220 × 770 中文深色和 880 × 618 英文浅色。使用《雨后街角》JPEG、方向测试 HEIC 和本地 astronaut.png 各六份临时副本。 / Tested the Mac UI with 18 local copies in an isolated library. The release executable was signed separately for the test bundle.
- **交互 / Controls**　网格和选片大图左上角垃圾桶、右上角爱心都可点。验证 P、X、Delete（含 0x7F）、前向删除、⌘=、⌘+、⌘− 和 ⌘0。合成 ⌘ 纵向、Control 横向滚轮事件使网格从六列变为四列，大图从 1× 放大到 1.50×。普通滚动、侧栏、信息栏、页脚没有触发大图缩放。 / Synthetic keyboard, accessibility and wheel events verified the controls in a native window. Physical mouse and trackpad hardware were not tested.
- **文件 / Files**　「待删除」右下角按钮和 ⌘Delete 均打开两份测试文件的核对清单。搜索只显示一张时，核对清单提示另一张在搜索之外。搜索框中 Delete 和 ⌘Delete 编辑文字。取消永久删除并继续选片后，标记保留，18 份 SHA-256 不变。发布版二次确认后，临时目录中仅两份指定副本及其导入记录移除，剩余 16 份 SHA-256 逐一匹配。 / The release UI removed only the two confirmed fixture copies and returned to Picks. The other 16 hashes matched. System Trash and removable media were not exercised.
- **自动化 / Regression**　设置 `LUMASWAY_CULL_PORTRAITS` 和 `LUMASWAY_CULL_CLI` 后运行下节的 Mac 测试命令。Debug、Release 各通过 89 项 Swift Testing 和 8 项 XCTest。运行 `./scripts/build_macos_app.sh` 得到 0.2.3，`codesign --verify --deep --strict build/LumaSway.app` 通过。保留已有窗口及未处理的临时标记，未覆盖正在运行的安装包。 / Both configurations passed 97 tests each. The new build passed signature verification. The existing running app was left open to preserve an outstanding session mark.
- **改动 / Changes**　`Apps/Mac` 中的 `LumaSwayApp`、`EditorViewModel`、`LibraryBrowser`、`LibraryGrid`、`LibraryReviewStage`、`LibraryZoomWheel`、`LibraryDeletionSheet`、`MainWorkspaceView`、`WelcomeView` 及 [滚轮与布局](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryZoomWheelTests.swift)、[预览状态](../../Apps/Mac/Tests/LumaSwayCoreTests/PhotoLibraryIndexTests.swift)、[删除](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryDeletionTests.swift) 测试，双语 README、指南、选片设计和更新记录。交互与文件确认仅在 Mac 界面处理。 / Local zoom, selection and file confirmation are Mac UI actions. CLI and MCP retain their explicit decision lists and do not delete library originals.

## 2026-12-12 · 从导入到已选照片 / From import to Picks

[操作示例](../guides/mac-darkroom.zh-CN.md#review) · [Walkthrough](../guides/mac-darkroom.md#review) · [选片设计](batch-import-culling-design.zh-CN.md#capture-one-culling)

- **范围 / Scope**　macOS 26.7.3 arm64，Xcode 27.2 (27B52)，Swift 6.4.2，Rust 1.100.1。原生调试包使用独立的用户目录和 1220 × 770 窗口，中文深色、英文浅色。三次导入分别使用两份《雨后街角》JPEG 和一份 `fixtures/ios/orientation.heic`、一份 Sony A7C II ARW、五份 `target/cull-verification/portraits` 的人像 JPEG。九份临时副本的 SHA-256 全部不变。 / Native UI testing used an isolated library with three imports. All nine input hashes matched after review.
- **选片与精修 / Picks and edits**　第一次导入后已导入 3、已选 0。用缩略图爱心和大图 P 选两张，在「已选照片」进入暗房，左侧只显示这两张。第二张曝光改为 +0.45 EV 后切换 HSL 橙色和绿色、返回基础模式，项目仍为第 1 版。重启保留爱心、四星和五星，两个星级分类各列一张。再导入两批后已导入 9、已选 2，「开始选片」只浏览上次导入的 5 张。 / The darkroom filmstrip followed Picks. Returning and relaunching kept the selections, exact ratings and saved exposure. Later imports did not change the two picks.
- **默认信息 / Default inspector**　Sony 样片显示相机焦点方框 (50%, 50%)、主体虚线框、预览直方图、对焦区锐度 94、运动模糊风险 0、24 mm、f/6.3、1/100 s、ISO 100 和镜头名。F、I、Z 分别切换标记、信息和查焦放大，退出后再次进入选片恢复默认显示。缺少焦点记录的 JPEG 显示提示。人像组第 1、3、4 张局部锐度为 91、67、95，眼部锐度为 99、84、99。点「查看推荐照片」跳到第 4 张，爱心和星级不变。 / Camera AF coordinates come from metadata. On-device Apple Vision augments the displayed frame with subject and eye markers. Eye measurements from one frame do not change the Rust comparison across the group. Only one Sony RAW was checked visually.
- **原片处理 / File actions**　第三张 HEIC 按 X，点「完成选片」核对一张照片、一个文件和完整路径。点「永久删除…」出现第二次确认，Esc 取消后点默认的「保留原片」回到已选照片。永久删除仅用临时合成数据测试，覆盖 RAW 占位文件与配对 JPEG、部分失败、链接、便携副本、同路径等长替换和缩略图失效。未实际投放系统废纸篓，未实测物理换卡。 / The UI test canceled the second permanent deletion prompt. Automated tests removed only synthetic files in temporary directories. No physical card swap or system Trash operation was exercised.
- **同图核对 / Parity**　按上述三个目录分别比对 `ingest scan --source <dir> --out catalog.json --json` 与 `ingest_scan_and_group`，忽略耗时并容许浮点舍入。街景两张的局部锐度均为 95.62，推荐第二张并提示比较构图。人像组推荐 `photo-00004`。用两颗爱心对应的 ID 和 4、5 星构造决定清单，`ingest copy --scope picked-only --reference-only` 和 `ingest_copy_batch` 均引用两张、复制零个文件。GUI 项目通过 `inspect --project` 和 `inspect_project` 核对版本与完整配方。 / The Mac library stores hearts and ratings locally. CLI and MCP use explicit decisions and reference manifests. They share grouping and ranking with the GUI. Library filters, interactive overlays and confirmation of file removal are Mac UI actions. Neither automation entry deletes originals.
- **文件 / Changes**　`Apps/Mac` 的 `LumaSwayApp`、`AppStrings`、`StudioStyle`、`MainWorkspaceView`、`WelcomeView`、`EditorViewModel`、`Library*`、`PhotoLibraryIndex`、`FavoritePhotoLibrary`、`MacAppleImageDecoder`、`LoupeHistogramInspector`、导入界面和视图模型，以及 [分组](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryReviewAnalysisTests.swift)、[删除](../../Apps/Mac/Tests/LumaSwayCoreTests/LibraryDeletionTests.swift)、[筛选](../../Apps/Mac/Tests/LumaSwayCoreTests/PhotoLibraryIndexTests.swift) 和 [持久化](../../Apps/Mac/Tests/LumaSwayCoreTests/FavoritePhotoLibraryTests.swift) 测试。同步更新双语 README、操作指南、设计、计划及更新记录。 / Changes cover the Mac library, card import, review views, storage, tests and bilingual documentation.

**自动化 / Regression**　Debug 和 Release 各通过 82 项 Swift Testing 和 8 项 XCTest。Rust 工作区通过 170 项，另行启用默认忽略的 RAW 语料检查并通过。 / Both Mac configurations passed all 90 tests. The additional RAW corpus check also passed.

```sh
export LUMASWAY_CULL_PORTRAITS="$PWD/target/cull-verification/portraits"
export LUMASWAY_CULL_CLI="$PWD/target/release/lumasway"
swift test --package-path Apps/Mac
swift test --package-path Apps/Mac -c release
cargo test --locked --workspace --offline
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked --offline -p lumasway-imaging --test capture_metadata raw_corpus_metadata_and_focus -- --ignored
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
git diff --check
```

**安装 / Installation**　从仓库根目录运行 `./scripts/build_macos_app.sh` 构建 0.2.3。正常退出旧版后整包替换，`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`diff -qr build/LumaSway.app /Applications/LumaSway.app` 无差异。用 `open /Applications/LumaSway.app` 启动，确认「导入照片」「选片」「已选照片」、星级和「进入暗房」可见。使用安装包中 `Contents/Helpers/lumasway` 复测上面的三个目录和项目。 / The installed app matched the signed build. Launch, library controls and the bundled CLI/MCP comparison passed. Large-folder analysis latency was not benchmarked.

## 2026-12-12 · 选片、调色学习与 Agent 接入 / Capture data, editable looks and Agent connections

[调色实操](../guides/portable-looks.zh-CN.md) · [Walkthrough](../guides/portable-looks.md) · [模型接入](../guides/ai-providers-and-subscriptions.zh-CN.md) · [Model connections](../guides/ai-providers-and-subscriptions.md) · [协议调研](../research/agent-integrations.zh-CN.md) · [Protocol review](../research/agent-integrations.md) · [iOS](ios-verification.md)

**环境与文件 / Environment and files**　Apple Silicon, macOS 26.7.3, Xcode 27.2 (27B52), Swift 6.4.2, Rust 1.100.1. 主要改动涉及 `knowledge/{grading-styles,provider-catalog}.json`、`crates/lumasway-{contract,color,imaging,store,ai,ffi,cli}`、两份 C 头、`Apps/Mac`、`Apps/iOS`、双语操作指南和 `scripts/verify_provider_catalog.py`。 / The shared Rust crates, both bridge headers, Swift apps, catalogs, verifier and bilingual guides changed together. See [Mac parity tests](../../Apps/Mac/Tests/LumaSwayCoreTests/LookImportParityTests.swift), [lesson parity](../../Apps/Mac/Tests/LumaSwayCoreTests/LearnLookParityTests.swift), [Agent handoff](../../Apps/Mac/Tests/LumaSwayCoreTests/AgentConnectionTests.swift) and [credential tests](../../crates/lumasway-ai/src/security.rs).

```sh
MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --offline --locked --release -p lumasway-ffi -p lumasway-cli
cargo test --workspace --offline --locked
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --offline -p lumasway-imaging --test capture_metadata -- --include-ignored
cargo clippy --workspace --all-targets --offline --locked -- -D warnings
LUMASWAY_CULL_PORTRAITS="$PWD/target/cull-verification/portraits" LUMASWAY_CULL_CLI="$PWD/target/release/lumasway" swift test --package-path Apps/Mac
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
git diff --check
./scripts/build_macos_app.sh
codesign --verify --deep --strict /Applications/LumaSway.app
open /Applications/LumaSway.app
/Applications/LumaSway.app/Contents/Helpers/lumasway mcp --print-config
```

**实测 / Results**　Rust 169 项通过，默认跳过的 RAW 测试另跑通过。Mac 67 项 Swift Testing 和 8 项 XCTest 通过，含 5 张人像选片测试图。Clippy 与两项 Python 校验通过。 / 169 Rust tests passed plus the separately enabled RAW corpus case. All 67 Swift tests and 8 XCTest cases passed, including portrait culling on five fixtures. Clippy and both repository verifiers passed.

| 输入 / Input | 复核结果 / Verified result |
| --- | --- |
| 11 个 CC0 原片文件 / camera files from [the corpus](../../fixtures/raw-corpus.json) | 独立读取、批量、CLI 与 MCP 核对元数据。10 张有测光，5 张有相机 AF 坐标，来自两台 Sony、Nikon Z f 两种编码、Fuji X-T5。iPhone ProRAW 的主体区域独立展示。4 张还经 Swift 对照。几何变换使用合成标记复核。 / Single and batch metadata agreed with CLI and MCP. Ten files supplied metering, five supplied AF. Four were also checked via Swift. Subject area alone did not produce an AF marker. This checks metadata and marker projection, not general RAW rendering. |
| [rainy-street.jpg](ios-prototype/rainy-street.jpg) 1120 × 1400 · XMP + 1D Cube + 4 × 5 grayscale PNG | 整体强度 75%，撤销、重做、重开后导出。Swift 与 CLI 的 sRGB PNG 逐字节一致。 / Swift and CLI agreed through undo, redo, reopen and export at 75% strength. PNG SHA-256 `4c1b5c7bcd56705c97de0a9bed8338f9300f3081d4970d4a55abeef8302aea00`. Source SHA-256 remained `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`. |
| 32 套新增风格、合成色卡 / 32 new looks and test charts | 各风格的 CLI 与 MCP PNG 相同，32 个哈希互异。六种 LUT 测试文件在 32 × 32 色卡上与参考结果像素一致。 / Each new look matched across CLI and MCP. All 32 hashes differed. Six LUT fixtures matched the reference pixels on a 32 × 32 chart. No claim of cross-vendor RAW, profile or mask equivalence. |
| 文字教程与人工生成的修后图 / lessons and synthetic edits of the street sample | 同一教程在 CLI 与 Swift 返回相同参数。50% 强度保存曝光 +0.15 EV、橙色饱和度 −6。曝光 +0.55、反差 +14、橙色明度 +28 的双图拟合产生 7 项，采样 sRGB 平均绝对误差 29.6 → 3.0 / 255。 / CLI and Swift matched. Saving at half strength preserved selected values. Seven fitted controls reduced sampled MAE for the three-edit pair. This is an approximation. |
| 本机真实模型 / local Qwen3-4B-Instruct-2507, llama.cpp b13032 via loopback | CLI 使用 Mac 同等提示词，仅发摘要。双图细化保留 8 项估算，误差 11.27 → 0.98 / 255 来自本机拟合。独立文字提案误把橙色饱和度当成色相，需人工复核。 / Two CLI requests sent zero image bytes. The local model kept the eight fitted edits and confused orange saturation with hue in the separate tutorial. Both plans could be previewed, applied and undone. No external model accounts tested. |
| 合成密钥、回环响应、模拟协议客户端 / sentinel keys, loopback servers and protocol clients | 验证 3xx 拒绝、成功及失败响应、流式跨段回显、命名连接换址和停用入口。受限 MCP 仅开放三工具，直接调用 photo_info 返回 −32601。ACP 仅测纯文字子集。 / Checked redirection, key echo including split streams, profile changes and retired routes. Catalog-only MCP exposed three tools and rejected photo_info. ACP tests used a synthetic text client. No CC Switch or Zed configuration was changed, and no third-party custody or account terms were certified. |

**Mac 界面和安装 / Mac UI and installation**　离屏复核 1300 × 790 深色预设、1280 × 780 浅色教程、326 × 640 中英文手调及跨面板定位。正常退出原安装，完整替换应用包，校验签名并重开。安装版在示例照片上显示未记录 AF，打开 Agent 有接入提示，CC Switch / MCP、ACP、粘贴方案、模型设置可以切换。文字示例应用 6 项，曝光 +0.35 EV，撤销回 0.00 EV。回到图库。 / Offscreen checks covered the light and dark layouts and bilingual manual inspectors. Replaced the whole bundle after normal quit and verified the signature and launch. On the installed sample, tested missing focus, connection tabs, applying six edits, automatic slider navigation and undo. The bundled CLI reported 48 looks, 10 categories, 63 controls, 17 profiles and 15 notices. System pickers, Keychain and clipboard actions remain native UI. CLI equivalents use file paths, scoped credentials and `mcp --print-config`.

## 2026-12-12 · 导入与本机题材分类 / Imports and on-device subjects

- **范围 / Scope**　macOS 26.7.3 (25G342) arm64、Xcode 27.2、Swift 6.4.2、Rust 1.100.1。独立用户目录、1220 × 770 窗口，中文浅色和英文深色。使用仓库《雨后街角》的三份副本、`fixtures/ios/orientation.heic`、系统自带的 Eagle、Guitar、Sunflower HEIC 临时副本，不向用户图库加入测试数据。/ The native Mac tests used seven paths in an isolated home, with three copies of one JPEG and four HEIC files. [导入调研](macos-studio-plan.zh-CN.md#import-model) · [Research](macos-studio-plan.md#import-model)
- **实机操作 / Native UI**　通过「导入照片…」导入 Shoot 文件夹的六张，左栏显示街景 2、建筑 2、动物 1、植物 3、静物 1、未识别题材 1。⌘O 直接打开 Quick 目录的第七张，所有照片 7、已导入 6、未导入 1，街景仍是 2。点「加入图库」后总数仍为 7，已导入 7、上次导入 1、街景 3。重启后计数相同。/ Subject filters overlap. The project-only photo joined the subject collections only after Add to Library. Relaunch retained all seven records.
- **选择与编辑 / Editing**　单击街景中的第二张并点「进入暗房」，调整曝光到 +0.45 EV，返回保留分类与选中项。双击另一张缩略图切至对应项目，空格预览后双击大图也进入暗房。重启、⌘O 选择同一原片后仍为第 1 版、+0.45 EV。动物分类的 Eagle.heic 使用 apple-imageio 打开并返回，图库无重复。发行版在已编辑分类重开该 JPEG，检查基础、专业和 HSL 橙色、绿色切换，版本未变。/ Verified both ways into the darkroom, preview, selection on return, the HEIC handoff and saved edits after relaunch.
- **同图核对 / Parity**　对 Shoot、Quick 分别运行 `lumasway ingest scan --source <目录> --fast --classify --json` 和 MCP `ingest_scan_and_group`（`metadataOnly: true, classify: true`）。除耗时外两份目录一致，七份 `scenes` 与 App 的 `library-scenes-v1.json` 逐项相同。在 GUI 保存的 2-Street 项目上对比 `inspect --project <项目> --json` 与 `inspect_project`，项目、版本和配方相同。GUI 与 `export --project <项目> --format png --color-space srgb --out cli.png --json` 输出的 1120 × 1400 PNG 逐字节一致，SHA-256 为 `bbce49792feabe2cb22833399c11ecd1719ae4d1ea890876b8277be6a42cf25a`。七份原片的哈希全部不变。/ The installed CLI, extracted standalone CLI and MCP agreed with the app on subjects and project state. The GUI and bundled CLI exported identical PNG bytes. Original hashes matched.
- **自动化 / Regression**　`cargo test --locked --workspace` 107 项通过，`cargo clippy --workspace --all-targets --locked -- -D warnings` 通过。`swift test --package-path Apps/Mac` 和追加 `-c release` 各通过 46 项 Swift Testing 和 7 项 XCTest，各跳过需要外部人像样本与 CLI 配置的 1 项。覆盖重复导入、旧记录、缓存重建、离线与移除、硬链接、原片替换、配对图变化、失败重试和分类中保持选择。两项 Python 校验与 `git diff --check` 通过。/ Both Mac configurations passed 53 tests and skipped the optional portrait comparison. The RAW+JPEG CLI test uses a RAW stub with a real JPEG. Physical cards, multi-vendor RAW recognition, Finder drag gestures and VoiceOver were not verified in this run.
- **本机安装 / Installation**　`./scripts/build_macos_app.sh` 和 `./scripts/package_macos_release.sh` 通过，DMG、ZIP、CLI 压缩包的 SHA-256 复核通过。正常退出旧版后完整替换 `/Applications/LumaSway.app`，与构建包比对一致。`codesign --verify --deep --strict /Applications/LumaSway.app`、`open /Applications/LumaSway.app` 通过，实际窗口显示「所有照片」「导入照片…」「自动分类」「进入暗房」。/ Verified the installed 0.2.3 bundle, launch, library controls and packaged helper. The library and its cache are Mac UI state. CLI and MCP classify requested files on macOS without modifying that state. Other platforms can still use the existing similarity grouping.
- **文件 / Files**　Mac 的 `LibrarySceneAnalyzer`、`LibrarySceneIndex`、`FavoritePhotoLibrary`、`LibraryBrowser`、`LibraryImport`、`EditorViewModel`、`AppStrings`、`WelcomeView`、`MainWorkspaceView`、`LibraryGrid`、`BatchImportWorkspaceView` 与测试，`Apps/Mac/Tools/LumaSwayScenes.swift`、Rust `ingest.rs`、CLI `main.rs`、`mcp.rs`、`scene_classifier.rs` 和集成测试。同步构建和打包脚本、设计规范、双语计划、指南、README、更新记录和 Agent Skill。/ Changes cover the Mac import and editing flow, shared subject analyzer, CLI/MCP contracts, tests, packaging and bilingual guides.

## 2026-12-12 · 图库、导入进度与暗房 / Library, progress and editing

- **环境与输入**　macOS 26.7.3 (25G342) arm64，Xcode 27.2、Swift 6.4.2、Rust 1.100.1。原生 Mac 调试包使用独立的用户目录和 1220 × 770 窗口。将三份 `docs/planning/ios-prototype/rainy-street.jpg` 和一份 `fixtures/ios/orientation.heic` 分放在 Street 和 Evening，直接导入四张，再通过选片复制两张到本机。四份原片的 SHA-256 保持不变。/ Tested an isolated native Mac build with three JPEGs and one HEIC across two folders, then copied two picks. All source hashes matched.
- **界面实测**　中英文、浅色和深色下检查图库与「进暗房」按钮。按类型和文件夹筛选，单击选中，空格看大图，方向键翻片。双击缩略图或大图进入暗房，左侧缩略图带可切图。右侧「历史」下方打开 Agent，再按 ⌘L 回到调整。曝光 +0.45 EV、版本 1 在重启后保留，返回图库仍选中 Evening 的同一张。/ Verified filtering, preview, double-click editing, the filmstrip, Agent and the back action. The saved edit survived relaunch. No model request was sent.
- **导入进度**　完成选片后点「查看已导入照片」，显示六张。再用样片的本地硬链接分两批加入 1,200 和 9,000 个路径。记录到保存阶段 5,760 / 9,000，进度值 0.64。完成后显示新增 9,000、更新 0，自动选中首张。重新启动仍有 10,206 条记录。/ Checked real progress and persistence with repeated fixture data. These counts measure paths, not distinct images or external-card throughput.
- **共用契约**　同一目录运行 `lumasway ingest scan --source Street --fast --json` 和 MCP `ingest_scan_and_group`（`metadataOnly: true`）。再分别加 `--file rain-2.jpg` 与 `selectedFiles: ["rain-2.jpg"]`。除耗时外，两份目录输出一致，四张和单张的路径都与 Mac 记录一致。用 `lumasway inspect --project <项目> --json` 和 `inspect_project` 实读同一 JPEG 项目，版本、配方和曝光一致。/ CLI and MCP agree on folder scans, explicit file selection and the GUI project. The system panel, progress display, local photo index, filmstrip and Agent button are Mac UI. CLI and MCP return catalogs without updating the Mac library. Apple image decoding remains platform-specific.
- **回归**　`cargo test --workspace` 通过 106 项，Clippy 通过。`swift test --package-path Apps/Mac` 及加 `-c release` 各通过 35 项 Swift Testing 和 7 项 XCTest，缺外部人像样本与对应 CLI 环境配置，各跳过 1 项。未实测物理卡拔插和 VoiceOver。/ Both Mac configurations passed 42 tests and skipped one optional portrait comparison. Physical media changes and VoiceOver were outside this run.
- **本机安装**　运行 `./scripts/build_macos_app.sh`，正常退出原应用，完整替换 `/Applications/LumaSway.app`。0.2.3 构建与安装包的文件内容一致。`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 通过。已安装版直接显示「所有照片」「已导入照片」、类型、文件夹和「进暗房」。用包内 CLI 和 MCP 复测上面的目录、单文件及项目，结果一致。/ Verified the installed bundle, launch, existing library and packaged CLI/MCP parity.
- **仓库检查**　`python3 scripts/verify_provider_catalog.py`、`python3 scripts/verify_repo.py`、`git diff --check` 通过。`cargo fmt --all -- --check` 报告多处 Rust 格式差异，涉及选片和多个其他模块，未批量重排。/ Repository and whitespace checks passed. The workspace rustfmt check still reports differences across multiple crates.
- **文件范围**　Mac 的 `WelcomeView`、`LibraryGrid`、`LibraryBrowser`、`PhotoLibraryIndex`、`LibraryImport`、`FavoritePhotoLibrary`、`PhotoImportProgress` 及进度视图、选片工作台和导入面板、编辑与选片状态、工具栏、检查器、菜单、图标、文案、解码器与桥接测试。Rust 的 `ingest.rs`、FFI 和头文件、CLI/MCP 扫描入口及测试。同步中英文 README、暗房操作指南、Mac 和选片计划、设计规范及更新记录。/ Changes span the Mac library and workspace, Rust ingest, FFI, CLI/MCP, tests and bilingual documentation.

## 2026-12-12 · 设计文档复核 / Design documentation checks

- **文档范围**　更新根目录 `DESIGN.md`、`AGENTS.md`、中英文 README、T07 计划与验收表、双语 Mac 暗房计划及操作指南、本记录，并在中文架构说明中对齐栅格冷暖参数 `color.warmth`。本轮仅更新文档。/ Documentation only. The color rules distinguish current controls from future image-derived visualizations.
- **规范与回归**　Apple Silicon、macOS 26.7.3、Swift 6.4.2。用仓库中的 `StudioStyle`、`AdjustmentIcon` 和实际控件目录核对规范。设计文件 lint 为 0 错误、0 警告。DTCG 导出含浅色的三个配色角色和标题字体，深色值见 [Themes 表](../../DESIGN.md#mac-color)。两项配色与图标测试通过，`python3 scripts/verify_repo.py`、`python3 scripts/verify_provider_catalog.py` 和 `git diff --check` 通过。/ Lint, DTCG export, both targeted Swift tests and repository checks passed. The export covers the light palette. Dark values remain documented separately.
- **本机更新**　运行 `./scripts/build_macos_app.sh`，正常退出后完整替换 `/Applications/LumaSway.app`。0.2.2 构建与安装包逐文件一致，`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 通过。《雨后街角》项目恢复至原有版本 10、1400 × 1120 px，几何工具处于选中状态。/ Rebuilt and installed 0.2.2. Verified the bundle, signature and launch, then restored the sample project without adding a revision.

<a id="mac-monochrome"></a>

## 2026-12-12 · 黑白界面与功能图标 / Monochrome Mac controls

- 本机为 Apple Silicon、macOS 26.7.3 和 Swift 6.4.2。使用内置《雨后街角》1120 × 1400 JPEG、中文界面、1344 × 618 窗口。安装版实测首页、基础、专业、HSL 与色轮所在面板，切换深色与跟随系统。浅色选中项黑底白字，深色白底黑字。选中绿色 HSL 时色样外为白环，未见彩色光晕。/ Checked the sample on the installed app. Selection inverted between appearances, with a neutral ring around the green HSL swatch.
- 曝光框输入中文句号 `0。35` 显示黑白警告且仍为版本 0，改为 `0.35` 后显示 +0.35 EV、版本 1。当前预览高光裁切从 0.0% 变为 1.1%。切换到基础面板后数值保留，点击复原图标后为 0.00 EV、版本 2，高光裁切回到 0.0%。结束时恢复跟随系统。/ The numeric field rejected a non-decimal punctuation mark. Entering 0.35 EV updated the histogram and persisted across modes. The reset icon restored the original value.
- `swift test --package-path Apps/Mac` 和 `swift test --package-path Apps/Mac -c release` 均为 Swift Testing 25 项及 XCTest 7 项通过，外部人像样本测试各跳过 1 项。新增 `StudioStyleTests.swift` 验证两种外观下的黑白反转、不透明中性面板，以及 Rust 目录 52 个数值项、3D LUT、工具、辅助线和外观菜单的 SF Symbols 在本机可用。/ Each build passed 32 tests and skipped one external portrait fixture. The palette and symbol tests use the live control catalog.
- 在根目录运行 `./scripts/build_macos_app.sh`，正常退出旧包并完整替换本机安装。运行 `codesign --verify --deep --strict /Applications/LumaSway.app`、`open /Applications/LumaSway.app`、包内 `lumasway --version` 和主程序字节比对，均通过，版本为 0.2.2。仓库、服务商目录与空白检查通过。/ Built, installed, verified the ad hoc signature and launched 0.2.2. The executable matched the build.
- 修改范围为 Mac 的 `LumaSwayApp.swift` 菜单，`LumaSwayCore/Views` 中的 `StudioStyle`、`LiquidGlassPrimitives`、首页、工作台、画布、基础与专业面板、滑块、色轮、曲线、预设、历史、分析、选片、收藏、AI、设置、导出、裁剪和 EXIF 界面，以及上述测试、设计规范、双语计划、指南与更新记录。图标由系统提供。照片、实测图表、色轮、通道色样与照片色标保留颜色。固定渐变和选中光晕不代表照片测量值，统一移除。/ Mac presentation only. No external icon assets or recipe, renderer, CLI, MCP or iOS changes.
- 系统菜单的交互高亮、系统文件面板和权限提示由 macOS 管理。未逐一触发所有对话框，未对外接卡或 VoiceOver 做新一轮实机验收。/ macOS controls system highlights and dialogs. The pass did not cover every dialog, removable media or VoiceOver.

## 2026-12-12 · macOS 照片暗房改版 / Mac studio redesign

[调研与计划](macos-studio-plan.zh-CN.md) · [Plan](macos-studio-plan.md) · [中文使用说明](../guides/mac-darkroom.zh-CN.md) · [Mac guide](../guides/mac-darkroom.md)

环境为 Apple Silicon、macOS 26.7.3（25G342）、Swift 6.4.2，SwiftPM Debug 和 Release。沿用 macOS 15 最低部署目标，实机只测上述系统。/ Tested on the listed Apple Silicon host only. Deployment still targets macOS 15.

| 范围 / Scope | 证据 / Evidence |
| --- | --- |
| 实机界面 / Native UI | 对本机旧包和改版发行包使用同一内置《雨后街角》1120 × 1400 JPEG。观察 1920 × 974、1012 × 618 及 880 × 618 窗口，检查浅色、深色、中英文、⌘1/2/3/8、⌘L、分割对比及 ⇧⌘I 选片往返。直方图绘图区固定为 76 pt，窄窗 AI 与检查器轮换。选片只进入空状态，未读取外接盘照片。/ Checked the built-in JPEG across the three window sizes, both languages and appearances, panel shortcuts, split comparison and the empty review flow. No external photo folder was selected. |
| 候选与导出 / Preview and export | 直接输入曝光 +0.45 EV，版本从 0 到 1。当前预览高光裁切从 0.0% 变为 2.7%。⌘3 可见按照片渲染的缩略图，选富士 Classic Chrome 后显示 9 项调整，仍是版本 1。⌘E 选择应用方案并导出后，导出窗口标明保存版本 2。撤销和重做产生版本 3、4。回读历史，2 与 4 的 recipe 完全相同。/ The staged nine-operation look stayed at revision 1 until Apply and Export. Undo and Redo created audited revisions 3 and 4, with identical recipes at 2 and 4. |
| 原片与一致性 / Original and parity | 源文件与临时项目原片 SHA-256 均为 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`。同一项目的 GUI、CLI、MCP 全尺寸 sRGB PNG 均为 3,499,111 字节，SHA-256 均为 `1eb068303ff50341b6dd5d04750212bfc6c66194b0fb38ef249b321ecdffd675`。/ All three full-size sRGB PNGs matched byte for byte. The source remained intact. |
| 自动回归 / Regression | `cargo test --locked --workspace` 104 项通过。Swift 两种构建各有 Swift Testing 23 项与 XCTest 7 项通过，另 1 项需指定五张人像样本和 CLI 路径，已跳过。回归覆盖滚动预设筛选、重开 HEIC、项目清除记录、65% 强度提交与重做、滑块步距、缩放和平移、旋转裁剪后输出尺寸，以及 MCP 与 CLI 的 Display P3 PNG。/ 104 Rust tests passed. Each Swift configuration passed 30 tests and skipped the external portrait parity fixture. |
| 本机安装 / Installed build | 从仓库根目录执行 `./scripts/build_macos_app.sh`，正常退出旧版后完整替换 `/Applications/LumaSway.app`。主程序与构建产物逐字节一致，`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`open /Applications/LumaSway.app` 启动成功，应用与内置 CLI 均为 0.2.2。/ Verified the complete local replacement, ad hoc signature, launch and bundled CLI. |
| 安装版复测 / Installed export | 在新示例会话用 ⌘4 将暗部染色强度输入为 32%，⌘8 查看版本 0，关闭预览仍为版本 1。⌘E 选 PNG、Display P3、长边 1,024 px。`sips` 读出 Display P3、819 × 1024。GUI、内置 CLI 和 MCP 各输出 1,758,140 字节，SHA-256 均为 `2482b11576170acab82223caf835070605399d1a87999ab492cc56d97043e49e`。/ Previewing the original kept revision 1. All three resized Display P3 files matched byte for byte. |
| 质量检查 / Checks | `cargo clippy --locked --workspace --all-targets -- -D warnings`、`python3 scripts/verify_provider_catalog.py` 与 `python3 scripts/verify_repo.py` 通过。/ Clippy, provider catalog and repository checks passed. |

复测时将 `PROJECT` 指向示例会话的 .photoproj，`OUT` 指向新的临时目录。/ Set PROJECT to the sample project and OUT to an empty temporary directory.

```sh
cli=/Applications/LumaSway.app/Contents/Helpers/lumasway
"$cli" inspect --project "$PROJECT" --json
"$cli" export --project "$PROJECT" --out "$OUT/cli.png" --format png --color-space srgb --json
printf '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"export_image","arguments":{"project":"%s","out":"%s/mcp.png","format":"png"}}}\n' "$PROJECT" "$OUT" | "$cli" mcp
shasum -a 256 "$OUT/gui.png" "$OUT/cli.png" "$OUT/mcp.png"
swift test --package-path Apps/Mac
swift test --package-path Apps/Mac -c release
```

复测安装版的第二组导出时，使用上述 32% 染色项目，在新目录保存 GUI 文件，再将 CLI 的参数改为 `--color-space display-p3 --max-edge 1024`，MCP 的 `arguments` 增加 `"colorSpace":"display-p3","maxEdge":1024`。用 `sips -g profile -g pixelWidth -g pixelHeight "$OUT/gui.png"` 检查嵌入的颜色描述文件和尺寸。/ Repeat with the 32% shadow tint project in a fresh directory using the indicated CLI and MCP parameters. Check profile, pixel dimensions and hashes.

改动文件 / Files changed

- `Apps/Mac/Sources/LumaSwayApp/LumaSwayApp.swift` 与 LumaSwayCore 的 `EditorViewModel`、`RecentProjectStore`、`MacAppleImageDecoder`、`EditorModels`、`AppStrings`。
- Views 中的 `WelcomeView`、`MainWorkspaceView`、`CanvasView`、`InspectorSidebarView`、`BasicPanelView`、`ColorGradingWheelView`、`PrecisionSlider`、`PresetsGalleryView`、`AgentStudioView`、`AnalysisScopesView`、`BatchImportWorkspaceView`、`RevisionHistoryView`、`SettingsAndExportSheets`、`StudioStyle`。
- `Apps/Mac/Tests/LumaSwayCoreTests` 新增 CanvasViewport、ExportSheet、PrecisionSlider、PresetGallery、RecentProject 与 StudioWorkflow 测试。共享精度开关见 `Cargo.toml`，MCP 参数和跨入口回归见 `crates/lumasway-cli/src/mcp.rs` 与 `tests/e2e_cli_and_mcp.rs`。更新双语 README、CHANGELOG、DESIGN、项目计划、暗房计划、操作指南、Skill 与本记录。

仅在 Mac 提供的界面行为包括面板收放、手势、构图线、预设收藏和最近项目。CLI/MCP 可用项目路径、预设 ID、配方和导出参数重现保存结果。Apple 解码重开仅用一张 HEIC 验证，平台专用原片仍需相应解码器。真机 VoiceOver、多厂商 RAW、24 MP 性能预算、真机外接卡选片与在线账户未列入此次通过项。/ Mac-only state stays outside recipes. CLI and MCP reproduce saved results for supported sources. Apple decoding was checked with one HEIC. VoiceOver, the RAW matrix, 24 MP latency targets, external-card culling and live provider testing remain unverified here.

## 2026-12-07 · 工作台基线 / Baseline

2026-12-07 · macOS 26.6.2 · Apple Silicon · SwiftPM Release · 本机安装包 `/Applications/LumaSway.app`

| 检查 / Check | 输入与结果 / Input and result |
| --- | --- |
| 窗口与外观 / Window and appearance | 用内置《雨后街角》JPEG（1120 × 1400）检查深色和浅色窗口。1046 pt 宽的窗口能同时显示双侧栏、完整照片及对比和缩放控件。/ The installed app displayed the bundled JPEG in dark and light appearances. Both sidebars, the fitted photo and comparison controls fit in a 1046 pt window. |
| 手动调整 / Manual controls | 基础面板曝光改为 +0.50 EV 后，专业面板显示相同数值，修订增至 1，画布更新。/ Setting Exposure in Basic updated the Pro slider, preview and revision. |
| 模型入口 / Model connection | 工具栏、输入区的服务商按钮与 ⌘, 均可打开服务商设置。中英文均实机检查。/ The toolbar, composer provider button and keyboard shortcut opened the provider settings. Both interface languages were exercised. |
| 单行输出 / Streaming | **本地 SSE 替身**通过 LM Studio 配置返回跨行中英文片段。生成中跟随最新文本，结束后生成高光 −10 的候选方案，用量为入 36、出 22、合计 58。全程关闭预览图发送。首次替身使用了错误的操作字段，应用显示校验错误。改用契约字段 `id` 后进入方案预览。/ A localhost SSE fixture streamed multiline chunks with photo sharing off. An invalid operation produced a validation error. The corrected reply staged Highlights at −10 and reported 36 input and 22 output tokens. |
| 回归 / Regression | `swift test --package-path Apps/Mac -c release` 覆盖 Rust 桥接、离线回调、用量及 230 pt 宽度下中英文等待与长回复的行高。/ Release tests include the bridge, offline callback and usage accounting, and equal waiting and streaming row heights at compact width. |
| 安装 / Installation | 运行 `./scripts/build_macos_app.sh`，替换整个应用包，执行 `codesign --verify --deep --strict /Applications/LumaSway.app` 并用 `open /Applications/LumaSway.app` 启动。/ Built the release bundle, replaced the installed app, verified its signature and launched it. |

工作台改动位于 `Apps/Mac/Sources/LumaSwayCore/Views/`。入口、双语标签、示例加载、打包与回归分别位于 `LumaSwayApp.swift`、`AppStrings.swift`、`EditorViewModel.swift`、`scripts/build_macos_app.sh` 和 `AgentStatusLineTests.swift`。README 与模型接入指南同步更新。 / Changes cover workspace views, app commands, bilingual strings, sample loading, packaging and the status-line regression test. Both READMEs and provider guides document the new entry points.

[样片出处 / Sample provenance](ios-prototype/README.md) · [Apple macOS HIG](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) · [Lightroom 调整分类 / Lightroom controls](https://helpx.adobe.com/lightroom/desktop/edit-photos/edit-photos.html)

## 2026-12-08 · 外观、照片信息与钥匙串 / Appearance, photo information and Keychain

macOS 26.6.2，Apple Silicon，SwiftPM Release。/ Tested on macOS 26.6.2, Apple Silicon, SwiftPM Release.

| 检查 / Check | 输入与结果 / Input and result |
| --- | --- |
| 外观 / Appearance | 在已安装的弄影中用同一张《雨后街角》切换浅色与深色。标题栏、侧栏、画布与浮动控件同步切换。退出并重开后仍显示浅色，已恢复原项目 Rev 5 的分屏对比。/ Switched both ways on the same sample in the installed app. Window chrome, inspectors, canvas and controls updated. Light persisted after relaunch and the previous project reopened at revision 5 with split comparison. |
| 照片信息 / Photo information | 在新的示例项目中输入中文作者并保存，版本从 0 增至 1。独立回读测试用带原始标签的 64 × 40 JPEG 创建便携项目，写入中文作者、相机、ISO 320、1/125 秒与拍摄日期。Pillow 从 JPEG、PNG、16 位 TIFF 和 WebP 均读回写入值与 ICC，撤销、重做和重开通过，原文件 SHA-256 一致。/ Saved a Chinese artist in a fresh sample project. A separate portable JPEG fixture verified four exported formats with Pillow, including ICC and 16-bit TIFF depth, undo, redo, project reopen and an identical source checksum. |
| 钥匙串 / Keychain | 使用本机临时端点、测试密钥及关闭发图的设置，完成保存、连接测试、模型列表及一次流式方案，高光调整 −5。服务收到两次已认证 GET 和一次已认证 POST。12 个并发读取调用共用一次底层读取属于替身回归测试。测试凭据已移除。/ A localhost fixture authenticated two model requests and one streamed proposal after saving a test key. The app staged Highlights −5. A separate instrumented unit test counted one successful backing read for twelve concurrent callers. The fixture credential was removed. |
| 验证入口 / Verification | `cargo test --workspace`、`swift test --package-path Apps/Mac -c release`、`python3 scripts/verify_provider_catalog.py`、`python3 scripts/verify_repo.py`、`./scripts/build_macos_app.sh`、`codesign --verify --deep --strict /Applications/LumaSway.app`。 |

外观实现见 `StudioAppearance.swift`、`MainWorkspaceView.swift` 与 `CanvasView.swift`。钥匙串会话与生命周期见 `ProviderKeySession.swift`、`EditorViewModel.swift` 和 `RustEngineBridge.swift`。照片信息读取、编辑与导出见 `PhotoMetadata.swift`、`ExifEditorSheet.swift`、`crates/lumasway-contract/src/exif.rs` 与 `crates/lumasway-imaging/src/exif.rs`。

## 2026-12-08 · 裁剪、旋转与 EXIF / Crop, rotation and EXIF

macOS 26.6.2 arm64，Swift 6.4.2，SwiftPM Release。输入为内置《雨后街角》JPEG（1120 × 1400）和 Rust 生成的 PNG。/ Tested with the bundled JPEG and a generated PNG in a portable project.

| 检查 / Check | 结果 / Result |
| --- | --- |
| macOS 实机操作 / Installed UI | 在画布打开裁剪，16:9 预设得到 1120 × 630。选择黄金分割，确认虚线和四个交点位于保留区域。拖右下角得到 956 × 538，移动裁框后右转 90°，显示 9:16 和 538 × 956。点完成进入 Rev 1。/ Dragging, moving and rotating a locked selection produced the displayed portrait dimensions in one revision. |
| EXIF 与跨入口导出 / GUI to CLI | 在同一示例项目通过 ⓘ 保存中文作者与拍摄时间，进入 Rev 2。用安装包中的 CLI 导出 JPEG，ImageIO 回读 538 × 956、中文作者、拍摄时间和方向 1。源文件 SHA-256 与导入时一致。/ The bundled CLI exported the GUI revision. Dimensions, author, capture time and upright orientation matched, and the source hash was preserved. |
| 自动回归 / Regression | Swift Release 测试覆盖横竖画幅四角、边界、捏合数学、构图点位、顺逆旋转、撤销重做、项目重开、无效日期和精简标签。用 ImageIO 回读 JPEG、PNG、WebP、16 位 TIFF 的 11 项 EXIF 值。/ Tests include sparse metadata, Unicode attribution, all four exports and a portable project round trip. |
| 检查与安装 / Installation | Rust 工作区测试、macOS Swift Release 测试、服务商目录和仓库校验通过。用构建脚本生成的完整应用包替换本机安装，严格签名验证与启动成功。/ The release bundle was installed under Applications, verified with strict deep codesign and launched. |

改动涉及 macOS 的 CropGeometry、CropEditSession、CropCanvas、CropEditorSheet、PhotoMetadata、ExifEditorSheet、工作台与菜单入口，及 Rust 配方契约、图像编码、CLI/MCP/FFI 导出、AI 请求的 EXIF 排除与回归用例。/ Changes cover the Mac views and editor model, versioned EXIF operation, export encoders, CLI/MCP/FFI paths and model request privacy. [中文操作与点位示例](../guides/crop-and-photo-info.zh-CN.md) · [English guide](../guides/crop-and-photo-info.md)

## v0.2.1 · 本机发行包 / Local release build

2026-12-08 · macOS 26.6.2 arm64 · Cargo 1.100.1 · Swift 6.4.2

在 v0.2.0 的 GitHub 构建中，Swift 将三分线坐标的整数除法推断为 Int。v0.2.1 显式使用 CGFloat，回归用例检查三分之一与三分之二的交点。/ The v0.2.0 hosted build failed to compile the crop guide. The patch uses CGFloat division and tests the location of a thirds intersection.

| 检查 / Check | 结果 / Result |
| --- | --- |
| Rust 与 Swift / Regression | `cargo test --locked --workspace` 通过 88 项。macOS Swift 测试在 Debug 和 Release 各通过 9 项，覆盖裁剪、EXIF 导出、流式回调及钥匙串。/ All 88 Rust tests and all 9 Mac tests in each configuration passed. |
| 安装 / Installation | 运行 `./scripts/build_macos_app.sh`，正常退出旧版后完整替换应用包。`codesign --verify --deep --strict /Applications/LumaSway.app` 成功，`open /Applications/LumaSway.app` 后进程存活。App 和内置 CLI 均报告 0.2.1。/ The installed bundle passed strict signature verification and launched. Both the app and CLI reported 0.2.1. |
| 打包 / Distribution | `scripts/package_macos_release.sh` 生成 DMG、App ZIP、独立 CLI 压缩包和 SHA-256 清单。三个本地包的校验和均匹配，DMG 和 ZIP 完整性检查通过。/ All three local archives matched the checksum file. DMG and ZIP integrity checks passed. |

版本号由 Rust 工作区、构建与打包脚本核对。GitHub 工作流从对应版本的更新记录生成发行说明。/ The build and packaging scripts check the version. The release workflow reads its bilingual notes from the matching changelog entry. [更新记录 / Changelog](../../CHANGELOG.md)

## GitHub 发行构建验证 / GitHub release build verification

2026-12-08，macOS 26.6.2 arm64。以 `v0.2.2` 的源码和锁定依赖重建 App 与 CLI，Rust 工作区、仅本机顾问的 FFI 测试和 9 项 Swift 测试通过。替换本机 App 后，严格签名和启动检查通过。三个发行包均匹配 SHA-256 清单，DMG 与 ZIP 通过完整性检查。/ Rebuilt the v0.2.2 sources with the locked dependencies. The Rust workspace, local-advisor bridge, all nine Swift tests, local installation, and archive checks passed.

GitHub 发布流程在上传前检查签名、校验和及归档完整性。手动运行时可打开 `verify_only` 并留空标签，以验证所选分支的发行构建。/ The workflow checks the signature, checksums, and archive integrity before publishing. Use `verify_only` with no tag to exercise the release build on the selected branch. [中英文构建入口 / Build instructions](../../README.md) · [简体中文](../../README.zh-CN.md)


## CLI 与 GUI 功能核对 / CLI and GUI parity

| 功能 / Feature | CLI 路径与验证 / CLI path and evidence |
| --- | --- |
| 裁剪、旋转及历史 / Crop, rotation and history | `lumasway recipe validate` 与 `recipe apply` 可在一次提交写入 `geometry.rotate90` 和 `geometry.crop`。48 × 36 测试 PNG 转为旋转、裁剪后的 18 × 24 JPEG。撤销恢复全图，原片字节相同。Mac Swift 回归覆盖旋转、裁框、撤销、重做和重开。/ The headless test verified the output dimensions, undo and unchanged source bytes. The Mac test exercises the same recipe operations. |
| 原片与导出 EXIF / Original and export EXIF | 用 `inspect --include-exif` 读取原片。通过 `metadata.exif` 写入中文作者、ISO 与曝光时间，再重新导入 JPEG 验证。默认 `inspect` 保持原 JSON 结构。MCP `inspect_project` 也支持显式请求 EXIF。/ Reimport verified Unicode author, ISO and exposure time. Default inspection retains its JSON shape. |
| AI 建议 / AI proposals | `lumasway ai plan --profile mock --stream --json` 在标准错误流显示建议过程。与关闭流式输出的标准输出逐字节相同。远程协议使用 Rust 回环替身验证。/ The offline CLI proposal had identical stdout with and without streaming. Rust loopback fixtures exercised provider streaming. |
| 平台与交互例外 / Platform and interaction exceptions | 取景辅助线、比例按钮、拖拽、外观、分屏和系统导入界面由 GUI 提供。CLI 接受最终裁框，用 `preview`、`compare` 与 `project create` 完成对应工作。iOS 局域网相机接收、Photos RAW 选择和 Apple 平台解码留在 iOS，CLI 从已取得的文件导入。CLI 的 EXIF 解码覆盖范围受容器类型限制。GUI 使用系统钥匙串，CLI 使用本机凭据文件或环境变量。/ GUI-only surfaces include composition controls, system pickers and iOS camera reception. CLI works with acquired files and numeric recipes. Its metadata container support and credential store differ from the Apple apps. |
| App Store 构建 / App Store configuration | iOS `AppStore` 仅用本机顾问与相机局域网权限，CLI 对应 `ai plan --profile mock`。CLI 和 iOS 开发构建均提供已配置的外部服务商。/ The iOS distribution configuration uses the local advisor. The CLI selects the same advisor with `--profile mock`. |

[双语命令示例 / Command examples](../guides/crop-and-photo-info.md) · [中文](../guides/crop-and-photo-info.zh-CN.md) · [CLI/MCP 回归 / Regression tests](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs)

## 2026-12-12 · 水墨相机图标 / Ink-wash camera icon

- **图标资源 / Assets**　使用提供的 2048 × 2048 sRGB JPEG，保留纸纹和红色快门。在 macOS 26.7.3 arm64 上用 `iconutil -c iconset` 解包 `Apps/Mac/Resources/AppIcon.icns`，确认 16、32、128、256、512 pt 的 1× 和 2× 图标均为透明外缘，512 px 图像与双语 README 引用的 `assets/brand/lumasway-icon.png` 逐像素一致。/ All ten Mac representations have transparent corners. The 512 px icon matches the README artwork.
- **本机安装 / Local installation**　执行 `./scripts/build_macos_app.sh`，正常退出后完整替换 `/Applications/LumaSway.app`。构建包和安装包逐文件一致，`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 通过。系统与运行中应用返回相同的新图标。/ Verified the installed bundle, signature, launch and matching NSWorkspace and NSRunningApplication icons. This check covers the app icon only.

### 2026-12-13 · 镜头与透视 / Lens and perspective

- **macOS arm64 · Rust / Mac Swift bridge / CLI / MCP.** `cargo test -p lumasway-contract -p lumasway-imaging lens` 通过 4 项，覆盖 XMP 参数范围、线性暗角补偿、投影边界和透视方向。`cd Apps/Mac && swift test --filter lens` 通过 3 项，检查滑块映射、旧配方复原、对焦点位置和导出。 / Four Rust and three Swift tests passed, including focus overlay, legacy recipe reset and export parity.
- **同图验证 / Same input.** 在 `docs/planning/ios-prototype/rainy-street.jpg` 上导入手写 XMP，`LensManualDistortionAmount=20`、`PerspectiveHorizontal=5`、`PerspectiveVertical=-10`。`preset import --dry-run` 与 MCP `import_preset` 的三项操作一致。Mac 桥接测试再加入 `lens.vignette=0.5` EV，以 50% 强度提交、撤销、重做。Mac 和 CLI 导出的 240 px sRGB PNG 的 SHA-256 均为 `b29426e96059a21413323748911dc41a98a9f58c829e884cf88188dea4afe282`。 / CLI and MCP returned identical XMP operations. With added corner exposure at half plan strength, the Mac bridge and CLI exported identical PNGs after undo and redo.
- **范围 / Scope.** 手动校正由 Rust 契约和 `imaging/src/lens.rs` 执行。Mac 的 `LensCorrectionControls.swift`、`CaptureInfo.swift` 和 `CanvasView.swift` 负责操作、对焦标记及对比视图。测试未进行窗口点击、实体镜头标定或外部配置文件匹配。 / These are bridge tests. They do not verify window interaction, physical lens calibration or automatic profile matching.

## 2026-12-13 · 曲线与预设列表 / Curves and preset list

- macOS 26.7.3 arm64，雨街样片 `rainy-street.jpg`。用独立 SwiftUI 宿主检查 250 pt 宽的四通道曲线（五点示例）和 280 × 600 pt 预设列表（经典纪实 65%）。主曲线使用原片亮度，R/G/B 使用各自的 32 档统计。列表显示短名、收藏、强度和重置。未实测鼠标连续拖动。
- `swift test --package-path Apps/Mac --filter 'toneCurve|presetGallery|StudioWorkflowTests'` passed 11 retained tests plus one temporary rendering check. Checked edge bins, channel selection, 32-point editing, bilingual title uniqueness and search, proposal preview and apply. Built with `./scripts/build_macos_app.sh`, replaced the installed bundle, verified with `codesign --verify --deep --strict /Applications/LumaSway.app` and confirmed launch.
- Files in Apps/Mac include ToneCurveEditorView, InspectorSidebarView, ProPanelView, PresetsGalleryView, MainWorkspaceView, ToneCurveEditingTests and PresetGalleryTests. Both Mac darkroom guides updated. These Mac display changes use existing Rust statistics and proposal strength. CLI/MCP keep full catalog names, IDs and recipe behavior. No new processing operations or CLI/MCP comparison in this check.

## 2026-12-13 · 场景蒙版与相框 / Scene masks and framing

- macOS 26.7.3 arm64，Darkroom 7.7.1，使用 `docs/planning/ios-prototype/rainy-street.jpg` 的临时副本 street.jpg（1120 × 1400，sRGB JPEG）。实测元数据、相框 1:1 与等宽并查看历史、切换裁切横竖比例、展开 Hue vs. Saturation、选择阴影分级、创建线性蒙版并附加亮度范围。预设和色彩仅查看入口。复制并反相菜单可见，自动化中断，未核实 Darkroom 的复制结果。未逐项测完订阅工具、导出、图库和所有子选项。原片与副本 SHA-256 均为 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`。
- Design references only. [Lightroom](https://helpx.adobe.com/lightroom/desktop/edit-photos/masking.html) documents feathered radial selections and range intersections. [Capture One](https://support.captureone.com/hc/en-us/articles/360002622857-Creating-a-Luma-Range-Mask) describes combining a gradient with a luma range. No third-party assets or source imported. Landscape, facade, airshow and sports are starting shapes, with no object recognition. No airshow or sports field shoot was tested.
- Rust edits in lumasway-contract and lumasway-imaging (`lib.rs`, `local.rs`). Mac changes in LocalAdjustmentLayer, LocalLayersPanel, PhotoFrame, PhotoFrameControls, EditorModels, EditorViewModel, ManualAdjustment, StudioStyle, InspectorSidebarView, CanvasView, CaptureInfo, CropGeometry, CropEditorSheet, CropEditSession and SettingsAndExportSheets. Tests in LocalLayerTests, PhotoFrameTests and LookImportParityTests. Updated both languages of mac-darkroom and studio-tools.
- `cargo test -p lumasway-contract -p lumasway-imaging` passed 91, ignored 2. `cargo test -p lumasway-cli --test e2e_cli_and_mcp local_mask_preview` passed. `swift test --package-path Apps/Mac` passed 151, including all nine starting masks, coverage generation, inversion, undo and frame dimensions. Mac RustSession, CLI and MCP produced identical sRGB PNGs with the rain sample, two layers including a rotated rectangle, lens correction and a square frame. SHA-256 `2a80097346c6f8abc7a630e19d94d108771b80c67802064f874006c2dab6feeb`. Also ran the studio-tools example via `project create`, `recipe apply`, `export --max-edge 480` (480 × 480) and `mask preview --slot 1 --max-edge 320` (16-bit grayscale). Mac-only picker, drag and overlay controls use the existing crop rectangle, local operations and coverage endpoints in CLI/MCP. No iOS UI changes or validation.
- 安装版实机（中文，系统辅助功能树，未记录窗口尺寸）。运行 `./scripts/build_macos_app.sh`，正常退出旧版，完整替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict /Applications/LumaSway.app`，用 `open /Applications/LumaSway.app` 启动。文件 → 打开示例照片 → ⌘2 → 蒙版与局部调整，选择建筑立面后确认矩形、纵向 1.90 和合成预览，打开放大窗口，复制并反相后第 2 层启用且反相为 1。⌘6 → 1:1 显示 1400 × 1400、留白 5%。自定义裁剪输入 7:3 得到 1120 × 480。最后一次切换方向与取消的自动化返回中断，未确认最终窗口状态。未实测连续拖动、浅深主题切换和英文布局。 / Installed Mac UI smoke test on the built-in demo. Verified the facade mask, overlay window, inverted copy, square frame and custom crop. Final orientation swap and cancellation were unconfirmed.

### 2026-12-14 · T10 无模型清单 / Model-free checklist

macOS 26.7.3 arm64，0.3.2 本机安装包，中文界面，沿用当前窗口和外观。使用仓库 `docs/planning/ios-prototype/rainy-street.jpg`，在图库限定该目录，进入选片并打开清单。在 Apple Vision 选项关闭时实测候选 1/1、证据不足 0、竖幅、偏暖、细节 75、噪声 3。点「在网格选中」返回，已选与待删除数量未变，恢复原图库范围和选中项。安装包内 CLI/MCP 另用 A–B–A 临时副本核对完整报告、重叠区域、锁定冲突和分类，原片 SHA-256 不变。未做双外观、英文、多窗口尺寸与实拍召回率复核。

Installed Mac app, Chinese UI, current window and appearance. With Vision off, the repository street JPEG produced one suggestion, no unknowns, vertical format, warm color, detail 75 and noise 3. Select in grid preserved pick and deletion counts. Restored the previous scope and selection. Bundled CLI and MCP agreed on the three-file report, tags and lock conflicts. Source hashes stayed unchanged. Other appearances, languages, window sizes and real-shoot recall remain unverified.

<a id="series-verification"></a>

## 2026-12-14 · 按图检索、组照与构图 / Retrieval, series and composition

[中文示例](../guides/series-review.zh-CN.md) · [English examples](../guides/series-review.md) · [基准方法 / Benchmark](../guides/studio-benchmark.md)

macOS 26.7.3 arm64，Swift 6.4.2，Rust 1.100.1，直接分发构建。下列命令在仓库根目录执行。人像夹具与 RAW 语料先核验摘要。/ Direct Mac build. Run from the repository root with the verified portrait fixtures and CC0 RAW corpus installed. The optional portrait test is separate from model-free review.

```sh
export LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus"
export LUMASWAY_CULL_PORTRAITS="$PWD/target/cull-verification/portraits"
export LUMASWAY_CULL_CLI="$PWD/target/release/lumasway"
shasum -a 256 -c target/cull-verification/input-sha256.txt
python3 scripts/fetch_raw_corpus.py --tier all --verify-only --out target/ios-raw-corpus
cargo test --locked --workspace
cargo test --locked -p lumasway-imaging -- --ignored
cargo test --locked -p lumasway-ffi --features local-advisor-only
cargo clippy --locked --workspace --all-targets -- -D warnings
./scripts/build_macos_app.sh
swift test --package-path Apps/Mac --no-parallel
python3 scripts/benchmark_studio.py --cli target/release/lumasway --photos 100 --repeats 20 --out "$(mktemp -d)/report"
```

| 覆盖 / Scope | 实测与限制 / Results and limits |
| --- | --- |
| T10 · Rust、CLI、MCP | A–B–A 检索找回第 3 张，得分 100%。混有旧 Vision 结果的目录不用于生成模型特征。100 张合成图检索返回 99 项，选片清单保持不变。/ Duplicate ranked first. Cached scene and Vision data did not drive the ranking. No instrumented model or network call counts. |
| T11 · 合成图 / Synthetic | 128 × 128 灰阶 135、110、1，指定格 5。110 获得 +0.65 EV，样本 ΔE00 中位数 9.8205 → 0.2199。极暗图和曝光锁不适配。实跑指南命令，仅 b 写入 r1 并撤销至 r2。/ Synthetic patch check only. Tested source mismatch, partial submission, retry and guarded undo after subsequent edits. Commits are per project. |
| Mac 桥接与 CLI / Native bridge | 《雨后街角》两份临时项目，代表作饱和度 −10、对比度 +15，锁定对比度。Mac 与 CLI 的候选条目、处理后 JPEG 和色彩布局一致。/ Same recipe, plan entry, after-preview bytes and layout. Unconfirmed writes failed. A saved request replayed without another revision. |
| T12 · 合成与实拍 / Layout | 同面积色块在不同位置测得不同质心。Mac、CLI、MCP 通过同源输入分别对照。现使用与 Mac 相同的线性工作图缩放顺序再测量，CLI 旧版预览统计可能变化，完整导出流程不变。/ Measured color placement on synthetic patches. Analysis uses the Mac working pyramid before rendering. Full-size export is unaffected. |
| T06 · 系统解码 / Apple RAW | 安装包内 CLI 对 `fixtures/raw-corpus.json` 的 11 个样本逐个运行 `analyze --file … --json`，均为 `apple-raw`、`linearRaw`。JPEG 改名 ARW 返回 `embeddedPreview`。Sony α7C II +0.3 EV，Mac 与 CLI 的 512 px sRGB PNG SHA-256 均为 `b801c37fbf6f1f196d54329e252aeefef427f8652de5207caa7cd46ecf5c70d4`。/ Eleven decode checks, one matched RAW export. System camera support and the bundled helper are required for this path. No standalone cross-platform sensor decoder claim. |

主要改动 / Implementation paths — `crates/lumasway-imaging/src/{ingest/review.rs,photo_analysis.rs,photo_analysis/layout.rs,apple_decode.rs,lib.rs}`, `lumasway-color/src/spaces.rs`, `lumasway-store/src/{series.rs,lib.rs}`, CLI `main.rs`, `mcp.rs` and `e2e_cli_and_mcp.rs`, FFI library and mirrored headers, Mac `ApplePhotoSource`, `MacAppleImageDecoder`, `RustEngineBridge`, `SeriesGrade`, `ShootReport`, `ShootReviewSheet`, `AnalysisScopesView`, `InspectorSidebarView`, `SeriesGradeSheet`, `EditorViewModel`, `LookImportParityTests`, `StudioWorkflowTests`, `Tools/LumaSwayDecode.swift`, build, packaging and benchmark scripts, bilingual guides, plan and product Skill.

尚待验证的范围包括独立拍摄集的前十命中率、必留片召回、不同光线的人工返工与盲评、自动分组、跨机型色彩精度和资源预算。Mac 项目选择器与本机清单属于界面功能，CLI/MCP 显式传路径并自存请求和回执。商店沙盒、iOS 与其他平台未做本轮验证。/ Independent labels, blind preference, field rework, automatic grouping, camera accuracy and resource budgets remain open. The picker and saved local group are Mac-specific. CLI/MCP callers retain explicit paths, requests and receipts. Store sandbox, iOS and other platforms were outside this run.

**安装版性能 / Installed CLI.** 100 张合成图、每项 20 次，12 项检查通过。下表单位为毫秒，每次启动独立进程。按图检索读取已有目录，组照规划只处理 1 个 128 × 128 目标并生成预览。/ 100 generated images, 20 fresh processes per task, 12 checks passed. Retrieval uses an existing catalog. Planning includes previews of one 128 × 128 target.

| ms | 检索 / Search | 组照 / Plan | 元数据 / Metadata | 视觉 / Visual | 分析 / Analyze | 预览 / Preview | 导出 / Export |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| P50 | 9.253 | 5.617 | 9.573 | 25.065 | 38.862 | 27.035 | 16.293 |
| P95 | 9.551 | 6.020 | 9.915 | 25.593 | 41.347 | 28.599 | 18.714 |

单独对仓库 `rainy-street.jpg` 用改动前保留的本机 CLI 和安装版运行 `analyze --file … --json`，各 12 次，去掉头两次。中位耗时 75.15 → 53.95 ms。复用像素线性化结果并在工作尺寸测量。/ Local before-and-after check on one 1120 × 1400 JPEG, ten timed samples after two warmups. Includes process startup. Analysis resolution changed. This does not establish a full-resolution RAW or GPU budget.

**原生界面 / Native UI.** 安装版中文浅色，1920 × 974 窗口，790 × 570 组照弹窗。`rainy-street.jpg` 1120 × 1400，⌘1、⌘2、⌘4、⌘7 切换。色彩构图暖 47.2%、冷 2.6%，第一块面积 4.40%、位置 (35%, 42%)，与 CLI 读数按显示精度一致。极简饱和度 −10 预览后放弃，仍为 r0。修正 Finder 项目包不可选和弹窗继承深色图表外观两处问题。复测选择 `b.photoproj`，当前与候选均可见，ΔE00 15.72 → 15.72，无改动时禁用写入。此处用跨内容输入测试空操作，不用于调色质量评价。单张照片以自身检索无结果，权重默认 50%，清除后恢复分类，候选始终 1/1。已恢复图库范围与选中项。/ Installed Chinese light UI, original selection restored. Verified scope values, preview discard, the native package picker, readable sheet and disabled no-op commit. Verified self-exclusion and shortlist stability. Actual commits and replay used temporary projects via the Swift bridge and command interfaces. English, dark appearance, VoiceOver and the full manual styling matrix remain to be checked in this round.

**构建与回归 / Build and regression.** Rust 工作区 231 项通过，另行启用 Metal 对照和 RAW 元数据两项均通过。仅本机顾问配置 7 项通过。Swift Testing 157 项、XCTest 9 项通过。Clippy 严格检查通过，依赖 `block 0.1.6` 仍有未来兼容性提示。新增独立 Rust 模块通过 rustfmt，全仓 `cargo fmt --all -- --check` 仍有格式差异。正常退出后整包替换 `/Applications/LumaSway.app`，`codesign --verify --deep --strict /Applications/LumaSway.app`、目录比对、`open /Applications/LumaSway.app` 和安装版 4 张图冒烟通过。11 份 RAW 的 `analyze_photo` 与 CLI `analysis` 全字段相等。/ 231 workspace tests plus two opt-in checks passed, seven local-only checks passed, and 166 Mac tests passed. Full-tree formatting differences remain. The installed bundle matched the build, passed signature verification, launched and passed all 12 smoke checks. All eleven RAW analysis objects matched over stdio MCP and CLI.

## 2026-12-18 · 视觉模型拆解参考图 / Vision references

macOS 26.7.3 arm64，`LearnLookSheet` 复用单色来源切换与修前修后交换按钮，默认仅本机，选视觉模型后显示接收端、数据和预览张数。模型不支持图片时保留本机入口。Swift 测试涵盖单色控件、图标、Agent 与 CLI 同输入的两种模式。替身响应不代表真实模型的审美效果。 / Mac and CLI loopback verification, including model capability and unapplied preview behavior. [Research, commands and limits](../research/reference-agent.md)

**方向建议 / Direction guidance.** 同一回环服务分别返回曝光 +0.25 EV 和只有高光调低建议的空操作列表。后者仅进入对话，当前画面可继续手调，版本不变。Rust 校验 −40 → −20 的方向为调高，锁定、越界、重复和输入类型不适用的方向不会展示。 / The CLI returned a read-only direction and no operations for the advice-only case. Mac showed no active proposal in the view model. No live model assessment.

## 2026-12-18 · 修光影，留真景 / Photo editing only

macOS 26.7.3 arm64。共用检查位于 `lumasway-ai/src/photo_only.rs`，由传输适配器、CLI、FFI 和两端 Agent 调用。`cargo test --workspace --locked` 通过 255 项，Metal 和 RAW 样本两项按环境跳过。验证中英文指令、模型与接口检查，以及混合图片与配方的 JSON 和三种流式响应。MCP 继续只提供本机操作，ACP 继续只解析文字教程，均无生图工具。

`LUMASWAY_REFERENCE_STUB=<回环地址> swift test --package-path Apps/Mac` 通过，使用 `scripts/test_ios_provider_stub.py`。内置演示照片和 +0.6 EV 参考图上，输入「生成一张猫的照片」立即显示限制，不创建候选、不改版本。同一指令运行 `lumasway ai plan --project scene.photoproj --prompt "生成一张猫的照片" --out plan.json --json` 退出码 8，不写方案。单张与成对参考修图、仅方向建议仍通过。仅验证替身响应，未调用真实生图或视觉服务。

Mac and CLI rejected the same generation prompt before dispatch. The reference workflow and manual guidance remained available. Verification used local fixtures and a loopback model substitute.

## 2026-12-18 · 个人交互套餐 / Personal interactive plans

- macOS 26.7.3 arm64，Xcode 27.3，直装版。核对共享目录、Rust 鉴权与请求、CLI 和 Mac 连接选项、设置与测试文件。输入为合成密钥、固定文字和模拟 JPEG 字节，未外发用户照片。界面复核使用当前中文图库窗口，未记录尺寸，未改照片。/ Direct build, existing Chinese library window. Size unmeasured. Synthetic credentials and local HTTP fixtures only.
- `cargo test --locked -p lumasway-ai -p lumasway-cli -p lumasway-ffi` 通过 110 项。10 个套餐分别检查流式、非流式请求、客户端身份、请求字段、凭据和端点隔离。8 个允许已选默认模型接收预览，另 2 个仅文字。CLI 显示 `interactiveAppOnly`，拒绝套餐登录和无人值守推理。MCP 不提供套餐推理。/ 110 tests passed. Loopback requests cover both transport modes. The native interaction requirement is an intentional CLI and MCP exception.
- `swift test --package-path Apps/Mac --filter 'provider|Provider|AgentConnection|agentPlansKeep|swiftBridgeProControlsRagAndFastScrubBenchmark'` 通过 15 项。验证 FFI 端点、套餐切换清除图片授权。/ 15 Mac tests passed, including endpoint resolution and preview consent reset.
- `./scripts/build_macos_app.sh` 构建成功。正常退出旧版，整包替换，执行 `codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 成功。实查「更多 → 接入 AI 模型 → AI 服务商」与内置 CLI 的 `provider list --json` 均显示 10 个交互套餐，退出保留原选择。/ Installed and verified the bundle. The native menu and bundled CLI agree. No live account, quota, billing or full appearance sweep.

## 2026-12-18 · Agent 编辑区与最近方案 / Agent editor and latest steps

- macOS 26.7.3 arm64，Xcode 27.3。修改 `AgentStudioView`、`MainWorkspaceView`、`CanvasView`、`LearnLookSheet`、`EditorViewModel`、`EditorModels` 与 `AgentConnectionTests`。直接选择参考成片或修前修后，点击输入区展开编辑，Esc 保留草稿，⌘Return 发送。仅保留对比按钮，长按临时看原片。/ The expanded editor covers the workspace. The pinned step list uses the engine's preview and applied changes, shared with iOS. No changes to the CLI recipe contract.
- `swift test --package-path Apps/Mac --filter 'provider|Provider|AgentConnection|agentPlansKeep|swiftBridgeProControlsRagAndFastScrubBenchmark'` 共 15 项通过。内置示例照片和外部提案设置曝光 +0.30，核对预览、应用、清空对话、撤销以及步骤记录的保存和清除。/ Fifteen tests passed, including preview, commit, record removal and undo with a synthetic exposure proposal.
- `./scripts/build_macos_app.sh` 成功，正常退出并整包替换 `/Applications/LumaSway.app`，签名校验和启动成功。未遍历所有窗口大小和外观，未发起真实服务商请求。/ Verified installation, strict code signing and launch. No exhaustive window or appearance sweep, no provider traffic.

## 2026-12-18 · Agent 修图示例 / Agent editing examples

- Mac 直装版的快捷指令与 iOS 的按钮共用 `AppStrings.editExamples`。用场景、调整方向和需要保留的细节描述效果，输入占位文字也改用逆光人像。商店版的本地照片顾问保持原有四条示例。/ The direct Mac build and iOS share six bilingual prompts. The Mac App Store local advisor keeps its four existing suggestions.
- 场景参考 / Reading · [逆光人像 / Backlit portrait](https://lightroom.adobe.com/learn/tutorial/ba43a0d0-705d-4a25-9683-5f8f7b540173) · [夜景 / Blue hour and streetlights](https://lightroom.adobe.com/academy/genres/night/top-subjects) · [风景 / Cloud detail](https://www.adobe.com/learn/lightroom-classic/web/create-landscape-photography)。提示语按项目知识库重写，不套用样片的固定参数。/ Original prompts follow the grading guide and leave numeric settings to the individual photo.
- macOS 26.7.3 arm64，Xcode 27.3。运行 `swift test --package-path Apps/Mac --filter 'agentExamples|provider|Provider|AgentConnection|agentPlansKeep|swiftBridgeProControlsRagAndFastScrubBenchmark'`，16 项通过。新增 `AgentConnectionTests` 用中英文各六条示例验证共享 Rust 修图限制。/ All 16 checks passed, including the 12 localized requests against the edit-only guard. UI copy only, with no changes to CLI or MCP operations.
- 运行 `./scripts/build_macos_app.sh`，正常退出后整包替换 `/Applications/LumaSway.app`，通过 `codesign --verify --deep --strict`，`open` 后核对进程与内置 CLI。/ Verified installation, signature, launch and bundled CLI. No live model traffic.

## 2026-12-18 · 生成进度 / Model output

- `AgentStudioView` 的输出片段禁用文本选择。共享 `RustEngineBridge` 的可选移动端等待策略在 Mac 省略，Mac 的既有流式时限保持不变。/ The Mac progress line explicitly disables selection. Omission of the mobile wait option preserves Mac transport defaults.
- macOS 26.7.3 arm64，Xcode 27.3。运行 `swift test --package-path Apps/Mac --filter 'agentExamples|provider|Provider|AgentConnection|agentPlansKeep|swiftBridgeProControlsRagAndFastScrubBenchmark'` 的 16 项测试通过。通过 `./scripts/build_macos_app.sh` 构建后正常退出并整包更新，`codesign --verify --deep --strict /Applications/LumaSway.app` 与 `open /Applications/LumaSway.app` 验证通过。/ Verified the installed app, process and bundled CLI. No live model request or manual selection test on macOS.
