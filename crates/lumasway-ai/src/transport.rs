//! Multi-protocol HTTP wire adapters for LumaSway AI providers.
//!
//! Keeps all HTTP serialization, URL normalization, SSE parsing, token accounting,
//! model discovery, and protocol headers cleanly separated from first-principles prompts:
//! - `WireProtocol::OpenAiChatCompletions`: `/chat/completions`
//! - `WireProtocol::OpenAiCodexResponses`: `/responses` SSE
//! - `WireProtocol::AnthropicMessages`: `/v1/messages`

use crate::{AiError, security};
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
        || m.contains("gpt-6")
        || m.contains("o3")
        || m.contains("o4-mini")
        || m.contains("claude-3")
        || m.contains("claude-4")
        || m.contains("claude-sonnet-4")
        || m.contains("claude-opus-4")
        || m.contains("claude-sonnet-5")
        || m.contains("claude-opus-5")
        || m.contains("claude-haiku-5")
        || m.contains("claude-fable")
        || m.contains("gemini-2")
        || m.contains("gemini-3")
        || m.contains("gemini-4")
        || m.contains("glm-4.5v")
        || m.contains("glm-4.6v")
        || m.contains("glm-4.7")
        || m.contains("glm-4v")
        || m.contains("glm-5")
        || m.contains("qwen3.5")
        || m.contains("qwen3.6")
        || m.contains("qwen3.7")
        || m.contains("qwen3.8")
        || m.contains("kimi-k2.5")
        || m.contains("kimi-k3")
        || m.contains("kimi-for-coding")
        || m.contains("minimax-m")
        || m.contains("ark-code")
        || m.contains("doubao-seed")
        || m.contains("grok-4")
        || m.contains("llama-4")
        || m.contains("pixtral")
        || m.contains("internvl")
        || m.contains("llava")
}

/// Returns true for reasoning / fixed-sampling models whose APIs reject or deprecate
/// custom `temperature` values (HTTP 400).
pub fn model_disallows_custom_temperature(model_id: &str) -> bool {
    let lower = model_id.trim().to_ascii_lowercase();
    let slug = lower.rsplit('/').next().unwrap_or(&lower);
    slug == "o1"
        || slug.starts_with("o1-")
        || slug == "o3"
        || slug.starts_with("o3-")
        || slug == "o4"
        || slug.starts_with("o4-")
        || slug.starts_with("gpt-5")
        || slug.starts_with("gpt-6")
        || slug.contains("-codex")
        || slug.contains("deepseek-reasoner")
        || slug.contains("deepseek-r1")
        || slug.starts_with("kimi-k2.5")
        || slug.starts_with("kimi-k3")
        || slug == "kimi-for-coding"
        || slug.starts_with("minimax-m3")
        || slug.starts_with("minimax-m4")
        || slug.starts_with("claude-sonnet-4-6")
        || slug.starts_with("claude-opus-4-6")
        || slug.starts_with("claude-sonnet-5")
        || slug.starts_with("claude-opus-5")
        || slug.starts_with("claude-haiku-5")
        || slug.starts_with("claude-fable")
        || slug.starts_with("grok-4")
}

fn is_loopback_host(url: &url::Url) -> bool {
    match url.host() {
        Some(url::Host::Domain(host)) => host.eq_ignore_ascii_case("localhost"),
        Some(url::Host::Ipv4(ip)) => ip.is_loopback(),
        Some(url::Host::Ipv6(ip)) => ip.is_loopback(),
        None => false,
    }
}

pub(crate) fn host_matches_no_proxy(host: &str, no_proxy_list: &str) -> bool {
    let host = host.trim().to_ascii_lowercase();
    for raw_entry in no_proxy_list.split(',') {
        let entry = raw_entry.trim().to_ascii_lowercase();
        if entry.is_empty() {
            continue;
        }
        if entry == "*" {
            return true;
        }
        let pattern = entry.split(':').next().unwrap_or(&entry);
        let pattern = pattern.trim_start_matches("*.").trim_start_matches('.');
        if pattern.is_empty() {
            continue;
        }
        if host == pattern || host.ends_with(&format!(".{pattern}")) {
            return true;
        }
    }
    false
}

