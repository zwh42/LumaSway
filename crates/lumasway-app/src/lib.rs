//! Safe application workflows. Adapters own argument parsing, serialization and ABI lifetimes.
//! Callers can evaluate a candidate against a snapshot without decoding the original.

mod session;
pub mod style;
pub use session::Session;

use lumasway_contract::{EditPlan, EditRecipe, RecipeChange, apply_plan_with_strength};
use lumasway_imaging::{
    BroadcastScopes, DecodedImage, ImagingError, PhotoAnalysis, render_photo_analysis,
};
use lumasway_store::{ProjectInspect, ProjectStore, StoreError};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum AppError {
    #[error(transparent)]
    Store(#[from] StoreError),
    #[error(transparent)]
    Imaging(#[from] ImagingError),
    #[error("platform frame differs from the project's original decoder or dimensions")]
    SourceMismatch,
}

/// Check identity before blending. Commits still recheck the revision under the store lock.
pub fn preview_plan(
    snapshot: &ProjectInspect,
    plan: &EditPlan,
    strength: f64,
) -> Result<(EditRecipe, Vec<RecipeChange>), StoreError> {
    if plan.asset_id != snapshot.asset_id {
        return Err(StoreError::AssetMismatch {
            plan: plan.asset_id.clone(),
            project: snapshot.asset_id.clone(),
        });
    }
    if plan.base_revision != snapshot.current_revision {
        return Err(StoreError::RevisionConflict {
            plan: plan.base_revision,
            current: snapshot.current_revision,
        });
    }
    Ok(apply_plan_with_strength(
        &snapshot.recipe,
        plan,
        snapshot.classification,
        &snapshot.known_assets(),
        strength,
    )?)
}

/// Use the same analysis path for the CLI's full decode and the session's cached preview.
/// The imaging layer normalizes both to the same sampling pyramid.
pub fn analyze_project(
    store: &ProjectStore,
    source: &DecodedImage,
    recipe: &EditRecipe,
    include_scopes: bool,
) -> Result<(PhotoAnalysis, Option<BroadcastScopes>), AppError> {
    let assets = store.render_assets(recipe)?;
    Ok(render_photo_analysis(
        source,
        recipe,
        Some(&assets),
        include_scopes,
    )?)
}

/// Camera matching reads only the project's original and returns a candidate.
/// The caller still validates the base revision at review and commit.
pub fn match_camera(
    store: &ProjectStore,
    source: &DecodedImage,
    info: &ProjectInspect,
    strength: f64,
    protect_skin: bool,
    zh: bool,
) -> Result<lumasway_imaging::learn_look::LearnedLook, String> {
    if !info.classification.is_raw() || source.classification != info.classification {
        return Err(if zh { "机内直出匹配需要完整 RAW 解码。" } else {
            "Camera matching requires a full RAW decode."
        }.into());
    }
    let path = store.resolve_original_path().map_err(|e| e.to_string())?;
    let assets = store.render_assets(&info.recipe).map_err(|e| e.to_string())?;
    let mut result = lumasway_imaging::match_look::match_look(
        source, &info.recipe, Some(&assets), &path, "camera", strength, protect_skin, zh,
    )?;
    result.warnings.insert(0, if zh {
        "参考机内 JPEG 的明暗与颜色，编辑仍使用 RAW。请检查肤色、高光与裁切差异。"
    } else {
        "The embedded JPEG guides tone and color. Edits use the RAW. Check skin, highlights and framing."
    }.into());
    Ok(result)
}
