//! LumaSway BYOK AI advisor (L2).
//!
//! Deep module encapsulating:
//! - Curated OpenAI-compatible provider presets (GLM, DeepSeek, MiniMax, Kimi, OpenAI,
//!   OpenRouter, Ollama, Custom) plus an offline deterministic `mock` advisor.
//! - Privacy-enforced input modes (`summary` vs. `preview`, with explicit consent required
//!   before encoding or transmitting any pixels).
//! - Strict HTTPS host checks and zero cross-host redirect credential forwarding.
//! - Structured `EditPlan` extraction, contract validation, and bounded error reporting.

use base64::Engine as _;
use lumasway_contract::{
    ContractError, EditOperation, EditPlan, EditRecipe, ErrorCode, InputClassification,
    LocalizedText, SCHEMA_VERSION, control_catalog, validate_plan,
};
use lumasway_imaging::ImageStats;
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
    pub luts: Vec<LutRecord>,
    /// Pre-scrubbed 1024px sRGB JPEG bytes (zero EXIF/GPS/path).
    pub preview_jpeg: Option<Vec<u8>>,
    /// Optional reference photo scrubbed sRGB JPEG bytes.
    pub reference_jpeg: Option<Vec<u8>>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiPlanResponse {
    pub provider: String,
    pub model: String,
    pub input_mode: AiInputMode,
    pub sent_image_bytes: usize,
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
            display_name: LocalizedText::new("Offline Demo Advisor", "离线诊断演练模型"),
            region: "local".into(),
            base_url: "offline://mock".into(),
            default_model: "lumasway-diagnostic-v1".into(),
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

/// Propose a validated `EditPlan` from either the offline `mock` advisor or an OpenAI-compatible API.
pub fn propose_plan(req: &AiPlanRequest) -> Result<AiPlanResponse, AiError> {
    let preset = find_provider(&req.profile)
        .ok_or_else(|| AiError::UnknownProvider(req.profile.clone()))?;

    // Enforce media privacy gate strictly before any serialization or network work.
    if req.input_mode == AiInputMode::Preview || req.reference_jpeg.is_some() {
        let consented = req
            .allow_media_to
            .as_deref()
            .is_some_and(|allowed| allowed.eq_ignore_ascii_case(&preset.id));
        if !consented {
            return Err(AiError::MediaConsentRequired(preset.id));
        }
    }

    if preset.id == "mock" {
        let plan = build_offline_diagnostic_plan(req);
        let lut_hashes: Vec<String> = req.luts.iter().map(|l| l.sha256.clone()).collect();
        validate_plan(&plan, req.classification, &lut_hashes)?;
        return Ok(AiPlanResponse {
            provider: preset.id,
            model: preset.default_model,
            input_mode: req.input_mode,
            sent_image_bytes: 0,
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

    let (body, sent_image_bytes) = build_chat_completions_payload(req, &model);
    let url = format!("{}/chat/completions", base_url.trim_end_matches('/'));

    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(15))
        .timeout(Duration::from_secs(60))
        .redirects(0) // Never forward Authorization headers across redirects.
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

    let lut_hashes: Vec<String> = req.luts.iter().map(|l| l.sha256.clone()).collect();
    validate_plan(&plan, req.classification, &lut_hashes)?;

    Ok(AiPlanResponse {
        provider: preset.id,
        model,
        input_mode: req.input_mode,
        sent_image_bytes,
        plan,
    })
}

fn build_chat_completions_payload(req: &AiPlanRequest, model: &str) -> (serde_json::Value, usize) {
    let applicable_controls: Vec<serde_json::Value> = control_catalog()
        .into_iter()
        .filter(|c| req.classification.allows(c.applicability))
        .map(|c| {
            serde_json::json!({
                "id": c.id,
                "unit": c.unit,
                "min": c.min,
                "max": c.max,
                "hint": c.hint.en,
            })
        })
        .collect();

    let system_prompt = format!(
        "You are LumaSway's deterministic photo grading assistant. \
         Output ONLY valid JSON matching {{\"summary\": \"<short plain-language explanation>\", \"operations\": [{{\"op\": \"set\", \"id\": \"...\", \"value\": ...}} | {{\"op\": \"reset\", \"id\": \"...\"}}]}}. \
         Allowed controls for this photo ({:?}): {}. \
         Imported LUTs (refer by exact sha256 if useful): {}.",
        req.classification,
        serde_json::to_string(&applicable_controls).unwrap_or_default(),
        serde_json::to_string(&req.luts).unwrap_or_default(),
    );

    let user_text = format!(
        "User intent: {}\nCurrent recipe: {}\nImage statistics & diagnosis: {}",
        req.prompt,
        serde_json::to_string(&req.current_recipe).unwrap_or_default(),
        serde_json::to_string(&req.stats).unwrap_or_default(),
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
        "temperature": 0.0,
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": user_content}
        ]
    });
    (body, sent_bytes)
}

/// Extract JSON from raw model text (handling optional markdown code fences).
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
    struct RawModelReply {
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
        operations: parsed.operations,
    })
}

