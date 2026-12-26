# M0/M1 交接 · Architecture, provenance and Rust core kickoff

> 2026-12-21 更新。下文保留立项时的决策。当前代码使用 C ABI、独立的 Rust 应用层和 Apple 公共源码目录。后续工作以[分层约束](../../AGENTS.md)、[架构设计](../architecture/architecture.zh-CN.md)和[验证范围](platform-verification.md)为准。

**2026-12-06 · 规划 v2.0 升级并启动核心实现。** 项目由 `zwh42` 在独立仓库 [zwh42/LumaSway](https://github.com/zwh42/LumaSway) 维护，工作分支为 `main`。本轮已根据跨平台路线（macOS、iOS、Windows、Android）将核心引擎确定为纯 Rust 深度模块架构，选定自有代码许可为 **Apache-2.0**，并正式启动 T01b 到 T05 的 Rust Workspace 与 CLI/MCP 实现。

## 核心架构决策（v2.0 已锁定）

| 决策项 | 锁定方案 | 依据 |
| :--- | :--- | :--- |
| 项目自有许可 | `Apache-2.0`（根目录 [LICENSE](../../LICENSE)） | 兼容全部 `MIT OR Apache-2.0` 与 Apache-2.0 上游组件，专利条款明确，支持商业与跨平台分发。 |
| 核心语言与架构 | 纯 Rust 深度模块内核 + UniFFI 跨端壳 + 同源 Rust CLI/MCP | 支持 macOS/iOS 与未来 Windows/Android 共用同一套色彩科学、存储与校验引擎，见 [architecture.md](../architecture/architecture.md)。 |
| RAW 与多格式策略 | 纯 Rust 多格式 + `lightcraft-raw`（Apache-2.0）主路径 + 可选平台回退缝隙 | 规避 LibRaw/`rawler`（LGPL-2.1）静态链接风险；支持 JPEG/PNG/TIFF/WebP/BMP 与主流相机 RAW。 |
| AI 与 Agent 接入（重点持续维护） | 单源目录（`knowledge/provider-catalog.json`）驱动的多协议内核（OpenAI Chat Completions / Codex Responses SSE / Anthropic Messages），覆盖网页 OAuth PKCE、设备码订阅、官方 Coding Plan、开放平台 API、Ollama 及外部 Agent（CLI + MCP + Skill） | 复用 OpenCode、Kimi Code、ZCode、pi-mono、oh-my-pi 与 oh-my-opencode 实践；严格遵循厂商条款边界，按 30 天周期通过 `verify_provider_catalog.py` 持续维护。见 [AI 订阅与 Coding Plan 接入指南](../guides/ai-providers-and-subscriptions.zh-CN.md)。 |
| 目标受众体验 | 契约内置 Basic（白话提示/画面诊断/场景预设/整体强度）与 Pro（全参数/曲线/LUT/16位导出）双层，中英双语 | 降低爱好者上手门槛，同时不牺牲专业用户的可控性与效率。 |
| 系统版本基线 | 近一年现代系统：macOS 15+、iOS 18+、Windows 11+、Android 14+ | 不背负老旧系统兼容成本。 |

## 已就绪与推进中交付

| 任务 | 状态 | 产物与验收依据 |
| :--- | :--- | :--- |
| T01a · 仓库、许可与规划 v2.0 | 已完成 | [项目计划 v2.0](project-plan.zh-CN.md)、[架构设计](../architecture/architecture.md)、[LICENSE](../../LICENSE)、[RAW 样本清单](../../fixtures/raw-corpus.json)。 |
| T01b · 上游源码原样快照 | 进行中 | 从固定 SHA 原样导入 `spline.rs` 与 `lut.rs` 并更新 [UPSTREAM.lock.json](../../ThirdParty/UPSTREAM.lock.json)。 |
| T02–T05 · Rust 核心、CLI、MCP 与 Skill | 进行中 | `lumasway-contract`、`lumasway-color`、`lumasway-imaging`、`lumasway-store`、`lumasway-ai`、`lumasway-cli`（含 `mcp`）与 `skills/lumasway/SKILL.md`。 |

**English summary.** LumaSway v2.0 commits to an Apache-2.0, cross-platform Rust deep-module core targeting macOS, iOS, Windows, and Android, with a dual Basic/Pro bilingual UX, BYOK OpenAI-compatible AI, and native CLI, stdio MCP, and Agent Skill support. Implementation of the Rust workspace and CLI/MCP foundation is now underway.
