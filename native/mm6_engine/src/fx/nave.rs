//! Nave: algorithmic reverb. Pre-delay, early reflections, input
//! diffusion and an eight-line feedback delay network (Householder
//! matrix) with per-line damping and slow delay modulation; the decay
//! time sets each line's loop gain exactly (RT60).

use super::specs::nave as p;
use super::{mix_gains, Effect, FxContext, FxTap};
use crate::dsp::delay::DelayLine;
use crate::dsp::filter::{EqSvf, EqType, OnePole, SvfCoefs};
use crate::dsp::sanitize;
use crate::dsp::smooth::Smoothed;

const LINES: usize = 8;
/// Line lengths at size 1 (ms): mutually prime-ish so modes spread.
const LINE_MS: [f32; LINES] = [29.7, 37.1, 41.1, 43.7, 53.3, 59.9, 67.3, 79.3];
/// Input diffusers (ms), the right channel runs slightly longer.
const DIFF_MS: [f32; 4] = [4.71, 3.59, 12.73, 9.31];
/// Early reflection taps: (ms at size 1, gain), per side.
const EARLY_L: [(f32, f32); 8] = [(4.3, 0.84), (7.9, 0.72), (11.3, 0.63), (15.8, 0.55), (21.1, 0.48), (27.4, 0.41), (33.6, 0.36), (41.0, 0.30)];
const EARLY_R: [(f32, f32); 8] = [(5.1, 0.81), (8.7, 0.70), (12.6, 0.61), (17.2, 0.53), (22.9, 0.46), (28.8, 0.40), (35.9, 0.34), (43.3, 0.29)];
const MOD_HZ: [f32; LINES] = [0.51, 0.63, 0.77, 0.91, 1.05, 1.19, 1.33, 1.47];
const MAX_PREDELAY_MS: f32 = 250.0;
const MAX_SIZE: f32 = 1.1;

/// Size knob (0..1) → line length scale.
fn size_scale(size: f32) -> f32 {
    0.25 + 0.85 * size
}

#[derive(Clone)]
struct Allpass {
    line: DelayLine,
    len: f32,
}

impl Allpass {
    #[inline]
    fn process(&mut self, x: f32, g: f32) -> f32 {
        let d = self.line.read_linear(self.len);
        let v = x + g * d;
        self.line.push(v);
        d - g * v
    }
}

/// Quadrature oscillator (sine/cosine without trig per sample).
#[derive(Clone, Copy)]
struct Quad {
    c: f32,
    s: f32,
    cw: f32,
    sw: f32,
}

impl Quad {
    fn new(hz: f32, sr: f32, phase: f32) -> Self {
        let w = std::f32::consts::TAU * hz / sr;
        Self { c: phase.cos(), s: phase.sin(), cw: w.cos(), sw: w.sin() }
    }

    #[inline]
    fn next(&mut self) -> f32 {
        let c = self.c * self.cw - self.s * self.sw;
        let s = self.s * self.cw + self.c * self.sw;
        // Keep the amplitude at 1 despite rounding.
        let k = 1.5 - 0.5 * (c * c + s * s);
        self.c = c * k;
        self.s = s * k;
        self.s
    }
}

pub struct Nave {
    sr: f32,
    pre: [DelayLine; 2],
    predelay: f32,
    predelay_target: f32,
    diff: [[Allpass; 4]; 2],
    lines: Vec<DelayLine>,
    len: [f32; LINES],
    len_target: [f32; LINES],
    gains: [f32; LINES],
    damp: [OnePole; LINES],
    mods: [Quad; LINES],
    mod_depth: f32,
    size: f32,
    decay: f32,
    damping: f32,
    diffusion: f32,
    early: Smoothed,
    width: Smoothed,
    dry: Smoothed,
    wet: Smoothed,
    lo_c: SvfCoefs,
    hi_c: SvfCoefs,
    lo: [EqSvf; 2],
    hi: [EqSvf; 2],
}

