//! OAuth 2.0 PKCE Browser Login, RFC 8628 Device Authorization Grant, and automatic token refresh.
//!
//! Active flows are OpenRouter PKCE and Hugging Face public device grant. Legacy data formats are
//! retained for existing stores. Authorization requires an active catalog entry.
//! Historical formats:
//! - OpenAI ChatGPT Plus/Pro (Codex PKCE web login -> `chatgpt.com/backend-api/codex/responses`)
//! - OpenRouter PKCE web login (`openrouter.ai/auth` -> `openrouter.ai/api/v1/auth/keys`)
//! - GitHub Copilot Device Flow (`github.com/login/device/code` -> `copilot_internal/v2/token`)
//! - Kimi Code Device Flow (`auth.kimi.com/api/oauth/device_authorization` + `X-Msh-*` telemetry)
//! - Qwen Portal / Qwen Code Device Flow + PKCE (`chat.qwen.ai/api/v1/oauth2/device/code`)

use crate::{AiError, same_endpoint, validate_endpoint_security, validate_provider_endpoint};
use crate::auth_store::{AuthStore, ProviderAuthStatus, StoredCredential, now_unix_secs};
use crate::catalog::{AuthMethod, OAuthConfig, ProviderPreset, TokenExchangeKind};
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::time::Duration;
use url::Url;

const REFRESH_MARGIN_SECS: u64 = 60;

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PkcePair {
    pub verifier: String,
    pub challenge: String,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowserLoginChallenge {
    pub provider: String,
    pub authorize_url: String,
    pub redirect_uri: String,
    pub state: String,
    pub code_verifier: String,
}

#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceLoginSession {
    pub client_id: String,
    pub provider: String,
    pub device_code: String,
    pub user_code: String,
    pub verification_uri: String,
    #[serde(default)]
    pub verification_uri_complete: Option<String>,
    pub expires_at: u64,
    pub interval_secs: u64,
    #[serde(default)]
    pub code_verifier: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub enum DevicePollOutcome {
    Pending {
        interval_secs: u64,
    },
    Authorized {
        auth: ProviderAuthStatus,
    },
    Expired,
    Denied {
        detail: String,
    },
}

#[derive(Clone)]
pub struct ResolvedAuth {
    pub bearer_token: String,
    pub base_url: String,
    pub account_id: Option<String>,
    pub extra_headers: BTreeMap<String, String>,
    pub source: String,
}

impl Drop for ResolvedAuth {
    fn drop(&mut self) {
        zeroize::Zeroize::zeroize(&mut self.bearer_token);
    }
}

pub fn generate_random_urlsafe(num_bytes: usize) -> Result<String, AiError> {
    let mut buf = vec![0u8; num_bytes];
    getrandom::fill(&mut buf)
        .map_err(|e| AiError::OAuth(format!("OS randomness error: {e}")))?;
    Ok(base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(buf))
}

pub fn generate_pkce_pair() -> Result<PkcePair, AiError> {
    let verifier = generate_random_urlsafe(32)?;
    let digest = Sha256::digest(verifier.as_bytes());
    let challenge = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(digest);
    Ok(PkcePair {
        verifier,
        challenge,
    })
}

/// A PKCE challenge for OpenRouter's documented paste-code flow, without a callback URL.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OpenRouterCodeLogin {
    pub authorization_url: String,
    pub code_verifier: String,
}

pub fn start_openrouter_code_login() -> Result<OpenRouterCodeLogin, AiError> {
    let oauth = openrouter_code_configuration()?;
    let mut authorization_url = oauth
        .authorize_url
        .as_deref()
        .and_then(|url| Url::parse(url).ok())
        .filter(|url| url.scheme() == "https" && url.host_str().is_some())
        .ok_or_else(|| AiError::OAuth("Invalid OpenRouter authorization endpoint".into()))?;
    let pkce = generate_pkce_pair()?;
    authorization_url
        .query_pairs_mut()
        .append_pair("code_challenge", &pkce.challenge)
        .append_pair("code_challenge_method", "S256")
        .extend_pairs(&oauth.extra_authorize_params);
    Ok(OpenRouterCodeLogin {
        authorization_url: authorization_url.into(),
        code_verifier: pkce.verifier,
    })
}

/// Returns the user-authorized API key to a native caller for Keychain storage.
pub fn redeem_openrouter_code(code: &str, verifier: &str) -> Result<String, AiError> {
    redeem_openrouter_code_with(&openrouter_code_configuration()?, code, verifier)
}

fn openrouter_code_configuration() -> Result<OAuthConfig, AiError> {
    crate::find_provider("openrouter")
        .and_then(|preset| preset.oauth)
        .filter(|oauth| oauth.token_exchange_kind == TokenExchangeKind::OpenRouterPkceKey)
        .ok_or_else(|| AiError::OAuth("OpenRouter API key authorization is unavailable".into()))
}

fn redeem_openrouter_code_with(
    oauth: &OAuthConfig,
    code: &str,
    verifier: &str,
) -> Result<String, AiError> {
    if code.is_empty()
        || code.len() > 2048
        || code.contains(char::is_whitespace)
        || !(43..=128).contains(&verifier.len())
        || !verifier
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"-._~".contains(&c))
    {
        return Err(AiError::OAuth("Invalid OpenRouter authorization code or verifier".into()));
    }
    // The server's error body can contain request details. Expose only a local message.
    match exchange_authorization_code(oauth, code, verifier, "") {
        Ok(StoredCredential::ApiKey { key, .. }) => Ok(key),
        _ => Err(AiError::OAuth("OpenRouter could not exchange the authorization code".into())),
    }
}

pub fn extract_jwt_claim(jwt: &str, namespace: &str, key: &str) -> Option<String> {
    let payload_b64 = jwt.split('.').nth(1)?;
    let decoded = base64::engine::general_purpose::URL_SAFE_NO_PAD
        .decode(payload_b64)
        .or_else(|_| base64::engine::general_purpose::URL_SAFE.decode(payload_b64))
        .ok()?;
    let json: serde_json::Value = serde_json::from_slice(&decoded).ok()?;
    if namespace.is_empty() {
        json.get(key)?.as_str().map(ToString::to_string)
    } else {
        json.get(namespace)?
            .get(key)?
            .as_str()
            .map(ToString::to_string)
    }
}

