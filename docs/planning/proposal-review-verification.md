# 候选复测验收 · Proposal review checks

2026-12-21 · Apple Silicon · macOS 26.7.3 · Xcode 27.3 · iOS 27.2 Simulator

[使用说明](../guides/proposal-review.zh-CN.md) · [Guide](../guides/proposal-review.md) · [Offline replay](../../scripts/verify_proposal_review.py)

## 范围 · Scope

- 共享实现涉及 lumasway-imaging 的 grading_scope 和 photo_analysis/layout、lumasway-store 的 review、lumasway-ai 的 first_principles 和 lib、lumasway-ffi 的会话与头文件、lumasway-cli 的 main、compare、mcp 和 window。六组内置摄影任务更新于 knowledge/photo-skills.json。
- Mac and iPhone share RustEngineBridge, ProposalReview and PhotoSkillPicker. Mac integrates WindowAgent, AgentConnections, EditorViewModel, MainWorkspaceView and AgentStudioView. iPhone integrates EditorModel, ChatPanel and LearnLookSheet through project.yml. Tests cover e2e_cli_and_mcp, WindowReviewTests, EditorTests and EditorUITests. Documentation includes both READMEs, provider and grading guides, proposal review guides and the external skill.
- 窗口协作限定独立发行 Mac 的本机进程。iPhone 通过粘贴操作在当前照片上重建候选。系统剪贴板和点按界面没有 CLI 等价手势。CLI 与完整 MCP 使用操作对象和归一化坐标。项目级写入保持原接口。

## 复现 · Reproduction

```sh
cargo test --locked --workspace
cargo test --locked -p lumasway-imaging metal_detail_matches_cpu -- --ignored
LUMASWAY_RAW_CORPUS="$PWD/target/ios-raw-corpus" cargo test --locked -p lumasway-imaging raw_corpus_metadata_and_focus -- --ignored
cargo clippy --workspace --all-targets --locked -- -D warnings
MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --locked --release -p lumasway-ffi -p lumasway-cli
python3 scripts/verify_proposal_review.py
swift test --package-path Apps/Mac -c release
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
./scripts/build_macos_app.sh
```

The offline replay requires the release Mac library and CLI. Run EditorTests and the three EditorUITests below on an iOS 27 simulator after generating the project. The local run used the build-std toolchain via LUMASWAY_RUST_BIN and disabled simulator test parallelism.

## 观察 · Evidence

- Rust 工作区通过 274 项。另行运行真实 Metal 对照和 CC0 RAW 元数据及焦点测试，两项均通过。Clippy 通过，依赖 block 0.1.6 仍有将来版本兼容提示。
- **合成灰阶与回环替身**。221 × 128 灰阶 PNG，输入通道 0 至 220。固定回复曝光绝对目标 +1.20 EV。CLI 与原生 FFI 在初始版本都读到中位亮度 0.4314，近白 0%。在已应用 +1 EV 后都读到 0.5942、17.65%，目标仍为 +1.20 EV。四次替身响应。两端均未把 +0.20 EV 的增量反转成降亮。
- **同图对照**。rainy-street.jpg，中心 color 保护点，+3 EV。CLI、MCP 和 Mac FFI 的 JSON 值完全一致。近白约 0.0053% → 53.2792%，中心 ΔE00 27.27，要求曝光和保护点确认。已有裁切、主曲线、1D LUT 和 −0.4 EV 的版本再次复测，CLI 与 FFI 一致。成片分析的 overClipRatio 未用于替代近白。
- **Offline rules**. The 20 English and Chinese cases in fixtures/ios/agent-quality-cases.json generated valid first and second proposals with the mock profile. Each case also ran a local review at strength 0.8. The final revision remained zero. The lower-strength first preview and full-strength second proposal can have different warnings. This is a mechanical regression test. It does not score photographic direction or model improvement.
- **Mac**. 174 release tests passed. A real CLI and MCP client exercised the editor model with its demo project. Invalid code, wrong asset, staged preview, strength change, pending approval without writing, revocation, one-shot delivery, high-impact confirmation and one-step undo were covered.
- **iPhone 模拟器**。EditorTests 79 项中 63 通过、16 项条件跳过。包含雨夜图中心保色点与 +3 EV、指定曝光微调、关闭附图、强度变动使确认失效、粘贴操作重绑照片和恢复初稿。另有 testLocalAgentCandidateAndManualHandoff、testProtectionPointsAreLocal、testSkillDraftDoesNotSend 三项 UI 测试通过。
- **未验证**。没有发起付费请求、实机 iPhone 测试、商店发布或摄影者盲评。模型微调的目标范围是用户指令，返回操作需复核。未将离线合法率折算为真实模型方向通过率。
