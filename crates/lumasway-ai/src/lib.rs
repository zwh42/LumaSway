//! LumaSway BYOK AI advisor (L2) with Photography Grading Knowledge Base RAG and full reasoning.
//!
//! Every proposed plan carries:
//! - `intent_understanding`: explicit explanation of how the agent interpreted the user's goal
//!   and the current photo's lighting/color diagnosis.
//! - `knowledge_references`: cited photography style guides & sources that grounded the plan.
//! - Per-operation `reason`: why each specific slider/curve/HSL/grading action is proposed.

use base64::Engine as _;
use lumasway_contract::{
    ContractError, EditOperation, EditPlan, EditRecipe, ErrorCode, InputClassification,
    LocalizedText, SCHEMA_VERSION, SmartPreset, StyleSource, control_catalog, smart_presets,
    validate_plan,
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

/// Retrieve top matching photography grading styles from the embedded Knowledge Base.
pub fn retrieve_matching_styles(prompt: &str, max_results: usize) -> Vec<SmartPreset> {
    let q = prompt.to_lowercase();
    let mut scored: Vec<(usize, SmartPreset)> = smart_presets()
        .into_iter()
        .filter_map(|style| {
            let mut score = 0usize;
            if q.contains(&style.id.to_lowercase())
                || q.contains(&style.name.en.to_lowercase())
                || q.contains(&style.name.zh_cn.to_lowercase())
            {
                score += 10;
            }
            for tag in &style.tags {
                let t = tag.to_lowercase();
                if t.len() >= 2 && q.contains(&t) {
                    score += 3;
                }
            }
            (score > 0).then_some((score, style))
        })
        .collect();
    scored.sort_by_key(|a| std::cmp::Reverse(a.0));
    scored.into_iter().take(max_results).map(|(_, s)| s).collect()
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
        let (intent, plan) = build_offline_knowledge_plan(req, &matched_styles);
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
                "guidance": s.guidance,
                "pitfalls": s.pitfalls,
                "referenceOperations": s.operations,
                "sources": s.sources,
            })
        })
        .collect();

    let system_prompt = format!(
        "You are LumaSway's first-principles photo colorist agent. Reply in the SAME language as the user's prompt. \
         Follow this strict 5-step color-grading methodology (see docs/guides/color-grading-first-principles.md): \
         (1) Read ImageStats as whole-frame evidence from the decoded input. A low median, narrow span, or large near-white area needs interpretation in context. Check important detail when a preview is present. Mean RGB depends on subject colors and light. \
         (2) If a reference image is present, compare whole-frame tonal centre, contrast and transitions first. Then compare visible counterparts such as a neutral surface, lit skin or a cool shaded area. Preserve the source lighting, subject color and deliberate silhouettes when they serve the intent. Cite numerical region measurements only if supplied. \
         (3) Assign color roles by visual function: environment, focal accent and supporting hues. Judge separation using value, chroma and hue together. With summary-only input, describe proposed roles as hypotheses and avoid claiming to see faces or local details. \
         (4) Choose controls by what defines their reach: global exposure/WB, tonal range for grading, existing hue for HSL. HSL edits affect every region sharing that hue. Explain spillover risks and preserve essential subject colors or neutrals. \
         (5) Propose a small, reviewable plan and explain a visible check for each edit. Reassess the render at the intended output. For pure monochrome, reset downstream colorizing operations as needed because global desaturation runs before grading, channel curves and LUTs. \
         Output ONLY valid JSON with this exact schema: \
         {{\"intentUnderstanding\": \"<2-3 sentences explaining: (a) current photo stats diagnosis, (b) how you decomposed the user's aesthetic goal into Tonal Quadrant + Dominant/Focal/Subordinate color roles, and (c) what you protected>\", \
           \"summary\": \"<1-sentence summary>\", \
           \"operations\": [{{\"op\": \"set\", \"id\": \"...\", \"value\": ..., \"reason\": \"<causal explanation of the visual target and avoided side-effect>\"}}]}}. \
         Allowed controls for {:?}: {}. \
         Imported LUTs: {}. \
         Relevant Photography Knowledge Base references (adapt to this photo's histogram rather than blindly copying): {}.",
        req.classification,
        serde_json::to_string(&applicable_controls).unwrap_or_default(),
        serde_json::to_string(&req.luts).unwrap_or_default(),
        serde_json::to_string(&kb_context).unwrap_or_default(),
    );

    let user_text = format!(
        "User request: {}\nCurrent recipe: {}\nPhoto statistics & diagnoses: {}",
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

fn build_offline_knowledge_plan(
    req: &AiPlanRequest,
    matched_styles: &[SmartPreset],
) -> (String, EditPlan) {
    let is_zh = req.prompt.chars().any(|c| ('\u{4E00}'..='\u{9FFF}').contains(&c));
    let p = req.prompt.to_lowercase();
    let mut ops: Vec<EditOperation> = Vec::new();
    let mut intent_parts: Vec<String> = Vec::new();

    // 1. Diagnose photo state first so the agent explains what it observed.
    if req.stats.luma_p50 < 0.30 {
        intent_parts.push(if is_zh {
            format!("当前画面中位亮度偏低（p50={:.2}），整体略暗", req.stats.luma_p50)
        } else {
            format!("Photo median luminance is dark (p50={:.2})", req.stats.luma_p50)
        });
    } else if req.stats.highlight_clip_ratio > 0.04 {
        intent_parts.push(if is_zh {
            format!("当前高光溢出占比 {:.1}%，需要保护天空与亮部细节", req.stats.highlight_clip_ratio * 100.0)
        } else {
            format!("Highlights are near clipping ({:.1}%)", req.stats.highlight_clip_ratio * 100.0)
        });
    } else {
        intent_parts.push(if is_zh {
            format!("当前画面曝光基础均衡（p50={:.2}）", req.stats.luma_p50)
        } else {
            format!("Baseline exposure is balanced (p50={:.2})", req.stats.luma_p50)
        });
    }

    // 2. If a knowledge-base photography style matched, ground the plan in that style!
    if let Some(style) = matched_styles.first() {
        intent_parts.push(if is_zh {
            format!(
                "识别到你的目标风格接近知识库中的「{}」（{}），已结合当前照片影调生成可微调的逐项配方。",
                style.name.zh_cn, style.description.zh_cn
            )
        } else {
            format!(
                "Matched your intent to '{}' from the grading knowledge base ({}) and adapted the operations to this photo.",
                style.name.en, style.description.en
            )
        });
        ops.extend(style.operations.clone());
    } else {
        intent_parts.push(if is_zh {
            format!("你希望「{}」，将结合画面直方图针对性调整光影、色彩与通透度。", req.prompt)
        } else {
            format!("Targeting your request '{}' using the photo's histogram and tonal distribution.", req.prompt)
        });
    }

    // 3. Layer targeted user intents (sky/highlights, brighten, cool/warm, bw) on top cleanly.
    let upsert_op = |ops: &mut Vec<EditOperation>, id: &str, value: serde_json::Value, reason: String| {
        if let Some(existing) = ops.iter_mut().find(|o| o.control_id() == id) {
            *existing = EditOperation::Set {
                id: id.into(),
                value,
                reason: Some(reason),
            };
        } else {
            ops.push(EditOperation::Set {
                id: id.into(),
                value,
                reason: Some(reason),
            });
        }
    };

    if req.stats.luma_p50 < 0.30 || p.contains("bright") || p.contains("亮") || p.contains("通透")
    {
        upsert_op(
            &mut ops,
            "light.exposure",
            serde_json::json!(0.4),
            if is_zh {
                "适度提高整体曝光 +0.40 EV，改善偏暗观感并提升通透度".into()
            } else {
                "Lift exposure +0.40 EV to brighten the overall frame cleanly".into()
            },
        );
        upsert_op(
            &mut ops,
            "light.shadows",
            serde_json::json!(26.0),
            if is_zh {
                "打开暗部细节 +26，避免前景或人物阴影死黑".into()
            } else {
                "Open shadows +26 to reveal detail in darker regions".into()
            },
        );
    }

    if req.stats.highlight_clip_ratio > 0.04
        || p.contains("sky")
        || p.contains("天空")
        || p.contains("高光")
    {
        upsert_op(
            &mut ops,
            "light.highlights",
            serde_json::json!(-32.0),
            if is_zh {
                "压低高光 -32，回收天空云层与亮部层次避免发白".into()
            } else {
                "Pull highlights -32 to recover sky and bright highlight detail".into()
            },
        );
    }

    if p.contains("cool") || p.contains("冷") {
        if req.classification.is_raw() {
            upsert_op(
                &mut ops,
                "wb.kelvin",
                serde_json::json!(4800.0),
                if is_zh {
                    "将 RAW 白平衡降至 4800 K，营造清爽冷调氛围".into()
                } else {
                    "Shift RAW white balance to 4800 K for a cooler mood".into()
                },
            );
        } else {
            upsert_op(
                &mut ops,
                "color.warmth",
                serde_json::json!(-18.0),
                if is_zh {
                    "色温向左微调 -18，让画面整体呈现清爽冷色调".into()
                } else {
                    "Shift warmth -18 to cool the overall color cast".into()
                },
            );
        }
    } else if p.contains("warm") || p.contains("暖") || p.contains("日落") {
        if req.classification.is_raw() {
            upsert_op(
                &mut ops,
                "wb.kelvin",
                serde_json::json!(6400.0),
                if is_zh {
                    "将 RAW 白平衡升至 6400 K，增强暖阳金色氛围".into()
                } else {
                    "Warm RAW white balance to 6400 K for golden sunlight".into()
                },
            );
        } else {
            upsert_op(
                &mut ops,
                "color.warmth",
                serde_json::json!(18.0),
                if is_zh {
                    "色温向右微调 +18，增添温暖金黄光线感".into()
                } else {
                    "Warm color balance +18 for golden sunlight warmth".into()
                },
            );
        }
    }

    if p.contains("bw") || p.contains("black and white") || p.contains("黑白") {
        upsert_op(
            &mut ops,
            "color.saturation",
            serde_json::json!(-100.0),
            if is_zh {
                "将饱和度拉至 -100，转为纯粹黑白影像".into()
            } else {
                "Desaturate fully (-100) for pure monochrome".into()
            },
        );
        upsert_op(
            &mut ops,
            "light.contrast",
            serde_json::json!(28.0),
            if is_zh {
                "增强对比度 +28，突出黑白影调结构与张力".into()
            } else {
                "Boost contrast +28 to strengthen monochrome tonal depth".into()
            },
        );
    }

    if ops.is_empty() {
        upsert_op(
            &mut ops,
            "light.contrast",
            serde_json::json!(14.0),
            if is_zh {
                "适度增加对比度 +14，拉开主体与背景明暗层次".into()
            } else {
                "Add +14 contrast to separate tonal depth cleanly".into()
            },
        );
        upsert_op(
            &mut ops,
            "light.dehaze",
            serde_json::json!(10.0),
            if is_zh {
                "轻度去雾 +10，提升空气通透感".into()
            } else {
                "Apply subtle +10 dehaze for clearer atmospheric depth".into()
            },
        );
        upsert_op(
            &mut ops,
            "color.vibrance",
            serde_json::json!(12.0),
            if is_zh {
                "温和提升自然饱和度 +12，让色彩鲜活同时保护肤色".into()
            } else {
                "Lift vibrance +12 to liven muted hues while protecting skin".into()
            },
        );
    }

    let intent_text = intent_parts.join("；");
    let summary = if let Some(style) = matched_styles.first() {
        if is_zh {
            format!("基于「{}」风格与画面诊断生成 {} 项调色动作", style.name.zh_cn, ops.len())
        } else {
            format!("Proposed {} adjustments grounded in '{}'", ops.len(), style.name.en)
        }
    } else if is_zh {
        format!("根据你的意图与直方图诊断生成 {} 项调色动作", ops.len())
    } else {
        format!("Proposed {} histogram-aware adjustments", ops.len())
    };

    let plan = EditPlan {
        schema_version: SCHEMA_VERSION,
        asset_id: req.asset_id.clone(),
        base_revision: req.base_revision,
        request_id: req.request_id.clone(),
        summary: Some(summary),
        intent_understanding: Some(intent_text.clone()),
        operations: ops,
    };
    (intent_text, plan)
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
            luts: vec![],
            preview_jpeg: None,
            reference_jpeg: None,
        }
    }

    #[test]
    fn preview_mode_without_consent_refused_with_exit_8() {
        let req = base_req("cool sky", AiInputMode::Preview);
        assert_eq!(propose_plan(&req).unwrap_err().error_code(), ErrorCode::ErrPolicyRefused);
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
}
