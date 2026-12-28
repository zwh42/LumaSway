//! Hand-written stdio JSON-RPC 2.0 MCP server (`lumasway mcp`).
//!
//! Protocol messages are newline-delimited JSON on `stdout`; diagnostics go to `stderr`.
//! Zero async runtime or C dependencies, matching LightCraft's clean-room stdio pattern.

mod catalog;

use crate::compare::{analyze_photo, compare_grading};
use crate::{CliErr, imports, learn};
use lumasway_color::TargetColorSpace;
use lumasway_contract::{EditPlan, find_preset, validate_plan};
use lumasway_imaging::{
    BatchCopyRequest, CullDecision, ExportOptions, GroupingOptions, GroupingPreset,
    ImportLayout, ImportScope, IngestCatalog, RenderOptions, ScanOptions, analyze_image,
    execute_batch_copy, refresh_catalog_review, regroup_catalog,
    scan_and_group_directory,
};
use lumasway_store::ProjectStore;
use serde::de::DeserializeOwned;
use serde_json::{Value, json};
use std::io::{self, BufRead, Read, Write};
use std::path::Path;

const SUPPORTED_VERSIONS: &[&str] = &["2025-06-18", "2025-03-26", "2024-11-05"];
// Enough for a 16 KiB inline tutorial even if every byte is JSON-escaped.
// The full server handles larger requests such as photo collection manifests.
const CATALOG_FRAME_LIMIT: usize = 128 * 1024;

pub fn run_stdio_server(catalog_only: bool) -> io::Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    let mut input = stdin.lock();
    let mut frame = Vec::new();
    let limit = if catalog_only { CATALOG_FRAME_LIMIT as u64 + 2 } else { u64::MAX };
    loop {
        frame.clear();
        if (&mut input).take(limit).read_until(b'\n', &mut frame)? == 0 {
            break;
        }
        let line = frame.strip_suffix(b"\n").unwrap_or(&frame);
        let line = line.strip_suffix(b"\r").unwrap_or(line);
        if catalog_only && line.len() > CATALOG_FRAME_LIMIT {
            // Discard the whole line so the remainder cannot start a second request.
            if !frame.ends_with(b"\n") {
                input.skip_until(b'\n')?;
            }
            let err = json!({
                "jsonrpc": "2.0", "id": Value::Null,
                "error": {"code": -32600, "message": "Catalog request exceeds 128 KiB"}
            });
            writeln!(out, "{err}")?;
            out.flush()?;
            continue;
        }
        if line.iter().all(u8::is_ascii_whitespace) {
            continue;
        }
        let req: Value = match serde_json::from_slice(line) {
            Ok(v) => v,
            Err(e) => {
                let err = json!({
                    "jsonrpc": "2.0",
                    "id": Value::Null,
                    "error": {"code": -32700, "message": format!("Parse error: {e}")}
                });
                writeln!(out, "{err}")?;
                out.flush()?;
                continue;
            }
        };

        if let Some(resp) = handle_jsonrpc_message(&req, catalog_only) {
            writeln!(out, "{resp}")?;
            out.flush()?;
        }
    }
    Ok(())
}

fn handle_jsonrpc_message(req: &Value, catalog_only: bool) -> Option<Value> {
    let id = req.get("id").cloned();
    let method = req.get("method").and_then(|v| v.as_str()).unwrap_or("");
    let params = &req["params"];

    // JSON-RPC notifications have no id and expect no reply.
    if id.is_none() && method.starts_with("notifications/") {
        return None;
    }

    let id = id.unwrap_or(Value::Null);
    let result = match method {
        "initialize" => {
            let requested = params
                .get("protocolVersion")
                .and_then(|v| v.as_str())
                .unwrap_or("2025-06-18");
            let negotiated = if SUPPORTED_VERSIONS.contains(&requested) {
                requested
            } else {
                SUPPORTED_VERSIONS[0]
            };
            Ok(json!({
                "protocolVersion": negotiated,
                "capabilities": {
                    "tools": {"listChanged": false}
                },
                "serverInfo": {
                    "name": "lumasway",
                    "version": env!("CARGO_PKG_VERSION")
                }
            }))
        }
        "ping" => Ok(json!({})),
        "tools/list" => {
            let mut tools = catalog::definitions();
            if !catalog_only && let Value::Array(additional) = project_tool_definitions() {
                tools.extend(additional);
            }
            Ok(json!({ "tools": tools }))
        }
        "tools/call" => dispatch_tool_call(params, catalog_only),
        _ => Err((-32601, format!("Method not found: {method}"))),
    };

    Some(match result {
        Ok(res) => json!({"jsonrpc": "2.0", "id": id, "result": res}),
        Err((code, msg)) => json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": msg}}),
    })
}

