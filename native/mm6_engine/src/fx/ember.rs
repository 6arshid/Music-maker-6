//! Ember: distortion and saturation (tape, tube, hard clip, wavefolder),
//! 2× oversampled so the added harmonics do not alias back into the
//! audible band, with bias for even harmonics and a tilt tone control.

use std::f32::consts::FRAC_PI_2;

use super::specs::ember as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::DelayLine;
use crate::dsp::filter::{DcBlocker, EqSvf, EqType, SvfCoefs};
use crate::dsp::oversample::Oversampler2x;
pub use crate::dsp::oversample::LATENCY;
use crate::dsp::smooth::Smoothed;

pub struct Ember {
    sr: f32,
    mode: u8,
    drive: Smoothed,
    bias: Smoothed,
    output: Smoothed,
    dry: Smoothed,
    wet: Smoothed,
    os: [Oversampler2x; 2],
    dc: [DcBlocker; 2],
    tilt_lo: SvfCoefs,
    tilt_hi: SvfCoefs,
    tone: f32,
    eq: [[EqSvf; 2]; 2],
    /// Dry path delayed by the oversampler latency (keeps the mix aligned).
    dry_line: [DelayLine; 2],
}

impl Ember {
    pub fn new(sr: f32) -> Self {
        let mut e = Self {
            sr,
            mode: 0,
            drive: Smoothed::new(db_to_gain(12.0), 0.02, sr),
            bias: Smoothed::new(0.0, 0.02, sr),
            output: Smoothed::new(1.0, 0.02, sr),
            dry: Smoothed::new(0.0, 0.02, sr),
            wet: Smoothed::new(1.0, 0.02, sr),
            os: [Oversampler2x::default(), Oversampler2x::default()],
            dc: [DcBlocker::new(sr), DcBlocker::new(sr)],
            tilt_lo: SvfCoefs::default(),
            tilt_hi: SvfCoefs::default(),
            tone: 0.0,
            eq: [[EqSvf::default(); 2]; 2],
            dry_line: [DelayLine::new(LATENCY + 4), DelayLine::new(LATENCY + 4)],
        };
        e.set_param(p::TONE, 0.0);
        e
    }

    /// The waveshaper at the oversampled rate. `x` is already driven.
    #[inline]
    fn shape(mode: u8, x: f32, bias: f32) -> f32 {
        match mode {
            // Tape: smooth symmetric saturation (bias adds asymmetry).
            0 => (x + bias).tanh() - bias.tanh(),
            // Tube: softer on the negative half, even harmonics.
            1 => {
                let y = x + bias * 0.5;
                let s = if y >= 0.0 { 1.0 - (-y).exp() } else { -(1.0 - (y * 0.6).exp()) / 0.6 };
                s - if bias != 0.0 { 1.0 - (-bias * 0.5).exp() } else { 0.0 }
            }
            // Hard clip.
            2 => (x + bias).clamp(-1.0, 1.0) - bias.clamp(-1.0, 1.0),
            // Sine wavefolder.
            _ => ((x + bias) * FRAC_PI_2).sin() - (bias * FRAC_PI_2).sin(),
        }
    }
}

