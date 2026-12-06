# LumaSway Color Grading Examples

[简体中文](grading-examples.zh-CN.md) · [First-principles guide](color-grading-first-principles.md) · [Course review](thomas-color-course-audit.md)

A backlit portrait and a sunset silhouette can have the same low median luma. In the portrait, check whether the face is legible. In the silhouette, check the shape of the figure. The scene determines what to measure and when to stop. Treat the adjustments below as starting points. Look at the image, make one small change, and compare the result before adding another control.

## Read the light and tone

| Example | Scene and first move | Before-and-after check |
| :--- | :--- | :--- |
| 01 · Backlit window portrait | The window holds bright clouds and the face is dark. Try `light.shadows +20`, then `light.highlights -15` if the window needs restraint. | Check the cheek and the clouds separately. The face should keep its shape, the clouds their texture, and the hairline should stay free of a gray halo. |
| 02 · White clothing in snow | The snow and clothing both sit near the bright end of a deliberately high-key image. Start with `light.highlights -15`, using the cloth and snow texture to judge the amount. | The illuminated areas should still read as white, with enough separation between the clothing and snow. Sun glints can approach pure white. |
| 03 · Sunset silhouette | `lumaP50` is low and the figure already reads clearly. Hold exposure and try `light.highlights -10` to shape the sunset clouds. | Keep the figure distinct against the sky and preserve the glow on cloud edges. Leave distracting details in the dark. |
| 04 · River in mist | The far bank's low contrast conveys distance. Compare `light.dehaze 0` and `+8`. | The foreground should read clearly and the far bank should still recede. Choose the gentler version if both banks become equally dark. |
| 05 · Window light and a table lamp | The cloth looks blue by the window and yellow by the lamp. Set white balance for the subject's light. For raster, adjust `color.warmth` or `color.tint` in small steps. For RAW, use `wb.kelvin` or `wb.tint`. | Sample the cloth under both sources. Check that the subject side looks natural and that the difference between the lights still makes sense. |
| 06 · Bright edge changes the histogram | A strip of white wall fills the right edge. Build a `geometry.crop` candidate and compare the full renders. | A lower `nearWhiteRatio` can come from a smaller area of white. Sample the same object in both frames to distinguish a framing change from a tonal change. |

## Separate subjects with color

| Example | Scene and first move | Before-and-after check |
| :--- | :--- | :--- |
| 07 · Orange clothing next to skin | The clothes and skin share part of the orange band. Try `hsl.orange.sat -8` and check both. | If the skin goes gray while the clothes still compete, revert the hue-band adjustment. A spatial mask is needed to isolate the clothes independently. |
| 08 · Blue shade on a white wall | The lit wall is near neutral and only the shaded side needs cooling. Try `grading.shadows.hue 205` and `grading.shadows.sat 12`. | Sample the lit and shaded areas. The shade should move toward blue, the lit wall should remain near neutral, and the transition should stay smooth. |
| 09 · Foliage and a green jacket | The foliage is too vivid and the jacket shares its hue. Try `hsl.green.sat -12` and check the neighboring yellow-greens too. | Aim for quieter foliage and a believable jacket. If the global hue adjustment affects too much, use a spatial selection for the next edit. |
| 10 · Bright red sign with flat lettering | The sign's luma is below white, but its red channel can still approach the limit. Try `light.highlights -15` and inspect letter edges and the illuminated surfaces. | Check the near-white area and the red detail separately. Clear edges with flat interiors can indicate a lack of recoverable texture. |
| 11 · Gray and gold architecture | A brass handle already supplies warmth. Blue in the façade competes with it. Start with `hsl.blue.sat -18` while keeping the brass color. | Brass should stand out through its contrast with the surroundings. Preserve visible metal texture and allow some blue chroma in the façade. |
| 12 · Black and white from a graded image | The edit already contains a cool shadow grade, RGB channel curves, or a LUT. Set `color.saturation` to `-100`, then check later stages for residual color and reset them as needed. | Sample flat shadows, midtones and highlights to check that `chroma` is near zero. Shape grayscale separation with `curve.master`. |