pub fn normalize_resource_base_url(resource_url: &str) -> String {
    let trimmed = resource_url.trim().trim_end_matches('/');
    let with_scheme = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_string()
    } else {
        format!("https://{trimmed}")
    };
    if with_scheme.ends_with("/v1") {
        with_scheme
    } else {
        format!("{with_scheme}/v1")
    }
}

fn oauth_agent(target_url: &str) -> ureq::Agent {
    crate::transport::build_http_agent(target_url, 30)
}

pub fn build_browser_login_challenge(
    preset: &ProviderPreset,
    redirect_uri_override: Option<&str>,
) -> Result<BrowserLoginChallenge, AiError> {
    crate::security::require_supported(preset)?;
    let oauth = preset.oauth.as_ref().ok_or_else(|| {
        AiError::OAuth(format!(
            "provider `{}` does not support browser OAuth login",
            preset.id
        ))
    })?;
    let authorize_base = oauth.authorize_url.as_deref().ok_or_else(|| {
        AiError::OAuth(format!(
            "provider `{}` uses device-code login, not browser PKCE redirect",
            preset.id
        ))
    })?;

    let pkce = generate_pkce_pair()?;
    let state = generate_random_urlsafe(16)?;
    let redirect_uri = redirect_uri_override
        .map(ToString::to_string)
        .or_else(|| oauth.redirect_uri.clone())
        .unwrap_or_else(|| "http://127.0.0.1:1455/auth/callback".into());

    let mut url = Url::parse(authorize_base)
        .map_err(|e| AiError::OAuth(format!("invalid authorizeUrl `{authorize_base}`: {e}")))?;

    {
        let mut pairs = url.query_pairs_mut();
        match oauth.token_exchange_kind {
            TokenExchangeKind::OpenRouterPkceKey => {
                // OpenRouter PKCE uses `callback_url` with state embedded in the callback query.
                let mut cb = Url::parse(&redirect_uri)
                    .map_err(|e| AiError::OAuth(format!("invalid redirect URI: {e}")))?;
                cb.query_pairs_mut().append_pair("state", &state);
                pairs.append_pair("callback_url", cb.as_str());
                pairs.append_pair("code_challenge", &pkce.challenge);
                pairs.append_pair("code_challenge_method", "S256");
                pairs.extend_pairs(&oauth.extra_authorize_params);
            }
            TokenExchangeKind::StandardOAuth | TokenExchangeKind::GithubCopilotSession => {
                pairs.append_pair("response_type", "code");
                pairs.append_pair("client_id", &oauth.client_id);
                pairs.append_pair("redirect_uri", &redirect_uri);
                if !oauth.scopes.is_empty() {
                    pairs.append_pair("scope", &oauth.scopes.join(" "));
                }
                pairs.append_pair("code_challenge", &pkce.challenge);
                pairs.append_pair("code_challenge_method", "S256");
                pairs.append_pair("state", &state);
                for (k, v) in &oauth.extra_authorize_params {
                    pairs.append_pair(k, v);
                }
            }
        }
    }

    Ok(BrowserLoginChallenge {
        provider: preset.id.clone(),
        authorize_url: url.to_string(),
        redirect_uri,
        state,
        code_verifier: pkce.verifier,
    })
}

/// Parses either a full callback URL (`http://localhost:1455/auth/callback?code=...&state=...`),
/// a query string (`code=...&state=...`), `code#state`, or a bare authorization code.
pub fn parse_callback_input(raw: &str) -> Result<(String, Option<String>), AiError> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(AiError::OAuth("empty authorization code or callback URL".into()));
    }
    if let Ok(parsed) = Url::parse(trimmed) {
        let mut code = None;
        let mut state = None;
        let mut err = None;
        for (k, v) in parsed.query_pairs() {
            match k.as_ref() {
                "code" => code = Some(v.into_owned()),
                "state" => state = Some(v.into_owned()),
                "error" => err = Some(v.into_owned()),
                _ => {}
            }
        }
        if err.is_some() {
            return Err(AiError::OAuth("provider returned an OAuth error".into()));
        }
        let code = code.ok_or_else(|| {
            AiError::OAuth("callback URL is missing the `code` query parameter".into())
        })?;
        return Ok((code, state));
    }
    if trimmed.contains("code=") {
        let synthetic = format!("http://localhost/callback?{}", trimmed.trim_start_matches('?'));
        return parse_callback_input(&synthetic);
    }
    if let Some((code, state)) = trimmed.split_once('#') {
        return Ok((code.to_string(), Some(state.to_string())));
    }
    Ok((trimmed.to_string(), None))
}

pub fn complete_browser_login_manual(
    preset: &ProviderPreset,
    challenge: &BrowserLoginChallenge,
    callback_input: &str,
    store: &mut AuthStore,
) -> Result<ProviderAuthStatus, AiError> {
    crate::security::require_supported(preset)?;
    let (code, returned_state) = parse_callback_input(callback_input)?;
    let full_callback = Url::parse(callback_input.trim()).is_ok()
        || callback_input.contains("code=");
    if challenge.provider != preset.id
        || (full_callback && returned_state.is_none())
        || returned_state.as_ref().is_some_and(|st| st != &challenge.state)
    {
        return Err(AiError::OAuth(
            "OAuth state mismatch; possible CSRF or stale login session".into(),
        ));
    }
    let oauth = preset.oauth.as_ref().ok_or_else(|| {
        AiError::OAuth(format!("provider `{}` has no OAuth configuration", preset.id))
    })?;
    let cred = exchange_authorization_code(
        oauth,
        &code,
        &challenge.code_verifier,
        &challenge.redirect_uri,
    )?;
    store
        .set(&preset.id, cred)
        .map_err(AiError::OAuth)?;
    Ok(store.status_for(preset))
}

