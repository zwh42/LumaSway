//! LumaSway cross-platform CLI (`lumasway`) and stdio MCP server (L3).
#![recursion_limit = "256"]
mod acp;
mod compare;
mod hdr;
mod imports;
mod ingest_filter;
mod learn;
mod mask_preview;
mod mcp;
mod photo_metadata;
mod scene_classifier;
mod window;

use clap::{Parser, Subcommand, ValueEnum};
use lumasway_ai::{
    AiInputMode, AiPlanRequest, AuthStore, ConnectionProfile, DevicePollOutcome, StoredCredential,
    build_browser_login_challenge, complete_browser_login_manual, discover_local_runtimes,
    discover_provider_models, find_provider, open_in_default_browser, poll_device_login_once,
    propose_plan_streaming, provider_advisories, provider_catalog, provider_presets,
    run_loopback_browser_login, start_device_login, test_provider_connection,
};
use lumasway_color::TargetColorSpace;
use lumasway_contract::{
    EditPlan, ErrorCode, SCHEMA_VERSION, find_preset, schema_document,
    smart_presets, validate_plan,
};
use lumasway_imaging::{
    BatchCopyRequest, CullDecision, ExportFormat, ExportOptions, GroupingOptions, GroupingPreset,
    ImportLayout, ImportScope, IngestCatalog, RenderOptions, ScanOptions, analyze_image,
    decode_file, encode_scrubbed_preview_jpeg, execute_batch_copy, export_image,
    refresh_catalog_review, regroup_catalog, render_cpu,
    scan_and_group_directory, scan_and_group_directory_with_progress,
};
use lumasway_store::ProjectStore;
use serde_json::{Value, json};
use std::fs;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const THIRD_PARTY_NOTICES_EMBEDDED: &str = include_str!("../../../THIRD_PARTY_NOTICES");

#[derive(Parser)]
#[command(
    name = "lumasway",
    version,
    about = "LumaSway (弄影) non-destructive photo editor CLI and MCP server"
)]
struct Cli {
    /// Emit machine-readable JSON envelope on stdout.
    #[arg(long, global = true)]
    json: bool,

    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Output authoritative controls, presets, and exit-code schema.
    Schema,
    /// Offline environment and capability check (never prints API keys).
    Doctor,
    /// Print bundled LumaSway and third-party license notices offline.
    Licenses,
    /// Create or relink a .photoproj bundle.
    Project {
        #[command(subcommand)]
        action: ProjectCmd,
    },
    /// Read camera settings, metering and available focus positions without a project or GPS.
    PhotoInfo(imports::PhotoInfo),
    /// Inspect project recipe, LUT and mask inventory, and optional automated image diagnosis.
    Inspect {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        include_stats: bool,
        /// Read the original photo’s EXIF locally, including any GPS tags.
        #[arg(long)]
        include_exif: bool,
    },
    /// Name or restore an immutable revision. Restore is undoable.
    Snapshot {
        #[arg(long)]
        request: String,
        #[arg(long)]
        confirm: bool,
    },
    /// Freeze, inspect, resume or retry a folder of revision-bound exports.
    BatchExport {
        #[arg(long)]
        request: String,
        /// Required except for status.
        #[arg(long)]
        confirm: bool,
    },
    /// Contact an explicitly authorized Mac window. Pass JSON on stdin with --request -.
    Window {
        #[arg(long)] request: String,
    },
    /// Compare built-in presets and optionally calibrate local reference statistics.
    StyleReview {
        #[arg(long)] request: String,
    },
    /// Evaluate an unapplied plan and up to four optional protection points.
    ReviewPlan {
        #[arg(long)] project: PathBuf,
        #[arg(long)] plan: String,
        #[arg(long, default_value_t=1.0)] strength: f64,
        /// JSON array of normalized points in the current rendered photo.
        #[arg(long)] points: Option<String>,
    },
    /// Read-only patch measurements, targeted HSL or neutral-point operations.
    Probe {
        #[arg(long)]
        request: String,
    },
    /// Plan one lighting group, apply reviewed entries or undo matching revisions.
    Series {
        /// JSON request file or - for stdin
        #[arg(long)]
        request: String,
        /// Required for apply and undo. Inspect each result row for conflicts.
        #[arg(long)]
        confirm: bool,
    },
    /// Run full read-only tonal, palette, harmony, zone Lab, skin, composition, and optional scope analysis.
    Analyze {
        #[arg(long, conflicts_with = "file")]
        project: Option<PathBuf>,
        #[arg(long, conflicts_with = "project")]
        file: Option<PathBuf>,
        /// EditPlan file, or `-` for stdin (requires --project).
        #[arg(long, requires = "project")]
        plan: Option<String>,
        #[arg(long, requires = "plan")]
        strength: Option<f64>,
        /// Include compact base64 waveform, RGB parade, and vectorscope density grids.
        #[arg(long)]
        include_scopes: bool,
    },
    /// Fit an editable local candidate to a reference photo, even from a different scene.
    Match {
        #[command(flatten)]
        args: learn::MatchArgs,
        /// Save the candidate to a new file outside the project. No file if no improvement.
        #[arg(long)]
        out: Option<PathBuf>,
    },
    /// Compare the current render and optional unapplied plan with a local reference photo.
    Compare {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        reference: PathBuf,
        /// EditPlan file, or `-` for stdin.
        #[arg(long)]
        plan: Option<String>,
        #[arg(long, requires = "plan")]
        strength: Option<f64>,
        /// JSON file with labeled pairs of normalized sample rectangles.
        #[arg(long)]
        samples: Option<PathBuf>,
    },
    /// Import or list color tables (.cube, .3dl, .csp or Hald CLUT .png).
    Lut {
        #[command(subcommand)]
        action: LutCmd,
    },
    /// Import or list grayscale adjustment masks, or preview local layer coverage.
    Mask {
        #[command(subcommand)]
        action: MaskCmd,
    },
    /// Apply built-in presets, import editing settings, or learn a look from photos or text.
    Preset {
        #[command(subcommand)]
        action: PresetCmd,
    },
    /// Validate or apply an EditPlan JSON file (or `-` for stdin).
    Recipe {
        #[command(subcommand)]
        action: RecipeCmd,
    },
    /// Inspect revision history, undo, or redo.
    History {
        #[command(subcommand)]
        action: HistoryCmd,
    },
    /// Render a preview JPEG/PNG of the current recipe or an unapplied EditPlan.
    Preview {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        plan: Option<String>,
        #[arg(long, default_value_t = 1.0)]
        strength: f64,
        #[arg(long)]
        out: PathBuf,
        #[arg(long, default_value_t = 1600)]
        max_edge: u32,
        #[arg(long)]
        overwrite: bool,
    },
    /// Export the edited photo without modifying the original asset.
    Export {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        out: PathBuf,
        #[arg(long, value_enum, default_value_t = CliFormat::Jpeg)]
        format: CliFormat,
        #[arg(long, default_value="standard", value_parser=["quick","standard","strict"])]
        verification: String,
        #[arg(long, value_enum, default_value_t = CliColorSpace::Srgb)]
        color_space: CliColorSpace,
        #[arg(long, default_value_t = 92)]
        quality: u8,
        #[arg(long)]
        max_edge: Option<u32>,
        #[arg(long)]
        overwrite: bool,
    },
    /// List available AI providers, connection profiles and policy advisories.
    Provider {
        #[command(subcommand)]
        action: ProviderCmd,
    },
    /// Authorize OpenRouter, save API keys via stdin, check status, or log out.
    Auth {
        #[command(subcommand)]
        action: AuthCmd,
    },
    /// Propose an unapplied EditPlan via an API, a local model or the offline advisor.
    Ai {
        #[command(subcommand)]
        action: AiCmd,
    },
    /// Batch-scan an SD card or folder, group photos by shooting order & visual content (zero-LLM), and copy selections.
    Ingest {
        #[command(subcommand)]
        action: IngestCmd,
    },
    /// Start the offline tutorial agent over ACP stdio.
    Acp,
    /// Start the stdio newline-delimited JSON-RPC 2.0 MCP server.
    Mcp {
        /// Only expose embedded controls, presets and offline parsing of inline tutorials.
        #[arg(long)]
        catalog_only: bool,
        /// Print a catalog-only MCP host configuration for this executable and exit.
        #[arg(long)]
        print_config: bool,
    },
}

