# LumaSway for iOS

[简体中文](README.zh-CN.md) · [Interaction design](../../docs/planning/ios-app-design.md)

Looks, manual adjustments, and Agent chat share one canvas. Imports from Photos and Files create local `.photoproj` projects and retain the original bytes. Recent projects show their last applied image and reopen with editable history, undo, and redo.

Use **Cancel** while a photo is opening to return to the library. If opening fails, **Retry** repeats the original selection.

## Import from a Wi‑Fi camera

1. Put the iPhone and a camera with FTP sending on the same trusted Wi‑Fi network. In the LumaSway library, open **More import options → From camera → Start Wi-Fi receiver**.
2. On Sony α7C II, go to **Network → FTP Transfer → FTP Transfer Func. → Server Setting**. Enter the host, port, user, and session password shown in LumaSway. Use passive mode, the root folder, and Secure Protocol Off. The session uses unencrypted FTP. Keep the LumaSway screen open while sending. [Sony α7C II FTP setup](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/FTP_server_registration.html)
3. Turn on **FTP Function** and set the RAW+JPEG transfer target. In **FTP Transfer**, press **Fn** at the selection step to pick individual photos. In LumaSway, select received files and import them into **Recent projects**. A RAW+JPEG pair appears as two files. Closing the camera sheet discards unimported receipts. [Sony batch selection](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/batch_transfer.html) · [Sony file-type settings](https://helpguide.sony.net/di/ftp_2360/v1/en/contents/target_file_setting.html)

The receiver uses the standard passive FTP workflow. Sony α7C II is the first hardware target. Nikon Z8, Canon EOS R5 Mark II, and Fujifilm X‑H2S with the FT‑XH transmitter are documented candidates for future hardware validation. [Nikon](https://onlinemanual.nikonimglib.com/z8/en/nwm_connect_to_ftp_server_354.html) · [Canon](https://cam.start.canon/en/C017/manual/html/UG-06_Network_0060.html) · [Fujifilm](https://fujifilm-dsc.com/en/manual/x-h2s_connection/overview_usage/ftp_upload/index.html)

## Run in an iPhone simulator

Use Apple Silicon, Xcode with an iOS SDK and simulator, XcodeGen, and a Rust toolchain with the iOS standard libraries. The minimum deployment target is iOS 18.

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
xcodegen generate --spec Apps/iOS/project.yml
open Apps/iOS/LumaSway.xcodeproj
```

Select the `LumaSway` scheme in Xcode. The build phase compiles the Rust static library. For an isolated Rust toolchain, set `LUMASWAY_RUST_BIN` in the Xcode build environment to the directory that contains `cargo` and `rustc`. A physical-device run also requires Apple Development signing and a device connection.

## Edit and export

- Manual controls, looks, and the Agent use the Rust catalog and recipe engine. The Pro tools include curves, crop, rotation, and `.cube` LUTs. Curves show the input distribution for RGB, red, green, or blue. Switch channels to work on one draft and apply the changes as one revision. Use the separate canvas histogram and comparison row to inspect the displayed frame.
- Hold the canvas to see the original, then release to return to the selected comparison. At fit scale, drag horizontally while a single numeric adjustment is open to change its draft. Tap **Done** to save the draft in one revision. Double-tap to switch between fit and 2×. Pinch to zoom and drag to pan the enlarged photo. The canvas offers adjustable zoom and a **Fit photo** action for VoiceOver.
- Chat starts with a local photo advisor. Change the proposal strength, choose individual edits, apply the group, or open an adjustment from a proposal. Requests capture the photo and base revision. Regenerate stale proposals from the latest edits. Stop preserves the draft text and discards late results.
- Settings support OpenAI-compatible providers. Enter a model ID or use `/models` discovery. Keys stay in the device Keychain. The composer shows the destination. Summary requests send the intent, recipe, and image summary. An explicitly attached, metadata-stripped JPEG preview accompanies only that request.
- When a provider rejects a request or returns an unusable proposal, Chat keeps the draft and shows a localized explanation with Settings or Retry where appropriate. Retry opens a new consent sheet. Attach a preview again if you want to include one in the new request.
- Export uses the applied recipe and supports JPEG, PNG, WebP, and 16-bit TIFF with sRGB or Display P3. iOS decodes HEIC and supported RAW files for the shared renderer. When full RAW decoding is unavailable, some TIFF-based RAW and Fujifilm RAF files can open from their embedded JPEG. The app labels embedded previews and exports them as sRGB JPEGs up to 1600 px. Projects record the decoder used when importing.

## Test

The `LumaSway` scheme runs hosted integration and UI tests. Use simulator signing so the Keychain test can run.

```sh
xcodebuild -project Apps/iOS/LumaSway.xcodeproj -scheme LumaSway \
  -destination 'platform=iOS Simulator,name=iPhone 17e' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
cargo test --locked --workspace
```

Tests use the bundled sample JPEG and a [synthetic HEIC](../../fixtures/ios/orientation.heic). Optional cases look for the following inputs under `Documents/LumaSway QA` in the test app container.

- `proraw.dng` is the pinned iPhone 12 Pro ProRAW fixture. Optionally add `olympus.orf` for Olympus E-M10 Mark III coverage. Verify SHA-256 after downloading. [RAW corpus](../../fixtures/raw-corpus.json)
- `provider-url` contains the URL printed by `python3 scripts/test_ios_provider_stub.py`. The substitute listens on loopback and checks both the summary and explicit image payloads. [Provider substitute](../../scripts/test_ios_provider_stub.py)
- `RAW Corpus/` can contain files verified by `python3 scripts/fetch_raw_corpus.py --tier all`. The test reports the staged count and checks the decoder, source classification, original hash and project reopening for each fixture. [Pinned RAW samples](../../fixtures/raw-corpus.json)
- `export-parity.json` contains hashes from the host CLI. Run `cargo build --locked --release -p lumasway-cli`, then `python3 scripts/prepare_ios_export_parity.py --out target/ios-verification/export-parity.json`, and stage that manifest in the test app container. The test compares the exported bytes across four formats and both color spaces.

For the 24 MP RAW benchmark, stage the pinned Canon CR3 fixture and run the Release configuration with `-only-testing:LumaSwayTests/EditorPerformanceTests ENABLE_TESTABILITY=YES`. It records import-to-first-frame time, preview p50 and p95, full-resolution TIFF16 export time and test process peak RSS.

For the retry interface test, run the substitute on port 11434 and set `TEST_RUNNER_PROVIDER_RECOVERY_UI=1`. Run `LumaSwayUITests/ProviderRecoveryUITests` on a dedicated simulator since the test selects the Ollama preset in Settings.

`CameraImportTests` sends the bundled JPEG and the corpus Sony α7C II ARW over loopback using a passive FTP client. `AgentQualityTests` runs 20 bilingual prompts through the built-in advisor and checks proposals, rendering, commits, and source hashes. [Bilingual cases](../../fixtures/ios/agent-quality-cases.json)

Run `LumaSwayUITests/CameraTransferUITests` on a dedicated simulator with `TEST_RUNNER_CAMERA_IMPORT_UI=1`. It starts the receiver through the UI, sends a JPEG, and verifies that only selected receipts become projects. Set `TEST_RUNNER_CAMERA_IMPORT_ARW_PATH` to the absolute path of the pinned Sony sample to include a two-photo JPEG and RAW import. The simulator test uses loopback by default. Set `TEST_RUNNER_CAMERA_IMPORT_LAN=1` to exercise the displayed Wi-Fi address on a simulator host that allows inbound connections to that address.

## Agent provider quality review

In Agent settings on a dedicated simulator, select the provider preset and save the key in the app. Use the preset endpoint and an explicit text-capable model. Run `AgentQualityTests/testProviderQualityReadiness` with `TEST_RUNNER_AGENT_QA_PREFLIGHT=1` to check the four preset Keychain slots locally. The preflight makes no provider requests and reports key presence only.

Run `AgentQualityTests/testBilingualProviderQualityCases` with `TEST_RUNNER_AGENT_QA_PROFILE` set to `glm`, `deepseek`, `minimax`, or `kimi`, and `TEST_RUNNER_AGENT_QA_MODEL` set to the chosen model ID. Pass `ENABLE_TESTABILITY=YES` for Release. The test sends 20 fixed summary-only requests using the bundled sample photo and the per-request approval path. To rehearse locally, start `scripts/test_ios_provider_stub.py`, select `TEST_RUNNER_AGENT_QA_PROFILE=ollama`, and pass the printed loopback URL in `TEST_RUNNER_AGENT_QA_STUB_URL`.

Read the `AGENT QUALITY REVIEW` run ID from the test log. Use that directory under `Documents/LumaSway QA/Agent Reviews` in the simulator app data container as `--run` for `python3 scripts/package_ios_agent_review.py --run <directory> --out <new-output-directory>`. View `index.html` and record `pass` or `fail` for each case in `photography-review.csv`. Run the packager again with `--review <filled-csv>` and a new output directory to include those decisions. For each live provider, the project requires 20 mechanically valid cases and at least 18 photographic confirmations from a completed review. The substitute report provides workflow evidence.

See the [iOS verification record](../../docs/planning/ios-verification.md) for separate build, fixture, substitute, and physical-device evidence.

The optional external Agent asks for consent for each photo-related request. The app includes an offline privacy policy in Settings. See the [App Store release folder](Release/README.md) for localized listing materials and Mainland China preparation.