/// Runs a full local loopback browser OAuth PKCE flow with a single-request HTTP callback server.
pub fn run_loopback_browser_login<F>(
    preset: &ProviderPreset,
    timeout: Duration,
    store: &mut AuthStore,
    on_authorize_url: F,
) -> Result<ProviderAuthStatus, AiError>
where
    F: FnOnce(&BrowserLoginChallenge),
{
    crate::security::require_supported(preset)?;
    let oauth = preset.oauth.as_ref().ok_or_else(|| {
        AiError::OAuth(format!(
            "provider `{}` does not support browser OAuth login",
            preset.id
        ))
    })?;
    let port = oauth.loopback_port.unwrap_or(0);
    let listener = TcpListener::bind(("127.0.0.1", port)).map_err(|e| {
        AiError::OAuth(format!(
            "cannot bind local OAuth callback port {port}: {e}. Retry with `--manual`."
        ))
    })?;
    let actual_port = listener
        .local_addr()
        .map_err(|e| AiError::OAuth(e.to_string()))?
        .port();
    // Also bind IPv6 loopback (::1) on the same port when available, because browsers on macOS
    // often resolve `localhost` to `::1` before `127.0.0.1`.
    let ipv6_listener = TcpListener::bind(("::1", actual_port)).ok();
    let redirect_uri = match &oauth.redirect_uri {
        Some(template) if oauth.loopback_port.is_some() => template.clone(),
        _ => format!("http://127.0.0.1:{actual_port}/auth/callback"),
    };

    let challenge = build_browser_login_challenge(preset, Some(&redirect_uri))?;
    on_authorize_url(&challenge);

    listener
        .set_nonblocking(true)
        .map_err(|e| AiError::OAuth(e.to_string()))?;
    if let Some(ref l6) = ipv6_listener {
        let _ = l6.set_nonblocking(true);
    }
    let deadline = std::time::Instant::now() + timeout;

    let mut listeners = vec![listener];
    if let Some(l6) = ipv6_listener {
        listeners.push(l6);
    }

    let request_target = loop {
        let mut accepted = None;
        for l in &listeners {
            match l.accept() {
                Ok((stream, _)) => {
                    accepted = Some(stream);
                    break;
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => continue,
                Err(e) => return Err(AiError::OAuth(format!("callback accept error: {e}"))),
            }
        }
        if let Some(mut stream) = accepted {
            let _ = stream.set_nonblocking(false);
            let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
            let mut buf = [0u8; 8192];
            let n = stream.read(&mut buf).unwrap_or(0);
            let req_text = String::from_utf8_lossy(&buf[..n]);
            let first_line = req_text.lines().next().unwrap_or("");
            let target = first_line.split_whitespace().nth(1).unwrap_or("/");
            if target == "/favicon.ico" {
                let _ = stream.write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
                continue;
            }
            let callback = format!("http://localhost:{actual_port}{target}");
            if !first_line.starts_with("GET /auth/callback?")
                || !matches!(parse_callback_input(&callback), Ok((_, Some(state))) if state == challenge.state)
            {
                let _ = stream.write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n");
                continue;
            }
            let html = "<!doctype html><html><head><meta charset=\"utf-8\"><title>LumaSway Sign-In</title></head><body style=\"font-family:-apple-system,sans-serif;background:#111113;color:#f5f5f7;display:grid;place-items:center;height:100vh;margin:0\"><div style=\"text-align:center\"><h2>LumaSway · 弄影</h2><p>Authentication received. You may close this tab and return to LumaSway.</p><p>授权已完成，可关闭此标签页返回弄影。</p></div></body></html>";
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                html.len(),
                html
            );
            let _ = stream.write_all(resp.as_bytes());
            let _ = stream.flush();
            break target.to_string();
        }
        if std::time::Instant::now() >= deadline {
            return Err(AiError::OAuth(
                "timed out waiting for browser OAuth callback; retry or use `--manual`"
                    .into(),
            ));
        }
        std::thread::sleep(Duration::from_millis(100));
    };

    let full_cb = format!("http://localhost:{actual_port}{request_target}");
    complete_browser_login_manual(preset, &challenge, &full_cb, store)
}

pub fn exchange_authorization_code(
    oauth: &OAuthConfig,
    code: &str,
    code_verifier: &str,
    redirect_uri: &str,
) -> Result<StoredCredential, AiError> {
    let mut preset = crate::find_provider("openrouter")
        .ok_or_else(|| AiError::OAuth("OpenRouter authorization unavailable".into()))?;
    preset.oauth = Some(oauth.clone());
    crate::security::require_supported(&preset)?;
    let agent = oauth_agent(&oauth.token_url);
    let now = now_unix_secs();

    match oauth.token_exchange_kind {
        TokenExchangeKind::OpenRouterPkceKey => {
            let body = serde_json::json!({
                "code": code,
                "code_verifier": code_verifier,
                "code_challenge_method": "S256"
            });
            let resp = agent
                .post(&oauth.token_url)
                .set("Content-Type", "application/json")
                .send_json(body);
            let json = parse_oauth_json_response(resp)?;
            let key = json
                .get("key")
                .and_then(|v| v.as_str())
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| {
                    AiError::OAuth("OpenRouter key exchange response missing `key`".into())
                })?;
            Ok(StoredCredential::ApiKey {
                key: key.to_string(),
                updated_at: now,
            })
        }
        TokenExchangeKind::StandardOAuth | TokenExchangeKind::GithubCopilotSession => {
            let resp = agent
                .post(&oauth.token_url)
                .set("Accept", "application/json")
                .send_form(&[
                    ("grant_type", "authorization_code"),
                    ("client_id", oauth.client_id.as_str()),
                    ("code", code),
                    ("code_verifier", code_verifier),
                    ("redirect_uri", redirect_uri),
                ]);
            let json = parse_oauth_json_response(resp)?;
            parse_oauth_token_json(oauth, &json, None)
        }
    }
}

/// Public applications register their own client ID. No client secret, copied
/// session, account identifier or provider-specific telemetry is required.
pub fn start_device_login(
    preset: &ProviderPreset,
    _store: &mut AuthStore,
) -> Result<DeviceLoginSession, AiError> {
    let client = std::env::var("LUMASWAY_HF_CLIENT_ID").unwrap_or_default();
    begin_public_device_login(preset, &client)
}

fn device_config(preset: &ProviderPreset) -> Result<&OAuthConfig, AiError> {
    crate::security::require_supported(preset)?;
    preset.oauth.as_ref().filter(|_| preset.supports_device_oauth())
        .ok_or_else(|| AiError::OAuth("device authorization unavailable".into()))
}

