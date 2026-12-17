//! One manually selected lighting group. Planning never commits. Persist reviewed
//! entries at the caller, so a retry always uses the original revision and payload.
use super::{ProjectInspect, ProjectStore, StoreError, sha256_file};
use lumasway_color::{ciede2000_lab, srgb_to_xyz_d65};
use lumasway_contract::{
    CropRect, EditOperation, EditPlan, EditRecipe, SCHEMA_VERSION, apply_plan_with_strength,
    control_catalog,
};
use lumasway_imaging::{
    DecodedImage, GradingScope, RenderAssets, encode_scrubbed_preview_jpeg,
    photo_analysis::{analysis_input, encode_base64},
    render_grading_scope_with_samples,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    path::{Path, PathBuf},
};

#[derive(Deserialize)]
#[serde(
    tag = "action",
    rename_all = "camelCase",
    rename_all_fields = "camelCase",
    deny_unknown_fields
)]
pub enum Request {
    Plan {
        reference: PathBuf,
        targets: Vec<PathBuf>,
        batch_id: String,
        #[serde(default)]
        locks: Vec<String>,
        match_cell: Option<usize>,
        #[serde(default)]
        previews: bool,
    },
    Apply {
        entries: Vec<Entry>,
    },
    Undo {
        entries: Vec<Entry>,
    },
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Entry {
    project: PathBuf,
    sha256: String,
    plan: EditPlan,
}

fn style(id: &str) -> bool {
    matches!(
        id,
        "color.saturation"
            | "color.vibrance"
            | "effects.fade"
            | "effects.grain"
            | "effects.vignette"
    ) || ["light.", "curve.", "hsl.", "grading.", "film."]
        .iter()
        .any(|prefix| id.starts_with(prefix))
        && id != "light.exposure"
}

fn check_source(store: &ProjectStore, info: &ProjectInspect) -> Result<PathBuf, String> {
    let path = store.resolve_original_path().map_err(|e| e.to_string())?;
    if sha256_file(&path).map_err(|e| e.to_string())? != info.original_sha256 {
        return Err("original hash mismatch".into());
    }
    Ok(path)
}

struct Photo {
    info: ProjectInspect,
    image: DecodedImage,
    assets: RenderAssets,
}

impl Photo {
    fn open(path: &Path) -> Result<Self, String> {
        let store = ProjectStore::open(path).map_err(|e| e.to_string())?;
        let info = store.inspect().map_err(|e| e.to_string())?;
        if info.read_only {
            return Err("read-only project".into());
        }
        let src = check_source(&store, &info)?;
        let decoded = store.decode_source(&src).map_err(|e| e.to_string())?;
        if decoded.classification != info.classification {
            return Err("input classification changed".into());
        }
        let image = analysis_input(&decoded).into_owned();
        let assets = store
            .render_assets(&info.recipe)
            .map_err(|e| e.to_string())?;
        Ok(Self {
            info,
            image,
            assets,
        })
    }

    fn scope(&self, recipe: &EditRecipe, cell: Option<usize>) -> Result<GradingScope, String> {
        let (x, y, side) = cell
            .map(|i| ((i % 4) as f64 / 4., (i / 4) as f64 / 4., 0.25))
            .unwrap_or((0., 0., 1.));
        let patches: Vec<_> = (0..16)
            .map(|i| {
                (
                    "sample",
                    CropRect {
                        x: x + side * (i % 4) as f64 / 4.,
                        y: y + side * (i / 4) as f64 / 4.,
                        width: side / 4.,
                        height: side / 4.,
                    },
                )
            })
            .collect();
        render_grading_scope_with_samples(&self.image, recipe, Some(&self.assets), &patches)
            .map_err(|e| e.to_string())
    }

    fn preview(&self, recipe: &EditRecipe) -> Result<String, String> {
        let (bytes, _, _) =
            encode_scrubbed_preview_jpeg(&self.image, recipe, Some(&self.assets), 384)
                .map_err(|e| e.to_string())?;
        Ok(encode_base64(&bytes))
    }

