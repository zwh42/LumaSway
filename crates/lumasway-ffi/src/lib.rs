//! Panic-safe C ABI bridge (`lumasway-ffi`, L3) for macOS/iOS SwiftUI, Windows, and Android.
//!
//! Boundary Discipline: `unsafe` is strictly isolated to pointer conversion inside `extern "C"`
//! functions, and every FFI call is wrapped in `std::panic::catch_unwind` so Rust panics never
//! unwind across language boundaries.
//!
//! # Safety contract for all `extern "C"` functions in this crate
//! Every non-null `const char *` must point to a valid NUL-terminated UTF-8 string.
//! Every non-null `LumaSwaySession *` must have been created by `lumasway_session_create` or
//! `lumasway_session_open` and not yet freed. Returned strings and buffers must be released via
//! `lumasway_string_free` and `lumasway_buffer_free`.

#![allow(clippy::missing_safety_doc)]

use lumasway_ai::{
    AiError, AiInputMode, AiPlanRequest, AuthStore, DeviceLoginSession, discover_local_runtimes,
    discover_provider_models_authorized, find_provider, inspect_api_key_mismatch_hint,
    open_in_default_browser, poll_device_login_once, provider_advisories,
    provider_catalog, provider_presets, resolve_request_url, run_loopback_browser_login,
    start_device_login, test_provider_connection,
};
use lumasway_ai::oauth::{redeem_openrouter_code, start_openrouter_code_login};
#[cfg(feature = "local-advisor-only")]
use lumasway_ai::propose_local_plan_streaming as propose_plan_streaming;

use lumasway_color::{TargetColorSpace, display_srgb_to_linear_rec2020};
use lumasway_contract::{
    EditPlan, EditRecipe, InputClassification, apply_plan_with_strength, control_catalog,
    schema_document,
};
use lumasway_imaging::{
    BatchCopyRequest, DecodedImage, ExportFormat, ExportOptions, GroupingOptions, ImageStats,
    IngestCatalog, IngestPhotoItem, IngestProgress, RenderOptions, RenderedImage, ScanOptions, analyze_image,
    analyze_items_visual_batch, analyze_preview_rgba8, analyze_srgb_render, decode_file,
    diff_photo_analyses, encode_scrubbed_preview_jpeg, execute_batch_copy_with_progress, export_image,
    refresh_catalog_review, regroup_catalog, render_cpu,
    render_grading_scope, render_photo_analysis, scan_and_group_directory_with_progress,
};
use lumasway_store::{ProjectStore, StoreError};
use serde::Deserialize;
use serde_json::json;
use std::ffi::{CStr, CString, c_void};
use std::os::raw::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::ptr;
use std::sync::Arc;

fn require_external_providers() -> Result<(), String> {
    if cfg!(feature = "local-advisor-only") {
        Err("This build uses the on-device photo advisor.".into())
    } else {
        Ok(())
    }
}

const THIRD_PARTY_NOTICES_EMBEDDED: &str = include_str!("../../../THIRD_PARTY_NOTICES");
use lumasway_imaging::photo_analysis::{build_working_copy, SCRUB_PREVIEW_MAX_EDGE, WORK_PREVIEW_MAX_EDGE};

#[repr(C)]
pub struct LumaSwayRgbaBuffer {
    pub width: u32,
    pub height: u32,
    pub data: *mut u8,
    pub len: usize,
}

#[repr(C)]
pub struct LumaSwayLinearFrame {
    pub width: u32,
    pub height: u32,
    pub rgba: *const f32,
    pub len: usize,
    pub source_kind: u32,
}

pub type LumaSwayRenderLinearFrame =
    unsafe extern "C" fn(context: *mut c_void, rgba: *mut f32, len: usize) -> bool;

/// Live in-memory editing session holding the open `.photoproj` store, full-res decoded buffer,
/// a cached working-resolution Linear Rec.2020 buffer for fast interactive slider scrubbing,
/// and cached image statistics.
pub struct LumaSwaySession {
    store: ProjectStore,
    images: Arc<SessionImages>,
}

struct SessionImages {
    full_decoded: DecodedImage,
    work_decoded: DecodedImage,
    scrub_decoded: DecodedImage,
    cached_stats: ImageStats,
}

impl LumaSwaySession {
    fn from_store(store: ProjectStore) -> Result<Self, String> {
        let orig = store
            .resolve_original_path()
            .map_err(|e| e.to_string())?;
        let full_decoded = store.decode_source(&orig).map_err(|e| e.to_string())?;
        Ok(Self::from_decoded(store, full_decoded))
    }

    fn from_decoded(store: ProjectStore, full_decoded: DecodedImage) -> Self {
        let work_decoded = build_working_copy(&full_decoded, WORK_PREVIEW_MAX_EDGE);
        let scrub_decoded = build_working_copy(&work_decoded, SCRUB_PREVIEW_MAX_EDGE);
        let cached_stats = analyze_image(&scrub_decoded);
        Self {
            store,
            images: Arc::new(SessionImages {
                full_decoded,
                work_decoded,
                scrub_decoded,
                cached_stats,
            }),
        }
    }
}

unsafe fn read_platform_frame(frame: *const LumaSwayLinearFrame) -> Result<DecodedImage, String> {
    let frame = unsafe { frame.as_ref().ok_or("null platform frame")? };
    let expected = (frame.width as usize)
        .checked_mul(frame.height as usize)
        .and_then(|n| n.checked_mul(4));
    if frame.rgba.is_null() || frame.len == 0 || expected != Some(frame.len) {
        return Err("invalid platform frame dimensions".into());
    }
    let source = PlatformFrameSource::from_kind(frame.source_kind)?;
    // The platform owns this tightly packed frame for the duration of the call.
    let rgba = unsafe { std::slice::from_raw_parts(frame.rgba, frame.len) };
    let pixels = rgba.as_chunks::<4>().0.iter().map(|px| {
        [px[0], px[1], px[2]].map(|value| if value.is_finite() { value } else { 0.0 })
    }).collect();
    Ok(source.into_image(frame.width, frame.height, pixels))
}

