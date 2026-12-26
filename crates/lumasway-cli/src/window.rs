//! Opt-in, per-window Mac channel. The editor owns the socket and approval UI.
//! No discovery, global hooks, filesystem paths supplied by the client or TCP.
use crate::CliErr;
use lumasway_contract::ErrorCode;
use serde_json::Value;

pub(crate) fn call(request: Value) -> Result<Value, CliErr> {
    let invalid = || {
        CliErr::new(
            ErrorCode::ErrInvalidInput,
            "Expected a Mac window session and action",
        )
    };
    let session = request["session"].as_str().ok_or_else(invalid)?;
    if session.len() != 32
        || !session.bytes().all(|b| b.is_ascii_hexdigit())
        || !request["action"].is_string()
    {
        return Err(invalid());
    }
    #[cfg(not(target_os = "macos"))]
    return Err(CliErr::new(
        ErrorCode::ErrPolicyRefused,
        "Window control requires the Mac app",
    ));
    #[cfg(target_os = "macos")]
    {
        use std::io::{Read, Write};
        use std::os::unix::net::UnixStream;
        use std::time::Duration;
        let bytes = serde_json::to_vec(&request).map_err(|_| invalid())?;
        if bytes.len() > 65536 {
            return Err(invalid());
        }
        let home = std::env::var_os("HOME").ok_or_else(invalid)?;
        let path = std::path::PathBuf::from(home)
            .join(".lumasway/windows")
            .join(&session[..8]);
        let unavailable = |_: std::io::Error| {
            CliErr::new(
                ErrorCode::ErrIoOrRender,
                "Window session unavailable or expired",
            )
        };
        let mut socket = UnixStream::connect(path).map_err(unavailable)?;
        let wait = Some(Duration::from_secs(15));
        socket.set_read_timeout(wait).map_err(unavailable)?;
        socket.set_write_timeout(wait).map_err(unavailable)?;
        socket.write_all(&bytes).map_err(unavailable)?;
        socket
            .shutdown(std::net::Shutdown::Write)
            .map_err(unavailable)?;
        let mut reply = Vec::new();
        socket
            .take(1024 * 1024)
            .read_to_end(&mut reply)
            .map_err(unavailable)?;
        let result: Value = serde_json::from_slice(&reply).map_err(|_| invalid())?;
        if let Some(message) = result["error"].as_str() {
            return Err(CliErr::new(ErrorCode::ErrPolicyRefused, message));
        }
        Ok(result)
    }
}
