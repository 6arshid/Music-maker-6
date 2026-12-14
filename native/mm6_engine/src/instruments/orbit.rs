//! Orbit: four-operator phase-modulation synthesizer with eight routing
//! algorithms and operator-4 feedback.

use super::osc::{key_to_hz, sin_cycles};
use super::trio::Glide;
use super::OrbitParams;
use crate::dsp::adsr::Adsr;
use crate::dsp::sanitize;

const CHUNK: usize = 16;
/// Phase deviation (cycles) per unit of modulator output.
const MOD_DEPTH: f32 = 1.5;

/// (modulator mask per operator, carrier mask). Bit j = operator j+1.
/// Modulators always have a higher index than what they modulate.
pub const ALGORITHMS: [([u8; 4], u8); 8] = [
    ([0b0010, 0b0100, 0b1000, 0], 0b0001), // 4→3→2→1
    ([0b0010, 0b1100, 0, 0], 0b0001),      // (3+4)→2→1
    ([0b0110, 0, 0b1000, 0], 0b0001),      // 4→3→1 and 2→1
    ([0b0010, 0, 0b1000, 0], 0b0101),      // 2→1, 4→3 (two stacks)
    ([0b1000, 0b1000, 0b1000, 0], 0b0111), // 4→(1,2,3)
    ([0, 0, 0b1000, 0], 0b0111),           // 4→3, plus 1 and 2
    ([0b0010, 0, 0, 0], 0b1101),           // 2→1, plus 3 and 4
    ([0, 0, 0, 0], 0b1111),                // additive
];

#[derive(Clone, Debug)]
pub struct OrbitVoice {
    phase: [f32; 4],
    env: [Adsr; 4],
    fb: [f32; 2],
}

impl Default for OrbitVoice {
    fn default() -> Self {
        Self { phase: [0.0; 4], env: [Adsr::default(); 4], fb: [0.0; 2] }
    }
}

impl OrbitVoice {
    pub fn start(&mut self, p: &OrbitParams, sr: f32) {
        self.phase = [0.0; 4];
        self.fb = [0.0; 2];
        for (e, op) in self.env.iter_mut().zip(p.ops.iter()) {
            e.set(op.env.attack, op.env.decay, op.env.sustain, op.env.release, sr);
            e.trigger();
        }
    }

    pub fn release(&mut self) {
        for e in &mut self.env {
            e.release();
        }
    }

    pub fn kill(&mut self, sr: f32) {
        for e in &mut self.env {
            e.kill(sr);
        }
    }

    pub fn is_releasing(&self) -> bool {
        self.env[0].is_releasing()
    }

    fn carriers_idle(&self, carriers: u8) -> bool {
        (0..4).all(|o| carriers & (1 << o) == 0 || self.env[o].is_idle())
    }

    pub fn render(&mut self, p: &OrbitParams, glide: &mut Glide, velocity: f32, sr: f32, l: &mut [f32], r: &mut [f32]) -> bool {
        let (mods, carriers) = ALGORITHMS[(p.algorithm as usize).min(7)];
        let n_carriers = carriers.count_ones().max(1) as f32;
        let out_gain = p.gain / n_carriers.sqrt();
        let mut vel_scale = [1.0f32; 4];
        for o in 0..4 {
            let vs = p.ops[o].velocity.clamp(0.0, 1.0);
            vel_scale[o] = 1.0 - vs + vs * velocity;
        }
        let n = l.len();
        let mut done = 0;
        let mut inc = [0.0f32; 4];
        while done < n {
            let m = (n - done).min(CHUNK);
            let key = glide.advance(m);
            let base = key_to_hz(key);
            for o in 0..4 {
                let op = p.ops[o];
                inc[o] = (base * op.ratio * (op.detune / 1200.0).exp2() / sr).min(0.49);
            }
            for i in done..done + m {
                let mut out = [0.0f32; 4];
                for o in (0..4).rev() {
                    let mut pm = 0.0;
                    for (j, &oj) in out.iter().enumerate().skip(o + 1) {
                        if mods[o] & (1 << j) != 0 {
                            pm += oj;
                        }
                    }
                    if o == 3 {
                        pm += p.feedback * 0.5 * (self.fb[0] + self.fb[1]);
                    }
                    let e = self.env[o].next() * vel_scale[o];
                    out[o] = sin_cycles(self.phase[o] + pm * MOD_DEPTH) * e * p.ops[o].level;
                    let mut ph = self.phase[o] + inc[o];
                    if ph >= 1.0 {
                        ph -= 1.0;
                    }
                    self.phase[o] = ph;
                }
                self.fb[1] = self.fb[0];
                self.fb[0] = out[3];
                let mut s = 0.0;
                for (o, &v) in out.iter().enumerate() {
                    if carriers & (1 << o) != 0 {
                        s += v;
                    }
                }
                let s = sanitize(s * out_gain);
                l[i] = s;
                r[i] = s;
            }
            done += m;
            if self.carriers_idle(carriers) {
                l[done..].fill(0.0);
                r[done..].fill(0.0);
                return true;
            }
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::instruments::{Env, OpParams};

    fn render(p: &OrbitParams, frames: usize, release_at: usize) -> Vec<f32> {
        let mut v = OrbitVoice::default();
        v.start(p, 48000.0);
        let mut g = Glide::default();
        g.set(69.0);
        let (mut l, mut r) = (vec![0.0; frames], vec![0.0; frames]);
        let mut i = 0;
        while i < frames {
            let n = (frames - i).min(256);
            if i <= release_at && release_at < i + n {
                v.release();
            }
            v.render(p, &mut g, 1.0, 48000.0, &mut l[i..i + n], &mut r[i..i + n]);
            i += n;
        }
        l
    }

    #[test]
    fn pure_carrier_is_a_sine_at_the_note() {
        let mut p = OrbitParams::default();
        p.ops[1].level = 0.0;
        p.ops[0].env = Env::new(0.0, 0.0, 1.0, 0.01);
        let l = render(&p, 48000, usize::MAX);
        let z = l.windows(2).filter(|w| w[0] <= 0.0 && w[1] > 0.0).count();
        assert!((438..=442).contains(&z), "{z}");
    }

    #[test]
    fn modulation_adds_harmonics() {
        let mut plain = OrbitParams::default();
        plain.ops[1].level = 0.0;
        plain.ops[0].env = Env::new(0.0, 0.0, 1.0, 0.01);
        let mut fm = plain;
        fm.ops[1] = OpParams::new(2.0, 0.8, Env::new(0.0, 0.0, 1.0, 0.01));
        let hf = |x: &[f32]| x.windows(2).map(|w| (w[1] - w[0]).powi(2)).sum::<f32>();
        assert!(hf(&render(&fm, 9600, usize::MAX)) > 2.0 * hf(&render(&plain, 9600, usize::MAX)));
    }

    #[test]
    fn every_algorithm_is_finite_and_releases() {
        for alg in 0..8 {
            let mut p = OrbitParams { algorithm: alg, feedback: 1.0, ..Default::default() };
            for op in &mut p.ops {
                op.level = 1.0;
                op.env = Env::new(0.001, 0.1, 0.5, 0.05);
            }
            let l = render(&p, 24000, 4800);
            assert!(l.iter().all(|v| v.is_finite() && v.abs() < 4.0), "alg {alg}");
            assert!(l[20000..].iter().all(|v| v.abs() < 1e-3), "alg {alg} did not release");
        }
    }
}
