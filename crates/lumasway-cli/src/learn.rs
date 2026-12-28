//! Read-only local preset learning. A saved plan is always separate from project history.

use crate::CliErr;
use clap::{Args, ValueEnum};
use lumasway_ai::tutorial::{MAX_TUTORIAL_BYTES, parse_tutorial};
use lumasway_contract::{
    EditOperation, EditPlan, ErrorCode, SCHEMA_VERSION, canonical_plan_hash, validate_plan,
};
use lumasway_imaging::learn_look::learn_look;
use lumasway_store::{ProjectInspect, ProjectStore, StoreError};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    fs::{self, File},
    io::{self, Read, Write},
    path::{Path, PathBuf},
};

#[derive(Clone, Copy, Default, Deserialize, ValueEnum)]
#[serde(rename_all = "lowercase")]
enum Language {
    #[default]
    En,
    Zh,
}

#[derive(Args, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct LearnPreset {
    /// Project whose input type and current revision will be used for the plan.
    #[arg(long)]
    project: PathBuf,
    /// Unedited raster export, aligned with --after.
    #[arg(long)]
    before: Option<PathBuf>,
    /// Edited raster export of the same photograph and framing.
    #[arg(long)]
    after: Option<PathBuf>,
    /// Written instructions in Chinese or English.
    #[arg(long)]
    text: Option<String>,
    /// UTF-8 instructions from a file or '-' for stdin.
    #[arg(long)]
    text_file: Option<PathBuf>,
    /// Language for the explanation and warnings.
    #[arg(long, value_enum, default_value_t = Language::En)]
    #[serde(default)]
    lang: Language,
}

fn invalid(message: impl Into<String>) -> CliErr {
    CliErr::new(ErrorCode::ErrInvalidInput, message)
}

fn io_error(error: io::Error) -> CliErr {
    CliErr::new(ErrorCode::ErrIoOrRender, error.to_string())
}

fn store_error(error: StoreError) -> CliErr {
    CliErr::new(error.error_code(), error.to_string())
}

fn read_tutorial(source: impl Read) -> Result<String, CliErr> {
    let mut bytes = Vec::new();
    source
        .take(MAX_TUTORIAL_BYTES as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(io_error)?;
    if bytes.len() > MAX_TUTORIAL_BYTES {
        return Err(invalid(format!(
            "Tutorial exceeds {MAX_TUTORIAL_BYTES} bytes"
        )));
    }
    String::from_utf8(bytes).map_err(|_| invalid("Expected UTF-8 tutorial text"))
}

fn read_tutorial_path(path: &Path) -> Result<String, CliErr> {
    if path == Path::new("-") {
        return read_tutorial(io::stdin().lock());
    }
    if !path.metadata().map_err(io_error)?.is_file() {
        return Err(invalid("Expected a regular tutorial file"));
    }
    read_tutorial(File::open(path).map_err(io_error)?)
}

fn save_plan(path: &Path, project: &Path, plan: &EditPlan) -> Result<(), CliErr> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let parent = parent.canonicalize().map_err(io_error)?;
    if parent.starts_with(project.canonicalize().map_err(io_error)?) {
        return Err(CliErr::new(
            ErrorCode::ErrPolicyRefused,
            "Save the plan outside the project bundle",
        ));
    }
    let target = parent.join(
        path.file_name()
            .ok_or_else(|| invalid("Expected a plan filename"))?,
    );
    let data = serde_json::to_vec_pretty(plan).map_err(|e| invalid(e.to_string()))?;
    let mut file = File::create_new(&target).map_err(|e| match e.kind() {
        io::ErrorKind::AlreadyExists => {
            invalid("Plan output already exists. Choose a new filename.")
        }
        _ => io_error(e),
    })?;
    if let Err(error) = file.write_all(&data).and_then(|_| file.sync_all()) {
        let _ = fs::remove_file(target);
        return Err(io_error(error));
    }
    Ok(())
}

pub(crate) fn via_mcp(args: LearnPreset) -> Result<Value, CliErr> {
    // stdin belongs to the JSON-RPC transport.
    if args.text_file.as_deref() == Some(Path::new("-")) {
        return Err(invalid("Provide text or a local file path, not stdin"));
    }
    learn_preset(args, None)
}

