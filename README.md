# LumaSway · 弄影

**Cross-platform, non-destructive RAW and raster photo editor built on a pure-Rust core (Apache-2.0) with a first-principles color grading handbook, explainable Agent Studio, native macOS SwiftUI app, CLI, and stdio MCP server.**

English (default) · [简体中文](README.zh-CN.md) · [First-Principles Grading Guide](docs/guides/color-grading-first-principles.md) · [Architecture](docs/architecture/architecture.md)

---

## Why LumaSway

Most photo editors either hide everything behind opaque one-click filters or drop beginners into 60 unlabeled sliders without explaining why an adjustment works. LumaSway unifies three audiences on one deterministic Rust engine:

- **Photography Enthusiasts:** Plain-language photo diagnostics, 16 source-attributed photography style presets with a 0–100% strength dial, and a dedicated **Agent Studio** (BYOK) that explains how it understood your goal, cites color-grading sources, and lets you toggle individual operations before applying.
- **Pro Photographers:** 58 parametric controls in a Linear Rec.2020 + perceptual display pipeline, including Dehaze, Clarity, Texture, 8-band HSL mixer, 3-way Color Grading, 4-channel Master/R/G/B monotonic tone curves, 3D `.cube` LUTs, film grain, fade, straighten, 32-bin RGB+Luma wave histogram, and 16-bit TIFF export.
- **External AI Agents:** Deterministic headless automation via `lumasway --json` CLI, `lumasway mcp` (newline-delimited JSON-RPC 2.0 stdio server), and the bundled [Agent Skill](skills/lumasway/SKILL.md) grounded in the First-Principles Decision Protocol.

---

## Highlights

- **First-Principles Color Grading Guide (Humans + Agents):** Decomposes photo post-processing from light physics, Weber-Fechner perception, Ansel Adams Zones, and Dominant/Focal/Subordinate color roles all the way to exact LumaSway control IDs, numeric thresholds, and guardrails ([English](docs/guides/color-grading-first-principles.md) · [简体中文](docs/guides/color-grading-first-principles.zh-CN.md)).
- **Fast Native macOS App (macOS 15+):** 3-zone Zen x Pixelmator Pro darkroom layout with a dedicated left Agent Studio (`Cmd+L`), floating HUD canvas with split before/after comparison, and right Basic/Pro/Presets inspector. Powered by zero-copy `CGDataProvider` FFI transfer, an off-main-thread coalescing render worker, a 4096-entry sRGB LUT, and a 3-tier resolution pyramid (`~4.8 ms` p50 interactive `768px` scrub on Apple Silicon).
- **16 Source-Attributed Photography Styles:** Curated recipes across Film, Cinematic, Japanese, Landscape, and Monochrome categories in [knowledge/grading-styles.json](knowledge/grading-styles.json), with explicit author/article/video attribution and per-operation rationales driving both the preset gallery and AI RAG.
- **Non-Destructive & Cross-Platform by Design:** Originals are never modified. Edits live in portable `.photoproj` bundles with content-addressed LUTs, crash-safe atomic manifests, cross-process locking, and idempotent `requestId` commits. Pure-Rust crates (`crates/`) target macOS today and iOS 18+, Windows 11+, and Android 14+ next via FFI/UniFFI.
- **Privacy-First AI:** Local editing, CLI, and MCP make zero network requests. In-app BYOK supports OpenAI-compatible endpoints (OpenAI, GLM, DeepSeek, MiniMax, Kimi, OpenRouter, Ollama/custom) plus an offline deterministic advisor (`mock`). Sending a 1024px EXIF-stripped preview requires explicit user opt-in.

---

## Quick Start (macOS 15+, Apple Silicon)

### Prerequisites
- Rust toolchain (`cargo`, `rustc`)
- Xcode / Swift 6 toolchain (for the macOS SwiftUI app)

### Build & Run

```sh
# 1. Run the full Rust workspace test suite (color, contract, imaging, store, AI, CLI, MCP, FFI)
cargo test --workspace

# 2. Build the bilingual macOS SwiftUI app (bundles Contents/Helpers/lumasway CLI)
./scripts/build_macos_app.sh

# 3. Launch LumaSway.app
open build/LumaSway.app
```

### Headless CLI & MCP for External Agents

```sh
# Create a non-destructive project (original image stays untouched)
lumasway project create --input photo.jpg --project scene.photoproj --json

# Inspect current recipe, 32-bin histogram, percentiles, and automated diagnosis
lumasway inspect --project scene.photoproj --include-stats --json

# Apply a curated style preset with strength 0..1
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# Export 16-bit TIFF or web JPEG without modifying the original
lumasway export --project scene.photoproj --out final.tif --format tiff16 --json
```

Configure `lumasway mcp` in any MCP-compatible client:

```json
{
  "mcpServers": {
    "lumasway": {
      "command": "lumasway",
      "args": ["mcp"]
    }
  }
}
```

---

## Documentation Index

| Document | Audience & Contents |
| :--- | :--- |
| [First-Principles Grading Guide (EN)](docs/guides/color-grading-first-principles.md) / [简体中文](docs/guides/color-grading-first-principles.zh-CN.md) | **Flagship handbook for humans and AI Agents:** light physics, perceptual psychology, Ansel Adams zones, Dominant/Focal/Subordinate color roles, subjective-style-to-parameter decomposition, and deterministic Agent guardrails. |
| [Grading Knowledge Base](knowledge/grading-styles.json) | 16 photography styles and methodology references with explicit copyright/source attribution, guidance, pitfalls, and per-action rationales for presets and AI RAG. |
| [Software Architecture (EN)](docs/architecture/architecture.md) / [简体中文](docs/architecture/architecture.zh-CN.md) | Deep-module Rust workspace design, Linear Rec.2020 + display rendering pipeline, hybrid RAW strategy, `.photoproj` protocol, and CLI/MCP contracts. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill with the First-Principles Decision Protocol for external AI agents driving `lumasway` via CLI or MCP. |
| [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Dual-audience scope, LightCraft reuse, BYOK & external Agent workflows, milestones, and acceptance gates. |
| [Agent Instructions](AGENTS.md) & [M0/M1 Handoff](docs/planning/m0-handoff.md) | Repository conventions, locked decisions, and implementation provenance. |
| [RAW Corpus & Metrics](docs/planning/raw-baseline.zh-CN.md) & [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and quantitative image quality metrics (CIEDE2000, PSNR, SSIM). |
| [Upstream Provenance](ThirdParty/README.md) & [UPSTREAM.lock.json](ThirdParty/UPSTREAM.lock.json) | Exact pinned commits, hashes, and imported pure-Rust files from LightCraft and craft-libs. |

---

## License & Provenance

- Original LumaSway code is licensed under the **Apache License 2.0** ([LICENSE](LICENSE)).
- Third-party attributions, license notices, and upstream provenance records live in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES), [ThirdParty/README.md](ThirdParty/README.md), and [knowledge/grading-styles.json](knowledge/grading-styles.json).
