# 高光与 HDR 验收 / Highlight and gain-map verification

2026-12-13 · macOS 26.7.3 arm64 · [使用说明](../guides/extended-range.zh-CN.md) / [Guide](../guides/extended-range.md)

`crates/lumasway-imaging/src/highlights.rs`、`icc.rs`、`lib.rs` 负责滚降与浮点母版。Mac 的 `Bridge/HDRGainMap.swift` 供 `GainMapExport.swift` 和 `Tools/LumaSwayHDR.swift` 共用。CLI 与 MCP 的 `hdr.rs` 使用同一配方生成底图和母版。 / Rust renders both renditions. Mac and the packaged CLI helper share the native encoder.

- `cargo test -p lumasway-imaging highlights::tests` passed 2 synthetic checks. Neutral mid-grey was preserved at full roll-off. Floating TIFF exports in both color spaces retained linear 4.0 after resizing and reopening. / 合成测试覆盖中灰、六档高光、缩放及两种色彩空间的浮点重开。
- `cargo test -p lumasway-cli --test e2e_cli_and_mcp tiff32` verified identical bytes. / CLI 与 MCP 生成的 TIFF 32 逐字节一致。
- `swift test --package-path Apps/Mac --filter 'extendedTIFFBridgeMatchesCLI|hdrGainMapVerifies'` covers bridge exports, undo, redo, rejection without headroom and collision protection. / Mac 桥接测试覆盖撤销、重做、无高光余量及重名保护。

同一输入 / Shared fixture: `docs/planning/ios-prototype/rainy-street.jpg`. Display P3, JPEG/HEIC quality 92. HDR output was reopened with ImageIO and Core Image. Auxiliary gain-map metadata was present and the expanded image peak exceeded 1.01. / 重新打开后存在辅助增益图，展开峰值超过 1.01。

| 输出 / Output | 输入调整 / Adjustments | 已比对 / Compared | SHA-256 |
| --- | --- | --- | --- |
| TIFF 32 | +3 EV, roll-off 60%, plan strength 0.5, long edge 240 | Mac bridge, CLI | `1d67641c8eaaa328acd7d537b53e9f89e5fc938c52ee33970d7f8564d46c6caa` |
| JPEG HDR | +2.5 EV, roll-off 75%, long edge 600 | Mac bridge, CLI, MCP | `783db9f59e252bc0b10545f852d46a78150eaa8145f766c6cff8f26f3a46d5e6` |
| HEIC HDR | +2.5 EV, roll-off 75%, long edge 600 | Mac bridge, CLI, MCP | `bb303e220cf6509dd0603ac0063f6e3bfadd92a0a867d1170c32f116af1f69a5` |

本项为本机单张 JPEG 增加曝光后的编码与一致性测试，未验证相机 RAW、高动态范围屏幕或其他系统的显示效果。 / This test uses an exposed raster fixture. It does not establish RAW fidelity or HDR display behavior on other systems.

### 单张 Sony ARW / Single RAW sample

`gainMapFromAppleDecodedSonyRAW` 使用已下载的 CC0 `arw-sony-a7c2-aps-c.arw`。要求 `isRaw` 和 `apple-raw` 同时成立。应用 +2 EV 和 50% 高光滚降，导出最长边 960 像素、质量 92 的 Display P3 HEIC。增益图与展开峰值验证通过，原片 SHA-256 未变，撤销恢复初始配方。 / The Apple RAW decoder produced a RAW session. The HEIC gain map passed readback, the source digest matched, and undo restored the initial recipe. This is a single-camera test.

`EDRInspectionTests` 在 1440 像素以内的线性 Display P3 预览中测试超白值、版本变化拒绝和临时文件清理。实体屏幕光度未测。 / Tested retained superwhite values, revision checks and cleanup for the inspection preview. No physical display measurement.
