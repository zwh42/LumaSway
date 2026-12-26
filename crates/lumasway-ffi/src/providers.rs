//! Provider, authorization and advisor entry points. Keep build restrictions at this boundary.
use super::{LumaSwaySession, read_c_str, set_err, to_c_string};
use lumasway_ai::oauth::{redeem_openrouter_code, start_openrouter_code_login};
#[cfg(feature = "local-advisor-only")]
use lumasway_ai::propose_local_plan_streaming as propose_plan_streaming;
use lumasway_ai::{
    AiError, AiInputMode, AiPlanRequest, AuthStore, DeviceLoginSession, discover_local_runtimes,
    discover_provider_models_authorized, find_provider, inspect_api_key_mismatch_hint,
    open_in_default_browser, poll_device_login_once, provider_advisories, provider_catalog,
    provider_presets, resolve_request_url, run_loopback_browser_login, start_device_login,
    test_provider_connection,
};
use lumasway_imaging::encode_scrubbed_preview_jpeg;
use lumasway_store::StoreError;
use serde::Deserialize;
use serde_json::json;
use std::ffi::{c_char, c_void};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::PathBuf;
use std::ptr;

fn require_external_providers() -> Result<(), String> {
    if cfg!(feature = "local-advisor-only") {
        Err("This build uses the on-device photo advisor.".into())
    } else {
        Ok(())
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn lumasway_providers_json() -> *mut c_char {
    catch_unwind(|| {
        let catalog = provider_catalog();
        let mut providers = provider_presets();
        let mut advisories = provider_advisories();
        if cfg!(feature = "local-advisor-only") {
            providers.retain(|provider| provider.id == "mock");
            advisories.clear();
        }
        to_c_string(
            serde_json::to_string(&json!({
                "catalogVersion": catalog.catalog_version,
                "lastReviewed": catalog.last_reviewed,
                "mainlandIosProfiles": catalog.mainland_ios_profiles.iter()
                    .filter(|id| providers.iter().any(|p| &p.id == *id && mainland_ios_provider(p)))
                    .collect::<Vec<_>>(),
                "providers": providers,
                "advisories": advisories
            }))
            .unwrap_or_default(),
        )
    })
    .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub extern "C" fn lumasway_auth_openrouter_code_login_json() -> *mut c_char {
    catch_unwind(|| {
        if require_external_providers().is_err() {
            return ptr::null_mut();
        }
        start_openrouter_code_login()
            .ok()
            .and_then(|challenge| serde_json::to_string(&challenge).ok())
            .map_or(ptr::null_mut(), to_c_string)
    })
    .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_redeem_openrouter_code(
    code: *const c_char,
    verifier: *const c_char,
) -> *mut c_char {
    catch_unwind(|| {
        if require_external_providers().is_err() {
            return ptr::null_mut();
        }
        let Ok(code) = (unsafe { read_c_str(code, "code") }) else {
            return ptr::null_mut();
        };
        let Ok(verifier) = (unsafe { read_c_str(verifier, "verifier") }) else {
            return ptr::null_mut();
        };
        redeem_openrouter_code(&code, &verifier).map_or(ptr::null_mut(), to_c_string)
    })
    .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_status_json(err_out: *mut *mut c_char) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        if cfg!(feature = "local-advisor-only") {
            return Ok(json!({"authFile": "", "statuses": []}).to_string());
        }
        let store = AuthStore::load_default()?;
        serde_json::to_string(&json!({
            "authFile": store.path(),
            "statuses": store.all_statuses()
        }))
        .map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_auth_status_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_logout(
    profile: *const c_char,
    err_out: *mut *mut c_char,
) -> bool {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<bool, String> {
        require_external_providers()?;
        let id = unsafe { read_c_str(profile, "profile")? };
        if find_provider(&id).is_none() && !provider_advisories().iter().any(|entry| entry.id == id)
        {
            return Err("unknown provider profile".into());
        }
        let mut store = AuthStore::load_default()?;
        store.remove(&id)
    }));
    match res {
        Ok(Ok(_)) => true,
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_auth_logout") };
            false
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_browser_login_json(
    profile: *const c_char,
    timeout_secs: u64,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let id = unsafe { read_c_str(profile, "profile")? };
        let preset = find_provider(&id).ok_or_else(|| "unknown provider profile".to_owned())?;
        let mut store = AuthStore::load_default()?;
        let status = run_loopback_browser_login(
            &preset,
            std::time::Duration::from_secs(timeout_secs.max(15)),
            &mut store,
            |challenge| {
                let _ = open_in_default_browser(&challenge.authorize_url);
            },
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&status).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_auth_browser_login_json",
                )
            };
            ptr::null_mut()
        }
    }
}

fn private_grant_json(grant: &mut lumasway_ai::oauth::DeviceGrant) -> Option<String> {
    let encoded = serde_json::to_string(&grant).ok();
    if let lumasway_ai::oauth::DeviceGrant::Authorized {
        access_token,
        refresh_token,
        ..
    } = grant
    {
        zeroize::Zeroize::zeroize(access_token);
        if let Some(refresh) = refresh_token {
            zeroize::Zeroize::zeroize(refresh);
        }
    }
    encoded
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_hf_refresh_json(
    client_id: *const c_char,
    refresh_token: *const c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Option<String> {
        require_external_providers().ok()?;
        let client = unsafe { read_c_str(client_id, "client ID").ok()? };
        let token = zeroize::Zeroizing::new(unsafe { read_c_str(refresh_token, "refresh").ok()? });
        let preset = find_provider("huggingface")?;
        let mut grant =
            lumasway_ai::oauth::renew_public_device_login(&preset, &client, &token).ok()?;
        private_grant_json(&mut grant)
    }));
    result
        .ok()
        .flatten()
        .map_or_else(ptr::null_mut, to_c_string)
}