#[cfg(any(target_os = "macos", test))]
pub(crate) fn parse_macos_scutil_proxy(scutil_output: &str, scheme: &str, host: &str) -> Option<String> {
    let mut kv = std::collections::HashMap::<String, String>::new();
    let mut in_exceptions = false;
    let mut exceptions = Vec::new();
    for line in scutil_output.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with("ExceptionsList") {
            in_exceptions = true;
            continue;
        }
        if in_exceptions {
            if trimmed == "}" {
                in_exceptions = false;
            } else if let Some((_, val)) = trimmed.split_once(':') {
                exceptions.push(val.trim().to_string());
            }
            continue;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            kv.insert(k.trim().to_string(), v.trim().to_string());
        }
    }
    if !exceptions.is_empty() && host_matches_no_proxy(host, &exceptions.join(",")) {
        return None;
    }
    let lookup = |enable_key: &str, host_key: &str, port_key: &str| -> Option<String> {
        if kv.get(enable_key).map(String::as_str) != Some("1") {
            return None;
        }
        let proxy_host = kv.get(host_key)?.trim();
        let proxy_port = kv.get(port_key)?.trim();
        if proxy_host.is_empty() || proxy_port.is_empty() {
            return None;
        }
        Some(format!("http://{proxy_host}:{proxy_port}"))
    };
    if scheme == "https" {
        lookup("HTTPSEnable", "HTTPSProxy", "HTTPSPort")
            .or_else(|| lookup("HTTPEnable", "HTTPProxy", "HTTPPort"))
    } else {
        lookup("HTTPEnable", "HTTPProxy", "HTTPPort")
    }
}

#[cfg(target_os = "macos")]
fn macos_system_proxy_for_scheme(scheme: &str, host: &str) -> Option<String> {
    // Do not pass the CLI's provider environment variables to utilities.
    let output = std::process::Command::new("/usr/sbin/scutil")
        .env_clear()
        .arg("--proxy")
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let text = String::from_utf8_lossy(&output.stdout);
    parse_macos_scutil_proxy(&text, scheme, host)
}

pub(crate) fn resolve_proxy_url_with_lookup<F, M>(
    target_url: &str,
    env_lookup: F,
    system_fallback: M,
) -> Option<String>
where
    F: Fn(&str) -> Option<String>,
    M: FnOnce(&str, &str) -> Option<String>,
{
    let parsed = url::Url::parse(target_url).ok()?;
    if is_loopback_host(&parsed) {
        return None;
    }
    let host = parsed.host_str().unwrap_or("");
    if let Some(no_proxy) = env_lookup("NO_PROXY").or_else(|| env_lookup("no_proxy"))
        && host_matches_no_proxy(host, &no_proxy)
    {
        return None;
    }
    let env_candidates: &[&str] = if parsed.scheme() == "https" {
        &["HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy"]
    } else {
        &["HTTP_PROXY", "http_proxy", "ALL_PROXY", "all_proxy"]
    };
    for key in env_candidates {
        if let Some(val) = env_lookup(key) {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return Some(trimmed.to_string());
            }
        }
    }
    system_fallback(parsed.scheme(), host)
}

pub(crate) fn resolve_proxy_url_for_target(target_url: &str) -> Option<String> {
    resolve_proxy_url_with_lookup(
        target_url,
        |key| std::env::var(key).ok(),
        |scheme, host| {
            #[cfg(target_os = "macos")]
            {
                macos_system_proxy_for_scheme(scheme, host)
            }
            #[cfg(not(target_os = "macos"))]
            {
                let _ = (scheme, host);
                None
            }
        },
    )
}