#[derive(Clone, Copy, ValueEnum)]
enum CliGroupingPreset {
    BurstSessions,
    Tight,
    Balanced,
    Broad,
}

impl From<CliGroupingPreset> for GroupingPreset {
    fn from(value: CliGroupingPreset) -> Self {
        match value {
            CliGroupingPreset::BurstSessions => Self::BurstSessions,
            CliGroupingPreset::Tight => Self::Tight,
            CliGroupingPreset::Balanced => Self::Balanced,
            CliGroupingPreset::Broad => Self::Broad,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum CliImportLayout {
    Flat,
    ByDate,
    ByGroup,
    ByDateAndGroup,
}

impl From<CliImportLayout> for ImportLayout {
    fn from(value: CliImportLayout) -> Self {
        match value {
            CliImportLayout::Flat => Self::Flat,
            CliImportLayout::ByDate => Self::ByDate,
            CliImportLayout::ByGroup => Self::ByGroup,
            CliImportLayout::ByDateAndGroup => Self::ByDateAndGroup,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum CliImportScope {
    PickedOnly,
    Unrejected,
    All,
}

impl From<CliImportScope> for ImportScope {
    fn from(value: CliImportScope) -> Self {
        match value {
            CliImportScope::PickedOnly => Self::PickedOnly,
            CliImportScope::Unrejected => Self::Unrejected,
            CliImportScope::All => Self::All,
        }
    }
}

#[derive(Subcommand)]
enum IngestCmd {
    /// Read-only model-free shortlist, visual matches and sequences / 无模型选片与分类
    Review {
        #[arg(long)]
        catalog: PathBuf,
        #[arg(long, default_value_t = 30)]
        limit: usize,
        /// Maximum per capture group. Locked photos are always kept.
        #[arg(long)]
        per_group: Option<usize>,
        /// Lock an item ID. Repeat for multiple photos.
        #[arg(long = "lock")]
        locked: Vec<String>,
        #[arg(long = "exclude")]
        excluded: Vec<String>,
        /// Require all specified tags, e.g. low-key, portrait, open-top
        #[arg(long = "tag", value_parser = clap::builder::PossibleValuesParser::new(lumasway_imaging::ingest::review::TAGS.iter().copied()))]
        tags: Vec<String>,
        /// Oriented 4x4 detail cell, 0..15 in row-major order
        #[arg(long)]
        cell: Option<usize>,
        /// Rank the other photos by palette and layout without changing the shortlist.
        #[arg(long)]
        reference_id: Option<String>,
        /// Color contribution in percent (0 for layout alone, default 50).
        #[arg(long, requires = "reference_id", value_parser = clap::value_parser!(u8).range(0..=100))]
        color_weight: Option<u8>,
    },
    /// Scan an SD card or directory and group photos by shooting order and visual content (zero-LLM).
    Scan {
        /// Source SD card volume or photo folder.
        #[arg(long)]
        source: PathBuf,
        /// Scan only this file directly in --source (absolute or source-relative). Repeat for more files.
        #[arg(long = "file", value_name = "FILE")]
        selected_files: Option<Vec<PathBuf>>,
        /// Disable recursive directory traversal.
        #[arg(long)]
        no_recursive: bool,
        /// Keep RAW and companion JPEG files as separate items instead of pairing them.
        #[arg(long)]
        no_pair_raw_jpeg: bool,
        /// Group by metadata only, skipping the usual visual fingerprints and quality analysis.
        #[arg(long)]
        fast: bool,
        /// Compare equal-size files with SHA-256, including companion JPEGs / 跨组查找文件副本
        #[arg(long)]
        find_duplicates: bool,
        /// Add local Apple Vision scene labels from thumbnails, even with --fast (packaged macOS CLI).
        #[arg(long)]
        classify: bool,
        /// Grouping sensitivity preset.
        #[arg(long, value_enum, default_value_t = CliGroupingPreset::Balanced)]
        preset: CliGroupingPreset,
        /// Override maximum capture-time gap in seconds.
        #[arg(long)]
        max_time_gap: Option<f64>,
        /// Override tight burst time window in seconds.
        #[arg(long)]
        burst_gap: Option<f64>,
        /// Override visual similarity threshold in 0.35..0.96.
        #[arg(long)]
        similarity: Option<f32>,
        /// Disable Platt/Cooper adaptive log-time-gap boundary detection.
        #[arg(long)]
        no_adaptive_time_gap: bool,
        /// Disable automatic exposure-bracket (AEB) detection.
        #[arg(long)]
        no_detect_brackets: bool,
        /// Allow near-window A-B-A scene merging across adjacent groups.
        #[arg(long)]
        no_preserve_order: bool,
        /// Honor camera MakerNote burst sequence numbers (e.g. Sony A7C II 0xB04A) as hard boundaries.
        #[arg(long)]
        respect_camera_bursts: Option<bool>,
        /// Optionally write the full catalog JSON to disk.
        #[arg(long)]
        out: Option<PathBuf>,
    },
    /// Find catalog item IDs and facet counts without opening photos / 按拍摄信息筛选目录
    Filter {
        /// Catalog from ingest scan --out / 已扫描的目录 JSON
        #[arg(long)]
        catalog: PathBuf,
        /// Exclude cached model observations / 忽略目录中的模型分析结果
        #[arg(long)]
        model_free: bool,
        /// Repeat field=value. OR within a field, AND across fields / 同字段取并集，不同字段取交集
        /// Fields: camera, lens, focalLength, aperture, shutter, iso, date, orientation
        #[arg(long = "filter", value_name = "FIELD=VALUE")]
        filters: Vec<String>,
        /// Match every word across names, folders, metadata and available scenes / 按名称、拍摄信息和题材搜索
        #[arg(long, default_value = "")]
        query: String,
    },
    /// Instantly re-group an already-scanned ingest catalog JSON in memory without re-reading photos.
    Regroup {
        /// Align EXIF clocks by two photo IDs (fixed then moving).
        #[arg(long, num_args = 2, conflicts_with_all = ["preserve_groups", "reset_clocks"])]
        clock_anchors: Option<Vec<String>>,
        /// Restore original camera times in this catalog.
        #[arg(long, conflicts_with = "preserve_groups")]
        reset_clocks: bool,
        /// Input catalog JSON written by `lumasway ingest scan --out`.
        #[arg(long)]
        catalog: PathBuf,
        /// Exclude cached model observations / 忽略目录中的模型分析结果
        #[arg(long)]
        model_free: bool,
        /// Refresh quality findings and recommendations in the catalog's existing groups.
        #[arg(long, conflicts_with_all = ["preset", "max_time_gap", "burst_gap", "similarity", "no_adaptive_time_gap", "no_detect_brackets", "no_preserve_order", "respect_camera_bursts"])]
        preserve_groups: bool,
        /// Grouping sensitivity preset.
        #[arg(long, value_enum, default_value_t = CliGroupingPreset::Balanced)]
        preset: CliGroupingPreset,
        /// Override maximum capture-time gap in seconds.
        #[arg(long)]
        max_time_gap: Option<f64>,
        /// Override tight burst time window in seconds.
        #[arg(long)]
        burst_gap: Option<f64>,
        /// Override visual similarity threshold in 0.35..0.96.
        #[arg(long)]
        similarity: Option<f32>,
        /// Disable Platt/Cooper adaptive log-time-gap boundary detection.
        #[arg(long)]
        no_adaptive_time_gap: bool,
        /// Disable automatic exposure-bracket (AEB) detection.
        #[arg(long)]
        no_detect_brackets: bool,
        /// Allow near-window A-B-A scene merging across adjacent groups.
        #[arg(long)]
        no_preserve_order: bool,
        /// Honor camera MakerNote burst sequence numbers (e.g. Sony A7C II 0xB04A) as hard boundaries.
        #[arg(long)]
        respect_camera_bursts: Option<bool>,
        /// Optionally write the updated catalog JSON to disk.
        #[arg(long)]
        out: Option<PathBuf>,
    },
    /// Non-destructively batch-copy photos from an SD card or folder into organized destination folders.
    Copy {
        /// Source SD card volume or photo folder (required unless --catalog is provided).
        #[arg(long)]
        source: Option<PathBuf>,
        /// Pre-scanned catalog JSON (skips rescanning --source and preserves custom grouping).
        #[arg(long)]
        catalog: Option<PathBuf>,
        /// Destination folder on local disk.
        #[arg(long)]
        dest: PathBuf,
        /// Destination folder organization layout.
        #[arg(long, value_enum, default_value_t = CliImportLayout::ByDateAndGroup)]
        layout: CliImportLayout,
        /// Which items to import (default: all when no --decisions file is given).
        #[arg(long, value_enum, default_value_t = CliImportScope::All)]
        scope: CliImportScope,
        /// Optional JSON file containing an array of CullDecision records.
        #[arg(long)]
        decisions: Option<PathBuf>,
        /// Grouping preset used when scanning --source.
        #[arg(long, value_enum, default_value_t = CliGroupingPreset::Balanced)]
        preset: CliGroupingPreset,
        /// Keep RAW and companion JPEG files separate when scanning --source.
        #[arg(long)]
        no_pair_raw_jpeg: bool,
        /// Do not skip already-imported identical files at destination.
        #[arg(long)]
        no_skip_existing: bool,
        /// Skip writing Adobe/Photo Mechanic compatible .xmp sidecars for flagged/rated items.
        #[arg(long)]
        no_xmp: bool,
        /// Skip writing lumasway-cull.json manifest into destination root.
        #[arg(long)]
        no_manifest: bool,
        /// Record only original file paths in lumasway-cull.json without copying photo files.
        #[arg(long)]
        reference_only: bool,
        /// Preview the planned copy operations without writing files.
        #[arg(long)]
        dry_run: bool,
    },
}

#[derive(Subcommand)]
enum ProjectCmd {
    Create {
        #[arg(long)]
        input: PathBuf,
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        portable: bool,
    },
    Relink {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        input: PathBuf,
    },
}

#[derive(Subcommand)]
enum LutCmd {
    /// Bake the saved display look to a new sRGB .cube file (17, 33 or 65).
    Export(imports::ExportCube),
    /// Register a LUT in the project. Set look.lut with its SHA-256 and a strength of 0 to 1.
    Import(imports::ImportLut),
    List(imports::Project),
}

#[derive(Subcommand)]
enum MaskCmd {
    /// Paint or sample an upright mask and save it as a new PNG.
    Create {
        #[arg(long)]
        request: String,
    },
    /// Save a local layer's combined coverage as a new 16-bit grayscale PNG.
    Preview {
        #[arg(long)]
        project: PathBuf,
        /// Layer number (1 through 3).
        #[arg(long)]
        slot: usize,
        #[arg(long)]
        out: PathBuf,
        /// Maximum output edge in pixels. Does not enlarge the input.
        #[arg(long, default_value_t = mask_preview::DEFAULT_EDGE)]
        max_edge: u32,
        /// Optional unapplied EditPlan file, or - for stdin.
        #[arg(long)]
        plan: Option<String>,
        #[arg(long, requires = "plan")]
        strength: Option<f64>,
    },
    /// Register a mask for look.mask. White applies adjustments, black protects the original.
    Import(imports::ImportMask),
    List(imports::Project),
}

#[derive(Subcommand)]
enum PresetCmd {
    List,
    /// Learn an unapplied EditPlan locally from a before/after pair or written instructions.
    Learn {
        #[command(flatten)]
        args: learn::LearnPreset,
        /// Save only the EditPlan to a new file outside the project for preview or recipe apply.
        #[arg(long)]
        out: Option<PathBuf>,
    },
    /// Convert and apply XMP, ACV, PP3, RapidRAW (.rrpreset) or DCP (tone curve only) settings. Use --dry-run to inspect skipped fields first.
    Import(imports::ImportPreset),
    Apply {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        preset: String,
        #[arg(long, default_value_t = 1.0)]
        strength: f64,
        #[arg(long)]
        request_id: Option<String>,
        #[arg(long)]
        dry_run: bool,
    },
}

#[derive(Subcommand)]
enum RecipeCmd {
    Validate {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        plan: String,
    },
    Apply {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        plan: String,
        #[arg(long, default_value_t = 1.0)]
        strength: f64,
        #[arg(long)]
        dry_run: bool,
    },
}

#[derive(Subcommand)]
enum HistoryCmd {
    List {
        #[arg(long)]
        project: PathBuf,
    },
    Undo {
        #[arg(long)]
        project: PathBuf,
    },
    Redo {
        #[arg(long)]
        project: PathBuf,
    },
}

#[derive(Subcommand)]
enum ProviderCmd {
    /// Read the current OpenRouter key's spending limits and expiry. Sends no photos.
    OpenrouterLimits,
    /// List available API, local and offline providers and policy advisories.
    List,
    /// Run a zero-photo connectivity and credential probe against a provider or saved connection profile.
    Test {
        #[arg(long)]
        profile: String,
        #[arg(long)]
        model: Option<String>,
        #[arg(long)]
        base_url: Option<String>,
    },
    /// Discover model capabilities. Hugging Face, Vercel and OpenCode Console lists are public.
    Models {
        #[arg(long)]
        profile: String,
        #[arg(long)]
        base_url: Option<String>,
    },
    /// Detect running local loopback runtimes (Ollama and LM Studio) and their installed models.
    Local,
    /// Manage saved named BYOK connection profiles (multiple custom gateways/accounts).
    Profile {
        #[command(subcommand)]
        action: ProfileCmd,
    },
}

#[derive(Subcommand)]
enum ProfileCmd {
    /// List saved named BYOK connection profiles.
    List,
    /// Save or update a named BYOK connection profile (optionally pipe its API key via --api-key-stdin).
    Save {
        #[arg(long)]
        name: String,
        #[arg(long)]
        provider: String,
        #[arg(long)]
        model: Option<String>,
        #[arg(long)]
        base_url: Option<String>,
        #[arg(long)]
        vision: Option<bool>,
        #[arg(long, conflicts_with = "credential_env")]
        api_key_stdin: bool,
        /// Environment variable name for this connection. Its value is read at request time.
        #[arg(long)]
        credential_env: Option<String>,
    },
    /// Delete a saved named BYOK connection profile and any isolated key stored for it.
    Delete {
        #[arg(long)]
        name: String,
    },
}

#[derive(Subcommand)]
enum AuthCmd {
    /// OpenRouter PKCE, Hugging Face device sign-in (LUMASWAY_HF_CLIENT_ID), or a key via stdin.
    Login {
        #[arg(long)]
        profile: String,
        /// Read an API key from stdin (never pass secrets as CLI flags).
        #[arg(long)]
        api_key_stdin: bool,
        /// Use manual callback-URL/code paste instead of a local loopback HTTP server.
        #[arg(long)]
        manual: bool,
        /// Print the sign-in URL without launching the system browser.
        #[arg(long)]
        no_browser: bool,
        /// Timeout in seconds for browser authorization.
        #[arg(long, default_value_t = 300)]
        timeout_secs: u64,
    },
    /// Show redacted authentication status for one or all providers (never prints keys or tokens).
    Status {
        #[arg(long)]
        profile: Option<String>,
    },
    /// Remove a local credential, including one from a disabled provider.
    Logout {
        #[arg(long)]
        profile: String,
    },
}

#[derive(Subcommand)]
enum AiCmd {
    Plan {
        #[arg(long)]
        project: PathBuf,
        #[arg(long, default_value = "mock")]
        profile: String,
        #[arg(long)]
        model: Option<String>,
        #[arg(long)]
        base_url: Option<String>,
        #[arg(long, value_enum, default_value_t = CliInputMode::Summary)]
        input_mode: CliInputMode,
        #[arg(long)]
        allow_media_to: Option<String>,
        /// Finished reference photo. Sends it alongside the current preview.
        #[arg(long, alias = "reference-after")]
        reference: Option<PathBuf>,
        /// Original version of the finished reference, with the same framing.
        #[arg(long, requires = "reference")]
        reference_before: Option<PathBuf>,
        /// Append a personal UTF-8 photography skill as visible user text (up to 1500 characters).
        #[arg(long)] skill_file: Option<PathBuf>,
        /// Request one replacement plan with measured feedback from this plan JSON.
        #[arg(long)] refine: Option<String>,
        #[arg(long, requires="refine")] strength: Option<f64>,
        /// Review points locally. With --refine, point positions and measurements enter the prompt.
        #[arg(long)] points: Option<String>,
        /// Describe edits to the current photo. AI image generation is unavailable.
        #[arg(long)]
        prompt: String,
        #[arg(long)]
        out: Option<PathBuf>,
        #[arg(long)]
        request_id: Option<String>,
        /// Stream provider output to stderr. The final proposal still goes to stdout.
        #[arg(long)]
        stream: bool,
    },
}

#[derive(Clone, Copy, ValueEnum)]
enum CliFormat {
    #[value(alias = "jpg")]
    Jpeg,
    Png,
    Png16,
    #[value(alias = "tiff")]
    Tiff16,
    /// Extended-range 32-bit float TIFF with linear ICC.
    Tiff32,
    /// macOS verified HDR gain map in JPEG.
    JpegHdr,
    /// macOS verified HDR gain map in HEIC.
    HeicHdr,
    Webp,
}

enum ExportTarget {
    Standard(ExportFormat),
    GainMap(&'static str),
}

impl CliFormat {
    fn target(self) -> ExportTarget {
        ExportTarget::Standard(match self {
            Self::JpegHdr => return ExportTarget::GainMap("jpeg-hdr"),
            Self::HeicHdr => return ExportTarget::GainMap("heic-hdr"),
            CliFormat::Jpeg => ExportFormat::Jpeg,
            CliFormat::Png16 => ExportFormat::Png16,
            CliFormat::Png => ExportFormat::Png,
            CliFormat::Tiff16 => ExportFormat::Tiff16,
            CliFormat::Tiff32 => ExportFormat::Tiff32,
            CliFormat::Webp => ExportFormat::Webp,
        })
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum CliColorSpace {
    Srgb,
    DisplayP3,
}

impl From<CliColorSpace> for TargetColorSpace {
    fn from(c: CliColorSpace) -> Self {
        match c {
            CliColorSpace::Srgb => TargetColorSpace::Srgb,
            CliColorSpace::DisplayP3 => TargetColorSpace::DisplayP3,
        }
    }
}

#[derive(Clone, Copy, ValueEnum)]
enum CliInputMode {
    Summary,
    Preview,
}

impl From<CliInputMode> for AiInputMode {
    fn from(m: CliInputMode) -> Self {
        match m {
            CliInputMode::Summary => AiInputMode::Summary,
            CliInputMode::Preview => AiInputMode::Preview,
        }
    }
}

struct CliErr {
    code: ErrorCode,
    message: String,
}

impl CliErr {
    fn new(code: ErrorCode, msg: impl Into<String>) -> Self {
        Self {
            code,
            message: msg.into(),
        }
    }
}

fn scan_ingest_source(
    source: &Path,
    options: &ScanOptions,
    selected_files: Option<Vec<PathBuf>>,
    classify: bool,
) -> Result<IngestCatalog, String> {
    let started = std::time::Instant::now();
    let helper = classify.then(scene_classifier::helper_path).transpose()?;
    let mut catalog = if let Some(files) = selected_files {
        // Resolve both input forms against a single parent before the engine filters and pairs.
        let source = std::path::absolute(source).map_err(|e| e.to_string())?;
        let paths = files.into_iter().map(|file| source.join(file)).collect();
        scan_and_group_directory_with_progress(&source, options, Some(paths), None)
    } else {
        scan_and_group_directory(source, options)
    }
    .map_err(|e| e.to_string())?;
    if let Some(helper) = helper {
        scene_classifier::classify(&helper, &mut catalog.items)
            .map_err(|e| format!("on-device scene classification failed: {e}"))?;
        catalog.elapsed_ms = started.elapsed().as_millis() as u64;
    }
    Ok(catalog)
}

fn read_plan_input(spec: &str) -> Result<EditPlan, CliErr> {
    read_request(spec, "plan")
}

fn read_request<T: serde::de::DeserializeOwned>(spec: &str, kind: &str) -> Result<T, CliErr> {
    let raw = if spec == "-" {
        let mut s = String::new();
        io::stdin()
            .read_to_string(&mut s)
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
        s
    } else {
        fs::read_to_string(spec)
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, format!("read `{spec}`: {e}")))?
    };
    serde_json::from_str(&raw)
        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid {kind} JSON: {e}")))
}

fn ensure_safe_output_path(
    out: &Path,
    project_root: &Path,
    original_path: &Path,
    overwrite: bool,
) -> Result<(), CliErr> {
    if out.exists() && !overwrite {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            format!(
                "output `{}` already exists; pass --overwrite to replace",
                out.display()
            ),
        ));
    }
    if out == original_path || out == project_root || out.starts_with(project_root) {
        return Err(CliErr::new(
            ErrorCode::ErrPolicyRefused,
            "refusing to overwrite original asset or project bundle",
        ));
    }
    if let (Ok(abs_out), Ok(abs_orig)) = (fs::canonicalize(out), fs::canonicalize(original_path))
        && abs_out == abs_orig
    {
        return Err(CliErr::new(
            ErrorCode::ErrPolicyRefused,
            "refusing to overwrite original asset",
        ));
    }
    Ok(())
}

fn save_preview(
    project: PathBuf,
    plan: Option<EditPlan>,
    strength: f64,
    out: PathBuf,
    max_edge: u32,
    overwrite: bool,
) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&project)
        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
    let info = store
        .inspect()
        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
    let orig = store
        .resolve_original_path()
        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
    ensure_safe_output_path(&out, store.root(), &orig, overwrite)?;

    let effective_recipe = if let Some(parsed) = plan {
        compare::candidate_recipe(&info, &parsed, strength)?
    } else {
        info.recipe
    };

    let decoded = store.decode_source(&orig)
        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
    let assets = store
        .render_assets(&effective_recipe)
        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
    let rendered = render_cpu(
        &decoded,
        &effective_recipe,
        Some(&assets),
        RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: Some(max_edge),
        },
    )
    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;

    let fmt = match out.extension().and_then(|e| e.to_str()) {
        Some(ext) if ext.eq_ignore_ascii_case("png") => ExportFormat::Png,
        _ => ExportFormat::Jpeg,
    };
    let report = export_image(
        &rendered,
        &out,
        ExportOptions {
            format: fmt,
            jpeg_quality: 88,
        },
    )
    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
    Ok(serde_json::to_value(report).unwrap_or(Value::Null))
}

fn run_auth_login(
    profile: &str,
    api_key_stdin: bool,
    manual: bool,
    no_browser: bool,
    timeout_secs: u64,
) -> Result<Value, CliErr> {
    let preset = find_provider(profile).ok_or_else(|| {
        CliErr::new(
            ErrorCode::ErrInvalidInput,
            format!("unknown provider profile `{profile}`"),
        )
    })?;
    if preset.interactive_plan() {
        return Err(CliErr::new(ErrorCode::ErrPolicyRefused, lumasway_ai::AiError::InteractivePlanRequired.to_string()));
    }
    if preset.offline {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            format!("provider `{}` runs locally and does not require login", preset.id),
        ));
    }

