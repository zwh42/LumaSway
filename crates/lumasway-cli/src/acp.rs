//! Restricted ACP v1 stdio agent for inline, offline RGB tutorials.
//! <https://agentclientprotocol.com/protocol/v1/prompt-turn>
//! No project, working directory, credentials, tools or provider are opened.
//! This subset explicitly refuses MCP server descriptions and resource links.

use lumasway_ai::tutorial::{MAX_TUTORIAL_BYTES, parse_tutorial};
use lumasway_contract::InputClassification;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::io::{self, BufRead, Read, Write};
use std::path::Path;

const MAX_FRAME: usize = 128 * 1024;
const MAX_SESSIONS: usize = 32;
const TEXT_ONLY: &str =
    "Paste an inline RGB photo tutorial. Files, links, tools and media are unavailable.";
type RpcError = (i32, &'static str);

#[derive(Default)]
struct Agent {
    initialized: bool,
    next_session: u64,
    sessions: HashSet<String>,
}

fn error(id: &Value, (code, message): RpcError) -> Value {
    json!({"jsonrpc":"2.0", "id":id, "error":{"code":code, "message":message}})
}

pub fn run_stdio_server() -> io::Result<()> {
    let mut input = io::stdin().lock();
    let mut out = io::BufWriter::new(io::stdout().lock());
    let mut agent = Agent::default();
    let mut frame = Vec::new();
    loop {
        frame.clear();
        // Bound allocation even when a peer never terminates a line. Discard
        // the rest of an oversized frame without treating it as a new request.
        let n = (&mut input)
            .take(MAX_FRAME as u64 + 2)
            .read_until(b'\n', &mut frame)?;
        if n == 0 {
            return Ok(());
        }
        let line = frame.strip_suffix(b"\n").unwrap_or(&frame);
        let line = line.strip_suffix(b"\r").unwrap_or(line);
        if line.len() > MAX_FRAME {
            if !frame.ends_with(b"\n") {
                input.skip_until(b'\n')?;
            }
            writeln!(
                out,
                "{}",
                error(&Value::Null, (-32600, "ACP request exceeds 128 KiB"))
            )?;
        } else {
            match serde_json::from_slice(line) {
                Ok(req) => agent.handle(req, &mut out)?,
                Err(_) => writeln!(out, "{}", error(&Value::Null, (-32700, "Invalid JSON")))?,
            }
        }
        out.flush()?;
    }
}

impl Agent {
    fn handle(&mut self, request: Value, out: &mut impl Write) -> io::Result<()> {
        let invalid = || error(&Value::Null, (-32600, "Invalid JSON-RPC request"));
        let Some(method) = request["method"]
            .as_str()
            .filter(|_| request["jsonrpc"] == "2.0")
        else {
            return writeln!(out, "{}", invalid());
        };
        let Some(id) = request.get("id") else {
            // Notifications have no reply. All turns finish synchronously,
            // so a session/cancel received here has no outstanding work.
            return Ok(());
        };
        if !(id.is_i64() || id.is_u64() || id.as_str().is_some_and(|s| s.len() <= 128)) {
            return writeln!(out, "{}", invalid());
        }
        match self.dispatch(method, &request["params"]) {
            Ok((result, update)) => {
                if let Some(params) = update {
                    let notification =
                        json!({"jsonrpc":"2.0","method":"session/update","params":params});
                    writeln!(out, "{notification}")?;
                }
                let response = json!({"jsonrpc":"2.0", "id":id, "result":result});
                writeln!(out, "{response}")
            }
            Err(e) => writeln!(out, "{}", error(id, e)),
        }
    }

    fn dispatch(
        &mut self,
        method: &str,
        params: &Value,
    ) -> Result<(Value, Option<Value>), RpcError> {
        let invalid = (-32602, "Invalid ACP parameters");
        match method {
            "initialize" => {
                if self.initialized {
                    return Err((-32600, "Already initialized"));
                }
                if params["protocolVersion"].as_u64().unwrap_or_default() == 0
                    || params
                        .get("clientCapabilities")
                        .is_some_and(|v| !v.is_object())
                {
                    return Err(invalid);
                }
                self.initialized = true;
                // Negotiate down to v1 if the client requests a newer version.
                Ok((
                    json!({
                        "protocolVersion":1,
                        "agentInfo":{"name":"lumasway","title":"LumaSway · Offline RGB tutorials","version":env!("CARGO_PKG_VERSION")},
                        "agentCapabilities":{
                            "loadSession":false,
                            "promptCapabilities":{"image":false,"audio":false,"embeddedContext":false},
                            "mcpCapabilities":{"http":false,"sse":false},
                            "sessionCapabilities":{"close":{}}
                        },
                        "authMethods":[]
                    }),
                    None,
                ))
            }
            _ if !self.initialized => Err((-32600, "Initialize ACP first")),
            "session/new" => {
                // Check the path lexically. It may refer to a private or
                // nonexistent directory and never becomes process state.
                if !params["cwd"]
                    .as_str()
                    .is_some_and(|s| !s.contains('\0') && Path::new(s).is_absolute())
                {
                    return Err((-32602, "An absolute cwd is required"));
                }
                if !only_fields(params, &["cwd", "mcpServers"])
                    || params
                        .get("mcpServers")
                        .is_some_and(|v| !v.as_array().is_some_and(Vec::is_empty))
                {
                    return Err((-32602, "Set mcpServers to [] and omit external context"));
                }
                if self.sessions.len() >= MAX_SESSIONS {
                    // Implementation-specific code outside the ACP/JSON-RPC
                    // reserved ranges. In particular, -32000 requests sign-in.
                    return Err((1001, "Close a session before opening another (limit 32)"));
                }
                self.next_session += 1;
                let session = format!("local-{}", self.next_session);
                self.sessions.insert(session.clone());
                Ok((json!({"sessionId": session}), None))
            }
            "session/close" => {
                let id = params["sessionId"].as_str().ok_or(invalid)?;
                self.sessions.remove(id);
                Ok((json!({}), None))
            }
            "session/prompt" => {
                let session = params["sessionId"].as_str().ok_or(invalid)?;
                if !self.sessions.contains(session) {
                    return Err((-32002, "Session not found"));
                }
                let text = tutorial_response(params)?;
                let update = json!({
                    "sessionId":session,
                    "update":{
                        "sessionUpdate":"agent_message_chunk",
                        "content":{"type":"text","text":text}
                    }
                });
                Ok((json!({"stopReason":"end_turn"}), Some(update)))
            }
            _ => Err((-32601, "Method not supported by the offline tutorial agent")),
        }
    }
}

// ACP reserves _meta for client extensions. It is never read or forwarded.
fn only_fields(value: &Value, allowed: &[&str]) -> bool {
    value.as_object().is_some_and(|o| {
        o.keys()
            .all(|k| k == "_meta" || allowed.contains(&k.as_str()))
    })
}

fn tutorial_response(params: &Value) -> Result<String, RpcError> {
    let invalid = (-32602, TEXT_ONLY);
    if !only_fields(params, &["sessionId", "prompt"]) {
        return Err(invalid);
    }
    let mut text = String::new();
    for block in params["prompt"].as_array().ok_or(invalid)? {
        if block["type"] != "text" || !only_fields(block, &["type", "text", "annotations"]) {
            return Err(invalid);
        }
        let value = block["text"].as_str().ok_or(invalid)?;
        if !text.is_empty() {
            text.push('\n');
        }
        if text.len() + value.len() > MAX_TUTORIAL_BYTES {
            return Err((-32602, "Tutorial exceeds 16 KiB"));
        }
        text.push_str(value);
    }
    let lower = text.to_ascii_lowercase();
    if text.trim().is_empty()
        || text.contains(['/', '\\', '\0'])
        || ["file:", "data:", "www.", "mailto:", "]("]
            .iter()
            .any(|s| lower.contains(s))
    {
        return Err(invalid);
    }

    let zh = text.chars().any(|c| ('\u{3400}'..='\u{9fff}').contains(&c));
    // Only canonical numeric slider operations with catalog-generated reasons
    // cross this boundary. Never forward parser errors or arbitrary input text.
    Ok(match parse_tutorial(&text, InputClassification::Raster, zh) {
        Ok(look) => json!({"operations":look.operations}).to_string(),
        Err(_) if zh => "仅支持 RGB 照片的文字调色教程。请检查参数名称和范围，例如“曝光 +0.3，高光 -20”。".into(),
        Err(_) => "Use RGB photo slider names and values within range, e.g. Exposure +0.3, Highlights -20.".into(),
    })
}
