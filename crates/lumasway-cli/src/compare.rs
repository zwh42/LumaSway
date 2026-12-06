use crate::CliErr;
use lumasway_contract::{CropRect, EditPlan, EditRecipe, ErrorCode, apply_plan_with_strength};
use lumasway_imaging::{
    DecodedImage, GradingScope, PhotoAnalysis, decode_file, diff_photo_analyses,
    render_grading_scope_with_samples, render_photo_analysis,
};
use lumasway_store::{ProjectStore, StoreError};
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
        if plan.asset_id != snapshot.asset_id {
            return Err(store_error(StoreError::AssetMismatch {
                plan: plan.asset_id.clone(),
                project: snapshot.asset_id.clone(),
            }));
        }
        if plan.base_revision != snapshot.current_revision {
            return Err(store_error(StoreError::RevisionConflict {
                plan: plan.base_revision,
                current: snapshot.current_revision,
            }));
        }
        let hashes: Vec<_> = snapshot.luts.iter().map(|lut| lut.sha256.clone()).collect();
        apply_plan_with_strength(
            &snapshot.recipe,
            plan,
            snapshot.classification,
            &hashes,
            args.strength.unwrap_or(1.0),
        )
        .map(|(recipe, _)| recipe)
        .map_err(|err| CliErr::new(err.error_code(), err.to_string()))?
    } else {
        snapshot.recipe.clone()
    };

    let original_path = store.resolve_original_path().map_err(store_error)?;
    let decoded = decode_file(&original_path, None).map_err(imaging_error)?;
    let lut = effective_recipe
        .look_lut
        .as_ref()
        .map(|lut_ref| store.load_lut(&lut_ref.sha256))
        .transpose()
        .map_err(store_error)?;
    let (analysis, scopes) =
        render_photo_analysis(&decoded, &effective_recipe, lut.as_ref(), args.include_scopes)
            .map_err(imaging_error)?;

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
        .map(|plan| {
            if plan.asset_id != snapshot.asset_id {
                return Err(store_error(StoreError::AssetMismatch {
                    plan: plan.asset_id.clone(),
                    project: snapshot.asset_id.clone(),
                }));
            }
            if plan.base_revision != snapshot.current_revision {
                return Err(store_error(StoreError::RevisionConflict {
                    plan: plan.base_revision,
                    current: snapshot.current_revision,
                }));
            }
            let hashes: Vec<_> = snapshot.luts.iter().map(|lut| lut.sha256.clone()).collect();
            apply_plan_with_strength(
                &snapshot.recipe,
                plan,
                snapshot.classification,
                &hashes,
                args.strength.unwrap_or(1.0),
            )
            .map(|(recipe, _)| recipe)
            .map_err(|err| CliErr::new(err.error_code(), err.to_string()))
        })
        .transpose()?;

    let original_path = if snapshot.portable {
        store.root().join(&snapshot.original_path)
    } else {
        PathBuf::from(&snapshot.original_path)
    };
    let decoded = decode_file(&original_path, None).map_err(imaging_error)?;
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
    let lut = recipe
        .look_lut
        .as_ref()
        .map(|lut_ref| store.load_lut(&lut_ref.sha256))
        .transpose()
        .map_err(store_error)?;
    render_grading_scope_with_samples(decoded, recipe, lut.as_ref(), regions).map_err(imaging_error)
}

fn project_analysis(
    store: &ProjectStore,
    decoded: &DecodedImage,
    recipe: &EditRecipe,
) -> Result<PhotoAnalysis, CliErr> {
    let lut = recipe
        .look_lut
        .as_ref()
        .map(|lut_ref| store.load_lut(&lut_ref.sha256))
        .transpose()
        .map_err(store_error)?;
    render_photo_analysis(decoded, recipe, lut.as_ref(), false)
        .map(|(analysis, _)| analysis)
        .map_err(imaging_error)
}

fn store_error(error: StoreError) -> CliErr {
    CliErr::new(error.error_code(), error.to_string())
}

fn imaging_error(error: lumasway_imaging::ImagingError) -> CliErr {
    CliErr::new(ErrorCode::ErrIoOrRender, error.to_string())
}
