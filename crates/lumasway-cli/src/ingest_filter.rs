//! Read-only projection of ingest metadata. Never open paths from a supplied catalog.
use lumasway_imaging::{IngestCatalog, IngestPhotoItem};
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};

const FIELDS: [(&str, &str); 8] = [
    ("camera", "相机"),
    ("lens", "镜头"),
    ("focalLength", "焦距"),
    ("aperture", "光圈"),
    ("shutter", "快门"),
    ("iso", "感光度"),
    ("date", "照片日期"),
    ("orientation", "画幅方向"),
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Request {
    pub catalog: IngestCatalog,
    #[serde(default, rename = "modelFree")]
    pub model_free: bool,
    #[serde(default)]
    pub filters: Vec<String>,
    #[serde(default)]
    pub query: String,
}

fn orientation_label(value: &str) -> &'static str {
    match value {
        "Landscape" => "横幅",
        "Portrait" => "竖幅",
        "Square" => "正方形",
        _ => "",
    }
}

// Mirror LibraryEXIF's significant digits for positive EXIF measurements.
fn significant(x: f32, digits: usize) -> String {
    if x <= 0.0 {
        return x.to_string();
    }
    let scientific = format!("{:.*e}", digits - 1, x);
    let Some((mantissa, exponent)) = scientific.split_once('e') else {
        return x.to_string();
    };
    let exp = exponent.parse::<i32>().unwrap_or_default();
    if exp < -4 || exp >= digits as i32 {
        return format!(
            "{}e{exp:+03}",
            mantissa.trim_end_matches('0').trim_end_matches('.')
        );
    }
    let places = (digits as i32 - 1 - exp) as usize;
    if places == 0 {
        return format!("{x:.0}");
    }
    format!("{x:.places$}")
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_owned()
}

fn values(item: &IngestPhotoItem) -> [Option<String>; FIELDS.len()] {
    let m = &item.metadata;
    let date = m
        .capture_time_iso
        .as_deref()
        .filter(|_| m.time_source.starts_with("exif-"))
        .and_then(|s| s.get(..10))
        .map(str::to_owned);
    let orientation =
        m.width
            .zip(m.height)
            .filter(|&(w, h)| w > 0 && h > 0)
            .map(|(mut w, mut h)| {
                if matches!(m.orientation, Some(5..=8)) {
                    std::mem::swap(&mut w, &mut h);
                }
                match w.cmp(&h) {
                    std::cmp::Ordering::Equal => "Square",
                    std::cmp::Ordering::Less => "Portrait",
                    std::cmp::Ordering::Greater => "Landscape",
                }
                .to_owned()
            });
    [
        m.camera_model.clone().or_else(|| m.camera_make.clone()),
        m.lens_model.clone(),
        m.focal_length_mm
            .map(|x| format!("{} mm", significant(x, 4))),
        m.f_number.map(|x| format!("f/{}", significant(x, 3))),
        m.exposure_time.clone(),
        m.iso.map(|x| format!("ISO {x}")),
        date,
        orientation,
    ]
}

fn parse_filter(filter: &str) -> Result<(&'static str, String), String> {
    let (field, val) = filter
        .split_once('=')
        .ok_or("Expected field=value / 请使用 字段=值")?;
    let key = field.trim();
    let val = val.trim();
    if val.is_empty() {
        return Err("Empty filter value / 筛选值不能为空".into());
    }
    let &(key, _) = FIELDS
        .iter()
        .find(|(name, zh)| name.eq_ignore_ascii_case(key) || *zh == key)
        .ok_or_else(|| format!("Unknown filter field / 未知筛选字段 {key}"))?;
    let normalized = match key {
        "iso" => {
            let s = val.to_ascii_lowercase();
            let iso = s
                .strip_prefix("iso")
                .unwrap_or(&s)
                .trim()
                .parse::<u32>()
                .map_err(|_| "Invalid ISO / 感光度无效")?;
            format!("ISO {iso}")
        }
        "aperture" | "focalLength" => {
            let s = val.to_ascii_lowercase();
            let raw = if key == "aperture" {
                s.strip_prefix("f/")
            } else {
                s.strip_suffix("mm")
            }
            .unwrap_or(&s);
            let number = raw
                .trim()
                .parse::<f32>()
                .ok()
                .filter(|v| v.is_finite() && *v >= 0.)
                .ok_or("Invalid measurement / 无效的光圈或焦距")?;
            if key == "aperture" {
                format!("f/{}", significant(number, 3))
            } else {
                format!("{} mm", significant(number, 4))
            }
        }
        "orientation" => ["Landscape", "Portrait", "Square"]
            .into_iter()
            .find(|v| v.eq_ignore_ascii_case(val) || orientation_label(v) == val)
            .ok_or("Invalid orientation / 画幅方向无效")?
            .to_owned(),
        _ => val.to_owned(),
    };
    Ok((key, normalized))
}

