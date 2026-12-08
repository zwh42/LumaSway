use serde_json::Value;
use std::fs;
use std::io::Write;
use std::process::{Command, Stdio};
use tempfile::tempdir;

fn lumasway_bin() -> &'static str {
    env!("CARGO_BIN_EXE_lumasway")
}

fn run_json(args: &[&str]) -> (i32, Value) {
    let out = Command::new(lumasway_bin())
        .args(args)
        .output()
        .expect("spawn lumasway");
    let code = out.status.code().unwrap_or(-1);
    let stdout = String::from_utf8_lossy(&out.stdout);
    let parsed: Value = serde_json::from_str(&stdout)
        .unwrap_or_else(|e| panic!("non-JSON stdout (code {code}): {e}\nstdout:\n{stdout}\nstderr:\n{}", String::from_utf8_lossy(&out.stderr)));
    (code, parsed)
}

fn write_test_png(path: &std::path::Path) {
    let mut img = lumasway_imaging::RenderedImage {
        width: 48,
        height: 36,
        target_color_space: lumasway_color::TargetColorSpace::Srgb,
        pixels: Vec::with_capacity(48 * 36),
    };
    for y in 0..36 {
        for x in 0..48 {
            img.pixels.push([
                0.15 + 0.65 * (x as f32 / 47.0),
                0.12 + 0.55 * (y as f32 / 35.0),
                0.20,
            ]);
        }
    }
    lumasway_imaging::export_image(
        &img,
        path,
        lumasway_imaging::ExportOptions {
            format: lumasway_imaging::ExportFormat::Png,
            jpeg_quality: 95,
        },
    )
    .unwrap();
}

fn write_non_identity_lut(path: &std::path::Path) {
    let mut s = String::from("TITLE \"Warm Boost\"\nLUT_3D_SIZE 2\n");
    for b in [0.0f32, 1.0] {
        for g in [0.0f32, 1.0] {
            for r in [0.0f32, 1.0] {
                let nr = (r * 0.9 + 0.08).clamp(0.0, 1.0);
                let ng = (g * 0.95 + 0.02).clamp(0.0, 1.0);
                let nb = (b * 0.85).clamp(0.0, 1.0);
                s.push_str(&format!("{nr} {ng} {nb}\n"));
            }
        }
    }
    fs::write(path, s).unwrap();
}

