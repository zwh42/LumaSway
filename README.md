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

## Built for photography enthusiasts

LumaSway is designed for people between casual shooters and working photographers. Review a shoot, choose what to edit, and refine the result with optional detailed controls. Travel, landscape, street, architecture, and still life guide the design. Professional catalog management and portrait retouching are outside product scope. [Product scope](docs/planning/project-plan.zh-CN.md#scope)

| Quick adjustments | Detailed controls | Agent access (CLI & MCP) |
| :--- | :--- | :--- |
| Plain-language exposure & color diagnosis | **63 shared controls** for grading, geometry and EXIF | Deterministic `lumasway --json` CLI with exit codes `0..8` |
| **48 source-attributed styles** with 0–100% strength dial | 8-band HSL mixer, 3-way Color Grading, 4-channel monotonic curves | Native `lumasway mcp` stdio JSON-RPC 2.0 server |
| Dedicated **Agent Studio** (BYOK) with intent, rationale & toggles | Dehaze, Clarity, Texture, 1D/3D LUTs, grayscale masks, Film Grain, Fade, Straighten | Bundled [Agent Skill](skills/lumasway/SKILL.md) grounded in First Principles |
| Non-destructive `.photoproj` bundles (originals never touched) | 32-bin RGB+Luma wave histogram & lossless 16-bit TIFF export | Idempotent `requestId` commits + CAS concurrency protection |

---

## Core Highlights

[Studio tools](docs/guides/studio-tools.md) covers EXIF filtering, comparison, reference matching, point colors, local layers, optics and ICC proofing.

- **First-Principles Color Grading Guide (Humans + Agents):** Moves beyond blind presets by decomposing light physics, Weber-Fechner perception, Ansel Adams Zones, and Dominant/Focal/Subordinate color roles directly into exact LumaSway controls and guardrails ([English](docs/guides/color-grading-first-principles.md) · [简体中文](docs/guides/color-grading-first-principles.zh-CN.md)).
- **Import photos on Mac.** The library opens in **All Photos**. Choose **Import Photos…** or drop photos or folders into the library. Originals stay in place. Press ⇧⌘L for **Imported Photos**. Apple Vision groups photos by subject on this Mac. A photo can appear in both Street and Architecture.
- **Pick photos to edit.** Choose **Review** (⇧⌘I) to browse the current collection or search results with ← / →. Press Esc to return to the same grid and show the sidebar. Click the heart or press `P` to add a photo to **Picks** or remove it. Double-click an available photo in any collection to edit it. Enter from **Picks** to limit the filmstrip to your picks.
- **Compare shots.** Check **Focus & RGB Histogram** at the bottom to see each preview’s red, green and blue channels at the lower left and a square at the recorded camera focus point, if available. Large previews also show sharpness and camera settings. When at least two frames in a group have measurements, LumaSway suggests a frame and explains why.
- **[Select multiple photos and use shortcuts.](docs/guides/mac-darkroom.md#selection)** In the library grid, Shift-click for a range, ⌘-click to add or remove a photo, or use ⌘A or Ctrl+A for all filtered results. Press 4 to give the selection four stars, then ⌘D to deselect. With one photo selected, ⇧P picks it and advances. See the **Review** and **Studio** menus for shortcuts.
- **Zoom and mark.** Hold Command or Control and scroll to zoom. Press ⌘0 to reset. The trash button, five stars and heart scale with the photos. Click a star or press `1–5` to rate. Press `0` to clear ratings. The sidebar filters by exact rating. Press `Delete` or `X` to toggle a deletion mark for this session. **Marked for Deletion** stays in the sidebar with a count of 0 when empty. Click **Delete All** or press ⌘Delete to review all originals and paired files before confirming. [Review and file actions](docs/guides/mac-darkroom.md#review)
- **Open Photo** (⌘O) lets you edit a single photo without importing it. For a photo in **Not Imported**, the first pick, rating or deletion mark adds its location to the library and preserves your edits. You can also choose **Add to Library** to start classification.
- **Import from a card.** Choose **Card & Folder Import** from **Open** or **File** to group bursts and similar photos, pair RAW and JPEG files, or press `C` to compare shots with a pinned reference. Use `P` (Keep), `X` (Skip) and `U` (Pending) to decide what to import. To work after ejecting a card, choose the local copy option in **Review Import…**. Use hearts in the library to pick photos for editing. CLI and MCP also support grouping and copying. [Research and shortcuts](docs/planning/batch-import-culling-design.md#capture-one-culling)
- **The macOS photo darkroom** supports drag and drop and recent projects. Choose **Open → Open Sample Photo** to try *After the Rain*, switch between Basic and Pro with ⌘1 / ⌘2, or press ⌘3 to preview and favorite looks on your photo. Hold to see the original, double-click to zoom into a detail and use ⌥⌘I to hide the inspector. Click **Agent** below History on the right or press ⌘L to open AI Studio. Use ⌘, to connect a model. Adjust strength and review operations before applying or discarding a proposal. ⌘8 previews history and ⌘E exports a saved revision. Choose appearance and language from More. [Controls and export examples](docs/guides/mac-darkroom.md) · [Research and plan](docs/planning/macos-studio-plan.md)
- Click **Crop** below the canvas to reframe, rotate in quarter turns and switch composition guides. Open **Photo Info** at the bottom left of the large view for metering, exposure and camera AF coordinates when available. Click **ⓘ** above the canvas to read or edit EXIF. [Controls and framing examples](docs/guides/crop-and-photo-info.md)
- **Zero-Lag Interactive Pipeline:** Off-main-thread `CoalescingRenderWorker`, isolated `CanvasFrameStore`, zero-copy `CGDataProvider` FFI transfer, 4096-entry sRGB LUT, and a 3-tier resolution pyramid deliver **`~4.8 ms` p50** (`768px` interactive scrub) and **`~11.5 ms` p50** (`1200px` hi-res) on Apple Silicon.
- **48 built-in presets** cover film, cinema, Japanese styles, landscapes, monochrome, streets and architecture, travel, portraits, night scenes, and food and still life. Try [Blue Hour, Window Table or Cyanotype](docs/guides/color-grading-first-principles.md#scene-presets). The gallery and AI advisor use the same [recipes and references](knowledge/grading-styles.json). Click a preset’s info button for tutorials and community sources. LumaSway developed the settings independently.
- **Make a preset** with the Agent robot (⌘L). Drop in two versions of one photo or paste editing steps in Chinese or English. Preview the estimate locally, choose adjustments and save to My Presets. After applying, click **Fine-tune** next to an adjustment to edit its value.
- **Import looks** in Presets (⌘3). Convert compatible global settings from XMP, ACV or PP3. Use a CUBE, 3DL, CSP or Hald CLUT PNG table and a grayscale PNG/TIFF mask. [Format limits and hands-on examples](docs/guides/portable-looks.md)
- **[Models and external agents](docs/guides/ai-providers-and-subscriptions.md)**. Press ⌘L on Mac to choose a local model, provider API, OpenRouter sign-in or compatible endpoint. Copy a limited MCP configuration for CC Switch or use the offline ACP tutorial parser. Community OAuth and coding plans without established rights for photo editing are advisory entries only.

---

## Install & Quick Start (macOS 15+ Apple Silicon)

The [Mac App Store configuration](distribution/mac-app-store/README.md) uses the offline photo advisor and sandboxed files. The following downloads include external model connections and the CLI.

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
# Read original camera settings and available AF coordinates
lumasway photo-info photo.jpg --json

# Create a non-destructive project (original file stays read-only)
lumasway project create --input photo.jpg --project scene.photoproj --json

# Inspect recipe, 32-bin RGB+Luma histogram, percentiles, and diagnosis
lumasway inspect --project scene.photoproj --include-stats --json

# Run full read-only tonal, OKLab palette, harmony, zone Lab, skin, horizon, and broadcast scope analysis
lumasway analyze --project scene.photoproj --include-scopes --json
lumasway analyze --file photo.jpg --json

# Compare with a local reference photo (includes 6D radar, zone Lab ΔE00, and optional --samples regions)
lumasway compare --project scene.photoproj --reference reference.jpg --json

# Preview a written tutorial without committing
lumasway preset learn --project scene.photoproj --text 'Exposure +0.3, Highlights -25' --out lesson.json --json
lumasway preview --project scene.photoproj --plan lesson.json --strength 0.7 --out trial.png --json

# Apply a curated style preset with 0..1 strength
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# Scan an SD card or shoot folder, group per shutter burst (Sony MakerNote + timing/visual) with local quality triage, regroup, and copy
lumasway ingest scan --source /Volumes/SDCARD --preset burst-sessions --out catalog.json --json
# Scan only selected files. Include both members to pair a RAW and JPEG.
lumasway ingest scan --source ./shoot --file A.ARW --file A.JPG --file B.JPG --fast --json
# macOS only. Group by metadata and read thumbnails for subject labels.
lumasway ingest scan --source ./shoot --fast --classify --json
lumasway ingest regroup --catalog catalog.json --preset tight --out tight.json --json
# Keep group membership and refresh quality findings and recommended covers
lumasway ingest regroup --catalog tight.json --preserve-groups --out reviewed.json --json
# Check group covers and inspect sharpness and exposure for measured photos
jq '.groups[] | select(.itemIds | length > 1) | {itemIds, recommendedCoverId}' reviewed.json
jq '.items[] | select(.fingerprint.hasVisualFeatures) | {id, displayName, sharpness: .fingerprint.sharpnessScore, focus: .triage.focusRoiSharpness, focusExposure: .triage.focusExposure, groupRelativeSharpness: .triage.groupRelativeSharpness}' reviewed.json
lumasway ingest copy --catalog tight.json --dest ~/Pictures/Shoot --layout by-date-and-group --scope all --json

# Export a 16-bit TIFF with an embedded Display P3 ICC profile
lumasway export --project scene.photoproj --out final.tif --format tiff16 --color-space display-p3 --json
```

For MCP, call `ingest_scan_and_group` with `{"source":"./shoot","selectedFiles":["A.ARW","A.JPG","B.JPG"],"metadataOnly":true}`. Each file must be directly inside the source directory, just as with CLI `--file`. Omit the list to scan the folder or pass an empty array for zero photos.

Even metadata-only groups can have a cover ID. The library shows a recommendation only when `fingerprint.hasVisualFeatures` is `true` for the cover and at least one other frame in the group. CLI and MCP leave the Mac library alone and never delete originals. For automation, create a separate manifest. If the photo you want has ID `photo-00001` in `tight.json`, save `[{"itemId":"photo-00001","flag":"picked","rating":4}]` as `picks.json` and run `lumasway ingest copy --catalog tight.json --decisions picks.json --scope picked-only --reference-only --dest ./review --json`. MCP’s `ingest_copy_batch` rescans the source folder. Use IDs from a fresh full scan of that folder in `decisions` and set `"scope":"picked-only"` and `"referenceOnly":true`. Both commands write a manifest and leave the originals and Mac library untouched.

To classify subjects on macOS, use `--classify` or call `ingest_scan_and_group` with `{"source":"./shoot","metadataOnly":true,"classify":true}`. Both options default to off. Keep the packaged `lumasway-scenes` helper beside `lumasway`. The app build script creates both. Each readable result has an `items[].scenes` array such as `["street","architecture"]`. An empty array means no confident match. The field is absent if analysis was skipped or unavailable for that photo.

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
| [Native UI design system](DESIGN.md) | Layout and interaction on macOS and iPhone. [Mac palette, symbols and image data](docs/planning/macos-studio-plan.md#mac-ui-rules) · [UI checks](docs/planning/macos-ui-verification.md#mac-style-checks) · [Design references](ThirdParty/README.md) |
| [First-Principles Grading Guide (EN)](docs/guides/color-grading-first-principles.md) / [简体中文](docs/guides/color-grading-first-principles.zh-CN.md) | **Flagship handbook for humans and AI Agents:** light physics, perceptual psychology, Ansel Adams zones, Dominant/Focal/Subordinate color roles, style-to-parameter decomposition, and Agent guardrails. |
| [AI connection guide](docs/guides/ai-providers-and-subscriptions.md) / [简体中文](docs/guides/ai-providers-and-subscriptions.zh-CN.md) | [Research](docs/research/agent-integrations.md) on vendor SDKs, terms, credential handling, CC Switch, MCP and ACP. |
| [Photo Info and editable presets](docs/guides/portable-looks.md) / [简体中文](docs/guides/portable-looks.zh-CN.md) | Learn from a photo pair or text, import XMP or curves, and use LUTs and masks. Includes CLI and MCP exercises. |
| [Grading Examples](docs/guides/grading-examples.md) / [简体中文](docs/guides/grading-examples.zh-CN.md) | 16 scene examples and four runnable exercises with original color charts. |
| [Grading Knowledge Base](knowledge/grading-styles.json) | Settings, use cases, pitfalls, references and methodology for all 48 presets. |
| [Thomas Chu course review](docs/guides/thomas-color-course-audit.md) | Source moments and exercises for all 45 paid lessons and the trailer, in Chinese and English. |
| [Batch SD Card Import & Non-LLM Culling (EN)](docs/planning/batch-import-culling-design.md) / [简体中文](docs/planning/batch-import-culling-design.zh-CN.md) | Capture One culling research, LumaSway’s enthusiast workflow, local grouping, and CLI/MCP contracts. |
| [Software Architecture (EN)](docs/architecture/architecture.md) / [简体中文](docs/architecture/architecture.zh-CN.md) | Deep-module Rust workspace design, Linear Rec.2020 + display pipeline, hybrid RAW strategy, `.photoproj` protocol, and CLI/MCP contracts. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill with the First-Principles Decision Protocol for external AI agents driving `lumasway`. |
| [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Product audience and scope, LightCraft reuse, BYOK and Agent workflows, milestones, and acceptance gates. |
| [RAW Corpus & Metrics](docs/planning/raw-baseline.zh-CN.md) & [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and quantitative image quality metrics (CIEDE2000, PSNR, SSIM). |
| [Upstream Provenance](ThirdParty/README.md) & [UPSTREAM.lock.json](ThirdParty/UPSTREAM.lock.json) | Exact pinned commits, hashes, and imported pure-Rust files from LightCraft and craft-libs. |

---

## License & Provenance

- Original LumaSway code is licensed under the **Apache License 2.0** ([LICENSE](LICENSE)).

### Reference projects

- [Phos](https://zenodeng.com/) by Zeno ([pinned 5.0.2 source](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04), MIT) informed thumbnail scheduling, XMP merging, reference matching, point color, composite masks and ICC soft proofing. See [implementation coverage and verification](docs/planning/studio-parity-verification.md).
- The macOS culling workflow draws on Anicrop Studio for eye close-ups and camera AF overlays, and on Sift for multi-pane comparison and fast preview navigation. The single-photo entry and keyboard browsing draw on Flipic Lens. [Anicrop Studio by R4ksh4](https://github.com/R4ksh4/AnicropStudio) · [Sift by kinyokun](https://github.com/kinyokun/sift) · [Flipic Lens by xmasdong](https://github.com/xmasdong/flipic)
- Third-party attributions, license notices, and upstream provenance records live in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES), [ThirdParty/README.md](ThirdParty/README.md), and [knowledge/grading-styles.json](knowledge/grading-styles.json).
