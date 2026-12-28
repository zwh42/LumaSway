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

use lumasway_color::{TargetColorSpace, display_srgb_to_linear_rec2020};
use lumasway_contract::{
    EditPlan, EditRecipe, InputClassification, control_catalog,
    schema_document,
};
use lumasway_imaging::{
    DecodedImage, ExportFormat, ExportOptions, RenderOptions, RenderedImage, analyze_preview_rgba8,
    decode_file, diff_photo_analyses, export_image, render_photo_analysis,
};
use lumasway_store::ProjectStore;
use serde_json::json;
use std::ffi::{CStr, CString, c_void};
use std::os::raw::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::ptr;
pub use lumasway_app::Session as LumaSwaySession;

const THIRD_PARTY_NOTICES_EMBEDDED: &str = include_str!("../../../THIRD_PARTY_NOTICES");

#[repr(C)]
pub struct LumaSwayRgbaBuffer {
    pub width: u32,
    pub height: u32,
    pub data: *mut u8,
    pub len: usize,
}

mod frame;
mod ingest;
mod providers;

pub use ingest::*;
pub use providers::*;
pub use frame::{LumaSwayLinearFrame, LumaSwayRenderLinearFrame};
use frame::{read_platform_frame, render_platform_frame};
#[cfg(test)]
use lumasway_imaging::PlatformFrameSource;

