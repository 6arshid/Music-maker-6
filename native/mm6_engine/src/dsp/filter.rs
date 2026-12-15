//! Equalizer and utility filters.
//!
//! `EqSvf` is a linear trapezoidal state-variable filter (A. Simper's
//! "SVF linear trap optimised 2" formulation): one structure gives every
//! EQ shape, and it stays stable and click-free while its frequency, gain
//! and Q move, which matters for automation and sweeps.

use std::f32::consts::PI;

use super::sanitize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum EqType {
    #[default]
    Bell,
    LowShelf,
    HighShelf,
    LowPass,
    HighPass,
    BandPass,
    Notch,
    AllPass,
}

/// Coefficients of one SVF section. `g` and `k` are kept so the response
/// can be evaluated (see `magnitude`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SvfCoefs {
    pub g: f32,
    pub k: f32,
    a1: f32,
    a2: f32,
    a3: f32,
    pub m0: f32,
    pub m1: f32,
    pub m2: f32,
}

impl Default for SvfCoefs {
    /// A pass-through section.
    fn default() -> Self {
        Self::new(EqType::Bell, 1000.0, 0.707, 0.0, 48_000.0)
    }
}

impl SvfCoefs {
    /// `q` > 0; `gain_db` only matters for bell and shelves.
    pub fn new(ty: EqType, freq: f32, q: f32, gain_db: f32, sr: f32) -> Self {
        let f = freq.clamp(5.0, sr * 0.49);
        let q = q.max(0.025);
        let base = (PI * f / sr).tan();
        let a = 10f32.powf(gain_db / 40.0);
        let (g, k, m0, m1, m2) = match ty {
            EqType::Bell => {
                let k = 1.0 / (q * a);
                (base, k, 1.0, k * (a * a - 1.0), 0.0)
            }
            EqType::LowShelf => {
                let k = 1.0 / q;
                (base / a.sqrt(), k, 1.0, k * (a - 1.0), a * a - 1.0)
            }
            EqType::HighShelf => {
                let k = 1.0 / q;
                (base * a.sqrt(), k, a * a, k * (1.0 - a) * a, 1.0 - a * a)
            }
            EqType::LowPass => (base, 1.0 / q, 0.0, 0.0, 1.0),
            EqType::HighPass => {
                let k = 1.0 / q;
                (base, k, 1.0, -k, -1.0)
            }
            // Unity gain at the centre frequency.
            EqType::BandPass => {
                let k = 1.0 / q;
                (base, k, 0.0, k, 0.0)
            }
            EqType::Notch => {
                let k = 1.0 / q;
                (base, k, 1.0, -k, 0.0)
            }
            EqType::AllPass => {
                let k = 1.0 / q;
                (base, k, 1.0, -2.0 * k, 0.0)
            }
        };
        let a1 = 1.0 / (1.0 + g * (g + k));
        let a2 = g * a1;
        let a3 = g * a2;
        Self { g, k, a1, a2, a3, m0, m1, m2 }
    }

    /// Magnitude response at `freq` (exact for the digital filter: the
    /// trapezoidal SVF is the bilinear transform of its analog prototype).
    pub fn magnitude(&self, freq: f32, sr: f32) -> f32 {
        let w = (PI * freq.clamp(0.0, sr * 0.4999) / sr).tan() / self.g;
        // H(jw) = m0 + m1·jw·D⁻¹ + m2·D⁻¹ with D = 1 − w² + j·k·w.
        let (dr, di) = (1.0 - w * w, self.k * w);
        let den = dr * dr + di * di;
        // jw / D and 1 / D.
        let (br, bi) = ((w * di) / den, (w * dr) / den);
        let (lr, li) = (dr / den, -di / den);
        let re = self.m0 + self.m1 * br + self.m2 * lr;
        let im = self.m1 * bi + self.m2 * li;
        (re * re + im * im).sqrt()
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct EqSvf {
    ic1: f32,
    ic2: f32,
}

impl EqSvf {
    pub fn reset(&mut self) {
        self.ic1 = 0.0;
        self.ic2 = 0.0;
    }

    #[inline]
    pub fn process(&mut self, c: &SvfCoefs, v0: f32) -> f32 {
        let v3 = v0 - self.ic2;
        let v1 = c.a1 * self.ic1 + c.a2 * v3;
        let v2 = self.ic2 + c.a2 * self.ic1 + c.a3 * v3;
        self.ic1 = sanitize(2.0 * v1 - self.ic1);
        self.ic2 = sanitize(2.0 * v2 - self.ic2);
        c.m0 * v0 + c.m1 * v1 + c.m2 * v2
    }
}

/// Butterworth section Qs for cascades of 1–4 second-order sections
/// (12, 24, 36, 48 dB per octave).
pub fn butterworth_qs(sections: usize) -> &'static [f32] {
    match sections {
        0 | 1 => &[0.707_106_77],
        2 => &[0.541_196_1, 1.306_563],
        3 => &[0.517_638_1, 0.707_106_77, 1.931_851_6],
        _ => &[0.509_795_6, 0.601_344_9, 0.899_976_2, 2.562_915_4],
    }
}

/// One-pole low-pass (6 dB/oct), also used as a parameter smoother.
#[derive(Clone, Copy, Debug)]
pub struct OnePole {
    a: f32,
    z: f32,
}

impl Default for OnePole {
    fn default() -> Self {
        Self { a: 1.0, z: 0.0 }
    }
}

impl OnePole {
    pub fn set(&mut self, freq: f32, sr: f32) {
        let f = freq.clamp(1.0, sr * 0.49);
        self.a = 1.0 - (-2.0 * PI * f / sr).exp();
    }

