# Editing photos on Mac

[中文](mac-darkroom.zh-CN.md) · [Research and design](../planning/macos-studio-plan.md) · [Verification](../planning/macos-ui-verification.md) · [Sampling, repair and batch export](studio-probes.md)

## From the library to the darkroom

**All Photos** shows imports, projects managed on this Mac and recently opened external projects. LumaSway does not scan Apple Photos. Records with the same original path share a tile. Identical filenames in different folders remain separate.

| Goal | Action | What LumaSway keeps |
| --- | --- | --- |
| Add a shoot to the library | Choose **Import Photos…** or drop photos or folders into the library | Paths, pairings, capture details, import batch and an optional Vision subject cache. Originals stay in place. Keep the source connected. |
| Pick photos to edit | Click the heart on a photo or press P in the library | **Picks** is a virtual folder in the sidebar. It stores paths on this Mac and survives a restart. |
| Edit one photo right away | Choose **Open Photo** (⌘O) | Resume a known project or save adjustments in a new `.photoproj`. Project-only photos appear in **Not Imported**. The first pick, rating or deletion mark adds the photo’s location to the library and keeps the project intact. You can also choose **Add to Library** to save the location. |
| Work after ejecting a card | Choose **Card & Folder Import** from **Open** or **File**. Open the folder, press P to keep photos and choose the local copy option in **Review Import…** | The library references successful local copies. **Keep** sets the import scope. Use hearts after import to pick photos for editing. Check the results before ejecting the card. |

**Pick photos from a shoot.** Direct imports open **Imported Photos** (⇧⌘L). After several imports, choose **Last Import** for the latest batch. You can also click **Start Review** in the import result. When enabled, classification also covers existing imports.

**Review RAW photos.** The grid can show the camera JPEG first for CR3, NEF, ORF and RAF files. Ambiguous size, framing or orientation sends the photo to the system reader. The camera’s tone curve may differ from the darkroom rendering. Zoom in to judge focus and check the source label in the darkroom before delivery.

**Model-free review and file copies.** Vision subjects and eye detail are off by default for library and pre-import review. Opt in for the current session only. In Card & Folder Import, show the source sidebar, enable Check copies on next scan, then select a folder or rescan. Open File copies to locate matches. Only equal-size candidates need additional full reads. SHA-256 comparisons keep RAW and companion JPEG separate and leave groups, ratings and originals intact.

1. With Vision enabled, **Subjects** shows matching collections for landscapes, street, architecture, people, animals, plants, food and still life. Apple Vision analyzes thumbnails on this Mac without an account, network or external model. A street photo can also appear in Architecture. Both views share one edit history, so the counts can overlap.
2. Filter by subject, photo type, folder or rating, or open **Not Imported** or **Marked for Deletion**. Choose **Review** (⇧⌘I) to browse the current results with ← / →. For a matching project in **Recent Projects**, right-click and choose **Review in Library**. In Review or a large preview, press Esc to return to the same filtered grid and show the sidebar.
3. Click a thumbnail to select it and press Space to preview it. Click the heart at the top right or press P to add a photo to **Picks**. Repeat to remove the pick. The original, import record and editing project stay intact.
4. In any collection, double-click an available photo or select it and click **Enter Darkroom**. Enter from **Picks** to limit the left filmstrip to the picks in the current view. The back arrow preserves the collection, search and selection.
5. Click the robot below History on the right or press ⌘L to open **Agent**. Press again to return to adjustments.

The current tile, hover and VoiceOver expose pick, rating and reject controls. Saved marks stay beside the filename. To keep the entire row visible, enable **Always Show Rating Controls** in the sort menu.

[Empty library and sample](assets/studio/welcome-en-US.jpg) · [Batch marking](assets/studio/batch-en-US.jpg) · [A/B comparison](assets/studio/presets-en-US.png)

<a id="review"></a>

## Review the grid and large previews

<a id="selection"></a>

**Mark several photos at once.** Choose **RAW** under **Photo Types**. Click photo 2, Shift-click photo 6, then ⌘-click photo 4. The bottom bar shows four selected photos, numbers 2, 3, 5 and 6. Press 4 to give them all four stars. Press ⌘D to deselect them. The ratings remain.

