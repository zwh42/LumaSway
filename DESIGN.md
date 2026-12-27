---
version: alpha
name: LumaSway · 弄影
description: A photo-first native darkroom and review workspace for macOS and iPhone.
colors:
  primary: "rgb(0% 0% 0%)"
  onTint: "rgb(100% 100% 100%)"
  panel: "rgb(95.5% 95.5% 95.5%)"
typography:
  heading:
    fontFamily: ui-serif
    fontWeight: 500
omitted:
  - section: spacing
    reason: Layout metrics belong to the native platform and the individual workspace.
  - section: rounded
    reason: Shape comes from shared native controls and the content they enclose.
  - section: motion
    reason: Transitions are defined by native controls and individual interactions.
---

## Overview

Keep the photograph at the center of review and editing. Give quick adjustments and detailed controls access to the same canvas and saved recipe.

Design for photography enthusiasts who want more control than a casual photo app offers and benefit from a short path from a shoot to finished photos. Use travel, landscape, street, architecture, and still life as reference scenarios. Keep face and eye filters available on demand. Portrait retouching and professional catalog management are outside product scope. [Product scope](docs/planning/project-plan.zh-CN.md#scope)

<a id="mac-color"></a>

## Colors

On Mac, keep the photograph visually separate from the interface. Use the following distinction across the library, editor, review, settings and export.

- **Controls and feedback.** Use black and white for text and functional icons by default. Use neutral grays for secondary labels, panel backgrounds, tracks, hover, keyboard focus, selection and disabled states. Show the active tool by reversing foreground and background. Use a separate dot for edits and an icon with explanatory text for a warning.
- **Mac photo review marks.** On the photo, use gold for filled stars and red for the picked heart and trash icon. Fill the outlined bin and add a clock badge when deletion is pending. Keep the symbols compact within their full click targets. Give picks and deletion marks brief motion on activation and respect Reduce Motion.
- **Image evidence.** Give color to the photograph and to measurements such as its histogram, extracted palette and warmth reading. Identify the image or processing stage each measurement describes. Invalidate a measurement when its source changes. While it is unavailable, use a neutral placeholder or omit it.
- **Color choices.** Keep actual channel swatches, the color wheel and assigned photo labels in color. Indicate the selected swatch with a neutral ring. Choosing a green channel leaves the label, focus ring and surrounding panel monochrome.

A colored region on a future slider or near an HSL swatch must convey a reproducible property of the relevant image or edit. Keep the selection indicator independently legible in grayscale. A fixed decorative gradient or a glow that follows the selected hue does not qualify. Keep today's temperature and saturation tracks neutral.

## Themes

Support Follow System, Light and Dark. Use the light values in the front matter for the default export. Resolve the active pair together in the Mac app. Leave system-owned menus, permission prompts and file dialogs under macOS appearance control.

| Mac role | Light | Dark |
| --- | --- | --- |
| `primary` · selected fill and primary action | Black | White |
| `onTint` · text and icons on that fill | White | Black |
| `panel` · opaque inspector and sheet surface | sRGB 95.5% on each channel | sRGB 15.5% on each channel |

## Typography

Use the shared system serif for studio headings, native sans serif for tools and tabular digits for changing values and frame positions. Keep units next to values. Shorten secondary explanations before truncating a parameter name or its unit.

Pair actions, tool groups and adjustments with simple monochrome SF Symbols. Align symbols in a fixed column. Keep the same symbol for a given control across menus, panels, Basic, Pro and both languages. Give icon-only actions an accessible name and help text in the current language. Hide decorative duplicates when an adjacent label already names the action.

## Layout

- **macOS library.** Open in All Photos. Distinguish imports from project-only photos. Place matching subjects with counts above file types and folders in the left sidebar. Show progress by phase and photo count. Let people browse while classification runs. A click selects a thumbnail, Space previews it, and a double-click opens the editor. Provide a prominent Enter Darkroom button with a sliders symbol and text. Preserve the collection and selection on return.
- **macOS darkroom.** Fit the photo in the center. Keep a vertical filmstrip on the left when browsing a collection and a resizable inspector on the right. Give Agent its own button below History on the right rail. Its conversation replaces the active inspector content until the user returns to an editing tool. Use task titles in the main window and show the product name in About. Reserve the canvas footer for viewing controls and keep proposal strength, Apply and Discard together below the photo. [Mac workflow](docs/guides/mac-darkroom.md) · [Mac layout and icon rules](docs/planning/macos-studio-plan.md#mac-ui-rules) · [中文规范](docs/planning/macos-studio-plan.zh-CN.md#mac-ui-rules)
- **macOS review.** Keep the current filter and search, including photos with a project only. Put the filename, position and controls above the image. Show camera focus and subject marks when available, with a preview histogram, detail measurements and camera settings alongside. Mark the recommended frame with a crown, explain the comparison and show its group below. Scale the top row of controls with the photo, centering five stars between the trash button and the heart. Use one checkbox for camera focus and a lower-left RGB preview histogram across the grid and large previews. Confirm disk actions with an explicit file list and default to keeping originals. Card & Folder Import has its own Keep, Skip and Pending controls for choosing an import scope. [Culling design](docs/planning/batch-import-culling-design.md#capture-one-culling)
- **iPhone editor.** Keep the full photo above a stable bottom area for Looks, Tools, and Chat. Preserve canvas position when switching modes. Let taller sheets and the keyboard borrow space while keeping the active action reachable.

## Elevation & Depth

Use opaque, neutral panels on Mac so the desktop wallpaper cannot tint the inspector. Use the shared glass controls where the platform supports them, with the corresponding native button or material fallback on macOS. On iPhone, use the displayed renderer frame directly in the canvas and derive the blurred backdrop behind the controls from that same frame.

## Components

- **Actions.** Use the prominent button style for the current primary action and the standard glass or bordered variants for neighboring controls. Use concise labels and accessible names for icon-only actions.
- **Preview and comparison.** Explicitly identify RAW, an embedded preview, and raster input. Label the original, current edit, and staged proposal as distinct views. Associate the histogram with the frame or processing stage it describes. Keep the expanded plot at a fixed height and show clipping percentages outside it. Render preset thumbnails from the saved revision. Use one shared transform for both sides of a comparison.
- **Review states.** Distinguish the active photo, the user's review mark, and the files affected by confirmation. Show clear counts at handoff. In group comparison, make the fixed reference and active candidate visually distinct. Use a square for camera focus, a circle for the eye and a dashed box for the subject. Keep technical findings advisory.
- **Editing controls.** Keep quick adjustments directly accessible and reveal precise controls in the matching inspector or tool panel. Show the current value and unit during adjustment. Keep labels on neutral backgrounds. On Mac, use neutral tracks, an outlined thumb and an explicit reset icon for edited values. Offer a keyboard alternative for wheels and sliders. Present AI changes as a preview with a deliberate apply action.

## Studio identity and interaction

The launcher is a [blue-hour slide](assets/brand/slide/README.md). Keep the ivory sun partly behind two overlapping blue ridges, with a thin graphite mount on both sides. The matte coral index belongs above the window and stays out of the editing controls. Keep the grooves quiet. The [icon exporter](scripts/render_app_icon.swift) draws the 16 and 32 px versions separately and leaves the iPhone squares unmasked. Check that the sun, the two ridges and the gap below the index survive small sizes and system tinting.

The [starter prints](scripts/render_studio_sample.sh) are two local CLI previews of the same [sample](docs/planning/ios-prototype/README.md). The movable seam introduces comparison without asking for library access.

On Mac, keep filenames and existing ratings visible under the full frame. Reveal the seven marking controls on the active or hovered photo, for VoiceOver or by preference. Preserve the five centered stars whenever marking is available. Use compact neutral controls and reveal slider ticks on focus or hover.

Catalog tiles use the saved revision as their common base. Number built-in looks before filtering. Keep gallery favorites local to the device and separate from photo picks. Use a check for the current look and a heart for a favorite. In a comparison the left pin is a temporary preview. Show A and B on the same projection and invalidate A after a geometry or project change. Restore a pinned look as a preview only while its asset, base recipe and geometry still match. Identify each look by code and strength independently of thumbnail color. Other pins are visual references.

In split view the histogram describes the right image in sRGB before proofing. Its near-black and near-white readings always use Y. Keep grid diagnostics, the large preview histogram and focus marks independent. Reserve the bracket label for a camera tag. A brightness variation alone cannot identify a best frame.

On both Apple platforms, show the saved version beside an outstanding draft at export, with separate framing, dimensions and actions. A saved-only export keeps the draft intact. Never substitute a comparison pin or a scrub frame. Show which revision will be written, and verify it before and after rendering into a private file. Link detail views only when the framing matches. On Mac, click a detail or press Z to zoom, then drag to inspect it. On iPhone, guard a pending draft on exit and mode changes. In landscape place the photograph and controls side by side. Respect Increase Contrast and Reduce Transparency with solid control surfaces and a clear selection outline.

The [watchlist and feedback study](docs/research/studio/README.md) records the evidence and its limits.