pub(crate) fn is_proxy_reachable(proxy_url: &str) -> bool {
    let Ok(parsed) = url::Url::parse(proxy_url) else {
        return false;
    };
    if !is_loopback_host(&parsed) {
        return true;
    }
    let Some(host) = parsed.host_str() else {
        return false;
    };
    let port = parsed.port_or_known_default().unwrap_or(80);
    let Ok(addrs) = std::net::ToSocketAddrs::to_socket_addrs(&(host, port)) else {
        return false;
    };
    for addr in addrs {
        if std::net::TcpStream::connect_timeout(&addr, Duration::from_millis(150)).is_ok() {
            return true;
        }
    }
    false
}

pub(crate) fn build_http_agent(target_url: &str, timeout_secs: u64) -> ureq::Agent {
    let mut builder = ureq::AgentBuilder::new()
        .timeout_connect(Duration::from_secs(timeout_secs.min(15)))
        .timeout(Duration::from_secs(timeout_secs))
        .redirects(0);
    // iOS uses Security.framework for TLS and trust evaluation. With ureq's
    // default TLS feature disabled, connector setup failure rejects HTTPS.
    #[cfg(target_os = "ios")]
    if let Ok(tls) = native_tls::TlsConnector::new() {
        builder = builder.tls_connector(std::sync::Arc::new(tls));
    }
    if let Some(proxy_url) = resolve_proxy_url_for_target(target_url)
        && is_proxy_reachable(&proxy_url)
        && let Ok(proxy) = ureq::Proxy::new(&proxy_url)
    {
        builder = builder.proxy(proxy);
    }
    builder.build()
}

fn attach_anthropic_auth(
    req: ureq::Request,
    preset: &ProviderPreset,
    bearer_token: &str,
) -> ureq::Request {
    let req = req.set("anthropic-version", "2023-06-01");
    if preset.anthropic_bearer_auth {
        req.set("Authorization", &format!("Bearer {bearer_token}"))
    } else {
        req.set("x-api-key", bearer_token)
    }
}

pub fn execute_completion(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
) -> Result<CompletionOutput, AiError> {
    execute_completion_streaming(preset, auth, model, payload, None)
}

