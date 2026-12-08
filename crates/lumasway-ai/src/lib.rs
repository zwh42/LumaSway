//! LumaSway AI advisor (L2) with multi-protocol BYOK, Coding Plans, Web/Device OAuth,
//! Photography Grading Knowledge Base RAG, and full first-principles reasoning.
//!
//! Every proposed plan carries:
//! - `intent_understanding`: explicit explanation of how the agent interpreted the user's goal
//!   and the current photo's lighting/color diagnosis.
//! - `knowledge_references`: cited photography style guides & sources that grounded the plan.
//! - Per-operation `reason`: why each specific slider/curve/HSL/grading action is proposed.

pub mod auth_store;
pub mod catalog;
pub mod first_principles;
pub mod oauth;
pub mod transport;

pub use auth_store::{AuthStore, ConnectionProfile, ProviderAuthStatus, StoredCredential};
pub use catalog::{
    AuthMethod, MaintenancePolicy, OAuthConfig, PolicyStatus, ProviderAdvisory, ProviderCatalog,
    ProviderCategory, ProviderPreset, TokenExchangeKind, WireProtocol, find_provider,
    provider_advisories, provider_catalog, provider_presets,
};
pub use oauth::{
    BrowserLoginChallenge, DeviceLoginSession, DevicePollOutcome, PkcePair, ResolvedAuth,
    build_browser_login_challenge, complete_browser_login_manual, extract_jwt_claim,
    generate_pkce_pair, normalize_resource_base_url, open_in_default_browser, parse_callback_input,
    poll_device_login_once, resolve_runtime_auth, resolve_runtime_auth_for_slot,
    run_loopback_browser_login, start_device_login,
};
pub use transport::{
    CompletionOutput, DiscoveredModel, LocalRuntimeDiscovery, PromptPayload, ProviderTestResult,
    TokenUsage, discover_local_runtimes, infer_model_supports_vision,
    model_disallows_custom_temperature, resolve_models_url, resolve_request_url,
};

