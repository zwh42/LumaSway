# From photo review to delivery

[简体中文](studio-tools.zh-CN.md) · [Mac darkroom](mac-darkroom.md) · [Local benchmark](studio-benchmark.md)

## Review and compare

### Model-free shortlist and tags

Choose Review (⇧⌘I) in the library and open the checklist in the large preview toolbar after analysis finishes. Card & Folder Import has the same checklist next to the filters. Leave Vision off. The library uses available photos in the current results. The pre-import checklist uses the scanned catalog.

1. Set the target and per-group cap. Picks or Keep marks start locked. Deletion marks or skipped photos start excluded. Locks override filters. Resolve a quota conflict by unlocking frames or increasing the target.
2. Combine tags such as Vertical format and Warm. Save one tag combination locally without file paths or photo IDs. For shallow focus, choose a detail cell on the 4×4 grid starting at the top left.
3. Lock or exclude photos in Browse, or swap an alternative on the shortlist. Matches shows paired thumbnails, corresponding detail and a possible change region. Color alone can produce a high fingerprint score. Clicking a thumbnail closes the checklist and opens the photo.
4. Sequences holds brackets, possible panoramas, focus stacks and time lapses for manual review. Lock frames to include them. Check Unknown for flat images and missing measurements. The shortlist may fall short of the target.
5. Select in grid changes temporary library selection. Show shortlist applies a temporary pre-import grid filter. Clear it from Filter and Sort. Confirm import scope separately. The checklist never writes ratings, picks, copies or deletions.

```sh
lumasway ingest scan --source ./shoot --find-duplicates --out scan.json --json
lumasway ingest review --catalog scan.json --limit 30 --per-group 2 --json
lumasway ingest review --catalog scan.json --tag portrait --tag warm --cell 5 --limit 9 --json
```

