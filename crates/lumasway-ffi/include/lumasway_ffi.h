#ifndef LUMASWAY_FFI_H
#define LUMASWAY_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LumaSwaySession LumaSwaySession;

typedef struct LumaSwayRgbaBuffer {
    uint32_t width;
    uint32_t height;
    uint8_t *data;
    size_t len;
} LumaSwayRgbaBuffer;

/* Top-down, tightly packed, linear Rec.2020 RGBA32F, borrowed during the call.
 * source_kind: 0 platform raster, 1 platform RAW, 2 embedded preview. */
typedef struct LumaSwayLinearFrame {
    uint32_t width;
    uint32_t height;
    const float *rgba;
    size_t len;
    uint32_t source_kind;
} LumaSwayLinearFrame;

/* Static metadata queries (caller frees returned string with lumasway_string_free). */
char *lumasway_schema_json(void);
char *lumasway_providers_json(void);
char *lumasway_licenses_json(void);

/* Subscription / OAuth credential management and zero-photo provider connectivity test. */
char *lumasway_auth_status_json(char **err_out);
bool lumasway_auth_logout(const char *profile, char **err_out);
/* OpenRouter paste-code PKCE. Returns NULL on failure. Use lumasway_secret_free for private results. */
char *lumasway_auth_openrouter_code_login_json(void);
/* Returns a private API key. Store in the OS credential store and never log it. */
char *lumasway_auth_redeem_openrouter_code(const char *code, const char *verifier);
char *lumasway_auth_browser_login_json(
    const char *profile,
    uint64_t timeout_secs,
    char **err_out
);
/* HF only. Private result requires lumasway_secret_free. */
char *lumasway_auth_hf_refresh_json(const char *client_id, const char *refresh_token);
/* Pass NULL session to begin. Private return value requires lumasway_secret_free. */
char *lumasway_auth_hf_device_json(const char *client_id, const char *session_json);
char *lumasway_auth_start_device_login_json(
    const char *profile,
    char **err_out
);
char *lumasway_auth_poll_device_login_json(
    const char *profile,
    const char *session_json,
    char **err_out
);
char *lumasway_provider_test_json(
    const char *request_json,
    char **err_out
);
/* Borrowed for the synchronous call only. No key material belongs in request_json.
 * allowed, when supplied, is called synchronously before provider dispatch. */
typedef struct {
    const uint8_t *bytes;
    size_t len;
    uint64_t grant;
    bool (*allowed)(uint64_t);
} LumaSwayCredential;
void lumasway_secret_free(char *ptr);
char *lumasway_provider_test_with_credential_json(const char *request_json, char **err_out, LumaSwayCredential credential);
char *lumasway_openrouter_limits_json(LumaSwayCredential credential);
char *lumasway_provider_models_json(
    const char *request_json,
    char **err_out
);
char *lumasway_provider_models_with_credential_json(
    const char *request_json,
    char **err_out,
    LumaSwayCredential credential
);
char *lumasway_provider_local_json(char **err_out);
char *lumasway_provider_preview_config_json(
    const char *request_json,
    char **err_out
);
char *lumasway_provider_preview_config_with_credential_json(
    const char *request_json,
    char **err_out,
    LumaSwayCredential credential
);

/* Generates a built-in synthetic demo photo PNG so first-time users can explore immediately. */
bool lumasway_create_demo_photo(const char *out_path, char **err_out);

/* Session lifecycle. */
LumaSwaySession *lumasway_session_create(
    const char *input_path,
    const char *project_dir,
    bool portable,
    char **err_out
);

LumaSwaySession *lumasway_session_open(
    const char *project_dir,
    char **err_out
);

// Share immutable decoded images with an independently writable, verified staging copy.
// The digest identifies the cached original. A cache miss returns NULL without an error.
LumaSwaySession *lumasway_session_open_verified_copy(
    const LumaSwaySession *cached, const char *original_sha256,
    const char *project_dir, char **err_out
);

// Requires exclusive use of a validated staging session and an unused destination path.
bool lumasway_session_publish_staged_project(
    LumaSwaySession *session,
    const char *destination,
    char **err_out
);

