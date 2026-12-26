//! LumaSway single-source edit contract (L0).
//!
//! Deep module owning:
//! - All Basic + Pro controls with bilingual (English / Simplified Chinese) labels & hints
//! - Source-attributed Photography Grading Knowledge Base (`knowledge/grading-styles.json`)
//! - Backward-compatible `EditRecipe`, `EditPlan` (`Set` / `Reset` with per-action `reason`)
//! - Deterministic `0..1` strength blending across scalars, 4-channel curves, HSL, grading, and LUTs
//! - Canonical payload hashing and stable error/exit codes.

pub mod exif;
pub mod film;
pub mod repair;
pub mod import_preset;
pub mod local;
mod point_color;
pub use point_color::{PointColor, PointColors, POINT_COLOR_COUNT};
pub use exif::ExifFields;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::sync::OnceLock;
use thiserror::Error;

pub const SCHEMA_VERSION: u32 = 1;
pub const RENDER_VERSION: u32 = 3;
pub const MAX_CURVE_POINTS: usize = 32;
pub const MIN_CURVE_POINTS: usize = 2;

const GRADING_KNOWLEDGE_JSON: &str = include_str!("../../../knowledge/grading-styles.json");

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LocalizedText {
    pub en: String,
    pub zh_cn: String,
}

