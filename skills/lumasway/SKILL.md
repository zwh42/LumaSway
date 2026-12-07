---
name: lumasway
description: Non-destructive photo editing via the lumasway CLI and MCP server. Use when inspecting photos, diagnosing exposure/color, applying presets or parametric recipes, importing 3D .cube LUTs, previewing changes, undoing edits, or exporting JPEG/PNG/16-bit TIFF/WebP without touching the original file.
---

# LumaSway Agent Skill · 弄影 Agent 技能

Drive **LumaSway (`lumasway`)** deterministically from any external coding or multimodal agent. The original image is never modified. Every edit is stored as a versioned, idempotent revision inside a `.photoproj` bundle.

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

Always pass `--json` when invoking `lumasway` from an agent. Check the JSON envelope (`ok`, `result`, `error.code`, `error.retryable`) and exit codes (`0` ok, `1` internal, `2` schema/input, `3` unsupported/read-only, `4` auth, `5` transient network, `6` revision/idempotency conflict, `7` I/O or render error, `8` privacy policy refusal).

1. **Discover capabilities and presets:**
   ```sh
   lumasway schema --json
   lumasway preset list --json
   ```
2. **Create a project (original file stays untouched):**
   ```sh
   lumasway project create --input photo.jpg --project scene.photoproj --json
   ```
3. **Inspect current recipe, LUTs, and automated image diagnosis / full photo analysis:**
   ```sh
   lumasway inspect --project scene.photoproj --include-stats --json
   lumasway analyze --project scene.photoproj --include-scopes --json
   lumasway analyze --file photo.jpg --json
   ```
4. **Optionally import a 3D `.cube` LUT:**
   ```sh
   lumasway lut import --project scene.photoproj --file film.cube --name "Classic Film" --json
   ```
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
   lumasway export --project scene.photoproj --out final.tif --format tiff16 --json
   lumasway export --project scene.photoproj --out web.jpg --format jpeg --quality 92 --max-edge 2048 --json
   ```

## MCP stdio mode

Run `lumasway mcp` as a newline-delimited JSON-RPC 2.0 stdio server. Logs go to `stderr`; protocol messages go to `stdout`.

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

Available MCP tools: `list_controls`, `list_presets`, `inspect_project`, `analyze_photo`, `compare_grading`, `validate_plan`, `apply_plan`, `apply_preset`, `undo_project`, `redo_project`, `export_image`.

## Privacy and subscription auth rules for `lumasway ai plan`

- Local editing, `inspect`, `analyze`, `compare`, `preset`, `preview`, `export`, and `lumasway mcp` make **zero network requests**.
- `lumasway ai plan --profile mock` runs offline using local image diagnosis for deterministic testing.
- Manage web OAuth subscriptions, Coding Plans, named BYOK profiles, and local runtimes safely via `lumasway provider list --json`, `lumasway provider models --profile <id> --json`, `lumasway provider local --json`, `lumasway provider profile list|save|delete --json`, `lumasway auth login --profile <id>` (browser PKCE, device code, or `--api-key-stdin`), `lumasway auth status --json`, `lumasway provider test --profile <id> --json`, and `lumasway auth logout --profile <id> --json`. See [AI Subscriptions & Coding Plans Guide](../../docs/guides/ai-providers-and-subscriptions.md).
- Sending a scrubbed 1024px sRGB preview image to an external provider requires explicit opt-in: `--input-mode preview --allow-media-to <profile>`.