LumaSwaySession *lumasway_session_create_with_linear_frame(
    const char *input_path, const char *project_dir, bool portable,
    const LumaSwayLinearFrame *frame, char **err_out
);

LumaSwaySession *lumasway_session_open_with_linear_frame(
    const char *project_dir, const LumaSwayLinearFrame *frame, char **err_out
);

/* Copy a private, immutable FTP receipt into a portable project. digest is its
 * streaming SHA-256 (32 bytes). For ARW, pass the Apple renderer dimensions.
 * For JPEG, pass zeros; Rust validates the image and reads its oriented size. */
bool lumasway_project_create_camera_receipt(
    const char *project_dir, const char *input_path, const uint8_t digest[32],
    uint32_t width, uint32_t height, char **err_out
);

/* Synchronously render into a Rust-owned top-down linear Rec.2020 RGBA32F buffer.
 * Do not keep rgba after the callback returns. Pass NULL input_to_import to reopen. */
typedef bool (*LumaSwayRenderLinearFrame)(void *context, float *rgba, size_t len);
LumaSwaySession *lumasway_session_with_linear_renderer(
    const char *project_dir, const char *input_to_import, uint32_t width, uint32_t height,
    uint32_t source_kind, void *context, LumaSwayRenderLinearFrame render, char **err_out
);

void lumasway_session_free(LumaSwaySession *session);

/* Project inspection (current recipe, LUTs, optional automated image stats & diagnoses). */
char *lumasway_session_inspect_json(
    const LumaSwaySession *session,
    bool include_stats,
    char **err_out
);

/* Same editor inspection, with at most the two most recent revisions. */
char *lumasway_session_inspect_recent_json(
    const LumaSwaySession *session, bool include_stats, char **err_out
);

/* Returns up to 128 committed revisions in ascending order, ending at newest. */
char *lumasway_session_history_page_json(
    const LumaSwaySession *session, uint64_t newest, uint32_t limit, char **err_out
);

/* Fast in-memory preview render into RGBA8 bytes (uses cached working-resolution buffer). */
bool lumasway_session_render_rgba(
    const LumaSwaySession *session,
    const char *recipe_json_or_null,
    uint32_t max_edge,
    LumaSwayRgbaBuffer *out_buf,
    char **err_out
);

/* Composite local mask, one-based slot, uncropped source. Free with lumasway_buffer_free. */
bool lumasway_session_local_mask_rgba(
    const LumaSwaySession *session,
    const char *recipe_json,
    uint32_t slot,
    LumaSwayRgbaBuffer *out_buf,
    char **err_out
);

/* Unedited original render into RGBA8 bytes for instant Before/After split view. */
bool lumasway_session_render_original_rgba(
    const LumaSwaySession *session,
    uint32_t max_edge,
    LumaSwayRgbaBuffer *out_buf,
    char **err_out
);

/* Analyze a live RGBA8 preview buffer without rendering the image a second time. */
char *lumasway_session_preview_stats_json(
    const LumaSwaySession *session,
    const LumaSwayRgbaBuffer *frame,
    char **err_out
);

/* Full read-only tonal, palette, harmony, zone Lab, skin, composition, and optional scope analysis. */
char *lumasway_session_analyze_json(
    const LumaSwaySession *session,
    const char *recipe_json_or_null,
    bool include_scopes,
    char **err_out
);

/* Dual-photo analysis comparing the session's current/draft render with a disk reference photo. */
char *lumasway_session_compare_reference_json(
    const LumaSwaySession *session,
    const char *recipe_json_or_null,
    const char *reference_path,
    bool include_scopes,
    char **err_out
);

/* Local camera metadata. No edit session or full image render required. */
char *lumasway_photo_metadata_json(const char *path, char **err_out);

/* Local estimates. Read-only, no provider call or project mutation. */
/* mode "camera" uses the current full RAW and ignores reference (pass an empty UTF-8 string). */
char *lumasway_session_match_look_json(const LumaSwaySession *session, const char *reference, const char *mode, double strength, bool protect_skin, bool zh, char **err_out);
char *lumasway_session_learn_look_json(const LumaSwaySession *session, const char *before, const char *after, bool zh, char **err_out);
char *lumasway_session_parse_tutorial_json(const LumaSwaySession *session, const char *text, bool zh, char **err_out);
char *lumasway_preset_operations_json(const char *recipe, const char *operations, char **err_out);

