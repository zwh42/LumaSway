# Models, subscriptions and external agents in LumaSway

[Proposal checks and targeted refinement](proposal-review.md) · Mark protection points, compare measured strengths and draft a refinement on Mac and iPhone.

[简体中文](ai-providers-and-subscriptions.zh-CN.md) · [Back to README](../../README.md) · [Provider catalog](../../knowledge/provider-catalog.json) · [Integration and authorization research](../research/agent-integrations.md)

**Catalog `2026.12.19`** covers Mac, iOS, the `lumasway` CLI and the shared Rust engine. Choose which app should hold the account, then decide whether to share a photo with a model.

## Choose a connection

In the [Mac App Store edition](../../distribution/mac-app-store/README.md), open the sample, press ⌘L and try “lift the shadows”. The advisor uses local rules and image statistics. It does not request an API key or connect to a server. External model and CLI instructions below apply to the direct-download Mac build.

| Goal | Option | Where the data goes |
| --- | --- | --- |
| Try adjustments, compare two exports or follow written steps offline | Built-in advisor `mock`, Before & After, Tutorial | LumaSway works on device without sign-in or a model download. |
| Use a model installed on this computer | Ollama or LM Studio | LumaSway contacts a loopback service. Check whether the runtime or model forwards requests to a cloud service. |
| Ask a model directly from LumaSway | A separate platform API key, OpenRouter authorization or a compatible endpoint you can use | The default request includes text, settings and a photo summary. Choose whether to attach a preview for each request. |
| Stay in an existing agent | Have the host launch restricted MCP or ACP, then paste a proposal on Mac | The host manages its account and decides what context to send to its model. LumaSway supplies local tools. |

**iPhone home screen**　If external models are available and no provider is configured, tap **Connect an AI model** below the import shortcuts. Choose a provider and how to supply your key. Save, open a photo and try “Lift the shadows and keep detail in the sky” in **Agent**. Opening the picker sends no request or photo to a provider. The tip hides after setup. Dismissing it with **×** persists across launches. You can still use **Settings → Agent provider → Provider**. Available services depend on the build and storefront.

## Personal interactive Agent plans

Of 42 profiles, ten require interaction in the native app. Another 15 entries are advisories for retired connections or external hosts. Review [plan scope, regions and quotas](../research/agent-plans.md). Standard APIs may bill separately. Legacy credentials are never migrated automatically.

- On a direct Mac install, open the model settings from the library’s More menu and look for the Agent plan label in the provider list. You can also open **Agent → Connect → Models → Agent plans** and choose the product and region. If already connected, open Model settings.
- On an eligible iPhone, choose the provider in library settings or open **Agent → Connect API key · BYOK → Provider → Agent plans · interactive only** or search for the plan. Save the key in local Keychain or enter it for each request.
- On iPhone, the Agent shows elapsed time and recent response fragments above the composer. If the request times out, cancel to edit the draft or choose **Retry with 120 seconds**. A retry resends the same request and the previews or references you attached. Both attempts may count toward usage. Enter a one-time key again if applicable. New requests return to 60 seconds. A provider or gateway can time out sooner.
- For example, select MiniMax M Plan (China), enter the matching subscription key and keep MiniMax-M4. Return to Agent, enter “Lift the shadows slightly and preserve sky highlights” and approve sending. For a reference, authorize previews separately and choose a finished photo or a before/after pair. Only editing is supported. Recheck photo access after changing the service or model.

Settings skip probes for plans. The CLI can list these profiles. CLI login, background jobs, batch processing and MCP inference are excluded.

```sh
lumasway provider list --json | jq '.result.providers[] | select(.interactiveAppOnly) | .id'
```

Upgrading preserves existing local credentials. Retired profiles cannot start new requests. To remove an old CLI credential, run `lumasway auth logout --profile OLD_ID --json` with the former profile ID. This clears the corresponding local store entry only. Manage system Keychain items, environment variables and server-side authorizations separately.

## Start on Mac

