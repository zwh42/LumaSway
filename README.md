<p align="center">
  <img src="assets/brand/lumasway-icon.png" width="144" height="144" alt="LumaSway macOS App Icon" />
</p>

<h1 align="center">LumaSway · 弄影</h1>

<p align="center">
  <strong>Non-destructive RAW &amp; raster photo editor powered by a pure-Rust engine, an explainable Agent Studio, and a First-Principles Color Grading Handbook.</strong>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases"><img src="https://img.shields.io/github/v/release/zwh42/LumaSway?include_prereleases&style=flat-square&color=F59E0B&label=Release" alt="Latest Release" /></a>
  <a href="https://github.com/zwh42/LumaSway/actions/workflows/ci.yml"><img src="https://github.com/zwh42/LumaSway/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
  <a href="https://github.com/zwh42/LumaSway/actions/workflows/release-macos.yml"><img src="https://github.com/zwh42/LumaSway/actions/workflows/release-macos.yml/badge.svg" alt="Release macOS App" /></a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111114?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
  <img src="https://img.shields.io/badge/Core-Pure%20Rust%20%2B%20SwiftUI-EA580C?style=flat-square&logo=rust&logoColor=white" alt="Pure Rust + SwiftUI" />
  <img src="https://img.shields.io/badge/Automation-CLI%20%2B%20MCP%20%2B%20Skill-0D9488?style=flat-square" alt="CLI + MCP + Agent Skill" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache--2.0-2563EB?style=flat-square" alt="Apache-2.0 License" /></a>
  <a href="https://github.com/zwh42/LumaSway/stargazers"><img src="https://img.shields.io/github/stars/zwh42/LumaSway?style=flat-square&color=2DD4BF" alt="GitHub Stars" /></a>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases/latest"><strong>Download macOS App (.dmg)</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/guides/color-grading-first-principles.md"><strong>First-Principles Grading Guide</strong></a>
  &nbsp;·&nbsp;
  <a href="README.zh-CN.md"><strong>简体中文</strong></a>
  &nbsp;·&nbsp;
  <a href="docs/architecture/architecture.md"><strong>Architecture</strong></a>
</p>

---

## One Rust Engine. Three Audiences.

| Photography Enthusiasts | Pro Photographers | AI Agents (CLI & MCP) |
| :--- | :--- | :--- |
| Plain-language exposure & color diagnosis | **58 parametric controls** in Linear Rec.2020 + display domain | Deterministic `lumasway --json` CLI with exit codes `0..8` |
| **16 source-attributed styles** with 0–100% strength dial | 8-band HSL mixer, 3-way Color Grading, 4-channel monotonic curves | Native `lumasway mcp` stdio JSON-RPC 2.0 server |
| Dedicated **Agent Studio** (BYOK) with intent, rationale & toggles | Dehaze, Clarity, Texture, 3D `.cube` LUTs, Film Grain, Fade, Straighten | Bundled [Agent Skill](skills/lumasway/SKILL.md) grounded in First Principles |
| Non-destructive `.photoproj` bundles (originals never touched) | 32-bin RGB+Luma wave histogram & lossless 16-bit TIFF export | Idempotent `requestId` commits + CAS concurrency protection |

---

## Core Highlights

