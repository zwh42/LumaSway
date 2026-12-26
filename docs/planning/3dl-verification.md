# 非等距 3DL 验收 · Nonuniform 3DL verification

2026-12-21 · macOS 26.7.3 arm64 · Rust 1.100.1 · Xcode 27.3 · iPhone 18 Pro simulator, iOS 27.2

[操作说明](../guides/portable-looks.zh-CN.md) · [Guide](../guides/portable-looks.md) · [Sift v0.16.0](https://github.com/kinyokun/sift/releases/tag/v0.16.0) · [Credits](../../THIRD_PARTY_NOTICES)

独立实现。只参考 Sift 更新说明中的兼容目标，未导入上游代码或色表。共享内核使用第一行从零起严格递增的码值定位每个通道，再做三线性插值。按旧版规则，每个点偏离等距位置不超过一个码值时仍按等距处理。重复、逆序或缺失的节点仍会报错。旧版不能读取新支持的非等距文件。

Changes cover lumasway-color/src/{three_dl,lut,cube,csp}.rs and the Hald initializer in lumasway-store/src/lut_asset.rs. The new optional input_mesh field on the Rust Lut3d struct is None for uniform tables. Callers constructing that struct directly must supply this field. Project LUT bytes, recipe strength, FFI and CLI/MCP requests are unchanged. The shared interpolation step runs before the strength blend.

## 复测 · Reproduction

Use the [rainy street JPEG](ios-prototype/rainy-street.jpg) and a synthetic blue-fastest table. This fixture swaps red and blue and puts the second knot at 1/16. Test data only.

```sh
python3 - <<'PY'
from pathlib import Path
Path('Knots.3dl').write_text('0 64 1024\n' + ''.join(
    f'{b*511} {g*511} {r*511}\n' for r in range(3) for g in range(3) for b in range(3)))
PY
lumasway project create --project knots.photoproj --input docs/planning/ios-prototype/rainy-street.jpg --json > created.json
lumasway lut import --project knots.photoproj --file Knots.3dl --json > imported.json
jq -n --slurpfile c created.json --slurpfile l imported.json '{
  schemaVersion:1,assetId:$c[0].result.assetId,baseRevision:0,requestId:"knots",summary:"Knots",
  operations:[{op:"set",id:"look.lut",value:{sha256:$l[0].result.sha256,strength:0.5}}]
}' > plan.json
lumasway recipe apply --project knots.photoproj --plan plan.json
lumasway export --project knots.photoproj --out knots.png --format png --max-edge 320
shasum -a 256 knots.png
```

- 同一 JPEG、50% 强度、sRGB PNG 长边 320。CLI、MCP 的 import_lut / apply_plan / export_image、Mac RustSession 和 iOS EditorModel 输出 SHA-256 均为 `97f27e1c16b2b0448aac6d761160156d6a82517453b20fb3735c2c370fb694ba`。Mac 单测验证删除外部文件后预览、应用、撤销、重做和重开。iOS 验证编辑器导入和预览后提交。未用真机或商业 LUT。
- `cargo test --workspace --locked --no-fail-fast` passed 271 tests with two ignored. `cargo clippy --workspace --all-targets --locked -- -D warnings` passed. Rust checks cover both file headers, uneven intervals, endpoints, zero, half and full strength, rounded uniform grids and malformed inputs.
- `swift test --package-path Apps/Mac --no-parallel` passed with six optional skips across Swift Testing and XCTest. See nonuniform3DLReopensWithCLIReferencePixels in LookImportParityTests.swift.
- Debug, iOS Simulator. Ran xcodebuild test on the LumaSway scheme with parallel testing off. Three EditorTests passed in EditorTests.swift, including testNonuniform3DLMatchesCLIExport, testImportedPresetMaskAndCSPRoundTrip and testPortableProjectCopyRestoresOriginalHistoryAndLUT. Coverage is the native editor and bridge, without a file-picker UI test.
- Ran both opt-in imaging tests separately. The Metal parity check and metadata/focus checks with the local CC0 corpus passed. These are general regression tests, not a measurement of LUT accuracy across cameras.
- 从当前工作区运行 `./scripts/build_macos_app.sh`，整体替换本机应用。`codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app` 均成功。应用包声明与仓库相同，内置 CLI 与 MCP 复跑得到上列哈希。Local build only, including existing worktree changes. No release or remote upload.
