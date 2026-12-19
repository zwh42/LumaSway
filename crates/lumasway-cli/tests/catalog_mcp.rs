//! Black-box coverage of the restricted MCP transport and copyable host config.

use serde_json::{Value, json};
use std::fs;
use std::io::Write;
use std::path::Path;
use std::process::{Command, Stdio};
use tempfile::tempdir;

const BINARY: &str = env!("CARGO_BIN_EXE_lumasway");
const CANARY: &str = "catalog-must-not-read-this-local-value";

fn cli(cwd: &Path) -> Command {
    let mut command = Command::new(BINARY);
    command
        .current_dir(cwd)
        .env("HOME", cwd)
        .env("XDG_CONFIG_HOME", cwd)
        .env("LUMASWAY_AUTH_FILE", cwd.join("auth.json"))
        .env("LUMASWAY_API_KEY", CANARY);
    command
}

fn call(name: &str, arguments: Value) -> Value {
    json!({
        "jsonrpc":"2.0", "id":name, "method":"tools/call",
        "params": {"name":name,"arguments":arguments}
    })
}

fn session(cwd: &Path, restricted: bool, input: &[Value]) -> Vec<Value> {
    let mut command = cli(cwd);
    command.arg("mcp");
    if restricted {
        command.arg("--catalog-only");
    }
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    {
        let mut writer = child.stdin.take().unwrap();
        for request in input {
            writeln!(writer, "{request}").unwrap();
        }
    }
    let output = child.wait_with_output().unwrap();
    assert!(output.status.success(), "{:?}", output.status);
    assert!(output.stderr.is_empty());
    let stdout = String::from_utf8(output.stdout).unwrap();
    assert!(!stdout.contains(CANARY));
    stdout
        .lines()
        .map(|s| serde_json::from_str(s).unwrap())
        .collect()
}