Checkmarks show the scope of the current selection. A red heart adds a photo to **Picks**. Use ⌘A or Ctrl+A to select the entire filtered result, including photos offscreen. Use a shortcut, the **Review** menu or the heart, bin or stars on any selected photo to apply a change to the selection. A mark on a photo outside the selection affects only that photo. Opening the large preview returns to single-photo review.

- Press P to pick all eligible photos in the selection. If they are all picked, P removes the picks. X and Delete follow the same rule for deletion marks. U clears both flags and leaves ratings intact. Press 0 to clear ratings.
- For one photo at a time, use **Review → Mark and Advance**. For example, ⇧4 assigns four stars and advances. ⇧P picks the photo and advances, keeping an existing pick. Multi-photo changes do not advance automatically.

**Undo a batch mark.** Check the count before clicking a star, heart or trash icon. In the library, ⌘Z or **Edit → Undo Batch Mark** restores the previous marks on each photo for the last batch. While typing, undo acts on the text. A mixed set gets its individual ratings back. Only one batch is kept. A later change to the marks can invalidate this action. Files and project references are kept.

**Compare focus and exposure at a glance.** Check **Focus & RGB Histogram** in the grid. In a large preview, **Overlay RGB Histogram** has its own switch. Press F to toggle focus marks independently. Each readable preview shows a histogram at the lower left. The red, green and blue channels run from dark on the left to bright on the right. A square marks the recorded camera focus point. If no coordinates are available, the histogram still appears.

For example, choose **RAW** under **Photo Types**, turn on the checkbox and compare where the camera focused in several shots of the same subject. Click the fourth star, then press Space for a closer look. Press P to add the shot to **Picks**.

- **Check focus.** Space analyzes the current frame. Review compares the group. The large view shows the preview histogram, near-black and near-white percentages, local sharpness, motion blur risk and camera settings by default. A square marks the recorded camera focus point, a circle marks a detected eye and a dashed box outlines the subject. The inspector indicates missing AF data. Press I to toggle information, F to toggle overlays and Z to zoom in. Exposure in a camera preview can differ from a RAW render in the darkroom.
- **Compare similar shots.** LumaSway groups available shots within each folder in the current filter. For similar shots and bursts with measurements on at least two frames, click **View Recommendation** to see the suggested frame marked with a crown. The explanation draws on focus-area sharpness, overall detail, exposure and warnings. Suggestions leave your picks and ratings unchanged. Luma variation means the frames differ in brightness. An exposure bracket label requires a camera tag. Neither type gets a winner. Compare highlights and shadows yourself.
- **Filter by rating.** Click one of the five stars between the trash button and the heart or press 1–5 to rate the photo. Clicking the fourth star turns the first four stars gold. Click the current star again to clear a single rating, or press 0 to clear ratings across the selection. Choosing four stars in the sidebar shows only four-star photos. Ratings and hearts work independently.

**Inspect details.** Hold Command or Control and scroll over the grid or photo. Scroll up or right to zoom in, down or left to zoom out. You can also press ⌘+ (or ⌘=) and ⌘−. The grid changes by one column at a time, down to a single column. Press Space for a large preview, zoom up to 6× the fitted size and drag to pan. Press ⌘0 to reset the grid or fit the preview. This Mac remembers the grid size.

**Mark photos.** In the grid and large preview, the controls have a light translucent background and grow as you zoom in. Click the heart at the top right or press P to pick a photo. The heart turns solid red. Click the red trash icon at the top left or press Delete or X to mark a photo for deletion. The bin fills in and a clock badge shows that deletion awaits confirmation. Click again to undo either mark. Each mark replaces the other. Deletion marks leave files intact and last until the app quits. In the search field, Delete edits text.

**Marked for Deletion** stays in the sidebar and shows 0 when empty. Open it and press Space to preview a photo or double-click it to edit. Click **Delete All (N)…** at the bottom right or press ⌘Delete to review every marked photo, including those hidden by search. **Finish Review** opens the same list. A RAW+JPEG pair counts as one photo and includes both files. **Continue Review** preserves the marks. **Keep Originals** clears the marks. **Move to Trash** moves the listed files. **Permanent deletion requires a second confirmation, bypasses the Trash and cannot be undone.**

