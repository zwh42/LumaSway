# LumaSway for macOS darkroom redesign plan

2026-12-12 · T07 · [Interface rules](#mac-ui-rules) · [中文](macos-studio-plan.zh-CN.md) · [Project plan](project-plan.zh-CN.md#work) · [Verification record](macos-ui-verification.md)

## Goals and scope

Photographers returning from a trip often start in one of two places. When opening a single photo and making the first adjustment, they need to see the picture, identify the version on screen and know what to do next. When reviewing a shoot, they need a way back to an existing project without importing the original again.

This work builds on the T02–T05 control catalog, non-destructive storage, previews and exports. It retains macOS 15+, SwiftUI, AppKit and the Rust FFI. The T06 RAW test matrix and performance criteria still apply. A single JPEG can verify a workflow but cannot establish release readiness. Library indexing services, generative tools, cloud sync, new filters and new sign-in methods are outside this redesign.

## Research and decisions

| Reference | Evidence and observations | Decision for LumaSway |
| --- | --- | --- |
| Darkroom | Inspected the Chinese library sidebar, sorting, square and original-aspect thumbnails, and View menu in the installed 7.7.1 (77102) build. The menu separates Fit, Actual Size, tools, filmstrip, histogram and history. No private originals were opened. The [editor](https://darkroom.co/help/edit/edit-view), [shortcuts](https://darkroom.co/help/app/keyboard-shortcuts) and [history](https://darkroom.co/help/edit/history) guides describe holding to see the original, zoom and reversible edits. | Label the original, current edit and staged proposal. Group commands by task and let people hide panels temporarily. Keep the existing filmstrip in review. Label Fit explicitly and describe preview magnification relative to Fit so it cannot be mistaken for a source pixel ratio. |
| Polarr Pro Photo Editor | Opened the bundled 1466 × 2000 portrait in the installed 5.11.11 build. The neutral canvas has tools on both sides, collapsible color, light and texture controls on the right, and thumbnails along the bottom. Choosing the film category on the left revealed a filter grid. The [product guide](https://support.polarr.com/hc/en-us/articles/10464583915917-What-is-Polarr-Pro-Photo-Editor) identifies the Pro edition. | Group related controls and allow direct value entry. Give warmth and tint monochrome tracks and distinct symbols. Keep labels on a consistent surface. Render presets on the current photo with their actual parameters. Broad fields of color could bias visual judgments. |
| Luminar | The [Mac App Store listing for China](https://apps.apple.com/cn/app/id1584373150?mt=12), [desktop editing guide](https://support.skylum.com/editing-tools/start-editing-with-edit-view), [presets guide](https://support.skylum.com/presets/browsing-and-applying-presets) and [Mac shortcuts](https://support.skylum.com/something-useful/keyboard-shortcut-keys) cover favorite tools, revisiting edits, preset categories and favorites, hold-to-compare and toolbar export. | Make presets searchable and give them a separate favorites list. Mark tools that have adjustments. Let people preview a look, adjust its strength and confirm it. Retain LumaSway’s existing backslash shortcut for split comparison. |
| Nitro Photo | The [Mac App Store listing](https://apps.apple.com/cn/app/nitro-photo/id1591292532?platform=mac) and [developer manual](https://www.gentlemencoders.com/nitro/user-manual/index.html) cover large-image review, toggling the histogram, resetting sliders, entering values and comparing two photographs. The [release notes](https://support.gentlemencoders.com/2026/11/) describe changes to the bottom toolbar to recover vertical space. Findings for both Luminar and Nitro come from official materials. | Cap the histogram height and let people collapse it so basic adjustments stay in view. Distinguish before-and-after comparisons of one edit from comparing two photos during review. Professional catalog and brush systems remain out of scope. |
| Apple | [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [color](https://developer.apple.com/design/human-interface-guidelines/color) and [layout](https://developer.apple.com/design/human-interface-guidelines/layout). | Follow native window and menu conventions. Provide names, help and selection feedback for icons. Use tabular digits and aim for targets of at least 24 pt. Support light and dark appearances, Reduce Transparency and Reduce Motion. Include text in warnings. |

The references inform interaction and visual hierarchy only. No third-party app code, icons, sample photos or recipes will be imported. The sample remains the repository’s licensed *After the Rain*. The existing knowledge base and editing contract supply style names, attribution and parameters.

<a id="import-model"></a>

## What does import change?

2026-12-12 · Product documentation distinguishes three concerns. How does the app find the photo? Where is the original? Where do adjustments live?

| Product | Behavior | Decision for LumaSway |
| --- | --- | --- |
| Darkroom | Authorized photos and albums in [Apple Photos](https://darkroom.co/help/manage/icloud-library) are already visible. [External imports](https://darkroom.co/help/app/shortcuts-automation) add files to Apple Photos. The [Mac sidebar](https://darkroom.co/help/guide/interface-overview) groups photos by source, editing status and media type. Double-click or use Edit to open a photo. | Share a selection across the sidebar collection and the grid. Use files the user chose and existing projects as sources. |
| Lightroom Classic | The [catalog](https://helpx.adobe.com/lightroom-classic/desktop/technical-support/workflow-issues/catalog-issues/catalog-faq-lightroom.html) holds locations, ratings, keywords and adjustments. [Import from disk](https://helpx.adobe.com/in/lightroom-classic/desktop/import-photos/import-photos-video-catalog.html) supports adding in place, copying, moving or converting to DNG. | Separate indexing from copying. Reference files by default. Offer confirmed local copies in Card & Folder Import. |
| Apple Photos | [Photos copies originals by default or references external files](https://support.apple.com/en-euro/guide/photos/pht1ed9b966d/12.0/mac/27). Moving, renaming or disconnecting a referenced file can break the link. | Explain source availability before import. Show offline status and preserve files and projects on removal. |

**LumaSway library.** All Photos combines imports with known projects. Not Imported lists photos with only a project. Resume editing or choose Add to Library. Records for one source path share a tile. Import stores references and pairings. Review opens imported photos directly. Click a heart to add a photo to Picks for later editing. Removing a pick clears only that mark. The darkroom stores versioned recipes separately. Portable projects created with Apple decoding also keep an original copy. [Examples](../guides/mac-darkroom.md)

**Review decisions.** Large previews show the histogram, sharpness, focus details and camera settings by default. Group filtered imports separately for each directory. Show a recommendation and its reasons only when at least two frames in the group have measurements. Users can filter by exact rating. Picks and deletion marks are mutually exclusive. Deletion marks expire when the app quits. Finish Review lists originals and paired files for inspection. Permanent deletion requires a second confirmation and cannot be undone.

**On-device subjects.** LumaSway applies [Vision classification](https://developer.apple.com/documentation/vision/classifying-images-for-categorization-and-search) and [face detection](https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest) to thumbnails of imports. Only file identifiers and subjects are cached. No face coordinates or identities are retained. Subjects can overlap and leave review decisions and edits untouched. The Mac app and packaged CLI/MCP share the [analyzer](../../Apps/Mac/Sources/LumaSwayCore/State/LibrarySceneAnalyzer.swift). [Machine interfaces](batch-import-culling-design.md)

## Baseline walkthrough

The walkthrough used LumaSway 0.2.2 on macOS 26.7.3 arm64 in a 1920 × 974 window with the bundled 1120 × 1400 JPEG. The welcome screen devoted about 826 pt to a left column with four actions of different widths. The sample action spanned the photo. The editor displayed an idle chat panel about 410 pt wide on the left and a roughly 420 pt inspector on the right. A 64 pt histogram occupied a container about 434 pt high. Small icons were the only way to identify tools. The zoom readout showed 100% when the image fit the window, and users could not pan to the edges after zooming in.

Code review identified three further issues.

- Keyboard commands and the sidebar tracked tool selection independently, making Basic and Pro switching unreliable. The histogram for the current edit used original-image statistics. Analysis and renders could finish after a file switch.
- Unapplied proposals changed the draft while export read the committed revision. Closing the chat panel left no obvious way to resolve a proposal. Review mode still allowed menu commands to affect the project behind it.
- Presets used generic category swatches and hard-coded categories. Randomized project paths made reopening a project a manual folder search. Reopening Apple-decoded projects required a check of the platform decoder path. Invalid long-edge entries silently reverted to full-size export.

## Implementation sequence

| Priority | Work and components | Acceptance criteria |
| --- | --- | --- |
| P0.1 State and data | In `EditorViewModel` and `CanvasFrameStore`, publish each preview with statistics from the same request. Store original statistics separately. Invalidate stale frames, analysis and proposals on project changes. Preserve each proposal’s asset ID and base revision. | The histogram follows exposure changes while the original diagnosis stays fixed. Preview and discard leave history unchanged. Applying creates one revision. Manual edits and exports have explicit safeguards while a proposal is active. |
| P0.2 Window and commands | In `MainWorkspaceView`, the app menu and `InspectorSidebarView`, offer Review, Open and Import in the library toolbar. In the darkroom, center document details and keep undo, redo, panels and export on the right. Place Agent below History on the right rail. Make the inspector resizable and collapsible. Prioritize the photo in small windows and share tool selection across commands and panels. | All actions remain reachable at 880 × 580. Light controls are visible on first opening at 1220 × 770. Charts keep their height in wide windows. ⌘1, ⌘2 and ⌘3 reach Basic, Pro and Presets from every tool. Review commands cannot affect a hidden project. |
| P0.3 Controls | In `InspectorSidebarView` and `PrecisionSlider`, use stable neutral surfaces and a compact histogram with source and clipping readouts. Group light, white balance, color, effects and detail. Keep curves, three-way color wheels, geometry, history and analysis accessible. | Values and units are legible. Support keyboard adjustments, double-click reset and exact numeric entry. One drag produces one commit. Respect catalog steps and route RAW and raster white balance to their respective controls. |
| P1.1 Canvas | In `CanvasView`, provide Fit, zoom around a point, pan, pinch, a quick look at the original, split comparison and composition guides. Separate the image, controls and status. Keep Strength, Apply and Discard visible throughout a preview. | Zoom and pan expose no excess empty space. Both sides of a split share the same geometry. Zoom is relative to Fit. Guides and comparison leave the recipe unchanged. |
| P1.2 Looks | In `PresetsGalleryView`, use Rust’s existing `previewPlan` and small renders. Load on demand, limit concurrent work and invalidate thumbnails when the project or revision changes. Read categories from the catalog and provide search, favorites and source information. | Switching presets preserves the library selection. Thumbnails show the current photo. Users can recover from an empty search. Only preset IDs are saved locally for favorites. |
| P1.3 Library and recovery | In `WelcomeView` and `LibraryGrid`, show Picks and collections by import status, rating, subject, folder and photo type. Show progress and results. Record only successfully opened projects in Recents, excluding demos. | While classification runs, double-click or select and click Enter Darkroom. Space previews. Returning preserves the collection and selection. Reopening a matching project preserves history. Clearing Recents leaves files intact. Verify reopening through the Apple platform decoder. |
| P1.4 Output | In `ExportSheet`, preview the committed revision and show long-edge presets, a custom value, target dimensions, format, color space, progress and errors. Offer quality only for JPEG. | Block nonnumeric and out-of-range entries. Canceling preserves the recipe. Compare exports from the GUI and bundled CLI for the same project. |
| P2 Final review | Check access to culling, status feedback, both interface languages, appearance and compatibility with existing tools. Update the design guide, bilingual instructions and verification record. | Run the workflow on a sample and record any untested areas. Preserve access to cropping, EXIF, favorites, review, LUTs, the offline adviser and analysis. |

<a id="mac-ui-rules"></a>

## Mac interface design rules

[Global design guidance](../../DESIGN.md#mac-color) · [中文](macos-studio-plan.zh-CN.md#mac-ui-rules) · [Installed build checks](macos-ui-verification.md#mac-monochrome)

These rules cover the Mac start screen, darkroom, review, AI panel, settings and export. **Decide what the color communicates.** Use black, white and gray for interface state. Preserve color when it is the subject of inspection or editing. macOS controls its own menu highlights, permission prompts and file panels.

### Color and state

| Context | Rule | Example check |
| --- | --- | --- |
| Text, icons and backgrounds | Use black in light appearance and white in dark appearance. Vary lightness for secondary, disabled and hover states. Keep inspector and sheet surfaces opaque and neutral. | Switch appearance and check titles, values, backgrounds, symbols and buttons for unwanted color. |
| Selection, edits and warnings | Invert the active tool and Basic or Pro selection. Mark edits with a dot and a reset icon. Use outlines for focus and pair warning symbols with explanations. | Switch from Pro to Basic. The exposure value stays legible and the current mode is distinguishable from the edit marker. |
| Photos and measurements | Preserve color in photographs, RGB histograms, extracted palettes and warmth analysis. Identify the original, current preview or proposal being measured. | Changing exposure updates the preview histogram. Original diagnosis stays tied to the source. |
| Color controls and labels | Keep HSL swatches, curve channels, color wheels and assigned photo labels in color. Use a separate neutral outline, shape or checkmark for selection. | Select green in HSL. The swatch stays green inside a black or white ring. Its label and background stay neutral. |
| Tracks and glows | Current temperature and saturation tracks are neutral. A fixed gradient or a glow that follows a selected hue conveys no measurement. | Switching HSL channels leaves the surrounding controls neutral and creates no revision. |

**When could a track or an area around a swatch use color?** A future visualization may show a reproducible property of the image or an actual edit result. Document the source, sampling area and update trigger. For example, a measured hue distribution could appear alongside a track. Recompute it when the photo or recipe changes. Hide stale or unavailable data or fall back to gray while waiting. Selection must remain legible with the visualization hidden. This example describes a future option. Current tracks do not display this data.

### Icons, typography and layout

- **Reuse symbols by function.** Prefer simple monochrome SF Symbols in menus, toolbars, group headings, parameter rows and primary actions. Choose the symbol by control ID across languages and modes. Use `plusminus.circle` for exposure and `moon` for shadows. RAW temperature and raster warmth share `thermometer.medium` while keeping their respective Kelvin and relative scales.
- **Align icons and labels.** Use 16 pt symbols in the tool rail and 12–14 pt symbols in a 17 pt column for parameters and groups. Use system serif headings, native sans serif labels and tabular digits. Provide localized names and help for icon-only actions. Hide decorative symbols from assistive technologies when text already names the action.
- **Protect canvas space.** Use 4, 8, 12 and 16 pt spacing within panels. Limit repeated borders and shadows. Keep the expanded histogram plot at 76 pt. Agent and the editing tools share the right inspector. Keep the collection filmstrip on the left. Switching panels preserves the project, recipe and canvas state.

### Development and review

[StudioStyle.swift](../../Apps/Mac/Sources/LumaSwayCore/Views/StudioStyle.swift) owns the adaptive palette and parameter symbols. The `primary` role in `DESIGN.md` maps to `StudioStyle.tint`. Use `onTint` for the reversed foreground and `panel` for the opaque surface. When adding numeric controls, check `AdjustmentIcon` and [StudioStyleTests.swift](../../Apps/Mac/Tests/LumaSwayCoreTests/StudioStyleTests.swift). Run `swift test --package-path Apps/Mac --filter 'monochromeSelection|studioSymbols'` from the repository root, then follow the [native UI checks](macos-ui-verification.md#mac-style-checks).

## Verification and rollback

1. Run the Mac Swift tests, then check the Rust workspace, provider catalog and repository. Cover zoom bounds, slider steps, proposals, current-frame statistics, recent projects, export dimensions and source protection. Use repository samples or isolated temporary files.
2. With the sample, go from the library to the darkroom, then through light adjustment, preset selection, comparison, Apply, Undo, Redo and Export. Inspect the toolbar, inspector, thumbnails and selection feedback in English and Chinese, in wide and narrow windows. In an isolated library, import sample photos, add and remove picks, then verify counts after a restart and the scope of the darkroom filmstrip. Leave memory cards and the user’s photo library untouched.
3. Run the bundled CLI’s `inspect` and `export` on the same `.photoproj`. Compare source SHA-256, revision and output pixels. Panels, hover, zoom, composition guides, Picks, preset favorites and Recents are GUI-only features. Shared operations continue to use the existing Rust contract and MCP tools.
4. Run `./scripts/build_macos_app.sh`. After a successful build, quit the old app normally, replace the complete bundle at `/Applications/LumaSway.app`, verify the signature with strict and deep checks, launch the app and check its bundled CLI. Keep the existing app if the build fails. Record the evidence in the verification log. Leave any outstanding on-device VoiceOver, performance matrix and multi-vendor RAW checks explicitly pending.
