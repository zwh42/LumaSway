//! CLI / MCP share the same local-mask preview and exclusive output policy.
use crate::{CliErr, compare::candidate_recipe};
use lumasway_contract::{EditPlan, ErrorCode, local::LAYER_COUNT};
use lumasway_imaging::{decode_file, mask::Mask, render_local_mask};
use lumasway_store::{ProjectStore, StoreError};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    fs::File,
    io::Write,
    path::{Path, PathBuf},
};

pub const DEFAULT_EDGE: u32 = 384;
fn default_edge() -> u32 {
    DEFAULT_EDGE
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Args {
    pub project: PathBuf,
    pub slot: usize,
    pub out: PathBuf,
    #[serde(default = "default_edge")]
    pub max_edge: u32,
    pub plan: Option<EditPlan>,
    pub strength: Option<f64>,
}

fn io(error: impl std::fmt::Display) -> CliErr {
    CliErr::new(ErrorCode::ErrIoOrRender, error.to_string())
}

fn store_error(e: StoreError) -> CliErr {
    CliErr::new(e.error_code(), e.to_string())
}

pub fn save(args: Args) -> Result<Value, CliErr> {
    let invalid = |reason: &str| CliErr::new(ErrorCode::ErrInvalidInput, reason);
    if !(1..=LAYER_COUNT).contains(&args.slot) || !(1..=8000).contains(&args.max_edge) {
        return Err(invalid("slot must be 1..3 and maxEdge must be 1..8000"));
    }
    if args.strength.is_some() && args.plan.is_none() {
        return Err(invalid("strength requires a plan"));
    }
    if !args
        .out
        .extension()
        .is_some_and(|s| s.eq_ignore_ascii_case("png"))
    {
        return Err(invalid("Choose a new .png file"));
    }
    let dir = args
        .out
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()
        .map_err(io)?;
    if dir.starts_with(args.project.canonicalize().map_err(io)?) {
        return Err(CliErr::new(
            ErrorCode::ErrPolicyRefused,
            "Save the mask outside the project bundle",
        ));
    }
    let target = dir.join(
        args.out
            .file_name()
            .ok_or_else(|| invalid("Expected a PNG filename"))?,
    );
    if target.try_exists().map_err(io)? {
        return Err(invalid("Mask output already exists"));
    }
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let snapshot = store.inspect().map_err(store_error)?;
    let recipe = match &args.plan {
        Some(plan) => candidate_recipe(&snapshot, plan, args.strength.unwrap_or(1.))?,
        None => snapshot.recipe,
    };
    let source =
        decode_file(&store.resolve_original_path().map_err(store_error)?, None).map_err(io)?;
    if source.classification != snapshot.classification {
        return Err(invalid(
            "This project requires the original platform decoder",
        ));
    }
    let frame = render_local_mask(&source, &recipe, args.slot, args.max_edge).map_err(io)?;
    let data = Mask::from_coverage(&frame)
        .and_then(|m| m.png_bytes())
        .map_err(io)?;
    let mut file = File::create_new(&target).map_err(io)?;
    if let Err(e) = file.write_all(&data).and_then(|()| file.sync_all()) {
        drop(file);
        let _ = std::fs::remove_file(&target);
        return Err(io(e));
    }
    Ok(
        json!({"out": args.out,"slot":args.slot,"width":frame.width,"height":frame.height,
        "bitDepth":16,"format":"png","bytesWritten":data.len(),"classification":source.classification,
        "revision":snapshot.current_revision,"candidate":args.plan.is_some()}),
    )
}
