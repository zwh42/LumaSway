//! Local macOS helper shipped alongside the CLI or inside the direct-download
//! application. Stream extended-linear Rec.2020 RGBAf, keeping only RGB in Rust.
use super::{DecodedImage, ImagingError, InputClassification};
use std::{
    io::{self, Read},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

fn helper() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?.canonicalize().ok()?;
    let dir = exe.parent()?;
    let path = if dir.ends_with("Contents/MacOS") {
        dir.parent()?.join("Helpers/lumasway-decode")
    } else {
        dir.join("lumasway-decode")
    };
    path.symlink_metadata()
        .is_ok_and(|m| m.is_file())
        .then_some(path)
}

fn read_frame(mut input: impl Read) -> io::Result<DecodedImage> {
    let mut header = [0u32; 4];
    input.read_exact(bytemuck::cast_slice_mut(&mut header))?;
    let [magic, width, height, kind] = header;
    if magic != 0x3141534c || width == 0 || height == 0 || width > 150_000_000 / height {
        return Err(io::Error::other("invalid native image dimensions"));
    }
    let (classification, decoder) = match kind {
        0 => (InputClassification::Raster, "apple-imageio"),
        1 => (InputClassification::LinearRaw, "apple-raw"),
        2 => (
            InputClassification::EmbeddedPreview,
            "apple-embedded-preview",
        ),
        _ => return Err(io::Error::other("invalid native source")),
    };
    let count = (width * height) as usize;
    let mut pixels = Vec::new();
    pixels.try_reserve_exact(count).map_err(io::Error::other)?;
    let mut chunk = vec![[0f32; 4]; count.min(16384)];
    while pixels.len() < count {
        let len = chunk.len().min(count - pixels.len());
        input.read_exact(bytemuck::cast_slice_mut(&mut chunk[..len]))?;
        pixels.extend(
            chunk[..len]
                .iter()
                .map(|&[r, g, b, _]| [r, g, b].map(|v| if v.is_finite() { v } else { 0. })),
        );
    }
    Ok(DecodedImage {
        width,
        height,
        pixels,
        classification,
        decoder: decoder.into(),
        scene_referred: kind == 1,
        source_icc_bytes: None,
    })
}

pub(super) fn decode(path: &Path, mode: &str, edge: u32) -> Result<DecodedImage, ImagingError> {
    let tool = helper().ok_or_else(|| {
        ImagingError::Decode("install the Mac package with lumasway-decode".into())
    })?;
    let mut child = Command::new(tool)
        .env_clear()
        .arg(path)
        .arg(mode)
        .arg(edge.to_string())
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| ImagingError::Decode(e.to_string()))?;
    let frame = read_frame(child.stdout.take().expect("piped output"));
    let result = child
        .wait()
        .map_err(|e| ImagingError::Decode(e.to_string()))?;
    if !result.success() {
        return Err(ImagingError::Decode(format!(
            "native {mode} decoding failed"
        )));
    }
    frame.map_err(|e| ImagingError::Decode(e.to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn rejects_short_and_oversize_frames_and_keeps_headroom() {
        let mut data = bytemuck::cast_slice(&[0x3141534cu32, 1, 1, 1]).to_vec();
        assert!(read_frame(&data[..]).is_err());
        data.extend_from_slice(bytemuck::cast_slice(&[2f32, -0.1, f32::NAN, 1.]));
        let frame = read_frame(&data[..]).unwrap();
        assert_eq!(frame.pixels, vec![[2., -0.1, 0.]]);
        assert!(frame.scene_referred);
        assert!(read_frame(bytemuck::cast_slice(&[0x3141534cu32, u32::MAX, 100, 2])).is_err());
    }
}