You cannot mark an offline original for deletion or mark it from a portable project copy. For a project-only photo, the first pick or rating on a portable copy stays with that copy, even if another card uses the same filename. If a file changes before marking or confirmation, refresh the library and check it again. Deleting a linked original can prevent its project from opening.

**Check capture details.** In the darkroom, click **Photo Info** at the bottom left for shutter speed, aperture, ISO, metering, lens and other original settings. If the file has readable camera coordinates, turn on **Show camera AF point** to see a square. Hold the photo to see a point outside the crop. In **Card & Folder Import**, open **Preselection Options** to toggle **Focus & RGB Histogram** for the group grid, single preview and comparison. Press I for information, F to temporarily toggle focus marks and Z to zoom. Esc shows the group grid and the source sidebar. Eye and subject detections have separate markers. Check sharpness visually even if the square is in the right place.

**Results and originals.** A RAW+JPEG pair counts once. Recognition tries the JPEG first. The darkroom opens the primary file. Labels can be wrong. **Uncategorized** means no confident match. **Analysis Unavailable** means the preview could not be read or analyzed. Refresh at bottom left to retry and check for changed originals or companions. Known subjects remain when a drive disconnects. Removing an import also removes it from **Picks** and keeps the original and any projects. Photos with projects remain in **Not Imported**.

**Projects and copies.** Back up your originals separately. Entering the darkroom can create a portable project with a copy of an Apple-decoded input. Linked projects still need the original. Choose a specific version from **Recent Projects** or open its `.photoproj` with ⇧⌘O. Recents holds up to six projects. Clearing it leaves the files intact. **Open → Open Sample Photo** creates a temporary project for *After the Rain* and skips Recents.

## Reading icons and color

- **Active tools and edits.** The active tool on the right uses reversed black and white. A small dot marks a tool with edits. Basic and Pro share the same symbols. Look for plus/minus for exposure, the moon for shadows and the thermometer for temperature or warmth.
- **Image measurements.** The histogram, extracted colors and warmth analysis describe the image. Check the histogram label to identify the original, current preview or proposal. The gray temperature and saturation tracks show the adjustment amount.
- **Color choices.** Press ⌘4 and choose the green HSL swatch. The swatch identifies a channel and the neutral ring indicates selection. Selecting it neither adds green to the photo nor measures the proportion of green.

