//! A raster mask is a map of coverage values in the oriented source frame.
//! Color profiles and display transfer functions do not apply to coverage.

use image::codecs::png::{PngDecoder, PngEncoder};
use image::codecs::tiff::TiffDecoder;
use image::{
    DynamicImage, ExtendedColorType, ImageBuffer, ImageDecoder, ImageFormat, Limits, Luma,
};
use std::io::Cursor;

pub const MAX_MASK_BYTES: u64 = 128 * 1024 * 1024;
const MAX_EDGE: u32 = 32768;
const MAX_PIXELS: u64 = 64_000_000;
const MAX_DECODED_BYTES: u64 = 256 * 1024 * 1024;

#[derive(Debug)]
pub struct Mask {
    pixels: ImageBuffer<Luma<u16>, Vec<u16>>,
}

impl Mask {
    /// Preserve coverage values without applying a display transfer function.
    pub fn from_coverage(frame: &crate::RenderedImage) -> Result<Self, String> {
        let count = u64::from(frame.width) * u64::from(frame.height);
        if count == 0 || count > MAX_PIXELS || count != frame.pixels.len() as u64
            || frame.width.max(frame.height) > MAX_EDGE
        {
            return Err("Invalid coverage dimensions".into());
        }
        let mut samples = Vec::with_capacity(frame.pixels.len());
        for &[r, g, b] in &frame.pixels {
            if r != g || g != b || !(0.0..=1.0).contains(&r) {
                return Err("Expected grayscale coverage in [0,1]".into());
            }
            samples.push((r * 65535.0).round() as u16);
        }
        let pixels = ImageBuffer::from_raw(frame.width, frame.height, samples)
            .ok_or_else(|| "Invalid coverage dimensions".to_string())?;
        Ok(Self { pixels })
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() as u64 > MAX_MASK_BYTES {
            return Err("Mask exceeds 128 MiB".into());
        }
        let mut limits = Limits::default();
        limits.max_image_width = Some(MAX_EDGE);
        limits.max_image_height = Some(MAX_EDGE);
        limits.max_alloc = Some(MAX_DECODED_BYTES);
        let input = Cursor::new(bytes);
        match image::guess_format(bytes) {
            Ok(ImageFormat::Png) => {
                let decoder = PngDecoder::with_limits(input, limits).map_err(|e| e.to_string())?;
                if decoder.is_apng().map_err(|e| e.to_string())? {
                    return Err("An animated PNG cannot be used as a mask".into());
                }
                Self::decode_pixels(decoder)
            }
            Ok(ImageFormat::Tiff) => {
                let mut decoder = TiffDecoder::new(input).map_err(|e| e.to_string())?;
                decoder.set_limits(limits).map_err(|e| e.to_string())?;
                Self::decode_pixels(decoder)
            }
            _ => Err("Select a grayscale PNG or TIFF mask".into()),
        }
    }

    fn decode_pixels(mut decoder: impl ImageDecoder) -> Result<Self, String> {
        let (width, height) = decoder.dimensions();
        if width == 0
            || height == 0
            || u64::from(width) * u64::from(height) > MAX_PIXELS
            || decoder.total_bytes() > MAX_DECODED_BYTES
        {
            return Err("Mask must fit within 64 megapixels and 256 MiB decoded".into());
        }
        if matches!(
            decoder.original_color_type(),
            ExtendedColorType::Cmyk8
                | ExtendedColorType::Cmyk16
                | ExtendedColorType::Rgb32F
                | ExtendedColorType::Rgba32F
        ) {
            return Err("Use an 8-bit or 16-bit grayscale mask".into());
        }
        let orientation = decoder.orientation().map_err(|e| e.to_string())?;
        let mut image = DynamicImage::from_decoder(decoder).map_err(|e| e.to_string())?;
        let grayscale = match &image {
            DynamicImage::ImageLuma8(_) | DynamicImage::ImageLuma16(_) => true,
            DynamicImage::ImageLumaA8(p) => p.pixels().all(|v| v[1] == u8::MAX),
            DynamicImage::ImageLumaA16(p) => p.pixels().all(|v| v[1] == u16::MAX),
            DynamicImage::ImageRgb8(p) => p.pixels().all(|v| v[0] == v[1] && v[1] == v[2]),
            DynamicImage::ImageRgb16(p) => p.pixels().all(|v| v[0] == v[1] && v[1] == v[2]),
            DynamicImage::ImageRgba8(p) => p
                .pixels()
                .all(|v| v[0] == v[1] && v[1] == v[2] && v[3] == u8::MAX),
            DynamicImage::ImageRgba16(p) => p
                .pixels()
                .all(|v| v[0] == v[1] && v[1] == v[2] && v[3] == u16::MAX),
            _ => false,
        };
        if !grayscale {
            return Err("Mask must be opaque grayscale with equal RGB channels".into());
        }
        image.apply_orientation(orientation);
        Ok(Self {
            pixels: image.into_luma16(),
        })
    }

    pub fn dimensions(&self) -> (u32, u32) {
        self.pixels.dimensions()
    }

