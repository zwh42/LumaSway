---
name: lumasway
description: Non-destructive photo editing via the lumasway CLI and MCP server. Use when inspecting photos, diagnosing exposure/color, applying presets or parametric recipes, importing 3D .cube LUTs, previewing changes, undoing edits, or exporting JPEG/PNG/16-bit TIFF/WebP without touching the original file.
---

# LumaSway Agent Skill · 弄影 Agent 技能

Drive **LumaSway (`lumasway`)** deterministically from any external coding or multimodal agent. The original image is never modified. Every edit is stored as a versioned, idempotent revision inside a `.photoproj` bundle.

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
3. **Inspect current recipe, LUTs, and automated image diagnosis:**
   ```sh
   lumasway inspect --project scene.photoproj --include-stats --json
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
   You can also pipe a plan on stdin with `--plan -`. Re-sending the same `requestId` with the same payload is safely idempotent.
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

Available MCP tools: `list_controls`, `list_presets`, `inspect_project`, `list_luts`, `validate_plan`, `preview_plan`, `apply_plan`, `undo_project`, `redo_project`, `export_image`.

## Privacy rules for `lumasway ai plan`

- Local editing, `inspect`, `preset`, `preview`, `export`, and `lumasway mcp` make **zero network requests**.
- `lumasway ai plan --profile mock` runs offline using local image diagnosis for deterministic testing.
- Sending a scrubbed 1024px sRGB preview image to an external provider requires explicit opt-in: `--input-mode preview --allow-media-to <profile>`.
