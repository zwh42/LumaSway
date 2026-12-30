# LumaSway for Mac · 弄影 Mac 商店版

**0.9.1 (11)** · [玻璃相机图标](metadata/0.9.1-zh-Hans.json) · [Glass camera icon](metadata/0.9.1-en-US.json)

**0.9.0 (10)** · [快速收藏与佳能预览](metadata/0.9.0-zh-Hans.json) · [Quick Collection and Canon previews](metadata/0.9.0-en-US.json)

**0.8.0 (9)** · [机内直出、四款内置胶片与双机校时](metadata/0.8.0-zh-Hans.json) · [Camera reference, films and clock alignment](metadata/0.8.0-en-US.json) · [验收 / Verification](../../docs/planning/camera-tools-verification.md)

**0.7.0 (8)** · [中文更新和测试说明](metadata/0.7.0-zh-Hans.json) · [Release and test notes](metadata/0.7.0-en-US.json) · [暮蓝反转片](../../assets/brand/slide/README.zh-CN.md) · [Dusk icon](../../assets/brand/slide/README.md)

[简体中文](#zh) · [Verification / 验收](../../docs/planning/mac-store-verification.md) · [English listing](metadata/en-US.json) · [中文文案](metadata/zh-Hans.json) · [Review notes / 审核备注](review-notes.txt)

The Mac App Store edition uses the native SwiftUI editor and the Rust engine on Apple silicon, macOS 15 or newer. Open **File → Open Sample Photo**, press ⌘L to preview on-device adjustments and ⌘E to export. The app menu includes the privacy policy and third-party notices. The sandbox can use files or folders selected in system panels and reopen them with local security-scoped bookmarks. Select a folder to compare neighboring shots. Selecting one image grants access to that image only.

This edition has no network entitlement, external AI connections or bundled command-line helpers. The [direct-download build](../../README.md) includes external integrations, CLI and MCP. It has a separate identifier and local storage. Editing preserves originals. Review has separate file deletion commands that require confirmation.

The submitted macOS version uses the existing LumaSway app record. Apple permits removing a platform only before the first build for it is uploaded, subject to the editable-version and role requirements. After two platforms are approved, universal purchase is permanent. The platform release controls are separate. Pricing and availability are shared. [Apple platform rules](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/)

<a id="zh"></a>

## 使用方式

商店版支持 Apple 芯片及 macOS 15 以上版本。打开「文件 → 打开示例照片」，按 ⌘L 预览本机照片顾问的建议，按 ⌘E 导出。应用菜单提供隐私政策和第三方声明。系统选择面板授予文件或目录访问权限，沙盒把书签保存在本机。选单张照片仅处理该文件，需要比较同组照片时请选择文件夹。

商店版不申请联网权限，不接入外部模型，也不附带命令行工具。需要这些功能时，使用[直接下载版](../../README.zh-CN.md)。两个发行渠道使用不同的应用标识和本机存储。调色保留原片，选片流程中的删除命令另行确认。

本次送审沿用弄影 iOS 记录，两个平台独立送审，共用价格和地区。按 [Apple 平台规则](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-platforms/)，上传首个 Mac 构建后将无法直接移除该平台。两个平台均获批后，通用购买关系不可撤销。

## Release commands / 发行命令

Run from the repository root with Rust, Xcode, XcodeGen and an authenticated asc CLI. Use a fresh build number. Xcode can use its signed-in account or the active asc key when LUMASWAY_USE_ASC_KEY=1 and ASC_PRIVATE_KEY_PATH points to that key outside the repository. Keep credentials and reviewer contact details outside source control.

从仓库根目录执行，使用新的构建号。可使用 Xcode 已登录账号，或将 LUMASWAY_USE_ASC_KEY 设为 1 并以 ASC_PRIVATE_KEY_PATH 指定本机已配置的密钥文件。凭据和私密审核联系方式均留在仓库外。

```sh
export LUMASWAY_TEAM_ID=W6MRF6QT5F
export LUMASWAY_BUILD_NUMBER="${LUMASWAY_BUILD_NUMBER:?Set a fresh Mac build number}"
python3 -m unittest discover -s distribution/mac-app-store -p test_permissions.py
./scripts/build_mac_store.sh archive
./scripts/build_mac_store.sh export
LUMASWAY_MAC_APP_STORE=1 swift test --package-path Apps/Mac --scratch-path "$PWD/target/mac-store/offline-check"
./scripts/capture_mac_store.sh
```

The archive and distribution-signed PKG are under target/mac-store/VERSION-BUILD/. The verifier checks the extracted app, sandbox, privacy texts, icon, required resources, architecture and signature. Export does not upload. The capture script uses the built-in sample and an isolated store-configured window. [Mac screenshot dimensions](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

归档与分发签名包保存在 target/mac-store/版本号-构建号/ 下。验证脚本解包检查签名、沙盒、隐私文本、图标、资源及架构。导出不会上传。拍摄脚本在隔离的商店配置窗口中打开内置样片。

The script sets `umask 022` only for Xcode. To catch ITMS-90255, verification checks the archived app, the installer bill of materials and the expanded app. Files must be readable by all users. Directories and the main executable also need execute permission. If verification fails, correct the reported source permissions or signing environment, then archive and export again. Keep signed artifacts intact.

脚本仅对 Xcode 设置 `umask 022`。为拦截 ITMS-90255，校验覆盖归档中的 App、安装包文件清单（BOM）和解包后的 App。所有用户均须能读取文件、遍历目录并执行主程序。若校验失败，按报错路径修正源文件权限或签名环境，重新归档、导出，保留已签名产物原样。

The following commands were used before submitting 0.2.3 (2). They require an editable version. The metadata tool updates only the Mac version text with `--apply`. It leaves the shared app information and review contact unchanged. For a new draft, upload screenshots to its Mac localization IDs before running the release check. If the site is rebuilt, run site/build.py with `--site` pointing to the staged Pages branch after building the iPhone pages.

以下是 0.2.3 (2) 送审前使用的校验和预演命令，要求版本仍可编辑。给 prepare-listing.py 加 `--apply` 只更新 Mac 版文案和审核备注。新草稿须先为 Mac 的两种语言上传图片。重建网站时先生成 iPhone 页面，再将网站分支的暂存目录传给 site/build.py 的 `--site`。

```sh
python3 distribution/mac-app-store/prepare-listing.py --app 6844073233 --version 0.2.3 --check
python3 distribution/mac-app-store/publish.py --app 6844073233 --version 0.2.3 --build 2
```

With `--submit`, publish.py verifies the PKG, Mac record, reviewer notes and screenshot checksums, uploads the build, waits for processing, attaches it and requests review with automatic release. If the build already exists, it uses that build number to resume. If Apple has a committed upload but no visible build yet, check its status before retrying. It does not change territory settings or enter any filing number.

给 publish.py 加 `--submit` 将校验安装包、Mac 草稿、审核备注及截图校验和，上传并等待处理，关联构建后提交审核。已存在同号构建时从该构建继续。Apple 已收到上传但构建尚不可见时，脚本会阻止重复上传。本次设为审核通过后自动发布。脚本不会修改销售地区或填报备案号。