/* Translate a preset into proposed edits and a compatibility report without applying it. */
char *lumasway_session_import_preset_json(const LumaSwaySession *session, const char *path, char **err_out);

/* Register a grayscale coverage map and return MaskRecord JSON. */
char *lumasway_session_import_mask_json(const LumaSwaySession *session, const char *path, char **err_out);

/* Register a bundled FilmSim LUT without applying edits. Borrow UTF-8 id
 * (provia, classic-chrome, velvia, acros) during this synchronous, noncancelable
 * call. Release returned LutRecord JSON or error with lumasway_string_free. */
char *lumasway_session_import_film(const LumaSwaySession *session, const char *id, char **err_out);
/* Import a display LUT into the open project and return LutRecord JSON. */
char *lumasway_session_import_lut(
    LumaSwaySession *session,
    const char *cube_path,
    const char *name_or_null,
    char **err_out
);

/* Optional background preparation for long editable projects. */
bool lumasway_session_prepare_edit_history(const LumaSwaySession *session);

/* Validate and optionally apply an EditPlan JSON with 0..1 strength; returns ApplyResult JSON. */
char *lumasway_session_apply_plan_json(
    LumaSwaySession *session,
    const char *plan_json,
    double strength,
    bool dry_run,
    char **err_out
);

/* Compute a blended preview EditRecipe JSON from a staged EditPlan + strength without writing. */
/* Both checks are synchronous, read-only, and not cancellable. Inputs borrowed
 * until return. Free non-null UTF-8 JSON result or error with lumasway_string_free.
 * Style uses the current revision, a UTF-8 request, 512 px sRGB previews and
 * normalized strengths/ratios. Mask input is len contiguous coverage bytes
 * (0 excluded .. 255 included), no row padding, at most 64 million samples. */
char *lumasway_session_style_review_json(
    const LumaSwaySession *session, const char *request_json, char **err_out
);
char *lumasway_mask_quality_json(const uint8_t *coverage, size_t len, char **err_out);

/* Read-only, revision-bound effective proposal measurements. */
char *lumasway_session_review_plan_json(
    const LumaSwaySession *session, const char *request_json, char **err_out
);

char *lumasway_session_preview_plan_recipe_json(
    const LumaSwaySession *session,
    const char *plan_json,
    double strength,
    char **err_out
);

/* Undo / Redo; returns updated ProjectInspect JSON. */
char *lumasway_session_undo(LumaSwaySession *session, char **err_out);
char *lumasway_session_redo(LumaSwaySession *session, char **err_out);

/* Offline feedback only. The engine checks again before planning. */
bool lumasway_photo_edit_allowed(const char *prompt, const char *model);

/* Propose an EditPlan. PHOTO_EDITS_ONLY in err_out distinguishes the
   photo-editing policy from other refusals (CLI exit code 8). */
char *lumasway_session_ai_plan_json(
    const LumaSwaySession *session,
    const char *request_json,
    char **err_out
);

/* Uses CLI exit codes and an optional HTTP status. Provider error bodies are omitted. */
typedef struct {
    int32_t exit_code;
    uint16_t http_status;
} LumaSwayAiFailure;

typedef void (*LumaSwayAiTokenCallback)(void *context, const uint8_t *utf8_bytes, size_t len);

char *lumasway_session_ai_plan_with_status_json(
    const LumaSwaySession *session,
    const char *request_json,
    LumaSwayAiFailure *failure_out,
    char **err_out
);

char *lumasway_session_ai_plan_streaming_json(
    const LumaSwaySession *session,
    const char *request_json,
    void *token_context,
    LumaSwayAiTokenCallback on_token,
    LumaSwayAiFailure *failure_out,
    char **err_out
);
char *lumasway_session_ai_plan_streaming_with_credential_json(
    const LumaSwaySession *session,
    const char *request_json,
    void *token_context,
    LumaSwayAiTokenCallback on_token,
    LumaSwayAiFailure *failure_out,
    char **err_out,
    LumaSwayCredential credential
);

