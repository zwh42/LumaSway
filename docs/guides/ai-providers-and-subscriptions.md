# Models, subscriptions and external agents in LumaSway

[简体中文](ai-providers-and-subscriptions.zh-CN.md) · [Back to README](../../README.md) · [Provider catalog](../../knowledge/provider-catalog.json) · [Integration and authorization research](../research/agent-integrations.md)

**Catalog `2026.12.15`** covers Mac, iOS, the `lumasway` CLI and the shared Rust engine. Choose which app should hold the account, then decide whether to share a photo with a model.

## Choose a connection

In the [Mac App Store edition](../../distribution/mac-app-store/README.md), open the sample, press ⌘L and try “lift the shadows”. The advisor uses local rules and image statistics. It does not request an API key or connect to a server. External model and CLI instructions below apply to the direct-download Mac build.

| Goal | Option | Where the data goes |
| --- | --- | --- |
| Try adjustments, compare two exports or follow written steps offline | Built-in advisor `mock`, Before & After, Tutorial | LumaSway works on device without sign-in or a model download. |
| Use a model installed on this computer | Ollama or LM Studio | LumaSway contacts a loopback service. Check whether the runtime or model forwards requests to a cloud service. |
| Ask a model directly from LumaSway | A separate platform API key, OpenRouter authorization or a compatible endpoint you can use | The default request includes text, settings and a photo summary. Choose whether to attach a preview for each request. |
| Stay in an existing agent | Have the host launch restricted MCP or ACP, then paste a proposal on Mac | The host manages its account and decides what context to send to its model. LumaSway supplies local tools. |

**Existing subscriptions and Coding Plans.** The catalog has 29 active profiles and 15 `externalAgentOnly` advisories. Five community OAuth entries and seven Coding Plan entries have been retired. LumaSway no longer signs in under another client’s identity, exchanges subscription credentials or uses those subscriptions as general inference services. Platform APIs require separate authorization and may be billed separately. Only use tools in a host when the account, product, region and task allow it. Installing CC Switch or speaking a compatible protocol does not grant subscription rights. [Provider-specific research and official sources](../research/agent-integrations.md)

Upgrading preserves existing local credentials. Retired profiles cannot start new requests. To remove an old CLI credential, run `lumasway auth logout --profile OLD_ID --json` with the former profile ID. This clears the corresponding local store entry only. Manage system Keychain items, environment variables and server-side authorizations separately.

## Start on Mac

