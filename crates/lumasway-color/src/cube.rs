//! Adobe Cube and single-table Resolve Cube. Each table has one input domain.
//! Reject compound shaper files rather than silently dropping a transform.

use crate::{Lut3d, MAX_LUT_1D_SIZE, lut::parse_finite};

fn values<const N: usize>(s: &str) -> Option<[f32; N]> {
    let mut words = s.split_whitespace();
    let mut result = [0.0; N];
    for v in &mut result {
        *v = parse_finite(words.next()?)?;
    }
    words.next().is_none().then_some(result)
}

pub(crate) fn parse_cube(text: &str, max_3d: usize) -> Result<Lut3d, String> {
    let (mut title, mut table, mut range) = (None, None, None);
    let (mut min, mut max) = (None, None);
    let mut data = Vec::new();

    for (index, raw) in text
        .trim_start_matches('\u{feff}')
        .lines()
        .flat_map(|line| line.split('\r'))
        .enumerate()
    {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let key = line.split_whitespace().next().unwrap();
        let args = line[key.len()..].trim();
        let line = line.split('#').next().unwrap().trim_end();
        let bad = || format!("bad line {} in Cube LUT", index + 1);
        if key.eq_ignore_ascii_case("TITLE") {
            if title.is_some() || !data.is_empty() || args.len() > 4096 {
                return Err(bad());
            }
            let name = if let Some(quoted) = args.strip_prefix('"') {
                let (name, rest) = quoted.split_once('"').ok_or_else(bad)?;
                if !rest.trim().is_empty() && !rest.trim_start().starts_with('#') {
                    return Err(bad());
                }
                name
            } else {
                args.split('#').next().unwrap().trim()
            };
            title = Some(name.to_string());
            continue;
        }
        // A number that cannot be represented (or a malformed keyword) is
        // never ignored, even when it starts with a letter, e.g. inf or NaN.
        if !key.starts_with(|c: char| c.is_ascii_alphabetic()) {
            let Some((_, _, expected)) = table else {
                return Err("Cube LUT size must precede data".into());
            };
            if data.len() >= expected {
                return Err(format!("expected {expected} entries, found extra data"));
            }
            data.push(values::<3>(line).ok_or_else(bad)?);
            continue;
        }
        if !data.is_empty() || key.len() > 32 {
            return Err(bad());
        }
        let args = args.split('#').next().unwrap().trim();
        let key = key.to_ascii_uppercase();
        match key.as_str() {
            "LUT_1D_SIZE" | "LUT_3D_SIZE" => {
                if table.is_some() {
                    return Err("duplicate or compound Cube tables are unsupported".into());
                }
                let one_d = key == "LUT_1D_SIZE";
                let limit = if one_d { MAX_LUT_1D_SIZE } else { max_3d };
                let size: usize = args.parse().map_err(|_| bad())?;
                if !(2..=limit).contains(&size) {
                    return Err(format!("{key} {size} out of range (2..={limit})"));
                }
                table = Some((one_d, size, if one_d { size } else { size.pow(3) }));
            }
            "DOMAIN_MIN" if min.is_none() => min = Some(values::<3>(args).ok_or_else(bad)?),
            "DOMAIN_MAX" if max.is_none() => max = Some(values::<3>(args).ok_or_else(bad)?),
            "LUT_1D_INPUT_RANGE" | "LUT_3D_INPUT_RANGE" if range.is_none() => {
                let [lo, hi] = values::<2>(args).ok_or_else(bad)?;
                range = Some((key == "LUT_1D_INPUT_RANGE", [lo; 3], [hi; 3]));
            }
            "LUT_IN_VIDEO_RANGE" | "LUT_OUT_VIDEO_RANGE" => {
                return Err("video-range Cube LUTs are unsupported".into());
            }
            _ => return Err(bad()),
        }
    }

    let (one_d, size, expected) = table.ok_or("missing LUT_1D_SIZE or LUT_3D_SIZE")?;
    if data.len() != expected {
        return Err(format!("expected {expected} entries, found {}", data.len()));
    }
    if let Some((range_1d, lo, hi)) = range {
        if one_d != range_1d || min.is_some_and(|v| v != lo) || max.is_some_and(|v| v != hi) {
            return Err("conflicting Cube input range and domain or dimensionality".into());
        }
        (min, max) = (Some(lo), Some(hi));
    }
    let domain_min = min.unwrap_or([0.0; 3]);
    let domain_max = max.unwrap_or([1.0; 3]);
    if (0..3).any(|k| domain_min[k] >= domain_max[k]) {
        return Err("Cube input domain must increase for every channel".into());
    }
    Ok(Lut3d {
        input_mesh: None,
        size,
        data,
        domain_min,
        domain_max,
        title,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn per_channel_linear_interpolation_respects_domain_strength_and_endpoints() {
        let lut = Lut3d::parse_cube_checked(
            "\u{feff}TITLE \"Film #1\" # comment\r\nLUT_1D_SIZE 3\nDOMAIN_MIN -1 0 0\nDOMAIN_MAX 1 2 1\n0 1 0\n0.25 0.75 1\n1 0 0 # last",
        ).unwrap();
        assert!(lut.is_1d());
        assert_eq!(lut.title.as_deref(), Some("Film #1"));
        assert_eq!(lut.apply([-2.0, 3.0, 0.5]), [0.0, 0.0, 1.0]);
        let original = [0.5, 0.5, 0.75];
        assert_eq!(lut.apply(original), [0.625, 0.875, 0.5]);
        assert_eq!(lut.apply_with_strength(original, 0.0), original);
        assert_eq!(
            lut.apply_with_strength(original, 0.5),
            [0.5625, 0.6875, 0.625]
        );
    }

    #[test]
    fn input_range_maps_both_formats() {
        let a = Lut3d::parse_cube_checked("LUT_1D_INPUT_RANGE 0 2\nLUT_1D_SIZE 2\n0 0 0\n1 1 1")
            .unwrap();
        assert_eq!(a.apply([0.5, 1.0, 1.5]), [0.25, 0.5, 0.75]);
        let b = Lut3d::parse_cube_checked(
            "LUT_3D_SIZE 2\nLUT_3D_INPUT_RANGE 0.25 0.75\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1"
        ).unwrap();
        assert_eq!(b.apply([0.25, 0.5, 0.75]), [0.0, 0.5, 1.0]);
    }

    #[test]
    fn full_size_tables_preserve_single_sample_detail() {
        let mut curve = String::from("LUT_1D_SIZE 65536\n");
        curve.push_str(&"0 0 0\n".repeat(32_768));
        curve.push_str("1 1 1\n");
        curve.push_str(&"0 0 0\n".repeat(32_767));
        let lut = Lut3d::parse_cube_checked(&curve).unwrap();
        assert_eq!(lut.apply([0.0, 0.5, 32_768.0 / 65_535.0]), [0.0, 0.5, 1.0]);

        let mut grid = String::from("LUT_3D_SIZE 65\n");
        grid.push_str(&"0 0 0\n".repeat(65usize.pow(3) - 1));
        grid.push_str("1 0 0\n");
        let lut = Lut3d::parse_cube_checked(&grid).unwrap();
        assert_eq!(lut.apply([1.0, 1.0, 1.0]), [1.0, 0.0, 0.0]);
        assert_eq!(lut.apply([63.0 / 64.0, 1.0, 1.0]), [0.0; 3]);
    }

    #[test]
    fn reject_ambiguous_domains_unsupported_stages_and_bad_data() {
        for bad in [
            "LUT_1D_SIZE 3",
            "LUT_3D_SIZE 2",
            "LUT_1D_INPUT_RANGE 1 1",
            "LUT_3D_INPUT_RANGE 0 1",
            "DOMAIN_MIN 0 0 1",
            "DOMAIN_MAX 0 1 1",
            "DOMAIN_MAX NaN 1 1",
            "DOMAIN_MIN 0 0 0\nLUT_1D_INPUT_RANGE -1 1",
            "DOMAIN_MIN 0 0 0\nDOMAIN_MIN 0 0 0",
            "LUT_IN_VIDEO_RANGE 1",
            "LUT_1D_INPUT_RANGE 0 1 2",
            "LUT_1D_INPUT_RANGE -inf 1",
        ] {
            assert!(
                Lut3d::parse_cube_checked(&format!("{bad}\nLUT_1D_SIZE 2\n0 0 0\n1 1 1")).is_err(),
                "{bad}"
            );
        }
        for bad in ["1 x 1 1", "1 1 1 2", "1 1", "nan 0 0", "1 1 1\n0 0 0"] {
            assert!(Lut3d::parse_cube_checked(&format!("LUT_1D_SIZE 2\n0 0 0\n{bad}")).is_err());
        }
        for bad in [
            "LUT_1D_SIZE 65537",
            "LUT_3D_SIZE 66",
            "LUT_3D_SIZE 999999999",
        ] {
            assert!(
                Lut3d::parse_cube_checked(bad)
                    .unwrap_err()
                    .contains("out of range")
            );
        }
    }
}
