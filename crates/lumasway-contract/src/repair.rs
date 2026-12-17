//! Source-relative spot corrections. Positions follow the selected patch when
//! fading an edit in or out, so the sampler never sweeps across the photograph.
use super::{AudienceLevel, ControlGroup, ControlSpec, InputApplicability, lerp, num_spec};
use serde::{Deserialize, Serialize};

pub type Spots = [Spot; 3];

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Spot {
    pub x: f64,
    pub y: f64,
    pub source_x: f64,
    pub source_y: f64,
    pub radius: f64,
    pub opacity: f64,
}
impl Default for Spot {
    fn default() -> Self {
        Self {
            x: 0.5,
            y: 0.5,
            source_x: 0.5,
            source_y: 0.5,
            radius: 0.015,
            opacity: 0.,
        }
    }
}

pub(super) fn neutral(s: &Spots) -> bool {
    *s == Spots::default()
}
pub(super) fn deserialize<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Spots, D::Error> {
    let spots = Spots::deserialize(d)?;
    for s in spots {
        if ![s.x, s.y, s.source_x, s.source_y, s.opacity]
            .iter()
            .all(|v| (0.0..=1.).contains(v))
            || !(0.001..=0.1).contains(&s.radius)
        {
            return Err(serde::de::Error::custom("Invalid repair patch"));
        }
    }
    Ok(spots)
}
fn field<'a>(spots: &'a mut Spots, id: &str) -> Option<&'a mut f64> {
    let (index, key) = id.strip_prefix("repair.")?.split_once('.')?;
    let spot = match index {
        "1" => &mut spots[0],
        "2" => &mut spots[1],
        "3" => &mut spots[2],
        _ => return None,
    };
    Some(match key {
        "x" => &mut spot.x,
        "y" => &mut spot.y,
        "sourceX" => &mut spot.source_x,
        "sourceY" => &mut spot.source_y,
        "radius" => &mut spot.radius,
        "opacity" => &mut spot.opacity,
        _ => return None,
    })
}
pub(super) fn get(mut spots: Spots, id: &str) -> Option<f64> {
    field(&mut spots, id).copied()
}
pub(super) fn set(spots: &mut Spots, id: &str, value: Option<f64>) {
    if let Some(v) = field(spots, id) {
        *v = value.unwrap_or_else(|| get(Spots::default(), id).unwrap());
    }
}
pub(super) fn blend(a: Spots, b: Spots, t: f64) -> Spots {
    if t <= 0. {
        return a;
    }
    if t >= 1. {
        return b;
    }
    std::array::from_fn(|i| {
        let (x, y) = (a[i], b[i]);
        let opacity = lerp(x.opacity, y.opacity, t);
        if x.opacity == 0. {
            return Spot { opacity, ..y };
        }
        if y.opacity == 0. {
            return Spot { opacity, ..x };
        }
        Spot {
            x: lerp(x.x, y.x, t),
            y: lerp(x.y, y.y, t),
            source_x: lerp(x.source_x, y.source_x, t),
            source_y: lerp(x.source_y, y.source_y, t),
            radius: lerp(x.radius, y.radius, t),
            opacity,
        }
    })
}
pub(super) fn add_controls(list: &mut Vec<ControlSpec>) {
    for index in 1..=3 {
        for (name, en, zh) in [
            ("x", "Spot X", "目标 X"),
            ("y", "Spot Y", "目标 Y"),
            ("sourceX", "Sample X", "取样 X"),
            ("sourceY", "Sample Y", "取样 Y"),
            ("radius", "Radius", "半径"),
            ("opacity", "Opacity", "不透明度"),
        ] {
            let id = format!("repair.{index}.{name}");
            let label = format!("Repair {index} · {en}");
            let cn = format!("修复 {index} · {zh}");
            let (min, max) = if name == "radius" {
                (0.001, 0.1)
            } else {
                (0., 1.)
            };
            list.push(num_spec(&id,ControlGroup::Detail,AudienceLevel::Pro,&label,&cn,&label,&cn,
                "Use oriented source coordinates. Radius is a fraction of the short edge. Raise opacity to enable.",
                "坐标基于正向原片，半径按短边比例计算。调高不透明度以启用修复。",
                None,None,"ratio",InputApplicability::All,min,max,0.001,get(Spots::default(),&id).unwrap(),45));
        }
    }
}
