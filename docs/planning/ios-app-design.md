# LumaSway for iOS · Product and interaction design

2026-12-06 · v0.2 proposal · iPhone / iOS 18+ · [简体中文](ios-app-design.zh-CN.md) · [Interactive prototype](ios-prototype/index.html)

## Direction and references

Open a photo and start editing. The photo stays centered, with **Looks, Adjust, and Chat** in the same editor. Beginners can describe the result they want. Experienced editors can set values directly. Both paths work on the same photo and revision. LumaSway uses its own layout and visual language, with a dedicated control area below the photo.

- **Snapseed** informs canvas space, fast adjustments, immediate comparison, and edit history. [Snapseed tools and filters](https://support.google.com/snapseed/answer/6155517?hl=en) · [Snapseed Stacks](https://support.google.com/snapseed/answer/6155543?hl=en)
- **Darkroom** informs two decisions. Open a photo in one tap and resume recent projects from their last applied thumbnails. Surface a histogram while making fine adjustments and show the relevant distribution in advanced curves. LumaSway imports through the system picker and stores its revisions in `.photoproj`. [Darkroom interface overview](https://darkroom.co/help/guide/interface-overview) · [Histogram](https://darkroom.co/help/edit/histogram) · [RGB curves](https://darkroom.co/help/edit/curves-rgb)

| Surface | First version |
| --- | --- |
| Projects | Recent projects are sorted by last edit, with the last applied thumbnail as a one-tap resume target. Settings and single-photo import with the system photo picker or Files are available here. Import can be canceled or retried. Source labels reflect the decoder result, including RAW, embedded preview, and JPEG or other raster formats. |
| Camera import | The secondary import menu opens a Wi-Fi receiver for cameras that send via passive FTP or IPv4 active FTP. Users send selected originals from the camera, then mark the received RAW or JPEG files to create projects. Sony α7C II is the initial hardware target. |
| Editor | Back to projects, undo, history, and export in the toolbar. The central canvas fits the whole image and supports zoom and pan. The three bottom modes retain the zoom position and draft text when switched. Comparison and an expandable RGB histogram share the row below the canvas. The histogram tracks the displayed original, before frame, manual draft, or Agent proposal and reports near-black and near-white area. |
| Looks | Scroll through scene-based presets from the Rust catalog. Preview the selected look on the shared canvas, adjust its strength, and apply it. |
| Adjust | Exposure, contrast, highlights, shadows, warmth, and vibrance appear by default. Each control has a visible value, endpoints, reset, cancel, and done actions. Show advanced tools progressively, using catalog ranges and applicability rules. Curves focus on one channel at a time, with composite and R/G/B choices and the corresponding pre-curve histogram as a backdrop. |
| Chat | One tap opens the conversation below the canvas and exposes the composer. The regular height keeps the full photo visible, and the panel can expand for long threads. The keyboard compresses the canvas temporarily. Manual editing remains available during a request. |
| Export | Export the applied revision to Files or the iOS share sheet with progress feedback. When a proposal is visible, identify the applied revision as the export source and offer a return path to apply the proposal. Show only formats, sizes, and color spaces verified on iOS. |

## Handoff between chat and manual editing

1. The user describes an intent, for example “Brighten the photo a little and keep the texture in the walls.” Identify the destination and payload beside the composer. Text and the project summary are the default payload: intent, current recipe, image statistics, and local LUT catalog. The user can explicitly attach, inspect, and remove a metadata-stripped preview of up to 1024 px on its long edge. Changing the endpoint clears attachment consent. Without a provider configuration, offer local diagnostics and manual editing. [Apple Generative AI guidance](https://developer.apple.com/design/human-interface-guidelines/generative-ai)
2. The Agent gives a short, verifiable explanation. Once the Rust core validates and renders the proposal, label the canvas **Proposal preview**. The card offers Strength, expandable before/after values, toggles for individual operations, **Apply proposal**, and **Discard**. Disable Apply when no operation is effective or strength is zero. **Original**, **Before**, and **Proposal** refer to the neutral recipe, the proposal’s base revision, and its current preview. [Grading decision protocol](../guides/color-grading-first-principles.md) · [Grading knowledge base](../../knowledge/grading-styles.json)
3. Chat belongs to the open project session. Each v1 model request remains stateless. **Continue from proposal** shows the proposal summary, active operations and strength that will accompany the next message. Rust validates the replacement against the committed revision. A follow-up such as “Make it more natural” replaces the active preview and produces one history entry when applied. Ordinary messages start from the committed revision. Closing the project ends the chat session. The `.photoproj` stores recipes and revisions. [Project plan §05](project-plan.zh-CN.md#providers)
4. Open a manual control from the proposal details to start from its enabled value at the current strength. The proposal details keep their values across the Original, Before, and Result comparisons. You can also apply the full proposal and fine-tune it. A drag previews a draft. **Done** commits one revision. When the project base changes, mark any unapplied proposal as **Based on an earlier revision**, restore the committed canvas, and offer **Regenerate**. Apply, undo, and redo use the same Rust history.

| Condition | Feedback and recovery |
| --- | --- |
| In progress | Show progress and Stop. Drop late results after leaving, changing photos, or stopping. Keep Looks and Adjust available. |
| Offline, authentication, or rate limiting | Preserve the prompt and edits. Offer retry or settings and keep local diagnostics available. |
| Invalid or outdated proposal, or render failure | Restore the applied image and show the cause. Regenerate outdated proposals from the latest revision and allow render retries. |
| Embedded preview only | Label the source on the canvas and reflect core export restrictions at the export entry. |

## Visual and interaction details

- Use a neutral graphite canvas `#141413`, controls `#1D1D1B`, and text `#F2EFE8`. Warm amber `#EAC88B` marks selection and primary confirmation. Keep the surround neutral for judging color. Use semantic colors in SwiftUI and respect system appearance in settings.
- Use system type and SF Symbols, 8 pt control spacing, 16 pt horizontal margins, and 44 × 44 pt targets for common actions. Use tabular numbers for values, optional subtle detent feedback at zero, and coalesced renders during drags. Support Dynamic Type, wrapping labels, scrolling panels, and VoiceOver descriptions for the displayed image, values, and actions. [Apple accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility)
- Start with visible sliders, step controls, and comparison. Then test horizontal scrubbing only while one adjustment is active and the photo is at fit scale. Press and hold to compare, pinch to zoom, and pan when zoomed. Use immediate state changes with Reduce Motion. [Snapseed Tune Image](https://support.google.com/snapseed/answer/6157802?hl=en) · [Apple gestures guidance](https://developer.apple.com/design/human-interface-guidelines/gestures)

<a id="implementation-and-acceptance"></a>

## Implementation and acceptance

The iPhone design supports [T08](project-plan.zh-CN.md#work). Dedicated iPad layouts, batch queues, masking, expansion, and generative repair follow their own scope.

| Stage | Deliverable | Acceptance |
| --- | --- | --- |
| A · Native interaction probe | Independent SwiftUI shell under `Apps/iOS/`, system picker, session state, keyboard layout, fixture proposal, compare, and history entry. Drive the canvas and panels from session UI state. | Send → preview → apply on compact and standard screens, with Chinese and English, larger text, VoiceOver, and the keyboard shown. Keep manual editing reachable. [Apple PhotosPicker](https://developer.apple.com/documentation/photokit/bringing-photos-picker-to-your-swiftui-app) |
| B · Engine integration | Cross-compile and test the current C ABI on an iPhone and simulator, then integrate import, persistence, preview buffers, commit, undo, and export. | Verify JPEG, true RAW, and embedded-preview labeling. Match original SHA-256 and compare the same image, recipe, and export options with the CLI. With one JPEG, check that the 32-bin histogram and near-black and near-white ratios match the local render when switching between original, manual, and proposal states. Record device first-frame time, drag latency p50/p95, peak memory and thermal behavior. Use the desktop 33 ms p95 target as a reference until iOS measurement supports a separate budget. |
| C · Agent integration | Add device Keychain, BYOK, scrubbed previews, strength, operation toggles, follow-up, and stale proposal recovery. | Use a local substitute to exercise cancellation, timeouts, photo changes, revision changes, and repeat commits. Verify the destination and payload with a real provider, including no image transfer without consent. Record substitute, simulator, and physical-device results individually. |

The Mac app currently uses a [C ABI](../../crates/lumasway-ffi/include/lumasway_ffi.h) and a [Swift bridge](../../Apps/Mac/Sources/LumaSwayCore/Bridge/RustEngineBridge.swift). UniFFI remains in the architecture plan. Probe the current bridge on iOS first and assess binding migration separately. The current preview FFI computes against the latest recipe, and the Mac `filteredPlan` rewrites `baseRevision`. The iOS design retains the response’s original `assetId` and `baseRevision`, checks and computes previews in a single store snapshot, and commits through the existing CAS path. Discard late responses and frames by checking project, revision, and request identity. The AI FFI currently uses cached statistics. During stage C, verify how those statistics relate to the transmitted recipe and preview, and label whether they describe the source or the current render. [Rust FFI](../../crates/lumasway-ffi/src/lib.rs) · [Mac EditorViewModel](../../Apps/Mac/Sources/LumaSwayCore/State/EditorViewModel.swift) · [Project store](../../crates/lumasway-store/src/lib.rs)

## Prototype record

The browser prototype uses a generated JPEG and scripted local interactions for chat, strength and operation toggles, comparing, following up, applying, undoing, and handing off to manual adjustments. The prototype histogram samples a thumbnail of the same JPEG and follows the displayed frame and adjustments. On iOS, Rust will measure the corresponding preview frame and report near-black and near-white using the existing luma thresholds. A curve backdrop uses the input to that curve to show which tonal regions are present. Later stages validate real rendering, import, system export, provider connectivity, and iOS performance. [Prototype](ios-prototype/index.html) · [Image and verification record](ios-prototype/README.md)

See the [iOS setup](../../Apps/iOS/README.md) and [verification record](ios-verification.md) for the native implementation and test results.
