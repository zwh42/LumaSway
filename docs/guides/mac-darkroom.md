# Editing photos on Mac

[中文](mac-darkroom.zh-CN.md) · [Research and design](../planning/macos-studio-plan.md) · [Verification](../planning/macos-ui-verification.md)

## From the library to the darkroom

**All Photos** shows imports, projects managed on this Mac and recently opened external projects. LumaSway does not scan Apple Photos. Records with the same original path share a tile. Identical filenames in different folders remain separate.

| Goal | Action | What LumaSway keeps |
| --- | --- | --- |
| Add a shoot to the library | Choose **Import Photos…** or drop photos or folders into the library | Paths, pairings, capture details, import batch and a local cache of subjects. Originals stay in place. Keep the source connected. |
| Pick photos to edit | Click the heart on an imported photo or press P in the library | **Picks** is a virtual folder in the sidebar. It stores paths on this Mac and survives a restart. |
| Edit one photo right away | Choose **Open Photo** (⌘O) | A recognized project resumes, otherwise a new `.photoproj` stores adjustments. Photos with a project alone appear in **Not Imported**. Choose **Add to Library** to classify and pick them. Existing imports stay imported. |
| Work after ejecting a card | Choose **Card & Folder Import** from **Open** or **File**. Open the folder, press P to keep photos and choose the local copy option in **Review Import…** | The library references successful local copies. **Keep** sets the import scope. Use hearts after import to pick photos for editing. Check the results before ejecting the card. |

**Pick photos from a shoot.** Direct imports open **Imported Photos** (⇧⌘L). After several imports, choose **Last Import** for the latest batch. You can also click **Start Review** in the import result. Classification runs in the background and also covers existing imports.

1. **Subjects** shows matching collections for landscapes, street, architecture, people, animals, plants, food and still life. Apple Vision analyzes thumbnails on this Mac without an account, network or external model. A street photo can also appear in Architecture. Both views share one edit history, so the counts can overlap.
2. Filter by subject, type or folder, or search by filename. Click **Review** (⇧⌘I) to see large previews of the imported photos in the current filter. If the filter contains no imports, Review opens **Imported Photos**. Browse with ← / → and press Space or Esc to return to the grid.
3. A single click selects the current photo. Space previews it. Click the heart on the thumbnail or **Add to Picks** below the preview. Click **Remove from Picks** to undo the choice. You can also press P to toggle a pick when the grid or preview has focus. The sidebar count updates immediately. The photo stays in **Imported Photos** and its original and project remain intact.
4. Open **Picks** in the sidebar or the toolbar above the preview. Double-click a photo or select it and click **Enter Darkroom**. If you have multiple picks, the left filmstrip shows only those in the current view. The back arrow preserves the collection, search and selection.
5. Click the robot below History on the right or press ⌘L to open **Agent**. Press again to return to adjustments.

<a id="review"></a>

## Review large previews

- **Check focus.** Space analyzes the current frame. Review compares the group. The large view shows the preview histogram, near-black and near-white percentages, local sharpness, motion blur risk and camera settings by default. A square marks the recorded camera focus point, a circle marks a detected eye and a dashed box outlines the subject. The inspector indicates missing AF data. Press I to toggle information, F to toggle overlays and Z to zoom in. Exposure in a camera preview can differ from a RAW render in the darkroom.
- **Compare similar shots.** LumaSway groups similar shots within each folder in the current filter. When at least two imported frames have measurements, click **View Recommendation** to see the suggested frame marked with a crown. The explanation draws on focus-area sharpness, overall detail, exposure and warnings. Suggestions leave your picks and ratings unchanged.
- **Filter by rating.** Press 1–5 to rate the photo or 0 to clear the rating. Choosing four stars in the sidebar shows only four-star photos. Ratings and hearts work independently.

