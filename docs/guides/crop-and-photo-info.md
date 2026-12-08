# Cropping, composition and photo information on Mac

[简体中文](crop-and-photo-info.zh-CN.md) · [Back to LumaSway](../../README.md)

Open a photo and click **Crop** below the canvas. Click a ratio, drag inside the frame to reposition it, drag a corner to resize, or pinch on a trackpad to zoom around your fingers. Choose Free to adjust width and height independently. Swap Aspect exchanges the frame dimensions. Rotate Left and Rotate Right turn both the photo and its selection by 90°. Reset Crop restores the whole frame. Press Return to commit or Escape to cancel. Rotation and cropping share one undo step. Reopen Crop to recover content outside a previous selection. The ratio controls, handles and Done action follow mobile photo editors. [Apple Photos](https://support.apple.com/guide/iphone/iph0f3ebb1dd/ios) · [Google Photos](https://support.google.com/photos/answer/6128850?co=GENIE.Platform%3DAndroid&hl=en)

## Where to place a subject

Positions below are measured from the top-left corner of the final crop. Pick a subject and decide how much of its surroundings you want to keep.

| Aspect | Typical use | A starting point |
| --- | --- | --- |
| 3:2 | 4×6-inch prints, street photography | Place someone walking right near a left thirds intersection and leave space ahead. For a placement closer to center, try the 38.2% vertical. |
| 4:3 | Everyday phone photos, environmental portraits | Balance the subject at a thirds intersection with a detail on the opposite side. For symmetrical architecture, align the central axis. |
| 1:1 | Avatars, products, still life | Center a single subject and compare the margins on either side. |
| 16:9, 2:1 | Desktop backgrounds, landscape covers | A lower-third horizon emphasizes the sky. An upper-third horizon emphasizes the foreground. Try the centerline for a reflection. |
| 9:16, 4:5, 2:3, 3:4 | Phone backgrounds, vertical covers and portraits | Try the eyes at the upper third. Position a subject looking left near the upper-right intersection to leave gaze room. |

These are starting points. Fujifilm discusses balance across formats and the symmetry of the square. Nikon illustrates horizon and gaze placement, and Adobe shows the upper-third eye line. [Fujifilm on aspect ratios](https://www.fujifilm-x.com/en-gb/learning-centre/working-with-different-aspect-ratios/) · [Fujifilm on square frames](https://www.fujifilm-x.com/en-gb/learning-centre/shoot-square/) · [Nikon composition guidelines](https://www.nikonusa.com/learn-and-explore/c/tips-and-techniques/5-easy-composition-guidelines) · [Adobe portrait guide](https://www.adobe.com/express/learn/blog/how-to-take-portrait-photos-with-your-phone)

## Reading the guides

- **Center, Thirds and Golden Ratio** divide each axis at 50%, 33.3% / 66.7%, and 38.2% / 61.8% respectively. Dots mark intersections. The percentages stay constant as the pixel distances change. [Fujifilm on the golden ratio](https://www.fujifilm-x.com/en-gb/learning-centre/the-golden-ratio/)
- **Golden Triangle** draws a diagonal and projects the two unused corners perpendicularly onto it. For the descending diagonal, both coordinates of the first and second points are approximately 30.8% and 69.2% in 3:2, 36% and 64% in 4:3, and 24.0% and 76.0% in 16:9. Both meet at the center in 1:1. Choose the mirrored version to follow a road or railing in the opposite direction. [Photography curriculum](https://cbseacademic.nic.in/web_material/Curriculum24/publication/Photography_Module2.pdf#page=80) · [Nikon example](https://www.nikon.co.uk/en_GB/learn-and-explore/magazine/tips-and-tricks/7-composition-grids-to-try-for-better-food-photography)
- **Suggested** shows the center crosshair for square frames and thirds for other formats. Switch or hide guides at any time. They appear only in the crop editor.

## Read and edit EXIF

Click **ⓘ Photo Info · EXIF** above the canvas. Expand Original Tags to inspect source values. Edit the artist, copyright, description, capture time, camera make and model, lens, ISO, exposure time, aperture and focal length. Enter exposure in seconds or as a fraction such as `1/125`. Enter capture time as `2024:02:29 12:34:56`.

Save records the populated fields in project history and includes them in subsequent JPEG, PNG, 16-bit TIFF and WebP exports. Clear a field to omit it, or choose Clear Export Metadata to restore the default EXIF-free export. The original file is preserved. GPS and maker notes are excluded from exports.

Run `lumasway inspect --project scene.photoproj --include-exif --json` to read the original photo’s tags and the 11 editable fields that are present. EXIF inspection is opt-in and can show GPS coordinates stored in the source. JPEG, PNG, TIFF, WebP, HEIF/AVIF and some TIFF-based RAW containers are supported by the headless reader. ImageIO on macOS may expose additional formats and tags.

Pass the operations below in one EditPlan to `lumasway recipe apply --project scene.photoproj --plan crop.json --json`. Use the current asset ID and revision from `inspect`. Coordinates are normalized from the top left after rotating clockwise.

```json
[
  {"op":"set","id":"geometry.rotate90","value":90},
  {"op":"set","id":"geometry.crop","value":{"x":0.25,"y":0.25,"width":0.5,"height":0.5}}
]
```

The crop overlay, ratios and gestures are visual aids in the Mac editor. The CLI accepts the resulting rectangle directly.

The CLI accepts the same operation. For example, `{"op":"set","id":"metadata.exif","value":{"artist":"Studio","iso":"400","exposureTime":"1/125"}}` replaces the export field set. Use `{"op":"reset","id":"metadata.exif"}` to clear it.
