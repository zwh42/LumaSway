# LumaSway Software Architecture · 弄影软件架构设计

[简体中文](architecture.zh-CN.md) · [Back to README](../../README.md) · [First-Principles Grading Guide](../guides/color-grading-first-principles.md) · [AI Subscriptions & Coding Plans](../guides/ai-providers-and-subscriptions.md)

**Updated** 2026-12-21 · **License** Apache-2.0

This document defines the cross-platform software architecture of **LumaSway (弄影)**. It applies the principles of John Ousterhout's *A Philosophy of Software Design* (deep modules, information hiding, pulling complexity downward, defining errors out of existence, strategic design) alongside selective, license-audited reuse of pure-Rust imaging components from [LightCraft](https://github.com/storytold/lightcraft) (`MIT OR Apache-2.0`) and [craft-libs](https://github.com/storytold/craft-libs) (`MIT OR Apache-2.0`).

---

## 1. Architectural goals and constraints

1. **Cross-platform from day one.** Primary target is Apple Silicon macOS (recent OS floor: macOS 15+ / 26) and iOS (iOS 27+), with first-class architectural readiness for **Windows 11+** and **Android 14+**. Every piece of business logic, color science, project persistence, AI orchestration, and validation lives in a single **Rust workspace**. Platform apps are thin native UI shells.
2. **Deep modules over shallow wrappers.** Each crate exposes a small, stable interface backed by substantial implementation. Callers (SwiftUI, Kotlin/Compose, WinUI/Tauri, CLI, MCP) never reimplement parameter bounds, blending math, file locking, privacy scrubbing, or color-space conversions.
3. **Dual-audience UX built into the contract.** Enthusiasts who do not know photographic jargon adjust photos through natural-language AI intent, 100 built-in presets, human-readable bilingual hints, and an overall strength dial (`0..100%`). Pro photographers use full parametric controls, tone curves, 1D/3D LUTs, adjustment masks, clipping diagnostics, and lossless 16-bit export. Both views mutate the exact same versioned `EditRecipe`.
4. **Model and external agent permissions**
   - The [provider catalog](../../knowledge/provider-catalog.json) separates available connections from advisory entries. The editor supports catalog-approved API profiles, OpenRouter browser authorization, the offline advisor, local models and trusted custom endpoints. See [authorization research](../research/agent-integrations.md).
   - `lumasway mcp --catalog-only` exposes controls, presets and text parsing. The limited `lumasway acp` agent accepts text lessons only. Neither entry requires model credentials. The full `lumasway mcp` service supports project writes in trusted environments. Mac validates pasted adjustments against the active asset and revision before preview and commit.
5. **License cleanliness for commercial distribution.** Original LumaSway code uses **Apache-2.0**. Reused LightCraft / craft-libs modules are elected under **Apache-2.0** (never GPL/LGPL decoders such as LibRaw or `rawler`, never ArtCraft trademark assets, never non-OSI model weights).

---

## 2. Layered deep-module topology

```text
 macOS + iOS          Android / Windows (planned)     CLI / MCP
      |                         |                        |
 Apple/Shared/Bridge      native bindings                 |
      +----------- C ABI -------+                        |
                   |                                     |
              lumasway-ffi                         lumasway-cli
                   |                                     |
                   +----------- lumasway-app ------------+
                                  Session
                            preview_plan / analyze_project
                                     |
           lumasway-ai --------> lumasway-store
                |                    |
                +----------> lumasway-imaging
                              /            \
                     lumasway-color    lumasway-contract
```

### Ownership and integration

The diagram traces the editing path. Both adapters can also call standalone operations and the optional AI module. The offline [application layer](../../crates/lumasway-app/src/lib.rs) has no provider dependency. CLI and MCP can preview a snapshot without creating a persistent session. Swift owns an opaque [Session](../../crates/lumasway-app/src/session.rs) through the [C ABI](../../crates/lumasway-ffi/include/lumasway_ffi.h). A session keeps the original, working copy, scrub preview and statistics. Preview checks asset identity and revision before blending. The store repeats its checks under lock and handles request replay on commit.

[Shared Apple sources](../../Apps/Apple/Shared) compile in both app targets. SwiftPM follows the `Shared` directory link under LumaSwayCore. The iOS and Mac App Store XcodeGen projects include the shared directory directly. Only Bridge files call C. Views own presentation, Security owns Keychain access, and app targets own navigation, system permissions and distribution policy. Enforce provider restrictions at the engine boundary as well as in the interface.

### Adding a native host

