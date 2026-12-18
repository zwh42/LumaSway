//! Explicit slider restrictions for the shared online and offline plan path.
//! Scope is derived from the user's own text, never a provider's explanation.
//! These are parameter locks, not promises about regions or visual appearance.
use crate::AiPlanRequest;
use lumasway_contract::{ControlSpec, ControlValue, EditOperation, control_catalog};

// A trailing dot denotes a group. White balance has distinct raster and RAW IDs.
const FIELDS: &[(&[&str], &[&str])] = &[
    (
        &["exposure", "曝光", "曝光度", "曝光量"],
        &["light.exposure"],
    ),
    (&["contrast", "对比度", "反差"], &["light.contrast"]),
    (&["highlights", "高光"], &["light.highlights"]),
    (&["shadows", "阴影"], &["light.shadows"]),
    (&["blacks", "黑位", "黑色色阶"], &["light.blacks"]),
    (&["whites", "白位", "白色色阶"], &["light.whites"]),
    (&["dehaze", "去雾"], &["light.dehaze"]),
    (
        &["white balance", "wb", "白平衡"],
        &["wb.", "color.warmth", "color.tint"],
    ),
    (
        &["temperature", "warmth", "色温"],
        &["wb.kelvin", "color.warmth"],
    ),
    (&["tint", "色调偏移"], &["wb.tint", "color.tint"]),
    (&["saturation", "饱和度"], &["color.saturation"]),
    (&["vibrance", "自然饱和度"], &["color.vibrance"]),
    (&["clarity", "清晰度"], &["detail.clarity"]),
    (&["texture", "纹理"], &["detail.texture"]),
    (&["sharpness", "锐化"], &["detail.sharpness"]),
    (&["denoise", "noise reduction", "降噪"], &["detail.denoise"]),
    (&["grain", "颗粒"], &["effects.grain"]),
    (&["fade", "褪色"], &["effects.fade"]),
    (&["vignette", "暗角"], &["effects.vignette"]),
    (&["curve", "curves", "tone curve", "曲线"], &["curve."]),
    (&["hsl", "混色器"], &["hsl."]),
    (
        &["color grading", "split toning", "色彩分级", "分离色调"],
        &["grading."],
    ),
    (&["local", "layer", "layers", "局部", "图层", "径向", "渐变"], &["local."]),
    (&["point color", "point colour", "点颜色", "点色", "取样颜色"], &["point."]),
    (&["imported mask", "look.mask", "导入蒙版", "全局蒙版"], &["look.mask"]),
    (&["repair", "heal", "修复", "去污点"], &["repair."]),
    (&["halation", "暖色光晕"], &["film.halation"]),
    (&["bloom"], &["film.bloom"]),
    (&["film", "胶片"], &["film."]),
    (&["frame", "border", "相框", "边框"], &["frame."]),
    (&["rotation", "rotate", "旋转"], &["geometry.rotate90"]),
    (&["flip", "翻转"], &["geometry.flipH", "geometry.flipV"]),
    (&["straighten", "拉直"], &["geometry.straighten"]),
    (&["exif"], &["metadata.exif"]),
    (&["lut", "luts"], &["look.lut"]),
    (&["crop", "cropping", "裁剪", "裁切"], &["geometry.crop"]),
    (
        &["composition", "geometry", "构图", "几何"],
        &["geometry.", "lens."],
    ),
    (&["lens correction", "镜头校正"], &["lens."]),
];

const ONLY: &[&str] = &[
    "只调",
    "只改",
    "只把",
    "只动",
    "仅调",
    "仅提高",
    "仅降低",
    "仅增加",
    "仅减少",
    "只将",
    "仅将",
    "只设",
    "仅改",
    "仅把",
    "仅限",
    "只提高",
    "只降低",
    "只增加",
    "只减少",
    "只允许",
    "only",
    "just adjust",
    "just change",
];
const LOCK: &[&str] = &[
    "锁定",
    "保持",
    "保留",
    "不要改",
    "不要调整",
    "不要动",
    "不要调",
    "不要修改",
    "别调",
    "不改变",
    "不修改",
    "不要改变",
    "别动",
    "别改",
    "不调整",
    "不改",
    "不动",
    "keep",
    "preserve",
    "lock",
    "leave",
    "don't change",
    "don't adjust",
    "don't touch",
    "do not change",
    "do not adjust",
    "do not touch",
    "without changing",
];
const SUFFIX_LOCK: &[&str] = &[
    "不变",
    "保持原样",
    "不要动",
    "不动",
    "别动",
    "unchanged",
    "locked",
    "untouched",
];

