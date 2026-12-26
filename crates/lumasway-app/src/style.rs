//! Offline comparison of the committed version and independent preset previews.
use crate::{Session, preview_plan};
use lumasway_contract::{EditPlan, EditRecipe, InputClassification, SmartPreset, smart_presets};
use lumasway_imaging::{
    RenderedImage,
    style::{MaskQuality, Measure, mask_quality, measure},
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::PathBuf;

const EDGE: u32 = 512;
#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Request {
    pub presets: Vec<String>,
    #[serde(default)]
    pub references: Vec<PathBuf>,
    #[serde(default)]
    pub series: Vec<PathBuf>,
    pub profile: Option<Profile>,
    pub preference: Option<Preference>,
}
#[derive(Serialize, Deserialize, Debug)]
#[serde(deny_unknown_fields)]
pub struct Preference {
    pub order: Vec<String>,
    pub reason: String,
}
#[derive(Serialize, Deserialize, Debug)]
#[serde(deny_unknown_fields)]
pub struct Profile {
    pub version: u32,
    pub count: usize,
    pub median: Band,
    pub spread: Band,
    pub chroma: Band,
    pub warm: Band,
    pub cool: Band,
}
#[derive(Serialize, Deserialize, Debug)]
#[serde(deny_unknown_fields)]
pub struct Band {
    pub p25: f64,
    pub p50: f64,
    pub p75: f64,
}
impl Band {
    fn from(rows: &[Measure], get: fn(&Measure) -> f64) -> Self {
        let mut v: Vec<_> = rows.iter().map(get).collect();
        v.sort_by(f64::total_cmp);
        let q = |p: f64| {
            let i = (v.len() - 1) as f64 * p;
            v[i.floor() as usize] * (1. - i.fract()) + v[i.ceil() as usize] * i.fract()
        };
        Self {
            p25: q(0.25),
            p50: q(0.5),
            p75: q(0.75),
        }
    }
    fn valid(&self) -> bool {
        0. <= self.p25 && self.p25 <= self.p50 && self.p50 <= self.p75 && self.p75 <= 1.
    }
}
impl Profile {
    fn valid(&self) -> bool {
        self.version == 1
            && (8..=20).contains(&self.count)
            && [
                &self.median,
                &self.spread,
                &self.chroma,
                &self.warm,
                &self.cool,
            ]
            .into_iter()
            .all(Band::valid)
    }
    pub fn outside(&self, m: &Measure) -> Vec<String> {
        let mut result = vec![];
        for (name, v, b) in [
            ("median", m.median, &self.median),
            ("spread", m.spread, &self.spread),
            ("chroma", m.chroma, &self.chroma),
            ("warm", m.warm, &self.warm),
            ("cool", m.cool, &self.cool),
        ] {
            if v < b.p25 {
                result.push(format!("{name}.low"))
            }
            if v > b.p75 {
                result.push(format!("{name}.high"))
            }
        }
        result
    }
    fn calibrate(paths: &[PathBuf]) -> Result<Self, String> {
        if !(8..=20).contains(&paths.len()) {
            return Err("Select 8–20 different reference images".into());
        }
        let mut seen = std::collections::HashSet::new();
        let mut rows = vec![];
        for (i, path) in paths.iter().enumerate() {
            let row = lumasway_imaging::style::reference(path)
                .map_err(|e| format!("Reference {}: {e}", i + 1))?;
            let mut hash = Sha256::new();
            hash.update(row.width.to_le_bytes());
            hash.update(row.height.to_le_bytes());
            for pixel in &row.pixels {
                hash.update(pixel.map(|v| (v * 255.).round() as u8));
            }
            if !seen.insert(hash.finalize()) {
                return Err(format!("Duplicate reference {}", i + 1));
            }
            rows.push(measure(&row, None)?);
        }
        Ok(Self {
            version: 1,
            count: rows.len(),
            median: Band::from(&rows, |x| x.median),
            spread: Band::from(&rows, |x| x.spread),
            chroma: Band::from(&rows, |x| x.chroma),
            warm: Band::from(&rows, |x| x.warm),
            cool: Band::from(&rows, |x| x.cool),
        })
    }
}