fn review_definition() -> Value {
    json!({
            "name": "ingest_review_catalog",
            "description": "Read-only model-free shortlist, visual relationships, tags and protected sequences from a full scan. No file access.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type":"object", "required":["catalog"], "additionalProperties":false,
                "properties":{
                    "catalog":{"type":"object"},
                    "options":{"type":"object","additionalProperties":false,"properties":{
                        "limit":{"type":"integer","minimum":1,"default":30},
                        "perGroup":{"type":"integer","minimum":1},
                        "referenceId":{"type":"string","description":"Rank other frames separately from the shortlist."},
                        "colorWeight":{"type":"integer","minimum":0,"maximum":100,"default":50,"description":"Requires referenceId. The remainder weights layout."},
                        "cell":{"type":"integer","minimum":0,"maximum":15,"description":"Oriented 4x4 detail cell, row major."},
                        "locked":{"type":"array","items":{"type":"string"}},
                        "excluded":{"type":"array","items":{"type":"string"}},
                        "tags":{"type":"array","items":{"type":"string","enum":lumasway_imaging::ingest::review::TAGS}}
                    }}
                }
            }
        })
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct ExportCall {
    request: lumasway_store::delivery::Request,
    #[serde(default)]
    confirm: bool,
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct SnapshotCall {
    request: lumasway_store::snapshot::Request,
    #[serde(default)]
    confirm: bool,
}

fn snapshot_definition() -> Value {
    json!({"name":"edit_snapshot","description":"List, name, unname or restore a revision. Writes require confirm. Restore requires requestId and baseRevision and appends an undoable revision.",
        "inputSchema":{"type":"object","additionalProperties":false,"required":["request"],"properties":{
            "confirm":{"type":"boolean","default":false},
            "request":{"type":"object","required":["project","action"],"additionalProperties":false,"properties":{
                "action":{"enum":["list","name","unname","restore"]},"project":{"type":"string"},
                "revision":{"type":"integer","minimum":0},"baseRevision":{"type":"integer","minimum":0},
                "name":{"type":"string","maxLength":80},"requestId":{"type":"string"}
            }}
        }}
    })
}

fn delivery_definition() -> Value {
    json!({
        "name":"batch_export",
        "description":"Create freezes saved project revisions in a NEW job directory. Run resumes pending items, retry only handles failed rows. Inspect row statuses. Explicit confirm required except for status.",
        "inputSchema":{"type":"object","required":["request"],"additionalProperties":false,
        "properties":{"confirm":{"type":"boolean","default":false},
        "request":{"type":"object","required":["action","job"],"additionalProperties":false,"properties":{
          "action":{"enum":["create","status","run","retry"]},"job":{"type":"string"},
          "projects":{"type":"array","items":{"type":"string"},"minItems":1,"maxItems":10000},
          "verification":{"enum":["quick","standard","strict"]},"format":{"enum":["jpeg","png","png16","webp","tiff16","tiff32"]},"colorSpace":{"enum":["srgb","display-p3"]},
          "index":{"type":"integer","minimum":0},"quality":{"type":"integer","minimum":1,"maximum":100},
          "maxEdge":{"type":"integer","minimum":16,"maximum":65535}
        }}}}
    })
}

fn probe_definition() -> Value {
    let region = json!({"type":"object","required":["x","y","width","height"],"properties":{
        "x":{"type":"number"},"y":{"type":"number"},"width":{"type":"number"},"height":{"type":"number"}
    }});
    json!({
        "name":"probe_photo","annotations":{"readOnlyHint":true},
        "description":"Monitor 1–4 normalized output regions. Target uses one region, axis and delta to propose HSL operations. WhiteBalance takes oriented pre-crop source x/y (0–1). Does not apply edits.",
        "inputSchema":{"type":"object","required":["project","probe"],"additionalProperties":false,
        "properties":{"project":{"type":"string"},"probe":{"type":"object","required":["mode"],"additionalProperties":false,"properties":{
          "mode":{"enum":["monitor","target","whiteBalance"]},"axis":{"enum":["hue","sat","lum"]},
          "delta":{"type":"number","minimum":-200,"maximum":200},"region":region,
          "regions":{"type":"array","minItems":1,"maxItems":4,"items":region},
          "x":{"type":"number","minimum":0,"maximum":1},"y":{"type":"number","minimum":0,"maximum":1}
        }}}}
    })
}

fn series_definition() -> Value {
    json!({
        "name":"grade_series",
        "description":"Plan a manual lighting group. Review rows, then send only selected entry objects with confirm=true to apply or undo. Inspect every status.",
        "inputSchema":{"type":"object","required":["request"],"additionalProperties":false,"properties":{
            "confirm":{"type":"boolean","default":false},
            "request":{"type":"object","required":["action"],"additionalProperties":false,"properties":{
                "action":{"enum":["plan","apply","undo"]},
                "reference":{"type":"string","description":"Representative .photoproj for plan"},
                "targets":{"type":"array","items":{"type":"string"},"minItems":1},
                "batchId":{"type":"string","minLength":1},
                "locks":{"type":"array","items":{"type":"string"}},
                "matchCell":{"type":"integer","minimum":0,"maximum":15,"description":"Opt in to exposure matching on a corresponding 4x4 cell"},
                "previews":{"type":"boolean","default":false},
                "entries":{"type":"array","items":{"type":"object"},"minItems":1}
            }}
        }}
    })
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct SeriesCall {
    request: lumasway_store::series::Request,
    #[serde(default)]
    confirm: bool,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct PreviewCall {
    project: std::path::PathBuf,
    plan: EditPlan,
    strength: Option<f64>,
    out: std::path::PathBuf,
    max_edge: Option<u32>,
}

fn preview_plan(call: PreviewCall) -> Result<Value, CliErr> {
    use lumasway_contract::ErrorCode;
    let io = |e: std::io::Error| CliErr::new(ErrorCode::ErrIoOrRender, e.to_string());
    let edge = call.max_edge.unwrap_or(1600);
    let ext = call.out.extension().and_then(|s| s.to_str()).unwrap_or("").to_ascii_lowercase();
    if !(1..=8000).contains(&edge) || !matches!(ext.as_str(), "png" | "jpg" | "jpeg") {
        return Err(CliErr::new(ErrorCode::ErrInvalidInput, "Use a new PNG or JPEG path and maxEdge 1..8000"));
    }
    let parent = call.out.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new("."))
        .canonicalize().map_err(io)?;
    let project = call.project.canonicalize().map_err(io)?;
    if parent.starts_with(&project) || call.out.try_exists().map_err(io)? {
        return Err(CliErr::new(ErrorCode::ErrPolicyRefused, "Choose a new file outside the project"));
    }
    let temp = tempfile::Builder::new().suffix(&format!(".{ext}")).tempfile_in(parent).map_err(io)?;
    let mut report = crate::save_preview(project, Some(call.plan), call.strength.unwrap_or(1.0),
        temp.path().to_owned(), edge, true)?;
    temp.persist_noclobber(&call.out).map_err(|e| io(e.error))?;
    report["outPath"] = json!(call.out);
    Ok(report)
}

fn project_tool_definitions() -> Value {
    json!([
        {
            "name": "photo_info",
            "description": "Read local shooting metadata including metering and available camera focus coordinates, excluding GPS and serial numbers. No project required.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["file"],
                "properties": {"file": {"type": "string"}},
                "additionalProperties": false
            }
        },
        {
            "name":"export_lut","description":"Save the display look to a new sRGB .cube file. Reports omitted edits and round-trip errors.",
            "annotations":{"readOnlyHint":false,"destructiveHint":false},
            "inputSchema":{"type":"object","required":["project","out"],"additionalProperties":false,
                "properties":{"project":{"type":"string"},"out":{"type":"string"},"size":{"enum":[17,33,65],"default":33},
                "strength":{"type":"number","minimum":0,"maximum":1,"default":1}}}
        },
        {
            "name": "import_lut",
            "description": "Register a .cube, .3dl, .csp or Hald CLUT .png in the project. Set look.lut with the returned sha256 and strength (0 to 1) via apply_plan.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "oneOf": [{"required":["file"]},{"required":["builtin"],"not":{"required":["name"]}}],
                "properties": {
                    "project": {"type": "string"},
                    "file": {"type": "string"},
                    "builtin": {"type":"string","enum":["provia","classic-chrome","velvia","acros"]},
                    "name": {"type": "string"}
                },
                "additionalProperties": false
            }
        },
        {
            "name": "list_luts",
            "description": "List the color tables imported into this project and their SHA-256 identifiers.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {"project": {"type": "string"}},
                "additionalProperties": false
            }
        },
        {
            "name": "import_mask",
            "description": "Register a grayscale PNG or TIFF mask. White applies edits and black protects the original. Set look.mask with the returned sha256 and inverted (boolean) via apply_plan.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "file"],
                "properties": {"project": {"type": "string"}, "file": {"type": "string"}},
                "additionalProperties": false
            }
        },
        {
            "name":"create_mask","description":"Write a new grayscale PNG from normalized brush or connected color samples. Base people, face and subject use local Apple Vision on macOS. Protect replaces with the inverse selection. Import separately.",
            "annotations":{"readOnlyHint":false,"destructiveHint":false},
            "inputSchema":{"type":"object","required":["project","out"],"additionalProperties":false,
              "properties":{"project":{"type":"string"},"out":{"type":"string"},"base":{"enum":["blank","current","people","face","subject"]},
                "marks":{"type":"array","maxItems":128,"items":{"type":"object","required":["tool","blend"],"properties":{
                  "tool":{"enum":["sample","brush"]},"blend":{"enum":["add","subtract","intersect","protect"]},
                  "point":{"type":"array","minItems":2,"maxItems":2,"items":{"type":"number","minimum":0,"maximum":1}},
                  "tolerance":{"type":"number","minimum":0,"maximum":1},
                  "points":{"type":"array","minItems":1,"maxItems":8192,"items":{"type":"array","minItems":2,"maxItems":2,"items":{"type":"number"}}},
                  "radius":{"type":"number","minimum":0.0001,"maximum":2,"description":"Fraction of short edge"},
                  "feather":{"type":"number","minimum":0,"maximum":1}
                }}}}}
        },
        {
            "name": "preview_local_mask",
            "description": "Save combined local mask coverage before geometry, ignoring enabled and opacity. Uses the current recipe or an optional unapplied plan. Requires a new grayscale PNG path outside the project.",
            "annotations": {"readOnlyHint": false, "destructiveHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "slot", "out"],
                "properties": {
                    "project": {"type":"string", "minLength":1},
                    "slot": {"type":"integer", "minimum":1, "maximum":3},
                    "out": {"type":"string", "minLength":1},
                    "maxEdge": {"type":"integer", "minimum":1, "maximum":8000, "default":384},
                    "plan": {"type":"object"},
                    "strength": {"type":"number", "minimum":0, "maximum":1, "default":1}
                },
                "additionalProperties": false
            }
        },
        {
            "name": "list_masks",
            "description": "List imported masks in this project and their SHA-256 identifiers.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {"project": {"type": "string"}},
                "additionalProperties": false
            }
        },
        {
            "name": "match_reference",
            "description": "Fit a local plan to a reference. In camera mode omit reference to use the full RAW’s embedded JPEG. Returns a null plan when no improvement is found. Strength is baked into targets, apply the plan at strength 1.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {
                    "project": {"type": "string", "minLength": 1},
                    "reference": {"type": "string", "minLength": 1},
                    "mode": {"type": "string", "enum": ["color","tone","full","camera"], "default": "full"},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 1},
                    "protectSkin": {"type": "boolean", "default": false},
                    "lang": {"type": "string", "enum": ["en","zh"], "default": "en"}
                },
                "additionalProperties": false
            }
        },
        {
            "name": "learn_preset",
            "description": "Create an unapplied EditPlan locally from aligned before and after exports of one photo, or from written instructions. Review warnings and absolute targets before calling apply_plan.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {
                    "project": {"type": "string"},
                    "before": {"type": "string", "minLength": 1},
                    "after": {"type": "string", "minLength": 1},
                    "text": {"type": "string", "minLength": 1},
                    "textFile": {"type": "string", "minLength": 1, "description": "Local UTF-8 tutorial file"},
                    "lang": {"type": "string", "enum": ["en", "zh"], "default": "en"}
                },
                "oneOf": [
                    {"required": ["before", "after"]},
                    {"required": ["text"]},
                    {"required": ["textFile"]}
                ],
                "dependentRequired": {"before": ["after"], "after": ["before"]},
                "additionalProperties": false
            }
        },
        {
            "name": "import_preset",
            "description": "Convert supported XMP, ACV, PP3, RapidRAW (.rrpreset) or DCP (tone curve only) settings. Review the plan, skipped fields and warnings. To commit use dryRun=false with requestId and the reviewed baseRevision.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "file"],
                "properties": {
                    "project": {"type": "string"},
                    "file": {"type": "string"},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 1},
                    "baseRevision": {"type": "integer", "minimum": 0},
                    "requestId": {"type": "string", "minLength": 1},
                    "dryRun": {"type": "boolean", "default": true}
                },
                "additionalProperties": false
            }
        },
        {
            "name": "inspect_project",
            "description": "Inspect a .photoproj bundle: current recipe, revision, LUTs, masks, input classification, and optional image diagnosis.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {
                    "project": {"type": "string"},
                    "includeStats": {"type": "boolean", "default": true},
                    "includeExif": {"type": "boolean", "default": false, "description": "Read source EXIF including any GPS tags"}
                }
            }
        },
        {
            "name": "analyze_photo",
            "description": "Run read-only photographic analysis on a .photoproj bundle (or standalone photo file): 11-zone tonal classification, OKLab palette & focal accents, color harmony, zone CIE Lab cast & split-tone, 6D radar, verified skin-tone telemetry, composition, color layout and preview suggestions by intent, horizon tilt, and optional broadcast scopes.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "properties": {
                    "project": {"type": "string"},
                    "file": {"type": "string"},
                    "plan": {"type": "object"},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 1},
                    "includeScopes": {"type": "boolean", "default": false}
                },
                "dependentRequired": {"strength": ["plan"]},
                "additionalProperties": false
            }
        },
        {
            "name": "compare_grading",
            "description": "Compare tone, hue distributions and optional labeled color samples for a project's current render, a local reference photo, and an optional unapplied plan.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project", "reference"],
                "properties": {
                    "project": {"type": "string"},
                    "reference": {"type": "string"},
                    "plan": {"type": "object"},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 1},
                    "samples": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "required": ["label", "current", "reference"],
                            "properties": {
                                "label": {"type": "string"},
                                "current": {"$ref": "#/$defs/region"},
                                "reference": {"$ref": "#/$defs/region"},
                                "candidate": {"$ref": "#/$defs/region"}
                            },
                            "additionalProperties": false
                        }
                    }
                },
                "$defs": {"region": {
                    "type": "object",
                    "description": "Normalized rectangle in that frame's final rendered coordinates, measured from the top left.",
                    "required": ["x", "y", "width", "height"],
                    "properties": {
                        "x": {"type": "number", "minimum": 0, "exclusiveMaximum": 1},
                        "y": {"type": "number", "minimum": 0, "exclusiveMaximum": 1},
                        "width": {"type": "number", "exclusiveMinimum": 0, "maximum": 1},
                        "height": {"type": "number", "exclusiveMinimum": 0, "maximum": 1}
                    }
                }},
                "dependentRequired": {"strength": ["plan"]},
                "additionalProperties": false
            }
        },
        {
            "name": "preview_plan",
            "description": "Render an unapplied EditPlan to a new local sRGB PNG or JPEG outside the project. Check the candidate before apply_plan. The project and source stay unchanged.",
            "annotations": {"readOnlyHint": false, "destructiveHint": false, "openWorldHint": false},
            "inputSchema": {
                "type": "object", "additionalProperties": false,
                "required": ["project", "plan", "out"],
                "properties": {
                    "project": {"type": "string"}, "plan": {"type": "object"},
                    "out": {"type": "string"}, "maxEdge": {"type": "integer", "minimum": 1, "maximum": 8000, "default": 1600},
                    "strength": {"type": "number", "minimum": 0, "maximum": 1, "default": 1}
                }
            }
        },
        {
            "name": "validate_plan",
            "description": "Validate an EditPlan against a project without writing any changes.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["project", "plan"],
                "properties": {
                    "project": {"type": "string"},
                    "plan": {"type": "object"}
                }
            }
        },
        {
            "name": "apply_plan",
            "description": "Apply a versioned, idempotent EditPlan (or dry-run diff) to a .photoproj bundle.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "plan"],
                "properties": {
                    "project": {"type": "string"},
                    "plan": {"type": "object"},
                    "strength": {"type": "number", "minimum": 0.0, "maximum": 1.0, "default": 1.0},
                    "dryRun": {"type": "boolean", "default": false}
                }
            }
        },
        {
            "name": "apply_preset",
            "description": "Apply a built-in SmartPreset to a .photoproj bundle with optional 0..1 strength.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "presetId", "requestId"],
                "properties": {
                    "project": {"type": "string"},
                    "presetId": {"type": "string"},
                    "requestId": {"type": "string"},
                    "strength": {"type": "number", "minimum": 0.0, "maximum": 1.0, "default": 1.0}
                }
            }
        },
        {
            "name": "undo_project",
            "description": "Undo the latest edit on a .photoproj bundle (creates a new auditable revision).",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {"project": {"type": "string"}}
            }
        },
        {
            "name": "redo_project",
            "description": "Redo the most recently undone edit on a .photoproj bundle.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project"],
                "properties": {"project": {"type": "string"}}
            }
        },
        {
            "name": "export_image",
            "description": "Render and export a .photoproj bundle to jpeg, png, png16, tiff16, tiff32 (linear float), webp, or verified macOS jpeg-hdr / heic-hdr without modifying the original.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "out"],
                "properties": {
                    "project": {"type": "string"},
                    "out": {"type": "string"},
                    "verification":{"enum":["quick","standard","strict"],"default":"standard"},
                    "format": {"type": "string", "enum": ["jpeg", "png", "png16", "tiff16", "tiff32", "webp", "jpeg-hdr", "heic-hdr"], "default": "jpeg"},
                    "quality": {"type": "integer", "minimum": 1, "maximum": 100, "default": 92},
                    "maxEdge": {"type": "integer", "minimum": 16, "maximum": 4294967295_u64},
                    "colorSpace": {"type": "string", "enum": ["srgb", "display-p3"], "default": "srgb"}
                }
            }
        },
        {
            "name": "ingest_scan_and_group",
            "description": "Scan an SD card or folder and group photos by shooting order and classical non-LLM visual similarity (bursts, brackets, similar scenes, singles) with sharpness cover suggestions.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["source"],
                "properties": {
                    "source": {"type": "string"},
                    "selectedFiles": {
                        "type": "array",
                        "items": {"type": "string"},
                        "description": "Scan only these files directly in source. Accepts absolute and source-relative paths. An empty array selects nothing."
                    },
                    "recursive": {"type": "boolean", "default": true},
                    "pairRawJpeg": {"type": "boolean", "default": true},
                    "findDuplicates": {"type": "boolean", "default": false, "description": "Read equal-size files to find SHA-256 copies, including companions."},
                    "metadataOnly": {"type": "boolean", "default": false},
                    "classify": {
                        "type": "boolean",
                        "default": false,
                        "description": "Read thumbnails with local Apple Vision, even when metadataOnly is true. Adds scenes to each readable item. Requires the packaged macOS CLI."
                    },
                    "preset": {"type": "string", "enum": ["burst-sessions", "tight", "balanced", "broad"], "default": "balanced"},
                    "maxTimeGapSecs": {"type": "number", "minimum": 1.0},
                    "burstTimeGapSecs": {"type": "number", "minimum": 0.5},
                    "similarityThreshold": {"type": "number", "minimum": 0.35, "maximum": 0.96},
                    "adaptiveTimeGap": {"type": "boolean", "default": true},
                    "detectBrackets": {"type": "boolean", "default": true},
                    "preserveShootingOrder": {"type": "boolean", "default": true},
                    "respectCameraBurstSequences": {"type": "boolean"}
                }
            }
        },
        review_definition(),
        snapshot_definition(),
        delivery_definition(),
        probe_definition(),
        {
          "name":"window_agent",
          "description":"Use a short-lived session explicitly opened in the Mac editor. State returns the asset and revision, stage previews absolute operations, apply asks the user to approve on the Mac. No automatic writes.",
          "inputSchema":{"type":"object","additionalProperties":false,"required":["session","action"],
          "properties":{"session":{"type":"string","pattern":"^[a-f0-9]{32}$"},
            "action":{"type":"string","enum":["state","stage","review","strength","apply","discard","stop"]},
            "assetId":{"type":"string"},"baseRevision":{"type":"integer"},"operations":{"type":"array","items":{"type":"object"}},
            "strength":{"type":"number","minimum":0,"maximum":1}}}
        },
        {
            "name":"style_review",
            "description":"Compare up to four built-in presets on a saved project. Use 8–20 different local reference photos or a prior profile. Review the returned plan and suggested strength before a separate apply. No writes.",
            "annotations":{"readOnlyHint":true},
            "inputSchema":{"type":"object","required":["project","review"],"additionalProperties":false,
            "properties":{"project":{"type":"string"},"review":{"type":"object","required":["presets"],"additionalProperties":false,
              "properties":{"presets":{"type":"array","items":{"type":"string"},"uniqueItems":true,"maxItems":4},
                "series":{"type":"array","items":{"type":"string"},"maxItems":20},
                "references":{"type":"array","items":{"type":"string"},"minItems":8,"maxItems":20},
                "profile":{"type":"object"},"preference":{"type":"object","required":["order","reason"],
                "properties":{"order":{"type":"array","items":{"type":"string"},"minItems":2,"maxItems":4,"uniqueItems":true},
                "reason":{"type":"string","maxLength":500}}}}}}}
        },
        {
            "name":"review_plan",
            "description":"Locally remeasure an unapplied proposal against the current recipe. Point coordinates refer to the current rendered image. Check warnings and confirm large changes with the user.",
            "annotations":{"readOnlyHint":true},
            "inputSchema":{"type":"object","required":["project","plan"],"additionalProperties":false,
            "properties":{"project":{"type":"string"},"plan":{"type":"object"},
            "strength":{"type":"number","minimum":0,"maximum":1,"default":1},
            "points":{"type":"array","maxItems":4,"items":{"type":"object","required":["x","y","goal"],
              "additionalProperties":false,"properties":{"x":{"type":"number","minimum":0,"maximum":1},
              "y":{"type":"number","minimum":0,"maximum":1},
              "goal":{"type":"string","enum":["highlights","shadows","brighten","skin","color","neutral"]}}}}}}
        },
        series_definition(),
        {
            "name": "ingest_filter_catalog",
            "description": "Filter a scan in memory and return ordered item IDs and facet counts. Same field OR, different fields AND. 按拍摄信息筛选已有目录，不读取原片。",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["catalog"],
                "additionalProperties": false,
                "properties": {
                    "catalog": {"type": "object"},
                    "query": {"type": "string", "description": "All words in name, folder, camera data or scene labels."},
                    "modelFree": {"type": "boolean", "default": false, "description": "Ignore cached model observations without opening any files."},
                    "filters": {"type": "array", "items": {"type": "string"}, "description": "field=value using camera, lens, focalLength, aperture, shutter, iso, date or orientation. Example: iso=200, orientation=Portrait."}
                }
            }
        },
        {
            "name": "ingest_regroup_catalog",
            "description": "Re-group a scanned catalog in memory, or refresh quality findings and recommendations in the existing groups with preserveGroups.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {
                "type": "object",
                "required": ["catalog"],
                "properties": {
                    "catalog": {"type": "object"},
                    "modelFree": {"type": "boolean", "default": false, "description": "Ignore cached model observations without opening any files."},
                    "clockAnchors": {"type":"array","items":{"type":"string"},"maxItems":2,"description":"Two photo IDs, fixed then moving. Empty resets both clocks. Requires regrouping."},
                    "preserveGroups": {"type": "boolean", "default": false, "description": "Use the catalog's existing groups and grouping options."},
                    "preset": {"type": "string", "enum": ["burst-sessions", "tight", "balanced", "broad"], "default": "balanced"},
                    "maxTimeGapSecs": {"type": "number", "minimum": 1.0},
                    "burstTimeGapSecs": {"type": "number", "minimum": 0.5},
                    "similarityThreshold": {"type": "number", "minimum": 0.35, "maximum": 0.96},
                    "adaptiveTimeGap": {"type": "boolean", "default": true},
                    "detectBrackets": {"type": "boolean", "default": true},
                    "preserveShootingOrder": {"type": "boolean", "default": true},
                    "respectCameraBurstSequences": {"type": "boolean"}
                }
            }
        },
        {
            "name": "ingest_copy_batch",
            "description": "Non-destructively copy photos from an SD card or folder into organized destination folders with RAW+JPEG pairing, SHA-256 duplicate skip, collision safety, and optional XMP sidecars.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["source", "dest"],
                "properties": {
                    "source": {"type": "string"},
                    "dest": {"type": "string"},
                    "layout": {"type": "string", "enum": ["flat", "by-date", "by-group", "by-date-and-group"], "default": "by-date-and-group"},
                    "scope": {"type": "string", "enum": ["all", "picked-only", "unrejected"], "default": "all"},
                    "preset": {"type": "string", "enum": ["burst-sessions", "tight", "balanced", "broad"], "default": "balanced"},
                    "pairRawJpeg": {"type": "boolean", "default": true},
                    "skipExisting": {"type": "boolean", "default": true},
                    "writeXmpSidecars": {"type": "boolean", "default": true},
                    "writeCullManifest": {"type": "boolean", "default": true},
                    "referenceOnly": {"type": "boolean", "default": false},
                    "dryRun": {"type": "boolean", "default": false},
                    "decisions": {"type": "array", "items": {"type": "object"}}
                }
            }
        }
    ])
}

