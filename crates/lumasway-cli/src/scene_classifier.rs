//! Local macOS bridge. Each scan reuses one helper and keeps just one reply in flight.

use lumasway_imaging::IngestPhotoItem;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

pub(super) fn helper_path() -> Result<PathBuf, String> {
    if !cfg!(target_os = "macos") {
        return Err("scene classification requires Apple Vision on macOS".into());
    }
    // Only use the packaged sibling. Never resolve a helper via PATH or the photo directory.
    let path = std::env::current_exe()
        .and_then(|p| p.canonicalize())
        .map_err(|e| e.to_string())?
        .with_file_name("lumasway-scenes");
    if !path.symlink_metadata().is_ok_and(|meta| meta.is_file()) {
        return Err(
            "install the macOS lumasway-scenes helper next to lumasway to classify photos".into(),
        );
    }
    Ok(path)
}

pub(super) fn classify(helper: &Path, items: &mut [IngestPhotoItem]) -> io::Result<()> {
    if items.is_empty() {
        return Ok(());
    }
    let mut child = Command::new(helper)
        .env_clear()
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    let result = (|| -> io::Result<()> {
        let mut input = child.stdin.take().unwrap();
        let mut output = BufReader::new(child.stdout.take().unwrap());
        for item in items {
            let request = serde_json::json!({
                "primary": item.primary_path,
                "companion": item.companion_path
            });
            writeln!(input, "{request}")?;
            let mut line = String::new();
            (&mut output).take(1024).read_line(&mut line)?;
            if !line.ends_with('\n') {
                return Err(io::Error::other("invalid reply from lumasway-scenes"));
            }
            item.scenes = serde_json::from_str(&line)?;
        }
        Ok(())
    })();
    if result.is_err() {
        let _ = child.kill();
    }
    let status = child.wait()?;
    result?;
    if !status.success() {
        return Err(io::Error::other(format!(
            "lumasway-scenes exited with {status}"
        )));
    }
    Ok(())
}
