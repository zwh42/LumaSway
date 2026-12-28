# 快速收藏与 CR3 验收 · Quick Collection and CR3 verification

2026-12-28 · macOS 26.7.3 arm64 · Xcode 27.3 · Rust 1.100.1 · iPhone 18 Pro, iOS 27.2 simulator, AppStoreBYOK

[使用说明](../guides/portable-looks.zh-CN.md) · [Guide](../guides/portable-looks.md) · [Lap attribution](../../THIRD_PARTY_NOTICES) · [CC0 samples](../../fixtures/raw-corpus.json)

## 快速收藏 / Quick Collection

- 两端共用 QuickAlbums 和 QuickAlbumMenu。Mac 图库网格和大图模式按 Q，仅在图库可接收快捷键时生效。项目卡片和 iPhone 项目选片详情支持书签。集合只存储本机标识，不改收藏以外的标记、源文件、系统照片或配方。新建与重命名拒绝空名和重名。切换目标后仅显示目标相册内的收藏标记。
- Mac tests created three local records with isolated defaults, completed a partial multi-selection, removed all in a filtered view and verified original paths and picks. They checked two albums, target persistence, renaming, remapping, removal and deletion of a list without deleting the photos.
- The lists are local GUI state. CLI and MCP do not open another app’s preferences. Existing review commands continue to work with explicit inputs and shortlists. Album membership does not travel with project copies. There is no system Photos or cloud sync. Mac entries use library identities, so external moves can break membership.

## 佳能 / Canon CR3

- 同一份 EOS R6 Mark II CRAW 样片有 160×120、1620×1080 与 6000×4000 三个内嵌 JPEG。生效范围限文件前 16 MiB，按像素面积排序，4800 万像素封顶。Rust 合成用例把元数据填充到小图，使其字节数大于大图，仍选中大图。模拟方向 6，截断大图后验证较小完整图回退。方向由解码与显示层处理，未重编码原片。
- Mac and iPhone use the existing C range API. The Mac suite verified a 3072-pixel preview and the normal 560-pixel grid size. The iOS test checked the 6000×4000 JPEG header, 3072-pixel output, rotated synthetic media track and invalid preview length. Review display limits are independent of the full RAW sensor decode.
- CLI `project create` on the Canon sample classified it as `linearRaw`. CLI `match --mode camera` and MCP `match_reference` returned seven identical operations. The fit’s OKLab distribution distance changed from 14.063 to 0.896. The metric measures distribution changes only. A dry run left revision zero and the original SHA-256 intact.
- 未修改 ABI、传输协议或旧项目格式。没有引入 Lap 源码或素材。其他相机及大图超出读取窗口的 CR3 仍需实测。

## 回归与发行包 / Regression and packaging

- `cargo test --locked --workspace` passed 289 tests with 2 ignored. Offline FFI passed 9. Clippy with warnings denied, architecture tests, repository checks, style review and the 20 offline proposal cases passed. The local toolchain used the same process-scoped llhttp search path and iOS build-std wrapper as 0.8.0.
- With `LUMASWAY_RAW_CORPUS=$PWD/target/ios-raw-corpus`, `swift test --package-path Apps/Mac --no-parallel` reported 195 Swift Testing cases. An isolated `LUMASWAY_MAC_APP_STORE=1` run reported 189. Both completed without failures, with conditional tests skipped. Both also ran 9 XCTest cases with one conditional skip. No physical camera or phone was attached for these checks.
- iPhone 18 Pro 模拟器串行执行 `-only-testing:LumaSwayTests -skip-testing:LumaSwayTests/EditorPerformanceTests`。首轮相机接收测试仍假设所有大图长边不超过 1600。改为明确要求佳能样片输出 3072，其他机型保留原断言，缩略图仍限 192。复测 118 项，101 通过、17 项因输入或环境条件跳过、0 失败。保留原片哈希、重开项目和 11 个固定 RAW 样片往返检查。
- Mac App Store 0.9.0 (10) PKG SHA-256 `1c33a8acdefe7e22cda96a3233ae6d16601954fc86226205d954aa8241c92671`. iPhone 0.1.8 (26) IPA SHA-256 `8da94ba5040e24a0762fa523ebc7395d1f6a06e0f46de649feb7976127bfd5e7`. Both signed packages passed the release checks. The two Lap commit identifiers are present in both binaries.
- 本机执行 `./scripts/build_macos_app.sh` 和 `./scripts/package_macos_release.sh`。正常退出旧版后完整替换 /Applications/LumaSway.app，通过 `codesign --verify --deep --strict`，使用 `open` 重新启动。核对运行进程、命令行版本和 Lap 鸣谢。直装版采用临时签名，未经 Apple 公证。
- Both selected iPhone UI tests passed. Review details bookmarked and unbookmarked the current project, then locked a frame and saved the shortlist. The library test added a bookmark, relaunched, filtered the collection, removed the bookmark and reopened All to confirm the project remained. The full UI suite, manual Mac appearance matrix and physical-device checks were outside this run.