pub fn execute_completion_streaming(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
    on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<CompletionOutput, AiError> {
    security::validate_exchange(preset, auth, &[model, payload.system_prompt, payload.user_text])?;
    let streaming = on_token.is_some();
    let mut guard = security::StreamGuard::new(&auth.bearer_token, on_token);
    let mut emit = |chunk: &str| guard.push(chunk);
    let on_token = streaming.then_some(&mut emit as &mut dyn FnMut(&str));
    let output = match preset.protocol {
        WireProtocol::OfflineMock => Err(AiError::Transport(
            "offline mock provider does not use network transport".into(),
        )),
        WireProtocol::OpenAiChatCompletions => {
            call_openai_chat_completions(preset, auth, model, payload, on_token)
        }
        WireProtocol::OpenAiCodexResponses => {
            call_openai_codex_responses(preset, auth, model, payload, on_token)
        }
        WireProtocol::AnthropicMessages => {
            call_anthropic_messages(preset, auth, model, payload, on_token)
        }
    }?;
    guard.finish(&output.text)?;
    Ok(output)
}

fn call_openai_chat_completions(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
    mut on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<CompletionOutput, AiError> {
    let mut sent_bytes = 0usize;
    let has_images = payload.preview_jpeg.is_some() || payload.reference_jpeg.is_some();
    let streaming = on_token.is_some();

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

    let mut body = serde_json::json!({
        "model": model,
        "messages": [
            {"role": "system", "content": payload.system_prompt},
            {"role": "user", "content": user_content}
        ]
    });
    if !model_disallows_custom_temperature(model) {
        body["temperature"] = serde_json::json!(0.1);
    }
    // The GLM vision advisor returns one structured proposal, including over SSE.
    if preset.id == "glm" && model == "glm-4.6v" {
        body["response_format"] = serde_json::json!({"type":"json_object"});
    }
    if streaming {
        body["stream"] = serde_json::json!(true);
        body["stream_options"] = serde_json::json!({"include_usage": true});
    }

    let url = resolve_request_url(&auth.base_url, WireProtocol::OpenAiChatCompletions);
    let agent = build_http_agent(&url, if streaming { 120 } else { 60 });
    let build_req = || {
        let mut req = agent
            .post(&url)
            .set("Content-Type", "application/json");
        if streaming {
            req = req.set("Accept", "text/event-stream, application/json");
        }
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
        req
    };

    if !streaming {
        let json = read_json_response(build_req().send_json(body))?;
        let content = extract_openai_message_text(&json)
            .ok_or_else(|| AiError::InvalidModelOutput("missing choices[0].message.content".into()))?;
        let usage = extract_openai_usage(&json);
        return Ok(CompletionOutput {
            text: content,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let resp = match build_req().send_json(body.clone()) {
        Ok(r) => ensure_success(r)?,
        Err(ureq::Error::Status(400, _)) => {
            // Some strict OpenAI-compatible proxies reject `stream_options`; retry once without it.
            if let Some(obj) = body.as_object_mut() {
                obj.remove("stream_options");
            }
            match build_req().send_json(body) {
                Ok(r) => ensure_success(r)?,
                Err(ureq::Error::Status(code, _)) => return Err(map_http_status_error(code)),
                Err(ureq::Error::Transport(t)) => return Err(security::transport_error(t)),
            }
        }
        Err(ureq::Error::Status(code, _)) => return Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => return Err(security::transport_error(t)),
    };

    let content_type = resp.content_type().to_ascii_lowercase();
    if content_type.contains("application/json") {
        let json: serde_json::Value = resp
            .into_json()
            .map_err(|_| AiError::InvalidModelOutput("invalid provider response JSON".into()))?;
        let content = extract_openai_message_text(&json)
            .ok_or_else(|| AiError::InvalidModelOutput("missing choices[0].message.content".into()))?;
        if let Some(cb) = on_token.as_deref_mut() {
            cb(&content);
        }
        let usage = extract_openai_usage(&json);
        return Ok(CompletionOutput {
            text: content,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let reader = std::io::BufReader::new(resp.into_reader());
    let (content, usage) = parse_openai_sse_stream(reader, on_token)?;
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
    mut on_token: Option<&mut dyn FnMut(&str)>,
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
    let agent = build_http_agent(&url, 120);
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
        Ok(r) => ensure_success(r)?,
        Err(ureq::Error::Status(code, _)) => return Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => return Err(security::transport_error(t)),
    };

    let content_type = resp.content_type().to_ascii_lowercase();
    if content_type.contains("application/json") {
        let json: serde_json::Value = resp
            .into_json()
            .map_err(|_| AiError::InvalidModelOutput("invalid provider response JSON".into()))?;
        let text = extract_responses_json_text(&json).ok_or_else(|| {
            AiError::InvalidModelOutput("missing output text in Codex Responses JSON".into())
        })?;
        if let Some(cb) = on_token.as_deref_mut() {
            cb(&text);
        }
        let usage = extract_responses_usage(&json);
        return Ok(CompletionOutput {
            text,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let reader = std::io::BufReader::new(resp.into_reader());
    let (text, usage) = parse_codex_sse_stream_with_callback(reader, on_token)?;
    Ok(CompletionOutput {
        text,
        sent_image_bytes: sent_bytes,
        usage,
        resolved_endpoint: url,
    })
}

fn call_anthropic_messages(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    model: &str,
    payload: &PromptPayload<'_>,
    mut on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<CompletionOutput, AiError> {
    let mut sent_bytes = 0usize;
    let streaming = on_token.is_some();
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

    let mut body = serde_json::json!({
        "model": model,
        "max_tokens": 4096,
        "system": payload.system_prompt,
        "messages": [
            {"role": "user", "content": content_blocks}
        ]
    });
    if !model_disallows_custom_temperature(model) {
        body["temperature"] = serde_json::json!(0.1);
    }
    if streaming {
        body["stream"] = serde_json::json!(true);
    }

    let url = resolve_request_url(&auth.base_url, WireProtocol::AnthropicMessages);
    let agent = build_http_agent(&url, if streaming { 120 } else { 60 });
    let mut req = attach_anthropic_auth(agent.post(&url), preset, &auth.bearer_token)
        .set("Content-Type", "application/json");
    if streaming {
        req = req.set("Accept", "text/event-stream, application/json");
    }
    for (k, v) in &auth.extra_headers {
        req = req.set(k, v);
    }

    if !streaming {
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
        return Ok(CompletionOutput {
            text: combined,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let resp = match req.send_json(body) {
        Ok(r) => ensure_success(r)?,
        Err(ureq::Error::Status(code, _)) => return Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => return Err(security::transport_error(t)),
    };

    let content_type = resp.content_type().to_ascii_lowercase();
    if content_type.contains("application/json") {
        let json: serde_json::Value = resp
            .into_json()
            .map_err(|_| AiError::InvalidModelOutput("invalid provider response JSON".into()))?;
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
        if let Some(cb) = on_token.as_deref_mut() {
            cb(&combined);
        }
        let usage = extract_anthropic_usage(&json);
        return Ok(CompletionOutput {
            text: combined,
            sent_image_bytes: sent_bytes,
            usage,
            resolved_endpoint: url,
        });
    }

    let reader = std::io::BufReader::new(resp.into_reader());
    let (combined, usage) = parse_anthropic_sse_stream(reader, on_token)?;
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
    security::require_supported(preset)?;
    if preset.protocol == WireProtocol::OfflineMock {
        return Ok(vec![DiscoveredModel {
            id: preset.default_model.clone(),
            supports_vision: false,
        }]);
    }
    security::validate_exchange(preset, auth, &[])?;
    let Some(url) = resolve_models_url(&auth.base_url, preset.protocol) else {
        if preset.id == "chatgpt-codex" {
            return Ok(vec![
                DiscoveredModel {
                    id: "gpt-5.3-codex".into(),
                    supports_vision: true,
                },
                DiscoveredModel {
                    id: "gpt-5.2-codex".into(),
                    supports_vision: true,
                },
                DiscoveredModel {
                    id: "gpt-5.1-codex".into(),
                    supports_vision: true,
                },
            ]);
        }
        return Ok(if preset.default_model.is_empty() {
            vec![]
        } else {
            vec![DiscoveredModel {
                id: preset.default_model.clone(),
                supports_vision: preset.supports_vision,
            }]
        });
    };

    let agent = build_http_agent(&url, 15);
    let mut req = agent.get(&url).set("Accept", "application/json");
    match preset.protocol {
        WireProtocol::AnthropicMessages => {
            req = attach_anthropic_auth(req, preset, &auth.bearer_token);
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
    checked_models(&json, auth)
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
                Ok(resp) if (200..300).contains(&resp.status()) => {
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
                _ => LocalRuntimeDiscovery {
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
    security::require_supported(preset)?;
    if preset.protocol != WireProtocol::OfflineMock {
        security::validate_exchange(preset, auth, &[model])?;
    }
    let t0 = Instant::now();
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
            let agent = build_http_agent(&url, 20);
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
                    let resp = ensure_success(resp)?;
                    let status = resp.status();
                    let detail = resp
                        .into_json::<serde_json::Value>()
                        .ok()
                        .map(|v| checked_models(&v, auth))
                        .transpose()?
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
                Err(ureq::Error::Status(400 | 404 | 405 | 501, _)) if !model.trim().is_empty() => {
                    let ping = PromptPayload {
                        system_prompt: "Reply with OK.",
                        user_text: "ping",
                        preview_jpeg: None,
                        reference_jpeg: None,
                    };
                    let _ = call_openai_chat_completions(preset, auth, model, &ping, None)?;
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
                        note: "OpenAI-compatible endpoint verified via zero-photo ping (/models unavailable).".into(),
                    })
                }
                Err(ureq::Error::Status(code, _)) => Err(map_http_status_error(code)),
                Err(ureq::Error::Transport(t)) => Err(security::transport_error(t)),
            }
        }
        WireProtocol::AnthropicMessages => {
            let url = resolve_models_url(&auth.base_url, preset.protocol)
                .unwrap_or_else(|| format!("{}/v1/models", auth.base_url.trim_end_matches('/')));
            let agent = build_http_agent(&url, 20);
            let mut req = attach_anthropic_auth(agent.get(&url), preset, &auth.bearer_token)
                .set("Accept", "application/json");
            for (k, v) in &auth.extra_headers {
                req = req.set(k, v);
            }
            match req.call() {
                Ok(resp) => {
                    let resp = ensure_success(resp)?;
                    let status = resp.status();
                    let detail = resp
                        .into_json::<serde_json::Value>()
                        .ok()
                        .map(|v| checked_models(&v, auth))
                        .transpose()?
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
                Err(ureq::Error::Status(404 | 405 | 501, _)) => {
                    let ping = PromptPayload {
                        system_prompt: "Reply with OK.",
                        user_text: "ping",
                        preview_jpeg: None,
                        reference_jpeg: None,
                    };
                    let _ = call_anthropic_messages(preset, auth, model, &ping, None)?;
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
                Err(ureq::Error::Transport(t)) => Err(security::transport_error(t)),
            }
        }
        WireProtocol::OpenAiCodexResponses => {
            let ping = PromptPayload {
                system_prompt: "Reply with the word OK only.",
                user_text: "ping",
                preview_jpeg: None,
                reference_jpeg: None,
            };
            let _ = call_openai_codex_responses(preset, auth, model, &ping, None)?;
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

pub fn parse_openai_sse_stream<R: BufRead>(
    reader: R,
    mut on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<(String, Option<TokenUsage>), AiError> {
    let mut content = String::new();
    let mut usage: Option<TokenUsage> = None;

    for line in reader.lines() {
        let line = line.map_err(|_| AiError::Transport("SSE read error".into()))?;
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
        if let Some(u) = extract_openai_usage(&event) {
            usage = Some(u);
        }
        if let Some(delta) = event.pointer("/choices/0/delta") {
            if let Some(reasoning) = delta
                .get("reasoning_content")
                .or_else(|| delta.get("reasoning"))
                .and_then(|v| v.as_str())
                && !reasoning.is_empty()
                && let Some(cb) = on_token.as_deref_mut()
            {
                cb(reasoning);
            }
            if let Some(chunk) = delta.get("content").and_then(|v| v.as_str())
                && !chunk.is_empty()
            {
                content.push_str(chunk);
                if let Some(cb) = on_token.as_deref_mut() {
                    cb(chunk);
                }
            }
        }
    }

    if content.trim().is_empty() {
        return Err(AiError::InvalidModelOutput(
            "OpenAI SSE stream yielded no content text".into(),
        ));
    }
    Ok((content, usage))
}

pub fn parse_anthropic_sse_stream<R: BufRead>(
    reader: R,
    mut on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<(String, Option<TokenUsage>), AiError> {
    let mut combined = String::new();
    let mut input_tokens: Option<u64> = None;
    let mut output_tokens: u64 = 0;

    for line in reader.lines() {
        let line = line.map_err(|_| AiError::Transport("SSE read error".into()))?;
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
            "message_start" => {
                if let Some(u) = event.pointer("/message/usage") {
                    if let Some(i) = u.get("input_tokens").and_then(|v| v.as_u64()) {
                        input_tokens = Some(i);
                    }
                    if let Some(o) = u.get("output_tokens").and_then(|v| v.as_u64()) {
                        output_tokens = output_tokens.max(o);
                    }
                }
            }
            "content_block_delta" => {
                if let Some(delta) = event.get("delta") {
                    match delta.get("type").and_then(|v| v.as_str()) {
                        Some("text_delta") => {
                            if let Some(t) = delta.get("text").and_then(|v| v.as_str())
                                && !t.is_empty()
                            {
                                combined.push_str(t);
                                if let Some(cb) = on_token.as_deref_mut() {
                                    cb(t);
                                }
                            }
                        }
                        Some("thinking_delta") => {
                            if let Some(t) = delta.get("thinking").and_then(|v| v.as_str())
                                && !t.is_empty()
                                && let Some(cb) = on_token.as_deref_mut()
                            {
                                cb(t);
                            }
                        }
                        _ => {}
                    }
                }
            }
            "message_delta" => {
                if let Some(u) = event.get("usage") {
                    if let Some(i) = u.get("input_tokens").and_then(|v| v.as_u64()) {
                        input_tokens = Some(i);
                    }
                    if let Some(o) = u.get("output_tokens").and_then(|v| v.as_u64()) {
                        output_tokens = output_tokens.max(o);
                    }
                }
            }
            "error" => {
                return Err(AiError::Transient {
                    status: 500,
                    detail: "Anthropic response stream returned an error".into(),
                });
            }
            _ => {}
        }
    }

    if combined.trim().is_empty() {
        return Err(AiError::InvalidModelOutput(
            "Anthropic SSE stream contained no text blocks".into(),
        ));
    }
    let usage = input_tokens.map(|input| TokenUsage {
        input_tokens: input,
        output_tokens,
        total_tokens: input + output_tokens,
    });
    Ok((combined, usage))
}

pub fn parse_codex_sse_stream<R: BufRead>(
    reader: R,
) -> Result<(String, Option<TokenUsage>), AiError> {
    parse_codex_sse_stream_with_callback(reader, None)
}

pub fn parse_codex_sse_stream_with_callback<R: BufRead>(
    reader: R,
    mut on_token: Option<&mut dyn FnMut(&str)>,
) -> Result<(String, Option<TokenUsage>), AiError> {
    let mut delta_text = String::new();
    let mut completed_text: Option<String> = None;
    let mut usage: Option<TokenUsage> = None;

    for line in reader.lines() {
        let line = line.map_err(|_| AiError::Transport("SSE read error".into()))?;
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
                    if !d.is_empty()
                        && let Some(cb) = on_token.as_deref_mut()
                    {
                        cb(d);
                    }
                }
            }
            "response.reasoning_summary_text.delta" => {
                if let Some(d) = event.get("delta").and_then(|v| v.as_str())
                    && !d.is_empty()
                    && let Some(cb) = on_token.as_deref_mut()
                {
                    cb(d);
                }
            }
            "response.output_text.done" => {
                if delta_text.is_empty()
                    && let Some(t) = event.get("text").and_then(|v| v.as_str())
                {
                    delta_text.push_str(t);
                    if !t.is_empty()
                        && let Some(cb) = on_token.as_deref_mut()
                    {
                        cb(t);
                    }
                }
            }
            "response.completed" | "response.incomplete" | "response.done" => {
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
        if let Some(cb) = on_token {
            cb(&text);
        }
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

fn checked_models(json: &serde_json::Value, auth: &ResolvedAuth) -> Result<Vec<DiscoveredModel>, AiError> {
    let models = extract_discovered_models(json);
    for model in &models {
        security::reject_echo(&auth.bearer_token, &model.id)?;
    }
    Ok(models)
}

// ureq with redirects disabled returns 3xx as Ok. A redirect is neither a
// successful credential probe nor a model response and must never be replayed.
fn ensure_success(response: ureq::Response) -> Result<ureq::Response, AiError> {
    if (200..300).contains(&response.status()) {
        Ok(response)
    } else {
        Err(map_http_status_error(response.status()))
    }
}

fn read_json_response(
    resp: Result<ureq::Response, ureq::Error>,
) -> Result<serde_json::Value, AiError> {
    match resp {
        Ok(r) => ensure_success(r)?
            .into_json()
            .map_err(|_| AiError::InvalidModelOutput("invalid provider response JSON".into())),
        Err(ureq::Error::Status(code, _)) => Err(map_http_status_error(code)),
        Err(ureq::Error::Transport(t)) => Err(security::transport_error(t)),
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