## Compare references and exports

| Example | Scene and first move | Before-and-after check |
| :--- | :--- | :--- |
| 13 · A high-key reference with deep blacks | The portrait has a bright background and dark hair. Read `lumaP50`, then compare background, face and hair using their `L*` ordering. | If the face already looks bright enough, work on the background and tonal endpoints. Preserve texture in the hair and account for differences in lighting. |
| 14 · Red coat and navy coat | The compositions are similar and the coats have different object colors. Compare the coat-to-background `L*` difference, edge definition and relative chroma. | Give the coat a similar visual role in each frame while preserving its hue. |
| 15 · Two frames in a travel series | Both frames show an overcast street. One contains more white wall, the other more dark wood. Sample the gray stone path and a warm storefront in each. | Look for consistent relationships across the pair. The overall histograms can differ with the materials in each frame. |
| 16 · Web and wide-gamut delivery | Export an sRGB JPEG and a Display P3 16-bit TIFF from one recipe. Open both in an ICC-aware viewer and inspect a saturated sign and neutral stone. | Each export should carry the selected profile. If a web preview differs, check the output space, embedded profile and viewing conditions before changing the recipe. |

<a id="color-chart-labs"></a>

## Run four exercises on two color charts

These original 96 × 64 pixel charts were made for the exercises. The reference moves the gray and blue patches and changes their values. Use the charts to test exposure, shadow tint, sample coordinates and export from a committed revision. The commands require `lumasway` and Python 3 and run locally.

| Current chart | Reference chart |
| :---: | :---: |
| ![Blue, gray and white above deep gray, orange and green](assets/grading-source.png) | ![Gray, blue and white above deep gray, orange and green](assets/grading-reference.png) |

### Create the project, samples and candidate plans

Run from the repository root. Each run uses a new temporary directory, and the three plans are based on the new project's revision 0.

```sh
grading_lab=$(mktemp -d)
cp docs/guides/assets/grading-source.png "$grading_lab/source.png"
cp docs/guides/assets/grading-reference.png "$grading_lab/reference.png"
cd "$grading_lab"
lumasway project create --input source.png --project lab.photoproj --json > project.json
python3 - <<'PY'
import json
from pathlib import Path

project = json.loads(Path('project.json').read_text())['result']

def write_json(name, value):
    Path(name).write_text(json.dumps(value, indent=2) + '\n')

def region(x, y):
    return {'x': x, 'y': y, 'width': 0.12, 'height': 0.18}

samples = [
    {'label': 'sky',   'current': region(0.10, 0.12), 'reference': region(0.44, 0.12)},
    {'label': 'gray',  'current': region(0.44, 0.12), 'reference': region(0.10, 0.12)},
    {'label': 'paper', 'current': region(0.77, 0.12), 'reference': region(0.77, 0.12)},
    {'label': 'shade', 'current': region(0.10, 0.65), 'reference': region(0.10, 0.65)},
]
write_json('samples.json', samples)

rotated_samples = []
for sample in samples:
    r = sample['current']
    candidate = {'x': 1 - r['y'] - r['height'], 'y': r['x'],
                 'width': r['height'], 'height': r['width']}
    rotated_samples.append({**sample, 'candidate': candidate})
write_json('rotated-samples.json', rotated_samples)

edits = {
    'exposure': {'light.exposure': 1.0},
    'cool-shadows': {'grading.shadows.hue': 205, 'grading.shadows.sat': 18},
    'rotate': {'geometry.rotate90': 90},
}
for name, controls in edits.items():
    plan = {
        'schemaVersion': 1,
        'assetId': project['assetId'],
        'baseRevision': project['currentRevision'],
        'requestId': f'grading-lab-{name}',
        'operations': [{'op': 'set', 'id': key, 'value': value}
                       for key, value in controls.items()],
    }
    write_json(f'{name}.json', plan)
PY
```

### Exercise A · Double the exposure and check the highlights

