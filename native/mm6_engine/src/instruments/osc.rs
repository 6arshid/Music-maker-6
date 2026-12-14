//! Band-limited oscillators, LFOs and a fast sine table. Real-time safe.

use std::f32::consts::TAU;
use std::sync::LazyLock;

pub const WAVE_SINE: u8 = 0;
pub const WAVE_SAW: u8 = 1;
pub const WAVE_SQUARE: u8 = 2;
pub const WAVE_TRIANGLE: u8 = 3;
pub const WAVE_NOISE: u8 = 4;
/// LFO only: sample & hold.
pub const WAVE_SAMPLE_HOLD: u8 = 5;

const TABLE: usize = 4096;
static SINE: LazyLock<Box<[f32; TABLE + 1]>> = LazyLock::new(|| {
    let mut t = Box::new([0.0f32; TABLE + 1]);
    for (i, v) in t.iter_mut().enumerate() {
        *v = (i as f64 / TABLE as f64 * std::f64::consts::TAU).sin() as f32;
    }
    t
});

/// Forces the sine table to be built (call off the audio thread).
pub fn warm_up() {
    LazyLock::force(&SINE);
}

/// sin(2π·phase) for any phase (cycles), via an interpolated table.
#[inline]
pub fn sin_cycles(phase: f32) -> f32 {
    let p = phase - phase.floor();
    let x = p * TABLE as f32;
    let i = x as usize;
    let f = x - i as f32;
    let t = &**SINE;
    let a = t[i.min(TABLE)];
    let b = t[(i + 1).min(TABLE)];
    a + (b - a) * f
}

/// PolyBLEP residual for a discontinuity at phase 0 (t, dt in cycles).
#[inline]
fn blep(t: f32, dt: f32) -> f32 {
    if t < dt {
        let x = t / dt;
        x + x - x * x - 1.0
    } else if t > 1.0 - dt {
        let x = (t - 1.0) / dt;
        x * x + x + x + 1.0
    } else {
        0.0
    }
}

/// One sample of `wave` at phase `t` (0..1) with increment `dt`.
#[inline]
pub fn osc_sample(wave: u8, t: f32, dt: f32, pw: f32, noise: &mut u32) -> f32 {
    match wave {
        WAVE_SAW => 2.0 * t - 1.0 - blep(t, dt),
        WAVE_SQUARE => {
            let pw = pw.clamp(0.05, 0.95);
            let naive = if t < pw { 1.0 } else { -1.0 };
            let mut t2 = t + 1.0 - pw;
            if t2 >= 1.0 {
                t2 -= 1.0;
            }
            naive + blep(t, dt) - blep(t2, dt)
        }
        WAVE_TRIANGLE => 1.0 - 4.0 * (t - 0.5).abs(),
        WAVE_NOISE => white(noise),
        _ => sin_cycles(t),
    }
}

#[inline]
pub fn white(state: &mut u32) -> f32 {
    let mut x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    (x as f32 / u32::MAX as f32) * 2.0 - 1.0
}

/// Low-frequency oscillator, evaluated at control rate.
#[derive(Clone, Copy, Debug, Default)]
pub struct Lfo {
    pub phase: f32,
    held: f32,
}

impl Lfo {
    /// Advances by `dt_secs` at `rate` Hz and returns −1..1.
    #[inline]
    pub fn next(&mut self, wave: u8, rate: f32, dt_secs: f32, noise: &mut u32) -> f32 {
        let prev = self.phase;
        self.phase += rate * dt_secs;
        if self.phase >= 1.0 {
            self.phase -= self.phase.floor();
        }
        match wave {
            WAVE_SAW => 2.0 * self.phase - 1.0,
            WAVE_SQUARE => {
                if self.phase < 0.5 {
                    1.0
                } else {
                    -1.0
                }
            }
            WAVE_TRIANGLE => 1.0 - 4.0 * (self.phase - 0.5).abs(),
            WAVE_SAMPLE_HOLD => {
                if self.phase < prev {
                    self.held = white(noise);
                }
                self.held
            }
            _ => (self.phase * TAU).sin(),
        }
    }
}

/// MIDI key (fractional) → Hz.
#[inline]
pub fn key_to_hz(key: f32) -> f32 {
    440.0 * ((key - 69.0) / 12.0).exp2()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sine_table_is_accurate() {
        for i in 0..1000 {
            let p = i as f32 / 997.0 * 3.0 - 1.0;
            assert!((sin_cycles(p) - (p * TAU).sin()).abs() < 2e-5, "{p}");
        }
    }

    #[test]
    fn polyblep_saw_has_less_aliasing_than_naive() {
        // Energy of the first-difference (high-frequency content) of a
        // high saw: band-limited must be clearly lower than naive.
        let sr = 48000.0;
        let f = 5000.0;
        let dt = f / sr;
        let (mut t, mut n) = (0.0f32, 0u32);
        let (mut e_blep, mut e_naive) = (0.0f32, 0.0f32);
        let (mut pb, mut pn) = (0.0, 0.0);
        for _ in 0..4800 {
            let b = osc_sample(WAVE_SAW, t, dt, 0.5, &mut n);
            let nv = 2.0 * t - 1.0;
            e_blep += (b - pb) * (b - pb);
            e_naive += (nv - pn) * (nv - pn);
            pb = b;
            pn = nv;
            t += dt;
            if t >= 1.0 {
                t -= 1.0;
            }
        }
        assert!(e_blep < e_naive * 0.8, "{e_blep} vs {e_naive}");
    }

    #[test]
    fn oscillators_stay_in_range() {
        let mut n = 1u32;
        for wave in 0..=4 {
            let mut t = 0.0f32;
            for _ in 0..10000 {
                let v = osc_sample(wave, t, 0.013, 0.3, &mut n);
                assert!(v.is_finite() && v.abs() <= 1.6, "wave {wave}: {v}");
                t = (t + 0.013) % 1.0;
            }
        }
    }

    #[test]
    fn lfo_sample_hold_changes_once_per_cycle() {
        let mut l = Lfo::default();
        let mut n = 7u32;
        let mut changes = 0;
        let mut last = l.next(WAVE_SAMPLE_HOLD, 2.0, 0.001, &mut n);
        for _ in 0..2000 {
            let v = l.next(WAVE_SAMPLE_HOLD, 2.0, 0.001, &mut n);
            if v != last {
                changes += 1;
            }
            last = v;
        }
        assert!((3..=5).contains(&changes), "{changes}");
    }

    #[test]
    fn a4_is_440() {
        assert!((key_to_hz(69.0) - 440.0).abs() < 1e-3);
        assert!((key_to_hz(81.0) - 880.0).abs() < 1e-2);
    }
}
