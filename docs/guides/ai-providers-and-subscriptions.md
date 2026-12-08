# AI Subscriptions, Coding Plans, and Web Sign-In Guide

[简体中文](ai-providers-and-subscriptions.zh-CN.md) · [Back to README](../../README.md) · [Catalog Source of Truth](../../knowledge/provider-catalog.json) · [Verifier Script](../../scripts/verify_provider_catalog.py)

**Catalog Version** `2026.12.07` · **Review Cadence** Every 30 days · **Scope** `lumasway` CLI, macOS App, `lumasway-ai` Rust core, and cross-platform FFI

This guide explains how LumaSway connects to vendor web subscriptions (OAuth PKCE and RFC 8628 Device Flow), official Coding Plan subscriptions, Open Platform APIs, local Ollama models, and external agents via MCP. Provider and subscription compatibility is a continuously maintained core pillar of LumaSway. Every endpoint, OAuth parameter, header, and policy status lives in a single file: [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json).

---

## 1. Cross-Ecosystem Research (OpenCode, Kimi Code, ZCode, pi, oh-my-pi, omo)

LumaSway's provider architecture draws directly from a comparative study of six leading open-source coding agent ecosystems:

| Reference Project | Auth and Credential Model | Subscription and Plan Patterns | What LumaSway Adopted |
| :--- | :--- | :--- | :--- |
| **OpenCode** | Centralized `auth.json` with `opencode auth login/list/logout` and dynamic model discovery | ChatGPT Codex OAuth, GitHub Copilot Device Flow, Z.AI Coding Plan, OpenRouter; removed consumer Claude OAuth under Anthropic enforcement | Isolated `auth.json` store, `lumasway auth login/status/logout`, and strict respect for Anthropic's ban on third-party consumer OAuth |
| **Kimi Code** (`@moonshot-ai/kimi-code`) | RFC 8628 Device Flow (`auth.kimi.com/api/oauth/device_authorization`), persistent `X-Msh-Device-Id`, coding-agent `User-Agent` | Kimi Code China (`api.kimi.com/coding/v1`) and Global (`api.kimi.ai/coding/v1`) via OAuth or plan API key | Full Device Flow polling, auto-refresh, `X-Msh-*` headers, dual key/OAuth entry, and transparent policy disclosure |
| **ZCode** (Zhipu / Z.AI) | First-party browser sign-in in ZCode app; dedicated Coding Plan keys for third-party tools | BigModel China (`/api/coding/paas/v4`) and Z.AI Global (`/api/coding/paas/v4`, `/api/anthropic`), isolated from pay-as-you-go keys | Distinct `glm-coding` and `zai-coding` profiles separated from standard `glm` so subscriptions never drain metered balance |
| **pi** (`badlogic/pi-mono` / `pi-ai`) | `packages/ai/src/utils/oauth` unifying PKCE, Device Flow, and headless manual callback paste in `auth.json` | OpenAI Codex, GitHub Copilot, Anthropic Console API, OpenRouter, multi-protocol routing | Clean split between `OAuthPkceBrowser` and `OAuthDeviceCode`, plus `--manual` callback paste for SSH and headless shells |
| **oh-my-pi** (`omp`) | `/login` and `/logout` across 60+ providers, paired with `oh-my-subscriptions` quota tracking | ChatGPT Plus/Pro, GitHub Copilot, Kimi Code, Qwen OAuth, MiniMax/Bailian Coding Plans, local Ollama | Declarative single-source catalog encoding protocol, auth flow, defaults, and zero-photo `provider test` verification |
| **oh-my-opencode** (`omo`) | Subscription-aware provider routing and fallback ordering across native seats, Copilot, and Coding Plans | ChatGPT Codex, GitHub Copilot, Z.AI Coding Plan, Antigravity/Gemini extensions | Clear routing of policy-restricted consumer subscriptions to external Agent mode (`lumasway mcp` + `skills/lumasway/SKILL.md`) |

