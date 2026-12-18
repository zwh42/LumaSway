//! Keep credentials on the authentication side of the provider boundary.
use crate::{AiError, AuthMethod, ProviderPreset, ResolvedAuth, catalog};
use url::Url;

// These values are deliberately serializable for the credential store and FFI.
// Accidental formatting (including nested Debug derives) must not disclose them.
macro_rules! private_debug {
    ($($ty:ty),+) => {$(
        impl std::fmt::Debug for $ty {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                f.write_str(concat!(stringify!($ty), " [redacted]"))
            }
        }
    )+};
}

private_debug!(
    crate::StoredCredential,
    crate::AuthStore,
    crate::BrowserLoginChallenge,
    crate::DeviceLoginSession,
    crate::PkcePair,
    crate::AiPlanRequest,
    ResolvedAuth
);

pub(crate) fn require_supported(preset: &ProviderPreset) -> Result<(), AiError> {
    if !preset.is_supported() {
        return Err(AiError::UnknownProvider(preset.id.clone()));
    }
    Ok(())
}

pub(crate) fn reserved_slot(name: &str) -> bool {
    crate::provider_catalog()
        .advisories
        .iter()
        .any(|entry| entry.id.eq_ignore_ascii_case(name.trim()))
}

// A custom URL cannot opt back into a catalog route retired for policy reasons.
// Compare path segments, since e.g. the same host can serve a general API.
pub(crate) fn restricted_route(url: &Url) -> bool {
    let host = url.host_str().unwrap_or_default().trim_end_matches('.');
    let path = normalized_path(url.path());
    catalog::restricted_base_urls().iter().any(|base| matches_route(host, &path, base))
}

// Subscription-only paths cannot be used as generic automation endpoints.
// MiniMax uses the same path for both products and distinguishes them by key.
pub(crate) fn subscription_route(url: &Url) -> bool {
    let host = url.host_str().unwrap_or_default().trim_end_matches('.');
    let path = normalized_path(url.path());
    crate::provider_catalog().providers.iter()
        .filter(|p| p.interactive_plan() && p.vendor != "minimax")
        .any(|p| matches_route(host, &path, &p.base_url))
}

fn matches_route(host: &str, path: &str, base: &str) -> bool {
    let Ok(base) = Url::parse(base) else {
        return false;
    };
    if base.host_str() != Some(host) {
        return false;
    }
    // Also catch an explicit endpoint or a version other than /v1.
    let base_path = normalized_path(base.path());
    let prefix = base_path
        .rsplit_once('/')
        .and_then(|(parent, version)| {
            let digits = version.strip_prefix('v')?;
            (!digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit())).then_some(parent)
        })
        .unwrap_or(&base_path);
    prefix == "/"
        || path == prefix
        || path
            .strip_prefix(prefix)
            .is_some_and(|rest| rest.starts_with('/'))
}

pub(crate) fn image_route(url: &Url) -> bool {
    let path = normalized_path(url.path());
    ["/images/generations", "/images/edits", "/images/variations", "/txt2img", "/img2img", "/text-to-image"]
        .iter().any(|route| path.ends_with(route) || path.contains(&format!("{route}/")))
}

fn normalized_path(path: &str) -> String {
    let decoded = url::form_urlencoded::parse(format!("p={}", path.replace('&', "%26")).as_bytes())
        .next()
        .map(|(_, value)| value.into_owned())
        .unwrap_or_default();
    let mut components = Vec::new();
    for segment in decoded.split(['/', '\\']) {
        match segment {
            "" | "." => {}
            ".." => {
                components.pop();
            }
            _ => components.push(segment),
        }
    }
    format!("/{}", components.join("/").to_ascii_lowercase())
}

/// Check both the selected account type and recognizable plan prefixes.
pub(crate) fn wrong_plan_key(id: &str, key: &str) -> bool {
    // A recognized plan key is never silently charged to a regular API account.
    key.starts_with("sk-sp-")
        || key.starts_with("sk-cp-") != matches!(id, "minimax-plan" | "minimax-plan-global")
        || key.starts_with("sk-kimi-") != matches!(id, "kimi-plan" | "kimi-plan-global")
        || key.starts_with("sk-tp-") != (id == "tencent-plan")
}

