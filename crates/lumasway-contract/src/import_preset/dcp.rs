//! Standalone DNG Camera Profile, IFD0 ProfileToneCurve (0xc6fc, FLOAT).
//! Other tag payloads, nested directories and file references are never followed.
use super::{ImportedPreset, MAX_CURVE_POINTS, json};

const INVALID: &str = "Invalid or truncated DCP profile.";
const NO_CURVE: &str =
    "DCP needs a ProfileToneCurve. Camera matrices and look tables cannot be imported alone.";

pub(super) fn parse(bytes: &[u8]) -> Result<ImportedPreset, String> {
    type Readers = (fn([u8; 2]) -> u16, fn([u8; 4]) -> u32);
    let (u16_at, u32_at): Readers = match bytes.get(..2) {
        Some(b"II") => (u16::from_le_bytes, u32::from_le_bytes),
        Some(b"MM") => (u16::from_be_bytes, u32::from_be_bytes),
        _ => return Err(INVALID.into()),
    };
    let short = |buf: &[u8]| u16_at([buf[0], buf[1]]);
    let long = |buf: &[u8]| u32_at([buf[0], buf[1], buf[2], buf[3]]);
    let header = bytes.get(..8).ok_or(INVALID)?;
    if !matches!(short(&header[2..]), 0x4352 | 42) {
        return Err(INVALID.into());
    }
    let offset = long(&header[4..]) as usize;
    let ifd = bytes
        .get(offset..)
        .filter(|d| offset >= 8 && d.len() >= 2)
        .ok_or(INVALID)?;
    let count = usize::from(short(ifd));
    let entries = ifd
        .get(2..2 + 12 * count)
        .filter(|_| count <= 1024)
        .ok_or(INVALID)?;
    if ifd.get(2 + entries.len()..6 + entries.len()) != Some(&[0; 4]) {
        return Err("Expected one standalone DCP profile directory.".into());
    }
    let mut result = ImportedPreset::new(
        "dcp",
        "Only ProfileToneCurve is approximated by the display master curve. Camera matrices, hue/saturation maps and look tables are not applied.",
    );
    let mut curve = None;
    for entry in entries.as_chunks::<12>().0 {
        let skipped = match short(entry) {
            0xc6fc => {
                let n = long(&entry[4..]) as usize;
                let start = long(&entry[8..]) as usize;
                if curve.is_some()
                    || short(&entry[2..]) != 11
                    || !(4..=8192).contains(&n)
                    || !n.is_multiple_of(2)
                    || start < 8
                {
                    return Err("Invalid or duplicate DCP ProfileToneCurve.".into());
                }
                let end = start.checked_add(n * 4).ok_or(INVALID)?;
                if start < offset + 6 + 12 * count && end > offset {
                    return Err(INVALID.into());
                }
                let data = bytes.get(start..end).ok_or(INVALID)?;
                let read = |buf: &[u8]| f64::from(f32::from_bits(long(buf)));
                let mut points = Vec::with_capacity(n / 2);
                let mut prev = -1.0;
                for pair in data.as_chunks::<8>().0 {
                    let x = read(pair);
                    let y = read(&pair[4..]);
                    if !(0.0..=1.0).contains(&x) || !(0.0..=1.0).contains(&y) || x <= prev + 1e-9 {
                        return Err("Invalid DCP tone curve coordinates.".into());
                    }
                    points.push([x, y]);
                    prev = x;
                }
                if points[0][0] != 0.0 || prev != 1.0 {
                    return Err("DCP curve must span the full input range.".into());
                }
                curve = Some(points);
                continue;
            }
            0xc621 | 0xc622 | 0xcd33 => "ColorMatrix",
            0xc714 | 0xc715 | 0xcd34 => "ForwardMatrix",
            0xc6f9..=0xc6fb | 0xcd39 => "ProfileHueSatMap",
            0xc725 | 0xc726 => "ProfileLookTable",
            0xc7a5 => "BaselineExposureOffset",
            _ => continue,
        };
        result.skipped.push(skipped.into());
    }
    let mut points = curve.ok_or(NO_CURVE)?;
    if points.iter().all(|[x, y]| x == y) {
        result.warnings.push("The profile curve is linear. Applying it replaces the current master curve with an identity curve.".into());
    }
    if points.len() > MAX_CURVE_POINTS {
        let n = points.len();
        points = reduce(&points);
        result.warnings.push(format!(
            "Reduced {n} tone curve pairs to {} editable points.",
            points.len()
        ));
    }
    result.set("curve.master", json!(points))?;
    result.finish()
}