After the scan, review works without the originals. Rescan older or `--fast` catalogs for full evidence. Pass a catalog object and optional `options` to MCP `ingest_review_catalog`. For example, use `{"limit":9,"perGroup":2,"tags":["portrait","warm"],"cell":5}`. Arrays `locked` and `excluded` correspond to repeatable CLI options `--lock` and `--exclude`. Use IDs from the same scan. See [algorithm and checks](../planning/batch-import-culling-design.md#shoot-review).

### Metadata and side-by-side comparison

Filter the Mac library by camera, lens, focal length, aperture, shutter speed, ISO, capture date or orientation. Choose several values in a field to accept any of them. A photo must match every selected field. Counts reflect the other active filters. Missing EXIF values do not match a value filter. Combine a filename, folder, metadata and indexed subject in a search such as “Buildings Alpha”. Subject keywords are available with Vision enabled for the session.

Command-click two to four images, then choose Compare in the grid footer. Zoom and pan together to compare source previews. Check the source label before judging RAW detail from an embedded JPEG. Closing the comparison retains the selection, ratings and edits. A maximum of two thumbnail decoders prioritize the large preview, then visible thumbnails, then nearby photos.

Run the first query without filters to discover available values. MCP tool `ingest_filter_catalog` accepts the catalog object and a `filters` string array. Neither automated path reads the original files. Mac searches can also use the private library subject index.

```sh
lumasway ingest scan --source ./photos --out scan.json --json
lumasway ingest filter --catalog scan.json --json
lumasway ingest filter --catalog scan.json --filter 'iso=200' --filter 'orientation=Portrait' --json
```

When importing, ratings and labels merge into existing XMP. Unspecified ratings, labels and third-party descriptions are retained. RAW and JPEG files sharing a stem use qualified names such as `A.ARW.xmp`. Check the import report’s `errors` for ambiguous metadata, non-UTF-8 files, packets over 16 MiB or detected external changes. Photo copies and XMP updates have separate outcomes. Use `--no-xmp` or disable XMP in Mac import settings to leave sidecars alone.

## Adjust and proof

Press ⇧⌘K or choose Help → Find Studio Tools. Search in English, Chinese or by control ID. With an editable photo open and no pending preview, jump directly to the matching panel.

1. In Agent Studio choose [Match Reference](portable-looks.md), then choose color, tone or both. Review the candidate before applying. Skin protection uses a warm-color heuristic. Explicit instructions such as “Only raise exposure by 0.3 EV” or “Keep white balance unchanged” restrict recognized parameters. Parameter locks cannot guarantee a subject’s appearance.
2. In Color (⌘4), choose one of three Point Color slots and sample the image. The sample comes after HSL and before point adjustments and grading. Set the hue, chroma and lightness ranges before adjusting their offsets. RGB uses 0–255 sRGB and hue uses degrees. Near-neutral tones receive less adjustment.
3. In Pro mode, enable a layer under Masks & Local Adjustments. Choose linear, radial, rectangle, luminance or hue. Add, subtract or intersect a second selection. Set feathering and inversion independently. White in the combined mask preview indicates selection, independent of layer power and opacity. Each of three layers has exposure, warmth, saturation and opacity. Coordinates refer to the oriented source before cropping.
4. Under Presets, use on-device Vision to find subjects or people. Paint or erase on the selection, or start with a blank mask. Undo up to 12 strokes before applying or saving a PNG. The saved mask is rasterized at up to 1600 pixels on the long edge. A reopened project can undo the whole edit. The resulting overall `look.mask` is separate from the three local layers. Import the saved grayscale asset with `mask import` or MCP `import_mask`. Replaying the project does not need Vision.
5. Adjust lens edge exposure (±2 EV), distortion and horizontal or vertical perspective (±100%). Check edges before rotating and cropping. XMP manual lens adjustments are approximations. They do not identify a calibrated lens profile.
6. Use the printer control below the canvas to soft proof against generic CMYK, sRGB, Display P3 or a local ICC/ICM profile up to 32 MiB. Compare relative, absolute and perceptual intents. Turn on the magenta gamut warning to inspect problem areas. For all intents, magenta estimates risk from a relative-colorimetric round-trip shift above 16 codes in any 8-bit channel. Proofing affects only the 8-bit sRGB preview. Sampling, histograms, saved recipes and exports remain unchanged. See [floating-point TIFF](extended-range.md) for highlight delivery.

## Reuse adjustments

Insert this `operations` array into an EditPlan for your project. Check with `preview` or MCP `apply_plan` with `dryRun: true`. Read available ranges from `lumasway schema --json`.

```json
[
  {"op":"set","id":"local.1.enabled","value":1},
  {"op":"set","id":"local.1.a.kind","value":4},
  {"op":"set","id":"local.1.a.stretch","value":1.2},
  {"op":"set","id":"local.1.a.angle","value":12},
  {"op":"set","id":"local.1.a.radius","value":0.35},
  {"op":"set","id":"local.1.exposure","value":0.4},
  {"op":"set","id":"point.1.chroma","value":-20},
  {"op":"set","id":"lens.vertical","value":8},
  {"op":"set","id":"frame.style","value":2},
  {"op":"set","id":"frame.inset","value":5},
  {"op":"set","id":"frame.tone","value":25}
]
```

This brightens a centered rectangle by 0.4 EV, reduces the default red sample’s chroma, and applies vertical perspective correction. Processing order is edge exposure and global light, detail, local adjustments, display transform, HSL, point colors, grading, curves, LUT, effects, overall mask and geometry. The CPU is the default. Mac users can opt into [GPU detail processing](../planning/gpu-detail-verification.md).

Export coverage with `lumasway mask preview --project scene.photoproj --slot 1 --out selection.png --json` or MCP `preview_local_mask`. The 16-bit grayscale PNG defaults to a maximum edge of 384. Set `--max-edge` from 1 to 8000. Choose a new file outside the project. The Mac interactive proxy and the CLI full decode can differ on fine edges. A project requiring a platform-specific decoder needs that platform.


Use `kind` 4 for a rectangle or 1 for a radial mask. Both accept `stretch` (0.1–3, default 1) for vertical scale in normalized coordinates before clockwise rotation by `angle` (−180° to 180°). The example finishes with a light gray square frame. Integer `frame.style` values 0–7 select off, even, 1:1, 4:5, 5:4, 9:16, 2:1 and 16:9 in order. The minimum margin `frame.inset` uses 0–30% of the output short edge. Set `frame.tone` from white (0) to black (100). All three default to zero. Framing shares the final resize pass and limits the framed canvas to 128 million pixels.

[Search by reference, review composition and grade a series](series-review.md) · `ingest review --reference-id` · `analyze` · `series`
