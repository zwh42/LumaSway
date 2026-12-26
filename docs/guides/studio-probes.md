# From sampling to batch export

[简体中文](studio-probes.zh-CN.md) · [Mac darkroom](mac-darkroom.md) · [Grade a series](series-review.md)

## Check a warm wall against the sky

1. Open Rainy Street. Under the Mac histogram, choose **Sample & adjust → Pin samples**. Click the wall and the sky. The first of up to four pins captures the baseline recipe. Switch between L* and C* readings and RGB on a 0–255 scale. Use **Set baseline** to compare again. Pins follow source positions, stop reporting outside the crop and clear when switching projects.
2. Choose **Drag saturation** and drag down on the wall. The editor samples before HSL and adjusts overlapping bands by weight. Similar colors across the photo change together. Release for one history step. Extreme tones or grays may have no reliable hue. For white balance, click an unclipped neutral area. The picker reads ungraded source pixels.
3. Open a revision in **History** to name, filter, compare or restore it. Names live in the project's `snapshot-names.json`. Restoring appends an undoable revision. You can also pin a read-only reference from the reference panel. An external RAW preview can differ from its developed image.
4. Choose **100%** and drag to inspect at one physical display pixel per image pixel. The app renders the full frame once, then displays visible 512 px tiles. Embedded previews retain their resolution limit. On an EDR-capable screen, use **EDR highlight inspection** to switch between the saved revision's Display P3 SDR base and linear highlights.

Pin placement, the baseline, reference layout, display range and gestures are UI state. Use the commands below and `compare` to check results outside the app. Measurements use an sRGB render of up to 512 px from a working copy of up to 768 px on the long edge. Use the full-size view for fine details.

## Repair and film controls

- In **Spot repair**, select slot 1–3 and drag from the spot to clean texture. Fine-tune both positions, radius and opacity in Pro. Drag again to replace the slot or clear it. Before detail processing, each patch matches mean boundary color and feathers the donor texture in slot order. Out-of-bounds donor pixels are skipped. For linear, radial and rectangular local masks choose **Position on canvas** in the layer panel and click the new center.
- Bloom and halation diffuse highlights after detail processing and before local grading. Raise the black & white mix before adjusting gray levels by source color. Mixing follows the LUT and precedes fade. New effects default to off. Search Tools on iPhone for the same film and repair values. The new canvas gestures, snapshots and queue UI are Mac-only.
- `repair.1` through `repair.3` use `x/y/sourceX/sourceY` in the oriented, uncropped source, normalized from the top left, default 0.5. Radius is 0.001–0.1 of the short edge, default 0.015. Opacity is 0–1, default 0. Use 0–100 for `film.bloom`, `film.halation` and `film.mono`, and −100 to 100 for each of `film.red/orange/yellow/green/aqua/blue/purple/magenta`. Apply a standard EditPlan through `recipe apply` or MCP `apply_plan`.

## Deliver a series

Use **Locks** in Grade a series to retain individual settings or groups. Counts show included and available controls. Review each photo before confirming. Exposure stays individual by default. Style sync excludes white balance, crop, local edits and repair coordinates.

Choose **Batch export** from ⌘E or Grade a series. Select projects and a new folder. The Mac starts the job on creation. Close the sheet to continue in the background or stop after the current photo. After restarting, open the job folder to resume pending items or retry failures. Keep projects and sources at their original paths. Share only the finished images, as the hidden journal contains local paths.

## CLI and MCP examples

Run in a directory containing a.photoproj and b.photoproj. Probes read the saved recipe. For monitor and target use normalized output coordinates and dimensions. Target supports hue, sat and lum with delta from −200 to 200. White balance uses oriented source coordinates and returns Kelvin and tint for RAW, relative warmth and tint otherwise. To apply either proposal, combine its operations, assetId and baseRevision with schemaVersion 1 and a fresh requestId.

```sh
lumasway probe --json --request - <<'JSON'
{"project":"a.photoproj","probe":{"mode":"monitor","regions":[{"x":0.33,"y":0.31,"width":0.02,"height":0.02}]}}
JSON
lumasway probe --json --request - <<'JSON'
{"project":"a.photoproj","probe":{"mode":"target","axis":"sat","delta":-30,"region":{"x":0.33,"y":0.31,"width":0.02,"height":0.02}}}
JSON
lumasway snapshot --confirm --json --request - <<'JSON'
{"action":"name","project":"a.photoproj","revision":0,"name":"Start"}
JSON
lumasway batch-export --confirm --json --request - <<'JSON'
{"action":"create","job":"delivery","projects":["a.photoproj","b.photoproj"],"format":"png","colorSpace":"srgb","maxEdge":1600}
JSON
echo '{"action":"run","job":"delivery"}' | lumasway batch-export --request - --confirm --json
echo '{"action":"status","job":"delivery"}' | lumasway batch-export --request - --json
```

Snapshots support list, name, unname and restore. Restore needs the target revision, current baseRevision and a unique requestId. Jobs support jpeg, png, [png16 and export verification](look-tools.md), webp, tiff16 and tiff32 with srgb or display-p3. JPEG quality defaults to 92. Omit maxEdge for full size. Create freezes saved revisions. Run processes pending and publishing rows. Retry processes only failures. Supply a zero-based index to select one row. Check each row's status and error. Jobs never overwrite existing files or regenerate rows already marked done.

MCP probe_photo takes the project and probe object directly. For edit_snapshot and batch_export put the JSON under request and set confirm to true at the outer level except for list and status. Use the bundled Mac CLI when Apple decoding is required.