#[derive(Default)]
pub(crate) struct EditScope {
    exif_requested: bool,
    reference: bool,
    only: Vec<&'static str>,
    locked: Vec<&'static str>,
    // A numeric command for a single slider is resolved against the current recipe.
    exact: Option<(&'static str, f64)>,
}

fn word_at(s: &str, term: &str) -> Option<usize> {
    s.match_indices(term).find_map(|(i, _)| {
        let before = s[..i].chars().next_back();
        let after = s[i + term.len()..].chars().next();
        let joined = |a: Option<char>, b: Option<char>| {
            a.is_some_and(|c| c.is_ascii_alphabetic()) && b.is_some_and(|c| c.is_ascii_alphabetic())
        };
        (!joined(before, term.chars().next()) && !joined(term.chars().next_back(), after))
            .then_some(i)
    })
}

fn first(s: &str, terms: &[&str]) -> Option<usize> {
    terms.iter().filter_map(|term| word_at(s, term)).min()
}

fn control_spec(id: &str) -> Option<&'static ControlSpec> {
    static CONTROLS: std::sync::OnceLock<Vec<ControlSpec>> = std::sync::OnceLock::new();
    CONTROLS
        .get_or_init(control_catalog)
        .iter()
        .find(|spec| spec.id == id)
}

fn matches_id(ids: &[&str], id: &str) -> bool {
    ids.iter()
        .any(|key| *key == id || (key.ends_with('.') && id.starts_with(key)))
}

impl EditScope {
    pub(crate) fn parse(req: &AiPlanRequest) -> Self {
        let s = req
            .prompt
            .to_lowercase()
            .replace('’', "'")
            .replace('−', "-")
            // Match named effects before the broader film and highlights locks.
            .replace("胶片光晕", "暖色光晕")
            .replace("高光柔光", "bloom")
            .replace("film.halation", "halation")
            .replace("film.bloom", "bloom")
            .replace("film halation", "halation")
            .replace("film bloom", "bloom")
            .replace(". ", "。");
        let mut scope = Self { exif_requested: word_at(&s, "exif").is_some(), ..Self::default() };
        if req.reference.is_some() {
            scope.exif_requested = false;
            scope.reference = true;
        }
        let mut exclusive_clause = None;
        let mut carry_lock = false;
        for clause in s.split(['。', '，', ',', ';', '；', '\n', '!', '！', '?', '？']) {
            let clause = clause.trim();
            let only = first(clause, ONLY).filter(|i| !clause[..*i].ends_with("not "));
            let list_tail = clause
                .trim_start_matches("and ")
                .trim_start_matches('和')
                .trim();
            let continued =
                carry_lock && FIELDS.iter().any(|(names, _)| names.contains(&list_tail));
            carry_lock = false;
            let lock = first(clause, LOCK);
            let suffix_lock = first(clause, SUFFIX_LOCK);
            if !continued && only.is_none() && lock.is_none() && suffix_lock.is_none() {
                continue;
            }
            for &(aliases, ids) in FIELDS {
                let Some(pos) = first(clause, aliases) else {
                    continue;
                };
                // "Preserve shadow detail" is a visual request. It does not lock
                // the shadows slider. Likewise vibrance contains 饱和度 in Chinese.
                // "Only adjust local exposure" must not unlock global exposure.
                if (matches!(ids, ["light.exposure"] | ["color.saturation"] | ["wb.kelvin", "color.warmth"])
                    && first(&clause[..pos], &["local", "layer", "局部", "图层", "径向", "渐变"]).is_some())
                    || (ids == ["light.shadows"] && clause[pos..].starts_with("阴影细节"))
                    || (ids == ["color.saturation"] && clause[..pos].ends_with("自然"))
                {
                    continue;
                }
                let is_lock = lock
                    .is_some_and(|i| i < pos && only.is_none_or(|o| i > o || o > pos))
                    || suffix_lock.is_some_and(|i| pos < i && only.is_none_or(|o| o > pos));
                if is_lock || continued {
                    carry_lock = true;
                    scope.locked.extend_from_slice(ids);
                } else if only
                    .is_some_and(|i| i < pos || clause[i..].trim_end_matches('.') == "only")
                {
                    scope.only.extend_from_slice(ids);
                    exclusive_clause = Some(clause);
                }
            }
        }
        scope.only.retain(|id| {
            control_spec(id).is_none_or(|c| req.classification.allows(c.applicability))
        });
        scope.only.sort_unstable();
        scope.only.dedup();
        if let ([id], Some(clause)) = (scope.only.as_slice(), exclusive_clause)
            && scope.allows(id)
            && let Some(target) = numeric_target(req, id, clause)
        {
            scope.exact = Some((id, target));
        }
        scope
    }