    pub fn reset(&mut self) {
        self.z = 0.0;
    }

    #[inline]
    pub fn lowpass(&mut self, x: f32) -> f32 {
        self.z = sanitize(self.z + self.a * (x - self.z));
        self.z
    }

    #[inline]
    pub fn highpass(&mut self, x: f32) -> f32 {
        x - self.lowpass(x)
    }
}

/// Removes DC (one-pole high-pass at a few Hz).
#[derive(Clone, Copy, Debug, Default)]
pub struct DcBlocker {
    x1: f32,
    y1: f32,
    r: f32,
}

impl DcBlocker {
    pub fn new(sr: f32) -> Self {
        Self { x1: 0.0, y1: 0.0, r: (-2.0 * PI * 8.0 / sr).exp() }
    }

    pub fn reset(&mut self) {
        self.x1 = 0.0;
        self.y1 = 0.0;
    }

    #[inline]
    pub fn process(&mut self, x: f32) -> f32 {
        let y = sanitize(x - self.x1 + self.r * self.y1);
        self.x1 = x;
        self.y1 = y;
        y
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    pub const SR: f32 = 48_000.0;

    /// Steady-state gain (dB) of `f` for a sine at `freq`.
    pub fn gain_db(mut f: impl FnMut(f32) -> f32, freq: f32) -> f32 {
        let n = (SR * 0.4) as usize;
        let (mut si, mut so) = (0.0f64, 0.0f64);
        for i in 0..n {
            let x = (2.0 * PI * freq * i as f32 / SR).sin();
            let y = f(x);
            if i > n / 2 {
                si += (x * x) as f64;
                so += (y * y) as f64;
            }
        }
        (10.0 * (so / si).log10()) as f32
    }

    fn svf_db(ty: EqType, fc: f32, q: f32, g: f32, freq: f32) -> f32 {
        let c = SvfCoefs::new(ty, fc, q, g, SR);
        let mut s = EqSvf::default();
        gain_db(|x| s.process(&c, x), freq)
    }

    #[test]
    fn bell_boosts_at_centre_only() {
        assert!((svf_db(EqType::Bell, 1000.0, 1.0, 6.0, 1000.0) - 6.0).abs() < 0.2);
        assert!(svf_db(EqType::Bell, 1000.0, 1.0, 6.0, 100.0).abs() < 0.5);
        assert!(svf_db(EqType::Bell, 1000.0, 1.0, 6.0, 10_000.0).abs() < 0.5);
        assert!((svf_db(EqType::Bell, 1000.0, 1.0, -12.0, 1000.0) + 12.0).abs() < 0.3);
    }

    #[test]
    fn shelves_reach_their_gain() {
        assert!((svf_db(EqType::LowShelf, 200.0, 0.707, 6.0, 30.0) - 6.0).abs() < 0.3);
        assert!(svf_db(EqType::LowShelf, 200.0, 0.707, 6.0, 5000.0).abs() < 0.3);
        assert!((svf_db(EqType::HighShelf, 5000.0, 0.707, -6.0, 18_000.0) + 6.0).abs() < 0.4);
        assert!(svf_db(EqType::HighShelf, 5000.0, 0.707, -6.0, 200.0).abs() < 0.3);
    }

    #[test]
    fn cuts_and_notch() {
        assert!(svf_db(EqType::HighPass, 100.0, 0.707, 0.0, 10.0) < -30.0);
        assert!(svf_db(EqType::HighPass, 100.0, 0.707, 0.0, 2000.0).abs() < 0.2);
        assert!(svf_db(EqType::LowPass, 1000.0, 0.707, 0.0, 10_000.0) < -36.0);
        assert!(svf_db(EqType::Notch, 1000.0, 2.0, 0.0, 1000.0) < -30.0);
        assert!((svf_db(EqType::BandPass, 1000.0, 2.0, 0.0, 1000.0)).abs() < 0.3);
        assert!(svf_db(EqType::AllPass, 1000.0, 0.707, 0.0, 3000.0).abs() < 0.1);
    }

    #[test]
    fn magnitude_matches_measurement() {
        for (ty, g) in [(EqType::Bell, 9.0), (EqType::LowShelf, -6.0), (EqType::HighShelf, 4.0), (EqType::HighPass, 0.0)] {
            let c = SvfCoefs::new(ty, 800.0, 1.2, g, SR);
            for f in [60.0, 400.0, 800.0, 3000.0, 12_000.0] {
                let predicted = 20.0 * c.magnitude(f, SR).log10();
                let measured = svf_db(ty, 800.0, 1.2, g, f);
                assert!((predicted - measured).abs() < 0.3, "{ty:?} at {f}: {predicted} vs {measured}");
            }
        }
    }

    #[test]
    fn one_pole_and_dc_blocker() {
        let mut lp = OnePole::default();
        lp.set(1000.0, SR);
        assert!((gain_db(|x| lp.lowpass(x), 1000.0) + 3.0).abs() < 0.6);
        let mut dc = DcBlocker::new(SR);
        let mut y = 0.0;
        for _ in 0..48_000 {
            y = dc.process(1.0);
        }
        assert!(y.abs() < 1e-3);
    }
}
