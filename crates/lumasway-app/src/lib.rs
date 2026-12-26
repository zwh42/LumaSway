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
