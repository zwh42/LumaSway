# Take a look to another photo

[简体中文](look-tools.zh-CN.md) · [Import LUTs and masks](portable-looks.md) · [Verification](../planning/look-tools-verification.md)

Try the rainy street sample. To keep a wall warm while cooling the rest of the scene, protect the wall first. To reuse the color treatment in another application, export a LUT.

## Protect an area

1. Choose **Paint** under presets and imports on Mac or **Create a mask** on iPhone. Choose **Refine** to continue from the saved mask, including its inversion.
2. Choose **Protect color (replace)** and tap the wall in the original. The tool samples nearby colors and grows a connected region. A dark door frame can separate two matching walls. Increase Range for a wider color match. Controls affect the next stroke or sample.
3. **White applies all edits. Black keeps the original.** Protect replaces the mask with black over the sampled region and white elsewhere. Use Subtract color to protect an additional region. Add uses the greater coverage and Intersect the lesser. Paint adds white and Erase darkens. Feather controls the width of the transition. Toggle Overlay on Mac or Mask only on iPhone.
4. Undo up to 12 marks or reset before applying. Mac also saves a grayscale PNG. On iPhone, preview and confirm. The project stores the resulting map by digest. Reopen to refine it or undo the revision. Individual strokes are temporary.

**Portraits.** People includes clothing. Face intersects local Vision person segmentation with facial contours, feathers inward and excludes brows, eyes and lips. Intersect with a color sample or paint to refine. Invert to preserve the face. Check hairlines, glasses and partial profiles. Paint manually if detection fails. Only Subject, People and Face invoke Vision for this workflow. Sampling and replay work offline without a model.

The upright, uncropped source preview is at most 1600 pixels on its long edge. Coverage has 8-bit precision. Keep the original of a higher resolution mask before refining it. One adjustment mask affects all edits, including previous ones, before geometry and framing. Use [local layers](studio-tools.md) for separate exposure, warmth and saturation changes.

## Check detail at actual size

Find **Multiscale denoise** and **Mid-scale texture** in Pro detail or iPhone tool search. Denoise (0–100) attenuates small luminance variations at two scales. Texture (−100 to 100) softens or enhances intermediate detail. Both default to zero. Start with 25 and −10 respectively and check lettering and shadow noise at 100%. Both CPU stages run after repairs and before conventional detail. The scale changes with working resolution.

Committing either nonzero control upgrades the project to format 3. Undo keeps that version for redo. Older apps may open it read-only and cannot reproduce the new detail effects.

## Export a look or a finished image

Press ⌘E on Mac or open Export on iPhone. Photo and LUT exports both use the saved revision. Compare the two previews and apply the draft to include its adjustments. Choosing the saved revision keeps the draft available for further editing.

- **Export LUT** uses nonlinear sRGB D65 input and output. Choose 17³ for a compact file, 33³ by default or 65³ for denser sampling. Review included and skipped controls. Only HSL, point colors, grading, curves, an existing LUT, monochrome mixing and fade are included. Exposure, white balance, noise reduction, masks, grain, vignette and crop are omitted. Without active look controls the table is identity. The global transform is sampled without any mask.
- Both the existing LUT strength and export strength are baked in. Reimport at 100% on a fresh photo. The report compares the transform with the parsed table on 2,744 RGB samples and shows mean and peak ΔE00. This estimates interpolation error only. Check color spaces before moving to P3, Log or HDR.
- **PNG 16** stores 16 bits per channel in sRGB or Display P3. Ordinary PNG remains 8-bit. Choose [TIFF 32](extended-range.md) to preserve linear highlights above SDR white.

| Verification | Checks before publication |
| --- | --- |
| Quick | Nonempty file, codec and dimensions |
| Standard (default) | Also checks depth, ICC, orientation and requested EXIF values |
| Strict | Decodes the file and checks each lossless channel against its encoding target. JPEG reports normalized mean absolute error without a universal rejection threshold. Allow extra memory and time. |

Verification failure leaves the destination intact. HDR gain maps use separate platform checks. Mac batch export supports the same three levels. Source GPS is excluded by default.

## CLI and MCP

Use an existing scene.photoproj and new output paths. Inspect the selection before importing it. Import registers an asset. Set [look.mask](portable-looks.md) with its digest and commit the detail adjustments. LUT and image exports are independent.

```sh
lumasway mask create --request - --json <<'JSON'
{"project":"scene.photoproj","out":"wall.png","marks":[
  {"tool":"sample","point":[0.32,0.49],"tolerance":0.28,"blend":"protect"},
  {"tool":"brush","points":[[0.1,0.1],[0.3,0.2]],"radius":0.05,"feather":0.8,"blend":"add"}
]}
JSON
lumasway mask import --project scene.photoproj --file wall.png --json
lumasway lut export --project scene.photoproj --size 33 --strength 0.5 --out street.cube --json
lumasway export --project scene.photoproj --format png16 --verification strict --color-space display-p3 --out street.png --json
```

```json
[
  {"op":"set","id":"detail.waveletDenoise","value":42},
  {"op":"set","id":"detail.bandTexture","value":-20},
  {"op":"set","id":"effects.fade","value":14}
]
```

MCP tools `create_mask`, `import_mask`, `export_lut` and `export_image` accept the corresponding fields directly. Use `colorSpace` for color space. Batch creation accepts `verification` set to `quick`, `standard` or `strict`. Coordinates start at the top left. Coordinates, tolerance and feather range from 0 to 1. Radius is a fraction of the shorter edge. Blend modes are `add`, `subtract`, `intersect` and `protect`. Use `base` set to `blank` (default) or `current`. The `subject`, `people` and `face` bases require the packaged Mac CLI with the sibling `lumasway-portrait` helper. Other platforms can import the saved grayscale PNG. CLI masks store 8-bit coverage in a 16-bit container.
