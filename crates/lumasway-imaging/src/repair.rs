//! Repair one patch at a time in linear light. Match the average color of
//! corresponding boundary rings before feathering the donor texture inward.
use lumasway_contract::repair::Spot;

pub(super) fn heal(pixels: &mut [[f32; 3]], w: usize, spot: Spot) {
    if spot.opacity <= 0. || pixels.is_empty() {
        return;
    }
    let h = pixels.len() / w;
    let center = |p: f64, side: usize| (p * (side - 1) as f64).round() as isize;
    let x = center(spot.x, w);
    let y = center(spot.y, h);
    let dx = center(spot.source_x, w) - x;
    let dy = center(spot.source_y, h) - y;
    if (dx, dy) == (0, 0) {
        return;
    }
    let r = (spot.radius * w.min(h) as f64).round().max(1.) as isize;
    let mut diff = [0f64; 3];
    let mut count = 0;
    let mut samples = Vec::new();
    for j in (y - r).max(0)..=(y + r).min(h as isize - 1) {
        for i in (x - r).max(0)..=(x + r).min(w as isize - 1) {
            if !(0..w as isize).contains(&(i + dx)) || !(0..h as isize).contains(&(j + dy)) {
                continue;
            }
            let dist = (((i - x).pow(2) + (j - y).pow(2)) as f64).sqrt() / r as f64;
            if dist > 1. {
                continue;
            }
            let index = j as usize * w + i as usize;
            let donor = pixels[(j + dy) as usize * w + (i + dx) as usize];
            if dist >= 0.78 {
                for k in 0..3 {
                    diff[k] += (pixels[index][k] - donor[k]) as f64;
                }
                count += 1;
            }
            if dist < 1. {
                let t = ((1. - dist) / 0.38).min(1.);
                samples.push((index, donor, (spot.opacity * t * t * (3. - 2. * t)) as f32));
            }
        }
    }
    // Deferred writes keep overlapping source and destination deterministic.
    let shift = diff.map(|v| (v / count.max(1) as f64) as f32);
    for (i, donor, a) in samples {
        for k in 0..3 {
            let c = &mut pixels[i][k];
            *c += ((donor[k] + shift[k]).max(0.) - *c) * a;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn removes_spot_with_boundary_match_and_preserves_neighbor() {
        let mut data = vec![[0.3; 3]; 101 * 101];
        for row in data.chunks_mut(101) {
            row[65..].fill([0.55; 3]);
        }
        let center = 50 * 101 + 50;
        data[center] = [0.01; 3];
        let spot = Spot {
            source_x: 0.8,
            radius: 0.05,
            opacity: 1.,
            ..Spot::default()
        };
        heal(&mut data, 101, spot);
        assert_eq!(data[center], [0.3; 3]);
        assert_eq!(data[center + 30], [0.55; 3]);
        assert_eq!(data[center - 5], [0.3; 3]);
        heal(
            &mut data,
            101,
            Spot {
                x: 0.,
                y: 0.,
                ..spot
            },
        );
        assert!(data.iter().flatten().all(|v| v.is_finite()));
    }
}
