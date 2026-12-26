use serde_json::{Value, json};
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

fn cli_result(args: &[&str]) -> Value {
    let (code, mut envelope) = run_json(&[args, &["--json"]].concat());
    assert_eq!(code, 0, "{args:?} returned {envelope}");
    envelope["result"].take()
}

fn mcp_call(name: &str, arguments: Value) -> Value {
    let mut child = Command::new(lumasway_bin())
        .arg("mcp")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let request = json!({
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": {"name": name, "arguments": arguments}
    });
    writeln!(child.stdin.take().unwrap(), "{request}").unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success());
    let mut reply: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert!(reply["result"]["isError"].is_boolean(), "{name}: {reply}");
    reply["result"].take()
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
fn photo_info_matches_mcp_and_does_not_invent_capture_data() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("untagged.png");
    write_test_png(&source);
    let result = cli_result(&["photo-info", source.to_str().unwrap()]);
    assert_eq!(result["metadata"]["timeSource"], "file-mtime");
    assert_eq!(result["metadata"]["width"], 48);
    assert_eq!(result["metadata"]["height"], 36);
    assert!(result["metadata"]["focusPointNorm"].is_null());
    assert!(result["metadata"]["meteringMode"].is_null());
    assert_eq!(mcp_call("photo_info", json!({"file": source}))["structuredContent"], result);

    let jpeg = dir.path().join("tagged.jpg");
    let fields = serde_json::from_value(json!({
        "make": "Test Camera", "dateTimeOriginal": "2026:11:20 11:12:13",
        "iso": "640", "exposureTime": "1/250", "focalLength": "35",
        "artist": "private-credit"
    })).unwrap();
    lumasway_imaging::export_image_with_metadata(
        &lumasway_imaging::RenderedImage {
            width: 8, height: 8, target_color_space: lumasway_color::TargetColorSpace::Srgb,
            pixels: vec![[0.5; 3]; 64],
        },
        &jpeg,
        lumasway_imaging::ExportOptions {
            format: lumasway_imaging::ExportFormat::Jpeg,
            jpeg_quality: 90,
        },
        Some(&fields),
        &|| false,
    ).unwrap();
    let result = cli_result(&["photo-info", jpeg.to_str().unwrap()]);
    assert_eq!(mcp_call("photo_info", json!({"file": jpeg}))["structuredContent"], result);
    assert_eq!(result["metadata"]["iso"], 640);
    assert_eq!(result["metadata"]["timeSource"], "exif-original");
    assert_eq!(result["metadata"]["cameraMake"], "Test Camera");
    assert_eq!(result["metadata"]["focalLengthMm"], 35.0);
    assert!(!result.to_string().contains("private-credit"));
    assert!(!result.to_string().contains(jpeg.to_str().unwrap()));
    fs::remove_file(&jpeg).unwrap();
    assert_ne!(run_json(&["photo-info", jpeg.to_str().unwrap(), "--json"]).0, 0);
    assert_eq!(mcp_call("photo_info", json!({"file": jpeg}))["isError"], true);
}

#[test]
fn xmp_import_previews_only_global_edits_and_checks_the_revision() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("scene.png");
    write_test_png(&input);
    let project = dir.path().join("scene.photoproj");
    let file = dir.path().join("local and global.xmp");
    let manifest = project.join("manifest.json");
    let (p, f) = (project.to_str().unwrap(), file.to_str().unwrap());
    cli_result(&["project", "create", "--input", input.to_str().unwrap(), "--project", p]);
    let before = fs::read(&manifest).unwrap();
    fs::write(&file, r#"<x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description xmlns:crs="http://ns.adobe.com/camera-raw-settings/1.0/" crs:Exposure2012="+1.00">
            <crs:MaskGroupBasedCorrections><rdf:Seq>
                <rdf:li crs:Exposure2012="+3.00" />
            </rdf:Seq></crs:MaskGroupBasedCorrections>
        </rdf:Description></rdf:RDF></x:xmpmeta>"#).unwrap();
    let command = [
        "preset", "import", "--project", p, "--file", f, "--strength", "0.5",
        "--base-revision", "0", "--request-id", "import-one",
    ];
    let preview = cli_result(&[&command[..], &["--dry-run"]].concat());
    assert_eq!(preview["format"], "xmp");
    assert_eq!(preview["skipped"], json!(["MaskGroupBasedCorrections"]));
    assert!(!preview["warnings"].as_array().unwrap().is_empty());
    assert_eq!(preview["plan"]["operations"].as_array().unwrap().len(), 1);
    assert_eq!(preview["receipt"]["dryRun"], true);
    assert_eq!(preview["receipt"]["recipe"]["lightExposure"], 0.5);
    let mut args = json!({
        "project": project, "file": file, "strength": 0.5,
        "baseRevision": 0, "requestId": "import-one"
    });
    assert_eq!(mcp_call("import_preset", args.clone())["structuredContent"], preview);
    assert_eq!(mcp_call("import_preset", json!({"project": p, "file": f, "dryRun": false}))["isError"], true);
    assert_eq!(mcp_call("import_preset", json!({"project": p, "file": f, "dryRun": "false"}))["isError"], true);
    let (code, invalid) = run_json(&[
        "preset", "import", "--project", p, "--file", f, "--strength", "1.01", "--json",
    ]);
    assert_eq!(code, 2, "{invalid}");
    assert_eq!(fs::read(&manifest).unwrap(), before);
    let plan = dir.path().join("preview-plan.json");
    fs::write(&plan, preview["plan"].to_string()).unwrap();

    args["dryRun"] = false.into();
    let applied = mcp_call("import_preset", args);
    assert_eq!(applied["structuredContent"]["receipt"]["committedRevision"], 1);
    assert_eq!(applied["structuredContent"]["receipt"]["recipe"], preview["receipt"]["recipe"]);
    assert_eq!(cli_result(&command)["receipt"]["idempotentReplay"], true);
    let stale_output = dir.path().join("stale.png");
    let (code, stale) = run_json(&[
        "preview", "--project", p, "--plan", plan.to_str().unwrap(),
        "--out", stale_output.to_str().unwrap(), "--strength", "0.5", "--json",
    ]);
    assert_eq!(code, 6, "{stale}");
    assert!(!stale_output.exists());
    let (code, stale) = run_json(&[
        "preset", "import", "--project", p, "--file", f, "--base-revision", "0",
        "--request-id", "new-request", "--json",
    ]);
    assert_eq!(code, 6, "{stale}");
    assert_eq!(stale["error"]["code"], "ERR_REVISION_CONFLICT");
    fs::write(&file, "<not-xmp>").unwrap();
    assert_eq!(run_json(&["preset", "import", "--project", p, "--file", f, "--json"]).0, 2);
    assert_eq!(cli_result(&["inspect", "--project", p])["project"]["currentRevision"], 1);
    assert_eq!(cli_result(&["history", "undo", "--project", p])["recipe"]["lightExposure"], 0.0);
}

#[test]
fn preset_learn_from_a_photo_pair_produces_a_reviewable_plan() {
    let dir = tempdir().unwrap();
    let before = dir.path().join("before.png");
    let after = dir.path().join("after.png");
    let mut image = lumasway_imaging::RenderedImage {
        width: 64,
        height: 48,
        target_color_space: lumasway_color::TargetColorSpace::Srgb,
        pixels: Vec::with_capacity(64 * 48),
    };
    for y in 0..48 {
        for x in 0..64 {
            let r = 0.12 + 0.62 * x as f32 / 63.0;
            let g = 0.10 + 0.65 * y as f32 / 47.0;
            image.pixels.push([r, g, (r + g) * 0.5]);
        }
    }
    let opts = lumasway_imaging::ExportOptions {
        format: lumasway_imaging::ExportFormat::Png,
        jpeg_quality: 95,
    };
    lumasway_imaging::export_image(&image, &before, opts).unwrap();
    for rgb in &mut image.pixels {
        *rgb = rgb.map(|v| v * 1.2);
    }
    lumasway_imaging::export_image(&image, &after, opts).unwrap();

    // Learn from a separate pair and bind the resulting plan to the target project.
    let source = dir.path().join("target.png");
    write_test_png(&source);
    let project = dir.path().join("target.photoproj");
    let p = project.to_str().unwrap();
    let target = cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let manifest = project.join("manifest.json");
    let untouched = [&before, &after, &source, &manifest].map(|path| (path, fs::read(path).unwrap()));
    let plan = dir.path().join("learned.json");
    let plan_path = plan.to_str().unwrap();
    let result = cli_result(&[
        "preset", "learn", "--project", p, "--before", before.to_str().unwrap(),
        "--after", after.to_str().unwrap(), "--lang", "zh", "--out", plan_path,
    ]);
    let mcp = mcp_call("learn_preset", json!({
        "project": project, "before": before, "after": after, "lang": "zh"
    }));
    assert_eq!(mcp["structuredContent"], result);
    let initial = result["errorBefore"].as_f64().unwrap();
    let fitted = result["errorAfter"].as_f64().unwrap();
    assert!(fitted >= 0.0 && fitted < initial && initial <= 255.0, "{result}");
    assert!(result["summary"].as_str().is_some_and(|s| !s.is_empty()));
    assert!(result["warnings"].is_array());
    assert_eq!(result["plan"]["assetId"], target["assetId"]);
    assert_eq!(result["plan"]["baseRevision"], 0);
    assert_eq!(result["plan"]["operations"], result["operations"]);
    assert!(!result["operations"].as_array().unwrap().is_empty());
    let saved: Value = serde_json::from_slice(&fs::read(&plan).unwrap()).unwrap();
    assert_eq!(saved, result["plan"]);
    let preview = dir.path().join("preview.png");
    cli_result(&["preview", "--project", p, "--plan", plan_path, "--out", preview.to_str().unwrap()]);
    for (file, bytes) in untouched {
        assert_eq!(fs::read(file).unwrap(), bytes, "learning or preview changed {file:?}");
    }
    let applied = cli_result(&["recipe", "apply", "--project", p, "--plan", plan_path]);
    assert_eq!(applied["committedRevision"], 1);
    let output = dir.path().join("applied.png");
    cli_result(&["export", "--project", p, "--format", "png", "--out", output.to_str().unwrap()]);
    assert_eq!(fs::read(preview).unwrap(), fs::read(output).unwrap());
}