LumaSway takes its separation of provider configuration, authentication, and wire adapters from oh-my-pi as a design reference. The desktop app, mobile app, and CLI all call LumaSway's Rust engine directly. [oh-my-pi provider configuration](https://upd.dev/can1357/oh-my-pi/src/branch/main/docs/providers.md)

### Three Orthogonal Axes in `lumasway-ai`

Instead of per-vendor `if/else` chains scattered across crates, `crates/lumasway-ai` models all providers with three orthogonal enums:

1. **Wire Protocol (`WireProtocol`):**
   - `openAiChatCompletions`: `POST {baseUrl}/chat/completions` for OpenAI, Copilot, Kimi Code, GLM/Z.AI Coding Plans, Bailian Coding Plans, Volcengine Ark Coding Plan, Qwen OAuth, OpenRouter, Gemini, DeepSeek, and Ollama. Automatically omits custom `temperature` for reasoning/fixed-sampling models (GPT-5/o3/o4, Kimi K3, DeepSeek-R1, etc.), and falls back to a zero-photo text ping during `provider test` when `/models` returns 404/405.
   - `openAiCodexResponses`: `POST {baseUrl}/responses` with `instructions`, `input`, `store: false`, `stream: true`, client version header, `chatgpt-account-id` extracted from the OAuth JWT, and an SSE stream parser (`response.output_text.delta` / `response.completed` / `response.incomplete`).
   - `anthropicMessages`: `POST {baseUrl}/v1/messages` with `anthropic-version: 2023-06-01` and `max_tokens: 4096`. Uses `x-api-key` for Anthropic Console API and `Authorization: Bearer` for MiniMax Coding Plan Anthropic-compatible endpoints (`anthropicBearerAuth: true`), omitting unsupported `temperature` on Claude 5 and MiniMax-M4 reasoning models.
2. **Authentication Flow (`AuthMethod` and `TokenExchangeKind`):**
   - `oauthPkceBrowser`: Local dual-stack IPv4 (`127.0.0.1`) + IPv6 (`::1`) loopback HTTP callback server with PKCE S256 and CSRF `state` validation, plus `--manual` URL/code paste fallback (ChatGPT Codex, OpenRouter PKCE).
   - `oauthDeviceCode`: RFC 8628 Device Authorization Grant with secondary session token exchange (GitHub Copilot `/copilot_internal/v2/token` + `x-github-api-version`), full Kimi Code device telemetry headers (`X-Msh-Platform: kimi_cli`, `X-Msh-Version`, `X-Msh-Device-*`), and Device Flow PKCE plus dynamic `resource_url` routing (Qwen OAuth).
   - `apiKey`, `apiKeyOrDeviceCode`, and `apiKeyOrPkceBrowser`: Supports Keychain, environment variables, and `auth.json`. Remote HTTPS requests honor `HTTPS_PROXY`/`HTTP_PROXY`/`NO_PROXY` and macOS system proxy settings, while loopback runtimes always connect directly.
3. **Compliance and Policy Tier (`PolicyStatus`):**
   - `official`: Vendor-documented Open Platform APIs, dedicated Coding Plan endpoints, and official third-party PKCE login (OpenRouter).
   - `communityOAuth`: OAuth and Device Flow subscription adapters matching OpenCode, Kimi Code, pi-mono, and oh-my-pi, continuously tracked against vendor changes.
   - `externalAgentOnly`: Consumer subscriptions whose Terms of Service forbid third-party OAuth reuse (Anthropic Claude Pro/Max, Google Gemini CLI / Antigravity). Documented in `advisories` with direct `lumasway mcp` guidance.

---

## 2. Built-In Provider, Coding Plan, and Web Sign-In Matrix

All rows mirror [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json):