fn valid_client(id: &str) -> bool {
    (4..=128).contains(&id.len())
        && !id.starts_with("hf_") && !id.starts_with("sk-")
        && id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

pub fn begin_public_device_login(
    preset: &ProviderPreset,
    client: &str,
) -> Result<DeviceLoginSession, AiError> {
    let oauth = device_config(preset)?;
    let client = client.trim();
    if !valid_client(client) {
        return Err(AiError::OAuth("enter a public Hugging Face device app client ID or set LUMASWAY_HF_CLIENT_ID".into()));
    }
    let url = oauth.device_code_url.as_deref()
        .ok_or_else(|| AiError::OAuth("device authorization unavailable".into()))?;
    let result = oauth_agent(url).post(url).set("Accept", "application/json")
        .send_form(&[("client_id", client), ("scope", "inference-api")]);
    device_challenge(client, &parse_oauth_json_response(result)?)
}

fn device_challenge(client: &str, json: &serde_json::Value) -> Result<DeviceLoginSession, AiError> {
    let invalid = || AiError::OAuth("invalid Hugging Face device challenge".into());
    let uri = json["verification_uri"].as_str().ok_or_else(invalid)?;
    let url = Url::parse(uri).map_err(|_| invalid())?;
    if url.scheme() != "https" || url.host_str() != Some("huggingface.co")
        || !url.username().is_empty() || url.password().is_some() || url.port().is_some()
        || url.query().is_some() || url.fragment().is_some() {
        return Err(invalid());
    }
    let user = json["user_code"].as_str().ok_or_else(invalid)?;
    let code = json["device_code"].as_str().ok_or_else(invalid)?;
    if !(4..=32).contains(&user.len()) || !user.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
        || code.is_empty() || code.len() > 4096 || !code.bytes().all(|b| b.is_ascii_graphic()) {
        return Err(invalid());
    }
    let seconds = json["expires_in"].as_u64().filter(|v| (1..=3600).contains(v)).ok_or_else(invalid)?;
    Ok(DeviceLoginSession {
        provider: "huggingface".into(),
        client_id: client.into(),
        device_code: code.into(),
        user_code: user.into(),
        verification_uri: url.to_string(),
        verification_uri_complete: None,
        expires_at: now_unix_secs() + seconds,
        interval_secs: json["interval"].as_u64().unwrap_or(5).clamp(5, 3600),
        code_verifier: None,
    })
}

/// Native clients consume the access token directly in their protected key
/// field. This transient result must never enter the CLI response or a log.
#[derive(Serialize)]
#[serde(tag = "status", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum DeviceGrant {
    Pending { interval_secs: u64 },
    Denied,
    Expired,
    Authorized { access_token: String, refresh_token: Option<String>, expires_at: Option<u64> },
}

fn device_grant(json: &serde_json::Value, interval: u64, success: bool) -> Result<DeviceGrant, AiError> {
    let invalid = || AiError::OAuth("invalid Hugging Face authorization response".into());
    if let Some(error) = json.get("error") {
        return match error.as_str() {
            Some("authorization_pending") => Ok(DeviceGrant::Pending { interval_secs: interval }),
            Some("slow_down") => Ok(DeviceGrant::Pending { interval_secs: interval.saturating_add(5) }),
            Some("access_denied") => Ok(DeviceGrant::Denied),
            Some("expired_token") => Ok(DeviceGrant::Expired),
            _ => Err(invalid()),
        };
    }
    if !success || !json["token_type"].as_str().is_some_and(|v| v.eq_ignore_ascii_case("bearer")) {
        return Err(invalid());
    }
    if let Some(scope) = json.get("scope") {
        let scopes = scope.as_str().ok_or_else(invalid)?.split_whitespace().collect::<Vec<_>>();
        if !scopes.contains(&"inference-api") || scopes.iter().any(|s| !matches!(*s, "inference-api" | "openid" | "profile")) {
            return Err(AiError::OAuth("inference-api scope required; use an inference-only application".into()));
        }
    }
    let token = json["access_token"].as_str()
        .filter(|t| !t.is_empty() && t.len() <= 8192 && t.bytes().all(|b| b.is_ascii_graphic()))
        .ok_or_else(invalid)?;
    let expires_at = if let Some(seconds) = json.get("expires_in") {
        Some(now_unix_secs().checked_add(seconds.as_u64().filter(|s| *s > 0).ok_or_else(invalid)?).ok_or_else(invalid)?)
    } else { None };
    let refresh_token = json.get("refresh_token").filter(|v| !v.is_null()).map(|value| {
        value.as_str().filter(|s| valid_refresh_token(s)).map(str::to_owned).ok_or_else(invalid)
    }).transpose()?;
    Ok(DeviceGrant::Authorized { access_token: token.into(), refresh_token, expires_at })
}

pub fn poll_public_device_login(
    preset: &ProviderPreset, session: &DeviceLoginSession,
) -> Result<DeviceGrant, AiError> {
    let oauth = device_config(preset)?;
    if session.provider != preset.id || !valid_client(&session.client_id) || session.device_code.is_empty() {
        return Err(AiError::OAuth("invalid device session".into()));
    }
    if now_unix_secs() >= session.expires_at { return Ok(DeviceGrant::Expired); }
    let result = oauth_agent(&oauth.token_url).post(&oauth.token_url)
        .set("Accept", "application/json").send_form(&[
            ("client_id", &session.client_id),
            ("device_code", &session.device_code),
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
        ]);
    let (resp, ok) = match result {
        Ok(r) if (200..300).contains(&r.status()) => (r, true),
        Err(ureq::Error::Status(400 | 403 | 428, r)) => (r, false),
        Err(ureq::Error::Status(429, _)) => return Ok(DeviceGrant::Pending {
            interval_secs: session.interval_secs.saturating_add(5),
        }),
        Err(ureq::Error::Transport(t)) => return Err(crate::security::transport_error(t)),
        _ => return Err(AiError::OAuth("device authorization failed".into())),
    };
    let json = resp.into_json().map_err(|_| AiError::OAuth("invalid device response".into()))?;
    if now_unix_secs() >= session.expires_at { return Ok(DeviceGrant::Expired); }
    device_grant(&json, session.interval_secs, ok)
}

