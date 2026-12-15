//! Press: feed-forward compressor with soft knee, peak or RMS detection,
//! external key with a high-pass and parallel mix.

use super::dynamics::{compress_db, key_source, level_db, GainSmoother, KeyFilter};
use super::specs::press as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::time_coef;
use crate::dsp::smooth::Smoothed;

pub struct Press {
    sr: f32,
    threshold: f32,
    ratio: f32,
    knee: f32,
    external: bool,
    rms: bool,
    attack: f32,
    release: f32,
    makeup: Smoothed,
    mix: Smoothed,
    key: KeyFilter,
    smoother: GainSmoother,
    ms: f32,
    ms_coef: f32,
}

impl Press {
    pub fn new(sr: f32) -> Self {
        Self {
            sr,
            threshold: -18.0,
            ratio: 4.0,
            knee: 6.0,
            external: false,
            rms: true,
            attack: 10.0,
            release: 120.0,
            makeup: Smoothed::new(1.0, 0.02, sr),
            mix: Smoothed::new(1.0, 0.02, sr),
            key: KeyFilter::default(),
            smoother: GainSmoother::default(),
            ms: 0.0,
            ms_coef: time_coef(8.0, sr),
        }
    }
}

impl Effect for Press {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::THRESHOLD => self.threshold = v,
            p::RATIO => self.ratio = v,
            p::ATTACK => self.attack = v,
            p::RELEASE => self.release = v,
            p::KNEE => self.knee = v,
            p::MAKEUP => self.makeup.set_target(db_to_gain(v)),
            p::MIX => self.mix.set_target(v),
            p::KEY => self.external = v >= 0.5,
            p::KEY_HPF => self.key.set_highpass(v, self.sr),
            p::DETECT => self.rms = v >= 0.5,
            _ => {}
        }
        self.smoother.set(self.attack, self.release, self.sr);
    }

    fn reset(&mut self) {
        self.key.reset();
        self.smoother.reset();
        self.ms = 0.0;
        self.makeup.snap(self.makeup.target());
        self.mix.snap(self.mix.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, tap: &FxTap) {
        let ext = key_source(self.external, ctx.sc_connected);
        let (mut max_gr, mut in_pk, mut out_pk) = (0.0f32, 0.0f32, 0.0f32);
        for i in 0..l.len() {
            let (kl, kr) = if ext { (ctx.sc_l[i], ctx.sc_r[i]) } else { (l[i], r[i]) };
            let (kl, kr) = self.key.process(kl, kr);
            let level = if self.rms {
                let sq = (kl * kl).max(kr * kr);
                self.ms = sq + (self.ms - sq) * self.ms_coef;
                self.ms.sqrt()
            } else {
                kl.abs().max(kr.abs())
            };
            let target = compress_db(level_db(level), self.threshold, self.ratio, self.knee);
            let gr = self.smoother.process(target);
            let m = self.mix.next();
            let g = (1.0 - m) + m * db_to_gain(gr) * self.makeup.next();
            in_pk = in_pk.max(l[i].abs()).max(r[i].abs());
            l[i] *= g;
            r[i] *= g;
            out_pk = out_pk.max(l[i].abs()).max(r[i].abs());
            max_gr = max_gr.min(gr);
        }
        tap.set_readout(0, -max_gr);
        tap.set_readout(1, level_db(in_pk));
        tap.set_readout(2, level_db(out_pk));
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    /// Output level (dB) for a steady 1 kHz sine at `level_db`.
    fn steady(fx: &mut dyn Effect, in_db: f32) -> f32 {
        let s = sine(1000.0, db_to_gain(in_db), 48_000);
        let (l, _) = run(fx, &s, &s);
        db(rms(&l[24_000..]) * std::f32::consts::SQRT_2)
    }

    #[test]
    fn static_curve_follows_threshold_and_ratio() {
        // Hard knee, peak detection, fast times: steady-state gain matches
        // the static curve.
        let mut fx = make(kind::PRESS, &[(p::THRESHOLD, -20.0), (p::RATIO, 4.0), (p::KNEE, 0.0), (p::DETECT, 0.0), (p::ATTACK, 1.0), (p::RELEASE, 50.0)]);
        assert!((steady(fx.as_mut(), -30.0) + 30.0).abs() < 0.3, "below threshold untouched");
        let out = steady(fx.as_mut(), -8.0);
        assert!((out + 17.0).abs() < 1.5, "−8 dB in → about −17 dB out, got {out}");
    }

    #[test]
    fn makeup_and_mix() {
        let mut fx = make(kind::PRESS, &[(p::THRESHOLD, 0.0), (p::MAKEUP, 6.0)]);
        assert!((steady(fx.as_mut(), -20.0) + 14.0).abs() < 0.3);
        let mut dry = make(kind::PRESS, &[(p::THRESHOLD, -60.0), (p::RATIO, 20.0), (p::MIX, 0.0)]);
        assert!((steady(dry.as_mut(), -10.0) + 10.0).abs() < 0.1, "mix 0 is dry");
    }

    #[test]
    fn external_key_drives_the_gain() {
        let mut fx = make(kind::PRESS, &[(p::THRESHOLD, -30.0), (p::RATIO, 10.0), (p::KEY, 1.0), (p::ATTACK, 1.0)]);
        let music = sine(500.0, 0.1, 48_000);
        let quiet = vec![0.0f32; 48_000];
        let loud = sine(60.0, 0.9, 48_000);
        let (a, _) = run_sc(fx.as_mut(), &music, &music, Some((&quiet, &quiet)));
        let (b, _) = run_sc(fx.as_mut(), &music, &music, Some((&loud, &loud)));
        assert!(rms(&a[24_000..]) > 0.06, "silent key leaves the signal alone");
        assert!(rms(&b[24_000..]) < 0.02, "loud key ducks it");
        // Not connected: falls back to the signal itself.
        let (c, _) = run(fx.as_mut(), &music, &music);
        assert!(rms(&c[24_000..]) > 0.02);
    }

    #[test]
    fn attack_shapes_the_onset() {
        let mut slow = make(kind::PRESS, &[(p::THRESHOLD, -40.0), (p::RATIO, 20.0), (p::ATTACK, 100.0), (p::DETECT, 0.0)]);
        let mut fast = make(kind::PRESS, &[(p::THRESHOLD, -40.0), (p::RATIO, 20.0), (p::ATTACK, 0.1), (p::DETECT, 0.0)]);
        let s = sine(1000.0, 0.5, 4800);
        let (a, _) = run(slow.as_mut(), &s, &s);
        let (b, _) = run(fast.as_mut(), &s, &s);
        assert!(peak(&a[..480]) > peak(&b[..480]) * 2.0);
    }
}