    fn simulate(&self, plan: &EditPlan) -> Result<EditRecipe, String> {
        if plan.operations.is_empty() {
            return Ok(self.info.recipe.clone());
        }
        apply_plan_with_strength(
            &self.info.recipe,
            plan,
            self.info.classification,
            &self.info.known_assets(),
            1.,
        )
        .map(|(recipe, _)| recipe)
        .map_err(|e| e.to_string())
    }
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    (v[(v.len() - 1) / 2] + v[v.len() / 2]) / 2.
}
fn delta(a: &GradingScope, b: &GradingScope) -> f64 {
    median(
        a.samples
            .iter()
            .zip(&b.samples)
            .map(|(x, y)| ciede2000_lab(x.lab_d65, y.lab_d65))
            .collect(),
    )
}

// Compare linear-light means of sixteen corresponding subregions. Estimate
// a small EV correction only for a user-designated patch with stable ratios.
fn estimate(a: &GradingScope, b: &GradingScope) -> Option<f64> {
    if a.classification != b.classification
        || [a, b]
            .iter()
            .any(|s| s.near_black_ratio > 0.2 || s.near_white_ratio > 0.12)
    {
        return None;
    }
    let mut offsets = vec![];
    for (x, y) in a.samples.iter().zip(&b.samples) {
        let valid = |v: [f32; 3]| v.iter().all(|c| (0.05..0.95).contains(c));
        if x.pixel_count.min(y.pixel_count) < 16 || !valid(x.mean_srgb) || !valid(y.mean_srgb) {
            continue;
        }
        let chroma = (x.lab_d65[1] - y.lab_d65[1]).hypot(x.lab_d65[2] - y.lab_d65[2]);
        if chroma > 8. {
            continue;
        }
        offsets.push((srgb_to_xyz_d65(x.mean_srgb)[1] / srgb_to_xyz_d65(y.mean_srgb)[1]).log2());
    }
    if offsets.len() < 12 {
        return None;
    }
    let ev = median(offsets.clone());
    if ev.abs() > 1. || offsets.iter().filter(|v| (**v - ev).abs() <= 0.2).count() < 12 {
        return None;
    }
    Some((ev * 20.).round() / 20.)
}

struct Group<'a> {
    reference: &'a ProjectInspect,
    scope: GradingScope,
    cell: Option<usize>,
    batch: &'a str,
    ids: Vec<String>,
    previews: bool,
}

impl Group<'_> {
    fn propose(&self, path: &Path) -> Result<Value, String> {
        let target = Photo::open(path)?;
        let info = &target.info;
        let recipe = &info.recipe;
        let operations = self
            .ids
            .iter()
            .filter_map(|id| {
                let value = self.reference.recipe.get(id)?;
                if recipe.get(id) == Some(value.clone()) {
                    return None;
                }
                Some(EditOperation::Set {
                    id: id.clone(),
                    value: json!(value),
                    reason: Some("Shared style · 共享风格".into()),
                })
            })
            .collect();
        let mut plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: info.asset_id.clone(),
            base_revision: info.current_revision,
            request_id: format!("series-{}-{}", self.batch, info.asset_id),
            summary: Some(format!(
                "Series {} · {} r{}",
                self.batch, self.reference.asset_id, self.reference.current_revision
            )),
            intent_understanding: None,
            operations,
        };
        let before = target.scope(recipe, self.cell)?;
        let mut candidate = target.simulate(&plan)?;
        let mut after = if candidate == *recipe {
            before.clone()
        } else {
            target.scope(&candidate, self.cell)?
        };
        let style_delta = delta(&self.scope, &after);
        let mut exposure = "locked";
        if self.cell.is_some() {
            exposure = "insufficient-evidence";
            if let Some(ev) = estimate(&self.scope, &after) {
                let value = (recipe.light_exposure + ev).clamp(-5., 5.);
                if value == recipe.light_exposure {
                    exposure = "unchanged"
                } else {
                    plan.operations.push(EditOperation::Set {
                        id: "light.exposure".into(),
                        value: json!(value),
                        reason: Some("Matched patch · 对应样区".into()),
                    });
                    let trial = target.simulate(&plan)?;
                    let measured = target.scope(&trial, self.cell)?;
                    if delta(&self.scope, &measured) < style_delta
                        && measured.near_white_ratio <= after.near_white_ratio + 0.005
                        && measured.near_black_ratio <= after.near_black_ratio + 0.005
                    {
                        candidate = trial;
                        after = measured;
                        exposure = "adapted";
                    } else {
                        plan.operations.pop();
                        exposure = "no-improvement";
                    }
                }
            }
        }
        let d = delta(&self.scope, &after);
        let mut row = json!({"project":path,"classification":info.classification,"assetId":info.asset_id,
            "baseRevision":info.current_revision,"exposure":exposure,"deltaBefore":delta(&self.scope,&before),
            "deltaStyle":style_delta,"deltaAfter":d,
            "status":if plan.operations.is_empty() {"unchanged"} else {"ready"}});
        if !plan.operations.is_empty() {
            row["entry"] = json!(Entry {
                project: path.into(),
                sha256: info.original_sha256.clone(),
                plan
            });
        }
        if self.previews {
            row["beforeJpeg"] = json!(target.preview(recipe)?);
            row["afterJpeg"] = json!(target.preview(&candidate)?);
        }
        Ok(row)
    }
}