impl Effect for Ember {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::MODE => self.mode = v as u8,
            p::DRIVE => self.drive.set_target(db_to_gain(v)),
            p::BIAS => self.bias.set_target(v),
            p::TONE => {
                // Tilt around 1 kHz: ±6 dB shelves in opposite directions.
                self.tone = v;
                let g = v * 6.0;
                self.tilt_lo = SvfCoefs::new(EqType::LowShelf, 700.0, 0.6, -g, self.sr);
                self.tilt_hi = SvfCoefs::new(EqType::HighShelf, 1400.0, 0.6, g, self.sr);
            }
            p::OUTPUT => self.output.set_target(db_to_gain(v)),
            p::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for o in self.os.iter_mut() {
            o.reset();
        }
        for d in self.dc.iter_mut() {
            d.reset();
        }
        for l in self.dry_line.iter_mut() {
            l.reset();
        }
        self.eq = [[EqSvf::default(); 2]; 2];
        for s in [&mut self.drive, &mut self.bias, &mut self.output, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let tilt = self.tone.abs() > 1e-3;
        for i in 0..l.len() {
            let drive = self.drive.next();
            let bias = self.bias.next();
            // Keep the loudness roughly constant as drive rises.
            let comp = 1.0 / drive.sqrt().max(1.0);
            let out_g = self.output.next() * comp;
            let (dg, wg) = (self.dry.next(), self.wet.next());
            for (ch, x) in [&mut l[i], &mut r[i]].into_iter().enumerate() {
                let input = *x;
                self.dry_line[ch].push(input);
                let up = self.os[ch].upsample(input * drive);
                let shaped = [Self::shape(self.mode, up[0], bias), Self::shape(self.mode, up[1], bias)];
                let mut y = self.dc[ch].process(self.os[ch].downsample(shaped));
                if tilt {
                    let lo = self.eq[ch][0].process(&self.tilt_lo, y);
                    y = self.eq[ch][1].process(&self.tilt_hi, lo);
                }
                *x = self.dry_line[ch].tap(LATENCY) * dg + y * out_g * wg;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    /// Level of harmonic `h` of a 500 Hz tone relative to the fundamental.
    fn harmonic(x: &[f32], h: f32) -> f32 {
        let at = |f: f32| {
            let (mut re, mut im) = (0.0f64, 0.0f64);
            for (i, v) in x.iter().enumerate() {
                let w = std::f64::consts::TAU * f as f64 * i as f64 / SR as f64;
                re += *v as f64 * w.cos();
                im += *v as f64 * w.sin();
            }
            (re * re + im * im).sqrt() as f32
        };
        db(at(500.0 * h) / at(500.0))
    }

    #[test]
    fn more_drive_more_harmonics() {
        let s = sine(500.0, 0.5, 19_200);
        let mut soft = make(kind::EMBER, &[(p::DRIVE, 0.0)]);
        let mut hot = make(kind::EMBER, &[(p::DRIVE, 24.0)]);
        let (a, _) = run(soft.as_mut(), &s, &s);
        let (b, _) = run(hot.as_mut(), &s, &s);
        let h3a = harmonic(&a[9600..], 3.0);
        let h3b = harmonic(&b[9600..], 3.0);
        assert!(h3b > h3a + 10.0, "3rd harmonic {h3a} → {h3b}");
        assert!(peak(&b) < 1.2);
    }

    #[test]
    fn bias_adds_even_harmonics() {
        let s = sine(500.0, 0.5, 19_200);
        let mut sym = make(kind::EMBER, &[(p::DRIVE, 18.0), (p::BIAS, 0.0)]);
        let mut asym = make(kind::EMBER, &[(p::DRIVE, 18.0), (p::BIAS, 0.6)]);
        let (a, _) = run(sym.as_mut(), &s, &s);
        let (b, _) = run(asym.as_mut(), &s, &s);
        assert!(harmonic(&b[9600..], 2.0) > harmonic(&a[9600..], 2.0) + 15.0);
    }

    #[test]
    fn mix_zero_is_the_dry_signal_delayed_by_nothing() {
        let mut fx = make(kind::EMBER, &[(p::MIX, 0.0)]);
        let s = sine(300.0, 0.4, 4800);
        let (l, _) = run(fx.as_mut(), &s, &s);
        // The dry path is delayed by the oversampler latency only.
        for i in LATENCY..4800 {
            assert!((l[i] - s[i - LATENCY]).abs() < 1e-6);
        }
    }

    #[test]
    fn every_mode_stays_bounded() {
        let n = noise(9600, 1.0, 8);
        for mode in 0..4 {
            let mut fx = make(kind::EMBER, &[(p::MODE, mode as f32), (p::DRIVE, 48.0), (p::BIAS, 1.0)]);
            let (l, _) = run(fx.as_mut(), &n, &n);
            assert!(peak(&l) < 2.0, "mode {mode}: {}", peak(&l));
        }
    }
}
