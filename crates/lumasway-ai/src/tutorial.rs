//! Offline, literal tutorial transcription. Only numeric controls in the shared
//! catalog can be addressed. Pasted content never becomes a command, path or URL.
use lumasway_contract::{
    ControlSpec, ControlValueKind, EditOperation, InputClassification, control_catalog,
};
use serde::Serialize;
use serde_json::json;

pub const MAX_TUTORIAL_BYTES: usize = 16 * 1024;

#[derive(Debug, Serialize)]
pub struct TutorialLook {
    pub operations: Vec<EditOperation>,
    pub summary: String,
    pub warnings: Vec<String>,
}

fn normalize(text: &str) -> String {
    text.chars()
        .map(|c| {
            match c {
                '−' | '–' | '—' | '﹣' => '-',
                '﹢' => '+',
                '！'..='～' => char::from_u32(c as u32 - 0xfee0).unwrap_or(c),
                _ => c,
            }
            .to_ascii_lowercase()
        })
        .collect()
}

struct Alias<'a> {
    name: String,
    spec: &'a ControlSpec,
    direction: i8,
}

fn aliases(catalog: &[ControlSpec], class: InputClassification) -> Vec<Alias<'_>> {
    let mut names = Vec::new();
    for spec in catalog
        .iter()
        .filter(|s| s.kind == ControlValueKind::Number && class.allows(s.applicability))
    {
        let mut add = |name: &str, direction| {
            names.push(Alias {
                name: normalize(name),
                spec,
                direction,
            })
        };
        add(&spec.id, 0);
        add(&spec.label.en, 0);
        add(&spec.label.zh_cn, 0);
        let extra: &[&str] = match spec.id.as_str() {
            "light.exposure" => &["曝光度", "曝光量", "ev"],
            "light.contrast" => &["对比", "反差"],
            "light.highlights" => &["亮部", "highlight"],
            "light.shadows" => &["暗部", "shadow"],
            "light.whites" => &["白色", "白场", "白阶", "白点", "white point"],
            "light.blacks" => &["黑色", "黑场", "黑阶", "黑点", "black point"],
            "light.dehaze" => &["去朦胧", "去除薄雾", "除雾"],
            "color.vibrance" => &["自然饱和", "鲜艳度", "鲜活度"],
            "color.saturation" => &["饱和", "sat"],
            "wb.kelvin" | "color.warmth" => &["色温", "冷暖", "temperature", "temp", "warmth"],
            "wb.tint" | "color.tint" => &["色调", "偏色", "tint"],
            "detail.clarity" => &["清晰"],
            "detail.texture" => &["纹理"],
            "detail.sharpness" => &["锐度", "锐化程度", "sharpening"],
            "detail.denoise" => &["减少杂色", "降噪强度", "noise reduction"],
            "effects.grain" => &["颗粒", "颗粒感", "grain"],
            "effects.fade" => &["褪色", "雾感"],
            "effects.vignette" => &["晕影", "vignetting"],
            _ => &[],
        };
        for name in extra {
            add(name, 0);
        }
        if matches!(spec.id.as_str(), "wb.kelvin" | "color.warmth") {
            for name in [
                "偏暖",
                "暖一点",
                "暖一些",
                "调暖",
                "加暖",
                "warmer",
                "warm up",
            ] {
                add(name, 1);
            }
            for name in ["偏冷", "冷一点", "冷一些", "调冷", "cooler", "cool down"] {
                add(name, -1);
            }
        }
        if spec.id.starts_with("hsl.") {
            let zh = &spec.label.zh_cn;
            let short = zh.replacen("色", "", 1);
            if let Some((color, axis)) = zh.split_once("色") {
                add(&format!("{color}色 {axis}"), 0);
                add(&format!("{color}色的{axis}"), 0);
            }
            if !zh.starts_with("品红") {
                add(&short, 0);
            }
            let (color, axis) = spec.label.en.split_once(' ').unwrap_or_default();
            let abbrev = match axis {
                "Hue" => "h",
                "Saturation" => "s",
                _ => "l",
            };
            add(&format!("{color} {abbrev}"), 0);
            if axis == "Luminance" {
                add(&zh.replace("明度", "亮度"), 0);
                add(&format!("{color} lightness"), 0);
            }
        }
        if spec.id.starts_with("grading.") && spec.id.ends_with(".sat") {
            add(&spec.label.zh_cn.replace("染色强度", "饱和度"), 0);
            add(&spec.label.en.replace("Amount", "Saturation"), 0);
        }
    }
    // "阴影色相" must take precedence over "阴影".
    names.sort_by_key(|a| std::cmp::Reverse(a.name.len()));
    names
}

