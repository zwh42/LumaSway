//! Numbered, non-destructive local corrections in oriented source coordinates.
//! The fixed slots give a stable operation ID to each slider across undo and replay.

use crate::{
    AudienceLevel, ControlGroup, ControlSpec, ControlValue, InputApplicability, InterpolationMode,
    lerp, num_spec,
};
use serde::{Deserialize, Serialize};

pub const LAYER_COUNT: usize = 3;
pub type LocalLayers = [LocalLayer; LAYER_COUNT];

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct LocalMask {
    pub kind: f64,
    pub x: f64,
    pub y: f64,
    pub radius: f64,
    #[serde(skip_serializing_if = "unit_stretch")]
    pub stretch: f64,
    pub angle: f64,
    pub center: f64,
    pub feather: f64,
    pub invert: f64,
}

fn unit_stretch(v: &f64) -> bool { *v == 1.0 }

impl Default for LocalMask {
    fn default() -> Self {
        Self {
            kind: 1.,
            x: 0.5,
            y: 0.5,
            radius: 0.3,
            stretch: 1.,
            angle: 0.,
            center: 0.5,
            feather: 0.5,
            invert: 0.,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct LocalLayer {
    pub enabled: f64,
    pub exposure: f64,
    pub warmth: f64,
    pub saturation: f64,
    pub opacity: f64,
    pub combine: f64,
    pub a: LocalMask,
    pub b: LocalMask,
}

impl Default for LocalLayer {
    fn default() -> Self {
        Self {
            enabled: 0.,
            exposure: 0.,
            warmth: 0.,
            saturation: 0.,
            opacity: 1.,
            combine: 0.,
            a: LocalMask::default(),
            b: LocalMask::default(),
        }
    }
}

pub(crate) fn is_default(layers: &LocalLayers) -> bool {
    layers == &LocalLayers::default()
}

/// A saved recipe enters through FFI and project files without going through
/// validate_plan. Apply the same limits as the CLI before rendering it.
pub(crate) fn deserialize<'de, D: serde::Deserializer<'de>>(d: D) -> Result<LocalLayers, D::Error> {
    let layers = LocalLayers::deserialize(d)?;
    for spec in crate::control_specs()
        .iter()
        .filter(|s| s.group == ControlGroup::Local)
    {
        let Some(ControlValue::Number(value)) = get(&layers, &spec.id) else {
            return Err(serde::de::Error::custom("unknown local control"));
        };
        if !value.is_finite()
            || value < spec.min.unwrap()
            || value > spec.max.unwrap()
            || (spec.interpolation == InterpolationMode::Discrete && value.fract() != 0.)
        {
            return Err(serde::de::Error::custom(format!("invalid {}", spec.id)));
        }
    }
    Ok(layers)
}

fn path(id: &str) -> Option<(usize, &str)> {
    let (n, field) = id.strip_prefix("local.")?.split_once('.')?;
    let index = match n {
        "1" => 0,
        "2" => 1,
        "3" => 2,
        _ => return None,
    };
    Some((index, field))
}

fn field_mut<'a>(layer: &'a mut LocalLayer, field: &str) -> Option<&'a mut f64> {
    Some(match field {
        "enabled" => &mut layer.enabled,
        "exposure" => &mut layer.exposure,
        "warmth" => &mut layer.warmth,
        "saturation" => &mut layer.saturation,
        "opacity" => &mut layer.opacity,
        "combine" => &mut layer.combine,
        _ => {
            let (which, attr) = field.split_once('.')?;
            let mask = match which {
                "a" => &mut layer.a,
                "b" => &mut layer.b,
                _ => return None,
            };
            match attr {
                "kind" => &mut mask.kind,
                "x" => &mut mask.x,
                "y" => &mut mask.y,
                "stretch" => &mut mask.stretch,
                "radius" => &mut mask.radius,
                "angle" => &mut mask.angle,
                "center" => &mut mask.center,
                "feather" => &mut mask.feather,
                "invert" => &mut mask.invert,
                _ => return None,
            }
        }
    })
}

pub(crate) fn get(layers: &LocalLayers, id: &str) -> Option<ControlValue> {
    let (index, field) = path(id)?;
    let mut layer = layers[index];
    Some(ControlValue::Number(*field_mut(&mut layer, field)?))
}

pub(crate) fn set(layers: &mut LocalLayers, id: &str, value: Option<f64>) {
    if let Some((index, field)) = path(id)
        && let Some(target) = field_mut(&mut layers[index], field)
    {
        *target = value.unwrap_or_else(|| *field_mut(&mut LocalLayer::default(), field).unwrap());
    }
}

pub(crate) fn blend(base: &LocalLayers, target: &LocalLayers, t: f64) -> LocalLayers {
    let mut result = *base;
    for (i, layer) in result.iter_mut().enumerate() {
        if *layer == target[i] {
            continue;
        }
        let mut target_layer = target[i];
        // A fresh mask at reduced strength must not drift towards the image centre.
        if layer.enabled == 0. && target_layer.enabled == 1. {
            layer.a = target_layer.a;
            layer.b = target_layer.b;
            layer.combine = target_layer.combine;
        }
        for spec in crate::control_specs()
            .iter()
            .filter(|s| s.group == ControlGroup::Local)
        {
            let (slot, field) = path(&spec.id).unwrap();
            if slot != i {
                continue;
            }
            let dst = field_mut(layer, field).unwrap();
            let to = *field_mut(&mut target_layer, field).unwrap();
            *dst = match spec.interpolation {
                InterpolationMode::Discrete if t < 0.5 => *dst,
                InterpolationMode::Discrete => to,
                _ => lerp(*dst, to, t),
            };
        }
    }
    result
}

pub(crate) fn add_controls(out: &mut Vec<ControlSpec>) {
    for i in 1..=LAYER_COUNT {
        let mut push = |field: &str,
                        en: &str,
                        zh: &str,
                        unit: &str,
                        min: f64,
                        max: f64,
                        step: f64,
                        hint: &str,
                        tip: &str| {
            let id = format!("local.{i}.{field}");
            let en = format!("Layer {i} · {en}");
            let zh = format!("图层 {i} · {zh}");
            let initial = *field_mut(&mut LocalLayer::default(), field).unwrap();
            let mut spec = num_spec(
                &id,
                ControlGroup::Local,
                AudienceLevel::Pro,
                &en,
                &zh,
                &en,
                &zh,
                hint,
                tip,
                None,
                None,
                unit,
                InputApplicability::All,
                min,
                max,
                step,
                initial,
                47,
            );
            if matches!(unit, "choice" | "toggle") {
                spec.interpolation = InterpolationMode::Discrete;
            }
            out.push(spec);
        };
        push(
            "enabled",
            "Enabled",
            "启用",
            "toggle",
            0.,
            1.,
            1.,
            "Use 1 to apply the layer.",
            "设为 1 启用本层。",
        );
        push(
            "exposure",
            "Exposure",
            "曝光",
            "EV",
            -3.,
            3.,
            0.05,
            "Exposure inside the mask.",
            "蒙版范围内的曝光补偿。",
        );
        push(
            "warmth",
            "Warmth",
            "冷暖",
            "percent",
            -100.,
            100.,
            1.,
            "Relative warmth inside the mask.",
            "局部相对冷暖。",
        );
        push(
            "saturation",
            "Saturation",
            "饱和度",
            "percent",
            -100.,
            100.,
            1.,
            "Local chroma against linear luminance.",
            "相对于线性亮度调整局部色彩。",
        );
        push(
            "opacity",
            "Opacity",
            "不透明度",
            "ratio",
            0.,
            1.,
            0.01,
            "Blend the local correction with the input.",
            "控制局部调整与输入的混合比例。",
        );
        push(
            "combine",
            "Combine",
            "组合",
            "choice",
            0.,
            3.,
            1.,
            "0 A only, 1 add B, 2 subtract B, 3 intersect B.",
            "0 仅 A，1 加上 B，2 减去 B，3 与 B 相交。",
        );
        for key in ["a", "b"] {
            let mut mask = |field: &str,
                            en: &str,
                            zh: &str,
                            unit: &str,
                            min: f64,
                            max: f64,
                            step: f64,
                            hint: &str,
                            tip: &str| {
                let name = key.to_ascii_uppercase();
                push(
                    &format!("{key}.{field}"),
                    &format!("{name} · {en}"),
                    &format!("{name} · {zh}"),
                    unit,
                    min,
                    max,
                    step,
                    hint,
                    tip,
                );
            };
            mask(
                "kind",
                "Mask type",
                "蒙版类型",
                "choice",
                0.,
                4.,
                1.,
                "0 linear, 1 radial, 2 luminance, 3 hue, 4 rectangle.",
                "0 线性，1 径向，2 亮度，3 色相，4 矩形。",
            );
            mask(
                "stretch",
                "Vertical scale",
                "纵向比例",
                "ratio",
                0.1,
                3.,
                0.01,
                "Height relative to width in normalized coordinates, before rotation.",
                "旋转前归一化坐标中的高度与宽度之比。",
            );
            mask(
                "x",
                "Horizontal position",
                "水平位置",
                "ratio",
                0.,
                1.,
                0.01,
                "Oriented source width from the left.",
                "从原图左边缘起算，按图宽归一化。",
            );
            mask(
                "y",
                "Vertical position",
                "垂直位置",
                "ratio",
                0.,
                1.,
                0.01,
                "Oriented source height from the top.",
                "从原图上边缘起算，按图高归一化。",
            );
            mask(
                "radius",
                "Radius",
                "半径",
                "ratio",
                0.01,
                1.,
                0.01,
                "Radius, gradient half-width or range tolerance.",
                "径向半径、渐变半宽或范围容差。",
            );
            mask(
                "angle",
                "Direction",
                "方向",
                "degrees",
                -180.,
                180.,
                1.,
                "Clockwise from right in normalized image coordinates.",
                "归一化坐标中向右为零，顺时针旋转。",
            );
            mask(
                "center",
                "Range center",
                "范围中心",
                "ratio",
                0.,
                1.,
                0.01,
                "Linear Rec.2020 luminance or sRGB hue in turns.",
                "线性 Rec.2020 亮度或 sRGB 色相占一圈的比例。",
            );
            mask(
                "feather",
                "Feather",
                "羽化",
                "ratio",
                0.,
                1.,
                0.01,
                "Soft edge as a fraction of radius.",
                "羽化宽度占半径的比例。",
            );
            mask(
                "invert",
                "Invert",
                "反相",
                "toggle",
                0.,
                1.,
                1.,
                "Use 1 to invert before combining.",
                "设为 1 在组合前反相。",
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        EditOperation, EditPlan, EditRecipe, InputClassification, SCHEMA_VERSION,
        apply_plan_with_strength,
    };
    use serde_json::json;

    fn plan(operations: Vec<EditOperation>) -> EditPlan {
        EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: "asset".into(),
            base_revision: 0,
            request_id: "local-test".into(),
            summary: None,
            intent_understanding: None,
            operations,
        }
    }
    fn set(id: &str, value: f64) -> EditOperation {
        EditOperation::Set {
            id: id.into(),
            value: json!(value),
            reason: None,
        }
    }

    #[test]
    fn local_defaults_legacy_roundtrip_strength_and_reset() {
        let base = EditRecipe::default();
        assert_eq!(serde_json::from_str::<EditRecipe>("{}").unwrap(), base);
        assert!(
            serde_json::to_value(&base)
                .unwrap()
                .get("localLayers")
                .is_none()
        );
        let specs: Vec<_> = crate::control_specs()
            .iter()
            .filter(|s| s.group == ControlGroup::Local)
            .collect();
        assert_eq!(specs.len(), 72);
        for spec in &specs {
            assert_eq!(base.get(&spec.id).unwrap(), spec.default_value);
        }
        let changes = plan(vec![
            set("local.2.enabled", 1.),
            set("local.2.a.x", 0.2),
            set("local.2.exposure", 2.),
            set("local.2.b.kind", 2.),
            set("local.2.combine", 3.),
        ]);
        let (half, diff) =
            apply_plan_with_strength(&base, &changes, InputClassification::Raster, &[], 0.5)
                .unwrap();
        assert_eq!(diff.len(), 5);
        assert_eq!(half.local_layers[1].exposure, 1.);
        assert_eq!(half.local_layers[1].a.x, 0.2);
        let data = serde_json::to_value(&half).unwrap();
        assert_eq!(serde_json::from_value::<EditRecipe>(data).unwrap(), half);
        let reset = plan(
            diff.into_iter()
                .map(|op| EditOperation::Reset {
                    id: op.id,
                    reason: None,
                })
                .collect(),
        );
        assert_eq!(
            apply_plan_with_strength(&half, &reset, InputClassification::Raster, &[], 1.)
                .unwrap()
                .0,
            base
        );
    }

    #[test]
    fn local_rejects_invalid_plans_and_direct_recipes() {
        for (id, value) in [
            ("local.1.a.kind", 1.2),
            ("local.3.b.radius", 0.),
            ("local.4.exposure", 2.),
            ("local.1.enabled", 0.1),
            ("local.2.combine", 4.),
        ] {
            assert!(
                crate::validate_plan(
                    &plan(vec![set(id, value)]),
                    InputClassification::MosaicRaw,
                    &[]
                )
                .is_err()
            );
        }
        assert!(
            serde_json::from_value::<EditRecipe>(json!({"localLayers":[{},{"a":{"x":2.}},{}]}))
                .is_err()
        );
        assert!(
            serde_json::from_value::<EditRecipe>(json!({"localLayers":[{},{"enabled":0.5},{}]}))
                .is_err()
        );
    }
}
