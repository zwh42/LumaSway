//! Pure, read-only shoot review. No path access or platform observations.
use super::{GroupKind, IngestCatalog, IngestPhotoItem, VisualFingerprint, visual_similarity};
use image::{RgbImage, imageops};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeSet, HashMap, HashSet};

const W: usize = 24;
const CELLS: usize = 16;

/// Each bit plane stores +/- horizontal and vertical edges in a 24x24 grid.
/// This is an oriented preview descriptor, not raw sensor data.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Evidence {
    pub width: u32,
    pub height: u32,
    pub edges: String,
    pub detail: [u8; CELLS],
    pub noise: [u8; CELLS],
}

pub(super) fn measure(rgb: &RgbImage) -> Option<Evidence> {
    let (width, height) = rgb.dimensions();
    if width.min(height) < 48 {
        return None;
    }
    let gray = imageops::grayscale(rgb);
    let small = imageops::resize(&gray, W as u32, W as u32, imageops::FilterType::Triangle);
    let mut planes = [[0u32; W]; 4];
    for (y, _) in small.rows().enumerate().take(W - 1).skip(1) {
        for x in 1..W - 1 {
            let p = |x: usize, y: usize| i16::from(small[(x as u32, y as u32)][0]);
            let dx = p(x + 1, y) - p(x - 1, y);
            let dy = p(x, y + 1) - p(x, y - 1);
            for (i, v) in [dx, -dx, dy, -dy].iter().enumerate() {
                if *v >= 10 {
                    planes[i][y] |= 1 << x;
                }
            }
        }
    }
    let mut bytes = Vec::with_capacity(W * 12);
    for plane in planes {
        for row in plane {
            bytes.extend_from_slice(&row.to_le_bytes()[..3]);
        }
    }
    let mut detail = [0; CELLS];
    let mut noise = [0; CELLS];
    // Median absolute diagonal Haar coefficient estimates a local noise floor.
    // Keep only gradients persistent at a second scale. Flat patches abstain.
    for cell in 0..CELLS {
        let mut hist = [0u32; 256];
        let mut grad = [0u32; 256];
        let mut count = 0;
        let cx = cell as u32 % 4;
        let cy = cell as u32 / 4;
        for y in (cy * height / 4).max(2)..((cy + 1) * height / 4).min(height - 2) {
            for x in (cx * width / 4).max(2)..((cx + 1) * width / 4).min(width - 2) {
                let l = |x, y| i32::from(gray[(x, y)][0]);
                let hh = (l(x, y) - l(x + 1, y) - l(x, y + 1) + l(x + 1, y + 1)).unsigned_abs() / 2;
                hist[hh as usize] += 1;
                let edge = |d| {
                    (l(x + d, y) - l(x - d, y))
                        .unsigned_abs()
                        .max((l(x, y + d) - l(x, y - d)).unsigned_abs())
                };
                grad[edge(1).min(edge(2)) as usize] += 1;
                count += 1;
            }
        }
        let quantile = |h: &[u32], pct: u32| {
            let mut sum = 0;
            h.iter()
                .position(|v| {
                    sum += v;
                    sum * 100 >= count * pct
                })
                .unwrap_or(0) as u8
        };
        noise[cell] = (quantile(&hist, 50) as f32 * 1.483).round() as u8;
        detail[cell] = quantile(&grad, 95).saturating_sub(noise[cell].saturating_mul(3));
    }
    Some(Evidence {
        width,
        height,
        edges: hex::encode(bytes),
        detail,
        noise,
    })
}

type Planes = [[u32; W]; 4];
fn decode(e: &Evidence) -> Option<Planes> {
    if e.edges.len() != W * 24 || e.width.min(e.height) < 48 {
        return None;
    }
    let bytes = hex::decode(&e.edges).ok()?;
    let mut p = [[0; W]; 4];
    for (row, b) in p.iter_mut().flatten().zip(bytes.as_chunks::<3>().0) {
        *row = u32::from_le_bytes([b[0], b[1], b[2], 0]);
    }
    Some(p)
}

#[derive(Debug, Clone, Copy, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Alignment {
    pub dx: i32,
    pub dy: i32,
    pub agreement_pct: u32,
    pub overlap_pct: u32,
    pub changed_cell: Option<usize>,
}

