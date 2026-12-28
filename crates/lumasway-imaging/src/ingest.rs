//! Batch SD card / folder ingest, deterministic non-LLM visual fingerprinting,
//! chronological + content-aware photo grouping, and non-destructive batch copy (L1).
//!
//! Strictly zero-LLM and zero-network:
//! - Scanning & RAW+JPEG same-stem pairing
//! - Pure-Rust fast EXIF capture-time & shooting telemetry extraction (`kamadak-exif`)
//! - Fast RAW embedded-JPEG preview extraction (TIFF/EXIF IFD, Canon CR3 PRVW, Fujifilm RAF)
//! - Multi-cue classical visual fingerprinting:
//!   1. 64-bit 2D DCT-II perceptual hash (`pHash`)
//!   2. 64-bit bidirectional gradient difference hash (`dHash`)
//!   3. 4x4 spatial perceptual Lab color grid (48-D, L2-normalized cosine similarity)
//!   4. 24-bin chroma-weighted hue + luminance histogram (L1-normalized intersection)
//! - Center-weighted Tenengrad + Laplacian sharpness and exposure balance scoring
//! - Chronological sequence-preserving hybrid clustering with Platt/Cooper adaptive log-time-gap
//! - Non-destructive batch copy with layout templates, RAW+JPEG co-copy, SHA-256 incremental
//!   duplicate skip, optional XMP sidecars, and `lumasway-cull.json` manifest export.

mod xmp;
pub mod review;

use crate::maker_note::CameraReleaseMode;
use crate::photo_metadata::read_photo_exif;
use crate::{ImagingError, is_raw_extension};
use image::imageops::FilterType;
use image::{DynamicImage, GenericImageView, ImageFormat, ImageReader, RgbImage};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap};
use std::f32::consts::PI;
use std::fs::{self, File};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::UNIX_EPOCH;

const RASTER_PHOTO_EXTENSIONS: &[&str] = &[
    "jpg", "jpeg", "png", "tif", "tiff", "webp", "bmp", "qoi", "heic", "heif", "hif", "avif",
    "jxl",
];

const COMPANION_JPEG_EXTENSIONS: &[&str] = &["jpg", "jpeg", "heic", "heif", "hif"];

/// Maximum edge used for lightweight non-LLM visual fingerprinting.
const FINGERPRINT_MAX_EDGE: u32 = 256;

/// Higher analysis edge used specifically for focus/sharpness scoring so mild focus misses
/// inside rapid bursts remain clearly distinguishable from tack-sharp frames.
const SHARPNESS_MAX_EDGE: u32 = 512;

/// Analysis edge used for localized focus-ROI, 6x6 sharpness grid, directional blur,
/// and 16x16 saliency triage.
const TRIAGE_ANALYSIS_MAX_EDGE: u32 = 1024;

/// Maximum embedded JPEG bytes we will inspect when extracting a preview from a RAW file.
const MAX_EMBEDDED_PREVIEW_BYTES: usize = 24 * 1024 * 1024;

