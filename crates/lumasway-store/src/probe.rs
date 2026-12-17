//! Read-only canvas measurements. Return normal recipe operations so that a
//! whole drag, including overlapping bands, is reviewed/committed as one edit.
use super::ProjectStore;
use lumasway_color::{kelvin_wb_gains, relative_wb_gains, spaces::target_weights};
use lumasway_contract::{ControlValue, CropRect, EditOperation, EditRecipe};
use lumasway_imaging::{
    DecodedImage, photo_analysis::analysis_input, render_grading_scope_with_samples,
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::path::PathBuf;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub project: PathBuf,
    pub probe: Probe,
}
#[derive(Deserialize)]
#[serde(tag = "mode", rename_all = "camelCase", deny_unknown_fields)]
pub enum Probe {
    Monitor {
        regions: Vec<CropRect>,
    },
    Target {
        region: CropRect,
        axis: Axis,
        delta: f64,
    },
    WhiteBalance {
        x: f64,
        y: f64,
    },
}
#[derive(Deserialize, Copy, Clone)]
#[serde(rename_all = "lowercase")]
pub enum Axis {
    Hue,
    Sat,
    Lum,
}
impl Request {
    pub fn run(self) -> Result<Value, String> {
        let store = ProjectStore::open(&self.project).map_err(|e| e.to_string())?;
        let info = store.inspect().map_err(|e| e.to_string())?;
        let src = store.resolve_original_path().map_err(|e| e.to_string())?;
        if super::sha256_file(&src).map_err(|e| e.to_string())? != info.original_sha256 {
            return Err("Original changed".into());
        }
        let decoded = store.decode_source(&src).map_err(|e| e.to_string())?;
        let mut v = self
            .probe
            .measure(&store, &analysis_input(&decoded), &info.recipe)?;
        v["assetId"] = json!(info.asset_id);
        v["baseRevision"] = json!(info.current_revision);
        Ok(v)
    }
}

fn set(id: &str, value: f64) -> EditOperation {
    EditOperation::Set {
        id: id.into(),
        value: json!(value),
        reason: None,
    }
}

pub fn adjustments(
    recipe: &EditRecipe,
    axis: Axis,
    delta: f64,
    weights: [f32; 8],
) -> Result<Vec<EditOperation>, String> {
    if !(-200.0..=200.0).contains(&delta)
        || weights.iter().any(|x| !(0.0..=1.).contains(x))
        || (weights.iter().sum::<f32>() - 1.).abs() > 1e-4
    {
        return Err("Invalid drag or weights".into());
    }
    let axis = match axis {
        Axis::Hue => "hue",
        Axis::Sat => "sat",
        Axis::Lum => "lum",
    };
    let mut ops = vec![];
    for (key, w) in [
        "red", "orange", "yellow", "green", "aqua", "blue", "purple", "magenta",
    ]
    .into_iter()
    .zip(weights)
    {
        if w == 0.0 {
            continue;
        }
        let id = format!("hsl.{key}.{axis}");
        let Some(ControlValue::Number(v)) = recipe.get(&id) else {
            return Err("Unknown HSL parameter".into());
        };
        let next = (v + (delta * f64::from(w)).round()).clamp(-100., 100.);
        if next != v {
            ops.push(set(&id, next))
        }
    }
    Ok(ops)
}

impl Probe {
    pub fn measure(
        &self,
        store: &ProjectStore,
        image: &DecodedImage,
        recipe: &EditRecipe,
    ) -> Result<Value, String> {
        let mut report = json!({"decoder":image.decoder,"classification":image.classification});
        let measure = |recipe: &EditRecipe, regions: &[CropRect]| {
            if !(1..=4).contains(&regions.len()) {
                return Err("Expected 1–4 regions".to_string());
            }
            let mut patches = vec![];
            for r in regions {
                r.validate().map_err(|e| e.to_string())?;
                patches.push(("probe", *r))
            }
            let assets = store.render_assets(recipe).map_err(|e| e.to_string())?;
            render_grading_scope_with_samples(image, recipe, Some(&assets), &patches)
                .map_err(|e| e.to_string())
        };
        match self {
            Self::Monitor { regions } => {
                let scope = measure(recipe, regions)?;
                report["samples"] = json!(scope.samples);
                report["width"] = json!(scope.width);
                report["height"] = json!(scope.height);
            }
            Self::Target {
                region,
                axis,
                delta,
            } => {
                let n = EditRecipe::default();
                let input = EditRecipe {
                    hsl: n.hsl,
                    point_colors: n.point_colors,
                    grading: n.grading,
                    curve_master: n.curve_master,
                    curve_red: n.curve_red,
                    curve_green: n.curve_green,
                    curve_blue: n.curve_blue,
                    effects_fade: 0.,
                    film: lumasway_contract::film::Film {
                        mono: 0.,
                        ..recipe.film
                    },
                    effects_grain: 0.,
                    effects_vignette: 0.,
                    look_lut: None,
                    look_mask: None,
                    ..recipe.clone()
                };
                let scope = measure(&input, &[*region])?;
                let weights =
                    target_weights(scope.samples[0].mean_srgb).ok_or("No reliable hue")?;
                report["weights"] = json!(weights);
                report["operations"] = json!(adjustments(recipe, *axis, *delta, weights)?);
            }
            Self::WhiteBalance { x, y } => report["operations"] = json!(balance(image, *x, *y)?),
        }
        Ok(report)
    }
}

// Fit the renderer's actual gain functions to an ungraded, oriented linear patch.
fn balance(image: &DecodedImage, x: f64, y: f64) -> Result<Vec<EditOperation>, String> {
    if !(0.0..=1.0).contains(&x) || !(0.0..=1.0).contains(&y) {
        return Err("Invalid source point".into());
    }
    let cx = ((image.width - 1) as f64 * x).round() as u32;
    let cy = ((image.height - 1) as f64 * y).round() as u32;
    let mut rgb = [0f32; 3];
    let mut count = 0;
    for j in cy.saturating_sub(3)..=(cy + 3).min(image.height - 1) {
        for i in cx.saturating_sub(3)..=(cx + 3).min(image.width - 1) {
            let pixel = image.pixels[(j * image.width + i) as usize];
            if pixel.iter().all(|v| (0.003..0.985).contains(v)) {
                for k in 0..3 {
                    rgb[k] += pixel[k]
                }
                count += 1;
            }
        }
    }
    if count == 0 {
        return Err("Choose an unclipped neutral patch".into());
    }
    let raw = image.classification.is_raw();
    let mut best = (f32::INFINITY, 0, 0);
    for k in if raw { 40..=240 } else { -100..=100 } {
        for t in -100..=100 {
            let g = if raw {
                kelvin_wb_gains((k * 50) as f32, t as f32)
            } else {
                relative_wb_gains(k as f32, t as f32)
            };
            let green = rgb[1] * g[1];
            let error = (rgb[0] * g[0] / green - 1.).powi(2) + (rgb[2] * g[2] / green - 1.).powi(2);
            if error < best.0 {
                best = (error, k, t)
            }
        }
    }
    let (err, k, t) = best;
    if err > 0.01 {
        return Err("Patch too colorful to neutralize".into());
    }
    Ok(if raw {
        vec![set("wb.kelvin", (k * 50).into()), set("wb.tint", t.into())]
    } else {
        vec![set("color.warmth", k.into()), set("color.tint", t.into())]
    })
}