// Match directed gradients over the overlap. Discard ambiguous periodic patterns,
// sparse edges and matches confined to a single narrow region.
fn align(a: &Planes, b: &Planes) -> Option<Alignment> {
    let mut best = (0, 0, 0);
    let mut second = 0;
    const INNER: u32 = ((1 << (W - 1)) - 1) & !1;
    for dy in -6i32..=6 {
        for dx in -6i32..=6 {
            let shift = |v: u32| if dx >= 0 { v << dx } else { v >> -dx };
            let mask = shift(INNER) & INNER;
            let mut hits = 0;
            let mut total = 0;
            let mut cols = 0;
            let mut rows = 0u32;
            for y in 1.max(1 - dy)..(W as i32 - 1).min(W as i32 - 1 - dy) {
                for k in 0..4 {
                    let src = shift(a[k][y as usize]) & mask;
                    let dst = b[k][(y + dy) as usize] & mask;
                    let both = src & dst;
                    hits += both.count_ones();
                    total += src.count_ones() + dst.count_ones();
                    if both != 0 {
                        cols |= both;
                        rows |= 1 << y;
                    }
                }
            }
            if hits < 36 || cols.count_ones() < 7 || rows.count_ones() < 7 {
                continue;
            }
            let score = 2000 * hits / total;
            if score > best.0 {
                second = best.0;
                best = (score, dx, dy);
            } else {
                second = second.max(score);
            }
        }
    }
    let (score, dx, dy) = best;
    if score < 685 || score < second + 25 {
        return None;
    }
    let mut changed = [0u32; CELLS];
    for y in 1.max(1 - dy)..(W as i32 - 1).min(W as i32 - 1 - dy) {
        for x in 1.max(1 - dx)..(W as i32 - 1).min(W as i32 - 1 - dx) {
            for k in 0..4 {
                let diff = (a[k][y as usize] >> x) ^ (b[k][(y + dy) as usize] >> (x + dx));
                changed[(y / 6 * 4 + x / 6) as usize] += diff & 1;
            }
        }
    }
    let changed_cell = (0..CELLS)
        .max_by_key(|&i| changed[i])
        .filter(|&i| changed[i] >= 10);
    Some(Alignment {
        dx,
        dy,
        agreement_pct: score / 10,
        overlap_pct: (24 - dx.unsigned_abs()) * (24 - dy.unsigned_abs()) * 100 / 576,
        changed_cell,
    })
}

