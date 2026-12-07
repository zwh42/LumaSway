# LumaSway Software Architecture · 弄影软件架构设计

[简体中文](architecture.zh-CN.md) · [Back to README](../../README.md) · [First-Principles Grading Guide](../guides/color-grading-first-principles.md) · [AI Subscriptions & Coding Plans](../guides/ai-providers-and-subscriptions.md)

**Version** 2.0 · **Date** 2026-12-06 · **License** Apache-2.0

This document defines the cross-platform software architecture of **LumaSway (弄影)**. It applies the principles of John Ousterhout's *A Philosophy of Software Design* (deep modules, information hiding, pulling complexity downward, defining errors out of existence, strategic design) alongside selective, license-audited reuse of pure-Rust imaging components from [LightCraft](https://github.com/storytold/lightcraft) (`MIT OR Apache-2.0`) and [craft-libs](https://github.com/storytold/craft-libs) (`MIT OR Apache-2.0`).

---

## 1. Architectural goals and constraints

1. **Cross-platform from day one.** Primary target is Apple Silicon macOS (recent OS floor: macOS 15+ / 26) and iOS (iOS 18+ / 26), with first-class architectural readiness for **Windows 11+** and **Android 14+**. Every piece of business logic, color science, project persistence, AI orchestration, and validation lives in a single **Rust workspace**. Platform apps are thin native UI shells.
2. **Deep modules over shallow wrappers.** Each crate exposes a small, stable interface backed by substantial implementation. Callers (SwiftUI, Kotlin/Compose, WinUI/Tauri, CLI, MCP) never reimplement parameter bounds, blending math, file locking, privacy scrubbing, or color-space conversions.
3. **Dual-audience UX built into the contract.** Enthusiasts who do not know photographic jargon adjust photos through natural-language AI intent, plain-language scene presets, human-readable bilingual hints, and an overall strength dial (`0..100%`). Pro photographers use full parametric controls, tone curves, 3D LUTs, clipping diagnostics, and lossless 16-bit export. Both views mutate the exact same versioned `EditRecipe`.
4. **Multi-protocol AI, Subscriptions, Coding Plans, and External Agents (Continuously Maintained Pillar):**
   - **In-app & CLI multi-protocol BYOK + Subscriptions:** Driven by a single declarative catalog ([knowledge/provider-catalog.json](../../knowledge/provider-catalog.json)) supporting three wire protocols (`OpenAiChatCompletions`, `OpenAiCodexResponses` SSE, `AnthropicMessages`), browser PKCE web sign-in (ChatGPT Plus/Pro Codex, OpenRouter), RFC 8628 Device Flow (GitHub Copilot with session-token exchange, Kimi Code, Qwen OAuth), official Coding Plans (GLM/Z.AI, MiniMax, Alibaba Bailian, Volcengine Ark), Open Platform APIs (OpenAI, Anthropic Console, Gemini, GLM, DeepSeek, MiniMax, Kimi, OpenRouter), and local Ollama. See [AI Subscriptions, Coding Plans, and Web Sign-In Guide](../guides/ai-providers-and-subscriptions.md).
   - **External Agent mode:** External coding or multimodal agents (including policy-restricted consumer subscriptions such as Anthropic Claude Pro/Max or Google Gemini CLI / Antigravity) drive LumaSway headlessly via `lumasway`, `lumasway mcp`, and `skills/lumasway/SKILL.md`.
5. **License cleanliness for commercial distribution.** Original LumaSway code uses **Apache-2.0**. Reused LightCraft / craft-libs modules are elected under **Apache-2.0** (never GPL/LGPL decoders such as LibRaw or `rawler`, never ArtCraft trademark assets, never non-OSI model weights).

---

## 2. Layered deep-module topology

