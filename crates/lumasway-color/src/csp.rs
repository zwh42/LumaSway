//! cineSpace LUT v1.0 (Rising Sun Research, cineSpace manual, Appendix E).
//! <https://aswf-openrv.readthedocs.io/en/latest/rv-manuals/rv-user-manual/rv-user-manual-chapter-g.html>
//! The shared sampler can represent a normalized linear preLUT on each axis.

use crate::{Lut3d, MAX_LUT_1D_SIZE, MAX_LUT_3D_SIZE, lut::parse_finite};

fn linear_domain(count: &str, inputs: &str, outputs: &str) -> Result<(f32, f32), String> {
    let count = count
        .parse::<usize>()
        .ok()
        .filter(|n| (2..=MAX_LUT_1D_SIZE).contains(n))
        .ok_or("Invalid CSP preLUT size")?;
    let mut xs = inputs.split_whitespace();
    let mut ys = outputs.split_whitespace();
    let min = xs
        .clone()
        .next()
        .and_then(parse_finite)
        .ok_or("Invalid CSP minimum")?;
    let max = xs
        .clone()
        .next_back()
        .and_then(parse_finite)
        .ok_or("Invalid CSP maximum")?;
    if max - min < 1e-6 {
        return Err("Invalid CSP input range".into());
    }
    let mut previous = f32::NEG_INFINITY;
    for _ in 0..count {
        let x = xs
            .next()
            .and_then(parse_finite)
            .ok_or("Invalid CSP preLUT input")?;
        let y = ys
            .next()
            .and_then(parse_finite)
            .ok_or("Invalid CSP preLUT output")?;
        if x <= previous || !(0.0..=1.0).contains(&y) {
            return Err("Invalid CSP preLUT range".into());
        }
        if (y - (x - min) / (max - min)).abs() > 1e-6 {
            return Err("Only CSP preLUTs mapping linearly to 0..1 are supported".into());
        }
        previous = x;
    }
    if xs.next().is_some() || ys.next().is_some() {
        return Err("Additional CSP preLUT values".into());
    }
    Ok((min, max))
}

pub(crate) fn parse_csp(text: &str) -> Result<Lut3d, String> {
    let mut lines = text
        .trim_start_matches('\u{feff}')
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .peekable();
    if lines.next() != Some("CSPLUTV100") {
        return Err("Expected a CSPLUTV100 header".into());
    }
    let is_cube = match lines.next() {
        Some("3D") => true,
        Some("1D") => false,
        _ => return Err("Expected 1D or 3D in CSP header".into()),
    };
    if lines.next_if_eq(&"BEGIN METADATA").is_some() && !lines.any(|s| s == "END METADATA") {
        return Err("Unclosed CSP metadata block".into());
    }
    let mut next = || lines.next().ok_or("Truncated CSP file");
    let mut domain_min = [0.0; 3];
    let mut domain_max = [0.0; 3];
    for k in 0..3 {
        (domain_min[k], domain_max[k]) = linear_domain(next()?, next()?, next()?)?;
    }

    let max = if is_cube {
        MAX_LUT_3D_SIZE
    } else {
        MAX_LUT_1D_SIZE
    };
    let mut axes = next()?.split_whitespace().map(str::parse::<usize>);
    let size = axes
        .next()
        .and_then(Result::ok)
        .filter(|n| (2..=max).contains(n))
        .ok_or_else(|| format!("CSP size must be in 2..={max}"))?;
    if is_cube && (axes.next() != Some(Ok(size)) || axes.next() != Some(Ok(size))) {
        return Err("Only equal-sided CSP grids are supported".into());
    }
    if axes.next().is_some() {
        return Err("Too many CSP dimensions".into());
    }

    // Both CSP and the sampler index the red channel fastest.
    let rows = if is_cube { size.pow(3) } else { size };
    let mut data = Vec::with_capacity(rows);
    for _ in 0..rows {
        let mut fields = next()?.split_whitespace();
        let mut rgb = [0.0; 3];
        for value in &mut rgb {
            *value = fields
                .next()
                .and_then(parse_finite)
                .ok_or("Invalid CSP RGB sample")?;
        }
        if fields.next().is_some() {
            return Err("Expected three values per CSP sample".into());
        }
        data.push(rgb);
    }
    if lines.next().is_some() {
        return Err("Additional data after CSP table".into());
    }
    Ok(Lut3d {
        input_mesh: None,
        size,
        data,
        domain_min,
        domain_max,
        title: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const LINEAR: &str = "2\n0 1\n0 1\n";

    #[test]
    fn red_fastest_grid_with_metadata_and_per_channel_domains() {
        let text = format!(
            "CSPLUTV100\n3D\nBEGIN METADATA\nignored\nEND METADATA\n\n\
             3\n-1 -0.5 1\n0 0.25 1\n{LINEAR}2\n0 2\n0 1\n2 2 2\n\
             0 0 0\n0 0 1\n0 1 0\n0 1 1\n1 0 0\n1 0 1\n1 1 0\n1 1 1\n"
        );
        let lut = parse_csp(&text).unwrap();
        assert_eq!(lut.apply([0.0, 0.75, 0.5]), [0.25, 0.75, 0.5]);
        assert!(parse_csp(&text.replace("2 2 2", "2 2 3")).is_err());
        assert!(parse_csp(&text.replace("END METADATA", "")).is_err());
        assert!(parse_csp(&text.replace("2 2 2", "66 66 66")).is_err());
    }

    #[test]
    fn rgb_curves_reject_malformed_tables_and_inexact_pretransforms() {
        let input = |red: &str, body: &str| {
            parse_csp(&format!("CSPLUTV100\n1D\n{red}{LINEAR}{LINEAR}{body}"))
        };
        let valid = "2\n1 0 1\n0 1 1";
        assert_eq!(
            input(LINEAR, valid).unwrap().apply([0.25, 0.5, 0.0]),
            [0.75, 0.5, 1.0]
        );
        for body in [
            "65537\n",
            "2\n0 0 0",
            "2\n0 0 0\n1 1 1\n1 0 0",
            "2\n0 0 0\n1 1 1 1",
            "2\n0 nan 0\n1 1 1",
            "2\n0 0 0\ninf 1 1",
        ] {
            assert!(input(LINEAR, body).is_err(), "{body}");
        }
        for red in [
            "2\n1 0\n0 1\n",
            "2\n0 0\n0 1\n",
            "2\n0 1 2\n0 1\n",
            "3\n0 0.5 1\n0 0.2 1\n",
            "3\n0 0 1\n0 0 1\n",
            "2\n0 1\n0 inf\n",
        ] {
            assert!(input(red, valid).is_err(), "{red}");
        }
    }
}