#[test]
fn preset_learn_from_text_files_and_stdin_is_read_only_and_validates_inputs() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("image.png");
    write_test_png(&source);
    let project = dir.path().join("image.photoproj");
    let (p, src) = (project.to_str().unwrap(), source.to_str().unwrap());
    cli_result(&["project", "create", "--project", p, "--input", src]);
    let manifest = project.join("manifest.json");
    let before = fs::read(&manifest).unwrap();
    let lesson = dir.path().join("lesson.txt");
    let f = lesson.to_str().unwrap();
    let text = "曝光 +0.3，对比度 +12，高光 -20";
    fs::write(&lesson, text).unwrap();

    let command = ["preset", "learn", "--project", p, "--lang", "zh"];
    let result = cli_result(&[&command[..], &["--text", text]].concat());
    assert!(result.get("errorBefore").is_none() && result.get("errorAfter").is_none());
    assert_eq!(result["plan"]["operations"], result["operations"]);
    let operations = result["operations"].as_array().unwrap();
    assert_eq!(operations.len(), 3);
    for (id, value) in [("light.exposure", 0.3), ("light.contrast", 12.0), ("light.highlights", -20.0)] {
        let op = operations.iter().find(|op| op["id"] == id).unwrap();
        assert_eq!(op["op"], "set");
        assert_eq!(op["value"].as_f64(), Some(value));
    }
    assert_eq!(cli_result(&[&command[..], &["--text-file", f]].concat()), result);
    for args in [
        json!({"project": p, "lang": "zh", "text": text}),
        json!({"project": p, "lang": "zh", "textFile": f}),
    ] {
        assert_eq!(mcp_call("learn_preset", args)["structuredContent"], result);
    }
    let mut child = Command::new(lumasway_bin())
        .args(command)
        .args(["--text-file", "-", "--json"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(text.as_bytes()).unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success());
    assert_eq!(serde_json::from_slice::<Value>(&output.stdout).unwrap()["result"], result);

    let english = "Exposure +0.3, Contrast +12, Highlights -20";
    let plan = dir.path().join("english.json");
    let plan_path = plan.to_str().unwrap();
    let en = cli_result(&["preset", "learn", "--project", p, "--text", english, "--out", plan_path]);
    assert_eq!(mcp_call("learn_preset", json!({"project": p, "lang": "en", "text": english}))["structuredContent"], en);
    let dry = cli_result(&["recipe", "apply", "--project", p, "--plan", plan_path, "--dry-run"]);
    assert_eq!(dry["recipe"]["lightExposure"], 0.3);
    assert_eq!(dry["recipe"]["lightContrast"], 12.0);
    assert_eq!(dry["recipe"]["lightHighlights"], -20.0);

    for invalid in [
        vec![], vec!["--before", src], vec!["--text", "曝光 10"],
        vec!["--text", text, "--text-file", f],
        vec!["--text", text, "--before", src, "--after", src],
    ] {
        let (code, response) = run_json(&[&command[..], &invalid, &["--json"]].concat());
        assert_eq!(code, 2, "{invalid:?}: {response}");
        assert_eq!(response["ok"], false);
    }
    let forbidden = dir.path().join("mcp-must-not-write.json");
    for args in [
        json!({"project": p, "textFile": "-"}),
        json!({"project": p, "text": english, "out": forbidden}),
        json!({"project": p, "before": src}),
    ] {
        assert_eq!(mcp_call("learn_preset", args)["isError"], true);
    }
    assert!(!forbidden.exists());
    let (code, _) = run_json(&[&command[..], &["--text", text, "--out", f, "--json"]].concat());
    assert_ne!(code, 0);
    assert_eq!(fs::read_to_string(&lesson).unwrap(), text);
    let internal = project.join("unexpected-plan.json");
    let (code, _) = run_json(&[
        &command[..], &["--text", text, "--out", internal.to_str().unwrap(), "--json"]
    ].concat());
    assert_eq!(code, 8);
    assert!(!internal.exists());
    for invalid in [vec![0xff, 0xfe], vec![b'a'; lumasway_ai::tutorial::MAX_TUTORIAL_BYTES + 1]] {
        fs::write(&lesson, invalid).unwrap();
        assert_eq!(run_json(&[&command[..], &["--text-file", f, "--json"]].concat()).0, 2);
        assert_eq!(mcp_call("learn_preset", json!({"project": p, "textFile": f}))["isError"], true);
    }
    assert_eq!(fs::read(manifest).unwrap(), before);
}