struct PlatformFrameSource(InputClassification, &'static str, bool);

impl PlatformFrameSource {
    fn from_kind(kind: u32) -> Result<Self, String> {
        match kind {
            0 => Ok(Self(InputClassification::Raster, "apple-imageio", false)),
            1 => Ok(Self(InputClassification::LinearRaw, "apple-raw", true)),
            2 => Ok(Self(InputClassification::EmbeddedPreview, "apple-embedded-preview", false)),
            _ => Err("unknown platform frame source kind".into()),
        }
    }

    fn into_image(self, width: u32, height: u32, pixels: Vec<[f32; 3]>) -> DecodedImage {
        let Self(classification, decoder, scene_referred) = self;
        DecodedImage {
            width,
            height,
            pixels,
            classification,
            decoder: decoder.into(),
            scene_referred,
            source_icc_bytes: None,
        }
    }
}

fn render_platform_frame(
    width: u32,
    height: u32,
    source_kind: u32,
    context: *mut c_void,
    render: LumaSwayRenderLinearFrame,
) -> Result<DecodedImage, String> {
    let source = PlatformFrameSource::from_kind(source_kind)?;
    let pixel_count = (width as usize)
        .checked_mul(height as usize)
        .filter(|count| *count != 0)
        .ok_or("invalid platform frame dimensions")?;
    let rgba_len = pixel_count
        .checked_mul(4)
        .ok_or("invalid platform frame dimensions")?;
    let storage_len = rgba_len.div_ceil(3);
    let layout = std::alloc::Layout::array::<[f32; 3]>(storage_len)
        .map_err(|_| "invalid platform frame dimensions")?;
    // The allocator can supply zeroed pages without a Rust pass over the full bitmap.
    let buffer = unsafe { std::alloc::alloc_zeroed(layout) }.cast::<[f32; 3]>();
    if buffer.is_null() {
        return Err("could not allocate platform frame".into());
    }
    // Zero is a valid f32 representation. The Vec owns the matching global allocation.
    let mut pixels = unsafe { Vec::from_raw_parts(buffer, storage_len, storage_len) };
    let storage = pixels.as_mut_ptr().cast::<f32>();
    if !unsafe { render(context, storage, rgba_len) } {
        return Err("platform frame rendering did not complete".into());
    }
    for index in 0..pixel_count {
        // The RGBA and RGB layouts share this allocation and f32 alignment. Read each
        // complete RGB value before writing it toward the front of the buffer.
        let rgb = unsafe { storage.add(index * 4).cast::<[f32; 3]>().read() };
        let rgb = rgb.map(|value| if value.is_finite() { value } else { 0.0 });
        unsafe { storage.add(index * 3).cast::<[f32; 3]>().write(rgb) };
    }
    pixels.truncate(pixel_count);
    pixels.shrink_to_fit();
    Ok(source.into_image(width, height, pixels))
}

fn make_project(
    input: &Path,
    project: &Path,
    portable: bool,
    decoded: DecodedImage,
) -> Result<LumaSwaySession, String> {
    let store = ProjectStore::create(
        project, input, portable, decoded.classification, decoded.decoder.clone(),
        decoded.width, decoded.height,
    ).map_err(|e| e.to_string())?;
    Ok(LumaSwaySession::from_decoded(store, decoded))
}

fn session_result(
    result: std::thread::Result<Result<LumaSwaySession, String>>,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    match result {
        Ok(Ok(session)) => Box::into_raw(Box::new(session)),
        Ok(Err(err)) => {
            unsafe { set_err(err_out, err) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic while opening platform-decoded photo") };
            ptr::null_mut()
        }
    }
}

fn to_c_string(s: String) -> *mut c_char {
    let clean = if s.contains('\0') { s.replace('\0', " ") } else { s };
    CString::new(clean)
        .map(CString::into_raw)
        .unwrap_or(ptr::null_mut())
}

unsafe fn set_err(err_out: *mut *mut c_char, msg: impl Into<String>) {
    if !err_out.is_null() {
        unsafe {
            *err_out = to_c_string(msg.into());
        }
    }
}

unsafe fn read_c_str(ptr: *const c_char, name: &str) -> Result<String, String> {
    if ptr.is_null() {
        return Err(format!("null pointer for `{name}`"));
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| s.to_string())
        .map_err(|_| format!("invalid UTF-8 for `{name}`"))
}

unsafe fn read_optional_c_str(ptr: *const c_char) -> Result<Option<String>, String> {
    if ptr.is_null() {
        return Ok(None);
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| Some(s.to_string()))
        .map_err(|_| "invalid UTF-8 string".into())
}

fn rendered_to_rgba_buffer(rendered: &RenderedImage) -> LumaSwayRgbaBuffer {
    let mut bytes = Vec::with_capacity(rendered.pixels.len() * 4);
    for px in &rendered.pixels {
        bytes.push((px[0].clamp(0.0, 1.0) * 255.0).round() as u8);
        bytes.push((px[1].clamp(0.0, 1.0) * 255.0).round() as u8);
        bytes.push((px[2].clamp(0.0, 1.0) * 255.0).round() as u8);
        bytes.push(255u8);
    }
    let mut boxed = bytes.into_boxed_slice();
    let len = boxed.len();
    let data = boxed.as_mut_ptr();
    std::mem::forget(boxed);
    LumaSwayRgbaBuffer {
        width: rendered.width,
        height: rendered.height,
        data,
        len,
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn lumasway_schema_json() -> *mut c_char {
    catch_unwind(|| to_c_string(serde_json::to_string(&schema_document()).unwrap_or_default()))
        .unwrap_or(ptr::null_mut())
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
        redeem_openrouter_code(&code, &verifier)
            .map_or(ptr::null_mut(), to_c_string)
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
        if find_provider(&id).is_none() && !provider_advisories().iter().any(|entry| entry.id == id) {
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
            unsafe { set_err(err_out, "internal panic in lumasway_auth_browser_login_json") };
            ptr::null_mut()
        }
    }
}

fn private_grant_json(grant: &mut lumasway_ai::oauth::DeviceGrant) -> Option<String> {
    let encoded = serde_json::to_string(&grant).ok();
    if let lumasway_ai::oauth::DeviceGrant::Authorized { access_token, refresh_token, .. } = grant {
        zeroize::Zeroize::zeroize(access_token);
        if let Some(refresh) = refresh_token { zeroize::Zeroize::zeroize(refresh); }
    }
    encoded
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_auth_hf_refresh_json(
    client_id: *const c_char, refresh_token: *const c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Option<String> {
        require_external_providers().ok()?;
        let client = unsafe { read_c_str(client_id, "client ID").ok()? };
        let token = zeroize::Zeroizing::new(unsafe { read_c_str(refresh_token, "refresh").ok()? });
        let preset = find_provider("huggingface")?;
        let mut grant = lumasway_ai::oauth::renew_public_device_login(&preset, &client, &token).ok()?;
        private_grant_json(&mut grant)
    }));
    result.ok().flatten().map_or_else(ptr::null_mut, to_c_string)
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
    result.ok().flatten().map_or_else(ptr::null_mut, to_c_string)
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
    unsafe { lumasway_provider_test_with_credential_json(request_json, err_out, LumaSwayCredential::default()) }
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
        if !credential.permitted() { return Err("authorization expired".into()); }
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
pub unsafe extern "C" fn lumasway_openrouter_limits_json(credential: LumaSwayCredential) -> *mut c_char {
    catch_unwind(|| {
        require_external_providers().ok()?;
        let key = unsafe { credential.borrow() }.ok()??;
        if !credential.permitted() { return None; }
        let result = lumasway_ai::transport::openrouter_limits_authorized(Some(key), &|| credential.permitted()).ok()?;
        serde_json::to_string(&result).ok().map(to_c_string)
    }).ok().flatten().unwrap_or(ptr::null_mut())
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_provider_models_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { lumasway_provider_models_with_credential_json(request_json, err_out, LumaSwayCredential::default()) }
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
        if !credential.permitted() { return Err("authorization expired".into()); }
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
    unsafe { lumasway_provider_preview_config_with_credential_json(request_json, err_out, LumaSwayCredential::default()) }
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
        let preset = find_provider(&req.profile)
            .ok_or_else(|| "unknown provider profile".to_owned())?;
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
                lumasway_ai::validate_provider_endpoint(&preset, effective_base).map_err(|e| e.to_string())?;
            }
            resolve_request_url(effective_base, preset.protocol)
        };
        let key_hint = unsafe { credential.borrow()? }.or(req.api_key_draft.as_deref())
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

#[unsafe(no_mangle)]
pub extern "C" fn lumasway_licenses_json() -> *mut c_char {
    catch_unwind(|| {
        to_c_string(
            serde_json::to_string(&json!({
                "projectLicense": "Apache-2.0",
                "notices": THIRD_PARTY_NOTICES_EMBEDDED
            }))
            .unwrap_or_default(),
        )
    })
    .unwrap_or(ptr::null_mut())
}

/// Generate a rich synthetic landscape + golden sunset + color-swatch demo PNG for instant trial.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_create_demo_photo(
    out_path: *const c_char,
    err_out: *mut *mut c_char,
) -> bool {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<(), String> {
        let out = unsafe { read_c_str(out_path, "out_path")? };
        let w = 1200u32;
        let h = 800u32;
        let mut pixels = Vec::with_capacity((w * h) as usize);

        for y in 0..h {
            let v = y as f32 / (h - 1) as f32;
            for x in 0..w {
                let u = x as f32 / (w - 1) as f32;

                // Mountain ridge silhouette around v = 0.56..0.68
                let ridge_far = 0.54
                    - 0.09 * ((u * 5.2 + 0.4).sin().abs())
                    - 0.04 * ((u * 13.0).cos());
                let ridge_near = 0.65
                    - 0.06 * ((u * 3.8 + 1.7).sin())
                    - 0.025 * ((u * 19.0 + 0.8).sin());

                let srgb = if v < ridge_far {
                    // Sunset sky gradient + sun glow
                    let sun_dx = u - 0.68;
                    let sun_dy = (v - 0.30) * (h as f32 / w as f32);
                    let dist = (sun_dx * sun_dx + sun_dy * sun_dy).sqrt();
                    let glow = (-dist * 6.0).exp();
                    let sky_t = (v / ridge_far.max(0.01)).clamp(0.0, 1.0);
                    let r = (0.14 + 0.58 * sky_t.powf(1.4) + 0.45 * glow).clamp(0.0, 0.98);
                    let g = (0.24 + 0.36 * sky_t.powf(1.2) + 0.34 * glow).clamp(0.0, 0.96);
                    let b = (0.48 + 0.14 * (1.0 - sky_t) + 0.12 * glow).clamp(0.0, 0.92);
                    [r, g, b]
                } else if v < ridge_near {
                    // Atmospheric distant mountain range
                    let depth = ((v - ridge_far) / (ridge_near - ridge_far).max(0.01)).clamp(0.0, 1.0);
                    let mist = 1.0 - depth * 0.45;
                    [
                        (0.16 * mist + 0.08).clamp(0.0, 1.0),
                        (0.18 * mist + 0.10).clamp(0.0, 1.0),
                        (0.28 * mist + 0.14).clamp(0.0, 1.0),
                    ]
                } else {
                    // Reflective lake foreground with subtle warm sky ripple + foliage bank
                    let lake_t = ((v - ridge_near) / (1.0 - ridge_near).max(0.01)).clamp(0.0, 1.0);
                    let ripple = ((u * 55.0 + v * 120.0).sin() * 0.025) * (1.0 - lake_t * 0.5);
                    let sun_reflect = (-(u - 0.68).abs() * 7.0).exp() * (0.28 + 0.12 * ripple.abs());
                    [
                        (0.11 + 0.14 * (1.0 - lake_t) + sun_reflect * 0.9 + ripple).clamp(0.02, 0.95),
                        (0.14 + 0.12 * (1.0 - lake_t) + sun_reflect * 0.65 + ripple).clamp(0.02, 0.95),
                        (0.20 + 0.14 * (1.0 - lake_t) + sun_reflect * 0.25).clamp(0.02, 0.95),
                    ]
                };

                // Keep a neutral 6-patch mini grayscale/color reference strip at bottom-left margin?
                // Keep the scene clean and natural for photography feel!
                let _ = display_srgb_to_linear_rec2020(srgb);
                pixels.push(srgb);
            }
        }

        let rendered = RenderedImage {
            width: w,
            height: h,
            target_color_space: TargetColorSpace::Srgb,
            pixels,
        };
        export_image(
            &rendered,
            Path::new(&out),
            ExportOptions {
                format: ExportFormat::Png,
                jpeg_quality: 95,
            },
        )
        .map_err(|e| e.to_string())?;
        Ok(())
    }));

    match res {
        Ok(Ok(())) => true,
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_create_demo_photo") };
            false
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_create(
    input_path: *const c_char,
    project_dir: *const c_char,
    portable: bool,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<LumaSwaySession, String> {
        let input = unsafe { read_c_str(input_path, "input_path")? };
        let proj = unsafe { read_c_str(project_dir, "project_dir")? };
        let decoded = decode_file(Path::new(&input), None).map_err(|e| e.to_string())?;
        make_project(Path::new(&input), Path::new(&proj), portable, decoded)
    }));

    match res {
        Ok(Ok(session)) => Box::into_raw(Box::new(session)),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_create") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_create_with_linear_frame(
    input_path: *const c_char,
    project_dir: *const c_char,
    portable: bool,
    frame: *const LumaSwayLinearFrame,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let res = catch_unwind(AssertUnwindSafe(|| {
        let input = unsafe { read_c_str(input_path, "input_path")? };
        let project = unsafe { read_c_str(project_dir, "project_dir")? };
        let decoded = unsafe { read_platform_frame(frame)? };
        make_project(Path::new(&input), Path::new(&project), portable, decoded)
    }));
    session_result(res, err_out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_open_with_linear_frame(
    project_dir: *const c_char,
    frame: *const LumaSwayLinearFrame,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let res = catch_unwind(AssertUnwindSafe(|| {
        let project = unsafe { read_c_str(project_dir, "project_dir")? };
        let store = ProjectStore::open(Path::new(&project)).map_err(|e| e.to_string())?;
        let decoded = unsafe { read_platform_frame(frame)? };
        reopen_platform_frame(store, decoded)
    }));
    session_result(res, err_out)
}

fn reopen_platform_frame(store: ProjectStore, decoded: DecodedImage) -> Result<LumaSwaySession, String> {
    let info = store.inspect().map_err(|e| e.to_string())?;
    if (decoded.width, decoded.height, decoded.classification, &decoded.decoder)
        != (info.width, info.height, info.classification, &info.decoder)
    {
        return Err("platform frame differs from the project's original decoder or dimensions".into());
    }
    Ok(LumaSwaySession::from_decoded(store, decoded))
}

/// Register an immutable JPEG or Apple-probed ARW already hashed by the camera receiver.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_project_create_camera_receipt(
    project_dir: *const c_char, input_path: *const c_char, digest: *const [u8; 32],
    width: u32, height: u32, err_out: *mut *mut c_char,
) -> bool {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let project = unsafe { read_c_str(project_dir, "project_dir")? };
        let input = unsafe { read_c_str(input_path, "input_path")? };
        let digest = unsafe { digest.as_ref().ok_or("missing original SHA-256")? };
        let input = Path::new(&input);
        let extension = input.extension().and_then(|ext| ext.to_str()).unwrap_or_default();
        let (class, decoder, dimensions) = match extension.to_ascii_lowercase().as_str() {
            "arw" if width > 0 && height > 0 => (InputClassification::LinearRaw, "apple-raw", (width, height)),
            "jpg" | "jpeg" => {
                let size = lumasway_imaging::camera_jpeg_dimensions(input).map_err(|error| error.to_string())?;
                (InputClassification::Raster, "lumasway-raster", size)
            }
            _ => return Err("unsupported camera receipt or missing RAW dimensions".into()),
        };
        ProjectStore::create_received(Path::new(&project), input, *digest, class, decoder, dimensions)
            .map_err(|error| error.to_string())
    }));
    match result {
        Ok(Ok(_)) => true,
        Ok(Err(error)) => {
            unsafe { set_err(err_out, error) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic while importing camera original") };
            false
        }
    }
}

