//! Integer Autodesk Flame and Lustre 3DL. Input mesh codes are rounded
//! integers, while the output codes may use a different bit depth.

use crate::{Lut3d, MAX_LUT_3D_SIZE};

fn read_mesh(line: &str) -> Result<(usize, u16), String> {
    let mut fields = line.split_whitespace().skip(1);
    let input = fields.next().and_then(|v| v.parse::<u32>().ok());
    let output = fields.next().and_then(|v| v.parse::<u32>().ok());
    match (input, output, fields.next()) {
        (Some(bits @ 1..=6), Some(depth @ 8..=16), None) => {
            Ok(((1 << bits) + 1, ((1u32 << depth) - 1) as u16))
        }
        _ => Err("unsupported 3DL Mesh bit depths".into()),
    }
}

fn read_grid(line: &str) -> Result<Vec<u16>, String> {
    let grid = line
        .split_whitespace()
        .take(MAX_LUT_3D_SIZE + 1)
        .map(str::parse::<u16>)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| "invalid 3DL input mesh")?;
    let n = grid.len();
    if !(2..=MAX_LUT_3D_SIZE).contains(&n) || grid[0] != 0 || grid.windows(2).any(|v| v[1] <= v[0])
    {
        return Err("expected an increasing 3DL input mesh of 2–65 codes starting at zero".into());
    }
    Ok(grid)
}

// Preserve old projects exactly. The established tolerance treats a one-code
// difference as rounding of a mathematically uniform Flame or Lustre grid.
fn irregular_mesh(grid: &[u16]) -> Option<Box<[f32]>> {
    let n = grid.len();
    let end = f32::from(grid[n - 1]);
    let step = end / (n - 1) as f32;
    if grid
        .iter()
        .enumerate()
        .any(|(i, &v)| (v as f32 - i as f32 * step).abs() > 1.0)
    {
        Some(grid.iter().map(|&v| f32::from(v) / end).collect())
    } else {
        None
    }
}

pub(crate) fn parse_3dl(text: &str) -> Result<Lut3d, String> {
    let mut lines = text
        .split(['\r', '\n'])
        .map(|s| s.split('#').next().unwrap().trim())
        .filter(|s| !s.is_empty())
        .peekable();
    let lustre = lines.next_if_eq(&"3DMESH").is_some();
    let mesh = lines
        .next_if(|s| s.split_whitespace().next() == Some("Mesh"))
        .map(read_mesh)
        .transpose()?;
    if lustre && mesh.is_none() {
        return Err("3DMESH requires a Mesh declaration".into());
    }
    let grid = read_grid(lines.next().ok_or("missing 3DL input mesh")?)?;
    let size = grid.len();
    if mesh.is_some_and(|(expected, _)| expected != size) {
        return Err("3DL grid size does not match Mesh".into());
    }

    // On disk blue varies fastest. Reorder once at import for the red-fast renderer.
    let mut peak = 0;
    let mut data = vec![[0.0; 3]; size.pow(3)];
    for r in 0..size {
        for g in 0..size {
            for b in 0..size {
                let mut channels = lines
                    .next()
                    .ok_or("incomplete 3DL table")?
                    .split_whitespace();
                let rgb = &mut data[r + size * (g + size * b)];
                for value in rgb {
                    let code = channels
                        .next()
                        .and_then(|v| v.parse::<u16>().ok())
                        .ok_or("expected a 3DL row of three unsigned integer codes")?;
                    peak = peak.max(code);
                    *value = f32::from(code);
                }
                if channels.next().is_some() {
                    return Err("extra 3DL channel".into());
                }
            }
        }
    }
    if lines.next_if_eq(&"LUT8").is_some() {
        let mut footer = lines.next().unwrap_or_default().split_whitespace();
        if footer.next() != Some("gamma")
            || footer.next().and_then(|s| s.parse::<f32>().ok()) != Some(1.0)
            || footer.next().is_some()
        {
            return Err("unsupported 3DL gamma footer".into());
        }
    }
    if lines.next().is_some() {
        return Err("trailing 3DL data".into());
    }

    // Flame files lack Mesh. Infer the smallest common encoding that fits
    // all output codes. Very dark grades need an explicit Mesh for certainty.
    let white = mesh.map(|(_, white)| white).unwrap_or(match peak {
        0..=255 => 255,
        256..=1023 => 1023,
        1024..=4095 => 4095,
        _ => 65535,
    });
    if peak > white {
        return Err("3DL value exceeds declared output bit depth".into());
    }
    for rgb in &mut data {
        for code in rgb {
            *code /= f32::from(white);
        }
    }
    Ok(Lut3d {
        input_mesh: irregular_mesh(&grid),
        size,
        data,
        domain_min: [0.0; 3],
        domain_max: [1.0; 3],
        title: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mesh(unit: u16) -> String {
        let mut s = String::from("0 512 1023\n");
        for r in 0..3 {
            for g in 0..3 {
                for b in 0..3 {
                    s.push_str(&format!("{} {} {}\n", b * unit, g * unit, r * unit));
                }
            }
        }
        s
    }

    #[test]
    fn blue_fastest_becomes_red_fastest_and_depth_is_explicit_or_inferred() {
        let data = mesh(511);
        let flame = parse_3dl(&data).unwrap();
        let lustre = parse_3dl(&format!(
            "# Title\n3DMESH\nMesh 1 12\n{data}LUT8\ngamma 1.0"
        ))
        .unwrap();
        for (lut, white) in [(flame, 1023.0), (lustre, 4095.0)] {
            assert_eq!(
                lut.apply([1.0, 0.5, 0.0]),
                [0.0, 511.0 / white, 1022.0 / white]
            );
        }
    }

    #[test]
    fn nonuniform_knots_use_local_intervals_before_strength_blending() {
        let text = mesh(511).replace("0 512 1023", "0 64 1024");
        let mid = 511.0 / 1023.0;
        for body in [text.clone(), format!("3DMESH\nMesh 1 10\n{text}")] {
            let lut = parse_3dl(&body).unwrap();
            let input = [0.03125, 0.0625, 0.53125];
            let expected = [1.5 * mid, mid, 0.5 * mid];
            for strength in [0.0, 0.5, 1.0] {
                let output = lut.apply_with_strength(input, strength);
                for k in 0..3 {
                    let want = input[k] + (expected[k] - input[k]) * strength;
                    assert!((output[k] - want).abs() < 1e-6);
                }
            }
            assert_eq!(lut.apply([-1.0, 0.0625, 2.0]), [2.0 * mid, mid, 0.0]);
        }
        assert!(parse_3dl(&mesh(511)).unwrap().input_mesh.is_none());
    }

    #[test]
    fn rejects_mesh_and_data_errors() {
        let data = mesh(511);
        for wrong in [
            format!("3DMESH\nMesh 2 10\n{data}"),
            format!("3DMESH\nMesh 1 8\n{data}"),
            format!("{data}0 0 0\n"),
            format!("{data}LUT8\ngamma 2.2\n"),
            data.replace("0 512 1023", "0 513 512"),
            data.replace("0 512 1023", "0 512 512"),
            data.replace("0 0 0", "-1 0 0"),
            data.replace("0 0 0", "0.1 0 0"),
            "0 128 255\n".into(),
        ] {
            assert!(parse_3dl(&wrong).is_err());
        }
    }
}
