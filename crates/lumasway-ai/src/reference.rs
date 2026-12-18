//! Reference evidence is built locally. Only anonymous measurements, fitted
//! controls and the scrubbed JPEGs may enter the provider request.
use crate::edit_scope::EditScope;
use lumasway_contract::{EditOperation, EditRecipe, InputClassification};
use lumasway_imaging::{
    DecodedImage, analyze_image, decode_file, encode_scrubbed_preview_jpeg,
    learn_look::PairReference,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::Path;

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "lowercase")]
pub enum Direction {
    Increase,
    Decrease,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct ReferenceDirection {
    pub id: String,
    pub direction: Direction,
    pub reason: String,
    // Only the local engine can link advice to a validated preview operation.
    #[serde(default)]
    pub previewed: bool,
}

/// Base directions on the applied recipe, including when both values are negative.
/// Free-form advice can never introduce a setting or override an executable edit.
pub(crate) fn directions(
    req: &crate::AiPlanRequest,
    plan: &lumasway_contract::EditPlan,
    advice: Vec<ReferenceDirection>,
) -> Vec<ReferenceDirection> {
    use lumasway_contract::{ControlValue, InterpolationMode, find_control};
    if req.reference.is_none() {
        return vec![];
    }
    let scope = EditScope::parse(req);
    let slider = |id: &str| {
        let spec = find_control(id)?;
        if spec.interpolation != InterpolationMode::Linear
            || !req.classification.allows(spec.applicability)
            || !scope.allows(id)
        {
            return None;
        }
        let ControlValue::Number(current) = req.current_recipe.get(id)? else {
            return None;
        };
        Some((spec, current))
    };
    let mut result = Vec::new();
    for op in &plan.operations {
        let id = op.control_id();
        let Some((spec, current)) = slider(id) else {
            continue;
        };
        let target = match op {
            EditOperation::Set { value, .. } => value.as_f64(),
            EditOperation::Reset { .. } => match spec.default_value {
                ControlValue::Number(v) => Some(v),
                _ => None,
            },
        };
        let Some(target) = target else { continue };
        if target == current || result.iter().any(|d: &ReferenceDirection| d.id == id) {
            continue;
        }
        result.push(ReferenceDirection {
            id: id.into(),
            direction: if target > current {
                Direction::Increase
            } else {
                Direction::Decrease
            },
            reason: op.reason().unwrap_or_default().into(),
            previewed: true,
        });
    }
    for hint in advice {
        let Some((spec, current)) = slider(&hint.id) else {
            continue;
        };
        if hint.reason.trim().is_empty()
            || result.iter().any(|row| row.id == hint.id)
            || plan.operations.iter().any(|op| op.control_id() == hint.id)
            || match hint.direction {
                Direction::Increase => spec.max.is_some_and(|max| current >= max),
                Direction::Decrease => spec.min.is_some_and(|min| current <= min),
            }
        {
            continue;
        }
        result.push(ReferenceDirection {
            previewed: false,
            ..hint
        });
    }
    result
}

#[derive(Clone)]
pub struct ReferenceLook {
    pub(crate) after_jpeg: Vec<u8>,
    pub(crate) before_jpeg: Option<Vec<u8>>,
    measurements: Value,
    estimates: Vec<EditOperation>,
}

fn preview(image: &DecodedImage) -> Result<(Vec<u8>, Value), String> {
    let stats = analyze_image(image);
    let (jpeg, _, _) = encode_scrubbed_preview_jpeg(image, &EditRecipe::default(), None, 1024)
        .map_err(|_| "Could not render reference preview")?;
    Ok((
        jpeg,
        json!({
            "input": image.classification,
            "lumaP05P25P50P75P95": [stats.luma_p05, stats.luma_p25, stats.luma_p50, stats.luma_p75, stats.luma_p95],
            "meanSrgb": stats.mean_srgb,
            "shadowClipRatio": stats.shadow_clip_ratio,
            "highlightClipRatio": stats.highlight_clip_ratio,
        }),
    ))
}

impl ReferenceLook {
    pub fn load(
        after: Option<&Path>,
        before: Option<&Path>,
        destination: InputClassification,
        zh: bool,
    ) -> Result<Option<Self>, String> {
        let Some(after) = after else {
            return if before.is_some() {
                Err("Missing finished reference".into())
            } else {
                Ok(None)
            };
        };
        let Some(before) = before else {
            let image = decode_file(after, None).map_err(|_| {
                if zh {
                    "无法读取参考成片，请换用 JPEG 或 PNG。"
                } else {
                    "Could not read the finished reference. Try JPEG or PNG."
                }
            })?;
            let (after_jpeg, stats) = preview(&image)?;
            return Ok(Some(Self {
                before_jpeg: None,
                after_jpeg,
                measurements: json!({"finished": stats}),
                estimates: vec![],
            }));
        };
        let first = PairReference::load(before, zh)?;
        let second = PairReference::load(after, zh)?;
        let (before_jpeg, a) = preview(&first.image)?;
        let (after_jpeg, b) = preview(&second.image)?;
        if before_jpeg == after_jpeg {
            return Err(if zh {
                "两张预览相同，请分别选择修前和修后图。"
            } else {
                "Identical previews. Choose different before and after images."
            }
            .into());
        }
        let mut measurements = json!({"before": a, "after": b});
        let estimates = match first.estimate(second, destination) {
            Ok(fit) => {
                measurements["fitMAE255"] = json!([fit.error_before, fit.error_after]);
                fit.operations
            }
            Err(_) => {
                measurements["fit"] = json!(
                    "No reliable global fit. Check framing and local differences. Explain uncertainty."
                );
                vec![]
            }
        };
        Ok(Some(Self {
            before_jpeg: Some(before_jpeg),
            after_jpeg,
            measurements,
            estimates,
        }))
    }