| Profile ID | Category | Auth Method | Protocol | Endpoint | Policy Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mock` | Offline | None | `offlineMock` | `offline://mock` | `official` |
| `chatgpt-codex` | Web OAuth | Browser PKCE (`localhost:1455` or manual) | `openAiCodexResponses` | `https://chatgpt.com/backend-api/codex` | `communityOAuth` |
| `github-copilot` | Web OAuth | GitHub Device Flow + Copilot token exchange | `openAiChatCompletions` | `https://api.githubcopilot.com` | `communityOAuth` |
| `kimi-code` | Web OAuth / Plan | Device Flow or `KIMI_CODE_API_KEY` | `openAiChatCompletions` | `https://api.kimi.com/coding/v1` | `communityOAuth` |
| `kimi-code-global` | Web OAuth / Plan | Device Flow or `KIMI_CODE_GLOBAL_API_KEY` | `openAiChatCompletions` | `https://api.kimi.ai/coding/v1` | `communityOAuth` |
| `qwen-oauth` | Web OAuth | Device Flow + PKCE (`resource_url` aware) | `openAiChatCompletions` | `https://portal.qwen.ai/v1` | `communityOAuth` |
| `openrouter` | Open API / Web | Official PKCE web login or API key | `openAiChatCompletions` | `https://openrouter.ai/api/v1` | `official` |
| `glm-coding` | Coding Plan | `GLM_CODING_API_KEY` (China) | `openAiChatCompletions` | `https://open.bigmodel.cn/api/coding/paas/v4` | `official` |
| `zai-coding` | Coding Plan | `ZAI_CODING_API_KEY` (Global) | `openAiChatCompletions` | `https://api.z.ai/api/coding/paas/v4` | `official` |
| `minimax-coding` | Coding Plan | `MINIMAX_CODING_API_KEY` (China, `Bearer`) | `anthropicMessages` | `https://api.minimaxi.com/anthropic` | `official` |
| `minimax-coding-global` | Coding Plan | `MINIMAX_CODING_GLOBAL_API_KEY` (Global, `Bearer`) | `anthropicMessages` | `https://api.minimax.io/anthropic` | `official` |
| `bailian-coding` | Coding Plan | `BAILIAN_CODING_API_KEY` (`sk-sp-...`, default `qwen3.5-plus`) | `openAiChatCompletions` | `https://coding.dashscope.aliyuncs.com/v1` | `official` |
| `bailian-coding-global` | Coding Plan | `BAILIAN_CODING_GLOBAL_API_KEY` (Singapore, default `qwen3.5-plus`) | `openAiChatCompletions` | `https://coding-intl.dashscope.aliyuncs.com/v1` | `official` |
| `volcengine-coding` | Coding Plan | `ARK_CODING_API_KEY` / `VOLCENGINE_API_KEY` (default `ark-code-latest`) | `openAiChatCompletions` | `https://ark.cn-beijing.volces.com/api/coding/v3` | `official` |
| `anthropic` | Open API | `ANTHROPIC_API_KEY` | `anthropicMessages` | `https://api.anthropic.com` | `official` |
| `gemini` | Open API | `GEMINI_API_KEY` | `openAiChatCompletions` | `https://generativelanguage.googleapis.com/v1beta/openai` | `official` |
| `siliconflow` | Open Aggregator | `SILICONFLOW_API_KEY` | `openAiChatCompletions` | `https://api.siliconflow.cn/v1` | `official` |
| `groq`, `xai` | Open API | `GROQ_API_KEY` / `XAI_API_KEY` | `openAiChatCompletions` | `api.groq.com/openai/v1`, `api.x.ai/v1` | `official` |
| `glm`, `deepseek`, `minimax`, `kimi`, `kimi-global`, `openai` | Open API | Vendor Open Platform API keys (MiniMax CN `api.minimaxi.com/v1`; Moonshot Global `api.moonshot.ai/v1`) | `openAiChatCompletions` | Standard vendor endpoints | `official` |
| `ollama`, `lmstudio` | Local | None (loopback auto-detect) | `openAiChatCompletions` | `127.0.0.1:11434/v1`, `127.0.0.1:1234/v1` | `official` |
| `custom`, `custom-anthropic` | Custom | Connection-specific key or environment reference | OpenAI / Anthropic | User HTTPS or localhost HTTP (append `#` for verbatim URL) | `official` |