```text
+---------------------------------------------------------------------------+
| Presentation & Automation Hosts (thin shells, zero imaging/store logic)   |
|  macOS SwiftUI   iOS SwiftUI   Windows UI   Android UI   lumasway CLI/MCP |
+---------------------------+-----------------------------------------------+
                            | UniFFI (Swift / Kotlin / C#) or direct Rust
+---------------------------v-----------------------------------------------+
| L3: lumasway-app (Session facade)          | lumasway-cli (clap + MCP)    |
+--------------------+-----------------------+----------------+-------------+
| L2: lumasway-store | L2: lumasway-ai                        |             |
|  .photoproj bundle |  OpenAI-compat client, privacy scrub,  |             |
|  CAS + requestId   |  prompt builder, JSON repair, mock AI  |             |
+--------------------+----------------------------------------+             |
| L1: lumasway-imaging                                                      |
|  Hybrid Decoder seam (pure-Rust RAW/raster + optional OS RAW/HEIC hook)   |
|  Scene-referred Linear Rec.2020 CPU reference + future wgpu GPU twin      |
|  Histogram, percentiles, clipping & plain-language photo diagnosis        |
+--------------------+------------------------------------------------------+
| L0: lumasway-color | L0: lumasway-contract                                |
|  MonotoneCurve     |  ControlCatalog (Basic + Pro, EN + zh-CN)            |
|  Lut3d (.cube)     |  EditRecipe, EditPlan (Set/Reset), Strength blending |
|  Rec.2020/sRGB/P3  |  SmartPreset catalog, ErrorCode, JSON Schema         |
|  Bradford WB       |                                                      |
|  CIEDE2000/SSIM    |                                                      |
+--------------------+------------------------------------------------------+
```

### Deep-module contract table

| Module | Layer | Public interface (small) | Hidden complexity (deep) |
| :--- | :--- | :--- | :--- |
| `lumasway-contract` | L0 | `catalog()`, `presets()`, `validate_plan()`, `apply_plan()`, `blend_plan()`, `canonical_hash()`, `json_schema()` | Bilingual labels/hints, Basic vs. Pro tiers, input applicability (RAW vs. raster), curve normalization rules, strength interpolation across scalar/curve/discrete/LUT controls |
| `lumasway-color` | L0 | `MonotoneCurve`, `Lut3d`, `ColorSpace`, `BradfordWb`, `display_transform()`, `ciede2000()`, `psnr_ssim()` | Fritsch-Carlson monotonic spline (ported from LightCraft), `.cube` parser & trilinear reference sampler (ported from craft-libs), Linear Rec.2020 ↔ sRGB / Display P3 matrices, highlight roll-off, perceptual evaluation metrics |
| `lumasway-imaging` | L1 | `decode()`, `analyze()`, `render()`, `export()` | Multi-format decoding (RAW + JPEG/PNG/TIFF/WebP/BMP + pluggable `PlatformDecoder` seam), EXIF orientation normalization, full Linear Rec.2020 develop pipeline, unsharp mask, crop/rotate, ICC tagging, CPU reference and future `wgpu` GPU twin parity |
| `lumasway-store` | L2 | `create()`, `open()`, `inspect()`, `import_lut()`, `apply_plan()`, `undo()`, `redo()`, `relink()` | `.photoproj` directory bundle, content-addressed LUT & history blobs, `fsync` + atomic `manifest.json` rename, cross-process lock, `requestId` idempotent replay prior to `baseRevision` CAS, read-only guard for newer unknown format versions |
| `lumasway-ai` | L2 | `provider_catalog()`, `propose_plan()`, `test_provider_connection()`, `AuthStore`, OAuth PKCE & Device Flow helpers | Single-source `provider-catalog.json`, 3 wire protocols (`OpenAiChatCompletions`, `OpenAiCodexResponses` SSE, `AnthropicMessages`), `0600` atomic `auth.json` store with automatic token refresh and Copilot session exchange, 1024px sRGB EXIF-stripped preview scrubbing, consent enforcement, structured JSON parsing with first-principles guardrails, offline diagnostic advisor |
| `lumasway-ffi` | L3 | `LumaSwaySession` (UniFFI object) | Cross-language async/sync marshaling for Swift (macOS/iOS), Kotlin (Android), and C#/C++ (Windows), panic boundary isolation |
| `lumasway-cli` | L3 | Subcommands + `--json` envelope + `lumasway mcp` stdio | `clap` CLI, stable exit codes `0..8` (`1` internal error), stdin `--plan -`, shell completions, MCP JSON-RPC 2.0 server |

---

## 3. Hybrid RAW and multi-format decoding strategy

### Why not LGPL/GPL decoders?

