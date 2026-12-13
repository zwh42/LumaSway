//! Point selections use encoded sRGB samples even when exporting Display P3.
//! Three slots keep the operation catalogue stable for undo, automation and presets.
use super::{
    AudienceLevel, ControlGroup, ControlSpec, ControlValueKind, InputApplicability,
    InterpolationMode, lerp, num_spec,
};
use serde::{Deserialize, Deserializer, Serialize, de::Error};

pub const POINT_COLOR_COUNT: usize = 3;
pub type PointColors = [PointColor; POINT_COLOR_COUNT];

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase", deny_unknown_fields)]
pub struct PointColor {
    pub red: f64,
    pub green: f64,
    pub blue: f64,
    pub hue_range: f64,
    pub chroma_range: f64,
    pub lightness_range: f64,
    pub hue: f64,
    pub chroma: f64,
    pub lightness: f64,
    pub enabled: f64,
}

impl Default for PointColor {
    fn default() -> Self {
        Self {
            red: 255.0,
            green: 0.0,
            blue: 0.0,
            hue_range: 30.0,
            chroma_range: 0.08,
            lightness_range: 0.2,
            hue: 0.0,
            chroma: 0.0,
            lightness: 0.0,
            enabled: 1.0,
        }
    }
}

impl PointColor {
    pub fn is_neutral(self) -> bool {
        self.enabled == 0.0 || (self.hue == 0.0 && self.chroma == 0.0 && self.lightness == 0.0)
    }

    fn field(&mut self, key: &str) -> Option<&mut f64> {
        Some(match key {
            "red" => &mut self.red,
            "green" => &mut self.green,
            "blue" => &mut self.blue,
            "hueRange" => &mut self.hue_range,
            "chromaRange" => &mut self.chroma_range,
            "lightnessRange" => &mut self.lightness_range,
            "hue" => &mut self.hue,
            "chroma" => &mut self.chroma,
            "lightness" => &mut self.lightness,
            "enabled" => &mut self.enabled,
            _ => return None,
        })
    }

    pub(super) fn blend(self, to: Self, t: f64) -> Self {
        if t == 0.0 || self == to {
            return self;
        }
        if t == 1.0 {
            return to;
        }
        // A new sample must keep its actual target colour at half strength.
        // Interpolating from default red would accidentally recolour another subject.
        let selection = if self.is_neutral() {
            to
        } else if to.is_neutral() {
            self
        } else {
            Self {
                red: lerp(self.red, to.red, t),
                green: lerp(self.green, to.green, t),
                blue: lerp(self.blue, to.blue, t),
                hue_range: lerp(self.hue_range, to.hue_range, t),
                chroma_range: lerp(self.chroma_range, to.chroma_range, t),
                lightness_range: lerp(self.lightness_range, to.lightness_range, t),
                ..self
            }
        };
        Self {
            enabled: if t >= 0.5 { to.enabled } else { self.enabled },
            hue: lerp(self.hue, to.hue, t),
            chroma: lerp(self.chroma, to.chroma, t),
            lightness: lerp(self.lightness, to.lightness, t),
            ..selection
        }
    }
}

pub(super) fn is_default(points: &PointColors) -> bool {
    *points == PointColors::default()
}

fn slot(id: &str) -> Option<(usize, &str)> {
    let (index, key) = id.strip_prefix("point.")?.split_once('.')?;
    let [digit @ b'1'..=b'9'] = index.as_bytes() else {
        return None;
    };
    Some(((digit - b'1') as usize, key))
}

pub(super) fn get(points: &PointColors, id: &str) -> Option<f64> {
    let (index, key) = slot(id)?;
    let mut sample = *points.get(index)?;
    sample.field(key).copied()
}

pub(super) fn set(points: &mut PointColors, id: &str, value: f64) {
    if let Some((index, key)) = slot(id)
        && let Some(field) = points.get_mut(index).and_then(|sample| sample.field(key))
    {
        *field = value;
    }
}

pub(super) fn reset(points: &mut PointColors, id: &str) {
    if let Some(value) = get(&PointColors::default(), id) {
        set(points, id, value);
    }
}

// Keys, bilingual labels, unit, bounds and suggested step for editing and decoding.
const FIELDS: &[(&str, &str, &str, &str, f64, f64, f64)] = &[
    ("red", "Sample Red", "取样红", "sRGB", 0.0, 255.0, 1.0),
    ("green", "Sample Green", "取样绿", "sRGB", 0.0, 255.0, 1.0),
    ("blue", "Sample Blue", "取样蓝", "sRGB", 0.0, 255.0, 1.0),
    (
        "hueRange",
        "Hue Range",
        "色相范围",
        "degrees",
        1.0,
        180.0,
        1.0,
    ),
    (
        "chromaRange",
        "Chroma Range",
        "彩度范围",
        "OKLCH C",
        0.01,
        0.4,
        0.01,
    ),
    (
        "lightnessRange",
        "Lightness Range",
        "明度范围",
        "OKLCH L",
        0.01,
        1.0,
        0.01,
    ),
    (
        "hue",
        "Hue Shift",
        "色相偏移",
        "degrees",
        -180.0,
        180.0,
        1.0,
    ),
    ("chroma", "Chroma", "彩度", "percent", -100.0, 100.0, 1.0),
    (
        "lightness",
        "Lightness",
        "明度",
        "percent",
        -100.0,
        100.0,
        1.0,
    ),
    ("enabled", "Enabled", "启用", "flag", 0.0, 1.0, 1.0),
];