1. Start with the [safe Rust tests](../../crates/lumasway-app/tests/workflows.rs). Add bindings and OS access under `Apps/Android` or `Apps/Windows`. JNI, Windows packaging and both native UIs remain future work.
2. Prefer shared raster decoding. Supply oriented Linear Rec.2020 RGBA32F for native inputs. Preserve the [decoder identity](../../crates/lumasway-imaging/src/platform_frame.rs), classification and dimensions across reopen. Transfer a portable project including its original. When the decoder is unavailable, preserve the project and offer export on the original host.
3. Release ordinary strings, secrets, RGBA buffers and sessions with their respective ABI functions. Retain callback contexts through synchronous return. Verify layout, null handling, cancellation, errors and matching results on the same photo. The automated symbol inventory checks names only. Compilation, linking and runtime tests provide separate evidence.

[Project rules](../../AGENTS.md) · [Dependency checks](../../scripts/verify_architecture.py) · [Platform verification](../planning/platform-verification.md)

### Deep-module contract table

| Module | Layer | Public interface (small) | Hidden complexity (deep) |
| :--- | :--- | :--- | :--- |
| `lumasway-contract` | L0 | `control_catalog()`, `smart_presets()`, `validate_plan()`, `apply_plan_with_strength()`, `schema_document()` | Bilingual labels, RAW and raster applicability, XMP/ACV/PP3 conversion, preset snapshots and interpolation of numbers, curves, LUT strength and discrete selections |
| `lumasway-color` | L0 | `MonotoneCurve`, `Lut3d`, `TargetColorSpace`, `linear_rec2020_to_display()`, `ciede2000_lab()` | Fritsch-Carlson curves derived from LightCraft, 3D Cube sampling derived from craft-libs, per-channel 1D interpolation, Rec.2020, sRGB and Display P3 transforms |
| `lumasway-imaging` | L1 | `decode_file()`, `read_photo_metadata()`, `learn_look()`, `analyze_image()`, `render_cpu()`, `export_image()` | Capture data and AF coordinates, oriented raster decoding and optional RAW adapter, paired photo fitting, CPU pipeline, mask blending, geometry and ICC tagging |
| `lumasway-store` | L2 | `create()`, `open()`, `inspect()`, `import_lut()`, `import_mask()`, `render_assets()`, `apply_plan()`, `undo()`, `redo()` | Content-addressed LUTs and masks, immutable revisions, atomic manifest update, cross-process locks, request replay, revision checks and newer-format protection |
| `lumasway-ai` | L2 | `provider_catalog()`, `propose_plan()`, `test_provider_connection()`, `AuthStore`, OpenRouter PKCE and local discovery | Single-source `provider-catalog.json`, 3 wire protocols (`OpenAiChatCompletions`, `OpenAiCodexResponses` SSE, `AnthropicMessages`), `0600` atomic `auth.json` store with automatic token refresh and Copilot session exchange, 1024px sRGB EXIF-stripped preview scrubbing, consent enforcement, structured JSON parsing with first-principles guardrails, offline diagnostic advisor |
| `lumasway-app` | L3 | `Session`, `preview_plan()`, `analyze_project()` | Cached previews, verified project copies and snapshot-based workflows |
| `lumasway-ffi` | Adapter | Opaque `LumaSwaySession *` | C buffers, synchronous callbacks, error and panic boundaries |
| `lumasway-cli` | Adapter | Subcommands + `--json` envelope + `lumasway mcp` stdio | `clap` CLI, stable exit codes `0..8` (`1` internal error), stdin `--plan -`, shell completions, MCP JSON-RPC 2.0 server |

---

[Style comparisons](../guides/style-review.md) run through the safe application layer using the saved recipe and session preview pyramid. Imaging owns measurements and mask checks. The two synchronous C calls `lumasway_session_style_review_json` and `lumasway_mask_quality_json` return owned JSON. Apple apps retain local statistics and rankings. The CLI and full MCP return those values to the caller. Neither operation changes the recipe format.

## 3. Hybrid RAW and multi-format decoding strategy

### Why not LGPL/GPL decoders?

- `LibRaw` (LGPL-2.1/CDDL) and `rawler` (LGPL-2.1) introduce static-linking relink obligations on iOS and commercial single-binary desktop distributions.
- **LightCraft (`lightcraft-raw`, `MIT OR Apache-2.0`)** implements pure-Rust, `#![forbid(unsafe_code)]`, clean-room RAW decoders covering DNG (including Apple ProRAW LinearRaw + gain maps), Sony ARW, Canon CR2/CR3/CRW, Nikon NEF/NRW, Fujifilm RAF (Bayer & X-Trans), Panasonic RW2 / Leica RWL, Pentax PEF, and Olympus ORF, plus 52 fitted spectral camera color matrices (Apache-2.0 + CIE 1931 CC-BY-4.0 attribution).

