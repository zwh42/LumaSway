//! C ABI for library discovery, review and copy. Progress context is borrowed only during the call.
use super::{read_c_str, result_json, set_err, to_c_string};
use lumasway_imaging::{
    BatchCopyRequest, GroupingOptions, IngestCatalog, IngestPhotoItem, IngestProgress, ScanOptions,
    analyze_items_visual_batch, execute_batch_copy_with_progress, refresh_catalog_review,
    regroup_catalog, scan_and_group_directory_with_progress,
};
use serde::Deserialize;
use std::ffi::{c_char, c_void};
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::ptr;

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
    clock_anchors: Option<Vec<String>>,
    catalog: IngestCatalog,
    grouping: GroupingOptions,
    #[serde(default)]
    preserve_groups: bool,
    #[serde(default)]
    model_free: bool,
}

#[repr(C)]
#[derive(Default, Debug, PartialEq, Eq)]
pub struct LumaSwayJpegRange {
    pub offset: usize,
    pub len: usize,
}

/// # Safety
/// A non-null prefix of accepted length must stay readable and immutable for
/// the call. Returned byte offsets address only the caller's own buffer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn lumasway_ingest_embedded_jpeg_range(
    prefix: *const u8,
    len: usize,
) -> LumaSwayJpegRange {
    use lumasway_imaging::ingest::{PREVIEW_PREFIX_LIMIT, embedded_preview_range};
    if prefix.is_null() || !(1..=PREVIEW_PREFIX_LIMIT).contains(&len) {
        return LumaSwayJpegRange::default();
    }
    catch_unwind(|| {
        // SAFETY: checked length and pointer, lifetime guaranteed by the caller.
        let bytes = unsafe { std::slice::from_raw_parts(prefix, len) };
        embedded_preview_range(bytes)
            .map(|range| LumaSwayJpegRange {
                offset: range.start,
                len: range.len(),
            })
            .unwrap_or_default()
    })
    .unwrap_or_default()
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
        let req: IngestScanFfiRequest = serde_json::from_str(&req_str)
            .map_err(|e| format!("invalid ingest scan request: {e}"))?;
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
        if let Some(ids) = req.clock_anchors {
            if req.preserve_groups { return Err("Clock alignment requires regrouping".into()); }
            req.catalog = lumasway_imaging::ingest::align_clocks(&req.catalog, &req.grouping, &ids)?;
        } else if req.preserve_groups {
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
            unsafe {
                set_err(
                    err_out,
                    "internal panic in lumasway_ingest_analyze_items_json",
                )
            };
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