1. In the darkroom, press **⌘L** to open the Agent robot. Under **No model connected** or **Local server not verified**, choose **Connect**. You can also press **⌘,** for **Connect AI Model**, then choose **Connection options**.
2. For local inference, start the compatible server in [Ollama](https://docs.ollama.com/api/openai-compatibility) or [LM Studio](https://lmstudio.ai/docs/developer/openai-compat) and load a model. Check its ID. For a remote model, confirm the provider, region and request address before entering an API key. Use the dedicated key field and omit the `Bearer` prefix.
3. **Test Connection** and model discovery contact the selected endpoint without a photo. Some services lack a models endpoint. A connection test can fall back to a short text request that may count toward usage. Enter a model ID manually if needed. Vision labels come from provider data or model name inference. Confirm the selected model’s actual capabilities.
4. Describe the adjustment, check the recipient and attachment setting, then send. Review individual edits, adjust strength and preview the proposal. Click **Save Preset** to reuse it, or click **Apply** and continue with the corresponding manual controls. [Presets, masks and learning exercises](portable-looks.md)

**OpenRouter** supports an API key or browser authorization. Its [PKCE flow](https://openrouter.ai/docs/guides/overview/auth/oauth) issues a user-scoped API key. Mac browser sign-in and the CLI use local callbacks. The CLI also accepts a manually pasted callback result. Check the account, model and upstream routing providers. To revoke access after deleting a local key, also manage it at the provider.

## iPhone build configurations

AppStoreBYOK 0.1.1 (17) limits external connections to 14 fixed endpoints and eligible adult users. Development builds have a broader catalog. Try “moonshot global”, “智谱” or “guiji”. Space-separated words can match different fields. Enter credentials only in the secure field. Format hints run on device. Switching providers requires a new check of the destination and eligibility. Model search filters the fetched list locally.

On iOS, provider requests and OpenRouter authorization use Apple Security.framework for TLS and trust evaluation. HTTPS fails closed if the native connector cannot initialize. Mac and CLI builds retain their existing Rust TLS stack.

- `AppStore`, mainland China and unknown storefronts disable external Agent access. Manual editing, [presets](../../knowledge/grading-styles.json) and learning a look need no key. iPhone no longer offers a built-in advisor.
- `Debug`, `Release` and `AppStoreBYOK` offer [Agent → Connect API key · BYOK](../research/ios-byok.md) on eligible storefronts. Choose the issuer and region, supply a key and model, or authorize OpenRouter. Opening Agent only checks settings and the corresponding Keychain entry. Examples draft editable text. Every send requires review, and previews are opt-in.
- Check the actual submission build and regional requirements separately from development capabilities. LumaSway sells no provider credits and keeps checkout prompts out of credential entry. [Apple’s China mainland compliance information](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/)

## Connect an existing agent via CC Switch, MCP or ACP

**Start with catalog-only mode.** On Mac, choose **Connection options → CC Switch / MCP → Copy config**, or run the command below. The bundled absolute path works even if the host has a different PATH.

```sh
/Applications/LumaSway.app/Contents/Helpers/lumasway mcp --print-config
```

The `mcpServers.lumasway` entry contains only the absolute path of the running executable and `["mcp","--catalog-only"]` arguments. Alternatively, run `lumasway mcp --print-config`. Leave out credentials and the shell environment. In [CC Switch](https://github.com/farion1231/cc-switch), add a custom server in the MCP panel, enter the command and arguments as required by the form and enable sync only for the intended host. You make that change on the host side. LumaSway does not read the CC Switch credential database, edit its configuration or launch other agents.

The host launches the [MCP stdio](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports) process. `--catalog-only` exposes just `list_controls`, `list_presets` and `parse_tutorial` using embedded data and inline Chinese or English text. It has no tools for reading photos, projects or credentials. Tutorials accept up to 16 KiB of UTF-8 text. The optional `raw` flag defaults to `false`. Set it to `true` for RAW targets. Test discovery and text parsing locally.

```sh
lumasway mcp --catalog-only <<'MCP'
{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}
{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"parse_tutorial","arguments":{"text":"Exposure +0.3, Highlights -25","lang":"en","raw":false}}}
MCP
```

**Reserve full MCP for trusted environments.** Plain `lumasway mcp` can access files, inspect photos, modify projects, copy files and export. Restrict access to approved directories and operations. Check the host’s tool approval and data sharing settings. Pass `dryRun:true` to `apply_plan` to review changes before committing. The app’s preview setting cannot protect files exposed to an external host. That host may send paths, arguments or results to a model. [Full commands and tools](../../skills/lumasway/SKILL.md)

**ACP handles written steps only.** Copy the configuration under **Connection options → ACP** and merge it as required by the host. In a host supporting [ACP v1 stdio](https://agentclientprotocol.com/protocol/v1/transports), set the executable to the local `lumasway` and arguments to `["acp"]`. Send `initialize`, `session/new` (an absolute `cwd` and an empty `mcpServers` array) and `session/prompt`, in order. This subset handles inline English or Chinese tutorials up to 16 KiB and targets rendered RGB photos. It does not access the session directory or model credentials, call external tools or accept pictures, resource links or files. Read the text content in `session/update`.

**Bring the result into LumaSway.** Open the target photo on Mac and resolve any current preview. Under **Connection options → Import proposal**, paste plain JSON containing an `operations` array. Remove Markdown fences, protocol envelopes and commentary. The 64 KiB limit applies to the entire input. Use one `set` or `reset` per control. Crops, flips, point colors, local layers, repairs, frames and export EXIF are supported. For a LUT or mask, import it first and paste its project SHA-256 reference. Pasting a proposal cannot load external files. This example sets exposure to +0.3 EV.

```json
{"operations":[{"op":"set","id":"light.exposure","value":0.3}]}
```

Click **Validate and preview**, review the adjustments and choose Apply or Discard. Pasting a proposal does not automatically send a photo to an external agent or commit an edit.

## Asking the agent for edits

Choose a provider on Mac or iPhone, or run `ai plan` in the CLI. Suggestions depend on input type, imported assets and control locks. JPEG and embedded previews use relative warmth. Full RAW uses Kelvin. See `lumasway schema --json` or MCP `list_controls`. The offline advisor understands a subset of requests through built-in rules.

- Try “Enable local layer 2 with a radial mask at (0.4, 0.6), radius 0.25 and exposure +0.35 EV. Leave global exposure unchanged.” Use normalized coordinates from the oriented image’s top left before cropping. For repair, specify the clean sample and the defect separately.
- “Add a little film halation around the lights” targets `film.halation` for a warm fringe along bright edges. “Only adjust bloom” targets `film.bloom` for diffuse light around highlights.
- Try “Select sRGB (180, 90, 45) in point color 1 and raise chroma by 10” or “Invert imported mask 1.” Mask numbers start at 1 and resolve locally. For export EXIF, explicitly mention EXIF and provide the values. Review the full replacement of export tags before applying.
- Full MCP `preview_plan` takes `project`, `plan`, a new PNG or JPEG path `out` outside the project, optional `strength` (0 to 1) and `maxEdge` (1 to 8000, default 1600). Catalog-only mode has no project access.

[GLM test results and reproduction steps](../planning/ios-verification.md#agent-control-coverage)

## Available profiles

In `lumasway provider list --json`, `providers` contains this build’s available profiles, `savedProfiles` contains saved connections and `advisories` contains guidance only. Consult the [catalog](../../knowledge/provider-catalog.json) for endpoints and model defaults. A profile entry does not establish account access to a model.

| Profile ID | Method or CLI environment variable |
| --- | --- |
| `mock` | Built-in offline advisor |
| `ollama`, `lmstudio` | Loopback, default ports 11434 and 1234 respectively |
| `openrouter` | PKCE or `OPENROUTER_API_KEY` |
| `openai`, `anthropic`, `gemini` | `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY` |
| `glm`, `deepseek`, `minimax` | `GLM_API_KEY`, `DEEPSEEK_API_KEY`, `MINIMAX_API_KEY` |
| `kimi`, `kimi-global` | `KIMI_API_KEY`, `MOONSHOT_GLOBAL_API_KEY` |
| `siliconflow`, `groq`, `xai` | `SILICONFLOW_API_KEY`, `GROQ_API_KEY`, `XAI_API_KEY` |
| `zai`, `minimax-global`, `siliconflow-global` | `ZAI_API_KEY`, `MINIMAX_GLOBAL_API_KEY`, `SILICONFLOW_GLOBAL_API_KEY` |
| `bailian`, `bailian-sg`, `volcengine` | `DASHSCOPE_API_KEY`, `DASHSCOPE_SG_API_KEY`, `ARK_API_KEY` |
| `hunyuan`, `qianfan`, `mistral` | `HUNYUAN_API_KEY`, `QIANFAN_API_KEY`, `MISTRAL_API_KEY` |
| `together`, `fireworks`, `cerebras` | `TOGETHER_API_KEY`, `FIREWORKS_API_KEY`, `CEREBRAS_API_KEY` |
| `custom`, `custom-anthropic` | Connection-specific key or named environment variable |

Check the requirements for your chosen service, such as [OpenAI API supported regions](https://developers.openai.com/api/docs/supported-countries) or [Anthropic’s commercial terms](https://www.anthropic.com/legal/commercial-terms). Before sharing client photos, review the data use and retention policies of the processors involved. See [Groq’s data guide](https://console.groq.com/docs/your-data) and [OpenRouter’s routing and data collection guide](https://openrouter.ai/docs/guides/privacy/data-collection).

Review the [Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms) before using that provider. Check the minimum age of 18, available regions, professional or business developer use and limits on access by minors. Only paid services may be used to provide API clients to users in the EEA, Switzerland or the UK. Keep personal, sensitive and confidential information out of unpaid services.

## CLI workflows

Try the offline advisor on an existing `scene.photoproj`. The commands below inspect local state, probe local servers and generate a proposal and preview. Use new output filenames.

```sh
lumasway provider list --json
lumasway auth status --json
lumasway provider local --json
lumasway ai plan --project scene.photoproj --profile mock \
  --prompt "Recover the highlights" --out candidate.json --json
lumasway preview --project scene.photoproj --plan candidate.json --strength 0.7 --out trial.png --json
```

With a provider-specific environment variable configured, you can select its profile directly. To store the key locally as well, use stdin in a shell with command tracing disabled. Keep literal keys out of shell history. The second and subsequent commands contact the provider, require separate API access and may incur charges.

```sh
printf '%s' "$OPENAI_API_KEY" | lumasway auth login --profile openai --api-key-stdin --json
lumasway provider models --profile openai --json
lumasway provider test --profile openai --json
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode summary --prompt "Recover the highlights" --json
```

To authorize with OpenRouter, run `lumasway auth login --profile openrouter`. If a local callback is unavailable, add `--manual --no-browser` and paste the authorization result only into the terminal that initiated the request. Use `lumasway auth logout --profile openrouter --json` to remove its local record.

**Custom connections.** Select `custom` for OpenAI Chat Completions or `custom-anthropic` for Anthropic Messages. Check the resolved `/chat/completions` or `/v1/messages` request path. Append `#` to retain an exact request URL. Remote endpoints require HTTPS. HTTP is limited to loopback. Omit credentials, query strings and fragments. Built-in services use fixed endpoints and retired subscription routes cannot be restored as custom connections.

Replace the example address and model below with authorized values. `--credential-env` saves just the variable name. Assign a separate variable to each connection. Alternatively, use `--api-key-stdin` for a connection-specific stored key.

```sh
lumasway provider profile save --name work-gateway --provider custom \
  --base-url https://gateway.example.com/v1 --model example-model \
  --credential-env MY_GW_KEY --json
lumasway provider profile list --json
```

Select it using `--profile work-gateway`. For a new endpoint, create a separate connection and assign its key. Legacy unnamed custom connections pair `LUMASWAY_BASE_URL` with `LUMASWAY_API_KEY`. Use `lumasway provider profile delete --name work-gateway --json` to remove the saved connection and its dedicated key.

## Data sent and credential handling

- **Summary mode** includes your request, grading parameters, histogram, luminance percentiles, highlight and shadow clipping ratios and available color analysis. Models may also receive local settings, point color samples, available controls, styles, LUT hashes, mask numbers and inversion state. Existing export EXIF, mask hashes, asset filenames, titles and paths stay local. Information you type into prompts and tutorials is sent.
- **Images** require a separate choice for each request. The CLI requires `--input-mode preview --allow-media-to PROFILE` with the name used in `--profile`. Explicit consent is also required for `--reference`. The JPEG preview has a maximum long edge of 1024 pixels and omits EXIF/GPS. Faces and locations may still be recognizable. The photo pair used for on-device fitting stays out of the refinement draft.
- **Requests and logs.** Requests go to the selected service. System proxies, gateways, aggregators and upstream model providers may also handle data. Built-in local runtimes connect directly to loopback without authentication headers. The CLI’s `--stream` writes model output to stderr, `--json` returns the final result on stdout and `--out` can save the validated plan. Consider the sensitivity of terminal logs, streamed text and saved plans.
- **Keychain.** Manually entered Mac keys are scoped by provider and endpoint. Tests, discovery and requests can reuse a session copy. Locking the screen, sleeping, switching users or quitting clears that copy. After updating an ad hoc signed build, macOS may ask for the login password again. Set `LUMASWAY_CODESIGN_IDENTITY` for a stable [signing identity](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/). The iOS Keychain entries disable iCloud sync.
- **Local credential file.** CLI credentials and Mac browser sign-in use the Rust credential store at `~/.config/lumasway/auth.json` by default. Override the location with `LUMASWAY_AUTH_FILE` or `XDG_CONFIG_HOME`. Unix files are created with `0600` permissions and replaced atomically. These permissions cannot isolate other programs running as the same user. Keep credentials out of photo projects, diagnostic archives, MCP configuration and chats.

## Maintenance and verification

Rust embeds the [catalog](../../knowledge/provider-catalog.json) at build time. Provider settings, authentication and request protocols have separate implementations. The interface supports endpoint previews, named connections, key checks, model capability inference and usage information. Token usage reported by models is indicative only.

Every 30 days and whenever provider policies change, review official documentation, model IDs, authorization methods, endpoints and allowed uses. Update `catalogVersion`, `lastReviewed` and each verified entry’s `lastVerified` date. Keep services with unconfirmed authorization as advisories. Update both language versions of this guide and the verification records.

```sh
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
cargo test --workspace
```

Optionally run `python3 scripts/verify_provider_catalog.py --check-live` to probe public endpoints without provider credentials. Record static checks, loopback fixtures, simulator results, real-account tests and preview transfers separately. Connectivity or a passing loopback test cannot establish account authorization. [Loopback verification](../planning/ios-verification.md#loopback-credential-fixture) · [Mac verification](../planning/macos-ui-verification.md)