#[test]
fn mask_and_1d_lut_are_portable_and_render_identically_from_cli_and_mcp() {
    let dir = tempdir().unwrap();
    let input = dir.path().join("scene.png");
    write_test_png(&input);
    let original = fs::read(&input).unwrap();
    let project = dir.path().join("scene.photoproj");
    let p = project.to_str().unwrap();
    let src = input.to_str().unwrap();
    let created = cli_result(&["project", "create", "--input", src, "--project", p]);
    let cube = dir.path().join("black.cube");
    fs::write(&cube, "LUT_1D_SIZE 2\n0 0 0\n0 0 0\n").unwrap();
    let matte = dir.path().join("right half.png");
    let mut mask_image = lumasway_imaging::RenderedImage {
        width: 48, height: 36, target_color_space: lumasway_color::TargetColorSpace::Srgb,
        pixels: vec![[0.0; 3]; 48 * 36],
    };
    for row in mask_image.pixels.as_chunks_mut::<48>().0 {
        row[24..].fill([1.0; 3]);
    }
    lumasway_imaging::export_image(&mask_image, &matte, lumasway_imaging::ExportOptions {
        format: lumasway_imaging::ExportFormat::Png, jpeg_quality: 95,
    }).unwrap();
    // An ordinary color photograph is not a grayscale mask.
    assert_ne!(run_json(&["mask", "import", "--project", p, "--file", src, "--json"]).0, 0);
    let mut assets = Vec::new();
    for (kind, path) in [("lut", &cube), ("mask", &matte)] {
        let record = cli_result(&[kind, "import", "--project", p, "--file", path.to_str().unwrap()]);
        let imported = mcp_call(&format!("import_{kind}"), json!({"project": p, "file": path}));
        assert_eq!(imported["structuredContent"], record);
        let listed = cli_result(&[kind, "list", "--project", p]);
        let list_key = format!("{kind}s");
        assert_eq!(listed[&list_key], json!([record]));
        assert_eq!(mcp_call(&format!("list_{list_key}"), json!({"project": p}))["structuredContent"], listed);
        assets.push(record);
        fs::remove_file(path).unwrap();
    }

    let plan = dir.path().join("plan.json");
    let plan_path = plan.to_str().unwrap();
    let mut draft = json!({
        "schemaVersion": 1, "assetId": created["assetId"], "baseRevision": 0, "requestId": "right",
        "operations": [
            {"op": "set", "id": "look.lut", "value": {"sha256": assets[0]["sha256"], "strength": 1}},
            {"op": "set", "id": "look.mask", "value": {"sha256": assets[1]["sha256"], "inverted": false}}
        ]
    });
    fs::write(&plan, draft.to_string()).unwrap();
    assert_eq!(cli_result(&["recipe", "validate", "--project", p, "--plan", plan_path])["valid"], true);
    let preview = dir.path().join("preview.png");
    cli_result(&["preview", "--project", p, "--plan", plan_path, "--out", preview.to_str().unwrap()]);
    let scopes = cli_result(&["compare", "--project", p, "--plan", plan_path, "--reference", src]);
    assert_ne!(scopes["currentAnalysis"], scopes["candidateAnalysis"]);
    let applied = mcp_call("apply_plan", json!({"project": p, "plan": draft}));
    assert_eq!(applied["structuredContent"]["committedRevision"], 1);
    assert_eq!(cli_result(&["analyze", "--project", p])["analysis"], scopes["candidateAnalysis"]);
    let render = |filename: &str| {
        let output = dir.path().join(filename);
        cli_result(&["export", "--project", p, "--format", "png", "--out", output.to_str().unwrap()]);
        lumasway_imaging::decode_file(&output, None).unwrap().pixels
    };
    let normal = render("normal.png");
    let mcp_output = dir.path().join("mcp.png");
    let report = mcp_call("export_image", json!({"project": p, "format": "png", "out": mcp_output}));
    assert_eq!(report["isError"], false);
    assert_eq!(fs::read(&preview).unwrap(), fs::read(&mcp_output).unwrap());
    assert_eq!(fs::read(dir.path().join("normal.png")).unwrap(), fs::read(mcp_output).unwrap());

    draft["requestId"] = "left".into();
    draft["baseRevision"] = 1.into();
    draft["operations"][1]["value"]["inverted"] = true.into();
    fs::write(&plan, draft.to_string()).unwrap();
    cli_result(&["recipe", "apply", "--project", p, "--plan", plan_path]);
    let inverted = render("inverted.png");
    for (i, (a, b)) in normal.iter().zip(&inverted).enumerate() {
        let (visible, black) = if i % 48 < 24 { (a, b) } else { (b, a) };
        assert!(visible[0] > 0.001 && black[0] < 0.0001, "pixel {i}: {a:?} {b:?}");
    }
    cli_result(&["history", "undo", "--project", p]);
    assert_eq!(render("restored.png"), normal);

    // A LUT in the same project cannot stand in for a missing mask.
    draft["operations"][1]["value"]["sha256"] = assets[0]["sha256"].clone();
    fs::write(&plan, draft.to_string()).unwrap();
    assert_ne!(run_json(&["recipe", "validate", "--project", p, "--plan", plan_path, "--json"]).0, 0);
    fs::remove_file(project.join(assets[1]["relativePath"].as_str().unwrap())).unwrap();
    let out = dir.path().join("missing.png");
    assert_ne!(run_json(&["export", "--project", p, "--out", out.to_str().unwrap(), "--json"]).0, 0);
    assert!(!out.exists());
    assert_eq!(fs::read(input).unwrap(), original);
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
    let p3_out = dir.path().join("mcp-p3.png");
    let invalid_out = dir.path().join("invalid.png");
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
            serde_json::json!({
                "jsonrpc": "2.0", "id": 6, "method": "tools/call",
                "params": {"name": "export_image", "arguments": {
                    "project": project, "out": p3_out, "format": "png", "colorSpace": "display-p3", "maxEdge": 32
                }}
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 7, "method": "tools/call",
                "params": {"name": "export_image", "arguments": {
                    "project": project, "out": invalid_out, "format": "png", "maxEdge": 4294967296_u64
                }}
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 8, "method": "tools/call",
                "params": {"name": "export_image", "arguments": {
                    "project": project, "out": invalid_out, "colorSpace": "unknown"
                }}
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
    assert_eq!(replies.len(), 8);
    assert_eq!(replies[0]["result"]["protocolVersion"], "2025-06-18");
    let tools = replies[1]["result"]["tools"].as_array().unwrap();
    assert!(tools.len() >= 8);
    for name in ["photo_info", "import_lut", "list_luts", "import_mask", "list_masks", "import_preset", "learn_preset"] {
        assert!(tools.iter().any(|tool| tool["name"] == name), "missing MCP tool {name}");
    }
    assert_eq!(replies[2]["result"]["isError"], false);
    assert_eq!(replies[2]["result"]["structuredContent"]["committedRevision"], 1);
    assert_eq!(replies[3]["result"]["isError"], false);
    assert_eq!(replies[3]["result"]["structuredContent"]["colorSpace"], "srgb");
    assert!(export_out.exists());
    assert_eq!(replies[5]["result"]["structuredContent"]["colorSpace"], "display-p3");
    assert_eq!(replies[5]["result"]["structuredContent"]["width"], 32);
    assert_eq!(replies[6]["result"]["isError"], true);
    assert_eq!(replies[7]["result"]["isError"], true);
    assert!(!invalid_out.exists());
    let cli_out = dir.path().join("cli-p3.png");
    let (code, _) = run_json(&[
        "export", "--project", project.to_str().unwrap(), "--out", cli_out.to_str().unwrap(),
        "--format", "png", "--color-space", "display-p3", "--max-edge", "32", "--json",
    ]);
    assert_eq!(code, 0);
    assert_eq!(fs::read(p3_out).unwrap(), fs::read(cli_out).unwrap());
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

    // 1. Keep policy guidance visible while excluding unsupported providers
    // from all selectable profiles, even for legacy installations.
    let (code, listed, _) = run_with_auth(&["provider", "list", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(listed["ok"], true);
    let providers = listed["result"]["providers"].as_array().unwrap();
    let advisories = listed["result"]["advisories"].as_array().unwrap();
    assert!(providers.iter().any(|p| p["id"] == "openrouter" && p["authMethod"] == "apiKeyOrPkceBrowser"));
    assert!(providers.iter().any(|p| p["id"] == "kimi-global" && p["baseUrl"] == "https://api.moonshot.ai/v1"));
    assert!(providers.iter().any(|p| p["id"] == "glm" && p["category"] == "openPlatformApi"));
    assert!(providers.iter().all(|p| p["policyStatus"] == "official"));
    let plans: Vec<_> = providers.iter().filter(|p| p["category"] == "codingPlan").collect();
    assert_eq!(plans.len(), 10);
    for p in plans {
        assert_eq!(p["interactiveAppOnly"], true);
        let (code, _, _) = run_with_auth(
            &["auth", "login", "--profile", p["id"].as_str().unwrap(), "--api-key-stdin", "--json"],
            Some("synthetic-disabled-key"),
        );
        assert_ne!(code, 0);
        assert!(!auth_file.exists());
    }
    assert!(advisories.iter().any(|a| a["id"] == "anthropic-claude-subscription"));
    for id in [
        "chatgpt-codex", "github-copilot", "kimi-code", "kimi-code-global", "qwen-oauth",
        "glm-coding", "zai-coding", "minimax-coding", "minimax-coding-global",
        "bailian-coding", "bailian-coding-global", "volcengine-coding",
    ] {
        assert!(!providers.iter().any(|p| p["id"] == id));
        assert!(advisories.iter().any(|a| a["id"] == id));
        let (code, denied, _) = run_with_auth(
            &["auth", "login", "--profile", id, "--api-key-stdin", "--json"],
            Some("synthetic-disabled-key"),
        );
        assert_eq!(code, 2, "{id}: {denied}");
        assert!(!auth_file.exists());
    }

    // 2. Save an Open Platform key via stdin and verify redaction across commands.
    let secret = "synthetic-api-key-for-cli-test";
    let (code, login_res, login_stdout) = run_with_auth(
        &["auth", "login", "--profile", "glm", "--api-key-stdin", "--json"],
        Some(secret),
    );
    assert_eq!(code, 0);
    assert_eq!(login_res["result"]["status"]["authenticated"], true);
    assert_eq!(login_res["result"]["status"]["authKind"], "apiKey");
    assert!(!login_stdout.contains(secret));

    let (code, status_res, status_stdout) =
        run_with_auth(&["auth", "status", "--profile", "glm", "--json"], None);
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
            .any(|v| v == "glm")
    );
    assert_eq!(doctor_res["result"]["providerCount"], providers.len());
    assert!(!doctor_stdout.contains(secret));

    // 3. Offline provider test succeeds with zero network requests.
    let (code, test_res, _) =
        run_with_auth(&["provider", "test", "--profile", "mock", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(test_res["result"]["ok"], true);
    assert_eq!(test_res["result"]["provider"], "mock");

    // 4. Logout cleanly clears the stored credential.
    let (code, logout_res, _) =
        run_with_auth(&["auth", "logout", "--profile", "glm", "--json"], None);
    assert_eq!(code, 0);
    assert_eq!(logout_res["result"]["removed"], true);

    let (code, after_logout, _) =
        run_with_auth(&["auth", "status", "--profile", "glm", "--json"], None);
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
fn disabled_credentials_can_be_removed_without_enabling_login_or_disclosing_secrets() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("auth.json");
    let secret = "synthetic-discontinued-credential";
    let old = lumasway_ai::StoredCredential::ApiKey { key: secret.into(), updated_at: 1 };
    let oauth = lumasway_ai::StoredCredential::OAuth {
        client_id: None,
        access_token: secret.into(),
        refresh_token: Some(secret.into()),
        expires_at: None,
        account_id: None,
        resource_url: None,
        token_type: None,
        updated_at: 1,
    };
    let legacy = json!({
        "version": 1,
        "credentials": {"glm-coding": old, "glm": old, "chatgpt-codex": oauth}
    });
    fs::write(&path, serde_json::to_vec(&legacy).unwrap()).unwrap();
    let run = |args: &[&str]| {
        let output = Command::new(lumasway_bin())
            .arg("--json").args(args)
            .env("LUMASWAY_AUTH_FILE", &path)
            .stdin(Stdio::null()).output().unwrap();
        assert!(!String::from_utf8_lossy(&output.stdout).contains(secret));
        assert!(!String::from_utf8_lossy(&output.stderr).contains(secret));
        (output.status.code(), serde_json::from_slice::<Value>(&output.stdout).unwrap())
    };
    let (code, _) = run(&["auth", "login", "--no-browser", "--profile", "glm-coding"]);
    assert_eq!(code, Some(2));
    let (code, _) = run(&["provider", "profile", "save", "--name", "glm-coding", "--provider", "glm"]);
    assert_eq!(code, Some(2));
    for id in ["GLM-CODING", "chatgpt-codex"] {
        let (code, removed) = run(&["auth", "logout", "--profile", id]);
        assert_eq!(code, Some(0));
        assert_eq!(removed["result"]["removed"], true);
    }
    let saved = lumasway_ai::AuthStore::load_from(&path).unwrap();
    assert!(saved.get("glm-coding").is_none());
    assert!(saved.get("chatgpt-codex").is_none());
    assert!(saved.get("glm").is_some());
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

fn write_patterned_jpeg(path: &std::path::Path, seed: u8) {
    let mut img = lumasway_imaging::RenderedImage {
        width: 96,
        height: 72,
        target_color_space: lumasway_color::TargetColorSpace::Srgb,
        pixels: Vec::with_capacity(96 * 72),
    };
    for y in 0..72 {
        for x in 0..96 {
            let rgb = match seed {
                0 => {
                    if y < 32 {
                        [0.20, 0.52, 0.88]
                    } else if ((x / 4) + (y / 4)) % 2 == 0 {
                        [0.14, 0.58, 0.22]
                    } else {
                        [0.08, 0.34, 0.12]
                    }
                }
                _ => {
                    if !(30..=66).contains(&x) {
                        [0.86, 0.34, 0.16]
                    } else if (x / 4) % 2 == 0 {
                        [0.95, 0.80, 0.62]
                    } else {
                        [0.65, 0.38, 0.25]
                    }
                }
            };
            img.pixels.push(rgb);
        }
    }
    lumasway_imaging::export_image(
        &img,
        path,
        lumasway_imaging::ExportOptions {
            format: lumasway_imaging::ExportFormat::Jpeg,
            jpeg_quality: 92,
        },
    )
    .unwrap();
}

#[test]
fn cli_and_mcp_batch_ingest_scan_regroup_and_copy() {
    let dir = tempdir().unwrap();
    let card = dir.path().join("SDCARD");
    let dcim = card.join("DCIM/100MSDCF");
    fs::create_dir_all(&dcim).unwrap();

    // 2 RAW+JPEG pairs of scene 0 + 1 standalone JPEG of scene 1
    write_patterned_jpeg(&dcim.join("DSC0001.JPG"), 0);
    fs::write(dcim.join("DSC0001.ARW"), b"ARW-RAW-DATA-001").unwrap();
    write_patterned_jpeg(&dcim.join("DSC0002.JPG"), 0);
    fs::write(dcim.join("DSC0002.ARW"), b"ARW-RAW-DATA-002").unwrap();
    write_patterned_jpeg(&dcim.join("DSC0003.JPG"), 1);

    let orig_arw = fs::read(dcim.join("DSC0001.ARW")).unwrap();
    let catalog_path = dir.path().join("catalog.json");
    let regrouped_path = dir.path().join("regrouped.json");
    let decisions_path = dir.path().join("decisions.json");
    let dest = dir.path().join("Imported");

    // 1a. CLI fast metadata-only scan (Phase 1 instant open without pixel decoding)
    let (code, fast_scanned) = run_json(&[
        "ingest",
        "scan",
        "--source",
        card.to_str().unwrap(),
        "--fast",
        "--json",
    ]);
    assert_eq!(code, 0, "{fast_scanned}");
    assert_eq!(fast_scanned["result"]["summary"]["totalItems"], 3);
    assert_eq!(fast_scanned["result"]["summary"]["visualFingerprintedItems"], 0);
    assert!(fast_scanned["result"]["items"][0].get("scenes").is_none());

    // An explicit JPEG stays separate from its unselected RAW. Both selected siblings pair.
    let (code, mut selected) = run_json(&[
        "ingest",
        "scan",
        "--source",
        dcim.to_str().unwrap(),
        "--file",
        "DSC0001.JPG",
        "--file",
        dcim.join("DSC0002.ARW").to_str().unwrap(),
        "--file",
        "DSC0002.JPG",
        "--fast",
        "--json",
    ]);
    assert_eq!(code, 0, "{selected}");
    assert_eq!(selected["result"]["summary"]["totalFilesFound"], 3);
    assert_eq!(selected["result"]["summary"]["totalItems"], 2);
    assert_eq!(selected["result"]["summary"]["rawJpegPairs"], 1);
    assert!(selected["result"]["items"].as_array().unwrap().iter().any(|item| {
        item["primaryPath"] == dcim.join("DSC0001.JPG").to_str().unwrap()
            && item["companionPath"].is_null()
    }));

    // 1b. CLI full scan
    let (code, scanned) = run_json(&[
        "ingest",
        "scan",
        "--source",
        card.to_str().unwrap(),
        "--out",
        catalog_path.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0, "{scanned}");
    assert_eq!(scanned["ok"], true);
    assert_eq!(scanned["result"]["summary"]["hasDcimStructure"], true);
    assert_eq!(scanned["result"]["summary"]["totalFilesFound"], 5);
    assert_eq!(scanned["result"]["summary"]["totalItems"], 3);
    assert_eq!(scanned["result"]["summary"]["rawJpegPairs"], 2);
    assert_eq!(scanned["result"]["groups"].as_array().unwrap().len(), 2);
    assert!(scanned["result"]["items"][0]["triage"]["focusRoiSharpness"].is_number());
    assert!(scanned["result"]["items"][0]["triage"]["subjectClarityScore"].is_number());

    let mut review_input = scanned["result"].clone();
    review_input["items"][0]["scenes"] = serde_json::json!(["street", "architecture"]);
    review_input["items"][1]["scenes"] = serde_json::json!([]);
    review_input["groups"][0]["id"] = Value::from("manual-group");
    review_input["groups"][0]["recommendedCoverId"] = Value::from("stale");
    review_input["groups"][0]["kind"] = Value::from("burst");
    let peer_ids = review_input["groups"][0]["itemIds"]
        .as_array()
        .unwrap()
        .clone();
    assert_eq!(peer_ids.len(), 2);
    for item in review_input["items"].as_array_mut().unwrap() {
        if let Some(index) = peer_ids.iter().position(|id| *id == item["id"]) {
            let openness = if index == 0 {
                [0.27, 0.25]
            } else {
                [0.11, 0.10]
            };
            item["triage"]["faceCount"] = Value::from(1);
            item["triage"]["eyeDetail"] =
                serde_json::json!({"sharpness": 65.0, "openness": openness});
            item["triage"]["focusExposure"] = serde_json::json!({"source": "camera-af", "highlightClipPct": 3.0, "shadowClipPct": 6.0});
        }
    }
    let review_path = dir.path().join("review.json");
    fs::write(&review_path, serde_json::to_vec(&review_input).unwrap()).unwrap();
    let (code, reviewed) = run_json(&[
        "ingest",
        "regroup",
        "--catalog",
        review_path.to_str().unwrap(),
        "--preserve-groups",
        "--json",
    ]);
    assert_eq!(code, 0, "{reviewed}");
    assert_eq!(reviewed["result"]["groups"][0]["id"], "manual-group");
    for i in 0..2 {
        assert_eq!(reviewed["result"]["items"][i]["scenes"], review_input["items"][i]["scenes"]);
    }
    assert_eq!(
        reviewed["result"]["groups"][0]["itemIds"],
        review_input["groups"][0]["itemIds"]
    );
    assert_eq!(
        reviewed["result"]["groups"][0]["recommendedCoverId"],
        peer_ids[0]
    );
    let closed_frame = reviewed["result"]["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|item| item["id"] == peer_ids[1])
        .unwrap();
    assert!(
        closed_frame["triage"]["issues"]
            .as_array()
            .unwrap()
            .iter()
            .any(|issue| issue["kind"] == "possible-closed-eyes")
    );
    assert_eq!(
        closed_frame["triage"]["focusExposure"]["shadowClipPct"],
        6.0
    );

    // 2. CLI instant regroup over cached catalog JSON (including burst-sessions preset)
    let (code, burst_regrouped) = run_json(&[
        "ingest",
        "regroup",
        "--catalog",
        catalog_path.to_str().unwrap(),
        "--preset",
        "burst-sessions",
        "--json",
    ]);
    assert_eq!(code, 0, "{burst_regrouped}");
    assert_eq!(burst_regrouped["result"]["grouping"]["preset"], "burst-sessions");
    assert_eq!(
        burst_regrouped["result"]["grouping"]["respectCameraBurstSequences"],
        true
    );

    let (code, regrouped) = run_json(&[
        "ingest",
        "regroup",
        "--catalog",
        catalog_path.to_str().unwrap(),
        "--preset",
        "tight",
        "--out",
        regrouped_path.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0, "{regrouped}");
    assert_eq!(regrouped["result"]["items"].as_array().unwrap().len(), 3);
    assert_eq!(regrouped["result"]["grouping"]["preset"], "tight");

    // 3. CLI dry-run + real copy using --catalog and --decisions
    let first_id = scanned["result"]["items"][0]["id"].as_str().unwrap();
    fs::write(
        &decisions_path,
        serde_json::to_vec(&serde_json::json!([
            {"itemId": first_id, "flag": "picked", "rating": 5}
        ]))
        .unwrap(),
    )
    .unwrap();

    let ref_dest = dir.path().join("RefOnly");
    let (code, ref_only) = run_json(&[
        "ingest",
        "copy",
        "--catalog",
        regrouped_path.to_str().unwrap(),
        "--dest",
        ref_dest.to_str().unwrap(),
        "--scope",
        "picked-only",
        "--decisions",
        decisions_path.to_str().unwrap(),
        "--reference-only",
        "--json",
    ]);
    assert_eq!(code, 0, "{ref_only}");
    assert_eq!(ref_only["result"]["selectedItems"], 1);
    assert_eq!(ref_only["result"]["copiedFiles"], 0);
    assert_eq!(ref_only["result"]["records"][0]["status"], "referenced");

    let (code, dry) = run_json(&[
        "ingest",
        "copy",
        "--catalog",
        regrouped_path.to_str().unwrap(),
        "--dest",
        dest.to_str().unwrap(),
        "--scope",
        "picked-only",
        "--decisions",
        decisions_path.to_str().unwrap(),
        "--dry-run",
        "--json",
    ]);
    assert_eq!(code, 0, "{dry}");
    assert_eq!(dry["result"]["dryRun"], true);
    assert_eq!(dry["result"]["selectedItems"], 1);
    assert!(!dest.exists());

    let (code, copied) = run_json(&[
        "ingest",
        "copy",
        "--catalog",
        regrouped_path.to_str().unwrap(),
        "--dest",
        dest.to_str().unwrap(),
        "--scope",
        "picked-only",
        "--decisions",
        decisions_path.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0, "{copied}");
    assert_eq!(copied["result"]["copiedFiles"], 2);
    assert_eq!(copied["result"]["xmpWritten"], 1);
    assert!(std::path::Path::new(copied["result"]["manifestPath"].as_str().unwrap()).is_file());

    // Repeat copy skips existing identical files cleanly
    let (code, skipped) = run_json(&[
        "ingest",
        "copy",
        "--catalog",
        regrouped_path.to_str().unwrap(),
        "--dest",
        dest.to_str().unwrap(),
        "--scope",
        "picked-only",
        "--decisions",
        decisions_path.to_str().unwrap(),
        "--json",
    ]);
    assert_eq!(code, 0, "{skipped}");
    assert_eq!(skipped["result"]["copiedFiles"], 0);
    assert_eq!(skipped["result"]["skippedExistingFiles"], 2);
    assert_eq!(fs::read(dcim.join("DSC0001.ARW")).unwrap(), orig_arw);

    // 4. MCP stdio server parity check for ingest_scan_and_group + ingest_regroup_catalog + ingest_copy_batch
    let mut child = Command::new(lumasway_bin())
        .arg("mcp")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn lumasway mcp");
    {
        let stdin = child.stdin.as_mut().unwrap();
        let mcp_dest = dir.path().join("McpOut");
        let requests = [
            serde_json::json!({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}),
            serde_json::json!({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}}),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 3,
                "method": "tools/call",
                "params": {
                    "name": "ingest_scan_and_group",
                    "arguments": {"source": card.to_str().unwrap(), "preset": "balanced"}
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0",
                "id": 4,
                "method": "tools/call",
                "params": {
                    "name": "ingest_copy_batch",
                    "arguments": {
                        "source": card.to_str().unwrap(),
                        "dest": mcp_dest.to_str().unwrap(),
                        "layout": "by-group",
                        "scope": "all",
                        "dryRun": true
                    }
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 5, "method": "tools/call",
                "params": {
                    "name": "ingest_regroup_catalog",
                    "arguments": {"catalog": review_input, "preserveGroups": true}
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 6, "method": "tools/call",
                "params": {
                    "name": "ingest_scan_and_group",
                    "arguments": {
                        "source": dcim, "metadataOnly": true,
                        "selectedFiles": [dcim.join("DSC0001.JPG"), "DSC0002.ARW", "DSC0002.JPG"]
                    }
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 7, "method": "tools/call",
                "params": {
                    "name": "ingest_scan_and_group",
                    "arguments": {"source": dcim, "selectedFiles": []}
                }
            }),
            serde_json::json!({
                "jsonrpc": "2.0", "id": 8, "method": "tools/call",
                "params": {
                    "name": "ingest_scan_and_group",
                    "arguments": {"source": dcim, "selectedFiles": "DSC0001.JPG"}
                }
            }),
        ];
        for req in requests {
            writeln!(stdin, "{}", serde_json::to_string(&req).unwrap()).unwrap();
        }
    }
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success());
    let lines: Vec<Value> = String::from_utf8_lossy(&output.stdout)
        .lines()
        .map(|l| serde_json::from_str(l).unwrap())
        .collect();
    assert_eq!(lines.len(), 8);
    let tools = lines[1]["result"]["tools"].as_array().unwrap();
    let scan_tool = tools.iter().find(|t| t["name"] == "ingest_scan_and_group").unwrap();
    assert_eq!(scan_tool["inputSchema"]["properties"]["selectedFiles"]["type"], "array");
    assert_eq!(scan_tool["inputSchema"]["properties"]["classify"]["default"], false);
    assert!(tools.iter().any(|t| t["name"] == "ingest_regroup_catalog"));
    assert!(tools.iter().any(|t| t["name"] == "ingest_copy_batch"));

    let scan_payload: Value =
        serde_json::from_str(lines[2]["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    assert_eq!(scan_payload["summary"]["totalItems"], 3);
    assert_eq!(scan_payload["groups"].as_array().unwrap().len(), 2);
    let review_payload: Value =
        serde_json::from_str(lines[4]["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    assert_eq!(review_payload, reviewed["result"]);

    let copy_payload: Value =
        serde_json::from_str(lines[3]["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    assert_eq!(copy_payload["dryRun"], true);
    assert_eq!(copy_payload["selectedItems"], 3);

    let mut selection: Value =
        serde_json::from_str(lines[5]["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    selection.as_object_mut().unwrap().remove("elapsedMs");
    selected["result"].as_object_mut().unwrap().remove("elapsedMs");
    assert_eq!(selection, selected["result"]);
    let empty: Value =
        serde_json::from_str(lines[6]["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    assert_eq!(empty["summary"]["totalItems"], 0);
    assert_eq!(lines[7]["result"]["isError"], true);
}

#[test]
fn match_reference_is_read_only_and_identical_over_mcp() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("subject.png");
    let reference = dir.path().join("reference.png");
    write_test_png(&source);
    let image = lumasway_imaging::RenderedImage {
        width: 40,
        height: 64,
        target_color_space: lumasway_color::TargetColorSpace::Srgb,
        pixels: (0..40 * 64).map(|i| {
            let t = (i % 40) as f32 / 40.;
            [0.55 + 0.4 * t, 0.5 + 0.3 * t, 0.46 + 0.4 * t]
        }).collect(),
    };
    lumasway_imaging::export_image(&image, &reference, lumasway_imaging::ExportOptions {
        format: lumasway_imaging::ExportFormat::Png, jpeg_quality: 95,
    }).unwrap();
    let project = dir.path().join("image.photoproj");
    let saved = dir.path().join("candidate.json");
    let (p, r, out) = (project.to_str().unwrap(), reference.to_str().unwrap(), saved.to_str().unwrap());
    cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let manifest = project.join("manifest.json");
    let original = fs::read(&manifest).unwrap();
    let result = cli_result(&["match", "--project", p, "--reference", r,
        "--mode", "tone", "--protect-skin", "--strength", "0.7", "--out", out]);
    let reply = mcp_call("match_reference", json!({
        "project": p, "reference": r, "mode": "tone", "protectSkin": true, "strength": 0.7
    }));
    assert_eq!(reply["structuredContent"], result);
    assert!(result["errorAfter"].as_f64().unwrap() < result["errorBefore"].as_f64().unwrap());
    assert_eq!(result["plan"], serde_json::from_slice::<Value>(&fs::read(&saved).unwrap()).unwrap());
    assert_eq!(result["plan"]["operations"], result["operations"]);
    cli_result(&["preview", "--project", p, "--plan", out, "--out", dir.path().join("preview.png").to_str().unwrap()]);
    let zero = cli_result(&["match", "--project", p, "--reference", r, "--strength", "0"]);
    assert!(zero["plan"].is_null());
    for extra in [json!({"mode":"guess"}), json!({"strength":1.01}), json!({"out":out})] {
        let mut args = json!({"project":p, "reference":r});
        args.as_object_mut().unwrap().extend(extra.as_object().unwrap().clone());
        assert_eq!(mcp_call("match_reference", args)["isError"], true);
    }
    assert_eq!(fs::read(&manifest).unwrap(), original);
}

#[test]
fn tiff32_cli_and_mcp_preserve_the_same_highlight_range() {
    let dir = tempdir().unwrap();
    let project = dir.path().join("photo.photoproj");
    let source = dir.path().join("source.png");
    let p = project.to_str().unwrap();
    write_test_png(&source);
    let created = cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let plan = json!({
        "schemaVersion": 1, "assetId": created["assetId"], "baseRevision": 0, "requestId": "superwhite",
        "operations": [
            {"op":"set","id":"light.exposure","value":3},
            {"op":"set","id":"light.rolloff","value":60}
        ]
    });
    let applied = mcp_call("apply_plan", json!({"project":p,"plan":plan}));
    assert_eq!(applied["structuredContent"]["committedRevision"], 1, "{applied}");
    let cli_output = dir.path().join("cli.tif");
    let mcp_output = dir.path().join("mcp.tif");
    let report = cli_result(&["export", "--project", p, "--format", "tiff32",
        "--out", cli_output.to_str().unwrap()]);
    assert_eq!(report["format"], "tiff32");
    let reply = mcp_call("export_image", json!({"project":p,"format":"tiff32","out":mcp_output}));
    assert_eq!(reply["isError"], false);
    assert_eq!(fs::read(&cli_output).unwrap(), fs::read(&mcp_output).unwrap());
    let reopened = lumasway_imaging::decode_file(&cli_output, None).unwrap();
    assert!(reopened.pixels.iter().any(|p| p[0] > 2.0));
}

#[test]
fn exif_filter_catalog_is_read_only_and_matches_mcp() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("Library");
    fs::create_dir(&source).unwrap();
    for n in 1..=4 {
        write_test_png(&source.join(format!("trip-{n}.png")));
    }
    let mut catalog = cli_result(&["ingest", "scan", "--source", source.to_str().unwrap(), "--fast"]);
    // Data is synthetic. No EXIF is read after the original scan.
    for (i, item) in catalog["items"].as_array_mut().unwrap().iter_mut().enumerate() {
        item["scenes"] = json!(["landscape"]);
        let m = &mut item["metadata"];
        m["cameraModel"] = json!(if i == 1 { "Camera B" } else { "Camera A" });
        m["iso"] = json!(if i == 2 { 400 } else { 200 });
        m["lensModel"] = json!("Prime");
        m["fNumber"] = json!(2.8);
        m["focalLengthMm"] = json!(35);
        m["width"] = json!(48);
        m["height"] = json!(36);
        m["orientation"] = json!(if i == 3 { 1 } else { 6 });
        m["captureTimeIso"] = json!("2026-08-01T13:00:00");
        m["timeSource"] = json!("file");
    }
    fs::rename(&source, dir.path().join("offline")).unwrap();
    let path = dir.path().join("catalog.json");
    let original = serde_json::to_vec(&catalog).unwrap();
    fs::write(&path, &original).unwrap();
    let path = path.to_str().unwrap();
    let query = "风景 trip 35mm Prime";
    let cli = cli_result(&[
        "ingest", "filter", "--catalog", path, "--query", query,
        "--filter", "相机=Camera A", "--filter", "画幅方向=竖幅",
        "--filter", "iso=200", "--filter", "光圈=2.8",
    ]);
    let mcp = mcp_call("ingest_filter_catalog", json!({
        "catalog": catalog, "query": query,
        "filters":["camera=Camera A", "orientation=Portrait","iso=ISO 200","aperture=f/2.8"]
    }));
    assert_eq!(cli, mcp["structuredContent"]);
    assert_eq!(cli["itemIds"], json!([catalog["items"][0]["id"]]));
    assert_eq!(cli["counts"]["camera"], json!({"Camera A":1,"Camera B":1}));
    assert_eq!(cli["counts"]["iso"], json!({"ISO 200":1,"ISO 400":1}));
    assert_eq!(cli["counts"]["orientation"], json!({"Portrait":1,"Landscape":1}));
    assert!(cli["counts"].get("date").is_none());
    let both = cli_result(&["ingest", "filter", "--catalog", path,
        "--filter", "iso=200", "--filter", "iso=400"]);
    assert_eq!(both["matchedCount"], 4);
    assert_ne!(run_json(&["ingest", "filter", "--catalog", path, "--filter", "bad=1", "--json"]).0, 0);
    let error = mcp_call("ingest_filter_catalog", json!({"catalog":catalog,"filters":["iso="]}));
    assert_eq!(error["isError"], true);
    assert_eq!(fs::read(path).unwrap(), original);
}

#[test]
fn local_mask_preview_cli_and_mcp_match_and_never_replace_files() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("test.png");
    write_test_png(&source);
    let project = dir.path().join("image.photoproj");
    let p = project.to_str().unwrap();
    let created = cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let manifest = project.join("manifest.json");
    let saved = fs::read(&manifest).unwrap();
    let candidate = json!({
        "schemaVersion": 1, "assetId": created["assetId"], "baseRevision": 0, "requestId": "mask-test",
        "operations": [
            {"op": "set", "id": "local.2.a.kind", "value": 0},
            {"op": "set", "id": "local.2.a.feather", "value": 0},
            {"op": "set", "id": "local.2.b.kind", "value": 1},
            {"op": "set", "id": "local.2.combine", "value": 2}
        ]
    });
    let plan = dir.path().join("candidate.json");
    fs::write(&plan, candidate.to_string()).unwrap();
    let a = dir.path().join("a.png");
    let b = dir.path().join("b.png");
    let args = ["mask", "preview", "--project", p, "--out", a.to_str().unwrap(),
        "--slot", "2", "--max-edge", "24", "--plan", plan.to_str().unwrap()];
    let result = cli_result(&args);
    let request = json!({"project":p,"slot":2,"out":b,"maxEdge":24,"plan":candidate});
    let reply = mcp_call("preview_local_mask", request.clone());
    assert_eq!(reply["isError"], false, "{reply}");
    assert_eq!(result["width"], 24);
    assert_eq!(result["height"], 18);
    assert_eq!(result["candidate"], true);
    let bytes = fs::read(&a).unwrap();
    assert_eq!(bytes, fs::read(&b).unwrap());
    assert_eq!(&bytes[24..26], &[16,0]); // IHDR depth and grayscale color type
    let mask = lumasway_imaging::mask::Mask::decode(&bytes).unwrap();
    assert!(mask.sample(0.05, 0.5) < 0.01);
    assert!(mask.sample(0.6, 0.5) < 0.1);
    assert!(mask.sample(0.95, 0.5) > 0.99);
    assert_ne!(run_json(&[args.as_slice(), &["--json"]].concat()).0, 0);
    assert_eq!(mcp_call("preview_local_mask", request)["isError"], true);
    assert_eq!(fs::read(&a).unwrap(), bytes);
    assert_eq!(fs::read(&b).unwrap(), bytes);
    for (slot, edge, file) in [
        (0, 384, dir.path().join("invalid.png")),
        (2, 8001, dir.path().join("oversized.png")),
        (3, 384, project.join("private.png")),
    ] {
        let failed = mcp_call("preview_local_mask", json!({"project":p,"slot":slot,"out":file,"maxEdge":edge}));
        assert_eq!(failed["isError"], true);
        assert!(!file.exists());
    }
    assert_eq!(fs::read(manifest).unwrap(), saved);
}

#[test]
fn model_free_copies_and_cached_review_match_over_stdio() {
    let dir = tempdir().unwrap();
    let source = dir.path().to_str().unwrap();
    let repo = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../docs");
    let png = fs::read(repo.join("guides/assets/grading-source.png")).unwrap();
    for name in ["01.png", "03.png"] {
        fs::write(dir.path().join(name), &png).unwrap();
    }
    fs::copy(
        repo.join("planning/ios-prototype/rainy-street.jpg"),
        dir.path().join("02.jpg"),
    )
    .unwrap();
    // The scanner orders by capture time, falling back to mtime before filename.
    for (i, name) in ["01.png", "02.jpg", "03.png"].iter().enumerate() {
        let time = std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_700_000_000 + i as u64);
        fs::File::open(dir.path().join(name))
            .unwrap()
            .set_modified(time)
            .unwrap();
    }
    let mut cat = cli_result(&["ingest", "scan", "--source", source, "--find-duplicates"]);
    let scan = mcp_call(
        "ingest_scan_and_group",
        json!({"source":source,"findDuplicates":true}),
    );
    assert_eq!(
        cat["duplicateCheck"],
        scan["structuredContent"]["duplicateCheck"]
    );
    assert_eq!(cat["groups"].as_array().unwrap().len(), 3);
    assert_eq!(
        cat["duplicateCheck"]["sets"],
        json!([[
            {"itemId":"photo-00001","companion":false},{"itemId":"photo-00003","companion":false}
        ]])
    );
    cat["items"][0]["scenes"] = json!(["people"]);
    cat["items"][0]["triage"]["analysisSource"] = json!("rust-core+apple-vision");
    let file = dir.path().join("old.json");
    fs::write(&file, serde_json::to_vec(&cat).unwrap()).unwrap();
    let path = file.to_str().unwrap();
    let report = cli_result(&["ingest", "review", "--catalog", path, "--limit", "2"]);
    let mcp = mcp_call(
        "ingest_review_catalog",
        json!({"catalog":cat,"options":{"limit":2}}),
    );
    assert_eq!(report, mcp["structuredContent"]);
    assert_eq!(report["selectedIds"], json!(["photo-00001", "photo-00002"]));
    assert_eq!(report["links"][0]["alignment"]["agreementPct"], 100);
    let search = cli_result(&[
        "ingest",
        "review",
        "--catalog",
        path,
        "--reference-id",
        "photo-00001",
        "--color-weight",
        "25",
    ]);
    let hits = mcp_call(
        "ingest_review_catalog",
        json!({"catalog":cat,"options":{"referenceId":"photo-00001","colorWeight":25}}),
    );
    assert_eq!(search, hits["structuredContent"]);
    assert_eq!(search["referenceHits"][0]["scorePct"], 100);
    assert_eq!(search["referenceHits"][0]["itemId"], "photo-00003");
    let custom = cli_result(&[
        "ingest",
        "review",
        "--catalog",
        path,
        "--limit",
        "1",
        "--per-group",
        "1",
        "--tag",
        "portrait",
        "--tag",
        "warm",
        "--exclude",
        "photo-00003",
    ]);
    assert_eq!(custom["selectedIds"], json!(["photo-00002"]));
    let conflict = mcp_call(
        "ingest_review_catalog",
        json!({"catalog":cat,
        "options":{"limit":1,"locked":["photo-00001","photo-00003"]}}),
    );
    assert_eq!(
        conflict["structuredContent"]["conflicts"],
        json!(["locked-over-limit"])
    );
    let filtered = cli_result(&[
        "ingest",
        "filter",
        "--catalog",
        path,
        "--model-free",
        "--query",
        "people",
    ]);
    let mcp = mcp_call(
        "ingest_filter_catalog",
        json!({"catalog":cat,"modelFree":true,"query":"people"}),
    );
    assert_eq!(filtered, mcp["structuredContent"]);
    assert_eq!(filtered["matchedCount"], 0);
    let clean = cli_result(&[
        "ingest",
        "regroup",
        "--catalog",
        path,
        "--model-free",
        "--preserve-groups",
    ]);
    let mcp = mcp_call(
        "ingest_regroup_catalog",
        json!({"catalog":cat,"modelFree":true,"preserveGroups":true}),
    );
    assert_eq!(clean, mcp["structuredContent"]);
    assert_eq!(
        clean["items"][0]["triage"]["analysisSource"],
        "unknown-rescan-required"
    );
    assert_eq!(fs::read(dir.path().join("01.png")).unwrap(), png);
}

#[test]
fn series_preview_resume_conflict_and_guarded_undo() {
    let dir = tempdir().unwrap();
    let file = dir.path().join("source.png");
    write_test_png(&file);
    let original = fs::read(&file).unwrap();
    let request = dir.path().join("request.json");
    let path = request.to_str().unwrap();
    let create = |name: &str| {
        let p = dir.path().join(name);
        cli_result(&[
            "project",
            "create",
            "--project",
            p.to_str().unwrap(),
            "--input",
            file.to_str().unwrap(),
        ]);
        p
    };
    let reference = create("a.photoproj");
    let b = create("b.photoproj");
    let c = create("c.photoproj");
    let change = |p: &std::path::Path, rev: u64, id: &str, ops: Value| {
        let asset =
            cli_result(&["inspect", "--project", p.to_str().unwrap()])["project"]["assetId"]
                .clone();
        let plan = json!({"schemaVersion":1,"assetId":asset,"baseRevision":rev,"requestId":id,"operations":ops});
        let result = mcp_call("apply_plan", json!({"project":p,"plan":plan}));
        assert_eq!(result["isError"], false, "{result}");
    };
    change(
        &reference,
        0,
        "grade",
        json!([
            {"op":"set","id":"light.exposure","value":0.4},
            {"op":"set","id":"color.warmth","value":5},
            {"op":"set","id":"light.contrast","value":12},
            {"op":"set","id":"color.saturation","value":-8},
            {"op":"set","id":"geometry.flipH","value":1}
        ]),
    );
    let input = json!({"action":"plan","reference":reference,"targets":[b,c],"batchId":"test",
        "locks":["light.contrast"],"previews":true});
    fs::write(&request, input.to_string()).unwrap();
    let plan = cli_result(&["series", "--request", path]);
    assert_eq!(
        plan,
        mcp_call("grade_series", json!({"request":input}))["structuredContent"]
    );
    let first = &plan["rows"][0];
    assert_ne!(first["beforeJpeg"], first["afterJpeg"]);
    assert_eq!(
        first["entry"]["plan"]["operations"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
    assert_eq!(
        first["entry"]["plan"]["operations"][0]["id"],
        "color.saturation"
    );
    let entries: Vec<_> = plan["rows"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| r["entry"].clone())
        .collect();
    let apply = json!({"action":"apply","entries":entries});
    fs::write(&request, apply.to_string()).unwrap();
    assert_eq!(run_json(&["series", "--request", path, "--json"]).0, 2);
    assert_eq!(
        mcp_call("grade_series", json!({"request":apply}))["isError"],
        true
    );
    let read = |p: &std::path::Path| {
        cli_result(&["inspect", "--project", p.to_str().unwrap()])["project"].clone()
    };
    assert_eq!(read(&b)["currentRevision"], 0);
    // Interrupt after the first successful entry. The persisted request must resume.
    let partial = json!({"action":"apply","entries":[entries[0]]});
    assert_eq!(
        mcp_call("grade_series", json!({"request":partial,"confirm":true}))["structuredContent"]["rows"]
            [0]["status"],
        "applied"
    );
    let resumed = cli_result(&["series", "--request", path, "--confirm"]);
    assert_eq!(resumed["rows"][0]["status"], "replayed");
    assert_eq!(resumed["rows"][1]["status"], "applied");
    assert_eq!(read(&b)["currentRevision"], 1);
    assert_eq!(read(&c)["recipe"]["colorSaturation"], -8.);
    change(
        &c,
        1,
        "manual",
        json!([{"op":"set","id":"light.exposure","value":0.5}]),
    );
    let undo = json!({"action":"undo","entries":entries});
    let result = mcp_call("grade_series", json!({"request":undo,"confirm":true}));
    assert_eq!(result["structuredContent"]["rows"][0]["status"], "undone");
    assert_eq!(result["structuredContent"]["rows"][1]["status"], "conflict");
    assert_eq!(read(&b)["recipe"]["colorSaturation"], 0.);
    assert_eq!(read(&c)["recipe"]["lightExposure"], 0.5);
    assert_eq!(read(&c)["currentRevision"], 2);
    assert_eq!(fs::read(&file).unwrap(), original);
}

#[test]
fn color_layout_and_candidate_match_stdio_without_committing() {
    let dir = tempdir().unwrap();
    let src = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../docs/planning/ios-prototype/rainy-street.jpg");
    let project = dir.path().join("street.photoproj");
    let p = project.to_str().unwrap();
    let created = cli_result(&[
        "project",
        "create",
        "--project",
        p,
        "--input",
        src.to_str().unwrap(),
    ]);
    let cli = cli_result(&["analyze", "--project", p]);
    let analysis = mcp_call("analyze_photo", json!({"project":p}));
    assert_eq!(cli, analysis["structuredContent"]);
    let layout = &cli["analysis"]["composition"]["colorLayout"];
    assert_eq!(layout["advice"][1]["intent"], "minimal");
    let plan = json!({"schemaVersion":1,"assetId":created["assetId"],"baseRevision":0,
        "requestId":"try-layout","operations":[layout["advice"][1]["operation"]]});
    let candidate = mcp_call("analyze_photo", json!({"project":p,"plan":plan}));
    assert!(!candidate["isError"].as_bool().unwrap());
    assert_ne!(
        candidate["structuredContent"]["analysis"]["composition"]["colorLayout"],
        *layout
    );
    assert_eq!(
        cli_result(&["inspect", "--project", p])["project"]["currentRevision"],
        0
    );
}

#[test]
fn studio_probes_and_resumable_delivery_preserve_frozen_output() {
    let tmp = tempdir().unwrap();
    let dir = tmp.path();
    let original = dir.join("photo.png");
    write_test_png(&original);
    let bytes = fs::read(&original).unwrap();
    let a = dir.join("a.photoproj");
    let b = dir.join("b.photoproj");
    let job = dir.join("exports");
    let input = dir.join("call.json");
    let file = input.to_str().unwrap();
    for p in [&a, &b] {
        cli_result(&[
            "project",
            "create",
            "--input",
            original.to_str().unwrap(),
            "--project",
            p.to_str().unwrap(),
        ]);
    }
    let patch = json!({"x":0.7,"y":0.24,"width":0.05,"height":0.05});
    for probe in [
        json!({"mode":"whiteBalance","x":0.1,"y":0.17}),
        json!({"mode":"monitor","regions":[patch,patch]}),
        json!({"mode":"target","region":patch,"axis":"sat","delta":-30}),
    ] {
        let data = json!({"project":a,"probe":probe});
        fs::write(&input, data.to_string()).unwrap();
        let result = cli_result(&["probe", "--request", file]);
        assert_eq!(result, mcp_call("probe_photo", data)["structuredContent"]);
        if probe["mode"] == "target" {
            assert!(!result["operations"].as_array().unwrap().is_empty());
        }
    }
    let create =
        json!({"action":"create","projects":[a,b],"job":job,"format":"png","colorSpace":"srgb"});
    fs::write(&input, create.to_string()).unwrap();
    assert_eq!(
        run_json(&["batch-export", "--request", file, "--json"]).0,
        2
    );
    assert!(!job.exists());
    let frozen = cli_result(&["batch-export", "--request", file, "--confirm"]);
    assert_eq!(frozen["rows"][1]["revision"], 0);
    let step = |data: Value| {
        mcp_call("batch_export", json!({"request":data,"confirm":true}))["structuredContent"]
            .clone()
    };
    let first = step(json!({"action":"run","job":job,"index":0}));
    assert_eq!(first["rows"][0]["status"], "done", "{first}");
    assert_eq!(first["rows"][1]["status"], "pending");
    let asset =
        cli_result(&["inspect", "--project", b.to_str().unwrap()])["project"]["assetId"].clone();
    let change = json!({"schemaVersion":1,"assetId":asset,"baseRevision":0,"requestId":"change","operations":[{"op":"set","id":"light.exposure","value":1}]});
    assert_eq!(
        mcp_call("apply_plan", json!({"project":b,"plan":change}))["isError"],
        false
    );
    let snapshot = json!({"action":"name","project":b,"revision":0,"name":"Neutral"});
    fs::write(&input, snapshot.to_string()).unwrap();
    assert_eq!(run_json(&["snapshot", "--request", file, "--json"]).0, 2);
    assert_eq!(
        cli_result(&["snapshot", "--request", file, "--confirm"])["names"]["0"],
        "Neutral"
    );
    assert_eq!(
        mcp_call(
            "edit_snapshot",
            json!({"request":{"action":"list","project":b}})
        )["structuredContent"]["names"]["0"],
        "Neutral"
    );
    let restore =
        json!({"action":"restore","project":b,"revision":0,"baseRevision":0,"requestId":"restore"});
    assert_eq!(
        mcp_call("edit_snapshot", json!({"request":restore,"confirm":true}))["isError"],
        true
    );
    // Simulate a crash between publishing and the final journal write.
    let journal = job.join(".lumasway-export.json");
    let mut interrupted: Value = serde_json::from_slice(&fs::read(&journal).unwrap()).unwrap();
    interrupted["rows"][0]["status"] = json!("publishing");
    fs::write(&journal, interrupted.to_string()).unwrap();
    let output = job.join("0001.png");
    let second = job.join("0002.png");
    let time = fs::metadata(&output).unwrap().modified().unwrap();
    fs::write(&second, b"existing").unwrap();
    let run = step(json!({"action":"run","job":job}));
    assert_eq!(run["rows"][0]["status"], "done");
    assert_eq!(run["rows"][1]["status"], "failed");
    assert_eq!(fs::read(&second).unwrap(), b"existing");
    fs::remove_file(&second).unwrap();
    fs::write(&input, json!({"action":"retry","job":job}).to_string()).unwrap();
    let retry = cli_result(&["batch-export", "--request", file, "--confirm"]);
    assert_eq!(retry["rows"][1]["status"], "done", "{retry}");
    assert_eq!(time, fs::metadata(&output).unwrap().modified().unwrap());
    assert_eq!(fs::read(&output).unwrap(), fs::read(&second).unwrap());
    assert_eq!(fs::read(&original).unwrap(), bytes);
}

#[test]
fn agent_preview_is_identical_across_cli_and_mcp_and_does_not_commit() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("test.png");
    write_test_png(&source);
    let project = dir.path().join("scene.photoproj");
    let p = project.to_str().unwrap();
    let info = cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let candidate = json!({
        "schemaVersion":1, "assetId":info["assetId"], "baseRevision":0, "requestId":"preview",
        "operations":[
            {"op":"set","id":"local.2.enabled","value":1},
            {"op":"set","id":"local.2.exposure","value":0.35},
            {"op":"set","id":"point.3.hue","value":15},
            {"op":"set","id":"geometry.flipH","value":true},
            {"op":"set","id":"geometry.crop","value":{"x":0.05,"y":0.05,"width":0.9,"height":0.9}},
            {"op":"reset","id":"curve.master"}
        ]
    });
    let plan = dir.path().join("plan.json");
    fs::write(&plan, candidate.to_string()).unwrap();
    let a = dir.path().join("a.png");
    let b = dir.path().join("b.png");
    cli_result(&["preview", "--project", p, "--plan", plan.to_str().unwrap(),
        "--strength", "0.8", "--out", a.to_str().unwrap()]);
    let mut args = json!({"project":p,"plan":candidate,"strength":0.8,"out":b});
    let result = mcp_call("preview_plan", args.clone());
    assert_eq!(result["structuredContent"]["outPath"], json!(b), "{result}");
    assert_eq!(fs::read(&a).unwrap(), fs::read(&b).unwrap());
    assert_eq!(mcp_call("preview_plan", args.clone())["isError"], true);
    args["out"] = json!(project.join("bad.png"));
    assert_eq!(mcp_call("preview_plan", args.clone())["isError"], true);
    args["out"] = json!(dir.path().join("stale.png"));
    args["plan"]["baseRevision"] = json!(1);
    assert_eq!(mcp_call("preview_plan", args)["isError"], true);
    assert_eq!(cli_result(&["inspect", "--project", p])["project"]["currentRevision"], 0);
}

#[test]
fn vision_reference_requires_explicit_consent_and_a_capable_model() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("private-reference.png");
    write_test_png(&source);
    let project = dir.path().join("target.photoproj");
    let p = project.to_str().unwrap();
    let input = source.to_str().unwrap();
    cli_result(&["project", "create", "--project", p, "--input", input]);
    let base = ["ai", "plan", "--project", p, "--profile", "mock", "--prompt", "match",
                "--reference", input, "--json"];
    for extra in [
        &["--allow-media-to", "mock"][..],
        &["--input-mode", "preview"],
        &["--input-mode", "preview", "--allow-media-to", "elsewhere"],
        &["--input-mode", "preview", "--allow-media-to", "mock"],
    ] {
        let (exit, result) = run_json(&[base.as_slice(), extra].concat());
        assert_eq!(exit, 8, "{result}");
    }
    let (exit, _) = run_json(&[base.as_slice(), &["--input-mode", "preview", "--allow-media-to",
        "mock", "--reference-before", input]].concat());
    assert_eq!(exit, 2);
    assert_eq!(cli_result(&["inspect", "--project", p])["project"]["currentRevision"], 0);
}

#[test]
fn image_generation_never_writes_a_proposal() {
    let dir = tempdir().unwrap();
    let source = dir.path().join("photo.png");
    write_test_png(&source);
    let project = dir.path().join("target.photoproj");
    let p = project.to_str().unwrap();
    cli_result(&["project", "create", "--project", p, "--input", source.to_str().unwrap()]);
    let output = dir.path().join("plan.json");
    for prompt in ["生成一张猫的照片", "generative fill", "add a cat"] {
        let (exit, result) = run_json(&["ai", "plan", "--project", p, "--prompt", prompt,
            "--out", output.to_str().unwrap(), "--json"]);
        assert_eq!(exit, 8, "{result}");
        assert!(!output.exists());
    }
    assert_eq!(cli_result(&["inspect", "--project", p])["project"]["currentRevision"], 0);
}

#[test]
fn saved_look_and_selection_match_across_cli_and_mcp() {
    let dir = tempdir().unwrap();
    let at = |name: &str| dir.path().join(name);
    let src = at("source.png");
    write_test_png(&src);
    let original = fs::read(&src).unwrap();
    let project = at("test.photoproj");
    let p = project.to_str().unwrap();
    let start = cli_result(&[
        "project",
        "create",
        "--project",
        p,
        "--input",
        src.to_str().unwrap(),
    ]);
    let request = at("request.json");
    let file = request.to_str().unwrap();
    let mut paint = json!({"project": p,"out":at("paint.png"),"marks":[
        {"tool":"sample","point":[0.3,0.3],"blend":"protect","tolerance":0.25},
        {"tool":"brush","points":[[0.1,0.1],[0.3,0.2]],"blend":"add","radius":0.05,"feather":0.8}
    ]});
    fs::write(file, paint.to_string()).unwrap();
    let mask = cli_result(&["mask", "create", "--request", file]);
    assert_eq!(mask["revision"], 0);
    paint["out"] = json!(at("paint-mcp.png"));
    assert_eq!(mcp_call("create_mask", paint)["isError"], false);
    assert_eq!(
        fs::read(at("paint.png")).unwrap(),
        fs::read(at("paint-mcp.png")).unwrap()
    );
    let plan = json!({"schemaVersion":1,"requestId":"look","assetId":start["assetId"],"baseRevision":0,
        "operations":[{"op":"set","id":"detail.waveletDenoise","value":42},
            {"op":"set","id":"detail.bandTexture","value":-20},
            {"op":"set","id":"effects.fade","value":14}]});
    fs::write(file, plan.to_string()).unwrap();
    cli_result(&["recipe", "apply", "--project", p, "--plan", file]);
    let manifest = fs::read(project.join("manifest.json")).unwrap();
    assert_eq!(
        serde_json::from_slice::<Value>(&manifest).unwrap()["formatVersion"],
        3
    );
    let cube = at("baked.cube");
    let report = cli_result(&[
        "lut",
        "export",
        "--project",
        p,
        "--out",
        cube.to_str().unwrap(),
    ]);
    assert_eq!(report["included"], json!(["effects.fade"]));
    assert_eq!(report["skipped"].as_array().unwrap().len(), 2);
    assert_eq!(
        mcp_call("export_lut", json!({"project":p,"out":at("mcp.cube")}))["isError"],
        false
    );
    assert_eq!(
        mcp_call("export_lut", json!({"project":p,"out":cube}))["isError"],
        true
    );
    assert_eq!(fs::read(&cube).unwrap(), fs::read(at("mcp.cube")).unwrap());
    let png = at("strict.png");
    let report = cli_result(&[
        "export",
        "--project",
        p,
        "--out",
        png.to_str().unwrap(),
        "--format",
        "png16",
        "--verification",
        "strict",
    ]);
    assert_eq!(report["meanAbsoluteError"], 0.0);
    let other = mcp_call(
        "export_image",
        json!({"project":p,"out":at("other.png"),"format":"png16","verification":"strict"}),
    );
    assert_eq!(other["isError"], false, "{other}");
    let bytes = fs::read(&png).unwrap();
    assert_eq!(&bytes[24..26], &[16, 2]);
    assert_eq!(bytes, fs::read(at("other.png")).unwrap());
    assert_eq!(manifest, fs::read(project.join("manifest.json")).unwrap());
    assert_eq!(original, fs::read(&src).unwrap());
}

#[test]
fn proposal_review_checks_effective_targets_and_never_commits() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    let photo = root.join("sample.png");
    write_test_png(&photo);
    let project = root.join("sample.photoproj");
    let path = project.to_str().unwrap();
    let info = cli_result(&["project","create","--input",photo.to_str().unwrap(),"--project",path]);
    let plan = json!({"schemaVersion":1,"assetId":info["assetId"],"baseRevision":0,
        "requestId":"review","operations":[{"op":"set","id":"light.exposure","value":3}]});
    let points = json!([{"x":0.5,"y":0.5,"goal":"color"}]);
    let plan_path = root.join("plan.json");
    let points_path = root.join("points.json");
    fs::write(&plan_path,plan.to_string()).unwrap();
    fs::write(&points_path,points.to_string()).unwrap();
    let mut args = json!({"project":path,"points":points,"plan":plan});
    for strength in [0.,0.5,1.] {
        args["strength"]=json!(strength);
        let cli=cli_result(&["review-plan","--project",path,"--plan",plan_path.to_str().unwrap(),
            "--points",points_path.to_str().unwrap(),"--strength",&strength.to_string()]);
        assert_eq!(mcp_call("review_plan",args.clone())["structuredContent"],cli);
        let risks=cli["confirm"].as_array().unwrap();
        assert_eq!(risks.contains(&json!("exposure")),strength>0.7);
        if strength == 0. {assert_eq!(cli["before"],cli["after"]);}
        else {assert_eq!(cli["targets"]["light.exposure"],3.*strength);}
    }
    let skill = root.join("personal.md");
    let replacement = root.join("second.json");
    fs::write(&skill, "Lift shadows gently.").unwrap();
    let mut refine = vec!["ai","plan","--project",path,"--profile","mock","--prompt","Lift shadows",
        "--skill-file",skill.to_str().unwrap(),"--refine",plan_path.to_str().unwrap(),"--points",
        points_path.to_str().unwrap(),"--strength","0.5","--out",replacement.to_str().unwrap()];
    let result = cli_result(&refine);
    assert_eq!(result["review"]["checks"][0]["point"], points[0]);
    assert!(replacement.is_file());
    refine.pop();
    refine.extend([plan_path.to_str().unwrap(),"--json"]);
    assert_ne!(run_json(&refine).0,0);
    assert_eq!(fs::read_to_string(&plan_path).unwrap(), plan.to_string());
    args["points"][0]["x"]=json!(1.1);
    assert_eq!(mcp_call("review_plan",args.clone())["isError"],true);
    args["points"]=json!(vec![points[0].clone();5]);
    assert_eq!(mcp_call("review_plan",args.clone())["isError"],true);
    args["points"]=points;
    args["plan"]["operations"]=json!([{"op":"set","id":"geometry.crop","value":{"x":0,"y":0,"width":0.5,"height":0.5}}]);
    let response=mcp_call("review_plan",args);
    assert_eq!(response["structuredContent"]["comparable"],false,"{response}");
    assert!(response["structuredContent"]["checks"][0]["after"].is_null());
    assert_eq!(cli_result(&["inspect","--project",path])["project"]["currentRevision"],0);
    cli_result(&["recipe","apply","--project",path,"--plan",plan_path.to_str().unwrap()]);
    assert_eq!(run_json(&["review-plan","--project",path,"--plan",plan_path.to_str().unwrap(),"--json"]).0,6);
}