/// Revalidate at the transport boundary, including one-time credentials.
pub(crate) fn validate_exchange(
    preset: &ProviderPreset,
    auth: &ResolvedAuth,
    public_values: &[&str],
) -> Result<(), AiError> {
    crate::validate_provider_endpoint(preset, &auth.base_url)?;
    if auth.extra_headers != preset.extra_headers || auth.account_id.is_some() {
        return Err(AiError::OAuth("unexpected authentication headers".into()));
    }
    let token = auth.bearer_token.as_str();
    if preset.interactive_plan() && (token.is_empty() || auth.source != "explicit") {
        return Err(AiError::InteractivePlanRequired);
    }
    if token.is_empty() {
        return Ok(());
    }
    if preset.auth_method == AuthMethod::None
        || !token.bytes().all(|b| b.is_ascii_graphic())
        || wrong_plan_key(&preset.id, token)
    {
        return Err(AiError::OAuth(
            "invalid credential for this connection".into(),
        ));
    }
    if auth.base_url.contains(token) || public_values.iter().any(|s| s.contains(token)) {
        return Err(AiError::OAuth(
            "keep credentials in the designated key field".into(),
        ));
    }
    Ok(())
}

pub(crate) fn reject_echo(token: &str, value: &str) -> Result<(), AiError> {
    if !token.is_empty() && value.contains(token) {
        return Err(echo_error());
    }
    Ok(())
}

fn echo_error() -> AiError {
    AiError::InvalidModelOutput("blocked a response containing a credential".into())
}

// Reasoning and content can arrive in different SSE chunks. Hold only a trailing
// prefix of the credential. Never print a partial match from a failed stream.
pub(crate) struct StreamGuard<'a, 'b> {
    token: &'a str,
    callback: Option<&'b mut dyn FnMut(&str)>,
    pending: String,
    blocked: bool,
}

impl<'a, 'b> StreamGuard<'a, 'b> {
    pub(crate) fn new(token: &'a str, callback: Option<&'b mut dyn FnMut(&str)>) -> Self {
        Self {
            token,
            callback,
            pending: String::new(),
            blocked: false,
        }
    }

    pub(crate) fn push(&mut self, chunk: &str) {
        let Some(cb) = self.callback.as_deref_mut() else {
            return;
        };
        if self.blocked {
            return;
        }
        if self.token.is_empty() {
            cb(chunk);
            return;
        }
        self.pending.push_str(chunk);
        if self.pending.contains(self.token) {
            self.blocked = true;
            return;
        }
        let bytes = self.pending.as_bytes();
        let limit = bytes.len().min(self.token.len() - 1);
        let keep = (1..=limit)
            .rev()
            .find(|n| bytes.ends_with(&self.token.as_bytes()[..*n]))
            .unwrap_or(0);
        // Tokens are ASCII. Matching a prefix always leaves a UTF-8 boundary.
        let emit = self.pending.len() - keep;
        if emit != 0 {
            cb(&self.pending[..emit]);
            self.pending.drain(..emit);
        }
    }

    pub(crate) fn finish(self, content: &str) -> Result<(), AiError> {
        if self.blocked {
            return Err(echo_error());
        }
        reject_echo(self.token, content)?;
        if let Some(cb) = self.callback
            && !self.pending.is_empty()
        {
            cb(&self.pending);
        }
        Ok(())
    }
}