**Inspect details.** Hold Command or Control and scroll over the grid or photo. Scroll up or right to zoom in, down or left to zoom out. You can also press ⌘+ (or ⌘=) and ⌘−. The grid changes by one column at a time, down to a single column. Press Space for a large preview, zoom up to 6× the fitted size and drag to pan. Press ⌘0 to reset the grid or fit the preview. This Mac remembers the grid size.

**Mark photos.** On imported photos, the trash button is at the top left and the heart at the top right. Press Delete or X to toggle a deletion mark, or P to toggle a pick. Each replaces the other. Deletion marks leave files intact and last until the app quits. In the search field, Delete edits text.

**Review files marked for deletion.** Open **Marked for Deletion** in the sidebar and double-click any photo to preview it. Click **Delete All (N)…** at the bottom right or press ⌘Delete to review every marked photo, including those hidden by search. **Finish Review** opens the same list. A RAW+JPEG pair counts as one photo and includes both files. **Continue Review** preserves the marks. **Keep Originals** clears the marks. **Move to Trash** moves the listed files. **Permanent deletion requires a second confirmation, bypasses the Trash and cannot be undone.**

When viewing a portable project copy, you cannot mark the external original for deletion. If a file changes before marking or confirmation, refresh the library and check it again. Deleting a linked original can prevent its project from opening.

**Check capture details.** In the darkroom, click **Photo Info** at the bottom left for shutter speed, aperture, ISO, metering, lens and other original settings. If the file has readable camera coordinates, turn on **Show camera AF point** to see a square. Hold the photo to see a point outside the crop. In **Card & Folder Import**, use I for information, F for overlays and Z to zoom. Eye and subject detections have separate markers. Check sharpness visually even if the square is in the right place.

**Results and originals.** A RAW+JPEG pair counts once. Recognition tries the JPEG first. The darkroom opens the primary file. Labels can be wrong. **Uncategorized** means no confident match. **Analysis Unavailable** means the preview could not be read or analyzed. Refresh at bottom left to retry and check for changed originals or companions. Known subjects remain when a drive disconnects. Removing an import also removes it from **Picks** and keeps the original and any projects. Photos with projects remain in **Not Imported**.

**Projects and copies.** Back up your originals separately. Entering the darkroom can create a portable project with a copy of an Apple-decoded input. Linked projects still need the original. Choose a specific version from **Recent Projects** or open its `.photoproj` with ⇧⌘O. Recents holds up to six projects. Clearing it leaves the files intact. **Open → Open Sample Photo** creates a temporary project for *After the Rain* and skips Recents.

## Reading icons and color

- **Active tools and edits.** The active tool on the right uses reversed black and white. A small dot marks a tool with edits. Basic and Pro share the same symbols. Look for plus/minus for exposure, the moon for shadows and the thermometer for temperature or warmth.
- **Image measurements.** The histogram, extracted colors and warmth analysis describe the image. Check the histogram label to identify the original, current preview or proposal. The gray temperature and saturation tracks show the adjustment amount.
- **Color choices.** Press ⌘4 and choose the green HSL swatch. The swatch identifies a channel and the neutral ring indicates selection. Selecting it neither adds green to the photo nor measures the proportion of green.