// Preserve endpoints and iteratively retain the point furthest from its
// current linear segment, prioritizing bends over densely sampled flat tails.
fn reduce(points: &[[f64; 2]]) -> Vec<[f64; 2]> {
    let mut keep = vec![0, points.len() - 1];
    while keep.len() < MAX_CURVE_POINTS {
        let mut worst = 0.0;
        let mut next = None;
        for (idx, pair) in keep.windows(2).enumerate() {
            let [x0, y0] = points[pair[0]];
            let [x1, y1] = points[pair[1]];
            for (i, &[x, y]) in points[pair[0] + 1..pair[1]].iter().enumerate() {
                let error = (y - y0 - (x - x0) * (y1 - y0) / (x1 - x0)).abs();
                if error > worst {
                    worst = error;
                    next = Some((idx + 1, pair[0] + 1 + i));
                }
            }
        }
        let Some((at, index)) = next else {
            break;
        };
        keep.insert(at, index);
    }
    keep.into_iter().map(|i| points[i]).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{EditOperation, InputClassification, import_preset::parse_preset};

    fn profile(le: bool, pairs: &[[f32; 2]]) -> Vec<u8> {
        let word = |v: u16| if le { v.to_le_bytes() } else { v.to_be_bytes() };
        let long = |v: u32| if le { v.to_le_bytes() } else { v.to_be_bytes() };
        let mut b = if le { b"II".to_vec() } else { b"MM".to_vec() };
        b.extend(word(0x4352));
        b.extend(long(8));
        b.extend(word(3));
        for tag in [0xc621, 0xc726, 0xc6fc] {
            b.extend(word(tag));
            b.extend(word(11));
            b.extend(long((pairs.len() * 2) as u32));
            b.extend(long(50));
        }
        b.extend(long(0));
        for v in pairs.iter().flatten() {
            b.extend(long(v.to_bits()));
        }
        b
    }

    #[test]
    fn imports_only_curve_and_reports_unsupported_transforms() {
        for le in [false, true] {
            let b = profile(le, &[[0., 0.], [0.5, 0.625], [1., 1.]]);
            let r = parse_preset(&b, ".DCP", InputClassification::MosaicRaw).unwrap();
            assert_eq!(r.skipped, ["ColorMatrix", "ProfileLookTable"]);
            assert_eq!(r.operations.len(), 1);
            let EditOperation::Set { id, value, .. } = &r.operations[0] else {
                panic!()
            };
            assert_eq!(id, "curve.master");
            assert_eq!(*value, json!([[0., 0.], [0.5, 0.625], [1., 1.]]));
            for n in 0..b.len() {
                assert!(parse(&b[..n]).is_err());
            }
        }
    }

    #[test]
    fn rejects_missing_duplicate_out_of_bounds_and_invalid_dcp_data() {
        let b = profile(true, &[[0., 0.], [1., 1.]]);
        for (offset, value) in [(34, 0), (10, 0xfc), (36, 10), (38, 5), (42, 255), (42, 8)] {
            let mut bad = b.clone();
            bad[offset] = value;
            assert!(parse(&bad).is_err());
        }
        for pair in [[0., 0.3], [0.3, f32::NAN], [1.2, 0.2]] {
            assert!(parse(&profile(true, &[[0., 0.], pair, [1., 1.]])).is_err());
        }
    }

    #[test]
    fn dense_profile_curve_preserves_bends_and_endpoints() {
        let pts: Vec<_> = (0..=256)
            .map(|i| {
                let x = i as f32 / 256.;
                [x, x * x]
            })
            .collect();
        let r = parse(&profile(true, &pts)).unwrap();
        let EditOperation::Set { value, .. } = &r.operations[0] else {
            panic!()
        };
        let points = value.as_array().unwrap();
        assert_eq!(points.len(), MAX_CURVE_POINTS);
        assert_eq!(points[0], json!([0., 0.]));
        assert!(points.contains(&json!([0.5, 0.25])));
        assert_eq!(points.last().unwrap(), &json!([1., 1.]));
    }
}
