//! Multi-protocol HTTP wire adapters for LumaSway AI providers.
//!
//! Keeps all HTTP serialization, URL normalization, SSE parsing, token accounting,
//! model discovery, and protocol headers cleanly separated from first-principles prompts:
//! - `WireProtocol::OpenAiChatCompletions`: `/chat/completions`
//! - `WireProtocol::OpenAiCodexResponses`: `/responses` SSE
//! - `WireProtocol::AnthropicMessages`: `/v1/messages`

use crate::AiError;
use crate::catalog::{ProviderPreset, WireProtocol};
use crate::oauth::ResolvedAuth;
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use std::io::BufRead;
use std::time::{Duration, Instant};

#[derive(Clone, Debug)]
pub struct PromptPayload<'a> {
    pub system_prompt: &'a str,
    pub user_text: &'a str,
    pub preview_jpeg: Option<&'a [u8]>,
    pub reference_jpeg: Option<&'a [u8]>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TokenUsage {
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub total_tokens: u64,
}

#[derive(Clone, Debug)]
pub struct CompletionOutput {
    pub text: String,
    pub sent_image_bytes: usize,
    pub usage: Option<TokenUsage>,
    pub resolved_endpoint: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiscoveredModel {
    pub id: String,
    pub supports_vision: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalRuntimeDiscovery {
    pub provider: String,
    pub base_url: String,
    pub running: bool,
    #[serde(default)]
    pub models: Vec<DiscoveredModel>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderTestResult {
    pub provider: String,
    pub protocol: WireProtocol,
    pub base_url: String,
    pub resolved_endpoint: String,
    pub model: String,
    pub auth_source: String,
    pub ok: bool,
    pub http_status: u16,
    pub latency_ms: u64,
    #[serde(default)]
    pub discovered_models: Vec<String>,
    #[serde(default)]
    pub discovered_models_detail: Vec<DiscoveredModel>,
    pub note: String,
}

/// Normalizes a user-supplied base URL into the exact request URL for a given wire protocol.
///
/// Follows the Cherry Studio / Chatbox BYOK conventions:
/// - Trailing `#` forces verbatim mode (strips `#` and appends nothing).
/// - Already ending in the terminal path (`/chat/completions`, `/responses`, `/v1/messages`,
///   `/messages`) is used without duplicating segments.
/// - Trailing slashes are normalized so `/v1/` never becomes `/v1//chat/completions`.
pub fn resolve_request_url(base_url: &str, protocol: WireProtocol) -> String {
    let trimmed = base_url.trim();
    if let Some(exact) = trimmed.strip_suffix('#') {
        return exact.trim().to_string();
    }
    let clean = trimmed.trim_end_matches('/');
    match protocol {
        WireProtocol::OfflineMock => clean.to_string(),
        WireProtocol::OpenAiChatCompletions => {
            if clean.ends_with("/chat/completions") {
                clean.to_string()
            } else {
                format!("{clean}/chat/completions")
            }
        }
        WireProtocol::OpenAiCodexResponses => {
            if clean.ends_with("/responses") {
                clean.to_string()
            } else {
                format!("{clean}/responses")
            }
        }
        WireProtocol::AnthropicMessages => {
            if clean.ends_with("/v1/messages") || clean.ends_with("/messages") {
                clean.to_string()
            } else if clean.ends_with("/v1") {
                format!("{clean}/messages")
            } else {
                format!("{clean}/v1/messages")
            }
        }
    }
}

pub fn resolve_models_url(base_url: &str, protocol: WireProtocol) -> Option<String> {
    let trimmed = base_url.trim().trim_end_matches('#').trim_end_matches('/');
    if trimmed.is_empty() {
        return None;
    }
    match protocol {
        WireProtocol::OfflineMock | WireProtocol::OpenAiCodexResponses => None,
        WireProtocol::OpenAiChatCompletions => {
            let root = trimmed
                .strip_suffix("/chat/completions")
                .unwrap_or(trimmed)
                .trim_end_matches('/');
            Some(format!("{root}/models"))
        }
        WireProtocol::AnthropicMessages => {
            let root = trimmed
                .strip_suffix("/v1/messages")
                .or_else(|| trimmed.strip_suffix("/messages"))
                .unwrap_or(trimmed)
                .trim_end_matches('/');
            if root.ends_with("/v1") {
                Some(format!("{root}/models"))
            } else {
                Some(format!("{root}/v1/models"))
            }
        }
    }
}

/// Conservative capability inference for BYOK model lists (similar to Continue / Cherry Studio).
/// Explicit provider metadata overrides this heuristic when present.
pub fn infer_model_supports_vision(model_id: &str) -> bool {
    let m = model_id.to_ascii_lowercase();
    if m.contains("deepseek-chat")
        || m.contains("deepseek-reasoner")
        || m.contains("deepseek-r1")
        || m.contains("embedding")
        || m.contains("rerank")
        || m.contains("whisper")
        || m.contains("tts")
        || m.contains("coder")
    {
        return false;
    }
    m.contains("vision")
        || m.contains("-vl")
        || m.contains("vl-")
        || m.contains("vl:")
        || m.ends_with("vl")
        || m.contains("gpt-4o")
        || m.contains("gpt-4.1")
        || m.contains("gpt-5")
        || m.contains("o3")
        || m.contains("o4-mini")
        || m.contains("claude-3")
        || m.contains("claude-4")
        || m.contains("claude-sonnet-4")
        || m.contains("claude-opus-4")
        || m.contains("gemini-2")
        || m.contains("gemini-3")
        || m.contains("glm-4.5v")
        || m.contains("glm-4.6v")
        || m.contains("glm-4v")
        || m.contains("kimi-k2.5")
        || m.contains("kimi-k3")
        || m.contains("minimax-m")
        || m.contains("llama-4")
        || m.contains("pixtral")
        || m.contains("internvl")
        || m.contains("llava")
}

fn http_agent(timeout_secs: u64) -> ureq::Agent {
    ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(timeout_secs.min(15)))
        .timeout(Duration::from_secs(timeout_secs))
        .redirects(0)
        .build()
}

pub fn execute_completion(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
) -> Result<CompletionOutput, AiError> {
    match preset.protocol {
        WireProtocol::OfflineMock => Err(AiError::Transport(
            "offline mock provider does not use network transport".into(),
        )),
        WireProtocol::OpenAiChatCompletions => {
            call_openai_chat_completions(preset, auth, model, payload)
        }
        WireProtocol::OpenAiCodexResponses => {
            call_openai_codex_responses(preset, auth, model, payload)
        }
        WireProtocol::AnthropicMessages => call_anthropic_messages(preset, auth, model, payload),
    }
}

fn call_openai_chat_completions(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
) -> Result<CompletionOutput, AiError> {
    let mut sent_bytes = 0usize;
    let has_images = payload.preview_jpeg.is_some() || payload.reference_jpeg.is_some();

    let user_content = if has_images {
        let mut parts = vec![serde_json::json!({"type": "text", "text": payload.user_text})];
        if let Some(bytes) = payload.preview_jpeg {
            sent_bytes += bytes.len();
            let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
            parts.push(serde_json::json!({
                "type": "image_url",
                "image_url": {"url": format!("data:image/jpeg;base64,{b64}")}
            }));
        }
        if let Some(bytes) = payload.reference_jpeg {
            sent_bytes += bytes.len();
            let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
            parts.push(serde_json::json!({
                "type": "image_url",
                "image_url": {"url": format!("data:image/jpeg;base64,{b64}")}
            }));
        }
        serde_json::Value::Array(parts)
    } else {
        serde_json::Value::String(payload.user_text.to_string())
    };

    let body = serde_json::json!({
        "model": model,
        "temperature": 0.1,
        "messages": [
            {"role": "system", "content": payload.system_prompt},
            {"role": "user", "content": user_content}
        ]
    });

    let url = resolve_request_url(&auth.base_url, WireProtocol::OpenAiChatCompletions);
    let agent = http_agent(60);
    let mut req = agent
        .post(&url)
        .set("Content-Type", "application/json");
    if !auth.bearer_token.is_empty() {
        req = req.set("Authorization", &format!("Bearer {}", auth.bearer_token));
    }
    for (k, v) in &auth.extra_headers {
        req = req.set(k, v);
    }
    if has_images {
        for (k, v) in &preset.vision_headers {
            req = req.set(k, v);
        }
    }

    let json = read_json_response(req.send_json(body))?;
    let content = extract_openai_message_text(&json)
        .ok_or_else(|| AiError::InvalidModelOutput("missing choices[0].message.content".into()))?;
    let usage = extract_openai_usage(&json);
    Ok(CompletionOutput {
        text: content,
        sent_image_bytes: sent_bytes,
        usage,
        resolved_endpoint: url,
    })
}

fn call_openai_codex_responses(
    _preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
) -> Result<CompletionOutput, AiError> {
    let mut sent_bytes = 0usize;
    let mut content_parts = vec![serde_json::json!({
        "type": "input_text",
        "text": payload.user_text
    })];
    if let Some(bytes) = payload.preview_jpeg {
        sent_bytes += bytes.len();
        let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
        content_parts.push(serde_json::json!({
            "type": "input_image",
            "image_url": format!("data:image/jpeg;base64,{b64}")
        }));
    }
    if let Some(bytes) = payload.reference_jpeg {
        sent_bytes += bytes.len();
        let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
        content_parts.push(serde_json::json!({
            "type": "input_image",
            "image_url": format!("data:image/jpeg;base64,{b64}")
        }));
    }

    let body = serde_json::json!({
        "model": model,
        "instructions": payload.system_prompt,
        "input": [{
            "role": "user",
            "content": content_parts
        }],
        "store": false,
        "stream": true
    });

    let url = resolve_request_url(&auth.base_url, WireProtocol::OpenAiCodexResponses);
    let agent = http_agent(90);
    let mut req = agent
        .post(&url)
        .set("Authorization", &format!("Bearer {}", auth.bearer_token))
        .set("Content-Type", "application/json")
        .set("Accept", "text/event-stream, application/json");
    if let Some(ref acct) = auth.account_id {
        req = req.set("chatgpt-account-id", acct);
    }
    for (k, v) in &auth.extra_headers {
        req = req.set(k, v);
    }

    let resp = match req.send_json(body) {
        Ok(r) => r,
        Err(ureq::Error::Status(code, _)) => return Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => return Err(AiError::Transport(t.to_string())),
    };

    let content_type = resp.content_type().to_ascii_lowercase();
    if content_type.contains("application/json") {
        let json: serde_json::Value = resp
            .into_json()
            .map_err(|e| AiError::InvalidModelOutput(e.to_string()))?;
        let text = extract_responses_json_text(&json).ok_or_else(|| {
            AiError::InvalidModelOutput("missing output text in Codex Responses JSON".into())
        })?;
        let usage = extract_responses_usage(&json);
        return Ok(CompletionOutput {
            text,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let reader = std::io::BufReader::new(resp.into_reader());
    let (text, usage) = parse_codex_sse_stream(reader)?;
    Ok(CompletionOutput {
        text,
        sent_image_bytes: sent_bytes,
        usage,
        resolved_endpoint: url,
    })
}

fn call_anthropic_messages(
    _preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
) -> Result<CompletionOutput, AiError> {
    let mut sent_bytes = 0usize;
    let mut content_blocks = vec![serde_json::json!({
        "type": "text",
        "text": payload.user_text
    })];
    if let Some(bytes) = payload.preview_jpeg {
        sent_bytes += bytes.len();
        let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
        content_blocks.push(serde_json::json!({
            "type": "image",
            "source": {
                "type": "base64",
                "media_type": "image/jpeg",
                "data": b64
            }
        }));
    }
    if let Some(bytes) = payload.reference_jpeg {
        sent_bytes += bytes.len();
        let b64 = base64::engine::general_purpose::STANDARD.encode(bytes);
        content_blocks.push(serde_json::json!({
            "type": "image",
            "source": {
                "type": "base64",
                "media_type": "image/jpeg",
                "data": b64
            }
        }));
    }

    let body = serde_json::json!({
        "model": model,
        "max_tokens": 2048,
        "temperature": 0.1,
        "system": payload.system_prompt,
        "messages": [
            {"role": "user", "content": content_blocks}
        ]
    });

    let url = resolve_request_url(&auth.base_url, WireProtocol::AnthropicMessages);
    let agent = http_agent(60);
    let mut req = agent
        .post(&url)
        .set("x-api-key", &auth.bearer_token)
        .set("anthropic-version", "2023-06-01")
        .set("Content-Type", "application/json");
    for (k, v) in &auth.extra_headers {
        req = req.set(k, v);
    }

    let json = read_json_response(req.send_json(body))?;
    let mut combined = String::new();
    if let Some(blocks) = json.get("content").and_then(|v| v.as_array()) {
        for block in blocks {
            if block.get("type").and_then(|v| v.as_str()) == Some("text")
                && let Some(t) = block.get("text").and_then(|v| v.as_str())
            {
                combined.push_str(t);
            }
        }
    }
    if combined.trim().is_empty() {
        return Err(AiError::InvalidModelOutput(
            "Anthropic Messages response contained no text blocks".into(),
        ));
    }
    let usage = extract_anthropic_usage(&json);
    Ok(CompletionOutput {
        text: combined,
        sent_image_bytes: sent_bytes,
        usage,
        resolved_endpoint: url,
    })
}

/// Discovers models and inferred vision capabilities from a provider's `/models` endpoint.
pub fn discover_models(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
) -> Result<Vec<DiscoveredModel>, AiError> {
    if preset.protocol == WireProtocol::OfflineMock {
        return Ok(vec![DiscoveredModel {
            id: preset.default_model.clone(),
            supports_vision: false,
        }]);
    }
    let Some(url) = resolve_models_url(&auth.base_url, preset.protocol) else {
        return Ok(if preset.default_model.is_empty() {
            vec![]
        } else {
            vec![DiscoveredModel {
                id: preset.default_model.clone(),
                supports_vision: preset.supports_vision,
            }]
        });
    };

    let agent = http_agent(15);
    let mut req = agent.get(&url).set("Accept", "application/json");
    match preset.protocol {
        WireProtocol::AnthropicMessages => {
            req = req
                .set("x-api-key", &auth.bearer_token)
                .set("anthropic-version", "2023-06-01");
        }
        _ if !auth.bearer_token.is_empty() => {
            req = req.set("Authorization", &format!("Bearer {}", auth.bearer_token));
        }
        _ => {}
    }
    for (k, v) in &auth.extra_headers {
        req = req.set(k, v);
    }

    let json = read_json_response(req.call())?;
    Ok(extract_discovered_models(&json))
}

/// Probes local loopback OpenAI-compatible runtimes (Ollama & LM Studio) with an 800ms timeout.
/// Zero external network requests are made.
pub fn discover_local_runtimes() -> Vec<LocalRuntimeDiscovery> {
    let targets = [
        ("ollama", "http://127.0.0.1:11434/v1"),
        ("lmstudio", "http://127.0.0.1:1234/v1"),
    ];
    let agent = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_millis(500))
        .timeout(Duration::from_millis(800))
        .redirects(0)
        .build();

    targets
        .into_iter()
        .map(|(provider, base_url)| {
            let url = format!("{base_url}/models");
            match agent.get(&url).set("Accept", "application/json").call() {
                Ok(resp) => {
                    let models = resp
                        .into_json::<serde_json::Value>()
                        .ok()
                        .map(|v| extract_discovered_models(&v))
                        .unwrap_or_default();
                    LocalRuntimeDiscovery {
                        provider: provider.into(),
                        base_url: base_url.into(),
                        running: true,
                        models,
                    }
                }
                Err(_) => LocalRuntimeDiscovery {
                    provider: provider.into(),
                    base_url: base_url.into(),
                    running: false,
                    models: vec![],
                },
            }
        })
        .collect()
}

/// Redacted, zero-photo connectivity & credential probe (`lumasway provider test`).
pub fn probe_provider_connection(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
) -> Result<ProviderTestResult, AiError> {
    let t0 = Instant::now();
    let agent = http_agent(20);
    let resolved_endpoint = resolve_request_url(&auth.base_url, preset.protocol);

    match preset.protocol {
        WireProtocol::OfflineMock => Ok(ProviderTestResult {
            provider: preset.id.clone(),
            protocol: preset.protocol,
            base_url: preset.base_url.clone(),
            resolved_endpoint,
            model: model.to_string(),
            auth_source: "local".into(),
            ok: true,
            http_status: 200,
            latency_ms: 0,
            discovered_models: vec![preset.default_model.clone()],
            discovered_models_detail: vec![DiscoveredModel {
                id: preset.default_model.clone(),
                supports_vision: false,
            }],
            note: "Offline local style advisor ready.".into(),
        }),
        WireProtocol::OpenAiChatCompletions => {
            let url = resolve_models_url(&auth.base_url, preset.protocol)
                .unwrap_or_else(|| format!("{}/models", auth.base_url.trim_end_matches('/')));
            let mut req = agent
                .get(&url)
                .set("Accept", "application/json");
            if !auth.bearer_token.is_empty() {
                req = req.set("Authorization", &format!("Bearer {}", auth.bearer_token));
            }
            for (k, v) in &auth.extra_headers {
                req = req.set(k, v);
            }
            match req.call() {
                Ok(resp) => {
                    let status = resp.status();
                    let detail = resp
                        .into_json::<serde_json::Value>()
                        .ok()
                        .map(|v| extract_discovered_models(&v))
                        .unwrap_or_default();
                    let ids: Vec<String> = detail.iter().map(|m| m.id.clone()).collect();
                    Ok(ProviderTestResult {
                        provider: preset.id.clone(),
                        protocol: preset.protocol,
                        base_url: auth.base_url.clone(),
                        resolved_endpoint,
                        model: model.to_string(),
                        auth_source: auth.source.clone(),
                        ok: true,
                        http_status: status,
                        latency_ms: t0.elapsed().as_millis() as u64,
                        discovered_models: ids,
                        discovered_models_detail: detail,
                        note: "Endpoint reachable and credentials accepted.".into(),
                    })
                }
                Err(ureq::Error::Status(code, _)) => Err(map_http_status_error(code)),
                Err(ureq::Error::Transport(t)) => Err(AiError::Transport(t.to_string())),
            }
        }
        WireProtocol::AnthropicMessages => {
            let url = resolve_models_url(&auth.base_url, preset.protocol)
                .unwrap_or_else(|| format!("{}/v1/models", auth.base_url.trim_end_matches('/')));
            let mut req = agent
                .get(&url)
                .set("x-api-key", &auth.bearer_token)
                .set("anthropic-version", "2023-06-01")
                .set("Accept", "application/json");
            for (k, v) in &auth.extra_headers {
                req = req.set(k, v);
            }
            match req.call() {
                Ok(resp) => {
                    let status = resp.status();
                    let detail = resp
                        .into_json::<serde_json::Value>()
                        .ok()
                        .map(|v| extract_discovered_models(&v))
                        .unwrap_or_default();
                    let ids: Vec<String> = detail.iter().map(|m| m.id.clone()).collect();
                    Ok(ProviderTestResult {
                        provider: preset.id.clone(),
                        protocol: preset.protocol,
                        base_url: auth.base_url.clone(),
                        resolved_endpoint,
                        model: model.to_string(),
                        auth_source: auth.source.clone(),
                        ok: true,
                        http_status: status,
                        latency_ms: t0.elapsed().as_millis() as u64,
                        discovered_models: ids,
                        discovered_models_detail: detail,
                        note: "Anthropic-compatible endpoint reachable and key accepted.".into(),
                    })
                }
                Err(ureq::Error::Status(404 | 405, _)) => {
                    let ping = PromptPayload {
                        system_prompt: "Reply with OK.",
                        user_text: "ping",
                        preview_jpeg: None,
                        reference_jpeg: None,
                    };
                    let _ = call_anthropic_messages(preset, auth, model, &ping)?;
                    Ok(ProviderTestResult {
                        provider: preset.id.clone(),
                        protocol: preset.protocol,
                        base_url: auth.base_url.clone(),
                        resolved_endpoint,
                        model: model.to_string(),
                        auth_source: auth.source.clone(),
                        ok: true,
                        http_status: 200,
                        latency_ms: t0.elapsed().as_millis() as u64,
                        discovered_models: vec![model.to_string()],
                        discovered_models_detail: vec![DiscoveredModel {
                            id: model.to_string(),
                            supports_vision: infer_model_supports_vision(model),
                        }],
                        note: "Anthropic-compatible messages endpoint verified via ping.".into(),
                    })
                }
                Err(ureq::Error::Status(code, _)) => Err(map_http_status_error(code)),
                Err(ureq::Error::Transport(t)) => Err(AiError::Transport(t.to_string())),
            }
        }
        WireProtocol::OpenAiCodexResponses => {
            let ping = PromptPayload {
                system_prompt: "Reply with the word OK only.",
                user_text: "ping",
                preview_jpeg: None,
                reference_jpeg: None,
            };
            let _ = call_openai_codex_responses(preset, auth, model, &ping)?;
            Ok(ProviderTestResult {
                provider: preset.id.clone(),
                protocol: preset.protocol,
                base_url: auth.base_url.clone(),
                resolved_endpoint,
                model: model.to_string(),
                auth_source: auth.source.clone(),
                ok: true,
                http_status: 200,
                latency_ms: t0.elapsed().as_millis() as u64,
                discovered_models: vec![model.to_string()],
                discovered_models_detail: vec![DiscoveredModel {
                    id: model.to_string(),
                    supports_vision: infer_model_supports_vision(model),
                }],
                note: "Codex Responses endpoint verified with OAuth session.".into(),
            })
        }
    }
}

pub fn parse_codex_sse_stream<R: BufRead>(
    reader: R,
) -> Result<(String, Option<TokenUsage>), AiError> {
    let mut delta_text = String::new();
    let mut completed_text: Option<String> = None;
    let mut usage: Option<TokenUsage> = None;

    for line in reader.lines() {
        let line = line.map_err(|e| AiError::Transport(format!("SSE read error: {e}")))?;
        let trimmed = line.trim();
        let Some(data) = trimmed.strip_prefix("data:") else {
            continue;
        };
        let data = data.trim();
        if data.is_empty() || data == "[DONE]" {
            continue;
        }
        let Ok(event) = serde_json::from_str::<serde_json::Value>(data) else {
            continue;
        };
        let kind = event.get("type").and_then(|v| v.as_str()).unwrap_or("");
        match kind {
            "response.output_text.delta" => {
                if let Some(d) = event.get("delta").and_then(|v| v.as_str()) {
                    delta_text.push_str(d);
                }
            }
            "response.output_text.done" => {
                if delta_text.is_empty()
                    && let Some(t) = event.get("text").and_then(|v| v.as_str())
                {
                    delta_text.push_str(t);
                }
            }
            "response.completed" => {
                if let Some(resp_obj) = event.get("response") {
                    completed_text = extract_responses_json_text(resp_obj);
                    usage = extract_responses_usage(resp_obj);
                }
            }
            "response.failed" | "error" => {
                return Err(AiError::Transient {
                    status: 500,
                    detail: "Codex response stream returned an error".into(),
                });
            }
            _ => {}
        }
    }

    if !delta_text.trim().is_empty() {
        return Ok((delta_text, usage));
    }
    if let Some(text) = completed_text
        && !text.trim().is_empty()
    {
        return Ok((text, usage));
    }
    Err(AiError::InvalidModelOutput(
        "Codex SSE stream yielded no text output".into(),
    ))
}

fn extract_openai_usage(json: &serde_json::Value) -> Option<TokenUsage> {
    let u = json.get("usage")?;
    let input = u
        .get("prompt_tokens")
        .or_else(|| u.get("input_tokens"))
        .and_then(|v| v.as_u64())?;
    let output = u
        .get("completion_tokens")
        .or_else(|| u.get("output_tokens"))
        .and_then(|v| v.as_u64())
        .unwrap_or(0);
    let total = u
        .get("total_tokens")
        .and_then(|v| v.as_u64())
        .unwrap_or(input + output);
    Some(TokenUsage {
        input_tokens: input,
        output_tokens: output,
        total_tokens: total,
    })
}

fn extract_responses_usage(resp: &serde_json::Value) -> Option<TokenUsage> {
    let u = resp.get("usage")?;
    let input = u.get("input_tokens").and_then(|v| v.as_u64())?;
    let output = u.get("output_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    let total = u
        .get("total_tokens")
        .and_then(|v| v.as_u64())
        .unwrap_or(input + output);
    Some(TokenUsage {
        input_tokens: input,
        output_tokens: output,
        total_tokens: total,
    })
}

fn extract_anthropic_usage(json: &serde_json::Value) -> Option<TokenUsage> {
    let u = json.get("usage")?;
    let input = u.get("input_tokens").and_then(|v| v.as_u64())?;
    let output = u.get("output_tokens").and_then(|v| v.as_u64()).unwrap_or(0);
    Some(TokenUsage {
        input_tokens: input,
        output_tokens: output,
        total_tokens: input + output,
    })
}

fn extract_responses_json_text(resp: &serde_json::Value) -> Option<String> {
    if let Some(direct) = resp.get("output_text").and_then(|v| v.as_str())
        && !direct.trim().is_empty()
    {
        return Some(direct.to_string());
    }
    let mut out = String::new();
    if let Some(items) = resp.get("output").and_then(|v| v.as_array()) {
        for item in items {
            if let Some(contents) = item.get("content").and_then(|v| v.as_array()) {
                for c in contents {
                    if let Some(t) = c.get("text").and_then(|v| v.as_str()) {
                        out.push_str(t);
                    }
                }
            }
        }
    }
    if out.trim().is_empty() {
        None
    } else {
        Some(out)
    }
}

fn extract_openai_message_text(json: &serde_json::Value) -> Option<String> {
    let content = json.pointer("/choices/0/message/content")?;
    if let Some(s) = content.as_str() {
        return Some(s.to_string());
    }
    if let Some(parts) = content.as_array() {
        let mut out = String::new();
        for p in parts {
            if let Some(t) = p.get("text").and_then(|v| v.as_str()) {
                out.push_str(t);
            }
        }
        if !out.is_empty() {
            return Some(out);
        }
    }
    None
}

fn extract_discovered_models(json: &serde_json::Value) -> Vec<DiscoveredModel> {
    let mut by_id = std::collections::BTreeMap::<String, bool>::new();
    if let Some(arr) = json.get("data").and_then(|v| v.as_array()) {
        for item in arr {
            let Some(id) = item
                .get("id")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let explicit_vision = item
                .pointer("/capabilities/vision")
                .and_then(|v| v.as_bool())
                .or_else(|| {
                    item.pointer("/architecture/input_modalities")
                        .and_then(|v| v.as_array())
                        .map(|mods| mods.iter().any(|m| m.as_str() == Some("image")))
                })
                .or_else(|| {
                    item.pointer("/architecture/modality")
                        .and_then(|v| v.as_str())
                        .map(|m| m.contains("image"))
                });
            let supports_vision =
                explicit_vision.unwrap_or_else(|| infer_model_supports_vision(id));
            by_id.insert(id.to_string(), supports_vision);
        }
    }
    by_id
        .into_iter()
        .map(|(id, supports_vision)| DiscoveredModel {
            id,
            supports_vision,
        })
        .collect()
}

fn read_json_response(
    resp: Result<ureq::Response, ureq::Error>,
) -> Result<serde_json::Value, AiError> {
    match resp {
        Ok(r) => r
            .into_json()
            .map_err(|e| AiError::InvalidModelOutput(e.to_string())),
        Err(ureq::Error::Status(code, _)) => Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => Err(AiError::Transport(t.to_string())),
    }
}

fn map_http_status_error(code: u16) -> AiError {
    if code == 401 || code == 403 {
        return AiError::AuthFailed(code);
    }
    AiError::Transient {
        status: code,
        detail: "provider rejected the request".into(),
    }
}
