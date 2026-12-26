//! CLI / MCP share the same local-mask preview and exclusive output policy.
use crate::{CliErr, compare::candidate_recipe};
use lumasway_contract::{EditPlan, ErrorCode, local::LAYER_COUNT};
use lumasway_imaging::{mask::Mask, render_local_mask};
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
    let source = store
        .decode_source(&store.resolve_original_path().map_err(store_error)?)
        .map_err(io)?;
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

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct PaintRequest {
    project: PathBuf,
    out: PathBuf,
    #[serde(default)]
    marks: Vec<lumasway_imaging::painting::Mark>,
    #[serde(default)]
    base: Base,
}

#[derive(Default, Deserialize, Clone, Copy, PartialEq)]
#[serde(rename_all = "camelCase")]
enum Base {
    #[default]
    Blank,
    Current,
    People,
    Face,
    Subject,
}

fn vision(base: Base, width: u32, height: u32, rgba: &[u8]) -> Result<Vec<u8>, CliErr> {
    use std::process::{Command, Stdio};
    let kind = match base {
        Base::People => "people",
        Base::Face => "face",
        Base::Subject => "subject",
        _ => return Err(io("Expected a Vision selection")),
    };
    let path = std::env::current_exe()
        .and_then(|p| p.canonicalize())
        .map_err(io)?
        .with_file_name("lumasway-portrait");
    if !cfg!(target_os = "macos") || !path.symlink_metadata().is_ok_and(|m| m.is_file()) {
        return Err(io(
            "Vision masks require the packaged macOS CLI. Alternatively use an imported mask.",
        ));
    }
    let mut child = Command::new(path)
        .arg(kind)
        .arg(width.to_string())
        .arg(height.to_string())
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(io)?;
    let sent = child.stdin.take().unwrap().write_all(rgba);
    let output = child.wait_with_output().map_err(io)?;
    if !output.status.success() || output.stdout.len() != (width * height) as usize {
        return Err(io(
            "No usable Vision selection. Try manual sampling or painting.",
        ));
    }
    sent.map_err(io)?;
    let quality = lumasway_imaging::style::mask_quality(&output.stdout).map_err(io)?;
    if let Some(reason) = quality.skip {
        return Err(io(format!("Automatic mask skipped ({reason}, {:.1}% coverage). Try manual painting.", quality.coverage * 100.)));
    }
    Ok(output.stdout)
}

pub fn create(args: PaintRequest) -> Result<Value, CliErr> {
    use lumasway_imaging::{
        RenderOptions,
        painting::paint,
        photo_analysis::{WORK_PREVIEW_MAX_EDGE, build_working_copy},
        render_cpu,
    };
    let invalid = |e: &str| CliErr::new(ErrorCode::ErrInvalidInput, e);
    if !args
        .out
        .extension()
        .is_some_and(|s| s.eq_ignore_ascii_case("png"))
        || (args.marks.is_empty() && args.base == Base::Blank)
    {
        return Err(invalid("Expected .png and at least one selection or mark"));
    }
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let dir = args
        .out
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()
        .map_err(io)?;
    if dir.starts_with(args.project.canonicalize().map_err(io)?)
        || args.out.try_exists().map_err(io)?
    {
        return Err(invalid("Choose a new file outside the project"));
    }
    let info = store.inspect().map_err(store_error)?;
    let src = store
        .decode_source(&store.resolve_original_path().map_err(store_error)?)
        .map_err(io)?;
    if src.classification != info.classification {
        return Err(invalid("Project decoder mismatch"));
    }
    let work = build_working_copy(&src, WORK_PREVIEW_MAX_EDGE);
    drop(src);
    let mut frame =
        render_cpu(&work, &Default::default(), None, RenderOptions::default()).map_err(io)?;
    let (w, h) = (frame.width, frame.height);
    let rgba: Vec<_> = frame
        .pixels
        .iter()
        .flat_map(|p| {
            let [r, g, b] = p.map(|v| (v.clamp(0., 1.) * 255.).round() as u8);
            [r, g, b, 255]
        })
        .collect();
    let mut bytes = match args.base {
        Base::Blank => vec![0; (w * h) as usize],
        Base::Current => store
            .working_mask(&info.recipe, w, h)
            .map_err(store_error)?,
        other => vision(other, w, h, &rgba)?,
    };
    paint(w as usize, h as usize, &rgba, &mut bytes, &args.marks).map_err(|e| invalid(&e))?;
    let coverage = bytes.iter().map(|&x| x as f64 / 255.).sum::<f64>() / bytes.len() as f64;
    for (p, v) in frame.pixels.iter_mut().zip(bytes) {
        *p = [v as f32 / 255.; 3];
    }
    let data = Mask::from_coverage(&frame)
        .and_then(|m| m.png_bytes())
        .map_err(io)?;
    let mut out = tempfile::NamedTempFile::new_in(dir).map_err(io)?;
    out.write_all(&data)
        .and_then(|_| out.as_file().sync_all())
        .map_err(io)?;
    out.persist_noclobber(&args.out).map_err(io)?;
    Ok(
        json!({"out":args.out,"width":w,"height":h,"coverage":coverage,"bitDepth":16,"coverageBits":8,
        "revision":info.current_revision,"classification":info.classification,"vision":matches!(args.base,Base::People|Base::Subject|Base::Face)}),
    )
}
