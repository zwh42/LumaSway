//! Independent reader for the community .rrpreset interchange format.
//! See ThirdParty/UPSTREAM.lock.json. No external LUT, mask or path is resolved.
use super::{ImportedPreset, InputClassification, MAX_CURVE_POINTS, Value, json};
use serde_json::Map;

type Object = Map<String, Value>;

fn scalar(value: &Value) -> Result<f64, String> {
    value
        .as_f64()
        .filter(|v| v.is_finite())
        .ok_or_else(|| "Expected a finite RapidRAW number.".into())
}

fn group<'a>(obj: &'a Object, key: &str) -> Result<Option<&'a Object>, String> {
    obj.get(key)
        .map(|v| {
            v.as_object()
                .ok_or_else(|| format!("Invalid RapidRAW group {key}"))
        })
        .transpose()
}

pub(super) fn parse(text: &str, class: InputClassification) -> Result<ImportedPreset, String> {
    let doc: Value = serde_json::from_str(text).map_err(|_| "Invalid RapidRAW JSON.")?;
    let [entry] = doc["presets"]
        .as_array()
        .ok_or("Missing RapidRAW presets.")?
        .as_slice()
    else {
        return Err("Select individual .rrpreset files with one look each.".into());
    };
    let preset = &entry["preset"];
    let a = preset["adjustments"]
        .as_object()
        .ok_or("Missing RapidRAW adjustments.")?;
    let mut out = ImportedPreset::new(
        "rrpreset",
        "Approximate global edits only. Color response, detail and curve interpolation differ from RapidRAW.",
    );
    out.creator = doc["creator"]
        .as_str()
        .map(str::trim)
        .filter(|s| !s.is_empty() && s.chars().count() <= 96 && !s.chars().any(char::is_control))
        .map(str::to_owned);
    for key in ["includeMasks", "includeCropTransform"] {
        if preset[key] == true {
            out.skipped.push(key.into());
        }
    }
    // Older exports use brightness alone. Don't double-count it in newer files.
    for (key, value) in a {
        let id = match key.as_str() {
            "exposure" => "light.exposure",
            "brightness" if !a.contains_key("exposure") => "light.exposure",
            "contrast" => "light.contrast",
            "highlights" => "light.highlights",
            "shadows" => "light.shadows",
            "whites" => "light.whites",
            "blacks" => "light.blacks",
            "dehaze" => "light.dehaze",
            "temperature" => "color.warmth",
            "tint" => "color.tint",
            "vibrance" => "color.vibrance",
            "saturation" => "color.saturation",
            "clarity" => "detail.clarity",
            "structure" => "detail.texture",
            "sharpness" => "detail.sharpness",
            "lumaNoiseReduction" => "detail.denoise",
            "vignetteAmount" => "effects.vignette",
            "grainAmount" => "effects.grain",
            "colorGrading" | "curves" | "hsl" | "sectionVisibility" | "showClipping"
            | "curveMode" | "pointCurves" | "parametricCurve" => continue,
            "toneMapper" if value == "basic" => continue,
            "filmBaseColor" | "lutIntensity" => continue,
            _ => {
                if !value.is_null() && value != false && value.as_f64() != Some(0.) {
                    // Never echo arbitrary user-controlled field names or values.
                    let label = match key.as_str() {
                        "lutName" | "lutData" | "lutPath" | "lutSize" => "LUT",
                        "grainRoughness" | "grainSize"
                            if a.get("grainAmount").and_then(Value::as_f64) == Some(0.) =>
                        {
                            continue;
                        }
                        "vignetteMidpoint" | "vignetteRoundness" | "vignetteFeather"
                            if a.get("vignetteAmount").and_then(Value::as_f64) == Some(0.) =>
                        {
                            continue;
                        }
                        "colorCalibration"
                        | "colorNoiseReduction"
                        | "brightness"
                        | "toneMapper"
                        | "grainRoughness"
                        | "grainSize"
                        | "vignetteMidpoint"
                        | "vignetteRoundness"
                        | "vignetteFeather"
                        | "sharpnessThreshold"
                        | "halationAmount"
                        | "glowAmount"
                        | "flareAmount" => key,
                        _ => "other",
                    };
                    out.skipped.push(label.into());
                }
                continue;
            }
        };
        out.number(key, id, &scalar(value)?.to_string(), class)?;
    }
    if let Some(hsl) = group(a, "hsl")? {
        for color in [
            "red", "orange", "yellow", "green", "aqua", "blue", "purple", "magenta",
        ] {
            let Some(band) = group(hsl, &format!("{color}s"))? else {
                continue;
            };
            for (src, suffix) in [("hue", "hue"), ("saturation", "sat"), ("luminance", "lum")] {
                if let Some(v) = band.get(src) {
                    let id = format!("hsl.{color}.{suffix}");
                    out.number(&id, &id, &scalar(v)?.to_string(), class)?;
                }
            }
        }
    }
    if let Some(grading) = group(a, "colorGrading")? {
        for band in ["shadows", "midtones", "highlights"] {
            let Some(g) = group(grading, band)? else {
                continue;
            };
            for (long, short, suffix) in [("hue", "h", "hue"), ("saturation", "s", "sat")] {
                if let Some(v) = g.get(long).or_else(|| g.get(short)) {
                    let id = format!("grading.{band}.{suffix}");
                    out.number(&id, &id, &scalar(v)?.to_string(), class)?;
                }
            }
            if g.get("luminance")
                .or_else(|| g.get("lum"))
                .is_some_and(|v| v.as_f64() != Some(0.))
            {
                out.skipped.push(format!("grading.{band}.luminance"));
            }
        }
        if let Some(v) = grading.get("balance") {
            out.number("balance", "grading.balance", &scalar(v)?.to_string(), class)?;
        }
        for key in ["global", "blending"] {
            if grading.contains_key(key) {
                out.skipped.push(format!("grading.{key}"));
            }
        }
    }
    if let Some(curves) = group(a, "curves")? {
        for (channel, id) in ["luma", "red", "green", "blue"]
            .into_iter()
            .zip(super::CURVES)
        {
            let Some(curve) = curves.get(channel) else {
                continue;
            };
            let pts = curve
                .as_array()
                .filter(|p| (2..=MAX_CURVE_POINTS).contains(&p.len()))
                .ok_or("Invalid RapidRAW curve size.")?;
            let mut points = Vec::with_capacity(pts.len());
            for p in pts {
                points.push([scalar(&p["x"])? / 255., scalar(&p["y"])? / 255.]);
            }
            out.set(id, json!(points))?;
        }
    }
    out.finish()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::import_preset::parse_preset;

    #[test]
    fn maps_only_global_edits_and_credits_the_creator() {
        let input = json!({"creator":"Test creator","presets":[{"preset":{"includeMasks":true,
          "adjustments":{"exposure":0.35,"brightness":0.5,"lutPath":"/private/unused",
          "hsl":{"blues":{"luminance":-18}},"colorGrading":{"shadows":{"h":110,"hue":200,"s":7}},
          "curves":{"red":[{"x":0,"y":0},{"x":255,"y":204}]}}}}]});
        let p = parse_preset(
            input.to_string().as_bytes(),
            ".RRPreset",
            InputClassification::Raster,
        )
        .unwrap();
        assert_eq!(p.creator.as_deref(), Some("Test creator"));
        let data = json!(p);
        let value = |name: &str| {
            data["operations"]
                .as_array()
                .unwrap()
                .iter()
                .find(|op| op["id"] == name)
                .unwrap()["value"]
                .clone()
        };
        assert_eq!(value("light.exposure"), 0.35);
        assert_eq!(value("hsl.blue.lum"), -18.);
        assert_eq!(value("grading.shadows.hue"), 200.);
        assert_eq!(value("grading.shadows.sat"), 7.);
        assert_eq!(value("curve.red")[1][1], 0.8);
        assert!(p.skipped.iter().any(|s| s == "LUT"));
        assert!(!data.to_string().contains("private"));
    }

    #[test]
    fn rejects_invalid_or_ambiguous_inputs() {
        for a in [
            json!({"lutPath":"test"}),
            json!({"exposure":"1"}),
            json!({"curves":{"blue":[{"x":2,"y":0},{"x":2,"y":10}]}}),
        ] {
            let doc = json!({"presets":[{"preset":{"adjustments":a}}]});
            assert!(parse(&doc.to_string(), InputClassification::Raster).is_err());
        }
        assert!(parse(r#"{"presets":[{},{}]}"#, InputClassification::Raster).is_err());
    }
}
