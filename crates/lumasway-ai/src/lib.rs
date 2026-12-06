//! LumaSway BYOK AI advisor (L2) with Photography Grading Knowledge Base RAG and full reasoning.
//!
//! Every proposed plan carries:
//! - `intent_understanding`: explicit explanation of how the agent interpreted the user's goal
//!   and the current photo's lighting/color diagnosis.
//! - `knowledge_references`: cited photography style guides & sources that grounded the plan.
//! - Per-operation `reason`: why each specific slider/curve/HSL/grading action is proposed.

pub mod first_principles;

use base64::Engine as _;
use lumasway_contract::{
    ContractError, EditOperation, EditPlan, EditRecipe, ErrorCode, InputClassification,
    LocalizedText, SCHEMA_VERSION, SmartPreset, StyleSource, control_catalog, validate_plan,
};
use lumasway_imaging::{GradingScope, ImageStats, PhotoAnalysis};
use lumasway_store::LutRecord;
use serde::{Deserialize, Serialize};
use std::time::Duration;
use thiserror::Error;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderPreset {
    pub id: String,
    pub display_name: LocalizedText,
    pub region: String,
    pub base_url: String,
    pub default_model: String,
    pub env_var: String,
    pub supports_vision: bool,
    pub offline: bool,
}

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
    pub intent_understanding: String,
    pub knowledge_references: Vec<KnowledgeCitation>,
    pub plan: EditPlan,
}

