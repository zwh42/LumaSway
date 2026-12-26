//! Borrowed frame validation and synchronous rendering into Rust-owned buffers.
use lumasway_imaging::{DecodedImage, PlatformFrameSource};
use std::ffi::c_void;

#[repr(C)]
pub struct LumaSwayLinearFrame {
    pub width: u32,
    pub height: u32,
    pub rgba: *const f32,
    pub len: usize,
    pub source_kind: u32,
}

pub type LumaSwayRenderLinearFrame =
    unsafe extern "C" fn(context: *mut c_void, rgba: *mut f32, len: usize) -> bool;

pub(super) unsafe fn read_platform_frame(
    frame: *const LumaSwayLinearFrame,
) -> Result<DecodedImage, String> {
    let frame = unsafe { frame.as_ref().ok_or("null platform frame")? };
    let expected = (frame.width as usize)
        .checked_mul(frame.height as usize)
        .and_then(|n| n.checked_mul(4));
    if frame.rgba.is_null() || frame.len == 0 || expected != Some(frame.len) {
        return Err("invalid platform frame dimensions".into());
    }
    let source = PlatformFrameSource::from_kind(frame.source_kind)?;
    // The platform owns this tightly packed frame for the duration of the call.
    let rgba = unsafe { std::slice::from_raw_parts(frame.rgba, frame.len) };
    let pixels = rgba
        .as_chunks::<4>()
        .0
        .iter()
        .map(|px| [px[0], px[1], px[2]].map(|value| if value.is_finite() { value } else { 0.0 }))
        .collect();
    Ok(source.into_image(frame.width, frame.height, pixels))
}

pub(super) fn render_platform_frame(
    width: u32,
    height: u32,
    source_kind: u32,
    context: *mut c_void,
    render: LumaSwayRenderLinearFrame,
) -> Result<DecodedImage, String> {
    let source = PlatformFrameSource::from_kind(source_kind)?;
    let pixel_count = (width as usize)
        .checked_mul(height as usize)
        .filter(|count| *count != 0)
        .ok_or("invalid platform frame dimensions")?;
    let rgba_len = pixel_count
        .checked_mul(4)
        .ok_or("invalid platform frame dimensions")?;
    let storage_len = rgba_len.div_ceil(3);
    let layout = std::alloc::Layout::array::<[f32; 3]>(storage_len)
        .map_err(|_| "invalid platform frame dimensions")?;
    // The allocator can supply zeroed pages without a Rust pass over the full bitmap.
    let buffer = unsafe { std::alloc::alloc_zeroed(layout) }.cast::<[f32; 3]>();
    if buffer.is_null() {
        return Err("could not allocate platform frame".into());
    }
    // Zero is a valid f32 representation. The Vec owns the matching global allocation.
    let mut pixels = unsafe { Vec::from_raw_parts(buffer, storage_len, storage_len) };
    let storage = pixels.as_mut_ptr().cast::<f32>();
    if !unsafe { render(context, storage, rgba_len) } {
        return Err("platform frame rendering did not complete".into());
    }
    for index in 0..pixel_count {
        // The RGBA and RGB layouts share this allocation and f32 alignment. Read each
        // complete RGB value before writing it toward the front of the buffer.
        let rgb = unsafe { storage.add(index * 4).cast::<[f32; 3]>().read() };
        let rgb = rgb.map(|value| if value.is_finite() { value } else { 0.0 });
        unsafe { storage.add(index * 3).cast::<[f32; 3]>().write(rgb) };
    }
    pixels.truncate(pixel_count);
    pixels.shrink_to_fit();
    Ok(source.into_image(width, height, pixels))
}
