//! Editable export fields. Source EXIF, GPS and maker notes are never copied wholesale.
use super::ContractError;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct ExifFields(pub BTreeMap<String, String>);

impl ExifFields {
    pub fn validate(&self) -> Result<(), ContractError> {
        for (key, value) in &self.0 {
            let valid = match key.as_str() {
                "artist" | "copyright" | "description" | "make" | "model" | "lensModel" => {
                    !value.is_empty() && value.len() <= 2048 && !value.contains('\0')
                }
                "dateTimeOriginal" => valid_exif_date(value),
                "iso" => value.parse::<u32>().is_ok_and(|v| v > 0),
                "exposureTime" | "fNumber" | "focalLength" => positive_rational(value).is_some(),
                _ => false,
            };
            if !valid {
                return Err(ContractError::InvalidValue {
                    id: "metadata.exif".into(),
                    reason: format!("invalid EXIF field {key}"),
                });
            }
        }
        Ok(())
    }
}

/// Parse a positive EXIF RATIONAL exactly when written as a fraction, or to six decimal places.
pub fn positive_rational(text: &str) -> Option<(u32, u32)> {
    if let Some((n, d)) = text.split_once('/') {
        let (n, d) = (n.parse().ok()?, d.parse().ok()?);
        return (n > 0 && d > 0).then_some((n, d));
    }
    let value = text.parse::<f64>().ok()?;
    if !value.is_finite() || value <= 0.0 || value > f64::from(u32::MAX) {
        return None;
    }
    let d = (f64::from(u32::MAX) / value)
        .clamp(1.0, 1_000_000.0)
        .floor() as u32;
    let n = (value * f64::from(d)).round() as u32;
    (n > 0).then_some((n, d))
}

fn valid_exif_date(text: &str) -> bool {
    if text.len() != 19
        || !text.bytes().enumerate().all(|(i, b)| match i {
            4 | 7 | 13 | 16 => b == b':',
            10 => b == b' ',
            _ => b.is_ascii_digit(),
        })
    {
        return false;
    }
    let n = |start, end| text[start..end].parse::<u32>().unwrap_or(0);
    let year = n(0, 4);
    let days = match n(5, 7) {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) => 29,
        2 => 28,
        _ => 0,
    };
    year > 0 && (1..=days).contains(&n(8, 10)) && n(11, 13) < 24 && n(14, 16) < 60 && n(17, 19) < 60
}