### Policy-Restricted Consumer Subscriptions (External Agent Path)

- **Anthropic Claude Pro/Max consumer OAuth:** Prohibited by Anthropic's consumer Terms of Service for third-party clients (removed by OpenCode). Drive LumaSway from the official Claude Code CLI via `lumasway mcp` and [skills/lumasway/SKILL.md](../../skills/lumasway/SKILL.md), or use a Console API key with the `anthropic` profile.
- **Google Gemini CLI / Antigravity OAuth:** Bound to official Google clients. Drive LumaSway from Gemini CLI or Antigravity via `lumasway mcp`, or use a Google AI Studio API key with the `gemini` profile.

---

## 3. Quick Start (CLI, macOS and iOS)

### 3.1 Browser PKCE or Device-Code Sign-In

```sh
# ChatGPT Plus/Pro via browser PKCE (binds http://127.0.0.1:1455/auth/callback)
lumasway auth login --profile chatgpt-codex

# Headless / SSH / port-conflict fallback: paste the final redirect URL or code
lumasway auth login --profile chatgpt-codex --manual --no-browser

# GitHub Copilot subscription (Device Flow + automatic session token exchange)
lumasway auth login --profile github-copilot

# Kimi Code subscription (Device Flow)
lumasway auth login --profile kimi-code

# OpenRouter official PKCE web sign-in (mints and stores a user-scoped API key)
lumasway auth login --profile openrouter
```

### 3.2 Coding Plan API Keys (Never Pass Keys as CLI Flags)

```sh
# Pipe a Coding Plan key safely on stdin into the 0600 local auth store
printf '%s' "$GLM_CODING_API_KEY" | lumasway auth login --profile glm-coding --api-key-stdin --json
printf '%s' "$MINIMAX_CODING_API_KEY" | lumasway auth login --profile minimax-coding --api-key-stdin --json
printf '%s' "$BAILIAN_CODING_API_KEY" | lumasway auth login --profile bailian-coding --api-key-stdin --json

# Run a zero-photo connectivity and credential check
lumasway provider test --profile glm-coding --json

# Inspect redacted auth status (never prints raw keys or tokens)
lumasway auth status --json

# Clear locally stored credentials
lumasway auth logout --profile glm-coding --json

# Discover models and inferred vision capabilities from a provider
lumasway provider models --profile siliconflow --json

# Detect running local loopback runtimes (Ollama on 11434, LM Studio on 1234)
lumasway provider local --json

# Save a named connection with only the environment variable name
lumasway provider profile save \
  --name work-gateway \
  --provider custom \
  --base-url https://gateway.example.com/v1 \
  --model qwen2.5-vl-72b \
  --credential-env MY_GW_KEY --json
lumasway provider profile list --json
lumasway ai plan --project scene.photoproj --profile work-gateway --prompt "Recover sky highlights" --json
```

A named connection uses its saved endpoint. To connect to another gateway, save a separate connection and associate its key with that endpoint.

---

## 3.5 BYOK App Reference Survey and Implemented Upgrades

Beyond coding agent tools, we surveyed eight widely used BYOK applications and Apple App Store review practices, adopting their proven engineering patterns directly into LumaSway:

| Reference BYOK App | Key Integration Pattern | LumaSway Implementation |
| :--- | :--- | :--- |
| **Cherry Studio** | Live request-path preview under Base URL, trailing `#` verbatim stop marker, one-click `/models` sync, vision tags, SiliconFlow support | `resolve_request_url` (`#` verbatim + anti-duplicate `/v1`), macOS live request-path preview, Sync Models picker with `[Vision]` / `[Text]` labels, `siliconflow` preset |
| **Chatbox** | Clean local Ollama / LM Studio separation, 404 URL normalization | `lmstudio` (`127.0.0.1:1234/v1`) preset and 800 ms loopback `discover_local_runtimes()` probe |
| **BoltAI / TypingMind / Zed** | OS Keychain storage, named multi-account profiles, per-turn token visibility to eliminate blind-billing anxiety, key-prefix sanity checks | Named `ConnectionProfile` (`provider profile list/save/delete`), `TokenUsage` parsed across all 3 wire protocols and shown per turn, `inspect_api_key_mismatch_hint` catching `Bearer `, newlines, and mismatched prefixes (`sk-ant-`, `sk-or-v1-`, `sk-sp-`, `gsk_`) |
| **Cline / Continue** | Two-tier model capability detection (provider metadata + conservative name heuristics) | `extract_discovered_models` reads explicit `capabilities.vision` / `architecture.modality` first and falls back to `infer_model_supports_vision` |
| **Raycast BYOK** | Server-mediated BYOK proxy (deliberate counter-example) | LumaSway remains **100% direct-to-provider (Zero-Proxy)**; no LumaSway server ever touches user keys or photos |

