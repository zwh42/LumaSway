#![cfg(target_os = "macos")]

use serde_json::{Value, json};
use std::fs;
use std::io::Write;
use std::path::Path;
use std::process::{Command, Stdio};

#[test]
fn packaged_cli_and_mcp_classify_only_selected_photos() {
    let temp = tempfile::tempdir().unwrap();
    let repo = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let cli = temp.path().join("lumasway");
    fs::copy(env!("CARGO_BIN_EXE_lumasway"), &cli).unwrap();
    let source = temp.path().join("photos");
    fs::create_dir(&source).unwrap();
    let files = ["街拍 1.ARW", "街拍 1.JPG", "unreadable.jpg"];
    fs::write(source.join(files[0]), b"RAW placeholder").unwrap();
    let jpeg = repo.join("docs/planning/ios-prototype/rainy-street.jpg");
    fs::copy(&jpeg, source.join(files[1])).unwrap();
    fs::write(source.join(files[2]), b"bad image").unwrap();
    fs::copy(&jpeg, source.join("unselected.jpg")).unwrap();

    let mut scan = Command::new(&cli);
    scan.args(["ingest", "scan", "--source"]).arg(&source);
    scan.args(["--classify", "--fast", "--json"]);
    for file in files {
        scan.args(["--file", file]);
    }
    let missing = scan.output().unwrap();
    assert!(!missing.status.success());
    assert!(String::from_utf8_lossy(&missing.stdout).contains("lumasway-scenes"));

    // Compile the same analyzer as the app without depending on a preinstalled bundle.
    let status = Command::new("swiftc")
        .current_dir(repo.join("Apps/Mac"))
        .args([
            "-parse-as-library",
            "-swift-version",
            "6",
            "Sources/LumaSwayCore/State/LibrarySceneAnalyzer.swift",
            "Tools/LumaSwayScenes.swift",
            "-o",
        ])
        .arg(temp.path().join("lumasway-scenes"))
        .status()
        .unwrap();
    assert!(status.success());
    let out = scan.output().unwrap();
    let cli_result: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert!(out.status.success(), "{cli_result}");
    let items = cli_result["result"]["items"].as_array().unwrap();
    assert_eq!(items.len(), 2);
    for item in items {
        if item["isRawJpegPair"] == true {
            // Model revisions may yield different labels.
            assert!(item["scenes"].is_array());
        } else {
            assert_eq!(item["displayName"], files[2]);
            assert!(item.get("scenes").is_none());
        }
    }
    let mut server = Command::new(cli)
        .arg("mcp")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let req = json!({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {
        "name": "ingest_scan_and_group", "arguments": {
            "source": source, "metadataOnly": true, "classify": true, "selectedFiles": files
        }
    }});
    writeln!(server.stdin.take().unwrap(), "{req}").unwrap();
    let out = server.wait_with_output().unwrap();
    let reply: Value = serde_json::from_slice(&out.stdout).unwrap();
    let catalog: Value =
        serde_json::from_str(reply["result"]["content"][0]["text"].as_str().unwrap()).unwrap();
    assert_eq!(catalog["items"], cli_result["result"]["items"]);
    assert_eq!(
        fs::read(source.join(files[1])).unwrap(),
        fs::read(jpeg).unwrap()
    );
}
