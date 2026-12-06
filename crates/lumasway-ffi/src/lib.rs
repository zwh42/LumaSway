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

use lumasway_ai::{AiInputMode, AiPlanRequest, propose_plan, provider_presets};
use lumasway_color::{TargetColorSpace, display_srgb_to_linear_rec2020};
use lumasway_contract::{
    EditPlan, EditRecipe, apply_plan_with_strength, schema_document,
};
use lumasway_imaging::{
    DecodedImage, ExportFormat, ExportOptions, ImageStats, RenderOptions, RenderedImage,
    analyze_image, decode_file, encode_scrubbed_preview_jpeg, export_image, render_cpu,
};
use lumasway_store::ProjectStore;
use serde::Deserialize;
use serde_json::json;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::Path;
use std::ptr;

const THIRD_PARTY_NOTICES_EMBEDDED: &str = include_str!("../../../THIRD_PARTY_NOTICES");
const SCRUB_PREVIEW_MAX_EDGE: u32 = 768;
const WORK_PREVIEW_MAX_EDGE: u32 = 1600;

#[repr(C)]
pub struct LumaSwayRgbaBuffer {
    pub width: u32,
    pub height: u32,
    pub data: *mut u8,
    pub len: usize,
}

/// Live in-memory editing session holding the open `.photoproj` store, full-res decoded buffer,
/// a cached working-resolution Linear Rec.2020 buffer for fast interactive slider scrubbing,
/// and cached image statistics.
pub struct LumaSwaySession {
    store: ProjectStore,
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
        let full_decoded = decode_file(&orig, None).map_err(|e| e.to_string())?;
        let work_decoded = build_working_copy(&full_decoded, WORK_PREVIEW_MAX_EDGE);
        let scrub_decoded = build_working_copy(&work_decoded, SCRUB_PREVIEW_MAX_EDGE);
        let cached_stats = analyze_image(&scrub_decoded);
        Ok(Self {
            store,
            full_decoded,
            work_decoded,
            scrub_decoded,
            cached_stats,
        })
    }
}

fn build_working_copy(src: &DecodedImage, max_edge: u32) -> DecodedImage {
    let longest = src.width.max(src.height);
    if longest <= max_edge || max_edge == 0 {
        return src.clone();
    }
    let scale = f64::from(max_edge) / f64::from(longest);
    let nw = ((f64::from(src.width) * scale).round() as u32).max(1);
    let nh = ((f64::from(src.height) * scale).round() as u32).max(1);

    // Bilinear downsample directly in Linear Rec.2020 f32 so slider previews preserve full headroom.
    let mut out = Vec::with_capacity((nw * nh) as usize);
    let sw = src.width as usize;
    let sh = src.height as usize;
    for y in 0..nh {
        let fy = (y as f32 + 0.5) * (sh as f32 / nh as f32) - 0.5;
        let y0 = (fy.floor().max(0.0) as usize).min(sh - 1);
        let y1 = (y0 + 1).min(sh - 1);
        let ty = (fy - y0 as f32).clamp(0.0, 1.0);
        for x in 0..nw {
            let fx = (x as f32 + 0.5) * (sw as f32 / nw as f32) - 0.5;
            let x0 = (fx.floor().max(0.0) as usize).min(sw - 1);
            let x1 = (x0 + 1).min(sw - 1);
            let tx = (fx - x0 as f32).clamp(0.0, 1.0);

            let p00 = src.pixels[y0 * sw + x0];
            let p10 = src.pixels[y0 * sw + x1];
            let p01 = src.pixels[y1 * sw + x0];
            let p11 = src.pixels[y1 * sw + x1];
            let mut rgb = [0.0f32; 3];
            for k in 0..3 {
                let top = p00[k] + (p10[k] - p00[k]) * tx;
                let bot = p01[k] + (p11[k] - p01[k]) * tx;
                rgb[k] = top + (bot - top) * ty;
            }
            out.push(rgb);
        }
    }

    DecodedImage {
        width: nw,
        height: nh,
        pixels: out,
        classification: src.classification,
        decoder: src.decoder.clone(),
        scene_referred: src.scene_referred,
        source_icc_bytes: src.source_icc_bytes.clone(),
    }
}