pub fn poll_device_login_once(
    preset: &ProviderPreset,
    session: &DeviceLoginSession,
    store: &mut AuthStore,
) -> Result<DevicePollOutcome, AiError> {
    match poll_public_device_login(preset, session)? {
        DeviceGrant::Pending { interval_secs } => Ok(DevicePollOutcome::Pending { interval_secs }),
        DeviceGrant::Expired => Ok(DevicePollOutcome::Expired),
        DeviceGrant::Denied => Ok(DevicePollOutcome::Denied { detail: "authorization denied".into() }),
        DeviceGrant::Authorized { access_token, refresh_token, expires_at } => {
            store.set(&preset.id, StoredCredential::OAuth {
                access_token, expires_at, token_type: Some("Bearer".into()),
                client_id: Some(session.client_id.clone()), resource_url: None, refresh_token, account_id: None, updated_at: now_unix_secs(),
            }).map_err(AiError::OAuth)?;
            Ok(DevicePollOutcome::Authorized { auth: store.status_for(preset) })
        }
    }
}

#[cfg(test)]
mod device_tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn challenge_pins_hugging_face_and_rejects_private_tokens() {
        let provider = crate::find_provider("huggingface").unwrap();
        assert!(begin_public_device_login(&provider, "hf_synthetic_not_a_client").is_err());
        let mut challenge = json!({"verification_uri":"https://huggingface.co/device","user_code":"ABCD-2345",
            "device_code":"synthetic","interval":2,"expires_in":300});
        let mut session = device_challenge("public-id", &challenge).unwrap();
        assert_eq!(session.interval_secs, 5);
        session.expires_at = 0;
        assert!(matches!(poll_public_device_login(&provider, &session), Ok(DeviceGrant::Expired)));
        for url in ["http://huggingface.co/device","https://huggingface.co.attacker.example/",
                    "https://huggingface.co@other.example/", "https://huggingface.co/?redirect=other"] {
            challenge["verification_uri"] = json!(url);
            assert!(device_challenge("public-id", &challenge).is_err());
        }
    }

    #[test]
    fn grant_checks_scope_expiry_and_polling() {
        let poll = |error: &str| device_grant(&json!({"error":error}), 7, false);
        assert!(matches!(poll("authorization_pending"),Ok(DeviceGrant::Pending{interval_secs:7})));
        assert!(matches!(poll("slow_down"),Ok(DeviceGrant::Pending{interval_secs:12})));
        assert!(matches!(poll("access_denied"),Ok(DeviceGrant::Denied)));
        assert!(matches!(poll("expired_token"),Ok(DeviceGrant::Expired)));
        assert!(poll("unknown").is_err());
        let mut grant = json!({"access_token":"synthetic","token_type":"Bearer","expires_in":3600,
                              "scope":"inference-api","resource_url":"https://wrong.example"});
        assert!(matches!(device_grant(&grant,5,true),Ok(DeviceGrant::Authorized{..})));
        assert!(device_grant(&grant,5,false).is_err());
        grant["scope"] = json!("read-repos");
        assert!(device_grant(&grant,5,true).is_err());
    }
}

fn valid_refresh_token(token: &str) -> bool {
    !token.is_empty() && token.len() <= 8192 && token.bytes().all(|b| b.is_ascii_graphic())
}

/// Renewal uses only the issuer from the reviewed catalog, never a model URL
/// or any resource endpoint from the token response.
pub fn renew_public_device_login(
    preset: &ProviderPreset, client_id: &str, refresh: &str,
) -> Result<DeviceGrant, AiError> {
    let oauth = device_config(preset)?;
    if !valid_client(client_id) || !valid_refresh_token(refresh) {
        return Err(AiError::OAuth("invalid saved device session".into()));
    }
    let response = oauth_agent(&oauth.token_url).post(&oauth.token_url)
        .set("Accept", "application/json")
        .send_form(&[("grant_type", "refresh_token"), ("client_id", client_id),
                     ("refresh_token", refresh)]);
    let json = match response {
        Err(ureq::Error::Status(400 | 401 | 403, resp)) => {
            let error = resp.into_json::<serde_json::Value>().unwrap_or_default();
            return if matches!(error["error"].as_str(), Some("invalid_grant" | "invalid_client" | "access_denied")) {
                Ok(DeviceGrant::Denied)
            } else {
                Err(AiError::OAuth("unable to renew device authorization".into()))
            };
        }
        other => parse_oauth_json_response(other)?,
    };
    match device_grant(&json, 5, true)? {
        DeviceGrant::Authorized { access_token, refresh_token, expires_at } => Ok(DeviceGrant::Authorized {
            access_token, expires_at, refresh_token: Some(refresh_token.unwrap_or_else(|| refresh.to_owned())),
        }),
        _ => Err(AiError::OAuth("unable to renew device authorization".into())),
    }
}

pub fn refresh_oauth_token(
    preset: &ProviderPreset,
    oauth: &OAuthConfig,
    refresh_token: &str,
    store: &mut AuthStore,
) -> Result<StoredCredential, AiError> {
    crate::security::require_supported(preset)?;
    if preset.oauth.as_ref() != Some(oauth) || oauth.token_exchange_kind != TokenExchangeKind::StandardOAuth {
        return Err(AiError::OAuth("token exchange unavailable".into()));
    }
    let agent = oauth_agent(&oauth.token_url);
    let mut req = agent
        .post(&oauth.token_url)
        .set("Accept", "application/json");
    if oauth.send_device_telemetry_headers {
        let device_id = store.ensure_device_id().map_err(AiError::OAuth)?;
        req = attach_kimi_device_headers(req, &preset.extra_headers, &device_id);
    }

    let resp = req.send_form(&[
        ("grant_type", "refresh_token"),
        ("refresh_token", refresh_token),
        ("client_id", oauth.client_id.as_str()),
    ]);
    let json = parse_oauth_json_response(resp)?;
    parse_oauth_token_json(oauth, &json, Some(refresh_token))
}

pub fn exchange_github_copilot_session(
    preset: &ProviderPreset,
    oauth: &OAuthConfig,
    github_token: &str,
) -> Result<StoredCredential, AiError> {
    crate::security::require_supported(preset)?;
    if preset.oauth.as_ref() != Some(oauth) || oauth.token_exchange_kind != TokenExchangeKind::GithubCopilotSession {
        return Err(AiError::OAuth("token exchange unavailable".into()));
    }
    let exchange_url = oauth
        .session_exchange_url
        .as_deref()
        .unwrap_or("https://api.github.com/copilot_internal/v2/token");
    let agent = oauth_agent(exchange_url);
    let mut req = agent
        .get(exchange_url)
        .set("Authorization", &format!("token {github_token}"))
        .set("Accept", "application/json");
    for (k, v) in &preset.extra_headers {
        req = req.set(k, v);
    }
    let json = parse_oauth_json_response(req.call())?;
    let copilot_token = json
        .get("token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .ok_or_else(|| {
            AiError::OAuth(
                "GitHub Copilot token exchange returned no session token; check your Copilot subscription".into(),
            )
        })?;
    let expires_at = json.get("expires_at").and_then(|v| v.as_u64());
    let api_endpoint = json
        .pointer("/endpoints/api")
        .and_then(|v| v.as_str())
        .map(ToString::to_string);
    Ok(StoredCredential::CopilotSession {
        github_token: github_token.to_string(),
        copilot_token: Some(copilot_token.to_string()),
        copilot_expires_at: expires_at,
        api_endpoint,
        updated_at: now_unix_secs(),
    })
}