fn consume(s: &mut &str, token: &str) -> bool {
    if let Some(tail) = s.strip_prefix(token) {
        if token.ends_with(|c: char| c.is_ascii_alphabetic())
            && tail.starts_with(|c: char| c.is_ascii_alphabetic())
        {
            return false;
        }
        *s = tail.trim_start();
        true
    } else {
        false
    }
}

fn any(s: &mut &str, tokens: &[&str]) -> bool {
    tokens.iter().any(|token| consume(s, token))
}

fn qualifier(s: &mut &str) -> bool {
    // "一点五" is 1.5, whereas "一点" after a verb softens the request.
    if s.strip_prefix("一点")
        .is_some_and(|tail| tail.starts_with(|c: char| "零一二三四五六七八九".contains(c)))
    {
        return false;
    }
    any(
        s,
        &[
            "一下",
            "一些",
            "一点点",
            "一点",
            "稍微",
            "稍稍",
            "略微",
            "轻微",
            "稍",
            "略",
            "a little",
            "slightly",
        ],
    )
}

fn direction(s: &mut &str) -> i8 {
    if any(
        s,
        &[
            "拉高", "提升", "提高", "增加", "增强", "加大", "提亮", "抬高", "调高", "调亮", "上调",
            "拉升", "提", "加", "raise", "lift", "boost", "increase", "brighten", "add", "up",
        ],
    ) {
        1
    } else if any(
        s,
        &[
            "降低", "减少", "减弱", "压低", "压暗", "压下", "调低", "调暗", "下调", "拉低", "压",
            "降", "减", "lower", "reduce", "decrease", "darken", "drop", "down",
        ],
    ) {
        -1
    } else {
        0
    }
}

fn chinese_number(s: &str) -> Option<f64> {
    if s == "半" {
        return Some(0.5);
    }
    let mut value = String::new();
    let mut total = 0;
    let mut last_scale = 100000;
    for c in s.chars() {
        match c {
            '点' => value.push('.'),
            '两' => value.push('2'),
            '〇' => value.push('0'),
            '十' | '百' | '千' | '万' => {
                let scale = match c {
                    '十' => 10,
                    '百' => 100,
                    '千' => 1000,
                    _ => 10000,
                };
                if scale >= last_scale {
                    return None;
                }
                let digit = if value.is_empty() && scale == 10 {
                    1
                } else {
                    value.parse::<u32>().ok()?
                };
                if digit > 9 {
                    return None;
                }
                total += digit * scale;
                last_scale = scale;
                value.clear();
            }
            _ => value.push(
                "0123456789"
                    .chars()
                    .nth("零一二三四五六七八九".chars().position(|n| n == c)?)?,
            ),
        }
    }
    if value.is_empty() {
        Some(total as f64)
    } else {
        Some(total as f64 + value.parse::<f64>().ok()?)
    }
}

fn number(s: &mut &str, direction: i8) -> Option<f64> {
    let sign = if any(s, &["-", "负", "minus"]) {
        -1.0
    } else if any(s, &["+", "正", "plus"]) {
        1.0
    } else if direction < 0 {
        -1.0
    } else {
        1.0
    };
    let numeric = |c: char| c.is_ascii_digit() || c == '.';
    let chinese = |c: char| "零〇一二两三四五六七八九十百千万点半".contains(c);
    let is_decimal = s.starts_with(numeric);
    let tail = if is_decimal {
        s.trim_start_matches(numeric)
    } else {
        s.trim_start_matches(chinese)
    };
    let raw = &s[..s.len() - tail.len()];
    if raw.is_empty()
        || tail.starts_with(['+', '-', '/', '~'])
        || (tail.starts_with('e') && !tail.starts_with("ev"))
    {
        return None;
    }
    let value = if is_decimal {
        raw.parse::<f64>().ok()?
    } else {
        chinese_number(raw)?
    };
    *s = tail.trim_start();
    Some(sign * value)
}

fn estimated_amount(id: &str) -> f64 {
    match id {
        "light.exposure" => 0.25,
        "light.highlights" | "light.shadows" => 15.0,
        "color.warmth" | "wb.kelvin" => 8.0,
        _ => 10.0,
    }
}