impl Nave {
    pub fn new(sr: f32) -> Self {
        let ms = |m: f32| (m * 0.001 * sr) as usize;
        let max_line = ms(LINE_MS[LINES - 1] * MAX_SIZE + 2.0);
        let max_pre = ms(MAX_PREDELAY_MS + EARLY_R[7].0 * MAX_SIZE + 2.0);
        let mk_diff = |stretch: f32| {
            std::array::from_fn(|k| Allpass { line: DelayLine::new(ms(DIFF_MS[k] * stretch * MAX_SIZE + 1.0)), len: DIFF_MS[k] * stretch * 0.001 * sr })
        };
        let mut n = Self {
            sr,
            pre: [DelayLine::new(max_pre), DelayLine::new(max_pre)],
            predelay: 0.0,
            predelay_target: 0.0,
            diff: [mk_diff(1.0), mk_diff(1.07)],
            lines: (0..LINES).map(|_| DelayLine::new(max_line)).collect(),
            len: [0.0; LINES],
            len_target: [0.0; LINES],
            gains: [0.0; LINES],
            damp: [OnePole::default(); LINES],
            mods: std::array::from_fn(|i| Quad::new(MOD_HZ[i], sr, i as f32 * 0.7)),
            mod_depth: 0.0,
            size: 0.6,
            decay: 2.2,
            damping: 6000.0,
            diffusion: 0.8,
            early: Smoothed::new(0.4, 0.02, sr),
            width: Smoothed::new(1.0, 0.02, sr),
            dry: Smoothed::new(1.0, 0.02, sr),
            wet: Smoothed::new(0.0, 0.02, sr),
            lo_c: SvfCoefs::default(),
            hi_c: SvfCoefs::default(),
            lo: [EqSvf::default(); 2],
            hi: [EqSvf::default(); 2],
        };
        n.update_lines();
        n.len = n.len_target;
        n.set_param(p::LOW_CUT, 120.0);
        n.set_param(p::HIGH_CUT, 12_000.0);
        n.set_param(p::MIX, 0.3);
        n
    }

    fn update_lines(&mut self) {
        let scale = size_scale(self.size);
        for i in 0..LINES {
            let len = LINE_MS[i] * scale * 0.001 * self.sr;
            self.len_target[i] = len;
            // RT60: the loop gain that loses 60 dB over `decay` seconds.
            self.gains[i] = 10f32.powf(-3.0 * len / (self.decay * self.sr));
            self.damp[i].set(self.damping, self.sr);
        }
        for (ch, stretch) in [(0usize, 1.0f32), (1, 1.07)] {
            for (k, ap) in self.diff[ch].iter_mut().enumerate() {
                ap.len = (DIFF_MS[k] * stretch * scale.max(0.5) * 0.001 * self.sr).max(1.0);
            }
        }
    }

    fn early(&self, ch: usize, taps: &[(f32, f32); 8], scale: f32) -> f32 {
        let mut acc = 0.0;
        for (k, (ms, g)) in taps.iter().enumerate() {
            // Alternate sides so the reflections come from everywhere.
            let src = (ch + k) & 1;
            acc += g * self.pre[src].read_linear(self.predelay + ms * scale * 0.001 * self.sr);
        }
        acc * 0.35
    }
}

