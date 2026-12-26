use crate::CliErr;
use lumasway_contract::{CropRect, EditPlan, EditRecipe, ErrorCode};
use lumasway_imaging::{
    DecodedImage, GradingScope, PhotoAnalysis, decode_file, diff_photo_analyses,
    render_grading_scope_with_samples, render_photo_analysis,
};
use lumasway_store::{ProjectInspect, ProjectStore, StoreError};
use serde::Deserialize;
use serde_json::{Value, json};
use std::path::{Path, PathBuf};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct AnalyzeArgs {
    pub project: Option<PathBuf>,
    pub file: Option<PathBuf>,
    pub plan: Option<EditPlan>,
    pub strength: Option<f64>,
    #[serde(default)]
    pub include_scopes: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct CompareArgs {
    pub project: PathBuf,
    pub reference: PathBuf,
    pub plan: Option<EditPlan>,
    pub strength: Option<f64>,
    #[serde(default)]
    pub samples: Vec<SamplePair>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SamplePair {
    label: String,
    current: CropRect,
    reference: CropRect,
    candidate: Option<CropRect>,
}

pub(crate) fn read_samples(path: &Path) -> Result<Vec<SamplePair>, CliErr> {
    let data = std::fs::read(path).map_err(|err| {
        CliErr::new(
            ErrorCode::ErrIoOrRender,
            format!("read `{}`: {err}", path.display()),
        )
    })?;
    serde_json::from_slice(&data).map_err(|err| {
        CliErr::new(
            ErrorCode::ErrInvalidInput,
            format!("invalid samples JSON: {err}"),
        )
    })
}

/// Preview, analysis and comparison must all simulate the same project revision.
pub(crate) fn candidate_recipe(
    snapshot: &ProjectInspect,
    plan: &EditPlan,
    strength: f64,
) -> Result<EditRecipe, CliErr> {
    lumasway_app::preview_plan(snapshot, plan, strength)
        .map(|(recipe, _)| recipe)
        .map_err(store_error)
}

pub(crate) fn analyze_photo(args: AnalyzeArgs) -> Result<Value, CliErr> {
    if args.project.is_some() == args.file.is_some() {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            "provide exactly one of `project` or `file`",
        ));
    }
    if args.strength.is_some() && args.plan.is_none() {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            "strength requires a plan",
        ));
    }
    if args.file.is_some() && args.plan.is_some() {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            "plan requires a project",
        ));
    }

    if let Some(file_path) = args.file {
        let decoded = decode_file(&file_path, None).map_err(imaging_error)?;
        let (analysis, scopes) = render_photo_analysis(
            &decoded,
            &EditRecipe::default(),
            None,
            args.include_scopes,
        )
        .map_err(imaging_error)?;
        return Ok(json!({
            "source": file_path.display().to_string(),
            "colorSpace": "srgb",
            "analysis": analysis,
            "scopes": scopes,
        }));
    }

    let project = args.project.expect("checked project/file xor");
    let store = ProjectStore::open(&project).map_err(store_error)?;
    let snapshot = store.inspect().map_err(store_error)?;
    let effective_recipe = if let Some(plan) = args.plan.as_ref() {
        candidate_recipe(&snapshot, plan, args.strength.unwrap_or(1.0))?
    } else {
        snapshot.recipe.clone()
    };

    let original_path = store.resolve_original_path().map_err(store_error)?;
    let decoded = store.decode_source(&original_path).map_err(imaging_error)?;
    let (analysis, scopes) =
        lumasway_app::analyze_project(&store, &decoded, &effective_recipe, args.include_scopes)
            .map_err(app_error)?;

    Ok(json!({
        "assetId": snapshot.asset_id,
        "baseRevision": snapshot.current_revision,
        "colorSpace": "srgb",
        "analysis": analysis,
        "scopes": scopes,
    }))
}