/// A synchronous platform renderer supplies linear Rec.2020 RGBA floats in Rust-owned storage.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_with_linear_renderer(
    project_dir: *const c_char,
    input_to_import: *const c_char,
    width: u32,
    height: u32,
    source_kind: u32,
    context: *mut c_void,
    render: Option<LumaSwayRenderLinearFrame>,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let project = unsafe { read_c_str(project_dir, "project_dir")? };
        let project = Path::new(&project);
        let render = render.ok_or("missing platform frame renderer")?;
        if input_to_import.is_null() {
            let store = ProjectStore::open(project).map_err(|e| e.to_string())?;
            let decoded = render_platform_frame(width, height, source_kind, context, render)?;
            reopen_platform_frame(store, decoded)
        } else {
            let input = unsafe { read_c_str(input_to_import, "input_to_import")? };
            let decoded = render_platform_frame(width, height, source_kind, context, render)?;
            make_project(Path::new(&input), project, true, decoded)
        }
    }));
    session_result(result, err_out)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_open(
    project_dir: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<LumaSwaySession, String> {
        let proj = unsafe { read_c_str(project_dir, "project_dir")? };
        let store = ProjectStore::open(Path::new(&proj)).map_err(|e| e.to_string())?;
        LumaSwaySession::from_store(store)
    }));

    match res {
        Ok(Ok(session)) => Box::into_raw(Box::new(session)),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_open") };
            ptr::null_mut()
        }
    }
}

/// Opens a separately writable project with shared, immutable decoded images.
///
/// The caller must own the validated staging directory and supply the verified
/// original digest for the cached images. A cache miss returns null without an error.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_open_verified_copy(
    cached: *const LumaSwaySession,
    original_sha256: *const c_char,
    project_dir: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut LumaSwaySession {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<Option<LumaSwaySession>, String> {
        let cached = unsafe { cached.as_ref().ok_or("null cached session")? };
        let original_sha256 = unsafe { read_c_str(original_sha256, "original_sha256")? };
        let project_dir = unsafe { read_c_str(project_dir, "project_dir")? };
        let store = ProjectStore::open(Path::new(&project_dir)).map_err(|e| e.to_string())?;
        let info = store.inspect().map_err(|e| e.to_string())?;
        let image = &cached.images.full_decoded;
        if !info.portable
            || info.read_only
            || !info.original_available
            || info.original_sha256 != original_sha256
            || (info.width, info.height, info.classification, &info.decoder)
                != (image.width, image.height, image.classification, &image.decoder)
        {
            return Ok(None);
        }
        Ok(Some(LumaSwaySession {
            store,
            images: Arc::clone(&cached.images),
        }))
    }));
    match result {
        Ok(Ok(None)) => ptr::null_mut(),
        Ok(Ok(Some(session))) => Box::into_raw(Box::new(session)),
        Ok(Err(error)) => {
            unsafe { set_err(err_out, error) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic while opening a verified project copy") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_publish_staged_project(
    session: *mut LumaSwaySession,
    destination: *const c_char,
    err_out: *mut *mut c_char,
) -> bool {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let session = unsafe { session.as_mut().ok_or("null session")? };
        let destination = unsafe { read_c_str(destination, "destination")? };
        session
            .store
            .publish_staged_project(Path::new(&destination))
            .map_err(|error| error.to_string())
    }));
    match result {
        Ok(Ok(())) => true,
        Ok(Err(error)) => {
            unsafe { set_err(err_out, error) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic while publishing staged project") };
            false
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_free(session: *mut LumaSwaySession) {
    if !session.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
            drop(Box::from_raw(session));
        }));
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_inspect_json(
    session: *const LumaSwaySession,
    include_stats: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { inspect_session_json(session, include_stats, false, err_out) }
}

/// Inspects editor state and reads only the current and immediately preceding revisions.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_inspect_recent_json(
    session: *const LumaSwaySession,
    include_stats: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { inspect_session_json(session, include_stats, true, err_out) }
}