    pub(crate) fn context(&self, scope: &EditScope) -> (String, String) {
        let roles = if self.before_jpeg.is_some() {
            "Image 2 = BEFORE, image 3 = AFTER of a separate example. Infer the change from 2 to 3, never from 1 to 3. Check alignment and scene identity. If unrelated, return no operations and explain. Separate reusable grading from corrections specific to the example. Local fit estimates start at neutral, with sampled sRGB MAE before/after on a 0..255 scale when available. They are hypotheses, not recovered history. Adapt only supported changes."
        } else {
            "Image 2 = FINISHED style reference. Infer transferable tone, palette, saturation and texture by comparable visual roles. Prioritize useful slider directions over guessing amounts. Do not infer an original or exact slider history. Preserve natural scene differences, skin and subject separation."
        };
        let ops: Vec<_> = self
            .estimates
            .iter()
            .filter(|op| scope.allows(op.control_id()))
            .collect();
        (
            format!(
                "Image 1 = TARGET, current applied render. {roles} Edit image 1 alone. Respect user locks. When a numeric slider direction is clear but its amount is uncertain, put it ONLY in directions, using exactly increase or decrease and explaining the visual cue and when to stop. Never invent a value just to fill operations. It is useful to return directions alone with operations=[]. Use directions=[] if all suggestions have reliable settings. Return atomic operations with absolute target settings relative to the current recipe, never deltas. For each reason link one visible change to its effect on the target. Preserve composition. Do not copy objects, masks, text or metadata."
            ),
            format!(
                "Reference evidence: {}",
                json!({"measurements": self.measurements, "neutralFit": ops})
            ),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_imaging::{ExportFormat, ExportOptions, RenderOptions, export_image, render_cpu};

    #[test]
    fn advice_is_not_an_edit_and_validated_settings_win() {
        let mut req =
            crate::tests::base_req("Keep contrast unchanged", crate::AiInputMode::Preview);
        req.reference = Some(ReferenceLook {
            after_jpeg: vec![1],
            before_jpeg: None,
            measurements: Value::Null,
            estimates: vec![],
        });
        req.current_recipe.light_highlights = -40.0;
        req.current_recipe.color_saturation = 100.0;
        let raw = r#"{"directions":[
            {"id":"light.shadows","direction":"increase","reason":"Open the dark coat","previewed":true},
            {"id":"light.shadows","direction":"decrease","reason":"Duplicate"},
            {"id":"light.highlights","direction":"decrease","reason":"Conflict"},
            {"id":"light.contrast","direction":"increase","reason":"Locked"},
            {"id":"color.saturation","direction":"increase","reason":"At upper bound"},
            {"id":"wb.kelvin","direction":"increase","reason":"Not applicable to JPEG"},
            {"id":"bad","direction":"increase","reason":"Unknown"},
            {"id":"light.blacks","direction":"sideways","reason":"Invalid"}
        ],"operations":[]}"#;
        let (mut plan, hints) = crate::parse_reply(raw, &req).unwrap();
        let rows = directions(&req, &plan, hints.clone());
        assert!(plan.operations.is_empty());
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].id, "light.shadows");
        assert!(!rows[0].previewed);
        plan.operations.push(EditOperation::Set {
            id: "light.highlights".into(),
            value: json!(-20),
            reason: Some("Lift highlights".into()),
        });
        let rows = directions(&req, &plan, hints);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].id, "light.highlights");
        assert_eq!(rows[0].direction, Direction::Increase);
        assert!(rows[0].previewed);
    }

    #[test]
    fn vision_pair_carries_measured_change_without_file_identity() {
        let root = tempfile::tempdir().unwrap();
        let source = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../docs/planning/ios-prototype/rainy-street.jpg");
        let image = decode_file(&source, None).unwrap();
        let before = root.path().join("private-before.png");
        let after = root.path().join("private-after.png");
        for (path, ev) in [(&before, 0.0), (&after, 0.6)] {
            let frame = render_cpu(
                &image,
                &EditRecipe {
                    light_exposure: ev,
                    ..Default::default()
                },
                None,
                RenderOptions {
                    max_edge: Some(320),
                    ..Default::default()
                },
            )
            .unwrap();
            export_image(
                &frame,
                path,
                ExportOptions {
                    format: ExportFormat::Png,
                    jpeg_quality: 95,
                },
            )
            .unwrap();
        }
        let load = |a: &Path, b: Option<&Path>| {
            ReferenceLook::load(Some(a), b, InputClassification::Raster, false)
        };
        let single = load(&after, None).unwrap().unwrap();
        assert!(single.before_jpeg.is_none());
        assert!(single.context(&EditScope::default()).0.contains("FINISHED"));
        assert!(load(&after, Some(&after)).is_err());
        let pair = load(&after, Some(&before)).unwrap().unwrap();
        let (prompt, evidence) = pair.context(&EditScope::default());
        assert!(prompt.contains("Image 2 = BEFORE, image 3 = AFTER"));
        assert!(!evidence.contains("private-"));
        assert!(evidence.contains("fitMAE255"));
        let exposure = |look: &ReferenceLook| {
            look.estimates
                .iter()
                .find_map(|op| match op {
                    EditOperation::Set { id, value, .. } if id == "light.exposure" => {
                        value.as_f64()
                    }
                    _ => None,
                })
                .unwrap()
        };
        assert!((exposure(&pair) - 0.6).abs() < 0.15);
        let reversed = load(&before, Some(&after)).unwrap().unwrap();
        assert!(exposure(&reversed) < 0.0);
        assert_eq!(pair.before_jpeg.unwrap(), reversed.after_jpeg);
    }
}
