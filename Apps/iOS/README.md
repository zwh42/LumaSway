# LumaSway for iOS

[简体中文](README.zh-CN.md) · [Interaction design](../../docs/planning/ios-app-design.md) · [Film and spot repair controls](../../docs/guides/studio-probes.md)

Tap **＋ Open photo** at the top and choose a photo to edit. Choose **Exposure** below the photo, adjust the brightness, tap **Done**, then tap **Export** at the top right.

Below the main button are **Batch**, **Files**, **Wi-Fi** and **More**. Use **More** to review a folder, import a RAW original from Photos or restore a project.

If **Connect an AI model** appears on the home screen, tap it to choose your provider. Set up your own API key and save. Open a photo and try “Lift the shadows and keep detail in the sky” in **Agent**. Tap **×** to dismiss the tip. You can still use **Settings → Agent provider → Provider**. Manual editing needs no connection.

**Continue editing** shows up to 10 projects, most recently edited first. Switch to **Shortlist** to see the 10 most recent edits from your saved picks. Tap a thumbnail or filename to resume. Tap **…** beside the filename to save a project copy or delete a project. Older projects keep their edit history and remain available under **Review**.

**Refine the light. Keep the moment.** AI suggests photo edits only. LumaSway renders previews and exports locally from your original and the recipe. It does not generate images with AI.

Looks, manual adjustments, and Agent chat share one canvas. Imports from Photos and Files create local `.photoproj` projects and retain the original bytes. Recent projects show their last applied image and reopen with editable history, undo, and redo.

The library opens on white. After you open a photo, the glass controls reflect the colors of the displayed preview. Adjust Exposure in Tools, then tap Original to see the photo and its surroundings change together. Photo-only view displays the image on white. Settings is at the top right of the library.

Use **Cancel** while a photo is opening to return to the library. If opening fails, **Retry** repeats the original selection.

Choose **Batch** to create one project per photo from Photos. Even a single selection stays in the library. Under **Continue editing**, open a photo or choose **Review** to compare the group. **Files** opens a single selection directly and imports multiple files as a batch. **Cancel** keeps completed imports. If some items fail, the result names the affected files when their names are available. Close the alert to return to the library, where **Retry failed photos** will try only the items that failed.

When a RAW selected from Photos or Files contains a readable camera JPEG, LumaSway can show that preview while the full RAW decodes. The opening screen labels the embedded preview and offers **Cancel**. Editing becomes available after the full session opens, with the decoder result shown in the editor.

For a RAW+JPEG pair in Photos, choose **More → RAW original from Photos** to import the RAW file one photo at a time. Allow access to the selected photo when iOS asks. With limited access, use **Manage Photos Access** if the photo needs to be added. LumaSway resumes importing when you add that photo. The regular **Open photo** button imports the version provided by the system picker.

Use **Save Project Copy** in a project card’s menu to save an editable `.photoproj` package in Files. It contains the original, revision history, LUTs, and grayscale masks. Tap the package in Files to restore a validated copy in LumaSway. If a photo is already open, return to Projects when ready to open the incoming copy. You can also use **More → Restore Project** in the library. Restore accepts version 1 and 2 portable packages that include the original photo and creates a separate project in Recents. When you open a restored RAW of up to 36 megapixels immediately, the editor can reuse the decoded frame from restoration.

A second restore can reuse the decoded RAW for the same original while its verified session is still in memory. Each copy is verified and keeps its own revisions and edits.

If this version of iOS can’t decode a restored RAW, the verified project still appears in Recents. **Save Project Copy** can send the full project to a device that supports the format. If the original contains a readable camera preview, use **Create Preview Project** in the RAW decoder notice to start a separate editable project at revision 0. The full RAW project retains its original, edits, LUTs, and masks.

In Recent projects, the **Embedded preview** label identifies a project editing the camera’s preview. If iOS can decode the original, use **Create Full RAW Project** in the project card menu. LumaSway verifies the preserved original and opens a separate project at revision 0. The preview project keeps its existing edits and history.

Use **Cancel** while restoring a project or preparing a copy. LumaSway stops pending file access and clears temporary work when cancellation finishes. You can try again from the same source.

<a id="ios-offline-review"></a>

[Photo skills and preset imports](../../docs/guides/portable-looks.md) · Choose a task in Agent and review its steps before adding it to your draft. Mac and iPhone share 100 built-in looks and support batch imports of RapidRAW and RawTherapee presets.

## Offline review

Open **Continue editing → Review** to inspect originals. Use the sliders button to set a target, grouping, per-group cap and detail region. Automatic picks must match all checked tags. Tap a photo to inspect the reason, alternate frame and preview measurements. Lock, exclude or return it to Auto. If locks exceed a quota, increase the limit or unlock some photos.

For example, tap **Find similar photos** on a street scene and set Color to 25% to favor layout. Switch to **Picks**, then **Save shortlist**. The library remembers the last saved list. After relaunch, switch to **Shortlist** to see it again. Locks, exclusions and rules last for this review only. Originals and edit histories stay intact.