    /// Writes only the coverage samples, dropping source metadata and redundant channels.
    pub fn png_bytes(&self) -> Result<Vec<u8>, String> {
        let mut bytes = Vec::new();
        self.pixels
            .write_with_encoder(PngEncoder::new(&mut bytes))
            .map_err(|e| e.to_string())?;
        if bytes.len() as u64 > MAX_MASK_BYTES {
            return Err("Normalized mask exceeds 128 MiB".into());
        }
        Ok(bytes)
    }

    /// The full-size render can use the exact coverage, avoiding a floating-point
    /// round trip through normalized coordinates at hard black/white edges.
    #[inline]
    pub fn sample_pixel(&self, index: usize, width: u32, height: u32) -> f32 {
        let (w, h) = (width as usize, height as usize);
        if index >= w.saturating_mul(h) {
            return 0.0;
        }
        if self.dimensions() == (width, height) {
            return f32::from(self.pixels.as_raw()[index]) / f32::from(u16::MAX);
        }
        self.sample(
            ((index % w) as f32 + 0.5) / width as f32,
            ((index / w) as f32 + 0.5) / height as f32,
        )
    }

    /// Bilinear sampling at normalized pixel centers, with edge replication.
    #[inline]
    pub fn sample(&self, x: f32, y: f32) -> f32 {
        let (w, h) = self.dimensions();
        let u = (x * w as f32 - 0.5).clamp(0.0, (w - 1) as f32);
        let v = (y * h as f32 - 0.5).clamp(0.0, (h - 1) as f32);
        let (x0, y0) = (u as u32, v as u32);
        let x1 = (x0 + 1).min(w - 1);
        let dx = u - x0 as f32;
        let row = |y| {
            let a = f32::from(self.pixels[(x0, y)][0]);
            let b = f32::from(self.pixels[(x1, y)][0]);
            a + (b - a) * dx
        };
        let a = row(y0);
        let b = row((y0 + 1).min(h - 1));
        (a + (b - a) * (v - y0 as f32)) / f32::from(u16::MAX)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{GrayImage, Rgb, RgbImage, Rgba, RgbaImage};

    fn encode_png(image: DynamicImage) -> Vec<u8> {
        let mut buf = Vec::new();
        image.write_with_encoder(PngEncoder::new(&mut buf)).unwrap();
        buf
    }

    #[test]
    fn mask_sampling_uses_pixel_centers_and_clamps_edges() {
        let pixels = GrayImage::from_raw(2, 2, vec![0, 255, 255, 0]).unwrap();
        let mask = Mask::decode(&encode_png(pixels.into())).unwrap();
        assert_eq!(mask.sample(0.25, 0.25), 0.);
        assert_eq!(mask.sample(0.75, 0.25), 1.);
        assert_eq!(mask.sample(0.5, 0.5), 0.5);
        assert_eq!(mask.sample(-0.5, 1.5), 1.);
        assert_eq!(mask.sample_pixel(3, 2, 2), 0.);
        assert_eq!(mask.sample_pixel(0, 1, 1), 0.5);
        assert_eq!(mask.sample_pixel(1, 4, 4), 0.25);
        assert_eq!(mask.sample_pixel(3, 4, 4), 1.);
    }

    #[test]
    fn rotated_tiff_mask_roundtrips_exact_16_bit_coverage_without_metadata() {
        use tiff::encoder::{TiffEncoder, colortype::Gray16};
        use tiff::tags::Tag;
        let mut buf = Cursor::new(Vec::new());
        {
            let mut encoder = TiffEncoder::new(&mut buf).unwrap();
            let mut image = encoder.new_image::<Gray16>(2, 1).unwrap();
            image.encoder().write_tag(Tag::Orientation, 6_u16).unwrap();
            image
                .encoder()
                .write_tag(Tag::Artist, "private-author")
                .unwrap();
            image.write_data(&[12345, 12346]).unwrap();
        }
        let mask = Mask::decode(&buf.into_inner()).unwrap();
        assert_eq!(mask.dimensions(), (1, 2));
        let png = mask.png_bytes().unwrap();
        assert!(!png.windows(14).any(|w| w == b"private-author"));
        let restored = Mask::decode(&png).unwrap();
        assert_eq!(restored.dimensions(), (1, 2));
        assert_eq!(restored.sample_pixel(0, 1, 2), 12345. / 65535.);
        assert_eq!(restored.sample_pixel(1, 1, 2), 12346. / 65535.);
    }

    #[test]
    fn mask_rejects_color_alpha_oversized_or_unreadable_images() {
        let rgb = |rgb| encode_png(RgbImage::from_pixel(1, 1, Rgb(rgb)).into());
        let rgba = |rgba| encode_png(RgbaImage::from_pixel(1, 1, Rgba(rgba)).into());
        let gray = Mask::decode(&rgb([30, 30, 30])).unwrap();
        assert_eq!(gray.sample(0.5, 0.5), 30. / 255.);
        assert_eq!(
            gray.png_bytes().unwrap(),
            Mask::decode(&rgba([30, 30, 30, 255]))
                .unwrap()
                .png_bytes()
                .unwrap()
        );
        assert!(Mask::decode(&rgb([30, 31, 30])).is_err());
        assert!(Mask::decode(&rgba([30, 30, 30, 254])).is_err());
        assert!(Mask::decode(&encode_png(GrayImage::new(MAX_EDGE + 1, 1).into())).is_err());
        assert!(Mask::decode(b"not a PNG or TIFF").is_err());
    }
}
