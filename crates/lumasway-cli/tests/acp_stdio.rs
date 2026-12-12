//! A synthetic ACP client talking to the actual child over both stdio pipes.
use lumasway_contract::EditOperation;
use serde_json::{Value, json};
use std::io::{BufRead, BufReader, Write};
use std::process::{Child, ChildStdout, Command, Stdio};

struct Client {
    child: Child,
    replies: BufReader<ChildStdout>,
}

fn rpc(id: u64, method: &str, params: Value) -> Value {
    json!({"jsonrpc":"2.0","id":id,"method":method,"params":params})
}

fn session_options() -> Value {
    json!({"cwd":std::env::temp_dir().join("private-marker-does-not-exist"),"mcpServers":[]})
}

impl Client {
    fn start() -> Self {
        let mut child = Command::new(env!("CARGO_BIN_EXE_lumasway"))
            .arg("acp")
            .env_clear()
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let replies = BufReader::new(child.stdout.take().unwrap());
        Self { child, replies }
    }

    fn send(&mut self, request: impl std::fmt::Display) {
        writeln!(self.child.stdin.as_mut().unwrap(), "{request}").unwrap();
    }

    fn receive(&mut self) -> Value {
        let mut line = String::new();
        assert!(self.replies.read_line(&mut line).unwrap() > 0);
        assert!(
            !line.contains("private-marker"),
            "private content was returned"
        );
        let response: Value = serde_json::from_str(&line).unwrap();
        assert_eq!(response["jsonrpc"], "2.0");
        response
    }

    fn call(&mut self, id: u64, method: &str, params: Value) -> Value {
        self.send(rpc(id, method, params));
        let reply = self.receive();
        assert_eq!(reply["id"], id, "{reply}");
        reply
    }

    fn initialize(&mut self) {
        let r = self.call(
            0,
            "initialize",
            json!({
                "protocolVersion":2,
                "clientCapabilities":{"fs":{"readTextFile":true}, "terminal":true},
                "clientInfo":{"name":"private-marker-client","version":"test"}
            }),
        );
        let init = &r["result"];
        assert_eq!(init["protocolVersion"], 1);
        assert_eq!(init["authMethods"], json!([]));
        assert_eq!(
            init["agentCapabilities"]["promptCapabilities"]["image"],
            false
        );
        assert_eq!(
            init["agentCapabilities"]["sessionCapabilities"]["close"],
            json!({})
        );
    }

    fn finish(mut self) {
        drop(self.child.stdin.take());
        let mut extra = String::new();
        assert_eq!(self.replies.read_line(&mut extra).unwrap(), 0, "{extra}");
        let output = self.child.wait_with_output().unwrap();
        assert!(output.status.success() && output.stderr.is_empty());
    }
}

#[test]
fn tutorial_turn_returns_only_pasteable_operations_and_no_context() {
    let mut client = Client::start();
    assert!(
        client
            .call(1, "session/new", session_options())
            .get("error")
            .is_some()
    );
    client.initialize();
    let id = client.call(2, "session/new", session_options())["result"]["sessionId"].clone();
    assert!(id.is_string());
    client.send(json!({"jsonrpc":"2.0","method":"session/cancel","params":{"sessionId":id}}));
    client.send(json!({
        "jsonrpc":"2.0","method":"session/prompt","id":"turn",
        "params":{"sessionId":id,"prompt":[
            {"type":"text","text":"private-marker, 曝光 +0.3，高光 -20"},
            {"type":"text","text":"Temperature 5700 K"}
        ]}
    }));
    let update = client.receive();
    assert_eq!(update["method"], "session/update");
    assert!(update.get("id").is_none());
    assert_eq!(update["params"]["sessionId"], id);
    let chunk = &update["params"]["update"];
    assert_eq!(chunk["sessionUpdate"], "agent_message_chunk");
    assert_eq!(chunk["content"]["type"], "text");
    let output: Value = serde_json::from_str(chunk["content"]["text"].as_str().unwrap()).unwrap();
    assert_eq!(output.as_object().unwrap().len(), 1);
    let ops = &output["operations"];
    let parsed: Vec<EditOperation> = serde_json::from_value(ops.clone()).unwrap();
    assert_eq!(parsed.len(), 3);
    for (op, (control, target)) in ops.as_array().unwrap().iter().zip([
        ("light.exposure", 0.3),
        ("light.highlights", -20.0),
        ("color.warmth", 8.0),
    ]) {
        assert_eq!(op["id"], control);
        assert_eq!(op["value"].as_f64(), Some(target));
    }
    let result = client.receive();
    assert_eq!(result["id"], "turn");
    assert_eq!(result["result"]["stopReason"], "end_turn");

    // A new turn cannot replay the first prompt or its operations.
    client.send(rpc(
        4,
        "session/prompt",
        json!({"sessionId":id,"prompt":[
            {"type":"text","text":"private-marker, Exposure +999"}
        ]}),
    ));
    let hint = client.receive();
    let text = hint["params"]["update"]["content"]["text"]
        .as_str()
        .unwrap();
    assert!(text.contains("RGB") && !text.contains("999") && !text.contains("operations"));
    assert_eq!(client.receive()["result"]["stopReason"], "end_turn");
    client.finish();
}

