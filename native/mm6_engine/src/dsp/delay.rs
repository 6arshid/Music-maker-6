//! Delay lines, LFOs and envelope followers for effects. Buffers are
//! allocated once in `new`; nothing here allocates while processing.

use std::f32::consts::TAU;

use super::sanitize;

/// Circular delay line with fractional (cubic) reads.
#[derive(Clone, Debug)]
pub struct DelayLine {
    buf: Vec<f32>,
    mask: usize,
    write: usize,
}

impl DelayLine {
    /// Holds at least `max_delay` samples (plus interpolation headroom).
    pub fn new(max_delay: usize) -> Self {
        let size = (max_delay + 4).next_power_of_two();
        Self { buf: vec![0.0; size], mask: size - 1, write: 0 }
    }

    /// Longest delay that can be read.
    pub fn capacity(&self) -> usize {
        self.buf.len() - 4
    }

    pub fn reset(&mut self) {
        self.buf.fill(0.0);
    }

    #[inline]
    pub fn push(&mut self, x: f32) {
        self.write = (self.write + 1) & self.mask;
        self.buf[self.write] = sanitize(x);
    }

    /// Sample written `d` pushes ago (0 = the latest).
    #[inline]
    pub fn tap(&self, d: usize) -> f32 {
        self.buf[self.write.wrapping_sub(d.min(self.capacity())) & self.mask]
    }

    /// Cubic (Hermite) read `d` samples back; `d` ≥ 1 avoids reading
    /// ahead of the write position.
    #[inline]
    pub fn read(&self, d: f32) -> f32 {
        let d = d.clamp(1.0, self.capacity() as f32 - 2.0);
        let i = d as usize;
        let t = d - i as f32;
        let at = |k: usize| self.buf[self.write.wrapping_sub(k) & self.mask];
        let (xm1, x0, x1, x2) = (at(i - 1), at(i), at(i + 1), at(i + 2));
        let c1 = 0.5 * (x1 - xm1);
        let c2 = xm1 - 2.5 * x0 + 2.0 * x1 - 0.5 * x2;
        let c3 = 0.5 * (x2 - xm1) + 1.5 * (x0 - x1);
        ((c3 * t + c2) * t + c1) * t + x0
    }

    /// Linear read (cheaper, for the dense reverb network).
    #[inline]
    pub fn read_linear(&self, d: f32) -> f32 {
        let d = d.clamp(1.0, self.capacity() as f32 - 1.0);
        let i = d as usize;
        let t = d - i as f32;
        let a = self.buf[self.write.wrapping_sub(i) & self.mask];
        let b = self.buf[self.write.wrapping_sub(i + 1) & self.mask];
        a + (b - a) * t
    }
}

/// Sine LFO; `phase` in cycles (0..1).
#[derive(Clone, Copy, Debug, Default)]
pub struct Lfo {
    pub phase: f32,
}

impl Lfo {
    /// Advances the phase by `hz` for `frames` samples.
    #[inline]
    pub fn advance(&mut self, hz: f32, frames: usize, sr: f32) {
        self.phase = (self.phase + hz * frames as f32 / sr).fract();
    }

    /// Sine −1..1 at `offset` cycles from the current phase.
    #[inline]
    pub fn sine(&self, offset: f32) -> f32 {
        ((self.phase + offset) * TAU).sin()
    }

    /// Triangle −1..1 at `offset` cycles.
    #[inline]
    pub fn triangle(&self, offset: f32) -> f32 {
        let p = (self.phase + offset).fract();
        4.0 * (p - 0.5).abs() - 1.0
    }
}

/// One-pole smoothing coefficient for a time constant in milliseconds.
#[inline]
pub fn time_coef(ms: f32, sr: f32) -> f32 {
    if ms <= 0.0 {
        0.0
    } else {
        (-1.0 / (ms * 0.001 * sr)).exp()
    }
}

/// Peak envelope follower with separate attack and release.
#[derive(Clone, Copy, Debug, Default)]
pub struct Follower {
    pub env: f32,
    att: f32,
    rel: f32,
}

impl Follower {
    pub fn set(&mut self, attack_ms: f32, release_ms: f32, sr: f32) {
        self.att = time_coef(attack_ms, sr);
        self.rel = time_coef(release_ms, sr);
    }

    pub fn reset(&mut self) {
        self.env = 0.0;
    }

    #[inline]
    pub fn process(&mut self, x: f32) -> f32 {
        let x = x.abs();
        let c = if x > self.env { self.att } else { self.rel };
        self.env = sanitize(x + (self.env - x) * c);
        self.env
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn integer_and_fractional_reads() {
        let mut d = DelayLine::new(100);
        for i in 0..50 {
            d.push(i as f32);
        }
        assert_eq!(d.tap(0), 49.0);
        assert_eq!(d.tap(10), 39.0);
        assert!((d.read(10.0) - 39.0).abs() < 1e-5);
        assert!((d.read(10.5) - 38.5).abs() < 1e-4);
        assert!((d.read_linear(3.25) - 45.75).abs() < 1e-5);
        assert!(d.capacity() >= 100);
    }

    #[test]
    fn follower_attacks_fast_and_releases_slowly() {
        let mut f = Follower::default();
        f.set(1.0, 100.0, 48_000.0);
        for _ in 0..480 {
            f.process(1.0);
        }
        assert!(f.env > 0.99);
        for _ in 0..480 {
            f.process(0.0);
        }
        assert!(f.env > 0.85 && f.env < 0.95, "{}", f.env);
    }

    #[test]
    fn lfo_shapes() {
        let mut l = Lfo::default();
        assert!((l.sine(0.25) - 1.0).abs() < 1e-6);
        assert_eq!(l.triangle(0.0), 1.0);
        assert!((l.triangle(0.5) + 1.0).abs() < 1e-6);
        l.advance(1.0, 12_000, 48_000.0);
        assert!((l.phase - 0.25).abs() < 1e-6);
    }
}