impl LocalizedText {
    pub fn new(en: impl Into<String>, zh_cn: impl Into<String>) -> Self {
        Self {
            en: en.into(),
            zh_cn: zh_cn.into(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AudienceLevel {
    Basic,
    Pro,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ControlGroup {
    Light,
    Color,
    Hsl,
    Grading,
    Curve,
    Effects,
    Detail,
    Look,
    Local,
    Geometry,
    Metadata,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputApplicability {
    All,
    RawOnly,
    RasterOnly,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputClassification {
    MosaicRaw,
    LinearRaw,
    EmbeddedPreview,
    Raster,
    Unverified,
}

impl InputClassification {
    pub fn is_raw(self) -> bool {
        matches!(self, Self::MosaicRaw | Self::LinearRaw)
    }

    pub fn allows(self, applicability: InputApplicability) -> bool {
        match applicability {
            InputApplicability::All => true,
            InputApplicability::RawOnly => self.is_raw(),
            InputApplicability::RasterOnly => !self.is_raw(),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ControlValueKind {
    Number,
    CurvePoints,
    LutRef,
    MaskRef,
    CropRect,
    QuarterTurns,
    Toggle,
    Exif,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InterpolationMode {
    Linear,
    CurveOutput,
    Discrete,
    LutBlend,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ControlSpec {
    pub id: String,
    pub group: ControlGroup,
    pub level: AudienceLevel,
    pub label: LocalizedText,
    pub plain_label: LocalizedText,
    pub hint: LocalizedText,
    pub low_label: Option<LocalizedText>,
    pub high_label: Option<LocalizedText>,
    pub unit: String,
    pub kind: ControlValueKind,
    pub applicability: InputApplicability,
    pub interpolation: InterpolationMode,
    pub min: Option<f64>,
    pub max: Option<f64>,
    pub step: Option<f64>,
    pub default_value: ControlValue,
    pub render_order: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CropRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl Default for CropRect {
    fn default() -> Self {
        Self {
            x: 0.0,
            y: 0.0,
            width: 1.0,
            height: 1.0,
        }
    }
}

impl CropRect {
    pub fn is_identity(&self) -> bool {
        self.x.abs() < 1e-9
            && self.y.abs() < 1e-9
            && (self.width - 1.0).abs() < 1e-9
            && (self.height - 1.0).abs() < 1e-9
    }

    pub fn validate(&self) -> Result<(), ContractError> {
        let vals = [self.x, self.y, self.width, self.height];
        if !vals.iter().all(|v| v.is_finite()) {
            return Err(ContractError::InvalidValue {
                id: "geometry.crop".into(),
                reason: "crop coordinates must be finite".into(),
            });
        }
        if self.x < 0.0
            || self.y < 0.0
            || self.width <= 0.0
            || self.height <= 0.0
            || self.x + self.width > 1.0 + 1e-9
            || self.y + self.height > 1.0 + 1e-9
        {
            return Err(ContractError::InvalidValue {
                id: "geometry.crop".into(),
                reason: "crop rect must lie within [0, 1] with positive width and height".into(),
            });
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LutRef {
    pub sha256: String,
    pub strength: f64,
}

/// One normalized, display-oriented coverage map for the complete grade.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct MaskRef {
    pub sha256: String,
    #[serde(default)]
    pub inverted: bool,
}

/// One HSL color-band adjustment (`hue`, `sat`, `lum` each in `-100..=100`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HslBand {
    #[serde(default)]
    pub hue: f64,
    #[serde(default)]
    pub sat: f64,
    #[serde(default)]
    pub lum: f64,
}

impl HslBand {
    pub fn is_neutral(&self) -> bool {
        self.hue.abs() < 1e-6 && self.sat.abs() < 1e-6 && self.lum.abs() < 1e-6
    }
}

/// 8-band HSL color mixer (Red, Orange, Yellow, Green, Aqua, Blue, Purple, Magenta).
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HslMixer {
    #[serde(default)]
    pub red: HslBand,
    #[serde(default)]
    pub orange: HslBand,
    #[serde(default)]
    pub yellow: HslBand,
    #[serde(default)]
    pub green: HslBand,
    #[serde(default)]
    pub aqua: HslBand,
    #[serde(default)]
    pub blue: HslBand,
    #[serde(default)]
    pub purple: HslBand,
    #[serde(default)]
    pub magenta: HslBand,
}

impl HslMixer {
    pub fn is_neutral(&self) -> bool {
        self.red.is_neutral()
            && self.orange.is_neutral()
            && self.yellow.is_neutral()
            && self.green.is_neutral()
            && self.aqua.is_neutral()
            && self.blue.is_neutral()
            && self.purple.is_neutral()
            && self.magenta.is_neutral()
    }

    pub fn bands_array(&self) -> [HslBand; 8] {
        [
            self.red,
            self.orange,
            self.yellow,
            self.green,
            self.aqua,
            self.blue,
            self.purple,
            self.magenta,
        ]
    }
}

/// Single color wheel for 3-way Color Grading (`hue` in `0..=360`, `sat` in `0..=100`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GradingWheel {
    #[serde(default)]
    pub hue: f64,
    #[serde(default)]
    pub sat: f64,
}

/// 3-way Color Grading / Split Toning (Shadows, Midtones, Highlights + Balance).
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ColorGrading {
    #[serde(default)]
    pub shadows: GradingWheel,
    #[serde(default)]
    pub midtones: GradingWheel,
    #[serde(default)]
    pub highlights: GradingWheel,
    #[serde(default)]
    pub balance: f64,
}

impl ColorGrading {
    pub fn is_neutral(&self) -> bool {
        self.shadows.sat.abs() < 1e-6
            && self.midtones.sat.abs() < 1e-6
            && self.highlights.sat.abs() < 1e-6
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ControlValue {
    Number(f64),
    CurvePoints(Vec<[f64; 2]>),
    LutRef(Option<LutRef>),
    MaskRef(Option<MaskRef>),
    CropRect(CropRect),
    Exif(ExifFields),
}

fn default_identity_curve() -> Vec<[f64; 2]> {
    vec![[0.0, 0.0], [1.0, 1.0]]
}

fn default_schema_version() -> u32 {
    SCHEMA_VERSION
}

fn default_render_version() -> u32 {
    RENDER_VERSION
}

/// Manual optical corrections in the EXIF-oriented frame, before rotation or crop.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct LensCorrections {
    pub vignette: f64,
    pub distortion: f64,
    pub horizontal: f64,
    pub vertical: f64,
}

impl LensCorrections {
    fn is_neutral(&self) -> bool {
        self == &Self::default()
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct PhotoFrame {
    pub style: u8,
    pub inset: f64,
    pub tone: f64,
}

impl PhotoFrame {
    fn is_neutral(&self) -> bool { *self == Self::default() }

    fn validated<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let frame = Self::deserialize(d)?;
        if frame.style > 7 || !(0.0..=30.0).contains(&frame.inset) || !(0.0..=100.0).contains(&frame.tone) {
            return Err(serde::de::Error::custom("invalid photo frame"));
        }
        Ok(frame)
    }
}

/// Complete non-destructive edit recipe persisted inside `.photoproj`.
/// All newly added pro fields use `#[serde(default)]` for v1 backward compatibility.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EditRecipe {
    #[serde(default = "default_schema_version")]
    pub schema_version: u32,
    #[serde(default = "default_render_version")]
    pub render_version: u32,
    #[serde(default)]
    pub light_exposure: f64,
    #[serde(default)]
    pub light_contrast: f64,
    #[serde(default)]
    pub light_highlights: f64,
    #[serde(default)]
    pub light_shadows: f64,
    #[serde(default)]
    pub light_whites: f64,
    #[serde(default)]
    pub light_blacks: f64,
    #[serde(default)]
    pub light_dehaze: f64,
    #[serde(default, skip_serializing_if = "zero_rolloff")]
    pub light_rolloff: f64,
    #[serde(default)]
    pub wb_kelvin: Option<f64>,
    #[serde(default)]
    pub wb_tint: Option<f64>,
    #[serde(default)]
    pub color_warmth: f64,
    #[serde(default)]
    pub color_tint: f64,
    #[serde(default)]
    pub color_vibrance: f64,
    #[serde(default)]
    pub color_saturation: f64,
    #[serde(default)]
    pub hsl: HslMixer,
    #[serde(default, skip_serializing_if = "point_color::is_default", deserialize_with = "point_color::deserialize")]
    pub point_colors: PointColors,
    #[serde(default)]
    pub grading: ColorGrading,
    #[serde(default = "default_identity_curve")]
    pub curve_master: Vec<[f64; 2]>,
    #[serde(default = "default_identity_curve")]
    pub curve_red: Vec<[f64; 2]>,
    #[serde(default = "default_identity_curve")]
    pub curve_green: Vec<[f64; 2]>,
    #[serde(default = "default_identity_curve")]
    pub curve_blue: Vec<[f64; 2]>,
    #[serde(default)]
    pub detail_clarity: f64,
    #[serde(default)]
    pub detail_texture: f64,
    #[serde(default)]
    pub detail_sharpness: f64,
    #[serde(default)]
    pub detail_denoise: f64,
    #[serde(default, skip_serializing_if = "zero_rolloff")]
    pub detail_wavelet_denoise: f64,
    #[serde(default, skip_serializing_if = "zero_rolloff")]
    pub detail_band_texture: f64,
    #[serde(default)]
    pub effects_vignette: f64,
    #[serde(default)]
    pub effects_grain: f64,
    #[serde(default)]
    pub effects_fade: f64,
    #[serde(default, skip_serializing_if = "film::Film::is_neutral")]
    pub film: film::Film,
    #[serde(default, skip_serializing_if = "repair::neutral", deserialize_with = "repair::deserialize")]
    pub repairs: repair::Spots,
    #[serde(default)]
    pub look_lut: Option<LutRef>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub look_mask: Option<MaskRef>,
    #[serde(default, skip_serializing_if = "local::is_default", deserialize_with = "local::deserialize")]
    pub local_layers: local::LocalLayers,
    #[serde(default, skip_serializing_if = "PhotoFrame::is_neutral", deserialize_with = "PhotoFrame::validated")]
    pub frame: PhotoFrame,
    #[serde(default)]
    pub geometry_rotate90: u16,
    #[serde(default, skip_serializing_if = "LensCorrections::is_neutral")]
    pub lens: LensCorrections,
    #[serde(default)]
    pub geometry_straighten: f64,
    #[serde(default)]
    pub geometry_flip_h: bool,
    #[serde(default)]
    pub geometry_flip_v: bool,
    #[serde(default)]
    pub geometry_crop: CropRect,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub metadata_exif: Option<ExifFields>,
}

fn zero_rolloff(value: &f64) -> bool { *value == 0.0 }

impl Default for EditRecipe {
    fn default() -> Self {
        Self {
            schema_version: SCHEMA_VERSION,
            render_version: RENDER_VERSION,
            light_exposure: 0.0,
            light_contrast: 0.0,
            light_highlights: 0.0,
            light_shadows: 0.0,
            light_whites: 0.0,
            light_blacks: 0.0,
            light_dehaze: 0.0,
            light_rolloff: 0.0,
            wb_kelvin: None,
            wb_tint: None,
            color_warmth: 0.0,
            color_tint: 0.0,
            color_vibrance: 0.0,
            color_saturation: 0.0,
            hsl: HslMixer::default(),
            point_colors: PointColors::default(),
            grading: ColorGrading::default(),
            curve_master: default_identity_curve(),
            curve_red: default_identity_curve(),
            curve_green: default_identity_curve(),
            curve_blue: default_identity_curve(),
            detail_clarity: 0.0,
            detail_texture: 0.0,
            detail_sharpness: 0.0,
            detail_denoise: 0.0,
            detail_wavelet_denoise: 0.0,
            detail_band_texture: 0.0,
            effects_vignette: 0.0,
            effects_grain: 0.0,
            effects_fade: 0.0,
            film: film::Film::default(),
            repairs: repair::Spots::default(),
            look_lut: None,
            look_mask: None,
            local_layers: local::LocalLayers::default(),
            frame: PhotoFrame::default(),
            geometry_rotate90: 0,
            lens: LensCorrections::default(),
            geometry_straighten: 0.0,
            geometry_flip_h: false,
            geometry_flip_v: false,
            geometry_crop: CropRect::default(),
            metadata_exif: None,
        }
    }
}

pub fn is_curve_identity_pts(pts: &[[f64; 2]]) -> bool {
    pts.len() == 2
        && pts[0][0].abs() < 1e-9
        && pts[0][1].abs() < 1e-9
        && (pts[1][0] - 1.0).abs() < 1e-9
        && (pts[1][1] - 1.0).abs() < 1e-9
}

impl EditRecipe {
    pub fn is_curve_identity(&self) -> bool {
        is_curve_identity_pts(&self.curve_master)
    }

    pub fn has_rgb_curves(&self) -> bool {
        !is_curve_identity_pts(&self.curve_red)
            || !is_curve_identity_pts(&self.curve_green)
            || !is_curve_identity_pts(&self.curve_blue)
    }

    pub fn get(&self, id: &str) -> Option<ControlValue> {
        match id {
            "light.exposure" => Some(ControlValue::Number(self.light_exposure)),
            "light.contrast" => Some(ControlValue::Number(self.light_contrast)),
            "light.highlights" => Some(ControlValue::Number(self.light_highlights)),
            "light.shadows" => Some(ControlValue::Number(self.light_shadows)),
            "light.whites" => Some(ControlValue::Number(self.light_whites)),
            "light.blacks" => Some(ControlValue::Number(self.light_blacks)),
            "light.dehaze" => Some(ControlValue::Number(self.light_dehaze)),
            "light.rolloff" => Some(ControlValue::Number(self.light_rolloff)),
            "wb.kelvin" => Some(ControlValue::Number(self.wb_kelvin.unwrap_or(5500.0))),
            "wb.tint" => Some(ControlValue::Number(self.wb_tint.unwrap_or(0.0))),
            "color.warmth" => Some(ControlValue::Number(self.color_warmth)),
            "color.tint" => Some(ControlValue::Number(self.color_tint)),
            "color.vibrance" => Some(ControlValue::Number(self.color_vibrance)),
            "color.saturation" => Some(ControlValue::Number(self.color_saturation)),
            "grading.shadows.hue" => Some(ControlValue::Number(self.grading.shadows.hue)),
            "grading.shadows.sat" => Some(ControlValue::Number(self.grading.shadows.sat)),
            "grading.midtones.hue" => Some(ControlValue::Number(self.grading.midtones.hue)),
            "grading.midtones.sat" => Some(ControlValue::Number(self.grading.midtones.sat)),
            "grading.highlights.hue" => Some(ControlValue::Number(self.grading.highlights.hue)),
            "grading.highlights.sat" => Some(ControlValue::Number(self.grading.highlights.sat)),
            "grading.balance" => Some(ControlValue::Number(self.grading.balance)),
            "curve.master" => Some(ControlValue::CurvePoints(self.curve_master.clone())),
            "curve.red" => Some(ControlValue::CurvePoints(self.curve_red.clone())),
            "curve.green" => Some(ControlValue::CurvePoints(self.curve_green.clone())),
            "curve.blue" => Some(ControlValue::CurvePoints(self.curve_blue.clone())),
            "detail.clarity" => Some(ControlValue::Number(self.detail_clarity)),
            "detail.texture" => Some(ControlValue::Number(self.detail_texture)),
            "detail.sharpness" => Some(ControlValue::Number(self.detail_sharpness)),
            "detail.denoise" => Some(ControlValue::Number(self.detail_denoise)),
            "detail.waveletDenoise" => Some(ControlValue::Number(self.detail_wavelet_denoise)),
            "detail.bandTexture" => Some(ControlValue::Number(self.detail_band_texture)),
            "effects.vignette" => Some(ControlValue::Number(self.effects_vignette)),
            "effects.grain" => Some(ControlValue::Number(self.effects_grain)),
            _ if id.starts_with("repair.") => repair::get(self.repairs, id).map(ControlValue::Number),
            _ if id.starts_with("film.") => self.film.get(id).map(ControlValue::Number),
            "effects.fade" => Some(ControlValue::Number(self.effects_fade)),
            "look.mask" => Some(ControlValue::MaskRef(self.look_mask.clone())),
            _ if id.starts_with("local.") => local::get(&self.local_layers, id),
            "look.lut" => Some(ControlValue::LutRef(self.look_lut.clone())),
            "frame.style" => Some(ControlValue::Number(f64::from(self.frame.style))),
            "frame.inset" => Some(ControlValue::Number(self.frame.inset)),
            "frame.tone" => Some(ControlValue::Number(self.frame.tone)),
            "geometry.rotate90" => Some(ControlValue::Number(f64::from(self.geometry_rotate90))),
            "lens.vignette" => Some(ControlValue::Number(self.lens.vignette)),
            "lens.distortion" => Some(ControlValue::Number(self.lens.distortion)),
            "lens.horizontal" => Some(ControlValue::Number(self.lens.horizontal)),
            "lens.vertical" => Some(ControlValue::Number(self.lens.vertical)),
            "geometry.straighten" => Some(ControlValue::Number(self.geometry_straighten)),
            "geometry.flipH" => Some(ControlValue::Number(if self.geometry_flip_h { 1.0 } else { 0.0 })),
            "geometry.flipV" => Some(ControlValue::Number(if self.geometry_flip_v { 1.0 } else { 0.0 })),
            "metadata.exif" => Some(ControlValue::Exif(self.metadata_exif.clone().unwrap_or_default())),
            "geometry.crop" => Some(ControlValue::CropRect(self.geometry_crop)),
            _ if id.starts_with("point.") => point_color::get(&self.point_colors, id).map(ControlValue::Number),
            _ => self.get_hsl(id).map(ControlValue::Number),
        }
    }

    /// Freeze only the chosen color adjustments at their rendered strength.
    /// Never carry over per-photo geometry, EXIF, asset references or prompt text.
    pub fn preset_operations(&self, edits: &[EditOperation]) -> Vec<EditOperation> {
        let mut seen = std::collections::HashSet::new();
        edits.iter().filter_map(|edit| {
            let id = edit.control_id();
            if id.starts_with("geometry.") || id.starts_with("lens.") || id.starts_with("repair.") || !seen.insert(id) {
                return None;
            }
            let value = self.get(id)?;
            if !matches!(value, ControlValue::Number(_) | ControlValue::CurvePoints(_)) {
                return None;
            }
            let id = id.to_owned();
            if (id == "wb.kelvin" && self.wb_kelvin.is_none()) || (id == "wb.tint" && self.wb_tint.is_none()) {
                return Some(EditOperation::Reset { id, reason: None });
            }
            Some(EditOperation::Set { id, value: serde_json::to_value(value).ok()?, reason: None })
        }).collect()
    }

    fn get_hsl(&self, id: &str) -> Option<f64> {
        let rest = id.strip_prefix("hsl.")?;
        let (band_str, attr) = rest.split_once('.')?;
        let band = match band_str {
            "red" => &self.hsl.red,
            "orange" => &self.hsl.orange,
            "yellow" => &self.hsl.yellow,
            "green" => &self.hsl.green,
            "aqua" => &self.hsl.aqua,
            "blue" => &self.hsl.blue,
            "purple" => &self.hsl.purple,
            "magenta" => &self.hsl.magenta,
            _ => return None,
        };
        match attr {
            "hue" => Some(band.hue),
            "sat" => Some(band.sat),
            "lum" => Some(band.lum),
            _ => None,
        }
    }

    fn set_hsl(&mut self, id: &str, val: f64) {
        let Some(rest) = id.strip_prefix("hsl.") else {
            return;
        };
        let Some((band_str, attr)) = rest.split_once('.') else {
            return;
        };
        let band = match band_str {
            "red" => &mut self.hsl.red,
            "orange" => &mut self.hsl.orange,
            "yellow" => &mut self.hsl.yellow,
            "green" => &mut self.hsl.green,
            "aqua" => &mut self.hsl.aqua,
            "blue" => &mut self.hsl.blue,
            "purple" => &mut self.hsl.purple,
            "magenta" => &mut self.hsl.magenta,
            _ => return,
        };
        match attr {
            "hue" => band.hue = val,
            "sat" => band.sat = val,
            "lum" => band.lum = val,
            _ => {}
        }
    }
}

/// Deterministic operation proposed by a user, preset, AI agent, or external CLI/MCP caller.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
pub enum EditOperation {
    Set {
        id: String,
        value: serde_json::Value,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        reason: Option<String>,
    },
    Reset {
        id: String,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        reason: Option<String>,
    },
}

impl EditOperation {
    pub fn control_id(&self) -> &str {
        match self {
            Self::Set { id, .. } | Self::Reset { id, .. } => id,
        }
    }

    pub fn reason(&self) -> Option<&str> {
        match self {
            Self::Set { reason, .. } | Self::Reset { reason, .. } => reason.as_deref(),
        }
    }
}

/// Versioned batch of operations bound to a project asset and revision.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EditPlan {
    pub schema_version: u32,
    pub asset_id: String,
    pub base_revision: u64,
    pub request_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub summary: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub intent_understanding: Option<String>,
    pub operations: Vec<EditOperation>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecipeChange {
    pub id: String,
    pub before: ControlValue,
    pub after: ControlValue,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StyleSource {
    pub author: String,
    pub title: String,
    pub url: String,
}

/// First-principles tonal axis for a photography style (`key`, `contrast`, `finish`).
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TonalProfile {
    #[serde(default)]
    pub key: String,
    #[serde(default)]
    pub contrast: String,
    #[serde(default)]
    pub finish: String,
}

/// Functional color role layout (Dominant / Focal / Supporting) for a photography style.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ColorRoles {
    #[serde(default)]
    pub temperature: String,
    #[serde(default)]
    pub chroma: String,
    #[serde(default)]
    pub dominant: String,
    #[serde(default)]
    pub focal: String,
    #[serde(default)]
    pub supporting: String,
}

/// Curated photography style entry from `knowledge/grading-styles.json`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartPreset {
    pub id: String,
    pub category: String,
    pub name: LocalizedText,
    pub description: LocalizedText,
    pub tags: Vec<String>,
    #[serde(default)]
    pub tonal_profile: TonalProfile,
    #[serde(default)]
    pub color_roles: ColorRoles,
    #[serde(default)]
    pub guidance: String,
    #[serde(default)]
    pub pitfalls: String,
    #[serde(default)]
    pub sources: Vec<StyleSource>,
    pub operations: Vec<EditOperation>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct KnowledgeBaseFile {
    styles: Vec<SmartPreset>,
}

/// Load the embedded, source-attributed photography grading knowledge base.
pub fn smart_presets() -> Vec<SmartPreset> {
    static CACHE: OnceLock<Vec<SmartPreset>> = OnceLock::new();
    CACHE
        .get_or_init(|| {
            serde_json::from_str::<KnowledgeBaseFile>(GRADING_KNOWLEDGE_JSON)
                .map(|kb| kb.styles)
                .unwrap_or_default()
        })
        .clone()
}

pub fn find_preset(id: &str) -> Option<SmartPreset> {
    // Preserve v1 preset IDs as friendly aliases so existing scripts/tests never break.
    let canonical = match id {
        "airy-daylight" => "hamada-airy-jp",
        "cinematic-cool" => "teal-and-orange",
        "classic-film" => "kodak-portra-400",
        "high-contrast-bw" => "moriyama-street-bw",
        other => other,
    };
    smart_presets().into_iter().find(|p| p.id == canonical)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum ErrorCode {
    ErrInvalidInput,
    ErrUnsupportedSchema,
    ErrUnknownControl,
    ErrOutOfRange,
    ErrInputNotApplicable,
    ErrMissingLut,
    ErrRevisionConflict,
    ErrIdempotencyConflict,
    ErrReadOnlyProject,
    ErrAuthFailed,
    ErrTransientProvider,
    ErrPolicyRefused,
    ErrIoOrRender,
    ErrInternal,
}

impl ErrorCode {
    pub fn exit_code(self) -> i32 {
        match self {
            Self::ErrInvalidInput
            | Self::ErrUnsupportedSchema
            | Self::ErrUnknownControl
            | Self::ErrOutOfRange => 2,
            Self::ErrInputNotApplicable | Self::ErrMissingLut | Self::ErrReadOnlyProject => 3,
            Self::ErrAuthFailed => 4,
            Self::ErrTransientProvider => 5,
            Self::ErrRevisionConflict | Self::ErrIdempotencyConflict => 6,
            Self::ErrIoOrRender => 7,
            Self::ErrPolicyRefused => 8,
            Self::ErrInternal => 1,
        }
    }

    pub fn retryable(self) -> bool {
        matches!(self, Self::ErrTransientProvider)
    }
}

#[derive(Debug, Error)]
pub enum ContractError {
    #[error("unsupported schemaVersion {0}, expected {SCHEMA_VERSION}")]
    UnsupportedSchema(u32),
    #[error("unknown control id `{0}`")]
    UnknownControl(String),
    #[error("control `{id}` is not applicable to input classification `{classification:?}`")]
    InputNotApplicable {
        id: String,
        classification: InputClassification,
    },
    #[error("invalid value for `{id}`: {reason}")]
    InvalidValue { id: String, reason: String },
    #[error("referenced LUT `{0}` is not imported in this project")]
    MissingLut(String),
    #[error("invalid strength {0}; must be finite and within [0.0, 1.0]")]
    InvalidStrength(f64),
    #[error("requestId must not be empty")]
    EmptyRequestId,
}

impl ContractError {
    pub fn error_code(&self) -> ErrorCode {
        match self {
            Self::UnsupportedSchema(_) => ErrorCode::ErrUnsupportedSchema,
            Self::UnknownControl(_) => ErrorCode::ErrUnknownControl,
            Self::InputNotApplicable { .. } => ErrorCode::ErrInputNotApplicable,
            Self::InvalidValue { .. } | Self::InvalidStrength(_) | Self::EmptyRequestId => {
                ErrorCode::ErrOutOfRange
            }
            Self::MissingLut(_) => ErrorCode::ErrMissingLut,
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn num_spec(
    id: &str,
    group: ControlGroup,
    level: AudienceLevel,
    label_en: &str,
    label_zh: &str,
    plain_en: &str,
    plain_zh: &str,
    hint_en: &str,
    hint_zh: &str,
    low: Option<(&str, &str)>,
    high: Option<(&str, &str)>,
    unit: &str,
    applicability: InputApplicability,
    min: f64,
    max: f64,
    step: f64,
    default_val: f64,
    order: u32,
) -> ControlSpec {
    ControlSpec {
        id: id.into(),
        group,
        level,
        label: LocalizedText::new(label_en, label_zh),
        plain_label: LocalizedText::new(plain_en, plain_zh),
        hint: LocalizedText::new(hint_en, hint_zh),
        low_label: low.map(|(e, z)| LocalizedText::new(e, z)),
        high_label: high.map(|(e, z)| LocalizedText::new(e, z)),
        unit: unit.into(),
        kind: ControlValueKind::Number,
        applicability,
        interpolation: InterpolationMode::Linear,
        min: Some(min),
        max: Some(max),
        step: Some(step),
        default_value: ControlValue::Number(default_val),
        render_order: order,
    }
}

/// Authoritative catalog of all Basic + Pro controls.
pub fn control_catalog() -> Vec<ControlSpec> {
    control_specs().to_vec()
}

fn control_specs() -> &'static [ControlSpec] {
    static CATALOG: OnceLock<Vec<ControlSpec>> = OnceLock::new();
    CATALOG
        .get_or_init(|| {
            let mut list = vec![
                // Light
                num_spec(
                    "light.exposure", ControlGroup::Light, AudienceLevel::Basic,
                    "Exposure", "曝光", "Overall Brightness", "画面明暗",
                    "Brightens or darkens the entire photo evenly.", "均匀提亮或压暗整张照片。",
                    Some(("Darker", "更暗")), Some(("Brighter", "更亮")),
                    "EV", InputApplicability::All, -5.0, 5.0, 0.05, 0.0, 20,
                ),
                num_spec(
                    "light.contrast", ControlGroup::Light, AudienceLevel::Basic,
                    "Contrast", "对比度", "Punch & Depth", "明暗反差",
                    "Separates dark and bright tones or softens harsh light.", "增强明暗层次感，或向左柔和画面反差。",
                    Some(("Softer", "更柔和")), Some(("Punchier", "更立体")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 34,
                ),
                num_spec(
                    "light.highlights", ControlGroup::Light, AudienceLevel::Basic,
                    "Highlights", "高光", "Sky & Bright Detail", "亮部与天空细节",
                    "Pull left to recover bright skies and lamps.", "向左压回发白的天空与亮部细节。",
                    Some(("Recover", "压暗找回细节")), Some(("Brighter", "更耀眼")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 30,
                ),
                num_spec(
                    "light.shadows", ControlGroup::Light, AudienceLevel::Basic,
                    "Shadows", "阴影", "Dark Area Detail", "暗部细节",
                    "Push right to lift dark faces or foliage.", "向右提亮背光人脸和暗部层次。",
                    Some(("Deeper", "更深沉")), Some(("Lifted", "提亮暗部")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 31,
                ),
                num_spec(
                    "light.whites", ControlGroup::Light, AudienceLevel::Pro,
                    "Whites", "白色色阶", "Brightest Point", "最亮点亮度",
                    "Controls the brightest white point without muddying midtones.", "控制画面最亮白点，提升通透感。",
                    Some(("Muted", "收白点")), Some(("Crisp", "提白点")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 32,
                ),
                num_spec(
                    "light.blacks", ControlGroup::Light, AudienceLevel::Pro,
                    "Blacks", "黑色色阶", "Deepest Black", "最暗黑点",
                    "Pull left for deep blacks; push right for soft matte lift.", "向左压实黑位增强厚重感，向右营造柔雾感。",
                    Some(("Crushed", "压黑位")), Some(("Matte", "柔雾感")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 33,
                ),
                num_spec(
                    "light.dehaze", ControlGroup::Light, AudienceLevel::Basic,
                    "Dehaze", "去雾", "Air Clarity", "通透去雾",
                    "Cuts atmospheric haze for clearer skies, or pulls left for dreamy mist.", "向右去除灰蒙雾霾提升远景通透感，向左增加柔雾氛围。",
                    Some(("Misty", "柔雾")), Some(("Clear", "通透")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 35,
                ),
                num_spec(
                    "light.rolloff", ControlGroup::Light, AudienceLevel::Pro,
                    "Highlight roll-off", "高光滚降", "Soften bright peaks", "柔化最亮区域",
                    "Compress bright peaks before color grading. Zero keeps the original display transform.",
                    "在调色前平滑压缩高光峰值。设为零保留原显示变换。",
                    Some(("Original", "原始")), Some(("Soft shoulder", "柔和滚降")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 47,
                ),
                // Color & WB
                num_spec(
                    "wb.kelvin", ControlGroup::Color, AudienceLevel::Pro,
                    "Temperature (RAW)", "色温（RAW）", "Cool / Warm Light", "光线冷暖",
                    "Absolute Kelvin white balance for RAW sensor data.", "仅用于 RAW 原片的绝对色温白平衡。",
                    Some(("Cool", "偏冷")), Some(("Warm", "偏暖")),
                    "K", InputApplicability::RawOnly, 2000.0, 12000.0, 50.0, 5500.0, 10,
                ),
                num_spec(
                    "wb.tint", ControlGroup::Color, AudienceLevel::Pro,
                    "Tint (RAW)", "色调（RAW）", "Green / Magenta", "绿红偏色校正",
                    "Corrects green or magenta cast on RAW photos.", "校正 RAW 照片偏绿或偏品红的色偏。",
                    Some(("Green", "偏绿")), Some(("Magenta", "偏品红")),
                    "percent", InputApplicability::RawOnly, -100.0, 100.0, 1.0, 0.0, 11,
                ),
                num_spec(
                    "color.warmth", ControlGroup::Color, AudienceLevel::Basic,
                    "Warmth", "冷暖色温", "Cool / Warm Mood", "画面冷暖",
                    "Shifts photo cooler (blue) or warmer (golden).", "向左清爽冷调，向右温暖金黄。",
                    Some(("Cooler", "更冷")), Some(("Warmer", "更暖")),
                    "percent", InputApplicability::RasterOnly, -100.0, 100.0, 1.0, 0.0, 10,
                ),
                num_spec(
                    "color.tint", ControlGroup::Color, AudienceLevel::Pro,
                    "Tint", "绿红偏色", "Fix Green / Pink Cast", "修正偏绿或偏粉",
                    "Removes fluorescent green or overly pink cast.", "修正日光灯下偏绿或肤色偏品红问题。",
                    Some(("Green", "偏绿")), Some(("Magenta", "偏粉")),
                    "percent", InputApplicability::RasterOnly, -100.0, 100.0, 1.0, 0.0, 11,
                ),
                num_spec(
                    "color.vibrance", ControlGroup::Color, AudienceLevel::Basic,
                    "Vibrance", "自然饱和度", "Color Freshness", "色彩通透度",
                    "Boosts muted colors gently while protecting skin tones.", "温和提升偏灰颜色并保护人像肤色。",
                    Some(("Subtle", "更素雅")), Some(("Lively", "更鲜活")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 40,
                ),
                num_spec(
                    "color.saturation", ControlGroup::Color, AudienceLevel::Pro,
                    "Saturation", "饱和度", "Color Intensity", "色彩浓淡",
                    "Scales all colors uniformly; -100 yields monochrome.", "均匀增减所有色彩浓度，-100 为黑白。",
                    Some(("B&W", "黑白")), Some(("Vivid", "极浓")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 41,
                ),
                // Detail
                num_spec(
                    "detail.clarity", ControlGroup::Detail, AudienceLevel::Pro,
                    "Clarity", "清晰度", "Midtone Structure", "局部微反差",
                    "Enhances local midtone punch; pull left to soften skin.", "增强建筑与风光微反差；向左可柔化人像肤质。",
                    Some(("Soft", "柔化")), Some(("Crisp", "硬朗")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 44,
                ),
                num_spec(
                    "detail.texture", ControlGroup::Detail, AudienceLevel::Pro,
                    "Texture", "质感", "Fine Surface Detail", "精细纹理",
                    "Accentuates or smooths fine fabric, hair, and foliage detail.", "增强或柔化毛发、布料与树叶等细腻质感。",
                    Some(("Smooth", "平滑")), Some(("Textured", "质感")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 45,
                ),
                num_spec(
                    "detail.sharpness", ControlGroup::Detail, AudienceLevel::Pro,
                    "Sharpness", "锐化", "Edge Crispness", "边缘锐度",
                    "Luminance-only unsharp mask preventing color fringing.", "仅对亮度通道锐化，不产生彩边。",
                    Some(("Original", "原样")), Some(("Sharp", "锐利")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 46,
                ),
                num_spec(
                    "detail.denoise", ControlGroup::Detail, AudienceLevel::Pro,
                    "Denoise", "降噪", "Smooth Grain", "平滑噪点",
                    "Edge-aware luminance noise smoothing for high-ISO shots.", "针对高感夜景的保边降噪平滑。",
                    Some(("Off", "关闭")), Some(("Smooth", "强降噪")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 47,
                ),
                num_spec(
                    "detail.bandTexture", ControlGroup::Detail, AudienceLevel::Pro,
                    "Mid-scale texture", "中频纹理", "Surface texture", "表面质感",
                    "Adjust medium details while retaining fine grain.", "调整中等尺度的纹理，保留细颗粒。",
                    Some(("Softer", "柔和")), Some(("Defined", "清晰")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 48,
                ),
                num_spec(
                    "detail.waveletDenoise", ControlGroup::Detail, AudienceLevel::Pro,
                    "Multiscale denoise", "多尺度降噪", "Reduce fine noise", "减轻细碎噪点",
                    "Suppress low-amplitude luminance noise at two scales.", "在两个尺度上抑制微弱亮度噪声。",
                    Some(("Off", "关闭")), Some(("Strong", "强")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 49,
                ),
                // 3-Way Color Grading
                num_spec(
                    "grading.shadows.hue", ControlGroup::Grading, AudienceLevel::Pro,
                    "Shadows Hue", "阴影色相", "Shadow Tint Color", "暗部染色色相",
                    "Hue angle (0–360°) injected into shadows.", "为阴影区域注入的颜色角度（0–360°）。",
                    None, None, "degrees", InputApplicability::All, 0.0, 360.0, 1.0, 0.0, 50,
                ),
                num_spec(
                    "grading.shadows.sat", ControlGroup::Grading, AudienceLevel::Pro,
                    "Shadows Amount", "阴影染色强度", "Shadow Tint Strength", "暗部染色浓度",
                    "Strength of shadow color grading.", "暗部染色的饱和浓度。",
                    None, None, "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 51,
                ),
                num_spec(
                    "grading.midtones.hue", ControlGroup::Grading, AudienceLevel::Pro,
                    "Midtones Hue", "中间调色相", "Midtone Tint Color", "中间调染色色相",
                    "Hue angle (0–360°) injected into midtones.", "为中间调注入的颜色角度（0–360°）。",
                    None, None, "degrees", InputApplicability::All, 0.0, 360.0, 1.0, 0.0, 52,
                ),
                num_spec(
                    "grading.midtones.sat", ControlGroup::Grading, AudienceLevel::Pro,
                    "Midtones Amount", "中间调染色强度", "Midtone Tint Strength", "中间调染色浓度",
                    "Strength of midtone color grading.", "中间调染色的饱和浓度。",
                    None, None, "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 53,
                ),
                num_spec(
                    "grading.highlights.hue", ControlGroup::Grading, AudienceLevel::Pro,
                    "Highlights Hue", "高光色相", "Highlight Tint Color", "高光染色色相",
                    "Hue angle (0–360°) injected into highlights.", "为高光区域注入的颜色角度（0–360°）。",
                    None, None, "degrees", InputApplicability::All, 0.0, 360.0, 1.0, 0.0, 54,
                ),
                num_spec(
                    "grading.highlights.sat", ControlGroup::Grading, AudienceLevel::Pro,
                    "Highlights Amount", "高光染色强度", "Highlight Tint Strength", "高光染色浓度",
                    "Strength of highlight color grading.", "高光染色的饱和浓度。",
                    None, None, "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 55,
                ),
                num_spec(
                    "grading.balance", ControlGroup::Grading, AudienceLevel::Pro,
                    "Grading Balance", "分级平衡", "Shadow/Highlight Balance", "暗部与高光平衡",
                    "Shifts split-toning balance toward shadows or highlights.", "控制阴影与高光染色的倾向权重。",
                    Some(("Shadows", "偏向暗部")), Some(("Highlights", "偏向高光")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 56,
                ),
                // Effects
                num_spec(
                    "effects.vignette", ControlGroup::Effects, AudienceLevel::Pro,
                    "Vignette", "暗角", "Edge Focus", "暗角聚光",
                    "Darkens edges to draw attention inward, or brightens corners.", "向左压暗四角聚焦主体，向右提亮边角。",
                    Some(("Darken", "暗角")), Some(("Brighten", "亮角")),
                    "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 72,
                ),
                num_spec(
                    "effects.grain", ControlGroup::Effects, AudienceLevel::Pro,
                    "Film Grain", "胶片颗粒", "Analog Texture", "复古颗粒感",
                    "Deterministic organic film grain texture.", "模拟胶片银盐颗粒质感（拖动不闪烁）。",
                    Some(("Clean", "纯净")), Some(("Gritty", "粗颗粒")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 73,
                ),
                num_spec(
                    "effects.fade", ControlGroup::Effects, AudienceLevel::Pro,
                    "Fade", "褪色雾感", "Matte Film Blacks", "胶片褪色",
                    "Lifts black floor smoothly for matte vintage film prints.", "抬高纯黑基底营造复古哑光胶片感。",
                    Some(("Deep", "纯净黑")), Some(("Matte", "哑光雾感")),
                    "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 71,
                ),
            ];

            local::add_controls(&mut list);
            film::add_controls(&mut list);
            repair::add_controls(&mut list);
            // 8-Band HSL Color Mixer (24 controls)
            let hsl_bands = [
                ("red", "Red", "红色"),
                ("orange", "Orange", "橙色"),
                ("yellow", "Yellow", "黄色"),
                ("green", "Green", "绿色"),
                ("aqua", "Aqua", "青色"),
                ("blue", "Blue", "蓝色"),
                ("purple", "Purple", "紫色"),
                ("magenta", "Magenta", "品红"),
            ];
            // All bands are evaluated together, after spatial detail and before grading.
            for (key, en, zh) in hsl_bands {
                list.push(num_spec(
                    &format!("hsl.{key}.hue"), ControlGroup::Hsl, AudienceLevel::Pro,
                    &format!("{en} Hue"), &format!("{zh}色相"),
                    &format!("{en} Hue"), &format!("{zh}色相"),
                    "Shifts hue of this color band.", "微调该色域的色相偏移。",
                    None, None, "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 48,
                ));
                list.push(num_spec(
                    &format!("hsl.{key}.sat"), ControlGroup::Hsl, AudienceLevel::Pro,
                    &format!("{en} Saturation"), &format!("{zh}饱和度"),
                    &format!("{en} Saturation"), &format!("{zh}饱和度"),
                    "Adjusts saturation of this color band.", "微调该色域的色彩浓淡。",
                    None, None, "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 48,
                ));
                list.push(num_spec(
                    &format!("hsl.{key}.lum"), ControlGroup::Hsl, AudienceLevel::Pro,
                    &format!("{en} Luminance"), &format!("{zh}明度"),
                    &format!("{en} Luminance"), &format!("{zh}明度"),
                    "Adjusts brightness of this color band.", "微调该色域的明暗亮度。",
                    None, None, "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 48,
                ));
            }

            point_color::add_controls(&mut list);

            // 4-Channel Tone Curves (Master + R/G/B)
            for (id, en, zh, order) in [
                ("curve.master", "Tone Curve (RGB)", "主色调曲线", 60),
                ("curve.red", "Red Curve", "红通道曲线", 61),
                ("curve.green", "Green Curve", "绿通道曲线", 62),
                ("curve.blue", "Blue Curve", "蓝通道曲线", 63),
            ] {
                list.push(ControlSpec {
                    id: id.into(),
                    group: ControlGroup::Curve,
                    level: AudienceLevel::Pro,
                    label: LocalizedText::new(en, zh),
                    plain_label: LocalizedText::new(en, zh),
                    hint: LocalizedText::new(
                        "Monotone cubic curve over [0, 1] with strictly increasing x points.",
                        "在 [0, 1] 区间通过单调样条精细塑形明暗与色彩分离。",
                    ),
                    low_label: None,
                    high_label: None,
                    unit: "normalized".into(),
                    kind: ControlValueKind::CurvePoints,
                    applicability: InputApplicability::All,
                    interpolation: InterpolationMode::CurveOutput,
                    min: Some(0.0),
                    max: Some(1.0),
                    step: None,
                    default_value: ControlValue::CurvePoints(default_identity_curve()),
                    render_order: order,
                });
            }

            // Look assets and geometry
            list.push(ControlSpec {
                id: "look.lut".into(),
                group: ControlGroup::Look,
                level: AudienceLevel::Pro,
                label: LocalizedText::new("Color LUT", "调色滤镜（LUT）"),
                plain_label: LocalizedText::new("Color Film Look", "电影胶片滤镜"),
                hint: LocalizedText::new(
                    "Blends a display-domain LUT after curves and before finishing effects.",
                    "在曲线之后、收尾效果之前，按强度混合显示域 LUT。",
                ),
                low_label: Some(LocalizedText::new("Off", "关闭")),
                high_label: Some(LocalizedText::new("Full", "100%")),
                unit: "ratio".into(),
                kind: ControlValueKind::LutRef,
                applicability: InputApplicability::All,
                interpolation: InterpolationMode::LutBlend,
                min: Some(0.0),
                max: Some(1.0),
                step: Some(0.05),
                default_value: ControlValue::LutRef(None),
                render_order: 70,
            });
            list.push(ControlSpec {
                id: "look.mask".into(),
                group: ControlGroup::Look,
                level: AudienceLevel::Pro,
                label: LocalizedText::new("Adjustment mask", "调色蒙版"),
                plain_label: LocalizedText::new("Where to apply edits", "调色范围"),
                hint: LocalizedText::new(
                    "White applies the entire grade. Black preserves the original. Geometry affects both.",
                    "白色应用全部调色，黑色保留原片。裁剪和旋转作用于整张照片。",
                ),
                low_label: None,
                high_label: None,
                unit: "mask".into(),
                kind: ControlValueKind::MaskRef,
                applicability: InputApplicability::All,
                interpolation: InterpolationMode::Discrete,
                min: None,
                max: None,
                step: None,
                default_value: ControlValue::MaskRef(None),
                render_order: 79,
            });
            list.push(num_spec(
                "lens.vignette", ControlGroup::Geometry, AudienceLevel::Pro,
                "Corner exposure", "暗角补偿", "Brighten corners", "提亮边角",
                "Adjust corner exposure in linear light before grading. The center stays unchanged.",
                "在调色前对线性图像的边角进行曝光补偿，中心亮度保持不变。",
                None, None, "EV", InputApplicability::All, -2.0, 2.0, 0.05, 0.0, 1,
            ));
            for (id, en, zh, hint, hint_zh) in [
                ("lens.distortion", "Lens distortion", "镜头畸变",
                 "Straighten bowed lines. The frame zooms to keep edges filled.",
                 "校正向内或向外弯曲的线条，自动缩放以填满画面。"),
                ("lens.horizontal", "Horizontal perspective", "水平透视",
                 "Align converging horizontal lines before rotation.", "在旋转前校正向左右汇聚的水平线。"),
                ("lens.vertical", "Vertical perspective", "垂直透视",
                 "Align converging vertical lines before rotation.", "在旋转前校正向上下汇聚的垂直线。"),
            ] {
                list.push(num_spec(
                    id, ControlGroup::Geometry, AudienceLevel::Pro, en, zh, en, zh, hint, hint_zh,
                    None, None, "percent", InputApplicability::All, -100.0, 100.0, 1.0, 0.0, 80,
                ));
            }
            list.push(ControlSpec {
                id: "geometry.rotate90".into(),
                group: ControlGroup::Geometry,
                level: AudienceLevel::Basic,
                label: LocalizedText::new("Rotate 90°", "90° 旋转"),
                plain_label: LocalizedText::new("Rotate", "旋转方向"),
                hint: LocalizedText::new(
                    "Clockwise quarter turns (0, 90, 180, 270) applied before cropping.",
                    "按顺时针旋转 0°/90°/180°/270°，先旋转再裁切。",
                ),
                low_label: None,
                high_label: None,
                unit: "degrees".into(),
                kind: ControlValueKind::QuarterTurns,
                applicability: InputApplicability::All,
                interpolation: InterpolationMode::Discrete,
                min: Some(0.0),
                max: Some(270.0),
                step: Some(90.0),
                default_value: ControlValue::Number(0.0),
                render_order: 81,
            });
            list.push(num_spec(
                "geometry.straighten", ControlGroup::Geometry, AudienceLevel::Pro,
                "Straighten", "水平校正", "Horizon Angle", "旋转扶正",
                "Fine rotation (-45° to +45°) to level tilted horizons.", "精细旋转（-45° 至 +45°）扶正倾斜地平线。",
                Some(("-45°", "左倾")), Some(("+45°", "右倾")),
                "degrees", InputApplicability::All, -45.0, 45.0, 0.5, 0.0, 84,
            ));
            for (id, en, zh, order) in [
                ("geometry.flipH", "Flip Horizontal", "水平翻转", 82),
                ("geometry.flipV", "Flip Vertical", "垂直翻转", 83),
            ] {
                list.push(ControlSpec {
                    id: id.into(),
                    group: ControlGroup::Geometry,
                    level: AudienceLevel::Pro,
                    label: LocalizedText::new(en, zh),
                    plain_label: LocalizedText::new(en, zh),
                    hint: LocalizedText::new("Mirror photo (0 off, 1 on).", "镜像翻转画面（0 关闭，1 开启）。"),
                    low_label: None,
                    high_label: None,
                    unit: "flag".into(),
                    kind: ControlValueKind::Toggle,
                    applicability: InputApplicability::All,
                    interpolation: InterpolationMode::Discrete,
                    min: Some(0.0),
                    max: Some(1.0),
                    step: Some(1.0),
                    default_value: ControlValue::Number(0.0),
                    render_order: order,
                });
            }
            list.push(ControlSpec {
                id: "geometry.crop".into(),
                group: ControlGroup::Geometry,
                level: AudienceLevel::Basic,
                label: LocalizedText::new("Crop", "裁切"),
                plain_label: LocalizedText::new("Frame & Crop", "构图裁切"),
                hint: LocalizedText::new(
                    "Normalized [0, 1] rectangle relative to the upright post-rotation image.",
                    "基于旋转后正向画面的 [0, 1] 归一化裁切框。",
                ),
                low_label: None,
                high_label: None,
                unit: "normalized".into(),
                kind: ControlValueKind::CropRect,
                applicability: InputApplicability::All,
                interpolation: InterpolationMode::Discrete,
                min: Some(0.0),
                max: Some(1.0),
                step: None,
                default_value: ControlValue::CropRect(CropRect::default()),
                render_order: 85,
            });
            let mut style = num_spec(
                "frame.style", ControlGroup::Geometry, AudienceLevel::Pro,
                "Frame", "相框", "Frame", "相框",
                "0 off, 1 equal, 2 square, 3 4:5, 4 5:4, 5 9:16, 6 2:1, 7 16:9", "0 关闭，1 等宽，2 方形，3 至 7 分别为 4:5、5:4、9:16、2:1、16:9", None, None,
                "index", InputApplicability::All, 0.0, 7.0, 1.0, 0.0, 86,
            );
            style.interpolation = InterpolationMode::Discrete;
            list.push(style);
            list.push(num_spec(
                "frame.inset", ControlGroup::Geometry, AudienceLevel::Pro,
                "Inset", "留白宽度", "Inset", "留白宽度",
                "Minimum margin as a percentage of the short output edge.", "最窄边距占输出短边的百分比。", None, None,
                "percent", InputApplicability::All, 0.0, 30.0, 1.0, 0.0, 86,
            ));
            list.push(num_spec(
                "frame.tone", ControlGroup::Geometry, AudienceLevel::Pro,
                "Frame darkness", "相框深浅", "Frame darkness", "相框深浅",
                "White to black in output space.", "从白到黑，使用输出色彩空间。", None, None,
                "percent", InputApplicability::All, 0.0, 100.0, 1.0, 0.0, 86,
            ));
            list.push(ControlSpec {
                id: "metadata.exif".into(),
                group: ControlGroup::Metadata,
                level: AudienceLevel::Pro,
                label: LocalizedText::new("Export EXIF", "导出 EXIF"),
                plain_label: LocalizedText::new("Photo information", "照片信息"),
                hint: LocalizedText::new("Editable EXIF fields for exported photos.", "写入导出照片的 EXIF 字段。"),
                low_label: None, high_label: None, unit: "tags".into(), kind: ControlValueKind::Exif,
                applicability: InputApplicability::All, interpolation: InterpolationMode::Discrete,
                min: None, max: None, step: None,
                default_value: ControlValue::Exif(ExifFields::default()), render_order: 90,
            });
            list
        })
}

pub fn find_control(id: &str) -> Option<ControlSpec> {
    control_spec(id).cloned()
}

fn control_spec(id: &str) -> Option<&'static ControlSpec> {
    control_specs().iter().find(|spec| spec.id == id)
}

pub fn validate_plan(
    plan: &EditPlan,
    classification: InputClassification,
    known_assets: &[String],
) -> Result<(), ContractError> {
    if plan.schema_version != SCHEMA_VERSION {
        return Err(ContractError::UnsupportedSchema(plan.schema_version));
    }
    if plan.request_id.trim().is_empty() {
        return Err(ContractError::EmptyRequestId);
    }
    for op in &plan.operations {
        match op {
            EditOperation::Reset { id, .. } => {
                let spec = control_spec(id)
                    .ok_or_else(|| ContractError::UnknownControl(id.clone()))?;
                if !classification.allows(spec.applicability) {
                    return Err(ContractError::InputNotApplicable {
                        id: id.clone(),
                        classification,
                    });
                }
            }
            EditOperation::Set { id, value, .. } => {
                let spec = control_spec(id)
                    .ok_or_else(|| ContractError::UnknownControl(id.clone()))?;
                if !classification.allows(spec.applicability) {
                    return Err(ContractError::InputNotApplicable {
                        id: id.clone(),
                        classification,
                    });
                }
                parse_and_validate_value(spec, value, known_assets)?;
            }
        }
    }
    Ok(())
}

fn parse_and_validate_value(
    spec: &ControlSpec,
    raw: &serde_json::Value,
    known_assets: &[String],
) -> Result<ControlValue, ContractError> {
    match spec.kind {
        ControlValueKind::Number => {
            let v = raw.as_f64().ok_or_else(|| ContractError::InvalidValue {
                id: spec.id.clone(),
                reason: "expected finite number".into(),
            })?;
            if !v.is_finite() {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "value must be finite".into(),
                });
            }
            if (spec.group == ControlGroup::Local || spec.id == "frame.style") && spec.interpolation == InterpolationMode::Discrete
                && v.fract() != 0.0
            {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "choice must be an integer".into(),
                });
            }
            if let Some(min) = spec.min
                && v < min
            {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: format!("{v} is below minimum {min}"),
                });
            }
            if let Some(max) = spec.max
                && v > max
            {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: format!("{v} exceeds maximum {max}"),
                });
            }
            Ok(ControlValue::Number(v))
        }
        ControlValueKind::Toggle => {
            let v = if let Some(b) = raw.as_bool() {
                if b { 1.0 } else { 0.0 }
            } else if let Some(n) = raw.as_f64()
                && (n == 0.0 || n == 1.0)
            {
                n
            } else {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected boolean or 0/1".into(),
                });
            };
            Ok(ControlValue::Number(v))
        }
        ControlValueKind::QuarterTurns => {
            let deg = raw.as_u64().ok_or_else(|| ContractError::InvalidValue {
                id: spec.id.clone(),
                reason: "expected integer degrees in {0, 90, 180, 270}".into(),
            })?;
            if !matches!(deg, 0 | 90 | 180 | 270) {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: format!("rotate90 must be 0, 90, 180, or 270, got {deg}"),
                });
            }
            Ok(ControlValue::Number(deg as f64))
        }
        ControlValueKind::CurvePoints => {
            let pts: Vec<[f64; 2]> =
                serde_json::from_value(raw.clone()).map_err(|_| ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected array of [x, y] pairs".into(),
                })?;
            if !(MIN_CURVE_POINTS..=MAX_CURVE_POINTS).contains(&pts.len()) {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: format!(
                        "curve requires {MIN_CURVE_POINTS}..={MAX_CURVE_POINTS} points, got {}",
                        pts.len()
                    ),
                });
            }
            let mut prev_x: Option<f64> = None;
            for [x, y] in &pts {
                if !x.is_finite()
                    || !y.is_finite()
                    || !(0.0..=1.0).contains(x)
                    || !(0.0..=1.0).contains(y)
                {
                    return Err(ContractError::InvalidValue {
                        id: spec.id.clone(),
                        reason: "all curve point coordinates must be finite within [0, 1]".into(),
                    });
                }
                if let Some(px) = prev_x
                    && *x <= px + 1e-9
                {
                    return Err(ContractError::InvalidValue {
                        id: spec.id.clone(),
                        reason: "curve x coordinates must be strictly increasing".into(),
                    });
                }
                prev_x = Some(*x);
            }
            Ok(ControlValue::CurvePoints(pts))
        }
        ControlValueKind::MaskRef => {
            if raw.is_null() {
                return Ok(ControlValue::MaskRef(None));
            }
            let mut mask: MaskRef =
                serde_json::from_value(raw.clone()).map_err(|_| ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected null or a mask sha256 with optional boolean inverted".into(),
                })?;
            mask.sha256.make_ascii_lowercase();
            // Namespace mask IDs so a LUT digest can never satisfy a mask reference.
            if mask.sha256.len() != 64
                || !mask.sha256.bytes().all(|c| c.is_ascii_hexdigit())
                || !known_assets.contains(&format!("mask:{}", mask.sha256))
            {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected the SHA-256 of a mask imported into this project".into(),
                });
            }
            Ok(ControlValue::MaskRef(Some(mask)))
        }
        ControlValueKind::LutRef => {
            if raw.is_null() {
                return Ok(ControlValue::LutRef(None));
            }
            let lut: LutRef =
                serde_json::from_value(raw.clone()).map_err(|_| ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected null or {\"sha256\": string, \"strength\": 0..1}".into(),
                })?;
            if !lut.strength.is_finite() || !(0.0..=1.0).contains(&lut.strength) {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: format!("LUT strength {} out of [0, 1]", lut.strength),
                });
            }
            if lut.sha256.len() != 64 || !lut.sha256.chars().all(|c| c.is_ascii_hexdigit()) {
                return Err(ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "LUT sha256 must be a 64-character hex string".into(),
                });
            }
            if !known_assets
                .iter()
                .any(|h| h.eq_ignore_ascii_case(&lut.sha256))
            {
                return Err(ContractError::MissingLut(lut.sha256));
            }
            Ok(ControlValue::LutRef(Some(LutRef {
                sha256: lut.sha256.to_ascii_lowercase(),
                strength: lut.strength,
            })))
        }
        ControlValueKind::Exif => {
            let fields: ExifFields = serde_json::from_value(raw.clone()).map_err(|_| ContractError::InvalidValue {
                id: spec.id.clone(), reason: "expected an object of EXIF field names and string values".into(),
            })?;
            fields.validate()?;
            Ok(ControlValue::Exif(fields))
        }
        ControlValueKind::CropRect => {
            let rect: CropRect =
                serde_json::from_value(raw.clone()).map_err(|_| ContractError::InvalidValue {
                    id: spec.id.clone(),
                    reason: "expected {x, y, width, height} object".into(),
                })?;
            rect.validate()?;
            Ok(ControlValue::CropRect(rect))
        }
    }
}

pub fn apply_plan_with_strength(
    base: &EditRecipe,
    plan: &EditPlan,
    classification: InputClassification,
    known_assets: &[String],
    strength: f64,
) -> Result<(EditRecipe, Vec<RecipeChange>), ContractError> {
    if !strength.is_finite() || !(0.0..=1.0).contains(&strength) {
        return Err(ContractError::InvalidStrength(strength));
    }
    validate_plan(plan, classification, known_assets)?;

    let mut reasons: BTreeMap<String, String> = BTreeMap::new();
    let mut full_target = base.clone();
    for op in &plan.operations {
        if let Some(r) = op.reason() {
            reasons.insert(op.control_id().to_string(), r.to_string());
        }
        match op {
            EditOperation::Reset { id, .. } => {
                apply_default(&mut full_target, id);
            }
            EditOperation::Set { id, value, .. } => {
                let spec = control_spec(id).ok_or_else(|| ContractError::UnknownControl(id.clone()))?;
                let parsed = parse_and_validate_value(spec, value, known_assets)?;
                apply_value(&mut full_target, id, parsed);
            }
        }
    }

    let blended = if (strength - 1.0).abs() < 1e-12 {
        full_target
    } else if strength.abs() < 1e-12 {
        base.clone()
    } else {
        blend_recipes(base, &full_target, strength)
    };

    let mut changes = diff_recipes(base, &blended);
    for ch in &mut changes {
        if let Some(r) = reasons.get(&ch.id) {
            ch.reason = Some(r.clone());
        }
    }
    Ok((blended, changes))
}

fn apply_default(recipe: &mut EditRecipe, id: &str) {
    let def = EditRecipe::default();
    match id {
        "light.exposure" => recipe.light_exposure = def.light_exposure,
        "light.contrast" => recipe.light_contrast = def.light_contrast,
        "light.highlights" => recipe.light_highlights = def.light_highlights,
        "light.shadows" => recipe.light_shadows = def.light_shadows,
        "light.whites" => recipe.light_whites = def.light_whites,
        "light.blacks" => recipe.light_blacks = def.light_blacks,
        "light.dehaze" => recipe.light_dehaze = def.light_dehaze,
        "light.rolloff" => recipe.light_rolloff = def.light_rolloff,
        "wb.kelvin" => recipe.wb_kelvin = None,
        "wb.tint" => recipe.wb_tint = None,
        "color.warmth" => recipe.color_warmth = def.color_warmth,
        "color.tint" => recipe.color_tint = def.color_tint,
        "color.vibrance" => recipe.color_vibrance = def.color_vibrance,
        "color.saturation" => recipe.color_saturation = def.color_saturation,
        "grading.shadows.hue" => recipe.grading.shadows.hue = 0.0,
        "grading.shadows.sat" => recipe.grading.shadows.sat = 0.0,
        "grading.midtones.hue" => recipe.grading.midtones.hue = 0.0,
        "grading.midtones.sat" => recipe.grading.midtones.sat = 0.0,
        "grading.highlights.hue" => recipe.grading.highlights.hue = 0.0,
        "grading.highlights.sat" => recipe.grading.highlights.sat = 0.0,
        "grading.balance" => recipe.grading.balance = 0.0,
        _ if id.starts_with("local.") => local::set(&mut recipe.local_layers, id, None),
        "curve.master" => recipe.curve_master = def.curve_master,
        "curve.red" => recipe.curve_red = def.curve_red,
        "curve.green" => recipe.curve_green = def.curve_green,
        "curve.blue" => recipe.curve_blue = def.curve_blue,
        "detail.clarity" => recipe.detail_clarity = 0.0,
        "detail.texture" => recipe.detail_texture = 0.0,
        "detail.sharpness" => recipe.detail_sharpness = 0.0,
        "detail.denoise" => recipe.detail_denoise = 0.0,
        "detail.waveletDenoise" => recipe.detail_wavelet_denoise = 0.0,
        "detail.bandTexture" => recipe.detail_band_texture = 0.0,
        "effects.vignette" => recipe.effects_vignette = 0.0,
        "effects.grain" => recipe.effects_grain = 0.0,
        _ if id.starts_with("repair.") => repair::set(&mut recipe.repairs, id, None),
        _ if id.starts_with("film.") => recipe.film.set(id, 0.0),
        "effects.fade" => recipe.effects_fade = 0.0,
        "look.lut" => recipe.look_lut = None,
        "look.mask" => recipe.look_mask = None,
        "frame.style" => recipe.frame.style = 0,
        "frame.inset" => recipe.frame.inset = 0.0,
        "frame.tone" => recipe.frame.tone = 0.0,
        "geometry.rotate90" => recipe.geometry_rotate90 = 0,
        "lens.vignette" => recipe.lens.vignette = 0.0,
        "lens.distortion" => recipe.lens.distortion = 0.0,
        "lens.horizontal" => recipe.lens.horizontal = 0.0,
        "lens.vertical" => recipe.lens.vertical = 0.0,
        "geometry.straighten" => recipe.geometry_straighten = 0.0,
        "geometry.flipH" => recipe.geometry_flip_h = false,
        "geometry.flipV" => recipe.geometry_flip_v = false,
        "metadata.exif" => recipe.metadata_exif = None,
        "geometry.crop" => recipe.geometry_crop = def.geometry_crop,
        _ if id.starts_with("point.") => point_color::reset(&mut recipe.point_colors, id),
        _ => recipe.set_hsl(id, 0.0),
    }
}

fn apply_value(recipe: &mut EditRecipe, id: &str, value: ControlValue) {
    match (id, value) {
        ("light.exposure", ControlValue::Number(v)) => recipe.light_exposure = v,
        ("light.contrast", ControlValue::Number(v)) => recipe.light_contrast = v,
        ("light.highlights", ControlValue::Number(v)) => recipe.light_highlights = v,
        ("light.shadows", ControlValue::Number(v)) => recipe.light_shadows = v,
        ("light.whites", ControlValue::Number(v)) => recipe.light_whites = v,
        ("light.blacks", ControlValue::Number(v)) => recipe.light_blacks = v,
        ("light.dehaze", ControlValue::Number(v)) => recipe.light_dehaze = v,
        ("light.rolloff", ControlValue::Number(v)) => recipe.light_rolloff = v,
        ("wb.kelvin", ControlValue::Number(v)) => recipe.wb_kelvin = Some(v),
        ("wb.tint", ControlValue::Number(v)) => recipe.wb_tint = Some(v),
        ("color.warmth", ControlValue::Number(v)) => recipe.color_warmth = v,
        ("color.tint", ControlValue::Number(v)) => recipe.color_tint = v,
        ("color.vibrance", ControlValue::Number(v)) => recipe.color_vibrance = v,
        ("color.saturation", ControlValue::Number(v)) => recipe.color_saturation = v,
        ("grading.shadows.hue", ControlValue::Number(v)) => recipe.grading.shadows.hue = v,
        ("grading.shadows.sat", ControlValue::Number(v)) => recipe.grading.shadows.sat = v,
        ("grading.midtones.hue", ControlValue::Number(v)) => recipe.grading.midtones.hue = v,
        ("grading.midtones.sat", ControlValue::Number(v)) => recipe.grading.midtones.sat = v,
        ("grading.highlights.hue", ControlValue::Number(v)) => recipe.grading.highlights.hue = v,
        ("grading.highlights.sat", ControlValue::Number(v)) => recipe.grading.highlights.sat = v,
        ("grading.balance", ControlValue::Number(v)) => recipe.grading.balance = v,
        (id, ControlValue::Number(v)) if id.starts_with("local.") => local::set(&mut recipe.local_layers, id, Some(v)),
        ("curve.master", ControlValue::CurvePoints(pts)) => recipe.curve_master = pts,
        ("curve.red", ControlValue::CurvePoints(pts)) => recipe.curve_red = pts,
        ("curve.green", ControlValue::CurvePoints(pts)) => recipe.curve_green = pts,
        ("curve.blue", ControlValue::CurvePoints(pts)) => recipe.curve_blue = pts,
        ("detail.clarity", ControlValue::Number(v)) => recipe.detail_clarity = v,
        ("detail.texture", ControlValue::Number(v)) => recipe.detail_texture = v,
        ("detail.sharpness", ControlValue::Number(v)) => recipe.detail_sharpness = v,
        ("detail.denoise", ControlValue::Number(v)) => recipe.detail_denoise = v,
        ("detail.waveletDenoise", ControlValue::Number(v)) => recipe.detail_wavelet_denoise = v,
        ("detail.bandTexture", ControlValue::Number(v)) => recipe.detail_band_texture = v,
        ("effects.vignette", ControlValue::Number(v)) => recipe.effects_vignette = v,
        ("effects.grain", ControlValue::Number(v)) => recipe.effects_grain = v,
        (key, ControlValue::Number(v)) if key.starts_with("repair.") => repair::set(&mut recipe.repairs, key, Some(v)),
        (key, ControlValue::Number(v)) if key.starts_with("film.") => recipe.film.set(key, v),
        ("effects.fade", ControlValue::Number(v)) => recipe.effects_fade = v,
        ("look.lut", ControlValue::LutRef(lut)) => recipe.look_lut = lut,
        ("look.mask", ControlValue::MaskRef(mask)) => recipe.look_mask = mask,
        ("frame.style", ControlValue::Number(v)) => recipe.frame.style = v as u8,
        ("frame.inset", ControlValue::Number(v)) => recipe.frame.inset = v,
        ("frame.tone", ControlValue::Number(v)) => recipe.frame.tone = v,
        ("geometry.rotate90", ControlValue::Number(deg)) => recipe.geometry_rotate90 = deg as u16,
        ("lens.vignette", ControlValue::Number(v)) => recipe.lens.vignette = v,
        ("lens.distortion", ControlValue::Number(v)) => recipe.lens.distortion = v,
        ("lens.horizontal", ControlValue::Number(v)) => recipe.lens.horizontal = v,
        ("lens.vertical", ControlValue::Number(v)) => recipe.lens.vertical = v,
        ("geometry.straighten", ControlValue::Number(v)) => recipe.geometry_straighten = v,
        ("geometry.flipH", ControlValue::Number(v)) => recipe.geometry_flip_h = v >= 0.5,
        ("geometry.flipV", ControlValue::Number(v)) => recipe.geometry_flip_v = v >= 0.5,
        ("metadata.exif", ControlValue::Exif(fields)) => recipe.metadata_exif = (!fields.0.is_empty()).then_some(fields),
        ("geometry.crop", ControlValue::CropRect(rect)) => recipe.geometry_crop = rect,
        (other, ControlValue::Number(v)) if other.starts_with("point.") => {
            point_color::set(&mut recipe.point_colors, other, v);
        }
        (other, ControlValue::Number(v)) => recipe.set_hsl(other, v),
        _ => {}
    }
}

fn lerp(a: f64, b: f64, t: f64) -> f64 {
    a + (b - a) * t
}

fn blend_band(a: HslBand, b: HslBand, t: f64) -> HslBand {
    HslBand {
        hue: lerp(a.hue, b.hue, t),
        sat: lerp(a.sat, b.sat, t),
        lum: lerp(a.lum, b.lum, t),
    }
}

fn blend_wheel(a: GradingWheel, b: GradingWheel, t: f64) -> GradingWheel {
    // When starting from zero saturation, jump directly to target hue and fade saturation cleanly.
    let hue = if a.sat < 1e-4 {
        b.hue
    } else if b.sat < 1e-4 {
        a.hue
    } else {
        lerp(a.hue, b.hue, t)
    };
    GradingWheel {
        hue,
        sat: lerp(a.sat, b.sat, t),
    }
}

fn eval_polyline(pts: &[[f64; 2]], x: f64) -> f64 {
    if pts.is_empty() {
        return x;
    }
    if x <= pts[0][0] {
        return pts[0][1];
    }
    if x >= pts[pts.len() - 1][0] {
        return pts[pts.len() - 1][1];
    }
    for w in pts.windows(2) {
        if x >= w[0][0] && x <= w[1][0] {
            let span = (w[1][0] - w[0][0]).max(1e-9);
            let t = (x - w[0][0]) / span;
            return lerp(w[0][1], w[1][1], t);
        }
    }
    x
}

fn blend_curves(base: &[[f64; 2]], target: &[[f64; 2]], t: f64) -> Vec<[f64; 2]> {
    if base == target {
        return base.to_vec();
    }
    let mut xs: Vec<f64> = base.iter().chain(target.iter()).map(|p| p[0]).collect();
    xs.sort_by(|a, b| a.total_cmp(b));
    xs.dedup_by(|a, b| (*a - *b).abs() < 1e-6);
    if xs.len() > MAX_CURVE_POINTS {
        xs = (0..MAX_CURVE_POINTS)
            .map(|i| i as f64 / (MAX_CURVE_POINTS - 1) as f64)
            .collect();
    }
    xs.into_iter()
        .map(|x| {
            let y = lerp(eval_polyline(base, x), eval_polyline(target, x), t).clamp(0.0, 1.0);
            [x, y]
        })
        .collect()
}

pub fn blend_recipes(base: &EditRecipe, target: &EditRecipe, t: f64) -> EditRecipe {
    let t = t.clamp(0.0, 1.0);
    let wb_kelvin = match (base.wb_kelvin, target.wb_kelvin) {
        (Some(a), Some(b)) => Some(lerp(a, b, t)),
        (None, Some(b)) => Some(lerp(5500.0, b, t)),
        (Some(a), None) => if t >= 0.5 { None } else { Some(lerp(a, 5500.0, t)) },
        (None, None) => None,
    };
    let wb_tint = match (base.wb_tint, target.wb_tint) {
        (Some(a), Some(b)) => Some(lerp(a, b, t)),
        (None, Some(b)) => Some(lerp(0.0, b, t)),
        (Some(a), None) => if t >= 0.5 { None } else { Some(lerp(a, 0.0, t)) },
        (None, None) => None,
    };
    let look_lut = match (&base.look_lut, &target.look_lut) {
        (Some(a), Some(b)) if a.sha256 == b.sha256 => Some(LutRef {
            sha256: a.sha256.clone(),
            strength: lerp(a.strength, b.strength, t),
        }),
        (None, Some(b)) => Some(LutRef {
            sha256: b.sha256.clone(),
            strength: b.strength * t,
        }),
        (Some(a), None) => {
            let s = a.strength * (1.0 - t);
            if s < 1e-6 { None } else { Some(LutRef { sha256: a.sha256.clone(), strength: s }) }
        }
        (Some(a), Some(b)) => {
            if t >= 0.5 {
                Some(LutRef { sha256: b.sha256.clone(), strength: b.strength * ((t - 0.5) * 2.0) })
            } else {
                Some(LutRef { sha256: a.sha256.clone(), strength: a.strength * ((0.5 - t) * 2.0) })
            }
        }
        (None, None) => None,
    };

    EditRecipe {
        schema_version: base.schema_version,
        render_version: base.render_version,
        light_exposure: lerp(base.light_exposure, target.light_exposure, t),
        light_contrast: lerp(base.light_contrast, target.light_contrast, t),
        light_highlights: lerp(base.light_highlights, target.light_highlights, t),
        light_shadows: lerp(base.light_shadows, target.light_shadows, t),
        light_whites: lerp(base.light_whites, target.light_whites, t),
        light_blacks: lerp(base.light_blacks, target.light_blacks, t),
        light_dehaze: lerp(base.light_dehaze, target.light_dehaze, t),
        light_rolloff: lerp(base.light_rolloff, target.light_rolloff, t),
        wb_kelvin,
        wb_tint,
        color_warmth: lerp(base.color_warmth, target.color_warmth, t),
        color_tint: lerp(base.color_tint, target.color_tint, t),
        color_vibrance: lerp(base.color_vibrance, target.color_vibrance, t),
        color_saturation: lerp(base.color_saturation, target.color_saturation, t),
        point_colors: std::array::from_fn(|i| base.point_colors[i].blend(target.point_colors[i], t)),
        hsl: HslMixer {
            red: blend_band(base.hsl.red, target.hsl.red, t),
            orange: blend_band(base.hsl.orange, target.hsl.orange, t),
            yellow: blend_band(base.hsl.yellow, target.hsl.yellow, t),
            green: blend_band(base.hsl.green, target.hsl.green, t),
            aqua: blend_band(base.hsl.aqua, target.hsl.aqua, t),
            blue: blend_band(base.hsl.blue, target.hsl.blue, t),
            purple: blend_band(base.hsl.purple, target.hsl.purple, t),
            magenta: blend_band(base.hsl.magenta, target.hsl.magenta, t),
        },
        grading: ColorGrading {
            shadows: blend_wheel(base.grading.shadows, target.grading.shadows, t),
            midtones: blend_wheel(base.grading.midtones, target.grading.midtones, t),
            highlights: blend_wheel(base.grading.highlights, target.grading.highlights, t),
            balance: lerp(base.grading.balance, target.grading.balance, t),
        },
        curve_master: blend_curves(&base.curve_master, &target.curve_master, t),
        curve_red: blend_curves(&base.curve_red, &target.curve_red, t),
        curve_green: blend_curves(&base.curve_green, &target.curve_green, t),
        curve_blue: blend_curves(&base.curve_blue, &target.curve_blue, t),
        detail_clarity: lerp(base.detail_clarity, target.detail_clarity, t),
        detail_texture: lerp(base.detail_texture, target.detail_texture, t),
        detail_sharpness: lerp(base.detail_sharpness, target.detail_sharpness, t),
        detail_denoise: lerp(base.detail_denoise, target.detail_denoise, t),
        detail_wavelet_denoise: lerp(
            base.detail_wavelet_denoise,
            target.detail_wavelet_denoise,
            t,
        ),
        detail_band_texture: lerp(base.detail_band_texture, target.detail_band_texture, t),
        effects_vignette: lerp(base.effects_vignette, target.effects_vignette, t),
        effects_grain: lerp(base.effects_grain, target.effects_grain, t),
        repairs: repair::blend(base.repairs, target.repairs, t),
        film: base.film.blend(target.film, t),
        effects_fade: lerp(base.effects_fade, target.effects_fade, t),
        look_lut,
        look_mask: if t >= 0.5 { &target.look_mask } else { &base.look_mask }.clone(),
        local_layers: local::blend(&base.local_layers, &target.local_layers, t),
        frame: PhotoFrame {
            style: if t >= 0.5 { target.frame.style } else { base.frame.style },
            inset: lerp(base.frame.inset, target.frame.inset, t),
            tone: lerp(base.frame.tone, target.frame.tone, t),
        },
        geometry_rotate90: if t >= 0.5 { target.geometry_rotate90 } else { base.geometry_rotate90 },
        lens: LensCorrections {
            vignette: lerp(base.lens.vignette, target.lens.vignette, t),
            distortion: lerp(base.lens.distortion, target.lens.distortion, t),
            horizontal: lerp(base.lens.horizontal, target.lens.horizontal, t),
            vertical: lerp(base.lens.vertical, target.lens.vertical, t),
        },
        geometry_straighten: lerp(base.geometry_straighten, target.geometry_straighten, t),
        geometry_flip_h: if t >= 0.5 { target.geometry_flip_h } else { base.geometry_flip_h },
        geometry_flip_v: if t >= 0.5 { target.geometry_flip_v } else { base.geometry_flip_v },
        metadata_exif: if t >= 0.5 { &target.metadata_exif } else { &base.metadata_exif }.clone(),
        geometry_crop: if t >= 0.5 { target.geometry_crop } else { base.geometry_crop },
    }
}

pub fn diff_recipes(before: &EditRecipe, after: &EditRecipe) -> Vec<RecipeChange> {
    let mut out = Vec::new();
    for spec in control_specs() {
        let a = before.get(&spec.id);
        let b = after.get(&spec.id);
        if a != b
            && let (Some(av), Some(bv)) = (a, b)
        {
            out.push(RecipeChange {
                id: spec.id.clone(),
                before: av,
                after: bv,
                reason: None,
            });
        }
    }
    out
}

pub fn canonical_plan_hash(plan: &EditPlan, strength: f64) -> String {
    let canonical = serde_json::json!({
        "schemaVersion": plan.schema_version,
        "assetId": plan.asset_id,
        "baseRevision": plan.base_revision,
        "strength": normalize_float(strength),
        "operations": plan.operations.iter().map(normalize_operation).collect::<Vec<_>>(),
    });
    let bytes = serde_json::to_vec(&canonical).unwrap_or_default();
    hex::encode(Sha256::digest(bytes))
}

fn normalize_float(v: f64) -> f64 {
    if v == 0.0 { 0.0 } else { (v * 1e6).round() / 1e6 }
}

fn normalize_json(v: &serde_json::Value) -> serde_json::Value {
    match v {
        serde_json::Value::Number(n) => {
            if let Some(f) = n.as_f64() {
                serde_json::json!(normalize_float(f))
            } else {
                v.clone()
            }
        }
        serde_json::Value::Array(arr) => {
            serde_json::Value::Array(arr.iter().map(normalize_json).collect())
        }
        serde_json::Value::Object(map) => {
            let sorted: BTreeMap<String, serde_json::Value> = map
                .iter()
                .map(|(k, val)| (k.clone(), normalize_json(val)))
                .collect();
            serde_json::to_value(sorted).unwrap_or_else(|_| v.clone())
        }
        _ => v.clone(),
    }
}

fn normalize_operation(op: &EditOperation) -> serde_json::Value {
    match op {
        EditOperation::Reset { id, .. } => serde_json::json!({"op": "reset", "id": id}),
        EditOperation::Set { id, value, .. } => {
            serde_json::json!({"op": "set", "id": id, "value": normalize_json(value)})
        }
    }
}

/// User-reviewable task drafts. No code, tool calls or provider settings.
#[derive(Serialize, Deserialize)]
pub struct PhotoSkill {
    pub id: String,
    pub title: LocalizedText,
    pub prompt: LocalizedText,
    pub reference: String,
}

pub fn photo_skills() -> &'static [PhotoSkill] {
    static TASKS: OnceLock<Vec<PhotoSkill>> = OnceLock::new();
    TASKS.get_or_init(|| {
        serde_json::from_str(include_str!("../../../knowledge/photo-skills.json"))
            .expect("invalid bundled photography tasks")
    })
}

pub fn schema_document() -> serde_json::Value {
    serde_json::json!({
        "schemaVersion": SCHEMA_VERSION,
        "renderVersion": RENDER_VERSION,
        "controls": control_catalog(),
        "presets": smart_presets(),
        "photoSkills": photo_skills(),
        "exitCodes": {
            "0": "success",
            "1": "unexpected internal error",
            "2": "invalid input or schema error",
            "3": "unsupported format, missing LUT, or read-only newer project",
            "4": "authentication or permission failure",
            "5": "transient provider or rate-limit error (retryable)",
            "6": "revision or idempotency conflict",
            "7": "file I/O or rendering error",
            "8": "privacy or media-consent policy refusal"
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_rejects_unknown_styles_and_invalid_insets() {
        for (id, v) in [("frame.style", 1.5), ("frame.style", 8.0), ("frame.inset", 31.0), ("frame.tone", -1.0)] {
            let plan = sample_plan(vec![EditOperation::Set {
                id: id.into(), value: serde_json::json!(v), reason: None,
            }]);
            assert!(validate_plan(&plan, InputClassification::Raster, &[]).is_err());
        }
    }

    fn sample_plan(ops: Vec<EditOperation>) -> EditPlan {
        EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: "asset-01".into(),
            base_revision: 0,
            request_id: "req-1".into(),
            summary: Some("test".into()),
            intent_understanding: None,
            operations: ops,
        }
    }

    #[test]
    fn mask_requires_project_coverage_and_follows_the_display_grade() {
        let order = |id| control_spec(id).unwrap().render_order;
        let stages = [
            "detail.sharpness", "hsl.green.hue", "point.1.hue", "grading.shadows.sat", "curve.master",
            "look.lut", "effects.fade", "effects.vignette", "effects.grain", "look.mask",
            "lens.distortion", "geometry.rotate90", "geometry.flipH", "geometry.straighten", "geometry.crop",
        ];
        assert!(stages.windows(2).all(|w| order(w[0]) < order(w[1])));
        let hash = "a".repeat(64);
        let input = InputClassification::Raster;
        let plan = sample_plan(vec![EditOperation::Set {
            id: "look.mask".into(),
            value: serde_json::json!({"sha256": hash, "inverted": true}),
            reason: None,
        }]);
        assert!(validate_plan(&plan, input, std::slice::from_ref(&hash)).is_err());
        let ids = [format!("mask:{hash}")];
        let base = EditRecipe::default();
        let apply = |strength| apply_plan_with_strength(&base, &plan, input, &ids, strength).unwrap();
        assert_eq!(apply(0.49).0, base);
        let (selected, changes) = apply(0.5);
        assert_eq!(changes[0].id, "look.mask");
        assert_eq!(selected.look_mask, Some(MaskRef { sha256: hash, inverted: true }));
    }

    #[test]
    fn catalog_exposes_pro_controls_and_distinct_attributed_presets() {
        let ctrls = control_catalog();
        assert!(ctrls.len() >= 55, "got {}", ctrls.len());
        let presets = smart_presets();
        assert_eq!(presets.len(), 100);
        let mut ids = std::collections::BTreeSet::new();
        let mut recipes = Vec::new();
        let base = EditRecipe::default();
        for p in &presets {
            assert!(ids.insert(&p.id), "duplicate preset {}", p.id);
            for text in [&p.name, &p.description] {
                assert!(!text.en.is_empty() && !text.zh_cn.is_empty(), "{}", p.id);
            }
            assert!(!p.sources.is_empty(), "preset {} must cite sources", p.id);
            for source in &p.sources {
                assert!(!source.author.is_empty() && !source.title.is_empty(), "{}", p.id);
                assert!(source.url.starts_with("https://"), "{}", p.id);
            }
            for op in &p.operations {
                assert!(op.reason().is_some_and(|r| !r.is_empty()), "{}", p.id);
            }
            let plan = EditPlan {
                schema_version: SCHEMA_VERSION,
                asset_id: "asset-preset".into(),
                base_revision: 0,
                request_id: format!("preset-{}", p.id),
                summary: Some(p.name.en.clone()),
                intent_understanding: None,
                operations: p.operations.clone(),
            };
            validate_plan(&plan, InputClassification::MosaicRaw, &[]).unwrap();
            let apply = |strength| {
                apply_plan_with_strength(&base, &plan, InputClassification::Raster, &[], strength)
                    .unwrap()
                    .0
            };
            assert_eq!(apply(0.0), base, "{}", p.id);
            let full = apply(1.0);
            let half = apply(0.5);
            assert_ne!(full, base, "{}", p.id);
            assert_ne!(half, base, "{}", p.id);
            assert_ne!(half, full, "{}", p.id);
            assert!(!recipes.contains(&full), "duplicate recipe {}", p.id);
            recipes.push(full);
        }
    }

    #[test]
    fn rejects_raw_only_control_on_raster_and_out_of_range() {
        let raw_plan = sample_plan(vec![EditOperation::Set {
            id: "wb.kelvin".into(),
            value: serde_json::json!(6200),
            reason: None,
        }]);
        assert!(validate_plan(&raw_plan, InputClassification::MosaicRaw, &[]).is_ok());
        assert_eq!(
            validate_plan(&raw_plan, InputClassification::Raster, &[])
                .unwrap_err()
                .error_code(),
            ErrorCode::ErrInputNotApplicable
        );

        let oob = sample_plan(vec![EditOperation::Set {
            id: "hsl.orange.lum".into(),
            value: serde_json::json!(150),
            reason: None,
        }]);
        assert_eq!(
            validate_plan(&oob, InputClassification::Raster, &[])
                .unwrap_err()
                .error_code(),
            ErrorCode::ErrOutOfRange
        );
    }

    #[test]
    fn applies_hsl_grading_and_preserves_per_action_reason() {
        let base = EditRecipe::default();
        let plan = sample_plan(vec![
            EditOperation::Set {
                id: "hsl.orange.lum".into(),
                value: serde_json::json!(20.0),
                reason: Some("brighten skin".into()),
            },
            EditOperation::Set {
                id: "grading.shadows.hue".into(),
                value: serde_json::json!(200.0),
                reason: None,
            },
            EditOperation::Set {
                id: "grading.shadows.sat".into(),
                value: serde_json::json!(30.0),
                reason: Some("cool shadows".into()),
            },
        ]);
        let (half, changes) =
            apply_plan_with_strength(&base, &plan, InputClassification::Raster, &[], 0.5).unwrap();
        assert!((half.hsl.orange.lum - 10.0).abs() < 1e-6);
        assert!((half.grading.shadows.hue - 200.0).abs() < 1e-6);
        assert!((half.grading.shadows.sat - 15.0).abs() < 1e-6);
        assert!(changes.iter().any(|c| c.id == "hsl.orange.lum" && c.reason.as_deref() == Some("brighten skin")));
    }

    #[test]
    fn canonical_hash_ignores_reason_and_formatting_differences() {
        let p1 = sample_plan(vec![EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(0.5),
            reason: Some("reason A".into()),
        }]);
        let p2 = sample_plan(vec![EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(0.500),
            reason: Some("reason B".into()),
        }]);
        assert_eq!(canonical_plan_hash(&p1, 1.0), canonical_plan_hash(&p2, 1.0));
    }
}