#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Fit {
    pub id: String,
    pub cautions: Vec<&'static str>,
}
fn assess(s: &SmartPreset, m: &Measure) -> Fit {
    let mut warnings = vec![];
    match s.tonal_profile.key.as_str() {
        "low" if m.median > 0.46 => warnings.push("brightScene"),
        "high" if m.median < 0.48 => warnings.push("darkScene"),
        "mid" if !(0.22..=0.78).contains(&m.median) => warnings.push("extremeKey"),
        _ => {}
    }
    match s.tonal_profile.contrast.as_str() {
        "hard" if m.spread > 0.83 => warnings.push("wideRange"),
        "soft" if m.spread < 0.25 => warnings.push("narrowRange"),
        _ => {}
    }
    let roles = &s.color_roles;
    if (roles.temperature == "warm-cool" || roles.focal == "lamps") && m.warm.min(m.cool) < 0.005 {
        warnings.push("missingContrast");
    }
    if roles.chroma == "vivid" && m.chroma < 0.015 {
        warnings.push("littleColor")
    }
    if roles.chroma == "vivid" && m.saturated > 0.08 {
        warnings.push("highColor")
    }
    Fit {
        id: s.id.clone(),
        cautions: warnings,
    }
}
#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Candidate {
    pub id: String,
    pub strength: f64,
    pub after: Measure,
    pub risks: Vec<&'static str>,
    pub reasons: Vec<&'static str>,
    pub outside: Option<Vec<String>>,
    pub plan: EditPlan,
}
#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct SeriesItem {
    pub index: usize,
    pub measured: Measure,
    pub outside: Vec<String>,
}
#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub series: Vec<SeriesItem>,
    pub asset_id: String,
    pub base_revision: u64,
    pub classification: InputClassification,
    pub before: Measure,
    pub mask: Option<MaskQuality>,
    pub fits: Vec<Fit>,
    pub candidates: Vec<Candidate>,
    pub profile: Option<Profile>,
    pub outside: Option<Vec<String>>,
    pub preference: Option<Preference>,
}
fn risks(a: &Measure, b: &Measure) -> Vec<&'static str> {
    let mut v = vec![];
    if b.white - a.white > 0.01 {
        v.push("highlights")
    }
    if b.black - a.black > 0.01 {
        v.push("shadows")
    }
    if b.saturated - a.saturated > 0.02 {
        v.push("saturation")
    }
    v
}

fn aligned_mask(
    session: &Session,
    recipe: &EditRecipe,
    frame: &RenderedImage,
) -> Result<Option<Vec<u8>>, String> {
    let d = EditRecipe::default();
    if recipe.look_mask.is_none()
        || recipe.geometry_crop != d.geometry_crop
        || recipe.geometry_rotate90 != d.geometry_rotate90
        || recipe.geometry_flip_h
        || recipe.geometry_flip_v
        || recipe.geometry_straighten != d.geometry_straighten
        || recipe.lens != d.lens
        || recipe.frame != d.frame
    {
        return Ok(None);
    }
    session
        .store()
        .working_mask(recipe, frame.width, frame.height)
        .map(Some)
        .map_err(|e| e.to_string())
}

