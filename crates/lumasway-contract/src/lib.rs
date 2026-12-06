//! LumaSway single-source edit contract (L0).
//!
//! This deep module owns every control specification, bilingual (English / Simplified Chinese)
//! Basic + Pro metadata, curated presets, recipe/plan validation, deterministic strength
//! blending, canonical payload hashing, and stable error codes.
//!
//! GUI shells, the `lumasway` CLI, the `lumasway mcp` server, and AI prompt builders all derive
//! their schemas and bounds from here rather than duplicating conditionals.

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use thiserror::Error;

pub const SCHEMA_VERSION: u32 = 1;
pub const RENDER_VERSION: u32 = 2;
pub const MAX_CURVE_POINTS: usize = 32;
pub const MIN_CURVE_POINTS: usize = 2;

/// Bilingual text pair for UI, CLI schema, and AI explanations.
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

/// Progressive disclosure level for Dual-Audience UX (Enthusiast Basic vs. Pro).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AudienceLevel {
    Basic,
    Pro,
}

/// Control category grouping.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ControlGroup {
    Light,
    Color,
    Curve,
    Detail,
    Look,
    Geometry,
}

/// Which input classifications accept a control.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InputApplicability {
    All,
    RawOnly,
    RasterOnly,
}

/// Runtime input classification of a decoded photo.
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

/// Value representation kind for a control.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ControlValueKind {
    Number,
    CurvePoints,
    LutRef,
    CropRect,
    QuarterTurns,
}

/// How global plan strength (`0.0..=1.0`) interpolates from base recipe to target value.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum InterpolationMode {
    /// Linearly blend between base and target scalar.
    Linear,
    /// Blend curve output values along normalized x coordinates.
    CurveOutput,
    /// Discrete value: applies when strength >= 0.5, keeps base below 0.5.
    Discrete,
    /// Scale target LUT strength proportionally (and blend when LUT ids match).
    LutBlend,
}

/// Authoritative specification for one editable control.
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

/// Normalized `[0, 1]` crop rectangle applied AFTER `geometry.rotate90`.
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

/// Reference to a content-addressed 3D `.cube` LUT in the project.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LutRef {
    pub sha256: String,
    pub strength: f64,
}

/// Typed control value across all operation families.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ControlValue {
    Number(f64),
    CurvePoints(Vec<[f64; 2]>),
    LutRef(Option<LutRef>),
    CropRect(CropRect),
}

/// Complete non-destructive edit recipe persisted inside `.photoproj`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EditRecipe {
    pub schema_version: u32,
    pub render_version: u32,
    pub light_exposure: f64,
    pub light_contrast: f64,
    pub light_highlights: f64,
    pub light_shadows: f64,
    pub light_whites: f64,
    pub light_blacks: f64,
    pub wb_kelvin: Option<f64>,
    pub wb_tint: Option<f64>,
    pub color_warmth: f64,
    pub color_tint: f64,
    pub color_vibrance: f64,
    pub color_saturation: f64,
    pub curve_master: Vec<[f64; 2]>,
    pub detail_sharpness: f64,
    pub look_lut: Option<LutRef>,
    pub geometry_rotate90: u16,
    pub geometry_crop: CropRect,
}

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
            wb_kelvin: None,
            wb_tint: None,
            color_warmth: 0.0,
            color_tint: 0.0,
            color_vibrance: 0.0,
            color_saturation: 0.0,
            curve_master: vec![[0.0, 0.0], [1.0, 1.0]],
            detail_sharpness: 0.0,
            look_lut: None,
            geometry_rotate90: 0,
            geometry_crop: CropRect::default(),
        }
    }
}

impl EditRecipe {
    pub fn get(&self, id: &str) -> Option<ControlValue> {
        match id {
            "light.exposure" => Some(ControlValue::Number(self.light_exposure)),
            "light.contrast" => Some(ControlValue::Number(self.light_contrast)),
            "light.highlights" => Some(ControlValue::Number(self.light_highlights)),
            "light.shadows" => Some(ControlValue::Number(self.light_shadows)),
            "light.whites" => Some(ControlValue::Number(self.light_whites)),
            "light.blacks" => Some(ControlValue::Number(self.light_blacks)),
            "wb.kelvin" => Some(ControlValue::Number(self.wb_kelvin.unwrap_or(5500.0))),
            "wb.tint" => Some(ControlValue::Number(self.wb_tint.unwrap_or(0.0))),
            "color.warmth" => Some(ControlValue::Number(self.color_warmth)),
            "color.tint" => Some(ControlValue::Number(self.color_tint)),
            "color.vibrance" => Some(ControlValue::Number(self.color_vibrance)),
            "color.saturation" => Some(ControlValue::Number(self.color_saturation)),
            "curve.master" => Some(ControlValue::CurvePoints(self.curve_master.clone())),
            "detail.sharpness" => Some(ControlValue::Number(self.detail_sharpness)),
            "look.lut" => Some(ControlValue::LutRef(self.look_lut.clone())),
            "geometry.rotate90" => Some(ControlValue::Number(f64::from(self.geometry_rotate90))),
            "geometry.crop" => Some(ControlValue::CropRect(self.geometry_crop)),
            _ => None,
        }
    }

