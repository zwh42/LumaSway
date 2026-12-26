# 风格对比验收 · Style review verification

2026-12-24 · macOS 26.7.3 arm64 · Xcode 27.3 · Rust 1.100.1 · [中文](../guides/style-review.zh-CN.md) / [English](../guides/style-review.md)

## 范围与来源 · Scope and attribution

- 参考 Wenjun6326 的 [AI Photography Post-Processing](https://github.com/Wenjun6326/ai-photography-post-processing/tree/8b27f6b38f64c4c918e6808970bf3dd367b6d329) 工作流。MIT 根许可与文件标识见[来源清单](../../ThirdParty/UPSTREAM.lock.json)。弄影独立实现，未导入上游代码、预设、样片或提示词。The scene rules and measurements are local heuristics. No claim of blind preference validation or replication of the upstream metrics.
- [影像测量](../../crates/lumasway-imaging/src/style.rs)与[应用层](../../crates/lumasway-app/src/style.rs)共用已有预设和编辑契约。CLI 的 main、compare、mcp、mask_preview 与 [C 头](../../crates/lumasway-ffi/include/lumasway_ffi.h)、Rust FFI、[Swift 桥接](../../Apps/Apple/Shared/Bridge/RustEngineBridge.swift)使用相同入口。Swift models and [comparison sheet](../../Apps/Apple/Shared/Views/StyleReviewSheet.swift) are shared by PresetsGalleryView and LooksPanel. VisionMaskView, TouchEditors and the CLI check automatic coverage before refinement.
- GUI 偏好保存在当前设备。CLI/MCP 将可复用对象交给调用者，无权管理 App 私有存储。Vision 只在 Apple 设备可用。其他平台可载入灰度蒙版并读取对应区域。There is no change to original storage, recipe versions, model services or exports.

## 离线验证 · Offline checks

The Cargo commands used a temporary process-local search directory for the installed llhttp 9.5 library. Homebrew libgit2 requested the absent 9.4 name. System libraries were left unchanged. iOS and cross checks built the Rust standard library locally as described in [platform verification](platform-verification.md).

| 输入与命令 | 结果 |
| --- | --- |
| `cargo test --locked --workspace` · `cargo clippy --locked --workspace --all-targets -- -D warnings` | 283 tests passed, 2 optional tests skipped. Clippy passed. Synthetic linear RAW fixture exercised all 100 catalog previews without writing. Separate mask tests cover empty, nearly full, ambiguous and spatially distinct regions. |
| `LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked -p lumasway-imaging -- --ignored` | 另跑 Metal 与 CPU 细节对照、RAW 样本元数据测试，两项通过。These cases do not calibrate recommendations on camera RAW. |
| `swift test --package-path Apps/Mac --no-parallel` | XCTest 9 项中跳过 1 项，Swift Testing 175 项中跳过 5 项，无失败。指定 RAW 样本目录单跑 Sony RAW、增益图与 AF 三项均通过。Did not exercise the optional portrait fixture, live Keychain persistence or the vision-provider stub. |
| [跨入口脚本](../../scripts/verify_style_review.py) · `python3 scripts/verify_style_review.py` | 《雨后街角》、8 张合成 BMP、2 张组照、两项偏好。CLI、MCP、C ABI 报告完全相同，复用档案结果不变，重复图、档案损坏、排序缺项、互斥参数与无档案组照均被拒绝。Original SHA-256 and revision 0 unchanged. |
| [Mac](../../Apps/Mac/Tests/LumaSwayCoreTests/StyleReviewTests.swift) / [iOS](../../Apps/iOS/Tests/EditorTests.swift) · 同一张 JPEG | Night Ferry at 50%, median 0.4330400782, mean chroma 0.0416139120 across both Apple sessions and CLI/MCP. Apply produced the measured recipe at revision 1. Undo restored the previous recipe at revision 2. |
| Android ARM64 / Windows x64 GNU | `cargo check --locked` for app, CLI and FFI passed with the LLVM toolchain. No linking, GUI or device claim. |
| iOS 27.2 · iPhone 18 Pro simulator, deployment 27.0 | 6 selected EditorTests and 2 UI tests passed, including the comparison sheet, suggested preview, saving, undo and ordinary strength controls. 旧模拟器加载大量导入预设，既有界面测试找不到首屏的 A01。改用独立干净模拟器复跑通过，未清空原模拟器。No physical device test. |

复现时先运行 `xcodegen generate --spec Apps/iOS/project.yml`。模拟器参照[平台命令](platform-verification.md)，选择 `EditorTests` 中的 `testStyleReviewPreviewCommitAndUndo`、`testNewLookTools`、`testBuiltInLooksAreAttributedAndExposeManualControls`、`testApplyLookStaysEnabledAcrossStrengthFrames`、`testImportedPresetMaskAndCSPRoundTrip`、`testFeaturedLooksCommitHalfStrengthAndUndo`，以及 [EditorUITests](../../Apps/iOS/UITests/EditorUITests.swift) 中的 `testCompareLocalLooks`、`testLookFilmstripShowsRecipeAtPreviewStrength`。The automated comparison uses the JPEG from the test bundle. File-picker grants, human preference judgments and every display size were not covered.

## 安装与复核 · Installation and checks

`./scripts/build_macos_app.sh` 生成 0.5.0（build 1）。正常退出运行中的旧版，整体替换 `/Applications/LumaSway.app`。`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，`open /Applications/LumaSway.app` 成功启动。已安装的 CLI 从标准输入读取指南示例，Classic Chrome 建议 25%，夜航 50%，与独立的候选复测风险一致。已安装 Mac 中文界面打开 rainy-street.jpg 后按 ⌘3，实测「风格对比」两项预览比例相同，参考组、局部细节、排序入口可见。未在原项目应用或保存。The Mac smoke test covered the Chinese comparison panel. Other appearance, language and window-size combinations were not manually inspected.

`python3 scripts/verify_repo.py`、`python3 scripts/verify_provider_catalog.py` 与三项分层反例检查通过。Release 版静态库使用 llvm-nm 核对 80 个公开 C 符号，数量与名称和头文件相同。C and C++ header syntax passed for Mac, iOS simulator, Windows MSVC and Android. No store archive, remote CI run or publication.