pub(crate) fn learn_preset(args: LearnPreset, out: Option<PathBuf>) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let info = store.inspect().map_err(store_error)?;
    let zh = matches!(args.lang, Language::Zh);
    let (report, summary, operations) = match (args.before, args.after, args.text, args.text_file) {
        (Some(before), Some(after), None, None) => {
            let result = learn_look(&before, &after, info.classification, zh).map_err(invalid)?;
            (json!(result), result.summary, result.operations)
        }
        (None, None, text, path) if text.is_some() != path.is_some() => {
            let text = match path {
                Some(path) => read_tutorial_path(&path)?,
                None => text.unwrap_or_default(),
            };
            let result =
                parse_tutorial(text.trim_start_matches('\u{feff}'), info.classification, zh)
                    .map_err(invalid)?;
            (json!(result), result.summary, result.operations)
        }
        _ => {
            return Err(invalid(if zh {
                "请选择一组修前与修后照片，或提供一份文字教程。"
            } else {
                "Choose a before/after pair, text, or a text file."
            }));
        }
    };
    if operations.is_empty() {
        return Err(invalid("No compatible adjustments were found"));
    }
    with_plan(
        report,
        &info,
        summary,
        operations,
        "learn",
        store.root(),
        out,
    )
}

fn with_plan(
    mut report: Value,
    info: &ProjectInspect,
    summary: String,
    operations: Vec<EditOperation>,
    prefix: &str,
    root: &Path,
    out: Option<PathBuf>,
) -> Result<Value, CliErr> {
    let mut plan = EditPlan {
        schema_version: SCHEMA_VERSION,
        asset_id: info.asset_id.clone(),
        base_revision: info.current_revision,
        request_id: String::new(),
        summary: Some(summary),
        intent_understanding: None,
        operations,
    };
    plan.request_id = format!("{prefix}-{}", canonical_plan_hash(&plan, 1.0));
    validate_plan(&plan, info.classification, &info.known_assets())
        .map_err(|e| CliErr::new(e.error_code(), e.to_string()))?;
    if let Some(path) = out {
        save_plan(&path, root, &plan)?;
    }
    report["plan"] = json!(plan);
    Ok(report)
}

#[derive(Default, Deserialize, ValueEnum, Clone, Copy)]
#[serde(rename_all = "lowercase")]
enum MatchMode {
    Camera,
    Color,
    Tone,
    #[default]
    Full,
}

fn full_strength() -> f64 {
    1.0
}

#[derive(Args, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct MatchArgs {
    #[arg(long)]
    project: PathBuf,
    /// A local raster reference. No alignment with the original is required.
    #[arg(long)]
    reference: Option<PathBuf>,
    #[arg(long, value_enum, default_value_t = MatchMode::Full)]
    #[serde(default)]
    mode: MatchMode,
    /// Fraction of the fitted adjustments to include in the returned targets (0..1).
    #[arg(long, default_value_t = 1.0)]
    #[serde(default = "full_strength")]
    strength: f64,
    /// Penalize shifts in skin-like colors.
    #[arg(long)]
    #[serde(default)]
    protect_skin: bool,
    #[arg(long, value_enum, default_value_t = Language::En)]
    #[serde(default)]
    lang: Language,
}

pub(crate) fn match_reference(args: MatchArgs, out: Option<PathBuf>) -> Result<Value, CliErr> {
    if !(0.0..=1.0).contains(&args.strength) {
        return Err(invalid("Expected strength between 0 and 1"));
    }
    if matches!(args.mode, MatchMode::Camera) && args.reference.is_some() {
        return Err(invalid("Camera mode uses the project RAW. Omit --reference."));
    }
    if !matches!(args.mode, MatchMode::Camera) && !args.reference.as_ref().is_some_and(|p| p.is_file()) {
        return Err(invalid("Expected a regular reference image file"));
    }
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let info = store.inspect().map_err(store_error)?;
    let original = store.resolve_original_path().map_err(store_error)?;
    let source = store.decode_source(&original)
        .map_err(|err| CliErr::new(ErrorCode::ErrIoOrRender, err.to_string()))?;
    if source.classification != info.classification {
        return Err(invalid(
            "This project requires the original platform decoder",
        ));
    }
    let mode = match args.mode {
        MatchMode::Camera => "camera",
        MatchMode::Color => "color",
        MatchMode::Tone => "tone",
        MatchMode::Full => "full",
    };
    let result = if let Some(reference) = args.reference.as_ref() {
        let assets = store.render_assets(&info.recipe).map_err(store_error)?;
        lumasway_imaging::match_look::match_look(
        &source,
        &info.recipe,
        Some(&assets),
        reference,
        mode,
        args.strength,
        args.protect_skin,
        matches!(args.lang, Language::Zh),
        )
    } else {
        lumasway_app::match_camera(&store, &source, &info, args.strength, args.protect_skin, matches!(args.lang, Language::Zh))
    }.map_err(invalid)?;
    let mut report = json!(result);
    report["classification"] = json!(source.classification);
    report["mode"] = json!(mode);
    report["strength"] = json!(args.strength);
    report["protectSkin"] = json!(args.protect_skin);
    report["metric"] = json!("oklab-distribution");
    if result.operations.is_empty() {
        report["plan"] = Value::Null;
        return Ok(report);
    }
    with_plan(
        report,
        &info,
        result.summary,
        result.operations,
        "match",
        store.root(),
        out,
    )
}
