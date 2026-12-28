//! Shared offline CLI and MCP entry points for reading shooting data and importing looks.

use crate::CliErr;
use clap::Args;
use lumasway_contract::{
    EditPlan, ErrorCode, SCHEMA_VERSION, canonical_plan_hash, import_preset::load_preset,
};
use lumasway_store::{ProjectStore, StoreError};
use serde::Deserialize;
use serde_json::{Value, json};
use std::path::PathBuf;

#[derive(Args, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct PhotoInfo {
    file: PathBuf,
}

#[derive(Args, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Project {
    #[arg(long)]
    project: PathBuf,
}

#[derive(Args, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ImportLut {
    #[arg(long)]
    project: PathBuf,
    #[arg(long)]
    file: Option<PathBuf>,
    /// Built-in FilmSim look (CC0, Sébastien Guyader).
    #[arg(long, conflicts_with_all = ["file", "name"], value_parser = ["provia", "classic-chrome", "velvia", "acros"])]
    builtin: Option<String>,
    #[arg(long)]
    name: Option<String>,
}

#[derive(Args, Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ImportMask {
    #[arg(long)]
    project: PathBuf,
    #[arg(long)]
    file: PathBuf,
}

#[derive(Args, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct ImportPreset {
    #[arg(long)]
    project: PathBuf,
    #[arg(long)]
    file: PathBuf,
    /// Apply the supported settings at this strength, from 0 to 1.
    #[arg(long, default_value_t = 1.0)]
    #[serde(default = "full_strength")]
    strength: f64,
    /// Require this revision. Reuse it with --request-id for idempotent retries.
    #[arg(long)]
    base_revision: Option<u64>,
    #[arg(long)]
    pub(crate) request_id: Option<String>,
    /// Return the converted plan, skipped fields and effect on the recipe without committing.
    #[arg(long)]
    #[serde(default = "mcp_preview")]
    pub(crate) dry_run: bool,
}

fn full_strength() -> f64 {
    1.0
}

// CLI follows preset apply. A remote tool call must explicitly opt into committing.
fn mcp_preview() -> bool {
    true
}

fn store_error(error: StoreError) -> CliErr {
    CliErr::new(error.error_code(), error.to_string())
}

pub(crate) fn photo_info(args: PhotoInfo) -> Result<Value, CliErr> {
    let metadata = lumasway_imaging::read_photo_metadata(&args.file)
        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
    Ok(json!({ "metadata": metadata }))
}

pub(crate) fn import_lut(args: ImportLut) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let record = match (args.file, args.builtin, args.name) {
        (Some(file), None, name) => store.import_lut(&file, name),
        (None, Some(id), None) => store.import_film(&id),
        _ => Err(StoreError::InvalidLut("Choose a file or one built-in film".into())),
    }.map_err(store_error)?;
    Ok(json!(record))
}

pub(crate) fn list_luts(args: Project) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let info = store.inspect().map_err(store_error)?;
    Ok(json!({ "luts": info.luts }))
}

pub(crate) fn import_mask(args: ImportMask) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let record = store.import_mask(&args.file).map_err(store_error)?;
    Ok(json!(record))
}

pub(crate) fn list_masks(args: Project) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let info = store.inspect().map_err(store_error)?;
    Ok(json!({ "masks": info.masks }))
}

pub(crate) fn import_preset(args: ImportPreset) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let info = store.inspect().map_err(store_error)?;
    let preset = load_preset(&args.file, info.classification)
        .map_err(|message| CliErr::new(ErrorCode::ErrInvalidInput, message))?;
    let mut plan = EditPlan {
        schema_version: SCHEMA_VERSION,
        asset_id: info.asset_id,
        base_revision: args.base_revision.unwrap_or(info.current_revision),
        request_id: String::new(),
        summary: Some(format!("Import {} preset", preset.format.to_uppercase())),
        intent_understanding: None,
        operations: preset.operations,
    };
    plan.request_id = args
        .request_id
        .unwrap_or_else(|| format!("import-{}", canonical_plan_hash(&plan, args.strength)));
    let receipt = store
        .apply_plan(&plan, args.strength, args.dry_run)
        .map_err(store_error)?;
    Ok(json!({
        "format": preset.format,
        "creator": preset.creator,
        "skipped": preset.skipped,
        "warnings": preset.warnings,
        "plan": plan,
        "strength": args.strength,
        "receipt": receipt
    }))
}

#[derive(Args, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ExportCube {
    #[arg(long)]
    project: PathBuf,
    #[arg(long)]
    out: PathBuf,
    #[arg(long)]
    size: Option<usize>,
    #[arg(long)]
    strength: Option<f32>,
}

pub fn export_cube(args: ExportCube) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    store
        .export_cube(
            &args.out,
            args.size.unwrap_or(33),
            args.strength.unwrap_or(1.),
        )
        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
}