/// Upper bound on the part of a camera file read for fast review.
pub const PREVIEW_PREFIX_LIMIT: usize = 16 * 1024 * 1024;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum GroupingPreset {
    BurstSessions,
    Tight,
    #[default]
    Balanced,
    Broad,
    Custom,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupingOptions {
    #[serde(default)]
    pub preset: GroupingPreset,
    /// Hard maximum capture-time gap (seconds) before starting a new group.
    #[serde(default = "default_max_time_gap")]
    pub max_time_gap_secs: f64,
    /// Tight burst window (seconds) where visual similarity threshold is relaxed.
    #[serde(default = "default_burst_time_gap")]
    pub burst_time_gap_secs: f64,
    /// Visual content similarity threshold in `[0.35, 0.96]`.
    #[serde(default = "default_similarity_threshold")]
    pub similarity_threshold: f32,
    /// Enable Platt/Cooper adaptive log-time-gap boundary detection.
    #[serde(default = "default_true")]
    pub adaptive_time_gap: bool,
    /// Detect rapid exposure-bracket sequences (similar framing, changing luminance).
    #[serde(default = "default_true")]
    pub detect_brackets: bool,
    /// Strict chronological shooting order (adjacent items stay ordered).
    #[serde(default = "default_true")]
    pub preserve_shooting_order: bool,
    /// Honor hardware camera burst sequence numbers (e.g. Sony A7C II `0xB04A` / `0xB049`)
    /// as hard group boundaries so every shutter press forms its own burst group.
    #[serde(default)]
    pub respect_camera_burst_sequences: bool,
}

fn default_max_time_gap() -> f64 {
    120.0
}
fn default_burst_time_gap() -> f64 {
    3.0
}
fn default_similarity_threshold() -> f32 {
    0.64
}
fn default_true() -> bool {
    true
}

impl Default for GroupingOptions {
    fn default() -> Self {
        Self::from_preset(GroupingPreset::Balanced)
    }
}

impl GroupingOptions {
    pub fn from_preset(preset: GroupingPreset) -> Self {
        match preset {
            GroupingPreset::BurstSessions => Self {
                preset: GroupingPreset::BurstSessions,
                max_time_gap_secs: 4.0,
                burst_time_gap_secs: 1.2,
                similarity_threshold: 0.80,
                adaptive_time_gap: true,
                detect_brackets: true,
                preserve_shooting_order: true,
                respect_camera_burst_sequences: true,
            },
            GroupingPreset::Tight => Self {
                preset: GroupingPreset::Tight,
                max_time_gap_secs: 15.0,
                burst_time_gap_secs: 2.0,
                similarity_threshold: 0.76,
                adaptive_time_gap: true,
                detect_brackets: true,
                preserve_shooting_order: true,
                respect_camera_burst_sequences: true,
            },
            GroupingPreset::Balanced | GroupingPreset::Custom => Self {
                preset,
                max_time_gap_secs: 120.0,
                burst_time_gap_secs: 3.0,
                similarity_threshold: 0.64,
                adaptive_time_gap: true,
                detect_brackets: true,
                preserve_shooting_order: true,
                respect_camera_burst_sequences: false,
            },
            GroupingPreset::Broad => Self {
                preset: GroupingPreset::Broad,
                max_time_gap_secs: 600.0,
                burst_time_gap_secs: 5.0,
                similarity_threshold: 0.52,
                adaptive_time_gap: false,
                detect_brackets: true,
                preserve_shooting_order: true,
                respect_camera_burst_sequences: false,
            },
        }
    }

    pub fn normalized(&self) -> Self {
        let mut out = self.clone();
        out.max_time_gap_secs = out.max_time_gap_secs.clamp(1.0, 86_400.0);
        out.burst_time_gap_secs = out
            .burst_time_gap_secs
            .clamp(0.5, out.max_time_gap_secs.min(30.0));
        out.similarity_threshold = out.similarity_threshold.clamp(0.35, 0.96);
        out
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanOptions {
    #[serde(default = "default_true")]
    pub recursive: bool,
    #[serde(default = "default_true")]
    pub pair_raw_jpeg: bool,
    /// Skip image decoding, visual fingerprinting, and pixel quality triage during the initial
    /// scan so hundreds of photos open and burst-group in milliseconds; call
    /// `analyze_items_visual_batch` in the background afterwards.
    #[serde(default)]
    pub metadata_only: bool,
    /// Opt-in full reads of equal-size components, even during metadata-only scans.
    #[serde(default)]
    pub find_duplicates: bool,
    #[serde(default)]
    pub grouping: GroupingOptions,
}

impl Default for ScanOptions {
    fn default() -> Self {
        Self {
            recursive: true,
            pair_raw_jpeg: true,
            metadata_only: false,
            find_duplicates: false,
            grouping: GroupingOptions::default(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisualFingerprint {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub evidence: Option<review::Evidence>,
    pub phash: u64,
    pub dhash: u64,
    pub spatial_lab: Vec<f32>,
    pub color_hist: Vec<f32>,
    pub sharpness_score: f32,
    pub exposure_score: f32,
    pub technical_score: f32,
    pub mean_luma: f32,
    pub highlight_clip_pct: f32,
    pub shadow_clip_pct: f32,
    pub aspect_ratio: f32,
    pub is_portrait: bool,
    pub fingerprint_source: String,
    pub has_visual_features: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum QualityIssueKind {
    OutOfFocus,
    MotionBlur,
    UnclearSubject,
    ExposureIssue,
    PossibleClosedEyes,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum IssueSeverity {
    Warning,
    Critical,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QualityIssue {
    pub kind: QualityIssueKind,
    pub severity: IssueSeverity,
    pub confidence: f32,
    pub reason_zh: String,
    pub reason_en: String,
    pub source: String,
}

fn unknown_triage() -> QualityTriage {
    QualityTriage {
        analysis_source: "unknown-rescan-required".into(),
        ..Default::default()
    }
}

fn default_rust_core_source() -> String {
    "rust-core".into()
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum FocusExposureSource {
    CameraAf,
    Saliency,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FocusExposure {
    pub source: FocusExposureSource,
    pub highlight_clip_pct: f32,
    pub shadow_clip_pct: f32,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EyeDetail {
    /// Local sharpness (0..100) of the eye used for inspection.
    pub sharpness: f32,
    /// Eyelid height divided by width for each eye, when both can be measured.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub openness: Option<[f32; 2]>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QualityTriage {
    /// Sharpness (0..100) measured at camera AF lock ROI or salient subject ROI.
    pub focus_roi_sharpness: f32,
    /// Peak sharpness cell (0..100) across the 6x6 spatial grid.
    pub max_grid_sharpness: f32,
    /// Median sharpness (0..100) across the 6x6 spatial grid (background reference).
    pub median_grid_sharpness: f32,
    /// Ratio of `focus_roi_sharpness` to the best frame in the same group (`0..1+`).
    #[serde(default)]
    pub group_relative_sharpness: Option<f32>,
    /// Directional / motion-blur risk score (`0..100`, higher = blurrier).
    pub motion_blur_score: f32,
    /// Subject clarity & prominence score (`0..100`, higher = clearer subject).
    pub subject_clarity_score: f32,
    /// Normalized subject bounding box `[x, y, w, h]` in `[0, 1]` (top-left origin).
    #[serde(default)]
    pub subject_box_norm: Option<[f32; 4]>,
    /// Primary focus-check point `[x, y]` in `[0, 1]` (Sony AF point -> Vision eye/face -> salient peak).
    #[serde(default)]
    pub inspect_point_norm: Option<[f32; 2]>,
    /// Detected eye center in oriented preview coordinates, independent of the camera AF point.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eye_point_norm: Option<[f32; 2]>,
    /// Primary face eye measurement, supplied by platform Vision when available.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eye_detail: Option<EyeDetail>,
    /// Near-white/near-black preview pixels in the Rust AF or salient region.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub focus_exposure: Option<FocusExposure>,
    /// Shallow-DOF bokeh protection active (sharp subject on softly blurred background).
    #[serde(default)]
    pub shallow_dof_protected: bool,
    /// Detected human face count (populated by platform Vision refinement when available).
    #[serde(default)]
    pub face_count: Option<u32>,
    /// Detected preliminary quality issues (empty = passed initial screening).
    #[serde(default)]
    pub issues: Vec<QualityIssue>,
    /// Highest severity among `issues`, if any.
    #[serde(default)]
    pub max_severity: Option<IssueSeverity>,
    /// Provenance (`"rust-core"` or `"rust-core+apple-vision"`).
    #[serde(default)]
    pub analysis_source: String,
}

impl Default for QualityTriage {
    fn default() -> Self {
        Self {
            focus_roi_sharpness: 50.0,
            max_grid_sharpness: 50.0,
            median_grid_sharpness: 50.0,
            group_relative_sharpness: None,
            motion_blur_score: 0.0,
            subject_clarity_score: 50.0,
            subject_box_norm: None,
            inspect_point_norm: None,
            eye_point_norm: None,
            eye_detail: None,
            focus_exposure: None,
            shallow_dof_protected: false,
            face_count: None,
            issues: Vec::new(),
            max_severity: None,
            analysis_source: default_rust_core_source(),
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IngestPhotoMetadata {
    pub capture_time_iso: Option<String>,
    pub capture_epoch_ms: Option<i64>,
    /// Effective time minus original EXIF time. Absent on untouched catalogs.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub clock_offset_ms: Option<i64>,
    pub time_source: String,
    pub camera_make: Option<String>,
    pub camera_model: Option<String>,
    pub lens_model: Option<String>,
    pub focal_length_mm: Option<f32>,
    pub f_number: Option<f32>,
    pub exposure_time: Option<String>,
    #[serde(default)]
    pub exposure_time_secs: Option<f32>,
    #[serde(default)]
    pub exposure_bias_ev: Option<f32>,
    pub iso: Option<u32>,
    pub width: Option<u32>,
    pub height: Option<u32>,
    #[serde(default)]
    pub orientation: Option<u16>,
    #[serde(default)]
    pub release_mode: Option<CameraReleaseMode>,
    #[serde(default)]
    pub burst_sequence_number: Option<u32>,
    #[serde(default)]
    pub burst_id: Option<String>,
    #[serde(default)]
    pub focus_point_norm: Option<[f32; 2]>,
    #[serde(default)]
    pub maker_note_vendor: Option<String>,
    // EXIF codes remain numeric so clients can localize them without parsing a label.
    pub metering_mode: Option<u16>,
    pub sony_metering_mode: Option<u16>,
    pub exposure_program: Option<u16>,
    pub exposure_mode: Option<u16>,
    pub white_balance: Option<u16>,
    pub light_source: Option<u16>,
    pub flash: Option<u16>,
    pub color_space: Option<u16>,
    pub scene_capture_type: Option<u16>,
    pub sensing_method: Option<u16>,
    pub focal_length_35mm: Option<u16>,
    pub lens_make: Option<String>,
    pub offset_time: Option<String>,
    pub subject_distance_m: Option<f32>,
    pub digital_zoom_ratio: Option<f32>,
    pub focus_mode: Option<String>,
    pub focus_point_source: Option<String>,
    /// Unrotated reference image used for AF coordinates, not the size of an AF box.
    pub focus_frame_size: Option<[u32; 2]>,
    /// EXIF SubjectArea / SubjectLocation in unrotated pixels. Not an AF point.
    pub subject_area: Option<Vec<u16>>,
    /// Center of the EXIF subject in display-oriented normalized coordinates.
    pub subject_point_norm: Option<[f32; 2]>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IngestPhotoItem {
    pub id: String,
    pub primary_path: String,
    pub companion_path: Option<String>,
    pub display_name: String,
    pub stem: String,
    pub extension: String,
    pub is_raw: bool,
    pub is_raw_jpeg_pair: bool,
    pub total_bytes: u64,
    pub sequence_number: Option<u64>,
    pub metadata: IngestPhotoMetadata,
    pub fingerprint: VisualFingerprint,
    #[serde(default = "unknown_triage")]
    pub triage: QualityTriage,
    /// Optional on-device scene classification. An empty list means no reliable match.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub scenes: Option<Vec<String>>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum GroupKind {
    Burst,
    Bracket,
    Similar,
    Single,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhotoGroup {
    pub id: String,
    pub index: usize,
    pub kind: GroupKind,
    pub label_zh: String,
    pub label_en: String,
    pub reason_zh: String,
    pub reason_en: String,
    pub item_ids: Vec<String>,
    pub recommended_cover_id: String,
    pub start_time_iso: Option<String>,
    pub end_time_iso: Option<String>,
    pub duration_secs: f64,
    pub avg_similarity: f32,
    pub camera_summary: Option<String>,
    /// Hardware or timing source for burst groups (`"sony-sequence"`, `"burst-id"`, `"timing-burst"`).
    #[serde(default)]
    pub burst_source: Option<String>,
    /// Approximate frames-per-second for burst groups when duration > 0.
    #[serde(default)]
    pub approx_fps: Option<f32>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IngestSummary {
    pub total_files_found: usize,
    pub total_items: usize,
    pub raw_jpeg_pairs: usize,
    pub raw_items: usize,
    pub raster_items: usize,
    pub visual_fingerprinted_items: usize,
    pub metadata_only_items: usize,
    pub total_bytes: u64,
    pub group_count: usize,
    pub burst_group_count: usize,
    pub bracket_group_count: usize,
    pub similar_group_count: usize,
    pub single_group_count: usize,
    pub has_dcim_structure: bool,
    #[serde(default)]
    pub camera_burst_items: usize,
    #[serde(default)]
    pub flagged_issue_items: usize,
    #[serde(default)]
    pub out_of_focus_items: usize,
    #[serde(default)]
    pub motion_blur_items: usize,
    #[serde(default)]
    pub unclear_subject_items: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IngestCatalog {
    pub schema_version: String,
    pub source_dir: String,
    pub grouping: GroupingOptions,
    pub summary: IngestSummary,
    pub items: Vec<IngestPhotoItem>,
    pub groups: Vec<PhotoGroup>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duplicate_check: Option<DuplicateCheck>,
    pub elapsed_ms: u64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum CullFlag {
    #[default]
    Unflagged,
    Picked,
    Rejected,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum ColorLabel {
    #[default]
    None,
    Red,
    Yellow,
    Green,
    Blue,
    Purple,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct CullDecision {
    pub item_id: String,
    #[serde(default)]
    pub flag: CullFlag,
    #[serde(default)]
    pub rating: u8,
    #[serde(default)]
    pub color_label: ColorLabel,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum ImportLayout {
    Flat,
    ByDate,
    ByGroup,
    #[default]
    ByDateAndGroup,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "kebab-case")]
pub enum ImportScope {
    #[default]
    PickedOnly,
    Unrejected,
    All,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchCopyRequest {
    pub destination_dir: String,
    #[serde(default)]
    pub layout: ImportLayout,
    #[serde(default)]
    pub scope: ImportScope,
    #[serde(default = "default_true")]
    pub skip_existing: bool,
    #[serde(default = "default_true")]
    pub write_xmp_sidecars: bool,
    #[serde(default = "default_true")]
    pub write_cull_manifest: bool,
    /// Record only original file paths in the manifest without copying photo files to disk.
    #[serde(default)]
    pub reference_only: bool,
    #[serde(default)]
    pub dry_run: bool,
    pub catalog: IngestCatalog,
    #[serde(default)]
    pub decisions: Vec<CullDecision>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CopiedItemRecord {
    pub item_id: String,
    pub group_id: String,
    pub source_primary: String,
    pub dest_primary: String,
    pub source_companion: Option<String>,
    pub dest_companion: Option<String>,
    pub xmp_path: Option<String>,
    pub status: String,
    pub bytes_copied: u64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatchCopyReport {
    pub destination_dir: String,
    pub dry_run: bool,
    pub selected_items: usize,
    pub copied_files: usize,
    pub skipped_existing_files: usize,
    pub failed_files: usize,
    pub xmp_written: usize,
    pub total_bytes_copied: u64,
    pub manifest_path: Option<String>,
    pub records: Vec<CopiedItemRecord>,
    pub errors: Vec<String>,
}

pub fn is_supported_photo_path(path: &Path) -> bool {
    let Some(ext) = path.extension().and_then(|e| e.to_str()) else {
        return false;
    };
    is_raw_extension(path)
        || RASTER_PHOTO_EXTENSIONS
            .iter()
            .any(|candidate| candidate.eq_ignore_ascii_case(ext))
}

fn is_companion_jpeg(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|ext| {
            COMPANION_JPEG_EXTENSIONS
                .iter()
                .any(|candidate| candidate.eq_ignore_ascii_case(ext))
        })
}

fn should_skip_entry_name(name: &str) -> bool {
    name.starts_with('.')
        || name.eq_ignore_ascii_case(".Trashes")
        || name.eq_ignore_ascii_case(".Spotlight-V100")
        || name.eq_ignore_ascii_case(".fseventsd")
        || name.eq_ignore_ascii_case("__MACOSX")
        || name.eq_ignore_ascii_case("System Volume Information")
}

#[derive(Clone, Debug)]
struct DiscoveredPair {
    primary: PathBuf,
    companion: Option<PathBuf>,
    is_raw: bool,
}

fn collect_photo_files(root: &Path, recursive: bool, out: &mut Vec<PathBuf>) -> Result<(), ImagingError> {
    let entries = fs::read_dir(root).map_err(|source| ImagingError::Io {
        path: root.display().to_string(),
        source,
    })?;
    let mut dirs = Vec::new();
    for entry in entries.flatten() {
        let name = entry.file_name();
        let name_str = name.to_string_lossy();
        if should_skip_entry_name(&name_str) {
            continue;
        }
        let path = entry.path();
        let Ok(file_type) = entry.file_type() else {
            continue;
        };
        if file_type.is_dir() {
            if recursive {
                dirs.push(path);
            }
        } else if file_type.is_file() && is_supported_photo_path(&path) {
            out.push(path);
        }
    }
    dirs.sort();
    for dir in dirs {
        let _ = collect_photo_files(&dir, recursive, out);
    }
    Ok(())
}

fn build_discovered_pairs(files: &[PathBuf], pair_raw_jpeg: bool) -> (Vec<DiscoveredPair>, usize) {
    if !pair_raw_jpeg {
        let pairs = files
            .iter()
            .map(|p| DiscoveredPair {
                primary: p.clone(),
                companion: None,
                is_raw: is_raw_extension(p),
            })
            .collect();
        return (pairs, 0);
    }

    // Group files in the same directory with the same case-insensitive stem.
    let mut buckets: BTreeMap<(PathBuf, String), Vec<PathBuf>> = BTreeMap::new();
    for path in files {
        let parent = path.parent().unwrap_or_else(|| Path::new("")).to_path_buf();
        let stem = path
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        buckets.entry((parent, stem)).or_default().push(path.clone());
    }

    let mut out = Vec::with_capacity(files.len());
    let mut pair_count = 0usize;

    for (_, mut group) in buckets {
        group.sort();
        let raw_idx = group.iter().position(|p| is_raw_extension(p));
        let jpg_idx = group.iter().position(|p| is_companion_jpeg(p));

        if let (Some(ri), Some(ji)) = (raw_idx, jpg_idx)
            && ri != ji
        {
            pair_count += 1;
            out.push(DiscoveredPair {
                primary: group[ri].clone(),
                companion: Some(group[ji].clone()),
                is_raw: true,
            });
            for (idx, extra) in group.into_iter().enumerate() {
                if idx != ri && idx != ji {
                    out.push(DiscoveredPair {
                        is_raw: is_raw_extension(&extra),
                        primary: extra,
                        companion: None,
                    });
                }
            }
        } else {
            for path in group {
                out.push(DiscoveredPair {
                    is_raw: is_raw_extension(&path),
                    primary: path,
                    companion: None,
                });
            }
        }
    }

    (out, pair_count)
}

/// Receives (processed photos, total photos) after pairing/filtering. Calls are serialized,
/// but parallel scans can report from worker threads. A RAW+JPEG pair counts as one photo.
pub type IngestProgress<'a> = &'a (dyn Fn(usize, usize) + Sync + 'a);

/// Scan an SD card or folder, extract EXIF shooting order & classical non-LLM visual fingerprints
/// in parallel, and produce preliminary chronological + content-aware photo groups.
pub fn scan_and_group_directory(
    source_dir: &Path,
    options: &ScanOptions,
) -> Result<IngestCatalog, ImagingError> {
    scan_and_group_directory_with_progress(source_dir, options, None, None)
}

/// Progress covers metadata/visual reads. Sorting and grouping follow the final read.
/// An explicit list limits discovery and pairing to those files directly in `source_dir`.
/// Even an empty selection bypasses directory enumeration.
pub fn scan_and_group_directory_with_progress(
    source_dir: &Path,
    options: &ScanOptions,
    selected_files: Option<Vec<PathBuf>>,
    progress: Option<IngestProgress<'_>>,
) -> Result<IngestCatalog, ImagingError> {
    let started = std::time::Instant::now();
    // A sandbox can grant access to individual files without granting access
    // to their parent. In that case source_dir is only a grouping key.
    if selected_files.is_none() && !source_dir.is_dir() {
        return Err(ImagingError::Io {
            path: source_dir.display().to_string(),
            source: std::io::Error::new(std::io::ErrorKind::NotFound, "source is not a directory"),
        });
    }

    let dcim_dir = source_dir.join("DCIM");
    let has_dcim_child = selected_files.is_none() && dcim_dir.is_dir();
    let has_dcim_structure = has_dcim_child
        || source_dir
            .file_name()
            .and_then(|n| n.to_str())
            .is_some_and(|n| n.eq_ignore_ascii_case("DCIM"));

    let mut files = if let Some(mut paths) = selected_files {
        paths.retain(|path| {
            path.parent() == Some(source_dir)
                && is_supported_photo_path(path)
                && path.symlink_metadata().is_ok_and(|m| m.is_file())
        });
        paths
    } else {
        let mut files = Vec::new();
        // Prefer DCIM and top-level photos on a card. Fall back to recursion if both are empty.
        if has_dcim_child && options.recursive {
            collect_photo_files(&dcim_dir, true, &mut files)?;
            collect_photo_files(source_dir, false, &mut files)?;
            if files.is_empty() {
                collect_photo_files(source_dir, true, &mut files)?;
            }
        } else {
            collect_photo_files(source_dir, options.recursive, &mut files)?;
        }
        files
    };
    files.sort();
    files.dedup();

    let total_files_found = files.len();
    let (pairs, raw_jpeg_pairs) = build_discovered_pairs(&files, options.pair_raw_jpeg);

    let metadata_only = options.metadata_only;
    let total = pairs.len();
    let completed = std::sync::Mutex::new(0usize);
    if let Some(report) = progress {
        report(0, total);
    }
    let mut items: Vec<IngestPhotoItem> = pairs
        .par_iter()
        .map(|pair| {
            let item = analyze_discovered_pair(pair, metadata_only);
            if let Some(report) = progress {
                // Keep the increment and notification together so counts cannot arrive out of order.
                let mut count = completed.lock().unwrap();
                *count += 1;
                report(*count, total);
            }
            item
        })
        .collect();

    // Deterministic shooting-order sort:
    // 1. Capture epoch milliseconds (EXIF DateTimeOriginal + SubSec -> mtime fallback)
    // 2. Numeric sequence extracted from filename (monotonic across bursts within same second)
    // 3. Hardware burst sequence number fallback (when filenames lack numeric counters)
    // 4. Case-insensitive display name, then full path
    chronological_sort(&mut items);

    // Assign stable sequential IDs after chronological sorting.
    for (idx, item) in items.iter_mut().enumerate() {
        item.id = format!("photo-{:05}", idx + 1);
    }

    let duplicate_check = options.find_duplicates.then(|| check_file_copies(&items));
    let grouping = options.grouping.normalized();
    let mut groups = group_analyzed_items(&items, &grouping);
    apply_group_triage_and_cover_pass(&mut items, &mut groups);
    let summary = build_summary(
        total_files_found,
        raw_jpeg_pairs,
        has_dcim_structure,
        &items,
        &groups,
    );

    Ok(IngestCatalog {
        schema_version: "lumasway-ingest/v1".into(),
        duplicate_check,
        source_dir: source_dir.display().to_string(),
        grouping,
        summary,
        items,
        groups,
        elapsed_ms: started.elapsed().as_millis() as u64,
    })
}

fn chronological_sort(items: &mut [IngestPhotoItem]) {
    items.sort_by(|a, b| {
        let ta = a.metadata.capture_epoch_ms.unwrap_or(i64::MAX);
        let tb = b.metadata.capture_epoch_ms.unwrap_or(i64::MAX);
        ta.cmp(&tb)
            .then_with(|| a.sequence_number.cmp(&b.sequence_number))
            .then_with(|| {
                a.metadata
                    .burst_sequence_number
                    .cmp(&b.metadata.burst_sequence_number)
            })
            .then_with(|| {
                a.display_name
                    .to_ascii_lowercase()
                    .cmp(&b.display_name.to_ascii_lowercase())
            })
            .then_with(|| a.primary_path.cmp(&b.primary_path))
    });
}

/// Align all EXIF timestamps from the second make/model to the first anchor.
/// An empty pair restores camera time. No file access, ID changes or cumulative shifts.
pub fn align_clocks(
    catalog: &IngestCatalog,
    options: &GroupingOptions,
    anchors: &[String],
) -> Result<IngestCatalog, String> {
    let original = |m: &IngestPhotoMetadata| {
        m.capture_epoch_ms?.checked_sub(m.clock_offset_ms.unwrap_or_default())
    };
    let camera = |m: &IngestPhotoMetadata| {
        if !m.time_source.starts_with("exif-") || m.capture_epoch_ms.is_none() {
            return None;
        }
        let model = m.camera_model.as_deref()?.trim();
        (!model.is_empty()).then(|| (m.camera_make.clone().unwrap_or_default(), model.to_owned()))
    };
    let anchor = |id: &str| {
        let mut found = catalog.items.iter().filter(|item| item.id == id);
        let m = &found.next().ok_or("Unknown clock anchor")?.metadata;
        if found.next().is_some() {
            return Err("Ambiguous clock anchor");
        }
        Ok((camera(m).ok_or("Choose a camera model with EXIF time")?,
            original(m).ok_or("Invalid capture time")?))
    };
    let shift = match anchors {
        [] => None,
        [fixed, moving] => {
            let (first, a) = anchor(fixed)?;
            let (second, b) = anchor(moving)?;
            if first == second {
                return Err("Choose two distinct camera models".into());
            }
            let delta = a.checked_sub(b).ok_or("Clock offset overflow")?;
            Some((second, delta))
        }
        _ => return Err("Supply exactly two photo IDs or reset with an empty list".into()),
    };
    let mut result = catalog.clone();
    for item in &mut result.items {
        let m = &mut item.metadata;
        let next = shift.as_ref().and_then(|(model, delta)| {
            (camera(m).as_ref() == Some(model) && *delta != 0).then_some(*delta)
        });
        if next.is_none() && m.clock_offset_ms.is_none() { continue; }
        let time = original(m).and_then(|value| value.checked_add(next.unwrap_or_default()))
            .filter(|v| (-62_135_596_800_000..=253_402_300_799_999).contains(v))
            .ok_or("Clock correction outside supported dates")?;
        m.clock_offset_ms = next;
        m.capture_epoch_ms = Some(time);
        m.capture_time_iso = Some(format_epoch_ms_iso(time));
    }
    chronological_sort(&mut result.items);
    result.grouping = options.normalized();
    result.groups = group_analyzed_items(&result.items, &result.grouping);
    refresh_catalog_review(&mut result);
    Ok(result)
}

/// Instant (<2ms) re-grouping over an already-scanned `IngestCatalog` when the user adjusts
/// presets, time-gap slider, or visual similarity threshold — no disk I/O or image re-decoding!
pub fn regroup_catalog(catalog: &IngestCatalog, options: &GroupingOptions) -> IngestCatalog {
    let started = std::time::Instant::now();
    let grouping = options.normalized();
    let mut updated = catalog.clone();
    updated.groups = group_analyzed_items(&updated.items, &grouping);
    updated.grouping = grouping;
    refresh_catalog_review(&mut updated);
    updated.elapsed_ms = started.elapsed().as_millis() as u64;
    updated
}

/// A catalog supplied by a client is data, never authorization to open its paths.
/// Vision can overwrite Rust measurements and remove issues, so dropping eye fields
/// alone would leave contaminated scores. Require a new scan for those items.
pub fn isolate_model_free_review(catalog: &mut IngestCatalog) {
    for item in &mut catalog.items {
        item.scenes = None;
        let t = &item.triage;
        if t.analysis_source != "rust-core"
            || t.face_count.is_some()
            || t.eye_detail.is_some()
            || t.eye_point_norm.is_some()
            || t.issues.iter().any(|issue| !matches!(issue.source.as_str(),
                "rust-core" | "rust-core-group" | "rust-core-focus-exposure"))
        {
            item.fingerprint = metadata_only_fingerprint(&item.metadata);
            item.triage = unknown_triage();
        }
    }
    refresh_catalog_review(catalog);
}

/// Refresh quality findings and recommendations using cached analysis and the existing groups.
pub fn refresh_catalog_review(catalog: &mut IngestCatalog) {
    apply_group_triage_and_cover_pass(&mut catalog.items, &mut catalog.groups);
    catalog.summary = build_summary(
        catalog.summary.total_files_found,
        catalog.summary.raw_jpeg_pairs,
        catalog.summary.has_dcim_structure,
        &catalog.items,
        &catalog.groups,
    );
}

fn build_summary(
    total_files_found: usize,
    raw_jpeg_pairs: usize,
    has_dcim_structure: bool,
    items: &[IngestPhotoItem],
    groups: &[PhotoGroup],
) -> IngestSummary {
    let raw_items = items.iter().filter(|i| i.is_raw).count();
    let raster_items = items.len().saturating_sub(raw_items);
    let visual_fingerprinted_items = items
        .iter()
        .filter(|i| i.fingerprint.has_visual_features)
        .count();
    let metadata_only_items = items.len().saturating_sub(visual_fingerprinted_items);
    let total_bytes = items.iter().map(|i| i.total_bytes).sum();
    let burst_group_count = groups.iter().filter(|g| g.kind == GroupKind::Burst).count();
    let bracket_group_count = groups.iter().filter(|g| g.kind == GroupKind::Bracket).count();
    let similar_group_count = groups.iter().filter(|g| g.kind == GroupKind::Similar).count();
    let single_group_count = groups.iter().filter(|g| g.kind == GroupKind::Single).count();
    let camera_burst_items = items
        .iter()
        .filter(|i| {
            i.metadata.burst_sequence_number.is_some_and(|n| n > 0)
                || i.metadata.release_mode == Some(CameraReleaseMode::Continuous)
                || i.metadata.burst_id.is_some()
        })
        .count();
    let flagged_issue_items = items.iter().filter(|i| !i.triage.issues.is_empty()).count();
    let out_of_focus_items = items
        .iter()
        .filter(|i| {
            i.triage
                .issues
                .iter()
                .any(|iss| iss.kind == QualityIssueKind::OutOfFocus)
        })
        .count();
    let motion_blur_items = items
        .iter()
        .filter(|i| {
            i.triage
                .issues
                .iter()
                .any(|iss| iss.kind == QualityIssueKind::MotionBlur)
        })
        .count();
    let unclear_subject_items = items
        .iter()
        .filter(|i| {
            i.triage
                .issues
                .iter()
                .any(|iss| iss.kind == QualityIssueKind::UnclearSubject)
        })
        .count();

    IngestSummary {
        total_files_found,
        total_items: items.len(),
        raw_jpeg_pairs,
        raw_items,
        raster_items,
        visual_fingerprinted_items,
        metadata_only_items,
        total_bytes,
        group_count: groups.len(),
        burst_group_count,
        bracket_group_count,
        similar_group_count,
        single_group_count,
        has_dcim_structure,
        camera_burst_items,
        flagged_issue_items,
        out_of_focus_items,
        motion_blur_items,
        unclear_subject_items,
    }
}

/// Incrementally compute visual fingerprints and local quality triage for a batch of items
/// previously scanned with `metadata_only: true`. Runs in parallel via `rayon` so GUI apps can
/// stream chunks in the background without blocking photo browsing or culling.
pub fn analyze_items_visual_batch(items: &[IngestPhotoItem]) -> Vec<IngestPhotoItem> {
    items
        .par_iter()
        .map(|item| {
            if item.fingerprint.has_visual_features {
                return item.clone();
            }
            let pair = DiscoveredPair {
                primary: PathBuf::from(&item.primary_path),
                companion: item.companion_path.as_ref().map(PathBuf::from),
                is_raw: item.is_raw,
            };
            let container_orientation = item
                .metadata
                .orientation
                .and_then(|o| u8::try_from(o).ok())
                .and_then(image::metadata::Orientation::from_exif);
            let (decoded_preview, fp_source) = load_fast_preview_image(&pair, container_orientation);
            let mut updated = item.clone();
            if let Some(img) = decoded_preview {
                if !pair.is_raw && (updated.metadata.width.is_none() || updated.metadata.height.is_none()) {
                    let (w, h) = img.dimensions();
                    updated.metadata.width = Some(w);
                    updated.metadata.height = Some(h);
                }
                let fp = compute_visual_fingerprint(&img, fp_source);
                let tr = compute_quality_triage(&img, &updated.metadata, &fp);
                updated.fingerprint = fp;
                updated.triage = tr;
            }
            updated
        })
        .collect()
}

fn analyze_discovered_pair(pair: &DiscoveredPair, metadata_only: bool) -> IngestPhotoItem {
    let primary_bytes = fs::metadata(&pair.primary).map(|m| m.len()).unwrap_or(0);
    let companion_bytes = pair
        .companion
        .as_ref()
        .and_then(|p| fs::metadata(p).ok())
        .map(|m| m.len())
        .unwrap_or(0);
    let total_bytes = primary_bytes.saturating_add(companion_bytes);

    let stem = pair
        .primary
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("photo")
        .to_string();
    let extension = pair
        .primary
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_uppercase();
    let display_name = match &pair.companion {
        Some(comp) => {
            let c_ext = comp
                .extension()
                .and_then(|s| s.to_str())
                .unwrap_or("JPG")
                .to_ascii_uppercase();
            format!("{stem}.{extension}+{c_ext}")
        }
        None => pair
            .primary
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or(&stem)
            .to_string(),
    };
    let sequence_number = extract_trailing_sequence(&stem);

    // The companion drives the preview. Keep the RAW and JPEG focus coordinates together
    // with their provenance; never carry a point over to a differently oriented frame.
    let mut metadata = if let Some(mut jpeg) = pair.companion.as_deref().and_then(read_photo_exif) {
        if (jpeg.burst_sequence_number.is_none() || jpeg.focus_point_norm.is_none())
            && let Some(raw) = read_photo_exif(&pair.primary)
        {
            jpeg.backfill_from_raw(raw);
        }
        jpeg
    } else {
        read_photo_exif(&pair.primary).unwrap_or_default()
    };
    metadata.fill_file_time(&pair.primary);

    // Load lightweight preview image for zero-LLM visual fingerprinting & local quality triage:
    // Skip entirely during Phase 1 (`metadata_only == true`) so hundreds of photos open in ~150ms.
    let (fingerprint, triage) = if metadata_only {
        (
            metadata_only_fingerprint(&metadata),
            QualityTriage {
                inspect_point_norm: metadata.focus_point_norm,
                ..QualityTriage::default()
            },
        )
    } else {
        let container_orientation = metadata
            .orientation
            .and_then(|o| u8::try_from(o).ok())
            .and_then(image::metadata::Orientation::from_exif);
        let (decoded_preview, fp_source) = load_fast_preview_image(pair, container_orientation);
        match decoded_preview {
            Some(img) => {
                if !pair.is_raw && (metadata.width.is_none() || metadata.height.is_none()) {
                    let (w, h) = img.dimensions();
                    metadata.width = Some(w);
                    metadata.height = Some(h);
                }
                let fp = compute_visual_fingerprint(&img, fp_source);
                let tr = compute_quality_triage(&img, &metadata, &fp);
                (fp, tr)
            }
            None => (
                metadata_only_fingerprint(&metadata),
                QualityTriage {
                    inspect_point_norm: metadata.focus_point_norm,
                    ..QualityTriage::default()
                },
            ),
        }
    };

    IngestPhotoItem {
        id: String::new(),
        primary_path: pair.primary.display().to_string(),
        companion_path: pair.companion.as_ref().map(|p| p.display().to_string()),
        display_name,
        stem,
        extension,
        is_raw: pair.is_raw,
        is_raw_jpeg_pair: pair.companion.is_some(),
        total_bytes,
        sequence_number,
        metadata,
        fingerprint,
        triage,
        scenes: None,
    }
}

fn metadata_only_fingerprint(metadata: &IngestPhotoMetadata) -> VisualFingerprint {
    let (w, h) = match (metadata.width, metadata.height) {
        (Some(w), Some(h)) if matches!(metadata.orientation, Some(5..=8)) => (Some(h), Some(w)),
        other => other,
    };
    VisualFingerprint {
        evidence: None,
        phash: 0,
        dhash: 0,
        spatial_lab: vec![0.0; 48],
        color_hist: vec![0.0; 24],
        sharpness_score: 50.0,
        exposure_score: 50.0,
        technical_score: 50.0,
        mean_luma: 0.5,
        highlight_clip_pct: 0.0,
        shadow_clip_pct: 0.0,
        aspect_ratio: match (w, h) {
            (Some(w), Some(h)) if h > 0 => w as f32 / h as f32,
            _ => 1.5,
        },
        is_portrait: match (w, h) {
            (Some(w), Some(h)) => h > w,
            _ => false,
        },
        fingerprint_source: "metadata-only".into(),
        has_visual_features: false,
    }
}

fn extract_trailing_sequence(stem: &str) -> Option<u64> {
    let digits: String = stem
        .chars()
        .rev()
        .skip_while(|c| !c.is_ascii_digit())
        .take_while(|c| c.is_ascii_digit())
        .collect();
    if digits.is_empty() {
        return None;
    }
    let ordered: String = digits.chars().rev().collect();
    ordered.parse::<u64>().ok()
}

fn load_fast_preview_image(
    pair: &DiscoveredPair,
    container_orientation: Option<image::metadata::Orientation>,
) -> (Option<DynamicImage>, &'static str) {
    // For high-megapixel RAW+JPEG pairs (e.g., 33MP Sony A7C II >4 MiB JPEG), the RAW file's
    // 1616x1080 embedded JPEG preview decodes 6-10x faster than full-resolution companion JPEG!
    if pair.is_raw
        && let Some(companion) = &pair.companion
        && fs::metadata(companion).map(|m| m.len()).unwrap_or(0) > 4 * 1024 * 1024
        && let Some(img) = extract_raw_embedded_preview(&pair.primary, container_orientation)
        && img.width().max(img.height()) >= 640
    {
        return (Some(img), "raw-embedded-preview");
    }

    if let Some(companion) = &pair.companion
        && let Some(img) = decode_lightweight_raster(companion)
    {
        return (Some(img), "companion-jpeg");
    }

    if !pair.is_raw {
        if let Some(img) = decode_lightweight_raster(&pair.primary) {
            return (Some(img), "raster");
        }
        return (None, "metadata-only");
    }

    // RAW file without companion JPEG: extract embedded JPEG preview directly from header/IFDs.
    if let Some(img) = extract_raw_embedded_preview(&pair.primary, container_orientation) {
        return (Some(img), "raw-embedded-preview");
    }
    // Some DNGs/TIFF-based RAWs may decode directly via raster fallback.
    if let Some(img) = decode_lightweight_raster(&pair.primary) {
        return (Some(img), "raw-embedded-preview");
    }
    (None, "metadata-only")
}

fn decode_lightweight_raster(path: &Path) -> Option<DynamicImage> {
    let reader = ImageReader::open(path).ok()?.with_guessed_format().ok()?;
    let mut decoder = reader.into_decoder().ok()?;
    let orientation = image::ImageDecoder::orientation(&mut decoder).ok();
    let mut img = DynamicImage::from_decoder(decoder).ok()?;
    if let Some(ori) = orientation {
        img.apply_orientation(ori);
    }
    Some(img)
}

/// Extract the largest embedded JPEG preview from a RAW container (TIFF/EXIF/DNG/ARW/NEF/CR2,
/// Canon CR3 JPEG track or preview box, or Fujifilm RAF header) in pure Rust without full RAW demosaicing.
fn extract_raw_embedded_preview(
    path: &Path,
    container_orientation: Option<image::metadata::Orientation>,
) -> Option<DynamicImage> {
    let mut file = File::open(path).ok()?;
    let file_len = file.metadata().ok()?.len() as usize;
    if file_len < 64 {
        return None;
    }

    // Read up to 16 MiB header/preview region (most embedded camera JPEGs sit in first 1-8 MiB).
    let read_cap = file_len.min(PREVIEW_PREFIX_LIMIT);
    let mut buf = vec![0u8; read_cap];
    file.read_exact(&mut buf).ok()?;

    // 1. Fujifilm RAF: magic "FUJIFILMCCD-RAW ", big-endian offset @84, length @88.
    if buf.len() >= 96 && &buf[0..16] == b"FUJIFILMCCD-RAW " {
        let offset = u32::from_be_bytes([buf[84], buf[85], buf[86], buf[87]]) as usize;
        let len = u32::from_be_bytes([buf[88], buf[89], buf[90], buf[91]]) as usize;
        if let Some(img) = decode_embedded_jpeg_slice(&buf, offset, len, container_orientation) {
            return Some(img);
        }
    }

    // A CR3 PRVW is often smaller than the JPEG in its image track.
    // Use the same bounded, marker-aware ranking as camera match and the Apple shells.
    extract_largest_embedded_jpeg(&buf, container_orientation)
}

/// Locate a complete JPEG in a camera header so a platform thumbnailer can
/// downsample directly, preserving the JPEG profile. This is a candidate for
/// review only. The decoder must check format, size and orientation. A miss
/// falls back to the platform reader and never classifies the original.
pub fn embedded_preview_range(bytes: &[u8]) -> Option<std::ops::Range<usize>> {
    if bytes.len() > PREVIEW_PREFIX_LIMIT {
        return None;
    }
    let camera_header = matches!(
        bytes.get(..4),
        Some(b"II*\0" | b"MM\0*" | b"IIRO" | b"MMOR" | b"IIRS")
    ) || bytes.starts_with(b"FUJIFILMCCD-RAW ")
        || bytes.get(4..12) == Some(b"ftypcrx ");
    if !camera_header {
        return None;
    }
    let (start, len) = embedded_jpeg_candidates(bytes).into_iter().next()?;
    Some(start..start + len)
}

fn embedded_jpeg_candidates(bytes: &[u8]) -> Vec<(usize, usize)> {
    let mut candidates: Vec<(usize, usize)> = Vec::new();
    let mut i = 0usize;
    while i + 4 < bytes.len() {
        // Look for JPEG SOI followed by a standard JPEG marker (APP0..APP15, DQT, SOF, DHT).
        if bytes[i] == 0xFF
            && bytes[i + 1] == 0xD8
            && bytes[i + 2] == 0xFF
            && matches!(bytes[i + 3], 0xE0..=0xEF | 0xDB | 0xC0 | 0xC2 | 0xC4)
        {
            let search_end = (i + MAX_EMBEDDED_PREVIEW_BYTES).min(bytes.len());
            if let Some(end) = find_jpeg_end_walking_markers(bytes, i, search_end) {
                let len = end - i;
                if len >= 2048 {
                    candidates.push((i, len));
                }
                i = end;
                continue;
            }
        }
        i += 1;
    }

    if bytes.get(4..12) == Some(b"ftypcrx ") {
        // Encoded size is a poor proxy for detail: metadata and compression differ.
        // Read dimensions once per candidate, before allocating decoded pixels.
        let mut ranked: Vec<_> = candidates
            .into_iter()
            .filter_map(|(start, len)| {
                let jpeg = bytes.get(start..start + len)?;
                let (w, h) = ImageReader::with_format(std::io::Cursor::new(jpeg), ImageFormat::Jpeg)
                    .into_dimensions()
                    .ok()?;
                let pixels = u64::from(w) * u64::from(h);
                (1..=48_000_000).contains(&pixels).then_some((pixels, start, len))
            })
            .collect();
        ranked.sort_by_key(|&(pixels, _, _)| std::cmp::Reverse(pixels));
        return ranked.into_iter().map(|(_, start, len)| (start, len)).collect();
    }
    // Preserve the established byte-size ordering for other camera formats.
    candidates.sort_by_key(|c| std::cmp::Reverse(c.1));
    candidates
}

fn extract_largest_embedded_jpeg(
    bytes: &[u8],
    container_orientation: Option<image::metadata::Orientation>,
) -> Option<DynamicImage> {
    for (start, len) in embedded_jpeg_candidates(bytes).into_iter().take(4) {
        if let Some(img) = decode_embedded_jpeg_slice(bytes, start, len, container_orientation) {
            return Some(img);
        }
    }
    None
}

/// Walk JPEG marker frames properly (skipping APP1/EXIF nested thumbnails via 16-bit segment
/// lengths) and scan entropy-coded data after SOS (0xFF 0xDA) until the real EOI (0xFF 0xD9).
fn find_jpeg_end_walking_markers(bytes: &[u8], start: usize, limit: usize) -> Option<usize> {
    if start + 4 > limit || bytes[start] != 0xFF || bytes[start + 1] != 0xD8 {
        return None;
    }
    let mut pos = start + 2;
    let mut saw_sos = false;

    while pos + 1 < limit {
        if !saw_sos {
            if bytes[pos] != 0xFF {
                return None;
            }
            // Skip fill bytes (0xFF 0xFF ...)
            while pos < limit && bytes[pos] == 0xFF {
                pos += 1;
            }
            if pos >= limit {
                return None;
            }
            let marker = bytes[pos];
            pos += 1;
            match marker {
                0xD9 => return Some(pos),          // EOI
                0xD0..=0xD8 | 0x01 => continue,    // Standalone markers (RSTn, SOI, TEM)
                0xDA => {
                    // SOS header followed by entropy-coded scan bytes
                    if pos + 2 > limit {
                        return None;
                    }
                    let seg_len = u16::from_be_bytes([bytes[pos], bytes[pos + 1]]) as usize;
                    if seg_len < 2 || pos + seg_len > limit {
                        return None;
                    }
                    pos += seg_len;
                    saw_sos = true;
                }
                _ => {
                    // Framed marker segment with 2-byte big-endian length (includes length field)
                    if pos + 2 > limit {
                        return None;
                    }
                    let seg_len = u16::from_be_bytes([bytes[pos], bytes[pos + 1]]) as usize;
                    if seg_len < 2 || pos + seg_len > limit {
                        return None;
                    }
                    pos += seg_len;
                }
            }
        } else {
            // Inside entropy-coded scan data: scan for 0xFF followed by non-zero, non-RST marker
            if bytes[pos] == 0xFF {
                let mut next = pos + 1;
                while next < limit && bytes[next] == 0xFF {
                    next += 1;
                }
                if next >= limit {
                    return None;
                }
                let marker = bytes[next];
                if marker == 0x00 || matches!(marker, 0xD0..=0xD7) {
                    // Byte-stuffed 0xFF or restart marker: still inside scan
                    pos = next + 1;
                    continue;
                }
                if marker == 0xD9 {
                    return Some(next + 1);
                }
                // Progressive JPEG can contain another DHT/SOS/DQT/DRI segment after a scan
                saw_sos = false;
                pos = next - 1;
                continue;
            }
            pos += 1;
        }
    }
    None
}

fn decode_embedded_jpeg_slice(
    bytes: &[u8],
    start: usize,
    len: usize,
    container_orientation: Option<image::metadata::Orientation>,
) -> Option<DynamicImage> {
    if !(512..=MAX_EMBEDDED_PREVIEW_BYTES).contains(&len) || start.checked_add(len)? > bytes.len() {
        return None;
    }
    let slice = &bytes[start..start + len];
    if slice.len() < 4 || slice[0] != 0xFF || slice[1] != 0xD8 {
        return None;
    }
    let reader = ImageReader::with_format(std::io::Cursor::new(slice), ImageFormat::Jpeg);
    let mut decoder = reader.into_decoder().ok()?;
    let jpeg_orientation = image::ImageDecoder::orientation(&mut decoder).ok();
    let mut img = DynamicImage::from_decoder(decoder).ok()?;
    let effective_orientation = match jpeg_orientation {
        Some(ori) if ori != image::metadata::Orientation::NoTransforms => Some(ori),
        _ => container_orientation,
    };
    if let Some(ori) = effective_orientation {
        img.apply_orientation(ori);
    }
    Some(img)
}

pub(crate) fn fallback_file_metadata(path: &Path) -> IngestPhotoMetadata {
    let mtime_ms = fs::metadata(path)
        .ok()
        .and_then(|m| m.modified().ok())
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as i64);
    let iso = mtime_ms.map(format_epoch_ms_iso);
    IngestPhotoMetadata {
        capture_time_iso: iso,
        capture_epoch_ms: mtime_ms,
        time_source: "file-mtime".into(),
        ..Default::default()
    }
}

/// Parse EXIF datetime `"YYYY:MM:DD HH:MM:SS"` (+ optional fractional subsec `"123"`) into
/// UTC-like nominal epoch milliseconds and ISO-8601 string.
pub(crate) fn parse_exif_datetime(raw: &str, subsec: Option<&str>) -> Option<(i64, String)> {
    let cleaned = raw.trim();
    if cleaned.len() < 19 {
        return None;
    }
    let year: i64 = cleaned.get(0..4)?.parse().ok()?;
    let month: u32 = cleaned.get(5..7)?.parse().ok()?;
    let day: u32 = cleaned.get(8..10)?.parse().ok()?;
    let hour: u32 = cleaned.get(11..13)?.parse().ok()?;
    let minute: u32 = cleaned.get(14..16)?.parse().ok()?;
    let second: u32 = cleaned.get(17..19)?.parse().ok()?;
    if !(1970..=2200).contains(&year)
        || !(1..=12).contains(&month)
        || !(1..=31).contains(&day)
        || hour > 23
        || minute > 59
        || second > 60
    {
        return None;
    }
    let ms: i64 = subsec
        .map(|s| {
            let digits: String = s.chars().filter(|c| c.is_ascii_digit()).take(3).collect();
            match digits.len() {
                0 => 0,
                1 => digits.parse::<i64>().unwrap_or(0) * 100,
                2 => digits.parse::<i64>().unwrap_or(0) * 10,
                _ => digits.parse::<i64>().unwrap_or(0),
            }
        })
        .unwrap_or(0);

    let days = days_from_civil(year, month, day);
    let secs = days * 86_400 + i64::from(hour) * 3_600 + i64::from(minute) * 60 + i64::from(second);
    let epoch_ms = secs * 1000 + ms;
    let iso = if ms > 0 {
        format!("{year:04}-{month:02}-{day:02}T{hour:02}:{minute:02}:{second:02}.{ms:03}")
    } else {
        format!("{year:04}-{month:02}-{day:02}T{hour:02}:{minute:02}:{second:02}")
    };
    Some((epoch_ms, iso))
}

/// Howard Hinnant's exact civil-to-days algorithm (days since 1970-01-01).
fn days_from_civil(year: i64, month: u32, day: u32) -> i64 {
    let y = year - i64::from(month <= 2);
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = i64::from(month);
    let doy = (153 * (m + if m > 2 { -3 } else { 9 }) + 2) / 5 + i64::from(day) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp + if mp < 10 { 3 } else { -9 };
    let year = y + i64::from(m <= 2);
    (year, m as u32, d as u32)
}

fn format_epoch_ms_iso(epoch_ms: i64) -> String {
    let secs = epoch_ms.div_euclid(1000);
    let days = secs.div_euclid(86_400);
    let rem = secs.rem_euclid(86_400);
    let hour = rem / 3600;
    let min = (rem % 3600) / 60;
    let sec = rem % 60;
    let (year, month, day) = civil_from_days(days);
    format!("{year:04}-{month:02}-{day:02}T{hour:02}:{min:02}:{sec:02}")
}

/// Compute multi-cue classical non-LLM visual fingerprint + technical focus/exposure metrics.
pub fn compute_visual_fingerprint(img: &DynamicImage, source: &str) -> VisualFingerprint {
    let (orig_w, orig_h) = img.dimensions();
    let aspect_ratio = if orig_h > 0 {
        orig_w as f32 / orig_h as f32
    } else {
        1.5
    };
    let is_portrait = orig_h > orig_w;

    let sharpness_thumb = if orig_w.max(orig_h) > SHARPNESS_MAX_EDGE {
        img.resize(SHARPNESS_MAX_EDGE, SHARPNESS_MAX_EDGE, FilterType::Triangle)
    } else {
        img.clone()
    };
    let sharpness_rgb = sharpness_thumb.to_rgb8();

    let thumb = if sharpness_thumb.width().max(sharpness_thumb.height()) > FINGERPRINT_MAX_EDGE {
        sharpness_thumb.resize(FINGERPRINT_MAX_EDGE, FINGERPRINT_MAX_EDGE, FilterType::Triangle)
    } else {
        sharpness_thumb
    };
    let rgb = thumb.to_rgb8();

    let phash = compute_dct_phash(&thumb);
    let dhash = compute_bidirectional_dhash(&thumb);
    let spatial_lab = compute_spatial_oklab_grid(&rgb);
    let (color_hist, mean_luma, highlight_clip_pct, shadow_clip_pct) =
        compute_color_and_exposure(&rgb);
    let sharpness_score = compute_center_weighted_sharpness(&sharpness_rgb);
    let exposure_score = compute_exposure_score(mean_luma, highlight_clip_pct, shadow_clip_pct);
    let technical_score = (0.72 * sharpness_score + 0.28 * exposure_score).clamp(0.0, 100.0);

    VisualFingerprint {
        evidence: review::measure(&sharpness_rgb),
        phash,
        dhash,
        spatial_lab,
        color_hist,
        sharpness_score,
        exposure_score,
        technical_score,
        mean_luma,
        highlight_clip_pct,
        shadow_clip_pct,
        aspect_ratio,
        is_portrait,
        fingerprint_source: source.into(),
        has_visual_features: true,
    }
}

/// 64-bit 2D DCT-II perceptual hash on 32x32 grayscale luminance (top-left 8x8 low frequencies).
fn compute_dct_phash(img: &DynamicImage) -> u64 {
    const N: usize = 32;
    const K: usize = 8;
    let small = img.resize_exact(N as u32, N as u32, FilterType::Triangle).to_luma8();

    // Separable 1D DCT cosine basis table for u in 0..8, x in 0..32.
    let mut cos_tbl = [[0.0f32; N]; K];
    for (u, row) in cos_tbl.iter_mut().enumerate() {
        for (x, slot) in row.iter_mut().enumerate() {
            *slot = (((2 * x + 1) as f32 * u as f32 * PI) / (2.0 * N as f32)).cos();
        }
    }

    // Horizontal pass: 32 rows -> 32 x 8
    let mut temp = [[0.0f32; K]; N];
    for (y, row) in temp.iter_mut().enumerate() {
        for (u, slot) in row.iter_mut().enumerate() {
            let mut sum = 0.0f32;
            for (x, &cos_ux) in cos_tbl[u].iter().enumerate() {
                sum += f32::from(small.get_pixel(x as u32, y as u32)[0]) * cos_ux;
            }
            *slot = sum;
        }
    }

    // Vertical pass: 8 x 8 low-frequency DCT block
    let mut coeffs = [0.0f32; K * K];
    for v in 0..K {
        for u in 0..K {
            let mut sum = 0.0f32;
            for y in 0..N {
                sum += temp[y][u] * cos_tbl[v][y];
            }
            coeffs[v * K + u] = sum;
        }
    }

    // Median of the 63 AC coefficients (excluding DC at index 0)
    let mut ac: Vec<f32> = coeffs[1..].to_vec();
    ac.sort_by(|a, b| a.total_cmp(b));
    let median = ac[ac.len() / 2];

    let mut hash = 0u64;
    for (i, &c) in coeffs.iter().enumerate() {
        if i == 0 {
            continue;
        }
        if c > median {
            hash |= 1u64 << i;
        }
    }
    hash
}

/// 64-bit bidirectional gradient hash: 32 horizontal bits (9x4) + 32 vertical bits (4x9).
fn compute_bidirectional_dhash(img: &DynamicImage) -> u64 {
    let mut hash = 0u64;
    let horiz = img.resize_exact(9, 4, FilterType::Triangle).to_luma8();
    let mut bit = 0u32;
    for y in 0..4 {
        for x in 0..8 {
            if horiz.get_pixel(x, y)[0] > horiz.get_pixel(x + 1, y)[0] {
                hash |= 1u64 << bit;
            }
            bit += 1;
        }
    }
    let vert = img.resize_exact(4, 9, FilterType::Triangle).to_luma8();
    for y in 0..8 {
        for x in 0..4 {
            if vert.get_pixel(x, y)[0] > vert.get_pixel(x, y + 1)[0] {
                hash |= 1u64 << bit;
            }
            bit += 1;
        }
    }
    hash
}

/// 4x4 spatial perceptual OKLab descriptor (48 floats: 16 cells of `(L, a, b)`).
/// Pixels are averaged in linear light per cell before OKLab conversion for physical accuracy
/// and fast evaluation (only 16 `cbrt` transforms per image).
fn compute_spatial_oklab_grid(rgb: &RgbImage) -> Vec<f32> {
    const GRID: usize = 4;
    let w = rgb.width().max(1) as usize;
    let h = rgb.height().max(1) as usize;
    let mut lin_sums = [[0.0f64; 3]; GRID * GRID];
    let mut counts = [0u64; GRID * GRID];

    for y in 0..h {
        let gy = ((y * GRID) / h).min(GRID - 1);
        for x in 0..w {
            let gx = ((x * GRID) / w).min(GRID - 1);
            let px = rgb.get_pixel(x as u32, y as u32).0;
            let r = f64::from(lumasway_color::srgb_to_linear(f32::from(px[0]) / 255.0));
            let g = f64::from(lumasway_color::srgb_to_linear(f32::from(px[1]) / 255.0));
            let b = f64::from(lumasway_color::srgb_to_linear(f32::from(px[2]) / 255.0));
            let idx = gy * GRID + gx;
            lin_sums[idx][0] += r;
            lin_sums[idx][1] += g;
            lin_sums[idx][2] += b;
            counts[idx] += 1;
        }
    }

    let mut vec = Vec::with_capacity(GRID * GRID * 3);
    for i in 0..(GRID * GRID) {
        let denom = counts[i].max(1) as f64;
        let r = lin_sums[i][0] / denom;
        let g = lin_sums[i][1] / denom;
        let b = lin_sums[i][2] / denom;
        // Björn Ottosson's exact linear sRGB -> OKLab transform.
        let l = (0.412_221_470_8 * r + 0.536_332_536_3 * g + 0.051_445_992_9 * b).max(0.0).cbrt();
        let m = (0.211_903_498_2 * r + 0.680_699_545_1 * g + 0.107_396_956_6 * b).max(0.0).cbrt();
        let s = (0.088_302_461_9 * r + 0.281_718_837_6 * g + 0.629_978_700_5 * b).max(0.0).cbrt();

        let ok_l = 0.210_454_255_3 * l + 0.793_617_785_0 * m - 0.004_072_046_8 * s;
        let ok_a = 1.977_998_495_1 * l - 2.428_592_205_0 * m + 0.450_593_709_9 * s;
        let ok_b = 0.025_904_037_1 * l + 0.782_771_766_2 * m - 0.808_675_766_0 * s;
        vec.push(ok_l as f32);
        vec.push(ok_a as f32);
        vec.push(ok_b as f32);
    }
    vec
}

/// 24-bin histogram (16 chroma-weighted hue bins + 8 luminance bins) + exposure metrics.
fn compute_color_and_exposure(rgb: &RgbImage) -> (Vec<f32>, f32, f32, f32) {
    let mut hue_bins = [0.0f64; 16];
    let mut luma_bins = [0.0f64; 8];
    let mut luma_sum = 0.0f64;
    let mut hi_clip = 0u64;
    let mut shd_clip = 0u64;
    let total = (u64::from(rgb.width()) * u64::from(rgb.height())).max(1);

    for px in rgb.pixels() {
        let r = f64::from(px.0[0]) / 255.0;
        let g = f64::from(px.0[1]) / 255.0;
        let b = f64::from(px.0[2]) / 255.0;
        let luma = (0.2126 * r + 0.7152 * g + 0.0722 * b).clamp(0.0, 1.0);
        luma_sum += luma;
        if px.0[0] >= 250 && px.0[1] >= 250 && px.0[2] >= 250 {
            hi_clip += 1;
        }
        if px.0[0] <= 5 && px.0[1] <= 5 && px.0[2] <= 5 {
            shd_clip += 1;
        }
        let lb = ((luma * 8.0).floor() as usize).min(7);
        luma_bins[lb] += 1.0;

        let max_c = r.max(g).max(b);
        let min_c = r.min(g).min(b);
        let chroma = max_c - min_c;
        if chroma > 0.04 {
            let mut h = if (max_c - r).abs() < 1e-9 {
                ((g - b) / chroma) % 6.0
            } else if (max_c - g).abs() < 1e-9 {
                (b - r) / chroma + 2.0
            } else {
                (r - g) / chroma + 4.0
            };
            if h < 0.0 {
                h += 6.0;
            }
            let hb = ((h / 6.0) * 16.0).floor() as usize % 16;
            hue_bins[hb] += chroma;
        }
    }

    let hue_sum: f64 = hue_bins.iter().sum();
    let luma_hist_sum: f64 = luma_bins.iter().sum::<f64>().max(1.0);
    let mut hist = Vec::with_capacity(24);
    for &h in &hue_bins {
        hist.push(if hue_sum > 1e-6 {
            (h / hue_sum * 0.65) as f32
        } else {
            0.0
        });
    }
    for &l in &luma_bins {
        hist.push((l / luma_hist_sum * 0.35) as f32);
    }

    let mean_luma = (luma_sum / total as f64) as f32;
    let hi_pct = (hi_clip as f64 / total as f64 * 100.0) as f32;
    let shd_pct = (shd_clip as f64 / total as f64 * 100.0) as f32;
    (hist, mean_luma, hi_pct, shd_pct)
}

/// Center-weighted Tenengrad (Sobel) + Laplacian sharpness metric normalized to `0..100`.
fn compute_center_weighted_sharpness(rgb: &RgbImage) -> f32 {
    let w = rgb.width() as usize;
    let h = rgb.height() as usize;
    if w < 4 || h < 4 {
        return 50.0;
    }
    let mut luma = vec![0.0f32; w * h];
    for y in 0..h {
        for x in 0..w {
            let p = rgb.get_pixel(x as u32, y as u32).0;
            luma[y * w + x] =
                (0.2126 * f32::from(p[0]) + 0.7152 * f32::from(p[1]) + 0.0722 * f32::from(p[2]))
                    / 255.0;
        }
    }

    let cx = w as f32 * 0.5;
    let cy = h as f32 * 0.5;
    let inv_rx = 1.0 / (w as f32 * 0.45).max(1.0);
    let inv_ry = 1.0 / (h as f32 * 0.45).max(1.0);

    let mut tenengrad_sum = 0.0f64;
    let mut lap_sq_sum = 0.0f64;
    let mut weight_sum = 0.0f64;

    for y in 1..(h - 1) {
        let dy = (y as f32 - cy) * inv_ry;
        for x in 1..(w - 1) {
            let dx = (x as f32 - cx) * inv_rx;
            // Broad center/rule-of-thirds weight: 1.0 in center, ~0.35 near corners.
            let weight = f64::from(0.35 + 0.65 * (-0.5 * (dx * dx + dy * dy)).exp());
            let idx = y * w + x;
            let tl = luma[idx - w - 1];
            let tc = luma[idx - w];
            let tr = luma[idx - w + 1];
            let ml = luma[idx - 1];
            let mc = luma[idx];
            let mr = luma[idx + 1];
            let bl = luma[idx + w - 1];
            let bc = luma[idx + w];
            let br = luma[idx + w + 1];

            let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
            let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
            let lap = tc + bc + ml + mr - 4.0 * mc;

            tenengrad_sum += f64::from(gx * gx + gy * gy) * weight;
            lap_sq_sum += f64::from(lap * lap) * weight;
            weight_sum += weight;
        }
    }

    let norm = weight_sum.max(1.0);
    let ten_rms = (tenengrad_sum / norm).sqrt() as f32;
    let lap_rms = (lap_sq_sum / norm).sqrt() as f32;
    let energy = ten_rms * 0.65 + lap_rms * 1.45;
    // Smooth saturating mapping calibrated for 256px thumbnails:
    // soft/blurry ~0.03-0.08 -> 15..38, crisp photo ~0.16-0.38 -> 62..92.
    let score = 100.0 * (1.0 - (-energy * 5.2).exp());
    score.clamp(0.0, 100.0)
}

fn compute_exposure_score(mean_luma: f32, hi_clip_pct: f32, shd_clip_pct: f32) -> f32 {
    // Ideal mean luma roughly 0.22..0.72; penalize extreme dark/bright misfires and heavy clipping.
    let luma_penalty = if mean_luma < 0.10 {
        (0.10 - mean_luma) * 420.0
    } else if mean_luma > 0.88 {
        (mean_luma - 0.88) * 420.0
    } else if mean_luma < 0.20 {
        (0.20 - mean_luma) * 120.0
    } else if mean_luma > 0.78 {
        (mean_luma - 0.78) * 120.0
    } else {
        0.0
    };
    let clip_penalty = (hi_clip_pct * 1.4).min(38.0) + (shd_clip_pct * 0.9).min(30.0);
    (100.0 - luma_penalty - clip_penalty).clamp(0.0, 100.0)
}

/// Compute multi-dimensional local quality triage (focus ROI sharpness, 6x6 spatial sharpness grid,
/// shallow-DOF bokeh protection, directional motion-blur risk, and 16x16 OKLab saliency subject
/// clarity) in pure Rust with zero LLM/network dependencies.
pub fn compute_quality_triage(
    img: &DynamicImage,
    metadata: &IngestPhotoMetadata,
    fp: &VisualFingerprint,
) -> QualityTriage {
    let (orig_w, orig_h) = img.dimensions();
    if orig_w < 8 || orig_h < 8 {
        return QualityTriage {
            inspect_point_norm: metadata.focus_point_norm,
            ..QualityTriage::default()
        };
    }

    let analysis_img = if orig_w.max(orig_h) > TRIAGE_ANALYSIS_MAX_EDGE {
        img.resize(
            TRIAGE_ANALYSIS_MAX_EDGE,
            TRIAGE_ANALYSIS_MAX_EDGE,
            FilterType::Triangle,
        )
    } else {
        img.clone()
    };
    let rgb = analysis_img.to_rgb8();
    let w = rgb.width() as usize;
    let h = rgb.height() as usize;

    let mut luma = vec![0.0f32; w * h];
    let mut luma_sum = 0.0f64;
    let mut luma_sq_sum = 0.0f64;
    for y in 0..h {
        for x in 0..w {
            let p = rgb.get_pixel(x as u32, y as u32).0;
            let yv =
                (0.2126 * f32::from(p[0]) + 0.7152 * f32::from(p[1]) + 0.0722 * f32::from(p[2]))
                    / 255.0;
            luma[y * w + x] = yv;
            luma_sum += f64::from(yv);
            luma_sq_sum += f64::from(yv * yv);
        }
    }
    let total_px = (w * h).max(1) as f64;
    let luma_mean = luma_sum / total_px;
    let luma_std = ((luma_sq_sum / total_px) - luma_mean * luma_mean)
        .max(0.0)
        .sqrt() as f32;

    // 1. 6x6 spatial sharpness grid + 4-direction gradient anisotropy.
    const GRID: usize = 6;
    let mut cell_ten = [0.0f64; GRID * GRID];
    let mut cell_lap = [0.0f64; GRID * GRID];
    let mut cell_cnt = [0u64; GRID * GRID];
    let mut dir_h = 0.0f64;
    let mut dir_v = 0.0f64;
    let mut dir_d1 = 0.0f64;
    let mut dir_d2 = 0.0f64;

    for y in 1..(h - 1) {
        let gy_cell = ((y * GRID) / h).min(GRID - 1);
        for x in 1..(w - 1) {
            let gx_cell = ((x * GRID) / w).min(GRID - 1);
            let idx = y * w + x;
            let tl = luma[idx - w - 1];
            let tc = luma[idx - w];
            let tr = luma[idx - w + 1];
            let ml = luma[idx - 1];
            let mc = luma[idx];
            let mr = luma[idx + 1];
            let bl = luma[idx + w - 1];
            let bc = luma[idx + w];
            let br = luma[idx + w + 1];

            let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
            let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
            let lap = tc + bc + ml + mr - 4.0 * mc;
            let g2 = gx * gx + gy * gy;

            let cidx = gy_cell * GRID + gx_cell;
            cell_ten[cidx] += f64::from(g2);
            cell_lap[cidx] += f64::from(lap * lap);
            cell_cnt[cidx] += 1;

            if g2 > 0.0025 {
                let g45 = (tr - bl).abs();
                let g135 = (tl - br).abs();
                dir_h += f64::from(gx.abs());
                dir_v += f64::from(gy.abs());
                dir_d1 += f64::from(g45 * 2.8);
                dir_d2 += f64::from(g135 * 2.8);
            }
        }
    }

    let mut cell_scores = [0.0f32; GRID * GRID];
    let mut max_grid_sharpness = 0.0f32;
    for i in 0..(GRID * GRID) {
        let cnt = cell_cnt[i].max(1) as f64;
        let ten_rms = (cell_ten[i] / cnt).sqrt() as f32;
        let lap_rms = (cell_lap[i] / cnt).sqrt() as f32;
        let energy = ten_rms * 0.65 + lap_rms * 1.45;
        let score = (100.0 * (1.0 - (-energy * 5.2).exp())).clamp(0.0, 100.0);
        cell_scores[i] = score;
        if score > max_grid_sharpness {
            max_grid_sharpness = score;
        }
    }
    let mut sorted_cells = cell_scores;
    sorted_cells.sort_by(|a, b| a.total_cmp(b));
    let median_grid_sharpness = sorted_cells[sorted_cells.len() / 2];

    let dirs = [dir_h, dir_v, dir_d1, dir_d2];
    let max_dir = dirs.iter().copied().fold(0.0f64, f64::max);
    let min_dir = dirs.iter().copied().fold(f64::INFINITY, f64::min);
    let anisotropy = if max_dir > 1e-4 {
        ((max_dir - min_dir) / (max_dir + min_dir + 1e-6)) as f32
    } else {
        0.0
    };

    // 2. 16x16 OKLab center-surround color contrast + edge density saliency map.
    let (subject_clarity_score, subject_box_norm, salient_peak) =
        compute_classic_saliency(&rgb, &luma, luma_std);

    // 3. Localized focus ROI sharpness (Sony AF point > clear salient subject > center top cells).
    let focus_point = metadata
        .focus_point_norm
        .filter(|point| point.iter().all(|v| (0.0..=1.0).contains(v)));
    let (focus_roi_sharpness, inspect_point_norm) = if let Some([fx, fy]) = focus_point {
        let roi_s = compute_rect_sharpness(
            &luma,
            w,
            h,
            (fx - 0.10).clamp(0.0, 0.90),
            (fy - 0.10).clamp(0.0, 0.90),
            (fx + 0.10).clamp(0.10, 1.0),
            (fy + 0.10).clamp(0.10, 1.0),
        );
        (roi_s, Some([fx, fy]))
    } else if let Some(sbox) = subject_box_norm
        && subject_clarity_score >= 30.0
    {
        let box_s = compute_rect_sharpness(
            &luma,
            w,
            h,
            sbox[0],
            sbox[1],
            (sbox[0] + sbox[2]).min(1.0),
            (sbox[1] + sbox[3]).min(1.0),
        );
        let peak_s = compute_rect_sharpness(
            &luma,
            w,
            h,
            (salient_peak[0] - 0.12).clamp(0.0, 0.88),
            (salient_peak[1] - 0.12).clamp(0.0, 0.88),
            (salient_peak[0] + 0.12).clamp(0.12, 1.0),
            (salient_peak[1] + 0.12).clamp(0.12, 1.0),
        );
        (box_s.max(peak_s), Some(salient_peak))
    } else {
        // Fallback: average of top 3 center-weighted cells so bokeh corners don't penalize sharpness.
        let mut weighted: Vec<f32> = Vec::with_capacity(GRID * GRID);
        for gy in 0..GRID {
            for gx in 0..GRID {
                let cx = (gx as f32 + 0.5) / GRID as f32 - 0.5;
                let cy = (gy as f32 + 0.5) / GRID as f32 - 0.5;
                let cw = 0.65 + 0.35 * (-3.0 * (cx * cx + cy * cy)).exp();
                weighted.push(cell_scores[gy * GRID + gx] * cw);
            }
        }
        weighted.sort_by(|a, b| b.total_cmp(a));
        let top3 = weighted.iter().take(3).sum::<f32>() / 3.0;
        (top3.clamp(0.0, 100.0), Some(salient_peak))
    };
    let focus_exposure = if let Some(point) = focus_point {
        measure_focus_exposure(&rgb, point, 0.10, FocusExposureSource::CameraAf)
    } else if subject_box_norm.is_some() && subject_clarity_score >= 45.0 {
        measure_focus_exposure(&rgb, salient_peak, 0.12, FocusExposureSource::Saliency)
    } else {
        None
    };

    // Shallow-DOF bokeh protection: sharp subject/focus ROI on softly blurred background.
    let shallow_dof_protected =
        focus_roi_sharpness >= 40.0 && focus_roi_sharpness >= median_grid_sharpness * 1.35;

    // 4. Motion blur / camera shake risk score (0..100).
    let shutter_risk = match (metadata.exposure_time_secs, metadata.focal_length_mm) {
        (Some(t), Some(fl)) if t > 0.0 && fl > 0.0 => {
            let safe_shutter = 1.0 / fl.max(24.0);
            ((t / safe_shutter - 1.2) / 3.0).clamp(0.0, 1.0)
        }
        (Some(t), None) if t > 1.0 / 30.0 => ((t * 30.0 - 1.0) / 3.0).clamp(0.0, 1.0),
        _ => 0.0,
    };
    let softness = ((36.0 - max_grid_sharpness) / 30.0).clamp(0.0, 1.0);
    let dir_factor = if max_grid_sharpness < 45.0 {
        ((anisotropy - 0.25) / 0.55).clamp(0.0, 1.0)
    } else {
        0.0
    };
    let motion_blur_score = if shallow_dof_protected {
        0.0
    } else {
        (softness * 68.0 + dir_factor * 20.0 + shutter_risk * 22.0 * softness.max(0.25))
            .clamp(0.0, 100.0)
    };

    // 5. Emit explainable standalone triage issues (never auto-deletes or mutates user flags).
    let mut issues = Vec::new();

    // (a) Out-of-focus / focal-plane mismatch
    if !shallow_dof_protected {
        if max_grid_sharpness >= 48.0
            && focus_roi_sharpness < max_grid_sharpness * 0.55
            && focus_roi_sharpness < 38.0
        {
            let severity = if focus_roi_sharpness < 24.0 {
                IssueSeverity::Critical
            } else {
                IssueSeverity::Warning
            };
            let conf = ((max_grid_sharpness - focus_roi_sharpness) / 55.0).clamp(0.45, 0.96);
            let roi_label_zh = if metadata.focus_point_norm.is_some() {
                "相机合焦点区域"
            } else {
                "主体区域"
            };
            let roi_label_en = if metadata.focus_point_norm.is_some() {
                "Camera AF point"
            } else {
                "Subject ROI"
            };
            issues.push(QualityIssue {
                kind: QualityIssueKind::OutOfFocus,
                severity,
                confidence: conf,
                reason_zh: format!(
                    "{roi_label_zh}发虚（锐度 {focus_roi_sharpness:.0}），清晰焦点落在画面其他区域（峰值 {max_grid_sharpness:.0}）"
                ),
                reason_en: format!(
                    "{roi_label_en} is soft ({focus_roi_sharpness:.0}), while peak focus lies elsewhere ({max_grid_sharpness:.0})"
                ),
                source: "rust-core".into(),
            });
        } else if focus_roi_sharpness < 22.0 && max_grid_sharpness >= 26.0 {
            issues.push(QualityIssue {
                kind: QualityIssueKind::OutOfFocus,
                severity: IssueSeverity::Warning,
                confidence: ((26.0 - focus_roi_sharpness) / 26.0).clamp(0.4, 0.85),
                reason_zh: format!("对焦区域锐度偏低（{focus_roi_sharpness:.0}/100）"),
                reason_en: format!("Low sharpness in focus region ({focus_roi_sharpness:.0}/100)"),
                source: "rust-core".into(),
            });
        }
    }

    // (b) Global blur / camera shake / motion blur
    if !shallow_dof_protected && max_grid_sharpness < 25.0 && luma_std >= 0.04 {
        let severity = if max_grid_sharpness < 17.0 || motion_blur_score >= 70.0 {
            IssueSeverity::Critical
        } else {
            IssueSeverity::Warning
        };
        let conf = ((30.0 - max_grid_sharpness) / 25.0).clamp(0.5, 0.96);
        let (reason_zh, reason_en) = if shutter_risk >= 0.35
            && let Some(exp) = metadata.exposure_time.as_deref()
        {
            (
                format!("全图缺乏清晰平面（峰值锐度 {max_grid_sharpness:.0}）· 快门 {exp} 偏慢易抖动"),
                format!("No sharp focal plane (peak {max_grid_sharpness:.0}) · slow shutter {exp} shake risk"),
            )
        } else {
            (
                format!("全图模糊或手抖拖影（峰值锐度 {max_grid_sharpness:.0}/100）"),
                format!("Overall blur or motion smear (peak sharpness {max_grid_sharpness:.0}/100)"),
            )
        };
        issues.push(QualityIssue {
            kind: QualityIssueKind::MotionBlur,
            severity,
            confidence: conf,
            reason_zh,
            reason_en,
            source: "rust-core".into(),
        });
    }

    // (c) Unclear subject (flat/blank misfire or cluttered high-entropy frame with no focal center)
    if subject_clarity_score < 28.0 {
        let severity = if subject_clarity_score < 18.0 {
            IssueSeverity::Critical
        } else {
            IssueSeverity::Warning
        };
        let conf = ((32.0 - subject_clarity_score) / 28.0).clamp(0.45, 0.92);
        let (reason_zh, reason_en) = if luma_std < 0.045 {
            (
                format!("画面极度平坦（主体明确度 {subject_clarity_score:.0}），疑似误触快门或空拍"),
                format!("Nearly featureless frame (clarity {subject_clarity_score:.0}), likely accidental shot"),
            )
        } else {
            (
                format!("视觉显著性分散，未检测到明确主体（主体明确度 {subject_clarity_score:.0}/100）"),
                format!("Scattered visual saliency with no clear focal subject (clarity {subject_clarity_score:.0}/100)"),
            )
        };
        issues.push(QualityIssue {
            kind: QualityIssueKind::UnclearSubject,
            severity,
            confidence: conf,
            reason_zh,
            reason_en,
            source: "rust-core".into(),
        });
    }

    // Extreme frame brightness is a separate signal from clipping in the focus region.
    if fp.mean_luma < 0.06
        || fp.mean_luma > 0.94
        || (focus_exposure.is_none() && (fp.highlight_clip_pct > 35.0 || fp.shadow_clip_pct > 55.0))
    {
        let severity = if fp.mean_luma < 0.04
            || fp.mean_luma > 0.96
            || fp.highlight_clip_pct > 55.0
            || fp.shadow_clip_pct > 75.0
        {
            IssueSeverity::Critical
        } else {
            IssueSeverity::Warning
        };
        let (reason_zh, reason_en) = if fp.mean_luma < 0.12 || fp.shadow_clip_pct > 55.0 {
            (
                format!("严重欠曝/暗部死黑（暗部裁切 {:.0}%）", fp.shadow_clip_pct),
                format!(
                    "Severe underexposure ({:.0}% shadow clip)",
                    fp.shadow_clip_pct
                ),
            )
        } else {
            (
                format!(
                    "严重过曝/高光溢出（高光裁切 {:.0}%）",
                    fp.highlight_clip_pct
                ),
                format!(
                    "Severe overexposure ({:.0}% highlight clip)",
                    fp.highlight_clip_pct
                ),
            )
        };
        issues.push(QualityIssue {
            kind: QualityIssueKind::ExposureIssue,
            severity,
            confidence: 0.82,
            reason_zh,
            reason_en,
            source: "rust-core".into(),
        });
    } else if let Some(exposure) = focus_exposure
        && (exposure.highlight_clip_pct >= 30.0 || exposure.shadow_clip_pct >= 50.0)
    {
        let hi = exposure.highlight_clip_pct;
        let shadow = exposure.shadow_clip_pct;
        issues.push(QualityIssue {
            kind: QualityIssueKind::ExposureIssue,
            severity: IssueSeverity::Warning,
            confidence: 0.7,
            reason_zh: format!("请复核对焦区域曝光（近白 {hi:.0}% · 近黑 {shadow:.0}%）"),
            reason_en: format!(
                "Review focus-region exposure ({hi:.0}% near white · {shadow:.0}% near black)"
            ),
            source: "rust-core-focus-exposure".into(),
        });
    }

    let max_severity = issues.iter().map(|i| i.severity).max();

    QualityTriage {
        focus_roi_sharpness,
        max_grid_sharpness,
        median_grid_sharpness,
        group_relative_sharpness: None,
        motion_blur_score,
        subject_clarity_score,
        subject_box_norm,
        inspect_point_norm,
        eye_point_norm: None,
        eye_detail: None,
        focus_exposure,
        shallow_dof_protected,
        face_count: None,
        issues,
        max_severity,
        analysis_source: "rust-core".into(),
    }
}

fn measure_focus_exposure(
    rgb: &RgbImage,
    [x, y]: [f32; 2],
    radius: f32,
    source: FocusExposureSource,
) -> Option<FocusExposure> {
    let bounds = |center: f32, length: u32| {
        let start = ((center - radius).max(0.0) * length as f32).floor() as u32;
        let end = ((center + radius).min(1.0) * length as f32).ceil() as u32;
        start..end.min(length)
    };
    let columns = bounds(x, rgb.width());
    let rows = bounds(y, rgb.height());
    let area = f64::from(columns.end - columns.start) * f64::from(rows.end - rows.start);
    if area < 64.0 {
        return None;
    }
    let mut near_white = 0;
    let mut near_black = 0;
    for y in rows {
        for x in columns.clone() {
            let [r, g, b] = rgb.get_pixel(x, y).0;
            near_white += u32::from(r.min(g).min(b) >= 250);
            near_black += u32::from(r.max(g).max(b) <= 5);
        }
    }
    Some(FocusExposure {
        source,
        highlight_clip_pct: (100.0 * f64::from(near_white) / area) as f32,
        shadow_clip_pct: (100.0 * f64::from(near_black) / area) as f32,
    })
}

fn compute_rect_sharpness(
    luma: &[f32],
    w: usize,
    h: usize,
    x0_norm: f32,
    y0_norm: f32,
    x1_norm: f32,
    y1_norm: f32,
) -> f32 {
    if w < 4 || h < 4 {
        return 50.0;
    }
    let x0 = ((x0_norm * w as f32).floor() as usize).clamp(1, w - 2);
    let y0 = ((y0_norm * h as f32).floor() as usize).clamp(1, h - 2);
    let x1 = ((x1_norm * w as f32).ceil() as usize).clamp(x0 + 1, w - 1);
    let y1 = ((y1_norm * h as f32).ceil() as usize).clamp(y0 + 1, h - 1);

    let mut ten_sum = 0.0f64;
    let mut lap_sum = 0.0f64;
    let mut cnt = 0u64;
    for y in y0..y1 {
        for x in x0..x1 {
            let idx = y * w + x;
            let tl = luma[idx - w - 1];
            let tc = luma[idx - w];
            let tr = luma[idx - w + 1];
            let ml = luma[idx - 1];
            let mc = luma[idx];
            let mr = luma[idx + 1];
            let bl = luma[idx + w - 1];
            let bc = luma[idx + w];
            let br = luma[idx + w + 1];

            let gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
            let gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
            let lap = tc + bc + ml + mr - 4.0 * mc;
            ten_sum += f64::from(gx * gx + gy * gy);
            lap_sum += f64::from(lap * lap);
            cnt += 1;
        }
    }
    let norm = cnt.max(1) as f64;
    let ten_rms = (ten_sum / norm).sqrt() as f32;
    let lap_rms = (lap_sum / norm).sqrt() as f32;
    let energy = ten_rms * 0.65 + lap_rms * 1.45;
    (100.0 * (1.0 - (-energy * 5.2).exp())).clamp(0.0, 100.0)
}

/// 16x16 OKLab color-contrast + edge-density saliency estimator (zero-LLM, cross-platform).
/// Returns `(subject_clarity_score, subject_box_norm, salient_peak_norm)`.
fn compute_classic_saliency(
    rgb: &RgbImage,
    luma: &[f32],
    luma_std: f32,
) -> (f32, Option<[f32; 4]>, [f32; 2]) {
    const G: usize = 16;
    let w = rgb.width() as usize;
    let h = rgb.height() as usize;
    let mut r_sum = [0.0f64; G * G];
    let mut g_sum = [0.0f64; G * G];
    let mut b_sum = [0.0f64; G * G];
    let mut edge_sum = [0.0f64; G * G];
    let mut cnt = [0u64; G * G];

    for y in 0..h {
        let cy = ((y * G) / h).min(G - 1);
        for x in 0..w {
            let cx = ((x * G) / w).min(G - 1);
            let idx = cy * G + cx;
            let px = rgb.get_pixel(x as u32, y as u32).0;
            r_sum[idx] += f64::from(px[0]) / 255.0;
            g_sum[idx] += f64::from(px[1]) / 255.0;
            b_sum[idx] += f64::from(px[2]) / 255.0;
            if x > 0 && x + 1 < w && y > 0 && y + 1 < h {
                let p = y * w + x;
                let gx = luma[p + 1] - luma[p - 1];
                let gy = luma[p + w] - luma[p - w];
                edge_sum[idx] += f64::from((gx * gx + gy * gy).sqrt());
            }
            cnt[idx] += 1;
        }
    }

    let mut cell_lab = [[0.0f32; 3]; G * G];
    let mut cell_edge = [0.0f32; G * G];
    let mut mean_l = 0.0f32;
    let mut mean_a = 0.0f32;
    let mut mean_b = 0.0f32;
    let mut max_edge = 0.0f32;

    for i in 0..(G * G) {
        let n = cnt[i].max(1) as f64;
        let r = f64::from(lumasway_color::srgb_to_linear((r_sum[i] / n) as f32));
        let g = f64::from(lumasway_color::srgb_to_linear((g_sum[i] / n) as f32));
        let b = f64::from(lumasway_color::srgb_to_linear((b_sum[i] / n) as f32));
        let l = (0.412_221_470_8 * r + 0.536_332_536_3 * g + 0.051_445_992_9 * b).max(0.0).cbrt();
        let m = (0.211_903_498_2 * r + 0.680_699_545_1 * g + 0.107_396_956_6 * b).max(0.0).cbrt();
        let s = (0.088_302_461_9 * r + 0.281_718_837_6 * g + 0.629_978_700_5 * b).max(0.0).cbrt();
        let ok_l = (0.210_454_255_3 * l + 0.793_617_785_0 * m - 0.004_072_046_8 * s) as f32;
        let ok_a = (1.977_998_495_1 * l - 2.428_592_205_0 * m + 0.450_593_709_9 * s) as f32;
        let ok_b = (0.025_904_037_1 * l + 0.782_771_766_2 * m - 0.808_675_766_0 * s) as f32;
        cell_lab[i] = [ok_l, ok_a, ok_b];
        mean_l += ok_l;
        mean_a += ok_a;
        mean_b += ok_b;

        let e = (edge_sum[i] / n) as f32;
        cell_edge[i] = e;
        if e > max_edge {
            max_edge = e;
        }
    }
    let cells_f = (G * G) as f32;
    mean_l /= cells_f;
    mean_a /= cells_f;
    mean_b /= cells_f;

    let mut sal = [0.0f32; G * G];
    let mut sal_max = 0.0f32;
    let mut sal_sum = 0.0f32;
    let mut max_color_contrast = 0.0f32;
    for cy in 0..G {
        let ny = (cy as f32 + 0.5) / G as f32;
        for cx in 0..G {
            let nx = (cx as f32 + 0.5) / G as f32;
            let i = cy * G + cx;
            let dl = cell_lab[i][0] - mean_l;
            let da = (cell_lab[i][1] - mean_a) * 2.2;
            let db = (cell_lab[i][2] - mean_b) * 2.2;
            let color_c = (dl * dl + da * da + db * db).sqrt();
            if color_c > max_color_contrast {
                max_color_contrast = color_c;
            }
            let edge_c = if max_edge > 0.015 {
                cell_edge[i] / max_edge
            } else {
                0.0
            };
            let dx = nx - 0.5;
            let dy = ny - 0.5;
            let center_w = 0.78 + 0.22 * (-2.8 * (dx * dx + dy * dy)).exp();
            let s = (0.55 * (color_c / 0.30).min(1.5) + 0.45 * edge_c) * center_w;
            sal[i] = s;
            sal_sum += s;
            if s > sal_max {
                sal_max = s;
            }
        }
    }

    if sal_sum < 1e-4 || (luma_std < 0.03 && max_color_contrast < 0.04) {
        return (10.0, None, [0.5, 0.5]);
    }

    let mut sorted_sal = sal;
    sorted_sal.sort_by(|a, b| a.total_cmp(b));
    let sal_median = sorted_sal[sorted_sal.len() / 2];

    let mut entropy = 0.0f32;
    for &s in &sal {
        let p = s / sal_sum;
        if p > 1e-7 {
            entropy -= p * p.ln();
        }
    }
    let h_norm = (entropy / (cells_f.ln())).clamp(0.0, 1.0);
    let concentration = (1.0 - h_norm).clamp(0.0, 1.0);
    let peak_ratio = ((sal_max / sal_median.max(0.02)) - 1.0).clamp(0.0, 4.0) / 4.0;
    let contrast_factor = ((luma_std / 0.14).clamp(0.0, 1.0) * 0.55
        + (max_color_contrast / 0.22).clamp(0.0, 1.0) * 0.45)
        .clamp(0.0, 1.0);

    let clarity = (100.0
        * (0.38 * peak_ratio + 0.32 * (concentration * 4.2).min(1.0) + 0.30 * contrast_factor))
        .clamp(0.0, 100.0);

    // Compute salient bounding box & peak centroid from cells >= 60% of peak saliency.
    let thresh = sal_max * 0.60;
    let mut min_x = G;
    let mut min_y = G;
    let mut max_x = 0usize;
    let mut max_y = 0usize;
    let mut wx = 0.0f32;
    let mut wy = 0.0f32;
    let mut wsum = 0.0f32;
    for cy in 0..G {
        for cx in 0..G {
            let s = sal[cy * G + cx];
            if s >= thresh {
                min_x = min_x.min(cx);
                min_y = min_y.min(cy);
                max_x = max_x.max(cx);
                max_y = max_y.max(cy);
                wx += ((cx as f32 + 0.5) / G as f32) * s;
                wy += ((cy as f32 + 0.5) / G as f32) * s;
                wsum += s;
            }
        }
    }

    let peak = if wsum > 1e-6 {
        [(wx / wsum).clamp(0.05, 0.95), (wy / wsum).clamp(0.05, 0.95)]
    } else {
        [0.5, 0.5]
    };

    let subject_box = if wsum > 1e-6 && clarity >= 26.0 {
        // The last cell occupies only 1/16 of the frame. Expand a single
        // edge cell inward so the minimum 10% ROI remains inside the photo.
        let extent = |lo: usize, hi: usize| {
            let span = ((hi - lo + 1) as f32 / G as f32).max(0.10);
            ((lo as f32 / G as f32).min(1.0 - span), span)
        };
        let (bx, bw) = extent(min_x, max_x);
        let (by, bh) = extent(min_y, max_y);
        Some([bx, by, bw, bh])
    } else {
        None
    };

    (clarity, subject_box, peak)
}

/// Calibrate bit-hash Hamming similarity so random unrelated images (~50% bit match) map near
/// 0.12 while matching compositions (0..12 bit flips) stay cleanly in 0.65..1.00.
fn calibrated_hash_similarity(xor_bits: u64, active_bits: f32) -> f32 {
    let raw = 1.0 - (xor_bits.count_ones() as f32 / active_bits);
    ((raw - 0.42) / 0.58).clamp(0.0, 1.0)
}

/// Pairwise composite visual similarity in `[0.0, 1.0]` (zero-LLM, deterministic).
pub fn visual_similarity(a: &IngestPhotoItem, b: &IngestPhotoItem) -> f32 {
    let fa = &a.fingerprint;
    let fb = &b.fingerprint;
    if !fa.has_visual_features || !fb.has_visual_features {
        // Metadata-only fallback: rely gently on camera/focal/aspect continuity.
        let mut s = 0.55f32;
        if fa.is_portrait != fb.is_portrait {
            s -= 0.15;
        }
        if let (Some(ma), Some(mb)) = (&a.metadata.camera_model, &b.metadata.camera_model)
            && ma != mb
        {
            s -= 0.15;
        }
        return s.clamp(0.0, 1.0);
    }

    let phash_sim = calibrated_hash_similarity(fa.phash ^ fb.phash, 63.0);
    let dhash_sim = calibrated_hash_similarity(fa.dhash ^ fb.dhash, 64.0);

    let spatial_sim = if fa.spatial_lab.len() == fb.spatial_lab.len()
        && fa.spatial_lab.len() >= 3
        && fa.spatial_lab.len().is_multiple_of(3)
    {
        let cells = fa.spatial_lab.len() / 3;
        let mut dist_sum = 0.0f32;
        for c in 0..cells {
            let i = c * 3;
            let dl = fa.spatial_lab[i] - fb.spatial_lab[i];
            let da = (fa.spatial_lab[i + 1] - fb.spatial_lab[i + 1]) * 2.4;
            let db = (fa.spatial_lab[i + 2] - fb.spatial_lab[i + 2]) * 2.4;
            dist_sum += (dl * dl + da * da + db * db).sqrt();
        }
        let mean_dist = dist_sum / cells as f32;
        (-3.8 * mean_dist).exp().clamp(0.0, 1.0)
    } else {
        0.5
    };

    let hist_sim = if fa.color_hist.len() == fb.color_hist.len() && !fa.color_hist.is_empty() {
        let inter: f32 = fa
            .color_hist
            .iter()
            .zip(&fb.color_hist)
            .map(|(x, y)| x.min(*y))
            .sum();
        inter.clamp(0.0, 1.0)
    } else {
        0.5
    };

    let mut score = 0.34 * phash_sim + 0.22 * dhash_sim + 0.28 * spatial_sim + 0.16 * hist_sim;

    // Soft photographic intent cues (prevent landscape/portrait or dual-body mis-grouping).
    if fa.is_portrait != fb.is_portrait {
        score -= 0.10;
    }
    if let (Some(f1), Some(f2)) = (a.metadata.focal_length_mm, b.metadata.focal_length_mm)
        && f1 > 0.0
        && f2 > 0.0
    {
        let ratio = f1.max(f2) / f1.min(f2);
        if ratio > 1.6 {
            score -= 0.06;
        }
    }
    if let (Some(m1), Some(m2)) = (&a.metadata.camera_model, &b.metadata.camera_model)
        && m1 != m2
    {
        score -= 0.08;
    }

    score.clamp(0.0, 1.0)
}

/// Structural similarity used for exposure-bracket detection (ignores brightness shift).
fn structural_similarity(a: &IngestPhotoItem, b: &IngestPhotoItem) -> f32 {
    if !a.fingerprint.has_visual_features || !b.fingerprint.has_visual_features {
        return 0.0;
    }
    let phash_sim = calibrated_hash_similarity(a.fingerprint.phash ^ b.fingerprint.phash, 63.0);
    let dhash_sim = calibrated_hash_similarity(a.fingerprint.dhash ^ b.fingerprint.dhash, 64.0);
    0.58 * phash_sim + 0.42 * dhash_sim
}

/// Chronological sequence-preserving hybrid grouping engine (Platt/Cooper adaptive log-gap +
/// multi-cue classical visual similarity).
pub fn group_analyzed_items(items: &[IngestPhotoItem], raw_options: &GroupingOptions) -> Vec<PhotoGroup> {
    if items.is_empty() {
        return Vec::new();
    }
    let opts = raw_options.normalized();
    let n = items.len();

    // Compute adjacent capture-time deltas in seconds.
    let mut deltas = vec![0.0f64; n];
    let mut log_gaps = vec![0.0f64; n];
    for i in 1..n {
        let dt = match (
            items[i - 1].metadata.capture_epoch_ms,
            items[i].metadata.capture_epoch_ms,
        ) {
            (Some(t0), Some(t1)) if t1 >= t0 => (t1 - t0) as f64 / 1000.0,
            _ => 0.0,
        };
        deltas[i] = dt;
        log_gaps[i] = (dt + 1.0).ln();
    }

    // Platt/Cooper adaptive log-time-gap boundary flags (sliding window of +/- 4 neighbors).
    let mut adaptive_breaks = vec![false; n];
    if opts.adaptive_time_gap && n >= 4 {
        for i in 1..n {
            let dt = deltas[i];
            if dt <= opts.burst_time_gap_secs.max(8.0) {
                continue;
            }
            let start = i.saturating_sub(4).max(1);
            let end = (i + 5).min(n);
            let mut neighbors = Vec::with_capacity(8);
            for (j, &lg) in log_gaps[start..end].iter().enumerate() {
                if start + j != i {
                    neighbors.push(lg);
                }
            }
            if neighbors.len() >= 2 {
                let mean = neighbors.iter().sum::<f64>() / neighbors.len() as f64;
                let var = neighbors
                    .iter()
                    .map(|&v| (v - mean) * (v - mean))
                    .sum::<f64>()
                    / neighbors.len() as f64;
                let std_dev = var.sqrt().max(0.55);
                if log_gaps[i] > mean + 1.35 * std_dev {
                    adaptive_breaks[i] = true;
                }
            }
        }
    }

    // Partition along chronological order.
    let mut raw_groups: Vec<Vec<usize>> = Vec::new();
    let mut group_sims: Vec<Vec<f32>> = Vec::new();
    let mut current = vec![0usize];
    let mut current_sims: Vec<f32> = Vec::new();

    for i in 1..n {
        let has_both_times = items[i - 1].metadata.capture_epoch_ms.is_some()
            && items[i].metadata.capture_epoch_ms.is_some();
        let dt = deltas[i];
        let prev_idx = *current.last().unwrap();
        let anchor_idx = current[0];
        let sim_prev = visual_similarity(&items[prev_idx], &items[i]);
        let sim_anchor = visual_similarity(&items[anchor_idx], &items[i]);
        let effective_sim = sim_prev.max(sim_anchor * 0.92);

        let luma_diff =
            (items[prev_idx].fingerprint.mean_luma - items[i].fingerprint.mean_luma).abs();
        let ev_diff = match (
            items[prev_idx].metadata.exposure_bias_ev,
            items[i].metadata.exposure_bias_ev,
        ) {
            (Some(e0), Some(e1)) => (e0 - e1).abs(),
            _ => 0.0,
        };
        let is_bracket_step = opts.detect_brackets
            && has_both_times
            && dt <= 5.0
            && items[prev_idx].fingerprint.is_portrait == items[i].fingerprint.is_portrait
            && structural_similarity(&items[prev_idx], &items[i]) >= 0.68
            && (luma_diff >= 0.08 || ev_diff >= 0.33);

        // Guard against single-linkage chaining drift over long sequences:
        // once a non-burst group grows past 3 frames, keep a gentle tie back to the group anchor.
        let anchor_floor = (opts.similarity_threshold - 0.18).max(0.30);
        let drift_ok = current.len() <= 3
            || sim_anchor >= anchor_floor
            || sim_prev >= (opts.similarity_threshold + 0.10).min(0.94);

        let stay_in_group = match hardware_burst_decision(
            &items[prev_idx],
            &items[i],
            has_both_times,
            dt,
            &opts,
        ) {
            Some(hard) => hard,
            None if opts.preset == GroupingPreset::BurstSessions => {
                // Burst-sessions fallback when camera did not record MakerNote burst sequence numbers:
                // keep only tight rapid-fire sequences (or exposure brackets), splitting cleanly on
                // any shutter release pause (> burst_time_gap_secs or sudden cadence drop).
                if is_bracket_step {
                    true
                } else if has_both_times && dt <= opts.burst_time_gap_secs {
                    let cadence_break = if current.len() >= 2 {
                        let prev_gaps: Vec<f64> = current
                            .windows(2)
                            .map(|w| match (
                                items[w[0]].metadata.capture_epoch_ms,
                                items[w[1]].metadata.capture_epoch_ms,
                            ) {
                                (Some(t0), Some(t1)) if t1 >= t0 => (t1 - t0) as f64 / 1000.0,
                                _ => 0.0,
                            })
                            .collect();
                        let mut sorted = prev_gaps;
                        sorted.sort_by(|a, b| a.total_cmp(b));
                        let med = sorted[sorted.len() / 2];
                        med <= 0.40 && dt > (med * 3.5).max(0.85)
                    } else {
                        false
                    };
                    !cadence_break && (dt <= 0.45 || effective_sim >= 0.48)
                } else {
                    false
                }
            }
            None => {
                if has_both_times && dt > opts.max_time_gap_secs {
                    false
                } else if is_bracket_step {
                    true
                } else if has_both_times && dt <= opts.burst_time_gap_secs {
                    // Burst Lock: slightly relaxed visual similarity so fast action bursts stay grouped.
                    let burst_thresh = (opts.similarity_threshold - 0.10).max(0.45);
                    effective_sim >= burst_thresh
                } else if has_both_times && adaptive_breaks[i] {
                    // Adaptive temporal spike: only stay together if visual content is very close.
                    let strict_thresh = (opts.similarity_threshold + 0.12).min(0.92);
                    effective_sim >= strict_thresh && drift_ok
                } else {
                    effective_sim >= opts.similarity_threshold && drift_ok
                }
            }
        };

        if stay_in_group {
            current.push(i);
            current_sims.push(effective_sim);
        } else {
            raw_groups.push(current);
            group_sims.push(current_sims);
            current = vec![i];
            current_sims = Vec::new();
        }
    }
    raw_groups.push(current);
    group_sims.push(current_sims);

    // Optional near-window merge when preserve_shooting_order == false (A-B-A recovery within 180s).
    if !opts.preserve_shooting_order && raw_groups.len() >= 3 {
        let merge_thresh = (opts.similarity_threshold + 0.10).min(0.92);
        let mut idx = 0usize;
        while idx + 2 < raw_groups.len() {
            let a_last = *raw_groups[idx].last().unwrap();
            let c_first = raw_groups[idx + 2][0];
            let dt = match (
                items[a_last].metadata.capture_epoch_ms,
                items[c_first].metadata.capture_epoch_ms,
            ) {
                (Some(t0), Some(t1)) if t1 >= t0 => (t1 - t0) as f64 / 1000.0,
                _ => f64::INFINITY,
            };
            if dt <= opts.max_time_gap_secs.min(180.0)
                && visual_similarity(&items[a_last], &items[c_first]) >= merge_thresh
            {
                let c_items = raw_groups.remove(idx + 2);
                let c_sims = group_sims.remove(idx + 2);
                raw_groups[idx].extend(c_items);
                group_sims[idx].extend(c_sims);
                continue;
            }
            idx += 1;
        }
    }

    // Materialize PhotoGroup records with kind classification, human-readable reasons, and best cover.
    raw_groups
        .into_iter()
        .zip(group_sims)
        .enumerate()
        .map(|(g_idx, (indices, sims))| {
            let group_num = g_idx + 1;
            let first = &items[indices[0]];
            let last = &items[*indices.last().unwrap()];
            let duration_secs = match (
                first.metadata.capture_epoch_ms,
                last.metadata.capture_epoch_ms,
            ) {
                (Some(t0), Some(t1)) if t1 >= t0 => (t1 - t0) as f64 / 1000.0,
                _ => 0.0,
            };
            let avg_similarity = if sims.is_empty() {
                1.0
            } else {
                sims.iter().sum::<f32>() / sims.len() as f32
            };

            let mut step_gaps: Vec<f64> = indices
                .windows(2)
                .map(|w| match (
                    items[w[0]].metadata.capture_epoch_ms,
                    items[w[1]].metadata.capture_epoch_ms,
                ) {
                    (Some(t0), Some(t1)) if t1 >= t0 => (t1 - t0) as f64 / 1000.0,
                    _ => 0.0,
                })
                .collect();
            step_gaps.sort_by(|a, b| a.total_cmp(b));
            let median_gap = if step_gaps.is_empty() {
                0.0
            } else {
                step_gaps[step_gaps.len() / 2]
            };

            let (min_luma, max_luma) = indices.iter().fold((1.0f32, 0.0f32), |(lo, hi), &idx| {
                let l = items[idx].fingerprint.mean_luma;
                (lo.min(l), hi.max(l))
            });
            let luma_span = max_luma - min_luma;
            let avg_struct = if indices.len() >= 2 {
                indices
                    .windows(2)
                    .map(|w| structural_similarity(&items[w[0]], &items[w[1]]))
                    .sum::<f32>()
                    / (indices.len() - 1) as f32
            } else {
                1.0
            };

            let (min_ev, max_ev) =
                indices.iter().fold((f32::INFINITY, f32::NEG_INFINITY), |(lo, hi), &idx| {
                    if let Some(ev) = items[idx].metadata.exposure_bias_ev {
                        (lo.min(ev), hi.max(ev))
                    } else {
                        (lo, hi)
                    }
                });
            let ev_span = if min_ev.is_finite() && max_ev.is_finite() {
                max_ev - min_ev
            } else {
                0.0
            };

            let has_hardware_seq = indices.len() >= 2
                && indices
                    .iter()
                    .all(|&idx| items[idx].metadata.burst_sequence_number.is_some_and(|n| n > 0));
            let has_hardware_burst_id = indices.len() >= 2
                && first.metadata.burst_id.is_some()
                && indices
                    .iter()
                    .all(|&idx| items[idx].metadata.burst_id == first.metadata.burst_id);

            let kind = if indices.len() == 1 {
                GroupKind::Single
            } else if opts.detect_brackets
                && median_gap <= 5.0
                && avg_struct >= 0.66
                && (luma_span >= 0.10 || ev_span >= 0.5)
            {
                GroupKind::Bracket
            } else if has_hardware_seq
                || has_hardware_burst_id
                || median_gap <= opts.burst_time_gap_secs.min(2.5)
            {
                GroupKind::Burst
            } else {
                GroupKind::Similar
            };

            let burst_source = if kind == GroupKind::Burst {
                if has_hardware_seq {
                    let vendor = first
                        .metadata
                        .maker_note_vendor
                        .as_deref()
                        .unwrap_or("camera");
                    Some(format!("{vendor}-sequence"))
                } else if has_hardware_burst_id {
                    Some("burst-id".into())
                } else {
                    Some("timing-burst".into())
                }
            } else {
                None
            };

            let approx_fps = if kind == GroupKind::Burst && indices.len() >= 2 && duration_secs >= 0.08
            {
                let fps = ((indices.len() - 1) as f64 / duration_secs) as f32;
                if (0.5..=120.0).contains(&fps) {
                    Some((fps * 10.0).round() / 10.0)
                } else {
                    None
                }
            } else {
                None
            };

            let best_idx = recommended_cover(items, &indices, kind).unwrap();

            let count = indices.len();
            let sim_pct = (avg_similarity * 100.0).round() as u32;
            let (label_zh, label_en, reason_zh, reason_en) = match kind {
                GroupKind::Burst => {
                    let fps_zh = approx_fps
                        .map(|f| format!(" · ~{f:.1} fps"))
                        .unwrap_or_default();
                    let fps_en = approx_fps
                        .map(|f| format!(" · ~{f:.1} fps"))
                        .unwrap_or_default();
                    if has_hardware_seq {
                        (
                            format!("连拍 · {count} 张"),
                            format!("Burst · {count}"),
                            format!(
                                "相机连拍序列 · 历时 {duration_secs:.1}s{fps_zh} · 相似度 {sim_pct}%"
                            ),
                            format!(
                                "Camera burst sequence · {duration_secs:.1}s{fps_en} · {sim_pct}% match"
                            ),
                        )
                    } else {
                        (
                            format!("连拍 · {count} 张"),
                            format!("Burst · {count}"),
                            format!("中位间隔 {median_gap:.1}s{fps_zh} · 内容相似度 {sim_pct}%"),
                            format!("Median gap {median_gap:.1}s{fps_en} · {sim_pct}% visual match"),
                        )
                    }
                }
                GroupKind::Bracket => (
                    format!("包围曝光 · {count} 张"),
                    format!("Bracket · {count}"),
                    format!("构图一致 ({:.0}%) · 亮度跨度 {:.0}%", avg_struct * 100.0, luma_span * 100.0),
                    format!("Aligned framing ({:.0}%) · {:.0}% luma span", avg_struct * 100.0, luma_span * 100.0),
                ),
                GroupKind::Similar => (
                    format!("相似场景 · {count} 张"),
                    format!("Similar Scene · {count}"),
                    format!("历时 {} · 内容相似度 {sim_pct}%", format_duration_zh(duration_secs)),
                    format!("Span {} · {sim_pct}% visual match", format_duration_en(duration_secs)),
                ),
                GroupKind::Single => (
                    "独立画面".into(),
                    "Single Shot".into(),
                    "与前后画面时间或内容明显不同".into(),
                    "Distinct timing or visual framing".into(),
                ),
            };

            let camera_summary = first.metadata.camera_model.clone().or_else(|| {
                first.metadata.camera_make.clone()
            });

            PhotoGroup {
                id: format!("group-{group_num:03}"),
                index: group_num,
                kind,
                label_zh,
                label_en,
                reason_zh,
                reason_en,
                item_ids: indices.iter().map(|&idx| items[idx].id.clone()).collect(),
                recommended_cover_id: items[best_idx].id.clone(),
                start_time_iso: first.metadata.capture_time_iso.clone(),
                end_time_iso: last.metadata.capture_time_iso.clone(),
                duration_secs,
                avg_similarity,
                camera_summary,
                burst_source,
                approx_fps,
            }
        })
        .collect()
}

/// Evaluate camera hardware burst boundaries (Sony MakerNote `0xB04A`/`0xB049` or explicit `burst_id`).
/// Returns `Some(true)` to lock frames into the same shutter burst, `Some(false)` to split on a new
/// shutter press or single shot, or `None` to defer to timing + visual similarity rules.
fn hardware_burst_decision(
    prev: &IngestPhotoItem,
    curr: &IngestPhotoItem,
    has_both_times: bool,
    dt: f64,
    opts: &GroupingOptions,
) -> Option<bool> {
    if !opts.respect_camera_burst_sequences {
        return None;
    }
    if let (Some(m0), Some(m1)) = (&prev.metadata.camera_model, &curr.metadata.camera_model)
        && m0 != m1
    {
        return Some(false);
    }

    if let (Some(id0), Some(id1)) = (&prev.metadata.burst_id, &curr.metadata.burst_id) {
        return Some(id0 == id1);
    }

    if let (Some(p), Some(c)) = (
        prev.metadata.burst_sequence_number,
        curr.metadata.burst_sequence_number,
    ) {
        // Explicit single shot (seq == 0) in BurstSessions mode always stays separated from bursts.
        if p == 0 || c == 0 {
            return if opts.preset == GroupingPreset::BurstSessions {
                Some(false)
            } else {
                None
            };
        }
        // Shutter released and pressed again -> sequence counter resets (e.g. 8 -> 1) or decreases.
        if c == 1 || c <= p {
            return Some(false);
        }
        // Monotonic progression within a single shutter press (allow tiny gaps <= 3 if a frame was deleted).
        let step = c - p;
        if step <= 3 && (!has_both_times || dt <= 2.5) {
            return Some(true);
        }
        return Some(false);
    }

    None
}

fn recommended_cover(
    items: &[IngestPhotoItem],
    members: &[usize],
    kind: GroupKind,
) -> Option<usize> {
    let analyzed = || {
        members
            .iter()
            .map(|&i| &items[i])
            .filter(|item| item.fingerprint.has_visual_features)
    };
    let local_source = analyzed()
        .next()
        .and_then(|item| item.triage.focus_exposure);
    let use_local_exposure = kind != GroupKind::Bracket
        && local_source.is_some_and(|sample| {
            analyzed().all(|item| {
                item.triage
                    .focus_exposure
                    .is_some_and(|local| local.source == sample.source)
            })
        });
    let use_eyes = kind == GroupKind::Burst
        && analyzed()
            .all(|item| item.triage.face_count == Some(1) && item.triage.eye_detail.is_some());
    let use_eye_state = use_eyes
        && analyzed().all(|item| {
            item.triage
                .eye_detail
                .is_some_and(|eye| eye.openness.is_some())
        });
    members.iter().copied().max_by(|&a, &b| {
        cover_rank_score(&items[a], use_local_exposure, use_eyes, use_eye_state).total_cmp(
            &cover_rank_score(&items[b], use_local_exposure, use_eyes, use_eye_state),
        )
    })
}

fn cover_rank_score(
    item: &IngestPhotoItem,
    use_local_exposure: bool,
    use_eyes: bool,
    use_eye_state: bool,
) -> f32 {
    if !item.fingerprint.has_visual_features {
        return -1.0;
    }
    let exposure = item
        .triage
        .focus_exposure
        .filter(|_| use_local_exposure)
        .map_or(item.fingerprint.exposure_score, |local| {
            (100.0 - 0.9 * local.highlight_clip_pct - 0.65 * local.shadow_clip_pct)
                .clamp(0.0, 100.0)
        });
    let subject = item.triage.focus_roi_sharpness;
    let focus = item
        .triage
        .eye_detail
        .filter(|_| use_eyes)
        .map_or(subject, |eye| 0.55 * subject + 0.45 * eye.sharpness);
    let base = 0.60 * focus + 0.15 * item.fingerprint.sharpness_score + 0.25 * exposure;
    let technical_severity = item
        .triage
        .issues
        .iter()
        .filter(|issue| {
            matches!(
                issue.kind,
                QualityIssueKind::OutOfFocus | QualityIssueKind::MotionBlur
            ) || (issue.kind == QualityIssueKind::ExposureIssue
                && issue.source != "rust-core-focus-exposure")
        })
        .map(|issue| issue.severity)
        .max();
    let penalty = match technical_severity {
        Some(IssueSeverity::Critical) => 28.0,
        Some(IssueSeverity::Warning) => 10.0,
        None => 0.0,
    };
    let closed_eye_penalty = if use_eye_state
        && item
            .triage
            .issues
            .iter()
            .any(|issue| issue.kind == QualityIssueKind::PossibleClosedEyes)
    {
        12.0
    } else {
        0.0
    };
    (base - penalty - closed_eye_penalty).clamp(0.0, 100.0)
}

fn flag_possible_closed_eyes(items: &mut [IngestPhotoItem], members: &[usize]) {
    let eye_ratios = |item: &IngestPhotoItem| {
        if item.fingerprint.has_visual_features && item.triage.face_count == Some(1) {
            item.triage.eye_detail?.openness
        } else {
            None
        }
    };
    let reference = members
        .iter()
        .filter_map(|&idx| eye_ratios(&items[idx]))
        .filter(|ratios| ratios.iter().all(|v| (0.20..=1.0).contains(v)))
        .max_by(|a, b| a[0].min(a[1]).total_cmp(&b[0].min(b[1])));
    let Some(reference) = reference else {
        return;
    };
    for &idx in members {
        let item = &mut items[idx];
        let Some(ratios) = eye_ratios(item) else {
            continue;
        };
        if ratios
            .into_iter()
            .zip(reference)
            .all(|(current, open)| (0.0..=0.13).contains(&current) && current <= 0.60 * open)
        {
            item.triage.issues.push(QualityIssue {
                kind: QualityIssueKind::PossibleClosedEyes,
                severity: IssueSeverity::Warning,
                confidence: 0.7,
                reason_zh: format!("双眼开合比明显低于同组帧（{:.2} / {:.2}），请复核是否闭眼", ratios[0], ratios[1]),
                reason_en: format!("Both eyes appear narrower than in a burst peer ({:.2} / {:.2}); review for closed eyes", ratios[0], ratios[1]),
                source: "rust-core-group".into(),
            });
            item.triage.max_severity = item.triage.issues.iter().map(|i| i.severity).max();
        }
    }
}

/// Idempotent post-grouping triage pass: computes intra-group relative sharpness for multi-frame
/// bursts/scenes, flags frames whose focus ROI dropped significantly below the group's sharpest
/// frame, and refreshes each group's `recommended_cover_id`.
pub(crate) fn apply_group_triage_and_cover_pass(
    items: &mut [IngestPhotoItem],
    groups: &mut [PhotoGroup],
) {
    // Strip previous group-relative issues so regrouping is 100% idempotent.
    for item in items.iter_mut() {
        item.triage.group_relative_sharpness = None;
        item.triage
            .issues
            .retain(|iss| iss.source != "rust-core-group");
        item.triage.max_severity = item.triage.issues.iter().map(|i| i.severity).max();
    }

    let id_to_idx: HashMap<String, usize> = items
        .iter()
        .enumerate()
        .map(|(idx, item)| (item.id.clone(), idx))
        .collect();

    for group in groups.iter_mut() {
        let member_indices: Vec<usize> = group
            .item_ids
            .iter()
            .filter_map(|id| id_to_idx.get(id).copied())
            .collect();
        if member_indices.is_empty() {
            continue;
        }

        if member_indices.len() >= 2 && matches!(group.kind, GroupKind::Burst | GroupKind::Similar) {
            let best_roi = member_indices
                .iter()
                .map(|&idx| &items[idx])
                .filter(|item| item.fingerprint.has_visual_features)
                .map(|item| item.triage.focus_roi_sharpness)
                .fold(0.0f32, f32::max);

            for &idx in &member_indices {
                let item = &mut items[idx];
                if !item.fingerprint.has_visual_features || best_roi < 35.0 {
                    continue;
                }
                let triage = &mut item.triage;
                let roi = triage.focus_roi_sharpness;
                let rel = (roi / best_roi).clamp(0.0, 1.5);
                triage.group_relative_sharpness = Some(rel);

                let has_focus_or_blur = triage.issues.iter().any(|iss| {
                    matches!(
                        iss.kind,
                        QualityIssueKind::OutOfFocus | QualityIssueKind::MotionBlur
                    )
                });
                if !has_focus_or_blur {
                    let pct = (rel * 100.0).round() as u32;
                    if rel < 0.48 && roi < 58.0 {
                        triage.issues.push(QualityIssue {
                            kind: QualityIssueKind::OutOfFocus,
                            severity: IssueSeverity::Critical,
                            confidence: ((0.65 - rel) / 0.45).clamp(0.55, 0.95),
                            reason_zh: format!(
                                "连拍组内对焦明显落后（锐度仅为本组最佳帧的 {pct}%）"
                            ),
                            reason_en: format!(
                                "Clearly softer than burst peer (focus sharpness {pct}% of group best)"
                            ),
                            source: "rust-core-group".into(),
                        });
                    } else if rel < 0.65 && roi < 64.0 {
                        triage.issues.push(QualityIssue {
                            kind: QualityIssueKind::OutOfFocus,
                            severity: IssueSeverity::Warning,
                            confidence: ((0.72 - rel) / 0.40).clamp(0.42, 0.82),
                            reason_zh: format!(
                                "连拍组内对焦偏软（锐度为本组最佳帧的 {pct}%）"
                            ),
                            reason_en: format!(
                                "Softer than burst peer (focus sharpness {pct}% of group best)"
                            ),
                            source: "rust-core-group".into(),
                        });
                    }
                    triage.max_severity = triage.issues.iter().map(|i| i.severity).max();
                }
            }
        }

        if group.kind == GroupKind::Burst {
            flag_possible_closed_eyes(items, &member_indices);
        }
        if let Some(best_idx) = recommended_cover(items, &member_indices, group.kind) {
            group.recommended_cover_id = items[best_idx].id.clone();
        }
    }
}

fn format_duration_zh(secs: f64) -> String {
    if secs < 60.0 {
        format!("{secs:.0}秒")
    } else if secs < 3600.0 {
        format!("{:.1}分钟", secs / 60.0)
    } else {
        format!("{:.1}小时", secs / 3600.0)
    }
}

fn format_duration_en(secs: f64) -> String {
    if secs < 60.0 {
        format!("{secs:.0}s")
    } else if secs < 3600.0 {
        format!("{:.1}m", secs / 60.0)
    } else {
        format!("{:.1}h", secs / 3600.0)
    }
}

/// Execute non-destructive batch copy from SD card / source folder into organized local directories.
pub fn execute_batch_copy(request: &BatchCopyRequest) -> Result<BatchCopyReport, ImagingError> {
    execute_batch_copy_with_progress(request, None)
}

/// Reports processed items, including skips and failures. The final report determines success.
pub fn execute_batch_copy_with_progress(
    request: &BatchCopyRequest,
    progress: Option<IngestProgress<'_>>,
) -> Result<BatchCopyReport, ImagingError> {
    let dest_root = PathBuf::from(&request.destination_dir);
    if !request.dry_run {
        fs::create_dir_all(&dest_root).map_err(|source| ImagingError::Io {
            path: dest_root.display().to_string(),
            source,
        })?;
    }

    let decision_map: HashMap<&str, &CullDecision> = request
        .decisions
        .iter()
        .map(|d| (d.item_id.as_str(), d))
        .collect();

    let mut group_by_item: HashMap<&str, &PhotoGroup> = HashMap::new();
    for group in &request.catalog.groups {
        for id in &group.item_ids {
            group_by_item.insert(id.as_str(), group);
        }
    }

    let selected: Vec<&IngestPhotoItem> = request
        .catalog
        .items
        .iter()
        .filter(|item| {
            let flag = decision_map
                .get(item.id.as_str())
                .map(|d| d.flag)
                .unwrap_or(CullFlag::Unflagged);
            match request.scope {
                ImportScope::All => true,
                ImportScope::PickedOnly => flag == CullFlag::Picked,
                ImportScope::Unrejected => flag != CullFlag::Rejected,
            }
        })
        .collect();

    let mut records = Vec::with_capacity(selected.len());
    let mut errors = Vec::new();
    let mut copied_files = 0usize;
    let mut skipped_existing_files = 0usize;
    let mut failed_files = 0usize;
    let mut xmp_written = 0usize;
    let mut total_bytes_copied = 0u64;

    // Include upcoming imports, even if the RAW and JPEG are separate items and
    // the first sidecar would otherwise be written before its sibling arrives.
    let mut sidecars = xmp::SidecarNames::default();
    if request.write_xmp_sidecars && !request.reference_only {
        for item in &selected {
            let group = group_by_item.get(item.id.as_str()).copied();
            let dir = resolve_item_target_dir(&dest_root, request.layout, item, group);
            for path in std::iter::once(&item.primary_path).chain(item.companion_path.iter()) {
                if let Some(name) = Path::new(path).file_name() {
                    sidecars.note(&dir.join(name));
                }
            }
        }
    }

    for (processed, item) in selected.iter().enumerate() {
        // Count the previous item even when its branch ended with an early continue.
        if let Some(report) = progress {
            report(processed, selected.len());
        }
        let group = group_by_item.get(item.id.as_str()).copied();
        let group_id = group.map(|g| g.id.clone()).unwrap_or_else(|| "group-000".into());

        if request.reference_only {
            records.push(CopiedItemRecord {
                item_id: item.id.clone(),
                group_id,
                source_primary: item.primary_path.clone(),
                dest_primary: item.primary_path.clone(),
                source_companion: item.companion_path.clone(),
                dest_companion: item.companion_path.clone(),
                xmp_path: None,
                status: "referenced".into(),
                bytes_copied: 0,
            });
            continue;
        }

        let target_dir = resolve_item_target_dir(&dest_root, request.layout, item, group);

        if !request.dry_run
            && let Err(e) = fs::create_dir_all(&target_dir)
        {
            failed_files += 1;
            errors.push(format!("failed to create `{}`: {e}", target_dir.display()));
            continue;
        }

        let src_primary = PathBuf::from(&item.primary_path);
        let src_companion_opt = item.companion_path.as_ref().map(PathBuf::from);
        let (dst_primary, dst_companion_opt) = match resolve_collision_safe_destinations(
            &target_dir,
            &src_primary,
            src_companion_opt.as_deref(),
            &item.display_name,
            request.skip_existing,
        ) {
            Ok(pair) => pair,
            Err(err) => {
                failed_files += 1;
                errors.push(format!(
                    "failed resolving destination for `{}`: {err}",
                    src_primary.display()
                ));
                continue;
            }
        };

        let mut item_bytes = 0u64;
        let primary_status = copy_or_skip_file(
            &src_primary,
            &dst_primary,
            request.skip_existing,
            request.dry_run,
        );

        let (status_label, primary_ok) = match primary_status {
            Ok(CopyOutcome::Copied(bytes)) => {
                copied_files += 1;
                item_bytes += bytes;
                total_bytes_copied += bytes;
                ("copied".to_string(), true)
            }
            Ok(CopyOutcome::SkippedExisting) => {
                skipped_existing_files += 1;
                ("skipped-existing".to_string(), true)
            }
            Ok(CopyOutcome::DryRun(bytes)) => {
                item_bytes += bytes;
                ("dry-run".to_string(), true)
            }
            Err(err) => {
                failed_files += 1;
                errors.push(format!("failed copying `{}`: {err}", src_primary.display()));
                ("failed".to_string(), false)
            }
        };

        let mut dest_companion_str = None;
        if let (Some(src_comp), Some(dst_comp)) = (&src_companion_opt, &dst_companion_opt) {
            dest_companion_str = Some(dst_comp.display().to_string());
            match copy_or_skip_file(src_comp, dst_comp, request.skip_existing, request.dry_run) {
                Ok(CopyOutcome::Copied(bytes)) => {
                    copied_files += 1;
                    item_bytes += bytes;
                    total_bytes_copied += bytes;
                }
                Ok(CopyOutcome::SkippedExisting) => {
                    skipped_existing_files += 1;
                }
                Ok(CopyOutcome::DryRun(bytes)) => {
                    item_bytes += bytes;
                }
                Err(err) => {
                    failed_files += 1;
                    errors.push(format!(
                        "failed copying companion `{}`: {err}",
                        src_comp.display()
                    ));
                }
            }
        }

        let mut xmp_path_str = None;
        if primary_ok && request.write_xmp_sidecars {
            sidecars.note(&dst_primary);
            if let Some(companion) = &dst_companion_opt {
                sidecars.note(companion);
            }
            if let Some(decision) = decision_map.get(item.id.as_str()).copied()
                && (decision.flag != CullFlag::Unflagged
                    || decision.rating > 0
                    || decision.color_label != ColorLabel::None)
            {
                let mut write = || -> std::io::Result<bool> {
                    let path = sidecars.resolve(&dst_primary)?;
                    if request.dry_run {
                        xmp_path_str = Some(path.display().to_string());
                        return Ok(false);
                    }
                    let changed = xmp::write(&path, decision, &group_id,
                        item.fingerprint.sharpness_score, &item.triage)?;
                    xmp_path_str = Some(path.display().to_string());
                    Ok(changed)
                };
                match write() {
                    Ok(true) => xmp_written += 1,
                    Ok(false) => {}
                    Err(err) => errors.push(format!(
                        "failed writing XMP for `{}`: {err}", dst_primary.display()
                    )),
                }
            }
        }

        records.push(CopiedItemRecord {
            item_id: item.id.clone(),
            group_id,
            source_primary: item.primary_path.clone(),
            dest_primary: dst_primary.display().to_string(),
            source_companion: item.companion_path.clone(),
            dest_companion: dest_companion_str,
            xmp_path: xmp_path_str,
            status: status_label,
            bytes_copied: item_bytes,
        });
    }

    if let Some(report) = progress {
        report(selected.len(), selected.len());
    }

    let manifest_path = if request.write_cull_manifest {
        let path = dest_root.join("lumasway-cull.json");
        if !request.dry_run {
            let manifest = serde_json::json!({
                "schemaVersion": "lumasway-cull/v1",
                "sourceDir": request.catalog.source_dir,
                "destinationDir": request.destination_dir,
                "layout": request.layout,
                "scope": request.scope,
                "grouping": request.catalog.grouping,
                "groups": request.catalog.groups,
                "decisions": request.decisions,
                "records": records,
            });
            let bytes = serde_json::to_vec_pretty(&manifest)
                .map_err(|e| ImagingError::Encode(e.to_string()))?;
            fs::write(&path, bytes).map_err(|source| ImagingError::Io {
                path: path.display().to_string(),
                source,
            })?;
        }
        Some(path.display().to_string())
    } else {
        None
    };

    Ok(BatchCopyReport {
        destination_dir: request.destination_dir.clone(),
        dry_run: request.dry_run,
        selected_items: selected.len(),
        copied_files,
        skipped_existing_files,
        failed_files,
        xmp_written,
        total_bytes_copied,
        manifest_path,
        records,
        errors,
    })
}

fn resolve_item_target_dir(
    root: &Path,
    layout: ImportLayout,
    item: &IngestPhotoItem,
    group: Option<&PhotoGroup>,
) -> PathBuf {
    let date_folder = item
        .metadata
        .capture_time_iso
        .as_deref()
        .and_then(|iso| iso.get(0..10))
        .unwrap_or("Undated");
    let group_folder = match group {
        Some(g) => {
            let kind_tag = match g.kind {
                GroupKind::Burst => "Burst",
                GroupKind::Bracket => "Bracket",
                GroupKind::Similar => "Scene",
                GroupKind::Single => "Single",
            };
            let hhmm = g
                .start_time_iso
                .as_deref()
                .and_then(|iso| iso.get(11..16))
                .map(|t| t.replace(':', ""))
                .unwrap_or_else(|| "0000".into());
            format!("Group-{:03}_{}_{}", g.index, hhmm, kind_tag)
        }
        None => "Group-000".into(),
    };

    match layout {
        ImportLayout::Flat => root.to_path_buf(),
        ImportLayout::ByDate => root.join(date_folder),
        ImportLayout::ByGroup => root.join(group_folder),
        ImportLayout::ByDateAndGroup => root.join(date_folder).join(group_folder),
    }
}

enum CopyOutcome {
    Copied(u64),
    SkippedExisting,
    DryRun(u64),
}

/// Resolve collision-safe destination paths for a primary file and its optional RAW+JPEG
/// companion. If a target file already exists with identical content (same length + SHA-256)
/// and `skip_existing` is enabled, returns the original path so `copy_or_skip_file` skips it.
/// If a target file exists with *different* content, appends a synchronized `_2`, `_3`, ...
/// suffix to both primary and companion so user photos are never silently overwritten.
fn resolve_collision_safe_destinations(
    target_dir: &Path,
    src_primary: &Path,
    src_companion: Option<&Path>,
    fallback_name: &str,
    skip_existing: bool,
) -> Result<(PathBuf, Option<PathBuf>), std::io::Error> {
    let primary_stem = src_primary
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or(fallback_name);
    let primary_ext = src_primary.extension().and_then(|e| e.to_str());
    let comp_ext = src_companion.and_then(|p| p.extension().and_then(|e| e.to_str()));

    let make_path = |stem: &str, ext: Option<&str>| -> PathBuf {
        match ext {
            Some(e) if !e.is_empty() => target_dir.join(format!("{stem}.{e}")),
            _ => target_dir.join(stem),
        }
    };

    let src_primary_len = fs::metadata(src_primary)?.len();
    let src_comp_len = match src_companion {
        Some(p) => Some(fs::metadata(p)?.len()),
        None => None,
    };

    let is_identical_if_exists = |src: &Path, src_len: u64, dst: &Path| -> Result<bool, std::io::Error> {
        if !dst.is_file() {
            return Ok(true);
        }
        if !skip_existing {
            return Ok(false);
        }
        let dst_len = fs::metadata(dst)?.len();
        if dst_len != src_len {
            return Ok(false);
        }
        files_have_same_sha256(src, dst)
    };

    for attempt in 1u32..=9999 {
        let stem = if attempt == 1 {
            primary_stem.to_string()
        } else {
            format!("{primary_stem}_{attempt}")
        };
        let dst_primary = make_path(&stem, primary_ext);
        let dst_comp = src_companion.map(|_| make_path(&stem, comp_ext));

        let primary_ok = is_identical_if_exists(src_primary, src_primary_len, &dst_primary)?;
        let comp_ok = match (src_companion, src_comp_len, &dst_comp) {
            (Some(sc), Some(slen), Some(dc)) => is_identical_if_exists(sc, slen, dc)?,
            _ => true,
        };

        if primary_ok && comp_ok {
            return Ok((dst_primary, dst_comp));
        }
    }

    Ok((
        make_path(&format!("{primary_stem}_dup"), primary_ext),
        src_companion.map(|_| make_path(&format!("{primary_stem}_dup"), comp_ext)),
    ))
}

fn copy_or_skip_file(
    src: &Path,
    dst: &Path,
    skip_existing: bool,
    dry_run: bool,
) -> Result<CopyOutcome, std::io::Error> {
    let src_len = fs::metadata(src)?.len();
    if skip_existing && dst.is_file() {
        let dst_len = fs::metadata(dst)?.len();
        if src_len == dst_len && files_have_same_sha256(src, dst)? {
            return Ok(CopyOutcome::SkippedExisting);
        }
    }
    if dry_run {
        return Ok(CopyOutcome::DryRun(src_len));
    }
    let copied = fs::copy(src, dst)?;
    Ok(CopyOutcome::Copied(copied))
}

fn files_have_same_sha256(a: &Path, b: &Path) -> Result<bool, std::io::Error> {
    Ok(sha256_file(a)? == sha256_file(b)?)
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FileComponent {
    pub item_id: String,
    pub companion: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DuplicateCheck {
    pub sets: Vec<Vec<FileComponent>>,
    pub unreadable: Vec<FileComponent>,
}

// Only scan freshly discovered files. Regrouping and filtering a supplied JSON
// catalog must never open paths. A shared JPEG says nothing about either RAW.
fn check_file_copies(items: &[IngestPhotoItem]) -> DuplicateCheck {
    let mut sizes = BTreeMap::<u64, Vec<(&Path, FileComponent)>>::new();
    let mut unreadable = Vec::new();
    for item in items {
        for (companion, name) in [(false, Some(&item.primary_path)), (true, item.companion_path.as_ref())] {
            let Some(name) = name else { continue };
            let path = Path::new(name);
            let part = FileComponent { item_id: item.id.clone(), companion };
            match path.metadata() {
                Ok(m) if m.is_file() && m.len() > 0 => sizes.entry(m.len()).or_default().push((path, part)),
                _ => unreadable.push(part),
            }
        }
    }
    let mut sets = Vec::new();
    for bucket in sizes.into_values().filter(|v| v.len() > 1) {
        let mut hashes = BTreeMap::<[u8; 32], Vec<FileComponent>>::new();
        for (path, part) in bucket {
            match sha256_file(path) {
                Ok(hash) => hashes.entry(hash).or_default().push(part),
                Err(_) => unreadable.push(part),
            }
        }
        sets.extend(hashes.into_values().filter(|v| v.len() > 1));
    }
    DuplicateCheck { sets, unreadable }
}

fn sha256_file(path: &Path) -> Result<[u8; 32], std::io::Error> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hasher.finalize().into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Rgb;

    #[test]
    fn subject_box_at_final_saliency_cell_expands_inward() {
        for (x, y) in [(15, 15), (15, 4), (8, 15)] {
            let mut rgb = RgbImage::new(16, 16);
            rgb.put_pixel(x, y, Rgb([255, 255, 255]));
            let mut luma = [0.0; 256];
            luma[(16 * y + x) as usize] = 1.0;
            let (_, bounds, _) = compute_classic_saliency(&rgb, &luma, 0.062);
            let [left, top, width, height] = bounds.unwrap();
            assert!(width >= 0.1 && height >= 0.1);
            assert!(left + width <= 1. && top + height <= 1.);
            if x == 15 { assert_eq!(left + width, 1.); }
            if y == 15 { assert_eq!(top + height, 1.); }
        }
    }

    fn make_patterned_image(seed: u8, brightness_shift: i16, blur_radius: u32) -> DynamicImage {
        let mut img = RgbImage::new(160, 120);
        for y in 0..120 {
            for x in 0..160 {
                let (r, g, b) = match seed {
                    0 => {
                        // High-contrast landscape: blue sky top, green hills + sharp grid bottom
                        if y < 55 {
                            (60i16, 130, 220)
                        } else if ((x / 6) + (y / 6)) % 2 == 0 {
                            (40, 145, 55)
                        } else {
                            (25, 95, 38)
                        }
                    }
                    1 => {
                        // Warm sunset portrait-ish blocks with strong vertical bars
                        if !(50..=110).contains(&x) {
                            (210i16, 95, 45)
                        } else if (x / 5) % 2 == 0 {
                            (245, 200, 165)
                        } else {
                            (185, 110, 80)
                        }
                    }
                    _ => {
                        // Dark night neon city with diagonal stripes
                        if (x + y) % 10 < 3 {
                            (235i16, 40, 195)
                        } else {
                            (16, 20, 42)
                        }
                    }
                };
                let clamp = |v: i16| v.clamp(0, 255) as u8;
                img.put_pixel(
                    x,
                    y,
                    Rgb([
                        clamp(r + brightness_shift),
                        clamp(g + brightness_shift),
                        clamp(b + brightness_shift),
                    ]),
                );
            }
        }
        let dyn_img = DynamicImage::ImageRgb8(img);
        if blur_radius > 0 {
            dyn_img.blur(blur_radius as f32)
        } else {
            dyn_img
        }
    }

    #[test]
    fn copies_keep_capture_order_and_separate_companions() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        for (name, bytes) in [("01.arw", "raw1"), ("01.jpg", "jpeg"), ("02.jpg", "diff"),
                              ("03.arw", "raw3"), ("03.jpg", "jpeg"), ("04.jpg", "")] {
            std::fs::write(root.join(name), bytes).unwrap();
        }
        let mut opts = ScanOptions { metadata_only: true, ..Default::default() };
        let before = scan_and_group_directory(root, &opts).unwrap();
        assert!(before.duplicate_check.is_none());
        opts.find_duplicates = true;
        let cat = scan_and_group_directory(root, &opts).unwrap();
        assert_eq!(cat.groups, before.groups);
        let report = cat.duplicate_check.as_ref().unwrap();
        assert_eq!(report.sets.len(), 1);
        assert_eq!(report.sets[0].len(), 2);
        assert!(report.sets[0].iter().all(|p| p.companion));
        assert_eq!(report.unreadable.len(), 1);
        assert_eq!(cat.duplicate_check, regroup_catalog(&cat, &opts.grouping).duplicate_check);
    }

    #[test]
    fn model_free_review_invalidates_mixed_scores_and_never_reads_paths() {
        let mut items = vec![make_synthetic_item("a", 10, 1, 0, 0), make_synthetic_item("b", 20, 1, 0, 0)];
        let grouping = GroupingOptions::default();
        let groups = group_analyzed_items(&items, &grouping);
        assert_eq!(groups.len(), 1);
        items[0].scenes = Some(vec!["people".into()]);
        items[1].triage.analysis_source = "rust-core+apple-vision".into();
        items[1].triage.focus_roi_sharpness = 100.0;
        items[1].triage.face_count = Some(1);
        let mut cat = IngestCatalog {
            duplicate_check: None,
            schema_version: "test".into(), source_dir: String::new(), grouping,
            summary: build_summary(2, 0, false, &items, &groups), items, groups, elapsed_ms: 0,
        };
        cat.groups[0].recommended_cover_id = "b".into();
        isolate_model_free_review(&mut cat);
        assert!(cat.items[0].scenes.is_none());
        assert_eq!(cat.groups[0].recommended_cover_id, "a");
        assert_eq!(cat.summary.visual_fingerprinted_items, 1);
        assert_eq!(cat.items[1].triage.analysis_source, "unknown-rescan-required");
        assert!(cat.items[1].triage.face_count.is_none());
        let first = serde_json::to_value(&cat).unwrap();
        isolate_model_free_review(&mut cat);
        assert_eq!(first, serde_json::to_value(&cat).unwrap());
    }

    fn make_synthetic_item(
        id: &str,
        epoch_ms: i64,
        seed: u8,
        brightness_shift: i16,
        blur_radius: u32,
    ) -> IngestPhotoItem {
        let img = make_patterned_image(seed, brightness_shift, blur_radius);
        let fp = compute_visual_fingerprint(&img, "raster");
        let metadata = IngestPhotoMetadata {
            capture_time_iso: Some(format_epoch_ms_iso(epoch_ms)),
            capture_epoch_ms: Some(epoch_ms),
            time_source: "exif-original".into(),
            camera_make: Some("Sony".into()),
            camera_model: Some("ILCE-7M4".into()),
            lens_model: Some("FE 35mm F1.4 GM".into()),
            focal_length_mm: Some(35.0),
            f_number: Some(2.0),
            exposure_time: Some("1/500s".into()),
            exposure_time_secs: Some(1.0 / 500.0),
            exposure_bias_ev: Some(0.0),
            iso: Some(100),
            width: Some(160),
            height: Some(120),
            orientation: Some(1),
            release_mode: None,
            burst_sequence_number: None,
            burst_id: None,
            focus_point_norm: None,
            ..Default::default()
        };
        let triage = compute_quality_triage(&img, &metadata, &fp);
        IngestPhotoItem {
            id: id.into(),
            primary_path: format!("/mock/{id}.jpg"),
            companion_path: None,
            display_name: format!("{id}.jpg"),
            stem: id.into(),
            extension: "JPG".into(),
            is_raw: false,
            is_raw_jpeg_pair: false,
            total_bytes: 1024,
            sequence_number: extract_trailing_sequence(id),
            metadata,
            fingerprint: fp,
            triage,
            scenes: None,
        }
    }

    #[test]
    fn two_clocks_restore_without_drift_or_mtime_changes() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("first.jpg"), b"fixture").unwrap();
        let mut cat = scan_and_group_directory(dir.path(), &ScanOptions { metadata_only: true, ..Default::default() }).unwrap();
        let a = make_synthetic_item("a", 120_500, 1, 0, 0);
        let mut b = make_synthetic_item("b", 420_600, 2, 0, 0);
        b.metadata.camera_model = Some("Second".into());
        let mut c = make_synthetic_item("c", 410_599, 3, 0, 0);
        c.metadata.camera_model = b.metadata.camera_model.clone();
        let mut d = make_synthetic_item("d", 430_000, 4, 0, 0);
        d.metadata.camera_model = b.metadata.camera_model.clone();
        d.metadata.time_source = "file-mtime".into();
        cat.items = vec![a, c, b, d];
        let ids = ["a".to_owned(), "b".to_owned()];
        let aligned = align_clocks(&cat, &cat.grouping, &ids).unwrap();
        assert_eq!(aligned.items[0].id, "c");
        assert_eq!(aligned.items[0].metadata.capture_epoch_ms, Some(110_499));
        assert_eq!(aligned.items[3].metadata.capture_epoch_ms, Some(430_000));
        let again = align_clocks(&aligned, &cat.grouping, &ids).unwrap();
        assert_eq!(again.items, aligned.items);
        let restored = align_clocks(&again, &cat.grouping, &[]).unwrap();
        for (old, new) in cat.items.iter().zip(&restored.items) {
            assert_eq!(old.id, new.id);
            assert_eq!(old.metadata, new.metadata);
        }
        for bad in [["b", "c"], ["a", "missing"], ["a", "d"]] {
            assert!(align_clocks(&cat, &cat.grouping, &bad.map(String::from)).is_err());
        }
    }

    #[test]
    fn focus_exposure_distinguishes_clipped_subject_from_dark_background() {
        let analyze = |center| {
            let mut item = make_synthetic_item("frame", 1_000, 0, 0, 0);
            item.metadata.focus_point_norm = Some([0.5, 0.5]);
            let image = DynamicImage::ImageRgb8(RgbImage::from_fn(200, 200, |x, y| {
                let value = if (45..155).contains(&x) && (45..155).contains(&y) {
                    if (80..120).contains(&x) && (80..120).contains(&y) {
                        center
                    } else {
                        105
                    }
                } else {
                    0
                };
                image::Rgb([value; 3])
            }));
            item.fingerprint = compute_visual_fingerprint(&image, "test");
            item.triage = compute_quality_triage(&image, &item.metadata, &item.fingerprint);
            item
        };
        let clipped = analyze(255);
        let retained = analyze(120);
        assert!(retained.fingerprint.shadow_clip_pct > 60.0);
        assert_eq!(retained.triage.focus_exposure.unwrap().shadow_clip_pct, 0.0);
        assert!(
            retained
                .triage
                .issues
                .iter()
                .all(|issue| issue.kind != QualityIssueKind::ExposureIssue)
        );
        assert!(clipped.triage.focus_exposure.unwrap().highlight_clip_pct > 90.0);
        assert!(clipped.triage.issues.iter().any(|issue| {
            issue.kind == QualityIssueKind::ExposureIssue
                && issue.severity == IssueSeverity::Warning
        }));

        let mut items = vec![clipped, retained];
        // Hold the focus measurements constant to isolate exposure's effect on ranking.
        items[1].triage.focus_roi_sharpness = items[0].triage.focus_roi_sharpness;
        items[1].fingerprint.sharpness_score = items[0].fingerprint.sharpness_score;
        items[0]
            .triage
            .issues
            .retain(|issue| issue.kind == QualityIssueKind::ExposureIssue);
        items[1].triage.issues.clear();
        assert_eq!(
            recommended_cover(&items, &[0, 1], GroupKind::Burst),
            Some(1)
        );
    }

    #[test]
    fn burst_eye_data_changes_cover_and_requires_an_open_peer_for_warning() {
        let mut open = make_synthetic_item("open", 1_000, 0, 0, 0);
        open.triage = QualityTriage {
            focus_roi_sharpness: 65.0,
            face_count: Some(1),
            eye_detail: Some(EyeDetail {
                sharpness: 58.0,
                openness: Some([0.25, 0.27]),
            }),
            ..QualityTriage::default()
        };
        let mut closed = open.clone();
        closed.id = "closed".into();
        closed.metadata.capture_epoch_ms = Some(1_100);
        closed.triage.eye_detail = Some(EyeDetail {
            sharpness: 85.0,
            openness: Some([0.10, 0.11]),
        });
        let mut items = vec![open, closed];
        let mut groups = group_analyzed_items(&items, &GroupingOptions::default());
        assert_eq!(groups[0].kind, GroupKind::Burst);
        assert_eq!(groups[0].recommended_cover_id, "closed");
        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert_eq!(groups[0].recommended_cover_id, "open");
        assert_eq!(
            items[1].triage.issues[0].kind,
            QualityIssueKind::PossibleClosedEyes
        );
        assert_eq!(items[1].triage.issues[0].severity, IssueSeverity::Warning);
        let first_pass = items.clone();
        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert_eq!(items, first_pass);

        groups[0].kind = GroupKind::Bracket;
        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert!(items[1].triage.issues.is_empty());
        groups[0].kind = GroupKind::Burst;
        items[0].triage.eye_detail = None;
        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert!(items[1].triage.issues.is_empty());
        items[1].fingerprint.has_visual_features = false;
        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert_eq!(groups[0].recommended_cover_id, "open");
    }

    #[test]
    fn group_review_keeps_quality_and_cover_independent_of_eye_anchor() {
        let mut first = make_synthetic_item("first", 1_000, 0, 0, 0);
        first.triage = QualityTriage::default();
        let mut items: Vec<_> = ["pending", "best", "soft", "af"]
            .iter()
            .enumerate()
            .map(|(i, &id)| {
                let mut item = first.clone();
                item.id = id.into();
                item.metadata.capture_epoch_ms = Some(1_000 + i as i64 * 100);
                item
            })
            .collect();
        let mut groups = group_analyzed_items(&items, &GroupingOptions::default());
        assert_eq!(groups.len(), 1);
        items[0].fingerprint.has_visual_features = false;
        items[0].triage.focus_roi_sharpness = 50.0;
        items[1].triage.focus_roi_sharpness = 75.0;
        items[2].triage.focus_roi_sharpness = 25.0;
        items[3].metadata.focus_point_norm = Some([0.25, 0.75]);
        items[3].triage.focus_roi_sharpness = 42.0;

        apply_group_triage_and_cover_pass(&mut items, &mut groups);
        assert_eq!(groups[0].recommended_cover_id, "best");
        assert_eq!(items[0].triage.group_relative_sharpness, None);
        assert_eq!(items[2].triage.group_relative_sharpness, Some(25.0 / 75.0));
        assert_eq!(items[2].triage.max_severity, Some(IssueSeverity::Critical));
        assert_eq!(items[3].triage.max_severity, Some(IssueSeverity::Warning));

        let mut with_eye = items.clone();
        with_eye[2].triage.eye_point_norm = Some([0.2, 0.3]);
        let mut updated_groups = groups.clone();
        apply_group_triage_and_cover_pass(&mut with_eye, &mut updated_groups);
        assert_eq!(with_eye[2].triage.eye_point_norm.take(), Some([0.2, 0.3]));
        assert_eq!(with_eye, items);
        assert_eq!(updated_groups, groups);
    }

    #[test]
    fn exif_datetime_parsing_roundtrip() {
        let (ms, iso) = parse_exif_datetime("2026:12:08 14:22:08", Some("45")).unwrap();
        assert_eq!(iso, "2026-12-08T14:22:08.450");
        assert_eq!(ms % 1000, 450);
        let (ms2, _) = parse_exif_datetime("2026:12:08 14:22:10", None).unwrap();
        assert_eq!(ms2 - ms, 1550);
    }

    #[test]
    fn sharpness_distinguishes_crisp_from_blurred() {
        let sharp = make_synthetic_item("IMG_0001", 1_700_000_000_000, 0, 0, 0);
        let blurred = make_synthetic_item("IMG_0002", 1_700_000_000_500, 0, 0, 5);
        assert!(
            sharp.fingerprint.sharpness_score > blurred.fingerprint.sharpness_score + 15.0,
            "expected sharp ({}) >> blurred ({})",
            sharp.fingerprint.sharpness_score,
            blurred.fingerprint.sharpness_score
        );
    }

    #[test]
    fn groups_bursts_brackets_and_distinct_scenes_in_shooting_order() {
        let t0 = 1_765_000_000_000i64;
        let items = vec![
            // Group 1: 3-shot burst of scene 0 (middle frame blurred, first crisp -> cover = photo-1)
            make_synthetic_item("DSC0001", t0, 0, 0, 0),
            make_synthetic_item("DSC0002", t0 + 400, 0, 2, 5),
            make_synthetic_item("DSC0003", t0 + 900, 0, -2, 3),
            // Group 2: distinct scene 1 only 4 seconds later -> split by content!
            make_synthetic_item("DSC0004", t0 + 4_900, 1, 0, 0),
            make_synthetic_item("DSC0005", t0 + 18_000, 1, 4, 0),
            // Group 3: exposure bracket on scene 2 after 180s pause
            make_synthetic_item("DSC0006", t0 + 200_000, 2, -65, 0),
            make_synthetic_item("DSC0007", t0 + 201_000, 2, 0, 0),
            make_synthetic_item("DSC0008", t0 + 202_000, 2, 65, 0),
        ];

        let groups = group_analyzed_items(&items, &GroupingOptions::from_preset(GroupingPreset::Balanced));
        assert_eq!(groups.len(), 3, "groups were: {groups:#?}");
        assert_eq!(groups[0].kind, GroupKind::Burst);
        assert_eq!(groups[0].item_ids, vec!["DSC0001", "DSC0002", "DSC0003"]);
        assert_eq!(groups[0].recommended_cover_id, "DSC0001");

        assert_eq!(groups[1].kind, GroupKind::Similar);
        assert_eq!(groups[1].item_ids, vec!["DSC0004", "DSC0005"]);

        assert_eq!(groups[2].kind, GroupKind::Bracket);
        assert_eq!(groups[2].item_ids, vec!["DSC0006", "DSC0007", "DSC0008"]);
    }

    #[test]
    fn explicit_photo_selection_does_not_require_directory_access_or_discover_siblings() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path().join("shoot");
        let options = ScanOptions { metadata_only: true, ..Default::default() };
        let scan = |files| scan_and_group_directory_with_progress(&dir, &options, Some(files), None);
        assert!(scan(vec![]).unwrap().items.is_empty());
        assert!(scan_and_group_directory(&dir, &options).is_err());
        fs::create_dir(&dir).unwrap();
        let selected = dir.join("one.JPG");
        let outside = tmp.path().join("outside.JPG");
        let unsupported = dir.join("notes.txt");
        for file in [&selected, &outside, &unsupported, &dir.join("one.ARW")] {
            fs::write(file, b"metadata fixture").unwrap();
        }
        let link = dir.join("alias.JPG");
        #[cfg(unix)]
        std::os::unix::fs::symlink(&outside, &link).unwrap();
        let result = scan(vec![selected.clone(), outside, unsupported, link, dir.join("missing.JPG")]).unwrap();
        assert_eq!(result.items.len(), 1);
        assert_eq!(result.items[0].primary_path, selected.to_string_lossy());
        assert!(result.items[0].companion_path.is_none());
    }

    #[test]
    fn scans_dcim_pairs_raw_jpeg_and_executes_incremental_batch_copy() {
        let tmp = tempfile::tempdir().unwrap();
        let card = tmp.path().join("SDCARD");
        let dcim = card.join("DCIM/100MSDCF");
        fs::create_dir_all(&dcim).unwrap();

        // Create two RAW+JPEG pairs + one standalone JPEG of a different scene.
        let img0 = make_patterned_image(0, 0, 0);
        let img1 = make_patterned_image(1, 0, 0);
        img0.save(dcim.join("DSC0001.JPG")).unwrap();
        fs::write(dcim.join("DSC0001.ARW"), b"FAKE-ARW-BYTES-1").unwrap();
        img0.save(dcim.join("DSC0002.JPG")).unwrap();
        fs::write(dcim.join("DSC0002.ARW"), b"FAKE-ARW-BYTES-2").unwrap();
        img1.save(dcim.join("DSC0003.JPG")).unwrap();

        let catalog = scan_and_group_directory(&card, &ScanOptions::default()).unwrap();
        assert!(catalog.summary.has_dcim_structure);
        assert_eq!(catalog.summary.total_files_found, 5);
        assert_eq!(catalog.summary.total_items, 3);
        assert_eq!(catalog.summary.raw_jpeg_pairs, 2);
        assert_eq!(catalog.groups.len(), 2);

        // Regrouping from cached catalog is pure in-memory and preserves items.
        let regrouped = regroup_catalog(&catalog, &GroupingOptions::from_preset(GroupingPreset::Tight));
        assert_eq!(regrouped.items.len(), 3);

        // Copy only picked items with RAW+JPEG companion & XMP sidecars.
        let dest = tmp.path().join("Imports");
        let decisions = vec![
            CullDecision {
                item_id: catalog.items[0].id.clone(),
                flag: CullFlag::Picked,
                rating: 5,
                color_label: ColorLabel::Blue,
            },
            CullDecision {
                item_id: catalog.items[1].id.clone(),
                flag: CullFlag::Rejected,
                rating: 0,
                color_label: ColorLabel::None,
            },
        ];
        let req = BatchCopyRequest {
            destination_dir: dest.display().to_string(),
            layout: ImportLayout::ByDateAndGroup,
            scope: ImportScope::PickedOnly,
            skip_existing: true,
            write_xmp_sidecars: true,
            write_cull_manifest: true,
            reference_only: false,
            dry_run: false,
            catalog: catalog.clone(),
            decisions: decisions.clone(),
        };
        let report1 = execute_batch_copy(&req).unwrap();
        assert_eq!(report1.selected_items, 1);
        assert_eq!(report1.copied_files, 2); // ARW + JPG pair!
        assert_eq!(report1.xmp_written, 1);
        assert!(Path::new(report1.manifest_path.as_ref().unwrap()).is_file());
        assert!(Path::new(&report1.records[0].dest_primary).is_file());
        assert!(Path::new(report1.records[0].dest_companion.as_ref().unwrap()).is_file());
        assert!(Path::new(report1.records[0].xmp_path.as_ref().unwrap()).is_file());

        // Second run with skip_existing skips identical files cleanly.
        let report2 = execute_batch_copy(&req).unwrap();
        assert_eq!(report2.copied_files, 0);
        assert_eq!(report2.skipped_existing_files, 2);
    }

    #[test]
    fn oklab_spatial_grid_separates_distinct_scenes_cleanly() {
        let a = make_synthetic_item("SCENE_A", 1_700_000_000_000, 0, 0, 0);
        let b = make_synthetic_item("SCENE_B", 1_700_000_005_000, 1, 0, 0);
        let c = make_synthetic_item("SCENE_C", 1_700_000_010_000, 2, 0, 0);
        let a_burst = make_synthetic_item("SCENE_A2", 1_700_000_000_300, 0, 3, 1);

        let sim_same = visual_similarity(&a, &a_burst);
        let sim_ab = visual_similarity(&a, &b);
        let sim_ac = visual_similarity(&a, &c);
        assert!(sim_same > 0.80, "same scene burst should score high: {sim_same}");
        assert!(sim_ab < 0.45, "distinct scenes A vs B should score low: {sim_ab}");
        assert!(sim_ac < 0.45, "distinct scenes A vs C should score low: {sim_ac}");
    }

    #[test]
    fn jpeg_marker_walker_skips_nested_app1_thumbnail_eoi() {
        // Construct a real JPEG, then inject an APP1 segment containing a fake nested SOI..EOI
        // (simulating an EXIF thumbnail inside a RAW's embedded preview JPEG).
        let img = make_patterned_image(0, 0, 0);
        let mut real_jpeg = Vec::new();
        img.write_to(&mut std::io::Cursor::new(&mut real_jpeg), ImageFormat::Jpeg)
            .unwrap();
        assert_eq!(&real_jpeg[0..2], &[0xFF, 0xD8]);

        // Build APP1 payload with nested 0xFF 0xD8 ... 0xFF 0xD9 inside it.
        let mut fake_app1 = vec![0xFF, 0xE1];
        let payload = b"Exif\0\0FAKE\xFF\xD8\xFF\xE0NESTED\xFF\xD9END";
        let seg_len = (payload.len() + 2) as u16;
        fake_app1.extend_from_slice(&seg_len.to_be_bytes());
        fake_app1.extend_from_slice(payload);

        // Assemble fake RAW container: 64 bytes prefix + SOI + APP1 + rest of real JPEG + trailing bytes
        let mut raw_blob = vec![0x49, 0x49, 0x2A, 0x00];
        raw_blob.resize(64, 0);
        raw_blob.extend_from_slice(&[0xFF, 0xD8]);
        raw_blob.extend_from_slice(&fake_app1);
        raw_blob.extend_from_slice(&real_jpeg[2..]);
        raw_blob.extend_from_slice(&[0x00; 128]);

        let range = embedded_preview_range(&raw_blob).expect("complete camera preview");
        assert_eq!(range, 64..raw_blob.len() - 128);
        assert!(embedded_preview_range(&raw_blob[..range.end - 1]).is_none());
        assert!(embedded_preview_range(&real_jpeg).is_none());

        let decoded = extract_largest_embedded_jpeg(&raw_blob, None)
            .expect("marker walker should skip nested APP1 EOI and decode full JPEG");
        assert_eq!(decoded.dimensions(), (160, 120));

        // Container orientation (90 CW = EXIF 6) should rotate landscape embedded preview to portrait.
        let rotated = extract_largest_embedded_jpeg(
            &raw_blob,
            image::metadata::Orientation::from_exif(6),
        )
        .expect("should apply container orientation");
        assert_eq!(rotated.dimensions(), (120, 160));
    }

    #[test]
    fn cr3_prefers_pixels_over_padding_and_recovers_from_a_truncated_track() {
        let mut small = Vec::new();
        make_patterned_image(1, 2, 0)
            .write_to(&mut std::io::Cursor::new(&mut small), ImageFormat::Jpeg)
            .unwrap();
        let mut large = Vec::new();
        DynamicImage::new_rgb8(640, 480)
            .write_to(&mut std::io::Cursor::new(&mut large), ImageFormat::Jpeg)
            .unwrap();
        let mut padding = vec![0xff, 0xe2, 0x80, 0x00];
        padding.resize(32770, 0);
        small.splice(2..2, padding);
        assert!(small.len() > large.len());
        let mut raw = b"1234ftypcrx ".to_vec();
        raw.resize(64, 0);
        raw.extend_from_slice(b"PRVW");
        raw.extend_from_slice(&[0; 12]);
        raw.extend_from_slice(&(small.len() as u32).to_be_bytes());
        let preview = raw.len();
        raw.extend_from_slice(&small);
        let full = raw.len();
        raw.extend_from_slice(&large);
        assert_eq!(embedded_preview_range(&raw), Some(full..raw.len()));
        let portrait = extract_largest_embedded_jpeg(&raw, image::metadata::Orientation::from_exif(6)).unwrap();
        assert_eq!(portrait.dimensions(), (480, 640));
        raw.truncate(raw.len() - 2);
        assert_eq!(embedded_preview_range(&raw), Some(preview..full));
        assert_eq!(extract_largest_embedded_jpeg(&raw, None).unwrap().dimensions(), (160, 120));
    }

    #[test]
    fn review_range_chooses_a_complete_preview_in_supported_containers() {
        let mut jpeg = Vec::new();
        make_patterned_image(3, 5, 0)
            .write_to(&mut std::io::Cursor::new(&mut jpeg), ImageFormat::Jpeg)
            .unwrap();
        // A second valid but smaller image precedes the main JPEG.
        let mut small = Vec::new();
        make_patterned_image(0, 0, 0)
            .thumbnail(48, 48)
            .write_to(&mut std::io::Cursor::new(&mut small), ImageFormat::Jpeg)
            .unwrap();
        assert!(small.len() < jpeg.len());
        for magic in [
            b"II*\0".as_slice(),
            b"MM\0*",
            b"IIRO",
            b"\0\0\0\x18ftypcrx ",
            b"FUJIFILMCCD-RAW ",
        ] {
            let mut data = magic.to_vec();
            data.resize(128, 0);
            data.extend_from_slice(&small);
            let start = data.len();
            data.extend_from_slice(&jpeg);
            assert_eq!(embedded_preview_range(&data), Some(start..data.len()));
        }
        assert!(embedded_preview_range(&[]).is_none());
        assert!(embedded_preview_range(b"IIRO").is_none());
        assert!(embedded_preview_range(&vec![0; PREVIEW_PREFIX_LIMIT + 1]).is_none());
    }

    #[test]
    fn batch_copy_avoids_overwriting_same_filename_with_different_content() {
        let tmp = tempfile::tempdir().unwrap();
        let card = tmp.path().join("SDCARD");
        let dir_a = card.join("DCIM/100MSDCF");
        let dir_b = card.join("DCIM/101MSDCF");
        fs::create_dir_all(&dir_a).unwrap();
        fs::create_dir_all(&dir_b).unwrap();

        // Two different photos sharing filename DSC0001.JPG across two DCIM folders.
        make_patterned_image(0, 0, 0).save(dir_a.join("DSC0001.JPG")).unwrap();
        make_patterned_image(1, 0, 0).save(dir_b.join("DSC0001.JPG")).unwrap();

        let catalog = scan_and_group_directory(&card, &ScanOptions::default()).unwrap();
        assert_eq!(catalog.items.len(), 2);

        let dest = tmp.path().join("FlatOut");
        let req = BatchCopyRequest {
            destination_dir: dest.display().to_string(),
            layout: ImportLayout::Flat,
            scope: ImportScope::All,
            skip_existing: true,
            write_xmp_sidecars: false,
            write_cull_manifest: false,
            reference_only: false,
            dry_run: false,
            catalog,
            decisions: vec![],
        };
        let report = execute_batch_copy(&req).unwrap();
        assert_eq!(report.copied_files, 2);
        assert_ne!(
            report.records[0].dest_primary, report.records[1].dest_primary,
            "different photos sharing a filename must not overwrite each other"
        );
        assert!(Path::new(&report.records[0].dest_primary).is_file());
        assert!(Path::new(&report.records[1].dest_primary).is_file());
    }

    #[test]
    fn sony_a7c2_burst_sessions_split_back_to_back_presses_and_lock_panning_burst() {
        let t0 = 1_765_100_000_000i64;
        let with_sony_seq = |mut item: IngestPhotoItem, mode: CameraReleaseMode, seq: u32| {
            item.metadata.camera_model = Some("ILCE-7CM2".into());
            item.metadata.maker_note_vendor = Some("sony".into());
            item.metadata.release_mode = Some(mode);
            item.metadata.burst_sequence_number = Some(seq);
            item
        };

        let mut items = vec![
            // Burst press #1: 3 frames (10fps), visually identical scene 0
            with_sony_seq(make_synthetic_item("DSC0101", t0, 0, 0, 0), CameraReleaseMode::Continuous, 1),
            with_sony_seq(make_synthetic_item("DSC0102", t0 + 100, 0, 0, 5), CameraReleaseMode::Continuous, 2),
            with_sony_seq(make_synthetic_item("DSC0103", t0 + 200, 0, 0, 0), CameraReleaseMode::Continuous, 3),
            // Burst press #2: only 0.8s later, STILL same scene 0, sequence resets to 1!
            // Also simulates panning to wildly different background (seed 2) on frame 2 -> MUST stay locked!
            with_sony_seq(make_synthetic_item("DSC0104", t0 + 1_000, 0, 0, 0), CameraReleaseMode::Continuous, 1),
            with_sony_seq(make_synthetic_item("DSC0105", t0 + 1_100, 2, 0, 0), CameraReleaseMode::Continuous, 2),
            // Single shot 0.7s later -> MUST NOT merge into burst #2
            with_sony_seq(make_synthetic_item("DSC0106", t0 + 1_800, 2, 0, 0), CameraReleaseMode::Normal, 0),
        ];

        let opts = GroupingOptions::from_preset(GroupingPreset::BurstSessions);
        let mut groups = group_analyzed_items(&items, &opts);
        apply_group_triage_and_cover_pass(&mut items, &mut groups);

        assert_eq!(groups.len(), 3, "expected 2 burst presses + 1 single: {groups:#?}");
        assert_eq!(groups[0].kind, GroupKind::Burst);
        assert_eq!(groups[0].item_ids, vec!["DSC0101", "DSC0102", "DSC0103"]);
        assert_eq!(groups[0].burst_source.as_deref(), Some("sony-sequence"));
        assert_eq!(groups[0].approx_fps, Some(10.0));

        assert_eq!(groups[1].kind, GroupKind::Burst);
        assert_eq!(groups[1].item_ids, vec!["DSC0104", "DSC0105"]);
        assert_eq!(groups[1].burst_source.as_deref(), Some("sony-sequence"));

        assert_eq!(groups[2].kind, GroupKind::Single);
        assert_eq!(groups[2].item_ids, vec!["DSC0106"]);

        // Blurred middle frame DSC0102 in burst #1 should be flagged as blurred or out-of-focus
        // and NOT chosen as recommended cover.
        assert_ne!(groups[0].recommended_cover_id, "DSC0102");
        assert!(
            items[1].triage.issues.iter().any(|i| matches!(
                i.kind,
                QualityIssueKind::OutOfFocus | QualityIssueKind::MotionBlur
            )),
            "expected blurred burst frame to be flagged: {:?}",
            items[1].triage
        );
    }

    #[test]
    fn quality_triage_detects_blur_unclear_subject_and_protects_shallow_dof_bokeh() {
        let base_meta = IngestPhotoMetadata {
            capture_time_iso: None,
            capture_epoch_ms: None,
            time_source: "exif-original".into(),
            camera_make: Some("Sony".into()),
            camera_model: Some("ILCE-7CM2".into()),
            lens_model: Some("FE 85mm F1.4 GM".into()),
            focal_length_mm: Some(85.0),
            f_number: Some(1.4),
            exposure_time: Some("1/15s".into()),
            exposure_time_secs: Some(1.0 / 15.0),
            exposure_bias_ev: Some(0.0),
            iso: Some(100),
            width: Some(240),
            height: Some(180),
            orientation: Some(1),
            release_mode: Some(CameraReleaseMode::Normal),
            burst_sequence_number: Some(0),
            burst_id: None,
            focus_point_norm: Some([0.5, 0.5]),
            maker_note_vendor: Some("sony".into()),
            ..Default::default()
        };

        // 1. Heavily blurred frame -> MotionBlur
        let blurry_img = make_patterned_image(0, 0, 8);
        let blurry_fp = compute_visual_fingerprint(&blurry_img, "raster");
        let blurry_triage = compute_quality_triage(&blurry_img, &base_meta, &blurry_fp);
        assert!(
            blurry_triage
                .issues
                .iter()
                .any(|i| i.kind == QualityIssueKind::MotionBlur),
            "expected MotionBlur on heavily blurred photo: {blurry_triage:#?}"
        );

        // 2. Nearly flat/blank accidental shot -> UnclearSubject
        let flat = DynamicImage::ImageRgb8(RgbImage::from_pixel(240, 180, Rgb([124, 126, 128])));
        let flat_fp = compute_visual_fingerprint(&flat, "raster");
        let flat_triage = compute_quality_triage(&flat, &base_meta, &flat_fp);
        assert!(
            flat_triage
                .issues
                .iter()
                .any(|i| i.kind == QualityIssueKind::UnclearSubject),
            "expected UnclearSubject on flat frame: {flat_triage:#?}"
        );

        // 3. Shallow-DOF bokeh portrait: creamy smooth background, razor-sharp center subject!
        let mut bokeh = RgbImage::from_pixel(240, 180, Rgb([55, 78, 62]));
        for y in 65..115 {
            for x in 95..145 {
                let c = if ((x / 3) + (y / 3)) % 2 == 0 {
                    Rgb([238, 196, 165])
                } else {
                    Rgb([42, 30, 26])
                };
                bokeh.put_pixel(x, y, c);
            }
        }
        let bokeh_img = DynamicImage::ImageRgb8(bokeh);
        let bokeh_fp = compute_visual_fingerprint(&bokeh_img, "raster");
        let bokeh_triage = compute_quality_triage(&bokeh_img, &base_meta, &bokeh_fp);
        assert!(
            bokeh_triage.shallow_dof_protected,
            "expected shallow-DOF bokeh protection: {bokeh_triage:#?}"
        );
        assert!(
            !bokeh_triage.issues.iter().any(|i| matches!(
                i.kind,
                QualityIssueKind::OutOfFocus | QualityIssueKind::MotionBlur
            )),
            "shallow-DOF sharp subject must NOT be falsely flagged as blurry/OOF: {bokeh_triage:#?}"
        );

        // 4. Back-focus miss: sharp texture at left edge, focus point at smooth center -> OutOfFocus
        let mut backfocus = RgbImage::from_pixel(240, 180, Rgb([140, 145, 150]));
        for y in 10..170 {
            for x in 8..68 {
                let c = if ((x / 2) + (y / 2)) % 2 == 0 {
                    Rgb([245, 245, 245])
                } else {
                    Rgb([20, 20, 20])
                };
                backfocus.put_pixel(x, y, c);
            }
        }
        let bf_img = DynamicImage::ImageRgb8(backfocus);
        let bf_fp = compute_visual_fingerprint(&bf_img, "raster");
        let bf_triage = compute_quality_triage(&bf_img, &base_meta, &bf_fp);
        assert!(
            bf_triage
                .issues
                .iter()
                .any(|i| i.kind == QualityIssueKind::OutOfFocus),
            "expected OutOfFocus when AF point is soft while background is sharp: {bf_triage:#?}"
        );
    }

    #[test]
    fn fast_metadata_only_scan_followed_by_background_visual_batch_analysis() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path().join("FastShoot");
        fs::create_dir_all(&dir).unwrap();
        make_patterned_image(0, 0, 0).save(dir.join("DSC0001.JPG")).unwrap();
        make_patterned_image(1, 0, 6).save(dir.join("DSC0002.JPG")).unwrap();

        let fast_opts = ScanOptions {
            recursive: true,
            pair_raw_jpeg: true,
            metadata_only: true,
            find_duplicates: false,
            grouping: GroupingOptions::default(),
        };
        let fast = scan_and_group_directory(&dir, &fast_opts).unwrap();
        assert_eq!(fast.items.len(), 2);
        assert_eq!(fast.summary.visual_fingerprinted_items, 0);
        assert_eq!(fast.summary.metadata_only_items, 2);

        let analyzed = analyze_items_visual_batch(&fast.items);
        assert_eq!(analyzed.len(), 2);
        assert!(analyzed.iter().all(|i| i.fingerprint.has_visual_features));
        assert!(
            analyzed[0].triage.focus_roi_sharpness > analyzed[1].triage.focus_roi_sharpness + 15.0,
            "background visual batch should compute full focus/blur triage"
        );
    }
}
