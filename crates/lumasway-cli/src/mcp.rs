//! Hand-written stdio JSON-RPC 2.0 MCP server (`lumasway mcp`).
//!
//! Protocol messages are newline-delimited JSON on `stdout`; diagnostics go to `stderr`.
//! Zero async runtime or C dependencies, matching LightCraft's clean-room stdio pattern.

use crate::compare::{analyze_photo, compare_grading};
use lumasway_color::TargetColorSpace;
use lumasway_contract::{
    EditPlan, control_catalog, find_preset, smart_presets, validate_plan,
};
use lumasway_imaging::{
    ExportFormat, ExportOptions, RenderOptions, analyze_image, decode_file,
    render_cpu,
};
use lumasway_store::ProjectStore;
use serde_json::{Value, json};
use std::io::{self, BufRead, Write};
use std::path::Path;

const SUPPORTED_VERSIONS: &[&str] = &["2025-06-18", "2025-03-26", "2024-11-05"];

pub fn run_stdio_server() -> io::Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line_res in stdin.lock().lines() {
        let line = line_res?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(trimmed) {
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

        if let Some(resp) = handle_jsonrpc_message(&req) {
            writeln!(out, "{resp}")?;
            out.flush()?;
        }
    }
    Ok(())
}

pub fn handle_jsonrpc_message(req: &Value) -> Option<Value> {
    let id = req.get("id").cloned();
    let method = req.get("method").and_then(|v| v.as_str()).unwrap_or("");
    let params = req.get("params").cloned().unwrap_or(Value::Null);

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
        "tools/list" => Ok(json!({ "tools": mcp_tool_definitions() })),
        "tools/call" => dispatch_tool_call(&params),
        _ => Err((-32601, format!("Method not found: {method}"))),
    };

    Some(match result {
        Ok(res) => json!({"jsonrpc": "2.0", "id": id, "result": res}),
        Err((code, msg)) => json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": msg}}),
    })
}

fn mcp_tool_definitions() -> Value {
    json!([
        {
            "name": "list_controls",
            "description": "List all editable LumaSway controls with bilingual Basic/Pro labels, ranges, units, and applicability.",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {"type": "object", "properties": {}, "additionalProperties": false}
        },
        {
            "name": "list_presets",
            "description": "List built-in plain-language presets (e.g. Airy Daylight, Cinematic Cool, Soft Portrait).",
            "annotations": {"readOnlyHint": true},
            "inputSchema": {"type": "object", "properties": {}, "additionalProperties": false}
        },
        {
            "name": "inspect_project",
            "description": "Inspect a .photoproj bundle: current recipe, revision, LUTs, input classification, and optional image diagnosis.",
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
            "description": "Run read-only photographic analysis on a .photoproj bundle (or standalone photo file): 11-zone tonal classification, OKLab palette & focal accents, color harmony, zone CIE Lab cast & split-tone, 6D radar, verified skin-tone telemetry, composition/horizon tilt, and optional broadcast scopes.",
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
            "description": "Render and export a .photoproj bundle to jpeg, png, tiff16, or webp without modifying the original.",
            "annotations": {"readOnlyHint": false},
            "inputSchema": {
                "type": "object",
                "required": ["project", "out"],
                "properties": {
                    "project": {"type": "string"},
                    "out": {"type": "string"},
                    "format": {"type": "string", "enum": ["jpeg", "png", "tiff16", "webp"], "default": "jpeg"},
                    "quality": {"type": "integer", "minimum": 1, "maximum": 100, "default": 92},
                    "maxEdge": {"type": "integer", "minimum": 16}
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

fn dispatch_tool_call(params: &Value) -> Result<Value, (i32, String)> {
    let name = params
        .get("name")
        .and_then(|v| v.as_str())
        .ok_or((-32602, "missing tool name".into()))?;
    let args = params.get("arguments").cloned().unwrap_or_else(|| json!({}));

    let outcome: Result<Value, String> = match name {
        "list_controls" => Ok(json!({"controls": control_catalog()})),
        "list_presets" => Ok(json!({"presets": smart_presets()})),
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
                let decoded = decode_file(&orig, None).map_err(|e| e.to_string())?;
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
        "analyze_photo" => serde_json::from_value(args)
            .map_err(|error| error.to_string())
            .and_then(|parsed| analyze_photo(parsed).map_err(|error| error.message)),
        "compare_grading" => serde_json::from_value(args)
            .map_err(|error| error.to_string())
            .and_then(|parsed| compare_grading(parsed).map_err(|error| error.message)),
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
            let hashes: Vec<String> = info.luts.iter().map(|l| l.sha256.clone()).collect();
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
            let fmt = match args.get("format").and_then(|v| v.as_str()).unwrap_or("jpeg") {
                "jpeg" | "jpg" => ExportFormat::Jpeg,
                "png" => ExportFormat::Png,
                "tiff16" | "tiff" => ExportFormat::Tiff16,
                "webp" => ExportFormat::Webp,
                other => return Err(format!("unsupported export format `{other}`")),
            };
            let quality = args.get("quality").and_then(|v| v.as_u64()).unwrap_or(92) as u8;
            let max_edge = args.get("maxEdge").and_then(|v| v.as_u64()).map(|v| v as u32);
            let store = ProjectStore::open(Path::new(proj)).map_err(|e| e.to_string())?;
            let info = store.inspect().map_err(|e| e.to_string())?;
            let orig = store.resolve_original_path().map_err(|e| e.to_string())?;
            let out_path = Path::new(out_str);
            if out_path == orig || out_path.starts_with(store.root()) {
                return Err("export destination cannot overwrite original asset or project bundle".into());
            }
            let decoded = decode_file(&orig, None).map_err(|e| e.to_string())?;
            let lut = match &info.recipe.look_lut {
                Some(r) => Some(store.load_lut(&r.sha256).map_err(|e| e.to_string())?),
                None => None,
            };
            let rendered = render_cpu(
                &decoded,
                &info.recipe,
                lut.as_ref(),
                RenderOptions {
                    target_color_space: TargetColorSpace::Srgb,
                    max_edge,
                },
            )
            .map_err(|e| e.to_string())?;
            let report = lumasway_imaging::export_image_with_metadata(
                &rendered,
                out_path,
                ExportOptions {
                    format: fmt,
                    jpeg_quality: quality,
                },
                info.recipe.metadata_exif.as_ref(),
                &|| false,
            )
            .map_err(|e| e.to_string())?;
            serde_json::to_value(report).map_err(|e| e.to_string())
        })(),
        other => return Err((-32601, format!("unknown tool `{other}`"))),
    };

    Ok(match outcome {
        Ok(val) => tool_ok(val),
        Err(msg) => tool_err(msg),
    })
}