    pub fn is_curve_identity(&self) -> bool {
        self.curve_master.len() == 2
            && (self.curve_master[0][0]).abs() < 1e-9
            && (self.curve_master[0][1]).abs() < 1e-9
            && (self.curve_master[1][0] - 1.0).abs() < 1e-9
            && (self.curve_master[1][1] - 1.0).abs() < 1e-9
    }
}

/// Deterministic operation proposed by a user, preset, AI model, or external agent.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "camelCase")]
pub enum EditOperation {
    Set { id: String, value: serde_json::Value },
    Reset { id: String },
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
    pub operations: Vec<EditOperation>,
}

/// Diff entry returned by dry-run or UI preview.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecipeChange {
    pub id: String,
    pub before: ControlValue,
    pub after: ControlValue,
}

/// Curated preset for enthusiasts and quick starting points for pros.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SmartPreset {
    pub id: String,
    pub name: LocalizedText,
    pub description: LocalizedText,
    pub tags: Vec<String>,
    pub operations: Vec<EditOperation>,
}

/// Stable machine error codes shared across core, CLI, and MCP.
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

/// Authoritative catalog of all v1 controls.
pub fn control_catalog() -> Vec<ControlSpec> {
    vec![
        ControlSpec {
            id: "light.exposure".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Exposure", "曝光"),
            plain_label: LocalizedText::new("Overall Brightness", "画面明暗"),
            hint: LocalizedText::new(
                "Brightens or darkens the entire photo evenly, like changing camera exposure.",
                "均匀提亮或压暗整张照片，相当于拍照时增减亮度。",
            ),
            low_label: Some(LocalizedText::new("Darker", "更暗")),
            high_label: Some(LocalizedText::new("Brighter", "更亮")),
            unit: "EV".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-5.0),
            max: Some(5.0),
            step: Some(0.05),
            default_value: ControlValue::Number(0.0),
            render_order: 20,
        },
        ControlSpec {
            id: "light.contrast".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Contrast", "对比度"),
            plain_label: LocalizedText::new("Punch & Depth", "明暗反差"),
            hint: LocalizedText::new(
                "Increases separation between dark and bright areas, or softens harsh light.",
                "增强明暗层次感，或向左柔和画面反差。",
            ),
            low_label: Some(LocalizedText::new("Softer", "更柔和")),
            high_label: Some(LocalizedText::new("Punchier", "更立体")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 34,
        },
        ControlSpec {
            id: "light.highlights".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Highlights", "高光"),
            plain_label: LocalizedText::new("Sky & Bright Detail", "亮部与天空细节"),
            hint: LocalizedText::new(
                "Pull left to recover bright skies and lamps; push right to add sparkle.",
                "向左压回发白的天空与亮部细节，向右让高光更透亮。",
            ),
            low_label: Some(LocalizedText::new("Recover", "压暗找回细节")),
            high_label: Some(LocalizedText::new("Brighter", "更耀眼")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 30,
        },
        ControlSpec {
            id: "light.shadows".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Shadows", "阴影"),
            plain_label: LocalizedText::new("Dark Area Detail", "暗部细节"),
            hint: LocalizedText::new(
                "Push right to lift dark faces or foliage; pull left for moodier shadows.",
                "向右提亮背光人脸和暗部层次，向左让暗部更沉稳。",
            ),
            low_label: Some(LocalizedText::new("Deeper", "更深沉")),
            high_label: Some(LocalizedText::new("Lifted", "提亮暗部")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 31,
        },
        ControlSpec {
            id: "light.whites".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Whites", "白色色阶"),
            plain_label: LocalizedText::new("Brightest Point", "最亮点亮度"),
            hint: LocalizedText::new(
                "Sets the brightest white point to make photos pop without muddying midtones.",
                "控制画面最亮白点，提升通透感而不影响中间调。",
            ),
            low_label: Some(LocalizedText::new("Muted", "收白点")),
            high_label: Some(LocalizedText::new("Crisp", "提白点")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 32,
        },
        ControlSpec {
            id: "light.blacks".into(),
            group: ControlGroup::Light,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Blacks", "黑色色阶"),
            plain_label: LocalizedText::new("Deepest Black", "最暗黑点"),
            hint: LocalizedText::new(
                "Pull left for deep blacks; push right for a soft matte film look.",
                "向左压实黑位增强厚重感，向右营造轻柔灰调胶片感。",
            ),
            low_label: Some(LocalizedText::new("Crushed", "压黑位")),
            high_label: Some(LocalizedText::new("Matte", "柔雾感")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 33,
        },
        ControlSpec {
            id: "wb.kelvin".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Temperature (RAW)", "色温（RAW）"),
            plain_label: LocalizedText::new("Cool / Warm Light", "光线冷暖"),
            hint: LocalizedText::new(
                "Absolute Kelvin white balance for RAW sensor data (2000 K cool to 12000 K warm).",
                "仅用于 RAW 原片的绝对色温白平衡（向左偏冷蓝，向右偏暖黄）。",
            ),
            low_label: Some(LocalizedText::new("Cool", "偏冷")),
            high_label: Some(LocalizedText::new("Warm", "偏暖")),
            unit: "K".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::RawOnly,
            interpolation: InterpolationMode::Linear,
            min: Some(2000.0),
            max: Some(12000.0),
            step: Some(50.0),
            default_value: ControlValue::Number(5500.0),
            render_order: 10,
        },
        ControlSpec {
            id: "wb.tint".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Tint (RAW)", "色调（RAW）"),
            plain_label: LocalizedText::new("Green / Magenta Balance", "绿红偏色校正"),
            hint: LocalizedText::new(
                "Corrects green or magenta cast on RAW photos.",
                "校正 RAW 照片偏绿或偏品红的色偏。",
            ),
            low_label: Some(LocalizedText::new("Green", "偏绿")),
            high_label: Some(LocalizedText::new("Magenta", "偏品红")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::RawOnly,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 11,
        },
        ControlSpec {
            id: "color.warmth".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Warmth", "冷暖色温"),
            plain_label: LocalizedText::new("Cool / Warm Mood", "画面冷暖"),
            hint: LocalizedText::new(
                "Shifts JPEG/PNG/TIFF photos cooler (blue) or warmer (golden).",
                "向左让画面偏冷清爽，向右偏暖金黄（适用于非 RAW 照片）。",
            ),
            low_label: Some(LocalizedText::new("Cooler", "更冷")),
            high_label: Some(LocalizedText::new("Warmer", "更暖")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::RasterOnly,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 10,
        },
        ControlSpec {
            id: "color.tint".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Tint", "绿红偏色"),
            plain_label: LocalizedText::new("Fix Green / Pink Cast", "修正偏绿或偏粉"),
            hint: LocalizedText::new(
                "Removes fluorescent green cast or overly rosy skin cast on raster photos.",
                "修正日光灯下偏绿或肤色偏品红的问题。",
            ),
            low_label: Some(LocalizedText::new("Green", "偏绿")),
            high_label: Some(LocalizedText::new("Magenta", "偏粉")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::RasterOnly,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 11,
        },
        ControlSpec {
            id: "color.vibrance".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Basic,
            label: LocalizedText::new("Vibrance", "自然饱和度"),
            plain_label: LocalizedText::new("Color Freshness", "色彩通透度"),
            hint: LocalizedText::new(
                "Boosts dull colors gently while keeping skin tones natural.",
                "温和提升偏灰的颜色，同时保护人像肤色不发橘。",
            ),
            low_label: Some(LocalizedText::new("Subtle", "更素雅")),
            high_label: Some(LocalizedText::new("Lively", "更鲜活")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 40,
        },
        ControlSpec {
            id: "color.saturation".into(),
            group: ControlGroup::Color,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Saturation", "饱和度"),
            plain_label: LocalizedText::new("Color Intensity", "色彩浓淡"),
            hint: LocalizedText::new(
                "Scales all colors uniformly. Pull to -100 for black and white.",
                "均匀增减所有色彩浓度，拉到 -100 即黑白照片。",
            ),
            low_label: Some(LocalizedText::new("B&W", "黑白")),
            high_label: Some(LocalizedText::new("Vivid", "极浓")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(-100.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 41,
        },
        ControlSpec {
            id: "curve.master".into(),
            group: ControlGroup::Curve,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Tone Curve", "主色调曲线"),
            plain_label: LocalizedText::new("Fine Brightness Curve", "精细明暗曲线"),
            hint: LocalizedText::new(
                "Monotone cubic curve over [0, 1] with strictly increasing x points.",
                "在 [0, 1] 区间通过单调样条精细塑形暗部、中间调与亮部。",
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
            default_value: ControlValue::CurvePoints(vec![[0.0, 0.0], [1.0, 1.0]]),
            render_order: 60,
        },
        ControlSpec {
            id: "detail.sharpness".into(),
            group: ControlGroup::Detail,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("Sharpness", "锐化"),
            plain_label: LocalizedText::new("Crispness", "画面清晰度"),
            hint: LocalizedText::new(
                "Luminance-only unsharp mask to accentuate edges without color fringing.",
                "仅对亮度通道锐化，增强边缘清晰度且不引入彩边。",
            ),
            low_label: Some(LocalizedText::new("Original", "原样")),
            high_label: Some(LocalizedText::new("Crisp", "更锐利")),
            unit: "percent".into(),
            kind: ControlValueKind::Number,
            applicability: InputApplicability::All,
            interpolation: InterpolationMode::Linear,
            min: Some(0.0),
            max: Some(100.0),
            step: Some(1.0),
            default_value: ControlValue::Number(0.0),
            render_order: 45,
        },
        ControlSpec {
            id: "look.lut".into(),
            group: ControlGroup::Look,
            level: AudienceLevel::Pro,
            label: LocalizedText::new("3D LUT", "3D 调色滤镜（LUT）"),
            plain_label: LocalizedText::new("Color Film Look", "电影胶片滤镜"),
            hint: LocalizedText::new(
                "Applies an imported display-domain sRGB 3D .cube LUT blended by strength.",
                "套用已导入的显示域 sRGB 3D .cube LUT 并按强度混合。",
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
        },
        ControlSpec {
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
            render_order: 80,
        },
        ControlSpec {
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
            render_order: 81,
        },
    ]
}

/// Curated presets designed for enthusiasts (and instant baselines for pros).
pub fn smart_presets() -> Vec<SmartPreset> {
    vec![
        SmartPreset {
            id: "airy-daylight".into(),
            name: LocalizedText::new("Airy Daylight", "通透日系"),
            description: LocalizedText::new(
                "Bright, clean shadows with gentle contrast and crisp sky tones.",
                "提亮暗部与轻微过曝感，柔和对比，适合晴天街头与清新日常。",
            ),
            tags: vec!["daylight".into(), "clean".into(), "bright".into()],
            operations: vec![
                EditOperation::Set {
                    id: "light.exposure".into(),
                    value: serde_json::json!(0.35),
                },
                EditOperation::Set {
                    id: "light.highlights".into(),
                    value: serde_json::json!(-22.0),
                },
                EditOperation::Set {
                    id: "light.shadows".into(),
                    value: serde_json::json!(32.0),
                },
                EditOperation::Set {
                    id: "light.contrast".into(),
                    value: serde_json::json!(-8.0),
                },
                EditOperation::Set {
                    id: "color.vibrance".into(),
                    value: serde_json::json!(14.0),
                },
            ],
        },
        SmartPreset {
            id: "cinematic-cool".into(),
            name: LocalizedText::new("Cinematic Cool", "电影冷调"),
            description: LocalizedText::new(
                "Controlled highlights, sculpted contrast, and subtle filmic depth.",
                "压住高光、增强立体反差并略降饱和，营造夜景与阴雨电影氛围。",
            ),
            tags: vec!["cinematic".into(), "moody".into(), "cool".into()],
            operations: vec![
                EditOperation::Set {
                    id: "light.exposure".into(),
                    value: serde_json::json!(-0.15),
                },
                EditOperation::Set {
                    id: "light.contrast".into(),
                    value: serde_json::json!(22.0),
                },
                EditOperation::Set {
                    id: "light.highlights".into(),
                    value: serde_json::json!(-28.0),
                },
                EditOperation::Set {
                    id: "light.blacks".into(),
                    value: serde_json::json!(-12.0),
                },
                EditOperation::Set {
                    id: "color.saturation".into(),
                    value: serde_json::json!(-12.0),
                },
                EditOperation::Set {
                    id: "curve.master".into(),
                    value: serde_json::json!([
                        [0.0, 0.03],
                        [0.25, 0.21],
                        [0.75, 0.78],
                        [1.0, 0.97]
                    ]),
                },
            ],
        },
        SmartPreset {
            id: "classic-film".into(),
            name: LocalizedText::new("Classic Film", "复古胶片"),
            description: LocalizedText::new(
                "Lifted matte blacks, gentle S-curve, and rich organic tones.",
                "微抬黑位营造胶片雾感，配合柔和 S 曲线，适合人文与扫街。",
            ),
            tags: vec!["film".into(), "vintage".into(), "matte".into()],
            operations: vec![
                EditOperation::Set {
                    id: "light.contrast".into(),
                    value: serde_json::json!(12.0),
                },
                EditOperation::Set {
                    id: "light.highlights".into(),
                    value: serde_json::json!(-16.0),
                },
                EditOperation::Set {
                    id: "light.blacks".into(),
                    value: serde_json::json!(18.0),
                },
                EditOperation::Set {
                    id: "color.vibrance".into(),
                    value: serde_json::json!(10.0),
                },
                EditOperation::Set {
                    id: "curve.master".into(),
                    value: serde_json::json!([
                        [0.0, 0.05],
                        [0.3, 0.28],
                        [0.7, 0.75],
                        [1.0, 0.96]
                    ]),
                },
            ],
        },
        SmartPreset {
            id: "soft-portrait".into(),
            name: LocalizedText::new("Soft Portrait", "柔和人像"),
            description: LocalizedText::new(
                "Gentle shadow fill and natural vibrance that protects skin tones.",
                "提亮面部暗影、柔和反差并保护肤色通透自然。",
            ),
            tags: vec!["portrait".into(), "skin".into(), "soft".into()],
            operations: vec![
                EditOperation::Set {
                    id: "light.exposure".into(),
                    value: serde_json::json!(0.2),
                },
                EditOperation::Set {
                    id: "light.contrast".into(),
                    value: serde_json::json!(-10.0),
                },
                EditOperation::Set {
                    id: "light.highlights".into(),
                    value: serde_json::json!(-14.0),
                },
                EditOperation::Set {
                    id: "light.shadows".into(),
                    value: serde_json::json!(24.0),
                },
                EditOperation::Set {
                    id: "color.vibrance".into(),
                    value: serde_json::json!(8.0),
                },
            ],
        },
        SmartPreset {
            id: "high-contrast-bw".into(),
            name: LocalizedText::new("High-Contrast B&W", "高反差黑白"),
            description: LocalizedText::new(
                "Crisp monochrome with deep blacks and expressive highlights.",
                "纯净黑白搭配深沉黑位与立体明暗反差，适合建筑与纪实。",
            ),
            tags: vec!["bw".into(), "monochrome".into(), "street".into()],
            operations: vec![
                EditOperation::Set {
                    id: "color.saturation".into(),
                    value: serde_json::json!(-100.0),
                },
                EditOperation::Set {
                    id: "light.contrast".into(),
                    value: serde_json::json!(32.0),
                },
                EditOperation::Set {
                    id: "light.whites".into(),
                    value: serde_json::json!(15.0),
                },
                EditOperation::Set {
                    id: "light.blacks".into(),
                    value: serde_json::json!(-18.0),
                },
                EditOperation::Set {
                    id: "detail.sharpness".into(),
                    value: serde_json::json!(20.0),
                },
            ],
        },
    ]
}

pub fn find_control(id: &str) -> Option<ControlSpec> {
    control_catalog().into_iter().find(|c| c.id == id)
}

pub fn find_preset(id: &str) -> Option<SmartPreset> {
    smart_presets().into_iter().find(|p| p.id == id)
}

/// Validate an `EditPlan` against schema rules, input classification, and available LUT hashes.
pub fn validate_plan(
    plan: &EditPlan,
    classification: InputClassification,
    known_lut_hashes: &[String],
) -> Result<(), ContractError> {
    if plan.schema_version != SCHEMA_VERSION {
        return Err(ContractError::UnsupportedSchema(plan.schema_version));
    }
    if plan.request_id.trim().is_empty() {
        return Err(ContractError::EmptyRequestId);
    }
    let catalog: BTreeMap<String, ControlSpec> = control_catalog()
        .into_iter()
        .map(|s| (s.id.clone(), s))
        .collect();

    for op in &plan.operations {
        match op {
            EditOperation::Reset { id } => {
                let spec = catalog
                    .get(id)
                    .ok_or_else(|| ContractError::UnknownControl(id.clone()))?;
                if !classification.allows(spec.applicability) {
                    return Err(ContractError::InputNotApplicable {
                        id: id.clone(),
                        classification,
                    });
                }
            }
            EditOperation::Set { id, value } => {
                let spec = catalog
                    .get(id)
                    .ok_or_else(|| ContractError::UnknownControl(id.clone()))?;
                if !classification.allows(spec.applicability) {
                    return Err(ContractError::InputNotApplicable {
                        id: id.clone(),
                        classification,
                    });
                }
                parse_and_validate_value(spec, value, known_lut_hashes)?;
            }
        }
    }
    Ok(())
}

fn parse_and_validate_value(
    spec: &ControlSpec,
    raw: &serde_json::Value,
    known_lut_hashes: &[String],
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
                if !x.is_finite() || !y.is_finite() || !(0.0..=1.0).contains(x) || !(0.0..=1.0).contains(y) {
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
            if !known_lut_hashes.iter().any(|h| h.eq_ignore_ascii_case(&lut.sha256)) {
                return Err(ContractError::MissingLut(lut.sha256));
            }
            Ok(ControlValue::LutRef(Some(LutRef {
                sha256: lut.sha256.to_ascii_lowercase(),
                strength: lut.strength,
            })))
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

/// Apply an `EditPlan` to a base `EditRecipe` with an optional strength multiplier in `[0.0, 1.0]`.
///
/// Returns the updated recipe and a deterministic list of changed controls.
pub fn apply_plan_with_strength(
    base: &EditRecipe,
    plan: &EditPlan,
    classification: InputClassification,
    known_lut_hashes: &[String],
    strength: f64,
) -> Result<(EditRecipe, Vec<RecipeChange>), ContractError> {
    if !strength.is_finite() || !(0.0..=1.0).contains(&strength) {
        return Err(ContractError::InvalidStrength(strength));
    }
    validate_plan(plan, classification, known_lut_hashes)?;

    let catalog: BTreeMap<String, ControlSpec> = control_catalog()
        .into_iter()
        .map(|s| (s.id.clone(), s))
        .collect();

    let mut full_target = base.clone();
    for op in &plan.operations {
        match op {
            EditOperation::Reset { id } => {
                apply_default(&mut full_target, id);
            }
            EditOperation::Set { id, value } => {
                let spec = &catalog[id];
                let parsed = parse_and_validate_value(spec, value, known_lut_hashes)?;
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

    let changes = diff_recipes(base, &blended);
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
        "wb.kelvin" => recipe.wb_kelvin = None,
        "wb.tint" => recipe.wb_tint = None,
        "color.warmth" => recipe.color_warmth = def.color_warmth,
        "color.tint" => recipe.color_tint = def.color_tint,
        "color.vibrance" => recipe.color_vibrance = def.color_vibrance,
        "color.saturation" => recipe.color_saturation = def.color_saturation,
        "curve.master" => recipe.curve_master = def.curve_master,
        "detail.sharpness" => recipe.detail_sharpness = def.detail_sharpness,
        "look.lut" => recipe.look_lut = None,
        "geometry.rotate90" => recipe.geometry_rotate90 = def.geometry_rotate90,
        "geometry.crop" => recipe.geometry_crop = def.geometry_crop,
        _ => {}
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
        ("wb.kelvin", ControlValue::Number(v)) => recipe.wb_kelvin = Some(v),
        ("wb.tint", ControlValue::Number(v)) => recipe.wb_tint = Some(v),
        ("color.warmth", ControlValue::Number(v)) => recipe.color_warmth = v,
        ("color.tint", ControlValue::Number(v)) => recipe.color_tint = v,
        ("color.vibrance", ControlValue::Number(v)) => recipe.color_vibrance = v,
        ("color.saturation", ControlValue::Number(v)) => recipe.color_saturation = v,
        ("curve.master", ControlValue::CurvePoints(pts)) => recipe.curve_master = pts,
        ("detail.sharpness", ControlValue::Number(v)) => recipe.detail_sharpness = v,
        ("look.lut", ControlValue::LutRef(lut)) => recipe.look_lut = lut,
        ("geometry.rotate90", ControlValue::Number(deg)) => recipe.geometry_rotate90 = deg as u16,
        ("geometry.crop", ControlValue::CropRect(rect)) => recipe.geometry_crop = rect,
        _ => {}
    }
}

fn lerp(a: f64, b: f64, t: f64) -> f64 {
    a + (b - a) * t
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
    let mut xs: Vec<f64> = base
        .iter()
        .chain(target.iter())
        .map(|p| p[0])
        .collect();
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

/// Interpolate smoothly between `base` and `target` respecting each control's `InterpolationMode`.
pub fn blend_recipes(base: &EditRecipe, target: &EditRecipe, t: f64) -> EditRecipe {
    let t = t.clamp(0.0, 1.0);
    let wb_kelvin = match (base.wb_kelvin, target.wb_kelvin) {
        (Some(a), Some(b)) => Some(lerp(a, b, t)),
        (None, Some(b)) => Some(lerp(5500.0, b, t)),
        (Some(a), None) => {
            if t >= 0.5 {
                None
            } else {
                Some(lerp(a, 5500.0, t))
            }
        }
        (None, None) => None,
    };
    let wb_tint = match (base.wb_tint, target.wb_tint) {
        (Some(a), Some(b)) => Some(lerp(a, b, t)),
        (None, Some(b)) => Some(lerp(0.0, b, t)),
        (Some(a), None) => {
            if t >= 0.5 {
                None
            } else {
                Some(lerp(a, 0.0, t))
            }
        }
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
            if s < 1e-6 {
                None
            } else {
                Some(LutRef {
                    sha256: a.sha256.clone(),
                    strength: s,
                })
            }
        }
        (Some(a), Some(b)) => {
            if t >= 0.5 {
                Some(LutRef {
                    sha256: b.sha256.clone(),
                    strength: b.strength * ((t - 0.5) * 2.0),
                })
            } else {
                Some(LutRef {
                    sha256: a.sha256.clone(),
                    strength: a.strength * ((0.5 - t) * 2.0),
                })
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
        wb_kelvin,
        wb_tint,
        color_warmth: lerp(base.color_warmth, target.color_warmth, t),
        color_tint: lerp(base.color_tint, target.color_tint, t),
        color_vibrance: lerp(base.color_vibrance, target.color_vibrance, t),
        color_saturation: lerp(base.color_saturation, target.color_saturation, t),
        curve_master: blend_curves(&base.curve_master, &target.curve_master, t),
        detail_sharpness: lerp(base.detail_sharpness, target.detail_sharpness, t),
        look_lut,
        geometry_rotate90: if t >= 0.5 {
            target.geometry_rotate90
        } else {
            base.geometry_rotate90
        },
        geometry_crop: if t >= 0.5 {
            target.geometry_crop
        } else {
            base.geometry_crop
        },
    }
}

pub fn diff_recipes(before: &EditRecipe, after: &EditRecipe) -> Vec<RecipeChange> {
    let mut out = Vec::new();
    for spec in control_catalog() {
        let a = before.get(&spec.id);
        let b = after.get(&spec.id);
        if a != b
            && let (Some(av), Some(bv)) = (a, b)
        {
            out.push(RecipeChange {
                id: spec.id,
                before: av,
                after: bv,
            });
        }
    }
    out
}

/// Canonical SHA-256 hash of a normalized `EditPlan` payload for idempotency checks.
///
/// Key ordering and insignificant float formatting differences (e.g. `0.5` vs `0.50`) normalize
/// to the same hash while any change in asset, baseRevision, strength, or operation values
/// produces a distinct hash.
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
        EditOperation::Reset { id } => serde_json::json!({"op": "reset", "id": id}),
        EditOperation::Set { id, value } => {
            serde_json::json!({"op": "set", "id": id, "value": normalize_json(value)})
        }
    }
}

/// Complete machine-readable schema document emitted by `lumasway schema --json`.
pub fn schema_document() -> serde_json::Value {
    serde_json::json!({
        "schemaVersion": SCHEMA_VERSION,
        "renderVersion": RENDER_VERSION,
        "controls": control_catalog(),
        "presets": smart_presets(),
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

    fn sample_plan(ops: Vec<EditOperation>) -> EditPlan {
        EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: "asset-01".into(),
            base_revision: 0,
            request_id: "req-1".into(),
            summary: Some("test".into()),
            operations: ops,
        }
    }

    #[test]
    fn rejects_raw_only_control_on_raster_and_vice_versa() {
        let raw_plan = sample_plan(vec![EditOperation::Set {
            id: "wb.kelvin".into(),
            value: serde_json::json!(6200),
        }]);
        assert!(validate_plan(&raw_plan, InputClassification::MosaicRaw, &[]).is_ok());
        let err = validate_plan(&raw_plan, InputClassification::Raster, &[]).unwrap_err();
        assert_eq!(err.error_code(), ErrorCode::ErrInputNotApplicable);

        let raster_plan = sample_plan(vec![EditOperation::Set {
            id: "color.warmth".into(),
            value: serde_json::json!(15),
        }]);
        assert!(validate_plan(&raster_plan, InputClassification::Raster, &[]).is_ok());
        let err2 = validate_plan(&raster_plan, InputClassification::LinearRaw, &[]).unwrap_err();
        assert_eq!(err2.error_code(), ErrorCode::ErrInputNotApplicable);
    }

    #[test]
    fn rejects_out_of_range_unknown_and_non_increasing_curve() {
        let unknown = sample_plan(vec![EditOperation::Set {
            id: "magic.ai".into(),
            value: serde_json::json!(1),
        }]);
        assert_eq!(
            validate_plan(&unknown, InputClassification::Raster, &[])
                .unwrap_err()
                .error_code(),
            ErrorCode::ErrUnknownControl
        );

        let oob = sample_plan(vec![EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(9.5),
        }]);
        assert_eq!(
            validate_plan(&oob, InputClassification::Raster, &[])
                .unwrap_err()
                .error_code(),
            ErrorCode::ErrOutOfRange
        );

        let bad_curve = sample_plan(vec![EditOperation::Set {
            id: "curve.master".into(),
            value: serde_json::json!([[0.0, 0.0], [0.5, 0.4], [0.5, 0.6], [1.0, 1.0]]),
        }]);
        assert_eq!(
            validate_plan(&bad_curve, InputClassification::Raster, &[])
                .unwrap_err()
                .error_code(),
            ErrorCode::ErrOutOfRange
        );
    }

    #[test]
    fn applies_set_reset_and_strength_blending_deterministically() {
        let base = EditRecipe::default();
        let plan = sample_plan(vec![
            EditOperation::Set {
                id: "light.exposure".into(),
                value: serde_json::json!(2.0),
            },
            EditOperation::Set {
                id: "curve.master".into(),
                value: serde_json::json!([[0.0, 0.0], [0.5, 0.7], [1.0, 1.0]]),
            },
            EditOperation::Set {
                id: "geometry.rotate90".into(),
                value: serde_json::json!(90),
            },
        ]);

        let (half, changes) =
            apply_plan_with_strength(&base, &plan, InputClassification::Raster, &[], 0.5).unwrap();
        assert!((half.light_exposure - 1.0).abs() < 1e-9);
        assert_eq!(half.geometry_rotate90, 90);
        assert_eq!(half.curve_master[1], [0.5, 0.6]);
        assert_eq!(changes.len(), 3);

        let reset_plan = sample_plan(vec![EditOperation::Reset {
            id: "light.exposure".into(),
        }]);
        let (after_reset, _) =
            apply_plan_with_strength(&half, &reset_plan, InputClassification::Raster, &[], 1.0)
                .unwrap();
        assert_eq!(after_reset.light_exposure, 0.0);
    }

    #[test]
    fn canonical_hash_normalizes_json_formatting_and_detects_value_change() {
        let p1 = sample_plan(vec![EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(0.5),
        }]);
        let p2: EditPlan = serde_json::from_str(
            r#"{"schemaVersion":1,"assetId":"asset-01","baseRevision":0,"requestId":"req-1","operations":[{"id":"light.exposure","op":"set","value":0.5000000}]}"#,
        )
        .unwrap();
        let p3 = sample_plan(vec![EditOperation::Set {
            id: "light.exposure".into(),
            value: serde_json::json!(0.6),
        }]);
        assert_eq!(canonical_plan_hash(&p1, 1.0), canonical_plan_hash(&p2, 1.0));
        assert_ne!(canonical_plan_hash(&p1, 1.0), canonical_plan_hash(&p3, 1.0));
    }

    #[test]
    fn every_builtin_preset_validates_for_both_raw_and_raster() {
        for preset in smart_presets() {
            let plan = EditPlan {
                schema_version: SCHEMA_VERSION,
                asset_id: "asset-preset".into(),
                base_revision: 0,
                request_id: format!("preset-{}", preset.id),
                summary: Some(preset.name.en.clone()),
                operations: preset.operations.clone(),
            };
            validate_plan(&plan, InputClassification::MosaicRaw, &[]).unwrap();
            validate_plan(&plan, InputClassification::Raster, &[]).unwrap();
        }
    }
}