### Decoding and capture metadata

The [Rust decoder](../../crates/lumasway-imaging/src/lib.rs) reads JPEG, PNG, TIFF, WebP, BMP and QOI. A RAW path first tries a supplied `RawDecoder`. If only the raster fallback succeeds, the result is labeled `EmbeddedPreview`. Unsupported RAW data returns a decode error. The direct Mac distribution ships `lumasway-decode` beside the CLI for system-supported RAW and HEIC in the CLI and MCP. Copying just the CLI limits format support to Rust decoders. The helper shares `ApplePhotoSource` with Mac and streams extended-linear Rec.2020 floats over a local pipe. The LightCraft capabilities above describe an upstream candidate.

`InputClassification` distinguishes `MosaicRaw` and `LinearRaw` from `EmbeddedPreview` and `Raster`. `Unverified` marks provisional inputs. Only the first two expose absolute white balance. Inspect the actual decoder and classification returned for each file.

The [capture reader](../../crates/lumasway-imaging/src/photo_metadata.rs) can read camera fields without demosaicing. `photo-info`, MCP `photo_info`, the Apple bridge and batch review share the same allowlist. The report excludes GPS, owner names and serials. Accepted [MakerNote records](../../crates/lumasway-imaging/src/maker_note.rs) include Sony FocusLocation, Nikon AFInfo2 0400/0401 and Fujifilm FocusPixel. Express `focusPointNorm` from the top left of the oriented original and apply the active geometry to position the overlay. EXIF subject coordinates and detected features stay distinct from AF. A missing AF point remains unknown.

### Review thumbnails

[Ingest](../../crates/lumasway-imaging/src/ingest.rs) and the [Mac grid](../../Apps/Mac/Sources/LumaSwayCore/Bridge/MacAppleImageDecoder.swift) share a JPEG marker parser. The [C header](../../crates/lumasway-ffi/include/lumasway_ffi.h) declares `lumasway_ingest_embedded_jpeg_range`. It borrows up to 16 MiB of the caller’s file prefix and returns a byte offset and length relative to that buffer. A zero length means no candidate. The call is synchronous with no file access, callbacks, retained pointers or cancellation. The host owns the input, validates the image and keeps its metadata local.

For small CR3, NEF, ORF and RAF tiles, the Mac supplies the first 8 MiB. ImageIO downscales the JPEG with its color profile. Inconsistent orientation or aspect ratio, small previews and read failures fall back to the normal system reader. Loupe inspection, project classification, RAW processing and export retain their existing decoders. CLI `ingest scan` and MCP review keep their original pairing and analysis. See the [same-input checks](../planning/studio-workspace-verification.md).

---

## 4. CPU rendering order

The [renderer](../../crates/lumasway-imaging/src/lib.rs) works in 32-bit floating-point Linear Rec.2020 (D65) until the display transform. The [control catalog](../../crates/lumasway-contract/src/lib.rs) publishes `renderOrder`. Run `lumasway schema --json` for the current schema, renderer version and control list. This revision reports `schemaVersion` 1, `renderVersion` 3 and 63 controls including `metadata.exif`.

1. Apply EXIF orientation and convert raster samples from their embedded RGB or grayscale ICC profile to Linear Rec.2020. Untagged rasters use sRGB. A malformed or unsupported embedded profile returns a decode error. RAW backends supply scene-referred working pixels.
2. Apply luminance-normalized white balance gains. RAW uses `wb.kelvin` and `wb.tint`, while rendered images use relative `color.warmth` and `color.tint`. Multiply by `2^light.exposure`.
3. Apply highlights and shadows, white and black levels, contrast around linear 0.18, then vibrance and saturation. Dehaze contributes to levels, contrast and chroma. The spatial detail pass handles clarity, texture, sharpness and denoise.
4. Apply filmic highlight roll-off for scene-referred inputs. Transform to the selected sRGB or Display P3 target and encode for display. Then apply the eight HSL bands, three-way grading, the master curve and the red, green and blue curves in order.
5. Evaluate `look.lut` in that display space. The input domain is normalized and clamped. A 1D LUT uses independent linear interpolation for each channel. A 3D LUT uses trilinear interpolation. Blend by the LUT's own `strength` in 0–1 with zero bypassing the table. Apply fade, vignette and deterministic grain, then clamp.
6. Sample `look.mask` at pixel centers, using bilinear interpolation for different resolutions. The mask is aligned to the oriented original. With coverage `m` (or `1 - m` when inverted), mix the ungraded display image and the complete grade as `original + m * (graded - original)`. An overall plan strength of 0.5 or higher selects the target mask. Below 0.5 the previous selection remains.
7. Apply clockwise quarter turns, horizontal flip, vertical flip, straightening and normalized crop, followed by optional resizing. Embed the matching ICC profile in JPEG, PNG, TIFF or WebP. TIFF writes three unsigned 16-bit samples per pixel and stores the profile in IFD tag 34675.