fn update(entry: &Entry, undo: bool) -> Result<Value, String> {
    let plan = &entry.plan;
    if !plan.request_id.starts_with("series-")
        || plan.operations.is_empty()
        || plan
            .operations
            .iter()
            .any(|op| !style(op.control_id()) && op.control_id() != "light.exposure")
    {
        return Err("invalid series entry".into());
    }
    let store = ProjectStore::open(&entry.project).map_err(|e| e.to_string())?;
    let info = store.inspect().map_err(|e| e.to_string())?;
    if info.original_sha256 != entry.sha256 {
        return Err("project source changed".into());
    }
    let result = if undo {
        store
            .undo_checked(Some(plan))
            .map(|s| ("undone", s.current_revision))
    } else {
        check_source(&store, &info)?;
        store.apply_plan(plan, 1., false).map(|r| {
            (
                if r.idempotent_replay {
                    "replayed"
                } else {
                    "applied"
                },
                r.committed_revision,
            )
        })
    };
    let (status, revision) = match result {
        Ok(v) => v,
        Err(
            StoreError::RevisionConflict { .. }
            | StoreError::IdempotencyConflict(_)
            | StoreError::AssetMismatch { .. },
        ) => ("conflict", info.current_revision),
        Err(e) => return Err(e.to_string()),
    };
    Ok(
        json!({"project":entry.project,"requestId":plan.request_id,"revision":revision,"status":status}),
    )
}

fn failure(path: &Path, error: String) -> Value {
    json!({"project":path,"status":"error","error":error})
}

