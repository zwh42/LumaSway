# 多端分层验收 · Platform verification

2026-12-21 · macOS 26.7.3 arm64 · Xcode 27.3 · Rust 1.100.1 · Python 3.14.6

[项目约束](../../AGENTS.md) · [中文架构](../architecture/architecture.zh-CN.md) · [Architecture](../architecture/architecture.md) · [CI](../../.github/workflows/ci.yml)

## 2026-12-28 · 0.8.0 / iPhone 0.1.7

[发布源码](https://github.com/zwh42/LumaSway/commit/3ebfbf7a955cce66e2cdbd9086eb9ab4e559a57d) · [相机工具 / Camera tools](camera-tools-verification.md) · [Mac](mac-store-verification.md) · [iPhone](ios-verification.md)

- [平台 CI](https://github.com/zwh42/LumaSway/actions/runs/52216189641) 的 Android ARM64 与 Windows x64 MSVC 检查通过。Windows 另测应用层。11:32 UTC+8 时，托管 Mac 任务尚在排队。Apple 测试证据来自本机。No Android or Windows app was linked or tested on a device.
- The synchronous `lumasway_session_import_film` entry point was exercised through both Apple bridges. Camera matching and clock alignment reuse the existing match and regroup calls. 本机交叉编译器缺失的结果单独保留。CLI、MCP 与原生入口的校验范围见相机工具验收。

## 2026-12-27 · 0.7.0 / iPhone 0.1.6

[发布源码](https://github.com/zwh42/LumaSway/commit/4236a4b41d87f3bd5500736bfd2d7300d992e445) · [平台 CI](https://github.com/zwh42/LumaSway/actions/runs/52070024172) · [Mac](mac-store-verification.md) · [iPhone](ios-verification.md)

| 范围 / Scope | 结果与边界 / Result and limits |
| --- | --- |
| Rust | macOS 26.7.3 arm64，Rust 1.100.1。工作区 286 项通过，2 项默认忽略的用例单独通过，覆盖 Metal 与 CPU 对照和拍摄元数据。重新核对全部 11 个 [RAW 样片](../../fixtures/raw-corpus.json)的 SHA-256。All 9 local-advisor FFI tests and Clippy with warnings denied passed. |
| CLI · MCP · FFI | `verify_style_review.py` verified preview and replay consistency and original-file preservation. `verify_proposal_review.py` passed 20 offline scenarios and checked crop, curve, LUT and negative exposure. 未调用外部模型评估照片。 |
| Apple | 两端共用图像内核。用 Xcode 27.3 核查本机安装、商店签名、样片及暮蓝图标。Dock、主屏幕图标、画布手势、选片面板与商店截图由系统界面提供。The CLI and MCP use the shared recipe and export paths. They do not present native UI or distribute app icons. |
| Android | The hosted Linux job passed the locked workspace check with the Android NDK for `aarch64-linux-android`. 本机也完成了应用、FFI 和 CLI 的交叉检查。未制作安卓安装包。 |
| Windows | The hosted Windows job passed the locked workspace check for `x86_64-pc-windows-msvc` and ran `cargo test --locked -p lumasway-app`. 本机另检查了 Windows GNU 目标。未制作 Windows 安装包。 |

本轮本机 Cargo 需要匹配的 llhttp 9.4 动态库，临时包装脚本限定在构建进程内。未修改系统库。The iOS and local cross-target builds used the installed Rust sources to build the standard library. Android and Windows still need native hosts, linking, installation and device verification.

[平台 CI](https://github.com/zwh42/LumaSway/actions/runs/52070024172) 三个任务全部通过。Mac 任务使用 Xcode 27.2，覆盖工作区测试、iOS 模拟器内核、本机顾问 FFI、SwiftUI 构建、风格报告一致性和 Swift 测试。[正式发行任务](https://github.com/zwh42/LumaSway/actions/runs/52071526491)从同一提交构建并发布 [v0.7.0](https://github.com/zwh42/LumaSway/releases/tag/v0.7.0)。The standalone CLI was downloaded again and checked against the published SHA-256. Its MCP server listed 36 tools. Both offline verification scripts passed with the downloaded CLI and the locally built FFI. The supplied JPEG, eight synthetic reference ramps and 20 offline cases were used. No service credentials were required.

## 2026-12-26 · 工作台回归 / Studio regression

本轮增加只读的 `lumasway_ingest_embedded_jpeg_range`。原生布局与缩略图、C 导出名检查、Android 和 Windows 目标检查、Apple 端运行结果分开记录在[工作台验收](studio-workspace-verification.md)。[现有 CI](../../.github/workflows/ci.yml)通过 `verify_repo.py` 核对声明和实现，并在工作区及仅本机配置下运行测试。The new ABI uses existing crates and CI jobs. The optional camera corpus is local. No deployed CI result is claimed.

## 2026-12-21 · 修改范围 / What changed

- [Rust 应用层](../../crates/lumasway-app) 提供编辑会话、缓存、检查版本后预览和项目分析。[CLI/MCP](../../crates/lumasway-cli/src/compare.rs) 和 [C 适配](../../crates/lumasway-ffi/src) 共用预览与分析。存储层保留独立的写入校验。The safe application crate can run without a provider dependency. The adapters still call individual store, imaging and AI operations directly.
- [Apple 共用代码](../../Apps/Apple/Shared) 由 [SwiftPM](../../Apps/Mac/Package.swift)、[iOS](../../Apps/iOS/project.yml) 和 [Mac 商店](../../distribution/mac-app-store/project.yml) 共用。Mac 目标通过目录链接引入。公共代码在各自目标内编译，尚非独立 Swift 包。The Apple targets share source files, including the linear frame renderer and Keychain adapter. Each retains its own lifecycle, entitlements and system permission checks.
- [平台来源](../../crates/lumasway-imaging/src/platform_frame.rs) 保留 Apple 标识，其他目标使用各自的来源名称。缺少解码器时拒绝静默替换。The C header, project versions and recipe format remain compatible. New hosts still need to supply native decoding and verify that each saved decoder identity maps to the same implementation.

## 复核方式 · Reproduction

Run from the repository root. The Apple checks require a working Xcode installation, XcodeGen, the simulator and the corresponding Rust targets. The extra imaging tests use local CC0 files matching [the RAW manifest](../../fixtures/raw-corpus.json) and a physical Metal adapter.

```sh
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
python3 -m unittest discover -s scripts -p 'test_verify_architecture.py'
cargo clippy --locked --workspace --all-targets -- -D warnings
cargo test --locked --workspace
cargo test --locked -p lumasway-ffi --features local-advisor-only
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked -p lumasway-imaging -- --ignored
./scripts/build_macos_app.sh
swift test --package-path Apps/Mac --no-parallel
python3 scripts/verify_proposal_review.py
xcodegen generate --spec Apps/iOS/project.yml
xcodegen generate --spec distribution/mac-app-store/project.yml
```

| 证据 · Evidence | 结果 · Result |
| --- | --- |
| [分层检查](../../scripts/verify_architecture.py) / Static checks | 8 个 crate，C 头声明与 Rust 导出名称一致。3 个[反例测试](../../scripts/test_verify_architecture.py)覆盖越层依赖、跨端源码引用、视图直连 FFI 与符号缺失。Each Apple project includes the common sources once. |
| Rust / macOS | 279 passed, 2 ignored by default. Both optional cases passed separately, including Metal versus CPU and capture metadata with 11 SHA-256 verified RAW files. These checks do not certify full sensor decoding for every camera. Clippy passed. Local-advisor-only FFI passed 8 tests. |
| C ABI | 78 个函数名与 macOS Release 静态库 `nm -gU` 结果一致。LLVM Clang 在 Apple 两端、Windows MSVC x64 和 Android ARM64 上以 C 与 C++ 模式通过 `-ffreestanding -fsyntax-only`。This checks header syntax and exported names. Target-specific calling conventions and linked consumers require runtime tests. |
| iOS 模拟器 / Simulator | iPhone 18 Pro, iOS 27.2, deployment 27.0. 11 selected EditorTests passed. Inputs included the orientation HEIC, portable project, LUT, mask, proposal strength and stale revision cases. OpenRouter used a local endpoint-policy assertion only. No physical-device or live account claim. |
| Android ARM64 / Windows x64 | `cargo check` for `lumasway-app`, `lumasway-ffi` and `lumasway-cli` passed for `aarch64-linux-android` and `x86_64-pc-windows-gnu`. `x86_64-pc-windows-msvc` passed for `lumasway-app`. The full MSVC check on this Mac lacked Windows SDK headers for ring. CI uses a Windows runner for MSVC and an Android NDK compiler on Linux. No Android or Windows linking, UI or device verification. |

本机 Homebrew Rust 仅预装 Mac 目标。iOS 模拟器与交叉检查使用本机 Rust 源码构建标准库。交叉检查用 LLVM Clang、llvm-ar 和 llvm-dlltool，针对 ring 设置 `-nostdlibinc -DRING_CORE_NOSTDLIBINC=1`。完整 SDK 环境应使用 [CI 配置](../../.github/workflows/ci.yml)。本次没有远程触发 CI。

For the simulator run, generate the Xcode project, then run the following from Bash. The local build used `LUMASWAY_RUST_BIN` with the existing Cargo wrapper for `-Zbuild-std=std,panic_abort`. A toolchain with the installed simulator target can use Cargo directly.

```bash
cases=()
for test in MeasuredProposalApprovalIsBoundToEffectiveEdits PortableProjectCopyRestoresOriginalHistoryAndLUT \
    ProposalButtonsStayEnabledAndUseLatestStrength Nonuniform3DLMatchesCLIExport ImportedPresetMaskAndCSPRoundTrip \
    PortableProjectHistogramAndStaleProposal SystemHEICOrientationAndReopen OpenRouterBrowserAuthorizationUsesOnlyTheCatalogEndpoint \
    CancelledImportLeavesLibraryReadyToRetry NewLookTools MomentaryOriginalRestoresManualPreviewAndHistogram
do
    cases+=("-only-testing:LumaSwayTests/EditorTests/test$test")
done
xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
    -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
    -parallel-testing-enabled NO "${cases[@]}"
```

## 后续平台接入 · Remaining host work

- Android 需 JNI 或同等绑定、系统文件授权、凭据保管和包内库加载。Windows 需 C/C++ 或托管绑定、路径与文件锁回归、安装和签名验证。Both require native access to files and credentials, a linked ABI smoke test and shared photo/recipe comparisons on the target.
- 平台专用 RAW、Vision、Metal、钥匙串和相册仅在可用时启用。通用光栅可走 Rust 解码和 CPU 渲染。原始解码器不可用的项目请在原平台导出。Platform-only UI and hardware integrations need separate acceptance. Preserve the original when the saved decoder is unavailable.

## Apple 与自动化入口对照 · Apple and automation parity

- macOS SwiftPM 运行 XCTest 9 项（跳过 1 项）和 Swift Testing 174 项（跳过 5 项），零失败。指定样片目录后单独补跑以下三项，全部通过。另用 [本机回环替身](../../scripts/test_ios_provider_stub.py) 补跑 `visionReferencesMatchCLIWithoutApplying` 通过，两张及三张 JPEG 请求均不含 EXIF。人像专项输入和手动钥匙串持久化仍跳过。No live provider credentials were used. XcodeGen included each of the 32 shared Swift files once in both the iOS and Mac Store targets. The Store archive was not built.
- Sony α7C II APS-C ARW 单样片。原生会话与 CLI 使用同一项目，曝光 +0.3 EV，导出长边 512 的 sRGB PNG。两端色彩布局一致，输出 SHA-256 均为 `b801c37fbf6f1f196d54329e252aeefef427f8652de5207caa7cd46ecf5c70d4`。另验原片哈希、增益图、撤销、对焦点及配对 JPEG 方向。This establishes single-sample parity with the packaged Apple decoder, not general RAW support.
- [离线回放](../../scripts/verify_proposal_review.py)使用 [雨后街角](ios-prototype/rainy-street.jpg)。CLI、MCP、FFI 的候选读数一致。20 组双语本地替身用例通过，预览保持原版本。加入裁切、曲线、LUT 和负曝光后，CLI 与 FFI 结果仍相同。The checks cover data and revision consistency. They do not rate aesthetics.

```sh
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" swift test --skip-build --package-path Apps/Mac \
  --no-parallel --filter 'rawHelperMatchesNativeProjectAndPixels|gainMapFromAppleDecodedSonyRAW|libraryReviewReadsRealAFAndChecksCompanionOrientation'
```

## 本机安装 · Installed app

从仓库根目录执行 `./scripts/build_macos_app.sh`，正常退出旧应用，完整替换 `/Applications/LumaSway.app`。`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`open /Applications/LumaSway.app` 后确认进程运行。Installed binary matched the build. Bundled CLI reported 0.5.0 and returned schema version 1. This is a local build, with no store submission or notarization.

## 2026-12-28 · Mac 0.9.0 / iPhone 0.1.8

[发行提交](https://github.com/zwh42/LumaSway/commit/83c269fcd44fbbd5f0f7e300ae46d906d33652e3) · [平台任务](https://github.com/zwh42/LumaSway/actions/runs/52222126087) · [快速收藏与 CR3](quick-album-verification.md)

The Android ARM64 and Windows x64 MSVC jobs passed, including the Windows app-layer tests. Hosted Apple silicon CI passed Rust, Clippy, iOS simulator target checks, offline FFI, app packaging, style parity and Swift tests. 安卓和 Windows 的验证限于 CI，未发布这两个平台的应用。Mac 与 iPhone 商店包由本机独立归档。
