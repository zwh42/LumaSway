//! Read-only proposal review. Inputs always describe the committed frame,
//! never an unrelated cached thumbnail or an earlier slider position.
use crate::{ProjectInspect, ProjectStore};
use lumasway_color::{TargetColorSpace, ciede2000_lab};
use lumasway_contract::{CropRect, EditPlan, EditRecipe, apply_plan_with_strength};
use lumasway_imaging::{
    DecodedImage, GradingScope, ImageStats, PhotoAnalysis, RenderAssets, RenderOptions,
    RenderedImage, analyze_srgb_render,
    photo_analysis::{analysis_input, analyze_rendered_photo},
    render_cpu, scope_for_render,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

fn frame(
    input: &DecodedImage,
    recipe: &EditRecipe,
    assets: &RenderAssets,
) -> Result<RenderedImage, String> {
    render_cpu(
        input,
        recipe,
        Some(assets),
        RenderOptions {
            target_color_space: TargetColorSpace::Srgb,
            max_edge: Some(512),
        },
    )
    .map_err(|e| e.to_string())
}

pub fn evidence(
    decoded: &DecodedImage,
    recipe: &EditRecipe,
    assets: &RenderAssets,
) -> Result<(ImageStats, Option<GradingScope>, Option<PhotoAnalysis>), String> {
    let input = analysis_input(decoded);
    let output = frame(&input, recipe, assets)?;
    let mut analysis = analyze_rendered_photo(&output, input.classification, &input.decoder).ok();
    if let Some(layout) = analysis
        .as_mut()
        .and_then(|a| a.composition.color_layout.as_mut())
    {
        layout.advise(recipe);
    }
    Ok((
        analyze_srgb_render(&output, input.classification),
        scope_for_render(&input, &output, &[]).ok(),
        analysis,
    ))
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Goal {
    Highlights,
    Neutral,
    Skin,
    Color,
    Brighten,
    Shadows,
}
#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Point {
    pub x: f64,
    pub y: f64,
    pub goal: Goal,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Request {
    pub plan: EditPlan,
    #[serde(default = "full")]
    pub strength: f64,
    #[serde(default)]
    pub points: Vec<Point>,
}
fn full() -> f64 {
    1.
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Measurements {
    median: f32,
    near_white: f32,
    near_black: f32,
    saturated: f32,
    lab: Vec<[f64; 3]>,
}
fn measure(
    store: &ProjectStore,
    input: &DecodedImage,
    recipe: &EditRecipe,
    points: &[Point],
) -> Result<Measurements, String> {
    let assets = store.render_assets(recipe).map_err(|e| e.to_string())?;
    let image = frame(input, recipe, &assets)?;
    let regions: Vec<_> = points
        .iter()
        .map(|p| {
            (
                "",
                CropRect {
                    x: (p.x - 0.015).clamp(0., 0.97),
                    y: (p.y - 0.015).clamp(0., 0.97),
                    width: 0.03,
                    height: 0.03,
                },
            )
        })
        .collect();
    let scope = scope_for_render(input, &image, &regions).map_err(|e| e.to_string())?;
    let saturated = image
        .pixels
        .iter()
        .filter(|&&[r, g, b]| {
            let top = r.max(g).max(b);
            top > 0.35 && r.min(g).min(b) < top * 0.15
        })
        .count() as f32
        / image.pixels.len() as f32;
    Ok(Measurements {
        median: scope.luma_p50,
        near_white: scope.near_white_ratio,
        near_black: scope.near_black_ratio,
        saturated,
        lab: scope.samples.iter().map(|s| s.lab_d65).collect(),
    })
}

fn check(goal: Goal, before: [f64; 3], after: [f64; 3]) -> bool {
    let dl = after[0] - before[0];
    match goal {
        Goal::Highlights => after[0] > 96. && dl > 1.,
        Goal::Neutral => after[1].hypot(after[2]) > before[1].hypot(before[2]) + 3.,
        Goal::Skin => ciede2000_lab(before, [before[0], after[1], after[2]]) > 4. || dl.abs() > 12.,
        Goal::Color => ciede2000_lab(before, after) > 6.,
        Goal::Brighten => dl < 2.,
        Goal::Shadows => dl.abs() > 6.,
    }
}
fn geometry_changed(a: &EditRecipe, b: &EditRecipe) -> bool {
    a.geometry_crop != b.geometry_crop
        || a.geometry_rotate90 != b.geometry_rotate90
        || a.geometry_flip_h != b.geometry_flip_h
        || a.geometry_flip_v != b.geometry_flip_v
        || a.geometry_straighten != b.geometry_straighten
        || a.frame != b.frame
        || a.lens != b.lens
}

fn warnings(a: &Measurements, b: &Measurements) -> Vec<&'static str> {
    let mut risks = vec![];
    if b.near_white - a.near_white > 0.01 {
        risks.push("highlights");
    }
    if b.near_black - a.near_black > 0.01 {
        risks.push("shadows");
    }
    if b.saturated - a.saturated > 0.02 {
        risks.push("saturation");
    }
    risks
}

pub fn validate_points(points: &[Point]) -> Result<(), String> {
    if points.len() > 4
        || points
            .iter()
            .any(|p| !(0.0..=1.).contains(&p.x) || !(0.0..=1.).contains(&p.y))
    {
        return Err("Expected up to four normalized review points".into());
    }
    Ok(())
}

impl Request {
    pub fn run(
        &self,
        store: &ProjectStore,
        decoded: &DecodedImage,
        info: &ProjectInspect,
    ) -> Result<Value, String> {
        if self.plan.asset_id != info.asset_id || self.plan.base_revision != info.current_revision {
            return Err("Stale proposal or wrong photo".into());
        }
        validate_points(&self.points)?;
        let base = &info.recipe;
        let known = info.known_assets();
        let simulate = |strength| {
            apply_plan_with_strength(base, &self.plan, info.classification, &known, strength)
                .map_err(|e| e.to_string())
        };
        let (candidate, changes) = simulate(self.strength)?;
        let input = analysis_input(decoded);
        let before = measure(store, &input, base, &self.points)?;
        let geometry = geometry_changed(base, &candidate);
        let after = measure(
            store,
            &input,
            &candidate,
            if geometry { &[] } else { &self.points },
        )?;
        let risks = warnings(&before, &after);
        let checks: Vec<_> = self
            .points
            .iter()
            .enumerate()
            .map(|(i, p)| {
                let a = before.lab[i];
                let b = after.lab.get(i).copied();
                json!({"point":p,"before":a,"after":b,"deltaE":b.map(|v|ciede2000_lab(a,v)),
                  "failed":b.map(|v|check(p.goal,a,v))})
            })
            .collect();
        let mut confirm = Vec::new();
        if (candidate.light_exposure - base.light_exposure).abs() > 2. {
            confirm.push("exposure");
        }
        if (candidate.light_shadows - base.light_shadows).abs() > 55. {
            confirm.push("shadows");
        }
        if (candidate.color_warmth - base.color_warmth).abs() > 45.
            || (candidate.wb_kelvin.unwrap_or(5500.) - base.wb_kelvin.unwrap_or(5500.)).abs()
                > 2000.
        {
            confirm.push("whiteBalance");
        }
        let area = |r: &EditRecipe| r.geometry_crop.width * r.geometry_crop.height;
        if area(&candidate) < 0.55 * area(base) {
            confirm.push("crop");
        }
        if base.local_layers != EditRecipe::default().local_layers
            && candidate.local_layers != base.local_layers
        {
            confirm.push("local");
        }
        if geometry && !checks.is_empty() {
            confirm.push("geometry");
        }
        if checks.iter().any(|v| v["failed"] == true) {
            confirm.push("point");
        }
        // A weaker proposal is only useful when it actually clears a warning.
        // Never trade a protected point for a better full-frame histogram.
        let mut alternative = None;
        if !geometry
            && self.strength > 0.
            && (!risks.is_empty() || confirm.contains(&"point"))
            && !changes.iter().any(|c| {
                c.id.starts_with("local.")
                    || c.id.starts_with("repair.")
                    || c.id.starts_with("look.")
            })
        {
            for factor in [0.75, 0.5, 0.25] {
                let strength = self.strength * factor;
                let (alt, edits) = simulate(strength)?;
                if edits.is_empty() || geometry_changed(base, &alt) {
                    continue;
                }
                let metrics = measure(store, &input, &alt, &self.points)?;
                if warnings(&before, &metrics).is_empty()
                    && self
                        .points
                        .iter()
                        .enumerate()
                        .all(|(i, p)| !check(p.goal, before.lab[i], metrics.lab[i]))
                {
                    alternative = Some(json!({"strength":strength,"metrics":metrics}));
                    break;
                }
            }
        }
        // Only effective numeric targets can enter an optional refinement draft.
        // No arbitrary reasons, resource IDs, paths, EXIF or file metadata.
        let targets: serde_json::Map<_, _> = changes
            .iter()
            .filter_map(|c| {
                let v = serde_json::to_value(&c.after).ok()?;
                v.is_number().then(|| (c.id.clone(), v))
            })
            .collect();
        let latest = store.inspect().map_err(|e| e.to_string())?;
        if latest.current_revision != info.current_revision || latest.asset_id != info.asset_id {
            return Err("Photo changed during review".into());
        }
        Ok(
            json!({"version":1,"assetId":info.asset_id,"baseRevision":info.current_revision,"strength":self.strength,
            "colorSpace":"srgb","maxEdge":512,"before":before,"after":after,"risks":risks,
            "checks":checks,"comparable":!geometry,"confirm":confirm,"alternative":alternative,"targets":targets}),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn protection_is_relative_and_skin_is_only_explicit() {
        let gray = [50., 0., 0.];
        assert!(!check(Goal::Neutral, gray, [55., 0., 0.]));
        assert!(check(Goal::Neutral, gray, [50., -6., 0.]));
        assert!(check(Goal::Highlights, [92., 0., 0.], [99., 0., 0.]));
        assert!(check(Goal::Skin, [38., 18., 16.], [38., 5., 23.]));
        assert!(check(Goal::Color, gray, [67., 0., 0.]));
        assert!(!check(Goal::Brighten, gray, [55., 0., 0.]));
        assert!(check(Goal::Shadows, gray, [42., 0., 0.]));
    }
}
