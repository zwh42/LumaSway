# Compare looks and check a series

[简体中文](style-review.zh-CN.md) · [Reference exercise](color-grading-first-principles.md#reference-grading) · [Verification](../planning/style-review-verification.md)

## Compare two treatments of Rainy Street

Choose **Compare looks** in Presets (⌘3 on Mac) or Looks (iPhone). Each preview starts from the saved version. The first comparison uses Classic Chrome and Night Ferry, with a selected built-in look taking precedence.

1. Choose one to four of the 100 built-in looks. The list puts looks with fewer scene conflicts first. If warm and cool areas are scarce, inspect the actual light sources before adding blue shadows. The check measures color without recognizing objects.
2. Expand **Light, color and local detail**. Compare near-white and near-black areas and shadow detail. Check at original size for noise. Inside and outside readings require an aligned look mask. Crop, rotation, flips, straightening, lens adjustments or a frame disable this comparison. A dash means unavailable.
3. Choose a strength preview to replace any temporary candidate, then fine-tune the slider. Apply writes one history step. Undo restores the prior recipe in a new revision. Ordinary preset taps still start at 100%.
4. Move your favorite to the top. With two to four looks you can save the order and an optional note of up to 500 Unicode scalars. Reopen or delete individual rankings under **Saved rankings**. Reuse calculates new strengths for the current photo. The app keeps only ordered IDs and notes locally. Saving never trains a model, uploads a photo or changes the default sort.

## Check a set of photos

Choose 8–20 different finished photographs in similar light. Supported formats include JPEG, PNG, TIFF, WebP and BMP. Each image needs a short edge of at least 24 pixels and must fit within 48 MP and 96 MiB. Identical 8-bit analysis previews are rejected. A successful calibration replaces the single local set. An error preserves the previous set. You can disable or delete it.

**Check series** compares up to 20 exported images at a time. File names stay in the open sheet. The profile contains only a version, sample count and the 25th, 50th and 75th percentiles for each of five measurements. Arrows indicate values outside the middle half. A deliberate silhouette may belong outside that range. No edits are made.

## Reading the suggestions

- The sRGB preview has a maximum edge of 512 pixels. The engine measures median display luma (0.2126 R + 0.7152 G + 0.0722 B), P95 minus P05, mean OKLab chroma and the fractions with b above 0.03 or below −0.03. Detail uses central differences of a 3×3 mean. Shadow and highlight cutoffs are 0.3 and 0.7. Regions with less than 16 effective pixels return null. Noise can increase detail.
- Scene checks use tonal key, contrast and color roles from the [catalog](../../knowledge/grading-styles.json). A mismatch or well-balanced light, contrast and color with little clipping starts at 75%. Other previews start at 100%. A rise over one percentage point in near-white (>0.97) or near-black (<0.02) area, or over two points in saturated area (HSV S >0.85 and V >0.35), reduces strength by 25 points per attempt down to 25%. Remaining warnings stay visible. This heuristic cannot determine sensor clipping or aesthetic quality.
- New automatic subject, people and face masks are skipped below 0.5% or above 97% mean coverage, or when over 35% of samples are between 64 and 191 inclusive. This checks ambiguity in a matte. It does not measure recognition confidence. Hand painting, imported masks and existing selections remain available. CLI/MCP Vision generation requires the Mac helper.

## CLI and MCP

Use an existing scene.photoproj. The read-only report includes each full plan and its separate suggested strength. Use that strength for preview and any separately authorized commit after checking the version.

```sh
lumasway style-review --request - --json <<'JSON'
{"project":"scene.photoproj","review":{"presets":["fuji-classic-chrome","atlas-night-ferry"],"preference":{"order":["atlas-night-ferry","fuji-classic-chrome"],"reason":"Reflected light"}}}
JSON
```

Full MCP accepts the same object under `style_review`. Use an empty `review.presets` for measurements alone. Pass an array of reference paths in `review.references` or reuse `result.profile` as `review.profile`. Optional `review.series` paths return zero-based results in input order. Use raster exports for references and series. The project retains its decoder and input classification. Hosts manage their own saved profiles and preferences independently of the apps. A null `outside` means no reference set. An empty array means all five readings are within range.
