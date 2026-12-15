//! 2× oversampling with a linear-phase halfband FIR (Kaiser-windowed
//! sinc), for nonlinear effects whose harmonics would otherwise alias.

const TAPS: usize = 47;
const CENTER: usize = TAPS / 2;
const HIST: usize = 64;

/// Base-rate samples of delay the up/down pair adds (dry paths are
/// delayed by this much to stay aligned).
pub const LATENCY: usize = CENTER;

fn bessel_i0(x: f64) -> f64 {
    let mut sum = 1.0;
    let mut term = 1.0;
    let q = x * x / 4.0;
    for k in 1..50 {
        term *= q / (k * k) as f64;
        sum += term;
        if term < 1e-12 * sum {
            break;
        }
    }
    sum
}

fn halfband_taps() -> [f32; TAPS] {
    let beta = 7.0;
    let mut h = [0.0f32; TAPS];
    for (i, t) in h.iter_mut().enumerate() {
        let n = i as f64 - CENTER as f64;
        let sinc = if n == 0.0 {
            0.5
        } else if (i + CENTER).is_multiple_of(2) {
            // Every other tap of a halfband filter is exactly zero.
            0.0
        } else {
            (std::f64::consts::PI * n / 2.0).sin() / (std::f64::consts::PI * n)
        };
        let r = n / CENTER as f64;
        let w = bessel_i0(beta * (1.0 - r * r).max(0.0).sqrt()) / bessel_i0(beta);
        *t = (sinc * w) as f32;
    }
    h
}

/// One channel of 2× up- and downsampling.
#[derive(Clone, Debug)]
pub struct Oversampler2x {
    taps: [f32; TAPS],
    up: [f32; HIST],
    up_pos: usize,
    down: [f32; HIST],
    down_pos: usize,
}

impl Default for Oversampler2x {
    fn default() -> Self {
        Self { taps: halfband_taps(), up: [0.0; HIST], up_pos: 0, down: [0.0; HIST], down_pos: 0 }
    }
}

impl Oversampler2x {
    pub fn reset(&mut self) {
        self.up = [0.0; HIST];
        self.down = [0.0; HIST];
    }

    /// One base-rate sample in, two high-rate samples out (in time order).
    #[inline]
    pub fn upsample(&mut self, x: f32) -> [f32; 2] {
        self.up_pos = (self.up_pos + 1) & (HIST - 1);
        self.up[self.up_pos] = x;
        // Zero-stuffed input: the even output sees the odd-offset taps,
        // the odd output only the centre tap.
        let mut even = 0.0;
        let mut i = 0;
        while i < TAPS {
            let k = i / 2;
            even += self.taps[i] * self.up[self.up_pos.wrapping_sub(k) & (HIST - 1)];
            i += 2;
        }
        let odd = self.up[self.up_pos.wrapping_sub(CENTER / 2) & (HIST - 1)];
        [2.0 * even, odd]
    }

    /// Two high-rate samples in, one base-rate sample out.
    #[inline]
    pub fn downsample(&mut self, v: [f32; 2]) -> f32 {
        // Decimate at the even (first) sample so the round trip delay is
        // a whole number of base-rate samples.
        self.down_pos = (self.down_pos + 1) & (HIST - 1);
        self.down[self.down_pos] = v[0];
        let mut acc = 0.0;
        let mut i = 0;
        while i < TAPS {
            acc += self.taps[i] * self.down[self.down_pos.wrapping_sub(i) & (HIST - 1)];
            i += 2;
        }
        acc += self.taps[CENTER] * self.down[self.down_pos.wrapping_sub(CENTER) & (HIST - 1)];
        self.down_pos = (self.down_pos + 1) & (HIST - 1);
        self.down[self.down_pos] = v[1];
        acc
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    #[test]
    fn taps_are_a_halfband() {
        let h = halfband_taps();
        assert_eq!(h[CENTER], 0.5);
        for (i, t) in h.iter().enumerate() {
            if i != CENTER && (i as i32 - CENTER as i32) % 2 == 0 {
                assert_eq!(*t, 0.0);
            }
        }
        let dc: f32 = h.iter().sum();
        assert!((dc - 1.0).abs() < 1e-3, "dc gain {dc}");
    }

    fn round_trip_gain(freq: f32) -> f32 {
        let mut o = Oversampler2x::default();
        let sr = 48_000.0;
        let (mut si, mut so) = (0.0f64, 0.0f64);
        for i in 0..20_000 {
            let x = (TAU * freq * i as f32 / sr).sin();
            let up = o.upsample(x);
            let y = o.downsample(up);
            if i > 1000 {
                si += (x * x) as f64;
                so += (y * y) as f64;
            }
        }
        (10.0 * (so / si).log10()) as f32
    }

    #[test]
    fn passband_is_flat() {
        for f in [100.0, 1000.0, 8000.0, 15_000.0] {
            assert!(round_trip_gain(f).abs() < 0.2, "{f} Hz: {}", round_trip_gain(f));
        }
    }

    #[test]
    fn round_trip_delay_matches_latency() {
        let mut o = Oversampler2x::default();
        let mut out = Vec::new();
        for i in 0..64 {
            let x = if i == 0 { 1.0 } else { 0.0 };
            let up = o.upsample(x);
            out.push(o.downsample(up));
        }
        let peak = out.iter().enumerate().max_by(|a, b| a.1.abs().total_cmp(&b.1.abs())).unwrap().0;
        assert_eq!(peak, LATENCY);
    }

    #[test]
    fn high_rate_content_above_nyquist_is_rejected() {
        // A 30 kHz tone at 96 kHz must not fold back into the 48 kHz output.
        let mut o = Oversampler2x::default();
        let (mut so, mut n) = (0.0f64, 0);
        for i in 0..20_000 {
            let a = (TAU * 30_000.0 * (2 * i) as f32 / 96_000.0).sin();
            let b = (TAU * 30_000.0 * (2 * i + 1) as f32 / 96_000.0).sin();
            let y = o.downsample([a, b]);
            if i > 1000 {
                so += (y * y) as f64;
                n += 1;
            }
        }
        let db = 10.0 * (so / n as f64 / 0.5).log10();
        assert!(db < -50.0, "alias {db} dB");
    }
}