pub(super) fn deserialize<'de, D: Deserializer<'de>>(
    deserializer: D,
) -> Result<PointColors, D::Error> {
    let mut points = PointColors::deserialize(deserializer)?;
    for (index, point) in points.iter_mut().enumerate() {
        for &(key, _, _, _, min, max, _) in FIELDS {
            let v = *point.field(key).expect("defined point field");
            if !(min..=max).contains(&v) || (key == "enabled" && v.fract() != 0.0) {
                return Err(D::Error::custom(format!(
                    "invalid point.{}.{key}",
                    index + 1
                )));
            }
        }
    }
    Ok(points)
}

pub(super) fn add_controls(list: &mut Vec<ControlSpec>) {
    for index in 1..=POINT_COLOR_COUNT {
        for &(key, en, zh, unit, min, max, step) in FIELDS {
            let id = format!("point.{index}.{key}");
            let mut spec = num_spec(
                &id,
                ControlGroup::Color,
                AudienceLevel::Pro,
                &format!("Point {index} {en}"),
                &format!("点颜色 {index} · {zh}"),
                en,
                zh,
                "Select an sRGB sample and adjust similar colours by OKLCH distance.",
                "选择 sRGB 样色，按 OKLCH 距离调整相近颜色。",
                None,
                None,
                unit,
                InputApplicability::All,
                min,
                max,
                step,
                get(&PointColors::default(), &id).expect("defined point field"),
                49,
            );
            if key == "enabled" {
                spec.kind = ControlValueKind::Toggle;
                spec.interpolation = InterpolationMode::Discrete;
            }
            list.push(spec);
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
            asset_id: "sample".into(),
            base_revision: 0,
            request_id: "points".into(),
            summary: None,
            intent_understanding: None,
            operations,
        }
    }

    #[test]
    fn resets_all_fields_to_their_defaults_and_preserves_legacy_recipes() {
        let base: EditRecipe = serde_json::from_str("{}").unwrap();
        assert!(
            serde_json::to_value(&base)
                .unwrap()
                .get("pointColors")
                .is_none()
        );
        let mut edits = vec![];
        let mut resets = vec![];
        for spec in crate::control_catalog()
            .iter()
            .filter(|s| s.id.starts_with("point."))
        {
            let id = &spec.id;
            assert_eq!(base.get(id).unwrap(), spec.default_value);
            let value = if get(&base.point_colors, id) == spec.min {
                spec.max
            } else {
                spec.min
            };
            edits.push(EditOperation::Set {
                id: id.clone(),
                value: json!(value.unwrap()),
                reason: None,
            });
            resets.push(EditOperation::Reset {
                id: id.clone(),
                reason: None,
            });
        }
        let apply = |r: &EditRecipe, p| {
            apply_plan_with_strength(r, &plan(p), InputClassification::Raster, &[], 1.0).unwrap()
        };
        let (changed, diff) = apply(&base, edits);
        assert_eq!(diff.len(), POINT_COLOR_COUNT * FIELDS.len());
        let persisted = serde_json::to_value(&changed).unwrap();
        assert_eq!(
            serde_json::from_value::<EditRecipe>(persisted).unwrap(),
            changed
        );
        assert_eq!(apply(&changed, resets).0, base);
    }

    #[test]
    fn rejects_invalid_points_and_blends_only_the_effect_of_a_new_sample() {
        let base = EditRecipe::default();
        let apply = |edits: &[(&str, f64)]| {
            let ops = edits
                .iter()
                .map(|(id, v)| EditOperation::Set {
                    id: (*id).into(),
                    value: json!(v),
                    reason: None,
                })
                .collect();
            apply_plan_with_strength(&base, &plan(ops), InputClassification::Raster, &[], 0.5)
        };
        for bad in [
            ("point.4.red", 0.),
            ("point.1.hueRange", 0.),
            ("point.2.enabled", 0.5),
            ("point.3.chroma", 101.),
        ] {
            assert!(apply(&[bad]).is_err());
        }
        assert!(
            serde_json::from_value::<EditRecipe>(json!({"pointColors":[{},{"chromaRange":0},{}]}))
                .is_err()
        );
        let result = apply(&[
            ("point.2.blue", 255.),
            ("point.2.red", 0.),
            ("point.2.chroma", -80.),
        ])
        .unwrap()
        .0;
        assert_eq!(
            result.point_colors[1],
            PointColor {
                red: 0.,
                blue: 255.,
                chroma: -40.,
                ..Default::default()
            }
        );
    }
}