- `LibRaw` (LGPL-2.1/CDDL) and `rawler` (LGPL-2.1) introduce static-linking relink obligations on iOS and commercial single-binary desktop distributions.
- **LightCraft (`lightcraft-raw`, `MIT OR Apache-2.0`)** implements pure-Rust, `#![forbid(unsafe_code)]`, clean-room RAW decoders covering DNG (including Apple ProRAW LinearRaw + gain maps), Sony ARW, Canon CR2/CR3/CRW, Nikon NEF/NRW, Fujifilm RAF (Bayer & X-Trans), Panasonic RW2 / Leica RWL, Pentax PEF, and Olympus ORF, plus 52 fitted spectral camera color matrices (Apache-2.0 + CIE 1931 CC-BY-4.0 attribution).

### Two-tier `ImageDecoder` seam

1. **Tier 1 (Cross-platform Rust core, identical on macOS/iOS/Windows/Android):**
   - Standard raster formats: **JPEG, PNG, TIFF (8/16-bit), WebP, BMP, QOI** (and optional AVIF/JXL via `image` / `craft-image-codecs`).
   - RAW formats: Pure-Rust `lightcraft-raw` backend decoding sensor mosaic or LinearRaw into **Scene-Referred Linear Rec.2020 `f32`** buffers, with embedded-preview extraction when a proprietary compression variant is not yet supported.
2. **Tier 2 (Optional platform decoder adapter via trait seam):**
   - On macOS/iOS, an optional Apple adapter (`CIRAWFilter` / `ImageIO`) can handle proprietary compressions that Tier 1 marks as `EmbeddedPreview` (for example Nikon Z f HE or newly released cameras) and OS-native HEIC decoding without bundling HEVC patents in the Rust core.
   - On Windows/Android, WIC / Android `ImageDecoder` can fill the same HEIC/fallback slot.

### Runtime input classification

Every decoded image carries an explicit `InputClassification`:
- `MosaicRaw` — Bayer or X-Trans sensor data decoded by a RAW decoder (`decoder: "lightcraft-raw"` or `"apple-raw"`).
- `LinearRaw` — Demosaiced linear DNG (such as Apple ProRAW).
- `EmbeddedPreview` — Fallback preview extracted from a RAW container; export defaults to preview-only unless explicitly allowed.
- `Raster` — Display-referred JPEG, PNG, TIFF, WebP, HEIC, AVIF, etc.
- `Unverified` — Opened provisionally with explicit UI/CLI status badge.

---

## 4. Exact rendering order and color mathematics (v2)

Working color space is **32-bit floating-point Linear Rec.2020 (D65)**, matching LightCraft's scene-referred model and avoiding Display P3 clipping during grading.

1. Apply EXIF orientation and convert raster samples from their embedded RGB or grayscale ICC profile into Linear Rec.2020. Untagged raster images use sRGB. A malformed or unsupported embedded profile returns a decode error. RAW backends supply their own scene-referred working pixels.
2. **White balance:**
   - For RAW (`scene_referred == true`): Bradford chromatic adaptation from `wb.kelvin` (2000–12000 K) and `wb.tint` (-100..+100).
   - For raster (`scene_referred == false`): Relative `color.warmth` (-100..+100) and `color.tint` (-100..+100) via Bradford-scaled channel gains. Absolute Kelvin is never fabricated for JPEG/PNG.
3. **Linear exposure:** `rgb *= 2.0_f32.powf(light.exposure)` (`-5.0..+5.0` EV).
4. **Tone recovery and shaping (luminance-preserving in Linear Rec.2020):**
   - `light.highlights` (-100..+100) and `light.shadows` (-100..+100) modulate log-luminance masks smoothly without halos.
   - `light.whites` (-100..+100) and `light.blacks` (-100..+100) adjust upper and lower dynamic-range endpoints.
   - `light.contrast` (-100..+100) applies an S-curve pivoted around mid-grey (`0.18` in linear space).
5. **Color and detail:**
   - `color.vibrance` (-100..+100) boosts low-saturation chroma while protecting skin tones and near-gamut colors.
   - `color.saturation` (-100..+100) scales luminance-preserving chroma.
   - `detail.sharpness` (0..100) applies luminance-only unsharp masking in linear space to prevent chroma fringing.
