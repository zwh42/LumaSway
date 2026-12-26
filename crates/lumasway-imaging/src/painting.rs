//! Coverage on an upright, uncropped sRGB working copy. Coordinates are
//! normalized independently; a circular brush radius is relative to short edge.
use lumasway_color::srgb_to_oklab;
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize, Clone, Copy)]
#[serde(rename_all = "camelCase")]
pub enum Blend {
    Add,
    Subtract,
    Intersect,
    Protect,
}

#[derive(Serialize, Deserialize)]
#[serde(tag = "tool", rename_all = "camelCase", deny_unknown_fields)]
pub enum Mark {
    Brush {
        points: Vec<[f32; 2]>,
        radius: f32,
        feather: f32,
        blend: Blend,
    },
    Sample {
        point: [f32; 2],
        tolerance: f32,
        blend: Blend,
    },
}

pub fn paint(
    w: usize,
    h: usize,
    rgba: &[u8],
    mask: &mut [u8],
    marks: &[Mark],
) -> Result<(), String> {
    if w == 0
        || h == 0
        || w.max(h) > 4096
        || mask.len() != w * h
        || (rgba.len() != 4 * w * h
            && (!rgba.is_empty() || marks.iter().any(|m| matches!(m, Mark::Sample { .. }))))
        || marks.len() > 128
    {
        return Err("Invalid working image or mark count".into());
    }
    let mut budget = 256_000_000usize;
    for mark in marks {
        let mut weight = vec![0u8; w * h];
        let blend = match mark {
            Mark::Brush {
                points,
                radius,
                feather,
                blend,
            } => {
                if points.is_empty()
                    || points.len() > 8192
                    || !(0.0001..=2.).contains(radius)
                    || !(0.0..=1.).contains(feather)
                    || points.iter().flatten().any(|v| !(-16.0..=17.0).contains(v))
                {
                    return Err("Invalid brush path, radius or feather".into());
                }
                let r = radius * w.min(h) as f32;
                let softness = (r * feather).max(0.5);
                let to_px = |[x, y]: [f32; 2]| [x * w as f32, y * h as f32];
                let [mut ax, mut ay] = to_px(points[0]);
                for &p in points {
                    let [bx, by] = to_px(p);
                    let dx = bx - ax;
                    let dy = by - ay;
                    let len2 = (dx * dx + dy * dy).max(1e-12);
                    let x0 = ((ax.min(bx) - r) as usize).min(w);
                    let x1 = ((ax.max(bx) + r).ceil() as usize).min(w);
                    let y0 = ((ay.min(by) - r) as usize).min(h);
                    let y1 = ((ay.max(by) + r).ceil() as usize).min(h);
                    budget = budget
                        .checked_sub((x1 - x0) * (y1 - y0))
                        .ok_or("Brush path too complex")?;
                    for y in y0..y1 {
                        for x in x0..x1 {
                            let u = x as f32 + 0.5 - ax;
                            let v = y as f32 + 0.5 - ay;
                            let t = ((u * dx + v * dy) / len2).clamp(0., 1.);
                            let d = ((u - t * dx).powi(2) + (v - t * dy).powi(2)).sqrt();
                            let a = ((r - d) / softness).clamp(0., 1.);
                            let i = y * w + x;
                            weight[i] = weight[i].max((255. * a * a * (3. - 2. * a)).round() as u8);
                        }
                    }
                    ax = bx;
                    ay = by;
                }
                blend
            }
            Mark::Sample {
                point,
                tolerance,
                blend,
            } => {
                if !point.iter().all(|x| (0.0..=1.).contains(x)) || !(0.0..=1.).contains(tolerance)
                {
                    return Err("Invalid sampling point or tolerance".into());
                }
                budget = budget.checked_sub(8 * w * h).ok_or("Too many samples")?;
                sample(w, h, rgba, &mut weight, *point, *tolerance);
                blend
            }
        };
        for (m, a) in mask.iter_mut().zip(weight) {
            *m = match blend {
                Blend::Add => (*m).max(a),
                Blend::Subtract => ((u16::from(*m) * u16::from(255 - a) + 127) / 255) as u8,
                Blend::Intersect => (*m).min(a),
                Blend::Protect => 255 - a,
            };
        }
    }
    Ok(())
}

