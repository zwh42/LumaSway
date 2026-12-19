//! Convert user-supplied global adjustments into ordinary, validated edit operations.
//! References: Adobe's XMP Camera Raw namespace and Photoshop File Formats
//! Specification (Curves), RawTherapee PP3 profiles and RapidRAW community exports.
//! A short creator credit is returned separately. No local edit or file reference is executed
//! or copied to the recipe. All conversions use LumaSway's own pixel pipeline.

mod dcp;
mod rapidraw;

use super::{
    EditOperation, InputClassification, MAX_CURVE_POINTS, control_spec, parse_and_validate_value,
};
use roxmltree::{Document, Node, ParsingOptions};
use serde::Serialize;
use serde_json::{Value, json};
use std::{collections::BTreeMap, fs::File, io::Read, path::Path};

pub const MAX_PRESET_BYTES: usize = 2 * 1024 * 1024;
const CURVES: [&str; 4] = ["curve.master", "curve.red", "curve.green", "curve.blue"];

#[derive(Clone, Debug, Serialize)]
pub struct ImportedPreset {
    pub format: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub creator: Option<String>,
    pub operations: Vec<EditOperation>,
    /// Source setting names only. Never include values, filenames or embedded data.
    pub skipped: Vec<String>,
    pub warnings: Vec<String>,
}

impl ImportedPreset {
    fn new(format: &str, warning: &str) -> Self {
        Self {
            format: format.into(),
            creator: None,
            operations: Vec::new(),
            skipped: Vec::new(),
            warnings: vec![warning.into()],
        }
    }

    fn set(&mut self, id: &str, value: Value) -> Result<(), String> {
        let spec = control_spec(id).ok_or_else(|| format!("Unknown control {id}"))?;
        parse_and_validate_value(spec, &value, &[]).map_err(|e| e.to_string())?;
        self.operations.push(EditOperation::Set {
            id: id.into(),
            value,
            reason: None,
        });
        Ok(())
    }

    fn number(
        &mut self,
        source: &str,
        id: &str,
        text: &str,
        classification: InputClassification,
    ) -> Result<(), String> {
        let spec = control_spec(id).ok_or_else(|| format!("Unknown control {id}"))?;
        if !classification.allows(spec.applicability) {
            self.skipped.push(source.into());
            self.warnings
                .push(format!("{source} is unavailable for this input type."));
            return Ok(());
        }
        let value = finite_number(text, source)?;
        if spec.min.is_some_and(|lo| value < lo) || spec.max.is_some_and(|hi| value > hi) {
            // For example, a real Camera Raw temperature can exceed 12000 K.
            self.skipped.push(source.into());
            self.warnings
                .push(format!("{source} is outside the range of {id}."));
            return Ok(());
        }
        self.set(id, json!(value))
    }

    fn finish(mut self) -> Result<Self, String> {
        self.skipped.sort();
        self.skipped.dedup();
        if self.operations.is_empty() {
            let mut error = format!("No compatible global adjustments in {}.", self.format);
            if !self.skipped.is_empty() {
                error.push_str(&format!(" Skipped {}.", self.skipped.join(", ")));
            }
            return Err(error);
        }
        Ok(self)
    }
}

fn finite_number(text: &str, key: &str) -> Result<f64, String> {
    text.trim()
        .parse::<f64>()
        .ok()
        .filter(|x| x.is_finite())
        .ok_or_else(|| format!("Invalid numeric value for {key}"))
}

pub fn load_preset(
    path: &Path,
    classification: InputClassification,
) -> Result<ImportedPreset, String> {
    let (bytes, ext) = read_preset_file(path)?;
    parse_preset(&bytes, ext, classification)
}

/// A saved preset may later be used on both a RAW and a raster photo. Convert both
/// from one read so absolute WB is not discarded when importing from a JPEG.
#[derive(Serialize)]
pub struct LibraryPreset {
    #[serde(flatten)]
    pub primary: ImportedPreset,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub alternate: Option<AlternatePreset>,
}

#[derive(Serialize)]
pub struct AlternatePreset {
    pub raw: bool,
    #[serde(flatten)]
    pub settings: ImportedPreset,
}

pub fn load_library_preset(
    path: &Path,
    classification: InputClassification,
) -> Result<LibraryPreset, String> {
    let (bytes, ext) = read_preset_file(path)?;
    let primary = parse_preset(&bytes, ext, classification)?;
    let alternate = if matches!(primary.format.as_str(), "xmp" | "rrpreset") {
        let raw = !classification.is_raw();
        let other = if raw {
            InputClassification::MosaicRaw
        } else {
            InputClassification::Raster
        };
        parse_preset(&bytes, ext, other)
            .ok()
            .filter(|second| {
                second.operations != primary.operations || second.skipped != primary.skipped
            })
            .map(|settings| AlternatePreset { raw, settings })
    } else {
        None
    };
    Ok(LibraryPreset { primary, alternate })
}