Render the same `+1 EV` plan at 0%, 50% and 100%. Compare `meanSrgb` in the `gray` and `paper` samples. The 50% candidate applies `+0.5 EV`. Read `candidate.nearWhiteRatio` to see how much of the frame is near white.

```sh
for strength in 0 0.5 1; do
  lumasway compare --project lab.photoproj --reference reference.png \
    --plan exposure.json --strength "$strength" --samples samples.json \
    --json > "exposure-$strength-report.json"
done
lumasway preview --project lab.photoproj --plan exposure.json \
  --strength 0.5 --out exposure-preview.png --json
```

At 0%, the candidate report matches the current report. At 100%, the gray signal doubles in linear light and its encoded channel rises from `0.502` to `0.688`. The paper patch already reaches display white at 50%. Additional exposure still lifts the gray, while the paper has used up its headroom.

| Plan strength | Gray sRGB | Paper sRGB | Frame `nearWhiteRatio` |
| :--- | ---: | ---: | ---: |
| 0% | 0.502 | 0.949 | 0.0% |
| 50% | 0.588 | 1.000 | 16.7% |
| 100% | 0.688 | 1.000 | 16.7% |

### Exercise B · Measure where a blue-green shadow grade lands

Compare `labD65` in `shade` and `paper`. The shade is the target and the white paper is the area to protect. The third component of `labD65`, `b*`, moves toward blue as it decreases.

```sh
lumasway compare --project lab.photoproj --reference reference.png \
  --plan cool-shadows.json --samples samples.json --json > cool-shadows-report.json
```

`shade` gains chroma and its `b*` moves from approximately `0.00` to `−3.83`. `paper` keeps its Lab reading. The shadow wheel acts according to the pixel's tone. In a portrait, check hair or skin that falls within the same range.

### Exercise C · Follow a patch through a 90° rotation

Compare the same rotation plan and reference twice, changing only the candidate sample rectangles. For a clockwise 90° rotation, the rectangle's top-left point moves from `(x, y)` to `(1 − y − height, x)` and its width and height swap.

```sh
lumasway compare --project lab.photoproj --reference reference.png \
  --plan rotate.json --samples samples.json --json > fixed-coordinates.json
lumasway compare --project lab.photoproj --reference reference.png \
  --plan rotate.json --samples rotated-samples.json --json > rotated-coordinates.json
```

Check that `candidate.width` and `candidate.height` change from `96 × 64` to `64 × 96`. In the fixed-coordinate report, `sky` can point to a different patch. In the rotated-coordinate report, `sky` matches the current image's color. The reference coordinates still point to its relocated blue patch.

### Exercise D · Commit a plan that you have reviewed

Continue from the revision 0 project after comparing the previews. Validate the plan and dry-run it, then commit at 50% strength and export both color spaces. Undo the committed edit at the end.

```sh
lumasway recipe validate --project lab.photoproj --plan exposure.json --json
lumasway recipe apply --project lab.photoproj --plan exposure.json \
  --strength 0.5 --dry-run --json
lumasway recipe apply --project lab.photoproj --plan exposure.json --strength 0.5 --json
lumasway export --project lab.photoproj --out lab-srgb.jpg --format jpeg --color-space srgb --json
lumasway export --project lab.photoproj --out lab-p3.tif --format tiff16 --color-space display-p3 --json
lumasway history undo --project lab.photoproj --json
lumasway inspect --project lab.photoproj --json
```

The dry-run returns `applied: false`. The commit creates revision 1 with `+0.5 EV`. Undo produces revision 2 and restores exposure to 0. The two exported files retain the look at the time of export. On macOS, inspect the profiles and sample depths with `sips -g profile -g bitsPerSample lab-srgb.jpg lab-p3.tif`.

All four exercises were verified with the two synthetic PNGs on macOS 26.6.2 arm64 and LumaSway 0.1.1. Checks covered exposure and Lab readings, sampling after rotation, commit and undo, and the profile and sample depth of both exports. The source image bytes stayed identical throughout.
