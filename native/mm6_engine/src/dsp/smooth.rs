//! Parameter smoothing to avoid zipper noise when knobs move.

#[derive(Clone, Copy, Debug)]
pub struct Smoothed {
    current: f32,
    target: f32,
    coef: f32,
}

impl Smoothed {
    /// `time` in seconds for ~63 % of a step.
    pub fn new(value: f32, time: f32, sr: f32) -> Self {
        Self { current: value, target: value, coef: (-1.0 / (time * sr)).exp() }
    }

    pub fn set_target(&mut self, v: f32) {
        self.target = v;
    }

    pub fn snap(&mut self, v: f32) {
        self.current = v;
        self.target = v;
    }

    pub fn current(&self) -> f32 {
        self.current
    }

    pub fn target(&self) -> f32 {
        self.target
    }

    #[inline]
    #[allow(clippy::should_implement_trait)]
    pub fn next(&mut self) -> f32 {
        let next = self.target + (self.current - self.target) * self.coef;
        // Snap when close or when f32 precision stops further progress.
        self.current = if (next - self.target).abs() < 1e-5 || next == self.current { self.target } else { next };
        self.current
    }

    /// Advances `n` samples at once (block-rate smoothing).
    pub fn advance(&mut self, n: usize) -> f32 {
        self.current = self.target + (self.current - self.target) * self.coef.powi(n as i32);
        self.current
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converges_without_overshoot() {
        let mut s = Smoothed::new(0.0, 0.01, 48000.0);
        s.set_target(1.0);
        let mut prev = 0.0;
        for _ in 0..48000 {
            let v = s.next();
            assert!(v >= prev && v <= 1.0);
            prev = v;
        }
        assert_eq!(s.current(), 1.0);
    }
}