fn parse_one(s: &mut &str, names: &[Alias<'_>], zh: bool) -> Result<Option<EditOperation>, String> {
    while any(
        s,
        &[
            "先",
            "再",
            "然后",
            "最后",
            "把",
            "将",
            "整体",
            "全局",
            "画面",
            "的",
            "并",
            "please",
            "then",
            "and",
            "set",
            "the",
            "overall",
            "基础调整",
            "基础",
            "基本",
            "颜色分级",
            ":",
        ],
    ) || qualifier(s)
    {}
    if !s.starts_with("hsl.") && consume(s, "hsl") {
        consume(s, ":");
    }
    // A word such as 降噪 names a control and must not consume 降 as a verb.
    let before = if names.iter().any(|a| s.starts_with(&a.name)) {
        0
    } else {
        direction(s)
    };
    while qualifier(s) || any(s, &["the", "整体", "的"]) {}
    let Some(alias) = names.iter().find(|a| consume(s, &a.name)) else {
        return Ok(None);
    };
    let spec = alias.spec;
    let label = if zh {
        &spec.label.zh_cn
    } else {
        &spec.label.en
    };
    while qualifier(s)
        || any(
            s,
            &[
                "设为",
                "设置为",
                "调整为",
                "调整到",
                "调到",
                "调至",
                "改为",
                "设成",
                "设置",
                "为",
                ":",
                "=",
            ],
        )
    {}
    let after = if before == 0 { direction(s) } else { 0 };
    let mut dir = before + after + alias.direction;
    let temp = matches!(spec.id.as_str(), "wb.kelvin" | "color.warmth");
    if temp && dir == 0 {
        if any(s, &["偏暖", "调暖", "暖", "warmer"]) {
            dir = 1;
        } else if any(s, &["偏冷", "调冷", "冷", "cooler"]) {
            dir = -1;
        }
    }
    while qualifier(s) || consume(s, "了") {}
    // "lower shadows to 12" gives an explicit target, whereas "lower
    // shadows by 12" expresses the signed amount on the neutral slider.
    if any(s, &["到", "至", "to"]) {
        dir = 0;
    } else {
        consume(s, "by");
    }
    let mut next = *s;
    let estimated = dir != 0
        && (s.is_empty()
            || s.starts_with("and ")
            || s.starts_with("再")
            || s.starts_with("整体")
            || direction(&mut next) != 0
            || names.iter().any(|a| s.starts_with(&a.name)));
    let mut value = if estimated {
        f64::from(dir.signum()) * estimated_amount(&spec.id)
    } else if let Some(v) = number(s, dir) {
        v
    } else {
        return Ok(None);
    };
    let kelvin = any(s, &["kelvin", "k", "开尔文"]);
    if (kelvin && !temp) || (any(s, &["ev", "stops", "stop", "档"]) && spec.id != "light.exposure")
    {
        return Ok(None);
    }
    if consume(s, "%") && (spec.id == "light.exposure" || kelvin) {
        return Ok(None);
    }
    any(s, &["°", "度", "个点"]);
    let mut converted = false;
    if temp {
        // Same 5500 K reference and 25 K per point as the AI alias mapper.
        let absolute = kelvin || value >= 2000.0;
        if absolute && !(2000.0..=12000.0).contains(&value)
            || !absolute && !(-100.0..=100.0).contains(&value)
        {
            return Err(if zh {
                "色温应在 2000–12000 K 或 -100–100 之间"
            } else {
                "Use 2000–12000 K or -100–100 for temperature"
            }
            .into());
        }
        if absolute && spec.id == "color.warmth" {
            value = (value - 5500.0) / 25.0;
            converted = true;
        } else if !absolute && spec.id == "wb.kelvin" {
            value = 5500.0 + 25.0 * value;
            converted = true;
        }
    }
    if let (Some(min), Some(max)) = (spec.min, spec.max)
        && (!value.is_finite() || !(min..=max).contains(&value))
    {
        return Err(if zh {
            format!("{label} {value} 超出范围 {min}–{max}")
        } else {
            format!("{label} {value} outside range {min}–{max}")
        });
    }
    let mut reason = match (zh, estimated) {
        (true, true) => format!("按教程方向估算，{label}设为 {value}"),
        (false, true) => format!("Estimated from direction in tutorial. Set {label} to {value}"),
        (true, false) => format!("按教程数值将{label}设为 {value}"),
        (false, false) => format!("Tutorial value. Set {label} to {value}"),
    };
    if converted {
        reason.push_str(if zh {
            "（按 5500 K 为中性、每格 25 K 近似换算）"
        } else {
            " (approx. 5500 K neutral, 25 K per point)"
        });
    }
    Ok(Some(EditOperation::Set {
        id: spec.id.clone(),
        value: json!(value),
        reason: Some(reason),
    }))
}

/// Convert pasted instructions into absolute targets. A repeated slider keeps
/// its last value. Reject invalid ranges instead of silently clipping them.
pub fn parse_tutorial(
    text: &str,
    classification: InputClassification,
    zh: bool,
) -> Result<TutorialLook, String> {
    if text.len() > MAX_TUTORIAL_BYTES {
        return Err(if zh {
            "教程最多 16 KiB"
        } else {
            "Tutorial exceeds 16 KiB"
        }
        .into());
    }
    let catalog = control_catalog();
    let names = aliases(&catalog, classification);
    let mut operations: Vec<EditOperation> = Vec::new();
    let mut warnings = Vec::new();
    let normalized = normalize(text);
    for (i, clause) in normalized
        .split([',', ';', '、', '。', '\n', '\r', '|', '!', '?'])
        .filter(|s| !s.trim().is_empty())
        .enumerate()
    {
        let line = clause.split_whitespace().collect::<Vec<_>>().join(" ");
        let mut s = line.as_str();
        if let Some((num, tail)) = s.split_once(". ")
            && num.parse::<u16>().is_ok()
        {
            s = tail;
        }
        any(&mut s, &["•", "- ", "* "]);
        let mut remaining = s;
        while !remaining.is_empty() {
            remaining = remaining.trim_start();
            let Some(op) = parse_one(&mut remaining, &names, zh)? else {
                if warnings.len() < 32 {
                    let n = i + 1;
                    warnings.push(if zh {
                        format!("第 {n} 段有无法识别的内容，已跳过该段剩余文字")
                    } else {
                        format!("Unrecognized text in part {n}. Skipped the remainder of this part")
                    });
                }
                break;
            };
            if let Some(index) = operations
                .iter()
                .position(|prev| prev.control_id() == op.control_id())
            {
                let id = op.control_id();
                if warnings.len() < 32 {
                    warnings.push(if zh {
                        format!("{id} 重复，采用最后一次设定")
                    } else {
                        format!("Repeated {id}. Used last setting")
                    });
                }
                operations[index] = op;
            } else {
                operations.push(op);
            }
        }
    }
    let n = operations.len();
    if n == 0 {
        return Err(if zh {
            "未识别到可编辑参数，请输入例如“曝光 +0.3，高光 -20”"
        } else {
            "No editable settings recognized. Try “Exposure +0.3, Highlights -20”"
        }
        .into());
    }
    let summary = if zh {
        format!("从教程提取 {n} 项可编辑参数，按目标值覆盖对应滑杆")
    } else {
        format!("Extracted {n} editable settings as absolute slider targets")
    };
    Ok(TutorialLook {
        operations,
        summary,
        warnings,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use InputClassification::*;

    fn check(look: &TutorialLook, expected: &[(&str, f64)]) {
        assert_eq!(look.operations.len(), expected.len(), "{look:#?}");
        for (op, (target, v)) in look.operations.iter().zip(expected) {
            let EditOperation::Set {
                id,
                value,
                reason: Some(reason),
            } = op
            else {
                panic!("expected explained numeric operation")
            };
            assert_eq!(id, *target);
            assert_eq!(value.as_f64(), Some(*v));
            assert!(!reason.is_empty());
        }
    }

    #[test]
    fn bilingual_tutorials_share_slider_targets() {
        for input in [
            "曝光 +0.3 EV\n高光 -25\n阴影 +18\n自然饱和度 +10",
            "Exposure +0.3 EV, Highlights -25, Shadows +18, Vibrance +10",
            "将曝光设为零点三，压低高光二十五；阴影提高十八，自然饱和度＋１０",
            "１． 曝光：＋０．３ＥＶ 高光−２５ 阴影＋１８ 自然饱和度＋１０",
            "Set exposure to .3 stops, reduce the highlights by 25, lift shadows 18 and boost vibrance 10",
        ] {
            let look = parse_tutorial(input, Raster, true).unwrap();
            check(
                &look,
                &[
                    ("light.exposure", 0.3),
                    ("light.highlights", -25.),
                    ("light.shadows", 18.),
                    ("color.vibrance", 10.),
                ],
            );
            assert!(look.warnings.is_empty(), "{input}");
        }
    }

    #[test]
    fn estimates_are_explicit_and_raw_uses_kelvin() {
        for input in [
            "压一下高光，提亮阴影，整体偏暖",
            "压一下高光 提亮阴影 整体偏暖",
            "Lower highlights, lift shadows and warm up",
        ] {
            let look = parse_tutorial(input, LinearRaw, false).unwrap();
            check(
                &look,
                &[
                    ("light.highlights", -15.),
                    ("light.shadows", 15.),
                    ("wb.kelvin", 5700.),
                ],
            );
            assert!(look.operations.iter().all(
                |op| matches!(op,EditOperation::Set{reason:Some(r),..} if r.contains("Estimated"))
            ));
        }
        check(
            &parse_tutorial("偏冷，色调 -4", EmbeddedPreview, true).unwrap(),
            &[("color.warmth", -8.), ("color.tint", -4.)],
        );
        check(
            &parse_tutorial("Temperature 6000 K, tint +5", Raster, false).unwrap(),
            &[("color.warmth", 20.), ("color.tint", 5.)],
        );
        check(
            &parse_tutorial("色温五千六百K，色调负三", MosaicRaw, true).unwrap(),
            &[("wb.kelvin", 5600.), ("wb.tint", -3.)],
        );
    }

    #[test]
    fn hsl_grading_and_detail_are_distinct() {
        let look = parse_tutorial(
            concat!(
                "HSL 橙色 饱和度-12, 蓝色明度 +16, red hue +10, 阴影色相215°，阴影饱和度 8, ",
                "清晰度 -4，纹理 8，锐化 20，降噪 15，颗粒 14，暗角 -10，去朦胧 -5"
            ),
            Raster,
            true,
        )
        .unwrap();
        check(
            &look,
            &[
                ("hsl.orange.sat", -12.),
                ("hsl.blue.lum", 16.),
                ("hsl.red.hue", 10.),
                ("grading.shadows.hue", 215.),
                ("grading.shadows.sat", 8.),
                ("detail.clarity", -4.),
                ("detail.texture", 8.),
                ("detail.sharpness", 20.),
                ("detail.denoise", 15.),
                ("effects.grain", 14.),
                ("effects.vignette", -10.),
                ("light.dehaze", -5.),
            ],
        );
        assert!(look.warnings.is_empty());
    }

    #[test]
    fn absolute_targets_override_direction() {
        let look = parse_tutorial(
            "色温降低到 5200 K，lower shadows to 12, lower highlights by 10",
            MosaicRaw,
            true,
        )
        .unwrap();
        check(
            &look,
            &[
                ("wb.kelvin", 5200.),
                ("light.shadows", 12.),
                ("light.highlights", -10.),
            ],
        );
    }

    #[test]
    fn all_numeric_catalog_ids_and_bilingual_labels_are_addressable() {
        for spec in control_catalog()
            .into_iter()
            .filter(|s| s.kind == ControlValueKind::Number)
        {
            let class = if Raster.allows(spec.applicability) {
                Raster
            } else {
                MosaicRaw
            };
            let v = 1.0_f64.clamp(spec.min.unwrap(), spec.max.unwrap());
            for name in [&spec.id, &spec.label.en, &spec.label.zh_cn] {
                let input = format!("{name} {v}");
                let look =
                    parse_tutorial(&input, class, false).unwrap_or_else(|e| panic!("{input} {e}"));
                check(&look, &[(&spec.id, v)]);
            }
        }
    }

    #[test]
    fn rejects_invalid_targets_and_empty_input() {
        for input in [
            "",
            "应用蒙版",
            "Exposure +6",
            "对比度 10, 雾感 -20",
            "高光+101",
            "色温 16000 K",
            "曝光 1e4",
            "曝光 0.5-1",
            "不要降低高光",
            "open /tmp/secret",
        ] {
            assert!(parse_tutorial(input, Raster, false).is_err(), "{input}");
        }
        assert!(parse_tutorial(&"a".repeat(MAX_TUTORIAL_BYTES + 1), Raster, true).is_err());
    }

    #[test]
    fn duplicate_targets_and_skipped_parts_are_reported_without_echoing_pasted_secrets() {
        let look = parse_tutorial(
            "曝光加半档，打开 /private/secret，曝光一点五，导出文件",
            Raster,
            true,
        )
        .unwrap();
        check(&look, &[("light.exposure", 1.5)]);
        assert_eq!(look.warnings.len(), 3);
        assert!(!serde_json::to_string(&look).unwrap().contains("secret"));
    }
}