fn read_preset_file(path: &Path) -> Result<(Vec<u8>, &str), String> {
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or_default();
    let metadata = path.metadata().map_err(|e| e.to_string())?;
    if !metadata.is_file() || metadata.len() > MAX_PRESET_BYTES as u64 {
        return Err("Select a preset file up to 2 MiB.".into());
    }
    let mut bytes = Vec::new();
    File::open(path)
        .and_then(|f| f.take(MAX_PRESET_BYTES as u64 + 1).read_to_end(&mut bytes))
        .map_err(|e| e.to_string())?;
    Ok((bytes, ext))
}

pub fn parse_preset(
    bytes: &[u8],
    extension: &str,
    classification: InputClassification,
) -> Result<ImportedPreset, String> {
    if bytes.is_empty() || bytes.len() > MAX_PRESET_BYTES {
        return Err("Empty preset or file larger than 2 MiB.".into());
    }
    match extension
        .trim_start_matches('.')
        .to_ascii_lowercase()
        .as_str()
    {
        "xmp" => xmp(text_file(bytes)?, classification),
        "rrpreset" => rapidraw::parse(text_file(bytes)?, classification),
        "pp3" => pp3(text_file(bytes)?, classification),
        "acv" => acv(bytes),
        "dcp" => dcp::parse(bytes),
        _ => Err("Expected a .xmp, .acv, .pp3, .rrpreset or .dcp preset.".into()),
    }
}

fn text_file(bytes: &[u8]) -> Result<&str, String> {
    std::str::from_utf8(bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(bytes))
        .ok()
        .filter(|s| !s.contains('\0'))
        .ok_or_else(|| "Expected a UTF-8 text preset.".into())
}

const CRS: &str = "http://ns.adobe.com/camera-raw-settings/1.0/";
const RDF: &str = "http://www.w3.org/1999/02/22-rdf-syntax-ns#";

#[derive(Clone, Copy)]
enum Property<'a> {
    Attribute(&'a str),
    Element(Node<'a, 'a>),
}

impl<'a> Property<'a> {
    fn scalar(self, key: &str) -> Result<&'a str, String> {
        match self {
            Self::Attribute(value) => Ok(value.trim()),
            Self::Element(node)
                if node.children().count() == 1
                    && node.first_child().is_some_and(|n| n.is_text()) =>
            {
                Ok(node.text().unwrap_or_default().trim())
            }
            _ => Err(format!("Expected a simple XMP value for {key}")),
        }
    }

    fn curve(self, key: &str) -> Result<Vec<[f64; 2]>, String> {
        let bad = || format!("Invalid XMP curve {key}");
        let Self::Element(node) = self else {
            return Err(bad());
        };
        let mut lists = node.children().filter(Node::is_element);
        let seq = lists
            .next()
            .filter(|n| n.has_tag_name((RDF, "Seq")))
            .ok_or_else(bad)?;
        if lists.next().is_some() {
            return Err(bad());
        }
        let mut points = Vec::new();
        for item in seq.children().filter(Node::is_element) {
            if !item.has_tag_name((RDF, "li")) || points.len() == MAX_CURVE_POINTS {
                return Err(bad());
            }
            let (x, y) = Self::Element(item)
                .scalar(key)?
                .split_once(',')
                .ok_or_else(bad)?;
            let coordinate = |s: &str| {
                s.trim()
                    .parse::<u8>()
                    .map(|n| n as f64 / 255.0)
                    .map_err(|_| bad())
            };
            points.push([coordinate(x)?, coordinate(y)?]);
        }
        Ok(points)
    }
}

