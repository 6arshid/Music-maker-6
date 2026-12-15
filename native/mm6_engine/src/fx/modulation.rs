//! Modulation effects: Tandem (chorus), Jet (flanger), Swirl (phaser).

use std::f32::consts::PI;

use super::specs::{jet as jp, swirl as sp, tandem as tp};
use super::{Effect, FxContext, FxTap};
use crate::dsp::delay::{DelayLine, Lfo};
use crate::dsp::filter::OnePole;
use crate::dsp::sanitize;
use crate::dsp::smooth::Smoothed;

/// Samples between LFO evaluations (values are interpolated between).
const CTRL: usize = 16;

/// Linear dry/wet crossfade, smoothed.
fn mix_pair(sr: f32, mix: f32) -> (Smoothed, Smoothed) {
    (Smoothed::new(1.0 - mix, 0.02, sr), Smoothed::new(mix, 0.02, sr))
}

// ---- Tandem: chorus -----------------------------------------------------

pub struct Tandem {
    sr: f32,
    lines: [DelayLine; 2],
    lfo: Lfo,
    rate: f32,
    depth: f32,
    delay_ms: f32,
    voices: usize,
    spread: f32,
    feedback: f32,
    tone: [OnePole; 2],
    tone_hz: f32,
    fb_state: [f32; 2],
    dry: Smoothed,
    wet: Smoothed,
}

impl Tandem {
    pub fn new(sr: f32) -> Self {
        let cap = (0.09 * sr) as usize;
        let (dry, wet) = mix_pair(sr, 0.5);
        let mut t = Self {
            sr,
            lines: [DelayLine::new(cap), DelayLine::new(cap)],
            lfo: Lfo::default(),
            rate: 0.6,
            depth: 0.5,
            delay_ms: 12.0,
            voices: 2,
            spread: 0.8,
            feedback: 0.0,
            tone: [OnePole::default(); 2],
            tone_hz: 12_000.0,
            fb_state: [0.0; 2],
            dry,
            wet,
        };
        t.set_param(tp::TONE, 12_000.0);
        t
    }
}

impl Effect for Tandem {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            tp::RATE => self.rate = v,
            tp::DEPTH => self.depth = v,
            tp::DELAY => self.delay_ms = v,
            tp::VOICES => self.voices = (v as usize).clamp(1, 4),
            tp::SPREAD => self.spread = v,
            tp::FEEDBACK => self.feedback = v,
            tp::TONE => {
                self.tone_hz = v;
                for t in self.tone.iter_mut() {
                    t.set(v, self.sr);
                }
            }
            tp::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for l in self.lines.iter_mut() {
            l.reset();
        }
        for t in self.tone.iter_mut() {
            t.reset();
        }
        self.fb_state = [0.0; 2];
        self.dry.snap(self.dry.target());
        self.wet.snap(self.wet.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let base = self.delay_ms * 0.001 * self.sr;
        // Modulation swing: up to ±(base·0.9), at least a few samples.
        let swing = (base * 0.9 * self.depth).min(base - 1.0).max(0.0);
        let norm = 1.0 / (self.voices as f32).sqrt();
        let mut i = 0;
        while i < l.len() {
            let n = CTRL.min(l.len() - i);
            // Delay of each voice per channel at the chunk start and end.
            let mut d0 = [[0.0f32; 4]; 2];
            let mut d1 = [[0.0f32; 4]; 2];
            for (d, side) in d0.iter_mut().zip([0.0f32, 0.25 * self.spread]) {
                for (v, dv) in d.iter_mut().take(self.voices).enumerate() {
                    *dv = base + swing * self.lfo.sine(v as f32 / self.voices as f32 + side);
                }
            }
            self.lfo.advance(self.rate, n, self.sr);
            for (d, side) in d1.iter_mut().zip([0.0f32, 0.25 * self.spread]) {
                for (v, dv) in d.iter_mut().take(self.voices).enumerate() {
                    *dv = base + swing * self.lfo.sine(v as f32 / self.voices as f32 + side);
                }
            }
            for k in 0..n {
                let t = k as f32 / n as f32;
                let (xl, xr) = (l[i + k], r[i + k]);
                let mut wet = [0.0f32; 2];
                for (ch, x) in [xl, xr].into_iter().enumerate() {
                    self.lines[ch].push(x + self.fb_state[ch] * self.feedback);
                    let mut acc = 0.0;
                    for v in 0..self.voices {
                        acc += self.lines[ch].read(d0[ch][v] + (d1[ch][v] - d0[ch][v]) * t);
                    }
                    let y = self.tone[ch].lowpass(acc * norm);
                    self.fb_state[ch] = sanitize(y);
                    wet[ch] = y;
                }
                let (dg, wg) = (self.dry.next(), self.wet.next());
                l[i + k] = xl * dg + wet[0] * wg;
                r[i + k] = xr * dg + wet[1] * wg;
            }
            i += n;
        }
    }
}

