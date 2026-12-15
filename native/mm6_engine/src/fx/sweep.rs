//! Sweep: resonant multimode filter (12/24 dB low/high-pass, band pass,
//! notch) with drive, an LFO (free or tempo-synced) and an envelope
//! follower that moves the cutoff (auto-wah).

use super::dynamics::level_db;
use super::specs::sweep as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::{Follower, Lfo};
use crate::dsp::smooth::Smoothed;
use crate::dsp::svf::{FilterMode, Svf};
use crate::PPQ;

const CTRL: usize = 16;
/// LFO divisions in quarter notes (1/16 … 4/1).
const LFO_BEATS: [f32; 7] = [0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0];

pub struct Sweep {
    sr: f32,
    mode: u8,
    cutoff: f32,
    resonance: f32,
    drive: Smoothed,
    lfo: Lfo,
    lfo_rate: f32,
    lfo_sync: bool,
    lfo_div: usize,
    lfo_depth: f32,
    env_amount: f32,
    follower: Follower,
    /// Two stages per channel (the second only for 24 dB modes).
    f: [[Svf; 2]; 2],
    /// Smoothed log2 cutoff (Hz).
    cur: f32,
    dry: Smoothed,
    wet: Smoothed,
}

impl Sweep {
    pub fn new(sr: f32) -> Self {
        let mut follower = Follower::default();
        follower.set(5.0, 150.0, sr);
        Self {
            sr,
            mode: 1,
            cutoff: 2000.0,
            resonance: 0.2,
            drive: Smoothed::new(1.0, 0.02, sr),
            lfo: Lfo::default(),
            lfo_rate: 1.0,
            lfo_sync: false,
            lfo_div: 2,
            lfo_depth: 0.0,
            env_amount: 0.0,
            follower,
            f: [[Svf::new(); 2]; 2],
            cur: 2000f32.log2(),
            dry: Smoothed::new(0.0, 0.02, sr),
            wet: Smoothed::new(1.0, 0.02, sr),
        }
    }

    fn modes(&self) -> (FilterMode, bool) {
        match self.mode {
            0 => (FilterMode::LowPass, false),
            1 => (FilterMode::LowPass, true),
            2 => (FilterMode::HighPass, false),
            3 => (FilterMode::HighPass, true),
            4 => (FilterMode::BandPass, false),
            _ => (FilterMode::Notch, false),
        }
    }
}