// Region growing stops at boundaries, even when a disconnected surface has
// exactly the same color. Anchor the local median to the tapped pixel at edges.
fn sample(w: usize, h: usize, rgba: &[u8], out: &mut [u8], point: [f32; 2], tolerance: f32) {
    let lab = |i: usize| {
        srgb_to_oklab(std::array::from_fn(|k| rgba[4 * i + k] as f32 / 255.)).map(|v| v as f32)
    };
    let distance = |[l, a, b]: [f32; 3], [m, c, d]: [f32; 3]| {
        ((0.48 * (l - m)).powi(2) + (a - c).powi(2) + (b - d).powi(2)).sqrt()
    };
    let x = ((point[0] * w as f32) as usize).min(w - 1);
    let y = ((point[1] * h as f32) as usize).min(h - 1);
    let seed = y * w + x;
    let center = lab(seed);
    let mut neighbors = Vec::new();
    for j in y.saturating_sub(2)..=(y + 2).min(h - 1) {
        for i in x.saturating_sub(2)..=(x + 2).min(w - 1) {
            let p = lab(j * w + i);
            if distance(center, p) < 0.035 {
                neighbors.push(p)
            }
        }
    }
    let middle = neighbors.len() / 2;
    let target = std::array::from_fn(|k| {
        neighbors.sort_unstable_by(|a, b| a[k].total_cmp(&b[k]));
        neighbors[middle][k]
    });
    let mut deviations: Vec<_> = neighbors.iter().map(|&p| distance(target, p)).collect();
    deviations.sort_unstable_by(f32::total_cmp);
    let limit = 0.024 + 0.19 * tolerance.powi(2) + deviations[middle].min(0.018);
    let mut visited = vec![false; w * h];
    let mut stack = vec![seed];
    visited[seed] = true;
    while let Some(i) = stack.pop() {
        let d = distance(target, lab(i));
        let f = if i == seed {
            1.
        } else {
            ((limit - d) / (limit * 0.55)).clamp(0., 1.)
        };
        if f <= 0. {
            continue;
        }
        out[i] = (255. * f * f * (3. - 2. * f)).round() as u8;
        // A feathered fringe may contribute partial coverage but must never
        // form a bridge into a second surface through low-confidence pixels.
        if f < 0.42 {
            continue;
        }
        let mut push = |n: usize| {
            if !visited[n] {
                visited[n] = true;
                stack.push(n)
            }
        };
        if i >= w {
            push(i - w)
        }
        if i + w < w * h {
            push(i + w)
        }
        if i % w > 0 {
            push(i - 1)
        }
        if i % w + 1 < w {
            push(i + 1)
        }
    }
}

#[test]
fn connected_protection_feather_and_erase() {
    let mut data = [220u8; 400];
    for y in 0..10 {
        data[y * 40 + 20..y * 40 + 24].fill(0)
    }
    let mut out = [0; 100];
    paint(
        10,
        10,
        &data,
        &mut out,
        &[Mark::Sample {
            point: [0.3, 0.3],
            tolerance: 0.3,
            blend: Blend::Protect,
        }],
    )
    .unwrap();
    assert_eq!([out[0], out[5], out[9]], [0, 255, 255]);
    let stroke = |blend| Mark::Brush {
        points: vec![[0.15, 0.15]],
        radius: 0.2,
        feather: 1.,
        blend,
    };
    paint(10, 10, &data, &mut out, &[stroke(Blend::Add)]).unwrap();
    assert_eq!([out[11], out[12], out[13]], [255, 128, 0]);
    paint(10, 10, &data, &mut out, &[stroke(Blend::Subtract)]).unwrap();
    assert_eq!(out[11], 0);
}

#[test]
fn soft_fringe_does_not_connect_distant_matching_colors() {
    let mut rgba = vec![128u8; 20 * 10 * 4];
    for row in rgba.as_chunks_mut::<{ 20 * 4 }>().0 {
        row[40..44].fill(158);
    }
    let mut out = vec![0u8; 20 * 10];
    paint(
        20,
        10,
        &rgba,
        &mut out,
        &[Mark::Sample {
            point: [0.25, 0.5],
            tolerance: 0.4,
            blend: Blend::Add,
        }],
    )
    .unwrap();
    assert_eq!(out[9], 255);
    assert!(out[10] > 0 && out[10] < 100, "fringe {}", out[10]);
    assert_eq!(out[11], 0);
}