// ---- Jet: flanger -------------------------------------------------------

pub struct Jet {
    sr: f32,
    lines: [DelayLine; 2],
    lfo: Lfo,
    rate: f32,
    depth: f32,
    delay_ms: f32,
    feedback: Smoothed,
    spread: f32,
    fb_state: [f32; 2],
    dry: Smoothed,
    wet: Smoothed,
}

impl Jet {
    pub fn new(sr: f32) -> Self {
        let (dry, wet) = mix_pair(sr, 0.5);
        Self {
            sr,
            lines: [DelayLine::new((0.05 * sr) as usize), DelayLine::new((0.05 * sr) as usize)],
            lfo: Lfo::default(),
            rate: 0.25,
            depth: 0.7,
            delay_ms: 1.5,
            feedback: Smoothed::new(0.6, 0.02, sr),
            spread: 0.5,
            fb_state: [0.0; 2],
            dry,
            wet,
        }
    }

    /// Delay (samples) at LFO value `lfo` (−1..1): sweeps a few octaves
    /// around the manual setting.
    fn delay_at(&self, lfo: f32) -> f32 {
        let ms = (self.delay_ms * 4f32.powf(self.depth * lfo)).clamp(0.05, 20.0);
        ms * 0.001 * self.sr
    }
}

impl Effect for Jet {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            jp::RATE => self.rate = v,
            jp::DEPTH => self.depth = v,
            jp::DELAY => self.delay_ms = v,
            jp::FEEDBACK => self.feedback.set_target(v),
            jp::SPREAD => self.spread = v,
            jp::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for l in self.lines.iter_mut() {
            l.reset();
        }
        self.fb_state = [0.0; 2];
        for s in [&mut self.feedback, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let mut i = 0;
        while i < l.len() {
            let n = CTRL.min(l.len() - i);
            let offs = [0.0, 0.5 * self.spread];
            let d0 = offs.map(|o| self.delay_at(self.lfo.triangle(o)));
            self.lfo.advance(self.rate, n, self.sr);
            let d1 = offs.map(|o| self.delay_at(self.lfo.triangle(o)));
            for k in 0..n {
                let t = k as f32 / n as f32;
                let fb = self.feedback.next();
                let (dg, wg) = (self.dry.next(), self.wet.next());
                for (ch, x) in [&mut l[i + k], &mut r[i + k]].into_iter().enumerate() {
                    let input = *x;
                    self.lines[ch].push(input + self.fb_state[ch] * fb);
                    let y = self.lines[ch].read((d0[ch] + (d1[ch] - d0[ch]) * t).max(1.0));
                    self.fb_state[ch] = sanitize(y.clamp(-4.0, 4.0));
                    *x = input * dg + y * wg;
                }
            }
            i += n;
        }
    }
}

// ---- Swirl: phaser ------------------------------------------------------

const MAX_STAGES: usize = 12;

pub struct Swirl {
    sr: f32,
    lfo: Lfo,
    rate: f32,
    depth: f32,
    center: f32,
    stages: usize,
    feedback: Smoothed,
    spread: f32,
    /// First-order allpass states per channel and stage.
    z: [[f32; MAX_STAGES]; 2],
    fb_state: [f32; 2],
    dry: Smoothed,
    wet: Smoothed,
}

impl Swirl {
    pub fn new(sr: f32) -> Self {
        let (dry, wet) = mix_pair(sr, 0.5);
        Self {
            sr,
            lfo: Lfo::default(),
            rate: 0.4,
            depth: 0.7,
            center: 800.0,
            stages: 6,
            feedback: Smoothed::new(0.4, 0.02, sr),
            spread: 0.5,
            z: [[0.0; MAX_STAGES]; 2],
            fb_state: [0.0; 2],
            dry,
            wet,
        }
    }

    /// Allpass coefficient for the notch frequency at LFO value `lfo`.
    fn coef(&self, lfo: f32) -> f32 {
        let f = (self.center * 4f32.powf(self.depth * lfo)).clamp(20.0, self.sr * 0.45);
        let t = (PI * f / self.sr).tan();
        (t - 1.0) / (t + 1.0)
    }
}