/* Full-resolution export (format: "jpeg"|"png"|"png16"|"tiff16"|"tiff32"|"webp", color_space: "srgb"|"display-p3"). */
char *lumasway_session_export_json(
    const LumaSwaySession *session,
    const char *out_path,
    const char *format,
    const char *color_space,
    uint8_t quality,
    uint32_t max_edge,
    char **err_out
);

/* The callback runs on the calling thread. The caller owns and discards any partial file. */
typedef bool (*LumaSwayExportCancelled)(void *context);
char *lumasway_session_export_json_cancellable(
    const LumaSwaySession *session,
    const char *out_path,
    const char *format,
    const char *color_space,
    uint8_t quality,
    uint32_t max_edge,
    void *context,
    LumaSwayExportCancelled cancelled,
    char **err_out
);

/* verification: 0 quick, 1 standard, 2 strict */
char *lumasway_session_export_checked(const LumaSwaySession *, const char *, const char *, const char *, uint8_t, uint32_t, uint8_t, void *, LumaSwayExportCancelled, char **);
char *lumasway_session_current_mask(const LumaSwaySession *, uint32_t, uint32_t, uint8_t *, char **);
char *lumasway_paint_mask(uint32_t, uint32_t, const uint8_t *, uint8_t *, const char *, char **);
char *lumasway_session_export_cube(const LumaSwaySession *, const char *, uint32_t, float, char **);

/* Batch SD card / folder ingest, deterministic non-LLM visual grouping, and batch copy. */
/* Local grid preview only. Borrow the first 1..16777216 bytes of a camera
 * file until return. A complete candidate has byte offset and byte length in
 * this same input. Length 0 means no usable range, invalid input or panic.
 * No file I/O, retained pointer, allocation to free, callback or cancellation.
 * Check the decoded size and orientation. Never use this to identify or edit RAW. */
typedef struct LumaSwayJpegRange {
    size_t offset;
    size_t len;
} LumaSwayJpegRange;
LumaSwayJpegRange lumasway_ingest_embedded_jpeg_range(const uint8_t *prefix, size_t len);

/* Progress counts processed photos, including skips and failures. Each RAW+JPEG pair
 * counts once. The callback may run on worker threads. Calls are serialized and the
 * context must stay valid until the function returns. Check the result for success. */
typedef void (*LumaSwayIngestProgress)(void *context, size_t processed, size_t total);
char *lumasway_ingest_scan_json(
    const char *request_json,
    char **err_out
);
char *lumasway_ingest_scan_json_with_progress(
    const char *request_json,
    void *context,
    LumaSwayIngestProgress progress,
    char **err_out
);
/* Optional clockAnchors: [fixed ID, moving ID] or [] to reset. Offsets in ms, memory only. */
char *lumasway_ingest_regroup_json(
    const char *request_json,
    char **err_out
);
/* Plan without writing. Apply and undo require confirmation. Inspect individual row statuses. */
char *lumasway_snapshot_json(const char *request_json, bool confirm, char **err_out);
char *lumasway_batch_export_json(const char *request_json, bool confirm, char **err_out);
char *lumasway_session_probe_json(const LumaSwaySession *session, const char *request_json, char **err_out);
char *lumasway_series_json(const char *request_json, bool confirm, char **err_out);
char *lumasway_ingest_review_json(
    const char *request_json,
    char **err_out
);
char *lumasway_ingest_analyze_items_json(
    const char *request_json,
    char **err_out
);
char *lumasway_ingest_copy_json(
    const char *request_json,
    char **err_out
);
char *lumasway_ingest_copy_json_with_progress(
    const char *request_json,
    void *context,
    LumaSwayIngestProgress progress,
    char **err_out
);

/* Memory release helpers. */
void lumasway_string_free(char *ptr);
void lumasway_buffer_free(LumaSwayRgbaBuffer buf);

#ifdef __cplusplus
}
#endif

#endif /* LUMASWAY_FFI_H */