fn tool_ok(payload: Value) -> Value {
    let text = serde_json::to_string_pretty(&payload).unwrap_or_default();
    json!({
        "content": [{"type": "text", "text": text}],
        "structuredContent": payload,
        "isError": false
    })
}

fn tool_err(message: impl Into<String>) -> Value {
    let msg = message.into();
    json!({
        "content": [{"type": "text", "text": msg}],
        "isError": true
    })
}

fn typed_tool<T: DeserializeOwned>(
    args: Value,
    run: impl FnOnce(T) -> Result<Value, CliErr>,
) -> Result<Value, String> {
    let parsed = serde_json::from_value(args).map_err(|error| error.to_string())?;
    run(parsed).map_err(|error| error.message)
}

fn dispatch_tool_call(params: &Value, catalog_only: bool) -> Result<Value, (i32, String)> {
    let name = params
        .get("name")
        .and_then(|v| v.as_str())
        .ok_or((-32602, "missing tool name".into()))?;
    let args = params.get("arguments").cloned().unwrap_or_else(|| json!({}));

    // Reach project/file handlers only when explicitly running the full server.
    // The process startup option is immutable, regardless of client parameters.
    if let Some(result) = catalog::call(name, &args) {
        return Ok(result.map(tool_ok).unwrap_or_else(tool_err));
    }
    if catalog_only {
        return Err((-32601, "Unknown tool".into()));
    }
    let outcome: Result<Value, String> = match name {
        "photo_info" => typed_tool(args, imports::photo_info),
        "export_lut" => typed_tool(args, imports::export_cube),
        "import_lut" => typed_tool(args, imports::import_lut),
        "list_luts" => typed_tool(args, imports::list_luts),
        "import_mask" => typed_tool(args, imports::import_mask),
        "list_masks" => typed_tool(args, imports::list_masks),
        "create_mask" => typed_tool(args, crate::mask_preview::create),
        "preview_local_mask" => typed_tool(args, crate::mask_preview::save),
        "match_reference" => typed_tool(args, |input| learn::match_reference(input, None)),
        "learn_preset" => typed_tool(args, learn::via_mcp),
        "import_preset" => typed_tool(args, |parsed: imports::ImportPreset| {
            if !parsed.dry_run && parsed.request_id.is_none() {
                return Err(CliErr::new(
                    lumasway_contract::ErrorCode::ErrInvalidInput,
                    "requestId required to commit a preset",
                ));
            }
            imports::import_preset(parsed)
        }),
        "inspect_project" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let include_stats = args
                .get("includeStats")
                .and_then(|v| v.as_bool())
                .unwrap_or(true);
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let inspect = store.inspect().map_err(|e| e.to_string())?;
            let stats = if include_stats && inspect.original_available {
                let orig = store.resolve_original_path().map_err(|e| e.to_string())?;
                let decoded = store.decode_source(&orig).map_err(|e| e.to_string())?;
                Some(analyze_image(&decoded))
            } else {
                None
            };
            let mut result = json!({"project": inspect, "stats": stats});
            if args.get("includeExif").and_then(Value::as_bool).unwrap_or(false) {
                let original = store.resolve_original_path().map_err(|error| error.to_string())?;
                let exif = crate::photo_metadata::read(&original).map_err(|error| error.to_string())?;
                result["sourceExif"] = json!(exif);
            }
            Ok(result)
        })(),
        "edit_snapshot" => typed_tool(args, |call: SnapshotCall| call.request.run(call.confirm)
            .map_err(|e| CliErr::new(lumasway_contract::ErrorCode::ErrInvalidInput, e))),
        "batch_export" => typed_tool(args, |call: ExportCall| call.request.run(call.confirm)
            .map_err(|e| CliErr::new(lumasway_contract::ErrorCode::ErrInvalidInput, e))),
        "probe_photo" => typed_tool(args, |call: lumasway_store::probe::Request| call.run()
            .map_err(|e| CliErr::new(lumasway_contract::ErrorCode::ErrInvalidInput, e))),
        "grade_series" => typed_tool(args, |call: SeriesCall| call.request.run(call.confirm)
            .map_err(|e| CliErr::new(lumasway_contract::ErrorCode::ErrInvalidInput, e))),
        "window_agent" => crate::window::call(args).map_err(|error|error.message),
        "style_review" => typed_tool(args, crate::compare::style_review),
        "review_plan" => typed_tool(args, crate::compare::review_plan),
        "analyze_photo" => typed_tool(args, analyze_photo),
        "compare_grading" => typed_tool(args, compare_grading),
        "preview_plan" => typed_tool(args, preview_plan),
        "validate_plan" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let plan: EditPlan = serde_json::from_value(
                args.get("plan").cloned().ok_or("missing plan object")?,
            )
            .map_err(|e| e.to_string())?;
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let info = store.inspect().map_err(|e| e.to_string())?;
            let hashes = info.known_assets();
            validate_plan(&plan, info.classification, &hashes).map_err(|e| e.to_string())?;
            Ok(json!({"valid": true, "operationCount": plan.operations.len()}))
        })(),
        "apply_plan" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let plan: EditPlan = serde_json::from_value(
                args.get("plan").cloned().ok_or("missing plan object")?,
            )
            .map_err(|e| e.to_string())?;
            let strength = args.get("strength").and_then(|v| v.as_f64()).unwrap_or(1.0);
            let dry_run = args
                .get("dryRun")
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let res = store
                .apply_plan(&plan, strength, dry_run)
                .map_err(|e| e.to_string())?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        })(),
        "apply_preset" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let preset_id = args
                .get("presetId")
                .and_then(|v| v.as_str())
                .ok_or("missing presetId")?;
            let request_id = args
                .get("requestId")
                .and_then(|v| v.as_str())
                .ok_or("missing requestId")?;
            let strength = args.get("strength").and_then(|v| v.as_f64()).unwrap_or(1.0);
            let preset = find_preset(preset_id).ok_or_else(|| format!("unknown preset `{preset_id}`"))?;
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let info = store.inspect().map_err(|e| e.to_string())?;
            let plan = EditPlan {
                schema_version: lumasway_contract::SCHEMA_VERSION,
                asset_id: info.asset_id,
                base_revision: info.current_revision,
                request_id: request_id.into(),
                summary: Some(preset.name.en),
                intent_understanding: None,
                operations: preset.operations,
            };
            let res = store
                .apply_plan(&plan, strength, false)
                .map_err(|e| e.to_string())?;
            serde_json::to_value(res).map_err(|e| e.to_string())
        })(),
        "undo_project" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let info = store.undo().map_err(|e| e.to_string())?;
            serde_json::to_value(info).map_err(|e| e.to_string())
        })(),
        "redo_project" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let info = store.redo().map_err(|e| e.to_string())?;
            serde_json::to_value(info).map_err(|e| e.to_string())
        })(),
        "export_image" => (|| {
            let proj = args
                .get("project")
                .and_then(|v| v.as_str())
                .ok_or("missing project path")?;
            let out_str = args
                .get("out")
                .and_then(|v| v.as_str())
                .ok_or("missing out path")?;
            let format = args.get("format").and_then(|v| v.as_str()).unwrap_or("jpeg");
            let target = <crate::CliFormat as clap::ValueEnum>::from_str(format, false)
                .map_err(|_| format!("unsupported export format `{format}`"))?.target();
            let target_color_space = args
                .get("colorSpace")
                .map(|value| serde_json::from_value::<TargetColorSpace>(value.clone()))
                .transpose()
                .map_err(|_| "colorSpace must be srgb or display-p3")?
                .unwrap_or(TargetColorSpace::Srgb);
            let quality = match args.get("quality") {
                None => 92,
                Some(value) => value.as_u64().filter(|v| (1..=100).contains(v))
                    .ok_or("quality must be an integer from 1 to 100")? as u8,
            };
            let max_edge = args.get("maxEdge").map(|value| {
                value.as_u64().and_then(|v| u32::try_from(v).ok()).filter(|v| *v >= 16)
                    .ok_or("maxEdge must be an integer from 16 to 4294967295")
            }).transpose()?;
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let fmt = match target {
                crate::ExportTarget::Standard(fmt) => fmt,
                crate::ExportTarget::GainMap(_)
                    if args.get("verification").is_some_and(|v| v != "standard") =>
                {
                    return Err("HDR gain maps use their own verification".into());
                }
                crate::ExportTarget::GainMap(native) => {
                    return crate::hdr::export(
                        &store,
                        Path::new(out_str),
                        native,
                        RenderOptions {
                            target_color_space,
                            max_edge,
                        },
                        quality,
                        false,
                    )
                    .map_err(|e| e.to_string());
                }
            };
            let info = store.inspect().map_err(|e| e.to_string())?;
            let orig = store.resolve_original_path().map_err(|e| e.to_string())?;
            let out_path = Path::new(out_str);
            if out_path == orig || out_path.starts_with(store.root()) {
                return Err("export destination cannot overwrite original asset or project bundle".into());
            }
            let decoded = store.decode_source(&orig).map_err(|e| e.to_string())?;
            let assets = store.render_assets(&info.recipe).map_err(|e| e.to_string())?;
            let report = lumasway_imaging::render_and_export_checked(
                &decoded,
                &info.recipe,
                Some(&assets),
                RenderOptions {
                    target_color_space,
                    max_edge,
                },
                out_path,
                ExportOptions {
                    format: fmt,
                    jpeg_quality: quality,
                },
                args.get("verification")
                    .map(|v| serde_json::from_value(v.clone()))
                    .transpose()
                    .map_err(|e| e.to_string())?
                    .unwrap_or_default(),
                &|| false,
            )
            .map_err(|e| e.to_string())?;
            serde_json::to_value(report).map_err(|e| e.to_string())
        })(),
        "ingest_scan_and_group" => (|| {
            let source = args
                .get("source")
                .and_then(|v| v.as_str())
                .ok_or("missing source directory")?;
            let grouping = parse_mcp_grouping(&args);
            let opts = ScanOptions {
                recursive: args.get("recursive").and_then(|v| v.as_bool()).unwrap_or(true),
                pair_raw_jpeg: args.get("pairRawJpeg").and_then(|v| v.as_bool()).unwrap_or(true),
                find_duplicates: args.get("findDuplicates").map(|v| v.as_bool().ok_or("findDuplicates must be boolean")).transpose()?.unwrap_or(false),
                metadata_only: args.get("metadataOnly").and_then(|v| v.as_bool()).unwrap_or(false),
                grouping,
            };
            let selected_files = args
                .get("selectedFiles")
                .cloned()
                .map(serde_json::from_value)
                .transpose()
                .map_err(|e| format!("invalid selectedFiles array: {e}"))?;
            let classify = match args.get("classify") {
                Some(value) => value.as_bool().ok_or("classify must be a boolean")?,
                None => false,
            };
            let catalog = crate::scan_ingest_source(Path::new(source), &opts, selected_files, classify)?;
            serde_json::to_value(catalog).map_err(|e| e.to_string())
        })(),
        "ingest_review_catalog" => serde_json::from_value::<lumasway_imaging::ingest::review::ReviewRequest>(args)
            .map_err(|e| format!("invalid review request: {e}"))
            .and_then(|request| request.run())
            .and_then(|report| serde_json::to_value(report).map_err(|e| e.to_string())),
        "ingest_filter_catalog" => serde_json::from_value(args)
            .map_err(|e| format!("invalid catalog query: {e}"))
            .and_then(crate::ingest_filter::run),
        "ingest_regroup_catalog" => (|| {
            let catalog_val = args.get("catalog").cloned().ok_or("missing catalog")?;
            let mut catalog: IngestCatalog = serde_json::from_value(catalog_val)
                .map_err(|e| format!("invalid catalog: {e}"))?;
            if let Some(value) = args.get("modelFree")
                && value.as_bool().ok_or("modelFree must be boolean")?
            {
                lumasway_imaging::isolate_model_free_review(&mut catalog);
            }
            let preserve = args.get("preserveGroups").and_then(Value::as_bool) == Some(true);
            if let Some(ids) = args.get("clockAnchors") {
                if preserve { return Err("Clock alignment requires regrouping".to_string()); }
                let ids: Vec<String> = serde_json::from_value(ids.clone()).map_err(|e| e.to_string())?;
                catalog = lumasway_imaging::ingest::align_clocks(&catalog, &parse_mcp_grouping(&args), &ids)?;
            } else if preserve {
                refresh_catalog_review(&mut catalog);
            } else {
                catalog = regroup_catalog(&catalog, &parse_mcp_grouping(&args));
            }
            serde_json::to_value(catalog).map_err(|e| e.to_string())
        })(),
        "ingest_copy_batch" => (|| {
            let source = args
                .get("source")
                .and_then(|v| v.as_str())
                .ok_or("missing source directory")?;
            let dest = args
                .get("dest")
                .and_then(|v| v.as_str())
                .ok_or("missing dest directory")?;
            let grouping = parse_mcp_grouping(&args);
            let layout = match args.get("layout").and_then(|v| v.as_str()).unwrap_or("by-date-and-group") {
                "flat" => ImportLayout::Flat,
                "by-date" => ImportLayout::ByDate,
                "by-group" => ImportLayout::ByGroup,
                _ => ImportLayout::ByDateAndGroup,
            };
            let scope = match args.get("scope").and_then(|v| v.as_str()).unwrap_or("all") {
                "picked-only" => ImportScope::PickedOnly,
                "unrejected" => ImportScope::Unrejected,
                _ => ImportScope::All,
            };
            let decisions: Vec<CullDecision> = args
                .get("decisions")
                .cloned()
                .map(serde_json::from_value)
                .transpose()
                .map_err(|e| format!("invalid decisions array: {e}"))?
                .unwrap_or_default();
            let catalog = scan_and_group_directory(
                Path::new(source),
                &ScanOptions {
                    recursive: true,
                    pair_raw_jpeg: args.get("pairRawJpeg").and_then(|v| v.as_bool()).unwrap_or(true),
                    metadata_only: false,
                    find_duplicates: false,
                    grouping,
                },
            )
            .map_err(|e| e.to_string())?;
            let req = BatchCopyRequest {
                destination_dir: dest.into(),
                layout,
                scope,
                skip_existing: args.get("skipExisting").and_then(|v| v.as_bool()).unwrap_or(true),
                write_xmp_sidecars: args.get("writeXmpSidecars").and_then(|v| v.as_bool()).unwrap_or(true),
                write_cull_manifest: args.get("writeCullManifest").and_then(|v| v.as_bool()).unwrap_or(true),
                reference_only: args.get("referenceOnly").and_then(|v| v.as_bool()).unwrap_or(false),
                dry_run: args.get("dryRun").and_then(|v| v.as_bool()).unwrap_or(false),
                catalog,
                decisions,
            };
            let report = execute_batch_copy(&req).map_err(|e| e.to_string())?;
            serde_json::to_value(report).map_err(|e| e.to_string())
        })(),
        other => return Err((-32601, format!("unknown tool `{other}`"))),
    };

    Ok(match outcome {
        Ok(val) => tool_ok(val),
        Err(msg) => tool_err(msg),
    })
}