/// Only inspect direct properties of a document's top-level rdf:Description.
/// Descendant searches would turn a local mask, history snapshot or embedded look
/// into global edits. Resolve XML namespaces by URI even when prefixes are rebound.
fn global_properties<'a>(doc: &'a Document<'a>) -> Result<BTreeMap<&'a str, Property<'a>>, String> {
    let root = doc.root_element();
    let rdf = if root.has_tag_name(("adobe:ns:meta/", "xmpmeta")) {
        let mut packets = root.children().filter(|n| n.has_tag_name((RDF, "RDF")));
        let first = packets.next().ok_or("Missing XMP RDF packet")?;
        if packets.next().is_some() {
            return Err("Multiple XMP RDF packets".into());
        }
        first
    } else if root.has_tag_name((RDF, "RDF")) || root.has_tag_name((RDF, "Description")) {
        root
    } else {
        return Err("Expected an XMP RDF packet.".into());
    };

    let mut properties = BTreeMap::new();
    let mut insert = |name: &'a str, value: Property<'a>| -> Result<(), String> {
        if name.len() > 96 || properties.len() >= 512 {
            return Err("XMP property limit exceeded.".into());
        }
        if properties.insert(name, value).is_some() {
            return Err(format!("Ambiguous duplicate XMP field {name}"));
        }
        Ok(())
    };
    let descriptions = if rdf.has_tag_name((RDF, "Description")) {
        vec![rdf]
    } else {
        rdf.children()
            .filter(|n| n.has_tag_name((RDF, "Description")))
            .collect()
    };
    // A separate RDF resource can describe a mask referenced by the image.
    // Never merge properties from different subjects into one set of edits.
    let mut subject = None;
    for desc in descriptions {
        if desc.has_attribute((RDF, "nodeID")) || desc.has_attribute((RDF, "ID")) {
            continue;
        }
        let about = desc.attribute((RDF, "about")).unwrap_or_default();
        if subject.replace(about).is_some_and(|first| first != about) {
            return Err("Multiple XMP subjects cannot form one preset.".into());
        }
        for attr in desc.attributes().filter(|a| a.namespace() == Some(CRS)) {
            insert(attr.name(), Property::Attribute(attr.value()))?;
        }
        for node in desc
            .children()
            .filter(|n| n.tag_name().namespace() == Some(CRS))
        {
            insert(node.tag_name().name(), Property::Element(node))?;
        }
    }
    Ok(properties)
}

fn xmp(text: &str, classification: InputClassification) -> Result<ImportedPreset, String> {
    // Bound attributes and namespaces in addition to XML nodes. Never resolve DTDs.
    if text.matches('=').count() > 8192 || text.matches("xmlns").count() > 256 {
        return Err("XMP complexity limit exceeded.".into());
    }
    let doc = Document::parse_with_options(
        text,
        ParsingOptions {
            allow_dtd: false,
            nodes_limit: 8192,
            ..Default::default()
        },
    )
    .map_err(|e| format!("Malformed or unsupported XMP at {}.", e.pos()))?;
    let mut fields = global_properties(&doc)?;
    if let Some(kind) = fields.remove("PresetType")
        && !kind.scalar("PresetType")?.eq_ignore_ascii_case("Normal")
    {
        return Err("Only normal XMP develop presets and sidecars are supported. Profiles and adaptive presets cannot be imported.".into());
    }
    let mut out = ImportedPreset::new(
        "xmp",
        "Camera Raw settings are approximate. Review the result in LumaSway before applying.",
    );
    // Process-version 2012 controls replace their legacy counterparts. Never
    // apply both, even when an old sidecar retains the original values.
    for (new, old) in [
        ("Exposure2012", "Exposure"),
        ("Contrast2012", "Contrast"),
        ("Clarity2012", "Clarity"),
        ("PostCropVignetteAmount", "VignetteAmount"),
        ("ToneCurvePV2012", "ToneCurve"),
        ("ToneCurvePV2012Red", "ToneCurveRed"),
        ("ToneCurvePV2012Green", "ToneCurveGreen"),
        ("ToneCurvePV2012Blue", "ToneCurveBlue"),
    ] {
        if fields.contains_key(new) && fields.remove(old).is_some() {
            out.skipped.push(old.into());
        }
    }
    if let Some(gray) = fields.remove("ConvertToGrayscale") {
        match gray
            .scalar("ConvertToGrayscale")?
            .to_ascii_lowercase()
            .as_str()
        {
            "true" | "1" => {
                if fields.remove("Saturation").is_some() {
                    out.skipped.push("Saturation".into());
                }
                out.set("color.saturation", json!(-100))?;
                out.warnings.push(
                    "Monochrome uses desaturation. Custom grayscale mixing is unavailable.".into(),
                );
            }
            "false" | "0" => {}
            _ => return Err("Invalid ConvertToGrayscale flag.".into()),
        }
    }
    for (&key, &value) in &fields {
        match key {
            "Version" | "ProcessVersion" | "HasSettings" | "UUID" | "Name" | "ShortName"
            | "SortName" | "Group" | "Description" | "Copyright" | "ContactInfo"
            | "RawFileName" | "Cluster" => continue,
            "CameraModelRestriction" if matches!(value.scalar(key), Ok("")) => continue,
            "RequiresRGBTables"
                if value
                    .scalar(key)
                    .is_ok_and(|s| s.eq_ignore_ascii_case("false")) =>
            {
                continue;
            }
            "ToneCurveName" | "ToneCurveName2012"
                if fields.contains_key("ToneCurve") || fields.contains_key("ToneCurvePV2012") =>
            {
                continue;
            }
            _ if key.starts_with("Supports") => continue,
            _ => {}
        }
        let curve = match key {
            "ToneCurvePV2012" | "ToneCurve" => Some("curve.master"),
            "ToneCurvePV2012Red" | "ToneCurveRed" => Some("curve.red"),
            "ToneCurvePV2012Green" | "ToneCurveGreen" => Some("curve.green"),
            "ToneCurvePV2012Blue" | "ToneCurveBlue" => Some("curve.blue"),
            _ => None,
        };
        if let Some(id) = curve {
            out.set(id, json!(value.curve(key)?))?;
        } else if let Some(id) = xmp_control(key) {
            out.number(key, &id, value.scalar(key)?, classification)?;
        } else {
            out.skipped.push(key.into());
        }
    }
    if out.skipped.iter().any(|key| {
        key.contains("Mask") || key.ends_with("BasedCorrections") || key.starts_with("Local")
    }) {
        out.warnings
            .push("Local adjustments and embedded masks were skipped.".into());
    }
    if out
        .skipped
        .iter()
        .any(|key| key.contains("Profile") || key == "Look" || key.contains("Table"))
    {
        out.warnings
            .push("Referenced profiles and embedded looks were skipped.".into());
    }
    out.finish()
}

