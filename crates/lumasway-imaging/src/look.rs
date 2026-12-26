//! Display-referred point transforms shared by ordinary render and LUT baking.
use super::*;
use lumasway_color::{Lut3d, ciede2000_srgb};
use std::fmt::Write as _;

pub(super) fn compile<'a>(
    recipe: &'a EditRecipe,
    assets: Option<&'a RenderAssets>,
    target: TargetColorSpace,
) -> Result<impl Fn([f32; 3]) -> [f32; 3] + Sync + 'a, ImagingError> {
    // Prepare display-domain stages.
    let point_colors = point_color::compile(&recipe.point_colors);
    let hsl_active = !recipe.hsl.is_neutral();
    let hsl_bands: [[f32; 3]; 8] = if hsl_active {
        let arr = recipe.hsl.bands_array();
        let mut out = [[0.0f32; 3]; 8];
        for i in 0..8 {
            out[i] = [
                (arr[i].hue as f32) / 100.0,
                (arr[i].sat as f32) / 100.0,
                (arr[i].lum as f32) / 100.0,
            ];
        }
        out
    } else {
        [[0.0; 3]; 8]
    };

    let grading_active = !recipe.grading.is_neutral();
    let gr_sh = [
        recipe.grading.shadows.hue as f32,
        (recipe.grading.shadows.sat as f32) / 100.0,
    ];
    let gr_mid = [
        recipe.grading.midtones.hue as f32,
        (recipe.grading.midtones.sat as f32) / 100.0,
    ];
    let gr_hi = [
        recipe.grading.highlights.hue as f32,
        (recipe.grading.highlights.sat as f32) / 100.0,
    ];
    let gr_bal = (recipe.grading.balance as f32) / 100.0;

    let curve_master = compile_curve(&recipe.curve_master);
    let curve_r = compile_curve(&recipe.curve_red);
    let curve_g = compile_curve(&recipe.curve_green);
    let curve_b = compile_curve(&recipe.curve_blue);

    let lut_active = match (&recipe.look_lut, assets.and_then(|a| a.lut.as_deref())) {
        (Some(r), None) if r.strength > 0.0 => {
            return Err(ImagingError::MissingRenderAsset("look.lut"));
        }
        (Some(lut_ref), Some(table)) if lut_ref.strength > 0.0 => {
            Some((table, lut_ref.strength as f32))
        }
        _ => None,
    };

    let fade = recipe.effects_fade as f32 / 100.;
    Ok(move |mut c: [f32; 3]| {
        if hsl_active {
            c = apply_hsl_mixer(c, &hsl_bands);
        }
        if !point_colors.is_empty() {
            c = point_color::apply(c, target, &point_colors);
        }
        if grading_active {
            c = apply_color_grading(c, gr_sh, gr_mid, gr_hi, gr_bal);
        }
        if let Some(ref cm) = curve_master {
            c = [cm.eval(c[0]), cm.eval(c[1]), cm.eval(c[2])];
        }
        if let Some(ref cr) = curve_r {
            c[0] = cr.eval(c[0]);
        }
        if let Some(ref cg) = curve_g {
            c[1] = cg.eval(c[1]);
        }
        if let Some(ref cb) = curve_b {
            c[2] = cb.eval(c[2]);
        }
        if let Some((table, strength)) = lut_active {
            c = table.apply_with_strength(c, strength);
        }
        c = film::monochrome(c, &recipe.film);

        if fade > 1e-5 {
            let lift = fade * 0.14;
            let compress = 1.0 - lift;
            c = [
                c[0] * compress + lift,
                c[1] * compress + lift,
                c[2] * compress + lift,
            ];
        }
        c
    })
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CubeReport {
    pub size: usize,
    pub strength: f32,
    pub color_space: &'static str,
    pub samples: usize,
    pub max_channel_error: f32,
    pub mean_delta_e2000: f64,
    pub max_delta_e2000: f64,
}

pub fn bake(
    recipe: &EditRecipe,
    assets: &RenderAssets,
    size: usize,
    strength: f32,
) -> Result<(String, CubeReport), ImagingError> {
    if !matches!(size, 17 | 33 | 65) || !(0.0..=1.0).contains(&strength) {
        return Err(ImagingError::Encode(
            "Expected grid 17, 33 or 65 and strength 0..1".into(),
        ));
    }
    let look = compile(recipe, Some(assets), TargetColorSpace::Srgb)?;
    let transform = |rgb: [f32; 3]| -> [f32; 3] {
        let c = look(rgb);
        std::array::from_fn(|i| (rgb[i] + strength * (c[i] - rgb[i])).clamp(0., 1.))
    };
    let mut text = format!(
        "# LumaSway nonlinear sRGB D65 to sRGB D65. Strength {strength} included.\nLUT_3D_SIZE {size}\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
    );
    for b in 0..size {
        for g in 0..size {
            for r in 0..size {
                let [x, y, z] = transform([r, g, b].map(|n| n as f32 / (size - 1) as f32));
                writeln!(text, "{x} {y} {z}").unwrap();
            }
        }
    }
    let loaded = Lut3d::parse_cube_checked(&text).map_err(ImagingError::Encode)?;
    // Off-grid probes measure interpolation as well as file round-trip error.
    let mut report = CubeReport {
        size,
        strength,
        color_space: "srgb",
        samples: 0,
        max_channel_error: 0.,
        mean_delta_e2000: 0.,
        max_delta_e2000: 0.,
    };
    for b in 0..14 {
        for g in 0..14 {
            for r in 0..14 {
                let rgb = [r, g, b].map(|n| n as f32 / 13.);
                let reference = transform(rgb);
                let got = loaded.apply(rgb);
                let de = ciede2000_srgb(reference, got);
                report.samples += 1;
                report.mean_delta_e2000 += de;
                report.max_delta_e2000 = report.max_delta_e2000.max(de);
                for i in 0..3 {
                    report.max_channel_error =
                        report.max_channel_error.max((got[i] - reference[i]).abs());
                }
            }
        }
    }
    report.mean_delta_e2000 /= report.samples as f64;
    Ok((text, report))
}

#[test]
fn round_trip_ignores_spatial_and_preserves_baked_strength() {
    let mut recipe = EditRecipe {
        effects_fade: 100.,
        effects_grain: 70.,
        effects_vignette: 40.,
        ..Default::default()
    };
    for n in [17, 33, 65] {
        let (cube, report) = bake(&recipe, &RenderAssets::default(), n, 0.5).unwrap();
        assert!(report.max_channel_error < 0.00001);
        let lut = Lut3d::parse_cube_checked(&cube).unwrap();
        assert!((lut.apply([0.; 3])[0] - 0.07).abs() < 1e-6);
    }
    recipe.effects_fade = 0.;
    assert!(bake(&recipe, &RenderAssets::default(), 16, 1.).is_err());
}
