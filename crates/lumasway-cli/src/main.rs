//! LumaSway cross-platform CLI (`lumasway`) and stdio MCP server (L3).

mod compare;
mod mcp;

use clap::{Parser, Subcommand, ValueEnum};
use lumasway_ai::{AiInputMode, AiPlanRequest, find_provider, propose_plan, provider_presets};
use lumasway_color::TargetColorSpace;
use lumasway_contract::{
    EditPlan, ErrorCode, SCHEMA_VERSION, apply_plan_with_strength, find_preset, schema_document,
    smart_presets, validate_plan,
};
use lumasway_imaging::{
    ExportFormat, ExportOptions, RenderOptions, analyze_image, decode_file,
    encode_scrubbed_preview_jpeg, export_image, render_cpu, render_grading_scope,
    render_photo_analysis,
};
use lumasway_store::ProjectStore;
use serde_json::{Value, json};
use std::fs;
use std::io::{self, Read};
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
    /// Inspect project recipe, LUT inventory, and optional automated image diagnosis.
    Inspect {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        include_stats: bool,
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
    /// Import or list 3D .cube LUTs in a project.
    Lut {
        #[command(subcommand)]
        action: LutCmd,
    },
    /// List or apply built-in plain-language presets.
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
        #[arg(long, value_enum, default_value_t = CliColorSpace::Srgb)]
        color_space: CliColorSpace,
        #[arg(long, default_value_t = 92)]
        quality: u8,
        #[arg(long)]
        max_edge: Option<u32>,
        #[arg(long)]
        overwrite: bool,
    },
    /// List BYOK OpenAI-compatible provider presets.
    Provider {
        #[command(subcommand)]
        action: ProviderCmd,
    },
    /// Propose an inspectable, unapplied EditPlan via BYOK API or offline mock advisor.
    Ai {
        #[command(subcommand)]
        action: AiCmd,
    },
    /// Start the stdio newline-delimited JSON-RPC 2.0 MCP server.
    Mcp,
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
    Import {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        file: PathBuf,
        #[arg(long)]
        name: Option<String>,
    },
    List {
        #[arg(long)]
        project: PathBuf,
    },
}

#[derive(Subcommand)]
enum PresetCmd {
    List,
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
    List,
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
        #[arg(long)]
        reference: Option<PathBuf>,
        #[arg(long)]
        prompt: String,
        #[arg(long)]
        out: Option<PathBuf>,
        #[arg(long)]
        request_id: Option<String>,
    },
}

#[derive(Clone, Copy, ValueEnum)]
enum CliFormat {
    Jpeg,
    Png,
    Tiff16,
    Webp,
}