/// Native OAuth never reads or writes the desktop credential file. Private
/// values live only for the transaction and must be released with secret_free.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_hf_device_json(
    client_id: *const c_char,
    session_json: *const c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Option<String> {
        require_external_providers().ok()?;
        let preset = find_provider("huggingface")?;
        if session_json.is_null() {
            let client = unsafe { read_c_str(client_id, "client ID").ok()? };
            let login = lumasway_ai::oauth::begin_public_device_login(&preset, &client).ok()?;
            serde_json::to_string(&login).ok()
        } else {
            let raw = zeroize::Zeroizing::new(unsafe { read_c_str(session_json, "session").ok()? });
            let session = serde_json::from_str(&raw).ok()?;
            let mut grant = lumasway_ai::oauth::poll_public_device_login(&preset, &session).ok()?;
            private_grant_json(&mut grant)
        }
    }));
    result
        .ok()
        .flatten()
        .map_or_else(ptr::null_mut, to_c_string)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_start_device_login_json(
    profile: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let id = unsafe { read_c_str(profile, "profile")? };
        let preset = find_provider(&id).ok_or_else(|| "unknown provider profile".to_owned())?;
        let mut store = AuthStore::load_default()?;
        let session = start_device_login(&preset, &mut store).map_err(|e| e.to_string())?;
        serde_json::to_string(&session).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_auth_start_device_login_json",
                )
            };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_poll_device_login_json(
    profile: *const c_char,
    session_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let id = unsafe { read_c_str(profile, "profile")? };
        let raw = unsafe { read_c_str(session_json, "session_json")? };
        let preset = find_provider(&id).ok_or_else(|| "unknown provider profile".to_owned())?;
        let session: DeviceLoginSession =
            serde_json::from_str(&raw).map_err(|_| "invalid device session JSON")?;
        let mut store = AuthStore::load_default()?;
        let outcome =
            poll_device_login_once(&preset, &session, &mut store).map_err(|e| e.to_string())?;
        serde_json::to_string(&outcome).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_auth_poll_device_login_json",
                )
            };
            ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FfiProviderTestRequest {
    profile: String,
    model: Option<String>,
    base_url: Option<String>,
    api_key: Option<String>,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_test_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_provider_test_with_credential_json(
            request_json,
            err_out,
            LumaSwayCredential::default(),
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_test_with_credential_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
    credential: LumaSwayCredential,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req: FfiProviderTestRequest =
            serde_json::from_str(&raw).map_err(|_| "invalid provider test JSON")?;
        let key = unsafe { credential.borrow()? };
        if !credential.permitted() {
            return Err("authorization expired".into());
        }
        let result = test_provider_connection(
            &req.profile,
            req.model.as_deref(),
            req.base_url.as_deref(),
            key.or(req.api_key.as_deref()),
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&result).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_provider_test_json") };
            ptr::null_mut()
        }
    }
}

/// The caller owns the bytes until this synchronous call returns. Unlike the
/// legacy JSON ABI, neither a JSON parser nor the edit request owns the secret.
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct LumaSwayCredential {
    bytes: *const u8,
    len: usize,
    grant: u64,
    allowed: Option<extern "C" fn(u64) -> bool>,
}

