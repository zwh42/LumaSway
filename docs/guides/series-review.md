# Find related frames and grade a series

[简体中文](series-review.zh-CN.md) · [Culling](studio-tools.md) · [Grading principles](color-grading-first-principles.md)

## Find related frames

In the library or pre-import checklist on Mac, choose Find by reference on a frame. Lower Color weight to favor layout, raise it to favor palette, or clear the reference to browse again. For the CLI, run a full scan and pick a measured ID from `items` in `scan.json`.

On iPhone, tap a photo in [Review or Review a folder](../../Apps/iOS/README.md#ios-offline-review) and choose Find similar photos. To reproduce a folder scan, add `--no-recursive --no-pair-raw-jpeg --find-duplicates` to the scan command below. Recent projects use local project identifiers. Use the IDs from the corresponding scan when working with a directory.

```sh
lumasway ingest scan --source ./shoot --out scan.json --json
lumasway ingest review --catalog scan.json --reference-id photo-00001 --color-weight 25 --json
lumasway analyze --project a.photoproj --json > analysis.json
```

MCP `ingest_review_catalog` takes `catalog` and `options`. Set `options` to e.g. `{"referenceId":"photo-00001","colorWeight":25}`. The separate `referenceHits` ranking combines 16-bin hue histogram overlap with a 4×4 lightness comparison. Color weight ranges from 0 to 100 percent and defaults to 50. Tag filters apply. The reference, exclusions and unmeasured frames are omitted. Quotas, locks and the shortlist stay intact. Similarity cannot establish file identity.

## Review composition

Press ⌘7 in the darkroom and choose documentary or minimal intent. Inspect the warm and cool thirds, bright edges and color accents. Compare the proposed edit with the next-shot suggestion. Preview and discard leave the revision intact. Check the subject as well since highlights and saturation change globally.

CLI `result.analysis.composition.colorLayout` and the equivalent MCP `analyze_photo` field describe a rendered preview up to 512 pixels on the long edge. Layout is unavailable below 16 pixels on either side. Warm and cool counts use OKLab b thresholds of ±0.03. The border is the outer 10%. Up to three connected color accents occupy 0.1–5% each with at least eight pixels. Centroids use normalized coordinates from the top left. Follow `advice` back to its `evidence`. Put only a reviewed, non-null `operation` into an edit plan against the current revision and run `preview` first. These measurements cannot identify people, actions or stories.

## Work in one lighting group at a time

1. Save a representative edit. In ⌘7 choose Grade a series from this project. Choose other existing `.photoproj` packages or folders. Separate daylight, warm interiors and night shots.
2. Transfer only non-default tone, curves, HSL, grading, saturation, vibrance, fade, grain and vignette. Each frame keeps its white balance, crop, local adjustments and LUT. Exposure stays individual by default. Lock controls you want to preserve.
3. Match exposure only if the same cell depicts the same subject in each edited frame. `matchCell` counts 0–15 in row order from the top left. Cell 5 is row 2, column 2. Omit it to measure whole-frame sample differences only. A `light.exposure` lock takes precedence. Weak evidence, strong silhouette risk, corrections beyond 1 EV or no improvement leave exposure intact.
4. Check errors and large residuals first. Compare previews and median sample ΔE00 before editing, after style alone and after adaptation (`deltaBefore`, `deltaStyle`, `deltaAfter`). Uncheck exceptions and confirm to write. Mac keeps the last confirmed list per reference path locally, including paths. Retry, undo or forget that list. Forgetting leaves edits intact.

```sh
cat > plan.json <<'JSON'
{"action":"plan","reference":"a.photoproj","targets":["b.photoproj","c.photoproj"],"batchId":"walk-01","locks":["light.contrast"],"matchCell":5,"previews":true}
JSON
lumasway series --request plan.json --json > report.json
jq '.result.rows[] | {project,status,deltaBefore,deltaStyle,deltaAfter,exposure,error}' report.json
```

`beforeJpeg` and `afterJpeg` contain Base64 previews. This example approves only `b.photoproj`. Preserve each selected `entry` verbatim and retain receipts. Give each new batch a fresh `batchId`. Keep reports with paths and previews local.

```sh
jq '{action:"apply",entries:[.result.rows[] | select(.status=="ready" and (.project|endswith("/b.photoproj"))) | .entry]}' report.json > selected.json
lumasway series --request selected.json --confirm --json > receipts.json
jq '.result.rows' receipts.json
```

After interruption rerun the saved request. Completed items return `replayed`. Check each row for `conflict` and `error` since projects commit individually. Run the following only to undo. A later edit causes a conflict and remains intact.

```sh
jq '.action="undo"' selected.json | lumasway series --request - --confirm --json
```

MCP `grade_series` takes the same JSON under `request`. Writes and undo require `"confirm":true` alongside it. These workflows use local rules without a model. See [regression checks](studio-benchmark.md).
