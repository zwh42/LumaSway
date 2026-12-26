# 蒙版、外观与导出验收 · Mask, look and export checks

2026-12-21 · Apple Silicon · macOS 26.7.3 arm64 · Xcode 27.3 · Rust 1.100.1. [操作说明](../guides/look-tools.zh-CN.md) · [Guide](../guides/look-tools.md)

## 范围与复测 · Scope and reproduction

- Rust 共享逻辑位于 `lumasway-imaging` 的 `look.rs`、`painting.rs`、`detail.rs`、`verify.rs` 和 `lib.rs`。配方、项目与任务由 `lumasway-contract` 和 `lumasway-store` 处理。CLI、MCP、FFI 调用同一实现。
- Shared Apple code lives in RustEngineBridge, MaskBrush, VisionMaskView and LookExport. The two editors use their own entry points and the same controls. The macOS bundle and release scripts include the independent LumaSwayPortrait helper for local Vision requests. See the [design references](../../ThirdParty/README.md) for attribution. No upstream implementation or weights were copied.

```sh
cargo test --workspace --locked --no-fail-fast
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --locked -p lumasway-imaging metal_detail_matches_cpu -- --ignored
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked -p lumasway-imaging raw_corpus_metadata_and_focus -- --ignored
./scripts/build_macos_app.sh
LUMASWAY_TEST_CLI="$PWD/build/LumaSway.app/Contents/Helpers/lumasway" swift test --package-path Apps/Mac
python3 scripts/verify_repo.py
```

## 证据 · Evidence

**合成图 / Synthetic.** The Rust checks include a step with alternating noise, a disconnected same-color region, a weak bridge, feather and erase, 17/33/65 tables, tagged sRGB or P3 exports, cancellation and project versioning. Strict checks covered JPEG, PNG 8/16, lossless WebP and TIFF 16/32. The CLI and MCP test `saved_look_and_selection_match_across_cli_and_mcp` compares output bytes, rejects a duplicate LUT destination and verifies original and manifest preservation. Metal parity covers the pre-existing detail backend. The new two-scale pass is CPU only.

**内置样片 / Native editor session.** [雨后街角](ios-prototype/rainy-street.jpg) 1120 × 1400，原片 SHA-256 为 `5ad0d882d830dddf76f3fb04e59f827cb0851106c10740f22401e1f966d85714`。Mac 测试 `savedLookAndMaskRoundTripThroughNativeSession` 在原生会话和 CLI 对同一项目验证取色保护、羽化、续绘、撤销、重做。保护点 (0.5, 0.5)，容差 0.25。画笔从 (0.1, 0.1) 到 (0.3, 0.2)，半径 0.05，羽化 0.8。归一化蒙版摘要一致。降噪 42，纹理 −20，褪色 14。33³ 色表导出强度 0.5，跳过两项细节和蒙版。2744 点最大 ΔE00 约 0.0000301。两端色表和严格校验的 Display P3 PNG 16 分别逐字节一致。原片不变。

**安装版 UI / Installed UI.** 中文浅色外观，打开已有示例的版本 0。确认 ⌘E 的默认标准校验、色表网格和误差读数。检查预设中的四个蒙版起点、画笔羽化、取色组合、叠加和撤销。取消后保持版本 0。未穷举所有语言、外观和窗口尺寸。The sample inspection used the actual Mac interface. Byte comparisons used native Swift session calls.

**取色边界 / Selection boundary.** At tolerance 0.28 the initial wall test near a dark seam reached unrelated pavement. After narrowing the default range and stopping growth at weak matches, the same sample at (76/248, 146/310) left the road patch unchanged. On an interior wall sample (0.32, 0.49), mean protection was 89% in the wall rectangle (306, 595, 85, 161) and 0% on pavement (365, 997, 390, 322). Coordinates are x, y, width, height in original pixels. This is a single fixture check. A tap on a crack can still select only that crack.

**单张 RAW / Single RAW.** [CC0 样片索引](../../fixtures/raw-corpus.json)中的 Sony α7C II APS-C ARW，Apple RAW 真解码 4608 × 3072。使用指南中的三项配方，无蒙版。安装版 CLI、MCP 与批量任务严格导出全尺寸 Display P3 PNG 16，逐通道回读差值为 0，文件 SHA-256 均为 `e4b8b72eeebc03d378d840ea65a0036259d3e70a62338905916b096e863a5173`。原片摘要保持不变。多厂商焦点与标签测试单列，不推断所有机型画质或速度。

**单张人像 / Single portrait.** Used the [scikit-image astronaut sample](https://scikit-image.org/docs/stable/api/skimage.data.html#skimage.data.astronaut), NASA public domain, 512², SHA-256 `88431cd9653ccd539741b555fb0a46b61558b301d4110412b5bc28b5e3ea6cb5`. Local test only. With `mask create` and `create_mask`, each of face, people and subject produced identical CLI and MCP bytes. Mean coverage was 1.88%, 45.41% and 53.63% respectively. The face mask excluded eyes and lips on this sample. Vision can vary by OS. Other platforms can import an exported selection. No accuracy claim for multiple people, profiles or occlusion.

**模拟器 / Simulator.** iPhone 17，iOS 27.2，按 [Apple 发布记录](https://support.apple.com/en-us/100100)保持最低 27.0。使用本机 Homebrew Rust 的 build-std 包装器。覆盖新工具、工具草稿、裁切与多格式导出、取消后重试、蒙版导入和便携项目。未使用真机。

```sh
xcodegen generate --spec Apps/iOS/project.yml
xcodebuild test -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' -parallel-testing-enabled NO \
  CODE_SIGN_IDENTITY=- LUMASWAY_RUST_BIN="$PWD/target/ios-look-tools" \
  -only-testing:LumaSwayTests/EditorTests/testNewLookTools \
  -only-testing:LumaSwayTests/EditorTests/testFilmControlsRoundTripThroughDraft \
  -only-testing:LumaSwayTests/EditorTests/testCropAndExportAcrossSupportedFormats \
  -only-testing:LumaSwayTests/EditorTests/testCancelledExportKeepsTheAppliedRevisionAndCanRetry \
  -only-testing:LumaSwayTests/EditorTests/testImportedPresetMaskAndCSPRoundTrip \
  -only-testing:LumaSwayTests/EditorTests/testPortableProjectCopyRestoresOriginalHistoryAndLUT
```

## 本机交付 · Installed build

- Rust 工作区 270 项通过。默认跳过的 Metal 对比和多机型 RAW 元数据测试分别显式运行，均通过。Clippy、仓库检查、服务商目录和 `git diff --check` 通过。全仓 `cargo fmt --all -- --check` 仍报告已有排版差异，未统一重排无关代码。
- macOS Swift 套件通过 172 项，包括原生会话与打包 CLI 的一致性检查。iOS 27.2 模拟器通过上列 6 项定向测试。
- Built the local v0.5.0 development bundle with `./scripts/build_macos_app.sh`. Quit the previous app normally and replaced the complete bundle. Both `codesign --verify --deep --strict /Applications/LumaSway.app` and `open /Applications/LumaSway.app` succeeded. Confirmed the running executable under /Applications. Repeated the wall, portrait and Sony checks with the installed helper. The wall patch measured 89.03% and the road 0%. All three portrait comparisons and the three-way RAW export comparison matched byte for byte.