#[test]
fn catalog_advertises_and_serves_only_embedded_data_and_inline_tutorials() {
    let dir = tempdir().unwrap();
    let replies = session(
        dir.path(),
        true,
        &[
            json!({"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}),
            json!({"jsonrpc":"2.0","method":"notifications/initialized"}),
            json!({"jsonrpc":"2.0","id":1,"method":"tools/list"}),
            call("list_controls", json!({})),
            call("list_presets", json!({})),
            call(
                "parse_tutorial",
                json!({"text":"Exposure +0.3, Highlights -20"}),
            ),
            call(
                "parse_tutorial",
                json!({"text":"色温 5600K，色调 -3","raw":true,"lang":"zh"}),
            ),
        ],
    );
    assert_eq!(replies.len(), 6);
    assert_eq!(replies[0]["result"]["protocolVersion"], "2025-06-18");
    let tools = replies[1]["result"]["tools"].as_array().unwrap();
    assert_eq!(tools.len(), 3);
    for (index, name) in ["list_controls", "list_presets", "parse_tutorial"]
        .iter()
        .enumerate()
    {
        assert_eq!(tools[index]["name"], *name);
        assert_eq!(tools[index]["annotations"]["readOnlyHint"], true);
        assert_eq!(tools[index]["annotations"]["openWorldHint"], false);
        assert_eq!(tools[index]["inputSchema"]["additionalProperties"], false);
    }
    assert!(
        replies[2]["result"]["structuredContent"]["controls"]
            .as_array()
            .unwrap()
            .len()
            > 10
    );
    assert!(
        replies[3]["result"]["structuredContent"]["presets"]
            .as_array()
            .unwrap()
            .len()
            > 5
    );
    let skills = replies[3]["result"]["structuredContent"]["photoSkills"]
        .as_array()
        .unwrap();
    assert_eq!(skills.len(), 6);
    for skill in skills {
        for lang in ["en", "zhCn"] {
            assert!(!skill["prompt"][lang].as_str().unwrap().is_empty());
        }
    }
    let english = &replies[4]["result"]["structuredContent"];
    assert_eq!(english["operations"][0]["id"], "light.exposure");
    assert_eq!(english["operations"][0]["value"], 0.3);
    assert_eq!(english["operations"][1]["value"], -20.0);
    let chinese = &replies[5]["result"]["structuredContent"];
    assert_eq!(chinese["operations"][0]["id"], "wb.kelvin");
    assert_eq!(chinese["operations"][1]["id"], "wb.tint");
    assert!(chinese["summary"].as_str().unwrap().contains("教程"));
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
}

#[test]
fn direct_project_calls_and_unexpected_arguments_are_rejected_without_side_effects() {
    let dir = tempdir().unwrap();
    let sentinel = dir.path().join("auth.json");
    fs::write(&sentinel, CANARY).unwrap();
    // Set a stale access time to detect accidental auth store reads on filesystems
    // that track them. The input is a synthetic disposable file.
    let file = fs::File::options().write(true).open(&sentinel).unwrap();
    file.set_times(fs::FileTimes::new().set_accessed(std::time::UNIX_EPOCH))
        .unwrap();
    let initial = file.metadata().unwrap();
    let full = session(
        dir.path(),
        false,
        &[json!({"jsonrpc":"2.0","id":0,"method":"tools/list"})],
    );
    let blocked: Vec<Value> = full[0]["result"]["tools"].as_array().unwrap().iter()
        .filter_map(|tool| tool["name"].as_str())
        .filter(|name| !matches!(*name,"list_controls"|"list_presets"|"parse_tutorial"))
        .map(|name| call(name,json!({"project":"auth.json","file":"auth.json","out":"result.jpg","catalogOnly":false})))
        .collect();
    assert!(blocked.len() > 10);
    let rejected = session(dir.path(), true, &blocked);
    assert_eq!(rejected.len(), blocked.len());
    for reply in rejected {
        assert_eq!(reply["error"]["code"], -32601, "{reply}");
        assert!(reply.get("result").is_none());
    }
    let malformed = [
        call("parse_tutorial", json!({"textFile":"auth.json"})),
        call(
            "parse_tutorial",
            json!({"text":"Exposure +1","project":"auth.json"}),
        ),
        call("parse_tutorial", json!({"text":"Exposure +1","raw":1})),
        call("parse_tutorial", json!({"text":"Exposure +1","lang":"fr"})),
        call("parse_tutorial", json!(["Exposure +1"])),
        call("list_presets", json!({"project":"auth.json"})),
        call("list_controls", json!({"file":"auth.json"})),
    ];
    let replies = session(dir.path(), true, &malformed);
    assert_eq!(replies.len(), malformed.len());
    assert!(replies.iter().all(|r| r["result"]["isError"] == true));
    let meta = file.metadata().unwrap();
    assert_eq!(meta.accessed().unwrap(), initial.accessed().unwrap());
    assert_eq!(meta.modified().unwrap(), initial.modified().unwrap());
    assert_eq!(fs::read_to_string(&sentinel).unwrap(), CANARY);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn oversized_frames_and_multibyte_tutorials_leave_stdio_synchronized() {
    let dir = tempdir().unwrap();
    let replies = session(
        dir.path(),
        true,
        &[
            call("parse_tutorial", json!({"text":"x".repeat(130 * 1024)})),
            call(
                "parse_tutorial",
                json!({"text":format!("曝光 +1，{}", "字".repeat(6000))}),
            ),
            json!({"jsonrpc":"2.0","id":42,"method":"ping"}),
        ],
    );
    assert_eq!(replies.len(), 3);
    assert_eq!(replies[0]["error"]["code"], -32600);
    assert_eq!(replies[1]["result"]["isError"], true);
    assert_eq!(replies[2]["result"], json!({}));
    assert_eq!(replies[2]["id"], 42);
}

#[test]
fn host_config_uses_real_executable_and_never_enables_project_access() {
    let dir = tempdir().unwrap();
    let output = cli(dir.path())
        .args(["mcp", "--print-config"])
        .output()
        .unwrap();
    assert!(output.status.success());
    let config: Value = serde_json::from_slice(&output.stdout).unwrap();
    let program = Path::new(
        config["mcpServers"]["lumasway"]["command"]
            .as_str()
            .unwrap(),
    );
    assert!(program.is_absolute());
    assert_eq!(
        program.canonicalize().unwrap(),
        Path::new(BINARY).canonicalize().unwrap()
    );
    assert_eq!(
        config,
        json!({"mcpServers":{"lumasway":{"command":program,"args":["mcp","--catalog-only"]}}})
    );
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
}