/// Resolves credentials, refreshes expired OAuth/Copilot session tokens, and computes runtime headers.
pub fn resolve_runtime_auth(
    preset: &ProviderPreset,
    explicit_api_key: Option<&str>,
    base_url_override: Option<&str>,
    store: &mut AuthStore,
) -> Result<ResolvedAuth, AiError> {
    resolve_runtime_auth_for_slot(preset, &preset.id, explicit_api_key, base_url_override, store)
}

pub fn resolve_runtime_auth_for_slot(
    preset: &ProviderPreset,
    credential_slot: &str,
    explicit_api_key: Option<&str>,
    base_url_override: Option<&str>,
    store: &mut AuthStore,
) -> Result<ResolvedAuth, AiError> {
    crate::security::require_supported(preset)?;
    if preset.interactive_plan() && (credential_slot != preset.id
        || explicit_api_key.is_none_or(|key| key.trim().is_empty())) {
        return Err(AiError::InteractivePlanRequired);
    }
    let named_profile = if credential_slot.eq_ignore_ascii_case(&preset.id) {
        None
    } else {
        let saved = store.get_profile(credential_slot)
            .ok_or_else(|| AiError::UnknownProvider(credential_slot.into()))?;
        let saved_base = saved.base_url.as_deref().unwrap_or(&preset.base_url);
        if saved.provider_id != preset.id || base_url_override.is_some_and(|url| {
            !same_endpoint(preset, saved_base, url)
        }) {
            return Err(AiError::EndpointMismatch(credential_slot.into()));
        }
        Some(saved)
    };
    let is_named = named_profile.is_some();
    let custom = preset.base_url.is_empty();
    let legacy_custom_endpoint = if custom && named_profile.is_none() {
        std::env::var("LUMASWAY_BASE_URL").ok().filter(|url| !url.trim().is_empty())
    } else {
        None
    };
    let effective_override = base_url_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .or_else(|| named_profile.and_then(|profile| profile.base_url.clone()))
        .or_else(|| legacy_custom_endpoint.clone());
    let endpoint = effective_override.as_deref().unwrap_or(&preset.base_url);
    validate_provider_endpoint(preset, endpoint)?;

    if preset.auth_method == AuthMethod::None {
        return Ok(ResolvedAuth {
            bearer_token: String::new(),
            base_url: endpoint.to_owned(),
            account_id: None,
            extra_headers: Default::default(),
            source: "local".into(),
        });
    }

    let named_env = named_profile.and_then(|profile| profile.credential_env.clone());
    let mut extra_headers = preset.extra_headers.clone();
    if preset
        .oauth
        .as_ref()
        .is_some_and(|o| o.send_device_telemetry_headers)
    {
        let device_id = store.ensure_device_id().map_err(AiError::OAuth)?;
        insert_kimi_device_headers(&mut extra_headers, &device_id);
    }

    // App-supplied credentials are scoped by the app's connection settings.
    if let Some(key) = explicit_api_key.map(str::trim).filter(|s| !s.is_empty()) {
        return resolve_direct_token(preset, key, effective_override, extra_headers, "explicit");
    }

    if let Some(var) = named_env {
        let val = std::env::var(&var).ok().filter(|val| !val.trim().is_empty())
            .ok_or_else(|| AiError::OAuth(format!("connection `{credential_slot}` requires environment variable `{var}`")))?;
        return resolve_direct_token(preset, val.trim(), effective_override, extra_headers, "profileEnv");
    }

    // A built-in custom slot has no saved endpoint. Only named slots can persist its key.
    let existing_cred = if custom && !is_named { None } else { store.get(credential_slot).cloned() };
    if let Some(existing) = existing_cred {
        // OpenRouter's PKCE flow returns a scoped API key. Retired OAuth
        // credentials must never be rebound to a current API or custom slot.
        if !(matches!(existing, StoredCredential::ApiKey { .. })
            || (preset.supports_device_oauth() && matches!(existing,
                StoredCredential::OAuth { resource_url: None, account_id: None, .. }))) {
            return Err(AiError::OAuth("inactive credential type for this provider".into()));
        }
        let now = now_unix_secs();
        match existing {
            StoredCredential::ApiKey { key, .. } => {
                let base_url = effective_override.unwrap_or_else(|| preset.base_url.clone());
                return Ok(ResolvedAuth {
                    bearer_token: key,
                    base_url,
                    account_id: None,
                    extra_headers,
                    source: "authStore:apiKey".into(),
                });
            }
            StoredCredential::OAuth { access_token, client_id, refresh_token, expires_at, .. } => {
                let mut token = access_token;
                if expires_at.is_some_and(|exp| exp <= now + REFRESH_MARGIN_SECS) {
                    if let (Some(client), Some(refresh)) = (client_id.as_deref(), refresh_token.as_deref()) {
                        let DeviceGrant::Authorized { access_token, refresh_token, expires_at } =
                            renew_public_device_login(preset, client, refresh)? else {
                                return Err(AiError::OAuth("authorization revoked; sign in again".into()));
                            };
                        store.set(credential_slot, StoredCredential::OAuth {
                            client_id, access_token: access_token.clone(), refresh_token, expires_at,
                            token_type: Some("Bearer".into()), account_id: None, resource_url: None,
                            updated_at: now_unix_secs(),
                        }).map_err(AiError::OAuth)?;
                        token = access_token;
                    } else if expires_at.is_some_and(|exp| exp <= now) {
                        return Err(AiError::OAuth("authorization expired; sign in again".into()));
                    }
                }
                return Ok(ResolvedAuth {
                    bearer_token: token, base_url: preset.base_url.clone(), account_id: None,
                    extra_headers, source: "authStore:oauth".into(),
                });
            }
            StoredCredential::CopilotSession {
                github_token,
                copilot_token,
                copilot_expires_at,
                api_endpoint,
                ..
            } => {
                let needs_exchange = copilot_token.is_none()
                    || copilot_expires_at.is_some_and(|exp| exp <= now + REFRESH_MARGIN_SECS);
                let (session_token, endpoint) = if needs_exchange {
                    let oauth = preset.oauth.as_ref().ok_or_else(|| {
                        AiError::OAuth("missing Copilot OAuth config".into())
                    })?;
                    let updated = exchange_github_copilot_session(preset, oauth, &github_token)?;
                    store.set(credential_slot, updated.clone()).map_err(AiError::OAuth)?;
                    if let StoredCredential::CopilotSession {
                        copilot_token: Some(tok),
                        api_endpoint: ep,
                        ..
                    } = updated
                    {
                        (tok, ep.or(api_endpoint))
                    } else {
                        return Err(AiError::OAuth(
                            "Copilot session refresh did not return a session token".into(),
                        ));
                    }
                } else {
                    (copilot_token.unwrap_or_default(), api_endpoint)
                };
                let base_url = endpoint.unwrap_or_else(|| preset.base_url.clone());
                validate_token_endpoint(&base_url)?;
                return Ok(ResolvedAuth {
                    bearer_token: session_token,
                    base_url,
                    account_id: None,
                    extra_headers,
                    source: "authStore:copilotSession".into(),
                });
            }
        }
    }

    if is_named {
        return Err(AiError::OAuth(format!(
            "connection `{credential_slot}` has no credential; save it with --credential-env or --api-key-stdin"
        )));
    }
    let env_vars = if custom {
        if legacy_custom_endpoint.as_deref().is_some_and(|base| same_endpoint(preset, base, endpoint)) {
            vec!["LUMASWAY_API_KEY"]
        } else {
            vec![]
        }
    } else {
        preset.all_env_vars()
    };
    for var in env_vars {
        if let Ok(val) = std::env::var(var)
            && !val.trim().is_empty()
        {
            return resolve_direct_token(preset, val.trim(), effective_override, extra_headers, &format!("env:{var}"));
        }
    }

    Err(AiError::MissingApiKey {
        provider: preset.id.clone(),
        env_var: if preset.env_var.is_empty() {
            "LUMASWAY_API_KEY".into()
        } else {
            preset.env_var.clone()
        },
        supports_oauth: preset.supports_oauth(),
    })
}

