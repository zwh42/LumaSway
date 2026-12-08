//! LumaSway cross-platform CLI (`lumasway`) and stdio MCP server (L3).

mod compare;
mod mcp;
mod photo_metadata;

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
    /// Inspect project recipe, LUT inventory, and optional automated image diagnosis.
    Inspect {
        #[arg(long)]
        project: PathBuf,
        #[arg(long)]
        include_stats: bool,
        /// Read the original photo’s EXIF locally, including any GPS tags.
        #[arg(long)]
        include_exif: bool,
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
    /// List or test AI provider, Coding Plan, and subscription presets.
    Provider {
        #[command(subcommand)]
        action: ProviderCmd,
    },
    /// Sign in to subscription/OAuth providers, save API keys via stdin, check status, or log out.
    Auth {
        #[command(subcommand)]
        action: AuthCmd,
    },
    /// Propose an inspectable, unapplied EditPlan via BYOK API, Coding Plan, OAuth subscription, or offline mock advisor.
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
    /// List all Open Platform APIs, Coding Plans, OAuth subscription providers, and policy advisories.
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
    /// Discover available models and inferred vision capabilities from a provider's /models endpoint.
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
    /// Authenticate a provider via browser OAuth PKCE, device code, or stdin API key.
    Login {
        #[arg(long)]
        profile: String,
        /// Read an API key or Coding Plan key from stdin (never pass secrets as CLI flags).
        #[arg(long)]
        api_key_stdin: bool,
        /// Use manual callback-URL/code paste instead of a local loopback HTTP server.
        #[arg(long)]
        manual: bool,
        /// Print the sign-in URL without launching the system browser.
        #[arg(long)]
        no_browser: bool,
        /// Timeout in seconds for browser callback or device-code approval.
        #[arg(long, default_value_t = 300)]
        timeout_secs: u64,
    },
    /// Show redacted authentication status for one or all providers (never prints keys or tokens).
    Status {
        #[arg(long)]
        profile: Option<String>,
    },
    /// Remove locally stored credentials for a provider profile.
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
        #[arg(long)]
        reference: Option<PathBuf>,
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
        let session = start_device_login(&preset, &mut store)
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
            std::thread::sleep(std::time::Duration::from_secs(interval));
            match poll_device_login_once(&preset, &session, &mut store)
                .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?
            {
                DevicePollOutcome::Pending { interval_secs } => {
                    interval = interval_secs.max(1);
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
            "provider `{}` uses an API key (or Coding Plan key). Pipe it safely with `printf '%s' \"$KEY\" | lumasway auth login --profile {} --api-key-stdin` or set `{}`.",
            preset.id, preset.id, preset.env_var
        ),
    ))
}

fn run_command(cmd: Commands) -> Result<Value, CliErr> {
    match cmd {
        Commands::Schema => Ok(schema_document()),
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
                "offline": true,
                "mcp": "stdio-jsonrpc-2.0",
                "providerCatalogVersion": catalog.catalog_version,
                "providerCount": catalog.providers.len(),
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
                let decoded = decode_file(&orig, None)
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
            let report = lumasway_imaging::export_image_with_metadata(
                &rendered,
                &out,
                ExportOptions {
                    format: format.into(),
                    jpeg_quality: quality,
                },
                info.recipe.metadata_exif.as_ref(),
                &|| false,
            )
            .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
            Ok(serde_json::to_value(report).unwrap_or(Value::Null))
        }
        Commands::Provider { action } => match action {
            ProviderCmd::List => {
                let catalog = provider_catalog();
                let store = AuthStore::load_default().ok();
                let providers: Vec<Value> = provider_presets()
                    .into_iter()
                    .map(|p| {
                        let auth_status = store.as_ref().map(|s| s.status_for(&p));
                        let mut val = serde_json::to_value(&p).unwrap_or(Value::Null);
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
                let mut store = AuthStore::load_default()
                    .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e))?;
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
                prompt,
                out,
                request_id,
                stream,
            } => {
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
