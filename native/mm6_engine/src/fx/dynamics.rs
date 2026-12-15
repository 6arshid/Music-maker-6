//! Shared pieces of the dynamics processors: the soft-knee gain computer,
//! a gain-reduction smoother and the sidechain key filter.

use crate::dsp::delay::time_coef;
use crate::dsp::filter::{EqSvf, EqType, SvfCoefs};

/// Level (linear) → dB with a −160 dB floor (cheap enough per sample).
#[inline]
pub fn level_db(x: f32) -> f32 {
    if x <= 1e-8 {
        -160.0
    } else {
        20.0 * x.log10()
    }
}

/// Gain change (dB, ≤ 0) of a compressor with soft knee `knee` dB for an
/// input at `x` dB (Giannoulis, Massberg & Reiss, 2012).
#[inline]
pub fn compress_db(x: f32, threshold: f32, ratio: f32, knee: f32) -> f32 {
    let slope = 1.0 / ratio.max(1.0) - 1.0;
    let over = x - threshold;
    if knee > 0.0 && 2.0 * over.abs() <= knee {
        let t = over + knee * 0.5;
        slope * t * t / (2.0 * knee)
    } else if over > 0.0 {
        slope * over
    } else {
        0.0
    }
}

/// Smooths a gain change in dB: `attack` toward more reduction, `release`
/// back toward none.
#[derive(Clone, Copy, Debug, Default)]
pub struct GainSmoother {
    pub db: f32,
    att: f32,
    rel: f32,
}

impl GainSmoother {
    pub fn set(&mut self, attack_ms: f32, release_ms: f32, sr: f32) {
        self.att = time_coef(attack_ms, sr);
        self.rel = time_coef(release_ms, sr);
    }

    pub fn reset(&mut self) {
        self.db = 0.0;
    }

    #[inline]
    pub fn process(&mut self, target_db: f32) -> f32 {
        let c = if target_db < self.db { self.att } else { self.rel };
        self.db = target_db + (self.db - target_db) * c;
        if self.db.abs() < 1e-6 {
            self.db = 0.0;
        }
        self.db
    }
}

/// High-pass on the detector input so low end does not drive the
/// gain reduction (bypassed at its lowest setting).
#[derive(Clone, Copy, Debug, Default)]
pub struct KeyFilter {
    c: SvfCoefs,
    l: EqSvf,
    r: EqSvf,
    on: bool,
}

impl KeyFilter {
    pub fn set_highpass(&mut self, freq: f32, sr: f32) {
        self.on = freq > 20.5;
        self.c = SvfCoefs::new(EqType::HighPass, freq, 0.707, 0.0, sr);
    }

    pub fn reset(&mut self) {
        self.l.reset();
        self.r.reset();
    }

    #[inline]
    pub fn process(&mut self, l: f32, r: f32) -> (f32, f32) {
        if self.on {
            (self.l.process(&self.c, l), self.r.process(&self.c, r))
        } else {
            (l, r)
        }
    }
}

/// Picks the detector input: the sidechain when the key is external and
/// something is routed to it, otherwise the signal itself.
#[inline]
pub fn key_source(external: bool, connected: bool) -> bool {
    external && connected
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hard_knee_curve() {
        assert_eq!(compress_db(-30.0, -20.0, 4.0, 0.0), 0.0);
        assert!((compress_db(-10.0, -20.0, 4.0, 0.0) + 7.5).abs() < 1e-5);
        assert!((compress_db(0.0, -20.0, 20.0, 0.0) + 19.0).abs() < 1e-4);
        assert_eq!(compress_db(10.0, -20.0, 1.0, 0.0), 0.0);
    }

    #[test]
    fn soft_knee_is_continuous() {
        let (t, r, k) = (-20.0, 4.0, 10.0);
        let e = 1e-4;
        let below = compress_db(t - k / 2.0 - e, t, r, k);
        let edge_lo = compress_db(t - k / 2.0 + e, t, r, k);
        assert!((below - edge_lo).abs() < 1e-3);
        let edge_hi = compress_db(t + k / 2.0 - e, t, r, k);
        let above = compress_db(t + k / 2.0 + e, t, r, k);
        assert!((edge_hi - above).abs() < 1e-3);
        assert!(compress_db(t, t, r, k) < 0.0, "knee starts compressing below the threshold");
    }

    #[test]
    fn smoother_attacks_then_releases() {
        let mut s = GainSmoother::default();
        s.set(1.0, 100.0, 48_000.0);
        for _ in 0..480 {
            s.process(-10.0);
        }
        assert!(s.db < -9.9);
        for _ in 0..480 {
            s.process(0.0);
        }
        assert!(s.db < -8.0 && s.db > -9.9, "{}", s.db);
    }
}