    pub(crate) fn allows(&self, id: &str) -> bool {
        (id != "metadata.exif" || self.exif_requested)
            && !(self.reference && matches_id(&["geometry.", "lens.", "frame.", "repair.", "look.mask"], id))
            && (self.only.is_empty() || matches_id(&self.only, id))
            && !matches_id(&self.locked, id)
    }

    pub(crate) fn enforce(&self, ops: &mut Vec<EditOperation>, zh: bool) -> Option<String> {
        let original_count = ops.len();
        if self.reference || !self.only.is_empty() || !self.locked.is_empty() {
            ops.retain(|op| self.allows(op.control_id()));
        }
        if self.only.is_empty() && self.locked.is_empty() && original_count == ops.len() {
            return None;
        }
        if let Some((id, target)) = self.exact {
            ops.clear();
            ops.push(EditOperation::Set {
                id: id.into(),
                value: serde_json::json!(target),
                reason: Some(if zh {
                    format!("按指定数值将 {id} 设为 {target}")
                } else {
                    format!("Set {id} to the requested target {target}")
                }),
            });
        }
        Some(
            if ops.is_empty() {
                if zh {
                    "指定范围内没有可用操作，保留当前配方"
                } else {
                    "No edits in the permitted scope. The recipe is unchanged"
                }
            } else if zh {
                "已按指令限制可修改的参数"
            } else {
                "Restricted edits to the requested controls"
            }
            .into(),
        )
    }
}

fn numeric_target(req: &AiPlanRequest, id: &str, clause: &str) -> Option<f64> {
    let ControlValue::Number(base) = req.current_recipe.get(id)? else {
        return None;
    };
    let spec = control_spec(id)?;
    if spec.kind != lumasway_contract::ControlValueKind::Number {
        return None;
    }
    let mut numbers = clause
        .split(|c: char| !c.is_ascii_digit() && !matches!(c, '.' | '+' | '-'))
        .filter(|part| part.bytes().any(|b| b.is_ascii_digit()));
    let literal = numbers.next()?;
    if numbers.next().is_some() || clause.contains('/') {
        return None;
    }
    let value = literal.parse::<f64>().ok()?;
    let absolute = first(
        clause,
        &["to", "set", "设为", "调到", "调整为", "改为", "至"],
    )
    .is_some()
        && !clause.contains(" by ");
    let decrease = first(
        clause,
        &[
            "lower", "reduce", "decrease", "降低", "减少", "调低", "减小",
        ],
    )
    .is_some();
    let relative = literal.starts_with(['+', '-'])
        || first(
            clause,
            &[
                "by", "raise", "increase", "lift", "提高", "增加", "提升", "调高", "加",
            ],
        )
        .is_some();
    let result = if absolute {
        value
    } else if decrease {
        base - value.abs()
    } else if relative {
        base + value
    } else {
        return None;
    };
    result
        .is_finite()
        .then_some(result.clamp(spec.min?, spec.max?))
}
