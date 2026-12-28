<h1 align="center">LumaSway · 弄影</h1>

<p align="center">
  <strong>Refine the light. Keep the moment.</strong><br>
  LumaSway is an open-source RAW and JPEG editor for Mac. AI suggests edits only. No AI image generation.<br>
  Cull offline and give the whole shoot a consistent look. Edits stay in a separate project, leaving the original untouched.
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases/latest"><strong>Download for Mac</strong></a> · <a href="#try">Try a sample edit</a> · <a href="docs/guides/mac-darkroom.md">Darkroom guide</a> · <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/zwh42/LumaSway/releases"><img src="https://img.shields.io/github/v/release/zwh42/LumaSway?include_prereleases&style=flat-square&color=F59E0B&label=Release" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-15%2B%20Apple%20Silicon-111114?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+ Apple Silicon" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-Apache--2.0-2563EB?style=flat-square" alt="Apache-2.0 License" /></a>
</p>

![LumaSway comparing pinned A01 and L03 Platinum Print on the same composition](docs/guides/assets/studio/presets-en-US.png)

[Match the camera JPEG, use four built-in FilmSim looks and align camera clocks](docs/guides/portable-looks.md)

[Photo skills and preset imports](docs/guides/portable-looks.md) · Choose a task in Agent and review its steps before adding it to your draft. Mac and iPhone share 100 built-in looks and support batch imports of RapidRAW and RawTherapee presets.

[Quick Collection and larger Canon CR3 previews](docs/guides/portable-looks.md)

## From a burst to a finished set

- **Which frame is sharpest?** Group bursts on import and count each RAW + JPEG pair once. Compare 2–4 photos side by side in the library. Zoom in on the same detail across frames, then press `P` to keep your favorites in Picks. [Culling and comparison](docs/guides/studio-tools.md)
- **Want the same palette across a series?** Choose a favorite shot as a reference and match its color, tone or both. You can also use a before-and-after pair of the same photo to estimate an editable preset for your next shoot. [Create your own presets](docs/guides/portable-looks.md)
- **How do I keep differences in light across a series?** Choose a reference edit, lock controls and review each frame before writing. [Search by reference, review composition and grade a series](docs/guides/series-review.md)
- **Need a darker sky without losing the foreground?** Apply a gradient mask to the sky, then fine-tune contrast with curves or individual colors with HSL. For a second opinion, [ask AI for a suggestion](docs/guides/ai-providers-and-subscriptions.md) and review each adjustment before applying it. [Local adjustments](docs/guides/studio-tools.md)
- **Sharing today and refining later?** Export an sRGB JPEG for the web or a 16-bit TIFF for further editing. Reopen the `.photoproj` project to revisit your adjustments. [Cropping and composition](docs/guides/crop-and-photo-info.md) · [Export settings](docs/guides/mac-darkroom.md)

<a id="try"></a>

## Try an edit with *After the Rain*

1. Drag the divider in an empty library, or choose **Open → Open Sample Photo** to edit the sample.
2. Press ⌘3, search for `A01` and click its thumbnail. When the preview is ready, click the pin below the photo. Search for `L03` and select it. Move the divider across the wall and the cyclist.
3. Choose **Apply B** for the right side, or **Use A** to restore the left look at its previous strength, then **Apply**. Press ⌘E to export a JPEG. The pinned image lives only in this session.

[Product study and review analysis](docs/research/studio/README.md) · Screens show the current source build. Packaged releases may differ.

For your own photos, find a similar scene in the [grading exercises](docs/guides/grading-examples.md) or explore the [color grading guide](docs/guides/color-grading-first-principles.md).

## Install & Quick Start (macOS 15+ Apple Silicon)