impl Effect for Sweep {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::MODE => self.mode = v as u8,
            p::CUTOFF => self.cutoff = v,
            p::RESONANCE => self.resonance = v,
            p::DRIVE => self.drive.set_target(db_to_gain(v)),
            p::LFO_RATE => self.lfo_rate = v,
            p::LFO_SYNC => self.lfo_sync = v >= 0.5,
            p::LFO_DIV => self.lfo_div = (v as usize).min(LFO_BEATS.len() - 1),
            p::LFO_DEPTH => self.lfo_depth = v,
            p::ENV_AMOUNT => self.env_amount = v,
            p::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for side in self.f.iter_mut() {
            for s in side.iter_mut() {
                s.reset();
            }
        }
        self.follower.reset();
        self.cur = self.cutoff.log2();
        for s in [&mut self.drive, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, _tap: &FxTap) {
        let (mode, cascade) = self.modes();
        // Resonance on the last stage only, so 24 dB stays controllable.
        let res2 = if cascade { self.resonance } else { 0.0 };
        let res1 = if cascade { 0.0 } else { self.resonance };
        let glide = 1.0 - (-(CTRL as f32) / (0.01 * self.sr)).exp();
        if self.lfo_sync && ctx.playing {
            // Lock the phase to the song position.
            let beats = ctx.position / PPQ as f64;
            self.lfo.phase = (beats / LFO_BEATS[self.lfo_div] as f64).fract() as f32;
        }
        let hz = if self.lfo_sync { 1.0 / (LFO_BEATS[self.lfo_div] * ctx.beat_seconds()) } else { self.lfo_rate };
        let mut i = 0;
        while i < l.len() {
            let n = CTRL.min(l.len() - i);
            // Envelope of the chunk (mapped from −48..0 dB to 0..1).
            let mut env = 0.0f32;
            for k in 0..n {
                env = env.max(self.follower.process(0.5 * (l[i + k] + r[i + k])));
            }
            let env01 = ((level_db(env) + 48.0) / 48.0).clamp(0.0, 1.0);
            let target = self.cutoff.log2() + self.lfo.sine(0.0) * self.lfo_depth + env01 * self.env_amount;
            self.lfo.advance(hz, n, self.sr);
            self.cur += (target - self.cur) * glide;
            let fc = self.cur.exp2().clamp(20.0, self.sr * 0.45);
            for side in self.f.iter_mut() {
                side[0].set(mode, fc, res1, self.sr);
                side[1].set(mode, fc, res2, self.sr);
            }
            for k in 0..n {
                let d = self.drive.next();
                let (dg, wg) = (self.dry.next(), self.wet.next());
                for (ch, x) in [&mut l[i + k], &mut r[i + k]].into_iter().enumerate() {
                    let input = *x;
                    let driven = if d > 1.0001 { (input * d).tanh() / d.sqrt() } else { input };
                    let mut y = self.f[ch][0].process(driven);
                    if cascade {
                        y = self.f[ch][1].process(y);
                    }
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

    fn gain(fx: &mut dyn Effect, f: f32) -> f32 {
        let s = sine(f, 0.3, 24_000);
        let (l, _) = run(fx, &s, &s);
        db(rms(&l[12_000..]) / rms(&s[12_000..]))
    }

    #[test]
    fn lowpass_24_is_steeper_than_12() {
        let mut a = make(kind::SWEEP, &[(p::MODE, 0.0), (p::CUTOFF, 500.0), (p::RESONANCE, 0.0)]);
        let mut b = make(kind::SWEEP, &[(p::MODE, 1.0), (p::CUTOFF, 500.0), (p::RESONANCE, 0.0)]);
        let ga = gain(a.as_mut(), 4000.0);
        let gb = gain(b.as_mut(), 4000.0);
        assert!(ga < -30.0 && gb < ga - 25.0, "{ga} {gb}");
        assert!(gain(b.as_mut(), 60.0).abs() < 0.5);
    }

    #[test]
    fn highpass_and_notch() {
        let mut hp = make(kind::SWEEP, &[(p::MODE, 3.0), (p::CUTOFF, 2000.0)]);
        assert!(gain(hp.as_mut(), 200.0) < -40.0);
        let mut notch = make(kind::SWEEP, &[(p::MODE, 5.0), (p::CUTOFF, 1000.0), (p::RESONANCE, 0.0)]);
        assert!(gain(notch.as_mut(), 1000.0) < -25.0);
    }

    #[test]
    fn lfo_moves_the_cutoff() {
        let mut fx = make(kind::SWEEP, &[(p::MODE, 1.0), (p::CUTOFF, 1000.0), (p::LFO_RATE, 2.0), (p::LFO_DEPTH, 3.0)]);
        let s = sine(2000.0, 0.3, 48_000);
        let (l, _) = run(fx.as_mut(), &s, &s);
        let windows: Vec<f32> = l.chunks(2400).map(rms).collect();
        let max = windows.iter().cloned().fold(0.0, f32::max);
        let min = windows.iter().cloned().fold(1.0, f32::min);
        assert!(db(max / min.max(1e-6)) > 12.0, "the level swings as the cutoff moves");
    }

    #[test]
    fn envelope_opens_the_filter() {
        let mut fx = make(kind::SWEEP, &[(p::MODE, 1.0), (p::CUTOFF, 200.0), (p::ENV_AMOUNT, 4.0)]);
        let quiet = sine(2000.0, 0.004, 24_000);
        let loud = sine(2000.0, 0.8, 24_000);
        let gq = {
            let (l, _) = run(fx.as_mut(), &quiet, &quiet);
            rms(&l[12_000..]) / rms(&quiet[12_000..])
        };
        let gl = {
            let (l, _) = run(fx.as_mut(), &loud, &loud);
            rms(&l[12_000..]) / rms(&loud[12_000..])
        };
        assert!(gl > gq * 10.0, "{gq} {gl}");
    }
}
