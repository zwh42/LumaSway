//! Optional film controls. Omit the entire group for neutral and pre-film recipes.
use super::{AudienceLevel, ControlGroup, ControlSpec, InputApplicability, lerp, num_spec};
use serde::{Deserialize, Serialize};

#[derive(Default, Clone, Copy, Serialize, Deserialize, Debug, PartialEq)]
#[serde(default, deny_unknown_fields, try_from = "Values")]
pub struct Film {
    pub bloom: f64,
    pub halation: f64,
    pub mono: f64,
    /// Red, orange, yellow, green, aqua, blue, purple, magenta.
    pub bands: [f64; 8],
}
#[derive(Default, Deserialize)]
#[serde(default, deny_unknown_fields)]
struct Values {
    bloom: f64,
    halation: f64,
    mono: f64,
    bands: [f64; 8],
}
impl TryFrom<Values> for Film {
    type Error = &'static str;
    fn try_from(v: Values) -> Result<Self, Self::Error> {
        if ![v.bloom, v.halation, v.mono]
            .iter()
            .all(|x| (0.0..=100.).contains(x))
            || !v.bands.iter().all(|x| (-100.0..=100.).contains(x))
        {
            return Err("Invalid film control");
        }
        Ok(Self {
            bloom: v.bloom,
            halation: v.halation,
            mono: v.mono,
            bands: v.bands,
        })
    }
}
const BANDS: [(&str, &str, &str); 8] = [
    ("red", "Red", "红"),
    ("orange", "Orange", "橙"),
    ("yellow", "Yellow", "黄"),
    ("green", "Green", "绿"),
    ("aqua", "Aqua", "青"),
    ("blue", "Blue", "蓝"),
    ("purple", "Purple", "紫"),
    ("magenta", "Magenta", "品红"),
];

impl Film {
    pub fn is_neutral(&self) -> bool {
        *self == Self::default()
    }
    fn slot(&mut self, id: &str) -> Option<&mut f64> {
        match id.strip_prefix("film.")? {
            "bloom" => Some(&mut self.bloom),
            "halation" => Some(&mut self.halation),
            "mono" => Some(&mut self.mono),
            band => Some(&mut self.bands[BANDS.iter().position(|x| x.0 == band)?]),
        }
    }
    pub(super) fn get(mut self, id: &str) -> Option<f64> {
        self.slot(id).copied()
    }
    pub(super) fn set(&mut self, id: &str, v: f64) {
        if let Some(slot) = self.slot(id) {
            *slot = v
        }
    }
    pub(super) fn blend(self, b: Self, t: f64) -> Self {
        Self {
            bloom: lerp(self.bloom, b.bloom, t),
            halation: lerp(self.halation, b.halation, t),
            mono: lerp(self.mono, b.mono, t),
            bands: std::array::from_fn(|i| lerp(self.bands[i], b.bands[i], t)),
        }
    }
}

pub(super) fn add_controls(list: &mut Vec<ControlSpec>) {
    for (key, en, zh, hint, cn, order) in [
        (
            "bloom",
            "Bloom",
            "高光柔光",
            "Diffuse bright light across nearby details.",
            "让亮部的光线柔和扩散到周围。",
            47,
        ),
        (
            "halation",
            "Halation",
            "暖色光晕",
            "Add a warm fringe around bright edges.",
            "在亮暗交界处加入暖色光晕。",
            47,
        ),
        (
            "mono",
            "Black & white",
            "黑白强度",
            "Mix in monochrome after the LUT.",
            "在 LUT 后混合黑白效果。设为 100% 可完全转为黑白。",
            70,
        ),
    ] {
        list.push(num_spec(
            &format!("film.{key}"),
            ControlGroup::Effects,
            AudienceLevel::Pro,
            en,
            zh,
            en,
            zh,
            hint,
            cn,
            None,
            None,
            "percent",
            InputApplicability::All,
            0.,
            100.,
            1.,
            0.,
            order,
        ));
    }
    for (key, en, zh) in BANDS {
        let label = format!("B&W · {en}");
        let cn = format!("黑白 · {zh}色");
        list.push(num_spec(
            &format!("film.{key}"),
            ControlGroup::Effects,
            AudienceLevel::Pro,
            &label,
            &cn,
            &label,
            &cn,
            "Set black & white strength first. Adjust the brightness of this color in the mix.",
            "先调高黑白强度，再调整该色段的灰阶明暗。",
            None,
            None,
            "percent",
            InputApplicability::All,
            -100.,
            100.,
            1.,
            0.,
            70,
        ));
    }
}