[Mac interface design rules](../planning/macos-studio-plan.md#mac-ui-rules)

## Try an exposure adjustment and a look

1. Press ⌘1, click exposure, type `0.45` and press Return. Option-drag a slider to move at one tenth of the usual rate from its current value. Click RGB + Y to isolate a channel, then hover to read a bin and its share of all samples. Near black and near white measure preview luma Y below 2% and above 97% even when viewing one color channel. Split view measures the edited side in sRGB before proofing. Original diagnosis still describes the input.
2. Press ⌘3 and choose grid or list. Combine codes, bilingual names, categories and credits in a search. Try `A01`. Click a thumbnail to preview, the heart to save it or **…** for details. Each thumbnail uses the saved revision. When ready, click the pin or move focus out of the search field and press A. Select `L03` for B. Compare the codes and strengths at the top of the image. **Apply B** saves the right side. **Use A** restores a pinned look with its strength and selected edits as a preview if the base revision still matches. Click **Apply** to save it. Pins from other tools are visual references. Click the pin again to release A. It also clears when you switch photos, leave the editor or change geometry.
3. Adjust the strength below the photo. Click the proposal name to review individual operations. Hold the photo for a quick look at the original, or click the eye to keep it visible. With no pin, split comparison shows original tones with the same framing on the left and the edit on the right. Double-click to switch between fit and 2× at the pointer. Drag to pan. Zoom is relative to fit and goes up to 6×. Composition guides stay out of exports.
4. Apply commits a single revision. Discard returns to the saved edit. Resolve a proposal before making manual adjustments, cropping or undoing. Press ⌘8 and click a revision for a read-only preview. Undo (⌘Z) and Redo (⇧⌘Z) each add a history record.
5. Press ⌘E. With a preview open, the saved revision appears on the left and the preview on the right. Check the dimensions below each one. A pinned A in the editor never replaces the saved revision here.
6. Click a detail or press Z for 3× magnification of the previews. Drag one photo to move both together. If the framing differs, pan each separately. Click again or press Z to fit both.
7. **Use Saved Revision** keeps the preview available for further edits. **Change Version** returns to the two photos without resetting file options. **Apply Preview and Continue** creates a revision. Cancelling the save panel afterwards leaves that revision in history.
8. Check the dimensions and revision, then select a destination. Previews use sRGB. Output can use sRGB or Display P3. JPEG quality defaults to 92. Custom long edges start at 16 pixels and never enlarge a smaller photo. Click **Show in Finder** after export to locate the file. If another session commits a change during export, the previous file stays intact. Reopen the project to review the new revision.

[Choose a version](assets/studio/export-en-US.jpg) · [Compare detail](assets/studio/detail-en-US.jpg) · [Export the saved revision](assets/studio/saved-en-US.jpg)

## Use a tutorial or external look

- **Find a starting point.** Press ⌘3 to filter 100 built-in recipes across fourteen categories. Try **Rain on Glass** under **Street & Architecture**. Open its info panel for community and tutorial references. If the buildings behind the glass look too sharp, reduce texture after applying.
- **Learn a look.** Press ⌘L. Drop two aligned versions of one photo into **Before & After** or paste “Exposure +0.3, Highlights -25, lift shadows” into **Tutorial**. Choose **Preview on Mac** and read the estimated settings. Check strength and selected adjustments before clicking **Save Preset**. Find it under **My Presets**. The photo comparison estimates global effects only.
- **Use a vision model.** Press ⌘L and choose **Match Reference** for one finished photo or **Before & After** for two versions in order. Choose **Vision model**, optionally add “Only adjust highlights and shadows,” and check the endpoint. **Send 2 previews** or **Send 3 previews** includes the current applied edit first. Review adjustments and reasons before applying. [Data sent and examples](ai-providers-and-subscriptions.md#vision-reference)
- **Refine the result.** Click **Fine-tune** beside an applied adjustment in Agent to open the corresponding control. Press ⌘4 for HSL and grading or ⌘5 for curve points. The saved preset captures the selected values and curves at the time of saving. Further manual edits stay with the photo project.
- **Import existing files.** In ⌘3, click **Preset** for XMP, ACV or PP3 and review skipped fields. Choose **LUT** for CUBE, 3DL, CSP or Hald CLUT PNG. Choose **Mask** for a grayscale PNG/TIFF aligned with the uncropped original. White applies all grading and black preserves the original. Invert to swap. LUTs and masks stay in the project. Extended formats upgrade its version.

[Supported formats, limits and CLI/MCP exercises](portable-looks.md)

## Adjust curves against the original

Press ⌘5 to open Curves. The gray histogram behind the RGB master curve shows the original photo’s luma. Choose red, green, or blue to see that channel’s distribution. Input values run from black to white. Taller peaks indicate more pixels in that range. Each channel scales to its own highest peak.

For example, if the gray histogram peaks near 25%, add a point in Shadows and drag it upward to inspect shadow detail. The source histogram stays fixed. Expand the histogram at the top of the sidebar to check the edited preview.

## Controls

The **Review** menu follows the library or the import workspace. The **Studio** menu lists editing shortcuts. After typing in a search field, a numeric field or the Agent prompt, click the photo to use single-key commands again.

### Library and review

| Action | Shortcut or gesture |
| --- | --- |
| Select a range / add or remove one photo | Shift-click or Shift with arrow keys / ⌘-click |
| Select all results / deselect / invert selection | ⌘A or Ctrl+A / ⌘D or ⇧⌘A / ⌘I |
| Select only the active photo / remove it from the selection / select picks | ⇧⌘D / `/` / ⌥⌘A |
| Move / first / last | Arrow keys / Home / End. Hold Shift to extend the selection in the grid |
| Search photos or folders / toggle sidebar / show in Finder | ⌘F / ⌃⌘S / ⌘R |
| Open large preview / restore grid and sidebar / toggle preview | E / G or Esc / Space |
| Zoom / detail zoom / toggle focus or info | `=` or `-` / Z / F or I in large preview |
| Pick / mark for deletion / clear both flags | P / X or Delete / U |
| Rate / clear rating / decrease or increase by one star | 1–5 / 0 / `[` or `]` |
| Mark and advance with one photo selected | Hold Shift and press P, X, U or 0–5 |
| Review all marked files | ⌘Delete in **Marked for Deletion** includes every mark |
| Edit the active photo in the darkroom | D or Return |

### Card & Folder Import

Press G to open **Groups**. Shift-click or press ⇧← or ⇧→ to select a range. ⌘-click to add or remove one photo. ⌘A or Ctrl+A selects the filtered photos in expanded groups only. ⌘D or ⇧⌘A deselects all. ⌘I inverts the selection. See **Review → Shortcuts and Selection Gestures…**.

| Action | Shortcut |
| --- | --- |
| Keep / skip / return to pending | P or ↑ / X or ↓ / U for import decisions only |
| Toggle kept photos only / rate or clear / color labels | ⇧P / 1–5 or 0 / 6–9 |
| Previous or next photo / previous or next group | ← or → / `[` or `]` |
| Loupe / groups / compare / toggle loupe and groups | E / G / C / Space |
| Toggle source sidebar / return to groups with sidebar | S / Esc |
| Loupe filmstrip / info / focus overlay / focus zoom | T / I / F / Z |

### Darkroom

| Action | Shortcut or gesture |
| --- | --- |
| Basic, Pro, Presets | ⌘1, ⌘2, ⌘3 |
| Color, Curves, Crop, Scopes, History | ⌘4 through ⌘8, in order |
| Toggle the right panel / switch to or from Agent | ⌥⌘I / ⌘L |
| Reset zoom / zoom in / zoom out | ⌘0 / ⌘= / ⌘−. In the library, scroll with Command or Control |
| Return to library / toggle fit and 2× / split comparison | G / Z / backslash `\` |
| Pin or unpin the left preview | A when no text field is focused |
| Photo info / crop / rotate left or right | ⌘I / R / ⌘[ or ⌘] |
| Undo / redo / reset all adjustments | ⌘Z / ⇧⌘Z / ⇧⌘R |
| Open export panel | ⌘E or ⇧⌘E |
| Fine adjustments and reset | With a slider focused, use arrows for one step or Shift and arrows for ten. Double-click its title or track to reset |
| Color wheels | Drag to adjust hue and amount together, or enter degrees and percentages below the wheel. Double-click to reset the selected zone |

The toolbar distinguishes RAW, embedded previews and raster extensions. RAW white balance uses Kelvin. Rasters use relative warmth. Reopen portable Apple-decoded projects on Mac to retain their recorded decoder. The direct Mac distribution ships `lumasway-decode` beside the CLI for system-supported RAW and HEIC in the CLI and MCP. Copying just the CLI limits format support to Rust decoders. [Search by reference, review composition and grade a series](series-review.md)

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

## Local masks, cropping and frames

Press ⌘2 and expand Masks & Local Adjustments. Choose Linear, Radial or Rectangle to use an empty layer. The ellipsis menu also offers luminance, hue and four starting shapes. Position them manually and adjust exposure, warmth or saturation. Disabled layers still occupy one of the three slots. Enlarge the preview to see the selection in white over the uncropped original. Drag a geometric mask to move its center. Each release records one change.

- For landscapes, start with bright sky. Move the gradient in A and narrow the luminance range in B to protect the mountains.
- For a facade, adjust the rectangle’s half-width, vertical scale and direction. Rotation uses normalized image coordinates.
- For airshows and sports, start with a wide or tall ellipse and rotate it along the motion. Duplicate and invert to work on the background. The copy includes adjustments. Reset adjustments only keeps the shape.
- Invert A or B separately, or use Invert selection for the combined result. Quick intersections appear only when B is unused. Subject detection and brush editing remain in the overall mask tool under ⌘3.

Press ⌘6 for Crop. Enter a custom width and height (1:20 through 20:1) or choose print and cinema ratios under More. A frame fits the cropped photo inside the original long edge. The first selection starts at 5% inset, adjustable from 0 to 30%. Off preserves settings. Reset clears them. See the [recipe example](studio-tools.md).