use lumasway_contract::{
    ContractError, ControlValueKind, EditOperation, EditPlan, EditRecipe, ErrorCode,
    InputClassification, LocalizedText, MAX_CURVE_POINTS, MIN_CURVE_POINTS, SCHEMA_VERSION,
    SmartPreset, StyleSource, control_catalog, validate_plan,
};
use lumasway_imaging::{GradingScope, ImageStats, PhotoAnalysis};
use lumasway_store::LutRecord;
use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AiInputMode {
    Summary,
    Preview,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct KnowledgeCitation {
    pub style_id: String,
    pub style_name: LocalizedText,
    pub sources: Vec<StyleSource>,
}

#[derive(Clone, Debug)]
pub struct AiPlanRequest {
    pub profile: String,
    pub model_override: Option<String>,
    pub base_url_override: Option<String>,
    pub api_key: Option<String>,
    pub input_mode: AiInputMode,
    pub allow_media_to: Option<String>,
    pub prompt: String,
    pub asset_id: String,
    pub base_revision: u64,
    pub request_id: String,
    pub classification: InputClassification,
    pub current_recipe: EditRecipe,
    pub stats: ImageStats,
    pub grading_scope: Option<GradingScope>,
    pub photo_analysis: Option<PhotoAnalysis>,
    pub luts: Vec<LutRecord>,
    pub preview_jpeg: Option<Vec<u8>>,
    pub reference_jpeg: Option<Vec<u8>>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiPlanResponse {
    pub provider: String,
    pub model: String,
    pub input_mode: AiInputMode,
    pub sent_image_bytes: usize,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub usage: Option<TokenUsage>,
    pub intent_understanding: String,
    pub knowledge_references: Vec<KnowledgeCitation>,
    pub plan: EditPlan,
}

#[derive(Debug, Error)]
pub enum AiError {
    #[error("unknown provider profile `{0}`")]
    UnknownProvider(String),
    #[error("{}", format_missing_credentials(.provider, .env_var, *.supports_oauth))]
    MissingApiKey {
        provider: String,
        env_var: String,
        supports_oauth: bool,
    },
    #[error("OAuth authentication error: {0}")]
    OAuth(String),
    #[error(
        "sending image previews requires explicit `--allow-media-to {0}` matching the selected profile"
    )]
    MediaConsentRequired(String),
    #[error("invalid endpoint; use an HTTPS URL or an HTTP loopback URL without embedded credentials, query, or fragment")]
    InsecureEndpoint,
    #[error("endpoint does not match the selected connection `{0}`; use a custom profile for another service")]
    EndpointMismatch(String),
    #[error("provider authentication or permission rejected (HTTP {0})")]
    AuthFailed(u16),
    #[error("provider rate-limited or temporarily unavailable (HTTP {status}): {detail}")]
    Transient { status: u16, detail: String },
    #[error("provider transport error: {0}")]
    Transport(String),
    #[error("model returned unparseable or invalid EditPlan: {0}")]
    InvalidModelOutput(String),
    #[error(transparent)]
    Contract(#[from] ContractError),
}

fn format_missing_credentials(provider: &str, env_var: &str, supports_oauth: bool) -> String {
    if supports_oauth {
        format!(
            "missing credentials for provider `{provider}`; run `lumasway auth login --profile {provider}`, set `{env_var}`, or configure Keychain"
        )
    } else {
        format!(
            "missing API key for provider `{provider}`; set environment variable `{env_var}`, save via `lumasway auth login --profile {provider} --api-key-stdin`, or configure Keychain"
        )
    }
}

impl AiError {
    pub fn error_code(&self) -> ErrorCode {
        match self {
            Self::UnknownProvider(_) | Self::InsecureEndpoint | Self::EndpointMismatch(_) | Self::InvalidModelOutput(_) => {
                ErrorCode::ErrInvalidInput
            }
            Self::MissingApiKey { .. } | Self::AuthFailed(_) | Self::OAuth(_) => {
                ErrorCode::ErrAuthFailed
            }
            Self::MediaConsentRequired(_) => ErrorCode::ErrPolicyRefused,
            Self::Transient { .. } | Self::Transport(_) => ErrorCode::ErrTransientProvider,
            Self::Contract(e) => e.error_code(),
        }
    }
}

fn parse_endpoint(input: &str) -> Result<url::Url, AiError> {
    let input = input.trim();
    let url = url::Url::parse(input.strip_suffix('#').unwrap_or(input))
        .map_err(|_| AiError::InsecureEndpoint)?;
    if url.host().is_none()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
        || !(url.scheme() == "https" || (url.scheme() == "http" && is_loopback(&url)))
    {
        return Err(AiError::InsecureEndpoint);
    }
    Ok(url)
}

fn is_loopback(url: &url::Url) -> bool {
    match url.host() {
        Some(url::Host::Domain(host)) => host == "localhost",
        Some(url::Host::Ipv4(host)) => host.is_loopback(),
        Some(url::Host::Ipv6(host)) => host.is_loopback(),
        None => false,
    }
}

pub fn validate_endpoint_security(url: &str) -> Result<(), AiError> {
    parse_endpoint(url).map(|_| ())
}

pub fn validate_provider_endpoint(preset: &ProviderPreset, endpoint: &str) -> Result<(), AiError> {
    let url = parse_endpoint(endpoint)?;
    let allowed = match preset.category {
        ProviderCategory::Local => is_loopback(&url),
        ProviderCategory::Offline => false,
        _ if preset.base_url.is_empty() => true,
        _ => same_endpoint(preset, &preset.base_url, endpoint),
    };
    if allowed {
        Ok(())
    } else {
        Err(AiError::EndpointMismatch(preset.id.clone()))
    }
}

fn same_endpoint(preset: &ProviderPreset, first: &str, second: &str) -> bool {
    let request_url = |base: &str| url::Url::parse(&resolve_request_url(base, preset.protocol));
    matches!((request_url(first), request_url(second)), (Ok(a), Ok(b)) if a == b)
}

/// Pure client-side sanity check for pasted BYOK API keys (never logs or retains the key).
pub fn inspect_api_key_mismatch_hint(provider_id: &str, raw_key: &str) -> Option<LocalizedText> {
    let key = raw_key.trim();
    if key.is_empty() {
        return None;
    }
    if key.to_ascii_lowercase().starts_with("bearer ") {
        return Some(LocalizedText::new(
            "Omit the `Bearer ` prefix; LumaSway adds the Authorization header automatically.",
            "无需填写 `Bearer ` 前缀，弄影会自动附带 Authorization 请求头。",
        ));
    }
    if raw_key.contains('\n') || raw_key.contains('\r') || key.contains(' ') {
        return Some(LocalizedText::new(
            "The pasted key contains spaces or line breaks. Paste only the raw API key.",
            "粘贴的密钥包含空格或换行，请只保留纯密钥文本。",
        ));
    }
    let pid = provider_id.to_ascii_lowercase();
    if key.starts_with("sk-ant-") && pid != "anthropic" && pid != "custom-anthropic" {
        return Some(LocalizedText::new(
            "This key starts with `sk-ant-` (Anthropic). Select the Anthropic or Custom Anthropic provider.",
            "该密钥以 `sk-ant-` 开头（Anthropic 控制台格式），请切换至 Anthropic 或自定义 Anthropic 服务商。",
        ));
    }
    if key.starts_with("sk-or-v1-") && pid != "openrouter" && pid != "custom" {
        return Some(LocalizedText::new(
            "This key starts with `sk-or-v1-` (OpenRouter). Select the OpenRouter provider.",
            "该密钥以 `sk-or-v1-` 开头（OpenRouter 格式），请切换至 OpenRouter 服务商。",
        ));
    }
    if key.starts_with("sk-sp-")
        && pid != "bailian-coding"
        && pid != "bailian-coding-global"
        && pid != "custom"
    {
        return Some(LocalizedText::new(
            "This key starts with `sk-sp-` (Alibaba Bailian Coding Plan). Select `bailian-coding` or `bailian-coding-global`.",
            "该密钥以 `sk-sp-` 开头（阿里云百炼 Coding Plan 格式），请切换至 `bailian-coding` 或 `bailian-coding-global`。",
        ));
    }
    if key.starts_with("gsk_") && pid != "groq" && pid != "custom" {
        return Some(LocalizedText::new(
            "This key starts with `gsk_` (Groq). Select the Groq provider.",
            "该密钥以 `gsk_` 开头（Groq 格式），请切换至 Groq 服务商。",
        ));
    }
    None
}

fn resolve_profile_or_provider(
    profile: &str,
    model_override: Option<&str>,
    base_url_override: Option<&str>,
    store: &AuthStore,
) -> Result<(ProviderPreset, String, Option<String>, Option<String>), AiError> {
    if let Some(preset) = find_provider(profile) {
        return Ok((
            preset.clone(),
            preset.id,
            model_override.map(ToString::to_string),
            base_url_override.map(ToString::to_string),
        ));
    }
    if let Some(saved) = store.get_profile(profile) {
        let preset = find_provider(&saved.provider_id)
            .ok_or_else(|| AiError::UnknownProvider(saved.provider_id.clone()))?;
        let eff_model = model_override
            .map(ToString::to_string)
            .or_else(|| saved.model.clone());
        let saved_base = saved.base_url.as_deref().unwrap_or(&preset.base_url);
        if let Some(override_url) = base_url_override.filter(|url| !url.trim().is_empty()) {
            validate_provider_endpoint(&preset, override_url)?;
            if !same_endpoint(&preset, saved_base, override_url) {
                return Err(AiError::EndpointMismatch(saved.name.clone()));
            }
        }
        let resolved_base = saved_base.to_owned();
        return Ok((preset, saved.name.clone(), eff_model, Some(resolved_base)));
    }
    Err(AiError::UnknownProvider(profile.to_string()))
}

/// Discovers models and inferred vision capabilities for a provider or saved connection profile.
pub fn discover_provider_models(
    profile: &str,
    base_url_override: Option<&str>,
    api_key: Option<&str>,
) -> Result<Vec<DiscoveredModel>, AiError> {
    let mut store = AuthStore::for_request(profile, api_key).map_err(AiError::OAuth)?;
    let (preset, slot, _saved_model, eff_base) =
        resolve_profile_or_provider(profile, None, base_url_override, &store)?;
    if preset.protocol == WireProtocol::OfflineMock {
        return Ok(vec![DiscoveredModel {
            id: preset.default_model,
            supports_vision: false,
        }]);
    }
    let auth =
        resolve_runtime_auth_for_slot(&preset, &slot, api_key, eff_base.as_deref(), &mut store)?;
    validate_endpoint_security(&auth.base_url)?;
    transport::discover_models(&preset, &auth)
}

/// Retrieve top matching photography grading styles using lexical + first-principles axis matching.
pub fn retrieve_matching_styles(prompt: &str, max_results: usize) -> Vec<SmartPreset> {
    first_principles::retrieve_matching_styles_first_principles(prompt, max_results)
}

/// Redacted zero-photo provider connectivity & credential test (`lumasway provider test`).
pub fn test_provider_connection(
    profile: &str,
    model_override: Option<&str>,
    base_url_override: Option<&str>,
    api_key: Option<&str>,
) -> Result<ProviderTestResult, AiError> {
    let mut store = AuthStore::for_request(profile, api_key).map_err(AiError::OAuth)?;
    let (preset, slot, eff_model, eff_base) =
        resolve_profile_or_provider(profile, model_override, base_url_override, &store)?;
    let model = resolve_model(&preset, eff_model.as_deref());
    if preset.protocol == WireProtocol::OfflineMock {
        let dummy = ResolvedAuth {
            bearer_token: String::new(),
            base_url: preset.base_url.clone(),
            account_id: None,
            extra_headers: Default::default(),
            source: "local".into(),
        };
        return transport::probe_provider_connection(&preset, &dummy, &model);
    }

    let auth =
        resolve_runtime_auth_for_slot(&preset, &slot, api_key, eff_base.as_deref(), &mut store)?;
    validate_endpoint_security(&auth.base_url)?;
    transport::probe_provider_connection(&preset, &auth, &model)
}

pub fn propose_plan(req: &AiPlanRequest) -> Result<AiPlanResponse, AiError> {
    propose_plan_streaming(req, None)
}

pub fn propose_plan_streaming(
    req: &AiPlanRequest,
    on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<AiPlanResponse, AiError> {
    let mut store = AuthStore::for_request(&req.profile, req.api_key.as_deref()).map_err(AiError::OAuth)?;
    let (preset, slot, eff_model, eff_base) = resolve_profile_or_provider(
        &req.profile,
        req.model_override.as_deref(),
        req.base_url_override.as_deref(),
        &store,
    )?;

    if req.input_mode == AiInputMode::Preview || req.reference_jpeg.is_some() {
        let consented = req.allow_media_to.as_deref().is_some_and(|allowed| allowed.eq_ignore_ascii_case(&slot));
        if !consented {
            return Err(AiError::MediaConsentRequired(slot));
        }
    }

    let matched_styles = retrieve_matching_styles(&req.prompt, 2);
    if preset.protocol == WireProtocol::OfflineMock {
        return local_proposal(req, preset, &matched_styles, on_token);
    }
    let citations = style_citations(&matched_styles);

    let auth = resolve_runtime_auth_for_slot(
        &preset,
        &slot,
        req.api_key.as_deref(),
        eff_base.as_deref(),
        &mut store,
    )?;
    validate_endpoint_security(&auth.base_url)?;
    let model = resolve_model(&preset, eff_model.as_deref());

    let (system_prompt, user_text) = build_first_principles_prompts(req, &matched_styles);
    let payload = PromptPayload {
        system_prompt: &system_prompt,
        user_text: &user_text,
        preview_jpeg: if req.input_mode == AiInputMode::Preview {
            req.preview_jpeg.as_deref()
        } else {
            None
        },
        reference_jpeg: if req.input_mode == AiInputMode::Preview {
            req.reference_jpeg.as_deref()
        } else {
            None
        },
    };

    let output =
        transport::execute_completion_streaming(&preset, &auth, &model, &payload, on_token)?;

    let mut plan = parse_model_plan_json(&output.text, req)?;
    plan.schema_version = SCHEMA_VERSION;
    plan.asset_id = req.asset_id.clone();
    plan.base_revision = req.base_revision;
    plan.request_id = req.request_id.clone();

    let decoded_intent = first_principles::parse_subjective_intent(&req.prompt);
    let guardrail_notes =
        first_principles::sanitize_and_enforce_guardrails(&mut plan, req, &decoded_intent);

    let lut_hashes: Vec<String> = req.luts.iter().map(|l| l.sha256.clone()).collect();
    validate_plan(&plan, req.classification, &lut_hashes)?;

    let mut intent = plan
        .intent_understanding
        .clone()
        .or_else(|| plan.summary.clone())
        .unwrap_or_else(|| req.prompt.clone());
    if !guardrail_notes.is_empty() {
        intent.push_str("\n\n");
        intent.push_str(&guardrail_notes.join(" · "));
    }

    Ok(AiPlanResponse {
        provider: slot,
        model,
        input_mode: req.input_mode,
        sent_image_bytes: output.sent_image_bytes,
        usage: output.usage,
        intent_understanding: intent,
        knowledge_references: citations,
        plan,
    })
}

/// Generate a proposal with the built-in advisor without preparing a provider connection.
pub fn propose_local_plan_streaming(
    req: &AiPlanRequest,
    on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<AiPlanResponse, AiError> {
    if req.profile != "mock" {
        return Err(AiError::UnknownProvider(req.profile.clone()));
    }
    if req.input_mode != AiInputMode::Summary || req.reference_jpeg.is_some() || req.preview_jpeg.is_some() {
        return Err(AiError::MediaConsentRequired(req.profile.clone()));
    }
    let preset = find_provider("mock").ok_or_else(|| AiError::UnknownProvider(req.profile.clone()))?;
    local_proposal(req, preset, &retrieve_matching_styles(&req.prompt, 2), on_token)
}

fn local_proposal(
    req: &AiPlanRequest,
    preset: ProviderPreset,
    matched_styles: &[SmartPreset],
    on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<AiPlanResponse, AiError> {
    let (intent, plan) = first_principles::synthesize_first_principles_plan(req, matched_styles);
    let lut_hashes: Vec<String> = req.luts.iter().map(|lut| lut.sha256.clone()).collect();
    validate_plan(&plan, req.classification, &lut_hashes)?;
    if let Some(cb) = on_token {
        cb(&intent);
        if let Ok(operations) = serde_json::to_string_pretty(&plan.operations) {
            cb("\n");
            cb(&operations);
        }
    }
    Ok(AiPlanResponse {
        provider: preset.id,
        model: preset.default_model,
        input_mode: req.input_mode,
        sent_image_bytes: 0,
        usage: None,
        intent_understanding: intent,
        knowledge_references: style_citations(matched_styles),
        plan,
    })
}

fn style_citations(styles: &[SmartPreset]) -> Vec<KnowledgeCitation> {
    styles.iter().map(|style| KnowledgeCitation {
        style_id: style.id.clone(),
        style_name: style.name.clone(),
        sources: style.sources.clone(),
    }).collect()
}

fn resolve_model(preset: &ProviderPreset, model_override: Option<&str>) -> String {
    model_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .or_else(|| {
            std::env::var("LUMASWAY_MODEL")
                .ok()
                .filter(|s| !s.trim().is_empty())
        })
        .unwrap_or_else(|| preset.default_model.clone())
}

fn build_first_principles_prompts(
    req: &AiPlanRequest,
    matched_styles: &[SmartPreset],
) -> (String, String) {
    let applicable_controls: Vec<String> = control_catalog()
        .into_iter()
        .filter(|c| req.classification.allows(c.applicability))
        .filter_map(|c| {
            let value = match (c.kind, c.min, c.max) {
                (ControlValueKind::Number, Some(min), Some(max)) => {
                    format!("{min} to {max} {}", c.unit)
                }
                (ControlValueKind::Number, _, _) => c.unit,
                (ControlValueKind::CurvePoints, _, _) => format!(
                    "{MIN_CURVE_POINTS} to {MAX_CURVE_POINTS} [x,y] points in 0 to 1 with strictly increasing x"
                ),
                (ControlValueKind::LutRef, _, _) => "{sha256,strength}, strength 0 to 1".into(),
                (ControlValueKind::CropRect, _, _) => "{x,y,width,height} normalized to 0 to 1".into(),
                (ControlValueKind::QuarterTurns, _, _) => "0, 90, 180 or 270 degrees".into(),
                (ControlValueKind::Exif, _, _) => return None,
                (ControlValueKind::Toggle, _, _) => "true or false".into(),
            };
            Some(format!("{}: {value}", c.id))
        })
        .collect();

    let kb_context: Vec<serde_json::Value> = matched_styles
        .iter()
        .map(|s| {
            serde_json::json!({
                "id": s.id,
                "tonalProfile": s.tonal_profile,
                "colorRoles": s.color_roles,
                "guidance": s.guidance,
                "pitfalls": s.pitfalls,
                "referenceOperations": s.operations,
            })
        })
        .collect();
    let available_luts: Vec<_> = req
        .luts
        .iter()
        .map(
            |lut| serde_json::json!({ "sha256": lut.sha256, "name": lut.name, "title": lut.title }),
        )
        .collect();

    let decoded_intent = first_principles::parse_subjective_intent(&req.prompt);
    let wb_hint = first_principles::wb_controls_hint(req.classification);

    let system_prompt = format!(
        "You are LumaSway's first-principles photo colorist agent. Reply in the SAME language as the user's prompt. \
         Follow this strict 5-step color-grading methodology (see docs/guides/color-grading-first-principles.md): \
         (1) Read ImageStats, GradingScope, and PhotoAnalysis (10-class tonal key, OKLab dominant/focal palette, harmony template, zone CIE Lab cast, split-tone distance, verified portrait skin-tone telemetry, and horizon tilt, when supplied) as whole-frame evidence. A low median, narrow span, or large near-white area needs interpretation in context. Preserve deliberate silhouettes, haze and practical lights; when verified skin telemetry is present, keep skin hue natural and avoid harsh clarity or green tint. \
         (2) If a reference image is present, compare whole-frame tonal centre, contrast and transitions first. Then compare visible counterparts such as a neutral surface, lit skin or a cool shaded area. Cite numerical region measurements only if supplied. \
         (3) Assign color roles by visual function: dominant atmosphere, focal accent and supporting hues. With summary-only input, frame proposed roles as hypotheses and avoid claiming to see faces or local details. \
         (4) Choose controls by exact reach and engine math: for this {:?} input use {} for white balance. Exact HSL hue sign directions: hsl.green.hue < 0 shifts green toward warm olive/yellow, > 0 shifts toward cool emerald/cyan; hsl.blue.hue < 0 shifts blue toward cyan/teal, > 0 shifts toward cobalt/violet; hsl.orange.hue < 0 shifts orange toward rosy red, > 0 shifts toward golden yellow. \
         (5) Propose the smallest set of effective edits, usually 1 to 5, plus any necessary resets. For a split tone, specify the hue and saturation for each affected tonal band. Guardrails: do not stack light.blacks < -25 with effects.fade > 15; keep detail.clarity gentle on portraits/airy looks; for pure monochrome (color.saturation = -100), omit HSL ops and reset downstream colorizing controls (grading.*.sat, curve.red/green/blue, look.lut). \
         Output ONLY valid JSON with this exact schema: \
         {{\"intentUnderstanding\": \"<1 or 2 short sentences on the measured issue, goal and what stays protected>\", \
           \"summary\": \"<short title>\", \
           \"operations\": [{{\"op\": \"set\", \"id\": \"...\", \"value\": ..., \"reason\": \"<one short phrase naming the visible effect or protected detail>\"}}]}}. \
         Allowed controls for {:?} (id: value or inclusive range):\n{}\n\
         Imported LUTs: {}\n\
         Relevant Photography Knowledge Base references (adapt to this photo's telemetry rather than blindly copying): {}.",
        req.classification,
        wb_hint,
        req.classification,
        applicable_controls.join("\n"),
        serde_json::to_string(&available_luts).unwrap_or_default(),
        serde_json::to_string(&kb_context).unwrap_or_default(),
    );

    let scope_json = req
        .grading_scope
        .as_ref()
        .map(|s| serde_json::to_string(s).unwrap_or_default())
        .unwrap_or_else(|| "null".into());
    let analysis_json = req
        .photo_analysis
        .as_ref()
        .map(|a| serde_json::to_string(&a.compact_ai_summary()).unwrap_or_default())
        .unwrap_or_else(|| "null".into());

    let stats = &req.stats;
    let photo_stats = serde_json::json!({
        "size": [stats.width, stats.height],
        "lumaP05P25P50P75P95": [stats.luma_p05, stats.luma_p25, stats.luma_p50, stats.luma_p75, stats.luma_p95],
        "histogramLuma16": stats.histogram_luma_16,
        "shadowClipRatio": stats.shadow_clip_ratio,
        "highlightClipRatio": stats.highlight_clip_ratio,
        "meanSrgb": stats.mean_srgb,
        "diagnoses": stats.diagnoses,
    });
    let mut grading_recipe = req.current_recipe.clone();
    grading_recipe.metadata_exif = None;
    let user_text = format!(
        "User request: {}\nDecoded first-principles axes hint: {}\nCurrent recipe: {}\nPhoto statistics & diagnoses: {}\n3-band tonal/hue GradingScope: {}\nPhotographic PhotoAnalysis summary: {}",
        req.prompt,
        decoded_intent.describe_axes(),
        serde_json::to_string(&grading_recipe).unwrap_or_default(),
        photo_stats,
        scope_json,
        analysis_json,
    );

    (system_prompt, user_text)
}

pub fn parse_model_plan_json(raw: &str, req: &AiPlanRequest) -> Result<EditPlan, AiError> {
    let trimmed = raw.trim();
    let json_slice = if let Some(start) = trimmed.find('{')
        && let Some(end) = trimmed.rfind('}')
        && end >= start
    {
        &trimmed[start..=end]
    } else {
        return Err(AiError::InvalidModelOutput(
            "no JSON object found in model reply".into(),
        ));
    };

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct RawModelReply {
        #[serde(default)]
        intent_understanding: Option<String>,
        #[serde(default)]
        summary: Option<String>,
        operations: Vec<EditOperation>,
    }

    let parsed: RawModelReply = serde_json::from_str(json_slice)
        .map_err(|e| AiError::InvalidModelOutput(format!("JSON parse failed: {e}")))?;

    if parsed.operations.iter().any(|op| op.control_id() == "metadata.exif") {
        return Err(AiError::InvalidModelOutput("EXIF is edited locally".into()));
    }
    Ok(EditPlan {
        schema_version: SCHEMA_VERSION,
        asset_id: req.asset_id.clone(),
        base_revision: req.base_revision,
        request_id: req.request_id.clone(),
        summary: parsed.summary,
        intent_understanding: parsed.intent_understanding,
        operations: parsed.operations,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::Engine as _;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::sync::{Arc, Mutex};
    use tempfile::tempdir;

    fn dummy_stats() -> ImageStats {
        ImageStats {
            width: 100,
            height: 100,
            histogram_luma_16: [0.0; 16],
            histogram_luma_32: [0.0; 32],
            histogram_r_32: [0.0; 32],
            histogram_g_32: [0.0; 32],
            histogram_b_32: [0.0; 32],
            luma_p05: 0.1,
            luma_p25: 0.2,
            luma_p50: 0.25,
            luma_p75: 0.5,
            luma_p95: 0.9,
            shadow_clip_ratio: 0.01,
            highlight_clip_ratio: 0.08,
            mean_srgb: [0.4, 0.4, 0.4],
            diagnoses: vec![],
        }
    }

    fn balanced_hazy_stats() -> ImageStats {
        let mut s = dummy_stats();
        s.luma_p05 = 0.22;
        s.luma_p25 = 0.36;
        s.luma_p50 = 0.46;
        s.luma_p75 = 0.56;
        s.luma_p95 = 0.64;
        s.highlight_clip_ratio = 0.0;
        s
    }

    fn base_req(prompt: &str, mode: AiInputMode) -> AiPlanRequest {
        AiPlanRequest {
            profile: "mock".into(),
            model_override: None,
            base_url_override: None,
            api_key: None,
            input_mode: mode,
            allow_media_to: None,
            prompt: prompt.into(),
            asset_id: "asset-test".into(),
            base_revision: 0,
            request_id: "ai-1".into(),
            classification: InputClassification::Raster,
            current_recipe: EditRecipe::default(),
            stats: dummy_stats(),
            grading_scope: None,
            photo_analysis: None,
            luts: vec![],
            preview_jpeg: None,
            reference_jpeg: None,
        }
    }

    #[test]
    fn compact_model_prompt_keeps_applicable_controls_without_lut_paths() {
        let mut req = base_req(
            "Give it a Cinematic Teal & Orange look.",
            AiInputMode::Summary,
        );
        req.current_recipe.metadata_exif = Some(lumasway_contract::ExifFields(
            [("artist".into(), "Private author".into())].into(),
        ));
        req.luts.push(LutRecord {
            sha256: "a".repeat(64),
            name: "Custom look".into(),
            title: None,
            size: 33,
            relative_path: "luts/private-project-path.cube".into(),
        });
        let styles = retrieve_matching_styles(&req.prompt, 2);
        assert!(!styles.is_empty());
        let (system, user) = build_first_principles_prompts(&req, &styles);
        let controls = control_catalog();
        for control in &controls {
            assert_eq!(
                system.contains(&format!("\n{}: ", control.id)),
                req.classification.allows(control.applicability) && control.kind != ControlValueKind::Exif
            );
        }
        assert!(!user.contains("Private author"));
        assert!(!user.contains("metadataExif"));
        assert!(system.contains("geometry.flipH: true or false"));
        assert!(system.contains("Custom look"));
        assert!(system.contains(&req.luts[0].sha256));
        assert!(system.contains("referenceOperations"));
        assert!(!system.contains("private-project-path.cube"));
        assert!(!system.contains("\"sources\":"));
        assert!(user.contains("\"highlightClipRatio\":"));
        assert!(user.contains("\"histogramLuma16\":"));
        assert!(!user.contains("\"histogramR32\":"));
    }

    #[test]
    fn lifting_exposure_preserves_requested_shadow_detail() {
        let recorded_reply = r#"{"summary":"Lift exposure","operations":[
            {"op":"set","id":"light.exposure","value":0.3},
            {"op":"set","id":"light.shadows","value":-10,"reason":"Reveal shadow detail"}
        ]}"#;
        for (prompt, current, expected) in [
            ("轻轻提亮整体画面，保留暗部细节。", 0.0, 12.0),
            ("Brighten gently and reveal shadow detail.", 25.0, 37.0),
            ("Brighten gently and preserve shadow detail.", 95.0, 100.0),
            (
                "Brighten gently without lifting shadows, but preserve shadow detail.",
                0.0,
                -10.0,
            ),
            (
                "Brighten gently, preserve the silhouette and reveal shadow detail near it.",
                0.0,
                -10.0,
            ),
            ("轻轻提亮整体画面，不必保留暗部细节。", 0.0, -10.0),
        ] {
            let mut req = base_req(prompt, AiInputMode::Summary);
            req.stats.highlight_clip_ratio = 0.0;
            req.current_recipe.light_shadows = current;
            let intent = first_principles::parse_subjective_intent(prompt);
            let mut plan = parse_model_plan_json(recorded_reply, &req).unwrap();
            let notes = first_principles::sanitize_and_enforce_guardrails(&mut plan, &req, &intent);
            validate_plan(&plan, req.classification, &[]).unwrap();
            assert!(plan.operations.iter().any(|op| matches!(op,
                EditOperation::Set { id, value, .. } if id == "light.exposure" && value.as_f64() == Some(0.3)
            )), "{prompt}");
            assert!(plan.operations.iter().any(|op| matches!(op,
                EditOperation::Set { id, value, .. } if id == "light.shadows" && value.as_f64() == Some(expected)
            )), "{prompt}");
            assert_eq!(!notes.is_empty(), expected > current, "{prompt}");
        }
    }

    fn read_http_request(stream: &mut std::net::TcpStream) -> String {
        let _ = stream.set_read_timeout(Some(std::time::Duration::from_secs(2)));
        let mut raw = Vec::new();
        let mut buf = [0u8; 4096];
        let mut content_length: Option<usize> = None;
        let mut header_end: Option<usize> = None;
        loop {
            match stream.read(&mut buf) {
                Ok(0) => break,
                Ok(n) => {
                    raw.extend_from_slice(&buf[..n]);
                    if header_end.is_none()
                        && let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n")
                    {
                        header_end = Some(pos + 4);
                        let headers = String::from_utf8_lossy(&raw[..pos + 4]);
                        for line in headers.lines() {
                            if let Some((k, v)) = line.split_once(':')
                                && k.eq_ignore_ascii_case("content-length")
                            {
                                content_length = v.trim().parse::<usize>().ok();
                            }
                        }
                    }
                    if let Some(hend) = header_end {
                        let need = content_length.unwrap_or(0);
                        if raw.len() >= hend + need {
                            break;
                        }
                    }
                }
                Err(_) => break,
            }
        }
        String::from_utf8_lossy(&raw).to_string()
    }

    fn spawn_one_shot_http_server(
        content_type: &'static str,
        response_body: String,
    ) -> (String, Arc<Mutex<String>>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let captured = Arc::new(Mutex::new(String::new()));
        let captured_clone = Arc::clone(&captured);
        std::thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                *captured_clone.lock().unwrap() = read_http_request(&mut stream);
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    response_body.len(),
                    response_body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });
        (format!("http://{}", addr), captured)
    }

    #[test]
    fn provider_catalog_covers_coding_plans_oauth_and_preserves_legacy_profiles() {
        let catalog = provider_catalog();
        assert_eq!(catalog.schema_version, 1);
        for legacy in [
            "mock",
            "glm",
            "deepseek",
            "minimax",
            "kimi",
            "openai",
            "openrouter",
            "ollama",
            "custom",
        ] {
            assert!(
                find_provider(legacy).is_some(),
                "legacy profile `{legacy}` must remain available"
            );
        }
        for subscription_or_plan in [
            "chatgpt-codex",
            "github-copilot",
            "kimi-code",
            "kimi-code-global",
            "qwen-oauth",
            "glm-coding",
            "zai-coding",
            "minimax-coding",
            "minimax-coding-global",
            "bailian-coding",
            "bailian-coding-global",
            "volcengine-coding",
            "kimi-global",
            "anthropic",
            "gemini",
            "siliconflow",
            "groq",
            "xai",
            "lmstudio",
            "custom-anthropic",
        ] {
            assert!(
                find_provider(subscription_or_plan).is_some(),
                "expected provider `{subscription_or_plan}` in catalog"
            );
        }
        assert!(
            catalog
                .advisories
                .iter()
                .any(|a| a.id == "anthropic-claude-subscription"
                    && a.policy_status == PolicyStatus::ExternalAgentOnly)
        );
    }

    #[test]
    fn preview_mode_without_consent_refused_with_exit_8() {
        let req = base_req("cool sky", AiInputMode::Preview);
        assert_eq!(
            propose_plan(&req).unwrap_err().error_code(),
            ErrorCode::ErrPolicyRefused
        );
    }

    #[test]
    fn online_plans_respect_requested_global_exposure() {
        let cases = [
            (
                "Hold back the bright sky without brightening the whole image.",
                0.15,
                0.01,
                None,
            ),
            ("压低天空高光，但不要提亮整体画面。", 0.15, 0.01, None),
            ("轻轻提亮整体画面，保留暗部细节。", 5.0, 0.01, Some(0.9)),
            ("Brighten the whole image gently.", 5.0, 0.08, Some(0.75)),
            (
                "Brighten the whole image gently by 2 EV.",
                2.5,
                0.01,
                Some(2.5),
            ),
        ];
        for (prompt, proposed, highlight_clip, expected) in cases {
            let plan = serde_json::json!({"operations": [
                {"op": "set", "id": "light.exposure", "value": proposed},
                {"op": "set", "id": "light.highlights", "value": -30.0}
            ]});
            let reply =
                serde_json::json!({"choices": [{"message": {"content": plan.to_string()}}]});
            let (url, _) = spawn_one_shot_http_server("application/json", reply.to_string());
            let mut req = base_req(prompt, AiInputMode::Summary);
            req.profile = "lmstudio".into();
            req.base_url_override = Some(url);
            req.current_recipe.light_exposure = 0.5;
            req.stats.highlight_clip_ratio = highlight_clip;

            let response = propose_plan(&req).unwrap();
            let exposure = response.plan.operations.iter().find_map(|op| match op {
                EditOperation::Set { id, value, .. } if id == "light.exposure" => value.as_f64(),
                _ => None,
            });
            assert_eq!(exposure, expected, "{prompt}");
            assert!(
                response
                    .plan
                    .operations
                    .iter()
                    .any(|op| op.control_id() == "light.highlights")
            );
            if exposure != Some(proposed) {
                assert_ne!(response.intent_understanding, prompt);
            }
        }
    }

    #[test]
    fn rag_retrieves_wong_kar_wai_style_with_citations_and_per_action_reasons() {
        let req = base_req("帮我调成王家卫港风复古霓虹感", AiInputMode::Summary);
        let res = propose_plan(&req).unwrap();
        assert!(!res.intent_understanding.is_empty());
        assert!(!res.knowledge_references.is_empty());
        assert_eq!(res.knowledge_references[0].style_id, "wong-kar-wai-hk");
        assert!(!res.knowledge_references[0].sources.is_empty());
        assert!(res.plan.operations.iter().all(|o| o.reason().is_some()));
    }

    #[test]
    fn flat_hazy_prompt_uses_endpoints_and_dehaze_instead_of_blind_exposure() {
        let mut req = base_req("照片太灰了不够通透，帮我变得干净立体", AiInputMode::Summary);
        req.stats = balanced_hazy_stats();
        let res = propose_plan(&req).unwrap();
        let ids: Vec<&str> = res.plan.operations.iter().map(|o| o.control_id()).collect();
        assert!(
            ids.contains(&"light.blacks"),
            "expected black endpoint anchor, got {ids:?}"
        );
        assert!(
            ids.contains(&"light.whites"),
            "expected white endpoint anchor, got {ids:?}"
        );
        assert!(
            ids.contains(&"light.dehaze"),
            "expected dehaze, got {ids:?}"
        );
        assert!(
            !ids.contains(&"light.exposure"),
            "hazy balanced frame should not blindly boost exposure: {ids:?}"
        );
    }

    #[test]
    fn dark_moody_intent_on_dark_photo_does_not_force_brightening() {
        let req = base_req(
            "保持暗调情绪和剪影感，不要提亮，压低高光",
            AiInputMode::Summary,
        );
        let res = propose_plan(&req).unwrap();
        let exp = res
            .plan
            .operations
            .iter()
            .find(|o| o.control_id() == "light.exposure");
        assert!(
            exp.is_none(),
            "low-key silhouette prompt must not force exposure lift"
        );
    }

    #[test]
    fn subjective_axes_match_style_without_naming_preset() {
        let matched = retrieve_matching_styles("想要低调硬朗反差、冷暖分离且克制杂色的画面", 2);
        assert!(
            !matched.is_empty(),
            "expected multi-axis first-principles style match"
        );
        assert_eq!(matched[0].id, "black-gold-night");
    }

    #[test]
    fn sanitizer_normalizes_llm_aliases_and_enforces_guardrails() {
        let mut req = base_req("柔和人像风格，保护肤色", AiInputMode::Summary);
        req.current_recipe.grading.shadows.sat = 22.0;
        let intent = first_principles::parse_subjective_intent(&req.prompt);

        let mut plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: req.asset_id.clone(),
            base_revision: 0,
            request_id: "ai-guard".into(),
            summary: Some("test".into()),
            intent_understanding: None,
            operations: vec![
                EditOperation::Set {
                    id: "color.temperature".into(),
                    value: serde_json::json!(-12.0),
                    reason: Some("cool".into()),
                },
                EditOperation::Set {
                    id: "light.clarity".into(),
                    value: serde_json::json!(28.0),
                    reason: Some("crisp".into()),
                },
                EditOperation::Set {
                    id: "light.blacks".into(),
                    value: serde_json::json!(-35.0),
                    reason: Some("deep blacks".into()),
                },
                EditOperation::Set {
                    id: "effects.fade".into(),
                    value: serde_json::json!(20.0),
                    reason: Some("matte".into()),
                },
            ],
        };

        let notes = first_principles::sanitize_and_enforce_guardrails(&mut plan, &req, &intent);
        assert!(!notes.is_empty());
        assert!(
            plan.operations
                .iter()
                .any(|o| o.control_id() == "color.warmth")
        );
        let clarity = plan
            .operations
            .iter()
            .find_map(|o| match o {
                EditOperation::Set { id, value, .. } if id == "detail.clarity" => value.as_f64(),
                _ => None,
            })
            .unwrap();
        assert!(
            clarity <= 10.0,
            "portrait clarity should be capped, got {clarity}"
        );
        let blacks = plan
            .operations
            .iter()
            .find_map(|o| match o {
                EditOperation::Set { id, value, .. } if id == "light.blacks" => value.as_f64(),
                _ => None,
            })
            .unwrap();
        assert!(
            blacks >= -20.0,
            "blacks-vs-fade conflict should be eased, got {blacks}"
        );
        validate_plan(&plan, req.classification, &[]).unwrap();

        let mut bw_req = base_req("高反差黑白", AiInputMode::Summary);
        bw_req.current_recipe.grading.shadows.sat = 25.0;
        let bw_intent = first_principles::parse_subjective_intent(&bw_req.prompt);
        let mut bw_plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: bw_req.asset_id.clone(),
            base_revision: 0,
            request_id: "ai-bw".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![
                EditOperation::Set {
                    id: "colorSaturation".into(),
                    value: serde_json::json!(-100.0),
                    reason: None,
                },
                EditOperation::Set {
                    id: "hsl.blue.lum".into(),
                    value: serde_json::json!(-30.0),
                    reason: None,
                },
            ],
        };
        first_principles::sanitize_and_enforce_guardrails(&mut bw_plan, &bw_req, &bw_intent);
        assert!(bw_plan.operations.iter().any(|op| {
            matches!(op, EditOperation::Set { id, value, .. }
                if id == "color.saturation" && value.as_f64() == Some(-100.0))
        }));
        assert!(
            !bw_plan
                .operations
                .iter()
                .any(|o| o.control_id().starts_with("hsl."))
        );
        assert!(bw_plan.operations.iter().any(|o| {
            matches!(o, EditOperation::Reset { id, .. } if id == "grading.shadows.sat")
        }));
        validate_plan(&bw_plan, bw_req.classification, &[]).unwrap();
    }

    #[test]
    fn codex_responses_sse_and_jwt_account_id_header_roundtrip() {
        let plan_json = r#"{"intentUnderstanding":"Recover sky highlights and cool shadows.","summary":"Cool highlights","operations":[{"op":"set","id":"light.highlights","value":-22,"reason":"Recover sky detail"}]}"#;
        let sse = format!(
            "event: response.output_text.delta\ndata: {}\n\nevent: response.output_text.delta\ndata: {}\n\nevent: response.completed\ndata: {{\"type\":\"response.completed\",\"response\":{{\"output_text\":{},\"usage\":{{\"input_tokens\":512,\"output_tokens\":88,\"total_tokens\":600}}}}}}\n\n",
            serde_json::json!({"type": "response.output_text.delta", "delta": &plan_json[..40]}),
            serde_json::json!({"type": "response.output_text.delta", "delta": &plan_json[40..]}),
            serde_json::to_string(plan_json).unwrap()
        );
        let (base_url, captured) = spawn_one_shot_http_server("text/event-stream", sse);

        // Synthetic JWT carrying chatgpt_account_id claim.
        let jwt_payload = base64::engine::general_purpose::URL_SAFE_NO_PAD
            .encode(r#"{"https://api.openai.com/auth":{"chatgpt_account_id":"acct_1234567890"}}"#);
        let fake_jwt = format!("eyJhbGciOiJSUzI1NiJ9.{jwt_payload}.sig");
        assert_eq!(
            extract_jwt_claim(
                &fake_jwt,
                "https://api.openai.com/auth",
                "chatgpt_account_id"
            )
            .as_deref(),
            Some("acct_1234567890")
        );

        let mut preset = find_provider("chatgpt-codex").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some(&fake_jwt), None, &mut store).unwrap();
        let payload = PromptPayload {
            system_prompt: "Return an EditPlan.",
            user_text: "Recover sky highlights.",
            preview_jpeg: None,
            reference_jpeg: None,
        };
        let resp = transport::execute_completion(&preset, &auth, &preset.default_model, &payload).unwrap();
        assert_eq!(resp.text, plan_json);
        assert_eq!(
            resp.usage,
            Some(TokenUsage {
                input_tokens: 512,
                output_tokens: 88,
                total_tokens: 600,
            })
        );
        let raw_http = captured.lock().unwrap().clone();
        assert!(raw_http.contains("POST /responses HTTP/1.1"), "{raw_http}");
        assert!(
            raw_http
                .to_ascii_lowercase()
                .contains("chatgpt-account-id: acct_1234567890"),
            "{raw_http}"
        );
        assert!(raw_http.contains("\"store\":false"), "{raw_http}");
        assert!(raw_http.contains("\"stream\":true"), "{raw_http}");
    }

    #[test]
    fn anthropic_messages_protocol_sends_x_api_key_and_parses_content_blocks() {
        let reply = serde_json::json!({
            "id": "msg_01",
            "type": "message",
            "role": "assistant",
            "usage": {"input_tokens": 310, "output_tokens": 90},
            "content": [{
                "type": "text",
                "text": "{\"intentUnderstanding\":\"Balance shadows.\",\"summary\":\"Lift shadows\",\"operations\":[{\"op\":\"set\",\"id\":\"light.shadows\",\"value\":24,\"reason\":\"Open mid-shadows\"}]}"
            }]
        })
        .to_string();
        let (base_url, captured) = spawn_one_shot_http_server("application/json", reply);

        let mut req = base_req("lift shadows gently", AiInputMode::Summary);
        req.profile = "custom-anthropic".into();
        req.base_url_override = Some(base_url);
        req.api_key = Some("sk-cp-test-key".into());

        let resp = propose_plan(&req).unwrap();
        assert_eq!(resp.provider, "custom-anthropic");
        assert_eq!(resp.plan.operations[0].control_id(), "light.shadows");
        assert_eq!(
            resp.usage,
            Some(TokenUsage {
                input_tokens: 310,
                output_tokens: 90,
                total_tokens: 400,
            })
        );
        let raw_http = captured.lock().unwrap().clone();
        assert!(
            raw_http.contains("POST /v1/messages HTTP/1.1"),
            "{raw_http}"
        );
        assert!(
            raw_http
                .to_ascii_lowercase()
                .contains("x-api-key: sk-cp-test-key"),
            "{raw_http}"
        );
        assert!(
            raw_http
                .to_ascii_lowercase()
                .contains("anthropic-version: 2023-06-01"),
            "{raw_http}"
        );
    }

    #[test]
    fn openrouter_pkce_browser_login_stores_key_with_0600_and_never_leaks_secret_in_status() {
        let (server_url, captured) = spawn_one_shot_http_server(
            "application/json",
            r#"{"key":"sk-or-v1-secret-test-value"}"#.into(),
        );
        let mut preset = find_provider("openrouter").unwrap();
        preset.oauth.as_mut().unwrap().token_url = format!("{server_url}/api/v1/auth/keys");

        let dir = tempdir().unwrap();
        let auth_path = dir.path().join("auth.json");
        let mut store = AuthStore::load_from(&auth_path).unwrap();

        let challenge =
            build_browser_login_challenge(&preset, Some("http://127.0.0.1:43210/auth/callback"))
                .unwrap();
        assert!(challenge.authorize_url.contains("openrouter.ai/auth"));
        assert!(
            challenge
                .authorize_url
                .contains("code_challenge_method=S256")
        );

        let cb = format!(
            "http://127.0.0.1:43210/auth/callback?code=or-auth-code-99&state={}",
            challenge.state
        );
        let status = complete_browser_login_manual(&preset, &challenge, &cb, &mut store).unwrap();
        assert!(status.authenticated);
        assert_eq!(status.auth_kind.as_deref(), Some("apiKey"));

        // Status JSON must never expose the raw secret.
        let status_json = serde_json::to_string(&status).unwrap();
        assert!(!status_json.contains("sk-or-v1-secret-test-value"));

        // Verify token exchange received the code_verifier.
        let http_req = captured.lock().unwrap().clone();
        assert!(http_req.contains("or-auth-code-99"), "{http_req}");
        assert!(http_req.contains(&challenge.code_verifier), "{http_req}");

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = std::fs::metadata(&auth_path).unwrap().permissions().mode() & 0o777;
            assert_eq!(mode, 0o600, "auth.json must have strict 0600 permissions");
        }
    }

    #[test]
    fn github_copilot_device_flow_and_session_exchange_work_end_to_end() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base = format!("http://{addr}");

        // Serve 3 sequential requests: device/code, oauth/access_token, copilot_internal/v2/token.
        std::thread::spawn(move || {
            for _ in 0..3 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                let body = if req.contains("POST /login/device/code") {
                    r#"{"device_code":"dev-123","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":1}"#
                } else if req.contains("POST /login/oauth/access_token") {
                    r#"{"access_token":"ghu_test_oauth_token","token_type":"bearer","scope":"read:user"}"#
                } else {
                    r#"{"token":"tid=copilot_sess_xyz","expires_at":4102444800,"endpoints":{"api":"https://api.githubcopilot.com"}}"#
                };
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
            }
        });

        let mut preset = find_provider("github-copilot").unwrap();
        let oauth = preset.oauth.as_mut().unwrap();
        oauth.device_code_url = Some(format!("{base}/login/device/code"));
        oauth.token_url = format!("{base}/login/oauth/access_token");
        oauth.session_exchange_url = Some(format!("{base}/copilot_internal/v2/token"));

        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();

        let session = start_device_login(&preset, &mut store).unwrap();
        assert_eq!(session.user_code, "ABCD-1234");

        let outcome = poll_device_login_once(&preset, &session, &mut store).unwrap();
        match outcome {
            DevicePollOutcome::Authorized { auth } => {
                assert!(auth.authenticated);
                assert_eq!(auth.auth_kind.as_deref(), Some("copilotSession"));
                assert!(auth.refreshable);
            }
            other => panic!("expected Authorized, got {other:?}"),
        }

        let resolved = resolve_runtime_auth(&preset, None, None, &mut store).unwrap();
        assert_eq!(resolved.bearer_token, "tid=copilot_sess_xyz");
        assert_eq!(resolved.base_url, "https://api.githubcopilot.com");
        assert_eq!(
            resolved
                .extra_headers
                .get("Copilot-Integration-Id")
                .map(String::as_str),
            Some("vscode-chat")
        );
    }

    #[test]
    fn qwen_resource_url_normalization_and_callback_parser_handle_variants() {
        assert_eq!(
            normalize_resource_base_url("portal.qwen.ai"),
            "https://portal.qwen.ai/v1"
        );
        assert_eq!(
            normalize_resource_base_url("https://dashscope.aliyuncs.com/compatible-mode/v1/"),
            "https://dashscope.aliyuncs.com/compatible-mode/v1"
        );
        assert_eq!(
            parse_callback_input("http://localhost:1455/auth/callback?code=abc&state=xyz").unwrap(),
            ("abc".into(), Some("xyz".into()))
        );
        assert_eq!(
            parse_callback_input("abc#xyz").unwrap(),
            ("abc".into(), Some("xyz".into()))
        );
        assert_eq!(
            parse_callback_input("bare-code-123").unwrap(),
            ("bare-code-123".into(), None)
        );
    }

    #[test]
    fn kimi_code_attaches_device_telemetry_and_coding_agent_headers_and_probes_models() {
        let models_body = serde_json::json!({
            "data": [{"id": "kimi-for-coding"}, {"id": "kimi-k2.5"}]
        })
        .to_string();
        let (base_url, captured) = spawn_one_shot_http_server("application/json", models_body);

        let mut preset = find_provider("kimi-code").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("sk-kimi-test-key"), None, &mut store).unwrap();
        let result = transport::probe_provider_connection(&preset, &auth, &preset.default_model).unwrap();
        assert!(result.ok);
        assert_eq!(result.http_status, 200);
        assert_eq!(
            result.discovered_models,
            vec!["kimi-for-coding".to_string(), "kimi-k2.5".to_string()]
        );
        let raw_http = captured.lock().unwrap().clone();
        assert!(raw_http.contains("GET /models HTTP/1.1"), "{raw_http}");
        assert!(
            raw_http
                .to_ascii_lowercase()
                .contains("user-agent: kimicli/"),
            "{raw_http}"
        );
        assert!(
            raw_http
                .to_ascii_lowercase()
                .contains("x-msh-platform: kimi_cli"),
            "{raw_http}"
        );
        assert!(
            raw_http.to_ascii_lowercase().contains("x-msh-version: 1.0.0"),
            "{raw_http}"
        );
        assert!(
            raw_http.to_ascii_lowercase().contains("x-msh-device-id:"),
            "{raw_http}"
        );
        assert!(
            raw_http.to_ascii_lowercase().contains("x-msh-os-version:"),
            "{raw_http}"
        );
    }

    #[test]
    fn minimax_anthropic_coding_uses_bearer_auth_and_omits_custom_temperature() {
        let reply = serde_json::json!({
            "id": "msg_mm_01",
            "type": "message",
            "role": "assistant",
            "usage": {"input_tokens": 180, "output_tokens": 60},
            "content": [
                {"type": "thinking", "thinking": "Inspect exposure and highlights."},
                {"type": "text", "text": "{\"intentUnderstanding\":\"Recover highlights.\",\"summary\":\"Recover sky\",\"operations\":[{\"op\":\"set\",\"id\":\"light.highlights\",\"value\":-18,\"reason\":\"Keep sky texture\"}]}"}
            ]
        })
        .to_string();
        let (base_url, captured) = spawn_one_shot_http_server("application/json", reply);

        let mut preset = find_provider("minimax-coding").unwrap();
        assert!(preset.anthropic_bearer_auth);
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("mm-coding-secret"), None, &mut store).unwrap();
        let payload = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "Recover highlights.",
            preview_jpeg: None,
            reference_jpeg: None,
        };
        let out = transport::execute_completion(&preset, &auth, &preset.default_model, &payload).unwrap();
        assert!(out.text.contains("light.highlights"));
        let raw_http = captured.lock().unwrap().clone();
        let lower = raw_http.to_ascii_lowercase();
        assert!(raw_http.contains("POST /v1/messages HTTP/1.1"), "{raw_http}");
        assert!(lower.contains("authorization: bearer mm-coding-secret"), "{raw_http}");
        assert!(!lower.contains("x-api-key:"), "{raw_http}");
        assert!(lower.contains("anthropic-version: 2023-06-01"), "{raw_http}");
        assert!(!raw_http.contains("\"temperature\""), "{raw_http}");
    }

    #[test]
    fn openai_probe_falls_back_to_ping_when_models_endpoint_returns_404() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base_url = format!("http://{addr}");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for _ in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req.clone());
                let (status, body) = if req.contains("GET /models HTTP/1.1") {
                    ("404 Not Found", r#"{"error":"not found"}"#.to_string())
                } else {
                    (
                        "200 OK",
                        serde_json::json!({
                            "choices": [{"message": {"content": "OK"}}]
                        })
                        .to_string(),
                    )
                };
                let resp = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut preset = find_provider("glm-coding").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("glm-coding-test-key"), None, &mut store).unwrap();
        let probe = transport::probe_provider_connection(&preset, &auth, "glm-5").unwrap();
        assert!(probe.ok);
        assert_eq!(probe.http_status, 200);
        assert_eq!(probe.discovered_models, vec!["glm-5".to_string()]);
        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 2);
        assert!(reqs[0].contains("GET /models HTTP/1.1"));
        assert!(reqs[1].contains("POST /chat/completions HTTP/1.1"));
    }

    #[test]
    fn reasoning_models_omit_custom_temperature_and_vision_heuristics_cover_2026_models() {
        assert!(model_disallows_custom_temperature("gpt-5.3-codex"));
        assert!(model_disallows_custom_temperature("o4-mini"));
        assert!(model_disallows_custom_temperature("openai/o3"));
        assert!(model_disallows_custom_temperature("kimi-k3.1-pro"));
        assert!(model_disallows_custom_temperature("MiniMax-M4"));
        assert!(model_disallows_custom_temperature("claude-sonnet-5-5"));
        assert!(model_disallows_custom_temperature("grok-4.7"));
        assert!(!model_disallows_custom_temperature("gpt-4.1-mini"));
        assert!(!model_disallows_custom_temperature("deepseek-chat"));
        assert!(!model_disallows_custom_temperature("glm-4.6v"));

        assert!(infer_model_supports_vision("qwen3.5-plus"));
        assert!(infer_model_supports_vision("qwen/qwen3.8-27b"));
        assert!(infer_model_supports_vision("grok-4.7"));
        assert!(infer_model_supports_vision("claude-sonnet-5-5"));
        assert!(infer_model_supports_vision("ark-code-latest"));
        assert!(infer_model_supports_vision("glm-4.6v"));
        assert!(infer_model_supports_vision("kimi-for-coding"));
        assert!(!infer_model_supports_vision("qwen3-coder-plus"));
    }

    #[test]
    fn every_vision_enabled_catalog_provider_has_vision_capable_default_model() {
        let catalog = provider_catalog();
        for p in &catalog.providers {
            if p.supports_vision && !p.default_model.is_empty() {
                assert!(
                    infer_model_supports_vision(&p.default_model),
                    "provider `{}` declares supportsVision=true but defaultModel `{}` is inferred text-only",
                    p.id,
                    p.default_model
                );
            }
        }
        assert!(find_provider("minimax-coding").unwrap().anthropic_bearer_auth);
        assert!(find_provider("minimax-coding-global").unwrap().anthropic_bearer_auth);
        assert!(!find_provider("anthropic").unwrap().anthropic_bearer_auth);
        assert_eq!(find_provider("minimax").unwrap().base_url, "https://api.minimaxi.com/v1");
        assert_eq!(find_provider("kimi-global").unwrap().base_url, "https://api.moonshot.ai/v1");
    }

    #[test]
    fn proxy_resolution_bypasses_loopback_respects_no_proxy_and_parses_macos_scutil() {
        let env_map = |pairs: &[(&str, &str)]| {
            let map: std::collections::HashMap<String, String> = pairs
                .iter()
                .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
                .collect();
            move |key: &str| map.get(key).cloned()
        };

        // Loopback targets MUST never use a proxy even when HTTPS_PROXY/HTTP_PROXY are set.
        let with_proxy = env_map(&[
            ("HTTPS_PROXY", "http://127.0.0.1:7890"),
            ("HTTP_PROXY", "http://127.0.0.1:7890"),
        ]);
        for loopback in [
            "http://127.0.0.1:11434/v1/models",
            "http://localhost:1234/v1/chat/completions",
            "http://[::1]:8080/v1/models",
        ] {
            assert_eq!(
                transport::resolve_proxy_url_with_lookup(loopback, &with_proxy, |_, _| {
                    Some("http://127.0.0.1:9999".into())
                }),
                None,
                "loopback URL `{loopback}` must bypass proxies"
            );
        }

        // Remote HTTPS uses HTTPS_PROXY and respects NO_PROXY boundaries safely.
        assert_eq!(
            transport::resolve_proxy_url_with_lookup(
                "https://api.openai.com/v1/chat/completions",
                &with_proxy,
                |_, _| None
            )
            .as_deref(),
            Some("http://127.0.0.1:7890")
        );

        let with_no_proxy = env_map(&[
            ("HTTPS_PROXY", "http://127.0.0.1:7890"),
            ("NO_PROXY", ".bigmodel.cn, api.deepseek.com:443, *.minimaxi.com"),
        ]);
        assert_eq!(
            transport::resolve_proxy_url_with_lookup(
                "https://open.bigmodel.cn/api/coding/paas/v4/chat/completions",
                &with_no_proxy,
                |_, _| None
            ),
            None
        );
        assert_eq!(
            transport::resolve_proxy_url_with_lookup(
                "https://api.deepseek.com/chat/completions",
                &with_no_proxy,
                |_, _| None
            ),
            None
        );
        assert_eq!(
            transport::resolve_proxy_url_with_lookup(
                "https://api.minimaxi.com/anthropic/v1/messages",
                &with_no_proxy,
                |_, _| None
            ),
            None
        );
        // Suffix must match on domain boundary only, never `evil-bigmodel.cn`.
        assert_eq!(
            transport::resolve_proxy_url_with_lookup(
                "https://evil-bigmodel.cn/v1/chat/completions",
                &with_no_proxy,
                |_, _| None
            )
            .as_deref(),
            Some("http://127.0.0.1:7890")
        );

        // macOS `scutil --proxy` parsing: HTTPS enabled, HTTP fallback, ExceptionsList, disabled.
        let scutil_https = "\
<dictionary> {
  ExceptionsList : <array> {
    0 : *.local
    1 : 169.254/16
    2 : api.internal.example
  }
  HTTPEnable : 1
  HTTPPort : 7890
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 1
  HTTPSPort : 7891
  HTTPSProxy : 127.0.0.1
}";
        assert_eq!(
            transport::parse_macos_scutil_proxy(scutil_https, "https", "api.openai.com").as_deref(),
            Some("http://127.0.0.1:7891")
        );
        assert_eq!(
            transport::parse_macos_scutil_proxy(scutil_https, "http", "example.com").as_deref(),
            Some("http://127.0.0.1:7890")
        );
        assert_eq!(
            transport::parse_macos_scutil_proxy(scutil_https, "https", "api.internal.example"),
            None
        );

        let scutil_http_only = "\
<dictionary> {
  HTTPEnable : 1
  HTTPPort : 8888
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 0
}";
        assert_eq!(
            transport::parse_macos_scutil_proxy(scutil_http_only, "https", "api.openai.com")
                .as_deref(),
            Some("http://127.0.0.1:8888")
        );

        let scutil_disabled = "<dictionary> {\n  HTTPEnable : 0\n  HTTPSEnable : 0\n}";
        assert_eq!(
            transport::parse_macos_scutil_proxy(scutil_disabled, "https", "api.openai.com"),
            None
        );

        // Dead loopback proxy port must be detected and skipped, while a live port is accepted.
        let live_listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let live_port = live_listener.local_addr().unwrap().port();
        assert!(transport::is_proxy_reachable(&format!("http://127.0.0.1:{live_port}")));
        drop(live_listener);
        assert!(!transport::is_proxy_reachable(&format!("http://127.0.0.1:{live_port}")));
    }

    #[test]
    fn openai_wire_payload_omits_temperature_for_reasoning_models_and_keeps_it_for_standard_models() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base_url = format!("http://{addr}");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for _ in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req);
                let body = serde_json::json!({
                    "choices": [{
                        "message": {
                            "content": "{\"intentUnderstanding\":\"OK\",\"summary\":\"OK\",\"operations\":[{\"op\":\"set\",\"id\":\"light.contrast\",\"value\":8}]}"
                        }
                    }]
                })
                .to_string();
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut preset = find_provider("openai").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("sk-test-openai"), None, &mut store).unwrap();
        let payload = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "Add subtle contrast.",
            preview_jpeg: None,
            reference_jpeg: None,
        };

        let _ = transport::execute_completion(&preset, &auth, "gpt-5-mini", &payload).unwrap();
        let _ = transport::execute_completion(&preset, &auth, "gpt-4.1-mini", &payload).unwrap();

        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 2);
        assert!(!reqs[0].contains("\"temperature\""), "reasoning model must omit temperature: {}", reqs[0]);
        assert!(reqs[1].contains("\"temperature\":0.1"), "standard model should include temperature: {}", reqs[1]);
    }

    #[test]
    fn minimax_coding_discover_and_probe_fallback_use_bearer_auth_and_4096_max_tokens() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base_url = format!("http://{addr}/anthropic");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for idx in 0..3 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req);
                let (status, body) = match idx {
                    // 1. discover_models GET /anthropic/v1/models -> 200
                    0 => ("200 OK", r#"{"data":[{"id":"MiniMax-M4"}]}"#.to_string()),
                    // 2. probe GET /anthropic/v1/models -> 404 (triggers ping fallback)
                    1 => ("404 Not Found", r#"{"error":"models endpoint disabled"}"#.to_string()),
                    // 3. probe fallback POST /anthropic/v1/messages -> 200
                    _ => (
                        "200 OK",
                        r#"{"content":[{"type":"text","text":"OK"}],"usage":{"input_tokens":5,"output_tokens":2}}"#
                            .to_string(),
                    ),
                };
                let resp = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut preset = find_provider("minimax-coding").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("mm-plan-token"), None, &mut store).unwrap();

        let models = transport::discover_models(&preset, &auth).unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "MiniMax-M4");
        assert!(models[0].supports_vision);

        let probe = transport::probe_provider_connection(&preset, &auth, "MiniMax-M4").unwrap();
        assert!(probe.ok);
        assert_eq!(probe.http_status, 200);

        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 3);
        for req in reqs.iter() {
            let lower = req.to_ascii_lowercase();
            assert!(lower.contains("authorization: bearer mm-plan-token"), "{req}");
            assert!(!lower.contains("x-api-key:"), "{req}");
            assert!(lower.contains("anthropic-version: 2023-06-01"), "{req}");
        }
        assert!(reqs[2].contains("\"max_tokens\":4096"), "{}", reqs[2]);
        assert!(!reqs[2].contains("\"temperature\""), "{}", reqs[2]);
    }

    #[test]
    fn codex_discovery_headers_and_incomplete_sse_events_work() {
        let preset = find_provider("chatgpt-codex").unwrap();
        assert_eq!(preset.default_model, "gpt-5.3-codex");
        assert_eq!(preset.extra_headers.get("version").map(String::as_str), Some("0.19.0"));
        assert_eq!(
            preset.extra_headers.get("originator").map(String::as_str),
            Some("codex_cli_rs")
        );
        assert_eq!(
            preset.extra_headers.get("OpenAI-Beta").map(String::as_str),
            Some("responses=experimental")
        );

        let dummy_auth = ResolvedAuth {
            bearer_token: "tok".into(),
            base_url: preset.base_url.clone(),
            account_id: Some("acct_1".into()),
            extra_headers: preset.extra_headers.clone(),
            source: "test".into(),
        };
        let models = transport::discover_models(&preset, &dummy_auth).unwrap();
        assert!(models.iter().any(|m| m.id == "gpt-5.3-codex" && m.supports_vision));
        assert!(models.iter().any(|m| m.id == "gpt-5.2-codex" && m.supports_vision));

        // Verify `response.incomplete` SSE event still extracts text & usage cleanly.
        let sse = "event: response.incomplete\ndata: {\"type\":\"response.incomplete\",\"response\":{\"output\":[{\"content\":[{\"text\":\"{\\\"operations\\\":[]}\"}]}],\"usage\":{\"input_tokens\":100,\"output_tokens\":20,\"total_tokens\":120}}}\n\n";
        let (text, usage) = transport::parse_codex_sse_stream(std::io::Cursor::new(sse)).unwrap();
        assert_eq!(text, "{\"operations\":[]}");
        assert_eq!(
            usage,
            Some(TokenUsage {
                input_tokens: 100,
                output_tokens: 20,
                total_tokens: 120,
            })
        );
    }

    #[test]
    fn github_copilot_sends_api_version_and_conditional_vision_header() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base_url = format!("http://{addr}");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for _ in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req);
                let body = serde_json::json!({
                    "choices": [{"message": {"content": "{\"operations\":[]}"}}]
                })
                .to_string();
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut preset = find_provider("github-copilot").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("tid=copilot_sess_token"), None, &mut store).unwrap();

        let text_payload = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "Text only",
            preview_jpeg: None,
            reference_jpeg: None,
        };
        let vision_payload = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "With preview",
            preview_jpeg: Some(b"\xff\xd8\xff\xe0test"),
            reference_jpeg: None,
        };
        let _ = transport::execute_completion(&preset, &auth, "gpt-4.1", &text_payload).unwrap();
        let _ = transport::execute_completion(&preset, &auth, "gpt-4.1", &vision_payload).unwrap();

        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 2);
        let r0 = reqs[0].to_ascii_lowercase();
        let r1 = reqs[1].to_ascii_lowercase();
        assert!(r0.contains("x-github-api-version: 2025-04-01"), "{}", reqs[0]);
        assert!(!r0.contains("copilot-vision-request"), "{}", reqs[0]);
        assert!(r1.contains("x-github-api-version: 2025-04-01"), "{}", reqs[1]);
        assert!(r1.contains("copilot-vision-request: true"), "{}", reqs[1]);
    }

    #[test]
    fn kimi_code_device_oauth_flow_sends_complete_msh_telemetry_headers() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base = format!("http://{addr}");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for idx in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req);
                let body = if idx == 0 {
                    r#"{"device_code":"kimi-dev-1","user_code":"KIMI-99","verification_uri":"https://auth.kimi.com/device","expires_in":600,"interval":1}"#
                } else {
                    r#"{"access_token":"kimi-oauth-access","refresh_token":"kimi-oauth-refresh","expires_in":3600,"token_type":"Bearer"}"#
                };
                let resp = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut preset = find_provider("kimi-code").unwrap();
        let oauth = preset.oauth.as_mut().unwrap();
        oauth.device_code_url = Some(format!("{base}/api/oauth/device_authorization"));
        oauth.token_url = format!("{base}/api/oauth/token");

        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let session = start_device_login(&preset, &mut store).unwrap();
        assert_eq!(session.user_code, "KIMI-99");
        let outcome = poll_device_login_once(&preset, &session, &mut store).unwrap();
        assert!(matches!(outcome, DevicePollOutcome::Authorized { .. }));

        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 2);
        for req in reqs.iter() {
            let lower = req.to_ascii_lowercase();
            assert!(lower.contains("user-agent: kimicli/1.0.0"), "{req}");
            assert!(lower.contains("x-msh-platform: kimi_cli"), "{req}");
            assert!(lower.contains("x-msh-version: 1.0.0"), "{req}");
            assert!(lower.contains("x-msh-device-id:"), "{req}");
            assert!(lower.contains("x-msh-device-name:"), "{req}");
            assert!(lower.contains("x-msh-device-model:"), "{req}");
            assert!(lower.contains("x-msh-os-version:"), "{req}");
        }
    }

    #[test]
    fn loopback_browser_oauth_skips_favicon_and_accepts_ipv4_and_ipv6_callbacks() {
        let targets: Vec<&str> = if TcpListener::bind(("::1", 0)).is_ok() {
            vec!["127.0.0.1", "::1"]
        } else {
            vec!["127.0.0.1"]
        };

        for bind_host in targets {
            let (token_server_url, _) = spawn_one_shot_http_server(
                "application/json",
                r#"{"key":"sk-or-v1-loopback-verified"}"#.into(),
            );
            let mut preset = find_provider("openrouter").unwrap();
            let oauth = preset.oauth.as_mut().unwrap();
            oauth.token_url = format!("{token_server_url}/api/v1/auth/keys");
            oauth.loopback_port = None;
            oauth.redirect_uri = None;

            let dir = tempdir().unwrap();
            let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
            let host_owned = bind_host.to_string();

            let status = run_loopback_browser_login(
                &preset,
                std::time::Duration::from_secs(5),
                &mut store,
                move |challenge| {
                    let cb_url = url::Url::parse(&challenge.redirect_uri).unwrap();
                    let port = cb_url.port().unwrap();
                    let state = challenge.state.clone();
                    std::thread::spawn(move || {
                        let addr = if host_owned == "::1" {
                            format!("[::1]:{port}")
                        } else {
                            format!("127.0.0.1:{port}")
                        };
                        // 1. Send /favicon.ico first; server must reply 404 and keep waiting.
                        if let Ok(mut s) = std::net::TcpStream::connect(&addr) {
                            let _ = s.write_all(b"GET /favicon.ico HTTP/1.1\r\nHost: localhost\r\n\r\n");
                            let mut resp = [0u8; 128];
                            let n = s.read(&mut resp).unwrap_or(0);
                            assert!(String::from_utf8_lossy(&resp[..n]).contains("404"));
                        }
                        // 2. Send real OAuth callback with matching state.
                        let mut s = std::net::TcpStream::connect(&addr).unwrap();
                        let req = format!(
                            "GET /auth/callback?code=cb-code-ok&state={state} HTTP/1.1\r\nHost: localhost\r\n\r\n"
                        );
                        s.write_all(req.as_bytes()).unwrap();
                        let mut resp = [0u8; 512];
                        let n = s.read(&mut resp).unwrap_or(0);
                        assert!(String::from_utf8_lossy(&resp[..n]).contains("200 OK"));
                    });
                },
            )
            .unwrap();

            assert!(status.authenticated, "failed for loopback host {bind_host}");
            assert_eq!(status.auth_kind.as_deref(), Some("apiKey"));
        }
    }

    #[test]
    fn openai_sse_streaming_emits_reasoning_and_content_chunks_and_captures_usage() {
        let sse = concat!(
            "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"Analyzing sky highlights... \"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"{\\\"intentUnderstanding\\\":\\\"Recover sky\\\",\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"\\\"summary\\\":\\\"Sky\\\",\\\"operations\\\":[{\\\"op\\\":\\\"set\\\",\\\"id\\\":\\\"light.highlights\\\",\\\"value\\\":-20,\\\"reason\\\":\\\"Hold clouds\\\"}]}\"}}]}\n\n",
            "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":420,\"completion_tokens\":95,\"total_tokens\":515}}\n\n",
            "data: [DONE]\n\n"
        )
        .to_string();
        let (base_url, captured) = spawn_one_shot_http_server("text/event-stream", sse);

        let mut req = base_req("recover sky highlights", AiInputMode::Summary);
        req.profile = "lmstudio".into();
        req.base_url_override = Some(base_url);

        let mut chunks = Vec::<String>::new();
        let mut cb = |chunk: &str| chunks.push(chunk.to_string());
        let resp = propose_plan_streaming(&req, Some(&mut cb)).unwrap();
        assert_eq!(resp.plan.operations[0].control_id(), "light.highlights");
        assert_eq!(
            resp.usage,
            Some(TokenUsage {
                input_tokens: 420,
                output_tokens: 95,
                total_tokens: 515,
            })
        );
        assert_eq!(chunks.len(), 3);
        assert!(chunks[0].contains("Analyzing sky highlights"));
        assert!(chunks[1].contains("intentUnderstanding"));
        let raw_http = captured.lock().unwrap().clone();
        assert!(raw_http.contains("\"stream\":true"), "{raw_http}");
        assert!(raw_http.contains("\"include_usage\":true"), "{raw_http}");
    }

    #[test]
    fn openai_sse_streaming_retries_without_stream_options_on_400() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let base_url = format!("http://{addr}");
        let captured = Arc::new(Mutex::new(Vec::<String>::new()));
        let captured_clone = Arc::clone(&captured);

        std::thread::spawn(move || {
            for idx in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    break;
                };
                let req = read_http_request(&mut stream);
                captured_clone.lock().unwrap().push(req);
                let (status, ctype, body) = if idx == 0 {
                    ("400 Bad Request", "application/json", r#"{"error":"unknown field stream_options"}"#.to_string())
                } else {
                    (
                        "200 OK",
                        "text/event-stream",
                        "data: {\"choices\":[{\"delta\":{\"content\":\"{\\\"operations\\\":[{\\\"op\\\":\\\"set\\\",\\\"id\\\":\\\"light.contrast\\\",\\\"value\\\":10}]}\"}}]}\n\ndata: [DONE]\n\n".to_string(),
                    )
                };
                let resp = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: {ctype}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                    body.len(),
                    body
                );
                let _ = stream.write_all(resp.as_bytes());
                let _ = stream.flush();
            }
        });

        let mut req = base_req("add subtle contrast", AiInputMode::Summary);
        req.profile = "lmstudio".into();
        req.base_url_override = Some(base_url);
        let mut streamed = String::new();
        let mut cb = |chunk: &str| streamed.push_str(chunk);
        let resp = propose_plan_streaming(&req, Some(&mut cb)).unwrap();
        assert_eq!(resp.plan.operations[0].control_id(), "light.contrast");
        assert!(streamed.contains("light.contrast"));
        let reqs = captured.lock().unwrap();
        assert_eq!(reqs.len(), 2);
        assert!(reqs[0].contains("\"stream_options\""));
        assert!(!reqs[1].contains("\"stream_options\""));
        assert!(reqs[1].contains("\"stream\":true"));
    }

    #[test]
    fn anthropic_sse_streaming_emits_thinking_and_text_deltas_and_captures_usage() {
        let sse = concat!(
            "event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"usage\":{\"input_tokens\":300,\"output_tokens\":1}}}\n\n",
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"Checking contrast... \"}}\n\n",
            "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"{\\\"operations\\\":[{\\\"op\\\":\\\"set\\\",\\\"id\\\":\\\"light.shadows\\\",\\\"value\\\":18}]}\"}}\n\n",
            "event: message_delta\ndata: {\"type\":\"message_delta\",\"usage\":{\"output_tokens\":80}}\n\n"
        )
        .to_string();
        let (base_url, captured) = spawn_one_shot_http_server("text/event-stream", sse);

        let mut preset = find_provider("minimax-coding").unwrap();
        preset.base_url = base_url;
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let auth = resolve_runtime_auth(&preset, Some("mm-stream-key"), None, &mut store).unwrap();
        let payload = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "Open shadows.",
            preview_jpeg: None,
            reference_jpeg: None,
        };
        let mut chunks = Vec::<String>::new();
        let mut cb = |chunk: &str| chunks.push(chunk.to_string());
        let out = transport::execute_completion_streaming(
            &preset,
            &auth,
            &preset.default_model,
            &payload,
            Some(&mut cb),
        )
        .unwrap();
        assert!(out.text.contains("light.shadows"));
        assert_eq!(
            out.usage,
            Some(TokenUsage {
                input_tokens: 300,
                output_tokens: 80,
                total_tokens: 380,
            })
        );
        assert_eq!(chunks.len(), 2);
        assert!(chunks[0].contains("Checking contrast"));
        let raw_http = captured.lock().unwrap().clone();
        assert!(raw_http.contains("\"stream\":true"), "{raw_http}");
    }

    #[test]
    fn byok_url_normalization_key_hints_vision_inference_and_named_profiles_work() {
        // Cherry Studio '#' verbatim stop marker and anti-duplicate suffix rules
        assert_eq!(
            resolve_request_url(
                "https://api.example.com/v1/",
                WireProtocol::OpenAiChatCompletions
            ),
            "https://api.example.com/v1/chat/completions"
        );
        assert_eq!(
            resolve_request_url(
                "https://api.example.com/v1/chat/completions",
                WireProtocol::OpenAiChatCompletions
            ),
            "https://api.example.com/v1/chat/completions"
        );
        assert_eq!(
            resolve_request_url(
                "https://proxy.example.com/custom-endpoint#",
                WireProtocol::OpenAiChatCompletions
            ),
            "https://proxy.example.com/custom-endpoint"
        );
        assert_eq!(
            resolve_request_url(
                "https://api.anthropic.com/v1",
                WireProtocol::AnthropicMessages
            ),
            "https://api.anthropic.com/v1/messages"
        );
        assert_eq!(
            resolve_request_url(
                "https://api.minimaxi.com/anthropic",
                WireProtocol::AnthropicMessages
            ),
            "https://api.minimaxi.com/anthropic/v1/messages"
        );

        // Key mismatch hints
        assert!(inspect_api_key_mismatch_hint("openai", "sk-ant-api03-abc").is_some());
        assert!(inspect_api_key_mismatch_hint("glm", "sk-sp-12345").is_some());
        assert!(inspect_api_key_mismatch_hint("openai", "sk-proj-abc\n").is_some());
        assert!(inspect_api_key_mismatch_hint("openai", "Bearer sk-proj-abc").is_some());
        assert!(inspect_api_key_mismatch_hint("anthropic", "sk-ant-api03-abc").is_none());
        assert!(inspect_api_key_mismatch_hint("bailian-coding", "sk-sp-12345").is_none());

        // Vision model capability heuristics
        assert!(infer_model_supports_vision("Qwen/Qwen2.5-VL-72B-Instruct"));
        assert!(infer_model_supports_vision("gpt-4.1-mini"));
        assert!(infer_model_supports_vision("claude-sonnet-4-5"));
        assert!(!infer_model_supports_vision("deepseek-chat"));
        assert!(!infer_model_supports_vision("qwen3-coder-plus"));

        // Named connection profiles persist in auth.json cleanly without mixing secrets
        let dir = tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let saved = store
            .save_profile(
                ConnectionProfile {
                    name: "Studio-Gateway".into(),
                    provider_id: "custom".into(),
                    model: Some("qwen2.5-vl-72b".into()),
                    base_url: Some("https://gateway.example.com/v1".into()),
                    supports_vision_override: Some(true),
                    credential_env: None,
                    updated_at: 0,
                },
                None,
            )
            .unwrap();
        assert_eq!(saved.name, "studio-gateway");
        let (preset, slot, eff_model, eff_base) =
            resolve_profile_or_provider("studio-gateway", None, None, &store).unwrap();
        assert_eq!(preset.id, "custom");
        assert_eq!(slot, "studio-gateway");
        assert_eq!(eff_model.as_deref(), Some("qwen2.5-vl-72b"));
        assert_eq!(eff_base.as_deref(), Some("https://gateway.example.com/v1"));
        assert!(matches!(
            resolve_profile_or_provider(
                "studio-gateway",
                None,
                Some("https://another-gateway.example.com/v1"),
                &store,
            ),
            Err(AiError::EndpointMismatch(slot)) if slot == "studio-gateway"
        ));
        assert!(store.delete_profile("studio-gateway").unwrap());
        assert!(store.get_profile("studio-gateway").is_none());
    }
}