fn xmp_control(key: &str) -> Option<String> {
    let id = match key {
        "Exposure2012" | "Exposure" => "light.exposure",
        "Contrast2012" | "Contrast" => "light.contrast",
        "Highlights2012" => "light.highlights",
        "Shadows2012" => "light.shadows",
        "Whites2012" => "light.whites",
        "Blacks2012" => "light.blacks",
        "Dehaze" => "light.dehaze",
        "Vibrance" => "color.vibrance",
        "Saturation" => "color.saturation",
        "Temperature" => "wb.kelvin",
        "Tint" => "wb.tint",
        "IncrementalTemperature" => "color.warmth",
        "IncrementalTint" => "color.tint",
        "Clarity2012" | "Clarity" => "detail.clarity",
        "Texture" => "detail.texture",
        "Sharpness" => "detail.sharpness",
        "LuminanceSmoothing" => "detail.denoise",
        "GrainAmount" => "effects.grain",
        "LensManualDistortionAmount" => "lens.distortion",
        "PerspectiveHorizontal" => "lens.horizontal",
        "PerspectiveVertical" => "lens.vertical",
        "PostCropVignetteAmount" | "VignetteAmount" => "effects.vignette",
        "SplitToningShadowHue" => "grading.shadows.hue",
        "SplitToningShadowSaturation" => "grading.shadows.sat",
        "SplitToningHighlightHue" => "grading.highlights.hue",
        "SplitToningHighlightSaturation" => "grading.highlights.sat",
        "ColorGradeMidtoneHue" => "grading.midtones.hue",
        "ColorGradeMidtoneSat" => "grading.midtones.sat",
        "SplitToningBalance" => "grading.balance",
        _ => {
            let (axis, color) = key.split_once("Adjustment")?;
            let suffix = match axis {
                "Hue" => "hue",
                "Saturation" => "sat",
                "Luminance" => "lum",
                _ => return None,
            };
            if !matches!(
                color,
                "Red" | "Orange" | "Yellow" | "Green" | "Aqua" | "Blue" | "Purple" | "Magenta"
            ) {
                return None;
            }
            return Some(format!("hsl.{}.{suffix}", color.to_ascii_lowercase()));
        }
    };
    Some(id.into())
}

// ACV words are big endian, and pairs are stored as output then input.
fn word(bytes: &mut &[u8]) -> Result<u16, String> {
    let (pair, rest) = bytes
        .split_first_chunk::<2>()
        .ok_or("Truncated ACV curve")?;
    *bytes = rest;
    Ok(u16::from_be_bytes(*pair))
}

fn acv_curve(bytes: &mut &[u8]) -> Result<Vec<[f64; 2]>, String> {
    let count = word(bytes)?;
    if !(2..=19).contains(&count) {
        return Err("ACV curves require 2–19 points.".into());
    }
    let mut points = Vec::new();
    let mut previous = None;
    for _ in 0..count {
        let y = word(bytes)?;
        let x = word(bytes)?;
        if x > 255 || y > 255 || previous.is_some_and(|last| x <= last) {
            return Err("Invalid or unordered ACV curve points.".into());
        }
        points.push([x as f64 / 255.0, y as f64 / 255.0]);
        previous = Some(x);
    }
    Ok(points)
}