/// Deterministic offline advisor combining `ImageStats` and prompt keywords for zero-key demo/CI.
fn build_offline_diagnostic_plan(req: &AiPlanRequest) -> EditPlan {
    let p = req.prompt.to_lowercase();
    let mut ops = Vec::new();
    let mut reasons = Vec::new();

    if req.stats.luma_p50 < 0.30 || p.contains("bright") || p.contains("亮") || p.contains("通透")
    {
        ops.push(EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(0.4),
        });
        ops.push(EditOperation::Set {
            id: "light.shadows".into(),
            value: serde_json::json!(24.0),
        });
        reasons.push("lifted exposure and shadows");
    }

    if req.stats.highlight_clip_ratio > 0.04
        || p.contains("sky")
        || p.contains("天空")
        || p.contains("高光")
    {
        ops.push(EditOperation::Set {
            id: "light.highlights".into(),
            value: serde_json::json!(-28.0),
        });
        reasons.push("recovered highlights for sky detail");
    }

    if p.contains("cool") || p.contains("冷") {
        if req.classification.is_raw() {
            ops.push(EditOperation::Set {
                id: "wb.kelvin".into(),
                value: serde_json::json!(4800.0),
            });
        } else {
            ops.push(EditOperation::Set {
                id: "color.warmth".into(),
                value: serde_json::json!(-18.0),
            });
        }
        reasons.push("cooled color temperature");
    } else if p.contains("warm") || p.contains("暖") || p.contains("日落") {
        if req.classification.is_raw() {
            ops.push(EditOperation::Set {
                id: "wb.kelvin".into(),
                value: serde_json::json!(6400.0),
            });
        } else {
            ops.push(EditOperation::Set {
                id: "color.warmth".into(),
                value: serde_json::json!(18.0),
            });
        }
        reasons.push("warmed color temperature");
    }

    if p.contains("bw") || p.contains("black and white") || p.contains("黑白") {
        ops.push(EditOperation::Set {
            id: "color.saturation".into(),
            value: serde_json::json!(-100.0),
        });
        ops.push(EditOperation::Set {
            id: "light.contrast".into(),
            value: serde_json::json!(25.0),
        });
        reasons.push("converted to high-contrast monochrome");
    }

    if ops.is_empty() {
        ops.push(EditOperation::Set {
            id: "light.contrast".into(),
            value: serde_json::json!(12.0),
        });
        ops.push(EditOperation::Set {
            id: "color.vibrance".into(),
            value: serde_json::json!(10.0),
        });
        reasons.push("applied balanced contrast and vibrance polish");
    }

    EditPlan {
        schema_version: SCHEMA_VERSION,
        asset_id: req.asset_id.clone(),
        base_revision: req.base_revision,
        request_id: req.request_id.clone(),
        summary: Some(format!("Offline diagnostic plan: {}", reasons.join(", "))),
        operations: ops,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dummy_stats() -> ImageStats {
        ImageStats {
            width: 100,
            height: 100,
            histogram_luma_16: [0.0; 16],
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

    fn base_req(mode: AiInputMode) -> AiPlanRequest {
        AiPlanRequest {
            profile: "mock".into(),
            model_override: None,
            base_url_override: None,
            api_key: None,
            input_mode: mode,
            allow_media_to: None,
            prompt: "Keep sky detail and cool slightly".into(),
            asset_id: "asset-test".into(),
            base_revision: 0,
            request_id: "ai-1".into(),
            classification: InputClassification::Raster,
            current_recipe: EditRecipe::default(),
            stats: dummy_stats(),
            luts: vec![],
            preview_jpeg: None,
            reference_jpeg: None,
        }
    }

    #[test]
    fn preview_mode_without_explicit_consent_is_refused_with_policy_error() {
        let req = base_req(AiInputMode::Preview);
        let err = propose_plan(&req).unwrap_err();
        assert_eq!(err.error_code(), ErrorCode::ErrPolicyRefused);
    }

    #[test]
    fn offline_mock_advisor_generates_valid_plan_respecting_input_type() {
        let req = base_req(AiInputMode::Summary);
        let res = propose_plan(&req).unwrap();
        assert_eq!(res.sent_image_bytes, 0);
        assert!(res.plan.operations.iter().any(|op| matches!(op, EditOperation::Set { id, .. } if id == "light.highlights")));
        assert!(res.plan.operations.iter().any(|op| matches!(op, EditOperation::Set { id, .. } if id == "color.warmth")));
    }

    #[test]
    fn extracts_json_from_markdown_code_fence() {
        let req = base_req(AiInputMode::Summary);
        let raw = "Here is the plan:\n```json\n{\"summary\":\"cool\",\"operations\":[{\"op\":\"set\",\"id\":\"light.exposure\",\"value\":0.25}]}\n```";
        let plan = parse_model_plan_json(raw, &req).unwrap();
        assert_eq!(plan.operations.len(), 1);
    }
}
