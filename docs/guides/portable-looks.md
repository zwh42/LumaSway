# Make editable presets from tutorials, photo pairs and external files

[简体中文](portable-looks.zh-CN.md) · [Mac darkroom](mac-darkroom.md) · [Choosing a preset for the light](color-grading-first-principles.md#scene-presets) · [Verification](../planning/photography-skills-verification.md)

## Quick Collection and larger Canon CR3 previews

**Mac** Open the menu next to Quick Collection in the library sidebar. Create or select a target album. Press Q or use the context menu to collect a photo or a selection. A mixed selection adds missing photos. Press Q when all are in the album to remove them. In preview, Q acts on the current photo only. Click the album to filter, then All Photos to return. Typing in Search leaves the collection alone.

**iPhone** Choose an album using the menu under Continue Editing. Tap the bookmark on a project tile or in its review detail. Tap the album name to filter and tap again to return. Import external folder photos as projects before collecting them.

Each device stores its own list of library entries on Mac or project IDs on iPhone. The list is independent of picks, ratings, the shortlist and editing history. Removing an album requires confirmation and keeps all photos and projects. At least one album remains. These collections do not create system albums or travel with project copies.

**Canon CR3** The reader ranks complete JPEGs by pixel count within the first 16 MiB, up to 48 MP. A truncated track can fall back to a smaller complete preview. Mac review requests up to 4096 pixels on the long edge from the embedded image. iPhone review detail and the camera receiver request up to 3072. Confirm fine detail on the full RAW. CLI `match --mode camera` and MCP `match_reference` use the same ranking for their reference.

## Camera matching, film and clock alignment

- **Match the camera JPEG.** With a fully decoded RAW, choose on-device analysis in the Agent reference sheet, then Preview camera JPEG match. No external photo is required. The first 16 MiB must contain a complete JPEG with a short edge of at least 480 pixels and at most 48 MP. If unavailable, choose a separate reference. Review each proposed change over the saved RAW recipe, adjust strength and apply or discard. Applying is undoable. Check crops, monochrome styles, skin tones and clipped highlights. A lower distribution error cannot guarantee a visual match.
- **Four built-in films.** Use the Pro LUT section on Mac or All Tools → Color → Custom LUT on iPhone. Open Built-in film · FilmSim. Try Provia Std for everyday photos, Classic Chrome for streets, Velvia Vivid v2 for landscapes or Acros at full strength for monochrome. Start at 85% and reduce strength if saturated colors shift. Selection registers a portable asset in the project. Discarding a preview retains that asset. These are separate from the 100 parametric presets. Thanks to [Sébastien Guyader](https://github.com/sguyader/FilmSim) for the CC0 originals. The resampled 64³ Hald grids retain the limits of the 8-bit source and have no manufacturer endorsement.
- **Align cameras.** Use the batch grouping panel or model-free library review on Mac, or review rules on iPhone. Pick a fixed photo A and a photo B taken at the same instant by another model. Check the offset in seconds. Alignment shifts EXIF times of B’s make and model in the current review, reorders the list and rebuilds groups. Pick a new pair to replace the offset or reset alignment. Identical models cannot be distinguished. File modification times are excluded. Original files and EXIF remain untouched.

```sh
lumasway match --project raw.photoproj --mode camera --out camera.json --json
lumasway recipe apply --project raw.photoproj --plan camera.json --dry-run --json
lumasway lut import --project raw.photoproj --builtin classic-chrome --json
lumasway ingest regroup --catalog scan.json --clock-anchors photo-00001 photo-00003 --out aligned.json
lumasway ingest regroup --catalog aligned.json --reset-clocks --out restored.json
```

MCP · `match_reference` → `mode: "camera"` (omit `reference`), `import_lut` → `builtin: "provia" | "classic-chrome" | "velvia" | "acros"`, `ingest_regroup_catalog` → `clockAnchors: ["photo-00001","photo-00003"]` or `[]`. The returned `clockOffsetMs` is in milliseconds. Set `look.lut` with the registered SHA-256 and `strength` from 0 to 1. [Credits · 致谢](../../THIRD_PARTY_NOTICES).

## Check the camera settings while choosing a frame

In the large library preview or darkroom on Mac, click **Photo Info** at the bottom left. Look for the camera, lens, focal length, aperture, shutter speed, ISO, exposure compensation, metering mode, white balance, flash and capture time. During batch review, press **I** for information and **F** for focus and detection overlays.

Turn on **Show camera AF point** to see the position recorded by the camera. In a burst, look for a square near the eye, then zoom in to inspect the eyelashes. The photographer might have recomposed after focusing, and the shutter speed might have allowed motion blur. Batch review uses circles for detected eyes and dashed boxes for detected subjects. EXIF subject area has its own entry.

The reader recognizes some [Sony FocusLocation](https://exiftool.sourceforge.net/TagNames/Sony.html), [Nikon AFInfo2](https://exiftool.sourceforge.net/TagNames/Nikon.html#AFInfo2V0400) (0400/0401) and [Fujifilm FocusPixel](https://exiftool.sourceforge.net/TagNames/FujiFilm.html) records. Availability depends on the camera, firmware and export software. If no reliable coordinates are available, the camera AF square stays hidden. Try the original camera file.

## Photo skills and batch imports

Open a photo in an Agent-enabled build. Choose **Agent → Photo skills**, inspect the steps and source, then select **Add to draft**. Try Cinematic palette with “Keep the streetlights warm” on a separate line. Switching or removing a skill keeps your notes. A modified template becomes personal text. Adding a skill does not edit the image, enable attachments or send a request. Match a reference asks for a separate image. Series starting point proposes changes only to this frame. Check the model and attachments before sending, then preview before applying or discarding.

Choose **⌘3 → Preset** on Mac or **Looks → Import look** on iPhone. One file opens a preview. Multiple files go to the local library without editing the photo. Identical files with the same name appear once. Select extracted files, not a ZIP or manifest.json. M01–M16 Outdoor Light and N01–N16 City Light are 32 original looks. Community files are imported locally and are not distributed with LumaSway.

```sh
lumasway preset list --json | jq '.result.photoSkills[] | {id,title,prompt,reference}'
lumasway preset import --project scene.photoproj --file street.rrpreset --strength 0.5 --dry-run --json
```

In MCP use `list_presets` for `photoSkills` and `import_preset` to preview conversion. Review `creator`, `skipped` and `warnings`.

## Where the built-in looks come from

Press **⌘3** to search or filter the 100 built-in recipes by Insta, Photographers, Film, Cinema, Japanese, Landscape, Portrait, Travel, Street & Architecture, Food & Still Life, Night, Mono, Outdoor Light or City Light. Click a preset’s info button for sources. The [grading library](../../knowledge/grading-styles.json) records each recipe’s intended use, pitfalls and settings. LumaSway developed the settings independently, studying lighting and color in public tutorials, photography communities and artwork. A reference added to a recipe documents the technique. It cannot establish the original creator’s slider values or grant permission to redistribute files.

- **Rain on Glass** draws on [500px’s rainy-day photography ideas](https://iso.500px.com/10-rainy-day-photo-tricks/). Highlights −26 retains detail in reflections. Texture +17 brings out the edges of drops. Lower texture first if distant wires become distracting.
- **Cross Process** draws on [Fuji X Weekly’s cross-processing example](https://fujixweekly.com/2018/10/15/my-fujifilm-x100f-cross-process-film-simulation-recipe/). The green curve lifts shadows and the blue curve falls in the highlights, giving reflections an amber cast. Reduce overall strength if faces start to look green.

## Match a reference from a different scene

Open the target in the Mac darkroom, press **⌘L** and choose **Match Reference**. Drop in a local JPEG or PNG. The scenes and framing can differ. If you already chose a reference in Analysis, use the button beside its filename.

Choose **Color** to keep the exposure setting, **Tone** to fit the lightness distribution, or **Color and tone** to fit both by default. **Limit color shifts in skin-like tones** restricts changes to sampled colors without identifying faces. Click **Preview on Mac** to review individual edits, adjust strength and apply or save a preset.

The engine starts from your current recipe and compares OKLab lightness percentiles and colors across tonal ranges. A smaller distribution distance indicates closer statistics. Objects occupying different amounts of the frame can affect the score, so check skin and neutral surfaces. Without an improvement, the project stays unchanged and the CLI and MCP return `plan: null`.

```sh
lumasway match --project street.photoproj --reference film.jpg --mode full --strength 1 --protect-skin --lang en --out match.json --json
```

The MCP tool `match_reference` accepts `project`, `reference`, `mode` (`color`, `tone` or the default `full`), `strength` (0 to 1, default 1), `protectSkin` (off by default) and `lang`. Proposing a match leaves history unchanged. The returned targets already include the requested strength, so apply them at full strength.

## Turn two photos or a tutorial into settings

Open the **target photo** first. Click the Agent robot or press **⌘L**. Both workflows below work offline.

| What you have | What to do in Agent | How to read the result |
| --- | --- | --- |
| Two versions of one photograph | Choose **Before & After**. Drop each file into its slot. Use matching framing without borders or text over the picture. | The engine compares colors sampled at corresponding positions and tries exposure, tone, color, HSL and RGB curves. Lower error means a closer match on that pair. |
| Written steps | Choose **Tutorial** and paste steps separated by commas or line breaks. Try “Exposure +0.3 EV, Highlights -25, lift shadows, Orange Saturation -12”. | Numbers become targets. Direction-only instructions get estimated values. The last setting for a repeated control wins. A warning indicates when unrecognized text caused the rest of a clause to be skipped. |

Use two JPEG or PNG files for the pair. The engine also reads TIFF, WebP, BMP and QOI. Each image needs a short edge of at least 24 pixels and must fit within 48 MP and 96 MiB. Aspect ratios should agree within about 1.5%. Misalignment, too little detail or negligible improvement can prevent a suggestion. The fit approximates global effects. The exact sequence of edits, local masks and retouching cannot be recovered. Check absolute RAW white balance by hand. For a single reference or two different scenes, see the [reference grading exercise](color-grading-first-principles.md#reference-grading).

Local tutorial parsing accepts up to 16 KiB of Chinese or English UTF-8 text. For subjective instructions such as “make it feel more cinematic”, choose **Interpret with AI**. On a local suggestion, **Refine with AI** puts the summary and selected values into the composer. The two reference files stay on this Mac. Both actions create a draft with sharing of the current photo preview switched off. Review the draft and provider before sending.

1. Click **Preview on Mac**. Review the proposed adjustments, disable unwanted ones and set overall strength. At full strength the values replace the corresponding controls. For example, if exposure is +0.2 EV and the tutorial specifies +0.3 EV, the result is +0.3 EV. Other controls keep their values.
2. To reuse the look, click **Save Preset** and name it. Find it under **My Presets**. Saved settings include enabled values and curves at the chosen strength. They exclude the reference photos, tutorial text, framing, EXIF, project LUT and mask.
3. Click **Apply** to create one history entry. Use **Fine-tune** beside an applied adjustment to open its manual control. **⌘4** opens HSL and grading, **⌘5** opens curves, and **⌘Z** undoes a change. Preview on each new photo because some white balance controls apply only to RAW or only to rendered images.

## Import from Lightroom, Photoshop and other editors

In **⌘3**, choose **Preset**, **LUT** or **Mask** in the import area. For PNGs, choose LUT for a color lookup table and Mask for a grayscale coverage map.

| File | What carries over | Limits |
| --- | --- | --- |
| Lightroom / Camera Raw [XMP](https://developer.adobe.com/xmp/docs/xmp-namespaces/crs/) | Compatible global settings from normal develop presets or sidecars, including exposure, tone, white balance, HSL, grading, detail and point curves | [Adaptive masks](https://helpx.adobe.com/lightroom-classic/desktop/process-and-develop-photos/masking.html), camera profiles and embedded looks cannot be reconstructed. Local settings are skipped to prevent them from affecting the whole photo. |
| Photoshop [ACV](https://www.adobe.com/devnet-apps/photoshop/fileformatashtml/) | Version 1 or 4 composite and RGB channel curves, 2–19 points per curve | Uses LumaSway curve interpolation. |
| [RawTherapee PP3](https://github.com/RawTherapee/RawTherapee/tree/ed85e6628fdc7a7ef305cb8c32c7075f70111abf/rtdata/profiles) | Exposure, contrast, saturation, monochrome switch and RGB point curves. The first Standard, FilmLike or SatAndValueBlending exposure curve takes priority over LCurve. | No Lab transform, film blending, monochrome channel mixing, automatic histogram matching, pixel shift or negative inversion. |
| [RapidRAW community presets](https://github.com/CyberTimon/RapidRAW-Presets) | One look per UTF-8 .rrpreset file. Converts global tone, HSL, grading wheels, four point curves, detail, vignette and grain. Keeps a valid creator credit. | Relative warmth and tint apply to raster inputs. Skips embedded LUTs, file references, masks and crops. Rendering differs across apps. |
| DCP [ProfileToneCurve](https://exiftool.org/TagNames.pdf#page=18) | Approximate a standalone camera profile’s tone curve as a master curve, reducing dense curves to at most 32 points. | Camera matrices, hue/saturation maps and look tables are skipped. Missing curves are rejected. A linear curve resets the existing master curve. |
| [CUBE, 3DL, CSP](https://helpx.adobe.com/photoshop/desktop/save-and-export/export-files-to-different-formats/export-color-lookup-tables.html) or [Hald CLUT PNG](https://usage.imagemagick.org/color_mods/#hald-clut) | Standalone 1D tables with 2–65,536 points or 3D tables with 2–65 points per side. 3DL accepts strictly increasing integer grids starting at zero, including uneven spacing, [CSP](https://aswf-openrv.readthedocs.io/en/latest/rv-manuals/rv-user-manual/rv-user-manual-chapter-g.html) a linear input mapping and Hald an opaque level 2–8 square. | Maximum 32 MiB each. Match the display color space. There is no automatic Log conversion or combined 1D + 3D table support. An undeclared 3DL bit depth is inferred from the peak, which may misrepresent very dark tables. |
| Grayscale PNG / TIFF | One opaque 8- or 16-bit coverage map. White applies the complete grade, black preserves the original and gray blends. Invert to swap them. | Match the oriented, uncropped original within about 1% in aspect ratio. Maximum 64 MP and 128 MiB. Geometry applies to the whole blended image. |

For example, in a .3dl with input codes `0 64 1024`, the first interval spans just 6.25% of the input range. The remaining interval covers the rest. Grids within one code of even spacing keep the previous sampling behavior. Open projects using irregular tables in an updated build. [Verification](../planning/3dl-verification.md)

XMP, ACV, PP3, RRPreset and DCP files are limited to 2 MiB each. Use UTF-8 for XMP and PP3. Check the conversion report and skipped fields because editors render differently. Import fails if there are no compatible global adjustments. If possible, export a separate grayscale mask from the source editor. A photo can have one active LUT and one active mask. The mask affects earlier adjustments too.

The local app library stores converted preset adjustments. The project stores the original LUT file and a normalized PNG mask stripped of metadata. Importing a mask or an extended LUT format upgrades the project to format 2. Assets remain even if you discard the preview. Copy the project first if you need an older version of the app. Check the LUT’s redistribution terms before sharing a project.

## Correct lens distortion and perspective

On Mac, open **Crop → Lens & Perspective**. Use positive distortion values to correct barrel distortion and negative values for pincushion. Adjust horizontal and vertical perspective to straighten converging lines. These three controls range from −100 to +100. The renderer combines them in one resampling step in the original orientation, zooms to fill the frame, then rotates and crops. Corner exposure adjusts the corners by up to ±2 EV in linear light before grading and keeps the center unchanged. All four controls default to zero.

For example, add `{"op":"set","id":"lens.vertical","value":-10}` to a CLI or MCP plan. The other controls are `lens.horizontal`, `lens.distortion` and `lens.vignette`. XMP import approximates the [Camera Raw fields](https://exiftool.org/TagNames/XMP.html) `LensManualDistortionAmount`, `PerspectiveHorizontal` and `PerspectiveVertical`. It skips external lens profiles. Review the image edges and framing before applying.

## Run a CLI exercise with the sample photo

Start at the repository root with `lumasway` on your PATH. This copies the [rainy street sample](../planning/ios-prototype/rainy-street.jpg) to a temporary directory, renders a tutorial, then estimates settings from the original and that render. Alternatively, put your own `before.jpg` in an empty directory and start at `photo-info`.

```sh
work=$(mktemp -d)
cp docs/planning/ios-prototype/rainy-street.jpg "$work/before.jpg"
cd "$work"
lumasway photo-info before.jpg --json
lumasway project create --input before.jpg --project scene.photoproj --json
lumasway preset learn --project scene.photoproj \
  --text 'Exposure +0.3 EV, Highlights -25, Shadows +18, Vibrance +10' \
  --lang en --out lesson.json --json
lumasway preview --project scene.photoproj --plan lesson.json --out after.png --json
lumasway preset learn --project scene.photoproj --before before.jpg --after after.png \
  --lang en --out pair.json --json
lumasway preview --project scene.photoproj --plan pair.json --strength 0.7 --out trial.png --json
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --dry-run --json
```

- `photo-info` needs no project. In `result.metadata`, `focusPointNorm` holds [x,y] coordinates from the top left of the oriented original, each in 0–1. `subjectPointNorm` separately reports the subject. This sample lacks a camera AF point. `timeSource=file-mtime` identifies a file modification timestamp. The report excludes GPS and body serial numbers.
- Review `result.operations` and `warnings`. `errorBefore` and `errorAfter` give mean absolute sRGB channel errors for samples on this pair on a 0–255 scale. They cannot predict the result on another photo.
- `preset learn` leaves the project unchanged. Supply one pair, `--text`, `--text-file lesson.txt` or `--text-file -` (stdin). `--out` creates a new plan-only file outside the project bundle. Plans target a specific asset and revision. Generate a fresh plan after switching photos or changing the revision.

Check `trial.png` and the dry run. To commit the result, use the same strength.

```sh
lumasway recipe apply --project scene.photoproj --plan pair.json --strength 0.7 --json
```

### Preview a converted preset

Continue in the same directory with `jq` installed. CLI `preset import` commits by default. Keep `--dry-run` when reviewing.

```sh
cat > light.xmp <<'XMP'
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
         xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/">
  <rdf:Description crs:Exposure2012="+0.50" crs:Contrast2012="+12"/>
</rdf:RDF>
XMP
lumasway preset import --project scene.photoproj --file light.xmp --strength 0.7 --dry-run --json > conversion.json
jq '.result | {skipped, warnings, changes: .receipt.changes}' conversion.json
jq -e '.result.plan' conversion.json > converted.json
lumasway preview --project scene.photoproj --plan converted.json --strength 0.7 --out converted.png --json
```

### Register a LUT and mask, then preview them

This uses ImageMagick’s `magick` to create a 4∶5 gradient mask. Skip the first two lines if you have equivalent test files with those names. Asset imports write to the project. Preview leaves the recipe unchanged. Use the returned digests because the mask hash identifies the normalized PNG.

```sh
printf 'LUT_1D_SIZE 2\n0.03 0 0\n1 0.99 0.90\n' > warm.cube
magick -size 4x5 gradient:white-black -depth 8 -type Grayscale sky.png
lut=$(lumasway lut import --project scene.photoproj --file warm.cube --json | jq -er '.result.sha256')
mask=$(lumasway mask import --project scene.photoproj --file sky.png --json | jq -er '.result.sha256')
lumasway inspect --project scene.photoproj --json |
  jq -e --arg lut "$lut" --arg mask "$mask" '
    .result.project as $p |
    {schemaVersion, assetId:$p.assetId, baseRevision:$p.currentRevision,
     requestId:"warm-sky-1", operations:[
       {op:"set", id:"look.lut", value:{sha256:$lut, strength:0.65}},
       {op:"set", id:"look.mask", value:{sha256:$mask, inverted:false}}
     ]}' > masked.json
lumasway preview --project scene.photoproj --plan masked.json --out masked.png --json
```

Use `lumasway lut list --project scene.photoproj --json` and `lumasway mask list --project scene.photoproj --json` to find registered assets. To deactivate one, use `{"op":"reset","id":"look.mask"}` or `{"op":"reset","id":"look.lut"}`. The mask selection switches at 50% overall strength. The gray levels control the blend.

## Call MCP from an external agent

Run this in the same temporary directory. Each line is one tool call.

```sh
lumasway mcp <<'MCP'
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"photo_info","arguments":{"file":"before.jpg"}}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"learn_preset","arguments":{"project":"scene.photoproj","text":"Exposure +0.3 EV, Highlights -25","lang":"en"}}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"learn_preset","arguments":{"project":"scene.photoproj","before":"before.jpg","after":"after.png"}}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"import_preset","arguments":{"project":"scene.photoproj","file":"light.xmp","strength":0.7,"dryRun":true}}}
MCP
```

Read `result.structuredContent`. To review a diff, send the `plan` object to `apply_plan` with `project`, the same `strength` and `dryRun:true`. MCP `import_preset` previews by default. To commit directly, send `dryRun:false`, a stable `requestId` and the reviewed plan’s `baseRevision`. For written steps, `textFile` accepts a local file path. MCP reserves stdin for protocol messages. Asset tools `import_lut` and `import_mask` take `project` and `file`. Use `list_luts` and `list_masks` with `project`.