fn acv(mut bytes: &[u8]) -> Result<ImportedPreset, String> {
    let version = word(&mut bytes)?;
    let header = word(&mut bytes)?;
    let channels: Vec<u16> = match version {
        1 => (0..16).filter(|i| header & (1 << i) != 0).collect(),
        4 if (1..=19).contains(&header) => (0..header).collect(),
        _ => return Err("Unsupported ACV version or channel count.".into()),
    };
    let mut curves = BTreeMap::new();
    for index in channels {
        curves.insert(index, acv_curve(&mut bytes)?);
    }
    if version == 1
        && let Some(extra) = bytes.strip_prefix(b"Crv ")
    {
        bytes = extra;
        if word(&mut bytes)? != 4 || word(&mut bytes)? != 0 {
            return Err("Invalid extended ACV header.".into());
        }
        let count = word(&mut bytes)?;
        if count > 19 {
            return Err("Invalid extended ACV channel count.".into());
        }
        let mut indexed = BTreeMap::new();
        for _ in 0..count {
            let index = word(&mut bytes)?;
            if index >= 19 || indexed.insert(index, acv_curve(&mut bytes)?).is_some() {
                return Err("Invalid extended ACV channel index.".into());
            }
        }
        curves.extend(indexed);
    }
    if !bytes.is_empty() {
        return Err("Unexpected data after ACV curves.".into());
    }
    let mut out = ImportedPreset::new(
        "acv",
        "Curves use composite RGB channel order and LumaSway interpolation.",
    );
    for (index, points) in curves {
        if let Some(id) = CURVES.get(index as usize) {
            out.set(id, json!(points))?;
        } else {
            out.skipped.push(format!("ACV channel {index}"));
        }
    }
    out.finish()
}

/// PP3 tools reuse key names. Never treat a local block as global settings.
fn pp3(text: &str, classification: InputClassification) -> Result<ImportedPreset, String> {
    let mut out = ImportedPreset::new(
        "pp3",
        "Global approximations. Point interpolation, channel mixing and RawTherapee processing order differ.",
    );
    let mut sections = BTreeMap::new();
    let mut section = "";
    let mut headers = 0;
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(['#', ';']) {
            continue;
        }
        if let Some(header) = line.strip_prefix('[').and_then(|s| s.strip_suffix(']')) {
            section = header.trim();
            headers += 1;
            if section.is_empty() || section.len() > 96 || headers > 512 {
                return Err("Invalid PP3 section or section limit exceeded.".into());
            }
            match section {
                "Exposure" | "Luminance Curve" | "Black & White" | "RGB Curves" => {
                    if sections.insert(section, BTreeMap::new()).is_some() {
                        return Err("Duplicate PP3 section.".into());
                    }
                }
                "Version" => {}
                _ => out.skipped.push(format!("[{section}]")),
            }
            continue;
        }
        let (key, value) = line.split_once('=').ok_or("Invalid PP3 setting.")?;
        if section.is_empty() {
            return Err("PP3 setting outside a section.".into());
        }
        if let Some(fields) = sections.get_mut(section)
            && (key.len() > 96
                || fields.len() >= 256
                || fields.insert(key.trim(), value.trim()).is_some())
        {
            return Err("Invalid, duplicate or excessive PP3 fields.".into());
        }
    }
    for (name, fields) in &mut sections {
        if let Some(enabled) = fields.remove("Enabled") {
            match enabled.to_ascii_lowercase().as_str() {
                "true" | "1" => {
                    fields.insert("Enabled", "true");
                }
                "false" | "0" => {
                    fields.clear();
                    out.skipped.push(format!("[{name}]"));
                }
                _ => return Err("Invalid PP3 Enabled flag.".into()),
            }
        }
    }
    let mono = sections
        .get("Black & White")
        .is_some_and(|bw| bw.contains_key("Enabled"));
    if mono {
        out.set("color.saturation", json!(-100))?;
    }
    let mut master = false;
    for (name, fields) in sections {
        let mode = fields.get("CurveMode").copied().unwrap_or("Standard");
        let luma_mode = fields
            .get("LumaMode")
            .is_some_and(|v| !v.eq_ignore_ascii_case("false") && *v != "0");
        for (key, value) in fields {
            match (name, key) {
                (_, "Enabled") => {}
                ("Exposure", "Compensation") => {
                    out.number(key, "light.exposure", value, classification)?
                }
                ("Exposure", "Contrast") => {
                    out.number(key, "light.contrast", value, classification)?
                }
                ("Exposure", "Saturation") if !mono => {
                    out.number(key, "color.saturation", value, classification)?
                }
                ("Exposure", "CurveMode") if mode == "Standard" => {}
                ("Exposure", "Curve")
                    if matches!(mode, "Standard" | "FilmLike" | "SatAndValueBlending") =>
                {
                    master = pp3_curve(&mut out, key, "curve.master", value)?;
                    if master && mode != "Standard" {
                        out.warnings.push(format!(
                            "{mode} points mapped to master. Color mixing is skipped."
                        ));
                    }
                }
                ("Luminance Curve", "LCurve") if !master => {
                    if pp3_curve(&mut out, key, "curve.master", value)? {
                        out.warnings
                            .push("Lab lightness approximated by the master curve.".into());
                    }
                }
                ("RGB Curves", "rCurve" | "gCurve" | "bCurve") if !luma_mode => {
                    let id = match key {
                        "rCurve" => "curve.red",
                        "gCurve" => "curve.green",
                        _ => "curve.blue",
                    };
                    pp3_curve(&mut out, key, id, value)?;
                }
                ("RGB Curves", "LumaMode") if !luma_mode => {}
                _ => out.skipped.push(if name == "Exposure" {
                    key.into()
                } else {
                    format!("{name}.{key}")
                }),
            }
        }
    }
    out.finish()
}

