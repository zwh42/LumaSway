# iOS 验证记录 · iOS verification

[2026-12-26 · 图标、工作台与风格对照 / Studio and comparison checks](studio-workspace-verification.md)

2026-12-06 · LumaSway iOS 0.1.0 · [中文运行说明](../../Apps/iOS/README.zh-CN.md) · [English setup](../../Apps/iOS/README.md)

## 2026-12-31 · iPhone 0.1.9 (27) 送审 / App Review submission

- [图标验收 / Icon checks](studio-workspace-verification.md#glass-camera) · [更新与审核说明](../../Apps/iOS/Release/byok-0.1.9/README.md) · [发布源码](https://github.com/zwh42/LumaSway/commit/58edfb322ea7167c988593d1d7e3e94e405d0c6e). macOS 26.7.3 arm64, Xcode 27.3, iPhoneOS 27.3 SDK, minimum iOS 27.0. The four Home Screen styles were checked in Debug on the iPhone 18 Pro simulator. The AppStoreBYOK distribution IPA was inspected separately. No physical iPhone or TestFlight installation.
- 运行 XcodeGen、`xcodebuild archive`、`-exportArchive`、`verify-ipa.py --production-site`。发行签名、备案号、支持网址与两份隐私文本相符。双语支持和隐私页面均返回 HTTP 200。归档与 dSYM 的 UUID 一致。IPA SHA-256 `ac7a77a180352d56569365c097d5b45e6865851c517649055c8de5e93cd22ae1`。
- The app source and third-party dependencies were unchanged from 0.1.8. Retained its export compliance setting and mainland review disclosures. Read back both store and TestFlight localizations and review notes. Validation and review preflight reported no blockers. App Privacy publication could not be verified through the public API. At 00:36:19 UTC+8 Apple reported `WAITING_FOR_REVIEW`, `VALID` for build 27 and `AFTER_APPROVAL`. 送审回执不代表已上架。

## 2026-12-28 · iPhone 0.1.8 (26) 送审 / App Review submission

- [快速收藏与 CR3 验收 / Verification](quick-album-verification.md) · [审核与测试说明 / Review materials](../../Apps/iOS/Release/byok-0.1.8/README.md). Build 26 was accepted as `VALID`. Read back both TestFlight localizations. The device target still uses native-tls and Apple Security. Build 25 and 26 linked the same system frameworks and imported the same TLS and CryptoKit symbols. The existing export compliance setting was retained.
- 初次上传时 0.1.7 (25) 仍在等待审核。经确认撤回后，替换版本号和构建，合并 0.1.8 与 0.1.7 的中英文更新说明。审核备注与商店文案已回读，保留既有大陆审核披露。未更改定价、地区或测试人员。
- At 12:37:18 UTC+8 on 2026-12-28, Apple accepted a fresh review submission for 0.1.8 (26). Both the submission and version read back as `WAITING_FOR_REVIEW`, with build 26 `VALID` and `AFTER_APPROVAL` selected. The live iOS version at submission was 0.1.6.

## 2026-12-28 · iPhone 0.1.7 (25) 送审 / App Review submission

- [相机工具与回归 / Camera tools and regression](camera-tools-verification.md) · [发行提交 / Release commit](https://github.com/zwh42/LumaSway/commit/3ebfbf7a955cce66e2cdbd9086eb9ab4e559a57d). AppStoreBYOK 归档与导出通过。中英商店更新、审核与 TestFlight 说明已回读。保留大陆服务商授权和备案覆盖材料缺口说明，未调整地区、价格或测试人员。
- Both `asc validate` and `asc review doctor` reported zero errors, zero warnings and three informational checks. Submitted at 11:23:55 UTC+8. Apple reported `VALID` for build 25, `WAITING_FOR_REVIEW` for 0.1.7 and `AFTER_APPROVAL` for release. The live version was 0.1.6.

## 2026-12-27 · iPhone 0.1.6 (24) 送审 / App Review submission

- **归档 / Archive** · [4236a4b](https://github.com/zwh42/LumaSway/commit/4236a4b41d87f3bd5500736bfd2d7300d992e445) · macOS 26.7.3 arm64, Xcode 27.3, Rust 1.100.1, AppStoreBYOK. IPA SHA-256 `44abbca62216cdb436e8f4b134f1fc2db227a23269196caca3c3e88bd667cc57`. [校验脚本](../../Apps/iOS/Release/verify-ipa.py)核对签名包、支持页、备案号与双语隐私政策。The signed package targets iPhone only, iOS 27.0+, SDK 27.3. The asset catalog contains three opaque 1024 px icon variants.
- **编辑回归 / Editor regression** · iPhone 18 Pro Max，iOS 27.2 模拟器，AppStoreBYOK，串行执行，`ENABLE_TESTABILITY=YES`。13 项模型测试通过。12 项界面测试中首次 11 项通过，搜索后关闭风格库的事件合成超时。单独复跑原测试通过。The retry kept the same assertions. Coverage included favorite and pinned looks, rapid search, strength restoration, histogram, on-canvas adjustment, draft geometry and export. No physical iPhone was used in this run.
- **截图 / Store screenshots** · [截图测试](../../Apps/iOS/UITests/StoreScreenshots.swift)和[整理工具](../../Apps/iOS/Release/prepare-screenshots.py)独立于签名产品。旧脚本没有回应新的草稿保护提示，修正后两种语言在 iPhone 18 Pro 和 Pro Max 模拟器上均通过。用《雨后街角》对照 A01 与 L03。相机页使用索尼 α7C II 样片与 JPEG 经模拟器回环 FTP 接收。The 24 native screenshots passed local validation and Apple readback for count, order, file size, checksum and processing. The two sizes were 1206 × 2622 and 1320 × 2868. The archive SHA-256 is `db034c16f4f7116ad9c9e741d55e340cfb124a120297036ddade0cda0322f7f8`.
- **审核 / Review** · [中英文说明](../../Apps/iOS/Release/byok-0.1.6/README.md)及 TestFlight 说明均已回读。保留大陆服务商授权及备案材料缺口说明。未修改地区、价格、隐私标签、声明或测试人员。The previous build and the iOS system TLS configuration were checked before retaining the export declaration. The public API reported zero errors, warnings or blockers. Three informational checks concerned SDK, iPad coverage and privacy publication. The archive confirmed SDK and device family. The [public listing](https://apps.apple.com/us/app/lumasway-photo-editor/id6844073233) displayed the existing privacy label. Web-only permit declarations were not reverified.
- **Apple 回读 / Readback** · 2026-12-27 14:49:56 UTC+8 已提交。Build 24 `VALID`, version `WAITING_FOR_REVIEW`, `AFTER_APPROVAL`. The live version at submission was 0.1.5.

## 2026-12-26 · iPhone 0.1.5 (23) 送审 / App Review submission

- **发布包 / Archive** · [64f87f2](https://github.com/zwh42/LumaSway/commit/64f87f20e37325128a785ba859ae52718922d366) · macOS 26.7.3 arm64, Xcode 27.3, Rust 1.100.1. SHA-256 `097661001be1ebd6b979bc4e2151b09d559de6999bf152b8de1154ef94c9acf5`.
- **构建 / Build** · [AppStoreBYOK](../../Apps/iOS/project.yml), iPhone only, iOS 27.0+, SDK 27.3. XcodeGen, `xcodebuild archive`, `-exportArchive`, `verify-ipa.py --production-site`. 签名证书与构建 22 一致，备案号、支持网址及中英文隐私文本与本地生产站点配置匹配。
- **模拟器 / Simulator** · iPhone 18 Pro, iOS 27.2, AppStoreBYOK, `ENABLE_TESTABILITY=YES`, serial `xcodebuild test`. [Six EditorTests and two UI tests](style-review-verification.md) passed on a fresh simulator. 未做真机或 TestFlight 安装测试。
- **审核说明 / Review notes** · [0.1.5](../../Apps/iOS/Release/byok-0.1.5/README.md). 保留大陆模型授权与备案覆盖材料缺口说明。Storefront availability and provider declarations were unchanged.
- **预检 / Preflight** · `asc validate` and `asc review doctor` reported no blockers. Validation returned 0 warnings and 3 informational checks. Both support and privacy pages returned HTTP 200 in both languages. 网页会话不可用，未单独复核网页端隐私发布状态及许可声明。No changes to App Privacy answers.
- **Apple 回读 / Readback** · 18:37 UTC+8, `WAITING_FOR_REVIEW`, `AFTER_APPROVAL`, build 23 `VALID`. 中英文商店更新说明和 TestFlight 测试说明均已回读，未新增测试人员。Submission does not establish availability.

## 2026-12-20 · iPhone 0.1.4 (22) 送审 / App Review submission

- **发布包 / Distribution** · `Apps/iOS/project.yml` 将 AppStoreBYOK 构建号由 21 改为 22。macOS 26.7.3 arm64, Xcode 27.3, iPhoneOS 27.3 SDK, minimum 27.0. Ran XcodeGen, `xcodebuild archive`, `xcodebuild -exportArchive` and `Apps/iOS/Release/verify-ipa.py`. Checked the signing certificate against build 21, filing number, production URLs and both policy hashes. IPA SHA-256 `7b8e6196a30425d4f628829d4c64d7ad63e42226cb3e07b67b956c45bd16cf22`.
- **模拟器 / Simulator** · iPhone 17, iOS 27.2. AppStoreBYOK with `ENABLE_TESTABILITY=YES`, serial `xcodebuild test`. Four passes covering the rainy-street sample and reopening, model tip and dismissal, mainland provider selection and preview confirmation, and disabled external services for an unknown storefront. No live model or physical device test. CLI and MCP do not expose the iPhone home screen.
- **预检 / Preflight** · `asc validate` reported 0 errors, 0 blockers, four URL warnings and one unverifiable App Privacy status. Direct HTTPS GET returned 200 for both support and both privacy pages. The online policies include a version note distinguishing 0.1.2 from 0.1.3 and later. Verified both locales for store and TestFlight notes, 16 existing store screenshots and one new review PDF. No new tester invitations.
- **Apple 回读 / Readback** · 2026-12-20 14:55 CST (UTC+8), `asc review submit` and `asc versions view --include build` confirmed 0.1.4 (22), `VALID`, `WAITING_FOR_REVIEW`, `AFTER_APPROVAL`. 0.1.3 (20) was available at submission. 175 territories checked, CHN available. Mainland documentation gaps were disclosed in the [review materials](../../Apps/iOS/Release/byok-0.1.4/README.md). No availability or legal declarations changed. Release records updated in both Release READMEs, china.zh-CN.md, byok-0.1.4 and this log.

## 2026-12-20 · 首页接入大模型 / Home model setup

**模拟器 / Simulator** · macOS 26.7.3 arm64, Xcode 27.3, iPhone 17 on iOS 27.2, deployment target 27.0. Ran `xcodebuild test` with the LumaSway scheme, serial tests and the local Rust wrapper described below. Five UI checks passed. Storefronts are simulator fixtures. No live credentials, external inference, physical device or store upload.

- Debug · `testLibraryModelTipOpensProviderPickerAndCanBeDismissed` 用模拟美国店面和中文界面从首页直达服务商，选择 DeepSeek 后关闭设置，关闭提示并重启，确认提示不再出现，齿轮仍打开普通设置。`testAgentRequiresSetupAndOffersExamplesWithoutConnecting` 复测编辑器接入。另用内置 rainy-street.jpg 的重复导入查看中英文布局及英文最大辅助字号。
- Debug · `testMainlandStorefrontFixedServicesAndExplicitPreview` entered from the home tip with CHN, checked five fixed providers and confirmed the tip disappeared after saving the one-time-key configuration. Both send previews were cancelled. `testUnknownStorefrontHidesBYOKAndIgnoresSavedService` and AppStore with `ENABLE_TESTABILITY=YES` running `testAppStoreBuildHasNoAgentTransport` verified that the tip stays hidden when external providers are unavailable.
- 文件 / Files · Apps/iOS/Sources/LumaSwayApp.swift, Apps/iOS/UITests/EditorUITests.swift, both iOS READMEs, both ios-app-design and ai-providers-and-subscriptions guides and this record. This iOS shortcut reuses the existing provider picker. No provider, credential, CLI or MCP behavior changed. Ran `python3 scripts/verify_provider_catalog.py` and `python3 scripts/verify_repo.py`.

## 2026-12-20 · 首页导入与项目菜单 / Home layout

**模拟器 / Simulator** · macOS 26.7.3 arm64, Xcode 27.3, iPhone 17 on iOS 27.2, minimum 27.0. Used the Debug command below with destination `LumaSway Home QA` and selected `LumaSwayUITests/EditorUITests` cases. Eight UI runs passed across seven cases. No physical device or camera transfer was tested.

- 常规字号使用下节 12 个 rainy-street.jpg 测试项目。复测最近 10 项、主按钮与设置的位置、四个快捷入口、文件名点击和曝光工具。另跑 `testMoreImportsGroupsAdvancedOptionsWithoutDuplicatingWireless` 和 `testWirelessImportIsVisibleBesidePhotoImport`，确认「更多」只有文件夹预选、相册 RAW 原片和恢复项目，「无线导入」直接打开接收页。在空模拟器核对首次打开时的原片提示。
- With `xcrun simctl ui <UDID> content_size accessibility-extra-extra-extra-large` and `TEST_RUNNER_IOS_ACCESSIBILITY_WORKFLOW=1`, both Chinese and English camera entry checks passed. The first English run tapped a menu item while trying to dismiss the menu. The revised test checks the receiver before opening More. `testRecentProjectCardsKeepThumbnailsAndMenusInsideTheirColumns` passed with `TEST_RUNNER_IOS_QA_RECENTS_LAYOUT=standard` and `accessibility` using two copies of the JPEG with long English and Chinese filenames. Both menus opened the correct confirmation and Cancel preserved the projects.
- 文件 / Files · Apps/iOS/Sources/LumaSwayApp.swift, UITests/{EditorUITests, CameraTransferUITests, StoreScreenshots}.swift, bilingual iOS README, Release/review-notes.md, ios-app-design, ios-editor-interaction and this record. The layout and picker shortcuts are iOS-only. CLI/MCP project, review and rendering behavior is unchanged.

## 2026-12-20 · 首页最近项目 / Continue editing

**模拟器 / Simulator** · macOS 26.7.3 arm64, Xcode 27.3, iPhone 17 on iOS 27.2, deployment target 27.0. Ran selected tests with `xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -configuration Debug -destination 'platform=iOS Simulator,name=LumaSway Recents QA' -parallel-testing-enabled NO LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools" CODE_SIGN_IDENTITY=-`. Six tests passed, including the final reopen check with `test-without-building`. No physical device tested.

- 在独立模拟器中复制内置 rainy-street.jpg 项目及缩略图，建立 recent-1.photoproj 至 recent-12.photoproj，manifest.json 修改时间逐项递减一小时。将 12 至 2 的项目目录名按此顺序编码为 JSON 数组，以 Data 写入 ios.review.shortlist.v1。设置 `TEST_RUNNER_IOS_QA_RECENTS_LIMIT=1` 运行 `EditorUITests/testContinueEditingLimitsEachFilterWithoutLimitingReview`。左上角无「修图」，全部显示 1–10，候选显示 2–11，选片仍有 12 项。候选标签显示已保存的总数。另测从首页导入、重新编辑及打开曝光滑块，设置按钮可点。
- `EditorUITests/testEditEntryOpensToolsFromSampleAndRecentProject`, `ReviewUITests/testLockAndSaveShortlist`, both `ReviewTests` cases and `EditorPerformanceTests/testClosingOneProjectUpdatesLargeLibraryWithoutRescanning` covered reopening, saved picks, read-only review, import retries and a 1,501-project refresh. The cap applies only to the iOS home grid. Review uses the full library. CLI and MCP have no home grid and retain their existing project operations.
- 改动文件 / Files · Apps/iOS/Sources/LumaSwayApp.swift, Apps/iOS/UITests/EditorUITests.swift, both iOS READMEs, both ios-app-design guides and this record.

## 2026-12-19 · 国区 Agent 候选版 / Mainland BYOK candidate

**开发验证 / Development evidence** · macOS 26.7.3, Xcode 27.3, iPhone 17 simulator on iOS 27.2, minimum iOS 27.0. This is a source change after submission of 0.1.2 (18). No upload, store change, live key, paid request or physical device. [上架复核](../../Apps/iOS/Release/china.zh-CN.md) · [使用步骤](../research/ios-byok.zh-CN.md) · [Workflow](../research/ios-byok.md)

- **地区 / StoreKit fixtures** · 在专用模拟器运行 LumaSway scheme，使用 ENABLE_TESTABILITY=YES，关闭并发。AppStoreBYOK 下 CHN 仅有 deepseek、volcengine、bailian、glm、kimi，只有后两者允许附图。测试 testMainlandStorefrontPolicy、testStorefrontAndBYOKProfiles 覆盖固定地址、默认模型、账号资格、跨区密钥标识、国际目录 27 项和无效地区。TEST_RUNNER_LUMASWAY_TEST_STOREFRONT=CHN 下 testMainlandConnectionRejectsForeignAndStaleSettings 验证旧配置、伪造图片能力、OAuth、模型发现、授权记忆及改写草稿均不能绕过限制。商店切换事件和 Face ID 尚待真机验证。
- **界面 / Simulator UI** · testMainlandStorefrontFixedServicesAndExplicitPreview selects the DeepSeek summary-only preset, then GLM. It checks one-time entry and the default-off permission. With the bundled rainy-street JPEG, the review sheet reports zero and one attachment in sequence. Both sends are cancelled with no key entered. The attachment count now has an explicit accessibility value. The international preview flow and unknown-storefront denial passed. AppStore passed testAppStoreBuildHasNoAgentTransport.
- **替身 / Loopback** · Debug 使用 scripts/test_ios_provider_stub.py，模拟器访问 127.0.0.1。验证摘要、显式附图、参考图、凭据隔离、草稿变更、授权撤销、失败及 504 超时重试。国区固定端点没有为测试开放回环例外。此结果不证明五个平台的真实模型、授权、计费或网络可用性。
- **共享内核 / Parity** · cargo test --locked -p lumasway-ai -p lumasway-ffi passed 72 + 8 tests. Two CLI/MCP integration cases checked read-only Agent preview equivalence and catalog/auth isolation. Four catalog_mcp tests passed. scripts/prepare_ios_export_parity.py generated a manifest from target/debug/lumasway with rainy-street.jpg, +0.35 EV, contrast +12, curves and color grading. testAppExportsMatchCLIReferenceBytes matched all eight export hashes. The same recipe contract, renderer and validation remain available through CLI and MCP. StoreKit, Keychain, consent sheets and attachment selection are iPhone-specific.
- **改动范围 / Files** · iOS Sources/{ProviderConfiguration, LumaSwayApp, EditorSheets, AgentSecurity, AgentPrivacyView, ChatPanel, EditorModel}.swift，EditorTests.swift，EditorUITests.swift，双语 README 与 PrivacyPolicy，Release/china.zh-CN.md 及 Release/site/build.py。共享改动包括 knowledge/provider-catalog.json、scripts/verify_provider_catalog.py、lumasway-ai/src/catalog.rs、lumasway-ffi/src/lib.rs、RustEngineBridge.swift 和 EditorModels.swift。同步两种语言的 ai-providers-and-subscriptions 与 ios-byok。双语 BYOK 站点和本机版站点均以 --draft 在本地生成，未发布。

## 2026-12-19 · 强度调节与按钮状态 / Strength and action availability

**iOS 模拟器 / Simulator** · Xcode 27.3，iOS 27.2，最低版本 27.0。使用随包《雨后街角》JPEG 和本机教程示例。未用真机、线上推理或付费账户。Changes cover iOS `EditorModel.swift`, `LooksPanel.swift`, `ChatPanel.swift`, `ToolPanels.swift`, `StudioControls.swift`, `EditorTests.swift`, `EditorUITests.swift` and both iOS READMEs. [Mac mask checks](macos-ui-verification.md#mask-refresh)

- **复现与修复 / Reproduction and fix** — A01 首次预览后依次改为 80%、35%、65%。修复前，每次新帧到达前「应用风格」都被禁用，帧到达后恢复。Agent 的应用、保存也受影响。After the first preview, the buttons track the selected plan and its effective changes. Apply, Save and Crop check the latest recipe on tap. A superseding edit cancels the pending action. Unchanged looks and 0% strength stay disabled.
- **回归 / Regression** — `xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` 分组运行 24 项 EditorTests 和 6 项 EditorUITests。覆盖滑块与画布、手动参数、色轮、旋转裁切、对比、撤销、导入风格、教程和方案交接。The tests check availability between frames, the Apply button’s frame after three slider moves, immediate look commit at 42%, saving at 25% and applying at 75% with matching Agent steps. The first Before & After presentation also opens with the pair option selected.
- **CLI 对照 / Parity** — 同一 JPEG 分别新建项目，运行 `lumasway preset apply --project sample.photoproj --preset ins-oat --strength 0.5`，再用 `leiter-umbrella` 重复。Exported sRGB PNGs at `--max-edge 320` matched iOS `testFeaturedLooksCommitHalfStrengthAndUndo` byte for byte (SHA-256 prefixes `cb0378080624` and `3093d5da442c`). 仅改原生交互和预览刷新，CLI 与 MCP 没有对应的按钮状态。未修改配方、渲染顺序或历史契约。

## 2026-12-18 · 手填密钥跨启动复用 / Manual keys after relaunch

**开发版 / Development only** — macOS 26.7.3, Xcode 27.3, iOS 27.2 iPhone 17e simulator. Files include iOS `EditorSheets.swift`, `EditorTests.swift`, `EditorUITests.swift`, Mac `AppStrings.swift`, `RustEngineBridge.swift`, `ProviderKeySessionTests.swift`, bilingual iOS readmes and provider guides.

- **iOS 模拟器 / Simulator** — On a fresh dedicated simulator, ran AppStoreBYOK with `TEST_RUNNER_ISOLATED_MANUAL_KEY_UI=1` and `xcodebuild test -parallel-testing-enabled NO -only-testing:LumaSwayUITests/EditorUITests/testSavedManualAPIKeySurvivesRelaunchWithoutSending`. 随机生成测试值，手动输入并保存，结束进程后重新启动。设置显示已保存，密钥留空再次保存，打开测试 JPEG 后进入发送确认页，无需重填。取消发送，删除密钥，再次启动后确认已移除。The Agent preferences contained only provider, endpoint, model and eligibility. Eight selected AppStoreBYOK unit tests passed, including model changes at the same endpoint and isolation between providers. No inference, photo upload, real credentials or hardware biometric test.
- **Mac 系统钥匙串 / Local Keychain** — `LUMASWAY_TEST_LOCAL_KEYCHAIN=1 swift test --package-path Apps/Mac -c release --filter manualKeyPersistsAcrossSessionsInLocalKeychain` ran with eight related tests. Real Keychain, synthetic random values and an isolated random .invalid endpoint. Cleared session memory, reopened the store, verified endpoint isolation, replacement and deletion. Mac 在查找已存密钥时只查询属性，系统需要用户交互时保留连接，读取仍须系统允许。
- **范围 / Scope** — Native Keychain UI only. CLI and MCP retain existing credential resolution. CLI 的独立凭据文件与 iPhone、Mac 钥匙串互不复制。No change to recipes, image processing or model requests.

## 2026-12-18 · 保持登录 / Restoring saved connections

**开发版 / Development only** — macOS 26.7.3, Xcode 27.3, iOS 27.2 simulators, minimum 27.0. 未使用真实账户、用户密钥或付费推理。No physical-device biometric verification or store submission.

- **改动 / Files** — Rust AI `auth_store.rs`, `oauth.rs`, AI and CLI tests, FFI and both C headers, shared Swift bridge, Mac provider session, connection state and settings, iOS `AgentSecurity.swift`, `EditorSheets.swift`, `ProviderConfiguration.swift`, tests, bilingual guides, readmes and privacy resources.
- **模拟器 / Simulator** — `xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` selected five Debug cases on iPhone 18 Pro and five AppStoreBYOK cases on iPhone 17e. Covered settings restoration without tokens in preferences, isolated Keychain or missing-passcode rejection, endpoint binding, image capability and consent. Three AppStoreBYOK UI cases passed. 保存一次性模式后强制退出并重开，保留服务商，在发送前仍需输入密钥。另验证 OpenRouter 和 Hugging Face 登录可取消。Local-only AppStore build passed.
- **模拟续期 / Synthetic OAuth** — `cargo test --locked --workspace -- --test-threads=1` passed 247 with two Metal/RAW skips. Loopback responses covered token rotation and preservation when no replacement was issued. Eight selected Mac release tests passed with isolated preferences and an injected credential store. 五个并发请求仅续期一次，模拟断网后旧条目仍可重试，删除后无法再恢复登录。No real provider refresh or inference tested.
- **跨进程 / CLI** — In a temporary `LUMASWAY_AUTH_FILE`, ran `lumasway auth login --profile huggingface --api-key-stdin --json`, then status, logout and status in separate processes. Mode 0600, authenticated then signed out, no synthetic secret in output. GUI Keychain and local authentication have no CLI equivalent. MCP adds no login or token tools. 仅涉及登录状态，无图像和配方变化。

## 2026-12-18 · 新增授权途径 / Additional model connections

**开发版 / Development only** — macOS 26.7.3, Xcode 27.3, iOS 27.2 simulators, minimum 27.0. 未改动已送审的第 17 号构建。AppStoreBYOK source now allows 17 fixed destinations in eligible regions. Build 17 still has 14. No live account, billable inference or photo uploads were used for this change.

- **改动 / Files** — `knowledge/provider-catalog.json`, validator, AI catalog, OAuth, security and transport, CLI, FFI and C headers, shared Swift bridge and models, Mac connection settings, iOS provider settings, authorization, tests, localized policy, iOS READMEs, both provider guides and iOS BYOK notes. No MCP login or credential export tool. 供应商目录和中英文文档同步维护。
- **公开端点实测 / Live public metadata** — No credentials or project. Ran `lumasway provider models --profile NAME --json` in an isolated environment and `testPublicGatewayListsWithoutCredentials` on iPhone 18 Pro with `TEST_RUNNER_LUMASWAY_QA_PUBLIC_LISTS=1`. Both returned Hugging Face 106, Vercel 423 and OpenCode Console 95 after filtering. Counts can change. The three default IDs advertised image input. Photo permission stayed off. 模型列表仅证明服务公开声明的能力，无法证明某个账户有调用权限。
- **模拟器 / Simulator** — `xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` passed six selected Debug tests and four AppStoreBYOK hosted tests plus three UI tests on iPhone 17e. Verified device code form, public ID requirements, cancellation, one-time mode, OpenRouter and mainland storefront restrictions. Local-only AppStore built. 未在真机完成账号授权。
- **替身与凭据 / Synthetic credentials** — `cargo test --locked --workspace -- --test-threads=1` passed 247 with two existing Metal and RAW skips. Loopback device and token responses exercised client and scope binding and rejection of an alternative resource URL. Unit tests covered denial, expiry, slow-down, wrong verification hosts, incorrect scope and free-model filtering. Four Mac Swift release tests passed. CLI verified isolated stdin login, status, logout, missing client ID and OIDC environment status. `python3 scripts/verify_provider_catalog.py` and `python3 scripts/verify_repo.py` passed. 未注册发布方的公开 OAuth 应用。No distributor client ID was registered. Live device grant, account access and billing remain unverified.

## 2026-12-18 · 照片预览授权 / Photo preview consent

**模拟器与回环替身 / Simulator and loopback only** — macOS 26.7.3, Xcode 27.3, iOS 27.2, minimum iOS 27.0. 未接入真实服务商，未上传新版本。No live provider account, physical device or App Store submission in this pass.

- **范围 / Scope** — iOS `ProviderConfiguration`, `EditorSheets`, `ChatPanel`, `EditorModel`, `AgentSecurity`, tests, localized policy, READMEs and provider guides. Mac `EditorModels`, `EditorViewModel`, `AgentConnections`, `AgentStudioView`, `SettingsAndExportSheets` and tests. Shared `lumasway-ai/src/{lib,transport}.rs` and `scripts/test_ios_provider_stub.py`. 老设置默认关闭预览。模型或端点改变会清除授权。Existing settings default to off. Provider flags and model-name heuristics alone cannot authorize image input.
- **iOS** — `xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` passed 17 selected Debug EditorTests on iPhone 18 Pro. AppStoreBYOK on iPhone 17e passed two EditorTests and two UI tests covering DeepSeek disabled, GLM initially off, opt-in, attachment confirmation, send review, cancellation and a one-time key. 本地版 AppStore 构建通过。The local-only build succeeded.
- **跨入口 / Parity** — `python3 scripts/test_ios_provider_stub.py`, `docs/planning/ios-prototype/rainy-street.jpg`, Ollama-compatible loopback and `ios-qa`. iOS and release CLI `ai plan` with `QA summary` sent no image. With `QA preview` and explicit permission, both sent one JPEG without EXIF. CLI without `--allow-media-to ollama` or with an unlisted model returned `ERR_POLICY_REFUSED` (8) without sending a completion. 未增加 MCP 上传入口。No new MCP media action.
- **检查 / Checks** — `cargo test --locked --workspace -- --test-threads=1` passed 243 with the two existing hardware/corpus skips. Three focused Mac Swift release tests passed. Mac appearance and live provider model lists were not visually verified. 真机与服务商的实际模型可用性须另行验证。

## 2026-12-18 · Agent 密钥保护 / Agent key protection

**开发验证 / Development only** — macOS 26.7.3, Xcode 27.3, iOS 27.0 minimum. 本轮使用合成凭据，未修改手机上的 0.1.1 (17)，未上传新版。Synthetic credentials only. The installed production app and submitted build 17 remain unchanged.

- **范围 / Scope** — `Apps/iOS/Sources/{AgentSecurity,AgentPrivacyView,ChatPanel,EditorModel,EditorSheets,LumaSwayApp,ProviderConfiguration}.swift`, iOS tests, project settings, localized permission and privacy text, both READMEs, Mac Swift bridge and C headers, `crates/lumasway-{ai,ffi,cli}`, Cargo dependencies, provider catalog, validator and both provider guides. 旧钥匙串条目必须在设置中主动升级。Legacy items require an explicit upgrade in Settings.
- **模拟器 / Simulator** — iPhone 18 Pro and 17e, iOS 27.2. Selected `xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` runs passed 15 Debug EditorTests and 4 AppStoreBYOK EditorTests. Seven AppStoreBYOK UI cases passed across runs including the corrected one-time consent test, the privacy shield and lock, region restrictions and bilingual OpenRouter cancellation. The local-only AppStore configuration built successfully. 模拟器不能证明生物识别硬件有效。应用先主动验证身份，再通过钥匙串访问控制读取。The simulator did not reliably enforce the access control for a direct query. The app also requires successful LocalAuthentication before protected reads.
- **回环替身 / Loopback** — `python3 scripts/test_ios_provider_stub.py`, `docs/planning/ios-prototype/rainy-street.jpg`, `QA summary`. CLI `project create` and `ai plan --json` with custom and custom-anthropic matched iOS on `light.exposure = 0.25` without a photo attachment. No synthetic key was found in CLI output or the project. Debug `ProviderRecoveryUITests` on port 11434 passed with HTTP 200, 429, 200. 取消重试没有发包，再次发送须重新输入。Cancelling the retry issued no request. Sending again required a fresh key.
- **共享实现 / Shared checks** — `cargo test --locked --workspace -- --test-threads=1` passed 242 tests. Two existing Metal and RAW corpus tests were ignored. Without credentials, `lumasway provider openrouter-limits --json` returned `ERR_AUTH_FAILED` (4). iOS access controls are device-specific. CLI uses its own credentials and MCP has no key export API. 钥匙串操作仅在 iOS 界面验证，CLI 使用自己的凭据。OpenRouter limits were tested with substitute data only. No live billing or token issuer was exercised.
- **真机部分验证 / Partial hardware run** — iPhone 12, iOS 27.2.1, isolated development bundle `com.lumasway.agentsecureqa`. Session expiry and legacy isolation, paste rejection and bounded history passed. The protected read test stalled. iOS then reported an installation in progress and timed out on cleanup. 测试包可能留在设备上。仍需在真机核验系统验证、旧密钥升级与回滚、锁屏和生物特征变更。The test bundle may remain installed. Recheck authentication, migration and rollback, lock and enrollment changes on hardware before release.

## 2026-12-18 · iOS 0.1.1 (17) 已送审 / Submitted

- [送审资料 / Review materials](../../Apps/iOS/Release/byok-0.1.1/README.md) · Xcode 27.3, iOS 27.0 minimum, AppStoreBYOK, iPhone. Distribution IPA SHA-256 `6efbf7e9d8b0e55d6a9242aa5886ed83ceafd364a7dfc39f005618ecd27265e3`. Verified the signature, provisioning profile, privacy files and exclusion of test resources with `verify-ipa.py` and a separate archive check.
- 第 17 版通过 Apple 构建处理后，撤回第 10 版，核对中英文更新说明及新版审核附件。提交前 `asc validate` 无错误、警告或阻塞项。Read back the iOS version and submission at 2026-12-17 16:43 UTC. Build 17 was waiting for review with automatic release after approval. See [hardware results](#iphone-glm-live) for the full run and targeted retests.

<a id="iphone-glm-live"></a>

## 2026-12-18 · iPhone 12 直连智谱 / Live GLM on hardware

**实网 / Live provider** — 本轮补齐 [12 月 17 日的模拟器和回放记录](#agent-control-coverage) 中的真机联网缺口。macOS 26.7.3, Xcode 27.3, iPhone 12, iOS 27.2.1, deployment target 27.0. An isolated development app used the real StoreKit check, Wi-Fi, the preset `glm` endpoint and `glm-4.6v`. First access failed with iOS error −1009. Selecting WLAN only in the test app’s permission sheet restored connectivity. 通过已配对设备连接传入一次性加密凭据，每次调用读取后立即清理测试钥匙串，测试结束确认无残留。未将密钥存入常用 App。

**输入与断言 / Inputs and assertions** — 临时 Hosted XCTest 从 `AgentQualityTests.swift` 扩展，用 `xcodebuild test -scheme LumaSway -destination "platform=iOS,id=$DEVICE_UDID" -parallel-testing-enabled NO -only-testing:LumaSwayTests/AgentQualityTests/testPhoneLive` 在独立测试工程运行。通过 `EditorModel.prepareAgentRequest` 和 `send` 发起请求，使用 [街景 JPEG](ios-prototype/README.md) 与指定 Sony α7C II APS-C ARW。16 组显式目标在真机首次实网运行全部匹配，共 202 个独立 ID。各组验证单项开关、50% 和 100% 预览、提交、导出解码、撤销重做与原片校验。另有 [20 条中英文自然语言用例](../../fixtures/ios/agent-quality-cases.json) 首轮均通过方向和提交检查。Only the vision case sent a scrubbed JPEG preview. The 16 parameter groups and 20 bilingual requests used summaries. The test covered recipe controls and the editing pipeline. It made no changes to the personal photo library and included no human assessment of aesthetics. The one-off harness is outside the project. For the retained bilingual test, see the [QA instructions](../../Apps/iOS/README.md).

**失败与复测 / Regression and retest** — 首轮 Debug 测试中，另加的带图指令「用第1个局部图层，柔和径向蒙版提亮中心0.3EV，同时压低全局高光，增加轻微胶片光晕。」两次都缺少 `film.halation`。修正 `crates/lumasway-ai/src/lib.rs` 的提示与 `edit_scope.rs` 的参数限制，区分暖色光晕和高光柔光。第 16 版通过带图测试，但复跑胶片组时两次遗漏品红。对明确列出 ID 的输入保留等权的原始参数表，仅在自然语言需要时补充解释。Added the Rust regression test `film_glow_uses_specific_controls_and_respects_locks` and bilingual examples in the provider guides. An AppStoreBYOK hosted test on build 17 passed on the first attempt with radial exposure +0.3 EV, highlights −20 and halation +20. The independent bloom-only request returned exactly `film.bloom=12`. All 11 film parameters, including magenta, passed the repeated end-to-end checks. The other 15 groups and the 20 language cases were verified in the full run, not rerun on build 17.

**安装 / Installation** — `xcodebuild -configuration AppStoreBYOK CURRENT_PROJECT_VERSION=17 ENABLE_TESTABILITY=NO` with local development signing. Verified the signature, excluded the fixture and test bundles, then ran `xcrun devicectl device install app`, `device process launch`, `device info apps` and `device info processes`. 常用包 `com.lumasway.ios` 从 0.1.1（14）原位升级至 15，复测后升至 17，确认进程运行。测试包和 UI Runner 已卸载。仅本机安装，未上传商店。See the [desktop regression record](macos-ui-verification.md#iphone-glm-live).

<a id="agent-control-coverage"></a>

## 2026-12-17 · Agent 修图控件与智谱实测 / Agent control coverage and live GLM

**范围 / Scope** — Xcode 27.3, iOS 27.0 minimum, iPhone 17e Simulator 27.2, iPhone 12 on 27.2.1 and macOS 26.7.3. 共用配方目录有 202 项，每类输入适用 200 项。JPEG 和完整 RAW 各有两个专属白平衡控件。文件导入、相册权限、保存和发布由用户控制。The 202 IDs are recipe parameters, including grouped controls for a single edit. Imported assets must already belong to the project. Offline advice and storefront eligibility retain their existing limits.

- **实网 / Live GLM** — 使用智谱开放平台 `glm-4.6v`。CLI `ai plan` 按目录分 16 组指定合法目标值，逐一对比返回值，202/202 匹配。对每组执行 `recipe apply --dry-run` 和 `preview --max-edge 720`。另测自然语言，发现修复源点、目标点及边框单位有歧义，补充提示词后复测得到指定坐标、方形相框及 4% 留边。Explicit targets test reachability. Unconstrained prompts can still choose a different operation or strength. Review the preview before committing.
- **iOS 实网 / Live simulator** — [生成的街景 JPEG](ios-prototype/README.md)，经逐次授权发送一次去元数据的预览和 [20 条中英文摘要请求](../../fixtures/ios/agent-quality-cases.json)。20/20 通过方向检查、渲染、提交及原片校验。The additional vision request produced a valid candidate. A temporary test harness supplied and removed the simulator credential. No personal photo or RAW original was sent. Automated direction checks do not grade photographic quality.
- **模拟器替身 / Loopback** — [复跑步骤](../../Apps/iOS/README.zh-CN.md) · [Instructions](../../Apps/iOS/README.md). Run `xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -destination "id=$SIMULATOR_UDID" -parallel-testing-enabled NO -only-testing:LumaSwayTests/AgentQualityTests/testEveryApplicableAgentControl` with the local fixture and `TEST_RUNNER_AGENT_QA_RAW=1`. The test contrasts the IDs in the actual model prompt with the Swift schema using the JPEG and pinned Sony α7C II APS-C ARW. 检查操作开关、半强度和全强度预览、反转蒙版、LUT、提交、导出、撤销、重做和原片不变。回归覆盖 104 项宿主测试，32 项条件跳过，零失败。另分轮通过 4 项常规 UI 测试、2 项中英文大字号测试和 1 项限流后重新授权测试。Set the simulator to `accessibility-large` before enabling the two opt-in text-size tests.
- **iOS 实网配方回放 / Simulator replay** — 将 16 组智谱结果按输入类型合并，用临时回放服务将已解析的蒙版引用还原为模型使用的编号。JPEG 200 项、RAW 200 项均通过上述全目录测试，另以仓库原有本地服务独立复跑通过。The temporary replay used the same LUT content, project-local mask 1 with inversion, and the supplied test artist string. No second provider charge for replay.
- **真机 / Physical device** — 用独立开发签名包运行 20 条离线中英文样例、历史重开、手动接续、蒙版和 CSP 往返，4 项测试通过。另用临时 XCTest 回放实网生成的 17 项街景配方，验证提交、撤销、重做和导出。The phone ran a replay without credentials. No live provider request on hardware. The temporary app was uninstalled, leaving the regular app intact. At 1400 px the PNG matched the Mac session, CLI export and MCP preview, SHA-256 `4346aecba907013c91a61bd394dc57806a411510f987c29acda06082c151a1ec`.
- **涉及文件 / Implementation** — `lumasway-ai` (lib, edit_scope, transport), `lumasway-store` (mask inventory), CLI, MCP, FFI, shared `EditorModels.swift`, iOS `EditorModel.swift`, `ChatPanel.swift`, `AgentQualityTests.swift`, `scripts/test_ios_provider_stub.py`, [Mac 验收](macos-ui-verification.md#agent-control-coverage), bilingual provider and iOS guides, and the LumaSway skill. 参考 [智谱 JSON 输出](https://docs.bigmodel.cn/cn/guide/capabilities/struct-output)、[OpenAI 工具定义](https://developers.openai.com/api/docs/guides/function-calling)及 [Anthropic 工具描述](https://platform.claude.com/docs/en/agents-and-tools/tool-use/define-tools)，按输入筛选控件，写明单位、范围和组合示例，由本地校验资源与配方。Only the tested GLM profile/model pair opts into JSON mode.

## 2026-12-17 · 直接保存到照片与对比栏 / Save to Photos and comparison controls

- **改动 / Scope** — `EditorSheets.swift` 将「保存到照片」和「生成导出文件」固定在底部。保存时才请求添加权限，直接将现有渲染文件交给 PhotoKit。更新 `ReleaseInfo.plist`、两套中英文权限说明与隐私文案、审核备注、iOS 使用说明及界面测试。The export icon in `EditorView.swift` now points down. `PhotoCanvas.swift` passes the histogram binding to `CaptureInfoButton.swift`. The comparison row has four controls and the optional RGB overlay is off by default.
- **真机 / Device** — iPhone 12, iOS 27.2.1, Xcode 27.3, iOS 27.0 minimum. Ran `xcodebuild test` on the [generated JPEG](ios-prototype/README.md) with a separate development bundle and enabled the fixture launch flag only in that copy. `testChineseExportPrioritizesPhotosAndKeepsFileActions` and `testChineseEditorWithHistogram` passed together after scoping Done to the navigation bar and tapping the switch at its trailing edge. Verified both buttons, Files and Share, switching JPEG to PNG clears the previous output, and the relocated histogram works. 未写入真机个人相册。移除测试包后，用本地工作区 AppStoreBYOK 开发签名构建 0.1.1 (14)，关闭测试入口，检查签名和样片排除。通过 `xcrun devicectl device install app` 从 13 原位升级，验证启动及进程。
- **模拟器 / Simulator** — iPhone 17e, iOS 27.2, Debug. On the isolated test bundle, set `xcrun simctl privacy <device> grant photos-add <bundle>` and run `testSaveToPhotosWithSimulatorAccess` with `TEST_RUNNER_IOS_QA_PHOTOS_ADD=grant`. Repeated with `revoke` for both values. 两条路径均通过。允许时确认新增一张照片，拒绝时仍能生成文件。取消文件选择后重新打开、编辑历史与重开测试通过。
- **跨端 / Parity** — Imported `rainy-street.jpg` via `lumasway project create` and exported revision 0 with `lumasway export --project <project> --out <file> --format jpeg --color-space srgb --quality 92`. Full-size JPEG in the simulator Photos library matched byte for byte, SHA-256 `4162d4205c22d17d46fb073e878b23cf86385506fa7d58743bd6e6d1470ee01a`. 相册权限与写入仅适用于 iOS，CLI/MCP 沿用原有文件导出，Rust 渲染和配方未变。未实测其他格式写入相册。
- **辅助功能与回归 / Accessibility and regression** — At accessibility-large, the pinned controls stayed tappable while settings scrolled. Reopened and cancelled the Files picker twice. Crop and export across formats and cancellation followed by retry passed. 模拟器测试结束后已恢复原字号。
- **本机 / Mac** — `./scripts/build_macos_app.sh` built 0.3.2. Replaced the complete app at `/Applications/LumaSway.app`, verified `codesign --verify --deep --strict`, launched with `open` and confirmed the running process and bundled CLI version. `python3 scripts/verify_repo.py` passed.

## 2026-12-17 · iPhone 连续编号预设带 / Coded look strip

- **范围 / Scope** — `Apps/iOS/Sources/LooksPanel.swift` 移除分类菜单和快捷入口。A01–A10、B01–B10 后接 C–L 系列。个人风格保留名称，内置风格在配方详情展示原名。Updated ChatPanel, EditorTests, EditorUITests, StoreScreenshots, the iOS readmes, bilingual grading guides and changelog. This display order and numbering are specific to iPhone. The original IDs, rendering, Mac gallery, CLI and MCP remain unchanged. A01 maps to `ins-oat` and B01 to `leiter-umbrella` for the parity check below.
- **模拟器 / Simulator** — Xcode 27.3, iOS 27.2, iPhone 18 Pro, Debug, same Rust wrapper and [generated JPEG](ios-prototype/README.md) as below. Ran `xcodebuild test` for 4 EditorTests and 3 EditorUITests. All passed. Checked 68 unique ordered codes, user names, editable controls, half-strength exports and undo, canvas gestures, scrolling across A and B, recipe names, changes and apply. 对缩短后的面板复测 `testContinuousLookStripUsesCodesAndKeepsTheRecipeName` 和 `testLookFilmstripShowsRecipeAtPreviewStrength`。两项均通过。检查界面截图，内置缩略图仅显示编号。
- **真机 / Device** — iPhone 12 (27.2.1), minimum iOS 27.0, AppStoreBYOK development signature. Updated via `xcrun devicectl device install app` from build 11 to 12 and then to 0.1.1 (13) with tighter panel spacing. Verified code signatures, installed version, launch and running process. 真机验证仅覆盖更新和启动，未提交商店。
- **本机 / Mac** — Rebuilt with `./scripts/build_macos_app.sh` after the strip changes, quit normally, replaced the whole 0.3.2 bundle and verified `codesign --verify --deep --strict /Applications/LumaSway.app` and `open /Applications/LumaSway.app`. The installed CLI still lists 68 presets.

## 2026-12-17 · INS 风与摄影师 / Insta and Photographers

- **范围 / Scope** — `knowledge/grading-styles.json` 保留原有 48 款及顺序，新增两组各 10 款。[学习指南](../guides/color-grading-first-principles.zh-CN.md#featured-looks) / [Guide](../guides/color-grading-first-principles.md#featured-looks). The recipes reference public work and tutorials. No third-party images, presets or LUTs were imported. Updated iOS LooksPanel, EditorTests and EditorUITests, shared AppStrings, Mac PresetsGalleryView and RustBridgeTests, contract catalog tests, bilingual readmes, architecture, grading, portable looks and Mac guides, and CHANGELOG.
- **真机 / Device** — Xcode 27.3, iOS 27.0 minimum per [Apple releases](https://support.apple.com/en-us/100100). Built AppStoreBYOK with the existing development team, `CURRENT_PROJECT_VERSION=11` and `LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools"`. Verified the signature. Used `xcrun devicectl device install app` on the paired iPhone 12 (27.2.1), checked 0.1.1 (11) over (10) and verified launch and process. 本地开发签名更新，未更改商店送审包。真机仅验证安装和启动。
- **模拟器 / Simulator** — iPhone 18 Pro, iOS 27.2, Debug. Ran `xcodegen generate --spec Apps/iOS/project.yml` and `xcodebuild test` with scheme LumaSway, the same local Rust wrapper, `CODE_SIGN_IDENTITY=-` and parallel testing disabled. The default Homebrew toolchain lacks the iOS target standard library. The wrapper built it locally. Two hosted tests (testBuiltInLooksAreAttributedAndExposeManualControls, testFeaturedLooksCommitHalfStrengthAndUndo) and three UI tests (testFeaturedLooksSwitchPreviewAndApply, testLookCategoriesFilterTheFilmstrip, testLookFilmstripShowsRecipeAtPreviewStrength) passed. 覆盖新增缩略图、分类切换、配方来源、手调入口、强度、单次应用与撤销。
- **跨端 / Parity** — Used the [generated JPEG fixture](ios-prototype/README.md), SHA-256 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`. Created fresh portable projects. `lumasway preset list --json` returned 68 entries. Applied each new ID at 1.0 and exported 20 distinct PNGs with the original bytes unchanged. For `ins-oat` and `leiter-umbrella`, repeated with `lumasway preset apply --project <project> --preset <id> --strength 0.5` and MCP `apply_preset` with matching presetId and strength. Each saved one revision. `lumasway export --project <project> --out <file> --format png --color-space srgb --max-edge 320 --quality 92` matched iOS editor session exports byte for byte. SHA-256 in order, `cb0378080624218b3b8b3262c070fc92c6e27a17b6f0a49df84629477fb21007` and `3093d5da442c3ff12ae4b449ab1394e1d898f4177e52a3a71af1d39c99d37328`. 同图对照仅覆盖合成街景，未对真实人像或 RAW 做审美盲评。iPhone 快捷入口为原生界面，CLI 和 MCP 按同一 ID 调用。
- **本机 / Mac** — macOS 26.7.3 arm64. `cargo test --locked -p lumasway-contract -p lumasway-ai` passed 70 tests. `swift test --package-path Apps/Mac --filter 'presetGallery|swiftBridgeProControlsRagAndFastScrubBenchmark|monochromeSelection|studioSymbols'` passed five. Mac coverage includes gallery search, bridge data, symbols and appearance logic. No full visual sweep of the Mac editor. Rebuilt 0.3.2 with `./scripts/build_macos_app.sh`, quit normally, replaced the complete app, passed `codesign --verify --deep --strict /Applications/LumaSway.app` and confirmed the process after `open /Applications/LumaSway.app`. Installed CLI returned 68 presets in 12 categories. `python3 scripts/verify_repo.py` passed.

## 2026-12-16 · iOS 0.1.1 (10) 已送审 / Submitted

- **发行 / Release** — Apple accepted submission `4c45a16e-619d-41ea-a4e1-e5115ced4649` at 15:58:03 UTC. iOS build 10 VALID, WAITING_FOR_REVIEW, AFTER_APPROVAL. The 174 existing available territories are unchanged. China mainland still reports ICP_NUMBER_MISSING and CANNOT_SELL. No macOS listing changes. App Store notes, descriptions and [review PDF source](../../Apps/iOS/Release/byok-0.1.1/README.md) now cover the actual 14 endpoints. Signing, privacy source hashes, support URL and filing number verified with verify-ipa.py. asc validate returned zero errors and zero warnings. The API cannot check privacy label publication. The web readback for this listing showed Data Not Collected. Provider requests use user credentials directly, with no vendor SDK or app relay.
- **改动 / Files** — Apps/iOS/project.yml, Sources/{EditorSheets,ProviderConfiguration}.swift, Tests/EditorTests.swift, UITests/EditorUITests.swift, both release readmes, docs/guides/ai-providers-and-subscriptions and docs/research/ios-byok in English and Chinese. Search supports names, aliases, sites, models, multi-word terms and host names. Switching issuer requires an explicit tap. New distribution configuration rejects arbitrary hosts and previously saved ineligible profiles. Eligible users must confirm that they are adults and authorized for the selected service. No birth date is requested.
- **真机 / Device** — Xcode 27.3, iOS 27.0 minimum. Installed build 10 from the development-signed archive on iPhone 12 (27.2.1), launched and confirmed the running process via devicectl. No paid API call or personal photo upload.
- **模拟器 / Simulator** — iPhone 17 Pro, iOS 27.2. Signed AppStoreBYOK xcodebuild test. All six UI tests passed including mainland restrictions, both languages, OpenRouter cancellation, “moonshot global” and a synthetic issuer switch. The old custom-host Keychain test correctly hit a rejected profile. Re-ran all seven selected hosted tests using a supported fixed endpoint and a synthetic test credential, with zero failures. This checks local behavior, not vendor availability.
- **跨端 / Parity** — The release filter, age/eligibility confirmation, search, and Keychain UI are iOS distribution features. Rust catalog, model request contract and CLI/MCP profiles stay unchanged. Provider and repository verification scripts passed. Logs and review receipt in target/ios-release/release-1216/b10.
- **本机更新 / Local Mac** — 2026-12-17 CST. Rebuilt 0.3.2 with `./scripts/build_macos_app.sh`, replaced `/Applications/LumaSway.app`, verified with `codesign --verify --deep --strict` and confirmed the running process after `open`.

## 2026-12-16 · iOS 0.1.1 (9) 发布准备 / Release candidate

- **来源 / Inputs** — Xcode 27.3, iOS 27.0 minimum. AppStoreBYOK build 9 supersedes build 8. Changes in Cargo.lock, crates/lumasway-ai/Cargo.toml and src/transport.rs, Apps/iOS/UITests/StoreScreenshots.swift, the provider guides and [release materials](../../Apps/iOS/Release/byok-0.1.1/README.md). The screenshot test positions the current tutorial proposal instead of searching for an obsolete chat message.
- **真机 / Device** — Installed the development-signed archive on iPhone 12 (27.2.1) using devicectl. Confirmed version 0.1.1 (9), launched and checked the running process. Paid inference was not tested. No private photo, prompt or API key was transmitted.
- **模拟器 / Simulator** — iOS 27.2, iPhone 17 Pro and Pro Max. Both locales passed StoreScreenshots with the JPEG fixture and the Sony ARW loopback camera fixture. Apple reports 16 COMPLETE screenshots. Five signed hosted tests passed for storefront, catalog, key isolation, setup and request consent. An unsigned simulator run failed at Keychain access. The build 9 simulator FFI fetched the OpenRouter public model list without a real credential.
- **跨端 / Parity** — Only iOS uses native-tls with Apple Security.framework. No embedded rustls, ring or OpenSSL transport was found in the build 9 dependency tree. The signed IPA references SSLHandshake and SecTrust. Desktop and CLI keep their existing transport. No recipe, pixel, CLI or MCP change. cargo test -p lumasway-ai --locked passed 50 tests. cargo fmt --check still reports existing differences in auth_store.rs, lib.rs, oauth.rs and transport.rs outside the new connector. verify_provider_catalog.py --check-live checked 24 endpoints for reachability only.
- **商店 / Store** — The Apple API reported VALID, usesNonExemptEncryption=false and a successful dry run. Review notes, attachment, localized metadata and support policy were verified. App Store Connect web readback shows the shared privacy label is published as Data Not Collected. Assess the third-party integrations against that label before release. China mainland safety and AIGC declarations both show valid, with AIGC set to No. The ICP field is unset. No review submission in this step. CHN remains unavailable with ICP_NUMBER_MISSING. App-specific filing number confirmed in the Alibaba Cloud iOS record. The signed IPA, production site and 0.1.0 (5) signing certificate were checked. Local receipts in target/ios-release/release-1216.
- **本机 / Mac** — Both verification scripts passed. ./scripts/build_macos_app.sh rebuilt 0.3.2, the entire installed bundle was replaced, codesign --verify --deep --strict /Applications/LumaSway.app passed, and open launched the installed binary. Both language pairs and the production health document matched the staged files byte for byte.

## 2026-12-16 · 逐步撤销、滑动对比和 Agent / Undo, split view and Agent setup

- **改动 / Files** — `Apps/iOS/Sources/{EditorModel,EditorView,EditorSheets,PhotoCanvas,ToolPanels,ChatPanel,LumaSwayApp,ProviderConfiguration}.swift`, `Tests/{EditorTests,AgentQualityTests,EditorPerformanceTests}.swift`, `UITests/{EditorUITests,ProviderRecoveryUITests,StoreScreenshots}.swift`, both privacy resource sets, release copy, iOS readmes, design, provider and BYOK guides.
- **手调 / Manual** — The prior history saved one group on Done. Toolbar arrows now undo and redo draft operations across tools, with a drag grouped from touch down to release. A new edit clears draft redo. Cancel discards this draft. Done saves one project revision and clears the temporary step stacks. 草稿步骤只在当前编辑会话内保留，保存后仍按版本撤销。画布分界线左侧保留原片色调，构图与右侧同步。原片按钮仍可查看完整原图。Split never changes the recipe.
- **真机 / Physical** — Xcode 27.3, iPhone 12, iOS 27.2.1, target 27.0, `xcodebuild test` with isolated testable AppStoreBYOK and a QA-only device JPEG launch argument. 16 hosted tests passed using the project fixture `rainy-street.jpg`. Includes grouping 50 exposure updates, reset, redo branching, crop/rotation alignment, history and rejection of the legacy mock profile. 通过本轮连续的真机界面复测，覆盖调参、曲线、撤销重做、拖线时曝光不变、横屏、未设置密钥时的 Agent 入口。No personal photo, production key or paid request used.
- **模拟器 / Simulator** — iPhone 17e, iOS 27.2, Debug. Checked BYOK onboarding, missing-key and mainland storefront behavior. `python3 scripts/test_ios_provider_stub.py` plus `TEST_RUNNER_IOS_PROVIDER_CATALOG_STUB_URL` exercised two local substitutes. Chat Completions and Anthropic Messages passed with synthetic keys and per-request approval. 本机替身结果不代表任何厂商账号实测。旧版规则方案仅通过测试代码直接调用 Rust 生成，不作为用户的 Agent 选项。
- **跨端 / Parity** — Draft steps, split gestures, Keychain setup and this entry gate belong to iOS. CLI/MCP and Mac retain their existing transports and saved-revision history. Rust operation order, render units and exported data are unchanged. 命令行可用原有配方及版本撤销，不模拟触控。No Apple model integration in this build. [Apple availability](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models) · [地区和配置 / Availability](../research/ios-byok.zh-CN.md).
- **安装 / Installed** — `AppStoreBYOK`, `ENABLE_TESTABILITY=NO CURRENT_PROJECT_VERSION=7`, signed with the development team. Removed temporary QA apps and updated `com.lumasway.ios` in place from 6 to 7 via `devicectl`. Verified launch, process and absence of the bundled JPEG. 未提交商店。Rebuilt macOS v0.3.2 with `./scripts/build_macos_app.sh`, quit the old instance, replaced the complete app in Applications, verified with `codesign --verify --deep --strict /Applications/LumaSway.app`, reopened with `open /Applications/LumaSway.app` and confirmed the process. 中英文指南、服务目录与仓库脚本均已复核。

## 2026-12-16 · 真机交互复测 / Device interaction follow-up

- **范围 / Scope** — [交互依据](../research/ios-editor-interaction.zh-CN.md) · [Research](../research/ios-editor-interaction.md). `Apps/iOS/Sources/{LumaSwayApp,CameraImportSheet,EditorView,EditorModel,ToolPanels,Toolbox,CurveTool,TouchEditors,MobileAnalysis}.swift`, `project.yml`, `Tests/{EditorTests,CameraImportTests}.swift`, `UITests/EditorUITests.swift`, both iOS readmes and design notes.
- **真机 / Device** — Xcode 27.3, iPhone 12, iOS 27.2.1, minimum 27.0. Ran selected `xcodebuild test` and `test-without-building` cases with AppStoreBYOK and testability enabled under temporary QA bundle identifiers. A QA-only copy enabled the simulator JPEG launch argument on device. No personal photos were used in this round. 本轮仅使用测试文件，自动化使用独立容器。
- **编辑 / Editor** — 12 hosted tests passed with `rainy-street.jpg`, including 63 changes to contrast, warmth and tint followed by immediate commit, 200 curve point moves, crop, history and Agent handoff. 7 distinct UI tests passed across reruns. These covered the import shortcut and absence of a sample button, draft retention and search, Edited and single-value reset, stable Done position and saving one revision, landscape access, RGB channel changes, repeated drag and double-tap deletion. 改用系统双击手势后复测曲线通过。真机 6.2 秒录屏共检查 340 帧，对比度滑动期间「完成」按钮深色背景保持稳定。Dimming used to track preview frame arrival. Manual Done now commits the newest parameter plan after validation.
- **无线导入 / Wireless** — Six hosted tests passed on device, including loopback active and passive FTP, JPEG (1120×1400), Sony α7C II ARW (4608×3072 linear RAW), partial transfer, reconnection and restoring auto-lock. 传输与恢复测试使用真机回环，索尼原片来自固定语料。Mac → iPhone 实际联网重试返回 `needsWiFi`，未取得可用 Wi-Fi IPv4 地址。The external sender could not connect. This run did not verify over-the-air transfer from a Mac or a camera.
- **跨端 / Parity** — iOS controls, draft grouping, system gestures and Wi-Fi entry only. Rust rendering, normalized point coordinates, the 32-point channel limit, CLI and MCP contracts are unchanged. 后两端可使用已有配方操作，本轮没有新增触控或系统导入对应命令。未重新验证付费模型调用。No paid model calls.
- **安装 / Installation** — iPhone build 4 → 6, development-signed `com.lumasway.ios`, AppStoreBYOK with `ENABLE_TESTABILITY=NO CURRENT_PROJECT_VERSION=6`. Verified signature and absence of the test JPEG, installed in place with `devicectl`, launched and checked the running process. 已移除临时 QA 容器，原应用原位更新，无商店上传。
- **本机 / Mac** — Rebuilt v0.3.2 with `./scripts/build_macos_app.sh`, replaced the complete bundle, ran `codesign --verify --deep --strict /Applications/LumaSway.app` and `open /Applications/LumaSway.app`, then verified the running executable. 已正常退出旧版，安装后确认启动。目录和仓库校验均通过。

## 2026-12-16 · 首页、曲线与自带密钥 / Import, curves and BYOK

- **范围 / Scope** — `Apps/iOS/Sources/{LumaSwayApp,EditorView,ToolPanels,Toolbox,CurveTool,ChatPanel,EditorSheets,EditorModel,ProviderConfiguration}.swift`, `Apps/iOS/project.yml`, `Tests/EditorTests.swift`, `UITests/{EditorUITests,ReviewUITests,ProviderRecoveryUITests,StoreScreenshots}.swift`, Mac `ToneCurveEditing.swift`, `ToneCurveEditorView.swift` and `RustBridgeTests.swift`, `knowledge/provider-catalog.json`, `crates/lumasway-ai/src/{lib,security}.rs`, `scripts/{prepare_ios_export_parity,test_ios_provider_stub,verify_provider_catalog}.py`. Updated both READMEs, guides, design notes, changelog, release metadata and review notes. [调研](../research/ios-byok.zh-CN.md) · [Research](../research/ios-byok.md).
- **模拟器 / Simulator** — Xcode 27.3, arm64, iOS 27.2, minimum 27.0 per [Apple release history](https://support.apple.com/en-us/100100). Ran `xcodegen generate --spec Apps/iOS/project.yml` then `xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -destination 'platform=iOS Simulator,name=LumaSway Parameter QA' -configuration AppStoreBYOK ENABLE_TESTABILITY=YES -parallel-testing-enabled NO test` with selected cases, local `LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools"` and a loopback stub. 3 hosted + 3 UI passed. `AppStore` passed 3 UI checks. 核对居中选片、左侧文件、无试用入口、重新编辑、工具搜索、曲线加点拖动与删除、通道切换、单次提交、中文服务商列表、模拟 CHN 及纯本机版无入口。Checked library layout, reopening, tool search, direct curve gestures, channel switching, one revision, Chinese BYOK setup, simulated mainland and local-only restrictions. Repeated thumbnails are QA imports of `rainy-street.jpg`.
- **本机替身 / Loopback substitute** — Run `python3 scripts/test_ios_provider_stub.py` and set `TEST_RUNNER_IOS_PROVIDER_CATALOG_STUB_URL` to the printed loopback URL. `AppStoreBYOK` 7 hosted checks passed on rerun, including `testChatCompletionsWithKeychainAndConsent` and `testAnthropicModelDiscoveryAndConsentWithLoopbackSubstitute`. 仅用合成密钥。首次负例被 Rust 整份拦截，已将异常回显和正常模型发现分开测试。通过钥匙串隔离、发送授权、无图请求、预览不改历史、商店地区和曲线单次提交检查。Synthetic credentials only. The Rust engine rejected the whole credential-echo response. Separate cases now cover rejection and normal discovery. Verified key isolation, consent, summary-only requests, no implicit commit, storefront gating and single curve revision.
- **跨端 / Parity** — `python3 scripts/prepare_ios_export_parity.py --cli target/debug/lumasway --out /tmp/export-parity.json`, stage its output under `Documents/LumaSway QA` and run `testAppExportsMatchCLIReferenceBytes`. 8 exports matched byte-for-byte including curves on the 27.2 simulator. `cargo test --locked --workspace -- --test-threads=1` covered CLI and MCP. `swift test --package-path Apps/Mac` passed. CLI `provider list --json` exposes the same 29 profiles. iPhone 手势、系统选择器、钥匙串、商店地区及构建开关仅属平台交互。CLI 与 MCP 复用归一化配方和渲染，CLI 单独配置凭据。Gestures, picker, Keychain and distribution checks are platform-specific. CLI and MCP share recipe coordinates and rendering. CLI credentials are configured separately.
- **网络 / HTTP** — `python3 scripts/verify_provider_catalog.py --check-live` returned 4 HTTP 401 and 20 HTTP 404 on unauthenticated HEAD requests. 仅验证 24 个地址可达，未验证真实账号、模型、费用或服务授权。Reachability only. No real keys, provider billing or live inference tested. `xcodebuild -configuration AppStoreBYOK -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO build` passed with the same project and scheme. 未真机实测、签名上传或提审。No physical-device, real StoreKit account, signing or submission evidence.
- **本机安装 / Local installation** — macOS 26.7.3 arm64, `./scripts/build_macos_app.sh` built v0.3.2. Replaced the full bundle at `/Applications/LumaSway.app`. `codesign --verify --deep --strict /Applications/LumaSway.app` and `open /Applications/LumaSway.app` succeeded. Verified the running executable and bundled CLI catalog `2026.12.15` (29 profiles, 15 advisories). 已更新并确认签名、进程及内置 CLI。另在全新 iPhone 17 模拟器复核中文空项目库，已无样片入口。Fresh iPhone 17 simulator also verified the empty Chinese library.

## 2026-12-06 · 基线 / Baseline

| 验证标签 / Evidence | 输入与环境 / Inputs and environment | 结果 / Result |
| --- | --- | --- |
| iOS 18 模拟器 / Simulator | iPhone SE (3rd generation), iOS 18.5, Xcode 27.2, macOS 26.6.2 arm64 | 9 项通过。中英文编辑入口、Agent 方案预览和应用、前后对比、手调、历史、撤销重做、导出与续编。 / Nine tests passed across English and Chinese editing, Agent review and apply, comparison, manual editing, history, undo and redo, export, and project reopening. |
| iOS 26 模拟器 / Simulator | iPhone 17e, iOS 26.5, Xcode 27.2, macOS 26.6.2 arm64 | 同一套 9 项测试通过。另以辅助功能中等字号复测中文编辑和直方图。通过系统照片选择器导入 HEIC，应用展示 `HEIC`，项目原片哈希与选片输入一致。 / The same nine tests passed. Also checked Chinese editing and histogram with Accessibility Medium text and imported a HEIC using the system photo picker with matching original hash. |
| ProRAW 单样片 / One real RAW fixture | 清单中的 iPhone 12 Pro DNG，原文件 SHA-256 `e91e77a4533ed7cce551d83330676ea5c47dd5e55fb38adda7819366afdbdfc2` / Pinned iPhone 12 Pro DNG | 模拟器 `apple-raw` / `linearRaw`，有效像素超过 1000 万，项目重开尺寸与哈希一致。 / The simulator reported `apple-raw` and `linearRaw`, with over 10 MP and matching dimensions and hash on reopen. |
| ORF 单样片 / One ORF fixture | 清单中的 Olympus E-M10 Mark III ORF，原文件 SHA-256 `11d90cbb564ad2c660c7a8d5d81d99c2c018aa27fdec45ed6c461fa5d24f942b` / Pinned Olympus ORF | iOS 26.5 模拟器 `apple-raw`，有效像素超过 1000 万，项目原片哈希一致。 / The simulator reported `apple-raw`, over 10 MP, and a matching original hash. |
| HEIC 方向合成样片 / Synthetic HEIC orientation | [orientation.heic](../../fixtures/ios/orientation.heic)，64 × 48，上红下蓝。 / Red upper half and blue lower half. | Apple 解码后方向正确，重开后保留原片字节。 / Orientation and original bytes survived decode and reopen. |
| 本地 HTTP 替身 / Local HTTP substitute | `/v1/models`、摘要及显式附图请求。 / Model discovery, summary and explicit media payloads. | 摘要请求无图片，附图请求只有一张无 EXIF 的 JPEG。模型响应进入 Rust 校验与应用，应用前项目版本保持 0。 / Summary contained no image, explicit media contained one EXIF-free JPEG, and no revision changed before apply. |
| CLI / iOS 同核对照 / Shared renderer parity | 演示 JPEG，版本 3，全尺寸 sRGB JPEG，质量 92。 / Sample photo, revision 3, full-size sRGB JPEG, quality 92. | 字节一致。 / Byte-identical. SHA-256 `06d4c143be519808d08b93d1d0f7e8d79fecea5ee22ba5cbab35a238a8b0456f`. |
| Apple Silicon 主机 / Host | `cargo test --locked --workspace`；macOS Swift 桥接回归。 / Rust workspace and Mac Swift bridge. | 通过。 / Passed. |
| iPhone Release 构建 / Device Release build | Xcode 27.2 和本机 Apple Development 描述文件。 / Local Apple Development profile. | 构建签名成功。iPhone 无线安装和状态查询超时，真机运行与性能数据待测。 / Built and signed. Wireless install and status queries timed out. On-device execution and performance remain pending. |

真实服务的 API 行为及商业服务可用性需要使用对应账户验证。本地替身只证明客户端传输、图片授权边界和配方闭环。RAW 证据来自已核对的 ProRAW 和 Olympus ORF。完整厂商矩阵和设备内存性能仍须分别验证。

Live-provider behavior requires credentials for the corresponding accounts. The substitute verifies client transport, image consent, and recipe application. RAW evidence comes from verified ProRAW and Olympus ORF files. Full vendor coverage and device memory performance are tracked separately.

## 上架候选验证 · Store candidate verification

| 验证 / Check | 2026-12-06 结果 / Result |
| --- | --- |
| 发送同意和回归 / Consent and regression | iOS 18.5 与 iOS 26.5 模拟器各通过 10 项测试，无跳过。未经同意、改变消息或追加照片后原同意失效。通过替身验证合法同意后的摘要请求、标记为 AI 生成的候选和无 EXIF 的附图请求。 / Ten tests passed on each runtime with no skips. Requests without consent or with changed text or attachments were blocked. Loopback verified the approved summary request, generated candidate and EXIF-free preview path. |
| 商店截图 / Store screenshots | iPhone 17 Pro 和 iPhone 17 Pro Max 上各通过两个语言的截图流程，共 12 张原生 PNG。验证 1206 × 2622 与 1320 × 2868，并确认无透明通道。 / Twelve native PNG screenshots passed the two-locale capture and store dimension checks. |
| 发布签名 / Distribution signing | Xcode 27.2 导出 Apple Distribution 签名的 `com.lumasway.ios` 0.1.0 (1)。核对 iPhone 设备范围、签名、匹配的 App Store 描述文件、隐私清单和双语政策，取出实际签发证书的公钥与 SHA-1。 / Xcode exported an Apple Distribution IPA. Verified iPhone scope, matching provisioning profile, signature and bundled privacy resources. Extracted the signer’s public key and SHA-1. |
| 支持站点 / Support site | 本地环回通过六个 HTTP 入口。Pixort 现有 HTTPS 服务仍可访问。阿里云预部署、正式域名和 ICP 申报未完成。 / Six local HTTP routes returned 200. The existing Pixort HTTPS service remained reachable. Alibaba Cloud staging, formal DNS and ICP filing remain pending. |
| 提交和真机 / Submission and hardware | App Store Connect 尚无对应商店记录，IPA 尚未上传 TestFlight。配对 iPhone 的再次无线安装超时。 / The store record and TestFlight upload are pending. Another attempt to install wirelessly on the paired iPhone timed out. |

上架材料、验证脚本与阿里云运行手册见 [上架准备](../../Apps/iOS/Release/README.zh-CN.md)。本机构建、截图和证书取证位于 `target/ios-release/`，XCTest 结果位于 `target/ios-verification/`。

## 导入与延迟响应回归 · Import and late-response regression

2026-12-06，iOS 18.5 与 26.5 模拟器各通过 13 项回归测试，无跳过。导入可取消或在失败后重试。测试确认取消的导入不写入项目库，丢弃晚完成的导入只清理项目副本和缩略图。延迟替身依次复现用户停止和提交手动编辑两种情况。停止后保留原输入并丢弃迟到回复，基准变化后的方案显示为过期且不能应用。

On iOS 18.5 and 26.5 simulators, 13 regression tests passed on each runtime with no skips. A cancelled import left the library ready to retry. The loopback substitute held responses until after Stop and after a manual revision change. Stop restored the draft and ignored the late response. A response based on the previous revision stayed stale and could not be applied.

扩展 RAW 测试读取固定样片清单，对 6 份已校验输入比较本地项目原片 SHA-256、解码器、来源类型、预览亮度跨度和重开前后的预览字节。样片覆盖 Sony A7 IV ARW、Canon EOS R6 Mark II CR3、iPhone 12 Pro ProRAW、两种 Nikon Z f NEF 和 Olympus E-M10 Mark III ORF。iOS 18.5 上 Nikon 高效率样片以 `apple-embedded-preview` 打开为 1600 × 1067，iOS 26.5 上以 `apple-raw` 打开为 6048 × 4032。清单中剩余 4 份样片下载超时，尚待验证。真机首帧、内存、热态与滑块延迟仍要单独采集。

The expanded RAW test checks the stored original hash, decoder, source classification, preview luminance span, and preview bytes before and after reopening. Six fixtures cover Sony ARW, Canon CR3, Apple ProRAW, two Nikon NEF variants, and Olympus ORF. Nikon High Efficiency opens as a 1600 × 1067 embedded JPEG on iOS 18.5 and as a full 6048 × 4032 RAW on iOS 26.5. Downloads for the remaining four fixtures timed out. First-frame latency, memory, thermal state, and slider responsiveness still need physical-device measurement.

取证结果 / Evidence bundles in `target/ios-verification/`: `raw-fallback-ios18.xcresult`, `raw-fallback-ios26.xcresult`.

含导入恢复和 RAW 降级修复的发布候选已由 Xcode 27.2 重新导出。包位于 `target/ios-release/app-store-raw-fallback/LumaSway.ipa`，已通过签名、描述文件和包内隐私清单核验。实际发布证书与上一候选一致。

The new candidate includes import recovery and the RAW fallback. The signed IPA passed signature, provisioning and bundled privacy checks. Its distribution certificate matches the previous candidate.

## 完整 RAW 样片与曲线 · Complete RAW corpus and curves

固定清单中的 10 份样片均已通过 SHA-256 检查。iOS 18.5 和 26.5 模拟器均验证了导入、原片哈希和重开预览字节。其余 8 份样片在两个系统上均走完整 RAW 解码。

| 有系统差异的样片 / Fixture | iOS 18.5 | iOS 26.5 |
| --- | --- | --- |
| Nikon Z f High Efficiency NEF | 内嵌 JPEG / Embedded JPEG, 1600 × 1067 | RAW, 6048 × 4032 |
| Fujifilm X-T5 lossless compressed RAF | 内嵌 JPEG / Embedded JPEG, 1600 × 1067 | RAW, 7728 × 5152 |

RGB 与单通道曲线使用与渲染次序一致的输入分布。主曲线输入保留上游调色，单通道输入再计入同一草稿中的主曲线。集成测试检查改变主曲线后红通道输入直方图确实变化，主曲线与红通道一起写入单一修订。

All ten pinned fixtures passed their SHA-256 checks, and both simulators verified import, stored hashes and matching preview bytes after reopening. The curves test verifies that the red-channel input histogram reflects the staged master curve and that both channels commit in one revision.

最新签名候选位于 `target/ios-release/app-store-curve-panel/LumaSway.ipa`。配对 iPhone 的设备连接再次超时，真机性能与生产服务商的测试仍待完成。 / The signed candidate includes the curve panel and RAF fallback. The paired iPhone still timed out. Physical-device performance and live-provider tests remain pending.

iOS 18.5 与 26.5 的完整回归各通过 15 项测试，无跳过。iOS 26.5 独占模拟器的完整复测通过，先前的运行器中断单独保留。 / Both simulator suites passed 15 tests with no skips. The exclusive iOS 26.5 rerun passed, and the earlier runner interruption is recorded separately.

取证结果 / Evidence bundles in `target/ios-verification/`: `curve-panel-ios18.xcresult`, `curve-panel-control-ios18.xcresult`, `curve-panel-exclusive-ios26.xcresult`.

## 拖动性能与导出一致性 · Interactive preview and export parity

连续调整测试以约 10 ms 间隔提交 32 次曝光变化，并模拟 SwiftUI 取消上一轮绘制请求。旧版实测在松手前显示 0 帧。现版最多执行一次绘制，期间只保留最新待绘制值，手势内持续更新。松手后以最终配方重新绘制，完成前不能提交错版预览。

The continuous-edit test sends 32 exposure changes about 10 ms apart and cancels the previous view task. The baseline showed zero frames before release. The updated scheduler keeps one render in flight and replaces pending work with the latest change. The settled frame is rendered from the final recipe before Apply becomes available.

Release 配置，以同一份 6000 × 4000 Canon EOS R6 Mark II CR3 测量。预览使用最长边 768 px，开启直方图，弃去最初两次预览后统计 30 次。峰值为模拟器测试进程的 RSS。首帧耗时包含从文件导入生成初始预览的过程。真机拖动延迟、内存和热态仍需实测。 / Release simulator measurements use one 24 MP Canon CR3, a 768 px preview with histogram, and 30 samples after two warmups. RSS is the test process peak. First-frame time includes import. These measurements leave the physical-device budgets open.

| 环境 / Run | 导入到首帧 / First frame | 预览 p50 / p95 | 24 MP Display P3 TIFF16 | Peak RSS |
| --- | ---: | ---: | ---: | ---: |
| iOS 26.5 基线 / Baseline | 1952 ms | 41.3 / 53.0 ms | 333 ms | 1129 MiB |
| iOS 26.5 更新后 / Updated targeted run | 1713 ms | 6.2 / 6.2 ms | 181 ms | 1135 MiB |
| iOS 26.5 完整复测 / Updated suite | 1679 ms | 6.1 / 23.6 ms | 224 ms | 1199 MiB |
| iOS 18.5 完整复测 / Updated suite | 1535 ms | 6.2 / 6.2 ms | 163 ms | 1104 MiB |

同一内置 JPEG 使用同一份曝光、对比和裁切配方，以最长边 640 px 导出。iOS 18.5、iOS 26.5 与同源码构建的 macOS CLI 在 JPEG、PNG、WebP、TIFF16 × sRGB、Display P3 的 8 种组合中逐字节一致。 / The bundled JPEG, shared recipe and 640 px export produced the same bytes in the iOS app and macOS CLI for all eight format and color-space combinations.

两套系统各通过 17 项 Release 回归和 1 项专门的 CLI 一致性用例。更新后的 IPA 位于 `target/ios-release/app-store-live-preview/LumaSway.ipa` 并通过本地发布签名校验。 / Each runtime passed 17 Release regressions and one targeted CLI parity case. The updated IPA passed local distribution verification.

取证结果 / Evidence bundles in `target/ios-verification/`: `performance-baseline-ios26.xcresult`, `continuous-preview-baseline.xcresult`, `performance-updated-ios26.xcresult`, `interactive-preview-ios18.xcresult`, `interactive-preview-ios26.xcresult`, `export-parity-ios18.xcresult`, `export-parity-ios26.xcresult`.

## Agent 失败恢复与重新授权 · Agent recovery and fresh consent

以本地 OpenAI 兼容替身注入鉴权拒绝（401）、限流（429）、服务暂不可用（503）、网关超时（504）和无效方案。每种情况均验证保留草稿、无修订写入、同一份发送授权无法再次使用，以及重新同意后可收到有效候选。iOS 只显示本地生成的中英文提示。原始服务商错误内容不会出现在对话里。

The loopback substitute injected authentication rejection, rate limiting, service unavailability, gateway timeout, and an unusable proposal. Each case preserved the draft and project revision, rejected an already-used approval, and accepted a valid proposal after fresh consent. The iOS UI uses localized messages for these failures.

在 iOS 26.5 专用模拟器通过界面选择 Ollama、本机限流替身、取消重试授权和再次同意。取消后草稿仍在，重新同意后候选出现。实机曾返回 iPhone 12、iOS 27.2.1 和开发者模式状态，后续安装与锁屏状态查询超时。

The dedicated iOS 26.5 UI test selected Ollama, received a rate limit, cancelled one retry consent sheet, then approved a fresh request. The draft survived cancellation and the approved retry staged a proposal. The iPhone 12 on iOS 27.2.1 responded to one device query. Installation and the later lock-state query timed out.

最新签名候选 / Signed candidate: `target/ios-release/app-store-agent-recovery/LumaSway.ipa`。

iOS 18.5 和 26.5 的 Release 套件各通过 19 项测试，无跳过。iOS 26.5 的专用重试界面测试也通过。 / The iOS 18.5 and 26.5 Release suites each passed 19 tests with no skips. The dedicated iOS 26.5 retry interface test also passed.

取证结果 / Evidence in `target/ios-verification/`: `agent-recovery-ios18.xcresult`, `agent-recovery-ios26.xcresult`, `agent-recovery-consent-ui.xcresult`, `agent-recovery-rust.log`。

## Wi‑Fi 相机导入 · Wi‑Fi camera import

使用模拟器回环 FTP 客户端，分别以 PASV 和 EPSV 传输随 App 提供的 JPEG（1120 × 1400）和 raw.pixls.us 的 Sony ILCE-7CM2 ARW（18,927,616 字节，APS-C 有损压缩）。测试覆盖密码校验、拒绝视频、取消半途传输并清除部分文件、重试、接收前无项目，以及导入后原片 SHA‑256 与输入一致。Sony 样片成功进入完整 RAW 管线，识别为 `linearRaw`（4608 × 3072）。界面回归检查项目库的照片、文件和相机次级入口。

The simulator loopback client sent the bundled JPEG (1120 × 1400) with PASV and the raw.pixls.us Sony ILCE-7CM2 ARW (18,927,616 bytes, compressed APS-C) with EPSV. It checked authentication, rejected a video, aborted a partial upload and retried, confirmed that receipt alone creates no project, and compared SHA-256 before and after import. The Sony file opened as `linearRaw` (4608 × 3072). The UI test checked the Photos and Files entries and the secondary camera sheet.

α7C II 样片与其余十份 RAW 均按 [清单](../../fixtures/raw-corpus.json) 校验哈希。相机真机的固件兼容性、同网连接与 RAW+JPEG 批量发送仍需联调。配对 iPhone 的锁屏状态查询再次超时。双语支持站草稿的六条本地 HTTP 路由均返回 200，已同步相机传输隐私文本。 / All eleven RAW fixtures matched their pinned hashes. Physical-camera firmware interoperability, LAN setup, and a RAW+JPEG batch remain to be verified. The paired iPhone’s lock-state query timed out. The updated bilingual support site passed six local draft routes.

签名候选 / Signed candidate: `target/ios-release/app-store-camera-import-rc/LumaSway.ipa`，SHA‑256 `9c949462472f179fe14ca92899c3e92e2cb1d98c05f4c149bc88c926083ba7cc`。核对了 Apple Distribution 签名、App Store 描述文件、两种语言的局域网用途说明和隐私政策。 / Verified the distribution signature, App Store profile, and both localized network-purpose and privacy resources.

iOS 26.5 的 Release 回归通过 23 项，无跳过。iOS 18.5 通过 22 项，相机导入两项均通过。完整 RAW 矩阵在该轮遇到 Core Image 渲染进程段错误。使用同一构建独占复测时，11 份 RAW 全部通过。 / The iOS 26.5 Release suite passed all 23 tests with no skips. iOS 18.5 passed 22, including both camera transfer cases. The RAW matrix encountered a Core Image render crash and passed all eleven fixtures on an isolated rerun using the same build.

取证结果 / Evidence bundles in `target/ios-verification/`: `camera-final-ios26.xcresult`, `camera-final-ios18.xcresult`, `camera-raw-isolated-ios18.xcresult`.

### 选片和临时文件 · Selection and temporary files

iOS 18.5 与 26.5 各通过 3 项相机专项测试。UI 从项目库开启回环接收，发送一个 JPEG、一份 α7C II ARW 和未勾选的对照 JPEG，只从前两份建立项目。重启后从最近项目打开 ARW，界面显示 RAW。两套模拟器的项目原片 SHA‑256 与发送前一致，无对照项目。修复了关闭面板后立刻退出时可能留下临时文件的问题。点「完成」会先停止监听并清理本次暂存，再关闭面板。启动时清理意外退出留下的暂存。两套系统均清除了预先放入的上次会话标记，复测后的相机暂存目录为空。

Three camera-specific tests passed on each of iOS 18.5 and 26.5. The UI opened the loopback receiver, sent a JPEG, the α7C II ARW, and a third unselected JPEG, then created two projects. After relaunch, the RAW project reopened from Recents with the RAW label. Both stored originals matched the sent SHA-256 on each runtime. The Done action now stops the receiver and cleans the session before dismissing. Startup clears staging left by an interrupted session. Both tests cleared the pre-seeded stale marker and left the inbox empty.

Mac 主机用其 Wi‑Fi IPv4 地址自连接时，TCP 建立后客户端没有收到 FTP 欢迎响应。独立探针以 Network.framework 和系统 TCP 套接字均复现此现象，原因未确定。回环验收与物理相机的 Wi‑Fi 联调分别记录。 / The Mac host established TCP to its own Wi-Fi IPv4 address and received no FTP greeting. Independent probes reproduced the stall with Network.framework and BSD sockets. The cause is unconfirmed. The loopback result leaves physical Wi-Fi interoperability open.

新版签名候选 / Updated signed candidate: `target/ios-release/app-store-camera-cleanup/LumaSway.ipa`，SHA‑256 `f1a41a3d0c569d01ef3dc8d7967f17320e8f980db3d8621f9074fed516cb459f`。App Store Connect 按 `com.lumasway.ios` 查询仍返回 0 条商店记录。 / The matching App Store Connect query still returned zero store records.

取证结果 / Evidence bundles in `target/ios-verification/`: `camera-cleanup-ios26.xcresult`, `camera-cleanup-ios18.xcresult`, `camera-workflow-ios26.xcresult` (Wi-Fi address attempt).

### 跨品牌 RAW · RAW from multiple brands

iOS 26.5 模拟器在同一个被动 FTP 回环会话中接收 Canon EOS R6 Mark II CR3、Nikon Z f 无损 NEF 和 Fujifilm X-T5 无损 RAF。相机导入面板列出三份 RAW，勾选并导入后，各项目的原片 SHA‑256 与发送文件一致，解码器均为 `apple-raw`。真机互通仍按机型和固件验收。 / The iOS 26.5 simulator received Canon EOS R6 Mark II CR3, Nikon Z f lossless NEF, and Fujifilm X-T5 lossless RAF over one passive FTP loopback session. The camera sheet listed the three RAWs. After selection and import, each project's original matched its source SHA‑256 and opened with `apple-raw`. Device interoperability remains to be checked by model and firmware.

取证文件 / Evidence: `target/ios-verification/camera-multibrand-loopback.log`.

### Mac 到 iPhone 的同网测试 · LAN transfer to a physical iPhone

Mac 在 Wi‑Fi 上连接 iPhone 12（iOS 27.2.1）的实际接收端口。先在 PASV 会话中中止一份半传 JPEG，再发送完整 JPEG，通过 EPSV 发送 18,927,616 字节的 Sony α7C II ARW。两次通过的运行都只留下两个接收文件。原片在接收和创建项目之后的 SHA-256 均与发送前一致。JPEG 解码为 1120 × 1400 光栅图片，ARW 解码为 4608 × 3072 线性 RAW。 / A Mac connected over Wi-Fi to the production receiver port on an iPhone 12 running iOS 27.2.1. It aborted a partial JPEG in PASV mode, retried with a complete JPEG, and sent a 18,927,616-byte Sony α7C II ARW in EPSV mode. Both passing runs left exactly two received files. SHA-256 matched at the sender, in the phone inbox, and after opening projects. The JPEG opened as a 1120 × 1400 raster and the ARW as 4608 × 3072 linear RAW.

首轮 60 秒测试限时内完成了 JPEG，RAW 未传完。两次通过的 RAW 传输分别用时 10.1 秒和 73.5 秒。测试由真机 App 内的 XCTest 运行，发送端是 Mac。相机菜单、固件连接和相机端批量发送仍待真机验收。 / The JPEG completed in the original 60-second test window and the RAW timed out. The two passing runs recorded RAW transfer times of 10.1 and 73.5 seconds. XCTest ran inside the physical iPhone app and a Mac acted as the sender. Camera controls, firmware interoperability, and camera-side batch sending remain to be verified.

取证文件 / Evidence in `target/ios-verification/`: `iphone12-external-camera-lan.xcresult`, `iphone12-external-camera-lan-repeat.xcresult`, `iphone12-external-camera-lan-confirm.xcresult` and the corresponding `.sender.log` files.

### 接收状态与重试 · Receive status and retry

接收页显示文件名和已写入的数据量。分批到达的数据以固定频率合并更新，在后续数据尚未到达时仍会显示最新接收量。传输中断会清除部分文件，保留已收到的其他照片，并提示从相机重发。在 iOS 18.5 和 26.5 的 UI 测试中，发送 512,000 字节后暂停，核对界面显示 512 kB，再发送中止指令并重传。两套系统的 JPEG、ARW 和界面流程各 3 项通过。简体中文界面在辅助功能字号下也显示了 512 kB 和中断提示。 / The sheet shows the active filename and bytes written. Periodic coalescing reports the latest count even when the next packet is delayed. An interrupted transfer clears its partial file, keeps other received photos, and prompts the user to resend. The iOS 18.5 and 26.5 UI tests pause after 512,000 bytes and verify the 512 kB display, abort, and retry. Both runtimes passed the JPEG, ARW, and UI tests. The Simplified Chinese accessibility-size interface also showed the byte count and interruption prompt.

最终构建在 iPhone 12 上通过同网测试。Mac 端首次等待 RAW 完成回复超时，iPhone 仍核对了项目原片。复测收到 FTP 完成回复，ARW 用时 17.4 秒，JPEG 和 ARW 原片哈希均一致。 / The final build passed the physical iPhone 12 LAN test. On the first run, the Mac timed out waiting for RAW completion even though the iPhone verified the stored original. The repeat received the FTP completion reply, transferred the ARW in 17.4 seconds, and matched both original hashes.

iOS 18.5 的一次全量运行在 Core Image 渲染时崩溃，故障栈顶是 Xcode 注入的 `libRPAC.dylib`。该构建先独立通过 11 份 RAW 样片，再用移除该库的测试配置通过 31 项。复测保留 Main Thread Checker，签名 IPA 的可执行文件也通过诊断库链接检查。iOS 26.5 通过 31 项。 / One iOS 18.5 full run crashed during Core Image rendering. The faulting stack starts in the Xcode-injected `libRPAC.dylib`. That build passed the 11-file RAW corpus in isolation and all 31 tests with that library removed from the test configuration. The rerun kept Main Thread Checker enabled. The signed executable passed a separate link audit for the diagnostic libraries. iOS 26.5 passed 31 tests. [Apple Xcode runtime diagnostics](https://developer.apple.com/documentation/xcode/diagnosing-performance-issues-early)

接收进度签名候选 / Receiver progress signed candidate: `target/ios-release/app-store-camera-progress-final/LumaSway.ipa`，SHA-256 `04e3df33743e14b7107321a2edb5a36f7ea4a930b000e957e694ea989c1d6012`。

取证文件 / Evidence in `target/ios-verification/`: `camera-progress-final-ios18.xcresult`, `camera-progress-final-ios26.xcresult`, `camera-progress-attachments/`, `iphone12-camera-progress-final.xcresult`, `iphone12-camera-progress-final-repeat.xcresult` and the associated sender logs.

## 本地顾问中英文验收 · Bilingual local advisor acceptance

使用演示 JPEG 和 [20 条中英文请求](../../fixtures/ios/agent-quality-cases.json) 验证本地顾问。测试先检查候选在应用前未写入修订，再核对关键控件方向、预览和提交，最后检查原片 SHA‑256。基线发现天空高光请求误提整体曝光、部分请求调整方向错误，以及已有调色下黑白预览仍偏色。修复后黑白测试在已有中间调染色和红通道曲线的情况下检查取样 RGB 通道差 ≤2。真实服务商和摄影人工评审仍待验证。

The 20 bilingual prompts use the bundled JPEG to check the staged proposal, directional adjustments, preview, commit, and original SHA-256. The baseline exposed an exposure change when the sky request asked to preserve it, several missing adjustments, and a color cast after converting an existing grade to monochrome. The corrected test requires sampled RGB channel spread of at most 2 even with a seeded midtone tint and red curve. The cases exercise the local advisor. Live-provider and human photographic reviews remain open.

最新版在 iOS 18.5 和 26.5 均通过 20 条内置顾问用例，包含中英文全局色温调整。Rust AI 与 FFI 合计通过 7 项。 / The current build passed all 20 offline advisor cases on both runtimes, including explicit global temperature changes in both languages. The Rust AI and FFI crates passed seven tests.

### 服务商与摄影复核 · Provider and photographic review

同一份 20 条用例通过 iOS 的摘要请求、逐次授权和本地渲染入口运行。使用本机 OpenAI 兼容替身时，iOS 18.5 和 26.5 各有 20/20 条候选成功预览和提交，规则检查 20/20。替身核对采样温度为 0.1、请求含统计且不含图片和原始文件名。两套运行各生成 40 张调整前后 PNG，逐案核对尺寸相同、成对图片不同。应用校验提交版本及原片 SHA‑256。摄影复核 CSV 的 20 项均留空。

The same 20 cases exercised the iOS summary-request, per-request approval, and local-render paths. With the loopback substitute, all 20 proposals previewed and committed on each runtime, and 20/20 direction checks passed. The substitute checked temperature 0.1 and verified that the summary included image statistics without an image or source filename. Each run produced 40 PNGs with matching dimensions and different file hashes within each pair. The app test checked the committed revision and original SHA-256. All 20 photographic review entries remain blank.

iOS 26.5 专用模拟器的钥匙串预检未找到智谱 GLM、DeepSeek、MiniMax、Kimi 四个预设的密钥，未向真实服务商发送请求。正式评测需在对应预设配置密钥并指定模型，然后由摄影复核人填写 20 项判定。报告只有在真实服务商证据、20/20 机械校验和 ≥18/20 摄影确认同时满足时才会显示通过。

The iOS 26.5 QA simulator had no Keychain entries for the GLM, DeepSeek, MiniMax, or Kimi presets. The run made no calls to those providers. A live run requires a configured preset key and model, followed by a completed 20-case photographic review. The report only marks the thresholds met for live-provider evidence with 20/20 mechanical checks and at least 18/20 human confirmations.

iOS 26.5 额外通过 5 项回归，覆盖本地和替身评测、摘要与显式附图、取消后的晚到响应及重试授权。 / Five additional iOS 26.5 regressions passed across offline and substitute review, summary and explicit media, late responses and retry consent.

产物与取证 / Reports and evidence in `target/ios-verification/`: `agent-review-ios18/index.html`, `agent-review-ios26/index.html`, `agent-review-ios18.xcresult`, `agent-review-ios26.xcresult`, `agent-review-regression-ios26.xcresult`, `agent-provider-readiness-ios26.xcresult` (missing credentials).

## 画布手势与 iPhone 真机 · Canvas gestures and physical iPhone

iOS 26.5 录屏记录了草稿、长按原片、松手回到草稿三个状态。放大至 200% 后拖动仅平移照片，曝光草稿保持不变。适合画布时横拖数值工具，应用后仅写入一个修订。专项集成测试确认原片和草稿的直方图跟随画面，长按期间不写入修订。 / The iOS 26.5 recording shows the draft, the original during the hold, and the restored draft after release. A drag at 200% panned the photo and preserved the exposure draft. Dragging the active scalar control at fit scale produced one revision on Apply. The integration test checked the matching histograms and the unchanged revision during the hold.

通过 USB 在 iPhone 12（iOS 27.2.1）安装并启动 Release 配置的 Apple Development 构建。载入校验过的 Sony α7C II ARW、24 MP Canon CR3 和 CLI 导出对照清单。真机通过 7 项原生集成测试，覆盖本地顾问 20 条、JPEG 与 ARW 回环传输、两份 RAW 的完整解码及重开、直方图与暂时原片对比，以及 8 种 CLI／App 导出组合逐字节一致。 / The Release build signed for development installed and launched over USB on an iPhone 12 running iOS 27.2.1. Seven hosted tests passed, covering 20 offline advisor cases, JPEG and ARW loopback transfer, full decoding and reopening of the two RAW files, momentary original and histogram behavior, and byte-identical exports across eight format/color-space combinations.

首次在集成套件内用固定 24 MP Canon CR3 测得导入到首帧 8.28 秒，带直方图的 768 px 预览 p50/p95 为 7.82/10.14 ms，全尺寸 Display P3 TIFF16 为 488 ms，测试进程峰值 RSS 987 MiB，测量前后热态均为正常。 / The first iPhone 12 Canon CR3 run, within the integration suite, recorded 8.28 s from import to first frame, 7.82/10.14 ms preview p50/p95 at 768 px with histogram, 488 ms for the full-size Display P3 TIFF16, and 987 MiB peak process RSS. Thermal state was nominal before and after.

同一台 iPhone 12 独立重跑，首帧 9.04 秒，预览 p50/p95 为 10.35/10.48 ms，TIFF16 为 683 ms，峰值 RSS 812 MiB，测量前后热态均正常。两轮都出现了接近 9 秒的首次 RAW 等待。真机 XCUITest 运行器启动后在启用自动化模式时超时。iOS 18.5 与 26.5 两套模拟器各通过 27 项，均无失败或跳过。相机与 iPhone 的实际 Wi‑Fi 发送仍待验收。 / The isolated repeat measured 9.04 s to first frame, preview p50/p95 of 10.35/10.48 ms, 683 ms for TIFF16 and 812 MiB peak RSS, with nominal thermal state throughout. Both runs had a roughly nine-second first RAW import. The iPhone XCUITest runner timed out while enabling automation mode. The iOS 18.5 and 26.5 simulator suites each passed 27 tests with no failures or skips. Wi-Fi transfer from a physical camera remains open.

签名候选 / Signed candidate: `target/ios-release/app-store-canvas/LumaSway.ipa`，SHA‑256 `01c2dc9d52cebd4167a7b4e052c7f3cd6026d66d01ac48403217049aacdcfed3`。

取证文件 / Evidence in `target/ios-verification/`: `canvas-hold-ios26.png`, `canvas-full-ios26.xcresult`, `canvas-full-ios18.xcresult`, `iphone12-canvas-release.log`, `iphone12-raw-timing-repeat.xcresult`.

## RAW 导入的内嵌预览 · Embedded preview during RAW import

iPhone 12（iOS 27.2.1）分段测量同一份 24 MP Canon EOS R6 Mark II CR3。9.06 秒的基线中，Apple RAW 解码用时 5.56 秒，线性像素生成用时 2.97 秒，项目写入、首次渲染及缩略图合计 0.48 秒。 / A timed baseline on the iPhone 12 measured 9.06 s for the pinned 24 MP Canon EOS R6 Mark II CR3. Apple RAW decode took 5.56 s, linear pixel generation took 2.97 s, and the project write, initial render, and thumbnail took 0.48 s together.

从「照片」或「文件」选入含可读内嵌预览的 RAW 时，等待页先显示相机 JPEG 和来源标签。完成解码后自动进入编辑器。iPhone 12 的三次独立测量中，读取内嵌预览用时 41–65 ms，完整 RAW 会话用时 3.35–3.42 秒。内嵌预览计时从本地 URL 开始，不含系统照片选择器和屏幕绘制时间。完整解码耗时受运行条件影响。 / A RAW with a readable embedded JPEG can show the labeled camera preview while opening from Photos or Files, then transition to the editor. Three isolated iPhone 12 measurements returned the embedded preview in 41–65 ms and opened the full RAW session in 3.35–3.42 s. Preview timing starts from a local URL and excludes Photos picker and screen presentation time. Full decode timings vary with run conditions.

iOS 26.5 的系统照片选取录屏显示了「相机内嵌预览」和进入 RAW 编辑器的顺序。保存的 CR3 原片与样片 SHA‑256 一致，编辑器使用 `apple-raw` 打开 6000 × 4000 的线性 RAW。在预览页取消可回到项目库，等候原解码完成后仍无新增项目。两套系统各通过 7 项专项测试，覆盖 Canon 预览方向、越界数据拒绝、Sony α7C II 内嵌预览、11 份 RAW 的解码与重开，以及取消和手动编辑流程。 / The iOS 26.5 Photos picker recording shows the labeled embedded preview followed by the RAW editor. The retained CR3 matches the fixture SHA‑256 and opens as 6000 × 4000 linear RAW with `apple-raw`. Canceling from the preview returned to the library and left the project list unchanged after the decoder had time to finish. Each runtime passed seven targeted tests, covering Canon preview orientation, rejection of out-of-bounds data, the Sony α7C II embedded preview, reopening eleven RAW fixtures, and the cancel and manual editing flows.

iOS 26.5 的 Release 回归通过 31 项。iOS 18.5 首轮通过 30 项，双语 Agent 质量测试使用了旧的本地替身端点。切换到当前替身后，同一构建的该项复测通过。服务商用例使用本地 HTTP 替身。 / The iOS 26.5 Release regression passed 31 tests. The iOS 18.5 run passed 30 tests and used an outdated local stub endpoint for the bilingual Agent quality test. That test passed on the same build with the current stub. Provider cases used a local HTTP substitute.

签名候选 / Signed candidate: `target/ios-release/app-store-embedded-first/LumaSway.ipa`，SHA‑256 `e6fa17090c349510e1e3b19e4b7f6f56790bdb58edb239afe592dc466f8ac0bc`。

取证文件 / Evidence in `target/ios-verification/`: `iphone12-import-phases-baseline.xcresult`, `iphone12-embedded-first.xcresult`, `iphone12-embedded-repeat.xcresult`, `embedded-preview-ios18.xcresult`, `embedded-preview-ios26.xcresult`, `embedded-release-ios26.xcresult`, `embedded-release-ios18.xcresult`, `embedded-release-ios18-provider-rerun.xcresult`, `embedded-photos-import.mov`, `embedded-photos-cancel-retry.mov`.

## RAW 项目热重开 · Warm reopen for RAW projects

在 iPhone 12（iOS 27.2.1，Release 配置）用固定 24 MP Canon EOS R6 Mark II CR3 跑打开、预览和导出。优化前后各测三次项目重开。重开耗时计入读取项目状态与取得可编辑会话。 / The iPhone 12 Release runs used the pinned 24 MP Canon EOS R6 Mark II CR3 on iOS 27.2.1. The reopen benchmark measured three runs before and after the change, including project inspection and restoring an editable session.

| 指标 / Metric | 基线 / Baseline | 优化后 / Updated |
| --- | ---: | ---: |
| 项目重开中位数 / Median project reopen | 2,385.51 ms | 1.17 ms |
| 首次完整 RAW / First full RAW session | 3,645 ms | 3,323 ms |
| 768 px 滑块预览 p95 / Slider preview p95 | 10.48 ms | 8.64 ms |
| 全尺寸 Display P3 TIFF16 / Full-size TIFF16 | 631.69 ms | 558.76 ms |
| 峰值 RSS / Peak RSS | 980.27 MiB | 978.64 MiB |

返回项目库时，最多保留一个 3600 万像素以内的便携 RAW 会话，最长 15 秒。进入后台、收到系统内存警告、导入新图或打开其他项目都会释放缓存。重开前核对项目状态和原片文件标识。测试验证同一版本复用已应用帧，保存新版本后会重新打开并保留原片哈希。首次 RAW、滑块和导出各为单次基准，受设备运行条件影响。 / The library keeps one portable RAW session of up to 36 MP for up to 15 seconds after closing. Backgrounding, a memory warning, a new import, or opening another project releases it. Reopen verifies the project and original file version. Tests covered reuse of the committed frame and a fresh open after a revision change with the same original SHA-256. First import, slider, and export figures are single benchmark runs and vary with device conditions.

从 iOS 26.5 的系统照片入口选入 CR3，再返回项目库、点最近项目，回到 RAW 编辑器。含自动化和查询开销，立即重开约 0.37 秒，等待缓存到期后重开约 2.62 秒。 / On iOS 26.5, the system Photos picker imported the CR3, then the Recents tile reopened it in the RAW editor. Including automation and polling, immediate reopen took about 0.37 s. Reopen after cache expiry took about 2.62 s.

iOS 18.5 与 26.5 的 Release 回归各通过 32 项，均无跳过。iOS 18.5 沿用移除 `libRPAC.dylib` 的测试配置。iPhone 12 通过重开和导出两项性能测试。 / Both iOS 18.5 and 26.5 passed 32 Release regression tests with no skips. The iOS 18.5 run used the test configuration with `libRPAC.dylib` removed. The iPhone 12 passed both reopen and export performance tests.

取证文件 / Evidence in `target/ios-verification/`: `iphone12-raw-reopen-baseline.xcresult`, `iphone12-raw-reopen-warm-final.xcresult`, `raw-warm-release-ios18.xcresult`, `raw-warm-release-ios26.xcresult`, `raw-warm-reopen-photos-ui.log`, `raw-warm-reopen-expiration-ui.log`.

签名 IPA 基于 `33fa753` 的 Rust 依赖和本次 iOS 工作区改动，在隔离工作树中归档。主工作区当时另有 AI 依赖改动待同步锁文件。 / The signed IPA uses the Rust dependencies from `33fa753` and the iOS worktree changes. The archive was built in an isolated worktree while separate AI dependency changes awaited a lockfile update.

签名候选 / Signed candidate: `target/ios-release/app-store-raw-warm/LumaSway.ipa`，SHA-256 `a9905820198ea22e414bfd3036fe43af0f2bd4d7e6e50ef6ace1f55ea9eab7e3`。

## RAW 首开内存 · First-open RAW memory

Core Image 将完整的 32 位线性 Rec.2020 RGBA 帧写入 Rust 分配的缓冲。Rust 原地压实成 RGB 后交给编辑会话。原有借用帧的 FFI 入口仍用于其他平台路径。Rust 对照测试验证负值、扩展范围和非有限值与借用帧路径一致，也验证了取消回调。 / Core Image writes the full 32-bit linear Rec.2020 RGBA frame into Rust-owned storage. Rust compacts it to RGB in place for the editing session. Other platform paths can use the existing borrowed-frame FFI. Rust tests check extended-range and non-finite samples against that path and verify cancellation.

基线和优化版分别在新启动的 Release 测试进程中跑两次。使用同一份 24 MP Canon EOS R6 Mark II CR3，在创建完整会话后、预览和导出测试前，记录进程的峰值常驻内存。 / Two freshly launched Release runs per build used the same 24 MP Canon EOS R6 Mark II CR3. Peak resident memory was recorded after creating the session and before the slider and export benchmarks.

| 环境 / Environment | 基线峰值 / Baseline peak | 优化后峰值 / Updated peak | 中位数差异 / Median change |
| --- | ---: | ---: | ---: |
| iPhone 12, iOS 27.2.1 | 783.20–866.34 MiB | 738.52–810.17 MiB | 824.77 → 774.34 MiB（−6.1%） |
| iOS 26.5 模拟器 / simulator | 1091.28–1100.91 MiB | 1055.55–1056.81 MiB | 1096.09 → 1056.18 MiB（−3.6%） |

真机首次完整 RAW 会话中位耗时为 3.10 秒与 3.04 秒，两组结果有重叠。全流程峰值仍约 973–981 MiB。两端分别比较导出的全尺寸 Display P3 TIFF16，各端基线和优化版共四次的 SHA-256 均一致。 / On the phone, median time to the first full session was 3.10 s and 3.04 s, with overlapping ranges. Peak RSS across the entire workflow remained about 973–981 MiB. Within each environment, all four full-size Display P3 TIFF16 exports had matching SHA-256 digests.

iOS 18.5 和 26.5 的 Release 回归各通过 32 项，无跳过。iOS 18.5 沿用移除 `libRPAC.dylib` 的配置。iPhone 12 再通过热重开和首开导出两项测试。 / iOS 18.5 and 26.5 each passed 32 Release regression tests with no skips. iOS 18.5 reused the configuration with `libRPAC.dylib` removed. The iPhone 12 also passed the warm reopen and first-open export tests.

取证文件 / Evidence in `target/ios-verification/`: `iphone12-canon-buffer-reference.xcresult`, `iphone12-canon-buffer-owned.xcresult`, `ios26-canon-buffer-reference.xcresult`, `ios26-canon-buffer-owned.xcresult`, `raw-owned-buffer-release-ios18.xcresult`, `raw-owned-buffer-release-ios26.xcresult`, and `raw-owned-buffer-current-worktree.log`.

签名候选 / Signed candidate: `target/ios-release/app-store-raw-owned-buffer/LumaSway.ipa`，SHA-256 `a8cde43ebf162fbc40b4ba40eaa40f61486e70b35db5063a9aeaea45c1e05734`。使用隔离工作树中的 Rust 基线和像素缓冲改动，沿用前一候选的分发证书。 / The archive uses the isolated Rust baseline with the buffer changes and the same distribution certificate as the previous candidate.

## Agent 大字号与屏幕键盘 · Agent with large text and software keyboard

iPhone SE（第 3 代，iOS 18.5）基线在最大辅助功能字号下可发送请求，但对话区域可见高度为 0，无法使用方案按钮。调整布局后，对话独立滚动，屏幕键盘打开时优先显示输入区，键盘收起后恢复照片与对比控件。固定工具条和手调操作按钮限制在标准字号范围内，消息和重点编辑控件继续响应辅助功能字号。 / On the iPhone SE (3rd generation, iOS 18.5) at maximum accessibility text size, the baseline could send a request but gave the transcript no visible height, making its proposal action unreachable. The updated layout gives Chat its own scrolling area and reserves space for the composer while the keyboard is open. The photo and comparisons return after dismissal. Persistent navigation and manual action buttons use the standard Dynamic Type range. Conversation text and primary editing controls continue to scale with accessibility settings.

以随 App 的演示 JPEG 和本地顾问，在 iPhone SE（iOS 18.5）与 iPhone 17e（iOS 26.5）完成四组 Release 界面测试。英文和简体中文界面都用软件键盘输入同一条英文命令，验证修改前与方案预览切换、方案应用、手调滑块修改和保存。从服务地址返回 429 后重试的逐次授权流程也通过，使用本地 HTTP 替身。VoiceOver 真机体验待复核。 / Four Release UI checks used the bundled sample JPEG and the local advisor on iPhone SE (iOS 18.5) and iPhone 17e (iOS 26.5). Both interface languages entered the same English prompt with the software keyboard and verified before/proposal comparison, apply, and saving a manual slider edit. The HTTP substitute also passed retry and renewed consent after a 429 response. A physical VoiceOver walkthrough remains pending.

候选版在 iOS 18.5 和 26.5 的普通字号回归各通过 32 项，包含 11 份 RAW 样片，无失败或跳过。iOS 18.5 的回归使用已移除 `libRPAC.dylib` 的测试配置。大字号用例和服务商重试用例单独运行。iPhone 12 此次设备状态查询超时，未复测新版界面。 / The candidate passed all 32 standard-size regression tests on each runtime, with all 11 RAW fixtures, no failures, and no skips. The iOS 18.5 regression used the configuration with `libRPAC.dylib` removed. The accessibility-size and provider-retry tests ran separately. The iPhone 12 status check timed out, so this build's UI was not retested on the physical phone.

取证文件 / Evidence in `target/ios-verification/`: `ios18-se-large-agent-baseline.xcresult`, `ios18-se-large-agent-final.xcresult`, `ios26-large-agent-final.xcresult`, `agent-accessibility-release-ios18.xcresult`, `agent-accessibility-release-ios26.xcresult`, and `agent-accessibility-provider-recovery.xcresult`.

签名候选 / Signed candidate: `target/ios-release/app-store-agent-accessibility/LumaSway.ipa`，SHA-256 `c3c1ba05b624c9e9b58c4e3de4782978967b35efa726201ceedcc31c718ae5b7`。归档沿用上一候选的隔离 Rust 基线，加入本次编辑器布局。App Store Connect 查询仍为 0 条对应商店记录。 / The archive adds the editor layout changes to the previous candidate’s isolated Rust baseline. App Store Connect still reports no matching store record.

## iOS 服务商选择与 Coding Plan · iOS provider and Coding Plan selection

iOS 通过 Rust FFI 读取共享服务商目录。设置可按名称或标识搜索，列出开放 API、Coding Plan 和本机服务。套餐使用目录中的专用端点。用智谱两组配置单独检查套餐端点、开放平台端点和钥匙串键。 / iOS reads the shared provider catalog through Rust FFI. Settings supports search by display name or ID across APIs, Coding Plans, and local services. Plans use their dedicated catalog endpoints. The Zhipu cases checked the plan endpoint, the usage-based endpoint, and distinct Keychain accounts.

使用随 App 的演示 JPEG、临时项目、本地 HTTP 替身与合成密钥。核对 Anthropic 兼容的模型列表和摘要请求路径、鉴权头及响应解析，验证发送需要逐次同意且方案生成时项目版本仍为 0。另复测 OpenAI 兼容的摘要和显式附图，以及 HTTP 429 后的重试与重新授权。真实套餐账户和厂商端返回待验。 / The bundled JPEG, temporary projects, a loopback substitute and a synthetic key exercised Anthropic-compatible model discovery and summary requests, including their paths, authentication headers and response parsing. The send required per-request approval and generating the proposal left the project at revision 0. OpenAI-compatible summary and explicitly attached preview cases and consent renewal after a 429 also passed. Live plan accounts and vendor responses remain unverified.

iPhone SE（iOS 18.5）和 iPhone 17e（iOS 26.5）各通过 36 项 Release 回归，包含 11 份 RAW 样片和中英文设置流程。iOS 18.5 回归沿用移除 `libRPAC.dylib` 的测试配置。签名包使用的最终说明文字在 iOS 26.5 单独复测两种语言，最大字号的 Agent 流程也另通过两项。58 项 Rust 工作区测试、macOS Swift 桥接测试和目录与仓库校验通过。专用测试模拟器的实服务预检确认智谱、DeepSeek、MiniMax 和 Kimi 四个钥匙串槽位均缺少密钥。 / The iPhone SE on iOS 18.5 and the iPhone 17e on iOS 26.5 each passed 36 Release tests, including 11 RAW fixtures and both settings locales. The iOS 18.5 regression used the test configuration without `libRPAC.dylib`. The signed build's final settings copy passed a separate two-locale check on iOS 26.5, as did both maximum-text-size Agent workflows. All 58 Rust workspace tests, the macOS Swift bridge test, and catalog and repository validation passed. The dedicated simulator's live-provider preflight found no keys in the Zhipu, DeepSeek, MiniMax, or Kimi slots.

取证文件 / Evidence in `target/ios-verification/`: `ios18-providers-release.xcresult`, `ios26-providers-release.xcresult`, `ios26-provider-settings-final-copy.xcresult`, `ios26-providers-agent-accessibility.xcresult`, `ios26-providers-recovery-final.xcresult`, and `ios26-providers-keychain-preflight.xcresult`.

签名候选 / Signed candidate: `target/ios-release/app-store-ios-providers-final/LumaSway.ipa`，SHA-256 `aa39bf89c59684695eead3d23fa0ec612a3804880a96afbad0ca08e5502595a8`。归档纳入了当前共享 Rust 服务商目录和传输实现。App Store Connect 查询仍为 0 条对应商店记录。 / This archive includes the current shared Rust provider catalog and transport. The App Store Connect query still returned zero matching store records.

## OpenRouter 浏览器授权 · OpenRouter browser authorization

iOS 在目录中的 OpenRouter 端点显示授权入口。Rust 生成每次独立的 PKCE S256 校验值，浏览器页给出一次性授权码。用户将授权码粘贴回 App 并验证，换取的密钥随设置保存到原有钥匙串槽位。照片请求继续走既有的逐次同意流程。 / The iOS settings shows authorization at the catalog's OpenRouter endpoint. Rust generates a fresh PKCE S256 challenge and the browser provides a one-time code. The user pastes the code into the app and verifies it, then saves the resulting key to the existing Keychain slot. Photo requests still use the existing per-request consent flow. [OpenRouter PKCE documentation](https://openrouter.ai/docs/guides/overview/auth/oauth)

Rust 回环替身检查了 PKCE 授权网址、请求路径、授权码和校验值、返回密钥及错误信息脱敏。iOS 测试核对自定义端点无法启用浏览器授权，并检查一次性授权码表单、空表单按钮状态与取消流程。真实 OpenRouter 账户授权、额度与模型推理尚待联调。 / The Rust loopback substitute checked the PKCE authorization URL, exchange path, code and verifier, returned key and error redaction. iOS tests verified endpoint binding and exercised the code form, empty-input action state and cancellation. Live OpenRouter authorization, quota and model inference remain unverified.

中英文支持页加入授权码过期后的重试步骤。本地预览的 6 个支持、隐私与健康检查入口均返回 200，并生成独立的 Nginx 回环预览配置。 / Both support pages cover retrying an expired code. All six support, privacy, and health routes returned 200 in the local preview. Staging also generated a separate Nginx loopback preview configuration.

iPhone SE（iOS 18.5）与 iPhone 17 Pro（iOS 26.5）的最大辅助功能字号复测均通过中英文授权表单。iOS 26.5 上 Agent 英文流程通过，中文流程在并发测试中有一次保存状态查询超时，随后单独复测通过。Rust 工作区 60 项测试及 macOS Swift 桥接测试通过。 / Both authorization locales passed at the largest accessibility text size on iPhone SE (iOS 18.5) and iPhone 17 Pro (iOS 26.5). On iOS 26.5 the English Agent workflow passed. The Chinese workflow timed out once while checking save status during concurrent tests and passed on a separate rerun. All 60 Rust workspace tests and the macOS Swift bridge test passed.

iOS 18.5 与 26.5 各通过 39 项常规 Release 回归，无失败或跳过。包含 11 份 RAW 样片，以及中英文授权与取消。iOS 18.5 的回归沿用移除 `libRPAC.dylib` 的测试配置。 / Each runtime passed all 39 regular Release regression tests with no failures or skips, including 11 RAW fixtures and both authorization and cancellation locales. The iOS 18.5 regression used the test configuration without `libRPAC.dylib`.

取证文件 / Evidence in `target/ios-verification/`: `openrouter-code-rust.log`, `ios18-openrouter-release-final.xcresult`, `ios26-openrouter-release-final.xcresult`, `ios18-openrouter-accessibility-compact-rerun.xcresult`, `ios26-openrouter-accessibility-confirmed.xcresult`, and `ios26-openrouter-agent-zh-accessibility-rerun.xcresult`.

2026-12-07 签名候选 / Signed candidate: `target/ios-release/app-store-openrouter-final/LumaSway.ipa`，SHA-256 `e2803ebec15953aee67cf1da17cb06086697103bd0ab3381664de5381bbb37c5`。App Store Connect 查询仍为 0 条对应记录。 / The App Store Connect query still returned zero matching records.

## 编辑预览复用 · Reusing editing previews

使用同一份 2400 万像素 Canon EOS R6 Mark II CR3、iPhone 17e（iOS 26.5 模拟器）与 Release 配置，在直方图打开时对比修改前和曝光方案，再保存十次调整。预览数字包含编辑模型请求到可显示帧之间的时间，保存数字包含写配方和更新缩略图。 / The Release benchmark used the same 24 MP Canon EOS R6 Mark II CR3 on an iPhone 17e simulator running iOS 26.5. With the histogram on, it switched between the previous edit and an exposure proposal and then saved ten adjustments. Preview timings cover the editor model's request through frame availability. The save interval includes recipe persistence and the thumbnail update.

| 指标 / Metric | 基线 p50 / p95 | 优化后 p50 / p95 | 纳入统计 / Samples |
| --- | ---: | ---: | ---: |
| 切回修改前 / Before | 51.50 / 53.45 ms | 0.0146 / 0.0224 ms | 14 |
| 切回方案预览 / Proposal | 51.70 / 55.48 ms | 0.216 / 0.264 ms | 14 |
| 保存编辑 / Save edit | 66.84 / 83.70 ms | 14.56 / 16.78 ms | 9 |

渲染器为当前项目保留最近两张全质量预览，收到内存警告或进入后台时清理。一次重复请求可以复用相同配方的像素，方案差异仍由当前校验结果生成。拖动时使用独立的低分辨率渲染，LUT 渲染会重新读取项目中的 LUT 文件。两张预览的 RGBA 像素缓冲合计上限约 15 MiB。修改前、方案预览、保存帧的 SHA-256 在基线与优化版一致。同一模拟器的全尺寸 Display P3 TIFF16 也与上一候选版输出一致。 / The renderer retains two recent full-quality previews for the current project and clears them on a memory warning or when the app backgrounds. A matching recipe can reuse its pixels while the plan's current validation supplies its operation differences. Dragging uses the lower-resolution renderer and LUT renders reread the project LUT. The two RGBA buffers take at most about 15 MiB. The before, proposal, and committed preview hashes matched their baseline. The full-size Display P3 TIFF16 also matched the previous candidate's output on the same simulator.

真机 iPhone 12 的直接 Xcode 测试在连接阶段超时，备用 IDB 运行器也报告设备已断开。上述加速数字来自模拟器。 / Xcode timed out connecting to the physical iPhone 12, and the alternate IDB runner reported the device disconnected. The comparison timings come from the simulator.

iOS 18.5 与 26.5 各通过 41 项 Release 回归，无失败或跳过。单测检查帧复用、直方图开关、保存以及清理后以相同配方重新渲染。iOS 18.5 的回归沿用移除 `libRPAC.dylib` 的测试配置。iOS 26.5 额外通过两项最大辅助功能字号的 Agent 流程测试。 / Both runtimes passed all 41 Release regression tests with no failures or skips. The cache test checks frame reuse, the histogram toggle, saving, and rendering the same recipe again after clearing the cache. The iOS 18.5 regression used the configuration without `libRPAC.dylib`. The iOS 26.5 build passed two additional Agent workflow tests at the largest accessibility text size.

取证文件 / Evidence in `target/ios-verification/`: `ios26-warm-compare-baseline.xcresult`, `ios26-warm-compare-optimized.xcresult`, `ios18-warm-preview-release.xcresult`, `ios26-warm-preview-release.xcresult`, `ios26-warm-preview-agent-accessibility.xcresult`, `iphone12-warm-compare-optimized.log`, and `iphone12-warm-preview-idb.log`.

2026-12-07 签名候选 / Signed candidate: `target/ios-release/app-store-preview-cache/LumaSway.ipa`，SHA-256 `e78a14a5318c99374b838db8dad2cec330b29cea21885a91dffa68f456405681`。

## 系统选片批量导入 · Batch import from system pickers

2026-12-07，iPhone 17e（iOS 26.5 模拟器，Release）从系统「照片」和「文件」分别批量导入 JPEG 和 HEIC，再从「文件」混合导入 Sony α7C II ARW 和 JPEG。三次批量导入均在项目库显示两张成功。单独从「照片」选一张 HEIC 后自动打开编辑器。七个项目的原片 SHA-256 均与输入一致。Sony ARW 经 `apple-raw` 解码为 `linearRaw`，尺寸 4608 × 3072。 / The iPhone 17e simulator on iOS 26.5 used the Release build to import a JPEG and HEIC through each system picker, then a Sony α7C II ARW and JPEG together from Files. The library showed two successes for each batch. A single HEIC from Photos opened directly in the editor after selection. All seven stored original hashes matched the inputs. Apple RAW decoded the ARW to a 4608 × 3072 linear image.

新增的集成测试覆盖批量导入中途出现失败、继续处理下一张、重试失败项后各项目仍唯一，以及取消时只清除尚未列入项目库的项目。 / New integration tests cover continuing after an item fails, retrying only failed items without duplicating existing projects, and retaining completed projects when a batch is cancelled.

iOS 18.5 与 26.5 的常规 Release 套件各通过 43 项，无失败。单独在 iOS 26.5 复测同一份 2400 万像素 Canon CR3，重复切回原效果、方案预览和保存配方的中位耗时分别为 0.0184、0.208 和 15.40 ms，三份输出均与基线逐字节一致。并行执行两套回归时，iOS 26.5 记录的保存中位耗时为 108.01 ms。两台已配对的实体 iPhone 均无法建立测试连接。 / Both regular Release suites passed 43 tests with no failures. The standalone iOS 26.5 rerun used the same 24 MP Canon CR3 and gave medians of 0.0184 ms for the Before comparison, 0.208 ms for the proposal, and 15.40 ms for saving. All three frame hashes matched the baseline. The iOS 26.5 save median was 108.01 ms during concurrent simulator suites. Neither paired physical iPhone could establish a test connection.

取证文件 / Evidence in `target/ios-verification/` includes `local-batch-photos-complete.png`, `local-batch-files-complete.png`, `local-batch-raw-jpeg-complete.png`, `local-batch-single-editor.png`, `local-batch-native-originals.txt`, `ios18-local-batch-release.xcresult`, `ios26-local-batch-release.xcresult`, and `ios26-local-batch-preview-benchmark.xcresult`.

签名候选 / Signed candidate `target/ios-release/app-store-batch-local/LumaSway.ipa`，SHA-256 `3f0ed165a50a42ede85bca2668976ac3c32c4f0a6fe3c6747f05d2314ac7c9e6`。分发签名、描述文件及隐私清单通过核验。App Store Connect 仍返回 0 条对应记录。 / The distribution signature, provisioning profile, and privacy manifest passed verification. App Store Connect still returned zero matching records.

## 保存后更新缩略图 · Thumbnail updates after saving

2026-12-07，iPhone 17e（iOS 26.5 模拟器，Release）使用同一份 2400 万像素 Canon EOS R6 Mark II CR3。旧流程分段计时显示，写入修订的中位耗时为 13.92 ms，读取项目为 0.87 ms，复用已渲染帧为 0.02 ms，写缩略图为 3.49 ms。修改后的流程先持久化配方，再异步写入缩略图。项目库刷新前等候该项目的最新缩略图。 / The iPhone 17e Release simulator baseline used the same 24 MP Canon CR3. Phase medians were 13.92 ms to persist the revision, 0.87 ms to inspect the project, 0.02 ms to reuse the frame, and 3.49 ms to write the thumbnail. The updated build saves the recipe before queuing the thumbnail. The library waits for the latest thumbnail before refreshing.

对比上一签名候选的独立测试，保存中位耗时从 15.40 降至 12.93 ms，p95 从 20.49 降至 15.59 ms。三份画面 SHA-256 与基线相同。本次优化和基线各纳入 9 次保存。iOS 26.5 同时跑回归时，最新版中位耗时 14.10 ms，p95 39.50 ms。真机延迟尚待测量。 / Against the previous signed candidate's standalone test, saving dropped from 15.40 to 12.93 ms at the median and from 20.49 to 15.59 ms at p95. The three frame hashes matched. Each standalone run measured nine saves. During concurrent regression runs, the updated iOS 26.5 build measured 14.10 ms at the median and 39.50 ms at p95. On-device latency remains unmeasured.

以随 App 提供的 JPEG 连续保存两次并撤销一次，检查项目库缩略图的修订号和编码字节。随后故意用原始缩略图覆盖文件，以模拟后台写入中断。重开项目时以修订 3 重建了缩略图。 / The test applied two edits to the bundled JPEG, undid the second, and checked the thumbnail revision and encoded bytes. It then put the original thumbnail back to simulate an interrupted write. Reopening rebuilt the thumbnail at revision 3.

iOS 18.5 与 26.5 的常规 Release 回归各通过 44 项，无失败或跳过。 / The regular Release suites each passed 44 tests on iOS 18.5 and 26.5, with zero failures or skips.

取证文件 / Evidence in `target/ios-verification/` includes `ios26-commit-phases.xcresult`, `ios26-thumbnail-queue-final-targeted.xcresult`, `ios18-thumbnail-queue-release.xcresult`, and `ios26-thumbnail-queue-release.xcresult`.

签名候选 / Signed candidate `target/ios-release/app-store-thumbnail-queue/LumaSway.ipa`，SHA-256 `d2284315824da06ee811412a7f757ea9e31fc631f3fd9fe0b561a78e9f51906b`。分发签名、描述文件与隐私清单通过核验。App Store Connect 返回 0 条对应商店记录。 / The distribution signature, provisioning profile, and bundled privacy checks passed. App Store Connect returned zero matching records.

## 首次打开编辑器 · First editor frame

2026-12-07，在 iPhone 17e（iOS 26.5 模拟器，Release）上用同一份 2400 万像素 Canon EOS R6 Mark II CR3 对比首次打开。项目打开时直接生成长边 1400 px 的编辑预览。编辑器复用当前配方的首帧，需要直方图或项目 LUT 时仍按当前请求生成。 / The Release tests compared the first editor frame on an iPhone 17e simulator running iOS 26.5 with the same 24 MP Canon CR3. Opening a project prepares the 1400 px editor preview. The editor reuses the frame for a matching recipe and renders when histogram data or the project's LUT is needed.

| 指标 / Metric | 基线 / Baseline | 优化后 / Updated |
| --- | ---: | ---: |
| 项目打开后的首次编辑器渲染 / First editor render after project open | 51.04 ms | 0.393 ms |
| 从导入开始到编辑器首帧就绪 / Import through first editor frame | 1723.87 ms | 1715.92 ms |

两次独立运行的首帧和全尺寸 Display P3 TIFF16 哈希均一致。每个构建各采一次冷打开。整段导入仍约 1.72 s，系统 RAW 解码占主要时间。 / The two independent runs produced matching initial frame and full-size Display P3 TIFF16 hashes. Each build contributed one cold-open measurement. Total import and editor readiness remained about 1.72 s, dominated by system RAW decoding.

照片、文件多选和相机接收转存只为项目库生成长边最多 360 px 的缩略图。打开单个项目再生成 1400 px 编辑画面。JPEG 与 HEIC 批量回归读回缩略图尺寸、项目修订及原片字节，也验证失败后重试与取消。 / Batch selection from Photos or Files and camera receipt prepare library thumbnails up to 360 px. A 1400 px editor preview is generated when a project is opened. The JPEG and HEIC batch regression checks thumbnail size, revision and original bytes, including retry and cancellation.

iOS 18.5 与 26.5 的常规 Release 回归各通过 44 项，无失败或跳过。两个系统都通过相机 FTP 回环界面测试，选中的 Sony ARW 和 JPEG 已入库，重启后可打开 RAW 项目。 / Both regular Release suites passed 44 tests with zero failures or skips on iOS 18.5 and 26.5. Both camera loopback UI runs imported the selected Sony ARW and JPEG, then relaunched and reopened the RAW project.

取证文件 / Evidence in `target/ios-verification/` includes `ios26-first-editor-baseline.xcresult`, `ios26-first-editor-optimized.xcresult`, `ios18-first-editor-release.xcresult` and `ios26-first-editor-release.xcresult`.

签名候选 / Signed candidate `target/ios-release/app-store-first-editor/LumaSway.ipa`，SHA-256 `d46e8fd8c4221954a6c78a3741aeafa3451d4efcd2f39e5ad3f5648db3b888b6`。分发签名、描述文件与隐私清单通过核验。App Store Connect 返回 0 条对应商店记录。两台已配对 iPhone 当前无法连接。 / The distribution signature, provisioning profile and bundled privacy checks passed. App Store Connect returned zero matching records. Neither paired iPhone was available for on-device tests.

## 全尺寸导出内存 · Full-resolution export memory

2026-12-07，iOS 26.5 Release 模拟器用同一份 6000 × 4000 Canon EOS R6 Mark II CR3，应用曝光调整后导出全尺寸 Display P3 TIFF16。显示变换复用线性工作缓冲，TIFF16 按编码器原有条带逐段量化和写入。Rust 的多条带回归覆盖末尾短条带、每个 16 位样本和 sRGB、Display P3 ICC。 / The iOS 26.5 Release simulator exported a full-size Display P3 TIFF16 from the same 6000 × 4000 Canon CR3 with an exposure adjustment. The display transform reuses the linear work buffer. TIFF16 quantizes and writes one encoder strip at a time. The Rust regression checks the shorter final strip, each 16-bit sample and both sRGB and Display P3 ICC profiles.

| 指标 / Metric | 基线 / Baseline | 优化后 / Updated |
| --- | ---: | ---: |
| 全尺寸 Display P3 TIFF16 导出 / Full-size export | 477.64–491.68 ms | 229.13–456.70 ms |
| 导入完成时进程峰值 RSS / Peak RSS through import | 1014.48–1019.34 MiB | 848.27–1019.78 MiB |
| 导入至导出进程峰值 RSS / Peak RSS through export | 1136.28–1140.17 MiB | 861.23–1019.78 MiB |

表格汇总两个构建各两次独立运行的观察范围，包含上一签名候选的对照记录。首帧、原片以及包含 ICC 的全尺寸 TIFF16 的 SHA-256 均一致。24 MP 图的渲染阶段少分配约 275 MiB 的额外 RGB float 缓冲。TIFF 编码阶段原先约 137 MiB 的整图样本缓冲缩减至约 1 MB 条带。表中 RSS 为整个测试进程所见的峰值。两台已配对的 iPhone 在本轮仍无法连接。 / The table shows the observed ranges from two standalone runs per build, including a run of the previous signed candidate. The original, first frame and full-size TIFF16 with its ICC profile retained their SHA-256 values. For 24 MP, the renderer avoids an extra RGB float buffer of about 275 MiB. TIFF encoding uses a strip of about 1 MB in place of the roughly 137 MiB full-image sample buffer. The table reports process-wide peak RSS. Neither paired iPhone was available for device testing.

iOS 18.5 和 26.5 各通过 44 项常规 Release 回归，无失败或跳过。两个系统各自与上一候选的 TIFF16 哈希一致。Rust 工作区 60 项测试及 macOS Swift 桥接测试通过。 / The regular Release suites each passed 44 tests on iOS 18.5 and 26.5 with zero failures or skips. Each runtime matched its own previous candidate's TIFF16 hash. All 60 Rust workspace tests and the Mac Swift bridge test passed.

取证文件 / Evidence in `target/ios-verification/` includes `ios26-first-editor-optimized.xcresult`, `ios26-export-memory-baseline.xcresult`, `ios26-export-memory-optimized.xcresult`, `ios26-export-memory-repeat.xcresult`, `ios18-export-memory-release.xcresult`, `ios26-export-memory-release.xcresult`, `export-memory-rust.log`, and `export-memory-mac-swift.log`.

签名候选 / Signed candidate `target/ios-release/app-store-export-memory/LumaSway.ipa`，SHA-256 `d2fbab3e9a7bd2fd80bb1128b37b219fe2fd676eb918a618a73b0f202d91aecd`。分发签名、描述文件与隐私清单通过核验。App Store Connect 返回 0 条对应商店记录。 / The distribution signature, provisioning profile and bundled privacy checks passed. App Store Connect returned zero matching records.

## 商店截图复测 · Store screenshot refresh

2026-12-06 重拍 App Store 截图。iPhone 17 Pro 与 iPhone 17 Pro Max 分别通过中英文截图测试，共 12 张原生 PNG。覆盖手动调整与直方图、Agent 候选和风格预览。核对尺寸为 1206 × 2622 与 1320 × 2868，均无 Alpha 通道。 / The December 6 store refresh passed the English and Simplified Chinese capture tests on iPhone 17 Pro and iPhone 17 Pro Max simulators. The twelve native PNGs show manual adjustments and histogram, an Agent proposal, and a look preview. Each file matched its expected 1206 × 2622 or 1320 × 2868 size and had no alpha channel.

截图包 / Screenshot archive: `target/ios-release/store-release-materials/LumaSway-App-Store-Screenshots.zip`，SHA-256 `a1d3a890f9e463a5c3d6890b3cf70f66c64be3e574709e61602958a3445a7169`。

## 发布候选补充验证 · Release candidate follow-up

以全尺寸导出候选对应的 Release 模拟器构建复测。iPhone SE（第三代，iOS 18.5）和 iPhone 17e（iOS 26.5）在最大辅助字号下各通过 4 项测试，覆盖中英文 Agent 输入、前后对比、应用、手动调整保存及 OpenRouter 授权取消。iOS 26.5 的 429 回环替身界面测试通过，在取消重试后保留输入，重新取得同意后才发送下一次请求并显示方案。 / The simulator build corresponding to the full-resolution export candidate passed four largest-text-size tests on each of iPhone SE (3rd generation, iOS 18.5) and iPhone 17e (iOS 26.5). The tests cover English and Chinese Agent composition, comparison, apply, manual saving and OpenRouter form cancellation. The iOS 26.5 loopback rate-limit test preserved the draft after retry cancellation and required fresh consent before sending again and displaying a proposal.

以同一份 Release App 在 iPhone 17 Pro 和 iPhone 17 Pro Max 重拍中英文调整、Agent 候选和风格预览。逐张核验 1206 × 2622 与 1320 × 2868 两组尺寸和 Alpha 通道。Apple 当前要求 iPhone 提交中屏 Dynamic Island 截图。已安装模拟器运行时为 iOS 18.5 与 26.5，iPhone Duo 设备类型需要 iOS 27.1 或以上。 / The same Release app produced new English and Simplified Chinese adjustment, Agent proposal and look screenshots on iPhone 17 Pro and iPhone 17 Pro Max. All twelve PNGs matched the 1206 × 2622 or 1320 × 2868 size without an alpha channel. Apple currently requires the Dynamic Island medium-display set for iPhone. The installed simulators run iOS 18.5 and 26.5. The iPhone Duo device type requires iOS 27.1 or later. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

双语支持页和隐私页通过本地移动端 Lighthouse 无障碍及最佳实践检查，四页各得 100 分。浏览器实际双向切换隐私页语言，图标与六个原有入口均通过 HTTP 检查。使用测试占位资料验证生产形态的静态构建与预部署脚本。正式域名、运营者信息、阿里云部署、备案及商店记录仍待确认。 / All four bilingual support and privacy pages scored 100 for accessibility and best practices in local mobile Lighthouse runs. A browser checked the privacy language links in both directions, and the favicon and six existing routes passed HTTP checks. A local production-shaped build and staging run used fixture values. The production domain, operator details, Alibaba Cloud deployment, filings and App Store record remain open.

截图包 / Screenshot archive `target/ios-release/store-export-release-v2/LumaSway-App-Store-Screenshots.zip`，SHA-256 `903def3bb11298f013fd3bfe5bc1c2af3f75b68504ccddb1a1379aac62270085`。

取证文件 / Evidence includes `target/ios-verification/ios18-export-release-accessibility.xcresult`, `ios26-export-release-accessibility.xcresult`, `ios26-export-release-recovery.xcresult`, `target/ios-release/store-export-release-v2/{medium,large}.xcresult` and `target/ios-release/site-release-a11y-reports/`.

## 删除本机项目 · Removing local projects

项目卡片菜单提供删除入口，确认框显示项目名称和清理范围。确认后先把整个项目包移出项目库，再清理包内文件与缩略图。应用在下一次读取项目库时清理未完成的删除。 / The project-card menu offers Delete Project. The confirmation names the project and describes the data it removes. The library first moves the complete project bundle out of Recents, then cleans up the package and thumbnail. A later library read resumes an interrupted removal.

iOS 26.5 的 Release 验证确认，删除已编辑项目后，原始 JPEG 与另一份项目副本的 SHA-256 一致。中断测试在移动后留下项目包与缩略图，重新列出项目时清理完成。界面测试先取消并重开有修订的项目，再确认删除，重启后打开剩余项目并检查其初始修订。首次自动化复测在重开前查询超时，人工点缩略图可打开。后一轮用缩略图坐标重新跑完整流程并通过。中文确认框另在相机与本地选片的 7 个测试项目上检查，取消后 7 项仍在。 / The iOS 26.5 Release checks confirmed matching SHA-256 hashes for the source JPEG and a separate retained project after deleting the edited project. Simulating an interruption after moving the bundle showed that listing Recents completed cleanup. The UI test cancelled once and reopened the edited project, then confirmed deletion, relaunched, and checked the retained project's initial revision. The first automated attempt timed out reopening. The retained thumbnail opened manually, and a complete rerun using an explicit tap on the thumbnail passed. The Chinese confirmation was checked separately with seven camera and picker fixtures. All seven remained after cancellation.

更新随包和站点共用的中英文隐私政策。已回读签名包内两份文本并与源文件逐字节比较。阿里云支持站本地预部署和 7 个 HTTP 路径检查通过，两份隐私页均可看到项目删除说明。 / The bilingual policies shared by the app and support site now describe project deletion. Both policy files in the signed package matched their sources byte for byte. The local support-site staging and seven HTTP checks passed, including deletion text on both privacy pages.

签名候选 / Signed candidate `target/ios-release/app-store-project-removal/LumaSway.ipa`，SHA-256 `ece3e569689ad4d7b228b112dd6366bb3695d1756d085b68579475cc8c6c68ca`。分发签名、描述文件和隐私清单通过核验。App Store Connect 返回 0 条对应商店记录，两台已配对 iPhone 均无法连接。 / The distribution signature, provisioning profile and bundled privacy checks passed. App Store Connect returned zero matching records, and neither paired iPhone was connected.

iOS 18.5 与 26.5 各通过 47 项常规 Release 回归，无失败或跳过。 / The regular Release suites passed 47 tests each on iOS 18.5 and 26.5, with no failures or skips.

取证文件 / Evidence includes `target/ios-verification/ios26-project-removal-final-targeted.xcresult`, `ios18-project-removal-release.xcresult`, `ios26-project-removal-release.xcresult`, and `project-removal-confirm-zh.png`.

## 项目副本与恢复 · Project copies and restoration

项目卡片菜单可把 `.photoproj` 副本保存到系统「文件」。项目库的更多导入选项可恢复 v1 便携项目。副本保留原片、已提交的编辑配方、历史和项目 LUT。恢复时核对包内路径、原片和 LUT 哈希以及修订状态，验证后作为独立项目加入项目库。 / The project-card menu saves a `.photoproj` copy to Files. The library’s additional import options restore version 1 portable projects. A copy preserves the original photo, committed recipe, history and project LUTs. Restoration verifies package paths, original and LUT hashes, and revision state before adding a separate library project.

iPhone 17e 的 iOS 26.5 Release 模拟器把 Sony α7C II ARW 项目保存到「文件」并恢复。原项目、系统「文件」内的副本及恢复项目有相同的原片 SHA-256，清单和历史逐字节一致。恢复后可打开原生 RAW 编辑器，解码尺寸为 4608 × 3072。单独复测了系统「文件」的照片导入，同一目录中的 JPEG 成功进入 JPEG 编辑器。自动化用已编辑的 JPEG 样片回归了 LUT、撤销后的重做以及两个项目独立编辑，也验证路径越界、符号链接和原片字节损坏均会使恢复失败。 / The iPhone 17e Release simulator on iOS 26.5 exported a Sony α7C II ARW project to Files and restored it. All three copies retained the same original SHA-256 and identical manifest and history files. The restored project opened in the native RAW editor with a decoded size of 4608 × 3072. A separate Files import opened a JPEG from the same directory. Automated coverage used an edited JPEG to exercise the original, LUT, redo and independent edits. It also rejected path traversal, a symbolic link and corrupted original bytes.

iOS 18.5 和 26.5 各通过 49 项常规 Release 回归。最终候选按编辑内核使用的文件名和父修订校验历史，并在两个系统各复测 6 项，覆盖完整项目副本、无效历史文件名、损坏包和四项性能基准，均无失败或跳过。最终 iOS 26.5 模拟器再次通过 Sony 项目的原生「文件」恢复。iPhone 12 本轮连接超时。 / The regular Release suites passed 49 tests each on iOS 18.5 and 26.5. The final candidate verifies revision filenames and parent revisions against the editor’s expectations. Each runtime passed six final checks covering the full project copy, an invalid revision filename, damaged packages and four performance benchmarks, with zero failures or skips. The final build also restored the Sony project again through native Files on iOS 26.5. The iPhone 12 connection timed out during this round.

最终版在 iOS 26.5 Release 模拟器以 2400 万像素 EOS R6 Mark II CR3 实测首次导入至编辑器首帧 1.65 秒。缓存中的 14 次修改前与方案预览切换中位耗时分别为 0.020 和 0.238 ms，测量范围是编辑模型收到请求到显示帧就绪。此前同平台对照基线分别为 51.50 和 51.70 ms。 / The final iOS 26.5 Release simulator build opened the 24 MP EOS R6 Mark II CR3 and prepared its first frame in 1.65 seconds. Median cached switch times over 14 samples were 0.020 ms for Before and 0.238 ms for Proposal. These measurements cover the request to the editor model through frame readiness. The earlier baselines on the same platform were 51.50 and 51.70 ms.

签名候选 / Signed candidate `target/ios-release/app-store-portable-project-final/LumaSway.ipa`，SHA-256 `0afde102df29a6424a4e94f1e13abf58637fec11849f66b9bc35d4178aa23c38`。分发签名、描述文件、项目类型和随包双语隐私政策通过核验。支持站本地预部署验证 7 个 HTTP 路径。App Store Connect 返回 0 条对应记录。 / The distribution signature, provisioning profile, portable project type, and bundled bilingual policies passed verification. Seven HTTP routes passed local support-site staging checks. App Store Connect returned zero matching records.

取证文件 / Evidence in `target/ios-verification/` includes `portable-project-save-picker.png`, `portable-project-final-restore-picker.png`, `portable-project-final-restored-editor.json`, `portable-project-final-sony-roundtrip.txt`, `portable-project-native-file-editor.png`, `ios18-portable-project-files-release.xcresult`, `ios26-portable-project-files-release.xcresult`, `ios18-portable-project-final-history.xcresult` and `ios26-portable-project-final-history.xcresult`.

## 入库后打开 RAW · Opening a recently imported RAW

本地多选与 Wi‑Fi 相机导入沿用长边 360 px 的项目库缩略图。最后一个入库文件是可携带 RAW 且分辨率不超过 3600 万像素时，可复用其解码会话，在打开时生成 1400 px 编辑首帧。缓存上限仍是一个会话、15 秒。继续导入、打开另一项目、进入后台或收到内存警告会释放该会话。 / Local batch and Wi-Fi camera imports continue to create library thumbnails up to 360 px. If the final imported file is a portable RAW of up to 36 MP, opening it can reuse the decoded session to generate the 1400 px editor frame. The cache holds at most one session for 15 seconds. A further import, opening a different project, backgrounding or a memory warning releases the session.

2026-12-07，以同一台 iPhone 17e（iOS 26.5 模拟器、Release）和固定 24 MP Canon EOS R6 Mark II CR3 测量。计时范围从项目打开请求到编辑帧就绪，入库阶段独立计时。修改前在使用默认路径的三次测量中，打开中位数为 1,254.40 ms。最终版使用缓存的三次中位数为 52.32 ms，同构建每次清除缓存的三次中位数为 1,262.45 ms。首帧 SHA-256、解码类型、首帧尺寸和原片 SHA-256 一致。常规 RAW 全尺寸 Display P3 TIFF16 的 SHA-256 与上一候选一致，各运行时独立比对。 / The Dec 7 Release measurements used the same iPhone 17e simulator on iOS 26.5 and the pinned 24 MP Canon EOS R6 Mark II CR3. Timing covers the project-open request through frame readiness, with import measured separately. The previous implementation’s median over three default opens was 1,254.40 ms. The final build’s cached median was 52.32 ms and its cache-cleared median was 1,262.45 ms, with three measurements in each group. First frame SHA-256, source type, frame size and original SHA-256 matched. The full-size Display P3 TIFF16 regression also matched the previous candidate within each runtime.

iOS 26.5 使用原生「文件」先完成 JPEG 和 Sony α7C II ARW 多选入库，再用 HEIC 和该 ARW 多选，让 RAW 成为最新项目。立即打开最新 RAW 时，从自动化点按到读取 RAW 标签用时约 0.37 秒，包含自动化开销。立即打开后导出一次，终止 App 并冷重开同一项目后再导出，两个 4608 × 3072 sRGB JPEG 的 SHA-256 一致。两个系统的相机 FTP 回环 UI 用例也通过，选中的 Sony ARW 在导入完成后可立即打开，重启后仍可打开。 / On iOS 26.5, the native Files picker imported a JPEG and the Sony α7C II ARW together. A second batch with HEIC and the ARW left RAW as the latest project. The automation measured about 0.37 s from the tap to the RAW label, including input and polling. Exporting after immediate open and after a cold relaunch produced identical 4608 × 3072 sRGB JPEG hashes. On both runtimes, the FTP loopback UI test opened the selected Sony ARW in the editor immediately after import and again after relaunch.

签名候选 / Signed candidate `target/ios-release/app-store-library-raw/LumaSway.ipa`，SHA-256 `b6ac3ec3d82c7380cb2a13e5d133c5d0e3e245d688179ce945f04760878e3396`。已验证分发签名、描述文件、项目类型、隐私清单和随包双语隐私文本。Apple `altool --validate-app` 返回错误 19，找不到 `com.lumasway.ios` 的数字 Apple ID。iPhone 12 的重新连接查询超时。 / The distribution signature, provisioning profile, portable project type, privacy manifest and bundled bilingual policies passed the local checks. Apple’s `altool --validate-app` returned error 19 because it could not resolve the numeric Apple ID for `com.lumasway.ios`. The iPhone 12 reconnect check timed out. [Apple’s app-record instructions](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)

iOS 18.5 与 26.5 各通过 50 项常规 Release 回归，无失败或跳过。 / Both iOS 18.5 and 26.5 passed 50 regular Release regression tests with zero failures or skips.

取证文件 / Evidence includes `target/ios-verification/ios26-library-raw-baseline.xcresult`, `ios26-library-raw-optimized.xcresult`, `ios18-library-raw-release.xcresult`, `ios26-library-raw-release.xcresult`, `library-raw-native-evidence.txt`, `library-raw-native-export-parity.txt` and `target/ios-release/apple-validate-library-raw.log`.

## 相机预览与传输长度 · Camera preview and transfer length

相机接收列表可分别打开缩略图预览和勾选。预览最长边 1600 px，RAW 含可读的相机内嵌图时会用它预览，选择操作仍使用同一份待导入队列。预览不写入项目。FTP 客户端提供正数的 `ALLO` 字节数时，接收器校验本次文件长度。提前结束或超过声明长度均返回 `426`，清理未完成文件并提示重发，已接收的照片仍可选片。 / In the camera inbox, a thumbnail opens a preview and the rest of the row controls selection. The preview displays up to 1600 px on the longest edge and uses the camera-embedded image for RAW when available. Its selection button applies to the same import queue. Opening a preview does not write a project. When an FTP client supplies a positive byte count with `ALLO`, the receiver checks the transfer length. A short or overlong transfer returns `426`, removes the partial file and permits a retry. Earlier receipts remain available. [FTP ALLO, RFC 959](https://www.rfc-editor.org/rfc/rfc959.html#page-30)

两个系统的回环集成用例验证了声明正确的 JPEG、提前结束的 ARW、超过声明的 ARW、失败后不带声明的续传和完整文件的原片哈希。英语界面测试先在 JPEG 预览中关闭而不勾选，再在相机内嵌 RAW 预览中选中 Sony ARW，验证其他未选文件未入库，导入后与重启后均可打开 RAW。iOS 26.5 另用中文界面以及 Mac FTP 客户端向模拟器回环接收器发送 JPEG，再发送截短及完整的同一 Sony ARW。短传输失败后 JPEG 继续可选，完整文件出现内嵌预览并从该页选中。 / The loopback integration test on both runtimes verified a correctly declared JPEG, a short ARW, an overlong ARW, a later upload without a declaration, and hashes for the completed originals. English UI tests opened and closed the JPEG preview without selecting, then selected the Sony ARW in the labeled RAW preview. The test verified the unselected file stayed out of Recents and opened the Sony RAW both immediately and after relaunch. The Simplified Chinese iOS 26.5 test used a Mac FTP client to send a JPEG and both partial and complete copies of the same Sony ARW to the simulator’s loopback receiver. The earlier JPEG remained selectable after the failure. The completed ARW opened the embedded preview and could be selected there.

签名候选 / Signed candidate `target/ios-release/app-store-camera-preview-final/LumaSway.ipa`，SHA-256 `477ef1eeed6d34f9593b11dad8bf216e623bbecdeb305f8a332307e55eb00e1c`。分发签名、描述文件、隐私清单和双语隐私文本均通过本地核验。App Store Connect 查询仍返回 0 条记录。iPhone 12 连接查询超时，实体相机联调待测。 / The distribution signature, provisioning profile, privacy manifest and bilingual policies passed local verification. The App Store Connect query still returned no matching record. The iPhone 12 connection query timed out. Interoperability with a physical camera remains untested.

iOS 18.5 与 26.5 各通过 51 项常规 Release 回归。调整预览选择按钮后，各复测 4 项相机专项，无失败或跳过。中文辅助功能中等字号下，主操作高 58 pt，点按按钮右侧可选中 RAW。恢复普通字号后完成导入并打开 RAW 编辑器，项目原片 SHA-256 与 Sony 样片一致。 / iOS 18.5 and 26.5 each passed 51 regular Release tests. After the preview control’s layout update, each passed four camera-specific tests with no failures or skips. At Accessibility Medium in Simplified Chinese, the preview action measured 58 pt high and accepted taps near its right edge. Returning to standard text size, the selected RAW imported and opened with the same original SHA-256 as the Sony fixture.

最终版 iOS 26.5 中文模拟器用同一 Mac FTP 会话又发送了 Canon EOS R6 Mark II CR3、Nikon Z f 无损 NEF 和 Fujifilm X-T5 RAF 三份锁定样片。三份均通过相机接收页预览并入库为线性 RAW，项目原片 SHA-256 与各自的输入一致。 / A single Mac FTP session sent pinned Canon EOS R6 Mark II CR3, Nikon Z f lossless NEF, and Fujifilm X-T5 RAF fixtures to the final iOS 26.5 simulator. The Chinese camera inbox previewed all three. Each imported as linear RAW and retained its original SHA-256.

取证文件 / Evidence in `target/ios-verification/` includes `ios18-camera-preview-release.xcresult`, `ios26-camera-preview-release.xcresult`, `ios18-camera-preview-final.xcresult`, `ios26-camera-preview-final.xcresult`, `camera-preview-zh-evidence.txt`, `camera-preview-final-zh-evidence.txt`, `camera-preview-other-raw-evidence.txt` and `camera-preview-final-zh.png`.

## 从系统「文件」直接打开项目 · Opening projects directly from Files

弄影向 iOS 注册 `.photoproj` 文件包类型。系统「文件」可唤起 App，校验后建立一份本机项目并打开编辑器。若正编辑另一张照片，保留正在显示的编辑会话，等用户返回项目库后处理待开的副本。App 通过文件协调读取外部包，通过现有恢复流程校验原片、LUT 和历史。 / LumaSway registers the `.photoproj` package type with iOS. Files opens the app, which validates the package and opens an independent library copy. If a photo is already open, LumaSway keeps the active editing session and handles the incoming copy when the user returns to Projects. LumaSway reads the external package using file coordination and checks its original, LUTs and history through the existing restore flow. [Apple document type registration](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundledocumenttypes)

iOS 26.5 冷启动测试在系统「文件」中点 Sony α7C II 项目，打开 RAW 编辑器，原片、清单及历史均与外部项目包一致。热启动测试在 Sony RAW 上保留了 `+1.85 EV` 的未应用草稿。应用草稿并返回项目库后，从「文件」收到的第 1 版修订 JPEG 项目自动打开，恢复的原片和历史与 CLI 生成的测试包一致。篡改外部包的原片后，系统入口显示本地化完整性提示，项目库数量保持不变。 / A cold iOS 26.5 launch from Files opened a Sony α7C II project in the RAW editor. The original, manifest and history matched the external package. With the editor active, an incoming edited JPEG project left the Sony RAW and its unapplied `+1.85 EV` draft in place. After applying the draft and returning to Projects, the JPEG copy opened with its matching original and revision 1 history from the CLI fixture. A damaged original produced the localized integrity error and left the library count unchanged.

iPhone SE（第 3 代，iOS 18.5 模拟器）也通过原生「文件」冷启动测试。已编辑的 JPEG 项目打开后可查看修订 1，原片 SHA-256、清单及修订记录与外部包一致。iOS 18.5 与 26.5 各通过 52 项常规 Release 回归，无失败或跳过。 / The native Files cold launch also passed on an iPhone SE (3rd generation) simulator running iOS 18.5. The edited JPEG showed revision 1, and its original SHA-256, manifest and revision matched the external package. Both iOS 18.5 and 26.5 passed 52 regular Release tests with zero failures or skips.

签名候选 / Signed candidate `target/ios-release/app-store-files-open/LumaSway.ipa`，SHA-256 `a27a4521f6c3f82372ca7bc9d725dc2ece401a2785ddcbbcf804753c625425b4`。本地核对分发签名、匹配的描述文件、文档类型登记、随包隐私清单与双语隐私文本。App Store Connect 对应草稿仍未建立，iPhone 12 的连接查询仍超时。 / Local checks verified distribution signing, the matching provisioning profile, document type registration, the privacy manifest and both privacy texts. App Store Connect still had no matching draft, and the iPhone 12 connection query timed out.

取证文件 / Evidence in `target/ios-verification/` includes `ios18-files-open-release.xcresult`, `ios26-files-open-release.xcresult`, `files-open-native-roundtrip.txt`, `files-open-warm-edited-roundtrip.txt`, `files-open-preserved-draft.png`, `files-open-edited-history.png`, `files-open-corrupt-evidence.txt` and `files-open-ios18-native-evidence.txt`.

## 本机真实模型与 Agent 曝光校验 · Local inference and Agent exposure checks

使用 Apple Silicon Mac 上的 llama.cpp `b13032` 和 Qwen3-4B-Instruct-2507 Q4_K_M，在 iOS 26.5 Release 模拟器通过 LM Studio 兼容预设执行 20 条中英文请求。模型权重 SHA-256 为 `8cdb57cbb880d313736a9bc4e3d3d2485f145b5e19cf33783746e753e82641fc`。测试覆盖 App 的逐次授权、预览和提交。网络检查确认请求只有文字和随包样片的照片摘要，服务绑定 Mac 的 `127.0.0.1`。 / The iOS 26.5 Release simulator exercised 20 bilingual requests through the LM Studio-compatible preset against llama.cpp `b13032` and Qwen3-4B-Instruct-2507 Q4_K_M on an Apple Silicon Mac. Model weights had SHA-256 `8cdb57cbb880d313736a9bc4e3d3d2485f145b5e19cf33783746e753e82641fc`. The test covered the app’s per-request approval, preview and apply flow. The request inspection confirmed text and bundled-sample summaries on Mac loopback. [llama.cpp server](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [Qwen3 GGUF weights](https://huggingface.co/lmstudio-community/Qwen3-4B-Instruct-2507-GGUF/tree/4edb920b6f14e3b9284d4502a6485103d72cde05)

本机模型曾对「轻轻提亮」建议 +5 EV，也曾对保持整体亮度的英文压高光请求建议增加 +0.15 EV。内核现在保留用户要求保持的整体曝光。未指定幅度的轻微提亮沿用本地顾问的相对范围，上限为 +0.40 EV，高光溢出比例超过 4% 时为 +0.25 EV。明确给出 EV 的请求仍采用用户指定值域内的曝光。方案会显示发生的修正。 / The local model proposed +5 EV for a gentle lift and +0.15 EV for an English highlight-recovery request that asked to keep overall brightness. The engine now preserves existing global exposure when requested and uses the local advisor’s relative limit for unspecific gentle lifts. The limit is +0.40 EV, or +0.25 EV when highlight clipping exceeds 4%. Requests with a specific EV amount retain their catalog-valid exposure. The proposal shows the resulting correction.

首轮实际推理有 18 条成功返回并完成预览、提交及原片哈希核对。中英文青橙请求达到 60 秒期限。最终构建回放这 18 条回复，18 条均通过方向检查和提交校验，回放也保留了两条超时结果。报告使用 `local-inference` 和 `local-inference-replay` 标签，摄影师人工核验和商业服务质量门槛仍待落实。 / In the live run, 18 requests returned and completed preview, apply and original-hash checks. The English and Chinese teal-orange prompts reached the 60-second deadline. On the final build, all 18 recorded replies passed the replay direction and apply checks, and the replay preserved the two timeout outcomes. The reports carry `local-inference` and `local-inference-replay` labels. Photographer ratings and the commercial provider gate are pending.

首次在单请求队列中立即重试达到 60 秒期限。随后用相同模型直连复测。停止时恢复输入，手动编辑提交为修订 1，过期授权被拒绝。前一请求结束后，App 丢弃迟到方案。使用最新授权重试并提交为修订 2，原片哈希一致。 / The initial immediate retry in the single-slot queue reached the 60-second deadline. A direct retest with the same model restored the prompt on Stop, committed a manual edit as revision 1 and rejected stale approval. After the stopped request finished, the app discarded its late proposal. Fresh approval enabled a retry and revision 2. The original hash matched.

iOS 18.5 和 26.5 各通过 52 项常规 Release 回归，无失败或跳过。Rust 工作区通过 61 项测试。iOS 26.5 候选的 24 MP Canon CR3 缓存切换中位数分别为 0.0245 ms（修改前）和 0.3049 ms（方案），对照记录中的同平台旧基线分别为 51.50 和 51.70 ms。同步测试期间得到可编辑 RAW 会话用时 3.63 秒，内嵌预览读取用时 30.54 ms。iPhone 12 本轮查询锁屏状态超时。 / The iOS 18.5 and 26.5 regular Release suites each passed 52 tests with zero failures or skips. The Rust workspace passed 61 tests. With the 24 MP Canon CR3, cached Before and Proposal frame medians on the iOS 26.5 candidate were 0.0245 ms and 0.3049 ms. The recorded earlier baselines on the same runtime were 51.50 and 51.70 ms. Under concurrent test load, the editable RAW session was ready in 3.63 s, with the embedded image read in 30.54 ms. The iPhone 12 lock-state probe timed out in this round.

签名候选 / Signed candidate `target/ios-release/app-store-agent-exposure-guard/LumaSway.ipa`，SHA-256 `003ecd4e2c23472bf9b4b49c1db6611de97bffa35b1c14a5832fb97b6f5343d1`。本地核验分发签名、描述文件、文档类型和随包隐私材料。 / Local verification covered distribution signing, provisioning, the Files document type and bundled privacy resources.

取证文件 / Evidence in `target/ios-verification/` includes `agent-qwen3-live-review/index.html`, `agent-qwen3-guard-replay-review/index.html`, `ios26-agent-local-inference.xcresult`, `ios26-agent-local-inference-replay.xcresult`, `ios26-agent-local-inference-retry.xcresult`, `ios18-agent-exposure-guard-release.xcresult`, `ios26-agent-exposure-guard-release.xcresult` and `agent-exposure-guard-workspace.log`.

## Agent 请求精简与青橙复测 · Smaller Agent requests and teal-orange retest

使用同一台 Mac、同一 Qwen3 4B 权重、相同 60 秒请求期限和 iOS 26.5 Release 模拟器，重新实时执行固定的 20 条中英文用例。精简请求保留适用控件的 ID、值域、类型，以及照片亮度和色彩统计。请求省略项目内部 LUT 路径和供用户查看的引用元数据。20 条全部返回可渲染、可提交的方案，提交后原片哈希均一致。英文和简体中文青橙请求分别在 38.26 和 23.57 秒返回。19 条通过自动方向检查。中文轻微提亮用例提高了整体曝光，也压低了阴影，未满足用例提亮暗部的检查。摄影师复核与商业服务商验证待完成。 / The same Mac, Qwen3 4B weights, 60-second request deadline and iOS 26.5 Release simulator ran all 20 fixed bilingual cases with live inference. Requests retain applicable control IDs, value ranges, types and photographic tone and color statistics. The prompt omits internal LUT paths and the attribution metadata that the app attaches to results. All 20 produced renderable, applicable plans and retained the source hashes after commit. The English and Simplified Chinese teal-orange requests returned in 38.26 and 23.57 seconds. Nineteen passed automated direction checks. The Chinese gentle-lift request increased overall exposure and lowered shadows, missing the rubric's shadow-lift check. Photographer review and commercial provider validation are pending.

两轮均成功返回的 18 个同样请求中，输入 token 从 106,577 降至 71,570，减少 32.85%。输出 token 从 10,904 降至 4,772，减少 56.24%。llama.cpp 日志中的服务端总处理时间中位数从 39.54 秒降至 18.08 秒。计时受缓存和同期运行的模拟器负载影响。 / Across the 18 matching prompts that returned in both runs, input tokens fell from 106,577 to 71,570 (32.85%) and output tokens fell from 10,904 to 4,772 (56.24%). Median server processing time in the llama.cpp logs fell from 39.54 to 18.08 seconds. Cache state and concurrent simulator load affect those timings.

iOS 18.5 和 26.5 各通过 52 项常规 Release 回归。Rust 工作区通过 62 项。签名候选为 `target/ios-release/app-store-agent-compact/LumaSway.ipa`，SHA-256 `d684c0640d9bdb73bbc4e1690091049be2c93df02c7542609411b5e5baa824ef`。已检查分发签名、描述文件、文档类型和隐私材料。iPhone 12 锁屏状态查询超时，App Store Connect 查询仍返回 0 条对应 App 记录。 / The regular Release suites passed 52 tests each on iOS 18.5 and 26.5. The Rust workspace passed 62 tests. The signed candidate is `target/ios-release/app-store-agent-compact/LumaSway.ipa`, with SHA-256 `d684c0640d9bdb73bbc4e1690091049be2c93df02c7542609411b5e5baa824ef`. Local checks covered distribution signing, provisioning, document registration and privacy materials. The iPhone 12 lock-state probe timed out, and App Store Connect still returned zero matching apps.

取证文件 / Evidence in `target/ios-verification/` includes `agent-qwen3-compact-review/index.html`, `ios26-agent-compact-local-full.xcresult`, `ios18-agent-compact-release.xcresult`, `ios26-agent-compact-release.xcresult` and `agent-compact-workspace.log`. Inference traces are in `target/ios-agent-model-qa/requests-compact.ndjson` and `llama-compact.log`.

## Agent 暗部细节与中国区签名材料 · Shadow detail and China filing evidence

新版在用户要求提亮整体并保留暗部细节时，纠正降低现有阴影值的候选。回放同一批 20 条 Qwen3 回复，全部通过提交、原片哈希和方向检查。逐张对比 PNG 哈希，只有之前失败的中文轻微提亮方案预览改变，其余 19 张和所有修改前帧都一致。用相同样片和回复走 CLI，方案保留 +0.30 EV，并将 Shadows 修正为 +12，配方通过校验并提交，原片哈希一致。 / When the user asks to brighten the photo and preserve shadow detail, the engine corrects a proposed reduction from the current Shadows setting. Replaying all 20 recorded Qwen3 responses passed the direction, apply and source hash checks. Comparing the PNG hashes showed that only the previously failing Chinese gentle-lift preview changed. The other 19 result frames and all Before frames matched. The CLI with the same sample and recorded reply kept +0.30 EV, corrected Shadows to +12, and validated and applied the recipe while preserving the original hash.

分发包 / Signed IPA `target/ios-release/app-store-shadow-detail/LumaSway.ipa`, SHA-256 `e19d5fff7aba0fca7f78101bcfd5237c40e010e7b574886979adfd91b05d6146`。已核对分发签名与匹配的 App Store 描述文件，并生成 `target/ios-release/signing-proof-shadow-detail/china-app-features.json`、证书、公钥及有效期。从 IPA 提取的证书与上一候选字节一致。 / Local verification checked the distribution signature and matching App Store provisioning. The China filing evidence in `target/ios-release/signing-proof-shadow-detail/` includes the IPA-linked feature fields, certificate, public key and validity dates. The extracted certificate matched the previous candidate byte for byte.

iOS 18.5 和 26.5 各通过 52 项常规 Release 回归。iOS 26.5 单独通过中英文最大字号 Agent 工作流、内置顾问转手动编辑以及 429 限流后重新授权的 UI 用例。最大字号首轮受专用模拟器已有的 Ollama 偏好影响，启动时临时指定内置顾问后两种语言均通过。Rust 工作区通过 63 项。 / Both runtimes passed 52 regular Release tests. Separate iOS 26.5 checks passed both languages at the largest accessibility text size, the local advisor's manual editing handoff, and fresh authorization after an HTTP 429. The first accessibility run inherited an Ollama preference from the QA simulator. An explicit built-in advisor preference for the test launch restored the intended test path in both languages. The Rust workspace passed 63 tests.

中国区支持站重新本地预部署，7 个 HTTP 路径检查通过。App Store Connect 仍返回 0 条对应记录，iPhone 12 锁屏状态探测超时。阿里云正式部署、备案材料回读、相机本体联调与摄影师验收待继续。 / The Mainland China support site was staged locally again and all seven HTTP routes passed. App Store Connect still returned zero matching records, and the physical iPhone 12 lock-state probe timed out. Alibaba Cloud production deployment, filing readback, physical camera interoperability and photographer acceptance remain pending.

取证文件 / Evidence in `target/ios-verification/` includes `agent-qwen3-shadow-detail-review/index.html`, `ios26-shadow-detail-replay.xcresult`, `ios18-shadow-detail-release.xcresult`, `ios26-shadow-detail-release.xcresult`, `ios26-shadow-detail-accessibility-rerun.xcresult`, `ios26-shadow-detail-provider-recovery.xcresult`, `shadow-detail-cli-replay.txt` and `shadow-detail-workspace.log`. The support-site check is `target/ios-release/china-shadow-detail/smoke.txt`.

## RAW 项目副本恢复与立即打开 · Opening a restored RAW project

恢复副本时先验证包结构、原片和 LUT 哈希及修订历史，并在暂存中完成解码和首帧渲染。Rust 将验证后的项目目录原子移入项目库，并把已有会话切到新路径。恢复后可以立即打开已就绪的 RAW 帧，沿用项目库单个会话、3600 万像素和 15 秒的缓存上限。失败的移动保留暂存会话，App 会清理暂存。 / Restoration validates the package, source and LUT hashes, and edit history before decoding and rendering a frame in staging. Rust atomically moves the validated directory into the library and updates the existing session’s path. Opening can reuse the ready RAW frame under the existing one-session, 36-megapixel and 15-second cache limits. A failed move leaves the staging session valid for cleanup by the app.

iPhone 17 Pro iOS 26.5 Release 模拟器使用固定 24 MP Canon EOS R6 Mark II CR3，以同一构建交替运行三次保留缓存和三次清除缓存。从编辑器打开请求到帧就绪，中位数由 1,182.95 ms 降至 10.55 ms，约 112 倍。包含项目复制和校验后，从恢复请求到帧就绪的中位数由 2.54 秒降至 1.41 秒，减少约 44%。两条路径的首帧哈希一致。热开后提交的修订保存在新项目，源副本保留原来的历史。 / The iPhone 17 Pro iOS 26.5 Release simulator used the pinned 24 MP Canon EOS R6 Mark II CR3 with three alternating retained-cache and cleared-cache runs on the same build. Median editor-open request to frame-ready time fell from 1,182.95 ms to 10.55 ms, about 112×. Median restore request to frame-ready time, including copy and validation, fell from 2.54 to 1.41 seconds, about 44%. The first-frame hashes matched. An edit after a warm open committed to the new project, and the source package retained its prior history.

iOS 18.5 原生「文件」从冷启动打开一份已编辑 JPEG 和一份 Sony α7C II ARW 便携副本。Sony 项目显示 RAW，应用风格后产生修订 1，源副本仍为修订 0，原片 SHA-256 一致。终止 App 后，从最近项目重新打开，已应用的参数保留。 / The iOS 18.5 native Files app opened an edited JPEG and a portable Sony α7C II ARW from a cold start. The Sony project showed RAW and applying a look created revision 1. The source package remained at revision 0 and the original SHA-256 matched. After relaunch, opening from Recents showed the applied settings.

签名候选 / Signed candidate `target/ios-release/app-store-restored-raw/LumaSway.ipa`，SHA-256 `aa8df1d3086286377efe8a11f92559dd5118cf9d872af2c886d4ebe5341c7358`。核验了分发签名、描述文件和双语隐私资源，并刷新了 `target/ios-release/signing-proof-restored-raw/china-app-features.json`。 / Local verification covered distribution signing, provisioning and bilingual privacy resources. The China filing feature sheet was regenerated from this IPA.

iOS 18.5 和 26.5 各通过 53 项常规 Release 回归，无失败或跳过。Rust 工作区通过 64 项，macOS Swift 桥接通过现有回归。iPhone 12 锁屏状态查询超时，App Store Connect 仍返回 0 条对应记录。 / Both iOS 18.5 and 26.5 passed 53 regular Release tests with zero failures or skips. The Rust workspace passed 64 checks and the macOS Swift bridge passed its existing test. The iPhone 12 lock-state query timed out, and App Store Connect returned zero matching records.

取证文件 / Evidence in `target/ios-verification/` includes `ios26-project-restore-session-final-focused.xcresult`, `ios18-restored-raw-release.xcresult`, `ios26-restored-raw-release.xcresult`, `restored-raw-files-ios18-evidence.txt`, `restored-raw-files-ios18-sony-evidence.txt`, `restored-raw-files-ios18-sony-history.png`, `restored-raw-files-ios18-sony-reopened.png`, `project-restore-session-workspace.log` and `project-restore-session-mac-swift.log`.

## 最近项目的加载预览与大字号 · Recent project loading preview and accessibility text

最近项目缩略图在后台解码。打开超过 140 ms 且有已保存缩略图的项目时，等待页显示该缩略图、来源标签和取消按钮，真正的编辑画布仍在解码完成后显示。iOS 18.5 的 Nikon Z f NEF（6048 × 4032）和 iOS 26.5 的 Fujifilm X-T5 RAF（7728 × 5152）均验证先显示正确的项目缩略图，取消可返回最近项目，重新打开可进入 RAW 编辑器。原片和项目清单的 SHA-256 与初始文件一致。 / Recents decodes thumbnails off the main thread. If opening takes more than 140 ms and a saved thumbnail is available, the waiting screen displays that thumbnail, its source label and Cancel. The editing canvas appears after decoding. Release UI tests on iOS 18.5 with a Nikon Z f NEF (6048 × 4032) and on iOS 26.5 with a Fujifilm X-T5 RAF (7728 × 5152) verified the preview, cancellation and reopening into the RAW editor. The original and project manifest SHA-256 values matched their staged copies.

在 iOS 26.5 生成的 X-T5 真 RAW 项目，使用同一个样片在 iOS 18.5 复现了系统无法重开该原片。新版给出中文兼容提示，关闭后可继续使用项目库，原项目清单和原片哈希均一致。 / A 26.5 X-T5 project using the system's full RAW decoder reproduced an unavailable decoder on iOS 18.5. The updated error gives localized compatibility guidance. The project remains accessible in the library, and both manifest and original hashes matched.

最大字号时，项目库的照片、文件和更多导入按钮改为纵向排列，最近项目每张占一行。缩短可见的「更多导入」文案并保留完整的无障碍名称。iOS 18.5 紧凑屏的中英文截图验证文字可见，iOS 18.5 和 26.5 均通过最大字号的导入入口和菜单检查。 / At the largest accessibility size, the Photos, Files and More buttons stack vertically and Recents uses one card per row. The shorter visible More label retains its full accessibility name. English and Chinese screenshots cover the compact iOS 18.5 device, and both runtimes passed the accessibility-size import and menu checks.

签名候选 / Signed IPA `target/ios-release/app-store-library-preview/LumaSway.ipa`，SHA-256 `42e2d328b1472b13e518f3ded3d545a71a9ce5a72e53935c301843b8ae5332c4`。已核验分发签名、描述文件和隐私资源，并刷新中国区备案字段。 / The distribution signature, profile and privacy resources passed local verification. China filing fields were regenerated from this IPA.

两套系统的常规 Release 回归各通过 53 项，无失败或跳过。最后缩短大字号按钮文案后，两套系统复测了最大字号入口、相机菜单和冷开预览，iOS 18.5 另复测中文兼容提示。iPhone 12 锁屏状态查询超时，App Store Connect 未找到对应商店记录。 / The regular Release suites passed 53 tests each with no failures or skips. After shortening the visible accessibility-size button label, the final build passed separate checks for large-text import controls, the camera entry and cold-open previews on both systems. iOS 18.5 also passed the Chinese decoder guidance check. The iPhone 12 lock-state query timed out and App Store Connect returned no matching record.

取证文件 / Evidence in `target/ios-verification/` includes `ios18-library-final-release.xcresult`, `ios26-library-final-release.xcresult`, `ios18-library-preview-focused.xcresult`, `ios26-library-preview-focused.xcresult`, `ios18-library-preview-large-text.xcresult`, `ios26-library-preview-large-text.xcresult`, `ios18-library-largest-text-zh-final.png`, `ios18-library-largest-text-final.png` and `saved-preview-original-integrity.txt`.

## 相机重传与新版性能回归 · Camera retries and performance regression

同一相机导入面板内，接收端以完整文件名与流式 SHA-256 识别重传。FTP 连接重建或在面板内停止并重新开启接收后，同名且字节相同的文件只保留一份，包括已经导入项目库的文件。协议测试在接收端完成写入后主动断开且不读取完成回复，再重传相同 JPEG、有不同字节的同名 JPEG，以及同字节的不同名 JPEG，逐一核对收件目录和原片哈希。UI 测试以随包 JPEG 和固定 Sony α7C II ARW 验证预览、选片、导入和接收重启。 / Within an open camera sheet, the receiver identifies retries by the filename and a streaming SHA-256. Identical files retain a single receipt across FTP reconnections and receiver restarts, including files already imported into the library. The protocol test disconnects after the original is stored without reading the completion reply, then verifies the inbox and original hashes after resending the same JPEG, changed bytes with the same name, and the same bytes with a different name. The UI test uses the bundled JPEG and pinned Sony α7C II ARW to cover previews, selection, import and restarting the receiver.

同一 Release 构建、同一 24 MP Canon EOS R6 Mark II CR3，每套模拟器各交替测量三次保留缓存和三次清除缓存。iOS 18.5 的编辑器打开中位数从 898.44 ms 降至 3.97 ms，iOS 26.5 从 1,258.43 ms 降至 4.22 ms。计入备份复制与校验后，恢复到首帧的中位数分别从 1.94 秒降至 1.05 秒、从 2.54 秒降至 1.29 秒。两套首帧哈希均一致。 / On the same Release build, each simulator alternated three retained-cache and three cleared-cache runs with the same 24 MP Canon EOS R6 Mark II CR3. Median editor-open time fell from 898.44 ms to 3.97 ms on iOS 18.5 and from 1,258.43 ms to 4.22 ms on iOS 26.5. Including backup copy and validation, median restore-to-frame time fell from 1.94 to 1.05 seconds and from 2.54 to 1.29 seconds respectively. First-frame hashes matched on both runtimes.

签名候选 / Signed IPA `target/ios-release/app-store-camera-retry/LumaSway.ipa`，SHA-256 `3d4c5d78214d2c5eae3db6b68c539a84ceea79fb6217236e763ca6c19a6921d4`。分发签名、描述文件和内置隐私材料通过本地检查，中国区备案字段写入 `target/ios-release/signing-proof-camera-retry/china-app-features.json`。App Store Connect 查询仍无对应记录，iPhone 12 查询超时，Sony 相机本体直连待测。 / Local verification passed for distribution signing, provisioning and bundled privacy materials. China filing fields are in `target/ios-release/signing-proof-camera-retry/china-app-features.json`. App Store Connect returned no matching record, the iPhone 12 probe timed out and physical Sony connectivity remains unverified.

iOS 18.5 和 26.5 的常规 Release 回归各通过 54 项，无失败或跳过。网络服务商用例使用本机 HTTP 替身。 / Each runtime passed 54 regular Release tests with zero failures or skips. The network provider cases used a local HTTP substitute.

取证文件 / Evidence in `target/ios-verification/` includes `camera-retry-regression-ios18.xcresult`, `camera-retry-regression-ios26.xcresult` and `iphone12-camera-retry-readback.json`.

## iPhone 12 真机回归 · iPhone 12 hardware regression

在 iPhone 12（iOS 27.2.1）运行与 `0.1.0 (1)` 候选同源的 Apple Development 签名 Release 测试构建。相机导入和性能套件共通过 11 项，无失败或跳过。真机通过同名同内容重传去重、声明长度校验，以及 Sony α7C II 固定 ARW 的原片导入。 / An Apple Development-signed Release test build from the same source as candidate `0.1.0 (1)` ran on an iPhone 12 (iOS 27.2.1). All 11 camera and performance tests passed with no failures or skips. The device verified identical retransmission handling, declared transfer length and unchanged import of the pinned Sony α7C II ARW.

Mac 向 iPhone 实际 Wi‑Fi 接收端口发送照片，取消半传 JPEG 后重新发送完整 JPEG，再发送 18,927,616 字节的 Sony ARW。JPEG 用时 1.4 秒，ARW 用时 14.1 秒，两份原片在接收和创建项目后都与发送端的 SHA-256 一致。第一次读取使用 5 秒 CoreDevice 限时，未及时取得临时会话。以 CoreDevice 设备标识和 15 秒读取限时重新取得会话后完成传输。更新脚本后独立复跑也通过，JPEG 和 ARW 分别用时 1.4 秒和 16.6 秒。相机菜单、固件连接和相机侧选片仍需实体机身。 / The Mac sent photos to the iPhone’s Wi-Fi receiver. It canceled a partial JPEG, sent a complete JPEG, then sent an 18,927,616-byte Sony ARW. The transfers took 1.4 s and 14.1 s respectively. The received and imported originals matched the sender’s SHA-256 values. The first attempt used a five-second CoreDevice read timeout and did not retrieve the session in time. Using the CoreDevice identifier and a 15-second read retrieved the session and allowed the transfer to complete. A separate run with the updated script passed, taking 1.4 s for JPEG and 16.6 s for ARW. Camera menus, firmware and on-camera selection still require a physical camera.

24 MP Canon EOS R6 Mark II CR3 首次导入至首帧 2.10 秒，30 次预览 p50/p95 为 8.33/8.72 ms，全尺寸 TIFF16 导出 420 ms。进程峰值 RSS 为 1002 MiB，测量前后系统热状态正常。恢复同一份项目时，三轮交替保留、清除缓存的对照中，编辑器打开阶段中位数从 1537.59 ms 降到 6.18 ms（约 249 倍）。计入复制和校验后，从恢复到首帧从 3.14 秒降到 1.57 秒，首帧像素哈希一致。 / The 24 MP Canon EOS R6 Mark II CR3 took 2.10 s from first import to first frame. Across 30 previews, p50/p95 were 8.33/8.72 ms. Full-size TIFF16 export took 420 ms. Peak process RSS was 1002 MiB and thermal state was nominal before and after. In three alternating retained-cache and cleared-cache restore runs, median editor-open time fell from 1537.59 ms to 6.18 ms (about 249×). Including copy and validation, restore-to-frame fell from 3.14 s to 1.57 s. First-frame pixel hashes matched.

真机 XCUITest 运行器启动后未与 Xcode 建立连接，退出码为 74。本轮真机通过项来自 App 内的集成与性能套件，界面流程的通过记录来自 iOS 18.5 和 26.5 模拟器。 / The physical XCUITest runner exited with code 74 before connecting to Xcode. The physical passes in this run came from the in-app integration and performance suites. The UI workflow passes came from the iOS 18.5 and 26.5 simulators.

取证文件 / Evidence in `target/ios-verification/` includes `iphone12-current-hardware.xcresult`, `iphone12-current-hardware.log`, `iphone12-current-hardware-direct.sender.log`, `iphone12-current-lan-replay.xcresult`, `iphone12-current-lan-replay.sender.log` and `iphone12-current-native-ui.xcresult`.

## 取消项目恢复和副本准备 · Cancelling project transfers

从「文件」恢复可携带项目和从最近项目准备副本时，项目库提供取消。取消会请求停止尚未获得访问权限的文件协调，并在当前复制或解码步骤返回后清理临时目录。若恢复刚发布就收到取消，项目库会清理这份尚未显示的新项目和缩略图。 / The library offers Cancel when restoring a portable project from Files or preparing a copy from Recents. Cancellation interrupts pending file coordination and clears temporary files after any active copy or decoding step returns. If cancellation arrives just after publication, the library clears the newly imported project and thumbnail before displaying them. [Apple file coordinator cancellation](https://developer.apple.com/documentation/foundation/nsfilecoordinator/cancel())

iOS 18.5 和 26.5 的聚焦 Release 测试各通过 3 项。用一个延迟授予读取权限的文件呈现器，取消后无需等待该呈现器释放读取便可恢复操作，最近项目、源清单和暂存目录均保持原样。用同一份 JPEG 项目重试后核对原片 SHA-256，并复测包含 LUT 和撤销历史的项目，以及损坏项目的拒绝路径。 / Each runtime passed three focused Release tests. A file presenter held read access until asked to release it. Cancellation returned before that release, leaving Recents, the source manifest and the staging directory unchanged. Retrying the JPEG package preserved the original SHA-256. The tests also covered a project with a LUT and redo history and rejection of a damaged package.

两套模拟器另用系统文件打开入口发起 Sony α7C II ARW 项目恢复。这个测试项目含 6,500 条已保存的修订。在界面取消后，最近项目数量不变，重新打开同一份文件成功进入 RAW 编辑器。两套环境下源包 6,503 个文件的 SHA-256 在测试前后均一致。另以随包 JPEG 验证取消副本准备后暂存目录与原项目保持原样，再准备一次可取得与原片一致的副本。 / Both simulators invoked the system file-open entry point for a Sony α7C II ARW project with 6,500 saved revisions. Cancelling left the Recents count unchanged. Opening the same file again entered the RAW editor. All 6,503 files in the source package retained their SHA-256 values on both runtimes. A separate test with the bundled JPEG cancelled copy preparation, confirmed the staging directory and original project were intact, and retried successfully with a byte-identical original in the copy.

签名候选 / Signed IPA `target/ios-release/app-store-project-transfer-cancel/LumaSway.ipa`，SHA-256 `0fa01233a092d0d935c40130f7692fdf5c50d9c5eb15df6f77d28d5c0c440f2f`。已核验分发签名、描述文件、内置隐私材料和中国区备案字段。 / Local verification covered distribution signing, provisioning, bundled privacy materials and the China filing fields.

两套模拟器的常规 Release 回归各通过 55 项，无失败或跳过。本轮 iPhone 12 的连接状态探测超时。 / The regular Release suite passed 55 tests with zero failures or skips on each simulator. The iPhone 12 connection probe timed out in this round.

取证文件 / Evidence in `target/ios-verification/` includes `project-transfer-cancel-regression-ios18.xcresult`, `project-transfer-cancel-regression-ios26.xcresult`, `project-transfer-cancel-focused-ios18.xcresult`, `project-transfer-cancel-focused-ios26.xcresult`, `project-transfer-cancel-final-ios18.xcresult`, `project-transfer-cancel-final-ios26.xcresult` and `project-transfer-cancel-source-integrity.txt`.

## 紧凑屏最近项目卡片 · Recent projects on compact screens

在 375 pt 宽的 iPhone SE 模拟器，旧版双列项目中，右侧横图卡片的左缘位于 175 pt，越过了左列卡片的右缘。新版先按列确定缩略图的尺寸，再填充并裁切照片，标题及日期也限制在本列。项目菜单保留 44 × 44 pt 点按区域，最大辅助功能字号下每个项目占一行，可见标题最多两行。VoiceOver 标签保留完整项目名，日期作为单独的值。 / On the 375 pt iPhone SE simulator, the old right landscape card started at 175 pt, overlapping the left card. The new layout sizes thumbnails from the column before filling and cropping the image. The title and date stay within the same column. The action menu has a 44 × 44 pt hit target. At the largest accessibility size, each project takes one row and shows a title up to two lines. VoiceOver receives the full project name and the date as a separate value.

Release 界面用例使用竖幅街景、Canon CR3 的横幅内嵌 JPEG，以及中英文长文件名。iOS 18.5 和 26.5 均通过普通字号双列和最大辅助功能字号单列的用例。检查包含卡片宽度和边界、菜单的点按位置，并逐一选择删除后核对确认框里的完整项目名，最后取消。 / Release UI tests used a portrait street scene, the landscape JPEG embedded in a Canon CR3, and long English and Chinese filenames. Both iOS 18.5 and 26.5 passed the regular-size two-column and largest-accessibility-size single-column tests. They checked the cards’ widths and bounds, verified each menu could be tapped, and matched each Delete confirmation to the full name of the intended project before cancelling.

签名候选 / Signed IPA `target/ios-release/app-store-recents-final/LumaSway.ipa`，SHA-256 `28d823555de5bb44d3527aeac65dd709c19839e64d019d58eba262475b03fc0d`。本地校验覆盖分发签名、描述文件、内置隐私材料和中国区备案字段。App Store Connect 仍无对应商店记录。 / Local verification covered distribution signing, provisioning, bundled privacy materials and the China filing fields. App Store Connect returned no matching app record.

卡片列宽修复后，iOS 18.5 与 26.5 的常规 Release 回归各通过 56 项，无失败或跳过。最终调整菜单图标尺寸后，两套系统各复测普通字号与最大辅助功能字号。iPhone 12 本轮连接状态探测超时。 / After the column fix, each runtime passed 56 regular Release tests with zero failures or skips. After the final menu icon sizing change, both runtimes passed the regular and largest accessibility text checks. The iPhone 12 connection probe timed out.

取证文件 / Evidence in `target/ios-verification/` includes `recents-columns-baseline-ios18.xcresult`, `recents-columns-baseline-ios18.png`, the `recents-columns-regression-ios18.xcresult` and `recents-columns-regression-ios26.xcresult` suites, and the `recents-final-grid-ios18`, `recents-final-grid-ios26`, `recents-final-accessibility-ios18` and `recents-final-accessibility-ios26` result bundles and screenshots.

## 相册中的 RAW+JPEG 原片 · RAW+JPEG originals in Photos

将固定的 Sony α7C II ARW 和由它生成的 JPEG 作为一个模拟器相册条目的两个资源，JPEG 为主资源。两个系统的普通「照片」入口都返回 JPEG。新增「更多导入方式 → 相册 RAW 原片」在用户选片后单独请求相册权限，读取该条目的 RAW 资源。普通选片入口仍使用系统提供的版本。 / A single Photos fixture paired the pinned Sony α7C II ARW with a JPEG rendered from it and set the JPEG as its primary resource. The regular picker returned JPEG on both runtimes. The optional RAW original entry requests Photos access after selection and reads the paired RAW resource. The regular picker uses the representation provided by iOS. [Apple Photos asset resources](https://developer.apple.com/documentation/photos/phassetresourcetype/alternatephoto)

iOS 18.5 和 26.5 均通过三条专项流程。允许权限时打开 RAW、提交第 1 条修订并导出 4608 × 3072 JPEG，项目内 ARW 的 SHA-256 与固定样片一致。拒绝权限时显示相册权限提示，RAW 入口不打开编辑器，普通「照片」仍可导入该项的 JPEG 并完成编辑和导出。 / Both simulators passed three dedicated flows. With Photos access granted, the app opened RAW, committed revision 1 and exported a 4608 × 3072 JPEG. The stored ARW SHA-256 matched the pinned source. With access denied, the RAW entry showed permission guidance without opening the editor. The regular Photos picker still imported the JPEG and completed editing and export.

内置隐私说明与支持站都加入了这一可选流程的权限用途。已用本地预部署配置验证 7 个站点路径和中英文隐私页。 / The bundled policies and support site explain why the optional flow requests access. The locally staged site passed all seven routes, including both privacy pages.

签名候选 / Signed IPA `target/ios-release/app-store-photos-raw-final/LumaSway.ipa`，SHA-256 `0b143f1bf7e1fe238ef71505f1922e56324fb8b6680d8ad8cca757f580c0d417`。已核验分发签名、描述文件、中文和英文相册权限用途、随包隐私文本及中国区备案字段。 / Local checks verified distribution signing, provisioning, the English and Simplified Chinese Photos purpose strings, bundled privacy policies and China filing fields.

两套模拟器的常规 Release 套件各通过 56 项，无失败或跳过。iPhone 12 成功安装并启动与候选同源的开发签名 Release 构建。相册配对照片及其权限分支的专项证据来自模拟器。 / Both regular Release suites passed 56 tests with zero failures or skips. The iPhone 12 installed and launched the development-signed Release build from the candidate’s source. The Photos pair and permission workflow evidence comes from the simulators.

取证文件 / Evidence in `target/ios-verification/` includes the `photos-raw-original-ios18`, `photos-raw-original-ios26`, `photos-raw-jpeg-ios18`, `photos-raw-jpeg-ios26`, `photos-raw-denied-ios18`, `photos-raw-denied-ios26`, `photos-raw-original-regression-ios18` and `photos-raw-original-regression-ios26` result bundles, plus `photos-raw-original-integrity.txt`, `iphone12-photos-raw-install.json` and `iphone12-photos-raw-launch.json`. Site evidence is in `target/ios-release/photos-raw-original-site-smoke.log`.

## 有限相册授权与恢复导入 · Limited Photos access and import recovery

iOS 18.5 和 26.5 的 Release 模拟器先使用带 JPEG 主资源和 Sony α7C II ARW 副资源的相册条目，选择系统「有限访问」，并授权所选照片，验证可直读 ARW。随后在新的权限会话中先授权另一张照片，确认原片导入停在授权提示。点「管理相册访问」将当前所选照片加入权限范围后，弄影继续导入该照片，无需重新选片。两套系统均生成第 1 条修订，导出 4608 × 3072 JPEG，项目原片 SHA-256 与固定 ARW 样片一致。 / On iOS 18.5 and 26.5 Release simulators, the Photos fixture used a JPEG primary resource and a Sony α7C II ARW alternate. The test first granted limited access to the selected photo and imported its RAW. In a fresh permission session, it granted access only to a different photo and confirmed import stopped at the access prompt. Adding the intended photo with Manage Photos Access resumed the same import. Both runtimes committed revision 1, exported a 4608 × 3072 JPEG, and matched the project original’s SHA-256 to the pinned ARW. [Apple’s limited-library picker](https://developer.apple.com/documentation/photos/phphotolibrary/presentlimitedlibrarypicker%28from%3Acompletionhandler%3A%29)

两套系统均验证了退出管理且保持原有授权时返回项目库，以及系统拒绝相册访问时显示「打开系统设置」。这两条路径都未进入编辑器。 / Both runtimes verified that leaving the limited-library picker with the existing selection returned to the project library. A denied Photos request instead offered Open Settings. Neither path opened the editor.

签名候选 / Signed IPA `target/ios-release/app-store-photos-limited-access/LumaSway.ipa`，SHA-256 `4546fb0aace45e25a6facc481e3b6c65a2a06375304e754d4b96a9e2df939017`。本地核验覆盖分发签名、描述文件、中英文相册权限用途、随包隐私说明及中国区备案字段。iPhone 12 成功安装并启动同源的开发签名 Release 构建。 / Local checks covered distribution signing, provisioning, English and Simplified Chinese Photos purpose strings, bundled policies and China filing fields. The iPhone 12 installed and launched the development-signed Release build from the same source.

两套模拟器的常规 Release 回归各通过 56 项，无失败或跳过。iPhone 12 本轮核验了安装和启动，有限授权的专项结果来自模拟器。 / Both simulators passed 56 regular Release tests with zero failures or skips. The iPhone 12 confirmed installation and launch. Limited-access workflow results come from the simulators.

取证文件 / Evidence in `target/ios-verification/` includes the `photos-limited-baseline-ios18`, `photos-limited-baseline-ios26`, `photos-limited-recovery-final-ios18`, `photos-limited-recovery-final-ios26`, `photos-limited-keep-ios18`, `photos-limited-keep-ios26`, `photos-limited-denied-ios18`, `photos-limited-denied-ios26`, `photos-limited-regression-ios18` and `photos-limited-regression-ios26` result bundles, `photos-limited-recovery-integrity.txt`, `iphone12-photos-limited-install.json` and `iphone12-photos-limited-launch.json`.

## 本地批量导入失败与单独重试 · Local batch failure and selective retry

iOS 18.5（iPhone SE）和 26.5（iPhone 17 Pro）的 Release 模拟器在系统「文件」中多选一张随包 JPEG、一张损坏的 JPEG 和一张固定 Sony α7C II ARW。两套系统都提示已导入 2 张并显示损坏文件名。关闭提示后，项目库继续显示导入数量及「重试失败的照片」。用有效 JPEG 数据修复文件后，重试只导入这一项。每套系统分别留下三个项目，原片与对应输入的 SHA-256 一致，ARW 归类为 4608 × 3072 线性 RAW。原生集成测试另用 JPEG、损坏 JPEG 和 HEIC 验证失败前后的成功项都能保留。 / Release simulators on iOS 18.5 (iPhone SE) and 26.5 (iPhone 17 Pro) selected a bundled JPEG, a damaged JPEG and the pinned Sony α7C II ARW through the system Files picker. Both reported two imports and displayed the damaged filename. The library kept the count and Retry failed photos action after the alert closed. After replacing the damaged contents with valid JPEG data, retry imported the remaining file. Each runtime retained three projects whose originals matched their inputs by SHA-256, and classified the 4608 × 3072 ARW as linear RAW. A native integration test separately used JPEG, damaged JPEG and HEIC to verify that successes before and after the failed file survived.

签名候选 / Signed IPA `target/ios-release/app-store-batch-failure/LumaSway.ipa`，SHA-256 `9d2b4cd8de28e735e8417e92fba4b216750767fac1bc6cc57848ffb7dc9bad69`。分发签名、描述文件、内置隐私说明和中国区备案字段通过本地核验。iPhone 12 安装并启动同源的开发签名 Release 构建。 / Local checks verified distribution signing, provisioning, the bundled privacy policies and the China filing fields. The iPhone 12 installed and launched the development-signed Release build from the same source.

iPhone 12（iOS 27.2.1）的同源 Release 测试构建通过 6 项性能测试及 1 项批量失败恢复集成测试，无失败或跳过。固定 24 MP Canon EOS R6 Mark II CR3 项目在清除与保留已验证会话之间交替恢复，各三次。保留会话时，编辑器打开阶段中位数从 1,538.42 ms 降到 7.01 ms（约 220 倍），计入文件复制及验证的完整恢复从 3.11 s 降到 1.60 s（耗时减少约 49%），首帧像素哈希一致。首次 RAW 首帧单次测得 2.48 s，30 次调整预览 p50/p95 为 8.49/8.67 ms。 / The matching-source Release test build passed six performance tests and one batch recovery integration test on an iPhone 12 (iOS 27.2.1), with zero failures or skips. The same 24 MP Canon EOS R6 Mark II CR3 project was restored three times each with the verified session discarded and retained, in alternating order. Keeping the session reduced the median editor-open phase from 1,538.42 ms to 7.01 ms (about 220×). Including file copying and verification, median restore-to-frame fell from 3.11 s to 1.60 s (about 49% less time), with identical first-frame pixel hashes. A separate single first-frame measurement was 2.48 s, and 30 adjustment previews had p50/p95 latencies of 8.49/8.67 ms.

iOS 18.5 和 26.5 的常规 Release 回归各通过 56 项，无失败或跳过，服务商网络测试使用本地 HTTP 替身。App Store Connect 复查仍无 `com.lumasway.ios` 商店记录。 / The regular Release suites passed 56 tests on each simulator with zero failures or skips. Provider networking cases used a local HTTP substitute. A fresh App Store Connect lookup returned zero records for `com.lumasway.ios`.

取证文件 / Evidence in `target/ios-verification/` includes the `batch-failure-focus-ready-ios18`, `batch-failure-focus-ready-ios26`, `batch-failure-full-ready-ios18`, `batch-failure-full-ready-ios26` and `iphone12-batch-failure-performance` result bundles, plus `batch-failure-source-integrity.txt`, `iphone12-batch-failure-install.json` and `iphone12-batch-failure-launch.json`.

## 重复恢复同一 RAW 原片的项目副本 · Restoring another project copy of the same RAW

恢复项目时仍逐个校验并复制原片、LUT 和修订。若内存还保留已校验的同一 RAW 原片，且分类、尺寸和解码器一致，新的项目会话可共享解码结果，相同配方也可复用首帧。可变项目状态和修订文件各自独立。单个会话的 36 MP 和 15 秒闲置限制继续适用。 / Restore still verifies and copies the original, LUT files and revisions. If the same verified RAW is in memory and its classification, dimensions and decoder match, the new project session can share the decoded pixels. A matching recipe can also reuse the first frame. Each copy keeps independent project state and revision files. The single-session, 36 MP and 15-second idle limits still apply.

同一份 24 MP Canon EOS R6 Mark II CR3，清除与预留已校验会话各测三次。下表从开始恢复到完整的 1400 px 编辑器首帧，包含文件校验、复制及创建独立项目。 / The pinned 24 MP Canon EOS R6 Mark II CR3 was restored three times each without and with a previously verified session. The medians include file verification, copying, independent project creation and the full 1400 px editor frame.

| Release 环境 / Environment | 无可复用会话 / Cold median | 复用会话 / Reused median | 加速 / Speedup |
| --- | ---: | ---: | ---: |
| iPhone 12 · iOS 27.2.1 | 1,546.66 ms | 26.42 ms | 58.5× |
| iPhone SE 模拟器 / Simulator · iOS 18.5 | 1,031.36 ms | 19.19 ms | 53.8× |
| iPhone 17e 模拟器 / Simulator · iOS 26.5 | 1,212.06 ms | 17.02 ms | 71.2× |

每个环境通过五项 Release 专项测试，覆盖相同配方复用同一首帧、不同配方得到正确像素、编辑副本保留原项目历史、损坏原片无法恢复、LUT 往返和取消文件协调。Rust FFI 四项测试验证共享同一份解码缓冲及摘要不匹配时回退。 / All five focused Release tests passed on each runtime. They covered reusing the exact frame for the same recipe, rendering the correct pixels for a changed recipe, preserving the source history after editing a copy, rejecting a damaged original, LUT round-tripping and cancelling a coordinated file read. The four Rust FFI tests included sharing the same decoded buffer and falling back when the digest did not match.

iPhone 12 另通过 11 项相机导入与性能回归，无失败或跳过。重复恢复中位数复测为 1,597.98 ms 和 26.83 ms。相机回归检查 JPEG 和 Sony α7C II ARW 样片经过接收管线入库，以及部分传输和重传。 / The iPhone 12 passed 11 additional camera import and performance tests without failures or skips. The two restore medians were 1,597.98 ms and 26.83 ms on this second run. Camera tests covered JPEG and pinned Sony α7C II ARW ingestion through the receiver, plus partial transfers and retransmission.

签名候选 / Signed IPA `target/ios-release/app-store-verified-raw-copy/LumaSway.ipa`，SHA-256 `e494d82f733d32a5a76ff949e54acfeb2ffd4806952dcc9aa8868036d91b1c2f`。分发签名、描述文件、内置隐私材料和中国区备案字段通过本地校验。iPhone 12 已安装并启动同源的开发签名 Release 归档。 / Local checks verified distribution signing, provisioning, bundled privacy materials and China filing fields. The iPhone 12 installed and launched the development-signed Release archive from the same source.

iOS 18.5 和 26.5 各通过 57 项常规 Release 回归，无失败或跳过，服务商网络用例使用本地 HTTP 替身。App Store Connect 复查仍无弄影商店记录。 / Each simulator passed 57 regular Release tests with zero failures or skips. Provider network tests used a local HTTP substitute. App Store Connect still returned no LumaSway app record.

取证文件 / Evidence in `target/ios-verification/` includes the `verified-raw-copy-first-iphone12`, `verified-raw-copy-first-ios18`, `verified-raw-copy-first-ios26`, `verified-raw-copy-hardware-regression`, `verified-raw-copy-regression-ios18` and `verified-raw-copy-regression-ios26` result bundles, plus `verified-raw-copy-rust-final.log`, `iphone12-verified-raw-copy-install.json` and `iphone12-verified-raw-copy-launch.json`.

## 相机密码复用与清除 · Reusing and clearing the camera password

相机导入默认使用临时密码，同一面板内停止后再次开启接收时可以沿用。开启「沿用相机密码」后，把密码保存在当前 iPhone 的钥匙串中，仅在设备解锁时可用。停止接收后可以关闭此选项，删除已保存的密码，并生成新密码。FTP 登录被拒绝时，接收页提示检查相机里的用户名和密码。 / Camera import defaults to a temporary password and keeps it when the receiver restarts within the same sheet. Reuse camera password saves it in the current iPhone’s Keychain, with access while unlocked. Turning the option off while the receiver is stopped deletes the saved value and generates a new password. Rejected FTP logins prompt the user to check the camera’s credentials.

iOS 18.5 和 26.5 的 Release 界面测试分别用局域网接收器的回环地址连通 FTP。打开选项后关闭面板并重启 App，以相同密码重新登录。停止接收后关闭选项，再次重启时确认旧密码返回 530，界面显示检查密码提示。使用新密码成功登录后提示消失。初次自动化点在整行中心，未触发右侧的系统开关。改为点按开关后完成两个系统的验证。 / The Release UI test on iOS 18.5 and 26.5 authenticated to the receiver over loopback. It enabled the option, closed the sheet, relaunched the app and signed in again with the original password. It then stopped reception, disabled the option and relaunched. The old password received a 530 response and the UI displayed credential guidance. The new password worked and cleared the guidance. The initial automation tapped the row center. Both runtimes passed after it targeted the trailing native switch.

签名候选 / Signed IPA `target/ios-release/app-store-camera-password/LumaSway.ipa`，SHA-256 `3031513c42ea2734117a33c028646d8c00057b0b2820039f1434b2ff5879e3f3`。分发签名、描述文件、内置隐私说明及中国区备案字段通过本地核验。用同份双语隐私说明生成的阿里云站点草稿在本地通过七条路径检查。 / Local checks verified distribution signing, provisioning, the bundled privacy policies and China filing fields. The Alibaba Cloud draft uses the same bilingual policies and passed all seven local route checks.

iOS 18.5 和 26.5 的常规 Release 回归每套先通过 56 项。两个既有 FTP 测试需要接收新增的登录拒绝事件，更新测试后，每套系统的 6 项相机专项全部通过。按测试标识合并结果后，每套系统 58 项均通过。真机这轮未建立测试会话，Xcode 在测试运行器启动前丢失连接，设备安装重试也超时。 / The regular Release run passed 56 tests on each runtime. Two existing FTP tests needed to consume the new login rejection event. After updating the tests, all six camera checks passed on each runtime. Combining the results by test identifier yields 58 passing checks per runtime. The physical run did not establish a test session. Xcode lost its connection before the runner launched, and the device installation retry timed out.

取证文件 / Evidence in `target/ios-verification/` includes the `camera-password-regression-ios18`, `camera-password-regression-ios26`, `camera-password-final-ios18`, `camera-password-final-ios26` and `camera-password-lan-retry-iphone12` result bundles, plus `camera-password-coverage.txt` and `iphone12-camera-password-retry-install.json`. The site evidence is `target/ios-release/camera-password-site-smoke.log`.

## Agent 方案卡片与撤销重做 · Proposal cards and undo/redo

在同一张演示 JPEG 中依次应用本地顾问的黑白方案、手动曝光和本地顾问的提亮阴影方案。基线在两处失败。撤销到两个方案都已移除时，较早的卡片仍显示已应用。重做到第二个方案时，卡片仍显示已撤销。新版按编辑请求的标识回放实际修订历史，校正对话里的状态。 / A bundled JPEG received a black-and-white suggestion from the local advisor, a manual exposure edit, and a shadow-lift suggestion. The baseline failed two assertions. After undoing both proposals, the earlier card still appeared applied. After redoing the second proposal, its card still appeared undone. The updated model follows original edit request identifiers through the saved history to update the cards.

iOS 18.5 和 26.5 各通过两项 Release 专项。原生集成测试验证上述顺序、连续重做、撤销后再手调产生新分支，以及重开后配方和历史一致。界面测试通过实际的「历史」面板执行撤销和重做，核对卡片状态。返回项目库再重开时，修订仍在历史面板内，对话显示新会话的入口。 / Both iOS 18.5 and 26.5 passed the two focused Release tests. The native test covered the sequence, repeated redo, branching with a manual edit after undo, and reopening with the saved recipe and history. The UI test used the History panel to undo and redo an applied proposal and checked the card status. Reopening from Recents retained the history and opened a new chat session.

签名候选 / Signed IPA `target/ios-release/app-store-agent-undo/LumaSway.ipa`，SHA-256 `cd992433f98004b75b3a70d0ef19e4eed2e042920a4165d7bd79f4b1c82dad13`。已核验分发签名、描述文件、随包隐私说明和中国区备案字段。 / Local verification covered distribution signing, provisioning, bundled privacy policies and China filing fields.

两套模拟器在最大辅助功能字号下分别通过中英文 Agent 流程，验证系统键盘、候选对比、应用和手调保存。iOS 26.5 另用本地 HTTP 替身验证返回 429 后保留草稿，取消时不发送，重新同意后才取得方案。iPhone 12 本轮连接状态探测超时。App Store Connect 查无 `com.lumasway.ios` 商店记录。 / Each simulator passed both English and Simplified Chinese Agent workflows at the largest accessibility text size, covering the system keyboard, proposal comparison, applying a proposal and saving a manual adjustment. A separate iOS 26.5 test with a local HTTP substitute preserved the draft after a 429, withheld the retry when the user cancelled and obtained a proposal after fresh consent. The iPhone 12 connection probe timed out. App Store Connect returned no record for `com.lumasway.ios`.

iOS 18.5 和 26.5 各通过 59 项常规 Release 回归，无失败或跳过。网络服务商用例使用本地替身。 / Both simulators passed 59 regular Release tests with zero failures or skips. Provider networking cases used a local substitute.

取证文件 / Evidence in `target/ios-verification/` includes the `agent-undo-baseline-ios26`, `agent-undo-focus-ios18`, `agent-undo-focus-ios26`, `agent-undo-full-ios18`, `agent-undo-full-ios26`, `agent-undo-accessibility-ios18`, `agent-undo-accessibility-ios26` and `agent-undo-provider-recovery-ios26` result bundles and `iphone12-agent-undo-lock.json`.

## 长历史项目的打开与分页 · Opening projects with long histories

项目库打开编辑器时读取当前配方、当前修订和上一条修订。「历史」面板先显示最新一页，每次最多 24 条，可以继续加载更早的编辑。便携项目恢复仍核对原片、LUT 和每条修订。该版本的 Agent 方案状态仍通过读取完整历史更新。 / The project library reads the current recipe and the two most recent revisions when opening the editor. History loads up to 24 entries at a time and can fetch older edits on demand. Portable project restoration still verifies the original, LUTs and every revision. That build still read the full history when updating Agent proposal state.

同一 Release 构建用随包 JPEG 创建含 6,500 次编辑的项目，每套模拟器在同一解码会话分别测三次完整检查和最近两条检查。首帧另用正常项目库入口重开一次，包含解码和渲染。新路径与完整检查所得的当前配方、上一条修订以及首帧像素一致。分页读完后得到与完整历史相同的 6,501 条记录。 / The Release build used a bundled JPEG project with 6,500 edits. Each simulator timed three complete inspections and three recent-history inspections of the same decoded session. A separate first-frame sample used the normal library reopen path and included decoding and rendering. The current recipe, preceding revision and first-frame pixels matched the full inspection reference. Reading every page yielded the same 6,501 entries as the full history.

| Release 模拟器 / Simulator | 完整检查中位数 / Full inspection median | 最近两条中位数 / Recent inspection median | 编辑状态读取加速 / Inspection speedup | 新版重开至首帧 / Current reopen to first frame |
| --- | ---: | ---: | ---: | ---: |
| iOS 18.5 · iPhone SE | 480.88 ms | 1.009 ms | 476.4× | 47.74 ms |
| iOS 26.5 · iPhone 17 Pro | 468.41 ms | 1.043 ms | 449.2× | 52.65 ms |

两套系统各通过四项专项。系统「文件」用例取消恢复后重试 Sony α7C II RAW 项目，打开修订 6,500，再用「加载更早的编辑」查看第二页的修订 6,453。各自的源包和还原副本共 6,503 个文件与固定 SHA-256 清单一致。Rust 存储和 FFI 的八项测试及 macOS Swift 桥接测试通过。存储测试检查了中途写入失败留下的修订文件，以及旧文件名的读取。 / Both runtimes passed four focused tests. The Files workflow cancelled and retried restoration of a Sony α7C II RAW project, opened revision 6,500 and used Load earlier edits to reach revision 6,453 on the second page. All 6,503 files in each source package and restored copy matched the pinned SHA-256 checksums. Eight Rust store and FFI tests and the macOS Swift bridge test passed. The storage tests covered an orphan left after a manifest write failure and an older revision filename.

签名候选 / Signed IPA `target/ios-release/app-store-paged-history/LumaSway.ipa`，SHA-256 `f2532ba2f02d903248c1c99a389ff50a728eee4c46493514f29a252bcea6ba86`。已核验分发签名、描述文件、随包隐私材料及中国区备案字段。iPhone 12 本轮连接探测超时，App Store Connect 查询仍无商店记录。 / Local checks verified distribution signing, provisioning, bundled privacy materials and China filing fields. The iPhone 12 connection probe timed out, and App Store Connect still returned no matching record.

iOS 18.5 和 26.5 各通过 60 项常规 Release 回归，无失败或跳过。服务商网络测试使用本地替身。 / Each simulator passed 60 regular Release tests with zero failures or skips. Provider network tests used a local substitute.

取证文件 / Evidence in `target/ios-verification/` includes the `paged-history-focus-ios18`, `paged-history-focus-ios26`, `paged-history-full-ios18` and `paged-history-full-ios26` result bundles and `paged-history-source-integrity.txt`, `paged-history-rust-final.log`, `paged-history-macos.log` and `iphone12-paged-history-lock.json`.

## 相机接收的亮屏和后台恢复 · Camera reception and background recovery

相机在前台发送文件时，弄影暂时关闭自动锁屏。传输完成、中断、停止接收或离开接收页时恢复原设置。进入后台会停止接收并清理半传文件。回到接收页时，提示保留需要重发的文件名，已经接收完成的照片仍可选择导入。 / LumaSway keeps the display awake during foreground reception of a camera file. Completing or interrupting a transfer, stopping the receiver or leaving the sheet restores the previous idle-timer setting. Moving to the background stops reception and removes the partial file. On return, the receiver names the file to resend and retains completed photos for selection. [Apple idle-timer guidance](https://developer.apple.com/documentation/uikit/uiapplication/isidletimerdisabled)

基线在 iOS 26.5 上复现了切回 App 后没有重发提示。修复后的两套 Release 模拟器各通过两项专项测试。使用回环 FTP 先发送完整 JPEG，再开始传 Sony α7C II ARW，传输进行中按主屏幕键。返回后旧接收器已停下，页面显示待重发的 ARW。重新开启接收并发送该 ARW 后，收件箱可以选择之前的 JPEG 和重发的 ARW，两个项目中的原片 SHA-256 都与固定样片一致。原生测试另验证系统亮屏标志会开启，并恢复为接管前的设置。 / The iOS 26.5 baseline lost the resend guidance after returning to LumaSway. Each Release simulator passed two focused tests after the fix. The loopback FTP client sent a complete JPEG, started sending the pinned Sony α7C II ARW and pressed Home during the transfer. On return, reception had stopped and the ARW was named in the resend hint. After restarting reception and resending it, both the previous JPEG and the retransmitted ARW could be imported. Their project originals matched the pinned SHA-256 values. A hosted test independently checked that the system idle-timer flag was enabled for reception and restored to its previous value.

签名候选 / Signed IPA `target/ios-release/app-store-camera-background/LumaSway.ipa`，SHA-256 `4b57d87ea9153c2946441352812c51c86b2aca92afe5bbd58c6f37fa0886d34c`。已核验分发签名、描述文件、随包隐私说明和中国区备案字段。iPhone 12 本轮连接探测超时。App Store Connect 查询仍无相应商店记录。 / Local checks verified distribution signing, provisioning, bundled privacy policies and China filing fields. The iPhone 12 connection probe timed out, and App Store Connect returned no matching record.

iOS 18.5 和 26.5 的常规 Release 回归各通过 62 项，无失败或跳过。关闭相机导入面板后，两套专用模拟器的暂存目录均为空。服务商网络用例使用本地替身。 / Both simulators passed 62 regular Release tests with zero failures or skips. The staging directory was empty after closing Camera Import on both dedicated simulators. Provider network tests used a local substitute.

取证文件 / Evidence in `target/ios-verification/` includes the `camera-background-baseline-ios26`, `camera-background-focus-ios18`, `camera-background-focus-ios26`, `camera-background-full-ios18` and `camera-background-full-ios26` result bundles, plus `camera-background-original-integrity.txt` and `iphone12-camera-background-lock.json`.

## 保存长历史项目 · Saving projects with long histories

2026-12-07，使用随包 JPEG 及 6,500 条生成的项目修订，在同一台 iPhone 17e（iOS 26.5 模拟器、Release）对照。保存计入校验、磁盘提交和编辑模型可用的最新画面。重发计入引擎核对同一请求并返回已保存修订的回执。每个构建单独运行，记录首次保存和后续七次保存的中位数。 / On Dec 7, the same iPhone 17e simulator (iOS 26.5, Release) tested the bundled JPEG with 6,500 generated revisions. Save time includes validation, the durable write, and the updated frame becoming available to the editor model. Replay time includes matching the same request and returning the existing revision receipt. Each build ran independently, recording the first save and the median of the next seven.

| 指标 / Metric | 基线 / Baseline | 优化后 / Updated |
| --- | ---: | ---: |
| 首次保存，优化后计时前已完成后台索引 / First save, after background preparation on the updated build | 170.80 ms | 14.58 ms |
| 连续保存 p50 / Subsequent save p50 | 164.21 ms | 11.59 ms |
| 重发已保存编辑 p50 / Replay of an already saved edit p50 | 149.41 ms | 0.199 ms |

编辑器对至少 512 条修订的可编辑项目在后台准备索引，单次测得 168.18 ms。已打开项目用内存索引定位已提交请求，并从磁盘读取对应原始回执。另一个进程提交或目录变更时重建索引。索引只在磁盘提交成功后更新。iOS 18.5 优化版专项得到 11.02 ms 的保存中位耗时和 0.205 ms 的重发中位耗时。 / The editor prepares the in-memory index in the background for writable projects with at least 512 revisions. Preparation took 168.18 ms in this run. An open project uses the index to find a committed request and reads its receipt from disk. A commit by another process or a history-directory change triggers a rebuild. The index is updated after a successful durable commit. A separate run of the updated build on iOS 18.5 measured medians of 11.02 ms for saving and 0.205 ms for replays.

基准验证全部历史页、保存前后的预览像素及原片字节。共享存储回归覆盖另一个项目句柄提交后重发、同一请求变更载荷、磁盘写入失败后用同一会话重试，以及旧版无补零的修订文件名。iPhone 12 本轮查询超时，性能数字来自模拟器。 / The benchmark verifies all history pages, saved preview pixels and original bytes. The shared-store regressions exercise replay after a commit from a separate handle, a changed payload with the same request ID, retry on the same store after a failed write, and legacy unpadded revision filenames. The iPhone 12 connection probe timed out. These timings come from simulators.

两套模拟器各通过 62 项常规 Release 回归，无失败或跳过，服务商网络用例使用本地 HTTP 替身。24 MP Canon CR3 在每套系统与上一版比对，首帧、修改前画面、方案预览、最后一次保存画面及全尺寸 Display P3 TIFF16 的 SHA-256 均一致。Rust 工作区通过 65 项测试，macOS Swift 桥接验证通过。 / Each simulator passed 62 regular Release tests with zero failures or skips. Provider network cases used a local HTTP substitute. On each runtime, the 24 MP Canon CR3 matched the previous build’s SHA-256 digests for the first frame, Before frame, proposal frame, last saved preview and full-size Display P3 TIFF16. The Rust workspace passed 65 tests and the macOS Swift bridge regression passed.

签名候选 / Signed IPA `target/ios-release/app-store-long-history-save/LumaSway.ipa`，SHA-256 `5b6e53a87d6c35fefc3c6399fc91e1aa491b4cf0ee911eaae36d17d19f32b287`。分发签名、描述文件、内置隐私材料及中国区备案字段通过本地核验。 / Local verification covered distribution signing, provisioning, bundled privacy materials and the Mainland China filing fields.

取证文件 / Evidence in `target/ios-verification/` includes `long-history-save-baseline-ios26`, `long-history-save-final-ios18`, `long-history-save-final-ios26`, `long-history-save-full-ios18` and `long-history-save-full-ios26` result bundles and logs, `long-history-save-final-rust.log` and `iphone12-long-history-save-lock.json`.

## Agent 追问恢复 · Agent follow-up recovery

发送「基于此方案继续」时，授权页显示所附方案的摘要、强度和启用的调整项。发送按钮位于表单下方，方案内容较多时可以滚动查看。停止或失败后，恢复原输入以及仍适用于当前修订的已暂存方案。项目修订变更后，原输入可以保留。重试使用新的授权，照片预览须再次单独附加。 / The consent sheet shows the selected proposal’s summary, strength and enabled adjustments. Its send button stays below the scrollable form. After a stop or failure, Chat restores the message and any staged proposal that still matches the current revision. It can retain the message after the project revision changes. A retry needs fresh consent and a separate action to attach a photo preview again.

iOS 26.5 的基线在 HTTP 429 和停止两条路径丢失已附方案。新版的集成测试覆盖保留 35% 强度及关闭的调整项、拒绝旧授权、修改强度后拒绝旧授权、项目保存后移除过期方案、丢弃晚到的回复。iOS 18.5 和 26.5 的界面测试均使用本地 HTTP 替身，验证原方案显示、限流、取消确认以及重新同意后的成功响应。iOS 18.5 第一轮界面测试发现，较长的确认表单把发送按钮推到视口外。将按钮固定到表单下方后，两套系统通过专项测试。 / The iOS 26.5 baseline lost its proposal attachment on HTTP 429 and Stop. The updated integration test covers retaining 35% strength and the disabled adjustment, rejecting reused consent and consent recorded before a strength change, removing stale context after a new project revision, and discarding a late reply. UI tests on iOS 18.5 and 26.5 used a loopback substitute to verify proposal disclosure, rate limiting, dismissing consent, and succeeding after renewed approval. The first iOS 18.5 run found the longer form pushed Send off-screen. Both runtimes passed with the button fixed below the form.

iOS 26.5 Release 模拟器与 Apple Silicon Mac 回环地址上的 llama.cpp b13032 和 Qwen3-4B-Instruct-2507 Q4_K_M 直连复测。停止时恢复输入，旧请求完成后丢弃其方案。保存手动曝光后，旧授权失效。重新授权和重试后，可在当前修订预览并提交新方案，原片哈希一致。此项是本机真实推理测试。 / The iOS 26.5 Release simulator repeated Stop and Retry against llama.cpp b13032 and Qwen3-4B-Instruct-2507 Q4_K_M on Mac loopback. Stop restored the prompt and discarded the first response. Saving a manual exposure edit invalidated the first consent. The fresh request produced a preview and commit on the current revision and preserved the original hash. This was a live local inference test.

签名候选 / Signed IPA `target/ios-release/app-store-agent-followup/LumaSway.ipa`，SHA-256 `5f75c0899ab2b2e57f2f96f596d796911a5ddaeb8de877cb8d30032abb3029b1`。本地核验分发签名、描述文件、内置隐私说明与中国区备案字段。iPhone 12 本轮设备探测超时。App Store Connect 查询返回零条对应记录。 / Local verification covered distribution signing, provisioning, bundled privacy policies and the Mainland China filing fields. The iPhone 12 probe timed out. The App Store Connect lookup returned zero matching records.

核对了 IPA 内两份隐私文本与支持站源文件的字节一致性。支持站草稿完成本机预部署，7 条路径均通过检查。 / Both bundled privacy texts matched the support-site source files byte for byte. The locally staged draft passed all seven route checks. See `target/ios-release/agent-followup-site-smoke.log`.

iOS 18.5 和 26.5 各通过 63 项常规 Release 回归，无失败或跳过。较早一轮因宿主磁盘空间不足而中断。清理可重建的 Rust Debug 缓存后，使用同一 Release 构建完成全量重跑。 / The regular Release suites passed 63 tests on each runtime with zero failures or skips. An earlier run was interrupted by low disk space on the host. The same Release build completed both suites after clearing regenerable Rust Debug artifacts.

取证文件 / Evidence in `target/ios-verification/` includes `agent-followup-baseline-ios26`, `agent-followup-verified-ui-ios18`, `agent-followup-verified-ui-ios26`, `agent-followup-local-inference-ios26`, `agent-followup-release-ios18` and `agent-followup-release-ios26` result bundles and logs, plus `iphone12-agent-followup-lock.json`.

## 商店素材与相机选片 · Store assets and camera selection

2026-12-07，在 iOS 26.5 的 iPhone 17 Pro 和 iPhone 17 Pro Max 模拟器上，用签名候选 `app-store-agent-followup` 的同源 Release 应用重新截图。每个设备通过英文和简体中文各一项截图测试。四个场景为手动调整与直方图、本地 Agent 方案、风格预览、从相机导入。 / On Dec 7, the iPhone 17 Pro and iPhone 17 Pro Max simulators on iOS 26.5 captured fresh screenshots from a Release build made from the same app source as the signed `app-store-agent-followup` candidate. Each simulator passed its English and Simplified Chinese capture tests. The four scenes show adjustment with the histogram, a local Agent proposal, a look preview, and camera import.

新增相机截图以本机 FTP 发送固定的 Sony α7C II ARW 和随包的示例 JPEG。截图在接收结束后拍摄，包含两种格式的缩略图及选片状态，连接地址和登录信息已经收起。两种尺寸共 16 张原生 PNG，分别为 1206 × 2622 和 1320 × 2868，均无 Alpha 通道。 / The camera scene used a local FTP client to send the pinned Sony α7C II ARW and bundled JPEG. After stopping the receiver, the screenshot showed both formats, their thumbnails and their selection state. The connection fields were hidden. All 16 native PNGs matched the expected 1206 × 2622 or 1320 × 2868 size and had no alpha channels.

截图包 / Screenshot archive `target/ios-release/store-export-camera/LumaSway-App-Store-Screenshots.zip`，SHA-256 `f2298a5fb9840cb4f0ef0b78e4db7b62337c98a4dd358e83f9291109ab061071`。压缩包内 16 份 PNG 与截图测试导出的文件逐字节相同。专项结果为 `target/ios-release/store-camera-medium.xcresult` 和 `target/ios-release/store-camera-large.xcresult`。 / All 16 archived PNGs matched the exported test attachments byte for byte. The capture results are `target/ios-release/store-camera-medium.xcresult` and `target/ios-release/store-camera-large.xcresult`.

App Store Connect 按 Bundle ID 回读仍为零条，CLI 当前没有可用网页会话。iPhone 12 连接查询超时，无 Sony 机身实测。已安装的 iOS 26.5 运行时与 iPhone Duo 模拟器不兼容。本次截图覆盖两种 Dynamic Island 尺寸。 / The Bundle ID lookup still returned no App Store Connect record, and the CLI had no active Apple web session. The iPhone 12 connection query timed out, and no Sony camera body was available for verification. The installed iOS 26.5 runtime could not create an iPhone Duo simulator. This screenshot set covers two Dynamic Island display sizes. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## 相机批量导入的停止与重试 · Stopping and retrying a camera batch

相机接收页可一次选中或清除全部已接收照片。导入时显示进度并提供停止入口。完成的项目逐个入库，停止后未完成的照片继续保持选中。文件无法读取时，行内标为导入失败，可以继续导入其他照片。 / Camera Import can select or clear all received photos together. During an import it shows progress and offers a stop action. Projects are committed individually, and unfinished items stay selected after stopping. The list marks unreadable files and lets the other selected photos finish.

基线在开始导入后找不到停止操作。iOS 18.5 和 26.5 的 Release 模拟器分别通过本地被动 FTP 收到一份 JPEG、八份固定 Sony α7C II ARW 和一份损坏 ARW。全选后开始导入，在第一张处理完且仍有照片待处理时停止。重试后，每套留下九个独立项目，1 份 JPEG 和 8 份 ARW 的原片 SHA-256 与输入一致。损坏文件显示导入失败，未创建项目。关闭面板后，两套系统的临时接收目录均为空。 / The baseline exposed no stop action after import began. The iOS 18.5 and 26.5 Release simulators received one JPEG, eight copies of the pinned Sony α7C II ARW under separate camera filenames, and a damaged ARW over local passive FTP. After selecting all, each test stopped the batch once a photo had finished and more were pending. Retrying produced nine independent projects per simulator, and the JPEG and eight ARW originals retained their source SHA-256 digests. The damaged file was marked failed without creating a project. Closing the sheet left no staged items on either runtime.

签名候选 / Signed IPA `target/ios-release/app-store-camera-batch/LumaSway.ipa`，SHA-256 `4ab7feb63fa3ac2ec3be508e45d12a91c35646b09a23448b55bf515b516cefdc`。本地检查通过分发签名、描述文件、隐私材料及中国区备案字段。iPhone 12 连接探测超时，Sony 机身联调仍待验证。 / Local checks passed for distribution signing, provisioning, privacy materials and Mainland China filing fields. The iPhone 12 connection probe timed out. A transfer from a physical Sony camera remains to be verified.

已重拍与候选版同源的 16 张中英文商店截图，覆盖 1206 × 2622 和 1320 × 2868 两组尺寸。截图包 / The refreshed medium and large iPhone sets contain 16 native English and Simplified Chinese screenshots from the same app source as this candidate. Archive `target/ios-release/store-export-camera-batch/LumaSway-App-Store-Screenshots.zip`，SHA-256 `641da948f830d1a4ded4960bd6089c9ddd254264ed6e2af2bd9cea5abd101104`。

两套系统各通过 64 项常规 Release 回归，无失败或跳过。两种屏幕尺寸各通过两项截图测试。 / Both runtimes passed 64 regular Release tests, with zero failures or skips. Both display sizes passed their two screenshot tests.

取证文件 / Evidence in `target/ios-verification/` includes `camera-batch-baseline-ios26`, `camera-batch-focus-ios18`, `camera-batch-focus-ios26`, `camera-batch-release-ios18` and `camera-batch-release-ios26` result bundles and logs, plus `camera-batch-candidate-originals.txt` and `iphone12-camera-batch-lock.json`. The screenshot result bundles are `target/ios-release/store-camera-batch-medium.xcresult` and `target/ios-release/store-camera-batch-large.xcresult`.

## 三种画面的连续对比 · Switching between three comparison frames

2026-12-07，以同一份 6000 × 4000 Canon EOS R6 Mark II CR3 在 iPhone 17e 模拟器（iOS 26.5、Release）测试。先应用曝光，再准备不同曝光的草稿。开启直方图后循环切换原片、修改前和当前方案。每个画面预热 2 次，随后计时 16 次。计时从编辑器构造预览请求开始，到模型提供画面为止。 / The Release comparison used the same 24 MP Canon CR3 on an iPhone 17e simulator running iOS 26.5. The test applied an exposure edit, staged a different exposure, and cycled through Original, Before and Result with the histogram visible. It recorded 16 request-to-frame measurements per view after two warmup cycles. The interval ends when the model makes its frame available.

| 画面 / Frame | 优化前 p50 / p95 | 优化后 p50 / p95 | p50 提速 / Speedup |
| --- | ---: | ---: | ---: |
| 原片 / Original | 59.034 / 78.369 ms | 0.0141 / 0.0192 ms | 4,192× |
| 修改前 / Before | 58.344 / 125.717 ms | 0.0145 / 0.0201 ms | 4,024× |
| 当前方案 / Result | 58.150 / 90.467 ms | 0.1978 / 0.2469 ms | 294× |

原片单独保留一张全质量预览，两个编辑画面的最近使用缓存继续独立保留。方案匹配像素前仍由引擎校验配方。与基线相比，三个画面的像素 SHA-256 一致。清空后重新生成，像素和直方图一致。新增缓冲最大约 7.5 MiB，三张预览合计最多约 22.4 MiB。预览缓存仍随编辑器销毁、进入后台或内存告警清理。表中数字覆盖热态模型响应。首次 RAW 解码、带 LUT 的预览、连续拖动、文件导出和屏幕刷新耗时需要分别测量。iPhone 12 的本轮连接探测超时。 / The renderer reserves one full-quality slot for the original and keeps the existing two recent edited frames. The engine still validates the recipe before matching a proposal to a frame. The three pixel hashes matched the baseline. Rerendering after eviction produced identical pixels and histograms. The additional buffer is at most about 7.5 MiB, with a combined limit of about 22.4 MiB for the three previews. The cache is released with the editor and cleared on backgrounding or memory warnings. These timings cover warm model response. Cold RAW decode, LUT previews, continuous dragging, export and actual display latency use separate measurements. Connecting to the physical iPhone 12 timed out in this round.

取证文件 / Evidence in `target/ios-verification/` includes `three-way-baseline-ios26.xcresult`, `three-way-optimized-ios26.xcresult`, and `iphone12-three-way-lock.json`. [Editor renderer](../../Apps/iOS/Sources/EditorModel.swift) · [Release benchmark](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

随后两套 Release 常规回归各覆盖 68 项。每套首轮有 64 项通过，4 项 Agent 用例因测试替身缺少 `18097` 端口监听而失败。启动该监听后，在对应系统的专用模拟器上重跑这 4 项并全部通过。两套常规回归中，24 MP CR3 导入到首帧分别为 1219 ms 和 1221 ms，拖动预览 p95 分别为 24.9 ms 和 7.5 ms。两个系统的全尺寸 TIFF16 均与各自上一版的哈希一致。 / Each Release regression covered 68 cases. The initial runs passed 64 cases apiece. Four Agent cases encountered connection refusals because the local substitute was missing its listener on port `18097`. After starting that listener, a retry on a dedicated simulator for each runtime passed all four. In the regular suites, 24 MP CR3 import through first frame took 1219 ms on iOS 18.5 and 1221 ms on iOS 26.5. Drag-preview p95 was 24.9 ms and 7.5 ms, respectively. Each runtime's full-resolution TIFF16 matched its previous build's hash.

常规回归与专项复测 / Regular and retry results `three-way-release-ios18.xcresult`, `three-way-release-ios26.xcresult`, `three-way-provider-focus-ios18.xcresult`, and `three-way-provider-focus-ios26.xcresult`.

## 导出取消与存储到文件 · Stopping exports and saving to Files

iOS 18.5 和 26.5 分别测试了导出开始前取消、2400 万像素 Canon CR3 导出 WebP 过程中取消、清理临时目录以及取消后重试。两套系统都用内置 JPEG 和固定配方验证 JPEG、PNG、WebP、TIFF16 在 sRGB 与 Display P3 下与 CLI 的八组输出逐字节一致。两个系统的界面测试都连续两次打开系统「文件」选择器，中途关闭后仍可使用同一成片。 / iOS 18.5 and 26.5 both exercised cancellation before export, cancellation during WebP export of a 24 MP Canon CR3, temporary-directory cleanup and retry. In both runtimes, the bundled JPEG and fixed recipe produced byte-identical CLI outputs for all eight combinations of JPEG, PNG, WebP and TIFF16 with sRGB and Display P3. Both UI tests opened and dismissed the Files destination picker twice with the same staged export.

本机 `./scripts/build_macos_app.sh` 构建通过，已替换 `/Applications/LumaSway.app`，安装包通过 `codesign --verify --deep --strict`，重新启动后进程存活，随包 CLI 返回 `0.1.1`。 / The macOS build script succeeded. The installed bundle passed strict code-signature verification and relaunched successfully. The bundled CLI returned version `0.1.1`.

签名候选 / Signed candidate `target/ios-release/app-store-three-way/LumaSway.ipa`，SHA-256 `9bb225f079abfe0fe3721d9ffebf86219d2ddb2a76e0d9f1f47e897444c6c4cc`。分发签名、描述文件、隐私说明和中国区签名字段已核验。App Store Connect 未返回该 Bundle ID 的商店记录。 / Local verification covered the distribution signature, provisioning profile, bundled privacy policies and China filing signature fields. App Store Connect returned zero matching records.

取证文件 / Evidence in `target/ios-verification/` includes `three-way-files-cancel-ios18.xcresult`, `three-way-files-cancel-ios26.xcresult`, `three-way-final-focus-ios18.log`, `three-way-final-focus-ios26.log`, `export-cancel-imaging-rust.log`, `export-cancel-ffi-rust.log`, `three-way-macos-build.log` and `three-way-macos-install.log`. [Export interface](../../Apps/iOS/Sources/EditorSheets.swift) · [iOS editor tests](../../Apps/iOS/Tests/EditorTests.swift)

## 系统文件保存与项目往返 · Saving and restoring through Files

2026-12-07，iOS 18.5（iPhone SE 第三代）和 iOS 26.5（iPhone 17 Pro）Release 模拟器各通过两项系统「文件」专项。演示 JPEG 在「我的 iPhone」下保存为独立成片，关闭导出并重启后仍可读取。两套系统输出 703,895 字节，与同源码 macOS CLI 的原尺寸 sRGB JPEG（画质 92）逐字节一致，SHA-256 为 `0d4d6c296cb98b2a4a9a1cdbc5f1cc984e329347cf9687242a9ff25cc16f9b1c`。 / On Dec 7, Release builds passed two Files UI cases on each of iOS 18.5 and iOS 26.5. The sample export was saved under On My iPhone, then read again after closing Export and relaunching. The resulting 703,895-byte JPEG matched the same-source macOS CLI’s full-size sRGB export at quality 92 byte for byte.

编辑后从项目菜单将 `.photoproj` 保存到「文件」，项目包保留演示原片和修订 1。通过文件 URL 打开副本，在新项目继续编辑到修订 2。原先保存到「文件」的项目清单和原片字节均未变化。 / Saving the edited `.photoproj` through the project menu preserved the bundled original and revision 1. Opening the saved URL restored an independent project that advanced to revision 2. The manifest and original in the saved package retained their exact bytes.

用本机环回 HTTP 服务检查阿里云站点预部署构建的首页、两种语言的支持及隐私页、健康文档和图标，七项均返回 200 且与本地构建逐字节一致。预部署网页的两份隐私正文与签名 IPA 的随包政策一致。使用该 IPA 运行 Apple 服务端验证时，Apple 返回错误 19，缺少 `com.lumasway.ios` 对应的数字 App ID。iPhone 12 的 CoreDevice 查询超时，备用设备服务也返回设备已断开。 / The seven draft website routes returned 200 through the local staging check and matched the local build bytes. Both staged privacy pages reproduced the policies bundled in the signed IPA. Server-side validation of that IPA returned Apple error 19 for the missing App Store record. The iPhone 12 status query timed out and the alternate device service reported a disconnection.

取证文件 / Evidence in `target/ios-verification/` includes `first-release-files-round-trip-ios18.xcresult`, `first-release-files-round-trip-ios26.xcresult`, `iphone12-first-release-lock.json` and `iphone12-first-release-idb-apps.log`. `target/ios-release/` contains `apple-validate-three-way.log`, `first-release-site-smoke.log` and the staged site under `first-release-staging/lumasway`. [Files UI tests](../../Apps/iOS/UITests/EditorUITests.swift)

## 相机逐文件重发与 RAW 缩略图 · Per-file camera retry and RAW thumbnails

2026-12-07，iOS 26.5 的原实现会在接收一张无关 JPEG 后移除之前中断的 Sony ARW 提示。新版按文件名保留待重发项。界面测试在前台和后台分别中断传输，在两次重发之间接收无关 JPEG，检查提示随各自完成而清除。已完整接收的 JPEG 即使随后被中断并重发，仍只在列表中出现一次。 / On Dec 7, the iOS 26.5 baseline dropped the unfinished Sony ARW hint after receiving a different JPEG. The updated receiver tracks retries by filename. The UI test interrupts transfers in the foreground and background, receives an unrelated JPEG, and verifies that each retry is cleared on completion. Re-sending a JPEG that was already received still leaves one inbox entry.

同一 FTP 回环会话交替使用 PASV 和 EPSV 接收四份固定 RAW。两套 Release 模拟器都显示缩略图及大图，项目重开后原片的 SHA-256 与清单一致。iOS 18.5 曾缺少 Nikon HE NEF 与 Fujifilm RAF 的列表缩略图，现从 RAW 容器提取相机内嵌图，并保留相机方向。 / A loopback FTP session alternated PASV and EPSV to receive four pinned RAW files. Both Release simulators produced list thumbnails and larger previews. Reopened projects matched the original SHA-256 values. On iOS 18.5, Nikon HE NEF and Fujifilm RAF initially lacked list thumbnails. The fallback reads the embedded image and preserves its camera orientation.

| 样片 / Fixture | iOS 18.5 | iOS 26.5 |
| --- | --- | --- |
| Canon EOS R6 Mark II C-RAW (CR3) | `linearRaw` 6000 × 4000 | `linearRaw` 6000 × 4000 |
| Nikon Z f High Efficiency (NEF) | `embeddedPreview` 1600 × 1067 | `linearRaw` 6048 × 4032 |
| Fujifilm X-T5 (RAF) | `embeddedPreview` 1600 × 1067 | `linearRaw` 7728 × 5152 |
| Olympus E-M10 Mark III (ORF) | `linearRaw` 4608 × 3456 | `linearRaw` 4608 × 3456 |

两套系统各通过 53 项 Release 原生回归及 4 项相机界面用例。选片用例的旧断言原先要求任意照片传完就清空中断提示，改为重发同名照片后，在两套系统分别通过复测。样片验证使用模拟器 FTP 客户端。iPhone 12 本轮连接探测超时，实体相机与 iPhone 的互通仍待验证。 / Both runtimes passed 53 hosted Release tests and four camera UI workflows. The selection test had expected any completed file to clear the interruption hint. After updating the fixture to resend the interrupted filename, the focused reruns passed on both systems. These fixture checks used a simulator FTP sender. The iPhone 12 connection probe timed out and camera-to-iPhone interoperability remains open.

签名候选 / Signed candidate `target/ios-release/app-store-camera-recovery/LumaSway.ipa`，SHA-256 `7e83dfba49f768d0a34f31a81debbbddde1bb320a112ea328e2d1ad8ab3cddcd`。已核对 Apple 分发签名、描述文件、随包隐私资源和中国区签名字段。App Store Connect 查询依然无相同 Bundle ID 的商店记录。 / Local verification covered distribution signing, provisioning, bundled privacy resources and China filing signature fields. The App Store Connect query still found no matching store record.

本机 Mac 版重新构建并安装，安装包通过 `codesign --verify --deep --strict` 并启动。 / The rebuilt macOS app was installed, passed strict signature verification and launched.

取证 / Evidence in `target/ios-verification/` includes `camera-pending-baseline-ios26.log`, the `camera-multibrand-release-ios18`, `camera-multibrand-release-ios26`, `camera-recovery-native-ios18`, `camera-recovery-native-ios26`, `camera-recovery-selection-ios18` and `camera-recovery-selection-ios26` result bundles, `iphone12-camera-recovery-lock.json` and `camera-recovery-macos-install.log`. [Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [Camera UI tests](../../Apps/iOS/UITests/CameraTransferUITests.swift) · [RAW corpus](../../fixtures/raw-corpus.json)

## 长历史项目的 Agent 撤销和重做 · Agent undo and redo with long histories

2026-12-07，用预置 6,500 条修订的随包 JPEG 项目应用一张本地 Agent 方案。iPhone 17e（iOS 26.5 模拟器、Release）使用同一份样本，分别在修改前后连续做五次撤销和五次重做。计时从请求开始到编辑器模型返回更新画面。 / On Dec 7, an iPhone 17e simulator (iOS 26.5, Release) used the same bundled JPEG project seeded with 6,500 revisions. After applying a built-in advisor proposal, each build ran five undo and five redo operations. The interval runs from the request until the editor model returns with its updated frame.

| 操作 / Action | 优化前 p50 / Baseline | 优化后 p50 / Updated | 提速 / Speedup |
| --- | ---: | ---: | ---: |
| 撤销 / Undo | 395.65 ms | 15.73 ms | 25.1× |
| 重做 / Redo | 395.15 ms | 18.22 ms | 21.7× |

编辑器从本次会话第一个已应用的 Agent 方案开始跟踪修订。另一个句柄提交后，按页补读新写入的历史。验证覆盖跨越会话前的旧修订、手动编辑穿插、撤销后另开分支和另一个项目句柄追加 130 条记录。重做后的预览 SHA-256 与基线一致。iOS 18.5 的同一专项通过，单次 Release 运行得到撤销 73.93 ms 和重做 37.81 ms 的中位数。 / The editor tracks revisions from the first applied Agent proposal in the current session and pages through new records after another handle commits. Verification covers older pre-session revisions, interleaved manual edits, branching after undo, and 130 revisions added through another handle. The redone frame matched the baseline SHA-256. The focused iOS 18.5 Release run also passed and measured medians of 73.93 ms for undo and 37.81 ms for redo.

两套系统各通过 56 项 Release 回归，包括 53 项原生测试及中英文最大辅助功能字号、Agent 到手调接力的 3 项界面测试。另在两套专用模拟器复测，由外部句柄先重做方案，再追加超过一页的修订，编辑器仍正确更新卡片。 / Both runtimes passed 56 Release regressions, including 53 hosted cases and three UI cases covering English and Chinese at the largest accessibility text size and Agent-to-manual editing. A separate run on each runtime confirmed that an external redo before more than one page of later edits still updates the proposal card.

签名候选 / Signed candidate `target/ios-release/app-store-agent-long-undo/LumaSway.ipa`，SHA-256 `b18fbd225c4083a18ee938766150672dfbdde8cd91bc9c3766b7c9bb582edaca`。分发签名、描述文件和随包隐私及备案字段已核验。iPhone 12 连接探测超时，App Store Connect 仍无相应商店记录。本机 Mac 版重新构建、安装并通过严格签名校验和启动检查。 / Local verification covered distribution signing, provisioning, bundled privacy materials and China filing fields. The iPhone 12 probe timed out and App Store Connect still returned no matching record. The Mac app was rebuilt and installed, passed strict signature verification and launched successfully.

取证 / Evidence in `target/ios-verification/` includes `agent-long-undo-baseline-ios26.xcresult`, both `agent-long-undo-optimized` results, both `agent-long-undo-external-page` results, both `agent-long-undo-release` results, `iphone12-agent-long-undo-lock.json`, and `agent-long-undo-macos-install.log`. [Editor model](../../Apps/iOS/Sources/EditorModel.swift) · [Release benchmark](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 撤销或重做后保存新编辑 · Saving edits after undo or redo

2026-12-07，以预置 6,500 条修订并已应用 Agent 方案的 JPEG 项目为样本。在同一台 iPhone 17e（iOS 26.5 模拟器、Release）分开对照撤销后保存与重做后保存，各取五次。计时覆盖保存请求、修订落盘和编辑模型收到可用画面。 / On Dec 7, separate Release runs on the same iPhone 17e simulator (iOS 26.5) used a JPEG project seeded with 6,500 revisions and an applied Agent proposal. Each run recorded five saves after undo and five after redo. The interval covers the save request, the persisted revision and the updated frame becoming available to the editor model.

| 操作 / Action | 优化前 p50 / Baseline | 优化后 p50 / Updated | 提速 / Speedup |
| --- | ---: | ---: | ---: |
| 撤销后保存 / Save after undo | 192.41 ms | 9.22 ms | 20.9× |
| 重做后保存 / Save after redo | 185.48 ms | 9.32 ms | 19.9× |

正常撤销和重做与保存共用修订提交路径。修订和项目清单写入成功后，才更新仍然有效的请求索引。另一会话提交、索引尚未准备或写入中断时，下一次查找按实际已提交版本核对。两版的最终预览 SHA-256 相同，十次保存均产生一条修订，原片不变，重复请求返回同一修订。iOS 18.5 的专项中位数分别为 10.65 ms 和 10.91 ms。 / Saving, undo and redo share the revision commit path. The request index advances only when it was current and both the revision and manifest writes succeeded. Another handle’s commit, an unprepared index or an interrupted write is handled on the next lookup against the committed revision. Both builds produced the same final frame hash. Each save created one revision, retained the original bytes, and replayed the same revision for a repeated request. The focused iOS 18.5 medians were 10.65 ms and 10.91 ms.

iOS 18.5 和 26.5 各通过 56 项 Release 回归，含手调、查看历史、撤销和重做、导出、重开项目、Agent 手动接力及删除操作。Rust 工作区通过 67 项测试，含跨项目句柄提交、清单落盘失败、冷索引和请求 ID 冲突。Mac Swift 桥接回归通过，本机 Mac 版重新构建及安装，完成严格签名校验和启动。 / Both iOS 18.5 and 26.5 passed 56 Release regressions, including manual editing, history, undo and redo, export, reopening, Agent handoff and deletion. All 67 Rust workspace tests passed, including a separate writer, a failed manifest write, a cold index and a request ID collision. The macOS Swift bridge regression passed. The rebuilt Mac app was installed, passed strict signature verification and launched.

签名候选 / Signed candidate `target/ios-release/app-store-undo-branch-save/LumaSway.ipa`，SHA-256 `fa5a0c2dc59199695123454092e6653e95acb12fbb19e17cd55a387635aba87f`。分发签名、描述文件、随包隐私及中国区备案签名字段已核验。iPhone 12 本轮连接探测超时，App Store Connect 返回 0 条匹配的商店记录。 / Distribution signing, provisioning, bundled privacy resources and China filing signature fields passed local verification. The iPhone 12 probe timed out and App Store Connect returned no matching store record.

取证 / Evidence in `target/ios-verification/` includes `undo-branch-save-baseline-ios26.xcresult`, both `undo-branch-save-optimized` and both `undo-branch-save-release` result bundles, `undo-branch-save-rust.log`, `undo-branch-save-workspace.log`, `undo-branch-save-macos-bridge.log`, `undo-branch-save-macos-install.log` and `iphone12-undo-branch-save-lock.json`. [Shared project store](../../crates/lumasway-store/src/lib.rs) · [Release benchmark](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 曲线直方图复用 · Reusing curve histograms

2026-12-07，在 iPhone 17e 的 iOS 26.5 Release 模拟器上打开同一份 2400 万像素 Canon EOS R6 Mark II CR3。调整主曲线后，测试循环请求主曲线及 R、G、B 曲线的输入直方图。两版均先计算一次主曲线输入和一次 RGB 分通道共用的输入，再各计时 48 次。计时从编辑器模型请求到返回完整统计数据。 / On Dec 7, the Release benchmark on an iPhone 17e simulator running iOS 26.5 used the same 24 MP Canon EOS R6 Mark II CR3. After changing the master curve, it cycled through the master, red, green, and blue input histograms. Each build measured 48 requests after computing each of the two distinct distributions once. The interval runs from the editor model request until it receives the complete statistics.

| 指标 / Metric | 优化前 / Baseline | 优化后 / Updated | 提速 / Speedup |
| --- | ---: | ---: | ---: |
| 中位数 / Median | 4.480 ms | 0.0115 ms | 388× |
| 第 95 百分位 / 95th percentile | 9.043 ms | 0.0190 ms | 476× |

编辑器按输入配方在当前会话保留最近两份统计数据。相同输入可直接返回直方图。首次进入或输入配方变化时，按正常渲染路径计算。缓存只保存统计数据，内存压力或 App 进入后台时清理。两版完整统计数据的 SHA-256 均为 `7e3f44f3967b61f36be7a86a6fb1b6d5ceb91b5e06e4abebca4d550bbfe85556`。测试还核对清空缓存重算的分布、应用后的主曲线和修订号。 / Each editor session retains the two most recent statistics keyed by input recipe. First visits and new inputs use the standard render path. The cache retains statistics and clears on memory warnings or backgrounding. The SHA-256 above covers the complete statistics and matches between builds. The test also verifies the distribution after clearing the cache, the applied master curve, and the committed revision.

两组倍率衡量缓存命中后的计算路径。首次 RAW 解码、首次直方图计算和导出是独立的操作。本轮 iPhone 12 连接探测超时。 / The ratios measure repeat histogram requests with a cache hit. Initial RAW decoding, the first histogram calculation, and export are separate operations. The iPhone 12 connection probe timed out.

iOS 18.5 的 Release 回归通过 58 项，包括切换四个曲线通道、应用同一份草稿并查看修订的界面测试。该次回归中的直方图缓存命中耗时中位数为 0.0077 ms。 / The iOS 18.5 Release run passed 58 cases, including switching all four curve channels, applying the shared draft, and checking its revision. Its histogram test measured a 0.0077 ms median cache hit during the regression run.

iOS 26.5 首轮回归中的相机回环传输和 TIFF 导出各失败一次，诊断报告随后因主机磁盘不足而写入失败。同一构建的独立复测中，两项均通过。清理旧构建缓存后，整套复跑的 58 项测试全部通过。相机样片原片的哈希均与清单一致，Canon CR3 的 16 位 Display P3 TIFF 的 SHA-256 与上一构建一致。 / The first iOS 26.5 regression run reported one failure in loopback camera transfer and one in TIFF export. The host ran out of disk space while saving the diagnostic bundle. Both checks passed in a focused rerun of the same build. After clearing old build caches, all 58 cases passed in a full rerun. The transferred originals matched their fixture hashes, and the Canon CR3’s 16-bit Display P3 TIFF matched the previous build’s SHA-256.

签名候选 / Signed candidate `target/ios-release/app-store-curve-histogram/LumaSway.ipa`，SHA-256 `66692042bd537502c905c50bd146af8b270cd7df46a26bdde35241442434dc63`。分发签名、描述文件、随包隐私及中国区备案签名字段已核验。App Store Connect 返回 0 条匹配的商店记录。Mac 版已重新构建、安装并通过严格签名与启动检查。 / Local verification covered distribution signing, provisioning, bundled privacy materials, and Mainland China filing signature fields. App Store Connect returned no matching store record. The rebuilt Mac app was installed, passed strict signature verification, and launched.

取证 / Evidence in `target/ios-verification/` includes `curve-histogram-baseline-verified-ios26.xcresult`, `curve-histogram-optimized-ios26.xcresult`, `curve-histogram-release-ios18.xcresult`, `curve-histogram-release-ios26.log`, `curve-histogram-ios26-native-recheck.xcresult`, `curve-histogram-release-ios26-rerun.xcresult`, and `iphone12-curve-histogram-lock.json`. [Editor model](../../Apps/iOS/Sources/EditorModel.swift) · [Release benchmark](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 相机接收时的存储空间不足 · Camera reception when storage is full

2026-12-07，Wi‑Fi 接收能够识别文件写入或关闭时的空间不足。相机收到 FTP 452，弄影按文件名在接收页提示腾出空间后重发。半传文件会清理，已收好的照片可继续选择导入。开始接收时若因存储不足无法创建暂存目录，提示先腾出空间再启动接收。 / On Dec 7, Wi-Fi reception gained handling for storage errors while creating, writing, or closing a received file. The camera receives FTP 452 and LumaSway names the photo to resend after freeing space. It discards the partial file and keeps completed photos available to import. If there is insufficient storage to create the inbox, the sheet prompts the user to free space and start reception again.

iOS 18.5 和 26.5 的 Release 模拟器各通过 9 项相机专项测试。新增测试先接收完整的随包 JPEG，再从回环 FTP 发送固定的 Sony α7C II ARW。写入 16 KiB 后，测试在写入边界注入 `ENOSPC`，核对相机侧 FTP 状态、接收器事件、暂存目录和 JPEG 哈希。在同一连接重发 ARW 后，接收副本及新项目中的原片均匹配固定样片 SHA-256 `002c86d38a16b08a2438780728b4fda8efcc745fa6c26231dad6af67b383b11e`。另用 macOS 上的独立临时卷填满存储，确认 Foundation 的 `FileHandle.write` 返回 `NSCocoaErrorDomain 640`。 / Each Release simulator passed nine focused camera tests. The new case sends a complete bundled JPEG and then the pinned Sony α7C II ARW over loopback FTP. It injects `ENOSPC` at the write boundary after 16 KiB, checks the FTP reply and receiver event, and verifies the inbox contents and JPEG hash. Retransmitting the ARW on the same connection yields the pinned SHA-256 in the incoming file and the imported project. A separate macOS check filled a disposable volume and confirmed that Foundation’s `FileHandle.write` reported `NSCocoaErrorDomain 640`.

两套系统各通过 55 项原生回归，服务商通信使用本地替身。每套系统的 6 项界面回归均取得通过结果。并行回归期间有界面用例失败，iOS 18.5 首轮的 Xcode 结果包在测试结束后未完成写入。已保留控制台记录，同一构建在 iOS 18.5 串行复测了 3 项界面用例，在 iOS 26.5 串行复测了 2 项，均通过。 / Both systems passed 55 hosted regressions with a local provider substitute. All six UI cases on each runtime passed across the initial and serial runs. Some cases failed during the parallel run, and Xcode did not finish writing the first iOS 18.5 result bundle. Its console log was retained. Three UI cases on iOS 18.5 and two on iOS 26.5 passed in serial reruns of the same build.

签名候选 / Signed candidate `target/ios-release/app-store-camera-storage/LumaSway.ipa`，SHA-256 `aefcd1002ae17af4f863a286fa15873eee5dcaa3d952b7af7581b082b1f96b09`。已验证 Apple 分发签名、描述文件、内置隐私资源和中国区备案签名字段。App Store Connect 仍无匹配的商店记录，iPhone 12 连接探测超时。 / Local verification covered the distribution signature, provisioning profile, bundled privacy resources and Mainland China filing signature fields. App Store Connect still returned no matching record. The iPhone 12 connection probe timed out.

中英文支持页已加入同一条相机重发指引。站点草稿已在本机生成不可变发布目录和 Nginx 预部署配置。通过本机 HTTP 检查两个语言的支持页、隐私页、首页、健康接口和图标，签名包中的双语隐私正文均与站点源文件一致。云端部署待正式域名和访问授权落实。 / The English and Chinese support pages include the camera retry guidance. The draft site was staged locally as an immutable release with its preview Nginx configuration. Local HTTP checks covered both support pages, both privacy pages, the home page, health endpoint, and favicon. Both privacy policies in the signed IPA matched the site source. Cloud deployment awaits the approved hostname and access.

取证 / Evidence in `target/ios-verification/` includes both `camera-storage-ios*` result bundles, both `camera-storage-release-ios*` console logs and UI recheck bundles, `camera-storage-foundation.log`, and `iphone12-storage-lock.json`. Site evidence is in `target/ios-release/camera-storage-site-smoke.log`. [Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [Camera integration tests](../../Apps/iOS/Tests/CameraImportTests.swift)

## 相机 RAW 截断检测 · Detecting truncated camera RAW transfers

2026-12-07，使用固定的 Sony α7C II ARW，仅发送前一半字节后关闭 FTP 数据连接，且省略长度声明。该文件仍有可读的内嵌 JPEG。旧版返回了 FTP 226 并列为已接收。新版检查容器声明的边界，发现数据不足时返回 FTP 426、清理半传文件，并在 **待重新发送的照片** 中保留文件名。重发成功后清除提示。 / On Dec 7, a loopback FTP client sent the first half of the pinned Sony α7C II ARW and closed the data connection without declaring a length. Its embedded JPEG remained readable. The earlier build replied with FTP 226 and added it to received photos. The updated receiver checks the declared boundaries, replies with FTP 426 when data is missing, removes the partial file, and lists it under **Photos to resend** until a complete retry succeeds.

检查读取 TIFF 类 RAW 的条带、图块和内嵌 JPEG 范围，CR3 的盒大小，以及 RAF 头部的图像区尺寸。检查通过内存映射读取容器数据，无需解码原片像素。结果仅涵盖容器声明的范围。 / The check reads strip, tile and embedded JPEG extents in TIFF-based RAW, box sizes in CR3, and declared regions in the RAF header. It reads mapped container data without decoding sensor pixels. Its result covers the container’s declared ranges. [TIFF 6.0](https://www.itu.int/itudoc/itu-t/com16/tiff-fx/docs/tiff6.pdf#page=68) · [Apple box sizes](https://developer.apple.com/documentation/quicktime-file-format/atoms) · [RAF layout](https://libopenraw.pages.freedesktop.org/formats/raf/) · [ORF layout](https://libopenraw.freedesktop.org/formats/orf/)

iOS 18.5 和 26.5 的 Release 模拟器各通过 13 项相机和内嵌预览专项。每套系统均核对了 11 份完整 RAW 和对应的半传文件。Sony ARW、Canon CR3、Nikon NEF、Fujifilm RAF 和 Olympus ORF 还使用回环 FTP 验证了截断拒收、同名重发和项目原片 SHA-256。 / Each Release simulator passed 13 camera and embedded-preview checks. Each accepted all 11 complete RAW fixtures and flagged their half-length counterparts. Loopback FTP separately verified incomplete-transfer rejection, same-name retries and imported original SHA-256 for Sony ARW, Canon CR3, Nikon NEF, Fujifilm RAF and Olympus ORF.

常规 Release 回归在两套系统各通过 59 项，包括 58 项原生用例及 1 项界面用例。界面用例验证了 Sony ARW 的待重发提示、重发后提示清除，以及 RAW 与 JPEG 同时选片导入。外部服务商用例使用回环替身。iOS 26.5 首轮出现空间不足并在传输时返回 FTP 452。清理两台专用模拟器中已废弃的弄影应用和测试运行器包后，全套复跑通过。 / Each runtime passed 59 regular Release checks, with 58 hosted tests and one UI workflow. The UI case checks resend guidance for the truncated Sony ARW, removal of that guidance after retry, and importing it alongside a JPEG. Provider cases use a loopback substitute. The first iOS 26.5 run encountered low disk space and returned FTP 452 during transfer. The full rerun passed after removing retired LumaSway app and test runner bundles from the two dedicated simulators.

签名候选 / Signed candidate `target/ios-release/app-store-raw-receive/LumaSway.ipa`，SHA-256 `8d97fb58dd0e432f8c7966d8fe13ce2c11280626d0bbe2934c34ddd2b6998bb2`。已核验分发签名、描述文件和中国区备案签名字段。双语支持站更新了中断重发说明，预部署 HTTP 检查通过，双语隐私政策与签名包一致。App Store Connect 返回 0 条匹配记录。清理测试缓存后，iPhone 12 连接探测仍超时。 / The distribution signature, provisioning profile, and Mainland China filing signature fields passed local verification. Both support pages describe retrying interrupted transfers, passed local staging HTTP checks, and share the signed app’s privacy source. App Store Connect returned no matching record. The iPhone 12 connection probe timed out again after the simulator cache cleanup.

取证 / Evidence in `target/ios-verification/` includes `raw-receive-baseline-ios26.xcresult`, both `raw-receive-focus` bundles, `raw-receive-release-ios18.xcresult`, `raw-receive-release-ios26-rerun.xcresult`, and `iphone12-raw-receive-recheck.json`. Site evidence is in `target/ios-release/raw-receive-site-smoke.log`. [Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [Container checks](../../Apps/iOS/Sources/RawEmbeddedPreview.swift) · [Camera tests](../../Apps/iOS/Tests/CameraImportTests.swift)

## 内嵌预览项目重新使用 RAW 原片 · Opening a preserved RAW original

2026-12-07，使用固定的 Nikon Z f High Efficiency NEF。iOS 18.5 建立了 1600 × 1067 的内嵌预览项目，并提交 +0.35 EV 曝光修订。将同一项目包放入两套模拟器的项目库。最近项目卡片分别标明 **内嵌预览** 与 **RAW**。通过预览项目菜单确认 **用完整 RAW 创建项目** 后，iOS 26.5 打开独立的 6048 × 4032 RAW 项目，从版本 0 开始。原片 SHA-256 为 `98d6ca8e6c98048ca7ffed68ccaeda7b2b9f03807f0d320d97d5678db21748c2`。旧项目仍有此前的曝光修订，清单、历史、缩略图和原片字节均和操作前一致。 / On Dec 7, iOS 18.5 saved the pinned Nikon Z f High Efficiency NEF as a 1600 × 1067 embedded preview project with a +0.35 EV exposure revision. Both simulators received the same project package. Recent project cards identify the preview and full RAW versions. Confirming **Create Full RAW Project** opened a separate 6048 × 4032 RAW at revision 0 on iOS 26.5. Its original matched the pinned SHA-256 above. The preview project retained its exposure revision, and its manifest, history, thumbnail, and original matched the pre-operation values.

iOS 18.5 用中文显示系统 RAW 解码器不可用，关闭提示后仍可打开旧项目及版本 1。两个系统均验证关闭确认弹窗可以取消。原生测试还替换了测试项目中的原片字节，应用校验失败后保留原有项目列表。 / On iOS 18.5 the Chinese UI reported that the system RAW decoder was unavailable. Dismissing the alert left the preview and revision 1 editable. Both runtimes verified the cancel action. The hosted case also replaced the test project’s original bytes and verified that a checksum failure left the project list intact.

两套系统各通过 60 项 Release 回归，包括 59 项原生用例与项目删除界面回归。各自另通过一次上述 RAW 专项界面用例。服务商传输用例使用本地替身。 / Each runtime passed 60 Release checks, including 59 hosted cases and the project deletion UI regression. Each also passed the focused RAW project UI workflow described above. Provider transport cases used a local substitute.

签名候选 / Signed candidate `target/ios-release/app-store-full-raw-project/LumaSway.ipa`，SHA-256 `46e1629f36c106f1775d881ab23495a7a812a8fb6c5ccd835d5b45f9c548d71a`。已核验分发签名、描述文件、随包隐私和中国区备案签名字段。双语支持站预部署检查通过，隐私政策正文与签名包一致。iPhone 12 连接探测超时，App Store Connect 返回 0 条匹配记录。 / Local checks covered distribution signing, provisioning, bundled privacy, and Mainland China filing signature fields. Both support pages passed local staging checks and share the signed app’s privacy source. The iPhone 12 connection probe timed out, and App Store Connect returned no matching app record.

取证 / Evidence in `target/ios-verification/` includes both `full-raw-project-native`, both `full-raw-project-ui` and both `full-raw-project-release` result bundles, together with `full-raw-project-library.png`. Site evidence is in `target/ios-release/full-raw-project-site-smoke.log`. [Project library](../../Apps/iOS/Sources/ProjectLibrary.swift) · [Project card and actions](../../Apps/iOS/Sources/LumaSwayApp.swift)

## 跨 iOS 版本恢复 RAW 项目 · Restoring RAW projects across iOS versions

2026-12-07，在 iOS 26.5 上用同一 Nikon Z f High Efficiency NEF 创建 6048 × 4032 的完整 RAW 项目，提交 +0.45 EV 曝光修订，再把该版本 1 的便携项目包交给 iOS 18.5。两套系统都走原片、LUT 和历史校验。若系统无法解码受支持版本的项目包，弄影将校验通过的完整包移入项目库，仍可通过 **保存项目副本** 转移到支持的设备。相机有可读取的内嵌预览时，**创建预览项目** 从独立的版本 0 开始。 / On Dec 7, iOS 26.5 created a 6048 × 4032 full RAW project from the same Nikon Z f High Efficiency NEF and committed a +0.45 EV exposure edit. The resulting portable package at revision 1 was passed to iOS 18.5. Both systems verify the original, LUTs, and history. When iOS cannot decode the RAW in a supported package version, LumaSway moves the verified package into the library. **Save Project Copy** can send it to a device that supports the format. If the camera preview is readable, **Create Preview Project** starts a separate project at revision 0.

使用同一 24 MP Canon EOS R6 Mark II CR3 做 Release 性能回归。以下预览 p95 从编辑模型提交请求计到对应画面可用。全尺寸导出的 16 位 Display P3 TIFF SHA-256 与同系统上一轮的结果相同。 / Release performance regression used the same 24 MP Canon EOS R6 Mark II CR3. Preview p95 runs from the editor model’s request to the frame becoming available. The full-size 16-bit Display P3 TIFF matched the previous build’s SHA-256 on the same runtime.

| 模拟器 / Simulator | 首帧 / First editable frame | 拖动预览 p95 / Drag preview p95 | 曲线直方图复用 p50 / Repeat curve histogram p50 |
| --- | ---: | ---: | ---: |
| iOS 18.5 · iPhone SE | 903 ms | 12.2 ms | 0.0074 ms |
| iOS 26.5 · iPhone 17e | 1,223 ms | 15.8 ms | 0.0095 ms |

两套系统的 Release 常规回归各通过 61 项，无失败或跳过。首次「文件」界面测试使用了测试安装会替换的 App 容器路径，系统无法找到样本。改用独立的本机「文件」存储后，iOS 18.5 恢复了完整项目，关闭提示，再次打开并创建独立的 1600 × 1067 内嵌预览项目。iOS 26.5 直接打开完整 RAW，历史面板显示版本 1。最终候选源码在两个版本各复测 1 项界面流程和 3 项原生验证，涵盖跨版本恢复、包含 LUT 的项目副本及中途取消恢复。重新导出的项目副本与源包的清单、原片及两条版本记录逐字节相同。 / Each simulator passed 61 regular Release checks with zero failures or skips. The first Files UI run used a fixture path in a data container that changed when Xcode installed the app. From the local Files provider, iOS 18.5 restored the full project, dismissed the notice, reopened the project, and created a separate 1600 × 1067 embedded preview. iOS 26.5 opened the full RAW and showed revision 1 in History. The final candidate source passed one Files UI check and three hosted checks on each runtime, covering cross-version restoration, project copies with LUTs, and cancellation. The re-exported project’s manifest, original, and two revision files matched the source package byte for byte.

签名候选 / Signed candidate `target/ios-release/app-store-cross-ios-raw-final/LumaSway.ipa`，SHA-256 `7cb7f2d12af8382ff2a4bcd6ccc0522390e7a4846cd5ae99417fc53823c42cc9`。分发签名、描述文件、随包隐私及中国区备案签名字段已校验。双语支持站在本机预部署验证通过。iPhone 12 连接查询超时，App Store Connect 返回 0 条匹配记录。 / Local verification covered distribution signing, provisioning, bundled privacy, and Mainland China filing signature fields. Both languages passed local support-site staging checks. The iPhone 12 connection probe timed out and App Store Connect returned no matching app record.

取证 / Evidence in `target/ios-verification/` includes the `cross-ios-raw` Release and Files workflow result bundles. [Library restore](../../Apps/iOS/Sources/ProjectLibrary.swift) · [Hosted verification](../../Apps/iOS/Tests/EditorTests.swift) · [Files workflow](../../Apps/iOS/UITests/EditorUITests.swift)

## Wi‑Fi 地址变化时的相机接收 · Camera reception when the Wi-Fi address changes

2026-12-07，相机接收改用 Network.framework 的 Wi‑Fi 路径选择当前 IPv4 地址。地址变化或不可用时，关闭旧接收端和数据连接，保留已收完的照片，并列出待重发的文件。再次开启接收时读取当前地址。本机诊断中，Wi‑Fi 路径报告 `en1`，`en0` 是有线接口。 / On Dec 7, camera reception began using the Network.framework Wi-Fi path to select the current IPv4 address. When the address changes or becomes unavailable, the receiver closes the old listener and data connection, retains completed photos, and lists the incomplete file for resend. Starting reception again obtains the current address. On this Mac, the Wi-Fi path reported `en1` and `en0` was Ethernet. [Apple's path monitoring API](https://developer.apple.com/documentation/network/nwpathmonitor/init%28requiredinterfacetype%3A%29)

原生测试用实际 FTP 数据连接配合受控的地址事件。先测无 Wi‑Fi 的启动反馈，再接收 JPEG，在 Sony α7C II ARW 传入 16,384 字节后模拟地址变化。测试核对旧连接关闭、半传临时文件清理和 JPEG 字节完整，验证重新开启时忽略旧路径通知。重发同名 JPEG 不会新增接收项，ARW 重发后保存并入库，其 SHA-256 与固定原片一致。 / The hosted test used real FTP data connections with controlled address events. It checked startup without Wi-Fi, received a JPEG, then changed the address after 16,384 bytes of a pinned Sony α7C II ARW. The old connection closed, the partial file was removed, and the JPEG stayed intact. A new receiver run ignored a stale path notification. Resending the JPEG produced one receipt, and the retried ARW matched the pinned original SHA-256 after import.

iOS 18.5 和 26.5 各通过 62 项 Release 回归，无失败或跳过。24 MP Canon CR3 的拖动预览 p95 分别为 6.15 ms 和 3.97 ms，首次进入编辑画面分别为 903 ms 和 1,243 ms。 / On iOS 18.5 and 26.5, 62 Release checks passed per runtime with zero failures or skips. With the 24 MP Canon CR3, drag-preview p95 was 6.15 ms and 3.97 ms, and the first editable frame took 903 ms and 1,243 ms, respectively.

两套模拟器通过系统接口实际探测时都没有 IPv4 Wi‑Fi 路径。直接走 Wi‑Fi 的选片测试因此未取得接收地址，模拟器端到端相机流程使用回环 TCP。iPhone 12 起初未响应连接状态查询，随后通过 Xcode 的网络连接完成实际 Wi‑Fi 测试。 / Neither simulator exposed an IPv4 Wi-Fi path to the system probe. The camera selection attempts using direct Wi-Fi therefore returned no listener address, while simulator camera workflows use TCP loopback. The iPhone 12 initially did not answer the connection probe and subsequently completed a live Wi-Fi test over Xcode’s network connection.

每套模拟器另通过 3 项相机界面测试，覆盖 JPEG 与 RAW 选片入库、后台中断重发和无 IPv4 Wi‑Fi 时的提示与再次开启。后者用系统实际返回的不可用路径，iOS 18.5 检查中文文案，iOS 26.5 检查英文文案。 / Each simulator passed three focused camera UI tests covering JPEG and RAW selection and import, resending after background interruption, and guidance and retry when IPv4 Wi-Fi is unavailable. The no-Wi-Fi UI test used the actual unavailable system path and checked Chinese on iOS 18.5 and English on iOS 26.5.

iPhone 12（iOS 27.2.1）用 Release 测试构建监听实际 Wi‑Fi 地址。Mac 先中止半传的 JPEG，再以 PASV 发送完整 JPEG、以 EPSV 发送 Sony α7C II 的 ARW。两次完整传输分别用时 0.5 秒、4.9 秒。iPhone 将 RAW 识别为 4608 × 3072 的线性 RAW。JPEG 与 ARW 的接收文件和项目原片均与发送端的 SHA-256 相同。发送端为 Mac，Sony 机身直接连接 iPhone 仍待联测。 / The Release test build listened on the physical iPhone 12’s Wi-Fi address (iOS 27.2.1). The Mac aborted a partial JPEG, then sent the complete JPEG using PASV and a Sony α7C II ARW using EPSV. Completed transfers took 0.5 and 4.9 seconds respectively. The iPhone classified the 4608 × 3072 ARW as linear RAW. Both received files and imported originals matched the sender’s SHA-256 hashes. The Mac was the sender. Direct transfer from the Sony camera body still requires hardware testing.

同一台 iPhone 12 另通过 4 项原生回归。24 MP Canon CR3 首次进入编辑画面用时 2.02 秒，拖动预览 p95 为 8.70 ms，16 位 Display P3 TIFF 导出用时 505 ms，进程峰值约 997 MiB。原片、修改前、当前方案反复切换的模型响应中位数分别为 0.0385、0.0336 和 0.284 ms，曲线直方图复用中位数为 0.0193 ms。真机也复测了受控地址变化后的 JPEG 保留与 ARW 重传。 / Four additional hosted checks passed on the same iPhone 12. The 24 MP Canon CR3 took 2.02 seconds to reach the editor, with an 8.70 ms drag-preview p95, a 505 ms full-size 16-bit Display P3 TIFF export, and about 997 MiB peak RSS. Repeated Original, Before, and Result requests had median model responses of 0.0385, 0.0336, and 0.284 ms. The median repeat curve histogram took 0.0193 ms. The phone also retested retaining the JPEG and resending the ARW after a controlled address change.

真机编辑器界面测试的 XCUITest 运行器在连接 Xcode 前以退出码 74 结束。本轮的真机证据来自原生集成及性能用例，界面流程证据来自模拟器。Mac 版已重新构建并安装，严格签名校验和启动检查通过。 / The physical editor’s XCUITest runner exited with code 74 before connecting to Xcode. The hosted integration and performance cases supplied the hardware evidence, and the simulator runs supplied the UI evidence. The rebuilt Mac app was installed, passed strict signing verification, and launched.

签名候选 / Signed candidate `target/ios-release/app-store-camera-wifi-path/LumaSway.ipa`，SHA-256 `00b7ae71e8a6fd4c2b1efb916d1bff9a9113f8a6d7a017dfd12ac538f4314380`。分发签名、描述文件、隐私材料及中国区备案签名字段已核验。双语支持站通过本机预部署检查。App Store Connect 返回 0 条匹配记录。 / Distribution signing, provisioning, privacy resources, and Mainland China filing signature fields passed verification. Both support locales passed local staging checks. App Store Connect returned no matching app record.

取证 / Evidence in `target/ios-verification/` includes the `camera-wifi-path` Release and camera result bundles, the host and simulator interface logs, and the physical connection probe. [Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [Hosted network recovery test](../../Apps/iOS/Tests/CameraImportTests.swift)

## 发布包与站点核对及真机样片 · Release-site checks and the hardware RAW corpus

2026-12-07，更新 iOS 的中英文局域网授权说明，覆盖相机原片接收及用户配置的局域网 AI 服务。随包的相册授权文案和双语隐私政策仍可读取。正式站点生成器记录两份隐私政策源文件的 SHA-256。验包工具可用 `--production-site` 核对签名包的 HTTPS 支持地址、App 备案号和双语隐私政策，并检查站点是否含有两个语言的支持页与隐私页。 / On Dec 7, the iOS local network permission strings were updated in both languages to describe receiving camera originals and connecting to user-configured AI services on the local network. The signed bundle still includes the Photos permission strings and both privacy policies. The production site build records the SHA-256 digest of each policy source. The IPA verifier can use `--production-site` to check the signed HTTPS support URL, app filing number, privacy policy sources, and both localized support and privacy pages. [Apple local network usage description](https://developer.apple.com/documentation/bundleresources/information-property-list/nslocalnetworkusagedescription)

本地正向用例在生成的站点中使用合成域名和备案号，核对从签名包提取的隐私正文。反向用例覆盖草稿站点、错误网址、错误备案号、错误隐私摘要及缺少语言页面。普通签名校验通过，当前候选缺少正式支持地址，按生产站点校验时会被阻止。本机支持站草稿的七个 HTTP 端点通过冒烟检查。 / The local positive fixture used a synthetic hostname and filing number plus privacy text extracted from the signed IPA. Negative fixtures covered a draft site, invalid support URLs, filing and privacy mismatches, and a missing localized page. Signature verification passed. Production verification rejects the current candidate because it lacks a production support URL. All seven endpoints passed the local draft-site smoke check.

共享内核的命名服务商连接改动修复了 Rust 借用与测试夹具不匹配的问题，并复核了连接不能被改发到另一端点的行为。Rust 的 Agent crate 单测、服务商目录和仓库验证分别执行。 / The named provider connection work fixed a Rust ownership error and a stale test fixture, and retested rejection when a saved connection is given another endpoint. The Rust Agent crate, provider catalog, and repository checks ran separately.

iPhone 12（iOS 27.2.1）首轮离线 Release 回归通过 51 项，另有 4 项因样片缺失跳过。CoreDevice 批量传输超时后，设备返回了 11 个样片文件名，大小对比发现存在半传文件。通过已验证的相机接收端重传，Mac 用 EPSV 发送清单中的 11 个 RAW 样片，iPhone 校对文件名和 SHA-256 后再写入测试目录，并逐一复核落盘哈希。补齐后复跑，55 项离线 Release 原生测试全部通过，无失败或跳过。11 张样片均识别为线性 RAW，并通过原片往返和截断检查。24 MP Canon CR3 从导入到编辑首帧用时 2.03 秒，拖动预览 p95 为 8.33 ms，16 位 Display P3 TIFF 导出用时 390 ms。Sony 机身直连和 USB 真机界面复测仍待完成。 / The first offline Release sweep on iPhone 12 (iOS 27.2.1) passed 51 checks and skipped four for absent fixtures. A CoreDevice bulk copy timed out with the expected filenames present. Comparing byte counts exposed partial files. The Mac resent the 11 pinned RAW samples using EPSV. The iPhone checked the filenames and SHA-256 digests before staging and verified the files again after writing. The rerun passed all 55 hosted offline Release checks with zero failures or skips. All 11 samples opened as linear RAW and passed original round-trip and truncation checks. The 24 MP Canon CR3 reached the first editable frame in 2.03 seconds, with 8.33 ms drag-preview p95 and a 390 ms 16-bit Display P3 TIFF export. Direct Sony camera transfer and wired physical-device UI testing remain pending.

iOS 18.5 模拟器常规 Release 回归通过 62 项。iOS 26.5 首轮通过 61 项，1 项 TIFF 导出测试失败。整理本机空间后，同一测试构建专项复测通过，16 位 TIFF 的 SHA-256 与上一候选一致。两套模拟器另各通过 2 项相机界面测试。服务商联网用例使用本地替身。 / The iOS 18.5 simulator passed all 62 regular Release cases. The initial iOS 26.5 run passed 61 cases and reported one TIFF export failure. After reclaiming local storage, the focused rerun on the same test build passed and the 16-bit TIFF matched the previous candidate’s SHA-256. Each simulator also passed two camera UI checks. Provider networking tests used a local substitute.

签名候选 / Signed candidate `target/ios-release/app-store-production-preflight-release/LumaSway.ipa`，SHA-256 `fb6580d5012a60179eb34aa822a04ebba47d684a72b41b3380bb504eeeb85156`。归档前后发布源码校验清单一致。分发签名、描述文件和中国区备案签名字段已核验。Mac 版重建、安装、严格签名和启动检查均通过。 / The release source hash manifests matched before and after archive creation. Distribution signing, provisioning and Mainland China filing signature fields passed verification. The Mac app rebuilt, installed, passed strict code-signing verification, and launched.

证据见 `target/ios-verification/iphone12-comprehensive-offline.xcresult`、`iphone12-verified-corpus-stage.xcresult`、`iphone12-verified-corpus-regression.xcresult` 与 `target/ios-release/production-preflight-release-tests.log`。 / Evidence is in the initial iPhone Release result, the Wi-Fi staging and subsequent hardware regression results, and the production preflight test log. [iOS permissions](../../Apps/iOS/ReleaseInfo.plist) · [IPA verifier](../../Apps/iOS/Release/verify-ipa.py) · [QA sender](../../scripts/test_ios_camera_lan.py)

## 原生推理端点与凭据隔离 · Native inference endpoints and credential isolation

2026-12-07，iOS 26.5 Release 模拟器通过 5 项专项测试，无失败或跳过。设置界面验证智谱套餐与开放平台各自显示固定端点。原生测试验证 Keychain 按连接端点隔离、OpenRouter 授权只用于目录端点，以及 OpenAI / Anthropic 兼容的设置边界。使用回环 HTTP 替身和合成密钥完成 Anthropic 模型发现及摘要推理，验证同意发送后可以生成候选配方，项目修订仍为 0。真实厂商账号待单独联调。 / On Dec 7, the iOS 26.5 Release simulator passed five focused tests with no failures or skips. Settings displayed separate fixed endpoints for the GLM Coding Plan and Open Platform. Hosted checks covered endpoint-specific Keychain entries, OpenRouter authorization at its catalog endpoint, and configuration boundaries for compatible APIs. An Anthropic-compatible loopback substitute and a synthetic key exercised model discovery and summary inference with consent. The candidate left the project at revision 0. Live vendor accounts remain pending.

取证 / Evidence in `target/ios-verification/native-provider-ios26.xcresult`. [服务商设置 / Provider settings](../../Apps/iOS/Sources/EditorSheets.swift) · [凭据与端点 / Credentials and endpoints](../../Apps/iOS/Sources/ProviderConfiguration.swift)

## 首版商店截图复核 · First release storefront screenshots

2026-12-07，使用当前签名候选的同源 Release 构建，在 iOS 26.5 的 iPhone 17 Pro 和 iPhone 17 Pro Max 模拟器各通过两项截图测试。中英文各拍摄手动调整、Agent 方案、风格预览和相机选片四个场景。相机用例经回环 FTP 发送固定 Sony α7C II ARW 和随包 JPEG，验证两种格式均被选中，并在画面截图前关闭接收，移除连接凭据。 / On Dec 7, matching-source Release builds passed both localized screenshot tests on the iPhone 17 Pro and iPhone 17 Pro Max simulators running iOS 26.5. Each locale shows adjustment, an Agent proposal, a look preview, and camera selection. The camera case sent the pinned Sony α7C II ARW and bundled JPEG over loopback FTP, selected both formats, and stopped reception to remove connection credentials before capture.

商店截图包 `target/ios-release/current-signed-store-assets/LumaSway-App-Store-Screenshots.zip` 包含 16 张 PNG。中屏为 1206 × 2622，大屏为 1320 × 2868，均通过无 Alpha 通道校验。ZIP SHA-256 为 `697cfaa8d6c1f5597e0dc14e00bdeed8467aca6825f0f23e356b2ce8079460cc`。同一组图片可重复生成字节一致的压缩包。缺少中屏图片或中屏图片尺寸不符时，已生成的压缩包保留原样。 / The screenshot archive contains 16 opaque PNGs. The medium set is 1206 × 2622 and the large set is 1320 × 2868. The SHA-256 above identifies the archive. Repackaging the same images gives identical bytes. A missing or incorrectly sized medium screenshot leaves the previous archive intact. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

当前 IPA 再次通过签名及备案字段核验。双语支持站草稿从独立目录暂存后，本机的七个 HTTP 端点均通过检查。商店项目仍待创建，生产域名和正式备案值待核实。 / The current IPA passed signature and filing-field verification again. All seven draft-site HTTP endpoints passed locally after staging the bilingual site in its own directory. The App Store record, production domain and formal filing information are still pending.

取证 / Evidence in `target/ios-release/current-signed-store-assets/` includes `capture-medium.log`, `capture-large-uniform.log`, `ipa-verify.log`, `site-smoke.log` and both capture result bundles under `evidence/`. [截图打包 / Screenshot packager](../../Apps/iOS/Release/prepare-screenshots.py)

## 首版候选的 Agent 实际推理 · Live Agent inference on the first release candidate

2026-12-07，在 iOS 26.5 的 iPhone 17 Pro Release 模拟器上运行 20 条中英文用例。运行前后生产源码的哈希清单均与当前签名 IPA 一致。Mac 在回环接口用 llama.cpp b13032 运行 Qwen3-4B-Instruct-2507 的 Q4_K_M 权重，权重 SHA-256 为 `8cdb57cbb880d313736a9bc4e3d3d2485f145b5e19cf33783746e753e82641fc`。用例全部使用内置示例 JPEG 和摘要模式，每条请求均实际调用模型。 / On Dec 7, the iPhone 17 Pro Release simulator on iOS 26.5 ran 20 bilingual cases. The production source hash manifests before and after testing matched the signed IPA. The Mac ran Qwen3-4B-Instruct-2507 Q4_K_M through llama.cpp b13032 on loopback. The SHA-256 above identifies the weights. Every request invoked the model using summary mode with the bundled JPEG.

20 条均验证了发送同意、方案渲染、预览阶段不提交、用户应用后落盘及原片 SHA-256 一致。20 条均通过自动化参数方向检查。回环记录中 20 个响应均为 HTTP 200，请求仅含文本消息，未检测到本机文件路径。回环代理观察的响应时间中位数为 20.31 秒，含运行时负载。报告编号 `ff8038ae-5ab6-486e-8c47-f31b8267315d`。 / All 20 cases verified send consent, candidate rendering, preview before commit, persistence after Apply, and matching original-file SHA-256. All 20 passed the automated control-direction checks. The loopback audit saw 20 HTTP 200 responses and text-only messages, with no local file paths detected. The median response time observed by the proxy was 20.31 seconds, including runtime load. The ID above identifies the report.

首轮因 Mac 卷空间不足中断。旧验收产物逐文件校验后移到外置盘，原路径保留链接。重跑完成后，调整前后对照图及待填的摄影复核表已打包。真实服务商和独立摄影复核仍待完成。 / The first run stopped when the Mac volume ran out of storage. Older QA artifacts moved to external storage after per-file verification and remain reachable through links at their original paths. The completed rerun has before-and-after images and a blank photography review form. Live vendor checks and independent photographic review are pending.

取证 / Evidence in `target/ios-verification/` includes `current-release-live-agent-ios26.log`, `current-release-live-agent-wire.ndjson`, and `current-release-agent-photography-review/index.html`. The test result bundle is `evidence/current-release-live-agent-recovered-ios26.xcresult` under the screenshot archive directory. [Agent 用例 / Agent cases](../../Apps/iOS/Tests/AgentQualityTests.swift) · [摄影复核打包 / Photography review packager](../../scripts/package_ios_agent_review.py)

同轮从仓库重建 Mac 版，安装到 `/Applications/LumaSway.app` 后通过严格签名校验和启动检查。日志保存在 `target/ios-verification/current-release-store-agent-macos-{build,install}.log`。 / The Mac app was rebuilt and installed at `/Applications/LumaSway.app` in the same round. It passed strict code-signing and launch verification. The build and installation logs are at the path above.

## 大字号导入与 Agent 操作 · Larger text for import and Agent actions

2026-12-07，在 iOS 18.5 的 iPhone SE 和 iOS 26.5 的 iPhone 17e 模拟器上，分别用中英文审计项目库、相机接收、调整和 Agent 方案。最近项目的名称和日期可在辅助功能字号下完整换行。相机启动行提供多行标签和至少 44 pt 高的触控区。Agent 的发送、附加与应用按钮使用完整触控区。 / On Dec 7, XCTest recorded Apple accessibility audit findings for Projects, Camera import, Adjust, and an Agent proposal in English and Simplified Chinese on the iPhone SE simulator running iOS 18.5 and the iPhone 17e simulator running iOS 26.5. Recent project names and dates can wrap fully at accessibility text sizes. The camera Start row wraps and has a touch area at least 44 pt tall. Agent Send, Attach, and Apply use the full touch area. [Apple's accessibility audit documentation](https://developer.apple.com/documentation/accessibility/performing-accessibility-audits-for-your-app)

每套系统在最大辅助功能字号各通过四项流程用例。相机按钮的中英文标签完整，两个语言的 Agent 流程均可在键盘弹出时从发送按钮边缘提交，并完成方案比较、应用和手动调整保存。Apple 自动审计在普通字号下仍报告相机行和部分日期的潜在截断，以及部分工具栏文字的缩放和对比度提示。实际最大字号的相机截图显示启动标签完整换行。商店 VoiceOver 与较大文本标签待完成各自的全流程验收。 / Each runtime passed four workflow tests at the largest accessibility text size. The camera button exposed its full label in both languages. The Agent workflow submitted from near the edge of Send with the keyboard open, compared and applied the proposal, then saved a manual edit. The standard-size automated audit still flags possible clipping in the camera row and some dates, along with scaling and contrast findings on some controls. The largest-size camera screenshots show the full start label wrapping. App Store VoiceOver and Larger Text declarations await evaluation across common workflows. [Apple's Larger Text criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/larger-text-evaluation-criteria/)

iPhone 12（iOS 27.2.1）复跑 55 项离线 Release 原生测试，全部通过，无失败或跳过。11 张 RAW 样片均识别为线性 RAW，原片往返与截断检查通过。固定 24 MP Canon CR3 首帧 1.53 秒，拖动预览 p95 为 8.72 ms，16 位 Display P3 TIFF 导出 375 ms。重复恢复同一项目时，编辑器打开阶段的中位数由 1579.63 ms 降至 5.84 ms。该真机构建与最终候选的源码差异只涉及方案卡片的按钮样式。 / The iPhone 12 offline Release regression on iOS 27.2.1 passed all 55 hosted tests with zero failures or skips. All 11 fixtures opened as linear RAW and passed source-file round-trip and truncation checks. With the pinned 24 MP Canon CR3, time to first frame was 1.53 s, drag preview p95 was 8.72 ms, and full-size 16-bit Display P3 TIFF export took 375 ms. In repeated restores of the same project, median editor-open time fell from 1579.63 ms to 5.84 ms. The only production source difference between that hardware build and the final candidate is the proposal button styling.

最后收紧了「应用方案」按钮的视觉高度，保留 44 pt 触控区。两套系统上的中英文最大字号 Agent 流程再度通过。iPhone 17 Pro 和 Pro Max 的截图测试验证了整个按钮位于对话滚动区内，重新拍摄四个场景的 16 张中英文截图。全部图片通过尺寸和 Alpha 通道检查，压缩包 SHA-256 为 `fa7e742a983f19d9cedffbb278ec99e76d56953efe7a5cba9e67360241aebe2f`。 / The final Apply proposal button has a more compact visible shape and retains a 44 pt touch area. English and Simplified Chinese maximum-size Agent workflows passed again on both runtimes. The iPhone 17 Pro and Pro Max screenshot tests verified that the entire control was visible within the conversation scroll area. All 16 recaptured screenshots passed size and alpha-channel checks. The hash above identifies the ZIP.

最终签名候选 `target/ios-release/app-store-primary-accessibility-polished/LumaSway.ipa`，SHA-256 `831f517352e62bd6b35d315f3f1e3c3606bac345046354168ce6ff952c82f992`。归档前后生产源码清单一致。分发签名、描述文件和备案证书字段通过核验。App Store Connect 回读仍无匹配的 `com.lumasway.ios` 商店记录。 / The final signed candidate and hash are above. The production source manifests matched before and after archiving. App Store signing, the provisioning profile, and the filing certificate fields passed verification. The App Store Connect lookup still found no matching `com.lumasway.ios` record.

最终同源开发构建的无线真机 XCUITest 运行器已启动，随后拒绝 Xcode 的 XCTest 通道连接并以 74 退出，两个计划中的 UI 用例均未执行。随后尝试直接安装同源归档的开发签名 App，CoreDevice 超时，安装及启动待核实。Mac 版重建并安装后通过严格签名和启动检查。 / The wireless hardware XCUITest runner launched with a matching-source development build. It refused the XCTest channel connection from Xcode and exited with code 74 before either selected UI test ran. CoreDevice then timed out during direct installation of the development-signed app from the matching archive. Installation and launch remain unverified. The rebuilt and installed Mac app passed strict code-signing and launch verification.

证据位于 `target/ios-verification/accessibility-primary-evidence/` 和 `target/ios-release/primary-accessibility-polished-store-assets/`。 / Results are under the two directories above. [UI tests](../../Apps/iOS/UITests/EditorUITests.swift) · [Camera sheet](../../Apps/iOS/Sources/CameraImportSheet.swift) · [Agent panel](../../Apps/iOS/Sources/ChatPanel.swift) · [Project library interface](../../Apps/iOS/Sources/LumaSwayApp.swift)

## RAW 解码缓冲分配 · RAW decode buffer allocation

2026-12-07，平台 RAW 解码改为向分配器请求已归零的浮点缓冲。分配器可在 Core Image 写入时按需提供物理页面，省去 Rust 逐页填充零的步骤。RGBA 浮点精度、线性 Rec.2020、就地转 RGB 和取消路径沿用原流程。Rust 测试核对回调初始数据全为零、取消仍失败，以及有符号零、极小值和非有限值的处理逐位一致。 / On Dec 7, platform RAW decoding switched to allocator-provided zeroed float storage. The allocator can supply physical pages as Core Image writes them, removing the Rust pass that filled every page with zero. RGBA float precision, Linear Rec.2020, in-place RGB packing, and cancellation use the existing path. Rust tests checked zeroed callback storage, cancellation, and bitwise agreement for signed zero, subnormals, and nonfinite samples.

Apple Silicon Mac 上将 24 MP RGBA float 的 384 MB 分配单独计时，每种分配方式各测三次。分配耗时中位数从 47.994 ms 降到 0.0036 ms。计时结束后只读取两端样本核对零值，未计入解码或写入整张照片。 / On an Apple Silicon Mac, the isolated allocation of 384 MB for a 24 MP RGBA float bitmap took a median of 47.994 ms before and 0.0036 ms afterward, over three runs per allocator path. The benchmark read the first and last samples after timing to check zero initialization. It measured allocation alone.

每个环境交替完整导入固定 Canon CR3 和 Sony α7C II ARW，各四次，记录测试进程的峰值 RSS。iOS 26.5 基线与两个候选测量交错执行。 / Each environment alternated four complete imports each of the pinned Canon CR3 and Sony α7C II ARW and recorded peak process RSS. The iOS 26.5 baseline ran between the two candidate measurements.

| 环境 / Environment | 基线峰值 RSS / Baseline peak RSS | 候选峰值 RSS / Candidate peak RSS |
| --- | ---: | ---: |
| iPhone 17e 模拟器 / Simulator · iOS 26.5 | 995.66 MiB | 858.23–866.66 MiB |
| iPhone SE 模拟器 / Simulator · iOS 18.5 | 940.61 MiB | 955.27 MiB |
| iPhone 12 · iOS 27.2.1 | 1000.38 MiB | 998.53 MiB |

各环境内两种预览的像素哈希与全尺寸 Display P3 TIFF16 的 SHA-256 均与基线一致。iOS 26.5 模拟器峰值下降约 129–137 MiB，iOS 18.5 和 iPhone 12 的进程峰值变化在 15 MiB 内。交替导入的首帧耗时在各环境中有波动。复用 Core Image 上下文的实验未纳入发布包。 / Both preview hashes and the full-size Display P3 TIFF16 SHA-256 matched baseline within each runtime. Peak RSS fell by about 129–137 MiB on the iOS 26.5 simulator. Peak changes on iOS 18.5 and iPhone 12 remained within 15 MiB. First-frame measurements varied across runs. The Core Image context-sharing experiment was discarded.

iOS 18.5、iOS 26.5 模拟器和 iPhone 12 的同源 Release 构建各通过 56 项离线原生用例，无失败或跳过。iPhone 12 和 iOS 26.5 以线性 RAW 打开全部 11 张样片。iOS 18.5 将其中 Nikon 高效压缩 NEF 与 Fujifilm RAF 两张以相机内嵌预览打开，另九张为线性 RAW。iPhone 17 Pro Max 模拟器通过两项中英文界面流程，覆盖手动调整、Agent 方案、风格及回环 FTP 的 RAW 和 JPEG 选片。本轮沿用已核验的 16 张商店截图。Rust 工作区通过 69 项测试。 / Each matching-source Release build passed 56 offline hosted cases on iOS 18.5, iOS 26.5, and iPhone 12, with zero failures or skips. iPhone 12 and iOS 26.5 opened all 11 fixtures as linear RAW. iOS 18.5 opened the Nikon high-efficiency NEF and Fujifilm RAF as embedded previews and decoded the other nine as linear RAW. Two localized UI workflows passed on the iPhone 17 Pro Max simulator, covering adjustment, Agent proposals, looks, and loopback FTP selection of RAW and JPEG. The previously verified 16-image storefront archive remains in use. The Rust workspace passed 69 tests.

签名候选 `target/ios-release/app-store-raw-zeroed/LumaSway.ipa`，SHA-256 `05892ad322e797332542b77fe0a9de2a058c1764f6dbc014f4eeaf3a115d4af0`。归档前后生产源码清单一致，分发签名、描述文件、隐私材料与中国区备案证书字段通过核验。相对上一候选，生产源码仅改动 Rust FFI 文件。App Store Connect 仍未返回对应商店记录。 / The signed candidate and hash are above. The source manifests matched before and after archiving. Distribution signing, the provisioning profile, privacy materials, and the Mainland China filing certificate fields passed verification. The Rust FFI file is the only production source difference from the previous signed candidate. App Store Connect still returned no matching record.

取证在 `target/ios-verification/`，包括 `raw-zeroed-allocation-host.log`、`raw-zeroed-workspace.log`、分环境的对照日志和 `raw-context-evidence/` 下的测试结果。 / Evidence includes the allocation and Rust workspace logs, per-runtime comparison logs, and result bundles under `raw-context-evidence/`. [Rust FFI](../../crates/lumasway-ffi/src/lib.rs) · [iOS benchmarks](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 相机主动与被动 FTP · Active and passive camera FTP

2026-12-07，iOS 相机接收新增 IPv4 主动 FTP（PORT 和 EPRT）。通过当前会话密码验证后，主动数据连接只接受控制连接对端的 IPv4 地址及 1024 以上的端口（含 1024）。每次传输都要重新协商数据连接。用 EPSV ALL 进入仅扩展被动模式后，本次连接继续使用 EPSV。相机支持选择模式时，界面提示优先使用被动 FTP。 / On Dec 7, the iOS camera receiver added active IPv4 FTP (PORT and EPRT). After session authentication, the active data connection is restricted to the control peer's IPv4 address and a port of 1024 or higher. Each transfer negotiates a new data connection. After EPSV ALL, the session continues in extended passive mode. The connection instructions prefer passive FTP when the camera offers a choice. [Canon EOS R5 Mark II](https://cam.start.canon/en/C017/manual/html/UG-06_Network_0170.html) · [Nikon Z8](https://onlinemanual.nikonimglib.com/z8/en/nwm_connect_to_ftp_server_354.html)

iOS 18.5 和 26.5 的 Release 模拟器各通过 10 项相机接收用例以及一项完整选片界面流程，涵盖中断重传、断开后保留收件、导入所选照片和重开项目。主动接收的 JPEG、Sony α7C II ARW、Canon CR3、Nikon NEF、Fujifilm RAF 和 Olympus ORF 与发送样片的哈希一致。iOS 26.5 以线性 RAW 打开五个 RAW 样片。在 iOS 18.5，固定的 Nikon 高效压缩 NEF 与 Fujifilm RAF 以相机内嵌预览打开，保留完整 RAW 原片。 / The iOS 18.5 and 26.5 Release simulators each passed ten camera receiver tests and one full camera selection workflow, including interrupted uploads, receipt retention after disconnect, selective import, and reopening. The received JPEG, Sony α7C II ARW, Canon CR3, Nikon NEF, Fujifilm RAF, and Olympus ORF matched the source hashes. iOS 26.5 opened all five as linear RAW. On iOS 18.5, the pinned Nikon high-efficiency NEF and Fujifilm RAF used embedded previews while preserving the full RAW sources.

分发签名候选为 `target/ios-release/app-store-camera-active/LumaSway.ipa`，SHA-256 `8e8394ad450bc4a96d9dff72ea6b51781c5c2d45e9dc4cff97a8fff3626da99a`。归档前后的生产源码清单一致。签名、描述文件、隐私材料及中国区备案证书字段均通过核验。沿用已核验的 16 张商店截图。App Store Connect 查询无 `com.lumasway.ios` 商店记录。 / The signed distribution candidate and its SHA-256 are above. The source manifest matched across archiving. Signing, provisioning, privacy resources, and the Mainland China filing certificate fields passed verification. The release retains the 16 previously verified storefront screenshots. App Store Connect returned no store record for the bundle identifier.

iOS 18.5 和 26.5 的同源 Release 构建各通过 57 项离线原生测试，无失败或跳过。iOS 18.5 首次并行运行有一项 RAW 打开用例在 Xcode 加载的 `libRPAC.dylib` 内崩溃。同一构建和诊断配置单独完整复跑后，57 项全部通过。两套系统均完成 11 张固定 RAW 样片的原片往返校验。 / The matching-source iOS 18.5 and 26.5 Release builds each passed 57 offline hosted tests, with zero failures or skips. The first concurrent iOS 18.5 run crashed in Xcode's injected `libRPAC.dylib` during one RAW opening case. Running the full suite on its own with the same build and diagnostics passed all 57 cases. Both systems verified original-file round trips for the eleven pinned RAW samples.

iPhone 12 的主动 FTP 实测接受了 Mac 的登录，部分 JPEG 的传输与中止步骤收到 FTP 临时错误，完整接收未完成。再次启动联测和真机离线回归时，Xcode 准备设备超时。此前被动 FTP 真机结果仍见 Wi-Fi 地址变化一节。相机机身与主动 Wi-Fi 数据传输待联测。 / The iPhone 12 accepted the Mac login in the live active FTP attempt. The partial JPEG transfer and abort step encountered a temporary FTP error before the completed files could be sent. Xcode timed out preparing the device for the repeat LAN attempt and offline regression suite. The earlier hardware passive FTP result is recorded in the Wi-Fi address change section. Direct camera and active Wi-Fi data transfer remain to be verified.

Mac 版已重新构建并安装到 `/Applications/LumaSway.app`，通过严格签名和启动检查。 / The rebuilt Mac app was installed at the path above and passed strict code-signing and launch verification.

证据位于 `target/ios-verification/camera-active-evidence/` 与 `target/ios-release/signing-proof-camera-active/`。 / Test and signing evidence is in the directories above. [接收器 / Receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [界面用例 / UI test](../../Apps/iOS/UITests/CameraTransferUITests.swift) · [实体设备发送工具 / Hardware test sender](../../scripts/test_ios_camera_lan.py)

## 主动 FTP 本地网络权限与支持站 · Active FTP permission and the support site

2026-12-07，主动 FTP 建立出站连接时会等待 iOS 的本地网络授权。在连接等待期间保留传输状态。等待结束后，若网络路径报告本地网络权限受限，清理本次未完成的文件，在待重发列表中提供系统设置入口。被动模式仍可在相机支持时选用。 / On Dec 7, the active FTP data connection began waiting while iOS requests Local Network access. If the wait expires with a denied local network path, the receiver discards the incomplete upload and the resend list offers a Settings action. Cameras that offer passive mode can still use it. [Apple local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

iPhone 12（iOS 27.2.1）的 Wi-Fi 测试确认，FTP 控制连接完成认证，接受 PORT，响应 STOR 后，系统报告本地网络权限受限，接收端返回 425。Mac 随后重连，使用被动 FTP 中止半传 JPEG，再通过 PASV 和 EPSV 完整发送 JPEG 和固定 Sony α7C II ARW，分别耗时 0.3 秒和 4.4 秒。两张接收文件与导入项目的原片 SHA-256 均与源文件一致，ARW 识别为 4608 × 3072 线性 RAW。开启授权后的主动传输及实体 α7C II 直连仍待验收。 / On the physical iPhone 12 (iOS 27.2.1), the FTP control connection authenticated and accepted PORT and STOR. The local network path reported denied access and the receiver replied 425. The Mac reconnected in passive mode, aborted a partial JPEG, then sent the complete JPEG and the pinned Sony α7C II ARW using PASV and EPSV in 0.3 and 4.4 seconds. The files and imported originals matched both source SHA-256 hashes. The phone opened the ARW as 4608 × 3072 linear RAW. Active Wi-Fi with permission granted and direct transfer from the Sony body remain to be tested.

iOS 18.5 和 26.5 模拟器及 iPhone 12 的同源 Release 构建各通过 57 项离线原生用例，两套模拟器另各通过 1 项相机选片界面流程，无失败或跳过。主动 FTP 用例新增回连不可用后返回 425、清理临时收件并继续接收原片的检查。iPhone 12 的 11 张固定样片均以线性 RAW 打开，原片哈希一致。使用 24 MP Canon CR3，iPhone 12 热态预览的原片、修改前和当前方案中位响应分别为 0.030、0.029 和 0.280 ms。计时止于模型提供预览。 / Matching-source Release builds passed 57 offline hosted cases each on the iOS 18.5 simulator, iOS 26.5 simulator, and iPhone 12. Each simulator also passed one camera selection UI workflow. There were zero failures or skips. The active FTP case verifies a 425 response, removal of the incomplete file, and subsequent transfer after an unavailable data connection. The phone opened all eleven pinned RAWs as linear RAW and preserved their hashes. For a 24 MP Canon CR3 on the iPhone 12, median warm model response for Original, Before, and Result was 0.030, 0.029, and 0.280 ms. Timing ends when the model makes the frame available.

阿里云支持站模板现从发布配置生成双语公开邮箱、联系地址和电话。缺少地址或电话时，正式构建在写入输出前报错。本机通过七条草稿路由检查，使用合成联系人和仅环回的 HTTPS 验证生产模板及缺失电话时的检查。双语商品文本的名称、副标题、描述长度及关键词字节数符合对应说明，16 张现有截图压缩包通过完整性校验。阿里云实际域名、主体、公开联系方式和备案仍待确认。 / The Alibaba Cloud support-site template now renders the public email, street address, and telephone number in both languages. A production build rejects missing contact details before writing output. All seven draft routes passed locally. The production template passed a loopback HTTPS smoke test using synthetic contact data, and the smoke test rejected a support page with a missing telephone link. Localized names, subtitles, descriptions, and keyword sizes were checked against Apple’s reference. The existing 16-image archive passed integrity checks. The Alibaba Cloud hostname, operator, public contacts, and filing remain pending. [Apple English reference](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information) · [Apple 简体中文说明](https://developer.apple.com/cn/help/app-store-connect/reference/app-information/platform-version-information)

签名候选 `target/ios-release/app-store-camera-permission/LumaSway.ipa`，SHA-256 `5b981ded34619f20eecc24fc92b297914a2213efd3b28887e4f06cb7d3842ffb`。归档前后生产源码清单一致，分发签名和中国区备案证书字段通过核验。App Store Connect 按 Bundle ID 查询仍无应用记录。 / The signed candidate and SHA-256 are above. Production source manifests matched across archiving. Distribution signing and Mainland China filing certificate fields passed verification. App Store Connect returned no app record for the bundle identifier.

Mac 版已重新构建，安装到 `/Applications/LumaSway.app` 后通过严格签名和启动检查。 / The rebuilt Mac app passed strict code-signing and launch verification at the installed path above.

证据在 `target/ios-verification/camera-permission-evidence/`、`camera-permission-iphone12-lan-sender.log`、`camera-permission-site.log` 和 `target/ios-release/signing-proof-camera-permission/`。 / Test, site, and signing evidence is in the locations above. [相机接收界面 / Camera import UI](../../Apps/iOS/Sources/CameraImportSheet.swift) · [站点模板 / Site template](../../Apps/iOS/Release/site/build.py)

## 大字号导出与文件保存 · Export and Files at accessibility text sizes

2026-12-07，在 iOS 18.5 iPhone SE 和 iOS 26.5 iPhone 17 Pro 模拟器上用最大辅助功能字号复测。原先生成按钮在导出选项的首屏下方，两套系统上的界面用例均无法在打开面板后定位到它。将生成、停止、存储和分享操作固定在底部安全区域，选项仍可滚动。 / On Dec 7, tests at the largest accessibility text size on the iOS 18.5 iPhone SE and iOS 26.5 iPhone 17 Pro simulators could not find the render button in the initial Export viewport. Render, Stop, Save to Files, and Share now appear at the bottom safe area while the export settings remain scrollable.

修正后，两套系统各通过 3 项最大字号界面用例，覆盖手动调整、撤销重做、导出、反复打开并取消文件选择器，以及存储后重启。两套系统实际写出的 JPEG 均为 703,895 字节，和原尺寸 sRGB、质量 92 的 CLI 参考文件逐字节一致，SHA-256 `0d4d6c296cb98b2a4a9a1cdbc5f1cc984e329347cf9687242a9ff25cc16f9b1c`。iOS 18.5 另手动核对简体中文生成、存储和分享按钮，并打开系统「文件」存储界面。测试后将专用模拟器恢复为原设定字号。 / Each runtime then passed three UI cases at the largest accessibility text size, covering adjustment, undo and redo, export, reopening and cancelling the document picker, and persistence after relaunch. Both saved JPEGs contained 703,895 bytes and matched the full-size sRGB quality-92 CLI reference byte for byte. A separate Simplified Chinese inspection on iOS 18.5 verified the Render, Save to Files, and Share controls and opened the system Files save interface. The simulator text-size settings were restored afterward.

标准字号下，两套模拟器也各通过 3 项界面流程，涵盖导出面板、Agent 方案的预览和应用、撤销重做，以及手动调整后的保存与重新打开。App Store 较大文本与 VoiceOver 标签仍须按 Apple 的完整常用流程核验。 / At the standard text size, each simulator also passed three UI flows covering Export, previewing and applying an Agent proposal, undo and redo, and saving and reopening a manually adjusted project. The App Store Larger Text and VoiceOver declarations require evaluation across all common tasks. [Apple Larger Text criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/larger-text-evaluation-criteria/) · [Apple VoiceOver criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria)

当前分发签名包 `target/ios-release/app-store-accessible-export/LumaSway.ipa`，SHA-256 `af74aadff264878654fa0d9ecd4a717fe619ab7928328b90b9d17e3401feb898`。归档前后生产源码清单一致。分发签名、描述文件和中国区备案证书字段通过核验，沿用已验证的 16 张中英文截图。App Store Connect 按 Bundle ID 回读仍无应用记录。 / The signed distribution candidate and SHA-256 are above. The production source manifests matched at archive time. Distribution signing, provisioning, and the Mainland China filing certificate fields passed verification. The verified 16-image bilingual storefront archive remains in use. App Store Connect returned no app record for the bundle identifier.

Mac 版已重新构建并安装到 `/Applications/LumaSway.app`，通过严格签名及启动验证。 / The rebuilt Mac app passed strict code-signing and launch verification at the installed path above.

iPhone 12 的无线 XCUITest 运行器启动后，XCTest 控制通道被拒绝，以 74 退出，计划中的相机入口、Agent 和手动编辑界面用例未执行。新候选的同源 Release 构建在 iPhone 12 上通过全部 57 项离线原生用例。用同源归档尝试直接安装和启动时，CoreDevice 超时，独立安装及启动仍待验证。 / The iPhone 12 wireless XCUITest runner launched, then exited with code 74 when the XCTest control channel was refused. The selected camera entry, Agent, and manual editor UI cases never ran. The matching-source Release build passed all 57 offline hosted cases on the iPhone 12. CoreDevice timed out during the separate archive installation and launch checks, which remain unverified.

iOS 18.5 和 26.5 模拟器也各通过 57 项离线原生测试。iOS 18.5 并行运行时，Xcode 注入的 `libRPAC.dylib` 在 Core Image 性能用例中崩溃一次。同一构建和诊断配置单独复跑后，57 项无失败和跳过。iPhone 12 的 24 MP Canon CR3 导入至首帧为 1.57 秒，连续预览请求 p95 为 8.55 ms，16 位 TIFF 导出为 0.41 秒。 / Each simulator also passed 57 offline hosted cases. During the concurrent iOS 18.5 run, Xcode's injected `libRPAC.dylib` crashed once in a Core Image benchmark. The same build and diagnostics passed all 57 cases with zero failures or skips when run on their own. On iPhone 12, the 24 MP Canon CR3 took 1.57 s to first frame, interactive preview requests had a p95 of 8.55 ms, and the 16-bit TIFF export took 0.41 s.

证据在 `target/ios-verification/first-release-ui-evidence/` 与 `target/ios-release/signing-proof-accessible-export/`。 / The test, screenshot and signing evidence is stored in the directories above. [导出面板 / Export sheet](../../Apps/iOS/Sources/EditorSheets.swift) · [界面用例 / UI tests](../../Apps/iOS/UITests/EditorUITests.swift)

## 旋转、翻转与裁切草稿 · Rotation, flip, and crop in one draft

2026-12-07，几何面板将旋转、水平或垂直翻转、裁切保留在同一份手动草稿。重新选裁切比例会替换草稿里的裁切项。裁切依据预览中的旋转方向计算，点完成后整组合并为一次修订。 / On Dec 7, the Geometry panel began retaining rotation, horizontal or vertical flip, and crop in one manual draft. Choosing another crop aspect replaces the existing crop operation in the draft. Crop uses the preview orientation, and Done commits the group as one revision.

基线回归对固定的 1120 × 1400 演示 JPEG 依次暂存旋转 90°、水平翻转和针对旋转后坐标的固定 4:5 裁切参数。旧版只保留最后一个裁切操作，输出为 717 × 1400。修正后，测试通过实际比例控件逻辑先选 1:1，再选 4:5，草稿保留三项操作。预览比例符合 4:5，实际 JPEG 输出 896 × 1120。在一次撤销和重做中分别恢复原始和合并后配方，原片字节保持一致。 / The baseline regression staged a 90° rotation, a horizontal flip, and a fixed crop rectangle for 4:5 in the rotated coordinate space of the pinned 1120 × 1400 sample JPEG. The old draft retained only the crop and exported at 717 × 1400. The fixed test uses the actual aspect-setting code to select 1:1, then 4:5. The draft retains three operations, previews at 4:5, and exports an 896 × 1120 JPEG. Undo and Redo restore the original and combined recipes in a single step each. The original file matches the source byte for byte.

iOS 18.5 和 26.5 的 Release 模拟器各通过一项原生合并修订测试。两套系统在标准字号和最大辅助功能字号均完成界面流程，从专业模式进入裁切与旋转，旋转后选 4:5，历史中只出现修订 1。Mac CLI 用同一原片和配方也导出 896 × 1120，并核对原片哈希。 / Each Release simulator passed the hosted compound edit test. At standard and the largest accessibility text sizes, both runtimes passed the UI workflow from Pro to Crop and rotate, selecting 4:5 after rotation and checking that History contains revision 1. The Mac CLI exported the same dimensions from the same source and recipe and verified the source hash.

同源 Release 构建在 iOS 18.5、iOS 26.5 模拟器和 iPhone 12 上各通过 58 项离线原生用例，无失败或跳过。iPhone 12 的 11 张固定 RAW 样片仍全部以线性 RAW 打开，原片哈希通过核验。几何修订的界面证据来自模拟器。 / Matching-source Release builds passed 58 offline hosted cases apiece on the iOS 18.5 and 26.5 simulators and iPhone 12 with zero failures or skips. The iPhone opened all eleven pinned samples as linear RAW and verified their original hashes. The geometry UI evidence comes from the simulators.

现行签名候选 `target/ios-release/app-store-geometry-draft/LumaSway.ipa`，SHA-256 `bf90997b3eed32cf45a0aa510bef8c33337de6e24de0b87c8b871958d66c14b6`。归档前后生产源码清单一致。分发签名、描述文件及中国区备案证书字段通过核验。App Store Connect 按 Bundle ID 回读仍无记录。 / The signed candidate and SHA-256 are above. Production source manifests matched across archiving. Distribution signing, provisioning, and Mainland China filing certificate fields passed verification. App Store Connect still returned no record for the bundle identifier.

Mac 版已重新构建并安装到 `/Applications/LumaSway.app`，通过严格签名和启动检查。 / The rebuilt Mac app passed strict code-signing and launch verification at the installed path above.

证据在 `target/ios-verification/geometry-draft-evidence/` 与 `target/ios-release/signing-proof-geometry-draft/`。 / Test and distribution signing evidence is in the directories above. [编辑模型 / Editor model](../../Apps/iOS/Sources/EditorModel.swift) · [几何操作 / Geometry controls](../../Apps/iOS/Sources/ToolPanels.swift)

## Agent 方案的手调接力 · Agent proposal handoff

2026-12-07，用固定 JPEG 项目和 +0.60 EV 的测试方案重现三条旧路径。在 50% 强度下切换到「修改前」再进手调，旧版打开的是 0 EV。把强度改为 25%、在新帧返回前进手调，旧版带入上一帧的 +0.30 EV。取消曝光勾选后立即进手调，旧版也会带入上一帧的 +0.15 EV。 / On Dec 7, a pinned JPEG project and a +0.60 EV proposal reproduced three problems. After showing Before at 50% strength, the old handoff opened at 0 EV. Changing to 25% and opening the control before the next frame arrived carried the previous +0.30 EV value. Turning off exposure and opening the control immediately carried the previous +0.15 EV value.

修正版以本轮方案、基础修订、勾选状态和强度为依据，复用对应方案的已核验参数。画布显示原片或修改前时，明细仍可显示同一套参数。当前缓存不可用时，Rust 单独校验方案并返回调整项，不必重新渲染照片。手调操作与用户点选的卡片绑定，异步结果返回时再次核对当前方案。手调以当次的 +0.30 EV 或 +0.15 EV 起步，取消勾选后打开的是当前已应用值，点完成前版本号为 0。 / The fix reuses validated values keyed to the current proposal, base revision, selected edits, and strength. The details can retain those values while the canvas shows Original or Before. Rust can resolve missing details without rendering the photo. Handoff is bound to the card the user tapped and rechecks the current proposal when the asynchronous result returns. The manual draft starts at +0.30 EV or +0.15 EV as appropriate. With exposure deselected it opens at the applied value, and the revision remains 0 until Done.

iOS 18.5 和 26.5 模拟器均通过标准字号与最大辅助功能字号下的界面测试。在「修改前」画面，从候选明细进入有值的手调草稿，点完成后生成一次修订。原生用例还确认，来自另一张方案卡片的操作会保持对话界面和原有草稿状态。 / Both simulators passed the UI flow at the standard and largest accessibility text sizes. While showing Before, opening a proposal detail creates a populated manual draft. Done saves one revision. The hosted test also verifies that a handoff from a different proposal leaves the chat and draft state as they were.

分发候选为 `target/ios-release/app-store-agent-handoff-card/LumaSway.ipa`，SHA-256 `eb9bc37ac0e4f72f7ac55ea1e31bdf02265ba3f758c99e7cd8f75e910d3969f1`。归档前后生产源码清单一致，分发签名、描述文件和中国区备案证书字段已核验。 / The signed distribution candidate and SHA-256 are above. The source manifests matched across archiving. Distribution signing, provisioning, and the Mainland China filing certificate fields were verified.

Mac 版已重新构建并安装到 `/Applications/LumaSway.app`，通过严格签名和启动检查。App Store Connect 仍无对应应用记录。 / The rebuilt Mac app passed strict code-signing and launch verification at the installed path above. App Store Connect still returned no matching app record.

基线、界面、原生回归和签名证据位于 `target/ios-verification/agent-handoff-evidence/` 和 `target/ios-release/signing-proof-agent-handoff-card/`。 / Baseline, UI, hosted regression, and signing evidence is in the directories above. [编辑模型 / Editor model](../../Apps/iOS/Sources/EditorModel.swift) · [Agent 方案界面 / Agent proposal UI](../../Apps/iOS/Sources/ChatPanel.swift)

<a id="large-lut-baselines"></a>

## 大型 LUT 的对比与拖动 · Large LUT comparison and scrubbing

2026-12-07，使用内置 `rainy-street.jpg` 和生成的 65³ `.cube` 对比优化前后的 Release 构建。每轮先生成原片和 LUT 结果各一帧，然后在开启直方图的情况下切换 20 次，并另外测量 20 个不同的滑块位置。计时覆盖编辑器请求到可用画面，屏幕合成另计。iOS 26.5 两个构建交替测试。 / On Dec 7, matching Release configurations used the bundled `rainy-street.jpg` and a generated 65³ `.cube`. Each run warmed the original and LUT result, then measured 20 comparisons and 20 distinct slider positions with the histogram visible. Timing ends when the editor receives the frame, before display compositing. The iOS 26.5 builds ran in alternating order.

| Release 模拟器 / Simulator | 操作 / Operation | 基线 p50 / p95 (ms) | 优化后 p50 / p95 (ms) |
| --- | --- | ---: | ---: |
| iOS 26.5 · iPhone 17e | 重复对比 / Warm comparison | 115.65–117.54 / 223.62–369.65 | 0.108–0.114 / 0.159–0.243 |
| iOS 26.5 · iPhone 17e | 滑块拖动 / Scrubbing | 75.57–81.18 / 128.63–156.52 | 34.41–79.64 / 241.47–319.89 |
| iOS 18.5 · iPhone SE (3rd generation) | 重复对比 / Warm comparison | 167.64 / 281.79 | 0.123 / 0.203 |
| iOS 18.5 · iPhone SE (3rd generation) | 滑块拖动 / Scrubbing | 87.83 / 265.42 | 59.60 / 213.38 |

重复取帧的中位耗时降低约 1,000–1,360 倍。两套系统中，前后构建的大型 LUT 对比画面和最后一个滑块位置的像素 SHA-256 一致。重复取帧的直方图也一致。滑块仍需要渲染新画面，iOS 26.5 的 p95 在本机测量中升高，需真机复测。iPhone 12 的测试端点在基线运行时不可用。 / Median warm comparison latency fell by about 1,000–1,360×. The comparison and final slider pixel digests matched across builds and both runtimes. Repeated comparisons also produced the same histograms. Each changed slider position still needs a new render. Scrubbing p95 increased on the iOS 26.5 simulator, so device measurements remain open. Xcode could not reach the iPhone 12 for the baseline.

编辑器复用配方及 LUT 文件状态仍匹配的对比画面。Rust 只在操作系统报告同一磁盘文件版本时复用最近解析的一张 LUT。测试覆盖替换、删除，以及保留大小和修改时间的原位改写。 / The editor reuses a comparison frame when its recipe and LUT file version still match. Rust keeps one parsed LUT and checks its current on-disk version before reuse. Tests cover replacement, deletion, and an in-place edit that preserves file size and modification time.

iOS 18.5 和 26.5 模拟器各通过 60 项离线 Release 原生用例，无失败或跳过。iOS 26.5 也通过从 Agent 方案对比进入手调并保存的界面测试。Rust 工作区通过 70 项。Mac 版已重新构建并安装到 `/Applications/LumaSway.app`，通过严格签名和启动检查。 / Each simulator passed 60 offline hosted Release tests with zero failures or skips. The iOS 26.5 UI test also passed the handoff from an Agent proposal comparison to a saved manual edit. The Rust workspace passed 70 tests. The rebuilt Mac app passed strict code-signing and launch checks at the installed path above.

已核验的签名包为 `target/ios-release/app-store-lut-cache/LumaSway.ipa`，SHA-256 `20543044ef20357b817b39712512d8f4298d9aeefd5b8c56485110abb801ae3d`。归档前后生产源码清单相同。 / The signed IPA and SHA-256 are above. The production source manifests matched across the archive build.

测试日志位于 `target/ios-verification/lut-cache-*.log`。结果包位于 `target/ios-verification/lut-cache-evidence/`。 / The logs and result bundles are in the locations above. [预览缓存 / Preview cache](../../Apps/iOS/Sources/EditorModel.swift) · [LUT 缓存 / LUT cache](../../crates/lumasway-store/src/lib.rs) · [iOS 基准 / iOS benchmarks](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 首版上架素材复核 · First-release material verification

2026-12-07，从与 `app-store-lut-cache` 签名包相同的生产源码重新构建测试宿主，在 iPhone 17 Pro 和 iPhone 17 Pro Max 的 iOS 26.5 模拟器采集中英文素材。每种语言和尺寸各四张，展示手动调色、Agent 方案、风格预览、RAW 和 JPEG 选片。四项截图用例均通过。`1206 × 2622` 与 `1320 × 2868` 图片均通过尺寸及无 Alpha 通道校验。 / On Dec 7, the screenshot test host used the same production sources as the signed `app-store-lut-cache` IPA. The iPhone 17 Pro and iPhone 17 Pro Max simulators ran iOS 26.5. Four capture cases passed across both languages and sizes. Each set shows manual adjustment, an Agent proposal, a look, and RAW and JPEG selection. Both image sizes passed dimension and alpha checks. [Apple 截图规格 / Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

首轮视觉检查发现英文中屏截图的用户消息上缘被裁。改用短距离滚动，并在拍摄前检查消息上缘和完整的「应用方案」按钮。重新拍摄的四张英文中屏图已合并进 16 张截图压缩包，SHA-256 为 `6cc74d1643e63d491aeeb77e6437301ef0abe792b04d5f58df04c8350820adce`。 / The first visual pass found a clipped user message in the English medium frame. The capture now scrolls by a shorter distance and checks that the user message and Apply proposal button are fully visible. The four recaptured frames are included in the final 16-image archive, with the SHA-256 above.

审核备注改为一份 3,254 字节的双语纯文本，低于 Apple 的 4,000 字节上限。简体中文关键词从两字短词改成完整搜索短语。英文和中文关键词分别为 73 和 92 字节。两种语言的名称、副标题、描述长度以及支持与隐私页面的路径已检查。 / The bilingual plain-text review notes are 3,254 bytes, within Apple's 4,000-byte limit. The revised Simplified Chinese keywords use complete search terms. English and Chinese keywords are 73 and 92 bytes respectively. Both locales' name, subtitle, description, support path, and privacy path were checked. [Apple 版本字段 / Apple platform version fields](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)

支持站预览包包含双语页面、健康检查、图标与部署脚本。解包后重新生成私有 Nginx 配置，绑定环回监听。通过本机 HTTP 服务器验证七个入口均返回 200，站点的两个隐私政策哈希与实际签名 IPA 一致。App Store Connect 按 Bundle ID 回读为 0 条记录。公开站点的域名、联系人、实际部署和中国区备案仍待核实。 / The support-site draft package includes bilingual pages, a health endpoint, the icon and staging scripts. The extracted package generated a loopback-only Nginx configuration. Seven endpoints returned HTTP 200 on the local preview server. Both privacy policy digests matched the signed IPA. App Store Connect returned zero matching records. The public origin, operator contact, deployment and Mainland China filing remain open.

iOS 18.5 通过被动 FTP 界面回归，iOS 26.5 通过主动 FTP 界面回归。两次都使用模拟摄影客户端发送固定 Sony α7C II ARW 和内置 JPEG，验证中断重发、选片入库、会话内去重，以及重启后重新打开 RAW 项目。iOS 26.5 前两次尝试在接收进度断言的八秒等待内超时。复测将该 UI 等待调至 20 秒，依旧断言 512 KB，整条流程通过。实体机身直连仍待验证。 / The passive FTP UI case passed on iOS 18.5 and the active case passed on iOS 26.5. A simulated camera sent the pinned Sony α7C II ARW and bundled JPEG. The tests covered resend after interruption, selective import, duplicate prevention within the same session, and reopening the RAW project after relaunch. Two iOS 26.5 attempts timed out at the eight-second progress assertion. The successful repeat allowed 20 seconds while still asserting 512 KB. Testing with a physical camera is still open.

截图、`App-Review-Notes.txt`、`LumaSway-Support-Draft.zip` 和测试结果见 `target/ios-release/lut-cache-store-assets/`。 / The screenshot archive, plain-text review notes, staged site package, and test results are in the directory above. [上架说明 / Release guide](../../Apps/iOS/Release/README.zh-CN.md)

## 本地视觉模型与附图授权 · Local vision and photo approval

2026-12-07，使用与 `app-store-lut-cache` 签名 IPA 相同的生产源码构建 Release 测试宿主。在 Mac 回环地址运行 llama.cpp b13032，加载 Qwen3-VL-2B-Instruct 的 Q4_K_M 权重和 Q8_0 视觉编码器。用例选用内置 JPEG 及现有的两条中英文黑白测试，先撤销对第一份附图请求的授权，再为同一编辑请求单独授权。回环代理核对每次实际传输的图片数量、尺寸、JPEG 元数据段和本机文件路径。 / On Dec 7, the Release test host used the same production source as the signed `app-store-lut-cache` IPA. llama.cpp b13032 served Qwen3-VL-2B-Instruct with Q4_K_M weights and the Q8_0 vision encoder on Mac loopback. Two existing bilingual monochrome cases used the bundled JPEG. Each case revoked an initial image approval, then approved the edit in a separate request. A loopback proxy checked image count, dimensions, JPEG metadata markers, and local file paths in the actual payload. [Qwen 权重与视觉编码器 / Qwen weights and vision encoder](https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/tree/52d6c8ffea26cc873ac5ad116f8631268d7eb503)

默认本机解码设置收到第一张图片后持续生成，到客户端的 60 秒截止时仍未返回方案。采用本机服务的重复控制和 1,000 个生成 token 上限后，英文请求返回可由 Rust 校验的方案。该次运行在写入测试对照图时发现缺少父目录，随后修正取证目录并重复验收。App 的 60 秒期限及生产源码沿用签名候选。 / With default server decoding, the model received the first image but generated beyond the client's 60-second deadline. With repetition controls and a 1,000-token generation cap on the local server, the English request returned a candidate that passed local validation. That run found a missing parent directory when writing the test comparison images. The review directory was fixed before repeating the checks. The app's production source and 60-second deadline match the signed candidate.

修复前，两条附图请求均返回 HTTP 200 并成功应用方案。英文模型回复中的 `colorSaturation` 被当作未知参数移除，英文输出的抽样 RGB 通道最大差值为 147。共享内核现将该写法归一为 `color.saturation`，使下游着色重置规则能对 `-100` 正常生效。iOS 18.5 和 26.5 回放了两份原回复，每份都校对该请求的 JPEG 哈希。修复后，iOS 26.5 英文画面抽样 RGB 通道最大差值为 0，中文为 1。两套模拟器均验证了先预览、再应用，以及原片 SHA-256 保持一致。 / Before the fix, both image requests returned HTTP 200 and produced a committed edit. The English response used `colorSaturation`, which was dropped as an unknown control, and its output had a maximum sampled RGB channel spread of 147. The shared engine now maps the alias to `color.saturation` so a value of `-100` triggers the existing downstream color resets. Both runtimes replayed the unchanged model replies and checked the corresponding JPEG digests. The post-fix iOS 26.5 maximum sampled spread was 0 for English and 1 for Chinese. Both simulators verified preview before commit, successful application, and the original-file SHA-256.

修复后在 iOS 26.5 重新连接实际视觉模型，两条请求均通过。代理只收到两条已授权请求，每条附一张 `819 × 1024` 的 JPEG。图片不含 EXIF、XMP、Photoshop 元数据或 JPEG 注释段，文本未检测到本机文件路径。英文和中文响应耗时分别为 32.78 秒与 20.55 秒，含本机推理。两条均通过灰阶及参数方向检查，预览阶段未提交，应用后原片哈希保持一致。 / Both post-fix requests also passed with live visual inference on iOS 26.5. The proxy received only the two approved requests, each carrying one `819 × 1024` JPEG. Neither JPEG contained EXIF, XMP, Photoshop metadata, or comment markers, and no local file paths were detected in the text. The English and Chinese requests took 32.78 and 20.55 seconds respectively, including local inference. Both passed the grayscale and edit-direction checks, left the revision intact at preview, and preserved the original digest after applying.

修复后的签名包为 `target/ios-release/app-store-local-vision/LumaSway.ipa`，SHA-256 为 `f16b67964b61e3e4aeb6f1bcf6af754fc10cf3de6589db876f405a2cf0fb4644`。第一次导出遇到 Apple 网络连接中断，从同一归档重试并通过分发签名、描述文件和备案字段检查。归档前后源码清单一致。包内的双语隐私文本与支持站草稿相同。 / The signed package and SHA-256 are above. The first export encountered an Apple network disconnect. A second export from the same archive passed distribution signature, provisioning, and filing-field checks. The source manifests matched across the archive build, and both privacy texts matched the support-site draft.

Rust 工作区通过 70 项测试。iOS 18.5 通过全部 60 项离线原生用例。iOS 26.5 的 iPhone 17e 模拟器在整组通过 59 项，连续拖动预览用例低于 3 帧门槛。对该用例单独复测时，前一构建和当前构建在同一 iPhone 17e 模拟器上均失败。当前构建在 iOS 26.5 的 iPhone 17 Pro 模拟器上通过。Mac 版重装后通过严格签名校验和启动检查。实体 iPhone 仍不可用，App Store Connect 回读仍为 0 条。 / The Rust workspace passed 70 tests, and iOS 18.5 passed all 60 offline hosted cases. The iOS 26.5 iPhone 17e simulator passed 59 cases and fell short of three preview frames in the continuous scrub test. Isolated runs of that case failed on the same iPhone 17e simulator with both the earlier and current builds. The current build passed on the iOS 26.5 iPhone 17 Pro simulator. The reinstalled Mac app passed strict signing and launch verification. Both physical iPhones remained unavailable, and App Store Connect returned zero matching records.

取证位于 `target/ios-verification/local-vision-qa/`，包括权重版本与哈希、回环请求摘要、模型日志以及结果包。 / The evidence directory contains the weight revision and digests, loopback request summaries, model logs, and result bundles. [iOS 附图用例 / iOS attachment test](../../Apps/iOS/Tests/AgentQualityTests.swift)

<a id="scrubbing-performance"></a>

## 拖动预览亮度统计 · Luminance statistics during scrubbing

2026-12-07，共享内核直接求取亮度样本的五个分位数，省去每次统计的完整排序。保留原有采样、分位下标取整方式及直方图分箱。Rust 回归将各分位的浮点位模式与完整排序的结果逐一比较，覆盖空输入、样本量较少、重复值及有符号零。 / On Dec 7, the shared engine replaced a full luminance sort with selection of the five requested percentiles. It uses the existing sampling, rank rounding, and histogram bins. A Rust regression compares the bits of each percentile with the result of a full sort for empty and short inputs, ties, and signed zero.

在本机 Release 微基准中，交替运行完整排序和按秩选择，各测 48 次，每次使用同一组 68,000 个亮度值。分位计算的中位耗时从 1.85 ms 降到 0.50 ms，约 3.7 倍。此处计时仅覆盖分位计算。iOS 基准另跑 32 个预热后的不同曝光位置，使用内置 `rainy-street.jpg` 和 768 像素长边，分别记录准备配方、生成画面和生成带直方图的画面。 / The local Release microbenchmark alternates full sorting and selection for 48 iterations each on the same 68,000 luminance values. Median percentile calculation time went from 1.85 ms to 0.50 ms, about 3.7×. This timing covers the percentile calculation. The iOS benchmark separately measures recipe preparation, a frame, and a frame with its histogram over 32 distinct exposure positions after warmup, using `rainy-street.jpg` at a 768 px longest edge.

使用同一输入和生产源码中的分位选择函数复测，以线程 CPU 时间计量，完整排序 p50 / p95 为 1.672 / 1.747 ms，按秩选择为 0.509 / 0.531 ms。这组数字只计当前线程占用处理器的时间。 / The repeat uses the selection code from production and times the same input on the thread CPU clock. Full sort p50 / p95 were 1.672 / 1.747 ms, and selection took 0.509 / 0.531 ms. The clock measures CPU time consumed by the benchmark thread.

| iPhone 17e · iOS 26.5 Release | 配方 / Recipe p50 / p95 (ms) | 画面 / Frame p50 / p95 (ms) | 带直方图 / With histogram p50 / p95 (ms) |
| --- | ---: | ---: | ---: |
| 基线 / Baseline A | 0.60 / 1.84 | 65.02 / 401.71 | 51.59 / 600.24 |
| 基线 / Baseline B | 0.61 / 0.69 | 65.63 / 832.55 | 89.71 / 388.35 |
| 优化 / Optimized A | 0.56 / 0.67 | 21.78 / 162.27 | 41.34 / 199.60 |
| 基线 / Baseline C | 0.56 / 0.81 | 83.54 / 355.29 | 64.04 / 268.11 |
| 优化 / Optimized B | 0.60 / 0.71 | 74.73 / 433.64 | 95.56 / 562.16 |

五轮最终画面和完整统计的 SHA-256 分别为 `a3f172a0347720158a405f1ddd4643b10d8a2f2a17441dcfa29a332a09926f1a` 和 `c7c696d140a747ff844ef11a063f410a3ffa868486ac1f8579525e9489fa7270`。三轮基线有一轮达到拖动中呈现至少 3 帧的门槛，另两轮分别为 1 帧和 2 帧。优化后的两轮均通过。模拟器所在 Mac 负载偏高，整帧耗时区间重叠，尚无稳定的端到端提速倍数。 / All five runs produced the frame and full-statistics digests above. One of three baseline runs met the existing three-frame threshold during scrubbing. The other two presented one and two frames. Both optimized runs passed. The host was under heavy load and the frame timings overlap, leaving end-to-end speedup unestablished.

本次回归中，重复切换 65³ LUT 的缓存画面在 iOS 26.5 与 18.5 的 p50 分别为 0.122 和 0.129 ms，分别约为先前无缓存基线的 1/950 和 1/1,300。对比画面与末次滑块画面的哈希仍与无缓存基线相同。 / The current warm comparison for the 65³ LUT measured 0.122 and 0.129 ms p50 on iOS 26.5 and 18.5 respectively, about 950× and 1,300× faster than the previous uncached baselines. The comparison and final slider frame digests still match those baselines. [大型 LUT 基线 / Large LUT baselines](#large-lut-baselines)

同一候选在 iOS 26.5 完成六次 Canon CR3 项目恢复与打开。恢复结束后，释放解码会话再打开的中位耗时为 8,360.06 ms，保留会话打开为 7.09 ms，约 1,180 倍。六次预览哈希一致。项目恢复本身计时为 6.62–7.68 秒。 / The same candidate completed six Canon CR3 restores and opens on iOS 26.5. After restore, opening took a median 8,360.06 ms when the decoded session was cleared and 7.09 ms when it was retained, about 1,180×. The six previews matched. Restoring the project itself took 6.62–7.68 seconds.

Rust 工作区通过 71 项。iOS 18.5 和 26.5 的 60 项离线 Release 原生回归各通过 59 项，两套系统唯一失败的都是连续拖动。整组运行分别呈现 2 帧和 1 帧，门槛仍为 3 帧。iOS 18.5 单独复测时通过拖动用例，并重现 iOS 26.5 的最终画面和完整统计哈希。两台实体 iPhone 不可用，App Store Connect 仍返回零条记录。 / The Rust workspace passed 71 tests. Each runtime passed 59 of 60 offline hosted Release cases. The only failure in each suite was continuous scrubbing, with two frames on iOS 18.5 and one on 26.5 against the existing three-frame threshold. An isolated repeat on iOS 18.5 passed the scrubbing case and reproduced the iOS 26.5 frame and full-statistics digests. Both physical iPhones were unavailable, and App Store Connect returned no matching app record.

签名 IPA 为 `target/ios-release/app-store-scrub-performance/LumaSway.ipa`，SHA-256 `377159888ff780c40716367b2b86ee941f982c738236e1a03af62e74a8e7e547`。归档前后的 65 项生产文件哈希一致，核验了分发签名、描述文件及备案字段。包内中英文隐私文本与支持站草稿匹配。Mac 版已重建并安装，严格签名和启动检查均通过。 / The signed IPA and digest are above. All 65 production-source hashes matched across the archive build. Distribution signing, provisioning and filing fields passed verification. Both privacy texts match the staged support site. The rebuilt and installed Mac app passed strict signing and launch checks.

日志、结果包和双语隐私文本哈希见 `target/ios-verification/scrub-performance/`。 / The evidence directory contains the logs, result bundles and privacy text digests. [亮度计算 / Luminance calculation](../../crates/lumasway-imaging/src/lib.rs) · [拖动基准 / Scrubbing benchmark](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

<a id="preview-pass-fusion"></a>

## 单遍处理逐像素预览 · Single-pass rendering for point adjustments

2026-12-07，共享 CPU 渲染器将无需空间滤波的线性调整与显示转换合并到同一次像素遍历。逐像素操作照原顺序执行，完成颜色变换后再处理几何。锐化、清晰度、纹理和降噪继续使用独立的线性像素缓冲来读取邻域。 / On Dec 7, the shared CPU renderer combined linear adjustments and the display transform in one pixel pass when spatial filtering is inactive. Each pixel follows the existing color operation order before the geometry stage. Sharpening, clarity, texture and noise reduction still use a dedicated linear buffer to read neighboring pixels.

macOS 在相同内置 JPEG 上以 C ABI 分别渲染纯曝光、影调与收尾效果组合、空间细节、几何及中性配方。前后构建的五组 RGBA8 画面及完整统计 SHA-256 均一致。iPhone 17e 上以 iOS 26.5 Release 交替测量 32 个预热后的不同曝光值，五轮专项（含 iOS 18.5 的一次复测）的最终画面和完整统计 SHA-256 均与上一候选相同。 / On macOS, the C ABI rendered five recipes on the same bundled JPEG: exposure, combined tone and finishing effects, spatial detail, geometry, and neutral. Each pair produced identical RGBA8 and full-statistics SHA-256 digests. Alternating iOS 26.5 Release runs on an iPhone 17e measured 32 distinct exposure values after warmup. All five targeted runs, including the iOS 18.5 repeat, reproduced the final frame and full-statistics digests from the preceding candidate.

| iPhone 17e · iOS 26.5 Release | 画面 / Frame p50 / p95 (ms) | 带直方图 / With histogram p50 / p95 (ms) | 拖动至少 3 帧 / At least 3 frames during scrubbing |
| --- | ---: | ---: | --- |
| 基线 / Baseline A | 65.66 / 171.05 | 66.91 / 248.64 | 通过 / Pass |
| 单遍 / Fused A | 156.49 / 798.42 | 243.77 / 826.99 | 通过 / Pass |
| 单遍 / Fused B | 97.96 / 555.55 | 86.61 / 336.02 | 1 帧 / One frame |
| 基线 / Baseline B | 149.60 / 1,225.20 | 212.51 / 727.89 | 1 帧 / One frame |

两版各通过一轮 iOS 26.5 拖动专项，新版通过 iOS 18.5 专项。本机高负载下的结果尚不能证明整帧更快。 / Each build passed one of the two iOS 26.5 targeted scrub runs. The fused build passed the iOS 18.5 targeted run. The timing data on the heavily loaded host does not establish a frame-level speedup.

macOS 同图同配方的进程 CPU 时间复测采用四个 Rayon 工作线程。每轮含项目创建及五种配方各 32 次预热后渲染，四轮的统计和画面哈希一致。基线总 CPU 时间为 2.933 和 2.972 秒，单遍版本为 2.922 和 3.033 秒。 / The macOS process CPU repeat used four Rayon workers on the same JPEG and recipes. Each run included project creation and 32 warmed renders per recipe. The frame and statistics digests matched across all four runs. Total CPU time was 2.933 and 2.972 seconds for the baseline and 2.922 and 3.033 seconds for the fused version.

iOS 18.5 与 26.5 各通过 60 项离线 Release 原生用例，无失败或跳过，两套系统均通过连续拖动的 3 帧门槛。每套系统上，Canon CR3 和 Sony α7C II ARW 各四次导入预览均与上一候选逐次匹配。Canon 的曲线统计、项目重开画面和 TIFF16 导出哈希也一致。两台实体 iPhone 仍不可用，App Store Connect 无匹配的应用记录。 / Both iOS 18.5 and 26.5 passed all 60 offline hosted Release cases without skips or failures, including the three-frame scrubbing requirement. On each runtime, four Canon CR3 imports and four Sony α7C II ARW imports reproduced the preceding candidate's preview digests. Canon curve statistics, reopened previews, and TIFF16 export hashes also matched. Both physical iPhones remained unavailable, and App Store Connect returned no matching app record.

已核验 `target/ios-release/app-store-preview-pass-fusion/LumaSway.ipa` 的分发签名、描述文件和备案字段。SHA-256 为 `d66998aa245a41be4d7b6027bb421a7f2b0cdf8af350c9bd44e82144cf255b0b`。归档前后源码清单完全一致，包内双语隐私文本与支持站草稿匹配。之后修正了 CLI 测试文件，生产源码的哈希仍与归档一致。Mac 版已重建并安装，通过严格签名和启动验证。 / The signed IPA passed distribution, provisioning, and filing-field verification with the hash above. The archive source manifests matched, and both privacy texts match the support-site draft. A later CLI test-fixture edit left the production input hashes unchanged. The rebuilt Mac app was installed and passed strict signing and launch verification.

日志、结果包和输入哈希位于 `target/ios-verification/preview-pass-fusion/`。 / Logs, result bundles, and source hashes are in the directory above. [共享渲染器 / Shared renderer](../../crates/lumasway-imaging/src/lib.rs)

<a id="loopback-credential-fixture"></a>

## 回环凭据用例 · Loopback credential fixture

2026-12-07，CLI 凭据隔离用例两次在 macOS 的回环服务读取请求头时立即收到 `WouldBlock`。独立复现让客户端连接后延迟发送，监听器接入的连接在继承非阻塞模式时立即返回，相同连接显式切换为阻塞模式后等待了设置的 250 ms。修复只调整测试服务器的接入连接，沿用两秒读取期限和凭据范围断言。 / On Dec 7, two runs of the CLI credential isolation case received an immediate `WouldBlock` while the macOS loopback fixture read the request headers. A standalone reproduction delayed the client after connecting. The accepted stream returned immediately with inherited nonblocking mode and waited for the configured 250 ms when switched to blocking. The fixture now configures the accepted socket explicitly and keeps the two-second read deadline and credential-scope assertions.

修复后，`cargo test --locked --workspace -- --test-threads=1` 的 71 项全部通过，包括真实回环请求的授权头检查。目录和仓库校验均通过。 / After the fixture fix, all 71 tests passed in the serialized workspace run, including the authorization-header assertions on actual loopback traffic. The catalog and repository verifiers passed. [凭据用例 / Credential test](../../crates/lumasway-cli/tests/e2e_cli_and_mcp.rs)

<a id="comparison-larger-text"></a>

## 对比与调整的大字号布局 · Larger text for comparison and adjustments

2026-12-07，基线审计在 iOS 26.5 上指出编辑器的画面状态及部分调整项在辅助功能字号下无法充分放大。辅助功能字号下，对比栏现将画面状态与按钮分行，按钮横向滚动。调整项名称跟随系统字号。普通字号采用同行布局。 / On Dec 7, the iOS 26.5 baseline audit flagged limited Dynamic Type scaling for the editor’s frame status and some adjustment controls. At accessibility sizes the editor now places the status above a horizontally scrollable comparison row and scales adjustment names with the system text. The standard layout uses a single row.

基线英文审计走完项目库、相机、调整和 Agent 方案。中文审计在等待方案的应用按钮时超时。新版审计先确认方案出现及按钮可触达，再取证，并增加导出页。 / The English baseline audit reached Projects, Camera import, Adjust, and an Agent proposal. The Chinese audit timed out waiting for the proposal’s Apply button. The updated audit verifies that the proposal appears and Apply is reachable before capturing findings. It also audits Export.

iOS 26.5 的中英文新版审计均走完五个页面。同一批次的标准字号 Agent 方案应用和手调接力用例也通过。调整页提示从中文 23 项降到 15 项，从英文 21 项降到 14 项。新版对画面状态和调整项的字号上限提示为零。测试日志保留了其余提示。 / Both updated iOS 26.5 language runs completed all five audited screens. The standard-size Agent apply and manual handoff case also passed in the same batch. Findings on Adjust went from 23 to 15 in Chinese and from 21 to 14 in English. There were zero font-size cap findings for the updated frame status and adjustment choices. The logs retain the remaining findings.

新版 iPhone SE 的最大辅助功能字号截图中，中文可同时显示三个对比选项，英文可横向滚动查看长标签。截图来自中英文操作用例，均完成方案应用和手动修改。 / At the largest accessibility size on the iPhone SE, the Chinese screenshot shows all three comparison choices together. The English row scrolls to reveal longer labels. The screenshots came from the bilingual workflows that applied a proposal and saved a manual change.

17 Pro 的七项最大字号流程全部通过，涵盖项目库、相机入口、两种语言的 Agent 及手调、导出、取消后重开文件选择器和保存文件。保存的 JPEG 与 CLI 参考逐字节一致，重启后还能读取同一文件。 / All seven largest-text workflows passed on iPhone 17 Pro. They cover the library, camera entry, bilingual Agent and manual editing, export, reopening the Files picker after canceling, and saving a file. The saved JPEG matched the CLI reference byte for byte and remained readable after relaunch.

iPhone SE 的七项最大字号流程首轮通过五项，取消后重开文件选择器在独立复测中通过。初次自动化复测将 JPEG 写入「我的 iPhone」根目录，哈希与 CLI 参考一致，重启后再次读到同一文件。后续指定子目录的验收记录见下文。 / The initial iPhone SE run passed five of the seven largest-text workflows. Reopening the picker after canceling passed in isolation. The initial automated repeat saved the JPEG at the On My iPhone root and matched the CLI reference digest after relaunch. The later subfolder verification appears below.

已核验 `target/ios-release/app-store-release-accessibility/LumaSway.ipa` 的分发签名、描述文件和备案字段。SHA-256 为 `63436884fce5725b4e66819f80cbc01478013d094c9cf1fc148fc89d59acec60`。归档前后生产文件清单一致，签名包的双语隐私文本与支持站草稿匹配。 / The signed IPA passed distribution, provisioning, and filing-field verification with the hash above. Production input manifests matched across the archive build, and both privacy texts match the support-site draft.

Mac 版已重建并安装，通过严格签名及启动检查。测试期间两台实体 iPhone 未连接，VoiceOver 商店标签仍待真机验收。App Store Connect 回读仍为零条应用记录。 / The rebuilt Mac app was installed and passed strict signing and launch verification. Both physical iPhones were unavailable during the tests. The App Store VoiceOver label awaits a hardware walkthrough. App Store Connect returned zero matching app records. [Apple VoiceOver criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/voiceover-evaluation-criteria)

本地支持站草稿的中英文支持页和隐私页各获 Lighthouse 移动无障碍 100 分。审计 JSON、HTML 哈希及原生界面的测试结果放在 `target/ios-verification/release-accessibility/`。 / The four local draft support and privacy pages scored 100 in the Lighthouse mobile accessibility snapshots. The report JSON, HTML digests, and native UI results are in the evidence directory above.

<a id="compact-files-subfolder"></a>

## 小屏大字号保存到指定子目录 · Saving into a subfolder at larger text sizes

2026-12-07，在 iOS 18.5 的 iPhone SE 模拟器上，以最大辅助功能字号复测候选构建。系统图标视图首屏显示两个目录。通过系统列表视图打开指定空目录后，屏幕显示该目录标题和「存储」按钮。保存的 `LumaSway.jpg` 为 703,895 字节，SHA-256 `0d4d6c296cb98b2a4a9a1cdbc5f1cc984e329347cf9687242a9ff25cc16f9b1c` 与 CLI 参考一致。终止并重启 App 后，再从同一子目录读取文件，字节仍一致。 / On Dec 7, the release candidate was exercised at the largest accessibility text size on an iOS 18.5 iPhone SE simulator. The system icon view showed two folders in its first viewport. The system list view opened the designated empty folder and showed its title beside Save. The 703,895-byte `LumaSway.jpg` matched the CLI reference digest above. Reading the same subfolder after terminating and relaunching the app returned the same bytes. [Apple 文件视图说明 / Apple Files view guide](https://support.apple.com/en-ie/guide/iphone/iphc61044c11/ios)

手动路径、目录截图、导出文件和 SHA-256 回读记录在 `target/ios-verification/compact-files-destination/`。 / The evidence directory contains the manually verified route, destination screenshot, exported file, and digest readback.

<a id="project-library-performance"></a>

## 项目库刷新与照片重开 · Library refresh and photo reopening

2026-12-07，使用 Release 测试宿主分别在 iPhone SE（第三代，iOS 18.5）和 iPhone 17 Pro（iOS 26.5）测量。项目库用内置 JPEG 创建一个项目，再为其他 1,500 个条目写入项目清单。更改该项目的修改日期后，用同一批文件分别执行原先的全量扫描和现在的单项刷新。JPEG 重开用实际编辑过的内置 `rainy-street.jpg`，比较完整重新打开和短时间内复用已打开项目。每项测量先预热一次，再取 8 次样本。计时覆盖项目库数据或编辑器画面就绪，不包含 SwiftUI 显示。 / On Dec 7, the Release test host ran on an iPhone SE (3rd generation, iOS 18.5) and an iPhone 17 Pro (iOS 26.5). The library benchmark used one real project from the bundled JPEG and 1,500 additional project manifests. After changing the project's date, it compared the previous full scan with the current single-entry update on those same files. JPEG reopening compared a fresh decode with reuse of a recently opened, edited `rainy-street.jpg`. Each comparison used eight measured samples after one warm-up. Timing ends when the library data or editor frame is ready, before SwiftUI presents it.

| Release 模拟器 / Simulator | 计时路径 / Timed operation | 原路径 / Previous p50 | 优化后 / Optimized p50 | 提速 / Speedup |
| --- | --- | ---: | ---: | ---: |
| iOS 18.5 | 关闭编辑器时更新 1,501 个项目的列表 / Refresh 1,501 entries on editor close | 122.617 ms | 0.172 ms | 712× |
| iOS 26.5 | 同上 / Same refresh | 134.169 ms | 0.108 ms | 1,240× |
| iOS 18.5 | 短时间重开刚编辑的 JPEG / Reopen the recently edited JPEG | 1,169.735 ms | 1.440 ms | 812× |
| iOS 26.5 | 同上 / Same JPEG reopen | 379.526 ms | 1.545 ms | 246× |

两途径读取的项目列表顺序、日期、名称和缩略图路径一致。用例也验证新增项目能加入列表，源项目移除后不会残留卡片。首次启动完整读取项目库。编辑器关闭时只刷新当前项目，相机批量导入直接加入本批成功创建的项目。 / Both refresh paths returned identical ordering, dates, names, and thumbnail paths. The checks also verified insertion of a new entry and removal after deleting its project. The app reads the full library on launch. Closing the editor refreshes its project, and a camera batch publishes its successfully created projects directly.

非 RAW 照片的短期缓存上限为 800 万像素。缓存保留 1 个项目、最长 15 秒，App 进入后台或收到内存警告时清理。两套模拟器上 JPEG 冷重开和复用的编辑预览 SHA-256 均为 `3c206e3a075aa0faaa130ed5c0ab41b3d25d606f747847e8b6110c5d533a0300`。变更原片文件的修改时间后，编辑器重新解码，原片字节和预览像素保持一致。 / The short-lived cache allows non-RAW photos up to 8 megapixels, keeps one project for up to 15 seconds, and clears on backgrounding or memory warnings. The cold and retained JPEG frames shared the SHA-256 above on both runtimes. Changing the original file's modification time forced a fresh decode with the same original bytes and preview pixels.

两套模拟器也分别通过固定 24 MP Canon CR3 的原片保护、预览和全尺寸 Display P3 TIFF16 用例。iOS 18.5 的首帧和 TIFF16 与归档的上一版模拟器构建匹配。iOS 26.5 的 TIFF16 与同系统既有基线匹配。在本机并发负载下，iOS 18.5 基线和当前 RAW 拖动 p95 为 195 ms 和 633 ms。单轮模拟器数据无法确认 RAW 交互的提速或回归。上表计时范围限于所列路径。 / Both simulators passed the pinned 24 MP Canon CR3 check for source preservation, preview, and full-size Display P3 TIFF16. On iOS 18.5, the initial preview and TIFF16 matched the preserved previous build. The iOS 26.5 TIFF16 matched the existing baseline for that runtime. Baseline and current RAW scrubbing p95 measured 195 ms and 633 ms on the busy host. A single simulator run cannot establish a RAW speedup or regression. The table measures only the named paths.

iOS 26.5 另通过 16 项原生回归，覆盖 Sony ARW 和 JPEG 的主动、被动接收，原片比对，混合 RAW 格式，以及编辑修订、缩略图和 Agent 状态。两套系统的手调、历史、导出和重开界面流程通过，iOS 26.5 也通过删除项目和重启检查。iOS 18.5 和 26.5 的中断重传界面分别遇到快照查询超时和中断状态等待超时。 / All 16 additional iOS 26.5 hosted checks passed. They covered active and passive receipt of Sony ARW and JPEG, original-file comparison, mixed RAW formats, editor revisions, thumbnails, and Agent state. Both runtimes passed the manual adjustment, history, export, and reopen UI flow. iOS 26.5 also passed deletion and relaunch. The interruption-and-resend UI test hit a snapshot timeout on iOS 18.5 and an interruption-state timeout on iOS 26.5.

在 iPhone 17e · iOS 26.5 上另行操作相机导入界面，通过回环被动 FTP 发送固定 Sony α7C II ARW 和内置 JPEG，选择两张并导入。关闭导入页后，两张卡片立即出现在最近项目中。重启后两张卡片仍可见，两个项目的原片哈希均与发送样片一致。 / In a separate iPhone 17e UI exercise on iOS 26.5, a loopback passive FTP sender delivered the pinned Sony α7C II ARW and bundled JPEG. Both photos were selected and imported. Both cards appeared in Recents on closing the import sheet and stayed visible after relaunch. Each project's original matched the sent fixture's hash.

分发候选位于 `target/ios-release/app-store-project-library-performance/LumaSway.ipa`，SHA-256 为 `f44a028f197f8750a8c01f02e97238753c71fea8120363a42866f4e9c8441d0d`。归档前后生产源码清单一致，分发签名、描述文件和中国区备案证书字段均已核验。Mac 版已重建并安装到 `/Applications/LumaSway.app`，通过严格签名及启动检查。本轮真机性能待测。 / The distribution candidate and its SHA-256 are above. The production input hashes matched across archiving. Distribution signing, provisioning, and Mainland China filing certificate fields passed verification. The rebuild at `/Applications/LumaSway.app` passed strict signing and launch checks. Physical iPhone performance remains unmeasured for this build.

日志与结果包位于 `target/ios-verification/project-library-performance/`。 / Logs and result bundles are in the directory above. [项目库 / Project library](../../Apps/iOS/Sources/ProjectLibrary.swift) · [性能回归 / Performance tests](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

<a id="camera-resend-first-release"></a>

## 相机重发与首版发布核对 · Camera resend and first-release checks

2026-12-07，在 iPhone 17e · iOS 26.5 模拟器上运行当前签名候选同源的 Release App。回环 FTP 模拟相机先中止已发送 512 KB 的 JPEG，再发送一半长度的 Sony α7C II ARW。界面分别显示待重发文件名，项目选片列表没有接纳半传文件。使用主动 FTP 逐个重发，界面移除相应的重发提示并保留两张可选照片。选片入库后立即检查卡片，并在终止和重启 App 后再次检查。两张卡片都可见，两个项目的原片 SHA-256 都与发送端一致。 / On Dec 7, an iPhone 17e simulator on iOS 26.5 ran the Release app built from the signed candidate’s production sources. A loopback camera substitute aborted a JPEG after sending 512 KB and sent half of the pinned Sony α7C II ARW. The UI named each file for resend and kept both partial files out of the selection list. Retrying each file over active FTP cleared its notice and produced two selectable photos. Both cards were visible after import and after terminating and relaunching the app. Both originals matched the sender’s SHA-256 digests.

此次单独操作界面的证据与上一轮 XCTest 查询超时记录分别保留。日志和快照位于 `target/ios-verification/camera-resend-release/`，包括进度、重发提示、接收项、入库后与重启后的哈希回读。实体 Sony 机身互通待测。 / This focused UI exercise and the earlier XCTest timeouts are recorded separately. The evidence directory captures progress, resend prompts, receipts, and hash readback after import and relaunch. A transfer from the physical Sony camera remains to be tested.

当前候选同源的 Release 宿主在 iOS 18.5 和 26.5 分别完成 62 项离线原生用例。两套初轮各通过 60 项，导出对照和 ProRAW 用例因为测试材料缺失跳过。使用重建后的 Mac CLI 生成 8 组导出哈希，按固定清单校验并补齐 11 份 RAW，再在各自的同一构建上复测两项和 RAW 矩阵，均通过。两套 App 的 JPEG、PNG、WebP 和 TIFF16 在 sRGB 和 Display P3 的输出均与 CLI 逐字节一致。iOS 26.5 的 11 张样片以线性 RAW 打开。iOS 18.5 有 9 张以线性 RAW 打开，固定的 Nikon Z f 高效率压缩 NEF 和 Fujifilm X-T5 RAF 使用相机内嵌预览。所有样片的项目原片与清单哈希一致，重开预览像素保持一致。结果包是 `target/ios-verification/project-library-performance/` 下的 `ios*-offline-first-release-resend.xcresult` 和 `ios*-final-fixtures-first-release-resend.xcresult`。 / The Release host built from the current candidate’s production sources completed 62 offline hosted checks on each runtime. Each initial sweep had 60 passes and two skips for missing export parity and ProRAW inputs. The rebuilt Mac CLI generated eight export hashes, and the 11 pinned RAW files were verified and staged. Both omitted checks and the RAW matrix passed on both unchanged test hosts. Each app’s JPEG, PNG, WebP, and TIFF16 exports matched the CLI byte for byte in sRGB and Display P3. All 11 samples opened as linear RAW on iOS 26.5. Nine opened as linear RAW on iOS 18.5, and the pinned Nikon Z f High Efficiency NEF and Fujifilm X-T5 RAF used the camera-embedded preview. Each saved original matched its pinned digest, and each reopened preview matched its initial pixels. The result bundles are listed above.

双语上架指南更新到当前 `app-store-project-library-performance` 签名候选。重新生成 Nginx 环回预览配置，并验证该配置指向的预部署目录。七条本机 HTTP 路径均返回 200，内置的两种语言隐私政策与签名 IPA 逐份核对 SHA-256。App Store Connect 以 Bundle ID 回读为 0 条，本机没有可用的 Apple 网页会话。阿里云正式站点仍需实际域名、公开联系方式及接入资料。Mac 版已重建、安装并通过严格签名和启动检查。 / Both release guides now point to the signed `app-store-project-library-performance` candidate. The regenerated Nginx loopback configuration points to the staged draft that passed seven local HTTP checks. Both localized privacy texts matched their counterparts in the signed IPA by SHA-256. App Store Connect returned zero matching app records and the Mac had no authenticated Apple web session. The production support site still requires the verified domain, public contacts, and hosting details. The rebuilt and installed Mac app passed strict signing and launch verification.

<a id="release-workflows-final"></a>

## Agent 重试、文件副本与 Apple 验证 · Agent retry, project copies, and Apple validation

2026-12-07，当前签名候选同源的 iOS 26.5 Release 测试通过 Agent 的限流恢复流程。界面收到 HTTP 429 后保留追问和已附加方案。取消重试确认时仍可继续使用当前方案。第二次确认后恢复生成。环回替身仅收到三个请求，按顺序返回 200、429、200。两条成功请求的载荷只有文本和统计，取消确认没有发出网络请求。 / On Dec 7, the iOS 26.5 Release test host built from the current signed candidate’s production sources passed the Agent rate-limit recovery flow. After HTTP 429 the UI preserved the follow-up and attached proposal. Dismissing retry consent kept the proposal available. A second approval resumed generation. The loopback substitute received exactly three requests, returning 200, 429, and 200 in that order. Both successful payloads contained text and statistics only, and dismissing consent sent no request.

同一 iOS 26.5 模拟器通过系统「文件」保存已编辑的 `.photoproj`，核对包内原片、SHA-256 和第 1 条修订。重新打开副本，应用另一项调整并确认第 2 条修订。磁盘上导出的副本清单和原片仍与导出时逐字节一致。首轮界面用例在等待系统 Save 按钮时超时，复测通过。 / On the same iOS 26.5 simulator, the app saved an edited `.photoproj` through Files and verified its original, SHA-256, and revision 1. Reopening that copy and applying another adjustment produced revision 2 in the app. The manifest and original in the exported package stayed byte-identical. The initial UI run timed out waiting for the system Save button. The repeat passed.

iPhone SE 第三代模拟器运行 iOS 18.5，在最大辅助功能字号下手动复测当前同源 Release 构建。系统「文件」最初记住另一子目录，退回「我的 iPhone」后进入指定空目录并保存 JPEG。导出的 `LumaSway.jpg` 为 703,895 字节，与 CLI 参考 SHA-256 一致，结束进程并重启 App 后逐字节复核通过。测试代码改为识别父目录和当前标题，并在目录行不可达时使用原生搜索。iOS 26.5 的项目副本用例使用该导航通过。iOS 18.5 的自动化尝试仍在系统选择器查询处超时，当前候选的小屏保存证据来自手动操作和文件回读。选中目录截图和哈希位于同一取证目录。 / The iPhone SE (3rd generation) simulator on iOS 18.5 manually verified the current matching Release build at the largest accessibility text size. Files resumed in a different subfolder. The operator returned to On My iPhone, opened the designated empty directory, and saved the JPEG. The 703,895-byte `LumaSway.jpg` matched the CLI reference SHA-256 and remained byte-identical after terminating and relaunching the app. The test now identifies the parent and current folder title and can use native search when the row is out of reach. The iOS 26.5 project-copy test passed with this navigation. The iOS 18.5 automation still timed out on system picker queries, so evidence for the current small-screen build comes from the manual run and file readback. The selected-directory screenshot and digest are in the same evidence directory.

用当前签名 IPA 执行 Apple `altool` 验证。Apple 返回错误 19，说明找不到 `com.lumasway.ios` 对应的数字 App ID。App Store Connect 应用记录仍是处理构建和 TestFlight 验收的前置条件。运行日志与 XCTest 结果位于 `target/ios-verification/release-workflows/`。 / Apple `altool` validation of the current signed IPA returned error 19 because no numeric App ID matched `com.lumasway.ios`. The app record is still required before processing a build and checking it in TestFlight. Logs and XCTest results are in the evidence directory above. [Apple 的构建流程 / Apple build workflow](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)

<a id="scrub-recipe-iphone12"></a>

## 滑块配方准备真机对照 · On-device slider recipe comparison

2026-12-07，在 iPhone 12（iOS 27.2.1）上交替运行两轮基线和两轮 Apple Development 签名的 Release 测试构建。所有轮次使用内置 `rainy-street.jpg`、相同曝光位置，预热一次后分别采集 32 次。长历史用例构造了含 4,096 条重做配方的项目清单（4,305,656 字节）。普通用例另行计量长边 768 像素的预览画面和直方图。 / On Dec 7, two baseline runs alternated with two optimized runs on an iPhone 12 (iOS 27.2.1) using Apple Development-signed Release test builds. All runs used the bundled `rainy-street.jpg`, the same exposure positions, and 32 samples after one warmup. The long-history case used a 4,305,656-byte manifest with 4,096 redo recipes. The regular case timed its 768 px preview and histogram separately.

| 计时路径 / Timed operation | 基线 p50 (ms) / Baseline | 优化 p50 (ms) / Optimized | 两轮结果 / Across both pairs |
| --- | ---: | ---: | --- |
| 长重做历史的配方准备 / Recipe preparation with long redo history | 9.620–9.630 | 0.1225–0.1231 | 78.2–78.5× |
| 普通项目的配方准备 / Recipe preparation on a regular project | 0.428–0.458 | 0.272–0.278 | 1.54–1.68× |
| 预览画面渲染 / Preview frame rendering | 5.582–5.723 | 5.837–5.884 | 中位数小幅上升 / Slightly higher median |
| 带直方图的预览 / Preview with histogram | 6.442–6.442 | 6.564–6.983 | 中位数小幅上升 / Slightly higher median |

长历史配方准备的 p95 从 9.75–9.90 ms 降到 0.134–0.138 ms。两版的 4 轮测试各通过 3 项，均在拖动中达到至少 3 帧的门槛，最终预览像素和完整直方图的 SHA-256 完全一致。测量的提速限于配方准备，整帧渲染耗时未改善。项目摘要根据清单文件的版本更新，配方校验复用常驻控件定义。Rust 回归验证另一会话提交和撤销后可以读到最新状态，原片移除和清单损坏仍可识别。 / Long-history recipe preparation p95 moved from 9.75–9.90 ms to 0.134–0.138 ms. All four runs passed all three checks and reached the threshold of at least three frames during a drag. Their final pixel and full histogram digests matched. The speedup applied to recipe preparation. Frame rendering did not improve in these runs. The project summary tracks the manifest’s file version, and recipe validation reuses the in-memory control definitions. Rust coverage verifies external commits and undo, source removal, and manifest corruption.

优化后同一真机的离线测试结果为 62 项通过、1 项失败、2 项跳过。11 张固定 RAW 样片均以线性 RAW 打开。JPEG、PNG、WebP 和 TIFF16 的 sRGB 与 Display P3 导出通过 CLI 逐字节对照。Canon CR3 项目副本仍保留独立修订。两版单独复测均复现重复恢复时没有复用画面，表明该问题早于本轮滑块优化。跳过项需要本地视觉服务或启用独立的重复导入基准。 / The optimized build passed 62 offline checks, with one failure and two skips on the same phone. All 11 pinned RAW files opened as linear RAW. JPEG, PNG, WebP, and TIFF16 exports in sRGB and Display P3 matched the CLI byte for byte. The Canon CR3 project copies kept independent revisions. Separate runs reproduced the lack of frame reuse on both builds, establishing that it predates this slider optimization. The skipped cases require a local vision service or opt-in repeated-import benchmarking.

同一 iPhone 上，由 Mac 经 Wi‑Fi 被动 FTP 发送 Sony α7C II ARW 和 JPEG。中断的 JPEG 未入库，后续两张照片通过导入和原片 SHA-256 校验。主动 FTP 复测返回 425，接收日志记录 iOS 拒绝本地网络访问，数据连接尚未建立。实体相机互通仍待验证。XCUITest 在启动阶段等待自动化模式超时，相机入口与手动调整界面用例没有开始。 / On the same iPhone, a Mac sent Sony α7C II ARW and JPEG fixtures over passive FTP via Wi-Fi. The interrupted JPEG stayed out of the library, and both complete photos passed import and original SHA-256 checks. The active FTP retry returned 425, with an iOS local network denial logged before the data connection opened. Interoperability with a physical camera remains unverified. XCUITest timed out waiting for automation mode, before the camera entry and manual adjustment UI cases started.

设备回读、构建哈希、XCTest 结果和性能日志位于 `target/ios-verification/preview-latency/hardware/`。 / Device information, build digests, XCTest results, and performance logs are in the directory above. [性能用例 / Performance tests](../../Apps/iOS/Tests/EditorPerformanceTests.swift)

## 2026-12-08 · GitHub v0.2.1 服务商回归 / Provider regression

Xcode 27.2，iOS 26.5 arm64 模拟器。针对 iOS 钥匙串查询与共享服务商目录运行三个 `EditorTests`，全部通过。用临时端点和合成 Key 检查保存、读取、删除及端点隔离，核对 Coding Plan 与开放平台的选择和 OpenRouter 授权端点限制。/ Three targeted simulator tests passed using a synthetic key. Coverage included Keychain operations, isolation by endpoint, Coding Plan selection and OpenRouter authorization URL handling.

<a id="app-store-local-advisor"></a>

## App Store 首发本地顾问 · Local advisor for the initial App Store release

2026-12-07，iOS `AppStore` 配置从 `dbaaada` 的发行工作树归档 `com.lumasway.ios` 0.1.0 (3)，Xcode 27.2、iPhone、最低 iOS 18。Swift 隐藏外部服务商、授权和附图入口，旧服务商偏好在此构建下返回本地顾问。Rust FFI 拒绝外部连接和图片预览请求，直接调用本地规则。对分发 IPA 检查签名、描述文件、证书、双语隐私哈希和仅相机用途的局域网说明。此包的 SHA-256 为 `8a6411e53428ebc129681129266ffa5887e06e528b30ddbabb7a4935d77934e5`。 / The AppStore build routes advice to the local planner, rejects external provider requests at the bridge, and retains the offline editing and camera import flows. Local package checks covered the Apple Distribution signature, provisioning profile, signing certificate, both privacy policies, and the localized camera-only permission text.

在 iPhone 17 Pro · iOS 26.5 模拟器中，AppStore 专项 UI 用例通过，核对设置内无外部服务商入口、对话里无附图入口、内置样片可生成并预览方案。Rust 工作区 72 项测试通过。支持站的七条环回路径通过，双语隐私正文哈希与 IPA 匹配。Mac 版已构建并暂存更新，已安装实例的编辑会话留待用户处理后退出。 / The focused simulator test passed. The Rust workspace passed 72 tests. The seven support routes passed local HTTP checks, and both privacy-source hashes matched the IPA. The Mac build and staging completed. Installation is waiting for the active editing session to close.

Apple 已接收 build 3，上传编号 `ce98b85b-0ffb-4581-9175-3dd92159605e`，当前在处理。简体中文和英文商店文案及审核备注已调整为本地顾问。销售范围草稿包含中国大陆，阿里云登录后的原备案主体已定位，新增服务等待短信核验。 / App Store Connect received build 3 and is processing it. The localizations and review notes now describe the on-device advisor. Mainland China is selected in the availability draft, and adding a service under the existing Alibaba Cloud filing requires SMS verification.

### 阿里云接入与 Mac 安装 · Alibaba Cloud integration and Mac installation

2026-12-07，阿里云在 Pixort 原个人主体下创建「弄影」新增 App 备案草稿。复用深圳 ECS 和现有 HTTPS 主机，在独立 API 路径部署双语相机导入说明。公网返回 HTTP 200 并通过 App 标识与双语响应检查，Pixort 接口在 Nginx 重载前后返回相同字节。阿里云已保存 iOS 平台签名资料，当前等候负责人完成证件与人脸核验。Apple 端 build 3 已验证并关联，AIGC 和安全评估答复回读为有效。 / The filing draft uses the existing Shenzhen ECS. The isolated support API returned the app identifier and both localizations on public HTTPS. Pixort's endpoint returned identical bytes across the reload. Alibaba Cloud requires the app owner's document and facial verification. Apple validated and attached build 3, and both compliance declarations were read back as valid.

已使用主工作区的最新 Mac 应用包替换 `/Applications/LumaSway.app`。对安装件执行 `codesign --verify --deep --strict`，并以 `open` 启动后核对运行进程路径与已暂存二进制的 SHA-256。 / The rebuilt app from the main workspace was installed at `/Applications/LumaSway.app`. Strict signing, a successful launch, the process executable path and a matching binary digest were verified.

App Store build 4 在「相机导入帮助」打开时读取已部署的双语说明，离线使用包内说明。iPhone 17 Pro · iOS 26.5 专项用例实际读到深圳 ECS 返回的英文正文，同时通过本地顾问和外部入口关闭检查。签名 IPA 的 SHA-256 为 `f1b6717daae58a581dd4c75b58fd1fdf6258b0f62dcdc8637b537f3377085292`，发行证书与备案草稿一致，内置隐私政策哈希与支持站草稿一致。 / Build 4 retrieves the support instructions when Camera import help is opened. The simulator exercised receipt of the live response while verifying the on-device advisor and the absence of external provider controls. The signed IPA uses the filing certificate, and both privacy-policy digests match the site draft.

2026-12-08，Apple 将 build 4 标为有效并关联至 iOS 0.1.0，App 隐私已发布为「未收集数据」。双语支持与隐私页面部署到 GitHub Pages 项目站（[现行支持入口](https://beyondthisday.cc/lumasway/support/)），沿用 Pixort 的公开客服邮箱。七条公网 HTTPS 入口返回 200，深圳 ECS 的四个商店页面也返回 200，英文支持页在 IPv4 重试后通过。ChatGPT Sites 版在深圳 ECS 返回 403。Apple 后台已换用 GitHub Pages 的四个实际页面地址，签名包内双语政策与网页来源哈希一致。 / Build 4 is valid and attached to iOS 0.1.0. The published privacy label says Data Not Collected. All seven public HTTPS routes passed, and all four store-facing pages returned 200 from the Shenzhen ECS, with an IPv4 retry for English support. The alternative ChatGPT Sites deployment returned 403 from the same instance. App Store Connect points to the verified GitHub Pages URLs, and the policy source digests match the signed IPA.

阿里云新增 App 订单已提交，状态为初审「审核中」。中国大陆已选为销售地区。工信部颁发弄影的独立 App 备案号后，将号码与正式支持站 URL 写入签名包，更新网站及 Apple 后台，再提交 App Review。 / Alibaba Cloud has received the new app filing and preliminary review is in progress. Mainland China is selected for distribution. App Review remains pending until the assigned filing number and production support URL are included in the signed build and the filing number is entered in App Store Connect.

### v0.2.1 合入验收 / Integration verification

2026-12-08，iOS 26.5 arm64 模拟器以 `-configuration AppStore ENABLE_TESTABILITY=YES` 运行 `EditorUITests/testAppStoreBuildOffersOnlyLocalAdvisor`。测试用旧 OpenRouter 偏好启动，验证设置与对话入口，内置照片成功生成可应用的本机方案。支持站在 `/LumaSway/` 路径实测七个本机 HTTP 入口，构建产物中两份隐私文本的 SHA-256 与站点匹配。公开 GitHub Pages 的七条路径经 IPv4 返回 200。/ The integrated build passed the local-advisor simulator UI test with a saved OpenRouter configuration. All seven local and public support paths returned HTTP 200. The two bundled privacy documents matched the local site hashes.

## Sony 相机导入耗时 · Sony camera import latency

2026-12-08，Apple M4、macOS 26.6.2、Xcode 27.2、iOS 26.5 arm64 模拟器，Release。基线为 `97fc0fc`。同一模拟器分别运行旧版和新版，经被动 FTP 回环发送清单中的 α7C II ARW（18,927,616 字节）和 α7 IV ARW（32,804,864 字节）。每个版本、每张图预热一次，再收取五次，逐次使用新文件名和独立项目。下表单位为毫秒，各列独立取中位数。 / The baseline and candidate used the same simulator, Release configuration, pinned files and passive loopback FTP sender. Each value is a median of five transfers following one warm-up per file and build. Each transfer used a fresh filename and project. [样片与摘要 / Corpus and digests](../../fixtures/raw-corpus.json)

| 测量区间 · Timing interval (ms) | α7C II 旧版 → 新版 | α7 IV 旧版 → 新版 |
| --- | ---: | ---: |
| 发起单张传输至取得选片项 · Send to selectable receipt | 26.53 → 25.80 | 35.52 → 35.06 |
| 选片项可用后等待后台准备 · Remaining background preparation | — → 45.84 | — → 50.36 |
| 准备完毕后确认至项目可用 · Confirm prepared selection to library | 606.99 → 0.86 (706×) | 1,069.29 → 0.91 (1,172×) |
| 发起单张传输至项目可用 · Send to library, including preparation | 635.18 → 72.26 (8.79×) | 1,104.79 → 86.85 (12.72×) |
| 入库后立即打开至可编辑 · Open immediately after import | 50.89 → 595.90 | 50.20 → 888.64 |
| 发起单张传输至可编辑首帧 · Send to first editable frame | 688.03 → 668.16 (1.03×) | 1,154.99 → 979.61 (1.18×) |

“项目可用”以项目包移入最近项目且缩略图写入返回为终点。基准通过界面使用的批量导入入口计时，排除人工选片和 SwiftUI 刷新。首帧使用完整 RAW、相同的零号配方与渲染尺寸。100 倍目标在后台准备完毕后的确认入库阶段达成。提前选择仍需等待剩余准备工作。 / The library timer ends when the selection handler returns the published project and card thumbnail. It excludes human selection time and UI redraw. Opening immediately uses the full RAW, revision-zero recipe and the same preview size. The 100× threshold applies to confirmation of prepared receipts. Immediate selection also incurs any pending preparation. [处理流程 / Library](../../Apps/iOS/Sources/ProjectLibrary.swift) · [计时与像素对照 / Benchmark and pixel checks](../../Apps/iOS/Tests/CameraImportTests.swift)

接收器边写入边计算 SHA-256。在独立的串行任务中，Apple 解码器确认 ARW 的输出范围，Rust 校验 JPEG，项目存储写入私有的可移植副本、清单和初始历史。点选导入后才移入项目库。入库时复核收件文件和项目原片的文件版本。完整 ARW 显影发生在第一次打开编辑器时，项目卡片随即换成配方渲染结果。未准备好的格式可走原有导入路径。 / The receiver hashes the incoming bytes. Serial background preparation probes the Apple RAW output extent or validates a JPEG with the Rust decoder and stages a portable project. Confirmation checks the file versions and publishes the bundle. First open renders the full image and replaces the camera thumbnail. The regular import path handles ineligible receipts. [接收器 / Receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [解码器 / Decoder](../../Apps/iOS/Sources/AppleImageDecoder.swift) · [Rust FFI](../../crates/lumasway-ffi/src/lib.rs) · [项目存储 / Store](../../crates/lumasway-store/src/lib.rs)

iOS 26.5 通过 17 项原生用例和两项相机界面用例。iOS 18.5 通过 16 项原生用例。覆盖主被动 FTP、截断重发、磁盘写入失败、完整 RAW 与 JPEG 首帧像素对照、批量中止后继续和重启后保留所选项目。两套系统均完成 8 种导出与 CLI 的字节对照。对 iOS 26.5 界面实际导入的 Sony ARW 和 JPEG，安装版 CLI 的 `inspect` 和 MCP 的 `inspect_project`（关闭统计）返回相同的解码器、尺寸、零号配方与 SHA-256，项目原片与发送端逐字节相同。FTP 接收和 Apple RAW 解码属于 iOS 平台入口。 / Both simulators passed the camera and export parity checks. UI automation on iOS 26.5 covered interrupted batches, selective retry and persistence. The installed CLI and MCP inspected the same two UI-created projects. Both matched each other and the original sender bytes. The iOS device Release test build succeeded. Xcode timed out connecting to the paired iPhone 12. Physical Sony-to-iPhone Wi-Fi performance remains unmeasured.

复现使用 `LumaSwayTests/CameraImportTests/testSonyCameraImportPerformance`。另在同一构建内用同一份收件原片对照常规文件导入与已准备的相机导入，五次中位数之比分别为 685 倍与 973 倍，均通过 100 倍回归断言（`gate26.xcresult`）。本机结果包位于 `target/sony-import-bench/` 下的 `baseline.xcresult`、`release26.xcresult`、`ios18.xcresult` 和 `ui26.xcresult`。Rust 工作区通过 88 项测试和全目标 Clippy。macOS App 已重新安装到 `/Applications/LumaSway.app`，通过严格签名校验并启动。 / The result bundles contain the per-run timings and simulator regressions. All 88 Rust tests and workspace Clippy passed. The rebuilt macOS app passed strict signature verification and launched from Applications.

## 2026-12-08 · iPhone 工具箱、风格预览与色轮 / Toolbox, looks and color wheels

**模拟器 / Simulator.** Xcode 27.2、macOS 26.6.2 arm64，iPhone SE (3rd generation) / iOS 18.5 和 iPhone 17e / iOS 26.5。两端使用项目内置 JPEG「雨后街角」。英文 UI 用触摸色轮与滑块调整多个影调区，一次提交得到修订 1，并在其他项目找到收藏工具。中文 UI 验证了风格缩略图、强度、对照原片时查看配方及应用。模型测试在已调色的修订上，将缩略图与 Rust 渲染同一配方所得像素逐字节比较。/ On both simulators the wheel, grouped commit, focus toggle, favorites across projects, look inspection during Original comparison and preview pixels passed. The SE also passed the library and editing workflow at the largest accessibility text size. Device touch latency and on-device color appearance were outside this simulator run.

**同图同配方 / Export parity.** 输入 SHA-256 为 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`。曝光 +0.35 EV、对比度 +12、阴影 215°/18%、高光 38°/12%，再按清单裁切。长边 640、质量 92，iOS 26.5 与 CLI 的 JPEG、PNG、WebP、16 位 TIFF 在 sRGB、Display P3 下的八个文件 SHA-256 全部一致。同一计划经 MCP 的 `validate_plan`、`apply_plan` 与 `export_image` 验证，四个默认 sRGB 输出也匹配。/ All eight iOS exports matched the CLI reference bytes. MCP produced matching sRGB exports in all four formats. Tool favorites, browsing and canvas focus are local UI preferences. The CLI and MCP accept the same grading control IDs and units.

**复跑 / Reproduction.** 从仓库根目录生成参考文件，放入模拟器 App 容器的 `Documents/LumaSway QA/export-parity.json`，然后运行以下测试。/ Generate and stage the fixture, then run the targeted tests using the local simulator destination.

```sh
python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/studio/export-parity.json
xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination "id=$SIMULATOR_UDID" -parallel-testing-enabled NO \
  -only-testing:LumaSwayTests/EditorTests/testAppExportsMatchCLIReferenceBytes \
  -only-testing:LumaSwayTests/EditorTests/testLookThumbnailRendersThePresetOnTheCurrentRevision \
  -only-testing:LumaSwayUITests/EditorUITests/testStarredColorWheelsKeepMultipleTonesInOneRevision \
  -only-testing:LumaSwayUITests/EditorUITests/testLookFilmstripShowsRecipeAtPreviewStrength
```

实现位于 `Apps/iOS/Sources/` 的 `LumaSwayApp.swift`、`EditorView.swift`、`EditorModel.swift`、`ToolPanels.swift`、`Toolbox.swift`、`LooksPanel.swift`、`GradingWheels.swift`。本机证据在 `target/ios-verification/studio/` 的 `verified26.xcresult`、`final18.xcresult`、`studio26.xcresult`、`studio18.xcresult`、`accessibility18.xcresult`。 macOS 已运行 `./scripts/build_macos_app.sh`，完整替换已安装的 App，严格签名核验后重新启动。/ The macOS build was installed at `/Applications/LumaSway.app`, verified with `codesign --verify --deep --strict` and launched.

## 2026-12-08 · 画布手势 / Canvas gestures

**输入与环境 / Inputs.** 内置 JPEG「雨后街角」。Xcode 27.2、macOS 26.6.2 arm64，iPhone SE (3rd generation) / iOS 18.5 与 iPhone 17e / iOS 26.5 模拟器。交互依据见 [Snapseed 调整图片说明](https://support.google.com/snapseed/answer/6157802?hl=en)。

| 检查 / Check | 实测结果 / Observed result |
| --- | --- |
| 画布调参 / Canvas tuning | 中文 UI 用横拖调曝光，纵滑选对比度，横拖调值，向下切回曝光。点参数菜单再次选对比度，两项数值均保留。切到「修改前」时纵滑维持对比画面，点「完成」后历史只有版本 1。Both simulators passed the touch sequence and the equivalent parameter menu. |
| 对比、风格与缩放 / Comparison, looks and zoom | 长按回到原片，松手恢复草稿。风格强度可横拖改变，放大后拖动保留强度，取消后无新修订。另实跑双击、双指捏放和放大后的纵向平移，参数名与数值保持稳定。Two-tap zoom, pinch zoom, pan and the manual/Look draft checks passed on both simulators. |
| 草稿与同图导出 / Grouped draft and export | 模型测试验证了 JPEG 不能切到 RAW 色温、单项重置保留其他调整、整组取消、应用、撤销和重做。对比度 +12、曝光 +0.35 EV 作为一条修订，输出 sRGB PNG，长边 640。两个模拟器、CLI 和 MCP 的输出 SHA-256 均为 `ce6be1bb676b630a02ac993ff5573f70da6b1b3342fa6e492f1369df926833cd`。The iOS editor model, CLI and MCP produced byte-identical exports. |

**复跑 / Reproduction.** 生成 Xcode 工程后，用 `xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -destination "id=$SIMULATOR_UDID" -parallel-testing-enabled NO`，通过 `-only-testing:` 选择 `LumaSwayUITests/EditorUITests/testCanvasTuningSwitchesParametersAndCommitsOneRevision`、`testCanvasScrubsLookStrengthAndZoomedDragOnlyPans`、`testCanvasDragAdjustsOnlyAtFitScale` 和 `LumaSwayTests/EditorTests/testCanvasNumericDraftResetCancelAndGroupedUndo`。CLI 用 `recipe apply`、`export --format png --max-edge 640`。MCP 用 `apply_plan`、`export_image`。本机结果在 `target/ios-verification/gestures/`，中文画布录屏在 `build/ios-editor-preview/canvas-tuning.mp4`。

**入口与范围 / Surfaces.** iOS 的 [PhotoCanvas](../../Apps/iOS/Sources/PhotoCanvas.swift)、[EditorView](../../Apps/iOS/Sources/EditorView.swift)、[EditorModel](../../Apps/iOS/Sources/EditorModel.swift)、[ToolPanels](../../Apps/iOS/Sources/ToolPanels.swift) 和 [Toolbox](../../Apps/iOS/Sources/Toolbox.swift) 处理触点、参数选择和草稿。CLI/MCP 直接用同一批 `set` / `reset` 操作表达调整。触觉反馈和手指跟随感留待真机体验。/ Touch selection and zoom are iOS interactions. CLI/MCP use the same versioned operations. Haptic feel and touch latency require physical-device evaluation.

中文最大辅助功能字号下，iPhone SE 模拟器通过了从对话方案到手动调整的 UI 回归。本轮从仓库重新构建、完整替换并启动了 `/Applications/LumaSway.app`，安装包通过 `codesign --verify --deep --strict`。/ The Chinese accessibility workflow passed at maximum text size. The rebuilt macOS application passed strict signature verification and launched from Applications.

## 文件 / Files

- [iOS 工程与构建配置 / iOS project and build configuration](../../Apps/iOS/project.yml)
- [SwiftUI 编辑器 / SwiftUI editor](../../Apps/iOS/Sources/EditorView.swift) · [项目存储入口 / Project library](../../Apps/iOS/Sources/ProjectLibrary.swift) · [Agent 状态 / Agent state](../../Apps/iOS/Sources/EditorModel.swift)
- [原生集成测试 / Native integration tests](../../Apps/iOS/Tests/EditorTests.swift) · [UI 测试 / UI tests](../../Apps/iOS/UITests/EditorUITests.swift)
- [相机接收 / Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [相机选片 / Camera selection](../../Apps/iOS/Sources/CameraImportSheet.swift) · [相机集成测试 / Camera integration tests](../../Apps/iOS/Tests/CameraImportTests.swift) · [本地顾问用例 / Local advisor cases](../../Apps/iOS/Tests/AgentQualityTests.swift)
- [摄影复核打包 / Photographic review packager](../../scripts/package_ios_agent_review.py)
- [Rust FFI](../../crates/lumasway-ffi/src/lib.rs) · [本地 HTTP 替身 / Local HTTP substitute](../../scripts/test_ios_provider_stub.py)

## 2026-12-09 · 照片与 Liquid Glass / Photo-driven Liquid Glass

中文界面，Xcode 27.2。iPhone 18 Pro（iOS 27.2 模拟器）上，项目库以白底启动。打开「雨后街角」，在「对话」中选择「试试黑白」，再点「原片」；画布外同一位置（截图像素 15, 560）的 RGB 从黑白方案的 (154, 154, 154) 恢复到原片的 (177, 151, 141)。iPhone 17 Pro（iOS 26.5 模拟器）分别打开同一样片制成的亮调和暗调 JPEG 项目，工具区随照片改变；进入「只看照片」后回到白底。截图及对照图在本地 `target/ios-verification/photo-glass/`。

The iOS 26.5 simulator passed four UI regressions covering canvas adjustments, local proposals and manual handoff, look recipes, history, export, and reopening. The export parity test used the shared sample, the recipe generated by `scripts/prepare_ios_export_parity.py`, and JPEG, PNG, WebP and TIFF16 in sRGB and Display P3. All eight outputs matched the CLI reference hashes. The iOS 18 material fallback compiled with the iOS 18.0 deployment target. Runtime visual checks covered iOS 26.5 and 27.2 simulators.

入口与范围 / Scope: `Apps/iOS/Sources/PhotoGlass.swift`、项目库、画布、编辑面板与编辑器弹层；`Apps/iOS/project.yml` 同步共享桥接依赖的模型。玻璃属于 iOS 显示层。CLI 和 MCP 继续使用原有配方和渲染契约。

## 2026-12-09 · 首页与参数控件 / Library and parameter controls

- **画面与输入。** Xcode 27.2，iOS 27.2 模拟器。iPhone 17e 的中文空项目库直接显示样片及导入入口。iPhone 18 Pro 打开内置 JPEG「雨后街角」，点一次加号读数为 +0.05 EV，切换到「水平校正」后点一次加号读数为 +0.5°。记录了色轮选点、曲线控制点和三个裁切比例的实际画面。截图保存在本地 `target/ios-verification/parameter-controls/`。
- **调节与触感。** 模型测试覆盖跨越零点与 5500 K、抵达边界，以及停在边界时抑制重复反馈。UI 回归覆盖双向微调、画布切换参数、色轮和曲线草稿、旋转裁切、风格强度、历史与导出。触感时机由代码验证，力度与手感待真机体验。
- **同图导出。** `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/parameter-controls/export-parity.json` 生成参考值。样片 SHA-256 为 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`。将清单放入模拟器 App 的 `Documents/LumaSway QA/` 后，`testAppExportsMatchCLIReferenceBytes` 验证同一曝光、对比度、分区色轮与裁切配方在 iOS 和 CLI 的八组输出逐字节一致。MCP 的 `apply_plan`、`export_image` 也复核通过四组 sRGB 输出。

The build declares iOS 27.0 as its minimum. The simulator checks covered the library, exposure and straightening steps, gesture controls, curves, grading wheels, and the edit-to-export workflow. The shared sample and recipe produced matching JPEG, PNG, WebP and TIFF16 hashes on iOS and CLI in both sRGB and Display P3. MCP matched the four sRGB references. Physical-device haptic feel needs a hands-on check.

相关文件 / Files · [项目库](../../Apps/iOS/Sources/LumaSwayApp.swift) · [参数刻度与触感](../../Apps/iOS/Sources/ParameterSlider.swift) · [手动面板](../../Apps/iOS/Sources/ToolPanels.swift) · [色轮](../../Apps/iOS/Sources/GradingWheels.swift) · [工具图标](../../Apps/iOS/Sources/Toolbox.swift) · [画布](../../Apps/iOS/Sources/PhotoCanvas.swift) · [UI 回归](../../Apps/iOS/UITests/EditorUITests.swift)

## 2026-12-09 · 选工具时保留构图 / Choosing tools on the canvas

使用内置的 1120 × 1400 JPEG「雨后街角」，在 Xcode 27.2 和 iOS 27.2 模拟器实跑。iPhone 18 Pro 上，初次打开照片的画布区域为 402 × 590 pt，快捷栏直接提供曝光、冷暖、曲线、裁切。「全部工具」在默认半屏高度按四列显示，4:5 照片完整缩放到面板上方。打开曝光并加一步显示 +0.05 EV。工具网格、画布和操作面板的截图在本地 `target/ios-verification/tool-shelf/`。

iPhone 17e 上，从收藏的分区色轮开始横滑可看到右侧的裁切入口。在快捷栏上滑展开面板再关闭，仍停留在工具选择。iPhone 18 Pro 和 iPhone 17e 上的 UI 回归覆盖常用工具、分类、搜索、收藏、缩放返回、跨工具切换时保留草稿、曲线、裁切、色轮、对话接力以及底栏导出。操作入口为 [QuickTools 和 Toolbox](../../Apps/iOS/Sources/Toolbox.swift)、[编辑器底栏](../../Apps/iOS/Sources/EditorView.swift)、[手动面板](../../Apps/iOS/Sources/ToolPanels.swift)、[画布](../../Apps/iOS/Sources/PhotoCanvas.swift) 和 [草稿状态](../../Apps/iOS/Sources/EditorModel.swift)。回归用例见 [EditorUITests](../../Apps/iOS/UITests/EditorUITests.swift)。

The shortcuts, filtered grid and fitted preview are iPhone navigation changes. CLI and MCP continue to use control IDs in versioned recipes. The iPhone 17e simulator verified all eight CLI reference hashes for JPEG, PNG, WebP and TIFF16 in sRGB and Display P3. Reproduce the references with `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/tool-shelf/export-parity.json`. The gallery uses the bundled sample photograph.

## 2026-12-09 · iPhone 12 真机回归 / iPhone 12 device regression

**环境与输入 / Environment and inputs.** iPhone 12 通过 USB 连接，运行 iOS 27.2.1（24B156）。在 macOS 26.7.3 arm64 上用 Xcode 27.2 构建当前源码。Apple Development 签名的 `0.1.0 (1)` Release 测试包通过严格签名校验，已安装并启动。使用内置 JPEG「雨后街角」、旋转方向 HEIC 样片和 11 份固定 RAW 样片。 / The signed Release test build was verified, installed, and launched on a USB-connected iPhone 12. The inputs were the bundled rainy-street JPEG, the HEIC orientation fixture, and the pinned RAW corpus.

**原生回归 / Hosted tests.** `LumaSwayTests/EditorTests` 选跑 10 项，全部通过，无跳过。覆盖参数步进与反馈触发条件、草稿切换、曲线直方图、旋转翻转与裁切、风格预览、HEIC 方向、RAW 原片往返和导出。11 份 RAW 均经 Apple RAW 解码为 `linearRaw`，逐份核对项目原片 SHA-256 和重开后的预览像素。 / All 10 selected tests passed. Apple RAW opened all 11 fixtures as `linearRaw`. Each retained its original SHA-256 and reproduced its preview pixels when reopened.

**同图同配方 / Export parity.** 同一张 JPEG 用曝光 +0.35 EV、对比度 +12、分区色轮和裁切生成导出，长边 640 px、质量 92。真机与当前 CLI 的 JPEG、PNG、WebP、TIFF16 在 sRGB 和 Display P3 下八个文件逐字节一致。MCP 的 `validate_plan`、`apply_plan` 和 `export_image` 复核通过四个 sRGB 文件。Apple RAW 和 HEIC 方向属于 iOS 平台入口。 / All eight device exports matched the current CLI by SHA-256, and the MCP exports matched all four sRGB references. Apple RAW and HEIC orientation were checked through the iOS entry points.

**界面抽测 / Interactive checks.** XCUITest 在启用自动化模式时超时，9 项计划用例均未开始。随后通过 Device Hub 操作同一台 iPhone，确认「全部工具」展开后照片完整可见，曝光一步为 +0.05 EV，应用、撤销和重做分别生成版本 1、2、3。版本 3 可生成 JPEG，重开项目仍显示完整历史。「试试黑白」切到「原片」时，预览与玻璃背景一同恢复彩色。触觉手感与实体相机传输留待实测。 / XCUITest timed out while enabling automation mode before the nine cases ran. The Device Hub walkthrough verified the fitted preview with the toolbox open, a +0.05 EV exposure step, history through revision 3 after undo and redo, JPEG generation, project reopening, and Liquid Glass following the black-and-white preview and Original. Haptic feel and transfers from a physical camera remain unverified.

本轮只更新验收记录。真机结果、界面运行器日志和编辑历史截图保存在本机 `target/ios-verification/physical-ios27.tdFAF1/`。导出参考值由 `python3 scripts/prepare_ios_export_parity.py --out <path>` 生成。 / The only repository edit for this run is this verification entry. Local evidence includes `native.xcresult`, `ui.log`, `mcp-parity.log`, and `iphone12-history.png`.

## 2026-12-12 · 主屏幕图标 / Home Screen icon

- **模拟器 / Simulator**　使用同一张 2048 × 2048 水墨相机 JPEG，更新 `AppIcon.appiconset` 中的图像与 `Contents.json`，输入为 1024 × 1024 sRGB 不透明 PNG。Xcode 27.2 构建并启动 iPhone 17 模拟器上的弄影，iOS 27.2 主屏显示完整相机、红色快门与系统圆角。本轮未测真机。/ Xcode compiled the opaque PNG as the primary AppIcon. Verified launch and the icon on the iOS 27.2 simulator Home Screen. No physical device was tested for this change.
- **支持站点 / Support site**　更新 `Apps/iOS/Release/site/favicon.png`，以 `build.py --draft` 构建本地草稿并运行 `smoke.py`。64 × 64 PNG 与草稿内文件一致，访问返回 HTTP 200。/ The local draft served the matching favicon. No site was deployed.

## 2026-12-12 · 选片、风格导入与本机学习 / Capture details, look imports and offline learning

**模拟器 / Simulator.** iPhone 17，iOS 27.2，Xcode 27.2，macOS 26.7.3 arm64。使用 `Apps/iOS/project.yml` 生成工程，以 `LumaSway` 的 Debug 配置、`CODE_SIGN_IDENTITY=-` 和 `-parallel-testing-enabled NO` 运行选定的 XCTest。两次运行合计覆盖 15 个不同的集成或性能用例和 5 个界面用例，全部通过。本机 Homebrew Rust 工具链用临时 Cargo 包装脚本从源码构建模拟器标准库。 / Generated the project from the iOS spec and ran selected tests with simulator signing and serial execution. Across two runs, 15 distinct hosted and performance tests and five UI tests passed. A temporary Cargo wrapper built the simulator standard library from source for the local Homebrew Rust toolchain.

| 输入 / Input | 核对结果 / Verified result |
| --- | --- |
| Sony α7C II ARW 4608 × 3072、Nikon Z f NEF 6048 × 4032、Fujifilm X-T5 RAF 7728 × 5152、iPhone 12 Pro ProRAW 3024 × 4032 | 四张固定样片均经 `apple-raw` 解码为 `linearRaw`，读到测光值 5，重开后尺寸和原片字节一致。前三张分别从 Sony Focus Location、Nikon AF Info 2、Fujifilm Focus Pixel 取得对焦位置。ProRAW 只有主体区域，不绘制对焦框。 / All four pinned samples retained their dimensions and original bytes after reopening. All reported metering mode 5. Three supplied vendor AF positions. The ProRAW subject area was kept separate from AF. |
| 内置 JPEG、合成 XMP、CSP、PNG、65³ CUBE / Bundled JPEG and generated assets | 全局参数与跳过项、85% LUT 初始强度、黑色保护和反相、撤销重做、v2 项目复制恢复、异常资产校验、对比缓存和焦点投影通过。 / Converted and skipped settings, initial LUT strength, mask inversion, undo and redo, v2 package restoration, integrity checks, cached comparisons and AF projection passed. |
| 48 款风格、10 个分类 / 48 looks across 10 categories | 每个配方均有资料来源。预览产生的调整均有对应手动工具。界面测试切换夜景和胶片，查看配方并调整强度。 / Each recipe had a source and all resulting changes mapped to manual controls. UI checks covered category switching and recipe inspection at preview strength. |
| 演示图两次 PNG 渲染、合成 HEIC / Two PNG renders of the sample and synthetic HEIC | 用同一张照片和 +0.65 EV 渲染版本拟合出提亮方案，应用后存为风格。另查方向、缩放、私密字段剔除和临时文件清理。 / The fitted proposal brightened the photo and could be saved after applying. Orientation, scaling, private metadata removal and temporary file cleanup passed. |
| 中文教程和英文界面示例 / Chinese tutorial and English UI example | 取消勾选高光、强度 50% 时，保存并跨照片应用后为曝光 +0.15 EV、阴影 +9、自然饱和度 +5。曝光可继续手调至 +0.25 EV。界面通过未改强度的教程验证 +0.30 EV 回显。 / Selection and half strength survived saving and reuse. Further manual adjustment worked. The full-strength UI path showed +0.30 EV in the exposure tool. |

**范围 / Scope.** 本轮只验证上述 4 张 RAW 样片，未连接真机和外部模型。图片对采用本机拟合，无法验证任意社交图片的真实编辑步骤。iOS 照片选择、画布叠加和操作入口由原生界面完成，参数与渲染使用共享内核。 / This run used four RAW fixtures, a simulator and local analysis. It did not establish the original steps behind arbitrary social images. Native iOS handles selection, overlays and controls. Recipe values and rendering use the shared engine.

## 2026-12-12 · Agent 模型设置提醒 / Agent model setup notice

iPhone 17 模拟器，iOS 27.2，Xcode 27.2。检查入口时只使用本机设置、合成凭据和内置演示图，未调用外部模型、第三方应用配置或 ACP 进程。 / iPhone 17 Simulator, iOS 27.2, Xcode 27.2. Inputs were app settings, synthetic credentials and the bundled sample. No external inference, third-party configuration access or ACP process was used.

- **AppStore**　`testAppStoreBuildOffersOnlyLocalAdvisor` 通过。使用预设的 OpenRouter 配置启动仍显示未接入大模型的离线提示。没有服务商设置、网页登录、查询模型或附图入口。本地方案与文字教程入口可用。 / Passed with a preselected OpenRouter profile. The build showed the offline advisor notice, hid provider setup, browser authorization, discovery and image attachments, and retained local proposals and the tutorial entry.
- **Debug**　5 项集成测试与 3 项界面测试通过。未配置大模型时可进入「本机模型」或「开放 API」，选择器不会显示缺少授权依据的订阅登录与 Coding Plan。中英文检索 GLM 均只提供公开 API。用合成密钥验证存在性检查、端点隔离、删除及发送前授权。首次检查发现旧目录仍返回受限项目，增加 iOS 端过滤后复测通过。 / Five hosted tests and three UI tests passed. The offline notice led to local and API setup. English and Chinese GLM searches showed the public API only. Synthetic credentials exercised presence checks, endpoint isolation, deletion and request consent. An initial check exposed restricted entries from an earlier catalog. The mobile catalog now filters them before selection.
- **可复核记录 / Reproduction**　使用 `xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' -parallel-testing-enabled NO CODE_SIGN_IDENTITY=-`，按配置选择上述用例并追加 `test`。`AppStore` 验证使用 `-configuration AppStore ENABLE_TESTABILITY=YES`。 / Select the cases for each configuration with `-only-testing` and append `test`. The App Store configuration was built for simulator testing only.

<a id="ios-offline-review"></a>

## 2026-12-14 · iPhone 离线选片 / Offline review

**审核状态 / Store status.** 北京时间 16:50 回读 [App Store Connect](https://appstoreconnect.apple.com/apps/6844073233)。iOS 0.1.0 关联构建 4，处理状态 VALID，手动发布，版本为 PREPARE_FOR_SUBMISSION，审核单为空。macOS 0.2.3 的 WAITING_FOR_REVIEW 只适用于 Mac。本轮没有上传或提交。 / The attached iOS build is valid but has no review submission. The pending submission belongs to macOS. No build or metadata was sent to Apple in this pass.

**输入与契约 / Fixtures and contract.** 在 macOS 26.7.3 arm64、Xcode 27.2、iPhone 17 模拟器 iOS 27.2 上验证。按 [Apple 正式发布记录](https://support.apple.com/en-us/100100) 保持 iOS 27.0 起。把 `docs/guides/assets/grading-source.png` 复制为 01.png 和 03.png，`docs/planning/ios-prototype/rainy-street.jpg` 复制为 02.jpg。测试资源按文件夹复制以保留原始 PNG 字节。三端统一用 1700000000 起每张递增一秒的修改时间。 / The simulator, CLI and MCP tests used the same three files with fixed modification times. The test bundle copies the fixture directory to preserve the original PNG bytes.

- **Rust CLI + MCP + iOS FFI** · 目标 2 张均选中 01、02。以 01 为参考图、配色占 25% 时首位为 03，相似度 100%，候选不变。同时要求竖幅和偏暖并排除 03 时仅选中 02。锁定两张、上限一张产生冲突并保留锁定片。 / All three paths agreed on the picks, top reference match, combined filters and lock conflict. The reference ranking left the shortlist unchanged.
- **模拟器 / Simulator** · 中文界面实跑锁定、保存、重启和重新筛选。英文 AppStore 配置从系统「文件」打开本机目录，3 张照片预选 2 张，核对后只创建 01 和 02 的项目。三个来源及两份项目原片的 SHA-256 核对通过。模拟文件暂时丢失后重试只补缺项，复核前后项目清单逐字节相同。 / The Chinese UI restored saved picks across relaunch. The English Files picker flow imported only the two reviewed items after confirmation. Both copies matched the untouched sources. Hosted tests checked retry and manifest preservation.
- **入口差异 / Platform scope** · 系统文件授权与本机候选清单由 iOS 管理。CLI 用 `ingest scan --no-recursive --no-pair-raw-jpeg --find-duplicates`、`ingest review`，MCP 用 `ingest_scan_and_group`、`ingest_review_catalog`。本轮只测模拟器本地文件提供方，未测真机、远程文件提供方和大型拍摄集性能。 / System file grants and saved shortlist IDs stay on iPhone. Only local simulator storage was exercised. Physical devices, cloud providers and large shoots remain unmeasured.

```sh
xcodegen generate --spec Apps/iOS/project.yml
xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' -parallel-testing-enabled NO \
  -only-testing:LumaSwayTests/ReviewTests -only-testing:LumaSwayUITests/ReviewUITests
cargo test --locked -p lumasway-cli --test e2e_cli_and_mcp model_free_copies_and_cached_review_match_over_stdio
python3 scripts/verify_repo.py
```

本机 Homebrew Rust 1.100.1 缺预编译 iOS 标准库，沿用已有 `LUMASWAY_RUST_BIN=$PWD/target/ios-look-tools` 通过 Cargo 的 `-Zbuild-std=std,panic_abort` 构建。AppStore 模拟器加 `-configuration AppStore ENABLE_TESTABILITY=YES`。 / The local Rust wrapper built the missing standard library from source. With a toolchain providing the iOS targets, the extra wrapper is unnecessary.

[项目库 / Library](../../Apps/iOS/Sources/LumaSwayApp.swift) · [扫描与导入 / Scan and import](../../Apps/iOS/Sources/ShootLibrary.swift) · [候选 / Shortlist](../../Apps/iOS/Sources/MobileReview.swift) · [复核 / Inspection](../../Apps/iOS/Sources/ReviewDetails.swift) · [共享术语 / Shared labels](../../Apps/Apple/Shared/Models/ShootReport.swift) · [Mac](../../Apps/Mac/Sources/LumaSwayCore/Views/ShootReviewSheet.swift) · [测试资源 / Fixtures](../../Apps/iOS/project.yml) · [跨端测试 / Parity](../../Apps/iOS/Tests/ReviewTests.swift) · [UI](../../Apps/iOS/UITests/ReviewUITests.swift) · [中文](../../Apps/iOS/README.zh-CN.md#ios-offline-review) · [English](../../Apps/iOS/README.md#ios-offline-review) · [检索 / Search](../guides/series-review.md)

**结果 / Results.** Debug 模拟器 38 项原生测试与 3 项界面测试通过，另有 10 项因缺少 RAW 样片、历史项目或服务替身而跳过。AppStore 模拟器另跑 2 项选片原生测试、1 项中文选片界面测试与 1 项仅本地顾问回归，全部通过。通用 iOS 设备的 AppStore 配置以 `CODE_SIGNING_ALLOWED=NO` 构建成功，产物为 arm64，最低系统 27.0。无真机运行或签名发行验证。 / Debug passed 41 checks and skipped 10 fixture-dependent cases. The four AppStore simulator checks passed. The unsigned arm64 device build succeeded. Logs are under `target/ios-verification/review-*.log` on the verification machine.

**Mac 更新 / Local Mac update.** 从仓库根目录运行 `./scripts/build_macos_app.sh`。正常退出旧版后完整替换 `/Applications/LumaSway.app`，版本 0.3.2。`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`open /Applications/LumaSway.app` 后确认安装位置的进程运行。 / Rebuilt and replaced the full application bundle. Verified its signature, executable bytes and running process after launch.

## 2026-12-14 · 项目库修图入口 / Library editing actions

[项目库 / Library](../../Apps/iOS/Sources/LumaSwayApp.swift) · [入口回归 / UI test](../../Apps/iOS/UITests/EditorUITests.swift) · [中文](../../Apps/iOS/README.zh-CN.md) / [English](../../Apps/iOS/README.md)

**真机 / Physical device.** macOS 26.7.3、Xcode 27.2、iPhone 12、iOS 27.2.1。开发签名 AppStore 配置 0.1.0 (4)。用 `xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -configuration AppStore -destination generic/platform=iOS` 配合本机团队及 Rust 工具链构建。通过 `xcrun devicectl device install app` 更新，启动后用 `device capture screenshot` 核对既有「雨后街角」项目仍在，卡片下「修图」和底部「开始修图」文字完整，项目菜单独立。此前真机 XCTest UI 自动化等待手机端密码确认超时，本轮真机仅检查安装、启动及界面。iOS 的入口沿用原有导入和打开项目流程，CLI、MCP 与配方不变。

The development-signed AppStore build retained the sample project on the iPhone 12. The launch screenshot showed a labeled Edit action beneath the project, its separate menu and the Edit photo picker button. On-device UI automation required passcode approval. Physical verification covered installation, launch and visual inspection. The change reuses the existing import and reopen paths without changes to recipes, CLI or MCP.

**模拟器 / Simulator.** iPhone 17、iOS 27.2，在 AppStore 配置下用 `xcodebuild test -scheme LumaSway -configuration AppStore ENABLE_TESTABILITY=YES -parallel-testing-enabled NO` 运行以下四项，全部通过。新增用例点击最近项目底部的修图按钮区域，并验证曝光滑块出现。 / All four UI tests passed. The new regression taps the visible Edit action below the thumbnail and verifies the exposure slider.

- `EditorUITests/testEditEntryOpensToolsFromSampleAndRecentProject`
- `EditorUITests/testLibraryAndExposureFineSteps`
- `EditorUITests/testManualComparisonHistoryExportAndResume`
- `ReviewUITests/testLockAndSaveShortlist`

**Mac 更新 / Mac refresh.** `./scripts/build_macos_app.sh` 构建 0.3.2，正常退出旧版并完整替换安装包。`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`open /Applications/LumaSway.app` 后确认进程正在运行。 / Rebuilt and replaced the local Mac application, verified its signature and confirmed launch.

## 2026-12-14 · 单张修图与批量导入 / Single-photo editing and batch import

本节取代上一节的按钮名称和位置。首页的「导入照片」使用系统单选，点照片后直接编辑。「批量导入」始终留在项目库，「文件」沿用按数量处理的逻辑。已有项目从「继续编辑」重开，导出移至编辑器右上角。仅调整 iOS 导航与系统选择器，复用现有项目、配方和导出实现，CLI 与 MCP 无新参数。

This supersedes the preceding button layout. Open photo uses single selection. Batch import stays in the library regardless of count. Files still routes by selection count. Continue editing reopens saved projects, and Export is at the top right of the editor. These iOS controls reuse the existing project, recipe and export paths without changing CLI or MCP.

[首页 / Library](../../Apps/iOS/Sources/LumaSwayApp.swift) · [编辑器 / Editor](../../Apps/iOS/Sources/EditorView.swift) · [玻璃样式 / Glass styling](../../Apps/iOS/Sources/PhotoGlass.swift) · [测试 / Tests](../../Apps/iOS/UITests/EditorUITests.swift) · [使用说明](../../Apps/iOS/README.zh-CN.md) / [Guide](../../Apps/iOS/README.md) · [交互设计](ios-app-design.zh-CN.md) / [Interaction design](ios-app-design.md)

**输入及环境 / Inputs and environment.** macOS 26.7.3、Xcode 27.2、AppStore 0.1.0 (4)。测试使用随附的 rainy-street.jpg。把文件副本的日期设为 2027-03-21 以匹配现有测试定位条件，再用 `xcrun simctl addmedia` 加入 iPhone 17 模拟器。以 `TEST_RUNNER_IOS_QA_PHOTOS_SOURCE_TYPE=JPEG` 运行 `xcodebuild test -scheme LumaSway -configuration AppStore ENABLE_TESTABILITY=YES -parallel-testing-enabled NO`，通过 `-only-testing` 选择以下用例。 / The Photos fixture was a dated copy of the bundled sample in the simulator. The single-photo test proceeds without tapping Add. The batch test confirms one selected photo stays in the library and can be reopened.

- `EditorUITests/testSystemPhotosPickerImportsTheSelectedCameraPhoto`
- `EditorUITests/testBatchPickerKeepsSelectionInLibrary`
- `EditorUITests/testEditEntryOpensToolsFromSampleAndRecentProject`
- `EditorUITests/testCameraImportLivesInSecondaryLibraryMenu`
- `EditorUITests/testLibraryAndExposureFineSteps`
- `EditorUITests/testManualComparisonHistoryExportAndResume`
- `ReviewUITests/testLockAndSaveShortlist`

**验证结果 / Results.** iOS 27.2 的 iPhone 17 模拟器 7 项全通过。完成照片选择器标签并发告警清理后，在全新 iPhone 12 模拟器重跑第三项，通过空图库试用样片、返回首页、继续编辑至曝光滑块的路径。 / All seven tests passed on the iPhone 17 simulator. After cleaning up the picker label captures, the third test passed again on a fresh iPhone 12 simulator, from an empty library through sample editing and reopening the exposure slider.

**真机 / Device.** iPhone 12、iOS 27.2.1，开发签名构建通过，使用 `xcrun devicectl device install app` 和 `device process launch` 更新并启动。截图复核首页单张主入口、批量导入、文件、试用样片、更多、选片及已有项目。真机未自动操作相册，界面点击验证限模拟器。 / The signed build launched on the physical phone. Screenshots confirmed the new home actions and existing projects. Picker interactions ran only on simulators.

**Mac / macOS.** `./scripts/build_macos_app.sh` 构建 0.3.2，正常退出后完整替换应用包，`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 通过。 / Rebuilt and installed the Mac app, verified its signature and confirmed launch.

## 2026-12-18 · AI 参考图修图 / Match with AI

iOS 27.2 arm64 模拟器，Xcode 27.3，Debug，最低 27.0。使用 `LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools"` 与 `scripts/test_ios_provider_stub.py` 的本机回环地址，运行 `xcodebuild test` 选择 EditorTests 下的 `testReferenceApproval`、`testRemoteAgentRequiresApprovalForExactRequest` 和 `testLocalProviderSummaryAndExplicitMediaWhenStubIsStaged`，3 项通过。核对更换参考图撤销授权、临时 PNG 清理、摘要和 1/2/3 张 JPEG、候选版本与提交。未跑真机和线上模型。 / Three hosted tests passed with the loopback substitute. [Evidence and limitations](../research/reference-agent.md)

**方向建议 / Direction guidance.** 上述 3 项使用本机回环服务复测通过。追加只含调低高光建议的回复，保留此前待应用方案及其强度调整能力。 / Advice-only replies leave the previous proposal and its strength control available. Verified on iOS 27.2 Simulator with synthetic provider responses.

**修光影，留真景 / Photo editing only · 2026-12-18.** 复跑上述 iOS 27.2 模拟器 3 项测试，通过。`testReferenceApproval` 用 rainy-street.jpg 和已获预览权限的回环配置验证「生成一张猫的照片」在授权页之前被拒绝，无重试按钮、无候选。改写为参考图调色后可以正常准备请求。共用 Rust 检查与 Swift 提示，入口位于 EditorModel、ProviderConfiguration 和 ChatPanel。 / All three simulator cases passed. The editing restriction appeared before consent and did not block the next valid request. No live provider or physical device was used.

## 2026-12-18 · iPhone 参考图入口 / Match a reference

- **范围 / Scope**　`ChatPanel.swift`、`LearnLookSheet.swift`、`EditorModel.swift`、`EditorTests.swift`、`EditorUITests.swift` 和双语 iOS README、服务商指南。本机对色复用 Rust match 与 learn，单图 full、强度 1、保护肤色。展示的升降方向来自内核预览与当前值的差异。视觉模型仍需服务可用、模型支持图片输入、预览授权及逐次确认。 / Local fitting is the default. The vision option requires an available service, an image-capable model and explicit preview and send consent.
- **模拟器 / Simulator**　Xcode 27.3、iPhone 17e、iOS 27.2，部署目标 27.0。`xcodebuild test -scheme LumaSway -parallel-testing-enabled NO` 配合上述回环服务。5 项 EditorTests 复跑通过，含单图、双图、教程、授权、参数建议和原片校验。EditorUITests 的 `testReferenceEntryWithoutAProvider`、`testPhotoPermissionIsOptInAndAttachmentStillNeedsConsent` 通过。中英文入口、单图切换双图、本机默认、切换视觉模型、取消以及生图请求不出现授权页。 / Five hosted tests and two UI cases passed across runs. No live model call.
- **同源对照 / Parity**　《雨后街角》长边 960 PNG 与曝光 +0.65 EV 版本。`lumasway match --project … --reference after.png --mode full --protect-skin --json` 的对比度 +18、高光 +16、阴影 +16，不依赖还原曝光。iPhone 的参数列表与 Rust 直接对色结果相等，箭头逐项核对实际差值。`lumasway preset learn --project … --before before.png --after after.png --json` 估得曝光 +0.60 EV。双图候选预览后提交，原片字节不变。 / Single-image matching and paired fitting use distinct objectives.
- **设备 / Hardware**　iPhone 12、iOS 27.2.1。AppStoreBYOK 开发签名测试包通过构建和签名验证。旧 QA 包安装 45、95 秒均超时，独立的 `com.lumasway.referenceqa` 安装 50 秒超时，未确认新版本在真机运行。未替换正式版、未提交商店。Mac 重新构建、整包安装、签名验证和启动通过。 / Signed development builds succeeded. Device installation timed out. No production update or submission.

## 2026-12-18 · Agent 套餐 / Agent plans

- Xcode 27.3，iOS 27 部署目标。涉及 ProviderConfiguration、AgentSecurity、EditorSheets、共享服务商目录和桥接模型、EditorTests 和 EditorUITests。AppStoreBYOK 当前源码 17 个开放平台配置加 10 个套餐，地区与账号门槛保留。/ The source has 27 reviewed profiles. Storefront and account gates are unchanged. The previously submitted binary is unchanged.
- **模拟器 / Simulator** · iPhone 17，iOS 27.2。使用 `xcodebuild test -scheme LumaSway -configuration AppStoreBYOK ENABLE_TESTABILITY=YES` 选跑 5 项单元测试、3 项界面测试，再用 `test-without-building` 选跑 5 项，共 13 项通过。内置样片与模拟输入覆盖修前修后、参考入口、默认模型与目的地址授权、密钥隔离、拒绝粘贴凭据和逐次批准。中文图库设置搜索 MiniMax M Plan 显示中国区和国际区，选中中国区后显示固定端点和 MiniMax-M4，无模型探测。/ Thirteen tests passed. Fixtures covered before/after edits, request approval, key isolation and storefront eligibility. Screenshots show the Chinese simulator search and settings, without an API key.
- **真机 / Device** · iPhone 12，iOS 27.2.1。开发签名的 AppStoreBYOK 测试包 `com.lumasway.referenceqa` 通过签名校验和 `xcrun devicectl device install app`、`device process launch`、`device info apps`，保留主应用。未在真机上验证商店地区、有效订阅、模型权限、图片传输或计费。/ The separate QA build installed and launched. No live provider requests or device-side account and billing checks.
- **共享验收 / Shared checks** · `python3 scripts/verify_provider_catalog.py` 和 `python3 scripts/verify_repo.py` 验证 42 个配置及 15 条提示。套餐限原生前台交互，CLI 可列举，MCP 不代发。[调研及边界](../research/agent-plans.zh-CN.md) / [Scope and sources](../research/agent-plans.md).

## 2026-12-18 · 输入、授权和方案步骤 / Composition, sharing and edit steps

- Xcode 27.3，iOS 27 部署目标。涉及 `ChatPanel`、`EditorView`、`LearnLookSheet`、`AgentPrivacyView`、`AgentSecurity`、`EditorModel`、`EditorSheets`、共享 `EditorModels`、隐私政策、使用指南及测试。/ Changes cover the composer, approval scope, reference choices, comparison controls, local step records and bilingual guidance.
- **单元测试 / Unit tests** · `xcodebuild test` 选跑 `EditorTests` 的 `testAgentSendPermissionIsScopedAndRevocable`、`testRemoteAgentRequiresApprovalForExactRequest`、`testAgentCardsFollowUndoRedoAndReopeningTheProject`，均通过。使用隔离的偏好域、内置 JPEG、合成配置和提案。验证首次授权、相同配置复用、不同服务商、端点、模型、预览范围和一次性凭据不复用，以及重置、请求一致性、历史与重开。/ Three tests passed. The grant stores a digest of the connection and sharing scope. The project record stores control IDs and display values without restoring a prompt or applying an edit.
- **模拟器 / Simulator** · iOS 27.2，iPhone 17 与 iPhone 13 mini。使用 `EditorUITests`、内置 rainy-street.jpg、文字教程与一次性密钥输入页。两种屏幕均验证展开输入时画布和模式栏隐藏，完成保留草稿、显式附图、首次确认页、取消和拒绝生图，以及单张成片和修前修后。首次运行曾未展示确认页，改用请求对象驱动弹窗并扩大按钮响应区域后两机复测通过。iPhone 17 另验对比、手调、历史、导出、应用后查看具体步骤和从预览进入手调。/ UI checks passed on both simulated sizes. The first-run consent sheet is now bound to the pending request. The iPhone 17 checks also cover Chinese and English editing flows. No paid API or live account was used.
- **真机 / Device** · iPhone 12，iOS 27.2.1。AppStoreBYOK 独立测试包 `com.lumasway.referenceqa` 签名校验、安装、启动、查询成功。真机未验证真实账号连续请求或生物识别。/ Verified installation and launch only. Saved-key authentication continues to follow the user's Keychain protection settings.
- **边界 / Scope** · 本轮未改 Rust 操作、配方或渲染顺序。UI 首次授权只针对已保存的 iOS 连接，命令行与 MCP 不读取该授权。临时密钥按次输入，预览与参考图按次附加。/ This UI permission does not affect CLI or MCP media access. Proposal records are local to this device.

## 2026-12-18 · Agent 场景示例 / Scene-based examples

- `ChatPanel` 使用 Mac 直装版共用的 `AppStrings.editExamples`。按钮显示场景名，点选填入可编辑的修图请求。中英文提示与[Mac 验收中的资料](macos-ui-verification.md)对应。同步更新 `EditorUITests` 和 iOS 中英文 README。/ Six localized examples use existing adjustments. No recipe, rendering, CLI or MCP changes.
- Xcode 27.3，iPhone 17 模拟器，iOS 27.2，内置 `rainy-street.jpg`，清空测试配置。首次检查发现第三排超出可见区域。把服务商列表留在接入页，增大未连接时的示例区域。第二次截图仍见局部裁切，增加竖屏示例区最小高度并逐项断言按钮下边缘不超过接入按钮上边缘。复测核对截图、六个标题、位置和可点击性，选择蓝调夜景进入配置，无发送按钮。/ Screenshot review caught partial clipping even when hit testing passed. The revised layout passed all six label, bounds and hit-target checks. Selecting Blue hour opens setup without sending.
- iPhone 12，iOS 27.2.1，AppStoreBYOK 独立测试包 `com.lumasway.referenceqa`。通过签名校验、安装、启动及已安装应用查询。/ Device checks covered install and launch. No live provider request or assessment of model output.

## 2026-12-18 · 等待超时与模型输出 / Timeouts and live response text

- 修改 iOS 的 `AgentSecurity`、`EditorModel`、`ChatPanel`、`ProviderConfiguration`、单元和界面测试，更新 Rust AI 传输层、FFI、共享 Swift 桥接、`scripts/test_ios_provider_stub.py`、iOS 说明和服务商指南。/ The native mobile option separates response streaming from the request deadline. CLI, MCP and Mac use the original defaults. No edits to the recipe or image engine.
- **替身响应 / Local fixture** · Xcode 27.3，iPhone 17 模拟器 iOS 27.2，内置 rainy-street.jpg。启动 `python3 scripts/test_ios_provider_stub.py`，将输出的回环地址分别写入模拟器应用 Documents 下 `LumaSway QA/provider-url` 和 `LumaSway QA/deadline-url`，后者显式启用耗时测试。通过 `xcodebuild test -only-testing:LumaSwayTests/EditorTests/testAgentExtendedRetryUsesRealDeadlines` 验证：先收到部分中文方案，等待 62 秒完成；首次 60 秒超时并保留草稿，使用新请求 ID 同意附图重试，第二次超过 60 秒仍可收到方案，下一请求恢复默认时限且不自动附图。/ Real 60 and 120 second deadlines against a loopback SSE server, 122.8 seconds in total. The private reasoning sentinel stayed out of the progress line. The incomplete output disappeared on timeout and completion.
- `cargo test -p lumasway-ai -p lumasway-ffi` 共 79 项通过。iOS 两组共 13 个单元测试验证计时、超时与连接拒绝的区别、流式片段、408 与 504、限流、取消、修改输入、切换模型、停止后的迟到响应、一次性凭据及参考图授权。/ The two simulator unit-test groups passed, including consent and stale request checks. The test substitute used synthetic credentials only.
- **界面 / UI** · `testAgentTimeoutAndLiveOutput` 使用 Debug 模拟器专用输出和超时替身，验证灰色输出行、超时清空、取消保留草稿、确认延长、重新输入临时密钥、第二次超时只显示说明。首次运行遇到系统弹窗同名辅助功能节点，改用标识符和首个匹配项后复测通过。`testOneTimeCredentialConsentWithoutSending` 也通过。/ Both UI tests passed. Screenshots show a simulator fixture. The live line disables selection and hit testing. A provider returning only final JSON cannot supply partial text.
- **安装 / Installation** · AppStoreBYOK 独立包 `com.lumasway.referenceqa` 开发签名，iPhone 12（iOS 27.2.1）已通过签名、整包安装、启动和已安装应用查询。/ The final build was installed and launched on the physical phone. The new retry and progress UI were exercised on the simulator, without additional calls to a paid model.

<a id="iphone-012"></a>

## 2026-12-19 · iPhone 0.1.2 (18) · App Store

- **发布 / Submission** · [中英文商店资料与审核说明](../../Apps/iOS/Release/byok-0.1.2/README.md)。更新 AppStoreBYOK 版本号、双语宣传文本、介绍、更新说明及支持站。Xcode 27.3 通过 xcodebuild archive 与 -exportArchive。运行 Apps/iOS/Release/verify-ipa.py，确认 iOS 27.0 起、仅 iPhone、分发签名及描述文件，包内两份政策与源文本一致。IPA SHA-256 `88a75f8e088c6c99eddc52d1ca21e05be5be1b957650783611d11419fb482c51`。
- **Apple** · Build 18 processed as VALID. The two listing localizations and review notes matched the uploaded copy. All four public support and privacy pages returned the 0.1.2 content. The asc validate report contained 0 errors, 0 warnings and 3 informational items about SDK reporting, iPad screenshots and privacy publication status. The IPA targets iPhone with the iOS 27.3 SDK. The app privacy publication status could not be read through the API. Submitted December 18 at 16:19 UTC. Initial state WAITING_FOR_REVIEW, automatic release after approval. No changes to territory availability or the Mac listing.
- **真机 / Live provider** · 独立开发签名测试包，iPhone 12、iOS 27.2.1、MiniMax 中国站 M Plan、MiniMax-M4、[逆光人像](https://unsplash.com/photos/young-woman-with-short-brown-hair-backlit-by-sun-Phz4l-BWJnY)。通过 XCUITest 发送同一预览和「提亮脸上的阴影，保持肤色自然，保留发丝边缘的亮光。」首轮 60.54 秒超时。选择延长至 120 秒并重试，40.84 秒收到文字，41.04 秒看到灰色输出行，共更新 14 次，主要为 JSON。44.58 秒完成预览。12 个操作中 7 项数值改变，局部曝光 +0.30 EV。首次联网授权之前的连接错误未计入。临时测试包已移除。
- **Scope** · The retry returned before 60 seconds. Only the earlier local fixture demonstrated an over-60-second response. No production storefront or App Store installation was exercised by the live test.
- **模拟器 / Simulator** · Xcode 27.3, iPhone 17, iOS 27.2. The unsigned run encountered Keychain entitlement errors. The signed AppStoreBYOK run passed 74 unit tests and skipped 42 conditional tests. Both UI tests for China mainland storefront restrictions and reference entry passed. The Ollama reference approval fixture requires a profile unavailable in the store configuration. It passed under Debug, along with the timeout and live output UI fixture. No credentials, user photos, local provisioning assets or test attachments are included in the release notes.