impl LumaSwayCredential {
    fn permitted(&self) -> bool {
        self.allowed.is_none_or(|check| check(self.grant))
    }

    unsafe fn borrow(&self) -> Result<Option<&str>, String> {
        if self.bytes.is_null() && self.len == 0 {
            return Ok(None);
        }
        if self.bytes.is_null() || !(1..=8192).contains(&self.len) {
            return Err("invalid credential".into());
        }
        let data = unsafe { std::slice::from_raw_parts(self.bytes, self.len) };
        let text = std::str::from_utf8(data).map_err(|_| "invalid credential")?;
        if !text.bytes().all(|b| b.is_ascii_graphic()) {
            return Err("invalid credential".into());
        }
        Ok(Some(text))
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_openrouter_limits_json(
    credential: LumaSwayCredential,
) -> *mut c_char {
    catch_unwind(|| {
        require_external_providers().ok()?;
        let key = unsafe { credential.borrow() }.ok()??;
        if !credential.permitted() {
            return None;
        }
        let result = lumasway_ai::transport::openrouter_limits_authorized(Some(key), &|| {
            credential.permitted()
        })
        .ok()?;
        serde_json::to_string(&result).ok().map(to_c_string)
    })
    .ok()
    .flatten()
    .unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_models_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_provider_models_with_credential_json(
            request_json,
            err_out,
            LumaSwayCredential::default(),
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_models_with_credential_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
    credential: LumaSwayCredential,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req: FfiProviderTestRequest =
            serde_json::from_str(&raw).map_err(|_| "invalid model discovery JSON")?;
        let key = unsafe { credential.borrow()? };
        if !credential.permitted() {
            return Err("authorization expired".into());
        }
        let models = discover_provider_models_authorized(
            &req.profile,
            req.base_url.as_deref(),
            key.or(req.api_key.as_deref()),
            &|| credential.permitted(),
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&json!({ "models": models })).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_provider_models_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_local_json(err_out: *mut *mut c_char) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let runtimes = discover_local_runtimes();
        serde_json::to_string(&json!({ "runtimes": runtimes })).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_provider_local_json") };
            ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FfiResolveUrlRequest {
    profile: String,
    base_url: Option<String>,
    api_key_draft: Option<String>,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_preview_config_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_provider_preview_config_with_credential_json(
            request_json,
            err_out,
            LumaSwayCredential::default(),
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_preview_config_with_credential_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
    credential: LumaSwayCredential,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        require_external_providers()?;
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req: FfiResolveUrlRequest =
            serde_json::from_str(&raw).map_err(|_| "invalid preview config JSON")?;
        let preset =
            find_provider(&req.profile).ok_or_else(|| "unknown provider profile".to_owned())?;
        let effective_base = req
            .base_url
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(&preset.base_url);
        let resolved = if effective_base.is_empty() {
            String::new()
        } else {
            if !preset.offline || preset.category == lumasway_ai::ProviderCategory::Local {
                lumasway_ai::validate_provider_endpoint(&preset, effective_base)
                    .map_err(|e| e.to_string())?;
            }
            resolve_request_url(effective_base, preset.protocol)
        };
        let key_hint = unsafe { credential.borrow()? }
            .or(req.api_key_draft.as_deref())
            .and_then(|k| inspect_api_key_mismatch_hint(&preset.id, k));
        serde_json::to_string(&json!({
            "resolvedEndpoint": resolved,
            "keyHint": key_hint
        }))
        .map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_provider_preview_config_json",
                )
            };
            ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct FfiAiRequest {
    profile: String,
    model: Option<String>,
    base_url: Option<String>,
    api_key: Option<String>,
    #[serde(default)]
    send_preview: bool,
    reference_after: Option<PathBuf>,
    reference_before: Option<PathBuf>,
    prompt: String,
    request_id: String,
    expected_asset_id: Option<String>,
    expected_revision: Option<u64>,
    mobile_extended_wait: Option<bool>,
    #[serde(default)]
    mobile_mainland: bool,
}

fn mainland_ios_provider(p: &lumasway_ai::ProviderPreset) -> bool {
    use lumasway_ai::{AuthMethod, PolicyStatus, ProviderCategory};
    provider_catalog().mainland_ios_profiles.contains(&p.id)
        && p.region == "cn"
        && p.category == ProviderCategory::OpenPlatformApi
        && p.auth_method == AuthMethod::ApiKey
        && p.policy_status == PolicyStatus::Official
        && p.oauth.is_none()
        && !p.default_model.is_empty()
        && p.base_url.starts_with("https://")
}

impl FfiAiRequest {
    fn valid_mainland_request(&self) -> bool {
        self.api_key.is_none()
            && provider_catalog().providers.iter().any(|p| {
                p.id == self.profile
                    && mainland_ios_provider(p)
                    && self.model.as_deref() == Some(p.default_model.as_str())
                    && self.base_url.as_deref() == Some(p.base_url.as_str())
                    && (!self.send_preview || p.supports_vision)
                    && (self.send_preview
                        || (self.reference_after.is_none() && self.reference_before.is_none()))
                    && (self.reference_before.is_none() || self.reference_after.is_some())
            })
    }
}

#[test]
fn mainland_ios_requires_exact_catalog_destination_and_input() {
    for p in provider_presets()
        .iter()
        .filter(|p| mainland_ios_provider(p))
    {
        let mut req: FfiAiRequest = serde_json::from_value(json!({
            "mobileMainland": true, "profile": p.id, "model": p.default_model,
            "baseUrl": p.base_url, "prompt": "lift shadows", "requestId": "test"
        }))
        .unwrap();
        assert!(req.mobile_mainland && req.valid_mainland_request());
        req.api_key = Some(String::new());
        assert!(!req.valid_mainland_request());
        req.api_key = None;
        req.send_preview = true;
        assert_eq!(req.valid_mainland_request(), p.supports_vision);
        req.send_preview = false;
        req.reference_after = Some("ref.jpg".into());
        assert!(!req.valid_mainland_request());
        req.reference_after = None;
        req.model = Some("alias".into());
        assert!(!req.valid_mainland_request());
        req.model = Some(p.default_model.clone());
        req.base_url = Some(format!("{}/proxy", p.base_url));
        assert!(!req.valid_mainland_request());
    }
    assert_eq!(
        provider_presets()
            .iter()
            .filter(|p| mainland_ios_provider(p))
            .count(),
        5
    );
}

#[repr(C)]
pub struct LumaSwayAiFailure {
    pub exit_code: i32,
    pub http_status: u16,
}

pub type LumaSwayAiTokenCallback =
    unsafe extern "C" fn(context: *mut c_void, utf8_bytes: *const u8, len: usize);

/// Local preflight before showing a send dialog or looking up credentials.
/// # Safety
/// Both arguments must be NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_photo_edit_allowed(
    prompt: *const c_char,
    model: *const c_char,
) -> bool {
    catch_unwind(|| {
        let Ok(prompt) = (unsafe { read_c_str(prompt, "prompt") }) else {
            return false;
        };
        let Ok(model) = (unsafe { read_c_str(model, "model") }) else {
            return false;
        };
        lumasway_ai::check_photo_edit(&prompt, &model).is_ok()
    })
    .unwrap_or(false)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_session_ai_plan_with_status_json(session, request_json, ptr::null_mut(), err_out)
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_with_status_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    failure_out: *mut LumaSwayAiFailure,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_session_ai_plan_streaming_json(
            session,
            request_json,
            ptr::null_mut(),
            None,
            failure_out,
            err_out,
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_streaming_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    token_context: *mut c_void,
    on_token: Option<LumaSwayAiTokenCallback>,
    failure_out: *mut LumaSwayAiFailure,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_session_ai_plan_streaming_with_credential_json(
            session,
            request_json,
            token_context,
            on_token,
            failure_out,
            err_out,
            LumaSwayCredential::default(),
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_streaming_with_credential_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    token_context: *mut c_void,
    on_token: Option<LumaSwayAiTokenCallback>,
    failure_out: *mut LumaSwayAiFailure,
    err_out: *mut *mut c_char,
    credential: LumaSwayCredential,
) -> *mut c_char {
    let mut failure = LumaSwayAiFailure {
        exit_code: 1,
        http_status: 0,
    };
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req_in: FfiAiRequest =
            serde_json::from_str(&raw).map_err(|_| "invalid AI request JSON")?;
        if req_in.mobile_mainland
            && (!req_in.valid_mainland_request()
                || unsafe { credential.borrow()? }.is_none_or(str::is_empty)
                || !credential.permitted())
        {
            failure.exit_code = 3;
            return Err("Invalid mainland iOS provider or input.".into());
        }
        if let Err(error) = lumasway_ai::check_photo_edit(
            &req_in.prompt,
            req_in.model.as_deref().unwrap_or_default(),
        ) {
            failure.exit_code = error.error_code().exit_code();
            return Err("PHOTO_EDITS_ONLY".into());
        }
        if cfg!(feature = "local-advisor-only") && (req_in.profile != "mock" || req_in.send_preview)
        {
            failure.exit_code = 3;
            return Err("This build uses the on-device photo advisor.".into());
        }
        let info = s.store().inspect().map_err(|e| e.to_string())?;
        if req_in
            .expected_asset_id
            .as_ref()
            .is_some_and(|expected| expected != &info.asset_id)
        {
            failure.exit_code = 6;
            return Err("the current photo has changed".into());
        }
        if let Some(expected) = req_in.expected_revision
            && expected != info.current_revision
        {
            failure.exit_code = 6;
            return Err(StoreError::RevisionConflict {
                plan: expected,
                current: info.current_revision,
            }
            .to_string());
        }

        let assets = s
            .store()
            .render_assets(&info.recipe)
            .map_err(|e| e.to_string())?;
        if !req_in.send_preview
            && (req_in.reference_after.is_some() || req_in.reference_before.is_some())
        {
            failure.exit_code = 8;
            return Err("Reference photos require explicit preview consent".into());
        }
        let reference = lumasway_ai::ReferenceLook::load(
            req_in.reference_after.as_deref(),
            req_in.reference_before.as_deref(),
            info.classification,
            req_in.prompt.chars().any(|c| ('一'..='鿿').contains(&c)),
        )?;
        let (stats, grading_scope, photo_analysis) =
            lumasway_ai::review::evidence(s.scrub(), &info.recipe, &assets)?;
        let (mode, allow_media_to, preview_jpeg) = if req_in.send_preview {
            let (bytes, _, _) =
                encode_scrubbed_preview_jpeg(s.working(), &info.recipe, Some(&assets), 1024)
                    .map_err(|e| e.to_string())?;
            (
                AiInputMode::Preview,
                Some(req_in.profile.clone()),
                Some(bytes),
            )
        } else {
            (AiInputMode::Summary, None, None)
        };

        let req = AiPlanRequest {
            profile: req_in.profile,
            model_override: req_in.model,
            base_url_override: req_in.base_url,
            api_key: req_in.api_key,
            input_mode: mode,
            allow_media_to,
            prompt: req_in.prompt,
            asset_id: info.asset_id,
            base_revision: info.current_revision,
            request_id: req_in.request_id,
            classification: info.classification,
            current_recipe: info.recipe,
            stats,
            grading_scope,
            photo_analysis,
            luts: info.luts,
            masks: info.masks,
            preview_jpeg,
            reference,
        };
        let mut token_cb = |chunk: &str| {
            if let Some(cb) = on_token
                && !chunk.is_empty()
            {
                let bytes = chunk.as_bytes();
                unsafe { cb(token_context, bytes.as_ptr(), bytes.len()) };
            }
        };
        let stream_arg: Option<&mut dyn FnMut(&str)> = if on_token.is_some() {
            Some(&mut token_cb)
        } else {
            None
        };
        #[cfg(not(feature = "local-advisor-only"))]
        let response = {
            let key = unsafe { credential.borrow()? };
            use lumasway_ai::transport::ResponsePolicy;
            let policy = req_in
                .mobile_extended_wait
                .map(|extended_wait| ResponsePolicy::Mobile { extended_wait })
                .unwrap_or(ResponsePolicy::Default);
            lumasway_ai::propose_plan_with_policy(
                &req,
                key.or(req.api_key.as_deref()),
                stream_arg,
                || credential.permitted(),
                policy,
            )
        };
        #[cfg(feature = "local-advisor-only")]
        let response = {
            // Offline requests use neither transport timeouts nor external credentials.
            let _ = (credential, req_in.mobile_extended_wait);
            propose_plan_streaming(&req, stream_arg)
        };
        let resp = response.map_err(|error| {
            failure.exit_code = error.error_code().exit_code();
            failure.http_status = match &error {
                AiError::AuthFailed(status) | AiError::Transient { status, .. } => *status,
                _ => 0,
            };
            if matches!(error, AiError::PhotoEditsOnly) {
                "PHOTO_EDITS_ONLY".into()
            } else if !failure_out.is_null() && matches!(error, AiError::Timeout) {
                "PROVIDER_TIMEOUT".into()
            } else if failure_out.is_null() {
                error.to_string()
            } else {
                "Could not prepare an edit proposal.".into()
            }
        })?;
        serde_json::to_string(&resp).map_err(|e| e.to_string())
    }));

    if !failure_out.is_null() {
        if matches!(&res, Ok(Ok(_))) {
            failure.exit_code = 0;
        }
        unsafe { *failure_out = failure };
    }
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_ai_plan_json") };
            ptr::null_mut()
        }
    }
}