#[test]
fn full_cli_workflow_preserves_original_and_enforces_contracts() {
    let dir = tempdir().unwrap();
    // Include spaces in directory and filename to verify safe path handling.
    let work = dir.path().join("my photo shoot");
    fs::create_dir_all(&work).unwrap();
    let input = work.join("test scene.png");
    write_test_png(&input);
    let orig_hash_before = lumasway_store::sha256_file(&input).unwrap();

    let project = work.join("scene.photoproj");
    let lut_file = work.join("warm.cube");
    write_non_identity_lut(&lut_file);
    let plan_file = work.join("plan.json");
    let preview_file = work.join("preview.jpg");
    let export_tif = work.join("final.tif");
    let export_jpg = work.join("web.jpg");

    let (code, schema) = run_json(&["schema", "--json"]);
    assert_eq!(code, 0);
    assert_eq!(schema["ok"], true);
    assert!(schema["result"]["controls"].as_array().unwrap().len() >= 15);

    let (code, lic) = run_json(&["licenses", "--json"]);
    assert_eq!(code, 0);
    assert_eq!(lic["result"]["projectLicense"], "Apache-2.0");

    let (code, created) = run_json(&[
        "project",
        "create",
        "--input",
        input.to_str().unwrap(),
        "--project",
        project.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(created["result"]["currentRevision"], 0);

    let (code, inspected) = run_json(&[
        "inspect",
        "--project",
        project.to_str().unwrap(),
        "--include-stats",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert!(inspected["result"]["stats"]["lumaP50"].is_number());

    let (code, lut_res) = run_json(&[
        "lut",
        "import",
        "--project",
        project.to_str().unwrap(),
        "--file",
        lut_file.to_str().unwrap(),
        "--name",
        "Warm Boost",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(lut_res["result"]["size"], 2);

    // Privacy gate: preview mode without --allow-media-to must fail with exit code 8.
    let (code, refused) = run_json(&[
        "ai",
        "plan",
        "--project",
        project.to_str().unwrap(),
        "--profile",
        "mock",
        "--input-mode",
        "preview",
        "--prompt",
        "cool sky",
        "--json",
    ]);
    assert_eq!(code, 8);
    assert_eq!(refused["ok"], false);
    assert_eq!(refused["error"]["code"], "ERR_POLICY_REFUSED");

    // Summary mode offline mock plan.
    let (code, ai_res) = run_json(&[
        "ai",
        "plan",
        "--project",
        project.to_str().unwrap(),
        "--profile",
        "mock",
        "--input-mode",
        "summary",
        "--prompt",
        "Keep sky detail and cool slightly",
        "--out",
        plan_file.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(ai_res["result"]["sentImageBytes"], 0);
    assert!(plan_file.exists());

    let (code, val_res) = run_json(&[
        "recipe",
        "validate",
        "--project",
        project.to_str().unwrap(),
        "--plan",
        plan_file.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(val_res["result"]["valid"], true);

    let (code, dry) = run_json(&[
        "recipe",
        "apply",
        "--project",
        project.to_str().unwrap(),
        "--plan",
        plan_file.to_str().unwrap(),
        "--dry-run",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(dry["result"]["applied"], false);
    assert_eq!(dry["result"]["dryRun"], true);

    let (code, prev) = run_json(&[
        "preview",
        "--project",
        project.to_str().unwrap(),
        "--plan",
        plan_file.to_str().unwrap(),
        "--out",
        preview_file.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert!(prev["result"]["bytesWritten"].as_u64().unwrap() > 0);

    let (code, applied) = run_json(&[
        "recipe",
        "apply",
        "--project",
        project.to_str().unwrap(),
        "--plan",
        plan_file.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(applied["result"]["applied"], true);
    assert_eq!(applied["result"]["committedRevision"], 1);

    // Idempotent replay succeeds with exit 0 and idempotentReplay: true.
    let (code, replay) = run_json(&[
        "recipe",
        "apply",
        "--project",
        project.to_str().unwrap(),
        "--plan",
        plan_file.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(replay["result"]["idempotentReplay"], true);
    assert_eq!(replay["result"]["committedRevision"], 1);

    // Preset apply + undo + redo.
    let (code, preset_res) = run_json(&[
        "preset",
        "apply",
        "--project",
        project.to_str().unwrap(),
        "--preset",
        "airy-daylight",
        "--strength",
        "0.6",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(preset_res["result"]["committedRevision"], 2);

    let (code, undone) = run_json(&[
        "history",
        "undo",
        "--project",
        project.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(undone["result"]["currentRevision"], 3);

    let (code, redone) = run_json(&[
        "history",
        "redo",
        "--project",
        project.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(redone["result"]["currentRevision"], 4);

    // Export 16-bit TIFF and JPEG, and verify original asset overwrite is refused.
    let (code, refused_ow) = run_json(&[
        "export",
        "--project",
        project.to_str().unwrap(),
        "--out",
        input.to_str().unwrap(),
        "--overwrite",
        "--json",
    ]);
    assert_eq!(code, 8);
    assert_eq!(refused_ow["error"]["code"], "ERR_POLICY_REFUSED");

    let (code, tif) = run_json(&[
        "export",
        "--project",
        project.to_str().unwrap(),
        "--out",
        export_tif.to_str().unwrap(),
        "--format",
        "tiff16",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert!(tif["result"]["bytesWritten"].as_u64().unwrap() > 0);

    let (code, jpg) = run_json(&[
        "export",
        "--project",
        project.to_str().unwrap(),
        "--out",
        export_jpg.to_str().unwrap(),
        "--format",
        "jpeg",
        "--quality",
        "90",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert!(jpg["result"]["bytesWritten"].as_u64().unwrap() > 0);

    // Original file hash must be bit-identical before and after entire workflow.
    let orig_hash_after = lumasway_store::sha256_file(&input).unwrap();
    assert_eq!(orig_hash_before, orig_hash_after);
}

#[test]
fn reference_comparison_measures_an_unapplied_plan_without_writing() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("color.png");
    let project = dir.path().join("scene.photoproj");
    let plan = dir.path().join("mono.json");
    write_test_png(&input);
    let (input, project, plan) = (
        input.to_str().unwrap(),
        project.to_str().unwrap(),
        plan.to_str().unwrap(),
    );
    let (code, created) = run_json(&[
        "project", "create", "--input", input, "--project", project, "--portable", "--json",
    ]);
    assert_eq!(code, 0, "{created}");
    let manifest = std::path::Path::new(project).join("manifest.json");
    let manifest_before = fs::read(&manifest).unwrap();
    let original_before = fs::read(input).unwrap();
    let mut draft = serde_json::json!({
        "schemaVersion": 1,
        "assetId": created["result"]["assetId"],
        "baseRevision": 0,
        "requestId": "scope-draft",
        "operations": [{"op": "set", "id": "color.saturation", "value": -100.0}]
    });
    fs::write(plan, draft.to_string()).unwrap();

    let (code, report) = run_json(&[
        "compare", "--project", project, "--reference", input, "--plan", plan, "--json",
    ]);
    assert_eq!(code, 0, "{report}");
    let result = &report["result"];
    assert_eq!(result["baseRevision"], 0);
    assert_eq!(result["current"], result["reference"]);
    assert_eq!(result["current"]["classification"], "raster");
    assert!(result["reference"]["midtones"]["neutralRatio"].as_f64().unwrap() < 1.0);
    assert_eq!(result["candidate"]["midtones"]["neutralRatio"], 1.0);
    assert!(result["candidate"]["midtones"]["hueRatios"].as_array().unwrap()
        .iter().all(|ratio| ratio == 0.0));
    assert_eq!(fs::read(&manifest).unwrap(), manifest_before);
    assert_eq!(fs::read(input).unwrap(), original_before);

    let samples_file = dir.path().join("samples.json");
    let samples_path = samples_file.to_str().unwrap();
    let mut samples = serde_json::json!([{
        "label": "jacket",
        "current": {"x": 0.05, "y": 0.05, "width": 0.25, "height": 0.25},
        "reference": {"x": 0.6, "y": 0.6, "width": 0.25, "height": 0.25}
    }]);
    fs::write(samples_path, samples.to_string()).unwrap();
    let (code, sampled) = run_json(&[
        "compare", "--project", project, "--reference", input,
        "--plan", plan, "--samples", samples_path, "--json",
    ]);
    assert_eq!(code, 0, "{sampled}");
    let current = &sampled["result"]["current"]["samples"][0];
    let reference = &sampled["result"]["reference"]["samples"][0];
    let candidate = &sampled["result"]["candidate"]["samples"][0];
    assert_eq!(current["label"], "jacket");
    assert_eq!(current["pixelCount"], 108);
    assert_ne!(current["meanSrgb"], reference["meanSrgb"]);
    assert_eq!(candidate["region"], current["region"]);
    assert!(candidate["chroma"].as_f64().unwrap() < 1.0);
    assert!(candidate["hueDegrees"].is_null());

    samples[0]["reference"]["x"] = 0.9.into();
    fs::write(samples_path, samples.to_string()).unwrap();
    let (code, invalid) = run_json(&[
        "compare", "--project", project, "--reference", input, "--samples", samples_path, "--json",
    ]);
    assert_eq!(code, 2, "{invalid}");
    assert_eq!(invalid["error"]["code"], "ERR_INVALID_INPUT");

    draft["baseRevision"] = 1.into();
    fs::write(plan, draft.to_string()).unwrap();
    let (code, stale) = run_json(&[
        "compare", "--project", project, "--reference", input, "--plan", plan, "--json",
    ]);
    assert_eq!(code, 6, "{stale}");
    assert_eq!(stale["error"]["code"], "ERR_REVISION_CONFLICT");
    assert_eq!(fs::read(&manifest).unwrap(), manifest_before);
    assert_eq!(fs::read(input).unwrap(), original_before);
}

#[test]
fn mcp_stdio_server_handles_initialize_list_and_tool_calls() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("mcp.png");
    write_test_png(&input);
    let project = dir.path().join("mcp.photoproj");
    let export_out = dir.path().join("mcp_out.jpg");
    let samples_path = dir.path().join("samples.json");
    let samples = serde_json::json!([{
        "label": "light",
        "current": {"x": 0.7, "y": 0.5, "width": 0.2, "height": 0.2},
        "reference": {"x": 0.6, "y": 0.5, "width": 0.2, "height": 0.2}
    }]);
    fs::write(&samples_path, samples.to_string()).unwrap();

    let (code, _) = run_json(&[
        "project",
        "create",
        "--input",
        input.to_str().unwrap(),
        "--project",
        project.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);

    let mut child = Command::new(lumasway_bin())
        .arg("mcp")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn lumasway mcp");

    {
        let stdin = child.stdin.as_mut().unwrap();
        let reqs = [
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 1,
                "method": "initialize",
                "params": {"protocolVersion": "2025-06-18", "clientInfo": {"name": "test", "version": "1"}}
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "method": "notifications/initialized"
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/list"
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 3,
                "method": "tools/call",
                "params": {
                    "name": "apply_preset",
                    "arguments": {
                        "project": project.to_str().unwrap(),
                        "presetId": "cinematic-cool",
                        "requestId": "mcp-preset-1",
                        "strength": 0.8
                    }
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 4,
                "method": "tools/call",
                "params": {
                    "name": "export_image",
                    "arguments": {
                        "project": project.to_str().unwrap(),
                        "out": export_out.to_str().unwrap(),
                        "format": "jpeg"
                    }
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 5,
                "method": "tools/call",
                "params": {
                    "name": "compare_grading",
                    "arguments": {"project": project, "reference": input, "samples": samples}
                }
            }),
        ];
        for r in reqs {
            writeln!(stdin, "{r}").unwrap();
        }
    }

    let output = child.wait_with_output().unwrap();
    assert!(output.status.success());
    let stdout = String::from_utf8_lossy(&output.stdout);
    let replies: Vec<Value> = stdout
        .lines()
        .filter(|l| !l.trim().is_empty())
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(replies.len(), 5);
    assert_eq!(replies[0]["result"]["protocolVersion"], "2025-06-18");
    assert!(replies[1]["result"]["tools"].as_array().unwrap().len() >= 8);
    assert_eq!(replies[2]["result"]["isError"], false);
    assert_eq!(replies[2]["result"]["structuredContent"]["committedRevision"], 1);
    assert_eq!(replies[3]["result"]["isError"], false);
    assert!(export_out.exists());
    assert_eq!(replies[4]["result"]["isError"], false);
    let (code, comparison) = run_json(&[
        "compare", "--project", project.to_str().unwrap(),
        "--reference", input.to_str().unwrap(), "--samples", samples_path.to_str().unwrap(), "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(replies[4]["result"]["structuredContent"], comparison["result"]);
    assert!(comparison["result"]["candidate"].is_null());
    assert_ne!(comparison["result"]["current"], comparison["result"]["reference"]);
    assert!(comparison["result"]["analysisDiff"]["radarDeltas"].is_array());
    assert_eq!(
        comparison["result"]["analysisDiff"]["radarDeltas"]
            .as_array()
            .unwrap()
            .len(),
        6
    );
    assert!(comparison["result"]["currentAnalysis"]["tonal"]["zones"].is_array());
    assert_eq!(
        comparison["result"]["currentAnalysis"]["tonal"]["zones"]
            .as_array()
            .unwrap()
            .len(),
        11
    );

    // Standalone read-only file analysis and project analysis with broadcast scopes.
    let (code, standalone) = run_json(&[
        "analyze",
        "--file",
        input.to_str().unwrap(),
        "--include-scopes",
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(standalone["ok"], true);
    assert!(standalone["result"]["analysis"]["palette"].is_array());
    assert!(standalone["result"]["analysis"]["harmony"]["kind"].is_string());
    assert!(standalone["result"]["scopes"]["lumaWaveformB64"].is_string());
    assert!(standalone["result"]["scopes"]["vectorscopeB64"].is_string());

    let (code, proj_analyzed) = run_json(&[
        "analyze",
        "--project",
        project.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(proj_analyzed["result"]["baseRevision"], 1);
    assert!(proj_analyzed["result"]["scopes"].is_null());
}

#[test]
fn provider_catalog_auth_lifecycle_and_zero_secret_leakage() {
    let dir = tempdir().unwrap();
    let auth_file = dir.path().join("auth.json");

    let run_with_auth = |args: &[&str], stdin_data: Option<&str>| -> (i32, Value, String) {
        let mut cmd = Command::new(lumasway_bin());
        cmd.args(args)
            .env("LUMASWAY_AUTH_FILE", &auth_file)
            .env_remove("LUMASWAY_API_KEY")
            .env_remove("GLM_CODING_API_KEY")
            .env_remove("ZHIPU_API_KEY")
            .env_remove("GLM_API_KEY")
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        if stdin_data.is_some() {
            cmd.stdin(Stdio::piped());
        }
        let mut child = cmd.spawn().unwrap();
        if let Some(data) = stdin_data {
            child
                .stdin
                .as_mut()
                .unwrap()
                .write_all(data.as_bytes())
                .unwrap();
        }
        let out = child.wait_with_output().unwrap();
        let code = out.status.code().unwrap_or(-1);
        let stdout_str = String::from_utf8_lossy(&out.stdout).to_string();
        let val: Value = serde_json::from_str(&stdout_str).unwrap_or_else(|e| {
            panic!("invalid JSON stdout: {e}\nstdout={stdout_str}\nstderr={}", String::from_utf8_lossy(&out.stderr))
        });
        (code, val, stdout_str)
    };

    // 1. Provider list exposes Coding Plans, OAuth subscriptions, and policy advisories.
    let (code, listed, _) = run_with_auth(&["provider", "list", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(listed["ok"], true);
    let providers = listed["result"]["providers"].as_array().unwrap();
    assert!(providers.iter().any(|p| p["id"] == "chatgpt-codex" && p["authMethod"] == "oauthPkceBrowser" && p["defaultModel"] == "gpt-5.3-codex"));
    assert!(providers.iter().any(|p| p["id"] == "github-copilot" && p["authMethod"] == "oauthDeviceCode"));
    assert!(providers.iter().any(|p| p["id"] == "kimi-code" && p["authMethod"] == "apiKeyOrDeviceCode"));
    assert!(providers.iter().any(|p| p["id"] == "kimi-global" && p["baseUrl"] == "https://api.moonshot.ai/v1"));
    assert!(providers.iter().any(|p| p["id"] == "glm-coding" && p["category"] == "codingPlan" && p["defaultModel"] == "glm-5"));
    assert!(providers.iter().any(|p| p["id"] == "minimax-coding" && p["protocol"] == "anthropicMessages" && p["anthropicBearerAuth"] == true));
    assert!(providers.iter().any(|p| p["id"] == "bailian-coding" && p["category"] == "codingPlan" && p["defaultModel"] == "qwen3.5-plus"));
    assert!(providers.iter().any(|p| p["id"] == "volcengine-coding" && p["defaultModel"] == "ark-code-latest"));
    assert!(
        listed["result"]["advisories"]
            .as_array()
            .unwrap()
            .iter()
            .any(|a| a["id"] == "anthropic-claude-subscription")
    );

    // 2. Save a Coding Plan key safely via stdin and verify zero secret leakage across commands.
    let secret = "sk-glm-coding-super-secret-token-999";
    let (code, login_res, login_stdout) = run_with_auth(
        &["auth", "login", "--profile", "glm-coding", "--api-key-stdin", "--json"],
        Some(secret),
    );
    assert_eq!(code, 0);
    assert_eq!(login_res["result"]["status"]["authenticated"], true);
    assert_eq!(login_res["result"]["status"]["authKind"], "apiKey");
    assert!(!login_stdout.contains(secret));

    let (code, status_res, status_stdout) =
        run_with_auth(&["auth", "status", "--profile", "glm-coding", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(status_res["result"]["status"]["authenticated"], true);
    assert!(!status_stdout.contains(secret));

    let (code, doctor_res, doctor_stdout) = run_with_auth(&["doctor", "--json"], None);
    assert_eq!(code, 0);
    assert!(
        doctor_res["result"]["authenticatedProviders"]
            .as_array()
            .unwrap()
            .iter()
            .any(|v| v == "glm-coding")
    );
    assert!(!doctor_stdout.contains(secret));

    // 3. Offline provider test succeeds with zero network requests.
    let (code, test_res, _) =
        run_with_auth(&["provider", "test", "--profile", "mock", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(test_res["result"]["ok"], true);
    assert_eq!(test_res["result"]["provider"], "mock");

    // 4. Logout cleanly clears the stored credential.
    let (code, logout_res, _) =
        run_with_auth(&["auth", "logout", "--profile", "glm-coding", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(logout_res["result"]["removed"], true);

    let (code, after_logout, _) =
        run_with_auth(&["auth", "status", "--profile", "glm-coding", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(after_logout["result"]["status"]["authenticated"], false);

    // 5. Named BYOK connection profile lifecycle + local runtime discovery + mock models.
    let (code, saved_prof, saved_stdout) = run_with_auth(
        &[
            "provider",
            "profile",
            "save",
            "--name",
            "my-siliconflow",
            "--provider",
            "siliconflow",
            "--model",
            "Qwen/Qwen2.5-VL-72B-Instruct",
            "--api-key-stdin",
            "--json",
        ],
        Some("sk-sf-secret-999"),
    );
    assert_eq!(code, 0);
    assert_eq!(saved_prof["result"]["profile"]["name"], "my-siliconflow");
    assert_eq!(saved_prof["result"]["savedApiKey"], true);
    assert!(!saved_stdout.contains("sk-sf-secret-999"));

    let (code, listed_profs, _) = run_with_auth(&["provider", "profile", "list", "--json"], None);
    assert_eq!(code, 0);
    assert!(
        listed_profs["result"]["profiles"]
            .as_array()
            .unwrap()
            .iter()
            .any(|p| p["name"] == "my-siliconflow" && p["providerId"] == "siliconflow")
    );

    let (code, del_prof, _) = run_with_auth(
        &["provider", "profile", "delete", "--name", "my-siliconflow", "--json"],
        None,
    );
    assert_eq!(code, 0);
    assert_eq!(del_prof["result"]["removed"], true);

    let (code, models_res, _) =
        run_with_auth(&["provider", "models", "--profile", "mock", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(models_res["result"]["models"][0]["id"], "lumasway-kb-advisor-v2");

    let (code, local_res, _) = run_with_auth(&["provider", "local", "--json"], None);
    assert_eq!(code, 0);
    let runtimes = local_res["result"]["runtimes"].as_array().unwrap();
    assert!(runtimes.iter().any(|r| r["provider"] == "ollama"));
    assert!(runtimes.iter().any(|r| r["provider"] == "lmstudio"));
}

#[test]
fn native_connections_use_only_their_assigned_credentials() {
    use std::io::{BufRead, BufReader};
    use std::net::TcpListener;
    use std::time::Duration;

    let dir = tempdir().unwrap();
    let auth_file = dir.path().join("auth.json");
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let endpoint = format!("http://{}/v1", listener.local_addr().unwrap());
    let server = std::thread::spawn(move || {
        let deadline = std::time::Instant::now() + Duration::from_secs(10);
        let mut requests = Vec::new();
        while requests.len() < 2 && std::time::Instant::now() < deadline {
            let mut socket = match listener.accept() {
                Ok((socket, _)) => socket,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    std::thread::sleep(Duration::from_millis(10));
                    continue;
                }
                Err(e) => panic!("{e}"),
            };
            // Darwin can inherit nonblocking mode from the listener.
            socket.set_nonblocking(false).unwrap();
            socket.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
            let mut reader = BufReader::new(&mut socket);
            let mut request = String::new();
            loop {
                let mut line = String::new();
                if reader.read_line(&mut line).unwrap() == 0 || line == "\r\n" {
                    break;
                }
                request.push_str(&line);
            }
            requests.push(request.to_ascii_lowercase());
            let body = r#"{"data":[{"id":"synthetic-model"}]}"#;
            write!(socket, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len()).unwrap();
        }
        requests
    });

    let run = |args: &[&str], reference_available: bool| {
        let mut cmd = Command::new(lumasway_bin());
        cmd.args(args)
            .env("LUMASWAY_AUTH_FILE", &auth_file)
            .env("LUMASWAY_API_KEY", "synthetic-unrelated-key")
            .env("LUMASWAY_BASE_URL", &endpoint)
            .env("OPENAI_API_KEY", "synthetic-provider-key")
            .env_remove("LUMASWAY_TEST_SCOPED_INFERENCE_KEY");
        if reference_available {
            cmd.env("LUMASWAY_TEST_SCOPED_INFERENCE_KEY", "synthetic-profile-key");
        }
        cmd.output().unwrap()
    };

    let save = run(&[
        "--json", "provider", "profile", "save", "--name", "studio", "--provider", "custom",
        "--base-url", &endpoint, "--credential-env", "LUMASWAY_TEST_SCOPED_INFERENCE_KEY",
    ], true);
    assert!(save.status.success(), "{}", String::from_utf8_lossy(&save.stdout));
    assert!(!fs::read_to_string(&auth_file).unwrap().contains("synthetic-profile-key"));

    let missing = run(&["--json", "provider", "models", "--profile", "studio"], false);
    assert_eq!(missing.status.code(), Some(4));
    let pinned = run(&["--json", "provider", "models", "--profile", "openai", "--base-url", &endpoint], true);
    assert_eq!(pinned.status.code(), Some(2));
    let moved = run(&[
        "--json", "provider", "profile", "save", "--name", "studio", "--provider", "custom",
        "--base-url", &format!("{endpoint}/other"), "--credential-env", "LUMASWAY_TEST_SCOPED_INFERENCE_KEY",
    ], true);
    assert_eq!(moved.status.code(), Some(2));

    let scoped = run(&["--json", "provider", "models", "--profile", "studio"], true);
    assert!(scoped.status.success(), "{}", String::from_utf8_lossy(&scoped.stdout));
    fs::write(&auth_file, "deliberately invalid credential store").unwrap();
    let local = run(&["--json", "provider", "models", "--profile", "ollama", "--base-url", &endpoint], true);
    assert!(local.status.success(), "{}", String::from_utf8_lossy(&local.stdout));

    let requests = server.join().unwrap();
    assert_eq!(requests.len(), 2);
    assert!(requests[0].contains("authorization: bearer synthetic-profile-key"));
    assert!(!requests[1].contains("authorization:"));
    assert!(requests.iter().all(|req| !req.contains("synthetic-unrelated-key") && !req.contains("synthetic-provider-key")));
}

#[test]
fn cli_provider_test_falls_back_to_ping_on_404_models_endpoint() {
    use std::io::Read;
    use std::net::TcpListener;
    use std::time::Duration;

    let dir = tempdir().unwrap();
    let auth_file = dir.path().join("auth.json");
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let endpoint = format!("http://{}/v1", listener.local_addr().unwrap());

    let server = std::thread::spawn(move || {
        let mut paths = Vec::new();
        for _ in 0..2 {
            let (mut socket, _) = listener.accept().unwrap();
            socket.set_nonblocking(false).unwrap();
            socket.set_read_timeout(Some(Duration::from_secs(3))).unwrap();
            let mut raw = Vec::new();
            let mut buf = [0u8; 4096];
            let mut header_end: Option<usize> = None;
            let mut content_length: usize = 0;
            loop {
                match socket.read(&mut buf) {
                    Ok(0) => break,
                    Ok(n) => {
                        raw.extend_from_slice(&buf[..n]);
                        if header_end.is_none()
                            && let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n")
                        {
                            header_end = Some(pos + 4);
                            let headers = String::from_utf8_lossy(&raw[..pos + 4]);
                            for line in headers.lines() {
                                if let Some((k, v)) = line.split_once(':')
                                    && k.eq_ignore_ascii_case("content-length")
                                {
                                    content_length = v.trim().parse().unwrap_or(0);
                                }
                            }
                        }
                        if let Some(hend) = header_end
                            && raw.len() >= hend + content_length
                        {
                            break;
                        }
                    }
                    Err(_) => break,
                }
            }
            let req = String::from_utf8_lossy(&raw).to_string();
            let first = req.lines().next().unwrap_or("").to_string();
            paths.push(first.clone());
            let (status, body) = if first.starts_with("GET /v1/models") {
                ("404 Not Found", r#"{"error":"not supported"}"#)
            } else {
                ("200 OK", r#"{"choices":[{"message":{"content":"OK"}}]}"#)
            };
            let resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            socket.write_all(resp.as_bytes()).unwrap();
            socket.flush().unwrap();
        }
        paths
    });

    let save_out = Command::new(lumasway_bin())
        .args([
            "--json",
            "provider",
            "profile",
            "save",
            "--name",
            "coding-gw",
            "--provider",
            "custom",
            "--base-url",
            &endpoint,
            "--model",
            "gpt-5-mini",
            "--api-key-stdin",
        ])
        .env("LUMASWAY_AUTH_FILE", &auth_file)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .and_then(|mut child| {
            child.stdin.as_mut().unwrap().write_all(b"sk-gw-test-key")?;
            child.wait_with_output()
        })
        .unwrap();
    assert!(save_out.status.success(), "{}", String::from_utf8_lossy(&save_out.stderr));

    let test_out = Command::new(lumasway_bin())
        .args(["--json", "provider", "test", "--profile", "coding-gw"])
        .env("LUMASWAY_AUTH_FILE", &auth_file)
        .output()
        .unwrap();
    assert!(test_out.status.success(), "{}", String::from_utf8_lossy(&test_out.stderr));
    let val: Value = serde_json::from_slice(&test_out.stdout).unwrap();
    assert_eq!(val["ok"], true);
    assert_eq!(val["result"]["ok"], true);
    assert_eq!(val["result"]["httpStatus"], 200);
    assert_eq!(val["result"]["model"], "gpt-5-mini");

    let paths = server.join().unwrap();
    assert_eq!(paths.len(), 2);
    assert!(paths[0].starts_with("GET /v1/models"));
    assert!(paths[1].starts_with("POST /v1/chat/completions"));
}

#[test]
fn cli_crop_exif_and_streaming_keep_the_machine_output_stable() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("original.png");
    let project = dir.path().join("edit.photoproj");
    let export = dir.path().join("result.jpg");
    write_test_png(&source);
    let original_bytes = fs::read(&source).unwrap();
    let source_path = source.to_str().unwrap();
    let project_path = project.to_str().unwrap();
    let export_path = export.to_str().unwrap();
    assert_eq!(
        run_json(&[
            "project",
            "create",
            "--input",
            source_path,
            "--project",
            project_path,
            "--json"
        ])
        .0,
        0
    );

    let (_, normal) = run_json(&["inspect", "--project", project_path, "--json"]);
    let result = &normal["result"];
    assert!(!result.as_object().unwrap().contains_key("sourceExif"));
    let (_, with_exif) = run_json(&[
        "inspect",
        "--project",
        project_path,
        "--include-exif",
        "--json",
    ]);
    assert_eq!(with_exif["result"]["sourceExif"], Value::Null);

    let plan = dir.path().join("edit.json");
    fs::write(&plan, serde_json::to_vec(&serde_json::json!({
        "schemaVersion": 1,
        "assetId": result["project"]["assetId"],
        "baseRevision": 0,
        "requestId": "geometry-and-metadata",
        "operations": [
            {"op": "set", "id": "geometry.rotate90", "value": 90},
            {"op": "set", "id": "geometry.crop", "value": {"x": 0.25, "y": 0.25, "width": 0.5, "height": 0.5}},
            {"op": "set", "id": "metadata.exif", "value": {"artist": "弄影", "iso": "400", "exposureTime": "1/125"}}
        ]
    })).unwrap()).unwrap();
    for action in ["validate", "apply"] {
        let (code, result) = run_json(&[
            "recipe",
            action,
            "--project",
            project_path,
            "--plan",
            plan.to_str().unwrap(),
            "--json",
        ]);
        assert_eq!(code, 0, "{result}");
    }
    let (code, report) = run_json(&[
        "export",
        "--project",
        project_path,
        "--out",
        export_path,
        "--json",
    ]);
    assert_eq!(code, 0, "{report}");
    let rendered = lumasway_imaging::decode_file(&export, None).unwrap();
    assert_eq!((rendered.width, rendered.height), (18, 24));
    let reimport = dir.path().join("reimport.photoproj");
    assert_eq!(
        run_json(&[
            "project",
            "create",
            "--input",
            export_path,
            "--project",
            reimport.to_str().unwrap(),
            "--json"
        ])
        .0,
        0
    );
    let (code, result) = run_json(&[
        "inspect",
        "--project",
        reimport.to_str().unwrap(),
        "--include-exif",
        "--json",
    ]);
    assert_eq!(code, 0, "{result}");
    let fields = &result["result"]["sourceExif"]["fields"];
    assert_eq!(fields["artist"], "弄影");
    assert_eq!(fields["iso"], "400");
    assert_eq!(fields["exposureTime"], "1/125");

    let args = [
        "ai",
        "plan",
        "--project",
        project_path,
        "--profile",
        "mock",
        "--prompt",
        "Make it black and white",
        "--json",
    ];
    let normal = Command::new(lumasway_bin()).args(args).output().unwrap();
    let streamed = Command::new(lumasway_bin())
        .args(args)
        .arg("--stream")
        .output()
        .unwrap();
    assert!(normal.status.success() && streamed.status.success());
    assert_eq!(normal.stdout, streamed.stdout);
    assert!(normal.stderr.is_empty());
    assert!(!streamed.stderr.is_empty());

    assert_eq!(
        run_json(&["history", "undo", "--project", project_path, "--json"]).0,
        0
    );
    let (_, undone) = run_json(&["inspect", "--project", project_path, "--json"]);
    let undone_recipe = &undone["result"]["project"]["recipe"];
    assert_eq!(undone_recipe["geometryRotate90"], 0);
    assert_eq!(undone_recipe["geometryCrop"]["width"], 1.0);
    assert_eq!(undone_recipe["metadataExif"], Value::Null);
    assert_eq!(fs::read(&source).unwrap(), original_bytes);
}