fn topic(term: &str) -> &str {
    match term {
        "风光" | "风景" | "景色" | "landscapes" | "scenery" => "landscape",
        "街景" | "街拍" | "街道" | "streets" | "streetscape" => "street",
        "建筑" | "建筑物" | "楼宇" | "building" | "buildings" => "architecture",
        "人物" | "人像" | "人群" | "person" | "portraiture" => "people",
        "动物" | "animal" | "fauna" => "animals",
        "植物" | "植被" | "花草" | "plant" | "flora" => "plants",
        "美食" | "食物" | "菜肴" | "cuisine" => "food",
        "静物" | "still" | "life" | "still-life" | "stilllife" => "stillLife",
        _ => term,
    }
}

fn search(item: &IngestPhotoItem, fields: &[Option<String>], terms: &[&str], model_free: bool) -> bool {
    if terms.is_empty() {
        return true;
    }
    let folder = item
        .primary_path
        .rsplit(['/', '\\'])
        .nth(1)
        .unwrap_or_default();
    let mut tokens = vec![
        item.display_name.clone(),
        folder.into(),
        item.metadata.camera_make.clone().unwrap_or_default(),
    ];
    for ((name, _), v) in FIELDS.iter().zip(fields) {
        if let Some(v) = v {
            tokens.push(v.clone());
            if matches!(*name, "iso" | "focalLength") {
                tokens.push(v.replace(' ', ""));
            }
            if *name == "orientation" {
                tokens.push(orientation_label(v).into());
            }
        }
    }
    let text = tokens.join("\n").to_lowercase();
    terms.iter().all(|t| {
        text.contains(*t)
            || !model_free && item.scenes.as_ref().is_some_and(|scenes| {
                scenes.iter().any(|s| s == topic(t))
                    || (scenes.is_empty()
                        && matches!(*t, "未分类" | "未识别题材" | "uncategorized"))
            })
    })
}

pub(crate) fn run(request: Request) -> Result<Value, String> {
    let mut selections: BTreeMap<_, BTreeSet<_>> = BTreeMap::new();
    for f in &request.filters {
        let (key, value) = parse_filter(f)?;
        selections.entry(key).or_default().insert(value);
    }
    let query = request.query.to_lowercase();
    let terms = query.split_whitespace().collect::<Vec<_>>();
    let mut counts: BTreeMap<&str, BTreeMap<String, usize>> = BTreeMap::new();
    let mut ids = Vec::new();
    'items: for item in &request.catalog.items {
        let fields = values(item);
        if !search(item, &fields, &terms, request.model_free) {
            continue;
        }
        // A row failing one constraint still contributes to that field's alternatives.
        let mut failed = None;
        for ((name, _), value) in FIELDS.iter().zip(&fields) {
            if let Some(allowed) = selections.get(name)
                && !value.as_ref().is_some_and(|v| allowed.contains(v))
            {
                if failed.is_some() {
                    continue 'items;
                }
                failed = Some(*name);
            }
        }
        for ((name, _), value) in FIELDS.iter().zip(fields) {
            if let Some(v) = value
                && failed.is_none_or(|key| key == *name)
            {
                *counts.entry(name).or_default().entry(v).or_default() += 1;
            }
        }
        if failed.is_none() {
            ids.push(&item.id);
        }
    }
    Ok(
        json!({"totalCount":request.catalog.items.len(), "matchedCount":ids.len(), "itemIds":ids, "counts":counts, "filters":selections}),
    )
}
