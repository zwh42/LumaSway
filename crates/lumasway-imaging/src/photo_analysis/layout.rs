//! Spatial evidence on the oriented, rendered frame. Palette weights are saliency
//! weighted, so they cannot be reused as area measurements.
use super::{ACCENT_CHROMA_MIN, EditRecipe, LocalizedText};
use lumasway_contract::EditOperation;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Accent {
    pub center: [f32; 2],
    pub area_ratio: f32,
    pub hue_degrees: u16,
    pub touches_border: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Advice {
    pub intent: String,
    pub evidence: String,
    pub edit: LocalizedText,
    pub next_shot: LocalizedText,
    pub operation: Option<EditOperation>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ColorLayout {
    pub version: u8,
    pub warm_ratio: f32,
    pub cool_ratio: f32,
    pub warm_grid: [f32; 9],
    pub cool_grid: [f32; 9],
    pub border_bright_ratio: f32,
    pub interior_bright_ratio: f32,
    pub accents: Vec<Accent>,
    pub advice: Vec<Advice>,
}

pub(super) struct LayoutMeter {
    w: usize,
    h: usize,
    hues: Vec<u8>,
    cells: [[usize; 3]; 9],
    zones: [[usize; 2]; 2],
}

impl LayoutMeter {
    pub fn new(w: usize, h: usize) -> Self {
        Self {
            w,
            h,
            hues: vec![0; w * h],
            cells: [[0; 3]; 9],
            zones: [[0; 2]; 2],
        }
    }

    pub fn add(&mut self, i: usize, luma: u8, hue: f32, ok: [f64; 3]) {
        let (x, y) = (i % self.w, i / self.w);
        let cell = &mut self.cells[(y * 3 / self.h) * 3 + x * 3 / self.w];
        cell[0] += 1;
        if ok[2] >= 0.03 {
            cell[1] += 1
        }
        if ok[2] <= -0.03 {
            cell[2] += 1
        }
        let border = near_edge(x, self.w) || near_edge(y, self.h);
        let zone = &mut self.zones[usize::from(border)];
        zone[0] += 1;
        zone[1] += usize::from(luma >= 217);
        if (0.15..=0.95).contains(&ok[0])
            && ok[1] * ok[1] + ok[2] * ok[2] >= ACCENT_CHROMA_MIN.powi(2)
        {
            self.hues[i] = 1 + (((hue + 15.0) / 30.0) as u8 % 12);
        }
    }

    // Four-connected components avoid placing the centroid of two isolated
    // patches in empty space. Reuse the hue plane as the visited bitmap.
    fn accents(&mut self) -> Vec<Accent> {
        let (w, h) = (self.w, self.h);
        let mut found = Vec::new();
        let mut stack = Vec::new();
        for start in 0..self.hues.len() {
            let bin = std::mem::take(&mut self.hues[start]);
            if bin == 0 {
                continue;
            }
            stack.push(start);
            let (mut sx, mut sy, mut count) = (0usize, 0usize, 0usize);
            let mut border = false;
            while let Some(i) = stack.pop() {
                let (x, y) = (i % w, i / w);
                sx += x;
                sy += y;
                count += 1;
                border |= near_edge(x, w) || near_edge(y, h);
                let mut visit = |j| {
                    if self.hues[j] == bin {
                        self.hues[j] = 0;
                        stack.push(j)
                    }
                };
                if x > 0 {
                    visit(i - 1)
                }
                if x + 1 < w {
                    visit(i + 1)
                }
                if y > 0 {
                    visit(i - w)
                }
                if y + 1 < h {
                    visit(i + w)
                }
            }
            let area_ratio = count as f32 / (w * h) as f32;
            if count >= 8 && (0.001..=0.05).contains(&area_ratio) {
                found.push(Accent {
                    area_ratio,
                    center: [
                        (sx as f32 / count as f32 + 0.5) / w as f32,
                        (sy as f32 / count as f32 + 0.5) / h as f32,
                    ],
                    hue_degrees: u16::from(bin - 1) * 30,
                    touches_border: border,
                });
            }
        }
        found.sort_by(|a, b| b.area_ratio.total_cmp(&a.area_ratio));
        found.truncate(3);
        found
    }

    pub fn finish(mut self) -> Option<ColorLayout> {
        if self.w.min(self.h) < 16 {
            return None;
        }
        let ratio = |a: usize, b: usize| a as f32 / b.max(1) as f32;
        let share = |i: usize| ratio(self.cells.iter().map(|c| c[i]).sum(), self.w * self.h);
        Some(ColorLayout {
            version: 1,
            warm_ratio: share(1),
            cool_ratio: share(2),
            warm_grid: self.cells.map(|c| ratio(c[1], c[0])),
            cool_grid: self.cells.map(|c| ratio(c[2], c[0])),
            border_bright_ratio: ratio(self.zones[1][1], self.zones[1][0]),
            interior_bright_ratio: ratio(self.zones[0][1], self.zones[0][0]),
            accents: self.accents(),
            advice: vec![],
        })
    }
}

fn near_edge(x: usize, n: usize) -> bool {
    (x.min(n - 1 - x) * 2 + 1) * 5 < n
}

impl ColorLayout {
    // Only propose absolute settings when the rendered recipe is known.
    pub(super) fn advise(&mut self, recipe: &EditRecipe) {
        let bright = self.border_bright_ratio >= 0.06
            && self.border_bright_ratio - self.interior_bright_ratio >= 0.04;
        let accent = self.accents.iter().any(|a| a.touches_border);
        if !bright && !accent && self.accents.is_empty() {
            return;
        }
        for intent in ["documentary", "minimal"] {
            let minimal = intent == "minimal";
            let (evidence, id, current, step, edit, shot) = if bright {
                (
                    "borderBrightRatio",
                    "light.highlights",
                    recipe.light_highlights,
                    if minimal { 16. } else { 8. },
                    LocalizedText::new(
                        "Compare softer highlights across the frame. Keep the original if the bright edge matters.",
                        "试着压低全图高光。如果边缘亮光有意保留，就放弃这次调整。",
                    ),
                    LocalizedText::new(
                        "Move a step sideways and check whether the bright edge leaves the frame.",
                        "下次左右移动一步，观察边缘亮块能否移出画面。",
                    ),
                )
            } else {
                (
                    if accent {
                        "accents.touchesBorder"
                    } else {
                        "accents.areaRatio"
                    },
                    "color.saturation",
                    recipe.color_saturation,
                    if minimal { 10. } else { 4. },
                    LocalizedText::new(
                        "Compare a quieter palette. Check whether small patches lose separation.",
                        "试着降低全图饱和度，对比小色块是否仍能和背景分开。",
                    ),
                    if accent {
                        LocalizedText::new(
                            "Leave more room around the patch near the edge.",
                            "下次给靠近边缘的色块多留一点空间。",
                        )
                    } else {
                        LocalizedText::new(
                            "Change camera height to try a simpler backdrop behind the color.",
                            "下次改变机位高度，试着给小色块找更简洁的背景。",
                        )
                    },
                )
            };
            self.advice.push(Advice {
                intent: intent.into(),
                evidence: evidence.into(),
                operation: (current > -60.).then(|| EditOperation::Set {
                    id: id.into(),
                    value: (current - step).round().into(),
                    reason: Some(format!("{intent} · {evidence}")),
                }),
                edit,
                next_shot: shot,
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{RenderedImage, analyze_rendered_photo};
    use lumasway_color::TargetColorSpace;
    use lumasway_contract::InputClassification;

    fn card(left: usize, white_edge: bool) -> ColorLayout {
        let pixels = (0..10000)
            .map(|i| {
                let (x, y) = (i % 100, i / 100);
                if (left..left + 10).contains(&x) && (20..30).contains(&y) {
                    [1., 0.4, 0.0]
                } else if white_edge && x >= 95 {
                    [1.; 3]
                } else {
                    [0.1, 0.24, 0.68]
                }
            })
            .collect();
        let frame = RenderedImage {
            width: 100,
            height: 100,
            pixels,
            target_color_space: TargetColorSpace::Srgb,
        };
        analyze_rendered_photo(&frame, InputClassification::Raster, "card")
            .unwrap()
            .composition
            .color_layout
            .unwrap()
    }

    #[test]
    fn equal_areas_track_position_and_border_independently_of_saliency() {
        let mut a = card(0, false);
        let b = card(60, false);
        assert_eq!(a.accents.len(), 1);
        assert_eq!(a.accents[0].center, [0.05, 0.25]);
        assert_eq!(b.accents[0].center, [0.65, 0.25]);
        assert_eq!(a.accents[0].area_ratio, 0.01);
        assert_eq!(a.warm_ratio, b.warm_ratio);
        assert_eq!(a.cool_ratio, 0.99);
        assert!(a.accents[0].touches_border && !b.accents[0].touches_border);
        assert!(a.advice.is_empty());
        a.advise(&EditRecipe::default());
        assert_eq!(a.advice[0].evidence, "accents.touchesBorder");
        assert_ne!(a.advice[0].operation, a.advice[1].operation);
        let mut edge = card(60, true);
        edge.advise(&EditRecipe {
            light_highlights: -75.,
            ..Default::default()
        });
        assert_eq!(edge.advice[0].evidence, "borderBrightRatio");
        assert!(edge.advice[0].operation.is_none());
    }

    #[test]
    fn tiny_or_neutral_frames_abstain() {
        assert!(LayoutMeter::new(15, 256).finish().is_none());
        let mut m = LayoutMeter::new(32, 32);
        for i in 0..1024 {
            m.add(i, 255, 0., [1., 0., 0.]);
        }
        let mut layout = m.finish().unwrap();
        layout.advise(&EditRecipe::default());
        assert!(layout.accents.is_empty() && layout.advice.is_empty());
        assert_eq!(layout.cool_ratio + layout.warm_ratio, 0.);
    }
}