    let mut store =
        AuthStore::load_default().map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;

    if api_key_stdin {
        if preset.base_url.is_empty() {
            return Err(CliErr::new(
                ErrorCode::ErrInvalidInput,
                "save a named custom connection with an endpoint before assigning it a credential",
            ));
        }
        if !preset.accepts_api_key() {
            return Err(CliErr::new(
                ErrorCode::ErrInvalidInput,
                format!(
                    "provider `{}` uses OAuth login; omit `--api-key-stdin` to start web login",
                    preset.id
                ),
            ));
        }
        let mut raw = String::new();
        io::stdin()
            .read_to_string(&mut raw)
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return Err(CliErr::new(
                ErrorCode::ErrInvalidInput,
                "stdin API key was empty",
            ));
        }
        let now = lumasway_ai::auth_store::now_unix_secs();
        store
            .set(
                &preset.id,
                StoredCredential::ApiKey {
                    key: trimmed.to_string(),
                    updated_at: now,
                },
            )
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
        let status = store.status_for(&preset);
        return Ok(json!({
            "authFile": store.path(),
            "status": status
        }));
    }

    if preset.supports_browser_oauth() {
        let status = if manual {
            let challenge = build_browser_login_challenge(&preset, None)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            eprintln!("Open this URL in your browser to sign in to `{}`:", preset.id);
            eprintln!("  {}", challenge.authorize_url);
            if !no_browser {
                let _ = open_in_default_browser(&challenge.authorize_url);
            }
            eprintln!("Paste the final redirect URL (or authorization code) and press Enter:");
            let mut line = String::new();
            io::stdin()
                .read_line(&mut line)
                .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            complete_browser_login_manual(&preset, &challenge, &line, &mut store)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?
        } else {
            run_loopback_browser_login(
                &preset,
                std::time::Duration::from_secs(timeout_secs.max(10)),
                &mut store,
                |challenge| {
                    eprintln!("Signing in to `{}` via browser:", preset.id);
                    eprintln!("  {}", challenge.authorize_url);
                    if !no_browser && !open_in_default_browser(&challenge.authorize_url) {
                        eprintln!("Could not open browser automatically; open the URL above manually.");
                    }
                },
            )
            .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?
        };
        return Ok(json!({
            "authFile": store.path(),
            "status": status
        }));
    }

    if preset.supports_device_oauth() {
        let mut session = start_device_login(&preset, &mut store)
            .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
        let open_url = session
            .verification_uri_complete
            .as_deref()
            .unwrap_or(&session.verification_uri);
        eprintln!("Open this URL to authorize `{}`:", preset.id);
        eprintln!("  {}", open_url);
        eprintln!("Verification code: {}", session.user_code);
        if !no_browser {
            let _ = open_in_default_browser(open_url);
        }

        let deadline =
            std::time::Instant::now() + std::time::Duration::from_secs(timeout_secs.max(10));
        let mut interval = session.interval_secs.max(1);
        loop {
            if std::time::Instant::now() >= deadline {
                return Err(CliErr::new(
                    ErrorCode::ErrAuthFailed,
                    "timed out waiting for device authorization approval",
                ));
            }
            let delay = std::time::Duration::from_secs(interval);
            if delay >= deadline.saturating_duration_since(std::time::Instant::now()) {
                return Err(CliErr::new(ErrorCode::ErrAuthFailed, "device authorization timed out"));
            }
            std::thread::sleep(delay);
            match poll_device_login_once(&preset, &session, &mut store)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?
            {
                DevicePollOutcome::Pending { interval_secs } => {
                    interval = interval_secs.max(5);
                    session.interval_secs = interval;
                }
                DevicePollOutcome::Authorized { auth } => {
                    return Ok(json!({
                        "authFile": store.path(),
                        "status": auth
                    }));
                }
                DevicePollOutcome::Expired => {
                    return Err(CliErr::new(
                        ErrorCode::ErrAuthFailed,
                        "device authorization code expired before approval",
                    ));
                }
                DevicePollOutcome::Denied { detail } => {
                    return Err(CliErr::new(
                        ErrorCode::ErrAuthFailed,
                        format!("authorization denied: {detail}"),
                    ));
                }
            }
        }
    }

    Err(CliErr::new(
        ErrorCode::ErrInvalidInput,
        format!(
            "provider `{}` uses an API key. Pipe it safely with `printf '%s' \"$KEY\" | lumasway auth login --profile {} --api-key-stdin` or set `{}`.",
            preset.id, preset.id, preset.env_var
        ),
    ))
}