#[derive(Debug, Deserialize, Default)]
#[serde(default, rename_all = "camelCase", deny_unknown_fields)]
pub struct ReviewOptions {
    pub limit: Option<usize>,
    pub per_group: Option<usize>,
    pub locked: Vec<String>,
    pub excluded: Vec<String>,
    pub tags: Vec<String>,
    pub cell: Option<usize>,
    pub reference_id: Option<String>,
    pub color_weight: Option<u8>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Frame {
    pub item_id: String,
    pub tags: Vec<&'static str>,
    pub quality: Option<u32>,
    pub detail: Option<u8>,
    pub noise: Option<u8>,
    pub source: String,
    pub reason: &'static str,
    pub alternative_id: Option<String>,
}
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Link {
    pub from: String,
    pub to: String,
    pub similarity_pct: u32,
    pub cross_group: bool,
    pub alignment: Option<Alignment>,
    pub comparison: Option<Comparison>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Comparison {
    pub from_cell: usize,
    pub to_cell: usize,
    pub from_detail: u8,
    pub to_detail: u8,
}

// Compare the same patch only if preview scale and provenance agree. At this
// resolution a translation of 6 edge pixels is exactly one detail cell.
fn compare(
    a: &VisualFingerprint,
    b: &VisualFingerprint,
    m: Alignment,
    roi: Option<usize>,
) -> Option<Comparison> {
    let (left, right) = (a.evidence.as_ref()?, b.evidence.as_ref()?);
    if a.fingerprint_source != b.fingerprint_source
        || left.width != right.width
        || left.height != right.height
    {
        return None;
    }
    let (sx, sy) = (
        (m.dx as f32 / 6.).round() as i32,
        (m.dy as f32 / 6.).round() as i32,
    );
    if (m.dx - 6 * sx).abs() > 1 || (m.dy - 6 * sy).abs() > 1 {
        return None;
    }
    (0..CELLS)
        .filter_map(|i| {
            if roi.is_some_and(|c| i != c) || m.changed_cell == Some(i) {
                return None;
            }
            let (x, y) = (i as i32 % 4 + sx, i as i32 / 4 + sy);
            if !(0..4).contains(&x) || !(0..4).contains(&y) {
                return None;
            }
            let j = (y * 4 + x) as usize;
            let (l, r) = (left.detail[i], right.detail[j]);
            (l.min(r) >= 6).then_some(Comparison {
                from_cell: i,
                to_cell: j,
                from_detail: l,
                to_detail: r,
            })
        })
        .max_by_key(|p| p.from_detail.min(p.to_detail))
}
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Sequence {
    pub kind: &'static str,
    pub item_ids: Vec<String>,
}
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReferenceHit {
    pub item_id: String,
    pub score_pct: u32,
    pub color_pct: u32,
    pub layout_pct: u32,
}

// The hue histogram reserves 65% of the mass for color. Treat missing
// chroma as a separate neutral bin. Compare position using lightness only.
fn reference_scores(a: &VisualFingerprint, b: &VisualFingerprint, weight: u8) -> (u32, u32, u32) {
    let hue = |f: &VisualFingerprint| f.color_hist[..16].iter().sum::<f32>();
    let overlap = a.color_hist[..16]
        .iter()
        .zip(&b.color_hist)
        .map(|(x, y)| x.min(*y))
        .sum::<f32>();
    let color = ((overlap + (0.65 - hue(a).max(hue(b))).max(0.)) / 0.65).clamp(0., 1.);
    let distance = a
        .spatial_lab
        .iter()
        .zip(&b.spatial_lab)
        .step_by(3)
        .map(|(x, y)| (x - y).abs())
        .sum::<f32>()
        / 16.;
    let layout = (-3.8 * distance).exp();
    let total = f32::from(weight) * color + f32::from(100 - weight) * layout;
    (
        total.round() as u32,
        (color * 100.).round() as u32,
        (layout * 100.).round() as u32,
    )
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Report {
    pub version: u8,
    pub frames: Vec<Frame>,
    pub links: Vec<Link>,
    pub sequences: Vec<Sequence>,
    pub selected_ids: Vec<String>,
    pub conflicts: Vec<&'static str>,
    pub truncated: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reference_hits: Option<Vec<ReferenceHit>>,
}

pub const TAGS: &[&str] = &[
    "low-key",
    "high-key",
    "warm",
    "cool",
    "warm-accent",
    "open-top",
    "vertical-lines",
    "portrait",
    "landscape",
    "square",
    "long-lens",
    "wide-angle",
    "clipped",
    "noisy",
    "unknown",
    "burst",
    "bracket",
    "panorama",
    "focus-stack",
    "time-lapse",
    "similar",
];
fn describe(item: &IngestPhotoItem, p: Option<&Planes>, cell: Option<usize>) -> Frame {
    let f = &item.fingerprint;
    let mut tags = Vec::new();
    if f.aspect_ratio > 0.0
        && (f.has_visual_features
            || item.metadata.width.is_some() && item.metadata.height.is_some())
    {
        tags.push(if f.aspect_ratio < 0.99 {
            "portrait"
        } else if f.aspect_ratio > 1.01 {
            "landscape"
        } else {
            "square"
        });
    }
    if let Some(mm) = item.metadata.focal_length_35mm {
        if mm >= 85 {
            tags.push("long-lens");
        } else if (1..=28).contains(&mm) {
            tags.push("wide-angle");
        }
    }
    let mut detail = None;
    let mut noise = None;
    let mut quality = None;
    if let (Some(p), Some(e)) = (p, f.evidence.as_ref()) {
        if f.mean_luma < 0.32 {
            tags.push("low-key");
        } else if f.mean_luma > 0.68 {
            tags.push("high-key");
        }
        if f.highlight_clip_pct >= 2.0 || f.shadow_clip_pct >= 15.0 {
            tags.push("clipped");
        }
        let mut warm = 0;
        let mut cool = 0;
        for lab in f.spatial_lab.as_chunks::<3>().0.iter().take(16) {
            if lab[2] > 0.035 {
                warm += 1;
            } else if lab[2] < -0.035 {
                cool += 1;
            }
        }
        if warm >= 7 && warm > cool {
            tags.push("warm");
        }
        if cool >= 7 && cool > warm {
            tags.push("cool");
            if (1..=3).contains(&warm) {
                tags.push("warm-accent");
            }
        }
        let edges = |planes: &[[u32; W]], n| {
            planes
                .iter()
                .flat_map(|v| &v[..n])
                .map(|x| x.count_ones())
                .sum::<u32>()
        };
        let vertical = edges(&p[..2], W);
        let horizontal = edges(&p[2..], W);
        if vertical + horizontal >= 64 && edges(p, 8) * 8 < vertical + horizontal {
            tags.push("open-top");
        }
        if vertical > 2 * horizontal && vertical > 90 {
            tags.push("vertical-lines");
        }
        let mut ns = e.noise;
        ns.sort_unstable();
        let n = cell.map_or(ns[8], |i| e.noise[i]);
        noise = Some(n);
        if n >= 6 {
            tags.push("noisy");
        }
        let mut ds = e.detail;
        ds.sort_unstable();
        let d = cell.map_or(ds[12], |i| e.detail[i]);
        if d >= 6 {
            detail = Some(d);
            let local = (100.0 * d as f32 / (d as f32 + 32.0)).min(100.0);
            quality = Some((0.75 * local + 0.25 * f.exposure_score.clamp(0., 100.)).round() as u32);
        }
    }
    if quality.is_none() {
        tags.push("unknown");
    }
    Frame {
        item_id: item.id.clone(),
        tags,
        detail,
        noise,
        quality,
        source: f.fingerprint_source.clone(),
        reason: "available",
        alternative_id: None,
    }
}

fn bins(f: &VisualFingerprint) -> [u16; 9] {
    let mut keys = [0; 9];
    for (i, k) in keys[..8].iter_mut().enumerate() {
        *k = ((i as u16) << 8)
            | (((if i < 4 { f.phash } else { f.dhash }) >> ((i % 4) * 16)) & 255) as u16;
    }
    let mut layout = 0;
    for (i, lab) in f.spatial_lab.as_chunks::<3>().0.iter().take(8).enumerate() {
        if lab[0] > 0.55 {
            layout |= 1 << i;
        }
    }
    keys[8] = 2048 + layout;
    keys
}

fn compatible(a: &VisualFingerprint, b: &VisualFingerprint) -> bool {
    a.aspect_ratio > 0.0
        && b.aspect_ratio > 0.0
        && (a.aspect_ratio / b.aspect_ratio - 1.0).abs() < 0.08
}

fn matches(
    c: &IngestCatalog,
    planes: &[Option<Planes>],
    groups: &[usize],
    roi: Option<usize>,
    r: &mut Report,
) -> Vec<Option<Alignment>> {
    let mut index: HashMap<u16, Vec<usize>> = HashMap::new();
    let mut steps = vec![None; c.items.len()];
    for (j, item) in c.items.iter().enumerate() {
        let Some(p) = &planes[j] else { continue };
        let keys = bins(&item.fingerprint);
        let mut candidates = BTreeSet::new();
        if j <= 96 {
            candidates.extend(0..j);
        } else {
            for key in keys {
                let list = index.entry(key).or_default();
                if list.len() > 12 {
                    r.truncated = true;
                }
                candidates.extend(
                    list.iter()
                        .take(2)
                        .chain(list.iter().rev().take(10))
                        .copied(),
                );
            }
            candidates.extend(j - 3..j);
        }
        for key in keys {
            index.entry(key).or_default().push(j);
        }
        let mut ranked: Vec<_> = candidates
            .into_iter()
            .filter_map(|i| {
                let other = &c.items[i];
                if planes[i].is_none() || !compatible(&other.fingerprint, &item.fingerprint) {
                    return None;
                }
                let sim = visual_similarity(other, item);
                (i + 1 == j || sim >= 0.42).then_some((i, sim))
            })
            .collect();
        ranked.sort_by(|a, b| {
            (b.0 + 1 == j)
                .cmp(&(a.0 + 1 == j))
                .then(b.1.total_cmp(&a.1))
                .then(a.0.cmp(&b.0))
        });
        r.truncated |= ranked.len() > 6;
        for (i, sim) in ranked.into_iter().take(6) {
            let alignment = align(planes[i].as_ref().unwrap(), p);
            if i + 1 == j {
                steps[j] = alignment;
            }
            if alignment.is_none() && sim < 0.82 {
                continue;
            }
            for k in [i, j] {
                if !r.frames[k].tags.contains(&"similar") {
                    r.frames[k].tags.push("similar");
                }
            }
            r.links.push(Link {
                from: c.items[i].id.clone(),
                to: item.id.clone(),
                similarity_pct: (sim * 100.).round() as u32,
                cross_group: groups[i] != groups[j],
                comparison: alignment
                    .and_then(|m| compare(&c.items[i].fingerprint, &item.fingerprint, m, roi)),
                alignment,
            });
        }
    }
    steps
}

fn sequence(
    c: &IngestCatalog,
    start: usize,
    end: usize,
    steps: &[Option<Alignment>],
    kind: &str,
) -> bool {
    let items = &c.items[start..end];
    let first = &items[0].metadata;
    let mut gaps = Vec::new();
    for pair in items.windows(2) {
        if std::path::Path::new(&pair[0].primary_path).parent()
            != std::path::Path::new(&pair[1].primary_path).parent()
        {
            return false;
        }
        let (a, b) = (&pair[0].metadata, &pair[1].metadata);
        if a.camera_model != b.camera_model
            || a.focal_length_mm != b.focal_length_mm
            || !a.time_source.starts_with("exif-")
            || !b.time_source.starts_with("exif-")
        {
            return false;
        }
        let (Some(t), Some(u)) = (a.capture_epoch_ms, b.capture_epoch_ms) else {
            return false;
        };
        let dt = u.saturating_sub(t);
        if !(0..=3_600_000).contains(&dt) || (kind != "time-lapse" && dt > 10000) {
            return false;
        }
        gaps.push(dt);
    }
    let Some(moves) = steps[start + 1..end]
        .iter()
        .copied()
        .collect::<Option<Vec<_>>>()
    else {
        return false;
    };
    let still = moves.iter().all(|m| m.dx.abs() <= 1 && m.dy.abs() <= 1);
    match kind {
        "time-lapse" => {
            still && gaps[0] >= 1000 && gaps.iter().all(|t| (t - gaps[0]).abs() <= gaps[0] / 10)
        }
        "panorama" => {
            moves.iter().all(|m| {
                m.dx.abs() >= 2 && m.dy.abs() <= 1 && m.dx.signum() == moves[0].dx.signum()
            }) || moves.iter().all(|m| {
                m.dy.abs() >= 2 && m.dx.abs() <= 1 && m.dy.signum() == moves[0].dy.signum()
            })
        }
        "focus-stack" if still => {
            let mut peaks = BTreeSet::new();
            for item in items {
                let Some(e) = item.fingerprint.evidence.as_ref() else {
                    return false;
                };
                let Some(i) = (0..CELLS).max_by_key(|&i| e.detail[i]) else {
                    return false;
                };
                if e.detail[i] < 25 || item.metadata.f_number != first.f_number {
                    return false;
                }
                peaks.insert(i);
            }
            peaks.len() >= 3
                && peaks.iter().all(|&i| {
                    let vals = items
                        .iter()
                        .filter_map(|m| m.fingerprint.evidence.as_ref().map(|e| e.detail[i]));
                    vals.clone()
                        .max()
                        .unwrap_or(0)
                        .saturating_sub(vals.min().unwrap_or(0))
                        >= 18
                })
        }
        _ => false,
    }
}

fn find_sequences(c: &IngestCatalog, steps: &[Option<Alignment>], r: &mut Report) {
    for group in &c.groups {
        let kind = match group.kind {
            GroupKind::Bracket => "bracket",
            GroupKind::Burst => "burst",
            _ => continue,
        };
        r.sequences.push(Sequence {
            kind,
            item_ids: group.item_ids.clone(),
        });
    }
    for (kind, n) in [("panorama", 3), ("focus-stack", 3), ("time-lapse", 5)] {
        let mut ranges: Vec<(usize, usize)> = vec![];
        for end in n..=c.items.len() {
            if !sequence(c, end - n, end, steps, kind) {
                continue;
            }
            if let Some(last) = ranges.last_mut()
                && last.1 == end - 1
            {
                last.1 = end;
            } else {
                ranges.push((end - n, end));
            }
        }
        for (start, end) in ranges {
            r.sequences.push(Sequence {
                kind,
                item_ids: c.items[start..end].iter().map(|i| i.id.clone()).collect(),
            });
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ReviewRequest {
    pub catalog: IngestCatalog,
    #[serde(default)]
    pub options: ReviewOptions,
}

impl ReviewRequest {
    pub fn run(&self) -> Result<Report, String> {
        review(&self.catalog, &self.options)
    }
}

pub fn review(c: &IngestCatalog, o: &ReviewOptions) -> Result<Report, String> {
    let limit = o.limit.unwrap_or(30);
    let cap = o.per_group.unwrap_or(usize::MAX);
    if limit == 0 || cap == 0 || o.cell.is_some_and(|v| v >= CELLS) {
        return Err("limit and perGroup must be positive, cell must be 0..15".into());
    }
    if let Some(tag) = o.tags.iter().find(|t| !TAGS.contains(&t.as_str())) {
        return Err(format!("unknown review tag: {tag}"));
    }
    let ids: HashMap<_, _> = c
        .items
        .iter()
        .enumerate()
        .map(|(i, item)| (item.id.as_str(), i))
        .collect();
    if ids.len() != c.items.len() || ids.contains_key("") {
        return Err("missing or duplicate item ID".into());
    }
    let resolve = |id: &String| {
        ids.get(id.as_str())
            .copied()
            .ok_or_else(|| format!("unknown item ID: {id}"))
    };
    let locked = o
        .locked
        .iter()
        .map(resolve)
        .collect::<Result<BTreeSet<_>, _>>()?;
    let excluded = o
        .excluded
        .iter()
        .map(resolve)
        .collect::<Result<HashSet<_>, _>>()?;
    if locked.iter().any(|i| excluded.contains(i)) {
        return Err("a locked item cannot also be excluded".into());
    }
    let n = c.items.len();
    let mut groups = vec![usize::MAX; n];
    for (g, group) in c.groups.iter().enumerate() {
        for id in &group.item_ids {
            let i = resolve(id)?;
            if groups[i] != usize::MAX {
                return Err("duplicate group membership".into());
            }
            groups[i] = g;
        }
    }
    for (i, g) in groups.iter_mut().enumerate() {
        if *g == usize::MAX {
            *g = c.groups.len() + i;
        }
    }
    // Only immutable fingerprint fields enter this path. Never consult scenes, triage or group covers.
    let planes: Vec<_> = c
        .items
        .iter()
        .map(|item| {
            let f = &item.fingerprint;
            if !f.has_visual_features || f.spatial_lab.len() != 48 || f.color_hist.len() != 24 {
                return None;
            }
            f.evidence.as_ref().and_then(decode)
        })
        .collect();
    let frames = c
        .items
        .iter()
        .zip(&planes)
        .map(|(i, p)| describe(i, p.as_ref(), o.cell))
        .collect();
    let mut r = Report {
        version: 1,
        frames,
        links: vec![],
        sequences: vec![],
        selected_ids: vec![],
        conflicts: vec![],
        truncated: false,
        reference_hits: None,
    };
    if o.color_weight
        .is_some_and(|w| w > 100 || o.reference_id.is_none())
    {
        return Err("colorWeight requires referenceId and must be 0..100".into());
    }
    let reference = o.reference_id.as_ref().map(resolve).transpose()?;
    if reference.is_some_and(|i| planes[i].is_none()) {
        return Err("reference requires visual evidence from a full scan".into());
    }
    let steps = matches(c, &planes, &groups, o.cell, &mut r);
    find_sequences(c, &steps, &mut r);
    let mut protected = vec![false; n];
    for seq in &r.sequences {
        for id in &seq.item_ids {
            let i = resolve(id)?;
            if !r.frames[i].tags.contains(&seq.kind) {
                r.frames[i].tags.push(seq.kind);
            }
            if seq.kind != "burst" {
                protected[i] = true;
            }
        }
    }
    if let Some(index) = reference {
        let mut hits = Vec::new();
        for (i, item) in c.items.iter().enumerate() {
            if i == index
                || planes[i].is_none()
                || excluded.contains(&i)
                || !o
                    .tags
                    .iter()
                    .all(|t| r.frames[i].tags.contains(&t.as_str()))
            {
                continue;
            }
            let (score_pct, color_pct, layout_pct) = reference_scores(
                &c.items[index].fingerprint,
                &item.fingerprint,
                o.color_weight.unwrap_or(50),
            );
            hits.push(ReferenceHit {
                item_id: item.id.clone(),
                score_pct,
                color_pct,
                layout_pct,
            });
        }
        hits.sort_by_key(|hit| std::cmp::Reverse(hit.score_pct));
        r.reference_hits = Some(hits);
    }
    let mut neighbors = vec![Vec::new(); n];
    for l in &r.links {
        if l.alignment.is_some() {
            let (a, b) = (resolve(&l.from)?, resolve(&l.to)?);
            neighbors[a].push(b);
            neighbors[b].push(a);
        }
    }
    // A verified file copy can be textureless. Avoid chaining all pairs or
    // treating identical companion JPEGs as identical primary RAW files.
    let mut copy_set = vec![None; n];
    if let Some(check) = &c.duplicate_check {
        for (set, parts) in check.sets.iter().enumerate() {
            for part in parts.iter().filter(|p| !p.companion) {
                let i = resolve(&part.item_id)?;
                if copy_set[i].replace(set).is_some() {
                    return Err("duplicate file component".into());
                }
            }
        }
    }
    let mut used_copies = HashSet::new();
    let mut counts = vec![0usize; c.groups.len() + n];
    let mut deferred = vec![false; n];
    let mut pool = Vec::new();
    for (i, f) in r.frames.iter_mut().enumerate() {
        f.reason = if locked.contains(&i) {
            r.selected_ids.push(f.item_id.clone());
            counts[groups[i]] += 1;
            if let Some(set) = copy_set[i] {
                used_copies.insert(set);
            }
            for &j in &neighbors[i] {
                deferred[j] = true;
            }
            "locked"
        } else if excluded.contains(&i) {
            "excluded"
        } else if protected[i] {
            "sequence"
        } else if !o.tags.iter().all(|t| f.tags.contains(&t.as_str())) {
            "filtered"
        } else if f.quality.is_none() {
            "unknown"
        } else {
            pool.push(i);
            "reserve"
        };
    }
    if locked.len() > limit {
        r.conflicts.push("locked-over-limit");
    }
    if counts.iter().any(|v| *v > cap) {
        r.conflicts.push("locked-over-group-limit");
    }
    // Greedy coverage, then distinct views, then verified near-neighbors. Stable ties by capture order.
    pool.sort_by_key(|&i| std::cmp::Reverse(r.frames[i].quality));
    if r.conflicts.is_empty() {
        for pass in 0..3 {
            for &i in &pool {
                if r.selected_ids.len() >= limit {
                    break;
                }
                let g = groups[i];
                if counts[g] >= cap
                    || r.frames[i].reason != "reserve"
                    || (pass == 0 && counts[g] > 0)
                    || copy_set[i].is_some_and(|set| used_copies.contains(&set))
                    || (pass < 2 && deferred[i])
                {
                    continue;
                }
                r.frames[i].reason = ["coverage", "detail", "similar-reserve"][pass];
                counts[g] += 1;
                if let Some(set) = copy_set[i] {
                    used_copies.insert(set);
                }
                r.selected_ids.push(c.items[i].id.clone());
                for &j in &neighbors[i] {
                    deferred[j] = true;
                }
            }
        }
    }
    let mut alternatives = HashMap::new();
    for &i in &pool {
        if r.frames[i].reason == "reserve" {
            alternatives.entry(groups[i]).or_insert(i);
        }
    }
    for id in &r.selected_ids {
        let i = resolve(id)?;
        let alt = alternatives.get(&groups[i]).copied().or_else(|| {
            neighbors[i]
                .iter()
                .copied()
                .find(|&j| r.frames[j].reason == "reserve")
        });
        r.frames[i].alternative_id = alt.map(|j| c.items[j].id.clone());
    }
    Ok(r)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ingest::{ScanOptions, scan_and_group_directory};
    use image::Rgb;

    fn tile(x: u32, y: u32) -> Rgb<u8> {
        let v = (x / 8).wrapping_mul(1031) ^ (y / 8).wrapping_mul(7919);
        let c = (v.wrapping_mul(0x9e3779b1) >> 24) as u8;
        Rgb([c, c, c])
    }

    fn shoot(n: u32, shift: u32) -> IngestCatalog {
        let dir = tempfile::tempdir().unwrap();
        for i in 0..n {
            RgbImage::from_fn(192, 192, |x, y| tile(x + i * shift, y))
                .save(dir.path().join(format!("{i}.png")))
                .unwrap();
        }
        let mut c = scan_and_group_directory(dir.path(), &ScanOptions::default()).unwrap();
        for (i, v) in c.items.iter_mut().enumerate() {
            v.metadata.time_source = "exif-original".into();
            v.metadata.capture_epoch_ms = Some(i as i64 * 500);
        }
        c
    }

    #[test]
    fn reference_reorders_browse_only_and_never_imputes_missing_fingerprints() {
        let mut c = shoot(4, 0);
        c.items[1].fingerprint.spatial_lab.fill(0.);
        c.items[2].fingerprint.color_hist[1] = 0.65;
        c.items[3].fingerprint.evidence = None;
        let mut o = ReviewOptions {
            reference_id: Some(c.items[0].id.clone()),
            color_weight: Some(100),
            ..Default::default()
        };
        let a = review(&c, &o).unwrap();
        let hits = a.reference_hits.unwrap();
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].item_id, c.items[1].id);
        assert_eq!(hits[0].color_pct, 100);
        o.color_weight = Some(0);
        let b = review(&c, &o).unwrap();
        assert_eq!(b.reference_hits.unwrap()[0].item_id, c.items[2].id);
        assert_eq!(a.selected_ids, b.selected_ids);
        o.color_weight = Some(101);
        assert!(review(&c, &o).is_err());
        o.color_weight = None;
        o.reference_id = Some(c.items[3].id.clone());
        assert!(review(&c, &o).is_err());
    }

    #[test]
    fn same_location_and_shifted_cell_detail_require_matching_sources() {
        let mut c = shoot(2, 0);
        let a = &c.items[0].fingerprint;
        let mut b = c.items[1].fingerprint.clone();
        let mut m = Alignment {
            dx: 6,
            dy: 0,
            agreement_pct: 95,
            overlap_pct: 75,
            changed_cell: None,
        };
        let p = compare(a, &b, m, Some(4)).unwrap();
        assert_eq!((p.from_cell, p.to_cell), (4, 5));
        assert!(compare(a, &b, m, Some(3)).is_none());
        m.changed_cell = Some(4);
        assert!(compare(a, &b, m, Some(4)).is_none());
        m.changed_cell = None;
        b.fingerprint_source = "embedded-preview".into();
        assert!(compare(a, &b, m, None).is_none());
        c.items[1].fingerprint.evidence.as_mut().unwrap().detail[5] = 0;
        let r = review(
            &c,
            &ReviewOptions {
                cell: Some(5),
                ..Default::default()
            },
        )
        .unwrap();
        assert_eq!(r.frames[1].reason, "unknown");
    }

    #[test]
    fn same_primary_copies_do_not_fill_quota_and_locks_still_win() {
        use super::super::{DuplicateCheck, FileComponent};
        let mut c = shoot(3, 0);
        let parts = c
            .items
            .iter()
            .map(|item| FileComponent {
                item_id: item.id.clone(),
                companion: false,
            })
            .collect();
        c.duplicate_check = Some(DuplicateCheck {
            sets: vec![parts],
            unreadable: vec![],
        });
        let o = ReviewOptions {
            limit: Some(3),
            ..Default::default()
        };
        assert_eq!(review(&c, &o).unwrap().selected_ids.len(), 1);
        let o = ReviewOptions {
            locked: vec![c.items[1].id.clone(), c.items[2].id.clone()],
            ..o
        };
        assert_eq!(review(&c, &o).unwrap().selected_ids, o.locked);
        c.groups[0].kind = GroupKind::Bracket;
        let r = review(&c, &ReviewOptions::default()).unwrap();
        assert!(r.frames.iter().any(|f| f.reason == "sequence"));
    }

    #[test]
    fn noisy_flat_frame_and_edge_detail_are_distinct() {
        let mut seed = 12u32;
        let flat = RgbImage::from_fn(192, 192, |_, _| {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            Rgb([112 + (seed >> 27) as u8; 3])
        });
        let e = measure(&flat).unwrap();
        assert!(e.noise.iter().all(|n| *n >= 6));
        assert!(e.detail.iter().all(|d| *d < 6));
        let crisp = RgbImage::from_fn(192, 192, tile);
        let soft = imageops::blur(&crisp, 3.);
        let sum = |im| {
            measure(im)
                .unwrap()
                .detail
                .iter()
                .map(|v| *v as usize)
                .sum::<usize>()
        };
        assert!(sum(&crisp) > sum(&soft));
    }

    #[test]
    fn geometry_requires_texture_and_a_unique_shift() {
        let img = RgbImage::from_fn(192, 192, tile);
        let other = RgbImage::from_fn(192, 192, |x, y| tile(x + 24, y));
        let a = decode(&measure(&img).unwrap()).unwrap();
        let b = decode(&measure(&other).unwrap()).unwrap();
        let m = align(&a, &b).unwrap();
        assert_eq!((m.dx, m.dy), (-3, 0));
        let back = align(&b, &a).unwrap();
        assert_eq!(back.dx, 3);
        assert_eq!(back.agreement_pct, m.agreement_pct);
        let flat = measure(&RgbImage::new(128, 128)).unwrap();
        assert!(flat.detail.iter().all(|v| *v == 0));
        assert!(align(&decode(&flat).unwrap(), &a).is_none());
        let stripes = RgbImage::from_fn(192, 192, |x, _| {
            Rgb([if (x / 16) % 2 == 0 { 0 } else { 255 }; 3])
        });
        let p = decode(&measure(&stripes).unwrap()).unwrap();
        assert!(align(&p, &p).is_none());
        assert!(measure(&RgbImage::new(32, 24)).is_none());
    }

    #[test]
    fn protects_sweeps_and_does_not_infer_capture_intent_from_mtime() {
        let mut c = shoot(4, 24);
        let r = review(&c, &ReviewOptions::default()).unwrap();
        assert!(
            r.sequences
                .iter()
                .any(|s| s.kind == "panorama" && s.item_ids.len() == 4)
        );
        assert!(r.selected_ids.is_empty());
        for item in &mut c.items {
            item.metadata.time_source = "file-mtime".into();
        }
        let r = review(&c, &ReviewOptions::default()).unwrap();
        assert!(!r.sequences.iter().any(|s| s.kind == "panorama"));
    }

    #[test]
    fn repeated_view_time_lapse_focus_and_review_limits() {
        let mut c = shoot(5, 0);
        let mut o = ReviewOptions {
            limit: Some(2),
            per_group: Some(1),
            ..Default::default()
        };
        let a = c.items[0].id.clone();
        let b = c.items[1].id.clone();
        for (i, item) in c.items.iter_mut().enumerate() {
            item.metadata.capture_epoch_ms = Some(5000 * i as i64);
        }
        let r = review(&c, &o).unwrap();
        assert!(r.sequences.iter().any(|s| s.kind == "time-lapse"));
        assert!(r.selected_ids.is_empty());
        o.locked = vec![a.clone(), b.clone()];
        o.limit = Some(1);
        let r = review(&c, &o).unwrap();
        assert!(r.conflicts.contains(&"locked-over-limit"));
        assert_eq!(r.selected_ids, o.locked);
        o.excluded.push(a);
        assert!(review(&c, &o).is_err());
        for (i, item) in c.items.iter_mut().enumerate() {
            item.metadata.capture_epoch_ms = Some(200 * i as i64);
            let e = item.fingerprint.evidence.as_mut().unwrap();
            e.detail = [20; 16];
            e.detail[i] = 110;
        }
        let r = review(&c, &ReviewOptions::default()).unwrap();
        assert!(r.sequences.iter().any(|s| s.kind == "focus-stack"));
        assert!(r.selected_ids.is_empty());
    }

    #[test]
    fn no_models_no_reopening_and_missing_evidence_abstains() {
        let mut c = shoot(3, 0);
        let opts = ReviewOptions {
            limit: Some(1),
            tags: vec!["square".into()],
            ..Default::default()
        };
        let clean = review(&c, &opts).unwrap();
        assert_eq!(clean.selected_ids.len(), 1);
        for v in &mut c.items {
            v.scenes = Some(vec!["people".into()]);
            v.triage.analysis_source = "rust-core+apple-vision".into();
            v.triage.focus_roi_sharpness = 0.;
        }
        assert_eq!(
            serde_json::to_value(&clean).unwrap(),
            serde_json::to_value(review(&c, &opts).unwrap()).unwrap()
        );
        c.items[0].fingerprint.evidence = None;
        c.items[1].fingerprint.evidence.as_mut().unwrap().edges = "00".into();
        let r = review(&c, &opts).unwrap();
        assert_eq!(r.frames[0].reason, "unknown");
        assert!(r.frames[1].quality.is_none());
        assert_eq!(r.selected_ids, vec![c.items[2].id.clone()]);
        assert!(
            review(
                &c,
                &ReviewOptions {
                    cell: Some(16),
                    ..Default::default()
                }
            )
            .is_err()
        );
        assert!(
            review(
                &c,
                &ReviewOptions {
                    tags: vec!["people".into()],
                    ..Default::default()
                }
            )
            .is_err()
        );
    }
}
