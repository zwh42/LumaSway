# 弄影 Mac 商店版验收 · Mac App Store verification

2026-12-12 · [发行配置与操作 / Release workflow](../../distribution/mac-app-store/README.md) · [Mac 支持](https://beyondthisday.cc/lumasway/support/) · [Mac privacy](https://beyondthisday.cc/en/lumasway/privacy/)

## 2026-12-31 · Mac 0.9.1 (11) 送审 / App Review submission

- [发布源码](https://github.com/zwh42/LumaSway/commit/58edfb322ea7167c988593d1d7e3e94e405d0c6e) · [玻璃相机图标 / Glass camera](studio-workspace-verification.md#glass-camera) · macOS 26.7.3 arm64, Xcode 27.3, Rust 1.100.1. Ran the two permission tests and `scripts/build_mac_store.sh archive` and `export`. The distribution PKG passed signature, sandbox, offline, resource and permission checks. The archive icon matched the ICNS, and the dSYM matched the executable. PKG SHA-256 `09f9d7b0ec337f28e892ef70e68725385809c1218f2b31ad881591e462eddb83`.
- Apple 处理构建 11 后，0.9.0 (10) 仍在审核。经用户确认，核对旧单只含该 Mac 版本后撤回。将原记录改为 0.9.1，关联 11，在原有快速收藏、佳能预览、胶片和相机工具说明前加入新图标说明。已回读双语商店文案、审核备注和 TestFlight 测试说明，未调整售价、地区或测试人员。
- A fresh submission cleared the removed-item check. Validation and review preflight showed no blockers. At 00:46:16 UTC+8, Apple reported `WAITING_FOR_REVIEW` for both the submission and version, `VALID` for build 11 and `AFTER_APPROVAL` for release. This records submission only.

### GitHub [v0.9.1](https://github.com/zwh42/LumaSway/releases/tag/v0.9.1) · 直装版 / Direct download

- [发布任务 18](https://github.com/zwh42/LumaSway/actions/runs/52792471444)与[平台 CI](https://github.com/zwh42/LumaSway/actions/runs/52792470939) 的 Mac 任务均未取得托管构建机，排队 15 分钟后取消。Android ARM64、Windows x64 MSVC 检查通过。The release used a local Apple silicon build from the tagged commit, with build number 18, ad hoc signing and no Apple notarization.
- 本地执行仓库校验、3 项架构测试、Clippy、Rust 工作区测试（289 项通过，2 项默认忽略，Metal 对照另跑通过，未下载 RAW 样片集）、iOS 模拟器引擎检查、9 项离线顾问 FFI 测试与 195 项 Mac Swift 测试。Style review matched across CLI, MCP and the C bridge. The installed 0.9.1 (18) bundle passed strict signature, icon and launch checks.
- 01:10:07 UTC+8 发布为最新正式版。DMG 挂载与 ZIP 解包后分别检查签名、版本、图标、第三方声明和五个命令行程序。四项公开文件的 GitHub SHA-256 与本地一致。The public checksum list matched byte for byte. Each binary download returned the correct first 1024 bytes. DMG SHA-256 `dec515e18b3b5bc96917a2a2c5f37acd6447c0ca8ac307e8f0c92da22b20ea42`.
- 确认两个 Apple 构建与 GitHub 版本后，清理项目专用 Cargo、SwiftPM 产物，可用空间增加约 8.17 GiB。旧安装包、旧安装副本及 Xcode 临时目录移入废纸篓，不计入释放量。Both store archives, matching dSYMs, signed packages and local receipts were kept. Earlier design proofs and store screenshot sources were left intact.

## 2026-12-28 · Mac 0.9.0 (10) 送审 / App Review submission

- [快速收藏与 CR3 验收 / Verification](quick-album-verification.md) · [中英文更新说明](../../distribution/mac-app-store/README.md). The offline package passed sandbox, permission and signature verification. Build 10 was `VALID` and the two TestFlight localizations matched the release files. Apple blocked draft creation while 0.7.0 (8) was `WAITING_FOR_REVIEW`. 0.5.0 was live. 经确认撤回 0.7.0 (8)，改送 0.9.0 (10)。合并 0.9.0 和 0.8.0 的中英文更新说明，核对审核备注及商店说明，未调整售价或销售地区。
- At 12:37:18 UTC+8 on 2026-12-28, Apple accepted the new Mac submission. Both the review submission and the version reported `WAITING_FOR_REVIEW`. The attached build was 10, processing was `VALID` and release was `AFTER_APPROVAL`.
- 2026-12-28 12:26:32 UTC+8，[发布任务 17](https://github.com/zwh42/LumaSway/actions/runs/52222126851)将 [v0.9.0](https://github.com/zwh42/LumaSway/releases/tag/v0.9.0) 标记为最新正式版。直装包由 GitHub 独立构建，使用临时签名，未经 Apple 公证。Four public files matched GitHub’s SHA-256 digests. The checksum list verified all three packages. Both the mounted DMG and the extracted ZIP passed signature and Lap attribution checks. All five helpers matched the CLI archive and both CLI copies reported 0.9.0. DMG SHA-256 `3672e17cf37e5d1ff29f8830f68b9a77c371833f3b4a9d5d25d0bee8bdd883ea`.

## 2026-12-28 · Mac 0.8.0 (9) 公开下载与商店构建 / Direct release and store upload

- [相机工具验收 / Camera tests](camera-tools-verification.md) · [发行提交 / Release commit](https://github.com/zwh42/LumaSway/commit/3ebfbf7a955cce66e2cdbd9086eb9ab4e559a57d). Mac 商店包仅使用本机顾问。Apple 已处理构建 9，状态为 `VALID`，两种语言的 TestFlight 说明已回读，未增加测试人员。Apple blocked version creation while 0.7.0 (8) was `WAITING_FOR_REVIEW`. The existing review was left in place. At 11:30 UTC+8, 0.5.0 was live and 0.8.0 had not been submitted.
- 本机运行 `./scripts/build_macos_app.sh` 和 `./scripts/package_macos_release.sh`。完整替换应用后，`codesign --verify --deep --strict /Applications/LumaSway.app` 通过，重新打开后确认进程与 CLI 版本。The queued [publish job](https://github.com/zwh42/LumaSway/actions/runs/52216235025) was cancelled to avoid a second upload. The verified local packages were published as [v0.8.0](https://github.com/zwh42/LumaSway/releases/tag/v0.8.0) at 11:29:11 UTC+8. The direct build uses an ad-hoc signature without Apple notarization.
- 从公开地址回下载四个附件，逐字节比对通过。[SHA256SUMS.txt](https://github.com/zwh42/LumaSway/releases/download/v0.8.0/SHA256SUMS.txt) 校验三份发行包通过。DMG SHA-256 `8a07b4a35a4b04dbddab9e919d98b61cfdb8485dd5ef84940e8c4d10b61491d2`. Both the mounted DMG and extracted ZIP passed strict signature checks and included the FilmSim notices. All five helpers matched the standalone archive. Both CLI copies reported 0.8.0.

## 2026-12-27 · Mac 0.7.0 (8) 构建 / Distribution builds

- **归档 / Archive** · [4236a4b](https://github.com/zwh42/LumaSway/commit/4236a4b41d87f3bd5500736bfd2d7300d992e445) · macOS 26.7.3 arm64, Xcode 27.3, Rust 1.100.1. [商店配置](../../distribution/mac-app-store/README.md)使用 Apple 芯片、macOS 15+、沙盒、本机顾问和用户选择的文件权限。The package passed signature, sandbox, resource and offline checks. The installed icon matches the [Dusk artwork](../../assets/brand/slide/README.md). PKG SHA-256 `e61baef6f1b2b9294a81dfefd29601ca3a3179e651b73fac914b0d4c21662935`.
- **回归 / Regression** · Both SwiftPM configurations ran serially. Each passed 9 XCTest cases. The direct build reported 193 Swift Testing cases and the offline build 187, including one optional real-keychain test skipped in each. The direct configuration used a loopback provider stub. Two sandbox permission tests passed. No real model was called for these checks.
- **商店截图 / Store captures** · [拍摄脚本](../../scripts/capture_mac_store.swift)使用双语离线界面和内置的《雨后街角》。等待高分辨率预览与首屏缩略图，调整分隔条并滚动到完整的调色轮。Checked all eight 1440 × 900 PNGs visually. Both desktop sets passed local App Store Connect validation with zero errors and warnings.
- **本机直装 / Local installation** · `scripts/build_macos_app.sh` and `scripts/package_macos_release.sh`. 已正常退出旧版，完整替换本机应用，执行 `codesign --verify --deep --strict /Applications/LumaSway.app` 并重新打开。The local build is ad-hoc signed. Both the mounted DMG and the extracted ZIP passed signature and resource checks. The standalone archive matched all five helpers in both app bundles. The CLI returned 0.7.0.
- **公开下载 / Public release** · 2026-12-27 15:08:50 UTC+8，[GitHub Release](https://github.com/zwh42/LumaSway/releases/tag/v0.7.0) 正式发布。公开包与商店归档使用同一源码。[发行任务](https://github.com/zwh42/LumaSway/actions/runs/52071526491)用工作流编号 15 作为直装包构建号，商店包构建号为 8。The GitHub build is ad-hoc signed and has no Apple notarization. All four files were downloaded from their public URLs and matched GitHub’s SHA-256 digests. The [checksum list](https://github.com/zwh42/LumaSway/releases/download/v0.7.0/SHA256SUMS.txt) verified all three packages. The public DMG and ZIP passed the same signature, icon, resource and helper checks as the local build. DMG SHA-256 `11755ce008b7e0288d3d187b7b7561d04c871c65f393edc918faebd942178ead`.
- **上传 / Upload** · Apple accepted build 8 as `VALID`. The localized beta notes were read back without adding testers. At upload, 0.6.0 was still `WAITING_FOR_REVIEW` and 0.5.0 was live. 按 [Apple 的新版本规则](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/)保留前一版的审核位置。上传构建与送审分开记录。

## 2026-12-26 · Mac 0.6.0 (7) 送审 / App Review submission

- **发布包 / Archive** · [64f87f2](https://github.com/zwh42/LumaSway/commit/64f87f20e37325128a785ba859ae52718922d366) · macOS 26.7.3 arm64, Xcode 27.3, Rust 1.100.1. SHA-256 `954d7aa779c26c7f6c765337609b050f1276cc5417c5717099cfdbce5ab78569`.
- **商店包 / Store package** · `scripts/build_mac_store.sh archive` and `export`, followed by `distribution/mac-app-store/verify.py`. Apple silicon, macOS 15+, sandbox, user-selected files, local advisor only. 商店版无外部模型网络权限。命令行与 MCP 仅随直接下载版提供。
- **回归 / Regression** · `cargo test --locked --workspace` passed 283 with two ignored. Local-advisor FFI passed 8. `swift test --package-path Apps/Mac --no-parallel` ran 9 XCTest and 175 Swift Testing cases with 1 and 5 skipped respectively, no failures. [风格对比](style-review-verification.md)与[候选复测](proposal-review-verification.md)均使用《雨后街角》复查 CLI、MCP 和 C ABI。
- **本机 / Local** · `scripts/build_macos_app.sh` and `scripts/package_macos_release.sh`. SHA-256, DMG and ZIP checks passed. Installed 0.6.0 at `/Applications/LumaSway.app`, verified with `codesign --verify --deep --strict`, launched via `open` and checked the process and CLI version. 本次未从商店安装。
- **预检 / Preflight** · `asc validate` and `asc review doctor` reported no blockers. Validation returned 0 warnings and 2 informational checks. Both support and privacy pages returned HTTP 200 in both languages. 网页会话不可用，未单独复核网页端隐私发布状态及许可声明。No changes to App Privacy answers.
- **Apple 回读 / Readback** · 18:44 UTC+8, `WAITING_FOR_REVIEW`, `AFTER_APPROVAL`, build 7 `VALID`. 中英文商店更新说明和 TestFlight 测试说明均已回读，未新增测试人员。Submission does not establish availability.

## 发行候选 / Candidate

- Apple silicon, macOS 26.7.3 (25G342), Xcode 27.2 (27B52), Swift 6.4.2, Rust 1.100.1, asc 7.3.0. Deployment target macOS 15.0. App Store Connect 6844073233, MAC_OS 0.2.3 (2). The native Mac target uses the existing app record and bundle ID com.lumasway.ios. The direct-download Mac bundle remains com.lumasway.mac.
- 分发签名包 / Signed package `target/mac-store/0.2.3-2/export/LumaSway.pkg`. SHA-256 `a8703112f4971e8d2340588c0db141320a19a0f8d7383c7a86756ef1555107ea`. This is the tested archive snapshot. The working tree contains concurrent changes, including later library and review edits. Do not identify the binary by the last Git commit alone.
- 变更包括 `distribution/mac-app-store/` 的 XcodeGen 配置、权限、双语文本、截图、站点与发布工具，`scripts/build_mac_store.sh`、`scripts/capture_mac_store.{sh,swift}`，SwiftPM 条件编译、应用菜单、顾问和图库文件路径与测试，`crates/lumasway-ffi/src/lib.rs`、`crates/lumasway-imaging/src/ingest.rs`，以及中英文说明、模型接入指南和更新记录。
- The Swift app and tests use the store-only flags LUMASWAY_LOCAL_ADVISOR_ONLY and LUMASWAY_MAC_APP_STORE. Rust uses local-advisor-only with a separate output directory. The store build omits the CLI, MCP and external endpoints. The direct app and CLI keep those entry points. The shared image engine and recipe format are unchanged by the distribution configuration.

## 实测 / Tests

| 输入或步骤 / Input or step | 结果 / Result |
| --- | --- |
| `cargo test --locked --workspace` | 170 通过。默认跳过的 RAW 元数据用例用本机原片库另测通过。 / 170 passed. The opt-in RAW metadata test also passed with the local corpus. |
| `cargo test --locked -p lumasway-ffi --features local-advisor-only` | 7 通过。外部配置、预览附件被拒绝，顾问目录只列本机方案。 / 7 passed, including rejection of remote plans and attachments and a local-only catalog. |
| `swift test --package-path Apps/Mac` with separate scratch paths, first with LUMASWAY_MAC_APP_STORE=1 and then without it | 两种配置各 82 项 Swift Testing 与 8 项 XCTest 通过，使用本机选片样本及直接发行 CLI。包括原片保护、单图选择、导出失败保留旧文件和图像字节对照。 / 82 Swift Testing and 8 XCTest cases passed in each configuration, including the optional portrait and CLI parity test. |
| 签名沙盒界面 / Signed sandbox UI | 归档内开发签名 App 打开《雨后街角》，⌘L 高反差黑白 7 项，应用到版本 1，⌘E 以 JPEG 92 导出。实际输出 `target/mac-store/MacStore-Sandbox-Test-02.jpg`，1120 × 1400，sRGB，748303 字节。⌘O 打开导出文件，退出重启后从最近项目恢复成功。应用菜单可读中文隐私正文。 / Tested the development-signed app inside the archive on this Mac. The sample, seven-operation local proposal, application, export, reopening after relaunch and bundled Chinese policy worked. |
| `./scripts/capture_mac_store.sh` and `asc screenshots validate` | 中英各 4 张，1440 × 900，sRGB，无透明通道。SwiftUI 商店配置的独立窗口拍摄，内置样片，明暗两种外观。 / Four real editor captures per locale with the bundled sample rendered in an isolated store-configured SwiftUI window. |
| `./scripts/build_mac_store.sh archive` and `export` | 核验归档和解包后分发签名，单个应用，读取用户选择的文件与书签，无网络权限。无外部传输库特征，未使用非豁免加密。 / The archive and extracted distribution app passed the signature, architecture, resource and entitlement checks. No network or CLI helpers. Export declaration follows the offline build, which uses hashes for integrity. |
| `xcrun altool --validate-app` | 发行包通过，零错误。此步骤只验证安装包。 / Apple reported no errors. This validates the package without uploading a build. |

The sandbox tests did not exercise every external drive or every RAW decoder, TestFlight, a clean second Mac, or a production store receipt. No iPhone build was submitted or replaced. 商店配置未验证所有外接盘、RAW 变体、TestFlight、第二台全新 Mac 或正式商店收据。本次未提交或替换 iPhone 构建。

## 商店与网站 / Store and site

- Mac version ID `da58c57a-46a1-44f6-8012-e11e864b7ea7`. English and Simplified Chinese text, support links, reviewer notes and eight APP_DESKTOP screenshots matched on read-back. Every screenshot reached COMPLETE and matched the local checksum. The existing private reviewer contact was retained. Release type AFTER_APPROVAL. Free price and existing 175 territories including China mainland left unchanged. macOS 与 iOS 版本分别管理。当前应用的价格、地区、隐私标签和 iOS 构建未更改。
- Pages branch `codex/lumasway-support-pages` commit `b3773a666f72f9a57b5ef4ae85ca4f4f38e1d2b8`. Four new Mac pages and four iPhone pages with platform links returned HTTP 200 and matched their staged files. The local resolver uses a reserved IP, so the asc URL checker raised four warnings. A second HTTPS check to the public GitHub Pages address returned the same bytes on all eight routes. 本机代理域名解析触发网址预警，另用公开 DNS 返回的站点地址逐项核验通过。
- 无 Apple 网页登录会话，无法复核仅网页可见的隐私发布状态、协议和监管许可。上次 [iOS 备案记录](ios-verification.md#app-store-local-advisor) 显示办理中。未代填备案号或签署协议。 / No active Apple web session was available to reconfirm website-only privacy, agreement and permit fields. The earlier filing record is not evidence of a current approval.
- 2026-12-12 18:09:29（北京时间），确认共用商品并保留销售地区后，执行 `python3 distribution/mac-app-store/publish.py --app 6844073233 --version 0.2.3 --build 2 --submit`。上传状态 COMPLETE，构建 VALID，Mac 版本已关联构建 2，审核状态 WAITING_FOR_REVIEW，发布方式 AFTER_APPROVAL。审核单只有 macOS 一项。免费，175 个地区均保留，含中国大陆。iOS 0.1.0 (4) 仍为 PREPARE_FOR_SUBMISSION，手动发布。此处记录的是销售范围选择，实际可下载地区以获批后的商店为准。
- Apple accepted the Mac submission at 10:09:29 UTC on December 12, 2026. The submission was waiting for review at verification time. Automatic release is configured for the Mac version. The existing iPhone draft and territory settings are unchanged. The submission receipt does not establish approval or storefront availability.
- [App Store Connect](https://appstoreconnect.apple.com/apps/6844073233) · Build `f22b46d0-bee5-4aa7-98cb-0c5480eb3df6` · Review submission `33048dde-5ecf-468e-a023-4f1e14e5587e`. Receipt in `target/mac-store/0.2.3-2/submission-receipt.json`. Verified using the version’s build relationship and the review submission’s sole item. Checked the upload retry guard against five simulated states and the live processing upload.


## 本机安装 / Local installation

2026-12-12，执行 `./scripts/build_macos_app.sh`，正常退出旧进程，完整替换 `/Applications/LumaSway.app`。运行 `codesign --verify --deep --strict /Applications/LumaSway.app` 和 `open /Applications/LumaSway.app`，校验通过并确认进程已启动。直接发行版 0.2.3 保留外部模型和命令行工具，已实跑 `--version`、`schema`、`mcp --print-config` 与 `licenses`。/ Rebuilt the full direct-download edition, quit the previous instance and replaced the entire app bundle. Its executable matched the local build. Strict signature verification, launch and CLI smoke tests passed. The separately signed Mac App Store package remains in the release directory.

## 2026-12-19 · 0.4.0 · ITMS-90255

macOS 26.7.3 (25G342), Apple silicon, Xcode 27.3 (27C47). 本次仅检查 Mac 发行流程。改动涉及 `scripts/build_mac_store.sh`、`distribution/mac-app-store/{verify.py,test_permissions.py,README.md}` 和本记录。图像引擎、GUI、CLI、MCP 与 iOS 发行配置均不在本次修复范围内。 / Mac packaging only. Xcode runs with `umask 022` inside a subshell. The verifier checks the archive, installer bill of materials (BOM) and extracted app before publication.

| 原始签名包 / Original signed PKG | 实测 / Observed result |
| --- | --- |
| 0.4.0 (3) · SHA-256 `513960ad4bddeab8301bb050d0a465eaefea06b7617125561ba9d687ed604535` | 归档中 `Contents/_CodeSignature/CodeResources` 为 0600。BOM 中该文件和 `Contents/embedded.provisionprofile` 属于 root，权限均为 0600，另有两个对应的资源元数据条目。新校验拒绝归档及安装包。 / The previous owner-based test passed. The new check rejected the archive and both root-only files in the PKG. |
| 0.4.0 (4) · SHA-256 `32b656e1fbf1e7173b0e1462ae8eebcea179f96772e884e6038b405b3ae3493a` | 两个文件均为 0644，主程序为 0755。归档、BOM、解包和签名校验通过。 / Both files are 0644. The original archive and distribution PKG passed. |

复查命令 / Local reproduction from the repository root. Expect exit 1 for both Build 3 checks and exit 0 for both Build 4 checks.

```sh
python3 -m unittest discover -s distribution/mac-app-store -p test_permissions.py
for n in 3 4; do
  dir="target/mac-store/0.4.0-$n"
  python3 distribution/mac-app-store/verify.py "$dir/LumaSway.xcarchive/Products/Applications/LumaSway.app" com.lumasway.ios 0.4.0 "$n"
  python3 distribution/mac-app-store/verify.py "$dir/export/LumaSway.pkg" com.lumasway.ios 0.4.0 "$n"
done
```

- 在临时副本上重新签名，`umask 077` 和 `022` 分别生成 0600 和 0644 的 CodeResources，两者都通过当前用户的严格签名校验。两个权限回归测试均通过。 / Re-signing disposable copies reproduced both modes. Strict signature verification alone passed for both as the owner. Both permission regression tests passed.
- 从 `umask 077` 启动修复后的 `./scripts/build_mac_store.sh archive`，仅本机测试号 900003，使用临时 xcconfig 指定手动临时签名、关闭调试权限注入。归档和本地 `productbuild --component` 包均通过权限检查，签名资源为 0644。 / Ad hoc archive and local component package passed. No new distribution export, upload, submission or review change. The pre-existing Build 4 was VALID and WAITING_FOR_REVIEW on read-back.
- 单独的本机 `build` 模式生成 0644，但完整校验先报 `com.apple.security.get-task-allow`，试验禁用自动注入后又报 `ring_core_`。保留原有校验及签名设置。 / The separate non-archive build failed the existing entitlement and transport-marker checks in two runs. Neither check was relaxed.
- 本机直装版从当前工作区运行 `./scripts/build_macos_app.sh` 构建，完整替换 `/Applications/LumaSway.app`。严格验签、主程序逐字节比较、启动及内置 CLI 版本检查通过。 / The direct build from the working tree passed `codesign --verify --deep --strict /Applications/LumaSway.app`, matched the built executable and launched via `open`. The bundled CLI reported 0.4.0.
