//! ADSR envelope with exponential decay/release segments and enforced
//! minimum attack/release times so notes never start or stop with a click.

#[derive(Clone, Copy, Debug, PartialEq)]
enum Stage {
    Idle,
    Attack,
    Decay,
    Sustain,
    Release,
}

/// Minimum ramp lengths in seconds (declicking).
pub const MIN_ATTACK: f32 = 0.0008;
pub const MIN_RELEASE: f32 = 0.004;

#[derive(Clone, Copy, Debug)]
pub struct Adsr {
    stage: Stage,
    value: f32,
    attack_step: f32,
    decay_coef: f32,
    sustain: f32,
    release_coef: f32,
    /// Linear fade used by `kill` (per-sample decrement), 0 = exponential.
    kill_step: f32,
}

impl Default for Adsr {
    fn default() -> Self {
        let mut a = Self {
            stage: Stage::Idle,
            value: 0.0,
            attack_step: 1.0,
            decay_coef: 0.0,
            sustain: 1.0,
            release_coef: 0.0,
            kill_step: 0.0,
        };
        a.set(0.0, 0.0, 1.0, 0.0, 48000.0);
        a
    }
}

impl Adsr {
    /// Times in seconds, sustain 0..1.
    pub fn set(&mut self, attack: f32, decay: f32, sustain: f32, release: f32, sr: f32) {
        let a = attack.max(MIN_ATTACK);
        self.attack_step = 1.0 / (a * sr);
        // Exponential segments reach ~−60 dB in the given time.
        self.decay_coef = (-6.9 / (decay.max(0.001) * sr)).exp();
        self.sustain = sustain.clamp(0.0, 1.0);
        let r = release.max(MIN_RELEASE);
        self.release_coef = (-6.9 / (r * sr)).exp();
    }

    pub fn trigger(&mut self) {
        self.stage = Stage::Attack;
        self.kill_step = 0.0;
    }

    pub fn release(&mut self) {
        if self.stage != Stage::Idle {
            self.stage = Stage::Release;
        }
    }

    /// Fast release used when a voice is stolen.
    pub fn kill(&mut self, sr: f32) {
        if self.stage == Stage::Idle {
            return;
        }
        // Linear ramp from the current level to zero in MIN_RELEASE.
        self.kill_step = (self.value / (MIN_RELEASE * sr)).max(1e-6);
        self.stage = Stage::Release;
    }

    pub fn is_idle(&self) -> bool {
        self.stage == Stage::Idle
    }

    pub fn is_releasing(&self) -> bool {
        self.stage == Stage::Release
    }

    pub fn value(&self) -> f32 {
        self.value
    }

    #[inline]
    #[allow(clippy::should_implement_trait)]
    pub fn next(&mut self) -> f32 {
        match self.stage {
            Stage::Idle => {
                self.value = 0.0;
            }
            Stage::Attack => {
                self.value += self.attack_step;
                if self.value >= 1.0 {
                    self.value = 1.0;
                    self.stage = Stage::Decay;
                }
            }
            Stage::Decay => {
                self.value = self.sustain + (self.value - self.sustain) * self.decay_coef;
                if (self.value - self.sustain).abs() < 1e-4 {
                    self.value = self.sustain;
                    self.stage = Stage::Sustain;
                }
            }
            Stage::Sustain => {
                self.value = self.sustain;
                if self.sustain <= 0.0 {
                    self.stage = Stage::Idle;
                }
            }
            Stage::Release => {
                if self.kill_step > 0.0 {
                    self.value = (self.value - self.kill_step).max(0.0);
                } else {
                    self.value *= self.release_coef;
                }
                if self.value <= 1e-4 {
                    self.value = 0.0;
                    self.stage = Stage::Idle;
                }
            }
        }
        self.value
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: f32 = 48000.0;

    #[test]
    fn attack_starts_from_zero_and_ramps() {
        let mut e = Adsr::default();
        e.set(0.0, 0.1, 0.5, 0.1, SR);
        e.trigger();
        let first = e.next();
        assert!(first > 0.0 && first < 0.05, "first sample {first} must be a small step");
        let mut max_step = first;
        let mut prev = first;
        for _ in 0..2000 {
            let v = e.next();
            max_step = max_step.max((v - prev).abs());
            prev = v;
        }
        assert!(max_step <= 1.0 / (MIN_ATTACK * SR) + 1e-6);
    }

    #[test]
    fn reaches_sustain_then_releases_to_idle() {
        let mut e = Adsr::default();
        e.set(0.01, 0.05, 0.4, 0.05, SR);
        e.trigger();
        for _ in 0..(SR as usize) {
            e.next();
        }
        assert!((e.value() - 0.4).abs() < 1e-3);
        e.release();
        let mut prev = e.value();
        let mut n = 0;
        while !e.is_idle() {
            let v = e.next();
            assert!(v <= prev + 1e-7, "release must be monotonic");
            prev = v;
            n += 1;
            assert!(n < (SR * 0.2) as usize, "release took too long");
        }
    }

    #[test]
    fn kill_is_fast_and_click_free() {
        let mut e = Adsr::default();
        e.set(0.0, 1.0, 1.0, 2.0, SR);
        e.trigger();
        for _ in 0..1000 {
            e.next();
        }
        e.kill(SR);
        let mut prev = e.value();
        let mut n = 0;
        while !e.is_idle() {
            let v = e.next();
            assert!((prev - v) < 0.02, "step too large: {}", prev - v);
            prev = v;
            n += 1;
        }
        assert!(n <= (MIN_RELEASE * SR * 1.5) as usize, "kill took {n} samples");
    }
}