fn validate_token_endpoint(endpoint: &str) -> Result<(), AiError> {
    validate_endpoint_security(endpoint)?;
    if Url::parse(endpoint).is_ok_and(|url| url.scheme() == "https") {
        Ok(())
    } else {
        Err(AiError::InsecureEndpoint)
    }
}

fn resolve_direct_token(
    preset: &ProviderPreset,
    token: &str,
    base_url_override: Option<String>,
    extra_headers: BTreeMap<String, String>,
    source: &str,
) -> Result<ResolvedAuth, AiError> {
    // Allow GitHub Copilot users supplying COPILOT_GITHUB_TOKEN=ghu_.../gho_... via env/Keychain.
    if let Some(oauth) = preset.oauth.as_ref()
        && oauth.token_exchange_kind == TokenExchangeKind::GithubCopilotSession
        && (token.starts_with("ghu_") || token.starts_with("gho_") || token.starts_with("github_pat_"))
    {
        let exchanged = exchange_github_copilot_session(preset, oauth, token)?;
        if let StoredCredential::CopilotSession {
            copilot_token: Some(ct),
            api_endpoint,
            ..
        } = exchanged
        {
            let base_url = base_url_override
                .or(api_endpoint)
                .unwrap_or_else(|| preset.base_url.clone());
            validate_token_endpoint(&base_url)?;
            return Ok(ResolvedAuth {
                bearer_token: ct,
                base_url,
                account_id: None,
                extra_headers,
                source: format!("{source}:copilotExchanged"),
            });
        }
    }

    let account_id = preset.oauth.as_ref().and_then(|o| {
        let key = o.jwt_account_claim_key.as_deref()?;
        let ns = o.jwt_account_claim_namespace.as_deref().unwrap_or("");
        extract_jwt_claim(token, ns, key)
    });

    Ok(ResolvedAuth {
        bearer_token: token.to_string(),
        base_url: base_url_override.unwrap_or_else(|| preset.base_url.clone()),
        account_id,
        extra_headers,
        source: source.to_string(),
    })
}

