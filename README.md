# LumaSway · 弄影

LumaSway is a cross-platform, non-destructive RAW and raster photo editor built on a pure-Rust core (Apache-2.0). Photographers who are new to color theory can diagnose photos, browse 16 source-attributed photography styles, or collaborate in the dedicated Agent Studio using their own API key (with explicit intent understanding, per-action rationale, and style citations). Pro photographers get 58 parametric controls (including Dehaze, Clarity, Texture, 8-band HSL mixer, 3-way color grading, 4-channel RGB+Master tone curves, film grain, fade, straighten, 3D `.cube` LUTs, and 16-bit TIFF export). External AI agents can drive the same local engine headlessly via the `lumasway` CLI, the `lumasway mcp` stdio server, and the bundled Agent Skill.

[简体中文](README.zh-CN.md) · [First-Principles Grading Guide](docs/guides/color-grading-first-principles.md) · [Architecture](docs/architecture/architecture.md) · [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md)

## Platform roadmap

- **Core engine & CLI/MCP:** Pure Rust (`crates/`), identical pixel output across macOS, iOS, Windows, and Android.
- **First target:** Apple Silicon macOS (macOS 15+) and native `lumasway` CLI / MCP.
- **Next targets:** iOS 18+, Windows 11+, Android 14+ via UniFFI over the shared Rust core.

## Quick start (macOS 15+)

```sh
# Run Rust tests (core, imaging, store, AI, CLI, MCP, FFI)
cargo test --workspace

# Build and launch the bilingual macOS SwiftUI app (bundles Helpers/lumasway CLI)
./scripts/build_macos_app.sh
open build/LumaSway.app
```

## Documentation and provenance

| Start here | What it contains |
| :--- | :--- |
| [First-Principles Grading Guide (EN)](docs/guides/color-grading-first-principles.md) / [简体中文](docs/guides/color-grading-first-principles.zh-CN.md) | **Flagship guide for both humans and AI Agents:** light physics, perceptual psychology, Ansel Adams zones, Dominant/Focal/Subordinate color roles, subjective-style-to-parameter decomposition, and deterministic Agent guardrails. |
| [Grading knowledge base](knowledge/grading-styles.json) | 16 photography styles + methodology references with explicit copyright/source attribution, color-grading guides, pitfalls, and per-action rationales for presets and AI RAG. |
| [Architecture](docs/architecture/architecture.md) | Deep-module Rust design (*A Philosophy of Software Design*), Linear Rec.2020 color pipeline, hybrid RAW strategy, UniFFI & CLI/MCP contract. |
| [Project plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Dual-audience scope, LightCraft reuse, BYOK & Agent workflows, milestones, and acceptance gates. |
| [Agent instructions](AGENTS.md) and [M0/M1 handoff](docs/planning/m0-handoff.md) | Working rules, locked decisions, and active implementation tasks. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill for external AI agents driving `lumasway` via CLI or MCP. |
| [Upstream provenance](ThirdParty/README.md) and [pinned manifest](ThirdParty/UPSTREAM.lock.json) | Exact LightCraft, craft-libs, and CLI-Anything revisions, hashes, and imported files. |
| [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) | Apache-2.0 license for LumaSway and third-party attributions. |
| [RAW corpus](docs/planning/raw-baseline.zh-CN.md) and [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and open-source quality metrics (CIEDE2000, PSNR, SSIM). |
