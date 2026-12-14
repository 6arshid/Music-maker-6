//! Trio: three band-limited oscillators with unison, a state-variable
//! filter with its own envelope and key tracking, amp envelope and two
//! LFOs. Rendering is allocation-free; modulation runs at a 16-frame
//! control rate, audio per sample.

use super::osc::{key_to_hz, osc_sample, Lfo};
use super::{TrioParams, LFO_AMP, LFO_CUTOFF, LFO_OFF, LFO_PAN, LFO_PITCH};
use crate::dsp::adsr::Adsr;
use crate::dsp::svf::{FilterMode, Svf};
use crate::dsp::{pan_gains, sanitize};

pub const MAX_UNISON: usize = 8;
const CHUNK: usize = 16;

/// Unity below ±1, then a smooth knee that never exceeds ±2 (keeps a
/// screaming resonant filter from blowing up the mix).
#[inline]
pub fn soft_limit(x: f32) -> f32 {
    let a = x.abs();
    if a <= 1.0 {
        x
    } else {
        let over = a - 1.0;
        x.signum() * (1.0 + over / (1.0 + over))
    }
}

/// Linear pitch glide in key units (semitones).
#[derive(Clone, Copy, Debug, Default)]
pub struct Glide {
    pub current: f32,
    pub target: f32,
    step: f32,
}

impl Glide {
    pub fn set(&mut self, key: f32) {
        self.current = key;
        self.target = key;
        self.step = 0.0;
    }

    /// Glides to `key` over `frames` frames.
    pub fn glide_to(&mut self, key: f32, frames: f32) {
        self.target = key;
        self.step = if frames <= 1.0 { key - self.current } else { (key - self.current) / frames };
    }

    /// Advances `n` frames and returns the key at the start of the span.
    #[inline]
    pub fn advance(&mut self, n: usize) -> f32 {
        let now = self.current;
        if self.step != 0.0 {
            self.current += self.step * n as f32;
            if (self.step > 0.0 && self.current >= self.target) || (self.step < 0.0 && self.current <= self.target) {
                self.current = self.target;
                self.step = 0.0;
            }
        }
        now
    }
}

#[derive(Clone, Debug)]
pub struct TrioVoice {
    phase: [[f32; MAX_UNISON]; 3],
    filt_l: Svf,
    filt_r: Svf,
    pub amp: Adsr,
    fenv: Adsr,
    lfo: [Lfo; 2],
    noise: u32,
}

impl Default for TrioVoice {
    fn default() -> Self {
        Self {
            phase: [[0.0; MAX_UNISON]; 3],
            filt_l: Svf::new(),
            filt_r: Svf::new(),
            amp: Adsr::default(),
            fenv: Adsr::default(),
            lfo: [Lfo::default(); 2],
            noise: 0x1234_5678,
        }
    }
}

impl TrioVoice {
    pub fn start(&mut self, p: &TrioParams, sr: f32, seed: u32) {
        self.noise = seed | 1;
        for o in 0..3 {
            for u in 0..MAX_UNISON {
                // Free-running phases so unison voices don't start in sync.
                self.phase[o][u] = if u == 0 { 0.0 } else { (super::osc::white(&mut self.noise) + 1.0) * 0.5 };
            }
        }
        self.filt_l.reset();
        self.filt_r.reset();
        let a = p.amp_env;
        self.amp.set(a.attack, a.decay, a.sustain, a.release, sr);
        self.amp.trigger();
        let f = p.filter_env;
        self.fenv.set(f.attack, f.decay, f.sustain, f.release, sr);
        self.fenv.trigger();
        self.lfo = [Lfo::default(); 2];
    }

    pub fn release(&mut self) {
        self.amp.release();
        self.fenv.release();
    }

    pub fn kill(&mut self, sr: f32) {
        self.amp.kill(sr);
    }

    pub fn is_releasing(&self) -> bool {
        self.amp.is_releasing()
    }