fn to_c_string(s: String) -> *mut c_char {
    let clean = s.replace('\0', " ");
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
        to_c_string(serde_json::to_string(&json!({"providers": provider_presets()})).unwrap_or_default())
    })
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
        let store = ProjectStore::create(
            Path::new(&proj),
            Path::new(&input),
            portable,
            decoded.classification,
            decoded.decoder.clone(),
            decoded.width,
            decoded.height,
        )
        .map_err(|e| e.to_string())?;
        let work_decoded = build_working_copy(&decoded, WORK_PREVIEW_MAX_EDGE);
        let scrub_decoded = build_working_copy(&work_decoded, SCRUB_PREVIEW_MAX_EDGE);
        let cached_stats = analyze_image(&scrub_decoded);
        Ok(LumaSwaySession {
            store,
            full_decoded: decoded,
            work_decoded,
            scrub_decoded,
            cached_stats,
        })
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
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let info = s.store.inspect().map_err(|e| e.to_string())?;
        let history = s.store.list_history().map_err(|e| e.to_string())?;
        let stats = if include_stats {
            Some(&s.cached_stats)
        } else {
            None
        };
        serde_json::to_string(&json!({
            "project": info,
            "stats": stats,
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
        let lut = match &recipe.look_lut {
            Some(r) => Some(s.store.load_lut(&r.sha256).map_err(|e| e.to_string())?),
            None => None,
        };
        let source = if max_edge > 0 && max_edge <= SCRUB_PREVIEW_MAX_EDGE {
            &s.scrub_decoded
        } else if max_edge > 0 && max_edge <= WORK_PREVIEW_MAX_EDGE {
            &s.work_decoded
        } else {
            &s.full_decoded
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
            lut.as_ref(),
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
            &s.scrub_decoded
        } else if max_edge > 0 && max_edge <= WORK_PREVIEW_MAX_EDGE {
            &s.work_decoded
        } else {
            &s.full_decoded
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
pub unsafe extern "C" fn lumasway_session_import_lut(
    session: *mut LumaSwaySession,
    cube_path: *const c_char,
    name_or_null: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_mut().ok_or("null session")? };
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
pub unsafe extern "C" fn lumasway_session_apply_plan_json(
    session: *mut LumaSwaySession,
    plan_json: *const c_char,
    strength: f64,
    dry_run: bool,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_mut().ok_or("null session")? };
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
        let known_luts: Vec<String> = info.luts.iter().map(|l| l.sha256.clone()).collect();
        let (recipe, changes) = apply_plan_with_strength(
            &info.recipe,
            &plan,
            info.classification,
            &known_luts,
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
        let s = unsafe { session.as_mut().ok_or("null session")? };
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
        let s = unsafe { session.as_mut().ok_or("null session")? };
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
    prompt: String,
    request_id: String,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_session_ai_plan_json(
    session: *const LumaSwaySession,
    request_json: *const c_char,
    err_out: *mut *mut c_char,
) -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| -> Result<String, String> {
        let s = unsafe { session.as_ref().ok_or("null session")? };
        let raw = unsafe { read_c_str(request_json, "request_json")? };
        let req_in: FfiAiRequest =
            serde_json::from_str(&raw).map_err(|e| format!("invalid AI request JSON: {e}"))?;
        let info = s.store.inspect().map_err(|e| e.to_string())?;

        let (mode, allow_media_to, preview_jpeg) = if req_in.send_preview {
            let lut = match &info.recipe.look_lut {
                Some(r) => Some(s.store.load_lut(&r.sha256).map_err(|e| e.to_string())?),
                None => None,
            };
            let (bytes, _, _) =
                encode_scrubbed_preview_jpeg(&s.work_decoded, &info.recipe, lut.as_ref(), 1024)
                    .map_err(|e| e.to_string())?;
            (AiInputMode::Preview, Some(req_in.profile.clone()), Some(bytes))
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
            stats: s.cached_stats.clone(),
            luts: info.luts,
            preview_jpeg,
            reference_jpeg: None,
        };
        let resp = propose_plan(&req).map_err(|e| e.to_string())?;
        serde_json::to_string(&resp).map_err(|e| e.to_string())
    }));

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
            "webp" => ExportFormat::Webp,
            other => return Err(format!("unsupported export format `{other}`")),
        };
        let cs = match cs_str.as_str() {
            "display-p3" => TargetColorSpace::DisplayP3,
            _ => TargetColorSpace::Srgb,
        };

        let info = s.store.inspect().map_err(|e| e.to_string())?;
        let lut = match &info.recipe.look_lut {
            Some(r) => Some(s.store.load_lut(&r.sha256).map_err(|e| e.to_string())?),
            None => None,
        };
        let rendered = render_cpu(
            &s.full_decoded,
            &info.recipe,
            lut.as_ref(),
            RenderOptions {
                target_color_space: cs,
                max_edge: if max_edge > 0 { Some(max_edge) } else { None },
            },
        )
        .map_err(|e| e.to_string())?;
        let report = export_image(
            &rendered,
            out_p,
            ExportOptions {
                format: fmt,
                jpeg_quality: quality,
            },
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
    use tempfile::tempdir;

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
        }
    }
}