#[derive(Debug, Error)]
pub enum AiError {
    #[error("unknown provider profile `{0}`")]
    UnknownProvider(String),
    #[error("missing API key for provider `{provider}`; set environment variable `{env_var}` or configure Keychain")]
    MissingApiKey { provider: String, env_var: String },
    #[error("sending image previews requires explicit `--allow-media-to {0}` matching the selected profile")]
    MediaConsentRequired(String),
    #[error("refusing insecure non-HTTPS endpoint `{0}` for remote provider")]
    InsecureEndpoint(String),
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

impl AiError {
    pub fn error_code(&self) -> ErrorCode {
        match self {
            Self::UnknownProvider(_) | Self::InsecureEndpoint(_) | Self::InvalidModelOutput(_) => {
                ErrorCode::ErrInvalidInput
            }
            Self::MissingApiKey { .. } | Self::AuthFailed(_) => ErrorCode::ErrAuthFailed,
            Self::MediaConsentRequired(_) => ErrorCode::ErrPolicyRefused,
            Self::Transient { .. } | Self::Transport(_) => ErrorCode::ErrTransientProvider,
            Self::Contract(e) => e.error_code(),
        }
    }
}

pub fn provider_presets() -> Vec<ProviderPreset> {
    vec![
        ProviderPreset {
            id: "mock".into(),
            display_name: LocalizedText::new("Offline Style Advisor", "离线风格与诊断顾问"),
            region: "local".into(),
            base_url: "offline://mock".into(),
            default_model: "lumasway-kb-advisor-v2".into(),
            env_var: "".into(),
            supports_vision: false,
            offline: true,
        },
        ProviderPreset {
            id: "glm".into(),
            display_name: LocalizedText::new("Zhipu GLM (Open Platform)", "智谱 GLM（开放平台）"),
            region: "cn".into(),
            base_url: "https://open.bigmodel.cn/api/paas/v4".into(),
            default_model: "glm-4.5v".into(),
            env_var: "GLM_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
        ProviderPreset {
            id: "deepseek".into(),
            display_name: LocalizedText::new("DeepSeek (Open Platform)", "DeepSeek（开放平台）"),
            region: "cn".into(),
            base_url: "https://api.deepseek.com".into(),
            default_model: "deepseek-chat".into(),
            env_var: "DEEPSEEK_API_KEY".into(),
            supports_vision: false,
            offline: false,
        },
        ProviderPreset {
            id: "minimax".into(),
            display_name: LocalizedText::new("MiniMax (Open Platform)", "MiniMax（开放平台）"),
            region: "cn".into(),
            base_url: "https://api.minimax.cn/v1".into(),
            default_model: "MiniMax-M4".into(),
            env_var: "MINIMAX_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
        ProviderPreset {
            id: "kimi".into(),
            display_name: LocalizedText::new("Kimi / Moonshot (Open Platform)", "Kimi / 月之暗面（开放平台）"),
            region: "cn".into(),
            base_url: "https://api.moonshot.cn/v1".into(),
            default_model: "kimi-k3.1-pro".into(),
            env_var: "KIMI_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
        ProviderPreset {
            id: "openai".into(),
            display_name: LocalizedText::new("OpenAI", "OpenAI"),
            region: "global".into(),
            base_url: "https://api.openai.com/v1".into(),
            default_model: "gpt-4.1-mini".into(),
            env_var: "OPENAI_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
        ProviderPreset {
            id: "openrouter".into(),
            display_name: LocalizedText::new("OpenRouter", "OpenRouter"),
            region: "global".into(),
            base_url: "https://openrouter.ai/api/v1".into(),
            default_model: "openai/gpt-4.1-mini".into(),
            env_var: "OPENROUTER_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
        ProviderPreset {
            id: "ollama".into(),
            display_name: LocalizedText::new("Ollama (Local)", "Ollama（本机离线）"),
            region: "local".into(),
            base_url: "http://127.0.0.1:11434/v1".into(),
            default_model: "qwen2.5vl".into(),
            env_var: "OLLAMA_API_KEY".into(),
            supports_vision: true,
            offline: true,
        },
        ProviderPreset {
            id: "custom".into(),
            display_name: LocalizedText::new("Custom OpenAI-Compatible", "自定义 OpenAI 兼容端点"),
            region: "custom".into(),
            base_url: "".into(),
            default_model: "".into(),
            env_var: "LUMASWAY_API_KEY".into(),
            supports_vision: true,
            offline: false,
        },
    ]
}

pub fn find_provider(id: &str) -> Option<ProviderPreset> {
    provider_presets()
        .into_iter()
        .find(|p| p.id.eq_ignore_ascii_case(id))
}

fn validate_endpoint_security(url: &str) -> Result<(), AiError> {
    if url.starts_with("https://")
        || url.starts_with("http://127.0.0.1")
        || url.starts_with("http://localhost")
    {
        return Ok(());
    }
    Err(AiError::InsecureEndpoint(url.to_string()))
}

/// Retrieve top matching photography grading styles using lexical + first-principles axis matching.
pub fn retrieve_matching_styles(prompt: &str, max_results: usize) -> Vec<SmartPreset> {
    first_principles::retrieve_matching_styles_first_principles(prompt, max_results)
}

pub fn propose_plan(req: &AiPlanRequest) -> Result<AiPlanResponse, AiError> {
    let preset = find_provider(&req.profile)
        .ok_or_else(|| AiError::UnknownProvider(req.profile.clone()))?;

    if req.input_mode == AiInputMode::Preview || req.reference_jpeg.is_some() {
        let consented = req
            .allow_media_to
            .as_deref()
            .is_some_and(|allowed| allowed.eq_ignore_ascii_case(&preset.id));
        if !consented {
            return Err(AiError::MediaConsentRequired(preset.id));
        }
    }

    let matched_styles = retrieve_matching_styles(&req.prompt, 2);
    let citations: Vec<KnowledgeCitation> = matched_styles
        .iter()
        .map(|s| KnowledgeCitation {
            style_id: s.id.clone(),
            style_name: s.name.clone(),
            sources: s.sources.clone(),
        })
        .collect();

    if preset.id == "mock" {
        let (intent, plan) = first_principles::synthesize_first_principles_plan(req, &matched_styles);
        let lut_hashes: Vec<String> = req.luts.iter().map(|l| l.sha256.clone()).collect();
        validate_plan(&plan, req.classification, &lut_hashes)?;
        return Ok(AiPlanResponse {
            provider: preset.id,
            model: preset.default_model,
            input_mode: req.input_mode,
            sent_image_bytes: 0,
            intent_understanding: intent,
            knowledge_references: citations,
            plan,
        });
    }

    let base_url = req
        .base_url_override
        .clone()
        .or_else(|| std::env::var("LUMASWAY_BASE_URL").ok())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| preset.base_url.clone());
    validate_endpoint_security(&base_url)?;

    let model = req
        .model_override
        .clone()
        .or_else(|| std::env::var("LUMASWAY_MODEL").ok())
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| preset.default_model.clone());

    let api_key = req
        .api_key
        .clone()
        .or_else(|| std::env::var("LUMASWAY_API_KEY").ok())
        .or_else(|| {
            if preset.env_var.is_empty() {
                None
            } else {
                std::env::var(&preset.env_var).ok()
            }
        });

    let api_key = match api_key {
        Some(k) if !k.trim().is_empty() => k,
        _ if preset.id == "ollama" => "ollama".into(),
        _ => {
            return Err(AiError::MissingApiKey {
                provider: preset.id,
                env_var: if preset.env_var.is_empty() {
                    "LUMASWAY_API_KEY".into()
                } else {
                    preset.env_var
                },
            });
        }
    };

    let (body, sent_image_bytes) = build_chat_completions_payload(req, &model, &matched_styles);
    let url = format!("{}/chat/completions", base_url.trim_end_matches('/'));

    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(15))
        .timeout(Duration::from_secs(60))
        .redirects(0)
        .build();

    let resp = agent
        .post(&url)
        .set("Authorization", &format!("Bearer {api_key}"))
        .set("Content-Type", "application/json")
        .send_json(body);

    let json: serde_json::Value = match resp {
        Ok(r) => r
            .into_json()
            .map_err(|e| AiError::InvalidModelOutput(e.to_string()))?,
        Err(ureq::Error::Status(code, r)) => {
            let text = r.into_string().unwrap_or_default();
            if code == 401 || code == 403 {
                return Err(AiError::AuthFailed(code));
            }
            return Err(AiError::Transient {
                status: code,
                detail: text.chars().take(240).collect(),
            });
        }
        Err(ureq::Error::Transport(t)) => return Err(AiError::Transport(t.to_string())),
    };

    let content = json
        .pointer("/choices/0/message/content")
        .and_then(|v| v.as_str())
        .ok_or_else(|| AiError::InvalidModelOutput("missing choices[0].message.content".into()))?;

    let mut plan = parse_model_plan_json(content, req)?;
    plan.schema_version = SCHEMA_VERSION;
    plan.asset_id = req.asset_id.clone();
    plan.base_revision = req.base_revision;
    plan.request_id = req.request_id.clone();

    let decoded_intent = first_principles::parse_subjective_intent(&req.prompt);
    let _guardrail_notes =
        first_principles::sanitize_and_enforce_guardrails(&mut plan, req, &decoded_intent);

    let lut_hashes: Vec<String> = req.luts.iter().map(|l| l.sha256.clone()).collect();
    validate_plan(&plan, req.classification, &lut_hashes)?;

    let intent = plan
        .intent_understanding
        .clone()
        .or_else(|| plan.summary.clone())
        .unwrap_or_else(|| req.prompt.clone());

    Ok(AiPlanResponse {
        provider: preset.id,
        model,
        input_mode: req.input_mode,
        sent_image_bytes,
        intent_understanding: intent,
        knowledge_references: citations,
        plan,
    })
}

fn build_chat_completions_payload(
    req: &AiPlanRequest,
    model: &str,
    matched_styles: &[SmartPreset],
) -> (serde_json::Value, usize) {
    let applicable_controls: Vec<serde_json::Value> = control_catalog()
        .into_iter()
        .filter(|c| req.classification.allows(c.applicability))
        .map(|c| {
            serde_json::json!({
                "id": c.id,
                "unit": c.unit,
                "min": c.min,
                "max": c.max,
            })
        })
        .collect();

    let kb_context: Vec<serde_json::Value> = matched_styles
        .iter()
        .map(|s| {
            serde_json::json!({
                "id": s.id,
                "name": s.name,
                "tonalProfile": s.tonal_profile,
                "colorRoles": s.color_roles,
                "guidance": s.guidance,
                "pitfalls": s.pitfalls,
                "referenceOperations": s.operations,
                "sources": s.sources,
            })
        })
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
         (5) Propose a small, reviewable plan with a visible check for each edit. Guardrails: do not stack light.blacks < -25 with effects.fade > 15; keep detail.clarity gentle on portraits/airy looks; for pure monochrome (color.saturation = -100), omit HSL ops and reset downstream colorizing controls (grading.*.sat, curve.red/green/blue, look.lut). \
         Output ONLY valid JSON with this exact schema: \
         {{\"intentUnderstanding\": \"<2-3 sentences explaining: (a) measured telemetry diagnosis, (b) how you decomposed the user's aesthetic goal into Tonal Quadrant + Dominant/Focal/Supporting color roles, and (c) what you protected>\", \
           \"summary\": \"<1-sentence summary>\", \
           \"operations\": [{{\"op\": \"set\", \"id\": \"...\", \"value\": ..., \"reason\": \"<causal explanation of the visual target and a visible check / avoided side-effect>\"}}]}}. \
         Allowed controls for {:?}: {}. \
         Imported LUTs: {}. \
         Relevant Photography Knowledge Base references (adapt to this photo's telemetry rather than blindly copying): {}.",
        req.classification,
        wb_hint,
        req.classification,
        serde_json::to_string(&applicable_controls).unwrap_or_default(),
        serde_json::to_string(&req.luts).unwrap_or_default(),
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

    let user_text = format!(
        "User request: {}\nDecoded first-principles axes hint: {}\nCurrent recipe: {}\nPhoto statistics & diagnoses: {}\n3-band tonal/hue GradingScope: {}\nPhotographic PhotoAnalysis summary: {}",
        req.prompt,
        decoded_intent.describe_axes(),
        serde_json::to_string(&req.current_recipe).unwrap_or_default(),
        serde_json::to_string(&req.stats).unwrap_or_default(),
        scope_json,
        analysis_json,
    );

    let mut sent_bytes = 0usize;
    let user_content = if req.input_mode == AiInputMode::Preview {
        let mut parts = vec![serde_json::json!({"type": "text", "text": user_text})];
        if let Some(ref bytes) = req.preview_jpeg {
            sent_bytes += bytes.len();
            let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
            parts.push(serde_json::json!({
                "type": "image_url",
                "image_url": {"url": format!("data:image/jpeg;base64,{b64}")}
            }));
        }
        if let Some(ref bytes) = req.reference_jpeg {
            sent_bytes += bytes.len();
            let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
            parts.push(serde_json::json!({
                "type": "image_url",
                "image_url": {"url": format!("data:image/jpeg;base64,{b64}")}
            }));
        }
        serde_json::Value::Array(parts)
    } else {
        serde_json::Value::String(user_text)
    };

    let body = serde_json::json!({
        "model": model,
        "temperature": 0.1,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_content}
        ]
    });
    (body, sent_bytes)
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
    fn preview_mode_without_consent_refused_with_exit_8() {
        let req = base_req("cool sky", AiInputMode::Preview);
        assert_eq!(
            propose_plan(&req).unwrap_err().error_code(),
            ErrorCode::ErrPolicyRefused
        );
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
        assert!(ids.contains(&"light.blacks"), "expected black endpoint anchor, got {ids:?}");
        assert!(ids.contains(&"light.whites"), "expected white endpoint anchor, got {ids:?}");
        assert!(ids.contains(&"light.dehaze"), "expected dehaze, got {ids:?}");
        assert!(
            !ids.contains(&"light.exposure"),
            "hazy balanced frame should not blindly boost exposure: {ids:?}"
        );
    }

    #[test]
    fn dark_moody_intent_on_dark_photo_does_not_force_brightening() {
        let req = base_req("保持暗调情绪和剪影感，不要提亮，压低高光", AiInputMode::Summary);
        let res = propose_plan(&req).unwrap();
        let exp = res.plan.operations.iter().find(|o| o.control_id() == "light.exposure");
        assert!(exp.is_none(), "low-key silhouette prompt must not force exposure lift");
    }

    #[test]
    fn subjective_axes_match_style_without_naming_preset() {
        let matched = retrieve_matching_styles("想要低调硬朗反差、冷暖分离且克制杂色的画面", 2);
        assert!(!matched.is_empty(), "expected multi-axis first-principles style match");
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
        assert!(plan.operations.iter().any(|o| o.control_id() == "color.warmth"));
        let clarity = plan
            .operations
            .iter()
            .find_map(|o| match o {
                EditOperation::Set { id, value, .. } if id == "detail.clarity" => value.as_f64(),
                _ => None,
            })
            .unwrap();
        assert!(clarity <= 10.0, "portrait clarity should be capped, got {clarity}");
        let blacks = plan
            .operations
            .iter()
            .find_map(|o| match o {
                EditOperation::Set { id, value, .. } if id == "light.blacks" => value.as_f64(),
                _ => None,
            })
            .unwrap();
        assert!(blacks >= -20.0, "blacks-vs-fade conflict should be eased, got {blacks}");
        validate_plan(&plan, req.classification, &[]).unwrap();

        // Also test monochrome guardrail strips dead HSL and resets downstream grading.
        let bw_req = base_req("高反差黑白", AiInputMode::Summary);
        let mut bw_req = bw_req;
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
                    id: "color.saturation".into(),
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
        assert!(!bw_plan.operations.iter().any(|o| o.control_id().starts_with("hsl.")));
        assert!(bw_plan.operations.iter().any(|o| {
            matches!(o, EditOperation::Reset { id, .. } if id == "grading.shadows.sat")
        }));
        validate_plan(&bw_plan, bw_req.classification, &[]).unwrap();
    }
}