fn parse_mcp_grouping(args: &Value) -> GroupingOptions {
    let preset = match args.get("preset").and_then(|v| v.as_str()).unwrap_or("balanced") {
        "burst-sessions" => GroupingPreset::BurstSessions,
        "tight" => GroupingPreset::Tight,
        "broad" => GroupingPreset::Broad,
        _ => GroupingPreset::Balanced,
    };
    let mut grouping = GroupingOptions::from_preset(preset);
    if let Some(gap) = args.get("maxTimeGapSecs").and_then(|v| v.as_f64()) {
        grouping.max_time_gap_secs = gap;
        grouping.preset = GroupingPreset::Custom;
    }
    if let Some(bg) = args.get("burstTimeGapSecs").and_then(|v| v.as_f64()) {
        grouping.burst_time_gap_secs = bg;
        grouping.preset = GroupingPreset::Custom;
    }
    if let Some(sim) = args.get("similarityThreshold").and_then(|v| v.as_f64()) {
        grouping.similarity_threshold = sim as f32;
        grouping.preset = GroupingPreset::Custom;
    }
    if let Some(adaptive) = args.get("adaptiveTimeGap").and_then(|v| v.as_bool()) {
        grouping.adaptive_time_gap = adaptive;
    }
    if let Some(brackets) = args.get("detectBrackets").and_then(|v| v.as_bool()) {
        grouping.detect_brackets = brackets;
    }
    if let Some(preserve) = args.get("preserveShootingOrder").and_then(|v| v.as_bool()) {
        grouping.preserve_shooting_order = preserve;
    }
    if let Some(respect) = args.get("respectCameraBurstSequences").and_then(|v| v.as_bool()) {
        grouping.respect_camera_burst_sequences = respect;
    }
    grouping
}
