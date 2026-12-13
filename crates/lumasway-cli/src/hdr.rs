//! Apple encodes only the gain map. Both renditions share one immutable Rust recipe.
use lumasway_imaging::{
    ExportFormat, ExportOptions, RenderOptions, decode_file, render_and_export,
};
use lumasway_store::ProjectStore;
use serde_json::{Value, json};
use std::{env, fs, io, path::Path, process::Command};

pub fn helper() -> io::Result<std::path::PathBuf> {
    let path = env::current_exe()?
        .canonicalize()?
        .with_file_name("lumasway-hdr");
    if !cfg!(target_os = "macos") || !path.symlink_metadata().is_ok_and(|m| m.is_file()) {
        return Err(io::Error::other(
            "Gain maps require macOS 15+ and the bundled lumasway-hdr helper beside lumasway. Install the complete Mac CLI package or use --format tiff32.",
        ));
    }
    Ok(path)
}

pub fn export(
    store: &ProjectStore,
    out: &Path,
    format: &str,
    render: RenderOptions,
    quality: u8,
    overwrite: bool,
) -> Result<Value, Box<dyn std::error::Error>> {
    let encoder = helper()?;
    if !(1..=100).contains(&quality) || render.max_edge.is_some_and(|edge| edge < 16) {
        return Err("HDR quality must be 1–100 and maxEdge at least 16".into());
    }
    let parent = out
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."))
        .canonicalize()?;
    let original = store.resolve_original_path()?.canonicalize()?;
    let dest = parent.join(out.file_name().ok_or("Missing output name")?);
    let exists = dest.try_exists()?;
    if parent.starts_with(store.root().canonicalize()?)
        || (exists && dest.canonicalize()? == original)
        || dest == original
        || dest.is_symlink()
        || (!overwrite && exists)
    {
        return Err("Choose a fresh output path outside the project and original".into());
    }
    let temp = tempfile::tempdir()?;
    let sdr = temp.path().join("base.tif");
    let hdr = temp.path().join("master.tif");
    let encoded = temp.path().join("result");
    let snapshot = store.inspect()?;
    let recipe = snapshot.recipe;
    let source = decode_file(&original, None)?;
    if source.classification != snapshot.classification {
        return Err("This project requires the original platform decoder".into());
    }
    let assets = store.render_assets(&recipe)?;
    let write = |out: &Path, format| {
        render_and_export(
            &source,
            &recipe,
            Some(&assets),
            render,
            out,
            ExportOptions {
                format,
                jpeg_quality: quality,
            },
            &|| false,
        )
    };
    let report = write(&sdr, ExportFormat::Tiff16)?;
    write(&hdr, ExportFormat::Tiff32)?;
    let space = serde_json::to_value(render.target_color_space)?;
    let result = Command::new(encoder)
        .env_clear()
        .arg(sdr)
        .arg(hdr)
        .arg(&encoded)
        .arg(format)
        .arg(space.as_str().ok_or("Unknown output color space")?)
        .arg(quality.to_string())
        .output()?;
    if !result.status.success() {
        return Err(format!(
            "HDR encoder failed. Check for highlights above diffuse white. {}",
            String::from_utf8_lossy(&result.stderr).trim()
        )
        .into());
    }
    let mut staged = tempfile::NamedTempFile::new_in(parent)?;
    let size = io::copy(&mut fs::File::open(encoded)?, &mut staged)?;
    if size == 0 {
        return Err("Empty gain map output".into());
    }
    staged.as_file().sync_all()?;
    if overwrite {
        staged.persist(dest)?;
    } else {
        staged.persist_noclobber(dest)?;
    }
    Ok(
        json!({"format":format, "classification":source.classification, "outPath":out, "colorSpace":space, "width":report.width,
              "height":report.height, "bytesWritten":size,"gainMapVerified":true}),
    )
}