impl Request {
    pub fn run(self, session: &Session) -> Result<Report, String> {
        let snapshot = session.store().inspect().map_err(|e| e.to_string())?;
        let catalog = smart_presets();
        let valid = |list: &[String]| {
            list.iter()
                .enumerate()
                .all(|(i, id)| !list[..i].contains(id) && catalog.iter().any(|s| s.id == *id))
        };
        if self.presets.len() > 4 || !valid(&self.presets) {
            return Err("Expected 0–4 distinct catalog preset IDs".into());
        }
        if let Some(p) = &self.preference
            && (p.order.len() < 2
                || p.order.len() != self.presets.len()
                || !valid(&p.order)
                || !p.order.iter().all(|id| self.presets.contains(id))
                || p.reason.chars().count() > 500)
        {
            return Err("Rank all 2–4 candidates once and limit notes to 500 characters".into());
        }
        if self.series.len() > 20 {
            return Err("Check up to 20 finished photographs at a time".into());
        }
        let profile = match (self.references.is_empty(), self.profile) {
            (true, Some(p)) if p.valid() => Some(p),
            (true, None) => None,
            (false, None) => Some(Profile::calibrate(&self.references)?),
            _ => return Err("Use either one valid v1 profile or a reference set".into()),
        };
        // Preserve caller order and return only indices, never embedded paths.
        let mut series = Vec::with_capacity(self.series.len());
        for (index, path) in self.series.iter().enumerate() {
            let target = profile
                .as_ref()
                .ok_or("Series checks require a profile or reference set")?;
            let image = lumasway_imaging::style::reference(path)
                .map_err(|e| format!("Series image {}: {e}", index + 1))?;
            let measured = measure(&image, None)?;
            series.push(SeriesItem {
                index,
                outside: target.outside(&measured),
                measured,
            });
        }
        let render = |recipe: &EditRecipe| {
            session
                .render_preview(Some(recipe), EDGE)
                .map_err(|e| e.to_string())
        };
        let frame = render(&snapshot.recipe)?;
        let selection = aligned_mask(session, &snapshot.recipe, &frame)?;
        let mask = selection.as_deref().map(mask_quality).transpose()?;
        let before = measure(&frame, selection.as_deref())?;
        let outside = |m: &Measure| profile.as_ref().map(|p| p.outside(m));
        let mut fits: Vec<_> = catalog.iter().map(|s| assess(s, &before)).collect();
        fits.sort_by_key(|f| f.cautions.len());
        let balanced = (0.32..=0.64).contains(&before.median)
            && (0.30..=0.82).contains(&before.spread)
            && (0.02..=0.14).contains(&before.chroma)
            && before.white < 0.01
            && before.black < 0.01;
        let mut candidates = vec![];
        for id in self.presets {
            let preset = catalog
                .iter()
                .find(|s| s.id == id)
                .ok_or("Unknown preset")?;
            let plan = EditPlan {
                schema_version: lumasway_contract::SCHEMA_VERSION,
                asset_id: snapshot.asset_id.clone(),
                base_revision: snapshot.current_revision,
                request_id: format!("style-{}-{}", id, snapshot.current_revision),
                summary: Some(preset.name.en.clone()),
                intent_understanding: None,
                operations: preset.operations.clone(),
            };
            let mut reasons = assess(preset, &before).cautions;
            if balanced {
                reasons.push("balanced")
            }
            let mut strength = if reasons.is_empty() { 1.0 } else { 0.75 };
            let (after, remaining) = loop {
                let (recipe, _) =
                    preview_plan(&snapshot, &plan, strength).map_err(|e| e.to_string())?;
                let result = measure(&render(&recipe)?, selection.as_deref())?;
                let risk = risks(&before, &result);
                if risk.is_empty() || strength <= 0.25 {
                    break (result, risk);
                }
                for trigger in risk {
                    if !reasons.contains(&trigger) {
                        reasons.push(trigger)
                    }
                }
                strength -= 0.25;
            };
            candidates.push(Candidate {
                id,
                strength,
                outside: outside(&after),
                after,
                risks: remaining,
                reasons,
                plan,
            });
        }
        let latest = session.store().inspect().map_err(|e| e.to_string())?;
        if latest.current_revision != snapshot.current_revision
            || latest.asset_id != snapshot.asset_id
        {
            return Err("Project changed. Repeat the comparison.".into());
        }
        Ok(Report {
            series,
            asset_id: snapshot.asset_id,
            base_revision: snapshot.current_revision,
            classification: snapshot.classification,
            outside: outside(&before),
            before,
            fits,
            candidates,
            mask,
            profile,
            preference: self.preference,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lumasway_imaging::style::Detail;
    fn frame(median: f64) -> Measure {
        Measure {
            median,
            spread: 0.65,
            chroma: 0.05,
            warm: 0.1,
            cool: 0.2,
            white: 0.,
            black: 0.,
            saturated: 0.,
            detail: Detail {
                shadows: None,
                highlights: None,
                inside: None,
                outside: None,
            },
        }
    }

    #[test]
    fn range_is_interpolated_and_advisory() {
        let sample: Vec<_> = (0..=8).map(|v| frame(v as f64 / 8.)).collect();
        let band = Band::from(&sample, |x| x.median);
        assert_eq!([band.p25, band.p50, band.p75], [0.25, 0.5, 0.75]);
        let mut p = Profile {
            version: 1,
            count: 9,
            median: band,
            spread: Band::from(&sample, |x| x.spread),
            chroma: Band::from(&sample, |x| x.chroma),
            warm: Band::from(&sample, |x| x.warm),
            cool: Band::from(&sample, |x| x.cool),
        };
        assert!(p.valid());
        assert!(p.outside(&frame(0.75)).is_empty());
        assert_eq!(p.outside(&frame(0.1)), ["median.low"]);
        p.median.p25 = 0.6;
        assert!(!p.valid());
    }

    #[test]
    fn night_scene_and_render_risks_are_distinct() {
        let s = lumasway_contract::find_preset("atlas-night-ferry").unwrap();
        let mut m = frame(0.32);
        assert!(assess(&s, &m).cautions.is_empty());
        m.warm = 0.;
        assert_eq!(assess(&s, &m).cautions, ["missingContrast"]);
        m.median = 0.7;
        let mut after = frame(0.5);
        after.white = 0.011;
        after.saturated = 0.021;
        assert_eq!(risks(&m, &after), ["highlights", "saturation"]);
        assert!(assess(&s, &m).cautions.contains(&"brightScene"));
    }
}