unsafe fn inspect_session_json(
    session: *const LumaSwaySession,
    include_stats: bool,
    recent_only: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let info = s.store.inspect().map_err(|e| e.to_string())?;
        let history = if recent_only {
            s.store.history_page(info.current_revision, 2)
        } else {
            s.store.list_history()
        }
        .map_err(|e| e.to_string())?;
        let stats = if include_stats {
            Some(&s.images.cached_stats)
        } else {
            None
        };
        let control_values: std::collections::BTreeMap<_, _> = control_catalog()
            .into_iter()
            .filter_map(|control| info.recipe.get(&control.id).map(|value| (control.id, value)))
            .collect();
        serde_json::to_string(&json!({
            "project": info,
            "stats": stats,
            "controlValues": control_values,
            "history": history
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
            unsafe { set_err(err_out, "internal panic in lumasway_session_inspect_json") };
            ptr::null_mut()
        }
    }
}

/// Returns an ascending page of committed history, up to 128 revisions.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_history_page_json(
    session: *const LumaSwaySession,
    newest: u64,
    limit: u32,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let session = unsafe { session.as_ref().ok_or("null session")? };
        let page = session
            .store
            .history_page(newest, limit.min(128))
            .map_err(|error| error.to_string())?;
        serde_json::to_string(&page).map_err(|error| error.to_string())
    }));
    match result {
        Ok(Ok(page)) => to_c_string(page),
        Ok(Err(error)) => {
            unsafe { set_err(err_out, error) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic while reading edit history") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_render_rgba(
    session: *const LumaSwaySession,
    recipe_json_or_null: *const c_char,
    max_edge: u32,
    out_buf: *mut LumaSwayRgbaBuffer,
    err_out: *mut *mut c_char,
) -> bool {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<LumaSwayRgbaBuffer, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        if out_buf.is_null() {
            return Err("null out_buf".into());
        }
        let recipe: EditRecipe = match unsafe { read_optional_c_str(recipe_json_or_null)? } {
            Some(raw) if !raw.trim().is_empty() => {
                serde_json::from_str(&raw).map_err(|e| format!("invalid recipe JSON: {e}"))?
            }
            _ => s.store.inspect().map_err(|e| e.to_string())?.recipe,
        };
        let assets = s.store.render_assets(&recipe).map_err(|e| e.to_string())?;
        let source = if max_edge > 0 && max_edge <= SCRUB_PREVIEW_MAX_EDGE {
            &s.images.scrub_decoded
        } else if max_edge > 0 && max_edge <= WORK_PREVIEW_MAX_EDGE {
            &s.images.work_decoded
        } else {
            &s.images.full_decoded
        };
        // Avoid redundant Lanczos resize when source already fits max_edge!
        let effective_max_edge = if max_edge > 0 && source.width.max(source.height) > max_edge {
            Some(max_edge)
        } else {
            None
        };
        let rendered = render_cpu(
            source,
            &recipe,
            Some(&assets),
            RenderOptions {
                target_color_space: TargetColorSpace::Srgb,
                max_edge: effective_max_edge,
            },
        )
        .map_err(|e| e.to_string())?;
        Ok(rendered_to_rgba_buffer(&rendered))
    }));

    match res {
        Ok(Ok(buf)) => {
            unsafe { *out_buf = buf };
            true
        }
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_render_rgba") };
            false
        }
    }
}

/// Grayscale coverage of one composite mask in uncropped source coordinates. The preview
/// uses the scrub pyramid to keep inspector work bounded even for high-resolution RAWs.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_local_mask_rgba(
    session: *const LumaSwaySession,
    recipe_json: *const c_char,
    slot: u32,
    out_buf: *mut LumaSwayRgbaBuffer,
    err_out: *mut *mut c_char,
) -> bool {
    let result = catch_unwind(AssertUnwindSafe(|| -> Result<(), String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let out = unsafe { out_buf.as_mut().ok_or("null out_buf")? };
        let raw = unsafe { read_c_str(recipe_json, "recipe_json")? };
        let recipe: EditRecipe = serde_json::from_str(&raw)
            .map_err(|e| format!("invalid recipe JSON: {e}"))?;
        let rendered = lumasway_imaging::render_local_mask(
            &s.images.scrub_decoded,
            &recipe,
            slot as usize,
            384,
        )
        .map_err(|e| e.to_string())?;
        *out = rendered_to_rgba_buffer(&rendered);
        Ok(())
    }));
    let message = match result {
        Ok(Ok(())) => return true,
        Ok(Err(message)) => message,
        Err(_) => "internal panic in lumasway_session_local_mask_rgba".to_owned(),
    };
    unsafe { set_err(err_out, message) };
    false
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_render_original_rgba(
    session: *const LumaSwaySession,
    max_edge: u32,
    out_buf: *mut LumaSwayRgbaBuffer,
    err_out: *mut *mut c_char,
) -> bool {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<LumaSwayRgbaBuffer, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        if out_buf.is_null() {
            return Err("null out_buf".into());
        }
        let source = if max_edge > 0 && max_edge <= SCRUB_PREVIEW_MAX_EDGE {
            &s.images.scrub_decoded
        } else if max_edge > 0 && max_edge <= WORK_PREVIEW_MAX_EDGE {
            &s.images.work_decoded
        } else {
            &s.images.full_decoded
        };
        let effective_max_edge = if max_edge > 0 && source.width.max(source.height) > max_edge {
            Some(max_edge)
        } else {
            None
        };
        let rendered = render_cpu(
            source,
            &EditRecipe::default(),
            None,
            RenderOptions {
                target_color_space: TargetColorSpace::Srgb,
                max_edge: effective_max_edge,
            },
        )
        .map_err(|e| e.to_string())?;
        Ok(rendered_to_rgba_buffer(&rendered))
    }));

    match res {
        Ok(Ok(buf)) => {
            unsafe { *out_buf = buf };
            true
        }
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            false
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_render_original_rgba") };
            false
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_preview_stats_json(
    session: *const LumaSwaySession,
    frame: *const LumaSwayRgbaBuffer,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let frame = unsafe { frame.as_ref().ok_or("null preview frame")? };
        let expected = (frame.width as usize)
            .checked_mul(frame.height as usize)
            .and_then(|pixels| pixels.checked_mul(4));
        if frame.data.is_null() || frame.len == 0 || expected != Some(frame.len) {
            return Err("invalid preview frame".into());
        }
        // The caller owns the live RGBA allocation returned by the renderer.
        let rgba = unsafe { std::slice::from_raw_parts(frame.data, frame.len) };
        let stats = analyze_preview_rgba8(frame.width, frame.height, s.images.full_decoded.classification, rgba);
        serde_json::to_string(&stats).map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(value)) => to_c_string(value),
        Ok(Err(err)) => {
            unsafe { set_err(err_out, err) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_preview_stats_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_analyze_json(
    session: *const LumaSwaySession,
    recipe_json_or_null: *const c_char,
    include_scopes: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let recipe: EditRecipe = match unsafe { read_optional_c_str(recipe_json_or_null)? } {
            Some(raw) if !raw.trim().is_empty() => {
                serde_json::from_str(&raw).map_err(|e| format!("invalid recipe JSON: {e}"))?
            }
            _ => s.store.inspect().map_err(|e| e.to_string())?.recipe,
        };
        let assets = s.store.render_assets(&recipe).map_err(|e| e.to_string())?;
        let (analysis, scopes) =
            render_photo_analysis(&s.images.scrub_decoded, &recipe, Some(&assets), include_scopes)
                .map_err(|e| e.to_string())?;
        serde_json::to_string(&json!({
            "analysis": analysis,
            "scopes": scopes,
        }))
        .map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(value)) => to_c_string(value),
        Ok(Err(err)) => {
            unsafe { set_err(err_out, err) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_analyze_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_compare_reference_json(
    session: *const LumaSwaySession,
    recipe_json_or_null: *const c_char,
    reference_path: *const c_char,
    include_scopes: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let ref_path = unsafe { read_c_str(reference_path, "reference_path")? };
        let recipe: EditRecipe = match unsafe { read_optional_c_str(recipe_json_or_null)? } {
            Some(raw) if !raw.trim().is_empty() => {
                serde_json::from_str(&raw).map_err(|e| format!("invalid recipe JSON: {e}"))?
            }
            _ => s.store.inspect().map_err(|e| e.to_string())?.recipe,
        };
        let assets = s.store.render_assets(&recipe).map_err(|e| e.to_string())?;
        let (current, current_scopes) =
            render_photo_analysis(&s.images.scrub_decoded, &recipe, Some(&assets), include_scopes)
                .map_err(|e| e.to_string())?;

        let ref_decoded = decode_file(Path::new(&ref_path), None).map_err(|e| e.to_string())?;
        let (reference, reference_scopes) = render_photo_analysis(
            &ref_decoded,
            &EditRecipe::default(),
            None,
            include_scopes,
        )
        .map_err(|e| e.to_string())?;
        let diff = diff_photo_analyses(&current, &reference);

        serde_json::to_string(&json!({
            "current": current,
            "reference": reference,
            "currentScopes": current_scopes,
            "referenceScopes": reference_scopes,
            "diff": diff,
        }))
        .map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(value)) => to_c_string(value),
        Ok(Err(err)) => {
            unsafe { set_err(err_out, err) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_session_compare_reference_json",
                )
            };
            ptr::null_mut()
        }
    }
}

/// Read a local file and serialize its result entirely inside the ABI panic barrier.
unsafe fn file_json<T: serde::Serialize>(
    path: *const c_char,
    err_out: *mut *mut c_char,
    read: impl FnOnce(&Path) -> Result<T, String>,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let path = read_c_str(path, "path")?;
            read(Path::new(&path))
        })
    }
}