    /// Renders `l.len()` frames (overwriting `l`/`r`). Returns true when
    /// the voice has finished.
    pub fn render(&mut self, p: &TrioParams, glide: &mut Glide, velocity: f32, sr: f32, l: &mut [f32], r: &mut [f32]) -> bool {
        let n = l.len();
        let uni = (p.unison as usize).clamp(1, MAX_UNISON);
        let norm = 1.0 / (uni as f32).sqrt();
        let vel_gain = 0.15 + 0.85 * velocity;
        let mode = FilterMode::from_u8(p.filter);
        // Resonance boosts the cutoff band by up to ~30 dB: pull the input
        // down as resonance rises so levels stay comparable.
        let drive = 1.0 / (1.0 + 3.0 * p.resonance.clamp(0.0, 1.0));
        let mut done = 0;
        let mut inc = [[0.0f32; MAX_UNISON]; 3];
        let mut pl = [0.0f32; MAX_UNISON];
        let mut pr = [0.0f32; MAX_UNISON];
        while done < n {
            let m = (n - done).min(CHUNK);
            let key = glide.advance(m);
            // LFOs at control rate.
            let (mut pitch_mod, mut cut_mod, mut amp_mod, mut pan_mod) = (0.0f32, 0.0f32, 1.0f32, 0.0f32);
            for i in 0..2 {
                let lp = p.lfo[i];
                if lp.target == LFO_OFF || lp.amount <= 0.0 {
                    continue;
                }
                let v = self.lfo[i].next(lp.wave, lp.rate, m as f32 / sr, &mut self.noise) * lp.amount;
                match lp.target {
                    LFO_PITCH => pitch_mod += v * 12.0,
                    LFO_CUTOFF => cut_mod += v * 4.0,
                    LFO_AMP => amp_mod *= 1.0 - lp.amount * 0.5 * (1.0 - v / lp.amount.max(1e-6)),
                    LFO_PAN => pan_mod += v,
                    _ => {}
                }
            }
            for o in 0..3 {
                let op = p.osc[o];
                if op.level <= 0.0 {
                    continue;
                }
                let base = key + pitch_mod + op.octave as f32 * 12.0 + op.semi as f32 + op.fine / 100.0;
                for (u, slot) in inc[o].iter_mut().enumerate().take(uni) {
                    let pos = if uni == 1 { 0.0 } else { u as f32 / (uni - 1) as f32 * 2.0 - 1.0 };
                    let cents = p.detune * 50.0 * pos;
                    *slot = (key_to_hz(base + cents / 100.0) / sr).min(0.45);
                }
            }
            for u in 0..uni {
                let pos = if uni == 1 { 0.0 } else { u as f32 / (uni - 1) as f32 * 2.0 - 1.0 };
                let (gl, gr) = pan_gains((pos * p.spread + pan_mod).clamp(-1.0, 1.0));
                pl[u] = gl;
                pr[u] = gr;
            }
            if mode != FilterMode::Off {
                let fe = self.fenv.value();
                let oct = p.env_amount * 6.0 * fe + p.key_track * (key - 60.0) / 12.0 + cut_mod;
                let cutoff = (p.cutoff * oct.exp2()).clamp(20.0, sr * 0.45);
                self.filt_l.set(mode, cutoff, p.resonance, sr);
                self.filt_r.set(mode, cutoff, p.resonance, sr);
            }
            for i in done..done + m {
                let (mut sl, mut sr_) = (0.0f32, 0.0f32);
                for o in 0..3 {
                    let op = p.osc[o];
                    if op.level <= 0.0 {
                        continue;
                    }
                    for u in 0..uni {
                        let t = self.phase[o][u];
                        let s = osc_sample(op.wave, t, inc[o][u], op.pw, &mut self.noise) * op.level;
                        sl += s * pl[u];
                        sr_ += s * pr[u];
                        let mut nt = t + inc[o][u];
                        if nt >= 1.0 {
                            nt -= 1.0;
                        }
                        self.phase[o][u] = nt;
                    }
                }
                sl *= norm;
                sr_ *= norm;
                if mode != FilterMode::Off {
                    sl = soft_limit(self.filt_l.process(sl * drive));
                    sr_ = soft_limit(self.filt_r.process(sr_ * drive));
                }
                self.fenv.next();
                let a = self.amp.next() * vel_gain * p.gain * amp_mod;
                l[i] = sanitize(sl * a);
                r[i] = sanitize(sr_ * a);
            }
            done += m;
            if self.amp.is_idle() {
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
    use crate::instruments::{osc, Env, LfoParams, OscParams};

    fn render(p: &TrioParams, key: f32, frames: usize, release_at: usize) -> (Vec<f32>, Vec<f32>) {
        let sr = 48000.0;
        let mut v = TrioVoice::default();
        v.start(p, sr, 99);
        let mut g = Glide::default();
        g.set(key);
        let (mut l, mut r) = (vec![0.0; frames], vec![0.0; frames]);
        let mut i = 0;
        while i < frames {
            let n = (frames - i).min(256);
            if i <= release_at && release_at < i + n {
                v.release();
            }
            v.render(p, &mut g, 1.0, sr, &mut l[i..i + n], &mut r[i..i + n]);
            i += n;
        }
        (l, r)
    }

    fn zero_crossings(x: &[f32]) -> usize {
        x.windows(2).filter(|w| w[0] <= 0.0 && w[1] > 0.0).count()
    }

    #[test]
    fn plays_the_right_pitch() {
        let mut p = TrioParams { filter: 0, ..Default::default() };
        p.osc = [OscParams::new(osc::WAVE_SINE, 0, 0, 0.0, 1.0), OscParams::new(0, 0, 0, 0.0, 0.0), OscParams::new(0, 0, 0, 0.0, 0.0)];
        p.amp_env = Env::new(0.0, 0.0, 1.0, 0.01);
        let (l, _) = render(&p, 69.0, 48000, usize::MAX);
        // 440 Hz over one second.
        let z = zero_crossings(&l);
        assert!((438..=442).contains(&z), "{z}");
    }

    #[test]
    fn release_ends_silent_without_click() {
        // Sines: any step larger than the waveform's own slope is a click.
        let mut p = TrioParams { filter: 0, ..Default::default() };
        p.osc = [OscParams::new(osc::WAVE_SINE, 0, 0, 0.0, 1.0), OscParams::new(osc::WAVE_SINE, 1, 0, 0.0, 0.5), OscParams::new(0, 0, 0, 0.0, 0.0)];
        p.amp_env = Env::new(0.0, 0.1, 0.7, 0.0);
        let (l, r) = render(&p, 60.0, 48000, 12000);
        assert!(l.iter().chain(r.iter()).all(|v| v.is_finite()));
        assert!(l[14000..].iter().all(|v| v.abs() < 1e-4), "released within the minimum release");
        // 262 + 523 Hz sines at this level move < 0.07 per sample.
        let jump = l.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
        assert!(jump < 0.08, "{jump}");
        assert!(l[0].abs() < 0.01, "starts at zero");
    }

    #[test]
    fn default_patch_is_audible_and_bounded() {
        let (l, _) = render(&TrioParams::default(), 48.0, 24000, 12000);
        let peak = l.iter().fold(0.0f32, |a, v| a.max(v.abs()));
        assert!(peak > 0.1 && peak < 2.0, "{peak}");
        assert!(l[23000..].iter().all(|v| v.abs() < 1e-3));
    }

    #[test]
    fn unison_spreads_stereo() {
        let mut p = TrioParams { unison: 6, detune: 0.6, spread: 1.0, filter: 0, ..Default::default() };
        p.amp_env = Env::new(0.0, 0.0, 1.0, 0.01);
        let (l, r) = render(&p, 57.0, 9600, usize::MAX);
        let diff: f32 = l.iter().zip(&r).map(|(a, b)| (a - b).abs()).sum();
        assert!(diff > 10.0, "{diff}");
        let peak = l.iter().fold(0.0f32, |a, v| a.max(v.abs()));
        assert!(peak < 2.0, "{peak}");
    }

    #[test]
    fn lfos_and_extreme_settings_stay_finite() {
        let mut p = TrioParams { resonance: 1.0, cutoff: 30.0, env_amount: 1.0, key_track: 1.0, unison: 8, ..Default::default() };
        p.lfo = [
            LfoParams { wave: osc::WAVE_SAMPLE_HOLD, rate: 20.0, amount: 1.0, target: LFO_CUTOFF },
            LfoParams { wave: osc::WAVE_SQUARE, rate: 15.0, amount: 1.0, target: LFO_PITCH },
        ];
        p.osc[2] = OscParams::new(osc::WAVE_NOISE, 0, 0, 0.0, 1.0);
        for key in [0.0, 60.0, 127.0] {
            let (l, r) = render(&p, key, 24000, 12000);
            let peak = l.iter().chain(r.iter()).fold(0.0f32, |a, v| a.max(v.abs()));
            assert!(l.iter().chain(r.iter()).all(|v| v.is_finite()) && peak <= 2.0, "key {key}: {peak}");
        }
    }

    #[test]
    fn glide_reaches_target_linearly() {
        let mut g = Glide::default();
        g.set(60.0);
        g.glide_to(72.0, 1200.0);
        assert_eq!(g.advance(600), 60.0);
        assert!((g.current - 66.0).abs() < 1e-3);
        g.advance(10_000);
        assert_eq!(g.current, 72.0);
    }
}
