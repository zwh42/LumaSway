//! LumaSway color science crate (L0).
//!
//! Combines LightCraft's monotonic cubic Hermite spline (`MonotoneCurve`), craft-libs' 3D `.cube`
//! LUT parser and trilinear reference sampler (`Lut3d`), Linear Rec.2020 color space transforms,
//! Bradford-inspired white balance, RAW/raster display transforms, and CIEDE2000/PSNR/SSIM metrics.

pub mod lut;
pub mod lut1;
pub mod metrics;
pub mod spaces;
pub mod spline;

pub use lut::{Lut3d, MAX_LUT_3D_SIZE, MAX_LUT_BYTES};
pub use lut1::{Lut1, MAX_LUT};
pub use metrics::{ImageQualityReport, ciede2000_lab, ciede2000_srgb, compare_srgb_buffers};
pub use spaces::{
    TargetColorSpace, display_srgb_to_linear_rec2020, kelvin_wb_gains, linear_p3_to_rec2020,
    linear_rec2020_to_display, linear_srgb_to_rec2020, linear_to_srgb, rec2020_luma,
    rec2020_to_linear_p3, rec2020_to_linear_srgb, relative_wb_gains, srgb_to_lab_d65,
    srgb_to_linear,
};
pub use spline::MonotoneCurve;