---

## 5. Enthusiast + Pro dual-layer UX model

Basic, Pro, Agent and the presets gallery share `EditRecipe`. The [grading library](../../knowledge/grading-styles.json) defines 100 independently authored presets in fourteen categories, including scene guidance and source references. A user can inspect individual adjustments, change strength and commit a single revision. Manual tools read the resulting values, including HSL channels and curve points.

Three local paths produce editable operations for the same validation and preview flow.

- [Preset import](../../crates/lumasway-contract/src/import_preset.rs) reads compatible global settings from XMP, ACV and PP3 files up to 2 MiB. Unsupported local masks and profiles are skipped or rejected. The resulting appearance can differ across editors.
- [Tutorial parsing](../../crates/lumasway-ai/src/tutorial.rs) accepts up to 16 KiB of Chinese or English UTF-8 text, looks up numeric controls by input type and marks estimated values.
- [Paired fitting](../../crates/lumasway-imaging/src/learn_look.rs) compares corresponding samples from aligned raster exports and tests adjustments through the CPU renderer. It reports mean absolute sRGB channel error on the pair. Global estimates cannot identify a unique sequence of operations or local retouching.

The Apple app saves local presets separately from the project. `EditRecipe::preset_operations` captures selected color and tone values and curves at the reviewed strength. It excludes source photos, tutorial text, geometry, EXIF and project assets. CLI `preset learn` and MCP `learn_preset` instead return a plan tied to the target asset and revision. See [hands-on examples](../guides/portable-looks.md).

---

## 6. Concurrency, idempotency, and `.photoproj` protocol

A `.photoproj` directory can link to an external original or keep a portable copy.

```text
scene.photoproj/
├── manifest.json            # Atomic-replaced last on every commit
├── .lock                    # Advisory cross-process lock
├── history/
│   ├── rev-000000.json      # Immutable revision snapshot + requestId + payloadHash
│   └── rev-000001.json
└── assets/
    ├── luts/<sha256>.<ext>  # Original Cube, 3DL, CSP or Hald CLUT PNG
    ├── masks/<sha256>.png   # Normalized grayscale PNG
    └── original/<file>      # Optional, only in portable mode
```

### Registering assets

Projects start at `formatVersion` 1. Importing a [mask](../../crates/lumasway-store/src/mask.rs) or a [LUT requiring the extended reader](../../crates/lumasway-store/src/lut_asset.rs) raises it to 2. Conventional compatible 3D Cube files can stay at 1. The bundle format is independent of the plan schema and renderer versions.

- LUTs retain their original bytes, up to 32 MiB. Supported sizes are 2–65,536 samples in 1D and 2–65 samples per axis in 3D. Hald PNG uses levels 2–8.
- Opaque grayscale PNG/TIFF masks accept 8 or 16 bits, up to 128 MiB and 64 MP, within about 1% of the uncropped original's oriented aspect ratio. The digest identifies the normalized, metadata-free PNG.
- Registration publishes verified assets and updates the manifest separately from applying an edit. Discarding a proposal or undoing an edit leaves available assets and the bundle version intact. `RenderAssets` supplies active references to previews, analysis and exports. An unavailable active asset fails rendering.

### Commit invariants

1. Acquire exclusive advisory lock on `.photoproj/.lock`.
2. Look up `requestId` in committed history before checking `baseRevision`. Both the lookup and `history list` include revisions through `manifest.currentRevision`.
   - If found and canonical payload hash matches: return `applied: false, idempotentReplay: true, committedRevision, currentRevision` with exit code `0`.
   - If found and canonical payload hash differs: fail with conflict (`ERR_IDEMPOTENCY_CONFLICT`, exit code `6`).
3. **CAS check:** Verify `plan.baseRevision == manifest.currentRevision`; otherwise fail with `ERR_REVISION_CONFLICT` (exit code `6`).
4. Write and flush the revision, then write and flush `manifest.json.tmp`. Atomically replacing `manifest.json` commits the revision. If updating the manifest fails after the history file is written, a retry with the same `requestId` can commit the edit while its `baseRevision` is still current.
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

## Camera tools and portable grids

Imaging extracts the embedded JPEG and aligns catalog clocks. The app layer binds matching to a project original and recipe. Store registers validated Hald assets. The synchronous C entry point `lumasway_session_import_film` borrows a UTF-8 identifier for the call. Free the returned JSON or error with `lumasway_string_free`. Matching and regrouping reuse existing entry points.