fn run_command(cmd: Commands) -> Result<Value, CliErr> {
    match cmd {
        Commands::Schema => Ok(schema_document()),
        Commands::Snapshot { request, confirm } => {
            let operation: lumasway_store::snapshot::Request = read_request(&request, "snapshot")?;
            operation.run(confirm).map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
        }
        Commands::BatchExport { request, confirm } => {
            let job: lumasway_store::delivery::Request = read_request(&request, "batch-export")?;
            job.run(confirm).map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
        }
        Commands::Window { request } => window::call(read_request(&request, "window")?),
        Commands::StyleReview { request } => compare::style_review(read_request(&request, "style-review")?),
        Commands::ReviewPlan { project, plan, strength, points } => {
            compare::review_plan(compare::ReviewCall {
                project, plan: read_plan_input(&plan)?, strength,
                points: points.map(|p| read_request(&p, "points")).transpose()?.unwrap_or_default(),
            })
        }
        Commands::Probe { request } => {
            let probe: lumasway_store::probe::Request = read_request(&request, "probe")?;
            probe.run().map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
        }
        Commands::Series { request, confirm } => {
            let operation: lumasway_store::series::Request = read_request(&request, "series")?;
            operation.run(confirm).map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
        }
        Commands::Doctor => {
            let catalog = provider_catalog();
            let auth_ready: Vec<String> = AuthStore::load_default()
                .map(|store| {
                    store
                        .all_statuses()
                        .into_iter()
                        .filter(|s| s.authenticated)
                        .map(|s| s.provider)
                        .collect()
                })
                .unwrap_or_default();
            Ok(json!({
                "version": env!("CARGO_PKG_VERSION"),
                "schemaVersion": SCHEMA_VERSION,
                "os": std::env::consts::OS,
                "arch": std::env::consts::ARCH,
                "rasterFormats": ["jpeg", "png", "tiff", "webp", "bmp", "qoi"],
                "gainMapFormats": if hdr::helper().is_ok() { vec!["jpeg-hdr", "heic-hdr"] } else { vec![] },
                "exportFormats": ["jpeg", "png", "tiff16", "tiff32", "webp"],
                "lutFormats": ["cube", "3dl", "csp", "hald-png"],
                "presetImportFormats": ["xmp", "acv", "pp3", "dcp"],
                "matchModes": ["color", "tone", "full"],
                "presetLearningInputs": ["before-after", "text", "text-file"],
                "maskFormats": ["png", "tiff"],
                "offline": true,
                "mcp": "stdio-jsonrpc-2.0",
                "providerCatalogVersion": catalog.catalog_version,
                "providerCount": provider_presets().len(),
                "authenticatedProviders": auth_ready
            }))
        }
        Commands::Licenses => Ok(json!({
            "projectLicense": "Apache-2.0",
            "notices": THIRD_PARTY_NOTICES_EMBEDDED
        })),
        Commands::Project { action } => match action {
            ProjectCmd::Create {
                input,
                project,
                portable,
            } => {
                let decoded = decode_file(&input, None)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let store = ProjectStore::create(
                    &project,
                    &input,
                    portable,
                    decoded.classification,
                    decoded.decoder,
                    decoded.width,
                    decoded.height,
                )
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .inspect()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(info).unwrap_or(Value::Null))
            }
            ProjectCmd::Relink { project, input } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .relink(&input)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(info).unwrap_or(Value::Null))
            }
        },
        Commands::PhotoInfo(args) => imports::photo_info(args),
        Commands::Inspect {
            project,
            include_stats,
            include_exif,
        } => {
            let store = ProjectStore::open(&project)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let info = store
                .inspect()
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let stats = if include_stats && info.original_available {
                let orig = store
                    .resolve_original_path()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let decoded = store.decode_source(&orig)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                Some(analyze_image(&decoded))
            } else {
                None
            };
            let mut result = json!({"project": info, "stats": stats});
            if include_exif {
                let original = store.resolve_original_path()
                    .map_err(|error| CliErr::new(error.error_code(), error.to_string()))?;
                let source_exif = photo_metadata::read(&original)
                    .map_err(|error| CliErr::new(ErrorCode::ErrIoOrRender, error.to_string()))?;
                result["sourceExif"] = json!(source_exif);
            }
            Ok(result)
        }
        Commands::Analyze {
            project,
            file,
            plan,
            strength,
            include_scopes,
        } => compare::analyze_photo(compare::AnalyzeArgs {
            project,
            file,
            plan: plan.as_deref().map(read_plan_input).transpose()?,
            strength,
            include_scopes,
        }),
        Commands::Match { args, out } => learn::match_reference(args, out),
        Commands::Compare {
            project,
            reference,
            plan,
            strength,
            samples,
        } => compare::compare_grading(compare::CompareArgs {
            project,
            reference,
            plan: plan.as_deref().map(read_plan_input).transpose()?,
            strength,
            samples: samples.as_deref().map(compare::read_samples).transpose()?.unwrap_or_default(),
        }),
        Commands::Lut { action } => match action {
            LutCmd::Export(args) => imports::export_cube(args),
            LutCmd::Import(args) => imports::import_lut(args),
            LutCmd::List(args) => imports::list_luts(args),
        },
        Commands::Mask { action } => match action {
            MaskCmd::Create { request } => {
                mask_preview::create(read_request(&request, "mask create")?)
            }
            MaskCmd::Import(args) => imports::import_mask(args),
            MaskCmd::List(args) => imports::list_masks(args),
            MaskCmd::Preview { project, slot, out, max_edge, plan, strength } => {
                mask_preview::save(mask_preview::Args {
                    project, slot, out, max_edge, strength,
                    plan: plan.as_deref().map(read_plan_input).transpose()?,
                })
            }
        },
        Commands::Preset { action } => match action {
            PresetCmd::Learn { args, out } => learn::learn_preset(args, out),
            PresetCmd::Import(args) => imports::import_preset(args),
            PresetCmd::List => Ok(json!({"presets": smart_presets(), "photoSkills": lumasway_contract::photo_skills()})),
            PresetCmd::Apply {
                project,
                preset,
                strength,
                request_id,
                dry_run,
            } => {
                let spec = find_preset(&preset).ok_or_else(|| {
                    CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        format!("unknown preset `{preset}`"),
                    )
                })?;
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .inspect()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let plan = EditPlan {
                    schema_version: SCHEMA_VERSION,
                    asset_id: info.asset_id,
                    base_revision: info.current_revision,
                    request_id: request_id.unwrap_or_else(|| {
                        format!("preset-{}-rev{}", spec.id, info.current_revision)
                    }),
                    summary: Some(format!("{} / {}", spec.name.en, spec.name.zh_cn)),
                    intent_understanding: None,
                    operations: spec.operations,
                };
                let res = store
                    .apply_plan(&plan, strength, dry_run)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(res).unwrap_or(Value::Null))
            }
        },
        Commands::Recipe { action } => match action {
            RecipeCmd::Validate { project, plan } => {
                let parsed = read_plan_input(&plan)?;
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .inspect()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let hashes = info.known_assets();
                validate_plan(&parsed, info.classification, &hashes)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(json!({
                    "valid": true,
                    "assetId": parsed.asset_id,
                    "baseRevision": parsed.base_revision,
                    "operationCount": parsed.operations.len()
                }))
            }
            RecipeCmd::Apply {
                project,
                plan,
                strength,
                dry_run,
            } => {
                let parsed = read_plan_input(&plan)?;
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let res = store
                    .apply_plan(&parsed, strength, dry_run)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(res).unwrap_or(Value::Null))
            }
        },
        Commands::History { action } => match action {
            HistoryCmd::List { project } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let list = store
                    .list_history()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(json!({"history": list}))
            }
            HistoryCmd::Undo { project } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .undo()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(info).unwrap_or(Value::Null))
            }
            HistoryCmd::Redo { project } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .redo()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(info).unwrap_or(Value::Null))
            }
        },
        Commands::Preview {
            project,
            plan,
            strength,
            out,
            max_edge,
            overwrite,
        } => {
            let parsed = plan.as_deref().map(read_plan_input).transpose()?;
            save_preview(project, parsed, strength, out, max_edge, overwrite)
        }
        Commands::Export {
            project,
            out,
            format,
            verification,
            color_space,
            quality,
            max_edge,
            overwrite,
        } => {
            let store = ProjectStore::open(&project)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let info = store
                .inspect()
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let orig = store
                .resolve_original_path()
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            ensure_safe_output_path(&out, store.root(), &orig, overwrite)?;

            let format = match format.target() {
                ExportTarget::Standard(fmt) => fmt,
                ExportTarget::GainMap(_) if verification != "standard" => {
                    return Err(CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        "HDR gain maps use their own verification",
                    ));
                }
                ExportTarget::GainMap(native) => {
                    return hdr::export(
                        &store,
                        &out,
                        native,
                        RenderOptions {
                            target_color_space: color_space.into(),
                            max_edge,
                        },
                        quality,
                        overwrite,
                    )
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()));
                }
            };
            let decoded = store.decode_source(&orig)
                .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            let assets = store
                .render_assets(&info.recipe)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let report = lumasway_imaging::render_and_export_checked(
                &decoded,
                &info.recipe,
                Some(&assets),
                RenderOptions {
                    target_color_space: color_space.into(),
                    max_edge,
                },
                &out,
                ExportOptions {
                    format,
                    jpeg_quality: quality,
                },
                serde_json::from_value(json!(verification))
                    .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e.to_string()))?,
                &|| false,
            )
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            Ok(serde_json::to_value(report).unwrap_or(Value::Null))
        }
        Commands::Provider { action } => match action {
            ProviderCmd::OpenrouterLimits => {
                let limits = lumasway_ai::transport::openrouter_limits(None)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(limits).unwrap_or(Value::Null))
            }
            ProviderCmd::List => {
                let catalog = provider_catalog();
                let store = AuthStore::load_default().ok();
                let providers: Vec<Value> = provider_presets()
                    .into_iter()
                    .map(|p| {
                        let auth_status = store.as_ref().map(|s| s.status_for(&p));
                        let mut val = serde_json::to_value(&p).unwrap_or(Value::Null);
                        if p.interactive_plan() { val["interactiveAppOnly"] = json!(true); }
                        if let (Some(obj), Some(st)) = (val.as_object_mut(), auth_status) {
                            obj.insert(
                                "authStatus".into(),
                                serde_json::to_value(st).unwrap_or(Value::Null),
                            );
                        }
                        val
                    })
                    .collect();
                let saved_profiles = store
                    .as_ref()
                    .map(|s| s.list_profiles())
                    .unwrap_or_default();
                Ok(json!({
                    "catalogVersion": catalog.catalog_version,
                    "lastReviewed": catalog.last_reviewed,
                    "providers": providers,
                    "savedProfiles": saved_profiles,
                    "advisories": provider_advisories()
                }))
            }
            ProviderCmd::Test {
                profile,
                model,
                base_url,
            } => {
                let result = test_provider_connection(
                    &profile,
                    model.as_deref(),
                    base_url.as_deref(),
                    None,
                )
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(result).unwrap_or(Value::Null))
            }
            ProviderCmd::Models { profile, base_url } => {
                let models = discover_provider_models(&profile, base_url.as_deref(), None)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(json!({
                    "profile": profile,
                    "models": models
                }))
            }
            ProviderCmd::Local => {
                let runtimes = discover_local_runtimes();
                Ok(json!({ "runtimes": runtimes }))
            }
            ProviderCmd::Profile { action } => match action {
                ProfileCmd::List => {
                    let store = AuthStore::load_default()
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                    Ok(json!({
                        "authFile": store.path(),
                        "profiles": store.list_profiles()
                    }))
                }
                ProfileCmd::Save {
                    name,
                    provider,
                    model,
                    base_url,
                    vision,
                    api_key_stdin,
                    credential_env,
                } => {
                    let preset = find_provider(&provider).ok_or_else(|| {
                        CliErr::new(
                            ErrorCode::ErrInvalidInput,
                            format!("unknown provider profile `{provider}`"),
                        )
                    })?;
                    let api_key = if api_key_stdin {
                        let mut raw = String::new();
                        io::stdin()
                            .read_to_string(&mut raw)
                            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                        if raw.trim().is_empty() {
                            return Err(CliErr::new(ErrorCode::ErrInvalidInput, "stdin API key was empty"));
                        }
                        Some(raw.trim().to_owned())
                    } else {
                        None
                    };
                    let mut store = AuthStore::load_default()
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                    let saved = store
                        .save_profile(ConnectionProfile {
                            name: name.clone(),
                            provider_id: preset.id.clone(),
                            model,
                            base_url,
                            supports_vision_override: vision,
                            credential_env,
                            updated_at: 0,
                        }, api_key)
                        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))?;
                    Ok(json!({
                        "profile": saved,
                        "savedApiKey": api_key_stdin
                    }))
                }
                ProfileCmd::Delete { name } => {
                    let mut store = AuthStore::load_default()
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                    let removed = store
                        .delete_profile(&name)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                    Ok(json!({
                        "name": name,
                        "removed": removed
                    }))
                }
            },
        },
        Commands::Auth { action } => match action {
            AuthCmd::Login {
                profile,
                api_key_stdin,
                manual,
                no_browser,
                timeout_secs,
            } => run_auth_login(&profile, api_key_stdin, manual, no_browser, timeout_secs),
            AuthCmd::Status { profile } => {
                let store = AuthStore::load_default()
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                if let Some(id) = profile {
                    let preset = find_provider(&id).ok_or_else(|| {
                        CliErr::new(
                            ErrorCode::ErrInvalidInput,
                            format!("unknown provider profile `{id}`"),
                        )
                    })?;
                    let status = store.status_for(&preset);
                    Ok(json!({
                        "authFile": store.path(),
                        "status": status
                    }))
                } else {
                    Ok(json!({
                        "authFile": store.path(),
                        "statuses": store.all_statuses()
                    }))
                }
            }
            AuthCmd::Logout { profile } => {
                // Previously saved credentials stay removable after their provider
                // becomes unavailable. This exception is limited to local deletion.
                let mut store = AuthStore::load_default()
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                if store.get(&profile).is_none()
                    && store.get_profile(&profile).is_none()
                    && find_provider(&profile).is_none()
                {
                    return Err(CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        format!("unknown provider profile `{profile}`"),
                    ));
                }
                let removed = store
                    .remove(&profile)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                Ok(json!({
                    "provider": profile,
                    "removed": removed
                }))
            }
        },
        Commands::Ai { action } => match action {
            AiCmd::Plan {
                project,
                profile,
                model,
                base_url,
                input_mode,
                allow_media_to,
                reference,
                reference_before,
                mut prompt,
                skill_file,
                refine,
                strength,
                points,
                out,
                request_id,
                stream,
            } => {
                if let Some(path) = skill_file {
                    let text = fs::read_to_string(path).map_err(|_| CliErr::new(ErrorCode::ErrInvalidInput, "Cannot read UTF-8 skill"))?;
                    if text.trim().is_empty() || text.chars().count() > 1500 || text.contains('\0') {
                        return Err(CliErr::new(ErrorCode::ErrInvalidInput, "Expected 1 to 1500 characters of plain skill text"));
                    }
                    prompt = format!("{}\n{}",text.trim(),prompt);
                }
                let points: Vec<lumasway_store::review::Point> = points.map(|p| read_request(&p, "points")).transpose()?.unwrap_or_default();
                lumasway_store::review::validate_points(&points).map_err(|e|CliErr::new(ErrorCode::ErrInvalidInput,e))?;
                lumasway_ai::check_photo_edit(&prompt, model.as_deref().unwrap_or_default())
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let known_profile = find_provider(&profile).is_some()
                    || AuthStore::load_default()
                        .ok()
                        .and_then(|s| s.get_profile(&profile).cloned())
                        .is_some();
                if !known_profile {
                    return Err(CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        format!("unknown provider profile `{profile}`"),
                    ));
                }
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .inspect()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let orig = store
                    .resolve_original_path()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let decoded = store.decode_source(&orig)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let mode: AiInputMode = input_mode.into();
                if reference.is_some() && (mode != AiInputMode::Preview
                    || !allow_media_to.as_deref().is_some_and(|v| v.eq_ignore_ascii_case(&profile))) {
                    return Err(CliErr::new(ErrorCode::ErrPolicyRefused,
                        "References require --input-mode preview and --allow-media-to matching --profile"));
                }

                let assets = store
                    .render_assets(&info.recipe)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;

                if let Some(path) = refine {
                    if out.as_ref().is_some_and(|dest| dest.exists()) {
                        return Err(CliErr::new(ErrorCode::ErrInvalidInput, "Choose a new file for the refinement"));
                    }
                    let plan = read_plan_input(&path)?;
                    let level = strength.unwrap_or(1.0);
                    compare::candidate_recipe(&info, &plan, level)?;
                    let review = lumasway_store::review::Request { plan, strength: level, points: points.clone() }
                        .run(&store, &decoded, &info).map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                    let feedback = json!({"before":review["before"], "after":review["after"], "targets":review["targets"],
                        "risks":review["risks"], "checks":review["checks"], "comparable":review["comparable"]});
                    let instruction = if prompt.chars().any(|c| ('一'..='鿿').contains(&c)) {
                        "根据本机复测微调一次。保留原意，基于已应用版本返回完整替代方案，数值为绝对目标。"
                    } else {
                        "Refine once from these measurements. Return a complete replacement from the committed recipe with absolute targets."
                    };
                    prompt.push_str(&format!("\n{instruction}\n{feedback}"));
                }
                let (stats, grading_scope, photo_analysis) =
                    lumasway_ai::review::evidence(&decoded, &info.recipe, &assets)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                let preview_jpeg = if mode == AiInputMode::Preview {
                    let (bytes, _, _) =
                        encode_scrubbed_preview_jpeg(&decoded, &info.recipe, Some(&assets), 1024)
                            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    Some(bytes)
                } else {
                    None
                };

                let reference = lumasway_ai::ReferenceLook::load(
                    reference.as_deref(), reference_before.as_deref(), info.classification,
                    prompt.chars().any(|c| ('一'..='鿿').contains(&c)),
                ).map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))?;

                let req = AiPlanRequest {
                    profile,
                    model_override: model,
                    base_url_override: base_url,
                    api_key: None,
                    input_mode: mode,
                    allow_media_to,
                    prompt,
                    asset_id: info.asset_id,
                    base_revision: info.current_revision,
                    request_id: request_id
                        .unwrap_or_else(|| format!("ai-rev{}", info.current_revision)),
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
                let mut stderr = io::stderr().lock();
                let mut emit = |chunk: &str| {
                    let _ = stderr.write_all(chunk.as_bytes()).and_then(|()| stderr.flush());
                };
                let proposal = propose_plan_streaming(
                    &req,
                    stream.then_some(&mut emit as &mut dyn FnMut(&str)),
                );
                if stream {
                    let _ = writeln!(stderr);
                }
                let resp = proposal.map_err(|error| CliErr::new(error.error_code(), error.to_string()))?;
                let mut result = serde_json::to_value(&resp).unwrap_or(Value::Null);
                if !resp.plan.operations.is_empty() {
                    let review = lumasway_store::review::Request {plan: resp.plan.clone(), strength: 1.0, points};
                    let current=store.inspect().map_err(|e|CliErr::new(e.error_code(), e.to_string()))?;
                    compare::candidate_recipe(&current, &review.plan, 1.0)?;
                    result["review"] = review.run(&store,&decoded,&current)
                        .map_err(|e|CliErr::new(ErrorCode::ErrIoOrRender,e))?;
                }
                if let Some(out_path) = out {
                    let plan_bytes = serde_json::to_vec_pretty(&resp.plan)
                        .map_err(|e| CliErr::new(ErrorCode::ErrInternal, e.to_string()))?;
                    fs::write(&out_path, plan_bytes)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                }
                Ok(result)
            }
        },
        Commands::Ingest { action } => match action {
            IngestCmd::Review { catalog, limit, per_group, locked, excluded, tags, cell, reference_id, color_weight } => {
                use lumasway_imaging::ingest::review::{ReviewOptions, review};
                let bytes = fs::read(catalog)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let catalog = serde_json::from_slice(&bytes)
                    .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e.to_string()))?;
                let opts = ReviewOptions { limit: Some(limit), per_group, locked, excluded, tags, cell, reference_id, color_weight };
                let report = review(&catalog, &opts)
                    .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))?;
                serde_json::to_value(report).map_err(|e| CliErr::new(ErrorCode::ErrInternal, e.to_string()))
            }
            IngestCmd::Scan {
                source,
                selected_files,
                no_recursive,
                no_pair_raw_jpeg,
                fast,
                find_duplicates,
                classify,
                preset,
                max_time_gap,
                burst_gap,
                similarity,
                no_adaptive_time_gap,
                no_detect_brackets,
                no_preserve_order,
                respect_camera_bursts,
                out,
            } => {
                let mut grouping = GroupingOptions::from_preset(preset.into());
                if let Some(gap) = max_time_gap {
                    grouping.max_time_gap_secs = gap;
                    grouping.preset = GroupingPreset::Custom;
                }
                if let Some(bg) = burst_gap {
                    grouping.burst_time_gap_secs = bg;
                    grouping.preset = GroupingPreset::Custom;
                }
                if let Some(sim) = similarity {
                    grouping.similarity_threshold = sim;
                    grouping.preset = GroupingPreset::Custom;
                }
                if no_adaptive_time_gap {
                    grouping.adaptive_time_gap = false;
                }
                if no_detect_brackets {
                    grouping.detect_brackets = false;
                }
                if no_preserve_order {
                    grouping.preserve_shooting_order = false;
                }
                if let Some(respect) = respect_camera_bursts {
                    grouping.respect_camera_burst_sequences = respect;
                }
                let opts = ScanOptions {
                    recursive: !no_recursive,
                    pair_raw_jpeg: !no_pair_raw_jpeg,
                    metadata_only: fast,
                    find_duplicates,
                    grouping,
                };
                let catalog = scan_ingest_source(&source, &opts, selected_files, classify)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
                if let Some(out_path) = out {
                    let bytes = serde_json::to_vec_pretty(&catalog)
                        .map_err(|e| CliErr::new(ErrorCode::ErrInternal, e.to_string()))?;
                    fs::write(&out_path, bytes)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                }
                Ok(serde_json::to_value(catalog).unwrap_or(Value::Null))
            }
            IngestCmd::Filter { catalog, filters, query, model_free } => {
                let bytes = fs::read(catalog)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let catalog = serde_json::from_slice(&bytes).map_err(|e| {
                    CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid catalog JSON: {e}"))
                })?;
                ingest_filter::run(ingest_filter::Request { catalog, filters, query, model_free })
                    .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
            }
            IngestCmd::Regroup {
                clock_anchors, reset_clocks,
                catalog,
                model_free,
                preserve_groups,
                preset,
                max_time_gap,
                burst_gap,
                similarity,
                no_adaptive_time_gap,
                no_detect_brackets,
                no_preserve_order,
                respect_camera_bursts,
                out,
            } => {
                let raw = fs::read_to_string(&catalog)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let mut parsed: IngestCatalog = serde_json::from_str(&raw).map_err(|e| {
                    CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid catalog JSON: {e}"))
                })?;
                let mut grouping = GroupingOptions::from_preset(preset.into());
                if let Some(gap) = max_time_gap {
                    grouping.max_time_gap_secs = gap;
                    grouping.preset = GroupingPreset::Custom;
                }
                if let Some(bg) = burst_gap {
                    grouping.burst_time_gap_secs = bg;
                    grouping.preset = GroupingPreset::Custom;
                }
                if let Some(sim) = similarity {
                    grouping.similarity_threshold = sim;
                    grouping.preset = GroupingPreset::Custom;
                }
                if no_adaptive_time_gap {
                    grouping.adaptive_time_gap = false;
                }
                if no_detect_brackets {
                    grouping.detect_brackets = false;
                }
                if no_preserve_order {
                    grouping.preserve_shooting_order = false;
                }
                if let Some(respect) = respect_camera_bursts {
                    grouping.respect_camera_burst_sequences = respect;
                }
                if model_free {
                    lumasway_imaging::isolate_model_free_review(&mut parsed);
                }
                let updated = if let Some(ids) = clock_anchors.or_else(|| reset_clocks.then(Vec::new)) {
                    lumasway_imaging::ingest::align_clocks(&parsed, &grouping, &ids)
                        .map_err(|msg| CliErr::new(ErrorCode::ErrInvalidInput, msg))?
                } else if preserve_groups {
                    refresh_catalog_review(&mut parsed);
                    parsed
                } else {
                    regroup_catalog(&parsed, &grouping)
                };
                if let Some(out_path) = out {
                    let bytes = serde_json::to_vec_pretty(&updated)
                        .map_err(|e| CliErr::new(ErrorCode::ErrInternal, e.to_string()))?;
                    fs::write(&out_path, bytes)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                }
                Ok(serde_json::to_value(updated).unwrap_or(Value::Null))
            }
            IngestCmd::Copy {
                source,
                catalog: catalog_path,
                dest,
                layout,
                scope,
                decisions,
                preset,
                no_pair_raw_jpeg,
                no_skip_existing,
                no_xmp,
                no_manifest,
                reference_only,
                dry_run,
            } => {
                let catalog = if let Some(cat_path) = catalog_path {
                    let raw = fs::read_to_string(&cat_path)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    serde_json::from_str::<IngestCatalog>(&raw).map_err(|e| {
                        CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid catalog JSON: {e}"))
                    })?
                } else if let Some(src_dir) = source {
                    let opts = ScanOptions {
                        recursive: true,
                        pair_raw_jpeg: !no_pair_raw_jpeg,
                        metadata_only: false,
                        find_duplicates: false,
                        grouping: GroupingOptions::from_preset(preset.into()),
                    };
                    scan_and_group_directory(&src_dir, &opts)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?
                } else {
                    return Err(CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        "either --source or --catalog is required for `lumasway ingest copy`",
                    ));
                };
                let parsed_decisions: Vec<CullDecision> = if let Some(dec_path) = decisions {
                    let raw = fs::read_to_string(&dec_path)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    serde_json::from_str(&raw).map_err(|e| {
                        CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid decisions JSON: {e}"))
                    })?
                } else {
                    Vec::new()
                };
                let req = BatchCopyRequest {
                    destination_dir: dest.display().to_string(),
                    layout: layout.into(),
                    scope: scope.into(),
                    skip_existing: !no_skip_existing,
                    write_xmp_sidecars: !no_xmp,
                    write_cull_manifest: !no_manifest,
                    reference_only,
                    dry_run,
                    catalog,
                    decisions: parsed_decisions,
                };
                let report = execute_batch_copy(&req)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                Ok(serde_json::to_value(report).unwrap_or(Value::Null))
            }
        },
        Commands::Mcp { print_config: true, .. } => {
            let program = std::env::current_exe()
                .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            let program = program.to_str().ok_or_else(|| {
                CliErr::new(ErrorCode::ErrInvalidInput, "Executable path is not valid UTF-8")
            })?;
            Ok(json!({
                "mcpServers": {
                    "lumasway": {"command": program, "args": ["mcp", "--catalog-only"]}
                }
            }))
        }
        Commands::Acp | Commands::Mcp { .. } => unreachable!("stdio handled before envelope formatting"),
    }
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    // Enter the selected stdio transport directly, before any provider or project setup.
    let transport = match &cli.command {
        Commands::Acp => Some(("acp", acp::run_stdio_server())),
        Commands::Mcp { catalog_only, print_config: false } => {
            Some(("mcp", mcp::run_stdio_server(*catalog_only)))
        }
        _ => None,
    };
    if let Some((name, result)) = transport {
        return match result {
            Ok(()) => ExitCode::SUCCESS,
            Err(e) => {
                eprintln!("lumasway {name} error: {e}");
                ExitCode::from(1)
            }
        };
    }

    let request_id = "cli-run";
    match run_command(cli.command) {
        Ok(result) => {
            if cli.json {
                let envelope = json!({
                    "schemaVersion": SCHEMA_VERSION,
                    "ok": true,
                    "requestId": request_id,
                    "result": result
                });
                println!("{}", serde_json::to_string_pretty(&envelope).unwrap_or_default());
            } else if let Some(notices) = result.get("notices").and_then(|v| v.as_str()) {
                println!("{notices}");
            } else {
                println!("{}", serde_json::to_string_pretty(&result).unwrap_or_default());
            }
            ExitCode::SUCCESS
        }
        Err(err) => {
            if cli.json {
                let envelope = json!({
                    "schemaVersion": SCHEMA_VERSION,
                    "ok": false,
                    "requestId": request_id,
                    "error": {
                        "code": err.code,
                        "message": err.message,
                        "retryable": err.code.retryable()
                    }
                });
                println!("{}", serde_json::to_string_pretty(&envelope).unwrap_or_default());
            } else {
                eprintln!("error [{:?}]: {}", err.code, err.message);
            }
            ExitCode::from(err.code.exit_code() as u8)
        }
    }
}