1. In the darkroom, press **⌘L** to open the Agent robot. Under **No model connected** or **Local server not verified**, choose **Connect**. You can also press **⌘,** for **Connect AI Model**, then choose **Connection options**.
2. For local inference, start the compatible server in [Ollama](https://docs.ollama.com/api/openai-compatibility) or [LM Studio](https://lmstudio.ai/docs/developer/openai-compat) and load a model. Check its ID. For a remote model, confirm the provider, region and request address before entering an API key. Use the dedicated key field and omit the `Bearer` prefix.
3. **Test Connection** and model discovery contact the selected endpoint without a photo. Some services lack a models endpoint. A connection test can fall back to a short text request that may count toward usage. Enter a model ID manually if needed. Vision labels come from provider data or model name inference. Confirm the selected model’s actual capabilities.
4. Describe the adjustment, check the recipient and attachment setting, then send. Review individual edits, adjust strength and preview the proposal. Click **Save Preset** to reuse it, or click **Apply** and continue with the corresponding manual controls. [Presets, masks and learning exercises](portable-looks.md)

**OpenRouter** supports an API key or browser authorization. Its [PKCE flow](https://openrouter.ai/docs/guides/overview/auth/oauth) issues a user-scoped API key. Mac browser sign-in and the CLI use local callbacks. The CLI also accepts a manually pasted callback result. Check the account, model and upstream routing providers. To revoke access after deleting a local key, also manage it at the provider.

### Device codes, tokens and model gateways

**iPhone 0.1.2 (18), submitted on December 19, 2026.** AppStoreBYOK includes 27 fixed profiles covering 17 platform APIs and ten interactive plans. Version 0.1.1 has 14 API profiles. Storefront restrictions are unchanged. **Find models** for these three gateways requests the public list without reading Keychain or sending a token, prompt or photo. Inference still requires authorization. The gateway may route requests to another provider.

- **Hugging Face** accepts a fine-grained token for Inference Providers or **Sign in with device code**. [Register a public OAuth app](https://huggingface.co/docs/hub/en/oauth) with device flow and `inference-api`. Enter its public Client ID and request a code. Check the app name and permissions on huggingface.co and enter only a code you requested yourself. On iPhone, return and tap **Check and save sign-in**. Mac polls automatically. Both apps save a successful sign-in in the local Keychain. No client secret is needed.
- **Vercel AI Gateway** accepts a dedicated gateway API key. The CLI can also use a short-lived [deployment OIDC token](https://vercel.com/docs/ai-gateway/authentication-and-byok) supplied via `VERCEL_OIDC_TOKEN` in an authorized project environment. Keep deployment credentials on the server. LumaSway does not issue or renew these tokens.
- **OpenCode Console** accepts a separate API key for [paid models permitted for this use](https://opencode.ai/docs/console/models/). Search for OpenCode or Zen. LumaSway does not import OpenCode sessions or use free-tier chat models.

No third-party client ID is bundled. Distributors can set their public `LumaSwayHFClientID` in the iPhone app Info.plist. Mac accepts `LUMASWAY_HF_CLIENT_ID` as a prefill. For CLI device login set that environment variable to the public app ID first. Keep the short-lived code on your terminal private.

```sh
lumasway provider models --profile huggingface --json
lumasway auth login --profile huggingface --no-browser
lumasway auth status --profile huggingface --json
lumasway auth logout --profile huggingface --json
```

Design references include [OMP providers](https://github.com/can1357/oh-my-pi/blob/main/docs/providers.md) and [OpenCode authentication](https://opencode.ai/docs/cli/providers/). Credentials and subscriptions from these clients are not imported.

### Staying signed in

**Manually entered API keys** use local Keychain storage by default. Tap **Save** on iPhone or click **Save Key** or **Done** on Mac. Each key is scoped to the provider and endpoint. Settings shows that a key is saved without filling in its value. Leave the field blank to keep it, including when changing models at the same endpoint. To replace it, enter a new value and save. Choose **Remove saved key** on iPhone or **Remove** on Mac to delete it. Closing settings without saving discards the draft.

After saving, iPhone and Mac remember the provider, endpoint and model. Reopening the app does not contact the provider or send a photo. On iPhone, Face ID, Touch ID or your passcode unlocks the local credential. Choose **5 minutes** to reduce prompts for the same connection while the app stays in the foreground. Backgrounding locks it. One-time keys are never saved.

When Hugging Face supplies both an expiry and a refresh token, the next use within a minute of expiry or later renews access at the [official token endpoint](https://huggingface.co/.well-known/openid-configuration) with the original public client ID. A new refresh token replaces its predecessor. If omitted, the previous one stays in use per [OAuth 2.0 section 6](https://www.rfc-editor.org/rfc/rfc6749#section-6). A temporary network failure leaves the saved login available for retry. iPhone and Mac keep the session together in Keychain. The CLI uses its own local credential file. Older access-only sessions require sign-in again at expiry.

OpenRouter browser keys are reused within provider limits and expiry. Mac browser authorization for OpenRouter shares the CLI credential file. Sign in again after revocation, expiry without renewal or loss of device-protected credentials. Removing local credentials does not revoke remote access. Manage revocation at the provider.

## iPhone build configurations

AppStoreBYOK 0.1.1 (17) limits external connections to 14 fixed endpoints and eligible adult users. Development builds have a broader catalog. Try “moonshot global”, “智谱” or “guiji”. Space-separated words can match different fields. Enter credentials only in the secure field. Format hints run on device. Switching providers requires a new check of the destination and eligibility. Model search filters the fetched list locally.

On iOS, provider requests and OpenRouter authorization use Apple Security.framework for TLS and trust evaluation. HTTPS fails closed if the native connector cannot initialize. Mac and CLI builds retain their existing Rust TLS stack.

- `AppStore` and unknown storefronts disable external Agent access. Manual editing, [presets](../../knowledge/grading-styles.json) and learning a look need no key. iPhone no longer offers a built-in advisor. The local-only `AppStore` build omits the Face ID purpose string. Builds that can save provider keys include it for users who enable authentication.
- The mainland candidate uses `mainlandIosProfiles` in the catalog. Only the fixed personal API models for DeepSeek, Volcengine Ark, Alibaba Cloud Model Studio, GLM and Kimi are available. Only the last two allow optional previews. Review every send and retry. Per-request keys are the default. Saved keys are scoped by region, profile and endpoint. No custom URLs, discovery, plans or web login. See the [iPhone workflow](../../Apps/iOS/README.md).
- `Debug`, `Release` and `AppStoreBYOK` offer [Agent → Connect API key · BYOK](../research/ios-byok.md) on other supported storefronts. Choose the issuer and region, supply a key and model, or authorize OpenRouter. Opening Agent only checks settings and the corresponding Keychain entry. Examples draft editable text. After the first approved send succeeds with a saved key, tap Send directly. A different key, destination, model or preview permission requires fresh consent. Attach images explicitly each time. Tap the shield to reset approval in Security & Privacy. One-time keys require input and approval every time.
- Check the actual submission build and regional requirements separately from development capabilities. LumaSway sells no provider credits and keeps checkout prompts out of credential entry. [Apple’s China mainland compliance information](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information/)

On builds that allow external services, the gear in the toolbar opens Agent settings while you preview a local tutorial or reference look. Apply proposal stays the primary action. You can preview and apply the local result without connecting an account.

### Protecting a provider key on iPhone

Open **Settings → Security & Privacy** or tap the shield beside the connected service. For each provider and endpoint, choose a dedicated key with the smallest available permissions. Use a provider spending limit and expiry where available. The device cannot enforce an account-wide billing cap. Never put a key in chat, tutorials, a model ID or an endpoint. Pattern checks catch some accidental pastes, not every possible format.

- **Every use** is the default. Saving requires an iPhone passcode. iOS protects reads with Face ID, Touch ID or the passcode. **5 minutes** reuses authentication only for the same connection, with a fixed deadline. Locking, backgrounding, switching services or **Lock now** ends the session. Key protection is independent of send approval. Cancelling prevents pending sends and discards late results. A request already transmitted may still incur charges.
- **Current biometrics only** disallows passcode fallback. Changing biometric enrollment invalidates the key. Removing your device passcode invalidates protected items. Keep a provider-side replacement option. Keys do not sync, back up or migrate to another device. See [Apple Keychain protection](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web).
- **Existing keys** require an explicit upgrade. Open the original connection, choose protection and tap **Save**. Authenticate to transfer and verify the protected copy. If cancelled, retry in Settings. An incomplete migration blocks use. Obtain a replacement before removing conflicting entries.
- **Enter a key for each request** lets you enter the model ID and save only the connection. Supply a key in the confirmation sheet. The app binds it to that request, skips saved keys and does not persist the input. An existing saved key remains until explicitly removed. On supported development profiles, a trusted backend can issue a [temporary Model Studio key](https://help.aliyun.com/zh/model-studio/generate-temporary-api-key). Use the matching region. The issuer sets expiry and permissions. A regular key entered once still works elsewhere.
- **OpenRouter** PKCE suggests a US$5 limit and 30 days. Both are editable. After saving, choose **Check saved key limits** to fetch [current limits](https://openrouter.ai/docs/api/api-reference/api-keys/get-current-key) from the official service with that key. Review resets and whether upstream BYOK usage counts. No photo or chat data accompanies this query. No automatic polling. The CLI equivalent, `lumasway provider openrouter-limits --json`, uses its own OpenRouter credential. It returns only `limit`, `limitRemaining`, `limitReset`, `expiresAt`, `usage` and `includeByokInLimit`.
- **Recent activity** holds up to 30 successful lookups and proposals in memory, including the provider ID, operation, time and reported token count when available. Clear it at any time. **Delete all saved AI keys** removes only local Agent entries, including older ones. It does not delete camera passwords or revoke remote keys. If exposed, revoke at the issuer, review billing and replace the key.

The model has no key-reading tool. The local network client must briefly handle the credential and send it to the selected service for authentication. A compromised process can still expose it. For providers that advise against long-lived client keys, use a trusted backend. See [OpenAI key safety](https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety). The storefront and release allowlist still apply.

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
| `huggingface` | Device OAuth or `HF_TOKEN` |
| `vercel` | `AI_GATEWAY_API_KEY` or deployment `VERCEL_OIDC_TOKEN` |
| `opencode` | `OPENCODE_API_KEY` for permitted paid models |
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

## Refine the light. Keep the moment.

AI suggests photo edits only. “Warm the sky like evening light” can adjust white balance and highlights. “Add a moon to the sky” asks for new content and is refused. References guide the look. Cropping, spot repair sampled from the original, and local adjustments remain available.

Mac, iPhone and the CLI check common generation requests locally before contacting the model. For example, `lumasway ai plan --project scene.photoproj --prompt "Generate an image of a cat" --json` returns `ERR_POLICY_REFUSED` (exit 8) without writing a plan. Describe an edit to the existing photo instead.

Discovery filters models declaring image output. Custom names and capability declarations can be unreliable, and language checks cannot catch every phrasing. LumaSway requests analysis and edit plans only, rejects image-bearing replies and executes only validated controls from the local catalog. Previews and exports render from the project original. This describes LumaSway’s behavior. It cannot certify the provenance of imported files or verify a provider’s internal processing.

<a id="vision-reference"></a>

## Match reference photos with Agent

Open the photo to edit and choose a model that accepts multiple images per request. On Mac press ⌘L, open **Reference** or **Before & After** and select **Vision model**. On iPhone open **Agent → Reference** or **Before & after**. Single and paired references default to on-device analysis without a provider. For AI, enable previews for the endpoint and model, then choose **Vision model → Attach** in that sheet. The image capability check cannot guarantee a provider’s image count limit. On-device fitting remains available if the request fails.

- **One finished reference** travels with the current applied edit. The model compares tonal structure, corresponding colors and texture to propose individual adjustments.
- **Two versions** travel in target, before, after order. Keep the framing consistent. Identical previews stop the request. A reliable local fit adds estimates from neutral and residual error. Otherwise the model receives the photos, measurements and an uncertainty warning.
- Each image is a metadata-free JPEG up to 1024 px on its longest edge. The request includes instructions, settings and image statistics. Consent covers one request. Proposed settings are absolute targets for the open photo and preserve composition. Check each reason and preview before applying or discarding. Exported images cannot uniquely identify editing history or local masks.

**Reading the arrows.** The applied setting is the baseline. Moving Highlights from −40 to −20 means “↑ Increase Highlights.” If the amount is uncertain, Agent can suggest “↓ Decrease Highlights to reveal cloud texture. Stop before whites look gray.” Manual suggestions stay out of previews, commits and presets. Advice alone does not create a staged edit. The CLI returns `result.directions` with `increase` or `decrease` and marks manual hints with `previewed: false`. The `--out` plan carries executable edits only. If `plan.operations` is empty, read the advice and skip applying the plan.

Each example sends one request. Confirm the destination and photos first. The first uses one finished reference and the second uses two versions.

```sh
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode preview --allow-media-to openai --reference after.jpg \
  --prompt "Match the tones and preserve skin color" --out single.json --json
lumasway ai plan --project scene.photoproj --profile openai \
  --input-mode preview --allow-media-to openai --reference-before before.jpg --reference after.jpg \
  --prompt "Adapt the demonstrated grade to my photo" --out pair.json --json
lumasway preview --project scene.photoproj --plan pair.json --strength 0.5 --out trial-pair.png --json
```

[Research and verification](../research/reference-agent.md)

## Data sent and credential handling

- **Summary mode** includes your request, grading parameters, histogram, luminance percentiles, highlight and shadow clipping ratios and available color analysis. Models may also receive local settings, point color samples, available controls, styles, LUT hashes, mask numbers and inversion state. Existing export EXIF, mask hashes, asset filenames, titles and paths stay local. Information you type into prompts and tutorials is sent.
- In **Settings → Agent provider → Allow photo previews**, opt in for the current endpoint and model. This is off by default. Tap the photo icon in chat to attach a preview for this request. Tap again to remove it. Changing models or endpoints resets permission. If the switch is unavailable, use **Find models** to check image input or continue with text summaries.
- An image requires an exact match to a vision-enabled default model at its preset service endpoint, or explicit image input support for that model at that endpoint. Image output, name heuristics and unknown capabilities do not qualify. Model lookup sends no photos. For combinations outside the verified defaults, the app checks the model list again before sending and blocks the whole preview request if unconfirmed. Sync models on Mac or inspect `declaredImageInput` in CLI discovery results. One-time key mode skips saved-key discovery. [OpenRouter](https://openrouter.ai/blog/tutorials/send-image-to-llm/) · [Anthropic](https://platform.claude.com/docs/en/api/models/retrieve)
- **Images** require a separate choice for each request. The CLI requires `--input-mode preview --allow-media-to PROFILE` with the name used in `--profile`. Explicit consent is also required for `--reference`. The JPEG preview has a maximum long edge of 1024 pixels and omits EXIF/GPS. Faces and locations may still be recognizable. The photo pair used for on-device fitting stays out of the refinement draft.
- **Requests and logs.** Requests go to the selected service. System proxies, gateways, aggregators and upstream model providers may also handle data. Built-in local runtimes connect directly to loopback without authentication headers. The CLI’s `--stream` writes model output to stderr, `--json` returns the final result on stdout and `--out` can save the validated plan. Consider the sensitivity of terminal logs, streamed text and saved plans.
- **Keychain.** Manually entered Mac keys are scoped by provider and endpoint. Tests, discovery and requests can reuse a session copy. Locking the screen, sleeping, switching users or quitting clears that copy. After updating an ad hoc signed build, macOS may ask for the login password again. Set `LUMASWAY_CODESIGN_IDENTITY` for a stable [signing identity](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/). The iOS Keychain entries disable iCloud sync.
- **Local credential file.** CLI credentials and Mac browser sign-in use the Rust credential store at `~/.config/lumasway/auth.json` by default. Override the location with `LUMASWAY_AUTH_FILE` or `XDG_CONFIG_HOME`. Unix files are created with `0600` permissions and replaced atomically. These permissions cannot isolate other programs running as the same user. Keep credentials out of photo projects, diagnostic archives, MCP configuration and chats.

## Maintenance and verification

Rust embeds the [catalog](../../knowledge/provider-catalog.json) at build time. Provider settings, authentication and request protocols have separate implementations. The interface supports endpoint previews, named connections, key checks, model capability inference and usage information. Token usage reported by models is indicative only.

Every 30 days and whenever provider policies change, review official documentation, model IDs, authorization methods, endpoints and allowed uses. Update `catalogVersion`, `lastReviewed` and each verified entry’s `lastVerified` date. Keep services with unconfirmed authorization as advisories. Update both language versions of this guide and the verification records.

The Apple targets share a [Keychain adapter](../../Apps/Apple/Shared/Security/KeychainVault.swift). The iOS target retains device authorization and regional policy. The [Rust provider bridge](../../crates/lumasway-ffi/src/providers.rs) enforces build restrictions. Each new host must supply its own credential storage and keep secrets out of recipes and portable projects. [Layering and verification](../planning/platform-verification.md)

```sh
python3 scripts/verify_provider_catalog.py
python3 scripts/verify_repo.py
cargo test --workspace
```

Optionally run `python3 scripts/verify_provider_catalog.py --check-live` to probe public endpoints without provider credentials. Record static checks, loopback fixtures, simulator results, real-account tests and preview transfers separately. Connectivity or a passing loopback test cannot establish account authorization. [Loopback verification](../planning/ios-verification.md#loopback-credential-fixture) · [Mac verification](../planning/macos-ui-verification.md)