6. **Display transform (RAW vs. raster split):**
   - For `scene_referred == true` (RAW): apply smooth filmic highlight roll-off (AgX / ACES-inspired soft shoulder) compressing values `> 1.0` smoothly into `[0, 1]` before gamut mapping to display sRGB/P3.
   - For `scene_referred == false` (JPEG/PNG/WebP/TIFF): bypass the filmic curve (preventing double tone-mapping) and apply soft gamut compression + sRGB OETF encoding directly into display `[0, 1]`.
7. **Display-domain master curve (`curve.master`):** Evaluate LightCraft's Fritsch-Carlson `MonotoneCurve` lookup table in display `[0, 1]` space. Identity curve (`[(0,0),(1,1)]`) strictly bypasses.
8. **Display-domain 3D LUT (`look.lut`):** Trilinear interpolation on `[0, 1]` display sRGB with `strength` (`0..1`) linear blend. Strength `0` strictly bypasses. GPU (`wgpu`) implementation must match CPU reference within `<= 0.002` max absolute channel error in display sRGB `[0, 1]`.
9. **Geometry (`geometry.rotate90`, `geometry.crop`):**
   - Apply `geometry.rotate90` (0, 90, 180, 270 clockwise) **first**.
   - Apply `geometry.crop` as normalized `[0, 1]` coordinates relative to the **post-`rotate90` upright image**.
10. Convert to the selected sRGB or Display P3 output space and resize if `--max-edge` is set. JPEG, PNG, TIFF, and WebP embed the matching ICC profile. TIFF writes three unsigned 16-bit samples per pixel and stores the profile in IFD tag 34675.

---

## 5. Enthusiast + Pro dual-layer UX model

To serve beginners without dumbing down the tool for pros, UX layering lives in `lumasway-contract`:

- **Basic mode (Enthusiast):**
  - **One-click Smart Diagnosis:** `lumasway-imaging::analyze()` computes brightness, contrast, clipping, and color cast and emits plain-language EN/zh-CN suggestions.
  - **Curated Presets (`SmartPreset`):** Readable mood/scene presets (Airy Daylight / 通透日系, Cinematic Cool / 电影冷调, Classic Film / 复古胶片, Soft Portrait / 柔和人像, High-Contrast B&W / 高反差黑白) with an instant **Strength (0–100%)** slider.
  - **Natural-language AI editing:** User writes "保住天空细节，画面通透一点"; AI outputs an `EditPlan` + bilingual explanation + live before/after split + global strength slider (`blend_plan`).
  - **Plain-language Basic sliders (`level: Basic`):** 6 core sliders (`Exposure / 画面明暗`, `Contrast / 明暗对比`, `Highlights / 压暗亮部`, `Shadows / 提亮暗部`, `Warmth / 冷暖色调`, `Vibrance / 色彩通透度`) with low/high endpoint labels and tooltips.
- **Pro mode:**
  - Expands all controls (`whites`, `blacks`, `wb.kelvin`, `wb.tint`, `saturation`, `curve.master` spline editor, `detail.sharpness`, `look.lut` 3D `.cube` manager, `geometry.crop`, `geometry.rotate90`, RGB histogram + clipping overlay, keyboard shortcuts, 16-bit TIFF export).
  - Every AI suggestion or preset is transparently visible as exact parameter values that pros can modify individually or undo atomically.

---

## 6. Concurrency, idempotency, and `.photoproj` protocol

A `.photoproj` project is a portable directory bundle:

```text
scene.photoproj/
├── manifest.json            # Atomic-replaced last on every commit
├── .lock                    # Advisory cross-process lock
├── history/
│   ├── rev-000000.json      # Immutable revision snapshot + requestId + payloadHash
│   └── rev-000001.json
├── assets/
│   ├── luts/<sha256>.cube   # Verified 3D LUTs, content-addressed
│   └── original/<file>      # Optional, only in portable mode
└── cache/                   # Rebuildable previews/stats, never authoritative
```

### Commit invariants (defining retry and crash errors out of existence)

1. Acquire exclusive advisory lock on `.photoproj/.lock`.
2. Look up `requestId` in committed history before checking `baseRevision`. Both the lookup and `history list` include revisions through `manifest.currentRevision`.
   - If found and canonical payload hash matches: return `applied: false, idempotentReplay: true, committedRevision, currentRevision` with exit code `0`.
   - If found and canonical payload hash differs: fail with conflict (`ERR_IDEMPOTENCY_CONFLICT`, exit code `6`).