impl From<CliFormat> for ExportFormat {
    fn from(f: CliFormat) -> Self {
        match f {
            CliFormat::Jpeg => ExportFormat::Jpeg,
            CliFormat::Png => ExportFormat::Png,
            CliFormat::Tiff16 => ExportFormat::Tiff16,
            CliFormat::Webp => ExportFormat::Webp,
        }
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

fn read_plan_input(spec: &str) -> Result<EditPlan, CliErr> {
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
        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, format!("invalid plan JSON: {e}")))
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

fn run_command(cmd: Commands) -> Result<Value, CliErr> {
    match cmd {
        Commands::Schema => Ok(schema_document()),
        Commands::Doctor => Ok(json!({
            "version": env!("CARGO_PKG_VERSION"),
            "schemaVersion": SCHEMA_VERSION,
            "os": std::env::consts::OS,
            "arch": std::env::consts::ARCH,
            "rasterFormats": ["jpeg", "png", "tiff", "webp", "bmp", "qoi"],
            "offline": true,
            "mcp": "stdio-jsonrpc-2.0"
        })),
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
        Commands::Inspect {
            project,
            include_stats,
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
                let decoded = decode_file(&orig, None)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                Some(analyze_image(&decoded))
            } else {
                None
            };
            Ok(json!({"project": info, "stats": stats}))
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
            LutCmd::Import {
                project,
                file,
                name,
            } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let rec = store
                    .import_lut(&file, name)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(serde_json::to_value(rec).unwrap_or(Value::Null))
            }
            LutCmd::List { project } => {
                let store = ProjectStore::open(&project)
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                let info = store
                    .inspect()
                    .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                Ok(json!({"luts": info.luts}))
            }
        },
        Commands::Preset { action } => match action {
            PresetCmd::List => Ok(json!({"presets": smart_presets()})),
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
                let hashes: Vec<String> = info.luts.iter().map(|l| l.sha256.clone()).collect();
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
            let store = ProjectStore::open(&project)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let info = store
                .inspect()
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            let orig = store
                .resolve_original_path()
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
            ensure_safe_output_path(&out, store.root(), &orig, overwrite)?;

            let effective_recipe = if let Some(plan_spec) = plan {
                let parsed = read_plan_input(&plan_spec)?;
                let hashes: Vec<String> = info.luts.iter().map(|l| l.sha256.clone()).collect();
                let (rec, _) = apply_plan_with_strength(
                    &info.recipe,
                    &parsed,
                    info.classification,
                    &hashes,
                    strength,
                )
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                rec
            } else {
                info.recipe
            };

            let decoded = decode_file(&orig, None)
                .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            let lut = match &effective_recipe.look_lut {
                Some(r) => Some(
                    store
                        .load_lut(&r.sha256)
                        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?,
                ),
                None => None,
            };
            let rendered = render_cpu(
                &decoded,
                &effective_recipe,
                lut.as_ref(),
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
        Commands::Export {
            project,
            out,
            format,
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

            let decoded = decode_file(&orig, None)
                .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            let lut = match &info.recipe.look_lut {
                Some(r) => Some(
                    store
                        .load_lut(&r.sha256)
                        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?,
                ),
                None => None,
            };
            let rendered = render_cpu(
                &decoded,
                &info.recipe,
                lut.as_ref(),
                RenderOptions {
                    target_color_space: color_space.into(),
                    max_edge,
                },
            )
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            let report = export_image(
                &rendered,
                &out,
                ExportOptions {
                    format: format.into(),
                    jpeg_quality: quality,
                },
            )
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            Ok(serde_json::to_value(report).unwrap_or(Value::Null))
        }
        Commands::Provider { action } => match action {
            ProviderCmd::List => Ok(json!({"providers": provider_presets()})),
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
                prompt,
                out,
                request_id,
            } => {
                if find_provider(&profile).is_none() {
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
                let decoded = decode_file(&orig, None)
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                let stats = analyze_image(&decoded);
                let mode: AiInputMode = input_mode.into();

                let lut = match &info.recipe.look_lut {
                    Some(r) => Some(
                        store
                            .load_lut(&r.sha256)
                            .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?,
                    ),
                    None => None,
                };

                let preview_jpeg = if mode == AiInputMode::Preview {
                    let (bytes, _, _) =
                        encode_scrubbed_preview_jpeg(&decoded, &info.recipe, lut.as_ref(), 1024)
                            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    Some(bytes)
                } else {
                    None
                };

                let reference_jpeg = if let Some(ref_path) = reference {
                    let ref_dec = decode_file(&ref_path, None)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    let (bytes, _, _) = encode_scrubbed_preview_jpeg(
                        &ref_dec,
                        &lumasway_contract::EditRecipe::default(),
                        None,
                        1024,
                    )
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                    Some(bytes)
                } else {
                    None
                };

                let grading_scope = render_grading_scope(&decoded, &info.recipe, lut.as_ref()).ok();
                let photo_analysis =
                    render_photo_analysis(&decoded, &info.recipe, lut.as_ref(), false)
                        .ok()
                        .map(|(analysis, _)| analysis);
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
                    preview_jpeg,
                    reference_jpeg,
                };
                let resp =
                    propose_plan(&req).map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
                if let Some(out_path) = out {
                    let plan_bytes = serde_json::to_vec_pretty(&resp.plan)
                        .map_err(|e| CliErr::new(ErrorCode::ErrInternal, e.to_string()))?;
                    fs::write(&out_path, plan_bytes)
                        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
                }
                Ok(serde_json::to_value(resp).unwrap_or(Value::Null))
            }
        },
        Commands::Mcp => unreachable!("handled before envelope formatting"),
    }
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    if matches!(cli.command, Commands::Mcp) {
        return match mcp::run_stdio_server() {
            Ok(()) => ExitCode::SUCCESS,
            Err(e) => {
                eprintln!("lumasway mcp error: {e}");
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