### Apple App Store Review (Guideline 3.1.1) BYOK Checklist

For macOS and iOS App Store distribution, LumaSway follows strict neutral-client rules:
1. **Complete offline core:** RAW/raster editing, 58 controls, 16 styles, photo analysis, and the offline `mock` advisor work with zero API keys.
2. **Neutral settings copy:** Provider settings use utility terminology ("AI Settings", "Base URL", "API Key") with zero "Subscribe", "Upgrade", or "Unlock" prompts near credential fields.
3. **Zero bundled billing:** LumaSway sells no tokens or subscriptions and includes no external checkout links; App Review notes explicitly explain the neutral BYOK client model.

### 3.3 macOS App Settings

1. Choose **Connect AI Model** (the chip icon) in the macOS toolbar, or press **⌘,**. While editing a photo, you can also click the provider name above the AI Colorist prompt.
2. Pick a provider tagged with **[Web OAuth]**, **[Coding Plan]**, or **[Open API]**.
3. Click **Sign in with Browser** (for PKCE providers) or **Sign in with Device Code** (copies the verification code, opens the vendor approval page, and polls in the background).
4. Click **Test Connection** to verify credentials and latency without uploading any image data.
5. Expand **Subscription Policies & MCP Advice** to inspect vendor policy advisories.

After you save an API key, connection tests, model discovery and successive proposals reuse it in memory for the same provider and endpoint. Opening settings checks only whether a Keychain item exists. Locking the screen, sleeping the Mac, switching macOS users or quitting LumaSway clears the session copy. The next request reads from Keychain again. Replacing or deleting a key takes effect immediately in the app.

After an update to a locally ad hoc signed build, macOS may request the login password again to access an existing item. To keep a consistent signing identity across local builds, set `LUMASWAY_CODESIGN_IDENTITY` to the same signing certificate when building. [Apple’s code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)

Add `--stream` to `lumasway ai plan` to follow provider output on stderr. With `--json`, the completed proposal remains one JSON envelope on stdout and `--out` writes the validated plan file.

### iOS Agent Settings