Use **More → Review a folder** to select a folder containing photos directly. Subfolders are skipped and RAW and JPEG files are separate choices. Tap **Review import** to check filenames. Confirm to copy the selected originals into new projects. Stopping keeps completed projects. Retry on the same screen to copy only outstanding files. **Show imported photos** saves the successful imports as the latest shortlist.

## Import from a Wi‑Fi camera

1. Connect the iPhone and a camera or other FTP sender to the same trusted Wi‑Fi network. On the home screen, tap **Wi-Fi → Start Wi-Fi receiver**.
2. On Sony α7C II, go to **Network → FTP Transfer → FTP Transfer Func. → Server Setting**. Enter the host, port, user, and password shown in LumaSway. Use passive mode, the root folder, and Secure Protocol Off. The session uses unencrypted FTP. Keep the LumaSway screen open while sending. [Sony α7C II FTP setup](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/FTP_server_registration.html)
3. Turn on **FTP Function** and set the RAW+JPEG transfer target. In **FTP Transfer**, press **Fn** at the selection step to pick individual photos. In LumaSway, select received files and import them into **Continue editing**. A RAW+JPEG pair appears as two files. Closing the camera sheet discards unimported receipts. [Sony batch selection](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/batch_transfer.html) · [Sony file-type settings](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/target_file_setting.html)

Turn on **Reuse camera password** before starting reception to use the same password across launches. LumaSway keeps it in this iPhone’s Keychain. Turn it off while reception is stopped to remove the saved password and generate a new one. Update the camera’s host address if it changes on Wi‑Fi.

If the camera retries a completed transfer, a file with the same filename and identical bytes appears only once for as long as the camera import sheet stays open. This also applies when you stop and restart the receiver in that sheet.

The receiver shows the current filename and the amount of data received. The iPhone stays awake while receiving a file in the foreground. If you leave the app during a transfer, reopen it, start reception again, and resend the files listed under **Photos to resend**. Each filename remains listed until the receiver finishes that file. Completed photos remain available to select and import. Tap a thumbnail to inspect and select a photo. The RAW preview uses the camera-embedded image when available.

The receiver uses the iPhone’s current Wi-Fi IPv4 address. If Wi-Fi drops or the address changes, start reception again and check the new host in the camera’s FTP settings. Completed photos stay available in the open sheet. Resend any unfinished files from the camera.

If the iPhone runs out of storage while receiving a photo, the list identifies the file to resend after freeing space. The receiver removes the incomplete file and keeps photos that finished transferring.

If a RAW transfer ends before the image data declared by its container arrives, the photo appears under **Photos to resend**. This check covers supported TIFF-based RAW, CR3, and RAF containers without decoding the full image.

While you select photos, LumaSway prepares supported Sony ARW and JPEG originals in its private inbox. The next FTP transfer can begin during preparation. Choosing **Import selected** adds the prepared projects to Recents. If preparation is still running, the selection waits for it. The initial card uses the camera thumbnail. Opening the project renders the full image and refreshes the card. Larger JPEGs and files that need another decoder use the regular import path.

Use **Select all** for a batch. The import shows its progress and offers **Stop import**. Photos already added stay in Recent projects, and unfinished photos stay selected in the camera sheet. You can import the remaining selection again. An unreadable file is marked **Import failed** beside its filename, and other files in the selection can still finish importing.

