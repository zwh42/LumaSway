//! 1D lookup table (`Lut1`) supporting `MonotoneCurve` sampling and composition.

use serde::{Deserialize, Serialize};

pub const MAX_LUT: usize = 4096;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Lut1 {
    pub v: Vec<f32>,
}

impl Lut1 {
    pub fn identity(n: usize) -> Self {
        let n = n.clamp(2, MAX_LUT);
        Self {
            v: (0..n).map(|i| i as f32 / (n - 1) as f32).collect(),
        }
    }

    pub fn from_fn(n: usize, f: impl Fn(f32) -> f32) -> Self {
        let n = n.clamp(2, MAX_LUT);
        Self {
            v: (0..n).map(|i| f(i as f32 / (n - 1) as f32)).collect(),
        }
    }

    pub fn eval(&self, x: f32) -> f32 {
        let x = x.clamp(0.0, 1.0);
        match self.v.len() {
            0 => x,
            1 => self.v[0],
            n => {
                let pos = x * (n - 1) as f32;
                let idx = (pos.floor() as usize).min(n - 2);
                let frac = pos - idx as f32;
                self.v[idx] + (self.v[idx + 1] - self.v[idx]) * frac
            }
        }
    }

    pub fn is_identity(&self) -> bool {
        if self.v.len() < 2 {
            return true;
        }
        let denom = (self.v.len() - 1) as f32;
        self.v
            .iter()
            .enumerate()
            .all(|(i, &val)| (val - i as f32 / denom).abs() < 1e-5)
    }

    pub fn compose_len(&self, other: &Self, n: usize) -> Self {
        Self::from_fn(n, |x| other.eval(self.eval(x)))
    }

    pub fn resample(&self, n: usize) -> Self {
        Self::from_fn(n, |x| self.eval(x))
    }
}