3. **CAS check:** Verify `plan.baseRevision == manifest.currentRevision`; otherwise fail with `ERR_REVISION_CONFLICT` (exit code `6`).
4. Write and flush the revision and any new LUT blob, then write and flush `manifest.json.tmp`. Atomically replacing `manifest.json` commits the revision. If updating the manifest fails after the history file is written, a retry with the same `requestId` can commit the edit while its `baseRevision` is still current.
5. **Forward compatibility:** If `manifest.formatVersion > SUPPORTED_FORMAT_VERSION`, open strictly read-only (`readOnly: true` in `inspect`), refuse mutations with exit code `3`, and never overwrite the file.

---

## 7. Industry-standard CLI, MCP, and Agent Skill design

### Distribution and Keychain strategy

- **macOS:** Bundle the compiled `lumasway` binary inside `LumaSway.app/Contents/Helpers/lumasway` and install a symlink to `/usr/local/bin/lumasway` (matching VS Code, Ghostty, and Xcode CLI conventions). The GUI and bundled CLI share the signed package and `schemaVersion`. The App stores keys in Keychain. CLI connections use a provider-specific environment variable, a named credential reference, or a credential saved through stdin or OAuth.
- **Windows / Linux:** Single native `lumasway.exe` / `lumasway` binary linked against the exact same Rust crates.

### Machine contract

- `--json` outputs exactly one UTF-8 JSON object to `stdout`: `{"schemaVersion":1,"ok":true|false,"requestId":"...","result":...}` or `{"schemaVersion":1,"ok":false,"error":{"code":"...","message":"...","retryable":bool}}`. Diagnostics go to `stderr`.
- Stable exit codes: `0` success, `1` unexpected internal error, `2` invalid input/schema, `3` unsupported format/capability/read-only newer project, `4` auth/permission failure, `5` transient network/rate-limit error, `6` revision or idempotency conflict, `7` I/O or render failure, `8` privacy or media-consent policy refusal.
- **MCP server (`lumasway mcp`).** Newline-delimited JSON-RPC 2.0 over stdio with discovery, inspection, plan validation, editing, history and export. `compare_grading` and CLI `compare` share the same local sRGB render measurements for a current recipe, reference photo and optional unapplied plan, including Lab D65 readings for user-selected regions. [Reference grading guide](../guides/color-grading-first-principles.md#reference-grading)
- **Agent Skill (`skills/lumasway/SKILL.md`):** Ships in-repo so coding and multimodal agents discover exact commands, privacy flags, and recovery flows on first load.

---

## 8. Open-source testing and evaluation methodology

1. **Unit & math invariance:** Upstream Fritsch-Carlson spline vectors, 2³/17³/33³/65³ `.cube` LUT vectors, identity bypass assertions, non-destructive original SHA-256 invariance, concurrency/idempotency/crash-recovery tests.
2. **Multi-vendor CC0 RAW corpus (`fixtures/raw-corpus.json`):** Curated CC0 files from `raw.pixls.us` with verified SHA-256 across Sony ARW, Canon CR3, Fujifilm RAF (X-Trans), Nikon NEF (Lossless & HE), Olympus ORF, Apple ProRAW DNG, Google Pixel DNG, Hasselblad 3FR/DNG, and DJI DNG, fetched on demand via `scripts/fetch_raw_corpus.py`.
3. **Multi-format raster suite:** sRGB JPEG, Display P3 JPEG, EXIF-rotated portrait JPEG, no-ICC JPEG, 8/16-bit PNG, 16-bit TIFF, WebP, and malformed/corrupt files.
4. **Quantitative image quality metrics:** Built-in **CIEDE2000 ΔE** (ColorChecker Classic 24-patch accuracy & CPU/GPU parity), **PSNR**, and **SSIM** in `lumasway-color`, plus external benchmark compatibility with **MIT-Adobe FiveK** (general global/local retouching) and **PPR10K** (portrait/skin-tone fidelity).
5. **AI retouching benchmark:** 20 bilingual (10 EN + 10 zh-CN) intent prompts at fixed temperature; requires **20/20 mechanical schema/range validity** and **>= 18/20 photographer-verified directional accuracy**.