1. Download the DMG and `SHA256SUMS.txt` from the same [GitHub release](https://github.com/zwh42/LumaSway/releases/latest). Run `shasum -a 256` on the DMG and compare the result with its entry in the file. Stop if they differ.
2. Open the DMG and drag `LumaSway.app` into `/Applications`.
3. The GitHub build is ad-hoc signed and has no Apple notarization. If macOS cannot verify the developer, review [Apple’s guidance](https://support.apple.com/en-us/102445). Only open a copy you trust. The [Mac App Store](https://apps.apple.com/app/id6844073233) offers the sandboxed edition.

<details>
<summary>Build from source and verify release packages</summary>

Optional: link the bundled CLI into your `PATH`:
   ```sh
   ln -sf /Applications/LumaSway.app/Contents/Helpers/lumasway /usr/local/bin/lumasway
   ```

The [Mac App Store configuration](distribution/mac-app-store/README.md) uses the offline photo advisor and sandboxed files. GitHub downloads include external model connections and the CLI.

Release downloads include the app in DMG and ZIP formats, a standalone CLI, and SHA-256 checksums. [Release history and changes](CHANGELOG.md)

To test the release build on GitHub, run `gh workflow run release-macos.yml --ref main -f verify_only=true`. This builds and checks the packages on the macOS 15 runner without publishing a release.

Requires Rust (`cargo`, `rustc`) and Xcode / Swift 6 on macOS 15+.

```sh
# Run the full Rust test suite (color, contract, imaging, store, AI, CLI, MCP, FFI)
cargo test --workspace

# Build LumaSway.app (bundles AppIcon.icns and Contents/Helpers/lumasway CLI)
./scripts/build_macos_app.sh

# Run Swift FFI bridge tests & scrub benchmark, then launch the app
swift test --package-path Apps/Mac
open build/LumaSway.app
```

</details>

---

## iOS

**Bring your own API key.** In eligible regions, iPhone 0.1.2 offers 17 API profiles and 10 interactive plan profiles, including regional options. Approve sharing on the first send with a saved key. Review changes in **Edit steps**. [Endpoints and conditions](docs/research/ios-byok.md)

Build the native iPhone app with the shared Rust engine and run its simulator tests. [iOS setup and testing](Apps/iOS/README.md) · [简体中文](Apps/iOS/README.zh-CN.md)

## Headless CLI & MCP Server

```sh
# Read original camera settings and available AF coordinates
lumasway photo-info photo.jpg --json

# Create a non-destructive project (original file stays read-only)
lumasway project create --input photo.jpg --project scene.photoproj --json

# Inspect recipe, 32-bin RGB+Luma histogram, percentiles, and diagnosis
lumasway inspect --project scene.photoproj --include-stats --json

# Run full read-only tonal, OKLab palette, harmony, zone Lab, skin, horizon, and broadcast scope analysis
lumasway analyze --project scene.photoproj --include-scopes --json
lumasway analyze --file photo.jpg --json

# Compare with a local reference photo (includes 6D radar, zone Lab ΔE00, and optional --samples regions)
lumasway compare --project scene.photoproj --reference reference.jpg --json

# Preview a written tutorial without committing
lumasway preset learn --project scene.photoproj --text 'Exposure +0.3, Highlights -25' --out lesson.json --json
lumasway preview --project scene.photoproj --plan lesson.json --strength 0.7 --out trial.png --json

# Apply a curated style preset with 0..1 strength
lumasway preset apply --project scene.photoproj --preset kodak-portra-400 --strength 0.75 --json

# Scan an SD card or shoot folder, group per shutter burst (Sony MakerNote + timing/visual) with local quality triage, regroup, and copy
lumasway ingest scan --source /Volumes/SDCARD --preset burst-sessions --out catalog.json --json
# Scan only selected files. Include both members to pair a RAW and JPEG.
lumasway ingest scan --source ./shoot --file A.ARW --file A.JPG --file B.JPG --fast --json
# macOS only. Group by metadata and read thumbnails for subject labels.
lumasway ingest scan --source ./shoot --fast --classify --json
lumasway ingest regroup --catalog catalog.json --preset tight --out tight.json --json
# Keep group membership and refresh quality findings and recommended covers
lumasway ingest regroup --catalog tight.json --preserve-groups --out reviewed.json --json
# Check group covers and inspect sharpness and exposure for measured photos
jq '.groups[] | select(.itemIds | length > 1) | {itemIds, recommendedCoverId}' reviewed.json
jq '.items[] | select(.fingerprint.hasVisualFeatures) | {id, displayName, sharpness: .fingerprint.sharpnessScore, focus: .triage.focusRoiSharpness, focusExposure: .triage.focusExposure, groupRelativeSharpness: .triage.groupRelativeSharpness}' reviewed.json
lumasway ingest copy --catalog tight.json --dest ~/Pictures/Shoot --layout by-date-and-group --scope all --json

# Export a 16-bit TIFF with an embedded Display P3 ICC profile
lumasway export --project scene.photoproj --out final.tif --format tiff16 --color-space display-p3 --json
```

For MCP, call `ingest_scan_and_group` with `{"source":"./shoot","selectedFiles":["A.ARW","A.JPG","B.JPG"],"metadataOnly":true}`. Each file must be directly inside the source directory, just as with CLI `--file`. Omit the list to scan the folder or pass an empty array for zero photos.

Even metadata-only groups can have a cover ID. The library shows a recommendation only when `fingerprint.hasVisualFeatures` is `true` for the cover and at least one other frame in the group. CLI and MCP leave the Mac library alone and never delete originals. For automation, create a separate manifest. If the photo you want has ID `photo-00001` in `tight.json`, save `[{"itemId":"photo-00001","flag":"picked","rating":4}]` as `picks.json` and run `lumasway ingest copy --catalog tight.json --decisions picks.json --scope picked-only --reference-only --dest ./review --json`. MCP’s `ingest_copy_batch` rescans the source folder. Use IDs from a fresh full scan of that folder in `decisions` and set `"scope":"picked-only"` and `"referenceOnly":true`. Both commands write a manifest and leave the originals and Mac library untouched.

**Model-free review and file copies.** Use the checklist in library review or pre-import to combine visual tags, compare frames, inspect sequences and set a quota. [Steps and commands](docs/guides/studio-tools.md). Vision subjects and eye detail are off by default for library and pre-import review. Opt in for the current session only. In Card & Folder Import, show the source sidebar, enable Check copies on next scan, then select a folder or rescan. Open File copies to locate matches. Only equal-size candidates need additional full reads. SHA-256 comparisons keep RAW and companion JPEG separate and leave groups, ratings and originals intact.

```sh
lumasway ingest scan --source ./shoot --find-duplicates --out scan.json --json
lumasway ingest review --catalog scan.json --limit 30 --per-group 2 --json
lumasway ingest filter --catalog scan.json --model-free --query 35mm --json
lumasway ingest regroup --catalog scan.json --model-free --preserve-groups --out clean.json --json
```

To classify subjects on macOS, use `--classify` or call `ingest_scan_and_group` with `{"source":"./shoot","metadataOnly":true,"classify":true}`. Both options default to off. Keep the packaged `lumasway-scenes` helper beside `lumasway`. The app build script creates both. Each readable result has an `items[].scenes` array such as `["street","architecture"]`. An empty array means no confident match. The field is absent if analysis was skipped or unavailable for that photo.

Use `inspect --include-exif` to read source photo tags. Use `ai plan --stream` to view live provider output on stderr while keeping the final JSON proposal on stdout. [Crop and EXIF command examples](docs/guides/crop-and-photo-info.md)

Add `lumasway mcp` to any MCP-compatible client:

```json
{
  "mcpServers": {
    "lumasway": {
      "command": "lumasway",
      "args": ["mcp"]
    }
  }
}
```

---

## Documentation Index

| Document | Audience & Contents |
| :--- | :--- |
| [Compare looks](docs/guides/style-review.md) | Compare adaptive previews, rank looks and check series against local references. |
| [Proposal checks and targeted refinement](docs/guides/proposal-review.md) | Mark protection points, compare measured strengths and draft a refinement on Mac and iPhone. |
| [LUT export, masks and detail](docs/guides/look-tools.md) | Create a feathered selection, protect a sampled color, compare baked LUTs and verify a 16-bit PNG. |
| [Native UI design system](DESIGN.md) | Layout and interaction on macOS and iPhone. [Mac palette, symbols and image data](docs/planning/macos-studio-plan.md#mac-ui-rules) · [UI checks](docs/planning/macos-ui-verification.md#mac-style-checks) · [Design references](ThirdParty/README.md) |
| [First-Principles Grading Guide (EN)](docs/guides/color-grading-first-principles.md) / [简体中文](docs/guides/color-grading-first-principles.zh-CN.md) | **Flagship handbook for humans and AI Agents:** light physics, perceptual psychology, Ansel Adams zones, Dominant/Focal/Subordinate color roles, style-to-parameter decomposition, and Agent guardrails. |
| [Agent plans](docs/research/agent-plans.md) | Personal plans, image support and restrictions on Mac and iPhone. |
| [AI connection guide](docs/guides/ai-providers-and-subscriptions.md) / [简体中文](docs/guides/ai-providers-and-subscriptions.zh-CN.md) | [Research](docs/research/agent-integrations.md) on vendor SDKs, terms, credential handling, CC Switch, MCP and ACP. |
| [Photo Info and editable presets](docs/guides/portable-looks.md) / [简体中文](docs/guides/portable-looks.zh-CN.md) | Learn from a photo pair or text, import XMP or curves, and use LUTs and masks. Includes CLI and MCP exercises. |
| [Grading Examples](docs/guides/grading-examples.md) / [简体中文](docs/guides/grading-examples.zh-CN.md) | 16 scene examples and four runnable exercises with original color charts. |
| [Grading Knowledge Base](knowledge/grading-styles.json) | Settings, use cases, pitfalls, references and methodology for all 100 presets. |
| [Thomas Chu course review](docs/guides/thomas-color-course-audit.md) | Source moments and exercises for all 45 paid lessons and the trailer, in Chinese and English. |
| [Batch SD Card Import & Non-LLM Culling (EN)](docs/planning/batch-import-culling-design.md) / [简体中文](docs/planning/batch-import-culling-design.zh-CN.md) | Capture One culling research, LumaSway’s enthusiast workflow, local grouping, and CLI/MCP contracts. |
| [Platform verification](docs/planning/platform-verification.md) | Layer checks, supported entry points, cross-compilation and runtime evidence. |
| [Software Architecture (EN)](docs/architecture/architecture.md) / [简体中文](docs/architecture/architecture.zh-CN.md) | Deep-module Rust workspace design, Linear Rec.2020 + display pipeline, hybrid RAW strategy, `.photoproj` protocol, and CLI/MCP contracts. |
| [Agent Skill](skills/lumasway/SKILL.md) | Ready-to-use skill with the First-Principles Decision Protocol for external AI agents driving `lumasway`. |
| [Project Plan v2.0 (Chinese)](docs/planning/project-plan.zh-CN.md) | Product audience and scope, LightCraft reuse, BYOK and Agent workflows, milestones, and acceptance gates. |
| [RAW Corpus & Metrics](docs/planning/raw-baseline.zh-CN.md) & [raw-corpus.json](fixtures/raw-corpus.json) | Verified CC0 multi-vendor RAW sample manifest and quantitative image quality metrics (CIEDE2000, PSNR, SSIM). |
| [Upstream Provenance](ThirdParty/README.md) & [UPSTREAM.lock.json](ThirdParty/UPSTREAM.lock.json) | Exact pinned commits, hashes, and imported pure-Rust files from LightCraft and craft-libs. |

---

## License & Provenance

- Original LumaSway code is licensed under the **Apache License 2.0** ([LICENSE](LICENSE)).

### Reference projects

- Thanks to dancancer and the [RawLab](https://github.com/dancancer/RawLab) contributors. Pinned samples and the [v0.18.0 Darkroom Assistant](https://github.com/dancancer/RawLab/releases/tag/v0.18.0) informed our proposal checks and desktop sessions. See [independent implementation and verification](docs/planning/proposal-review-verification.md).
- [Phos](https://zenodeng.com/) by Zeno ([pinned 5.0.2 source](https://github.com/Zenodeng/Phos/tree/fe4c247cd8590e5e3888d677f7a58e2cbeb17d04), MIT) informed thumbnail scheduling, XMP merging, reference matching, point color, composite masks and ICC soft proofing. See [implementation coverage and verification](docs/planning/studio-parity-verification.md).
- The macOS culling workflow draws on Anicrop Studio for eye close-ups and camera AF overlays, and on Sift for multi-pane comparison and fast preview navigation. The single-photo entry and keyboard browsing draw on Flipic Lens. [Anicrop Studio by R4ksh4](https://github.com/R4ksh4/AnicropStudio) · [Sift by kinyokun](https://github.com/kinyokun/sift) · [Flipic Lens by xmasdong](https://github.com/xmasdong/flipic)
- Third-party attributions, license notices, and upstream provenance records live in [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES), [ThirdParty/README.md](ThirdParty/README.md), and [knowledge/grading-styles.json](knowledge/grading-styles.json).