- **First-Principles Color Grading Guide (Humans + Agents):** Moves beyond blind presets by decomposing light physics, Weber-Fechner perception, Ansel Adams Zones, and Dominant/Focal/Subordinate color roles directly into exact LumaSway controls and guardrails ([English](docs/guides/color-grading-first-principles.md) · [简体中文](docs/guides/color-grading-first-principles.zh-CN.md)).
- **The macOS photo darkroom** opens photos and projects by drag and drop. Try it with the built-in *After the Rain* sample. Choose Follow System, Light or Dark in the Appearance toolbar menu. The app remembers the choice across launches and adapts the frosted sidebars and neutral canvas. Use split comparison (`\`). Press `⌘L` to toggle AI Colorist or `⌘,` to connect a model. During generation, one line below the prompt follows the latest output. The Basic, Pro, Presets and Scopes tabs include exposure controls, a color mixer, tone curves and broadcast scopes.
- Click **Crop** below the canvas to reframe, rotate in quarter turns and switch composition guides. Click **ⓘ** above the canvas to read or edit EXIF. [Controls and framing examples](docs/guides/crop-and-photo-info.md)
- **Zero-Lag Interactive Pipeline:** Off-main-thread `CoalescingRenderWorker`, isolated `CanvasFrameStore`, zero-copy `CGDataProvider` FFI transfer, 4096-entry sRGB LUT, and a 3-tier resolution pyramid deliver **`~4.8 ms` p50** (`768px` interactive scrub) and **`~11.5 ms` p50** (`1200px` hi-res) on Apple Silicon.
- **16 Source-Attributed Photography Styles:** Curated Film, Cinematic, Japanese, Landscape, and Monochrome recipes in [knowledge/grading-styles.json](knowledge/grading-styles.json) with explicit author/article/video citations powering both presets and AI RAG.
- **Multi-Protocol Subscriptions, Coding Plans & Privacy-First BYOK (Continuously Maintained):** Local editing, CLI, and MCP make zero network requests. Agent Studio and `lumasway` support browser PKCE / Device-Code web sign-in (ChatGPT Plus/Pro Codex, GitHub Copilot, Kimi Code, Qwen OAuth, OpenRouter), dedicated Coding Plans (GLM/Z.AI, MiniMax, Alibaba Bailian, Volcengine Ark), Open Platform APIs (OpenAI, Anthropic Console, Gemini, GLM, DeepSeek, MiniMax, Kimi, Ollama/custom), and an offline advisor (`mock`), all driven from [knowledge/provider-catalog.json](knowledge/provider-catalog.json) ([Guide](docs/guides/ai-providers-and-subscriptions.md)). Preview uploads require explicit opt-in and strip EXIF metadata.

---

## Install & Quick Start (macOS 15+ Apple Silicon)

Release downloads include the app in DMG and ZIP formats, a standalone CLI, and SHA-256 checksums. [Release history and changes](CHANGELOG.md)

To test the release build on GitHub, run `gh workflow run release-macos.yml --ref main -f verify_only=true`. This builds and checks the packages on the macOS 15 runner without publishing a release.

### Option 1: Download Prebuilt macOS Release

1. Download `LumaSway-<version>-macos-arm64.dmg` from [GitHub Releases](https://github.com/zwh42/LumaSway/releases/latest).
2. Drag `LumaSway.app` into `/Applications`.
3. For ad-hoc signed open-source builds, clear Gatekeeper quarantine once:
   ```sh
   xattr -cr /Applications/LumaSway.app
   ```
4. Optional: link the bundled CLI into your `PATH`:
   ```sh
   ln -sf /Applications/LumaSway.app/Contents/Helpers/lumasway /usr/local/bin/lumasway
   ```

### Option 2: Build from Source

Requires Rust (`cargo`, `rustc`) and Xcode / Swift 6 on macOS 15+.

```sh
# Run the full Rust test suite (color, contract, imaging, store, AI, CLI, MCP, FFI)
cargo test --workspace

# Build LumaSway.app (bundles AppIcon.icns and Contents/Helpers/lumasway CLI)
./scripts/build_macos_app.sh

# Run Swift FFI bridge tests & scrub benchmark, then launch the app
swift test --package-path Apps/Mac
open build/LumaSway.app
```

---

## iOS

Build the native iPhone app with the shared Rust engine and run its simulator tests. [iOS setup and testing](Apps/iOS/README.md) · [简体中文](Apps/iOS/README.zh-CN.md)

## Headless CLI & MCP Server

```sh
# Create a non-destructive project (original file stays read-only)
lumasway project create --input photo.jpg --project scene.photoproj --json

# Inspect recipe, 32-bin RGB+Luma histogram, percentiles, and diagnosis
lumasway inspect --project scene.photoproj --include-stats --json

# Run full read-only tonal, OKLab palette, harmony, zone Lab, skin, horizon, and broadcast scope analysis
lumasway analyze --project scene.photoproj --include-scopes --json
lumasway analyze --file photo.jpg --json

# Compare with a local reference photo (includes 6D radar, zone Lab ΔE00, and optional --samples regions)
lumasway compare --project scene.photoproj --reference reference.jpg --json

# Apply a curated style preset with 0..1 strength
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# Export a 16-bit TIFF with an embedded Display P3 ICC profile
lumasway export --project scene.photoproj --out final.tif --format tiff16 --color-space display-p3 --json
```

Use `inspect --include-exif` to read source photo tags. Use `ai plan --stream` to view live provider output on stderr while keeping the final JSON proposal on stdout. [Crop and EXIF command examples](docs/guides/crop-and-photo-info.md)

Add `lumasway mcp` to any MCP-compatible client:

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
| [First-Principles Grading Guide (EN)](docs/guides/color-grading-first-principles.md) / [简体中文](docs/guides/color-grading-first-principles.zh-CN.md) | **Flagship handbook for humans and AI Agents:** light physics, perceptual psychology, Ansel Adams zones, Dominant/Focal/Subordinate color roles, style-to-parameter decomposition, and Agent guardrails. |
| [AI Subscriptions & Coding Plans (EN)](docs/guides/ai-providers-and-subscriptions.md) / [简体中文](docs/guides/ai-providers-and-subscriptions.zh-CN.md) | **Continuously maintained pillar:** cross-ecosystem survey (OpenCode, Kimi Code, ZCode, pi, oh-my-pi, omo), browser PKCE & device-code sign-in, Coding Plan endpoints, policy advisories, and 30-day maintenance runbook ([catalog](knowledge/provider-catalog.json)). |
| [Grading Examples](docs/guides/grading-examples.md) / [简体中文](docs/guides/grading-examples.zh-CN.md) | 16 scene examples and four runnable exercises with original color charts. |
| [Grading Knowledge Base](knowledge/grading-styles.json) | 16 photography styles + methodology references with explicit copyright/source attribution, guidance, pitfalls, and per-action rationales. |
| [Thomas Chu course review](docs/guides/thomas-color-course-audit.md) | Source moments and exercises for all 45 paid lessons and the trailer, in Chinese and English. |
| [Software Architecture (EN)](docs/architecture/architecture.md) / [简体中文](docs/architecture/architecture.zh-CN.md) | Deep-module Rust workspace design, Linear Rec.2020 + display pipeline, hybrid RAW strategy, `.photoproj` protocol, and CLI/MCP contracts. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill with the First-Principles Decision Protocol for external AI agents driving `lumasway`. |
| [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Dual-audience scope, LightCraft reuse, BYOK & external Agent workflows, milestones, and acceptance gates. |
| [RAW Corpus & Metrics](docs/planning/raw-baseline.zh-CN.md) & [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and quantitative image quality metrics (CIEDE2000, PSNR, SSIM). |
| [Upstream Provenance](ThirdParty/README.md) & [UPSTREAM.lock.json](ThirdParty/UPSTREAM.lock.json) | Exact pinned commits, hashes, and imported pure-Rust files from LightCraft and craft-libs. |

---

## License & Provenance

- Original LumaSway code is licensed under the **Apache License 2.0** ([LICENSE](LICENSE)).
- Third-party attributions, license notices, and upstream provenance records live in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES), [ThirdParty/README.md](ThirdParty/README.md), and [knowledge/grading-styles.json](knowledge/grading-styles.json).