pub(crate) fn compare_grading(args: CompareArgs) -> Result<Value, CliErr> {
    if args.strength.is_some() && args.plan.is_none() {
        return Err(CliErr::new(
            ErrorCode::ErrInvalidInput,
            "strength requires a plan",
        ));
    }
    for sample in &args.samples {
        if sample.candidate.is_some() && args.plan.is_none() {
            return Err(CliErr::new(
                ErrorCode::ErrInvalidInput,
                "candidate sample requires a plan",
            ));
        }
        for (frame, region) in [
            ("current", Some(sample.current)),
            ("reference", Some(sample.reference)),
            ("candidate", sample.candidate),
        ] {
            if let Some(region) = region {
                region.validate().map_err(|err| {
                    CliErr::new(
                        ErrorCode::ErrInvalidInput,
                        format!("invalid {frame} sample `{}`: {err}", sample.label),
                    )
                })?;
            }
        }
    }
    let store = ProjectStore::open(&args.project).map_err(store_error)?;
    let snapshot = store.inspect().map_err(store_error)?;
    let candidate_recipe = args
        .plan
        .as_ref()
        .map(|plan| candidate_recipe(&snapshot, plan, args.strength.unwrap_or(1.0)))
        .transpose()?;

    let original_path = store.resolve_original_path().map_err(store_error)?;
    let decoded = store.decode_source(&original_path).map_err(imaging_error)?;
    let current_regions: Vec<_> = args
        .samples
        .iter()
        .map(|sample| (sample.label.as_str(), sample.current))
        .collect();
    let current = project_scope(&store, &decoded, &snapshot.recipe, &current_regions)?;
    let current_analysis = project_analysis(&store, &decoded, &snapshot.recipe)?;

    let (candidate, candidate_analysis) = if let Some(recipe) = candidate_recipe.as_ref() {
        let regions: Vec<_> = args
            .samples
            .iter()
            .map(|sample| {
                (
                    sample.label.as_str(),
                    sample.candidate.unwrap_or(sample.current),
                )
            })
            .collect();
        let scope = project_scope(&store, &decoded, recipe, &regions)?;
        let analysis = project_analysis(&store, &decoded, recipe)?;
        (Some(scope), Some(analysis))
    } else {
        (None, None)
    };
    drop(decoded);

    let ref_decoded = decode_file(&args.reference, None).map_err(imaging_error)?;
    let reference_regions: Vec<_> = args
        .samples
        .iter()
        .map(|sample| (sample.label.as_str(), sample.reference))
        .collect();
    let reference = render_grading_scope_with_samples(
        &ref_decoded,
        &EditRecipe::default(),
        None,
        &reference_regions,
    )
    .map_err(imaging_error)?;
    let (reference_analysis, _) =
        render_photo_analysis(&ref_decoded, &EditRecipe::default(), None, false)
            .map_err(imaging_error)?;

    let analysis_diff = diff_photo_analyses(&current_analysis, &reference_analysis);
    let candidate_analysis_diff = candidate_analysis
        .as_ref()
        .map(|cand| diff_photo_analyses(cand, &reference_analysis));

    Ok(json!({
        "assetId": snapshot.asset_id,
        "baseRevision": snapshot.current_revision,
        "colorSpace": "srgb",
        "current": current,
        "reference": reference,
        "candidate": candidate,
        "currentAnalysis": current_analysis,
        "referenceAnalysis": reference_analysis,
        "candidateAnalysis": candidate_analysis,
        "analysisDiff": analysis_diff,
        "candidateAnalysisDiff": candidate_analysis_diff,
    }))
}

fn project_scope(
    store: &ProjectStore,
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    regions: &[(&str, CropRect)],
) -> Result<GradingScope, CliErr> {
    let assets = store.render_assets(recipe).map_err(store_error)?;
    render_grading_scope_with_samples(decoded, recipe, Some(&assets), regions).map_err(imaging_error)
}

fn project_analysis(
    store: &ProjectStore,
    decoded: &DecodedImage,
    recipe: &EditRecipe,
) -> Result<PhotoAnalysis, CliErr> {
    lumasway_app::analyze_project(store, decoded, recipe, false)
        .map(|(analysis, _)| analysis)
        .map_err(app_error)
}

fn app_error(error: lumasway_app::AppError) -> CliErr {
    match error {
        lumasway_app::AppError::Store(error) => store_error(error),
        other => CliErr::new(ErrorCode::ErrIoOrRender, other.to_string()),
    }
}

fn store_error(error: StoreError) -> CliErr {
    CliErr::new(error.error_code(), error.to_string())
}

fn imaging_error(error: lumasway_imaging::ImagingError) -> CliErr {
    CliErr::new(ErrorCode::ErrIoOrRender, error.to_string())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct ReviewCall {
    pub project: PathBuf,
    pub plan: EditPlan,
    #[serde(default = "full_strength")]
    pub strength: f64,
    #[serde(default)]
    pub points: Vec<lumasway_store::review::Point>,
}

fn full_strength() -> f64 { 1.0 }

pub(crate) fn review_plan(call: ReviewCall) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&call.project).map_err(store_error)?;
    let snapshot = store.inspect().map_err(store_error)?;
    candidate_recipe(&snapshot, &call.plan, call.strength)?;
    let path = store.resolve_original_path().map_err(store_error)?;
    let decoded = store.decode_source(&path).map_err(imaging_error)?;
    let request = lumasway_store::review::Request {
        plan: call.plan, strength: call.strength, points: call.points,
    };
    request.run(&store, &decoded, &snapshot)
        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct StyleCall {
    project: PathBuf,
    review: lumasway_app::style::Request,
}

pub(crate) fn style_review(call: StyleCall) -> Result<Value, CliErr> {
    let store = ProjectStore::open(&call.project).map_err(store_error)?;
    let session = lumasway_app::Session::open(store)
        .map_err(|e| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string()))?;
    let report = call.review.run(&session)
        .map_err(|e| CliErr::new(ErrorCode::ErrInvalidInput, e))?;
    Ok(json!(report))
}