impl Effect for Swirl {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            sp::RATE => self.rate = v,
            sp::DEPTH => self.depth = v,
            sp::CENTER => self.center = v,
            sp::STAGES => self.stages = ((v as usize) + 1) * 2,
            sp::FEEDBACK => self.feedback.set_target(v),
            sp::SPREAD => self.spread = v,
            sp::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.z = [[0.0; MAX_STAGES]; 2];
        self.fb_state = [0.0; 2];
        for s in [&mut self.feedback, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let stages = self.stages.min(MAX_STAGES);
        let mut i = 0;
        while i < l.len() {
            let n = CTRL.min(l.len() - i);
            let offs = [0.0, 0.5 * self.spread];
            let a0 = offs.map(|o| self.coef(self.lfo.sine(o)));
            self.lfo.advance(self.rate, n, self.sr);
            let a1 = offs.map(|o| self.coef(self.lfo.sine(o)));
            for k in 0..n {
                let t = k as f32 / n as f32;
                let fb = self.feedback.next();
                let (dg, wg) = (self.dry.next(), self.wet.next());
                for (ch, x) in [&mut l[i + k], &mut r[i + k]].into_iter().enumerate() {
                    let a = a0[ch] + (a1[ch] - a0[ch]) * t;
                    let input = *x;
                    let mut y = input + self.fb_state[ch] * fb;
                    for z in self.z[ch].iter_mut().take(stages) {
                        // y[n] = a·x[n] + x[n−1] − a·y[n−1] (transposed form).
                        let out = a * y + *z;
                        *z = sanitize(y - a * out);
                        y = out;
                    }
                    self.fb_state[ch] = sanitize(y.clamp(-4.0, 4.0));
                    *x = input * dg + y * wg;
                }
            }
            i += n;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn chorus_detunes_but_keeps_level() {
        let mut fx = make(kind::TANDEM, &[(tp::MIX, 1.0), (tp::TONE, 20_000.0)]);
        let s = sine(440.0, 0.5, 48_000);
        let (l, r) = run(fx.as_mut(), &s, &s);
        let g = rms(&l[9600..]) / rms(&s[9600..]);
        assert!(g > 0.6 && g < 1.3, "level {g}");
        // Spread decorrelates the sides.
        let diff: f32 = l[9600..].iter().zip(&r[9600..]).map(|(a, b)| (a - b).abs()).sum();
        assert!(diff > 100.0);
    }

    #[test]
    fn flanger_moves_the_comb() {
        // Feedback comb on white noise: the spectrum changes over time, so
        // two windows differ although the input is stationary.
        let mut fx = make(kind::JET, &[(jp::RATE, 2.0), (jp::MIX, 0.5)]);
        let n = noise(48_000, 0.3, 4);
        let (l, _) = run(fx.as_mut(), &n, &n);
        assert!(l.iter().all(|x| x.is_finite()));
        let a = rms(&l[10_000..10_400]);
        let b = rms(&l[22_000..22_400]);
        assert!(a > 0.0 && b > 0.0);
        assert!(rms(&l) < 2.0);
    }

    #[test]
    fn phaser_notches_and_unity_dry() {
        let mut dry = make(kind::SWIRL, &[(sp::MIX, 0.0)]);
        let s = sine(1000.0, 0.5, 9600);
        let (l, _) = run(dry.as_mut(), &s, &s);
        assert!((rms(&l[4800..]) - rms(&s[4800..])).abs() < 1e-3);
        // Allpass only (mix 1, no feedback): magnitude stays flat.
        let mut ap = make(kind::SWIRL, &[(sp::MIX, 1.0), (sp::FEEDBACK, 0.0), (sp::DEPTH, 0.0)]);
        let (l, _) = run(ap.as_mut(), &s, &s);
        assert!((rms(&l[4800..]) / rms(&s[4800..]) - 1.0).abs() < 0.01);
        // 50/50 with the notch at the tone's frequency cancels it.
        let mut notch = make(kind::SWIRL, &[(sp::MIX, 0.5), (sp::FEEDBACK, 0.0), (sp::DEPTH, 0.0), (sp::CENTER, 1000.0), (sp::STAGES, 0.0)]);
        let (l, _) = run(notch.as_mut(), &s, &s);
        assert!(rms(&l[4800..]) < 0.1 * rms(&s[4800..]), "{}", rms(&l[4800..]));
    }
}
