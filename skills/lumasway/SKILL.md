---
name: lumasway
description: Non-destructive photo editing via the lumasway CLI and MCP server. Use when inspecting capture settings, diagnosing or adjusting photos, learning presets from paired images or text, importing presets, LUTs and masks, previewing changes, undoing edits, or exporting JPEG/PNG/16-bit TIFF/WebP.
---

# LumaSway Agent Skill · 弄影 Agent 技能

Drive **LumaSway (`lumasway`)** deterministically from any external coding or multimodal agent. The original image is never modified. Every edit is stored as a versioned, idempotent revision inside a `.photoproj` bundle.

**Photo editing only / 只修原片。** Work from the user’s existing photo. Never call image generators, generative fill or outpainting, including as a fallback. References guide slider changes only. For a generation request, explain the limit and offer a local edit to the original. A policy refusal (exit 8) must not be retried through another provider.

## First-principles grading decision protocol (read before proposing edits)

Before choosing sliders or presets, ground every plan in LumaSway's first-principles color-grading handbook ([English](../../docs/guides/color-grading-first-principles.md) · [简体中文](../../docs/guides/color-grading-first-principles.zh-CN.md)):

1. **Measure first (`inspect --include-stats --json` and `analyze --project ... --json`):**
   - Use the decoded input statistics and full `PhotoAnalysis` (11-zone tonal class, OKLab dominant/focal palette, color harmony, zone Lab color bias & split-tone distance, verified portrait skin-tone telemetry, and horizon tilt) as observations. Check whether deep shadows, bright practical lights or a narrow tonal span are intentional.
   - With a local reference, use `lumasway compare --project scene.photoproj --reference reference.jpg --json`. Add `--plan plan.json` to measure an unapplied candidate and `--samples samples.json` to compare spatially corresponding regions using Lab lightness and chroma. Output includes both `GradingScope` and `analysisDiff` (6D radar deltas, shadow/midtone/highlight Lab ΔE00, skin delta, and bilingual grading highlights). MCP `compare_grading` accepts the sample array directly. Use the [reference grading exercise](../../docs/guides/color-grading-first-principles.md#reference-grading) for examples and measurement definitions.
2. **Tone before Color (Luminance builds the skeleton; Color sets the mood):**
   - Pick the target Tonal Quadrant (`High/Mid/Low-Key` × `Hard/Soft`) and set primary tone controls first.
3. **Assign functional color roles:**
   - **Dominant color:** establish atmosphere with global WB or tonal grading. Use `color.warmth`/`color.tint` for raster and `wb.kelvin`/`wb.tint` for RAW.
   - **Focal accent:** preserve subject separation. HSL changes affect every matching hue, so visually check other objects in the same band.
   - **Supporting color:** preserve useful transitions and believable object colors. Treat roles as hypotheses when working with aggregate statistics alone.
4. **Explain operations with per-op `reason` and `intentUnderstanding`:**
   - Set the framing and tonal goal, settle white balance, choose the scope of color adjustments, then review texture and finishing. The renderer applies its own fixed stage order.
   - Always explain **how you understood the user's intent + photo telemetry** in `intentUnderstanding`, and give every operation a causal `reason`.
5. **Enforce guardrails:**
   - Protect skin tones (`hsl.orange.sat` within `[-20, +15]`, lift `hsl.orange.lum` slightly when cooling).
   - Deepen washed-out skies with negative `hsl.blue.lum` (`-15..-35`) rather than extreme `hsl.blue.sat`.
   - Do not combine `light.blacks < -25` with `effects.fade > 15` (they cancel each other).
   - Use `detail.clarity` gently on portraits or soft airy styles.

## Recommended headless workflow (CLI)

Always pass `--json` when invoking `lumasway` from an agent. Check the JSON envelope (`ok`, `result`, `error.code`, `error.retryable`) and exit codes (`0` ok, `1` internal, `2` schema/input, `3` unsupported/read-only, `4` auth, `5` transient network, `6` revision/idempotency conflict, `7` I/O or render error, `8` policy refusal).

1. **Discover capabilities and presets:**
   ```sh
   lumasway schema --json
   lumasway preset list --json
   ```
2. **Create a project (original file stays untouched):**
   ```sh
   lumasway project create --input photo.jpg --project scene.photoproj --json
   ```
3. **Inspect shooting data, current recipe and photo analysis**
   ```sh
   lumasway photo-info photo.jpg --json
   lumasway inspect --project scene.photoproj --include-stats --json
   lumasway analyze --project scene.photoproj --include-scopes --json
   lumasway analyze --file photo.jpg --json
   ```
   `photo-info` works without a project. In `result.metadata`, `timeSource=file-mtime` identifies a file timestamp. Only `focusPointNorm` reports a supported camera AF position in the oriented image. Keep `subjectPointNorm` and detected eye positions separate. Missing metering or focus data is unknown. GPS and camera serials are excluded. The separate `inspect --include-exif` option can reveal GPS.

4. **Optionally import looks and adjustment masks**
   ```sh
   lumasway lut import --project scene.photoproj --file film.cube --name "Classic Film" --json
   lumasway lut list --project scene.photoproj --json
   lumasway mask import --project scene.photoproj --file sky.png --json
   lumasway mask list --project scene.photoproj --json
   lumasway preset import --project scene.photoproj --file light.xmp --strength 0.7 --dry-run --json
   ```
   - Use `mask create --request - --json` or `create_mask` with normalized marks on the upright, uncropped image. Default to local brush or sample marks. Only request Apple Vision bases when asked. Review selection coverage before applying. See [examples](../../docs/guides/look-tools.md).
   - `export_lut` includes only the display look. Report `skipped` and `roundTrip` and reimport at strength 1. Avoid applying the same adjustments twice. For detail control use `detail.bandTexture` (−100…100) and `detail.waveletDenoise` (0…100).
   - LUT and mask imports register project assets. Set `look.lut` to `{"sha256":"<LUT digest>","strength":0.7}` and `look.mask` to `{"sha256":"<mask digest>","inverted":false}` using the respective returned digests. Use `reset` to remove either from the recipe.
   - The LUT reader accepts separate 1D or 3D Cube, integer 3DL, linear-preLUT CSP and Hald CLUT PNG. A grayscale PNG or TIFF mask should match the uncropped, oriented photo. White applies the grade, black preserves the original and gray blends. Geometry affects the entire result.
   - XMP, ACV, PP3, DCP and single-look RapidRAW (.rrpreset) imports approximate supported global settings. Inspect `result.skipped`, `warnings`, `plan` and `receipt.changes` before applying. An embedded mask cannot be treated as a global adjustment. The CLI commits unless `--dry-run` is present. To apply the reviewed conversion, save `result.plan` and use `recipe apply` at the same strength. Alternatively, rerun `preset import` with `--base-revision` from the reviewed plan and a stable `--request-id`.

   - [Compare built-in looks](../../docs/guides/style-review.md) / [风格对比](../../docs/guides/style-review.zh-CN.md) with `style-review --request - --json` or full MCP `style_review`. Inspect scene cautions, measured risks and suggested strength separately. Use only user-selected references. A ranking or range never authorizes a commit.

5. **Apply a curated preset or a custom `EditPlan`:**
   ```sh
   # Option A: Apply a preset with 0..1 strength
   lumasway preset apply --project scene.photoproj --preset airy-daylight --strength 0.7 --json

   # Option B: Validate, dry-run, preview, then commit a custom plan
   lumasway recipe validate --project scene.photoproj --plan plan.json --json
   lumasway recipe apply --project scene.photoproj --plan plan.json --dry-run --json
   lumasway preview --project scene.photoproj --plan plan.json --out preview.jpg --json
   lumasway recipe apply --project scene.photoproj --plan plan.json --json
   ```
   You can also pipe a plan on stdin with `--plan -`. After a storage error, retry the same plan with the same `requestId`. `applied: true` means the retry committed the edit. `idempotentReplay: true` means the edit had already been committed.
6. **Undo or redo safely:**
   ```sh
   lumasway history list --project scene.photoproj --json
   lumasway history undo --project scene.photoproj --json
   lumasway history redo --project scene.photoproj --json
   ```
7. **Export final image (never overwrites original or project):**
   ```sh
   lumasway lut export --project scene.photoproj --size 33 --strength 1 --out saved.cube --json
   lumasway export --project scene.photoproj --out checked.png --format png16 --verification strict --json
   lumasway export --project scene.photoproj --out final.tif --format tiff16 --json
   lumasway export --project scene.photoproj --out web.jpg --format jpeg --quality 92 --max-edge 2048 --json
   ```

8. **Zero-LLM SD card / folder batch ingest, chronological + visual grouping, and safe copy:**
   ```sh
   lumasway ingest scan --source /Volumes/SDCARD --preset balanced --out catalog.json --json
   lumasway ingest regroup --catalog catalog.json --preset tight --out regrouped.json --json
   lumasway ingest regroup --catalog regrouped.json --preserve-groups --out reviewed.json --json
   lumasway ingest copy --catalog reviewed.json --dest ./Imported --layout by-date-and-group --scope picked-only --decisions decisions.json --json
   ```

   For optional subject labels on macOS, use `lumasway ingest scan --source ./shoot --fast --classify --json` or call `ingest_scan_and_group` with `{"source":"./shoot","metadataOnly":true,"classify":true}`. Keep the packaged `lumasway-scenes` beside `lumasway`. Classification defaults to off and reads thumbnails locally even with metadata-only grouping. Use `items[].scenes` for browsing. A photo can have several labels, `[]` means no confident match, and a missing field means skipped or failed analysis. Never infer a keep or reject decision from those labels. Scanning leaves the Mac library unchanged.

## Learn a look offline · 从修前修后照片或文字教程学习

Use one input mode per call. A pair must show the same photo and framing. Use two raster exports, for instance an original JPEG and the corresponding edited JPEG. A written lesson may be Chinese or English. Use `--lang zh` for Chinese explanations or `--lang en` for English (default). Prefer a UTF-8 file or stdin for longer or private notes.

```sh
lumasway preset learn --project scene.photoproj --before before.jpg --after after.jpg --out pair.json --json
lumasway preset learn --project scene.photoproj --text '曝光 +0.35，高光 -30，提亮阴影' --lang zh --out written.json --json
lumasway preset learn --project scene.photoproj --text-file lesson.txt --out lesson.json --json
printf '%s' 'Exposure +0.35, highlights -30' | lumasway preset learn --project scene.photoproj --text-file - --json
```

Learning leaves the project untouched. Review `result.summary`, `operations` and `warnings`. For pairs, `errorBefore` and `errorAfter` measure mean absolute channel error on the sampled reference pair in 8-bit sRGB units. They do not predict the result on a different target photo. A learned value is an absolute slider target. Controls omitted from the plan keep their current values.

`--out` writes only the proposed EditPlan to a new file outside the bundle. The plan targets the project's current asset and revision. For another photo or a newer revision, learn against the intended target project. Preview and apply at the same strength.

```sh
lumasway preview --project scene.photoproj --plan pair.json --strength 0.7 --out pair-preview.jpg --json
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --dry-run --json
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --json
```

## MCP stdio mode

Read `result.photoSkills` from `lumasway preset list --json` or MCP `list_presets`. Let the user review a localized task draft and its source, preserve their notes and ask separately before sending any reference images.

Use `lumasway mcp --print-config` for a host such as CC Switch. The generated entry runs `lumasway mcp --catalog-only` with `list_controls`, `list_presets` and `parse_tutorial`. No project or credential access is needed. Use `lumasway acp` for limited offline ACP v1 sessions with text lessons and an empty MCP server list. Return the JSON object containing `operations` for Mac preview.

Run the full `lumasway mcp` server only in a trusted environment with authorized file and project access. It uses newline-delimited JSON-RPC 2.0 over stdio. The following example grants full tool access.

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

| Task | MCP tools |
| --- | --- |
| Inspect or compare | `list_controls`, `photo_info`, `inspect_project`, `analyze_photo`, `compare_grading` |
| Work with looks | `match_reference`, `list_presets`, `learn_preset`, `import_preset`, `apply_preset`, `import_lut`, `list_luts`, `import_mask`, `list_masks`, `preview_local_mask` |
| Edit or export | `validate_plan`, `preview_plan`, `apply_plan`, `undo_project`, `redo_project`, `export_image` |
| Review a shoot | `ingest_scan_and_group`, `ingest_filter_catalog`, `ingest_regroup_catalog`, `ingest_copy_batch` |

`photo_info` takes `file`. Use `project` and `file` for `import_lut`, `import_mask` and `import_preset`. MCP `import_preset` defaults to `dryRun:true`. To commit with that tool, pass `dryRun:false`, a stable `requestId`, the reviewed `baseRevision` and the same `strength`.

Before applying a candidate, run `review_plan` or `lumasway review-plan` at the actual strength. Check the current revision, warnings and any explicitly marked goals. Obtain approval for changes listed in `confirm`. Treat unavailable samples as unknown. Never send point positions or initiate a paid refinement without consent. The standalone Mac editor accepts a one-shot preview or an explicitly approved local control session through `window_agent`. Keep session codes out of model context. See [proposal checks](../../docs/guides/proposal-review.md).

For all image edits, use `list_controls` and the actual input classification. Keep the asset ID and revision from `inspect_project`. Call `preview_plan` with `project`, `plan`, `strength` and a new `out` PNG or JPEG path outside the project. Check the rendered candidate and dry-run diff before committing. For example, enable `local.1.enabled` with 1, set `local.1.a.kind` to 1 for radial and `local.1.exposure` to 0.3 EV. Use source-oriented coordinates for local masks and repairs. Use project digests in EditPlans, even though the built-in advisor resolves imported mask numbers internally.

Use `lumasway match --project scene.photoproj --reference film.jpg --mode color --protect-skin --json` or MCP `match_reference` for another scene. Review the returned plan at strength 1. A null plan means no useful change. The score measures OKLab distributions. See [studio tools](../../docs/guides/studio-tools.md) for manual controls and catalog filters.

`learn_preset` accepts `project` with `before` and `after`, or with `text` or `textFile`. MCP does not accept stdin as lesson text or write a plan file. Pass `structuredContent.plan` to `analyze_photo`, `compare_grading` or `apply_plan`. To review the diff without committing, set `dryRun:true` in `apply_plan`.

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"learn_preset","arguments":{"project":"scene.photoproj","text":"曝光 +0.35，高光 -30","lang":"zh"}}}
```

For `export_image`, use `colorSpace` of `srgb` (default) or `display-p3`. Omit `maxEdge` for full size or supply an integer of at least 16 pixels. JPEG `quality` accepts 1–100 and defaults to 92. [Example with CLI and MCP](../../docs/guides/mac-darkroom.md#export-the-same-recipe).

## Local photographic review · 本地摄影工作流

[CLI examples and evidence](../../docs/guides/series-review.md) · [命令、证据与验收](../../docs/guides/series-review.zh-CN.md)

- **Culling / 选片** — Run `ingest review --reference-id` or `ingest_review_catalog` on a full catalog. Inspect `referenceHits` by palette and layout. Verify locks and quotas against `selectedIds`. Never delete based on similarity.
- **Critique / 评片** — Use `analyze` or `analyze_photo` on the current revision. Separate measured evidence, optional edits and next-shot advice. Treat absent readings as unknown. Avoid semantic guesses.
- **Color layout / 色彩构图** — Check `composition.colorLayout` for border light, warm and cool distribution and accent centroids. Preview only an operation supported by the chosen intent. Check that discard preserves the revision.
- **Series / 组照** — Use `series` or `grade_series` once per chosen lighting group. Keep exposure individual unless a corresponding cell is known. Compare sample differences and previews, preserve locks, request confirmation before committing selected entries and check every receipt. Retry the saved entries. Leave conflicts for review.

## Privacy and subscription auth rules for `lumasway ai plan`

- Local editing, `inspect`, `analyze`, `compare`, `preset`, `preview`, `export`, and `lumasway mcp` make **zero network requests**.
- `lumasway ai plan --profile mock` runs offline using local image diagnosis for deterministic testing.
- Manage OpenRouter authorization, allowed API profiles and local runtimes via `lumasway provider list --json`, `lumasway provider models --profile <id> --json`, `lumasway provider local --json`, `lumasway provider profile list|save|delete --json`, `lumasway auth login --profile <id>` (OpenRouter browser PKCE or `--api-key-stdin`), `lumasway auth status --json`, `lumasway provider test --profile <id> --json`, and `lumasway auth logout --profile <id> --json`. See [Model connection guide](../../docs/guides/ai-providers-and-subscriptions.md).
- For local reference work use MCP `match_reference` or `learn_preset`. With explicit per-request permission for **all** images and the chosen profile, `ai plan` accepts `--reference finished.jpg` and optionally `--reference-before original.jpg`. The current applied edit goes first. Check multi-image support and review the returned operations before applying. [Examples](../../docs/guides/ai-providers-and-subscriptions.md#vision-reference)
- Explain reference `directions` relative to the applied values. For `previewed: false`, give the user the control, direction and visual cue. Never infer numeric values from advice. Skip apply when `plan.operations` is empty.
- Sending a scrubbed 1024px sRGB preview image to an external provider requires explicit opt-in: `--input-mode preview --allow-media-to <profile>`.

For quality findings and recommended covers in existing groups, pass `--preserve-groups` or call `ingest_regroup_catalog` with `preserveGroups: true`. Use `triage.focusExposure` for near-white and near-black percentages from the analyzed preview. macOS Vision can supply `triage.eyeDetail` for eye sharpness and bilateral opening ratios. Both fields are optional. Cached measurements feed the same review logic through the CLI and MCP. `triage.eyePointNorm` is a display coordinate. [Culling measurements](../../docs/planning/batch-import-culling-design.md#objective-culling)