impl Effect for Nave {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::PREDELAY => self.predelay_target = v * 0.001 * self.sr,
            p::SIZE => {
                self.size = v;
                self.update_lines();
            }
            p::DECAY => {
                self.decay = v;
                self.update_lines();
            }
            p::DAMPING => {
                self.damping = v;
                self.update_lines();
            }
            p::DIFFUSION => self.diffusion = v,
            p::MODULATION => self.mod_depth = v * 0.0004 * self.sr,
            p::LOW_CUT => self.lo_c = SvfCoefs::new(EqType::HighPass, v, 0.707, 0.0, self.sr),
            p::HIGH_CUT => self.hi_c = SvfCoefs::new(EqType::LowPass, v, 0.707, 0.0, self.sr),
            p::WIDTH => self.width.set_target(v),
            p::EARLY => self.early.set_target(v),
            p::MIX => {
                let (d, w) = mix_gains(v);
                self.dry.set_target(d);
                self.wet.set_target(w);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for l in self.pre.iter_mut().chain(self.lines.iter_mut()) {
            l.reset();
        }
        for side in self.diff.iter_mut() {
            for ap in side.iter_mut() {
                ap.line.reset();
            }
        }
        for d in self.damp.iter_mut() {
            d.reset();
        }
        self.lo = [EqSvf::default(); 2];
        self.hi = [EqSvf::default(); 2];
        self.len = self.len_target;
        self.predelay = self.predelay_target;
        for s in [&mut self.early, &mut self.width, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let g_diff = 0.45 + 0.3 * self.diffusion;
        let use_diff = self.diffusion > 0.001;
        let scale = size_scale(self.size);
        let householder = 2.0 / LINES as f32;
        for i in 0..l.len() {
            let (xl, xr) = (l[i], r[i]);
            self.predelay += (self.predelay_target - self.predelay) * 0.001;
            self.pre[0].push(xl);
            self.pre[1].push(xr);
            let mut il = self.pre[0].read_linear(self.predelay.max(1.0));
            let mut ir = self.pre[1].read_linear(self.predelay.max(1.0));
            let el = self.early(0, &EARLY_L, scale);
            let er = self.early(1, &EARLY_R, scale);
            if use_diff {
                for k in 0..4 {
                    il = self.diff[0][k].process(il, g_diff * self.diffusion.sqrt());
                    ir = self.diff[1][k].process(ir, g_diff * self.diffusion.sqrt());
                }
            }

            // Read every line (with modulation), damp, scale, mix.
            let mut out = [0.0f32; LINES];
            let mut damped = [0.0f32; LINES];
            let mut sum = 0.0;
            for k in 0..LINES {
                self.len[k] += (self.len_target[k] - self.len[k]) * 0.0005;
                let m = self.mods[k].next() * self.mod_depth;
                let y = self.lines[k].read_linear(self.len[k] + m + 2.0);
                out[k] = y;
                damped[k] = self.damp[k].lowpass(y) * self.gains[k];
                sum += damped[k];
            }
            // Householder feedback: x − (2/N)·Σx (lossless, fully mixing).
            let s = sum * householder;
            for k in 0..LINES {
                let input = if k & 1 == 0 { il } else { ir };
                let sign = if k & 2 == 0 { 1.0 } else { -1.0 };
                self.lines[k].push(sanitize(input * sign * 0.5 + damped[k] - s));
            }
            let late_l = (out[0] + out[2] + out[4] + out[6]) * 0.5;
            let late_r = (out[1] + out[3] + out[5] + out[7]) * 0.5;
            let e = self.early.next();
            let mut wl = late_l + el * e;
            let mut wr = late_r + er * e;
            let w = self.width.next();
            let (mid, side) = (0.5 * (wl + wr), 0.5 * (wl - wr) * w);
            wl = mid + side;
            wr = mid - side;
            wl = self.hi[0].process(&self.hi_c, self.lo[0].process(&self.lo_c, wl));
            wr = self.hi[1].process(&self.hi_c, self.lo[1].process(&self.lo_c, wr));
            let (dg, wg) = (self.dry.next(), self.wet.next());
            l[i] = xl * dg + wl * wg;
            r[i] = xr * dg + wr * wg;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    /// RT60 estimated from the impulse response (T20 × 3 on the
    /// backward-integrated energy decay).
    fn rt60(decay: f32) -> f32 {
        let mut fx = make(
            kind::NAVE,
            &[(p::DECAY, decay), (p::MIX, 1.0), (p::DAMPING, 20_000.0), (p::LOW_CUT, 20.0), (p::HIGH_CUT, 20_000.0), (p::EARLY, 0.0), (p::PREDELAY, 0.0)],
        );
        let len = (SR * decay * 1.6) as usize;
        let mut x = vec![0.0f32; len];
        x[0] = 1.0;
        let (l, r) = run(fx.as_mut(), &x, &x);
        let e: Vec<f64> = l.iter().zip(&r).map(|(a, b)| (a * a + b * b) as f64).collect();
        let mut sch = vec![0.0f64; len];
        let mut acc = 0.0;
        for i in (0..len).rev() {
            acc += e[i];
            sch[i] = acc;
        }
        let total = sch[0];
        let t_at = |db: f64| sch.iter().position(|v| 10.0 * (v / total).log10() < db).unwrap_or(len) as f32 / SR;
        (t_at(-25.0) - t_at(-5.0)) * 3.0
    }

    #[test]
    fn decay_time_matches_rt60() {
        for d in [1.0f32, 3.0] {
            let t = rt60(d);
            assert!((t / d - 1.0).abs() < 0.35, "decay {d}: measured {t}");
        }
    }

    #[test]
    fn mix_zero_is_dry_and_tail_follows_input() {
        let mut fx = make(kind::NAVE, &[(p::MIX, 0.0)]);
        let s = sine(440.0, 0.3, 9600);
        let (l, _) = run(fx.as_mut(), &s, &s);
        for (a, b) in l.iter().zip(&s) {
            assert!((a - b).abs() < 1e-5);
        }
        let mut wet = make(kind::NAVE, &[(p::MIX, 1.0)]);
        let mut burst = noise(4800, 0.5, 3);
        burst.extend(vec![0.0f32; 48_000]);
        let (l, _) = run(wet.as_mut(), &burst, &burst);
        assert!(rms(&l[9600..14_400]) > 0.005, "tail rings after the input stops");
        assert!(rms(&l[48_000..]) < rms(&l[9600..14_400]), "and decays");
    }

    #[test]
    fn width_zero_is_mono() {
        let mut fx = make(kind::NAVE, &[(p::MIX, 1.0), (p::WIDTH, 0.0)]);
        let a = noise(24_000, 0.5, 1);
        let b = noise(24_000, 0.5, 2);
        let (l, r) = run(fx.as_mut(), &a, &b);
        for (x, y) in l[12_000..].iter().zip(&r[12_000..]) {
            assert!((x - y).abs() < 1e-4);
        }
    }
}
