# iOS 验证记录 · iOS verification

2026-12-06 · LumaSway iOS 0.1.0 · [中文运行说明](../../Apps/iOS/README.zh-CN.md) · [English setup](../../Apps/iOS/README.md)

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

## 文件 / Files

- [iOS 工程与构建配置 / iOS project and build configuration](../../Apps/iOS/project.yml)
- [SwiftUI 编辑器 / SwiftUI editor](../../Apps/iOS/Sources/EditorView.swift) · [项目存储入口 / Project library](../../Apps/iOS/Sources/ProjectLibrary.swift) · [Agent 状态 / Agent state](../../Apps/iOS/Sources/EditorModel.swift)
- [原生集成测试 / Native integration tests](../../Apps/iOS/Tests/EditorTests.swift) · [UI 测试 / UI tests](../../Apps/iOS/UITests/EditorUITests.swift)
- [相机接收 / Camera receiver](../../Apps/iOS/Sources/CameraPhotoReceiver.swift) · [相机选片 / Camera selection](../../Apps/iOS/Sources/CameraImportSheet.swift) · [相机集成测试 / Camera integration tests](../../Apps/iOS/Tests/CameraImportTests.swift) · [本地顾问用例 / Local advisor cases](../../Apps/iOS/Tests/AgentQualityTests.swift)
- [摄影复核打包 / Photographic review packager](../../scripts/package_ios_agent_review.py)
- [Rust FFI](../../crates/lumasway-ffi/src/lib.rs) · [本地 HTTP 替身 / Local HTTP substitute](../../scripts/test_ios_provider_stub.py)