/// Transport Display may include an endpoint, a proxy or an untrusted response.
pub(crate) fn transport_error(error: ureq::Transport) -> AiError {
    // Inspect the typed cause only. Never propagate URLs, proxy details or response text.
    let mut cause = std::error::Error::source(&error);
    while let Some(source) = cause {
        if source.downcast_ref::<std::io::Error>()
            .is_some_and(|e| e.kind() == std::io::ErrorKind::TimedOut)
        {
            return AiError::Timeout;
        }
        cause = source.source();
    }
    AiError::Transport(format!("{:?}", error.kind()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        AuthStore, ConnectionProfile, PromptPayload, StoredCredential, discover_provider_models,
        find_provider, parse_callback_input, resolve_runtime_auth_for_slot,
        test_provider_connection, transport,
    };
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::TcpListener;
    use std::time::Duration;

    const SECRET: &str = "synthetic-sentinel-for-loopback";

    #[test]
    fn provider_timeout_is_not_a_generic_connection_error() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/v1", listener.local_addr().unwrap());
        // The listening socket accepts the handshake, but never sends headers.
        let result = ureq::get(&url).timeout(Duration::from_millis(100)).call();
        let Err(ureq::Error::Transport(error)) = result else { panic!("expected timeout") };
        assert!(matches!(transport_error(error), AiError::Timeout));
        drop(listener);
        let refused = ureq::get(&url).timeout(Duration::from_secs(1)).call();
        let Err(ureq::Error::Transport(error)) = refused else { panic!("expected refusal") };
        assert!(matches!(transport_error(error), AiError::Transport(_)));
    }

    fn profile(name: &str, url: &str) -> ConnectionProfile {
        ConnectionProfile {
            name: name.into(),
            provider_id: "custom".into(),
            model: None,
            base_url: Some(url.into()),
            credential_env: None,
            supports_vision_override: None,
            updated_at: 0,
        }
    }

    fn one_shot(status: &str, mime: &str, body: String) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let endpoint = format!("http://{}/v1", listener.local_addr().unwrap());
        let response = format!(
            "HTTP/1.1 {status}\r\nContent-Type: {mime}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        );
        std::thread::spawn(move || {
            let (mut socket, _) = listener.accept().unwrap();
            socket
                .set_read_timeout(Some(Duration::from_secs(4)))
                .unwrap();
            let mut reader = BufReader::new(&socket);
            let mut size = 0;
            loop {
                let mut line = String::new();
                if reader.read_line(&mut line).unwrap() == 0 || line == "\r\n" {
                    break;
                }
                if let Some(len) = line.to_lowercase().strip_prefix("content-length:") {
                    size = len.trim().parse().unwrap();
                }
            }
            reader.read_exact(&mut vec![0; size]).unwrap();
            socket.write_all(response.as_bytes()).unwrap();
        });
        endpoint
    }

    fn auth(endpoint: &str) -> ResolvedAuth {
        ResolvedAuth {
            base_url: endpoint.into(),
            bearer_token: SECRET.into(),
            account_id: None,
            extra_headers: Default::default(),
            source: "explicit".into(),
        }
    }

    #[test]
    fn diagnostics_redact_secrets_and_invalid_store_values() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("auth.json");
        let mut store = AuthStore::load_from(&path).unwrap();
        let key = StoredCredential::ApiKey {
            key: SECRET.into(),
            updated_at: 0,
        };
        store.set("openai", key.clone()).unwrap();
        let session = auth("https://example.com");
        let callback =
            parse_callback_input(&format!("http://localhost/?error={SECRET}")).unwrap_err();
        assert!(!format!("{store:?}{key:?}{session:?}{callback}").contains(SECRET));
        std::fs::write(&path, format!(r#"{{"version":"{SECRET}"}}"#)).unwrap();
        assert!(!AuthStore::load_from(path).unwrap_err().contains(SECRET));
    }

    #[test]
    fn retired_routes_and_invalid_credentials_fail_before_transport() {
        let custom = find_provider("custom").unwrap();
        for base in catalog::restricted_base_urls() {
            assert!(crate::validate_provider_endpoint(&custom, base).is_err());
            assert!(
                crate::validate_provider_endpoint(&custom, &format!("{base}/chat/completions"))
                    .is_err()
            );
        }
        for endpoint in [
            "http://remote.example.com/v1",
            "https://host.test/?api_key=x",
            "https://a:b@host.test/v1",
            "https://chatgpt.com./backend-api/%63odex/responses#",
            "https://api.githubcopilot.com/chat/completions",
            "https://api.z.ai/api/coding//paas/v4/chat/completions",
            "https://api.kimi.com/coding",
        ] {
            assert!(crate::validate_provider_endpoint(&custom, endpoint).is_err());
        }
        for p in crate::provider_presets()
            .iter()
            .filter(|p| !p.base_url.is_empty() && !p.offline)
        {
            crate::validate_provider_endpoint(p, &p.base_url).unwrap();
        }
        let mut runtime = auth("https://example.test/v1");
        assert!(validate_exchange(&custom, &runtime, &[SECRET]).is_err());
        runtime.bearer_token = "dummy\r\nheader: bad".into();
        assert!(validate_exchange(&custom, &runtime, &[]).is_err());
        runtime.bearer_token = "sk-sp-test".into();
        assert!(validate_exchange(&custom, &runtime, &[]).is_err());
    }

    #[test]
    fn custom_slots_reject_stale_and_unbound_credentials() {
        let dir = tempfile::tempdir().unwrap();
        let mut store = AuthStore::load_from(dir.path().join("auth.json")).unwrap();
        let custom = find_provider("custom").unwrap();
        let base = "https://example.test/v1";
        assert!(
            store
                .save_profile(profile(" ChatGPT-Codex ", base), None)
                .is_err()
        );
        store
            .set(
                "unbound",
                StoredCredential::ApiKey {
                    key: SECRET.into(),
                    updated_at: 0,
                },
            )
            .unwrap();
        assert!(store.save_profile(profile("unbound", base), None).is_err());
        store
            .save_profile(profile("studio", base), Some(SECRET.into()))
            .unwrap();
        let valid =
            resolve_runtime_auth_for_slot(&custom, "studio", None, None, &mut store).unwrap();
        assert_eq!(valid.base_url, base);
        assert!(
            resolve_runtime_auth_for_slot(
                &custom,
                "studio",
                None,
                Some("https://elsewhere.test/v1"),
                &mut store
            )
            .is_err()
        );
        assert!(
            resolve_runtime_auth_for_slot(
                &find_provider("custom-anthropic").unwrap(),
                "studio",
                None,
                Some(base),
                &mut store
            )
            .is_err()
        );
        store
            .set(
                "studio",
                StoredCredential::CopilotSession {
                    github_token: SECRET.into(),
                    copilot_token: Some(SECRET.into()),
                    copilot_expires_at: None,
                    api_endpoint: Some(base.into()),
                    updated_at: 0,
                },
            )
            .unwrap();
        assert!(resolve_runtime_auth_for_slot(&custom, "studio", None, None, &mut store).is_err());
    }

    #[test]
    fn stream_preserves_unicode_and_withholds_partial_credentials() {
        let mut emitted = String::new();
        let mut callback = |part: &str| emitted.push_str(part);
        let mut guard = StreamGuard::new(SECRET, Some(&mut callback));
        guard.push("光影synthe");
        guard.push("sis，颜色sy");
        guard.finish("无回显").unwrap();
        assert_eq!(emitted, "光影synthesis，颜色sy");
        for boundary in 1..SECRET.len() {
            let mut emitted = String::new();
            let mut callback = |part: &str| emitted.push_str(part);
            let mut guard = StreamGuard::new(SECRET, Some(&mut callback));
            guard.push("prefix ");
            guard.push(&SECRET[..boundary]);
            guard.push(&SECRET[boundary..]);
            guard.push("tail");
            assert!(guard.finish("ignored").is_err());
            assert_eq!(emitted, "prefix ");
        }
    }

    #[test]
    fn probes_and_model_discovery_never_report_redirects_or_echoes() {
        for id in ["custom", "custom-anthropic"] {
            for status in ["200 OK", "307 Temporary Redirect", "500 Error"] {
                let body = format!(r#"{{"data":[{{"id":"{SECRET}"}}]}}"#);
                let url = one_shot(status, "application/json", body.clone());
                let err = test_provider_connection(id, None, Some(&url), Some(SECRET)).unwrap_err();
                assert!(!err.to_string().contains(SECRET));
                let url = one_shot(status, "application/json", body);
                let err = discover_provider_models(id, Some(&url), Some(SECRET)).unwrap_err();
                assert!(!err.to_string().contains(SECRET));
            }
        }
    }

    #[test]
    fn streamed_and_nonstreamed_results_block_provider_echo() {
        let preset = find_provider("custom").unwrap();
        let prompt = PromptPayload {
            system_prompt: "Return JSON.",
            user_text: "Adjust contrast",
            preview_jpeg: None,
            before_jpeg: None,
            reference_jpeg: None,
        };
        let text = format!(r#"{{"choices":[{{"message":{{"content":"{SECRET}"}}}}]}}"#);
        let url = one_shot("200 OK", "application/json", text);
        let err = transport::execute_completion(&preset, &auth(&url), "test", &prompt).unwrap_err();
        assert!(!err.to_string().contains(SECRET));
        let body = concat!(
            "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"synthetic-sentinel-\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"for-loopback\"}}]}\n\n"
        );
        let url = one_shot("200 OK", "text/event-stream", body.into());
        let mut streamed = String::new();
        let err = transport::execute_completion_streaming(
            &preset,
            &auth(&url),
            "test",
            &prompt,
            Some(&mut |chunk| streamed.push_str(chunk)),
        )
        .unwrap_err();
        assert!(!err.to_string().contains(SECRET));
        assert!(streamed.is_empty());
    }
}

/// Also catch a credential from a *different* provider before building a
/// remote prompt. This best-effort check complements exact-token rejection.
pub(crate) fn looks_like_credential(input: &str) -> bool {
    if input.contains("bce-v3/") { return true; }
    let mut previous = "";
    for word in input.split(|c: char| !c.is_ascii_alphanumeric() && !matches!(c, '-' | '_')) {
        if word.is_empty() {
            continue;
        }
        if word.len() >= 8 && ["bearer", "api_key", "x-api-key"].iter()
            .any(|marker| previous.eq_ignore_ascii_case(marker)) {
            return true;
        }
        if ["sk-", "hf_", "gsk_", "AIza", "xai-", "ghp_", "github_pat_", "st-"].iter()
            .any(|prefix| word.starts_with(prefix) && word.len() >= prefix.len() + 12) {
            return true;
        }
        previous = word;
    }
    false
}

#[test]
fn detects_other_providers_keys_in_remote_prompts() {
    assert!(looks_like_credential("提亮照片，sk-or-v1-synthetic-example"));
    assert!(looks_like_credential("Authorization: Bearer example-only"));
    assert!(!looks_like_credential("mask-feather highlights, lift the sky"));
}