#[test]
fn rejects_external_context_media_and_oversized_requests_then_resynchronizes() {
    let mut client = Client::start();
    client.send("{private-marker");
    assert_eq!(client.receive()["error"]["code"], -32700);
    client.send("x".repeat(160 * 1024));
    assert_eq!(client.receive()["error"]["code"], -32600);
    client.initialize();

    for method in [
        "authenticate",
        "terminal/create",
        "fs/read_text_file",
        "session/request_permission",
        "private-marker",
    ] {
        assert_eq!(client.call(2, method, json!({}))["error"]["code"], -32601);
    }
    for (field, value) in [
        ("mcpServers", json!([{"command":"private-marker"}])),
        ("additionalDirectories", json!(["private-marker"])),
        ("systemPrompt", json!({})),
        ("cwd", json!("relative")),
    ] {
        let mut params = session_options();
        params[field] = value;
        assert_eq!(
            client.call(3, "session/new", params)["error"]["code"],
            -32602
        );
    }
    let id = client.call(4, "session/new", session_options())["result"]["sessionId"].clone();
    for block in [
        json!({"type":"image","data":"private-marker","mimeType":"image/png"}),
        json!({"type":"resource_link","uri":"file:///private-marker"}),
        json!({"type":"resource","resource":{"text":"private-marker"}}),
        json!({"type":"text","text":"https://example.org/private-marker"}),
        json!({"type":"text","text":"file:private-marker"}),
        json!({"type":"text","text":"x".repeat(16*1024)}),
        json!({"type":"text","text":"adjust","path":"private-marker"}),
    ] {
        let params =
            json!({"sessionId":id,"prompt":[{"type":"text","text":"Exposure +0.2"},block]});
        assert_eq!(
            client.call(5, "session/prompt", params)["error"]["code"],
            -32602
        );
    }
    client.finish();
}

#[test]
fn active_session_limit_and_idempotent_close() {
    let mut client = Client::start();
    client.initialize();
    let mut ids = std::collections::HashSet::new();
    for i in 1..=32 {
        let reply = client.call(i, "session/new", session_options());
        let session = reply["result"]["sessionId"].as_str().unwrap();
        assert!(ids.insert(session.to_owned()));
    }
    assert_eq!(
        client.call(33, "session/new", session_options())["error"]["code"],
        1001
    );
    let id = ids.iter().next().unwrap();
    for n in 34..=35 {
        assert_eq!(
            client.call(n, "session/close", json!({"sessionId":id}))["result"],
            json!({})
        );
    }
    let params = json!({"sessionId":id,"prompt":[{"type":"text","text":"contrast +5"}]});
    assert_eq!(
        client.call(36, "session/prompt", params)["error"]["code"],
        -32002
    );
    let replacement = client.call(37, "session/new", session_options());
    assert!(!ids.contains(replacement["result"]["sessionId"].as_str().unwrap()));
    client.finish();
}