unsafe fn result_json<T: serde::Serialize>(
    err_out: *mut *mut c_char,
    read: impl FnOnce() -> Result<T, String>,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let value = read()?;
        serde_json::to_string(&value).map_err(|e| e.to_string())
    }));
    match result {
        Ok(Ok(value)) => to_c_string(value),
        Ok(Err(message)) => {
            unsafe { set_err(err_out, message) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal error while reading local file") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_learn_look_json(
    session: *const LumaSwaySession,
    before: *const c_char,
    after: *const c_char,
    zh: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(before, err_out, |before| {
            let session = session.as_ref().ok_or("null session")?;
            let info = session.store.inspect().map_err(|e| e.to_string())?;
            let after = read_c_str(after, "after")?;
            lumasway_imaging::learn_look::learn_look(before, Path::new(&after), info.classification, zh)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_match_look_json(
    session: *const LumaSwaySession,
    reference: *const c_char,
    mode: *const c_char,
    strength: f64,
    protect_skin: bool,
    zh: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(reference, err_out, |reference| {
            let session = session.as_ref().ok_or("null session")?;
            let mode = read_c_str(mode, "mode")?;
            let info = session.store.inspect().map_err(|e| e.to_string())?;
            let assets = session.store.render_assets(&info.recipe).map_err(|e| e.to_string())?;
            lumasway_imaging::match_look::match_look(
                &session.images.full_decoded,
                &info.recipe,
                Some(&assets),
                reference,
                &mode,
                strength,
                protect_skin,
                zh,
            )
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_parse_tutorial_json(
    session: *const LumaSwaySession,
    text: *const c_char,
    zh: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let session = session.as_ref().ok_or("null session")?;
            let info = session.store.inspect().map_err(|e| e.to_string())?;
            let text = read_c_str(text, "tutorial")?;
            lumasway_ai::tutorial::parse_tutorial(&text, info.classification, zh)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_preset_operations_json(
    recipe: *const c_char,
    operations: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let recipe: EditRecipe = serde_json::from_str(&read_c_str(recipe, "recipe")?)
                .map_err(|e| e.to_string())?;
            let edits: Vec<lumasway_contract::EditOperation> =
                serde_json::from_str(&read_c_str(operations, "operations")?)
                    .map_err(|e| e.to_string())?;
            Ok(recipe.preset_operations(&edits))
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_photo_metadata_json(
    path: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(path, err_out, |path| {
            lumasway_imaging::read_photo_metadata(path).map_err(|e| e.to_string())
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_import_preset_json(
    session: *const LumaSwaySession,
    path: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(path, err_out, |path| {
            let session = session.as_ref().ok_or("null session")?;
            let info = session.store.inspect().map_err(|e| e.to_string())?;
            lumasway_contract::import_preset::load_library_preset(path, info.classification)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_import_mask_json(
    session: *const LumaSwaySession,
    path: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(path, err_out, |path| {
            let session = session.as_ref().ok_or("null session")?;
            session.store.import_mask(path).map_err(|e| e.to_string())
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_import_lut(
    session: *mut LumaSwaySession,
    cube_path: *const c_char,
    name_or_null: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let path = unsafe { read_c_str(cube_path, "cube_path")? };
        let name = unsafe { read_optional_c_str(name_or_null)? };
        let rec = s
            .store
            .import_lut(Path::new(&path), name)
            .map_err(|e| e.to_string())?;
        serde_json::to_string(&rec).map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_import_lut") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_prepare_edit_history(
    session: *const LumaSwaySession,
) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        unsafe { session.as_ref() }.is_some_and(|session| session.store.prepare_edit_history().is_ok())
    }))
    .unwrap_or(false)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_apply_plan_json(
    session: *mut LumaSwaySession,
    plan_json: *const c_char,
    strength: f64,
    dry_run: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let raw = unsafe { read_c_str(plan_json, "plan_json")? };
        let plan: EditPlan =
            serde_json::from_str(&raw).map_err(|e| format!("invalid EditPlan JSON: {e}"))?;
        let applied = s
            .store
            .apply_plan(&plan, strength, dry_run)
            .map_err(|e| e.to_string())?;
        serde_json::to_string(&applied).map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_apply_plan_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_preview_plan_recipe_json(
    session: *const LumaSwaySession,
    plan_json: *const c_char,
    strength: f64,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let raw = unsafe { read_c_str(plan_json, "plan_json")? };
        let plan: EditPlan =
            serde_json::from_str(&raw).map_err(|e| format!("invalid EditPlan JSON: {e}"))?;
        let info = s.store.inspect().map_err(|e| e.to_string())?;
        if plan.asset_id != info.asset_id {
            return Err(StoreError::AssetMismatch { plan: plan.asset_id, project: info.asset_id }.to_string());
        }
        if plan.base_revision != info.current_revision {
            return Err(StoreError::RevisionConflict { plan: plan.base_revision, current: info.current_revision }.to_string());
        }
        let known_assets = info.known_assets();
        let (recipe, changes) = apply_plan_with_strength(
            &info.recipe,
            &plan,
            info.classification,
            &known_assets,
            strength,
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&json!({"recipe": recipe, "changes": changes}))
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
                    "internal panic in lumasway_session_preview_plan_recipe_json",
                )
            };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_undo(
    session: *mut LumaSwaySession,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let info = s.store.undo().map_err(|e| e.to_string())?;
        serde_json::to_string(&info).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_undo") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_redo(
    session: *mut LumaSwaySession,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let info = s.store.redo().map_err(|e| e.to_string())?;
        serde_json::to_string(&info).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_redo") };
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
        self.api_key.is_none() && provider_catalog().providers.iter().any(|p| {
            p.id == self.profile && mainland_ios_provider(p)
                && self.model.as_deref() == Some(p.default_model.as_str())
                && self.base_url.as_deref() == Some(p.base_url.as_str())
                && (!self.send_preview || p.supports_vision)
                && (self.send_preview || (self.reference_after.is_none() && self.reference_before.is_none()))
                && (self.reference_before.is_none() || self.reference_after.is_some())
        })
    }
}

#[test]
fn mainland_ios_requires_exact_catalog_destination_and_input() {
    for p in provider_presets().iter().filter(|p| mainland_ios_provider(p)) {
        let mut req: FfiAiRequest = serde_json::from_value(json!({
            "mobileMainland": true, "profile": p.id, "model": p.default_model,
            "baseUrl": p.base_url, "prompt": "lift shadows", "requestId": "test"
        })).unwrap();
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
    assert_eq!(provider_presets().iter().filter(|p| mainland_ios_provider(p)).count(), 5);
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
pub unsafe extern "C" fn lumasway_photo_edit_allowed(prompt: *const c_char, model: *const c_char) -> bool {
    catch_unwind(|| {
        let Ok(prompt) = (unsafe { read_c_str(prompt, "prompt") }) else { return false };
        let Ok(model) = (unsafe { read_c_str(model, "model") }) else { return false };
        lumasway_ai::check_photo_edit(&prompt, &model).is_ok()
    }).unwrap_or(false)
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { lumasway_session_ai_plan_with_status_json(session, request_json, ptr::null_mut(), err_out) }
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
    unsafe { lumasway_session_ai_plan_streaming_with_credential_json(session, request_json, token_context, on_token, failure_out, err_out, LumaSwayCredential::default()) }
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
    let mut failure = LumaSwayAiFailure { exit_code: 1, http_status: 0 };
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req_in: FfiAiRequest =
            serde_json::from_str(&raw).map_err(|_| "invalid AI request JSON")?;
        if req_in.mobile_mainland && (!req_in.valid_mainland_request()
            || unsafe { credential.borrow()? }.is_none_or(str::is_empty)
            || !credential.permitted())
        {
            failure.exit_code = 3;
            return Err("Invalid mainland iOS provider or input.".into());
        }
        if let Err(error) = lumasway_ai::check_photo_edit(&req_in.prompt, req_in.model.as_deref().unwrap_or_default()) {
            failure.exit_code = error.error_code().exit_code();
            return Err("PHOTO_EDITS_ONLY".into());
        }
        if cfg!(feature = "local-advisor-only") && (req_in.profile != "mock" || req_in.send_preview) {
            failure.exit_code = 3;
            return Err("This build uses the on-device photo advisor.".into());
        }
        let info = s.store.inspect().map_err(|e| e.to_string())?;
        if req_in.expected_asset_id.as_ref().is_some_and(|expected| expected != &info.asset_id) {
            failure.exit_code = 6;
            return Err("the current photo has changed".into());
        }
        if let Some(expected) = req_in.expected_revision
            && expected != info.current_revision
        {
            failure.exit_code = 6;
            return Err(StoreError::RevisionConflict { plan: expected, current: info.current_revision }.to_string());
        }

        let assets = s.store.render_assets(&info.recipe).map_err(|e| e.to_string())?;
        if !req_in.send_preview && (req_in.reference_after.is_some() || req_in.reference_before.is_some()) {
            failure.exit_code = 8;
            return Err("Reference photos require explicit preview consent".into());
        }
        let reference = lumasway_ai::ReferenceLook::load(
            req_in.reference_after.as_deref(), req_in.reference_before.as_deref(), info.classification,
            req_in.prompt.chars().any(|c| ('一'..='鿿').contains(&c)),
        )?;
        let stats = if req_in.expected_revision.is_some() || reference.is_some() {
            let rendered = render_cpu(
                &s.images.scrub_decoded, &info.recipe, Some(&assets),
                RenderOptions { target_color_space: TargetColorSpace::Srgb, max_edge: None },
            ).map_err(|e| e.to_string())?;
            analyze_srgb_render(&rendered, info.classification)
        } else {
            s.images.cached_stats.clone()
        };
        let (mode, allow_media_to, preview_jpeg) = if req_in.send_preview {
            let (bytes, _, _) =
                encode_scrubbed_preview_jpeg(&s.images.work_decoded, &info.recipe, Some(&assets), 1024)
                    .map_err(|e| e.to_string())?;
            (AiInputMode::Preview, Some(req_in.profile.clone()), Some(bytes))
        } else {
            (AiInputMode::Summary, None, None)
        };

        let grading_scope =
            render_grading_scope(&s.images.work_decoded, &info.recipe, Some(&assets)).ok();
        let photo_analysis =
            render_photo_analysis(&s.images.scrub_decoded, &info.recipe, Some(&assets), false)
                .ok()
                .map(|(analysis, _)| analysis);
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
            let policy = req_in.mobile_extended_wait
                .map(|extended_wait| ResponsePolicy::Mobile { extended_wait })
                .unwrap_or(ResponsePolicy::Default);
            lumasway_ai::propose_plan_with_policy(
                &req, key.or(req.api_key.as_deref()), stream_arg, || credential.permitted(), policy,
            )
        };
        #[cfg(feature = "local-advisor-only")]
        let response = {
            let _ = credential;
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

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_export_json(
    session: *const LumaSwaySession,
    out_path: *const c_char,
    format: *const c_char,
    color_space: *const c_char,
    quality: u8,
    max_edge: u32,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        lumasway_session_export_json_cancellable(
            session, out_path, format, color_space, quality, max_edge, ptr::null_mut(), None, err_out,
        )
    }
}

/// The callback runs synchronously on the calling thread, with the supplied context.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_export_json_cancellable(
    session: *const LumaSwaySession,
    out_path: *const c_char,
    format: *const c_char,
    color_space: *const c_char,
    quality: u8,
    max_edge: u32,
    context: *mut c_void,
    cancelled: Option<unsafe extern "C" fn(*mut c_void) -> bool>,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let out = unsafe { read_c_str(out_path, "out_path")? };
        let fmt_str = unsafe { read_c_str(format, "format")? };
        let cs_str = unsafe { read_c_str(color_space, "color_space")? };

        let orig = s
            .store
            .resolve_original_path()
            .map_err(|e| e.to_string())?;
        let out_p = Path::new(&out);
        if out_p == orig || out_p.starts_with(s.store.root()) {
            return Err("cannot overwrite original asset or project bundle".into());
        }

        let fmt = match fmt_str.as_str() {
            "jpeg" | "jpg" => ExportFormat::Jpeg,
            "png" => ExportFormat::Png,
            "tiff16" | "tiff" => ExportFormat::Tiff16,
            "tiff32" => ExportFormat::Tiff32,
            "webp" => ExportFormat::Webp,
            other => return Err(format!("unsupported export format `{other}`")),
        };
        let cs = match cs_str.as_str() {
            "display-p3" => TargetColorSpace::DisplayP3,
            _ => TargetColorSpace::Srgb,
        };

        let info = s.store.inspect().map_err(|e| e.to_string())?;
        let assets = s.store.render_assets(&info.recipe).map_err(|e| e.to_string())?;
        let is_cancelled = || cancelled.is_some_and(|callback| unsafe { callback(context) });
        let report = lumasway_imaging::render_and_export(
            &s.images.full_decoded,
            &info.recipe,
            Some(&assets),
            RenderOptions {
                target_color_space: cs,
                max_edge: if max_edge > 0 { Some(max_edge) } else { None },
            },
            out_p,
            ExportOptions {
                format: fmt,
                jpeg_quality: quality,
            },
            &is_cancelled,
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&report).map_err(|e| e.to_string())
    }));

    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_session_export_json") };
            ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IngestScanFfiRequest {
    source_dir: String,
    #[serde(default)]
    options: ScanOptions,
    selected_files: Option<Vec<PathBuf>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IngestRegroupFfiRequest {
    catalog: IngestCatalog,
    grouping: GroupingOptions,
    #[serde(default)]
    preserve_groups: bool,
    #[serde(default)]
    model_free: bool,
}

pub type LumaSwayIngestProgress = unsafe extern "C" fn(*mut c_void, usize, usize);

struct IngestCallback {
    context: *mut c_void,
    report: LumaSwayIngestProgress,
}

// SAFETY: callers of the progress ABI guarantee context validity on worker threads until
// return. Ingest serializes notifications and joins all workers before releasing the borrow.
unsafe impl Sync for IngestCallback {}

impl IngestCallback {
    fn notify(&self, processed: usize, total: usize) {
        unsafe { (self.report)(self.context, processed, total) }
    }
}

unsafe fn ingest_callback(
    context: *mut c_void,
    progress: Option<LumaSwayIngestProgress>,
) -> Option<impl Fn(usize, usize) + Sync> {
    progress.map(|report| {
        let callback = IngestCallback { context, report };
        move |processed, total| callback.notify(processed, total)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_scan_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { lumasway_ingest_scan_json_with_progress(request_json, ptr::null_mut(), None, err_out) }
}

/// The callback and context must be usable from worker threads for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_scan_json_with_progress(
    request_json: *const c_char,
    context: *mut c_void,
    progress: Option<LumaSwayIngestProgress>,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let req_str = unsafe { read_c_str(request_json, "request_json")? };
        let req: IngestScanFfiRequest =
            serde_json::from_str(&req_str).map_err(|e| format!("invalid ingest scan request: {e}"))?;
        let callback = unsafe { ingest_callback(context, progress) };
        let catalog = scan_and_group_directory_with_progress(
            Path::new(&req.source_dir),
            &req.options,
            req.selected_files,
            callback.as_ref().map(|notify| notify as IngestProgress<'_>),
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&catalog).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_ingest_scan_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_regroup_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let req_str = unsafe { read_c_str(request_json, "request_json")? };
        let mut req: IngestRegroupFfiRequest = serde_json::from_str(&req_str)
            .map_err(|e| format!("invalid ingest regroup request: {e}"))?;
        if req.model_free {
            lumasway_imaging::isolate_model_free_review(&mut req.catalog);
        }
        if req.preserve_groups {
            refresh_catalog_review(&mut req.catalog);
        } else {
            req.catalog = regroup_catalog(&req.catalog, &req.grouping);
        }
        serde_json::to_string(&req.catalog).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_ingest_regroup_json") };
            ptr::null_mut()
        }
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IngestAnalyzeItemsFfiRequest {
    items: Vec<IngestPhotoItem>,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_snapshot_json(
    request_json: *const c_char,
    confirm: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let request: lumasway_store::snapshot::Request =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid snapshot request: {e}"))?;
            request.run(confirm)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_batch_export_json(
    request_json: *const c_char,
    confirm: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let request: lumasway_store::delivery::Request =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid batch export request: {e}"))?;
            request.run(confirm)
        })
    }
}

#[derive(serde::Deserialize)]
struct StudioProbe {
    recipe: EditRecipe,
    probe: lumasway_store::probe::Probe,
    weights: Option<[f32; 8]>,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_probe_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let s = session.as_ref().ok_or("null session")?;
            let req: StudioProbe = serde_json::from_str(&read_c_str(request_json, "request_json")?)
                .map_err(|e| format!("invalid probe: {e}"))?;
            if let (Some(weights), lumasway_store::probe::Probe::Target { axis, delta, .. }) =
                (req.weights, &req.probe)
            {
                let ops = lumasway_store::probe::adjustments(&req.recipe, *axis, *delta, weights)?;
                return Ok(serde_json::json!({"operations": ops}));
            }
            req.probe.measure(&s.store, &s.images.scrub_decoded, &req.recipe)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_series_json(
    request_json: *const c_char,
    confirm: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let request: lumasway_store::series::Request =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid series request: {e}"))?;
            request.run(confirm)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_review_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let req: lumasway_imaging::ingest::review::ReviewRequest =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid review request: {e}"))?;
            req.run()
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_analyze_items_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let req_str = unsafe { read_c_str(request_json, "request_json")? };
        let req: IngestAnalyzeItemsFfiRequest = serde_json::from_str(&req_str)
            .map_err(|e| format!("invalid ingest analyze items request: {e}"))?;
        let analyzed = analyze_items_visual_batch(&req.items);
        serde_json::to_string(&analyzed).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_ingest_analyze_items_json") };
            ptr::null_mut()
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_copy_json(
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe { lumasway_ingest_copy_json_with_progress(request_json, ptr::null_mut(), None, err_out) }
}

/// The callback and context are borrowed until this call returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_copy_json_with_progress(
    request_json: *const c_char,
    context: *mut c_void,
    progress: Option<LumaSwayIngestProgress>,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let req_str = unsafe { read_c_str(request_json, "request_json")? };
        let req: BatchCopyRequest = serde_json::from_str(&req_str)
            .map_err(|e| format!("invalid ingest copy request: {e}"))?;
        let callback = unsafe { ingest_callback(context, progress) };
        let report = execute_batch_copy_with_progress(
            &req,
            callback.as_ref().map(|notify| notify as IngestProgress<'_>),
        )
        .map_err(|e| e.to_string())?;
        serde_json::to_string(&report).map_err(|e| e.to_string())
    }));
    match res {
        Ok(Ok(s)) => to_c_string(s),
        Ok(Err(msg)) => {
            unsafe { set_err(err_out, msg) };
            ptr::null_mut()
        }
        Err(_) => {
            unsafe { set_err(err_out, "internal panic in lumasway_ingest_copy_json") };
            ptr::null_mut()
        }
    }
}

/// Consume the private, NUL-terminated buffer produced by an OAuth call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_secret_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        let mut bytes = unsafe { CString::from_raw(ptr) }.into_bytes_with_nul();
        zeroize::Zeroize::zeroize(&mut bytes);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_string_free(ptr: *mut c_char) {
    if !ptr.is_null() {
        let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
            drop(CString::from_raw(ptr));
        }));
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_buffer_free(buf: LumaSwayRgbaBuffer) {
    if !buf.data.is_null() && buf.len > 0 {
        let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
            let slice = std::slice::from_raw_parts_mut(buf.data, buf.len);
            drop(Box::from_raw(slice));
        }));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn explicit_ingest_selection_limits_discovery_before_raw_jpeg_pairing() {
        let source = tempdir().unwrap();
        let root = source.path();
        std::fs::create_dir(root.join("DCIM")).unwrap();
        for name in ["A.JPG", "A.ARW", "B.JPG", "DCIM/C.JPG", "notes.txt"] {
            std::fs::write(root.join(name), name.as_bytes()).unwrap();
        }

        let scan = |names: &[&str]| {
            let selection: Vec<_> = names.iter().map(|name| root.join(name)).collect();
            let request = CString::new(
                json!({
                    "sourceDir": root,
                    "options": {"metadataOnly": true},
                    "selectedFiles": selection,
                })
                .to_string(),
            )
            .unwrap();
            let mut error = ptr::null_mut();
            let result = unsafe { lumasway_ingest_scan_json(request.as_ptr(), &mut error) };
            assert!(error.is_null() && !result.is_null());
            let catalog: IngestCatalog =
                serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
            unsafe { lumasway_string_free(result) };
            catalog
        };

        assert!(scan(&[]).items.is_empty());
        assert!(scan(&["notes.txt", "DCIM/C.JPG", "missing.jpg"]).items.is_empty());
        let jpeg = scan(&["A.JPG", "A.JPG"]);
        assert_eq!(jpeg.summary.total_files_found, 1);
        assert_eq!(jpeg.items.len(), 1);
        assert_eq!(Path::new(&jpeg.items[0].primary_path), root.join("A.JPG"));
        assert!(!jpeg.items[0].is_raw_jpeg_pair);
        let pair = scan(&["A.JPG", "A.ARW"]);
        assert_eq!(pair.summary.total_files_found, 2);
        assert_eq!(pair.items.len(), 1);
        assert_eq!(Path::new(&pair.items[0].primary_path), root.join("A.ARW"));
        assert_eq!(
            pair.items[0].companion_path.as_deref().map(Path::new),
            Some(root.join("A.JPG").as_path())
        );
        assert!(pair.items[0].is_raw_jpeg_pair);
    }

    #[test]
    fn ingest_progress_tracks_paired_photos_and_selected_skips() {
        type Counts = std::sync::Mutex<Vec<(usize, usize)>>;
        unsafe extern "C" fn record(context: *mut c_void, processed: usize, total: usize) {
            let counts = unsafe { &*context.cast::<Counts>() };
            counts.lock().unwrap().push((processed, total));
        }

        let source = tempdir().unwrap();
        let destination = tempdir().unwrap();
        for name in ["A.ARW", "A.JPG", "B.JPG", "C.JPG"] {
            std::fs::write(source.path().join(name), name.as_bytes()).unwrap();
        }
        let counts = Counts::default();
        let context = ptr::from_ref(&counts).cast_mut().cast();
        let request = CString::new(json!({
            "sourceDir": source.path(), "options": {"metadataOnly": true},
        }).to_string()).unwrap();
        let mut error = ptr::null_mut();
        let result = unsafe {
            lumasway_ingest_scan_json_with_progress(request.as_ptr(), context, Some(record), &mut error)
        };
        assert!(error.is_null() && !result.is_null());
        let catalog: IngestCatalog =
            serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
        unsafe { lumasway_string_free(result) };
        assert_eq!(*counts.lock().unwrap(), [(0, 3), (1, 3), (2, 3), (3, 3)]);

        let pair = catalog.items.iter().find(|item| item.is_raw_jpeg_pair).unwrap();
        let request = CString::new(json!({
            "destinationDir": destination.path(),
            "catalog": catalog,
            "decisions": [{"itemId": pair.id, "flag": "picked"}],
        }).to_string()).unwrap();
        for (copied, skipped) in [(2, 0), (0, 2)] {
            counts.lock().unwrap().clear();
            let result = unsafe {
                lumasway_ingest_copy_json_with_progress(request.as_ptr(), context, Some(record), &mut error)
            };
            assert!(error.is_null() && !result.is_null());
            let report: lumasway_imaging::BatchCopyReport =
                serde_json::from_slice(unsafe { CStr::from_ptr(result) }.to_bytes()).unwrap();
            unsafe { lumasway_string_free(result) };
            assert_eq!((report.copied_files, report.skipped_existing_files), (copied, skipped));
            assert_eq!(*counts.lock().unwrap(), [(0, 1), (1, 1)]);
        }
    }

    #[test]
    fn platform_renderer_preserves_the_borrowed_frames_float_pixels() {
        unsafe extern "C" fn render(context: *mut c_void, rgba: *mut f32, len: usize) -> bool {
            // Test supplies an array with exactly the length requested by the renderer.
            unsafe { ptr::copy_nonoverlapping(context.cast::<f32>(), rgba, len) };
            true
        }
        let mut values = [
            -0.5, 1.75, f32::NAN, 0.5,
            0.0, f32::INFINITY, 0.125, 1.0,
            2.5, -0.125, 0.625, 0.0,
            f32::NEG_INFINITY, 0.375, -0.25, 1.0,
            f32::from_bits(1), -0.0, f32::MAX, f32::NAN,
            0.5, 0.125, -0.25, 1.0,
            0.625, 0.75, -1.5, 0.0,
            4.5, 0.0, f32::INFINITY, 1.0,
            0.25, f32::NAN, -0.25, 1.0,
            0.75, -0.125, f32::NEG_INFINITY, 1.0,
            -0.0, f32::from_bits(2), f32::MIN, f32::INFINITY,
        ];
        let borrowed = LumaSwayLinearFrame {
            width: 11,
            height: 1,
            rgba: values.as_ptr(),
            len: values.len(),
            source_kind: 1,
        };
        let old = unsafe { read_platform_frame(&borrowed).unwrap() };
        let new = render_platform_frame(11, 1, 1, values.as_mut_ptr().cast(), render).unwrap();
        assert_eq!(new.pixels.len(), old.pixels.len());
        for (actual, expected) in new.pixels.into_iter().zip(old.pixels) {
            assert_eq!(actual.map(f32::to_bits), expected.map(f32::to_bits));
        }
        assert_eq!(new.decoder, old.decoder);
        assert_eq!(new.classification, old.classification);
        assert_eq!(new.scene_referred, old.scene_referred);
    }

    #[test]
    fn platform_renderer_propagates_cancellation() {
        unsafe extern "C" fn cancel(_: *mut c_void, _: *mut f32, _: usize) -> bool {
            false
        }
        let result = render_platform_frame(1, 1, 0, ptr::null_mut(), cancel);
        assert!(matches!(result, Err(error) if error == "platform frame rendering did not complete"));
    }

    #[test]
    fn platform_renderer_starts_with_zeroed_rgba_storage() {
        unsafe extern "C" fn render(_: *mut c_void, rgba: *mut f32, len: usize) -> bool {
            let rgba = unsafe { std::slice::from_raw_parts_mut(rgba, len) };
            if !rgba.iter().all(|value| value.to_bits() == 0) {
                return false;
            }
            rgba[..3].copy_from_slice(&[0.125, 0.25, 0.5]);
            true
        }
        let decoded = render_platform_frame(3, 1, 1, ptr::null_mut(), render).unwrap();
        assert_eq!(decoded.pixels, vec![[0.125, 0.25, 0.5], [0.0; 3], [0.0; 3]]);
    }
    use tempfile::tempdir;

    #[test]
    fn opening_verified_copies_shares_images_only_for_the_same_original() {
        let dir = tempdir().unwrap();
        let original = dir.path().join("photo.raw");
        std::fs::write(&original, b"fixture for a platform-decoded photo").unwrap();
        let decoded = PlatformFrameSource::from_kind(1)
            .unwrap()
            .into_image(2, 2, vec![[0.125, 0.5, 1.25]; 4]);
        let first = make_project(
            &original,
            &dir.path().join("first.photoproj"),
            true,
            decoded.clone(),
        )
        .unwrap();
        let second_path = dir.path().join("second.photoproj");
        drop(make_project(&original, &second_path, true, decoded).unwrap());
        let second_arg = CString::new(second_path.to_str().unwrap()).unwrap();
        let digest = CString::new(first.store.inspect().unwrap().original_sha256).unwrap();
        let mismatched_digest = CString::new("0".repeat(64)).unwrap();
        let mut error = ptr::null_mut();
        unsafe {
            let miss = lumasway_session_open_verified_copy(
                &first,
                mismatched_digest.as_ptr(),
                second_arg.as_ptr(),
                &mut error,
            );
            assert!(miss.is_null());
            assert!(error.is_null());
            let reopened = lumasway_session_open_verified_copy(
                &first,
                digest.as_ptr(),
                second_arg.as_ptr(),
                &mut error,
            );
            assert!(error.is_null());
            assert!(!reopened.is_null());
            let reopened = Box::from_raw(reopened);
            assert!(Arc::ptr_eq(&first.images, &reopened.images));
            assert_ne!(first.store.root(), reopened.store.root());
            assert_eq!(reopened.store.root(), second_path);
        }
    }

    #[test]
    fn c_abi_demo_session_render_ai_and_export_roundtrip() {
        let dir = tempdir().unwrap();
        let demo = CString::new(dir.path().join("demo.png").to_str().unwrap()).unwrap();
        let proj = CString::new(dir.path().join("demo.photoproj").to_str().unwrap()).unwrap();
        let out_jpg = CString::new(dir.path().join("out.jpg").to_str().unwrap()).unwrap();
        let fmt = CString::new("jpeg").unwrap();
        let cs = CString::new("srgb").unwrap();
        let mut err: *mut c_char = ptr::null_mut();

        unsafe {
            assert!(lumasway_create_demo_photo(demo.as_ptr(), &mut err));
            let sess = lumasway_session_create(demo.as_ptr(), proj.as_ptr(), false, &mut err);
            assert!(!sess.is_null());

            let inspect = lumasway_session_inspect_json(sess, true, &mut err);
            assert!(!inspect.is_null());
            let inspect_str = CStr::from_ptr(inspect).to_str().unwrap().to_string();
            lumasway_string_free(inspect);
            assert!(inspect_str.contains("project"));
            assert!(inspect_str.contains("stats"));

            let analyzed = lumasway_session_analyze_json(sess, ptr::null(), true, &mut err);
            assert!(!analyzed.is_null());
            let analyzed_val: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(analyzed).to_str().unwrap()).unwrap();
            lumasway_string_free(analyzed);
            assert_eq!(analyzed_val["analysis"]["tonal"]["zones"].as_array().unwrap().len(), 11);
            assert_eq!(analyzed_val["analysis"]["radar"].as_array().unwrap().len(), 6);
            assert!(analyzed_val["scopes"]["vectorscopeB64"].is_string());

            let compared = lumasway_session_compare_reference_json(
                sess,
                ptr::null(),
                demo.as_ptr(),
                false,
                &mut err,
            );
            assert!(!compared.is_null());
            let compared_val: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(compared).to_str().unwrap()).unwrap();
            lumasway_string_free(compared);
            assert_eq!(compared_val["diff"]["tonalKeyMatches"], true);

            let mut buf = LumaSwayRgbaBuffer {
                width: 0,
                height: 0,
                data: ptr::null_mut(),
                len: 0,
            };
            assert!(lumasway_session_render_rgba(sess, ptr::null(), 600, &mut buf, &mut err));
            assert_eq!(buf.width, 600);
            assert_eq!(buf.height, 400);
            assert_eq!(buf.len, 600 * 400 * 4);
            lumasway_buffer_free(buf);

            let ai_req = CString::new(
                r#"{"profile":"mock","prompt":"Keep sky detail and cool slightly","requestId":"ffi-ai-1","sendPreview":false}"#,
            )
            .unwrap();
            let ai_resp = lumasway_session_ai_plan_json(sess, ai_req.as_ptr(), &mut err);
            assert!(!ai_resp.is_null());
            let ai_val: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(ai_resp).to_str().unwrap()).unwrap();
            lumasway_string_free(ai_resp);

            #[cfg(feature = "local-advisor-only")]
            for (profile, send_preview) in [("openrouter", false), ("mock", true)] {
                let request = CString::new(json!({
                    "profile": profile,
                    "prompt": "keep sky detail",
                    "requestId": "local-only-check",
                    "sendPreview": send_preview,
                }).to_string()).unwrap();
                assert!(lumasway_session_ai_plan_json(sess, request.as_ptr(), &mut err).is_null());
                assert!(!err.is_null());
                assert_eq!(CStr::from_ptr(err).to_str().unwrap(), "This build uses the on-device photo advisor.");
                lumasway_string_free(err);
                err = ptr::null_mut();
            }

            let plan_str = CString::new(serde_json::to_string(&ai_val["plan"]).unwrap()).unwrap();
            let applied =
                lumasway_session_apply_plan_json(sess, plan_str.as_ptr(), 0.75, false, &mut err);
            assert!(!applied.is_null());
            lumasway_string_free(applied);

            let exported = lumasway_session_export_json(
                sess,
                out_jpg.as_ptr(),
                fmt.as_ptr(),
                cs.as_ptr(),
                90,
                0,
                &mut err,
            );
            assert!(!exported.is_null());
            lumasway_string_free(exported);

            lumasway_session_free(sess);

            // Verify new FFI auth status & offline provider test endpoints.
            let auth_st = lumasway_auth_status_json(&mut err);
            assert!(!auth_st.is_null());
            let auth_val: serde_json::Value =
                serde_json::from_str(CStr::from_ptr(auth_st).to_str().unwrap()).unwrap();
            lumasway_string_free(auth_st);
            assert!(auth_val["statuses"].is_array());
            if cfg!(feature = "local-advisor-only") {
                assert_eq!(auth_val, json!({"authFile": "", "statuses": []}));
                let raw = lumasway_providers_json();
                assert!(!raw.is_null());
                let catalog: serde_json::Value =
                    serde_json::from_slice(CStr::from_ptr(raw).to_bytes()).unwrap();
                lumasway_string_free(raw);
                assert_eq!(catalog["providers"].as_array().unwrap().len(), 1);
                assert_eq!(catalog["providers"][0]["id"], "mock");
                assert_eq!(catalog["advisories"], json!([]));
            }

            let probe_req = CString::new(r#"{"profile":"mock"}"#).unwrap();
            let probe_res = lumasway_provider_test_json(probe_req.as_ptr(), &mut err);
            if cfg!(feature = "local-advisor-only") {
                assert!(probe_res.is_null());
                assert!(!err.is_null());
                assert_eq!(CStr::from_ptr(err).to_str().unwrap(), "This build uses the on-device photo advisor.");
                lumasway_string_free(err);
            } else {
                assert!(!probe_res.is_null());
                let probe_val: serde_json::Value =
                    serde_json::from_str(CStr::from_ptr(probe_res).to_str().unwrap()).unwrap();
                lumasway_string_free(probe_res);
                assert_eq!(probe_val["ok"], true);
                assert_eq!(probe_val["provider"], "mock");
            }
        }
    }
}
