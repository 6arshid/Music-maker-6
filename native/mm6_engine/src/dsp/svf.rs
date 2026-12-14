//! Zero-delay-feedback state-variable filter (trapezoidal integration,
//! after A. Simper). Stable under fast modulation of cutoff/resonance.

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum FilterMode {
    #[default]
    LowPass,
    HighPass,
    BandPass,
    Notch,
    /// Filter bypassed.
    Off,
}

impl FilterMode {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => Self::LowPass,
            2 => Self::HighPass,
            3 => Self::BandPass,
            4 => Self::Notch,
            _ => Self::Off,
        }
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Svf {
    ic1eq: f32,
    ic2eq: f32,
    a1: f32,
    a2: f32,
    a3: f32,
    k: f32,
    mode: FilterMode,
}

impl Svf {
    pub fn new() -> Self {
        let mut s = Self::default();
        s.set(FilterMode::Off, 1000.0, 0.0, 48000.0);
        s
    }

    /// `resonance` 0..1 (0 = Butterworth-ish Q 0.707, 1 = near self-oscillation).
    pub fn set(&mut self, mode: FilterMode, cutoff_hz: f32, resonance: f32, sample_rate: f32) {
        self.mode = mode;
        let nyq = sample_rate * 0.5;
        let fc = cutoff_hz.clamp(10.0, nyq * 0.98);
        let g = (std::f32::consts::PI * fc / sample_rate).tan();
        let q = std::f32::consts::FRAC_1_SQRT_2 + resonance.clamp(0.0, 1.0).powf(1.5) * 24.0;
        let k = 1.0 / q;
        self.k = k;
        self.a1 = 1.0 / (1.0 + g * (g + k));
        self.a2 = g * self.a1;
        self.a3 = g * self.a2;
    }

    pub fn reset(&mut self) {
        self.ic1eq = 0.0;
        self.ic2eq = 0.0;
    }

    #[inline]
    pub fn process(&mut self, v0: f32) -> f32 {
        if self.mode == FilterMode::Off {
            return v0;
        }
        let v3 = v0 - self.ic2eq;
        let v1 = self.a1 * self.ic1eq + self.a2 * v3;
        let v2 = self.ic2eq + self.a2 * self.ic1eq + self.a3 * v3;
        self.ic1eq = super::sanitize(2.0 * v1 - self.ic1eq);
        self.ic2eq = super::sanitize(2.0 * v2 - self.ic2eq);
        match self.mode {
            FilterMode::LowPass => v2,
            FilterMode::BandPass => v1,
            FilterMode::HighPass => v0 - self.k * v1 - v2,
            FilterMode::Notch => v0 - self.k * v1,
            FilterMode::Off => v0,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: f32 = 48000.0;

    /// Steady-state gain (dB) of the filter for a sine at `freq`.
    fn gain_db(mode: FilterMode, cutoff: f32, res: f32, freq: f32) -> f32 {
        let mut f = Svf::new();
        f.set(mode, cutoff, res, SR);
        let n = (SR * 0.5) as usize;
        let (mut sum_in, mut sum_out) = (0.0f64, 0.0f64);
        for i in 0..n {
            let x = (2.0 * std::f32::consts::PI * freq * i as f32 / SR).sin();
            let y = f.process(x);
            if i > n / 2 {
                sum_in += (x * x) as f64;
                sum_out += (y * y) as f64;
            }
        }
        (10.0 * (sum_out / sum_in).log10()) as f32
    }

    #[test]
    fn lowpass_response() {
        assert!(gain_db(FilterMode::LowPass, 1000.0, 0.0, 100.0).abs() < 0.2);
        let at_fc = gain_db(FilterMode::LowPass, 1000.0, 0.0, 1000.0);
        assert!((at_fc + 3.0).abs() < 0.5, "at cutoff: {at_fc}");
        // 12 dB/oct: one decade above ≈ −40 dB.
        assert!(gain_db(FilterMode::LowPass, 1000.0, 0.0, 10000.0) < -36.0);
    }

    #[test]
    fn highpass_response() {
        assert!(gain_db(FilterMode::HighPass, 1000.0, 0.0, 10000.0).abs() < 0.3);
        assert!(gain_db(FilterMode::HighPass, 1000.0, 0.0, 100.0) < -36.0);
    }

    #[test]
    fn bandpass_peaks_at_centre() {
        let c = gain_db(FilterMode::BandPass, 2000.0, 0.5, 2000.0);
        assert!(c > gain_db(FilterMode::BandPass, 2000.0, 0.5, 200.0) + 15.0);
        assert!(c > gain_db(FilterMode::BandPass, 2000.0, 0.5, 20000.0) + 10.0);
    }

    #[test]
    fn resonance_boosts_near_cutoff() {
        let flat = gain_db(FilterMode::LowPass, 1000.0, 0.0, 1000.0);
        let res = gain_db(FilterMode::LowPass, 1000.0, 0.9, 1000.0);
        assert!(res > flat + 12.0);
    }

    #[test]
    fn stable_and_finite_under_extreme_modulation() {
        let mut f = Svf::new();
        let mut seed = 1u32;
        for i in 0..200_000 {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            let noise = (seed >> 9) as f32 / (1u32 << 23) as f32 * 2.0 - 1.0;
            if i % 7 == 0 {
                let cutoff = 10.0 + (i % 997) as f32 * 30.0;
                f.set(FilterMode::from_u8((i % 4 + 1) as u8), cutoff, (i % 11) as f32 / 10.0, SR);
            }
            let y = f.process(noise * 4.0);
            assert!(y.is_finite(), "non-finite at {i}");
            assert!(y.abs() < 1e4);
        }
    }
}