fn make_project(
    input: &Path,
    project: &Path,
    portable: bool,
    decoded: DecodedImage,
) -> Result<LumaSwaySession, String> {
    LumaSwaySession::create(input, project, portable, decoded).map_err(|e| e.to_string())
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
    LumaSwaySession::reopen_with_frame(store, decoded).map_err(|e| e.to_string())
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
        LumaSwaySession::open(store).map_err(|e| e.to_string())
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
        cached.verified_copy(store, &original_sha256).map_err(|e| e.to_string())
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
        let info = s.store().inspect().map_err(|e| e.to_string())?;
        let history = if recent_only {
            s.store().history_page(info.current_revision, 2)
        } else {
            s.store().list_history()
        }
        .map_err(|e| e.to_string())?;
        let stats = if include_stats {
            Some(s.stats())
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
            .store()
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
            _ => s.store().inspect().map_err(|e| e.to_string())?.recipe,
        };
        let rendered = s.render_preview(Some(&recipe), max_edge).map_err(|e| e.to_string())?;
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
            s.scrub(),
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
        let rendered = s.render_preview(None, max_edge).map_err(|e| e.to_string())?;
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
        let stats = analyze_preview_rgba8(frame.width, frame.height, s.original().classification, rgba);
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
            _ => s.store().inspect().map_err(|e| e.to_string())?.recipe,
        };
        let (analysis, scopes) =
            lumasway_app::analyze_project(s.store(), s.scrub(), &recipe, include_scopes)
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
            _ => s.store().inspect().map_err(|e| e.to_string())?.recipe,
        };
        let (current, current_scopes) =
            lumasway_app::analyze_project(s.store(), s.scrub(), &recipe, include_scopes)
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
            let info = session.store().inspect().map_err(|e| e.to_string())?;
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
            let info = session.store().inspect().map_err(|e| e.to_string())?;
            let assets = session.store().render_assets(&info.recipe).map_err(|e| e.to_string())?;
            if mode == "camera" {
                return lumasway_app::match_camera(session.store(), session.original(), &info, strength, protect_skin, zh);
            }
            lumasway_imaging::match_look::match_look(
                session.original(),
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
            let info = session.store().inspect().map_err(|e| e.to_string())?;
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
            let info = session.store().inspect().map_err(|e| e.to_string())?;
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
            session.store().import_mask(path).map_err(|e| e.to_string())
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_import_film(
    session: *const LumaSwaySession,
    id: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let session = session.as_ref().ok_or("null session")?;
            let id = read_c_str(id, "film id")?;
            session.store().import_film(&id).map_err(|e| e.to_string())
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
            .store()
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
        unsafe { session.as_ref() }.is_some_and(|session| session.store().prepare_edit_history().is_ok())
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
            .store()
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
        let info = s.store().inspect().map_err(|e| e.to_string())?;
        let (recipe, changes) = lumasway_app::preview_plan(&info, &plan, strength)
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
        let info = s.store().undo().map_err(|e| e.to_string())?;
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
        let info = s.store().redo().map_err(|e| e.to_string())?;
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
    unsafe {
        lumasway_session_export_checked(
            session,
            out_path,
            format,
            color_space,
            quality,
            max_edge,
            1,
            context,
            cancelled,
            err_out,
        )
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_export_checked(
    session: *const LumaSwaySession,
    out_path: *const c_char,
    format: *const c_char,
    color_space: *const c_char,
    quality: u8,
    max_edge: u32,
    verification: u8,
    context: *mut c_void,
    cancelled: Option<unsafe extern "C" fn(*mut c_void) -> bool>,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let out = unsafe { read_c_str(out_path, "out_path")? };
        let fmt_str = unsafe { read_c_str(format, "format")? };
        let cs_str = unsafe { read_c_str(color_space, "color_space")? };

        let orig = s.store().resolve_original_path().map_err(|e| e.to_string())?;
        let out_p = Path::new(&out);
        if out_p == orig || out_p.starts_with(s.store().root()) {
            return Err("cannot overwrite original asset or project bundle".into());
        }

        let fmt = match fmt_str.as_str() {
            "jpeg" | "jpg" => ExportFormat::Jpeg,
            "png" => ExportFormat::Png,
            "png16" => ExportFormat::Png16,
            "tiff16" | "tiff" => ExportFormat::Tiff16,
            "tiff32" => ExportFormat::Tiff32,
            "webp" => ExportFormat::Webp,
            other => return Err(format!("unsupported export format `{other}`")),
        };
        let cs = match cs_str.as_str() {
            "display-p3" => TargetColorSpace::DisplayP3,
            _ => TargetColorSpace::Srgb,
        };

        let info = s.store().inspect().map_err(|e| e.to_string())?;
        let assets = s
            .store()
            .render_assets(&info.recipe)
            .map_err(|e| e.to_string())?;
        let is_cancelled = || cancelled.is_some_and(|callback| unsafe { callback(context) });
        let report = lumasway_imaging::render_and_export_checked(
            s.original(),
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
            match verification {
                0 => lumasway_imaging::Verification::Quick,
                1 => lumasway_imaging::Verification::Standard,
                2 => lumasway_imaging::Verification::Strict,
                _ => return Err("Invalid verification mode".into()),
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

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_review_plan_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let s = session.as_ref().ok_or("null session")?;
            let request: lumasway_store::review::Request =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid review: {e}"))?;
            let info = s.store().inspect().map_err(|e| e.to_string())?;
            request.run(s.store(), s.scrub(), &info)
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
            req.probe.measure(s.store(), s.scrub(), &req.recipe)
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

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_export_cube(
    session: *const LumaSwaySession,
    path: *const c_char,
    size: u32,
    strength: f32,
    err: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        file_json(path, err, |out| {
            session
                .as_ref()
                .ok_or("null session")?
                .store()
                .export_cube(out, size as usize, strength)
        })
    }
}

/// # Safety
/// Caller supplies distinct, tightly packed RGBA and mutable gray planes for
/// width * height pixels. RGBA may be null when only drawing brush strokes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_paint_mask(
    width: u32,
    height: u32,
    rgba: *const u8,
    gray: *mut u8,
    mark: *const c_char,
    err: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err, || {
            use lumasway_imaging::painting::{Mark, paint};
            if width.min(height) == 0 || width.max(height) > 4096 || gray.is_null() {
                return Err("Invalid mask buffer".into());
            }
            let n = (width * height) as usize;
            let mark: Mark =
                serde_json::from_str(&read_c_str(mark, "mark")?).map_err(|e| e.to_string())?;
            let pixels = if rgba.is_null() {
                &[][..]
            } else {
                std::slice::from_raw_parts(rgba, n * 4)
            };
            let out = std::slice::from_raw_parts_mut(gray, n);
            paint(width as usize, height as usize, pixels, out, &[mark])?;
            Ok(true)
        })
    }
}

/// # Safety
/// The session must be live and gray must have space for width * height bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_current_mask(
    session: *const LumaSwaySession,
    width: u32,
    height: u32,
    gray: *mut u8,
    err: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err, || {
            let store = session.as_ref().ok_or("null session")?.store();
            if gray.is_null() {
                return Err("Missing mask buffer".into());
            }
            let info = store.inspect().map_err(|e| e.to_string())?;
            let mask = store
                .working_mask(&info.recipe, width, height)
                .map_err(|e| e.to_string())?;
            ptr::copy_nonoverlapping(mask.as_ptr(), gray, mask.len());
            Ok(true)
        })
    }
}

#[cfg(test)]
mod tests;

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_style_review_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            let s = session.as_ref().ok_or("null session")?;
            let request: lumasway_app::style::Request =
                serde_json::from_str(&read_c_str(request_json, "request_json")?)
                    .map_err(|e| format!("invalid style request: {e}"))?;
            request.run(s)
        })
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_mask_quality_json(
    coverage: *const u8,
    len: usize,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    unsafe {
        result_json(err_out, || {
            if coverage.is_null() || !(1..=64_000_000).contains(&len) {
                return Err("Invalid mask buffer".into());
            }
            lumasway_imaging::style::mask_quality(std::slice::from_raw_parts(coverage, len))
        })
    }
}