[Mac interface design rules](../planning/macos-studio-plan.md#mac-ui-rules)

## Try an exposure adjustment and a look

1. Press ⌘1. Click the exposure value, enter `0.45` and press Return. The histogram follows the preview. The two percentages indicate shadow and highlight clipping. Click the header to collapse the graph. Original diagnosis always describes the input.
2. Press ⌘3 and search for `Classic Chrome`. Thumbnails render from the saved revision. Click one to stage a look. The heart saves a favorite preset. The info button gives credit and offers AI adaptation.
3. Adjust the strength below the photo. Click the proposal name to review individual operations. Hold the photo for a quick look at the original, or click the eye to keep it visible. Split comparison matches framing, with the original on the left and the edit on the right. Double-click to switch between fit and 2× at the pointer. Drag to pan. Zoom is relative to fit and goes up to 6×. Composition guides stay out of exports.
4. Apply commits a single revision. Discard returns to the saved edit. Resolve a proposal before making manual adjustments, cropping or undoing. Press ⌘8 and click a revision for a read-only preview. Undo (⌘Z) and Redo (⇧⌘Z) each add a history record.
5. Press ⌘E. Resolve any remaining proposal before exporting. The export panel renders the saved revision separately in sRGB. Output can use sRGB or Display P3. Choose JPEG, PNG, 16-bit TIFF or WebP. JPEG quality defaults to 92. Custom long edges start at 16 pixels and never enlarge a smaller photo. Save to a new file to preserve the original.

## Use a tutorial or external look

- **Find a starting point.** Press ⌘3 to filter 48 built-in recipes across ten categories. Try **Rain on Glass** under **Street & Architecture**. Open its info panel for community and tutorial references. If the buildings behind the glass look too sharp, reduce texture after applying.
- **Learn a look.** Press ⌘L. Drop two aligned versions of one photo into **Before & After** or paste “Exposure +0.3, Highlights -25, lift shadows” into **Tutorial**. Choose **Preview on Mac** and read the estimated settings. Check strength and selected adjustments before clicking **Save Preset**. Find it under **My Presets**. The photo comparison estimates global effects only.
- **Refine the result.** Click **Fine-tune** beside an applied adjustment in Agent to open the corresponding control. Press ⌘4 for HSL and grading or ⌘5 for curve points. The saved preset captures the selected values and curves at the time of saving. Further manual edits stay with the photo project.
- **Import existing files.** In ⌘3, click **Preset** for XMP, ACV or PP3 and review skipped fields. Choose **LUT** for CUBE, 3DL, CSP or Hald CLUT PNG. Choose **Mask** for a grayscale PNG/TIFF aligned with the uncropped original. White applies all grading and black preserves the original. Invert to swap. LUTs and masks stay in the project. Extended formats upgrade its version.

[Supported formats, limits and CLI/MCP exercises](portable-looks.md)

## Controls

| Action | Shortcut or gesture |
| --- | --- |
| Basic, Pro, Presets | ⌘1, ⌘2, ⌘3 |
| Color, Curves, Crop, Scopes, History | ⌘4 through ⌘8, in order |
| Toggle the right panel / switch to or from Agent | ⌥⌘I / ⌘L |
| Reset zoom / zoom in / zoom out | ⌘0 / ⌘= / ⌘−. In the library, scroll with Command or Control |
| Toggle a pick / deletion mark | P / Delete or X in the library |
| Review all marked files | ⌘Delete in Marked for Deletion |
| Split comparison | Click the split button below the photo or use the Studio menu’s backslash shortcut |
| Fine adjustments and reset | With a slider focused, use arrows for one step or Shift and arrows for ten. Double-click its title or track to reset |
| Color wheels | Drag to adjust hue and amount together, or enter degrees and percentages below the wheel. Double-click to reset the selected zone |

The toolbar distinguishes RAW, embedded previews and raster extensions. RAW white balance uses Kelvin. Rasters use relative warmth. Reopen portable Apple-decoded projects on Mac to retain their recorded decoder. CLI decoding depends on Rust format support.

<a id="export-the-same-recipe"></a>

## Export the same recipe

For a saved project with a Rust-decodable original, this example matches PNG, Display P3 and a 2048 px long edge in the app.

```sh
lumasway inspect --project scene.photoproj --json
lumasway export --project scene.photoproj --out final.png --format png --color-space display-p3 --max-edge 2048 --json
```

Pass the following arguments to the MCP tool `export_image`. Omitting `colorSpace` selects `srgb`. Omitting `maxEdge` keeps the original output dimensions.

```json
{"project":"scene.photoproj","out":"final-mcp.png","format":"png","colorSpace":"display-p3","maxEdge":2048}
```