The receiver accepts passive FTP and IPv4 active FTP. Use passive mode when available. With an active profile, the iPhone opens the data connection back to the camera signed in on the control channel. On Nikon Z8 the setting is **PASV mode**. On Canon EOS R5 Mark II it is **Passive mode**. Fujifilm documents FTP transfer on the X‑H2S with the FT‑XH transmitter. Sony α7C II is the first hardware validation target. [Nikon](https://onlinemanual.nikonimglib.com/z8/en/nwm_connect_to_ftp_server_354.html) · [Canon](https://cam.start.canon/en/C017/manual/html/UG-06_Network_0170.html) · [Fujifilm](https://fujifilm-dsc.com/en/manual/x-h2s_connection/overview_usage/ftp_upload/index.html)

With active FTP, allow **Local Network** access if iOS asks during the first transfer. If access is off, use **Open Settings** in the camera sheet to enable it. Return to LumaSway, start receiving again if needed, and resend the files in **Photos to resend**. Passive FTP is also available on cameras that offer that mode. [Apple local network privacy](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

## Run in an iPhone simulator

Use Apple Silicon, Xcode with an iOS SDK and simulator, XcodeGen, and a Rust toolchain with the iOS standard libraries. The minimum deployment target is iOS 27.0.

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate --spec Apps/iOS/project.yml
open Apps/iOS/LumaSway.xcodeproj
```

Select the `LumaSway` scheme in Xcode. The build phase compiles the Rust static library. For an isolated Rust toolchain, set `LUMASWAY_RUST_BIN` in the Xcode build environment to the directory that contains `cargo` and `rustc`. A physical-device run also requires Apple Development signing and a device connection.

The `AppStore` configuration has no AI connection and camera-only local-network permission text. On devices, `Debug`, `Release` and `AppStoreBYOK` limit mainland China to five fixed APIs and disable external services on unknown StoreKit storefronts. The simulator defaults to a US fixture. Launch with `LUMASWAY_TEST_STOREFRONT=CHN` to test mainland access or XXX for the disabled path. The app can fetch camera help when opened and includes a local copy. [Release preparation](Release/README.md)

## Edit and export

- Open a recent project to continue editing. Use the menu on its card and confirm **Delete Project** to remove its local edit history and imported copy from LumaSway. Photos and Files manage their source copies, and saved exports live at the location you chose.
- The editor opens with the current recipe and the previous revision. **History** loads the latest edits first. Use **Load earlier edits** at the end of the list to see older revisions.
- On a slower reopen, the app shows the saved project thumbnail while the photo decodes. Use **Cancel** to return to the library. Full RAW editing requires an iOS version that supports the project’s RAW format.
- Reopening a recent small photo can reuse its decoded image and saved preview. Returning from the editor updates that project's card. A completed camera batch adds its new cards directly to the library.
- At accessibility text sizes, the library stacks the Batch, Files, Wi-Fi and More buttons and gives each recent project its own row. Names and dates can wrap to show the full text. VoiceOver reads the name, source format and date, and each card has its own action menu.
- Import from **Open photo** or **Files** at the top of the library. In the editor, tap the expand arrows to view the photo with the editing controls hidden. Tap again to return to the same draft.
- Tap **Capture details** in the upper-right corner of the canvas to inspect the camera, lens, exposure, metering, and other available metadata. Enable **Show camera AF point** when the original provides a readable focus position. The box follows zoom, rotation, and crop, hides outside the crop, and stays out of exports.
- Tap **Looks → Import look** for a Lightroom or Camera Raw XMP, Photoshop ACV curve, RawTherapee PP3, DCP tone curve or RapidRAW .rrpreset. Select several files to save them without changing the current photo. Review converted and skipped settings in the recipe. Only supported global adjustments transfer. Local adjustments and AI masks are skipped. Check the preview and strength before tapping **Apply look**. Converted presets are stored on this device for use with other photos. Press and hold a thumbnail to remove one.
- Open **All tools → Color → Custom LUT** to import a 1D or 3D `.cube`, `.3dl`, `.csp`, or Hald CLUT PNG. Adjust strength from the initial 85% and tap **Done**.
- Open **All tools → Color → Grayscale mask** to import an opaque grayscale PNG or TIFF matching the orientation and aspect ratio of the uncropped photo. White applies all adjustments, black protects the original, and gray blends the two. Invert or remove the mask as needed. Cropping and rotation affect the photo and mask together. Importing a mask or a LUT requiring the updated reader upgrades the project to version 2.
- Open **Looks** and swipe through all 100 built-in looks. Each letter marks a series and the digits give its sequence. A01–A10 are Insta looks and B01–B10 are photographer studies. M01–M16 are Outdoor Light and N01–N16 are City Light. Try A01 for window light or B01 for a rainy street at 50% strength. **Recipe** shows the full name, current parameter changes and [references for each original recipe](../../knowledge/grading-styles.json). After the first preview, drag the strength slider or swipe horizontally on the photo. Tap **Apply look** as soon as you release. The editor checks the final strength and saves one revision. At 0% strength, Apply is disabled. In Agent, **Apply proposal** and **Save look** also use the final strength.
- Open a photo, then **Agent → Match a reference**. Choose a finished photo or a before/after pair from Photos or Files. Analysis runs on your iPhone by default. Tap **Preview** and expand the edits to see slider directions and values. Single-photo matching uses color and tone with skin protection. For another reference tap **Learn another look** or **＋**.
- Where available, connect an image-capable model and allow previews. Select **Vision model** in the same sheet. Tap **Attach**, add instructions and review the recipient and all previews. Tap the photo button to detach them. [Data sent](../../docs/guides/ai-providers-and-subscriptions.md#vision-reference)
- In **Agent → Before & after**, choose two versions of the same photo from Photos or Files. You can use the current applied version as the before image. Keep framing consistent, with aspect ratios within 1.5%. LumaSway estimates global edits on the device. It cannot recover local retouching or masks. Both photos stay on the device and temporary previews are deleted after analysis.
- In **Agent → Text tutorial**, paste steps in English or Chinese, such as “Exposure +0.3 EV, Highlights -25, Shadows +18, Vibrance +10”. The app parses numeric instructions locally, up to 16 KiB at a time. The text stays out of model requests. During an existing conversation, tap **+** beside the message field to use either method.
- Select adjustments in the proposal details and set the strength. Tap **Save look** to keep those values under your own name at the start of **Looks** on the device. Saving leaves the photo unchanged and excludes LUTs, masks, composition and metadata. Tap **Apply** to commit a proposal, then open **All tools → Edited** to fine-tune the applied values. A dot marks each adjusted tool.
- With a numeric tool open, drag the slider to explore, then tap **−** or **+** beside the value to fine-tune. Each tap changes exposure by 0.05 EV, straightening by 0.5°, or RAW temperature by 50 K. The longest mark identifies the reference value. Crossing it gives a selection haptic, and reaching the end gives a light impact.
- Opening a photo shows shortcuts for **Exposure, Warmth, Curves, and Crop**. RAW originals offer Temperature. Star a tool in the editor to put it on the shortcut strip across projects.
- Swipe up on the shortcuts or tap **All tools** to browse below a fitted preview. Filter by Light, Color, Detail, or Geometry, or search the current collection. Pull the handle to expand. Selecting a tool opens its controls. Switch tools without losing the draft. Use **Edited** to revisit adjustments. Double-tap a value to reset that parameter. **Done** saves the draft as one revision. **Cancel** discards the entire draft. **Export** is at the top right of the editor.
- In **All tools → Color → Color wheels**, select Shadows, Midtones, or Highlights. Drag around the wheel to set hue and away from its center to increase saturation. The sliders set the same values precisely. For example, set shadows to 215° at 18% and highlights to 38° at 12%, then tap **Done** to save both tones together.
- Manual controls, looks, and the Agent use the Rust catalog and recipe engine. **All tools** includes curves, custom LUTs, and grayscale masks. Curves show the input distribution for RGB, red, green, or blue. Switch channels to work on one draft and apply the changes as one revision. Tap **Compare**, drag the divider, then tap again to exit. In Agent, Compare is in the top toolbar. Open **Capture details** and turn on **Show RGB histogram** to inspect the displayed frame.
- In **All tools → Crop & rotate**, rotate or flip the photo, then choose an aspect ratio such as **4:5**. Crop uses the orientation shown in the preview. Tap **Done** to save those changes as one revision, which you can undo or redo together.
- With a numeric tool open, fit the photo and exit **Compare**. Swipe up or down on the photo, then lift on the highlighted parameter. Swipe sideways to change its value. Basic adjustments share one list. Advanced tools offer the numeric parameters in the same category. Tapping the parameter name opens the same choices, and the slider also updates the draft. Try raising Exposure, swiping up to Contrast, and adjusting it. **Reset** resets the selected parameter. **Cancel** discards the group and **Done** saves it in one undoable revision.
- With a look selected, swipe sideways on the photo to change its strength. Hold to see the original and release to resume the preview. Pinch around a detail, or double-tap it for 2× zoom. Dragging a magnified photo pans it. Double-tap again to fit. VoiceOver also offers adjustable zoom and a **Fit photo** action.
- At accessibility text sizes, use the single **Compare** control to toggle the split view. Adjustment names also scale with the system text size.
- Remote Agent requests require a configured model. Reference analysis and text tutorials also work offline. Change the proposal strength, choose individual edits, or apply the group. Opening an adjustment from the proposal details uses the current strength and enabled edits, including in split view. Tap **Done** in the tool to save that draft. Requests capture the photo and base revision. Regenerate stale proposals from the latest edits. Stop preserves the draft text and discards late results.
- Proposal cards track Undo and Redo, including when manual edits are interleaved. Reopening a project resumes its saved recipe and edit history in a new chat session.
- With an accessibility text size, Chat keeps the message field above the keyboard and gives the conversation its own scrolling area. The photo and comparison controls return after you dismiss the keyboard.
- **Undo and Redo** sit at the top of Tools. Each tap or continuous drag is one step, even across tools. Editing after undo clears redo. **Done** saves the group as one revision. Reopen the project to undo by revision.
- **Compare** shows a draggable divider. The left side shows original tones with matching geometry. The right side shows the edit. Dragging the divider leaves parameters unchanged. Tap **Compare** again to exit. Press and hold the image to peek at the original.
- **Curves** uses an 8×8 grid over the channel input histogram. Tap to add a point or drag immediately. Grab it again as often as needed, even across neighboring points. Endpoints move vertically. Double-tap an interior point or select it and tap the trash icon to remove it. Each channel holds up to 32 points, including endpoints. Tap **Compare**, then tap **Done** to save one revision.
- In **Agent**, choose Reference or Before & after above the composer. Tap the field to expand it above the keyboard. Done keeps the draft. Open **Edit steps** to inspect parameter changes and jump to manual controls. Reopening a project restores the local step record without reapplying it.
**Mainland China storefront · development candidate**　Open **Agent → Connect mainland API · BYOK**. Choose a mainland service from DeepSeek, Volcengine Ark, Alibaba Cloud Model Studio, Zhipu or Kimi. Use a personal API key for the fixed endpoint and model. Enter it each time by default, or turn off per-request entry to save it on this iPhone. Provider fees may apply. **Photo settings** drafts an editable request for exposure, tone and white balance suggestions. Review each send and retry. Inspect before and after readings and the local preview. Open **Edit steps** to adjust individual changes before applying or discarding.

By default, send instructions and the edit summary, including statistics, diagnoses and any explicitly attached proposal. For GLM or Kimi, enable **Allow photo previews** and attach an image for this request. Review the recipient, model, instruction and attachment count. The current edit and references total at most three JPEGs, each up to 1024 pixels on the long edge with EXIF and GPS removed. Visible details can still identify people or places. Review or clear metadata for up to 30 successful requests in memory under **Security & Privacy**. Changing regions invalidates pending requests and keeps settings and keys separate.

**Connections and examples on other supported storefronts**

- **Progress and timeouts**　A nonselectable gray line above the composer shows elapsed time and the latest streamed output. Some providers return a complete response without incremental text. The initial limit is 60 seconds. Cancel to keep the draft or choose **Retry with 120 seconds** to resend the request with the same explicitly attached photos. The provider may count both attempts. Re-enter a one-time key for a retry. Subsequent requests return to 60 seconds.
- **Agent examples** include Brighten photo, Blue hour, Backlit portrait, B&W film, Golden hour and Cloud detail. On the rainy street sample, try **Blue hour** to lower highlights, deepen the twilight blues and keep the streetlights warm. For a backlit portrait, lift facial shadows while preserving natural skin tones and the rim light in the hair.
- Open **Agent → Connect API key · BYOK** for the [API directory](../../docs/research/ios-byok.md). Choose the issuing site, enter your API key, confirm the model ID and tap **Save**. Selecting an example before setup opens the connection screen. Review the draft after setup and approve sharing on the first send. For a plan, choose **Agent plans · interactive only**, check [eligibility](../../docs/research/agent-plans.md) and enter the matching plan key.
- Opening Agent checks the configuration and whether a matching Keychain entry exists. It does not retrieve the key or contact a service. A notice identifies incomplete settings or a missing key. Enter a model ID or use **Find models** to query the endpoint without photo data. Use only authorized keys and keep them out of chat and tutorial text. Keys stay in the device Keychain, scoped to the selected profile and endpoint. The first send shows the destination. Summary requests send the intent, recipe and photo summary. A metadata-stripped JPEG accompanies the request only after you attach it and tap Send.
- In **Settings → Agent provider → Allow photo previews**, opt in for the current endpoint and model. This is off by default. Tap the photo icon to attach or remove a preview for this message. Changing models or endpoints resets permission. If the switch is unavailable, use **Find models** to check image input or continue with text summaries.
- **New connections** include Hugging Face, Vercel and OpenCode Console. All three offer public model lookup. Hugging Face accepts inference tokens or device authorization with a registered public Client ID. Never enter a client secret. [Authorization steps](../../docs/guides/ai-providers-and-subscriptions.md)
- **Manual API keys** stay in this iPhone’s Keychain when you tap **Save** in the default mode. Leave the field blank to reuse the saved key, including after switching models at the same provider and endpoint.
- **Stay signed in** by saving the connection. For Hugging Face, tap **Check and save sign-in**. If the service provides a refresh token and expiry, the app renews access on demand. Face ID unlocks local credentials. One-time keys are never saved. Reconnect after revocation or expiry without renewal.
- For OpenRouter, choose its catalog endpoint, tap **Authorize with OpenRouter**, and authorize in the browser. Copy the one-time code into LumaSway, tap **Verify and save** to keep the resulting key in Keychain. [OpenRouter authorization guide](https://openrouter.ai/docs/guides/overview/auth/oauth)
- **Continue from proposal** attaches the selected proposal to your next message. Check the enabled edits in **Edit steps** before sending. If you stop or retry, Chat restores the draft and its proposal as long as that proposal is still staged for the current revision. Retry uses the same sharing permission. Attach a photo preview again if you want to include one.
- When a provider rejects a request or returns an unusable proposal, Chat shows a localized explanation with Settings or Retry where appropriate.
- Export uses the applied recipe and supports JPEG, PNG, WebP, and 16-bit TIFF with sRGB or Display P3. iOS decodes HEIC and supported RAW files for the shared renderer. When full RAW decoding is unavailable, some TIFF-based RAW and Fujifilm RAF files can open from their embedded JPEG. The app labels embedded previews and exports them as sRGB JPEGs up to 1600 px. Projects record the decoder used when importing.
- Choose **Export → Save to Photos** to save a new copy of the applied revision with the current settings. For example, select JPEG, sRGB and Full size for a full-resolution JPEG. Allow adding photos when prompted. File export also works without Photos access.
- Tap **Render export**, then **Save to Files** or **Share**. You can also save the rendered file to Photos. If Photos rejects the format, keep the file or choose JPEG. Tap **Stop export** to cancel rendering. Closing Export or changing the settings releases the temporary file.

**[Key protection and upgrades](../../docs/guides/ai-providers-and-subscriptions.md)**. Choose authentication on every use, a five-minute session or current biometrics only. Save older keys again to upgrade them. You can also enter a key for each request. Tap the shield to review recent activity, lock or delete keys.

## Test

The `LumaSway` scheme runs hosted integration and UI tests. Use simulator signing so the Keychain test can run.

```sh
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
cargo test --locked --workspace
```

`testImportedPresetMaskAndCSPRoundTrip` uses the sample photo with generated XMP, CSP and PNG mask fixtures to check previews, commits, inversion, undo, restoration, redo, cache invalidation, and file integrity. `CaptureInfoTests` covers focus coordinates and canvas transforms. With the RAW samples below, it also verifies camera metering and AF sources.

`LearnLookInputTests` checks orientation, resizing, private metadata removal and cleanup on cancellation. iOS creates sRGB PNGs up to 1600 pixels on the long edge from system-readable images up to 100 MB and 100 megapixels. Each image sent to the shared engine requires a short edge of at least 24 pixels, up to 48 megapixels and 96 MiB. `testBeforeAfterProposalFitsRenderedPhotoAndSavesAfterApplying` uses two renders of the sample photo. `testTutorialSavesOnlySelectedAdjustmentsAtPreviewStrengthForManualEditing` verifies selection at 50% strength, reuse on a second photo and manual refinements.

Tests use the bundled sample JPEG and a [synthetic HEIC](../../fixtures/ios/orientation.heic). Optional cases look for the following inputs under `Documents/LumaSway QA` in the test app container.

- `proraw.dng` is the pinned iPhone 12 Pro ProRAW fixture. Optionally add `olympus.orf` for Olympus E-M10 Mark III coverage. Verify SHA-256 after downloading. [RAW corpus](../../fixtures/raw-corpus.json)
- `provider-url` contains the URL printed by `python3 scripts/test_ios_provider_stub.py`. The loopback substitute checks OpenAI-compatible summary and media requests and Anthropic-compatible model discovery and summary requests. The Anthropic case also accepts the URL through `TEST_RUNNER_IOS_PROVIDER_CATALOG_STUB_URL`. [Provider substitute](../../scripts/test_ios_provider_stub.py)
- `RAW Corpus/` can contain files verified by `python3 scripts/fetch_raw_corpus.py --tier all`. The test reports the staged count and checks the decoder, source classification, original hash and project reopening for each fixture. [Pinned RAW samples](../../fixtures/raw-corpus.json)
- `export-parity.json` contains hashes from the host CLI. Run `cargo build --locked --release -p lumasway-cli`, then `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/export-parity.json`, and stage that manifest in the test app container. The test compares the exported bytes across four formats and both color spaces.

For the 24 MP RAW benchmark, stage the pinned Canon CR3 fixture and run the Release configuration with `-only-testing:LumaSwayTests/EditorPerformanceTests ENABLE_TESTABILITY=YES`. It records import-to-first-frame time, preview p50 and p95, full-resolution TIFF16 export time and test process peak RSS.

To measure consecutive full RAW imports, stage the pinned Canon CR3 and Sony α7C II ARW under `Documents/LumaSway QA/RAW Corpus`. Set `TEST_RUNNER_IOS_QA_RAW_IMPORT_BENCHMARK=1` and run `testRepeatedRAWImportsKeepIndependentFrames`. It imports each photo four times in alternation and removes each project before the next import. It records phase timings, process peak RSS, and preview hashes.

`testCanonWarmComparisonAndCommitPerformance` measures repeatedly switching between an original edit and its preview with the histogram visible, then saving a series of edits. It records the pixel hashes of the compared frames and the final saved preview. [iOS verification](../../docs/planning/ios-verification.md)

`testCanonOriginalBeforeAndResultPerformance` cycles through three distinct frames with the histogram visible after warming the comparison cache. It records median and p95 request-to-frame time and checks that clearing the cache reproduces the same pixels and histograms. [Three-way comparison measurements](../../docs/planning/ios-verification.md#三种画面的连续对比--switching-between-three-comparison-frames)

`testLargeLUTComparisonAndSliderPerformance` uses the bundled JPEG and generates a 65³ `.cube` file. It times 20 warm comparisons and 20 distinct slider positions in Release, compares the pixels and histograms, and checks that replacing or removing the LUT invalidates cached results. [Large LUT measurements](../../docs/planning/ios-verification.md#大型-lut-的对比与拖动--large-lut-comparison-and-scrubbing)

Set `TEST_RUNNER_IOS_QA_SCRUB_PHASES=1` and run `testManualScrubRenderPhasesPerformance` to measure 32 warmed exposure changes on the bundled JPEG at a 768 px preview size. The test records recipe preparation, rendering with and without the histogram, and final image and statistics hashes for comparison across builds.

The shared renderer combines linear adjustments and display conversion in a single pixel pass while spatial detail controls are inactive. [Single-pass render verification](../../docs/planning/ios-verification.md#preview-pass-fusion)

`testCanonCurveHistogramPerformance` uses the same 24 MP CR3 to measure repeat requests for the master curve input and the input shared by the red, green, and blue curves. It records the first calculation separately and verifies identical distributions after memory is cleared. [Curve histogram measurements](../../docs/planning/ios-verification.md#曲线直方图复用--reusing-curve-histograms)

The opt-in Files UI tests use new, empty folders in the simulator’s **On My iPhone** location. Pass their paths to the test runner as `IOS_QA_EXPORT_FOLDER` and `IOS_QA_PROJECT_COPY_FOLDER`. For the JPEG case, use `lumasway project create` with the bundled `rainy-street.jpg`, export the unedited project as a full-size sRGB JPEG at quality 92, then pass the file’s SHA-256 as `IOS_QA_EXPORT_SHA256`. The UI test compares the actual saved file with that reference and checks it again after relaunch. The project test saves and reopens an edited `.photoproj` through Files and checks the original, the saved revision and subsequent independent edits. [Files verification](../../docs/planning/ios-verification.md)

`testLongHistoryKeepsTheFirstFrameAndPagesEveryRevision` uses the bundled JPEG and 6,500 revisions to measure saving and retrying a saved edit. It also verifies that the history pages, saved preview, and original photo are intact. The editor prepares the request index in the background for editable projects with at least 512 revisions. [Long-history measurements](../../docs/planning/ios-verification.md#保存长历史项目--saving-projects-with-long-histories)

The same test times undo and redo with an applied Agent proposal, checks the card while stepping into older edits, and covers changes written by another project handle. [Agent undo and redo measurements](../../docs/planning/ios-verification.md#长历史项目的-agent-撤销和重做--agent-undo-and-redo-with-long-histories)

It also measures saving a new adjustment after undo or redo, compares the rendered preview and checks that repeating the save returns its original revision. [Save-after-undo measurements](../../docs/planning/ios-verification.md#撤销或重做后保存新编辑--saving-edits-after-undo-or-redo)

`testOpeningRecentlyImportedCanonProject` measures opening the latest library import with and without its retained RAW session. It verifies the original hash, decoded source type, editor preview dimensions and matching preview pixels across both runs. [iOS verification](../../docs/planning/ios-verification.md)

For accessibility layout tests, use `xcrun simctl ui <device> content_size accessibility-extra-extra-extra-large` and set `TEST_RUNNER_IOS_ACCESSIBILITY_WORKFLOW=1`. Run `testLibraryImportControlsAtAccessibilityTextSize` and `testChineseCameraReceiverAtAccessibilityTextSize` for the library and camera entry. The two `EditorUITests` methods ending in `AgentWorkflowAtAccessibilityTextSize` use the software keyboard with the English and Simplified Chinese interfaces and check the Send and Apply touch regions, proposal comparison, and a saved manual adjustment. Set `TEST_RUNNER_IOS_ACCESSIBILITY_AUDIT=1` and run the two `PrimaryScreensAccessibilityAudit` methods to record Apple's audit findings for Projects, Camera import, Adjust, and an Agent proposal.

For `testColdRecentRAWShowsSavedThumbnailAndCancels`, stage a large RAW project with its saved thumbnail as the latest project on a dedicated simulator. Set `TEST_RUNNER_IOS_QA_COLD_RAW_PROJECT` to the photo name shown in Recents. To run `testRecentRAWFromNewerIOSShowsLocalizedDecoderGuidance`, put a project with an unavailable RAW decoder among the visible older recent projects and set `TEST_RUNNER_IOS_QA_INCOMPATIBLE_RAW_PROJECT` to that photo name.

For the retry interface test, run the substitute on port 11434 and set `TEST_RUNNER_PROVIDER_RECOVERY_UI=1`. Run `LumaSwayUITests/ProviderRecoveryUITests` on a dedicated simulator since the test sets up a custom loopback endpoint and enters a synthetic key at each confirmation.

`CameraImportTests` exercises active and passive FTP over loopback with the bundled JPEG and pinned RAW fixtures. `AgentQualityTests` runs 20 bilingual prompts through the built-in advisor and checks proposals, rendering, commits, and source hashes. [Bilingual cases](../../fixtures/ios/agent-quality-cases.json)

Run `LumaSwayUITests/CameraTransferUITests` on a dedicated simulator with `TEST_RUNNER_CAMERA_IMPORT_UI=1`. It starts the receiver through the UI, sends a JPEG, and verifies that only selected receipts become projects. Set `TEST_RUNNER_CAMERA_IMPORT_ARW_PATH` to the absolute path of the pinned Sony sample to include a two-photo JPEG and RAW import. The simulator test uses loopback by default. Set `TEST_RUNNER_CAMERA_IMPORT_LAN=1` to exercise the displayed Wi-Fi address on a simulator host that allows inbound connections to that address. Set `TEST_RUNNER_CAMERA_IMPORT_ACTIVE_UI=1` to retest the successful transfers using active FTP. For the mid-batch Stop test, stage the pinned Canon CR3 beside the Sony ARW. To measure Sony import, stage both Sony files from the RAW corpus in the test app and run `CameraImportTests/testSonyCameraImportPerformance` in Release with `ENABLE_TESTABILITY=YES`. The output includes FTP acknowledgement, receipt, preparation, confirmation and first editable frame times.

For a physical Wi-Fi receiver test, join the same Wi-Fi on the Mac and iPhone, pair the iPhone with Xcode, and stage the pinned Sony α7C II ARW in the test app’s RAW corpus. Generate a ticket with `uuidgen` and start the Mac sender with `--device`, `--ticket`, and `--raw`. Run `LumaSwayTests/CameraImportTests/testPhysicalWiFiReceiverWithExternalSender` on the iPhone with the same UUID in `TEST_RUNNER_CAMERA_LAN_TICKET`. Xcode’s device connection reads the temporary test session. Photos travel over Wi-Fi. Pass `--active` to test `PORT` and `EPRT`. [Mac sender](../../scripts/test_ios_camera_lan.py)

To stage all pinned RAW samples over the tested Wi-Fi receiver, set `TEST_RUNNER_CAMERA_LAN_STAGE_RAW_CORPUS=1` for the same hosted XCTest and pass `--raw-corpus` with the fixture directory to the Mac sender. The test verifies the names and SHA-256 hashes before writing to `Documents/LumaSway QA/RAW Corpus` on the iPhone.

## Agent provider quality review

[Agent controls](../../docs/guides/ai-providers-and-subscriptions.md) · [Test results](../../docs/planning/ios-verification.md#agent-control-coverage)

Start `python3 scripts/test_ios_provider_stub.py`, pass its URL in `TEST_RUNNER_AGENT_QA_STUB_URL` and run `AgentQualityTests/testEveryApplicableAgentControl`. To cover full RAW, stage the pinned `arw-sony-a7c2-aps-c.arw` in the dedicated simulator app’s `Documents/LumaSway QA/` and set `TEST_RUNNER_AGENT_QA_RAW=1`. The loopback test checks the actual prompt against the catalog, half-strength rendering, commit, export, undo and redo.

In Agent settings on a dedicated simulator, select the provider preset and save the key in the app. Use the preset endpoint and an explicit text-capable model. Run `AgentQualityTests/testProviderQualityReadiness` with `TEST_RUNNER_AGENT_QA_PREFLIGHT=1` to check the four preset Keychain slots locally. The preflight makes no provider requests and reports key presence only.

Run `AgentQualityTests/testBilingualProviderQualityCases` with `TEST_RUNNER_AGENT_QA_PROFILE` set to `glm`, `deepseek`, `minimax`, or `kimi`, and `TEST_RUNNER_AGENT_QA_MODEL` set to the chosen model ID. Pass `ENABLE_TESTABILITY=YES` for Release. The test sends 20 fixed summary-only requests using the bundled sample photo and the per-request approval path. To rehearse locally, start `scripts/test_ios_provider_stub.py`, select `TEST_RUNNER_AGENT_QA_PROFILE=ollama`, and pass the printed loopback URL in `TEST_RUNNER_AGENT_QA_STUB_URL`.

For a real local model on a simulator, set `TEST_RUNNER_AGENT_QA_PROFILE=lmstudio`, `TEST_RUNNER_AGENT_QA_LOCAL_URL` to the loopback OpenAI-compatible endpoint, and `TEST_RUNNER_AGENT_QA_MODEL` to its model ID. This mode uses the same 20 cases and labels the report as local inference. Set `TEST_RUNNER_AGENT_QA_REPLAY=1` when feeding recorded replies to compare engine behavior. Run `AgentQualityTests/testLocalInferenceStopAndRetry` against the live local model to verify that Stop keeps the draft, a manual edit can be committed, and a newly approved retry starts at the new revision.

For photo attachments, run `AgentQualityTests/testBilingualLocalVisionWithApprovedPreview` with `TEST_RUNNER_AGENT_QA_LOCAL_VISION=1` and the same loopback URL and model variables. Use a model that accepts images. The two monochrome cases verify that revoking consent prevents a send, approval attaches the preview once, and applying the rendered proposal preserves the bundled original. [Local vision evidence](../../docs/planning/ios-verification.md#本地视觉模型与附图授权--local-vision-and-photo-approval)

Read the `AGENT QUALITY REVIEW` run ID from the test log. Use that directory under `Documents/LumaSway QA/Agent Reviews` in the simulator app data container as `--run` for `python3 scripts/package_ios_agent_review.py --run <directory> --out <new-output-directory>`. View `index.html` and record `pass` or `fail` for each case in `photography-review.csv`. Run the packager again with `--review <filled-csv>` and a new output directory to include those decisions. For each live provider, the project requires 20 mechanically valid cases and at least 18 photographic confirmations from a completed review. The substitute report provides workflow evidence.

See the [iOS verification record](../../docs/planning/ios-verification.md) for separate build, fixture, substitute, and physical-device evidence.

On other supported storefronts, a successful first send with a saved key remembers approval for the selected destination, model and preview permission. For an AI service on another device on your local network, choose a custom provider, enter an HTTPS endpoint trusted by your iPhone, and allow local network access if iOS prompts you. The app includes an offline privacy policy in Settings. See the [App Store release folder](Release/README.md) for localized listing materials and Mainland China preparation.