The iOS `AppStore` configuration uses the on-device photo advisor for the first release, including Mainland China. It omits provider setup, sign-in and preview attachments. The `Debug` and `Release` configurations retain provider support for development and verification. Apple reviews one build per iOS version, and Mainland China requires separate AIGC declarations and filing information for applicable third-party model services. [Apple build selection](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit/) · [Apple China mainland compliance](https://developer.apple.com/help/app-store-connect/manage-compliance-information/view-china-mainland-compliance-information)

Open **Settings → Provider** to search the same catalog for API providers, Coding Plans and local services. Select the specific plan when it has its own endpoint and key. The app keeps each key in the device Keychain under its profile and endpoint and disables iCloud synchronization for these items. **Find models** makes an authenticated request without sending photo data. Where the service has no model list, enter the model ID. [iOS guide](../../Apps/iOS/README.md)

At the catalog's OpenRouter endpoint, **Authorize with OpenRouter** uses its browser-based PKCE flow without a callback URL. Copy the one-time code back into the app and verify it. Tap **Save** to keep the API key in Keychain. The CLI and macOS flows described above handle device-code sign-in. [OpenRouter PKCE documentation](https://openrouter.ai/docs/guides/overview/auth/oauth)

---

## 4. Security and Privacy Boundaries

- **Local Auth Store:** Defaults to `~/.config/lumasway/auth.json` (overridable via `XDG_CONFIG_HOME` or `LUMASWAY_AUTH_FILE`), created with `0600` Unix permissions and updated via temp-file atomic rename.
- **Built-in services** use their catalog endpoints. An explicitly supplied key takes priority, followed by stored credentials for that provider and then its dedicated environment variables. Regional Coding Plans and pay-as-you-go APIs use distinct variables. Provider-issued dynamic inference endpoints require HTTPS.
- **Custom connections** require an explicit endpoint. A named connection uses its own stored key or the variable it names with `--credential-env`. LumaSway persists the name and reads the value at request time. The legacy `LUMASWAY_API_KEY` can be paired with `LUMASWAY_BASE_URL` for unnamed custom connections. Error messages summarize provider failures and omit raw upstream error text.
- **Local runtimes** accept loopback addresses and send no authentication header for discovery, probes, or inference. macOS and iOS store keys by provider and endpoint. The Mac app first checks the current session when sending or probing. For a macOS key saved under a provider alone in an older version, re-enter it once for the intended endpoint.
- **Zero Secret Leakage:** `lumasway auth status`, `lumasway provider list`, `lumasway provider test`, `lumasway doctor`, and `.photoproj` bundles never emit or persist plaintext keys or tokens.
- **Media Consent Gate:** All subscriptions and Coding Plans enforce the same privacy contract. Summary telemetry is the default; sending a scrubbed 1024px sRGB preview requires `--input-mode preview --allow-media-to <profile>`.
- The model request includes a compact control catalog, luminance percentiles and a 16-bin luminance histogram, clipping ratios, and the available color analysis. Imported LUT entries carry a name and content hash. Style citations are attached locally to the result, and the model request omits internal LUT paths and the export EXIF fields saved in the recipe.

---

## 5. Continuous Maintenance Runbook

Vendor Coding Plan URLs, default models, OAuth client parameters, headers, and Terms of Service evolve rapidly. Maintain this subsystem on a fixed schedule:

### 5.1 Single-Source Rule

- Edit [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json) for any endpoint, model, OAuth config, header, or policy change.
- `crates/lumasway-ai` embeds the catalog at compile time, keeping CLI, FFI, macOS, and iOS aligned automatically.

### 5.2 Maintenance Checklist (Every 30 Days or on Vendor Change)

1. **Validate schema, HTTPS rules, and freshness:**
   ```sh
   python3 scripts/verify_provider_catalog.py
   ```
   Any entry whose `lastVerified` date exceeds 30 days triggers a warning.
2. **Probe public endpoint reachability (TLS/HTTP handshake only, zero credentials sent):**
   ```sh
   python3 scripts/verify_provider_catalog.py --check-live
   ```
3. **Audit upstream reference projects:** Check OpenCode, Kimi Code CLI, ZCode, pi-mono, oh-my-pi, and oh-my-opencode for updated OAuth parameters, required headers, or new Coding Plans.
4. **Bump timestamps:** Update `catalogVersion`, `lastReviewed`, and touched `lastVerified` fields in [knowledge/provider-catalog.json](../../knowledge/provider-catalog.json).
5. **Handle policy tightening:** If a vendor blocks third-party consumer OAuth, move that subscription into `advisories` with `policyStatus: "externalAgentOnly"`, remove the blocked OAuth flow, and keep official API key + `lumasway mcp` paths working.
6. **Verify full suite:**
   ```sh
   cargo test --workspace
   python3 scripts/verify_repo.py
   ```
   Update both language versions of this guide and the verification log in [project-plan.zh-CN.md](../planning/project-plan.zh-CN.md).

The macOS loopback credential test puts accepted connections into blocking mode with a read timeout before parsing request headers. It checks that the named connection sends only its assigned credential and that local discovery sends no authorization header. [Verification record](../planning/ios-verification.md#loopback-credential-fixture)
