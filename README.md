# LumaSway · 弄影

LumaSway is a cross-platform, non-destructive RAW and raster photo editor built on a pure-Rust core (Apache-2.0). Photographers who are new to color theory can diagnose photos, pick plain-language presets, or describe their intent to an AI model using their own API key; pro photographers get full parametric controls, monotonic tone curves, 3D `.cube` LUTs, and 16-bit TIFF export. External AI agents can drive the same local engine headlessly via the `lumasway` CLI, the `lumasway mcp` stdio server, and the bundled Agent Skill.

[简体中文](README.zh-CN.md) · [Architecture](docs/architecture/architecture.md) · [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md)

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
| [Architecture](docs/architecture/architecture.md) | Deep-module Rust design (*A Philosophy of Software Design*), Linear Rec.2020 color pipeline, hybrid RAW strategy, UniFFI & CLI/MCP contract. |
| [Project plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Dual-audience scope, LightCraft reuse, BYOK & Agent workflows, milestones, and acceptance gates. |
| [Agent instructions](AGENTS.md) and [M0/M1 handoff](docs/planning/m0-handoff.md) | Working rules, locked decisions, and active implementation tasks. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill for external AI agents driving `lumasway` via CLI or MCP. |
| [Upstream provenance](ThirdParty/README.md) and [pinned manifest](ThirdParty/UPSTREAM.lock.json) | Exact LightCraft, craft-libs, and CLI-Anything revisions, hashes, and imported files. |
| [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) | Apache-2.0 license for LumaSway and third-party attributions. |
| [RAW corpus](docs/planning/raw-baseline.zh-CN.md) and [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and open-source quality metrics (CIEDE2000, PSNR, SSIM). |