fn parse_oauth_token_json(
    oauth: &OAuthConfig,
    json: &serde_json::Value,
    fallback_refresh: Option<&str>,
) -> Result<StoredCredential, AiError> {
    let now = now_unix_secs();
    let access_token = json
        .get("access_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .ok_or_else(|| AiError::OAuth("OAuth token response missing `access_token`".into()))?
        .to_string();
    let refresh_token = json
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .map(ToString::to_string)
        .or_else(|| fallback_refresh.map(ToString::to_string));
    let expires_at = json
        .get("expires_in")
        .and_then(|v| v.as_u64())
        .map(|secs| now + secs);
    let resource_url = json
        .get("resource_url")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .map(ToString::to_string);
    let token_type = json
        .get("token_type")
        .and_then(|v| v.as_str())
        .map(ToString::to_string);
    let account_id = oauth.jwt_account_claim_key.as_deref().and_then(|key| {
        let ns = oauth.jwt_account_claim_namespace.as_deref().unwrap_or("");
        extract_jwt_claim(&access_token, ns, key).or_else(|| {
            json.get("id_token")
                .and_then(|v| v.as_str())
                .and_then(|id_tok| extract_jwt_claim(id_tok, ns, key))
        })
    });

    Ok(StoredCredential::OAuth {
        client_id: None,
        access_token,
        refresh_token,
        expires_at,
        account_id,
        resource_url,
        token_type,
        updated_at: now,
    })
}

fn parse_oauth_json_response(
    resp: Result<ureq::Response, ureq::Error>,
) -> Result<serde_json::Value, AiError> {
    match resp {
        Ok(r) if !(200..300).contains(&r.status()) => Err(AiError::OAuth("unexpected OAuth status".into())),
        Ok(r) => r
            .into_json()
            .map_err(|_| AiError::OAuth("invalid JSON from OAuth endpoint".into())),
        Err(ureq::Error::Status(401 | 403, response)) => Err(AiError::AuthFailed(response.status())),
        Err(ureq::Error::Status(code, _)) => Err(AiError::OAuth(format!(
            "OAuth request rejected (HTTP {code})"
        ))),
        Err(ureq::Error::Transport(t)) => Err(crate::security::transport_error(t)),
    }
}

fn insert_kimi_device_headers(headers: &mut BTreeMap<String, String>, device_id: &str) {
    headers.insert("X-Msh-Device-Id".into(), device_id.to_string());
    headers
        .entry("X-Msh-Version".into())
        .or_insert_with(|| "1.0.0".into());
    headers
        .entry("X-Msh-Device-Name".into())
        .or_insert_with(|| std::env::consts::OS.to_string());
    headers
        .entry("X-Msh-Os-Version".into())
        .or_insert_with(|| std::env::consts::OS.to_string());
    headers
        .entry("X-Msh-Device-Model".into())
        .or_insert_with(|| std::env::consts::ARCH.to_string());
}

fn attach_kimi_device_headers(
    mut req: ureq::Request,
    extra_headers: &BTreeMap<String, String>,
    device_id: &str,
) -> ureq::Request {
    let mut merged = extra_headers.clone();
    insert_kimi_device_headers(&mut merged, device_id);
    for (k, v) in &merged {
        req = req.set(k, v);
    }
    req
}

/// Launch the system browser without passing any API key environment
/// variables or a shell command line to an external process.
pub fn open_in_default_browser(url: &str) -> bool {
    let Ok(destination) = Url::parse(url) else { return false };
    if destination.scheme() != "https" || destination.host().is_none()
        || !destination.username().is_empty() || destination.password().is_some()
    {
        return false;
    }

    #[cfg(target_os = "macos")]
    let mut command = std::process::Command::new("/usr/bin/open");
    #[cfg(target_os = "linux")]
    let mut command = std::process::Command::new("/usr/bin/xdg-open");
    #[cfg(target_os = "windows")]
    let mut command = {
        let mut command = std::process::Command::new("rundll32.exe");
        command.arg("url.dll,FileProtocolHandler");
        command
    };
    #[cfg(any(target_os = "macos", target_os = "linux", target_os = "windows"))]
    {
        command.env_clear();
        for key in [
            "HOME", "USER", "LANG", "TMPDIR", "DISPLAY", "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS",
            "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "SYSTEMROOT", "WINDIR", "LOCALAPPDATA",
        ] {
            if let Some(value) = std::env::var_os(key) {
                command.env(key, value);
            }
        }
        command.arg(url)
            .stdin(std::process::Stdio::null())
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status()
            .is_ok_and(|s| s.success())
    }
    #[cfg(not(any(target_os = "macos", target_os = "linux", target_os = "windows")))]
    false
}

#[cfg(test)]
mod openrouter_code_tests {
    use super::*;
    use std::io::{BufRead, BufReader};

    #[test]
    fn headless_authorization_binds_a_fresh_verifier_without_a_callback() {
        let login = start_openrouter_code_login().unwrap();
        let url = Url::parse(&login.authorization_url).unwrap();
        let params: BTreeMap<_, _> = url.query_pairs().into_owned().collect();
        let digest = Sha256::digest(login.code_verifier.as_bytes());
        let challenge = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(digest);
        assert_eq!(params["code_challenge"], challenge);
        assert_eq!(params["code_challenge_method"], "S256");
        assert_eq!(params["key_label"], "LumaSway");
        assert_eq!(params["limit"], "5");
        assert_eq!(params["expiration"], "30-days");
        assert!(!params.contains_key("callback_url"));
        assert!(!login.authorization_url.contains(&login.code_verifier));
        assert!(login.code_verifier != start_openrouter_code_login().unwrap().code_verifier);
    }

    #[test]
    fn headless_exchange_returns_only_the_generated_key_and_redacts_failures() {
        let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
        let mut oauth = openrouter_code_configuration().unwrap();
        oauth.token_url = format!("http://{}/auth/keys", listener.local_addr().unwrap());
        let verifier = generate_pkce_pair().unwrap().verifier;
        let expected_verifier = verifier.clone();
        let server = std::thread::spawn(move || {
            for (status, body) in [
                ("200 OK", r#"{"key":"synthetic-openrouter-key"}"#),
                ("400 Bad Request", r#"{"error":"sensitive echo from provider"}"#),
            ] {
                let (mut stream, _) = listener.accept().unwrap();
                stream.set_read_timeout(Some(Duration::from_secs(4))).unwrap();
                let mut input = BufReader::new(&mut stream);
                let mut line = String::new();
                input.read_line(&mut line).unwrap();
                assert_eq!(line.trim(), "POST /auth/keys HTTP/1.1");
                let mut length = None;
                loop {
                    line.clear();
                    assert_ne!(input.read_line(&mut line).unwrap(), 0);
                    if line == "\r\n" {
                        break;
                    }
                    if let Some((name, value)) = line.split_once(':')
                        && name.eq_ignore_ascii_case("content-length")
                    {
                        length = Some(value.trim().parse::<usize>().unwrap());
                    }
                }
                let mut payload = vec![0; length.unwrap()];
                input.read_exact(&mut payload).unwrap();
                let request: serde_json::Value = serde_json::from_slice(&payload).unwrap();
                assert!(request["code"] == "synthetic-one-time-code");
                assert!(request["code_verifier"] == expected_verifier);
                assert_eq!(request["code_challenge_method"], "S256");
                assert!(request.get("redirect_uri").is_none());
                write!(
                    stream, "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                ).unwrap();
            }
        });
        assert!(redeem_openrouter_code_with(&oauth, "invalid code", &verifier).is_err());
        assert!(redeem_openrouter_code_with(&oauth, "synthetic-one-time-code", "short").is_err());
        let key = redeem_openrouter_code_with(&oauth, "synthetic-one-time-code", &verifier).unwrap();
        assert!(key == "synthetic-openrouter-key");
        let error = redeem_openrouter_code_with(&oauth, "synthetic-one-time-code", &verifier)
            .unwrap_err()
            .to_string();
        assert!(!error.contains("sensitive echo from provider"));
        server.join().unwrap();
    }
}