impl Request {
    pub fn run(self, confirm: bool) -> Result<Value, String> {
        let undo = matches!(self, Self::Undo { .. });
        match self {
            Self::Plan {
                reference,
                targets,
                batch_id,
                locks,
                match_cell,
                previews,
            } => {
                if batch_id.trim().is_empty()
                    || batch_id.len() > 128
                    || batch_id.chars().any(char::is_control)
                    || targets.is_empty()
                    || match_cell.is_some_and(|i| i >= 16)
                {
                    return Err(
                        "supply a batch ID, target projects and optionally a cell in 0..15".into(),
                    );
                }
                let catalog = control_catalog();
                if locks
                    .iter()
                    .any(|id| !catalog.iter().any(|spec| spec.id == *id))
                {
                    return Err("unknown locked control".into());
                }
                let cell = match_cell.filter(|_| !locks.iter().any(|s| s == "light.exposure"));
                let mut paths =
                    HashSet::from([reference.canonicalize().map_err(|e| e.to_string())?]);
                let photo = Photo::open(&reference)?;
                let neutral = EditRecipe::default();
                let group = Group {
                    reference: &photo.info,
                    scope: photo.scope(&photo.info.recipe, cell)?,
                    cell,
                    batch: &batch_id,
                    previews,
                    ids: catalog
                        .into_iter()
                        .map(|c| c.id)
                        .filter(|id| {
                            style(id)
                                && !locks.contains(id)
                                && photo.info.recipe.get(id) != neutral.get(id)
                        })
                        .collect(),
                };
                let mut rows: Vec<_> = targets
                    .iter()
                    .map(|p| {
                        let canonical = match p.canonicalize() {
                            Ok(v) => v,
                            Err(e) => return failure(p, e.to_string()),
                        };
                        if !paths.insert(canonical.clone()) {
                            return failure(p, "duplicate or reference project".into());
                        }
                        group.propose(&canonical).unwrap_or_else(|e| failure(p, e))
                    })
                    .collect();
                let priority = |row: &Value| row["deltaAfter"].as_f64().unwrap_or(f64::INFINITY);
                rows.sort_by(|a, b| priority(b).total_cmp(&priority(a)));
                Ok(
                    json!({"version":1,"batchId":batch_id,"reference":reference,"referenceAssetId":photo.info.asset_id,
                    "referenceRevision":photo.info.current_revision,"matchCell":cell,"locks":locks,"rows":rows}),
                )
            }
            Self::Apply { entries } | Self::Undo { entries } => {
                if !confirm || entries.is_empty() {
                    return Err("confirm the reviewed series entries before writing".into());
                }
                let mut seen = HashSet::new();
                let rows: Vec<_> = entries
                    .iter()
                    .map(|e| {
                        if !seen.insert(
                            e.project
                                .canonicalize()
                                .unwrap_or_else(|_| e.project.clone()),
                        ) {
                            return failure(&e.project, "duplicate project".into());
                        }
                        update(e, undo).unwrap_or_else(|err| failure(&e.project, err))
                    })
                    .collect();
                Ok(json!({"version":1,"rows":rows}))
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_contract::InputClassification;

    fn request(v: Value) -> Request {
        serde_json::from_value(v).unwrap()
    }

    #[test]
    fn corresponding_patches_improve_and_protect_silhouettes_and_locks() {
        let dir = tempfile::tempdir().unwrap();
        let create = |name: &str, brightness: u8| {
            let file = dir.path().join(format!("{name}.png"));
            image::RgbImage::from_pixel(128, 128, image::Rgb([brightness; 3]))
                .save(&file)
                .unwrap();
            let root = dir.path().join(format!("{name}.photoproj"));
            ProjectStore::create(
                &root,
                &file,
                false,
                InputClassification::Raster,
                "lumasway-raster",
                128,
                128,
            )
            .unwrap();
            root
        };
        let reference = create("ref", 135);
        let darker = create("under", 110);
        let silhouette = create("night", 1);
        let mut input = json!({"action":"plan","reference":reference,"targets":[darker,silhouette],
            "batchId":"ev","matchCell":5});
        let report = request(input.clone()).run(false).unwrap();
        let rows = report["rows"].as_array().unwrap();
        assert_eq!(rows[0]["exposure"], "insufficient-evidence");
        assert_eq!(rows[0]["status"], "unchanged");
        assert_eq!(rows[1]["exposure"], "adapted");
        assert!(rows[1]["deltaAfter"].as_f64().unwrap() < 0.5);
        eprintln!("Exposure adaptation: {}", rows[1]);
        input["locks"] = json!(["light.exposure"]);
        let locked = request(input).run(false).unwrap();
        assert!(
            locked["rows"]
                .as_array()
                .unwrap()
                .iter()
                .all(|r| r["entry"].is_null())
        );
        let entry = &rows[1]["entry"];
        let apply = request(json!({"action":"apply","entries":[entry]}));
        std::fs::write(dir.path().join("under.png"), b"changed").unwrap();
        assert_eq!(apply.run(true).unwrap()["rows"][0]["status"], "error");
        let store = ProjectStore::open(&darker).unwrap();
        assert_eq!(store.inspect().unwrap().current_revision, 0);
    }

    #[test]
    fn a_different_request_at_the_same_revision_is_never_undone() {
        let dir = tempfile::tempdir().unwrap();
        let src = dir.path().join("source");
        std::fs::write(&src, b"test").unwrap();
        let store = ProjectStore::create(
            &dir.path().join("test.photoproj"),
            &src,
            true,
            InputClassification::Raster,
            "test",
            1,
            1,
        )
        .unwrap();
        let mut p = EditPlan {
            schema_version: 1,
            asset_id: store.inspect().unwrap().asset_id,
            base_revision: 0,
            request_id: "manual".into(),
            summary: None,
            intent_understanding: None,
            operations: vec![EditOperation::Set {
                id: "light.contrast".into(),
                value: json!(5),
                reason: None,
            }],
        };
        store.apply_plan(&p, 1., false).unwrap();
        p.request_id = "series-another".into();
        assert!(store.undo_checked(Some(&p)).is_err());
        assert!(matches!(
            store.apply_plan(&p, 1., false),
            Err(StoreError::RevisionConflict { .. })
        ));
        assert_eq!(store.inspect().unwrap().current_revision, 1);
    }
}
