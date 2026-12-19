//! The complete catalog-only tool surface. Only embedded data and inline
//! text are available here, with no project, file, provider or auth context.

use lumasway_ai::tutorial::{MAX_TUTORIAL_BYTES, parse_tutorial};
use lumasway_contract::{InputClassification, control_catalog, smart_presets};
use serde::Deserialize;
use serde_json::{Value, json};

pub(super) fn definitions() -> Vec<Value> {
    let annotations = json!({"readOnlyHint": true, "openWorldHint": false});
    let empty = json!({"type": "object", "properties": {}, "additionalProperties": false});
    vec![
        json!({
            "name": "list_controls",
            "description": "List all editable LumaSway controls with bilingual Basic/Pro labels, ranges, units, and applicability.",
            "annotations": annotations,
            "inputSchema": empty
        }),
        json!({
            "name": "list_presets",
            "description": "List built-in presets with bilingual names, tags, editable operations and reviewable photography task prompts.",
            "annotations": annotations,
            "inputSchema": empty
        }),
        json!({
            "name": "parse_tutorial",
            "description": "Extract editable absolute slider targets, reasons and warnings from inline Chinese or English instructions (up to 16 KiB UTF-8). Offline, no files or project required.",
            "annotations": annotations,
            "inputSchema": {
                "type": "object",
                "required": ["text"],
                "properties": {
                    "text": {"type": "string", "minLength": 1, "maxLength": MAX_TUTORIAL_BYTES},
                    "raw": {"type": "boolean", "default": false, "description": "Target a RAW photo instead of a raster image."},
                    "lang": {"type": "string", "enum": ["en", "zh"], "default": "en"}
                },
                "additionalProperties": false
            }
        }),
    ]
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "lowercase")]
enum Language {
    #[default]
    En,
    Zh,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Tutorial<'a> {
    text: &'a str,
    #[serde(default)]
    raw: bool,
    #[serde(default)]
    lang: Language,
}

fn tutorial(args: &Value) -> Result<Value, String> {
    let input = Tutorial::deserialize(args)
        .map_err(|_| "Expected inline text, optional raw (boolean) and lang (en or zh)")?;
    let class = if input.raw {
        InputClassification::MosaicRaw
    } else {
        InputClassification::Raster
    };
    let zh = matches!(input.lang, Language::Zh);
    Ok(json!(parse_tutorial(input.text, class, zh)?))
}

/// Only names explicitly handled here are callable in catalog-only mode.
pub(super) fn call(name: &str, args: &Value) -> Option<Result<Value, String>> {
    Some(match name {
        "list_controls" | "list_presets" if !args.as_object().is_some_and(|a| a.is_empty()) => {
            Err("This tool accepts no arguments".into())
        }
        "list_controls" => Ok(json!({"controls": control_catalog()})),
        "list_presets" => Ok(json!({"presets": smart_presets(), "photoSkills": lumasway_contract::photo_skills()})),
        "parse_tutorial" if args.is_object() => tutorial(args),
        "parse_tutorial" => Err("Expected an object containing inline tutorial text".into()),
        _ => return None,
    })
}