fn pp3_curve(out: &mut ImportedPreset, key: &str, id: &str, value: &str) -> Result<bool, String> {
    let mut values = value.trim_end_matches(';').split(';');
    match values.next() {
        Some("0") if values.next().is_none() => out.set(id, json!([[0, 0], [1, 1]]))?,
        Some("1" | "3" | "4") => {
            let mut points = Vec::new();
            while let Some(x) = values.next() {
                let y = values.next().ok_or("Missing PP3 curve coordinate.")?;
                if points.len() >= MAX_CURVE_POINTS {
                    return Err("Too many PP3 curve points.".into());
                }
                points.push([finite_number(x, key)?, finite_number(y, key)?]);
            }
            out.set(id, json!(points))?;
        }
        _ => {
            out.skipped.push(key.into());
            return Ok(false);
        }
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::InputClassification::{EmbeddedPreview, MosaicRaw, Raster};
    use super::*;
    use crate::{EditPlan, EditRecipe, SCHEMA_VERSION, apply_plan_with_strength};

    fn xmp_bytes(attributes: &str, content: &str) -> Vec<u8> {
        format!(
            r#"<?xpacket begin=""?>
            <x:xmpmeta xmlns:x="adobe:ns:meta/">
              <r:RDF xmlns:r="{RDF}">
                <r:Description r:about="" xmlns:c="{CRS}" {attributes}>
                    {content}
                </r:Description>
              </r:RDF>
            </x:xmpmeta><?xpacket end="w"?>"#
        )
        .into_bytes()
    }

    fn apply(preset: &ImportedPreset, class: InputClassification, strength: f64) -> EditRecipe {
        let plan = EditPlan {
            schema_version: SCHEMA_VERSION,
            asset_id: "test".into(),
            base_revision: 0,
            request_id: "import".into(),
            summary: None,
            intent_understanding: None,
            operations: preset.operations.clone(),
        };
        apply_plan_with_strength(&EditRecipe::default(), &plan, class, &[], strength)
            .unwrap()
            .0
    }

    #[test]
    fn lens_xmp_import_validates_manual_calibration_and_skips_external_profiles() {
        let bytes = xmp_bytes(
            r#"c:LensManualDistortionAmount="42" c:PerspectiveVertical="-24"
               c:PerspectiveHorizontal="8" c:LensProfileName="not loaded""#,
            "",
        );
        let result = parse_preset(&bytes, ".xmp", Raster).unwrap();
        let lens = apply(&result, Raster, 0.5).lens;
        assert_eq!(
            (lens.distortion, lens.vertical, lens.horizontal),
            (21.0, -12.0, 4.0)
        );
        assert_eq!(result.skipped, ["LensProfileName"]);
        for value in ["500", "NaN", "-101"] {
            let invalid = xmp_bytes(&format!(r#"c:LensManualDistortionAmount="{value}""#), "");
            assert!(parse_preset(&invalid, "xmp", MosaicRaw).is_err());
        }
    }

    #[test]
    fn imports_global_xmp_with_real_namespaces_and_skips_mask_and_profile_payloads() {
        let bytes = xmp_bytes(
            r#"c:PresetType="Normal" c:Exposure2012="+0.50" c:Exposure="4" c:CameraProfile="private-profile"
               c:HueAdjustmentBlue="-10" c:SaturationAdjustmentOrange="+4" c:ColorGradeMidtoneHue="100"
               xmlns:crs="urn:unrelated" crs:Saturation="-90""#,
            r#"<c:LuminanceAdjustmentAqua>+16</c:LuminanceAdjustmentAqua>
               <c:SplitToningShadowSaturation>12</c:SplitToningShadowSaturation>
               <c:ToneCurvePV2012Red>
                 <r:Seq><r:li>0, 12</r:li><r:li>128, 147</r:li><r:li>255,255</r:li></r:Seq>
               </c:ToneCurvePV2012Red>
               <c:MaskGroupBasedCorrections><r:Seq><r:li c:Exposure2012="3">
                 <r:Description c:Contrast2012="-60"/>
               </r:li></r:Seq></c:MaskGroupBasedCorrections>
               <c:Look><r:Description c:Texture="95"/></c:Look>"#,
        );
        let result = parse_preset(&bytes, ".XMP", Raster).unwrap();
        assert_eq!(result.format, "xmp");
        assert_eq!(
            result.skipped,
            [
                "CameraProfile",
                "Exposure",
                "Look",
                "MaskGroupBasedCorrections"
            ]
        );
        assert!(
            !serde_json::to_string(&result)
                .unwrap()
                .contains("private-profile")
        );
        assert_eq!(result.operations.len(), 7);
        let full = apply(&result, Raster, 1.0);
        assert_eq!(full.light_exposure, 0.5);
        assert_eq!(full.hsl.blue.hue, -10.0);
        assert_eq!(full.hsl.orange.sat, 4.0);
        assert_eq!(full.hsl.aqua.lum, 16.0);
        assert_eq!(full.grading.midtones.hue, 100.0);
        assert_eq!(full.grading.shadows.sat, 12.0);
        assert_eq!(full.curve_red[1], [128.0 / 255.0, 147.0 / 255.0]);
        assert_eq!(apply(&result, Raster, 0.5).light_exposure, 0.25);
    }

    #[test]
    fn white_balance_obeys_input_type_and_destination_ranges() {
        let bytes = xmp_bytes(
            r#"c:Temperature="6700" c:Tint="-4" c:IncrementalTemperature="+5"
            c:IncrementalTint="-2" c:Sharpness="130""#,
            "",
        );
        let raw = parse_preset(&bytes, "xmp", MosaicRaw).unwrap();
        assert_eq!(
            raw.skipped,
            ["IncrementalTemperature", "IncrementalTint", "Sharpness"]
        );
        let raw_recipe = apply(&raw, MosaicRaw, 1.0);
        assert_eq!(raw_recipe.wb_kelvin, Some(6700.0));
        assert_eq!(raw_recipe.wb_tint, Some(-4.0));
        for class in [Raster, EmbeddedPreview] {
            let p = parse_preset(&bytes, "xmp", class).unwrap();
            assert_eq!(p.skipped, ["Sharpness", "Temperature", "Tint"]);
            let recipe = apply(&p, class, 1.0);
            assert_eq!(recipe.color_warmth, 5.0);
            assert_eq!(recipe.color_tint, -2.0);
            assert_eq!(recipe.wb_kelvin, None);
        }
    }

    #[test]
    fn unsupported_or_malformed_xmp_never_produces_a_plan() {
        for bytes in [
            xmp_bytes(
                "",
                r#"<c:MaskGroupBasedCorrections><r:Seq><r:li c:Exposure2012="4"/></r:Seq></c:MaskGroupBasedCorrections>"#,
            ),
            xmp_bytes("", r#"<c:Look><r:Description c:Saturation="40"/></c:Look>"#),
            xmp_bytes(r#"c:PresetType="Look" c:Saturation="-100""#, ""),
            xmp_bytes(r#"c:Exposure2012="NaN""#, ""),
            xmp_bytes(r#"c:Temperature="5000""#, ""),
            xmp_bytes(r#"c:Dehaze="15""#, "<c:Dehaze>3</c:Dehaze>"),
            xmp_bytes(
                "",
                "<c:ToneCurvePV2012><r:Seq><r:li>34,4</r:li><r:li>34,7</r:li></r:Seq></c:ToneCurvePV2012>",
            ),
            xmp_bytes(
                "",
                r#"<c:Texture><r:Description c:Exposure2012="2"/></c:Texture>"#,
            ),
            [
                b"<!DOCTYPE a [<!ENTITY bad '45'>]>".to_vec(),
                xmp_bytes(r#"c:Vibrance="&bad;""#, ""),
            ]
            .concat(),
            vec![b' '; MAX_PRESET_BYTES + 1],
        ] {
            assert!(parse_preset(&bytes, "xmp", Raster).is_err());
        }
    }

    fn binary(words: &[u16]) -> Vec<u8> {
        words.iter().flat_map(|v| v.to_be_bytes()).collect()
    }

    #[test]
    fn acv_v4_channel_order_coordinates_and_truncation() {
        let mut bytes = binary(&[4, 5]);
        for i in 1..=5 {
            bytes.extend(binary(&[2, 10 * i, 0, 250, 255]));
        }
        let p = parse_preset(&bytes, "acv", Raster).unwrap();
        assert_eq!(p.skipped, ["ACV channel 4"]);
        let r = apply(&p, Raster, 1.0);
        assert_eq!(r.curve_master[0], [0., 10. / 255.]);
        assert_eq!(r.curve_red[0], [0., 20. / 255.]);
        assert_eq!(r.curve_green[0], [0., 30. / 255.]);
        assert_eq!(r.curve_blue[0], [0., 40. / 255.]);
        for n in 0..bytes.len() {
            assert!(parse_preset(&bytes[..n], "acv", Raster).is_err());
        }
        bytes.push(0);
        assert!(parse_preset(&bytes, "acv", Raster).is_err());
        assert!(parse_preset(&binary(&[4, 1, 2, 0, 0, 255, 256]), "acv", Raster).is_err());
    }

    #[test]
    fn acv_v1_bitmap_and_indexed_extension() {
        let mut bytes = binary(&[1, 4, 2, 33, 0, 255, 255]);
        bytes.extend(b"Crv ");
        bytes.extend(binary(&[4, 0, 1, 3, 2, 0, 0, 200, 255]));
        let p = parse_preset(&bytes, "ACV", Raster).unwrap();
        assert_eq!(p.operations.len(), 2);
        let r = apply(&p, Raster, 1.0);
        assert_eq!(r.curve_green[0], [0., 33. / 255.]);
        assert_eq!(r.curve_blue[1], [1., 200. / 255.]);
    }

    #[test]
    fn pp3_uses_one_master_curve_and_respects_disabled_sections() {
        let p = parse_preset(b"[Exposure]\nSaturation=33\nCurveMode=FilmLike\nCurve=1;0;0;0.5;0.7;1;1;\n[Black & White]\nEnabled=true\n[Luminance Curve]\nLCurve=0;\n[RGB Curves]\nLumaMode=false\nrCurve=3;0;0;1;0.9;", "pp3", Raster).unwrap();
        let recipe = apply(&p, Raster, 1.);
        assert_eq!(recipe.color_saturation, -100.);
        assert_eq!(recipe.curve_red[1], [1., 0.9]);
        assert_eq!(recipe.curve_master[1], [0.5, 0.7]);
        assert!(p.skipped.contains(&"Luminance Curve.LCurve".to_owned()));
        let p = parse_preset(b"[Luminance Curve]\nLCurve=3;0;0;1;0.8;\n[RGB Curves]\nEnabled=false\nrCurve=0;", "pp3", Raster).unwrap();
        assert_eq!(apply(&p, Raster, 1.).curve_master[1], [1., 0.8]);
        assert_eq!(p.operations.len(), 1);
        assert!(parse_preset(b"[RGB Curves]\nLumaMode=true\ngCurve=0;", "pp3", Raster).is_err());
    }

    #[test]
    fn pp3_sections_are_isolated_and_ignore_file_references() {
        let text = b"[Exposure]\nCompensation=-0.25\nContrast=14\nSaturation=-8\nCurveMode=Standard\nCurve=4;0;0;0.5;0.55;1;1;\n[Locallab]\nContrast=-37\n[Film Simulation]\nClutFilename=/private/Foo.png";
        let p = parse_preset(text, "pp3", Raster).unwrap();
        assert_eq!(p.skipped, ["[Film Simulation]", "[Locallab]"]);
        let r = apply(&p, Raster, 1.0);
        assert_eq!(r.light_exposure, -0.25);
        assert_eq!(r.light_contrast, 14.0);
        assert_eq!(r.color_saturation, -8.0);
        assert_eq!(r.curve_master[1], [0.5, 0.55]);
        assert!(parse_preset(b"[Exposure]\nCurve=1;0;0;1;", "pp3", Raster).is_err());
        assert!(parse_preset(b"[Locallab]\nContrast=10", "pp3", Raster).is_err());
        assert!(parse_preset(b"[Exposure]\nEnabled=false\nContrast=5", "pp3", Raster).is_err());
        assert!(parse_preset(b"[Exposure]\nContrast=2\nContrast=3", "pp3", Raster).is_err());
    }
}
