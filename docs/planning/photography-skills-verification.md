# 摄影技能和预设互通验收 · Photography skills and preset checks

2026-12-20 · macOS 26.7.3 arm64 · Xcode 27.3 · Rust 1.100.1 · iPhone 18 Pro simulator, iOS 27.2

[使用说明](../guides/portable-looks.zh-CN.md) · [Usage](../guides/portable-looks.md) · [Sources and revisions](../../ThirdParty/UPSTREAM.lock.json) · [Credits](../../THIRD_PARTY_NOTICES)

## 范围与结果

- 双端共用 `PhotoSkillPicker.swift` 和 `knowledge/photo-skills.json`。在 Agent 选择任务、查看步骤、加入草稿、切换或移除时，不隐式发送或附图。另起一行的补充要求会保留。参考图需要单独选择，组照基准只针对当前照片。发送仍受版本、模型和授权限制。
- 用下方同一份合成文件验证 Mac 和 iOS 编辑模型。半强度得到曝光 +0.3 EV、对比度 +6，批量入库与重复导入不改变原片。用雨街 JPEG 验证 CLI 和 MCP，6 项技能的中英文草稿在替身模型下均产生非空方案。
- 本机个人库和测试模拟器各验证了 20 套 RapidRAW 和 5 套 RawTherapee 转换结果。应用自带 100 套，包含新增的 32 套原创风格。上游文件未打入安装包。部分参数仅近似转换，结果未做跨软件逐像素比对。
- 已完整替换本机 Mac 应用并通过签名、启动和内置 CLI 验证。iOS 只做模拟器及未签名构建，未使用真机、在线模型或真实用户凭据。

## Implementation and fixtures

The shared picker under `Apps/Mac/Sources/LumaSwayCore/Views` feeds AgentStudioView and iOS ChatPanel. The visible draft contains the instructions. Selection does not attach a photo or contact a provider. Reference matching needs an explicit reference. The series task proposes a baseline for one photo.

The catalogs live in `knowledge/{photo-skills,grading-styles}.json`. Rust changes cover `lumasway-contract/src/import_preset.rs` and its RapidRAW module, `lumasway-ai/src/first_principles.rs` and the CLI and MCP catalogs and imports. Mac LookImports and iOS EditorModel use the shared conversion path. Tests cover Rust, Mac LookImportParityTests and RustBridgeTests, and iOS EditorTests and EditorUITests.

Both native editor models used this synthetic .rrpreset at strength 0.5. The expected exposure was +0.3 EV and contrast +6. Checks cover undo and duplicate imports.

```json
{"creator":"Test artist","presets":[{"preset":{"adjustments":{"exposure":0.6,"contrast":12}}}]}
```

The command-line project used [rainy-street.jpg](ios-prototype/rainy-street.jpg), SHA-256 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`. Use the revisions in the lock file for external samples.

| Check | Result |
| --- | --- |
| `cargo test --workspace --locked --no-fail-fast` | 264 passed, 2 ignored, 0 failures |
| `cd Apps/Mac && swift test` | Swift Testing reported 171 tests with 5 skips. XCTest reported 9 with 1 skip. No failures. Optional fixtures, vision and Keychain checks remain outside this run. |
| iOS simulator, four editor tests and two UI tests below | Six passed, including draft insertion without sending and the reference entry without a provider |
| Generic iOS Release, signing disabled | Built successfully. No physical device or distribution signing check. |
| `lumasway preset list --json` and MCP `list_presets` | Equal results with 100 built-in looks and six skills |
| `lumasway ai plan --profile mock` with each English and Chinese draft | 12 nonempty plans. No live provider test. |
| `lumasway preset import --project scene.photoproj --file FILE --strength 0.5 --dry-run --json` | 20/20 community files preserved creator names. 11/18 PP3 profiles yielded operations. Three auto-histogram and four PixelShift profiles had no supported plan. |
| MCP `import_preset` vs installed CLI, same project and strength | Cinematic.rrpreset yielded 52 operations and Pop 4 Black-and-White.pp3 yielded four. Creator, plan, skipped fields and warnings matched per file. |
| `./scripts/build_macos_app.sh`, full replacement, `codesign --verify --deep --strict /Applications/LumaSway.app`, `open /Applications/LumaSway.app` | v0.4.0 launched. Bundled notices matched the repository. The Mac personal library and simulator each received 25 local conversions outside the product bundle. |

The iOS build used a local Cargo wrapper in `target/ios-look-tools` for the installed iOS Rust toolchain. From the repository root, use the equivalent local toolchain when repeating these checks.

```sh
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools" test \
  -only-testing:LumaSwayTests/EditorTests/testPhotoSkillsAndPresetBatch \
  -only-testing:LumaSwayTests/EditorTests/testBuiltInLooksAreAttributedAndExposeManualControls \
  -only-testing:LumaSwayTests/EditorTests/testFilmstripCodesCoverTheCatalogInSeriesOrder \
  -only-testing:LumaSwayTests/EditorTests/testAgentSendPermissionIsScopedAndRevocable \
  -only-testing:LumaSwayUITests/EditorUITests/testSkillDraftDoesNotSend \
  -only-testing:LumaSwayUITests/EditorUITests/testReferenceEntryWithoutAProvider
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools" build
```
