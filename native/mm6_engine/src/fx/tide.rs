//! Tide: sidechain ducker. Either a sidechain key pushes the level down
//! (kick ducking a bass, a voice ducking music), or a tempo-synced curve
//! pumps it on every beat division without any key.

use super::dynamics::{key_source, level_db, KeyFilter};
use super::specs::tide as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::{time_coef, Follower};
use crate::dsp::smooth::Smoothed;
use crate::PPQ;

/// Pump divisions in quarter notes (1/16 … 1/1).
const PUMP_BEATS: [f64; 5] = [0.25, 0.5, 1.0, 2.0, 4.0];
/// Key range (dB above the threshold) over which the full depth is reached.
const KNEE_DB: f32 = 6.0;

pub struct Tide {
    sr: f32,
    tempo_mode: bool,
    threshold: f32,
    depth: f32,
    att: f32,
    rel: f32,
    hold: usize,
    rate: usize,
    shape: f32,
    mix: Smoothed,
    key: KeyFilter,
    det: Follower,
    red: f32,
    hold_left: usize,
}

impl Tide {
    pub fn new(sr: f32) -> Self {
        let mut det = Follower::default();
        det.set(0.3, 40.0, sr);
        Self {
            sr,
            tempo_mode: false,
            threshold: -24.0,
            depth: 18.0,
            att: time_coef(5.0, sr),
            rel: time_coef(250.0, sr),
            hold: 0,
            rate: 2,
            shape: 0.5,
            mix: Smoothed::new(1.0, 0.02, sr),
            key: KeyFilter::default(),
            det,
            red: 0.0,
            hold_left: 0,
        }
    }

    /// Reduction (dB ≥ 0) of the tempo curve at beat phase `t` (0..1).
    fn pump_curve(&self, t: f32) -> f32 {
        let power = 0.4 + self.shape * 5.0;
        self.depth * (1.0 - t).max(0.0).powf(power)
    }
}

impl Effect for Tide {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::SOURCE => self.tempo_mode = v >= 0.5,
            p::THRESHOLD => self.threshold = v,
            p::DEPTH => self.depth = v,
            p::ATTACK => self.att = time_coef(v, self.sr),
            p::HOLD => self.hold = (v * 0.001 * self.sr) as usize,
            p::RELEASE => self.rel = time_coef(v, self.sr),
            p::KEY_HPF => self.key.set_highpass(v, self.sr),
            p::RATE => self.rate = (v as usize).min(PUMP_BEATS.len() - 1),
            p::SHAPE => self.shape = v,
            p::MIX => self.mix.set_target(v),
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.key.reset();
        self.det.reset();
        self.red = 0.0;
        self.hold_left = 0;
        self.mix.snap(self.mix.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, tap: &FxTap) {
        let ext = key_source(true, ctx.sc_connected);
        let ticks_per_frame = ctx.tempo / 60.0 * PPQ as f64 / ctx.sr as f64;
        let div = PUMP_BEATS[self.rate] * PPQ as f64;
        let (mut max_red, mut key_pk) = (0.0f32, 0.0f32);
        for i in 0..l.len() {
            let target = if self.tempo_mode {
                if ctx.playing {
                    let pos = ctx.position + i as f64 * ticks_per_frame;
                    self.pump_curve((pos / div).fract() as f32)
                } else {
                    0.0
                }
            } else {
                let (kl, kr) = if ext { (ctx.sc_l[i], ctx.sc_r[i]) } else { (l[i], r[i]) };
                let (kl, kr) = self.key.process(kl, kr);
                let e = self.det.process(kl.abs().max(kr.abs()));
                key_pk = key_pk.max(e);
                self.depth * ((level_db(e) - self.threshold) / KNEE_DB).clamp(0.0, 1.0)
            };
            if target > self.red {
                self.red = target + (self.red - target) * self.att;
                self.hold_left = self.hold;
            } else if self.tempo_mode {
                // The curve itself is the recovery.
                self.red = target;
            } else if self.hold_left > 0 {
                self.hold_left -= 1;
            } else {
                self.red = target + (self.red - target) * self.rel;
            }
            let m = self.mix.next();
            let g = (1.0 - m) + m * db_to_gain(-self.red);
            l[i] *= g;
            r[i] *= g;
            max_red = max_red.max(self.red);
        }
        tap.set_readout(0, max_red);
        tap.set_readout(1, level_db(key_pk));
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn key_ducks_by_the_depth() {
        let mut fx = make(kind::TIDE, &[(p::THRESHOLD, -30.0), (p::DEPTH, 12.0)]);
        let music = sine(400.0, 0.5, 48_000);
        let kick = sine(60.0, 0.9, 48_000);
        let (a, _) = run_sc(fx.as_mut(), &music, &music, Some((&kick, &kick)));
        let g = rms(&a[24_000..]) / rms(&music[24_000..]);
        assert!((db(g) + 12.0).abs() < 0.6, "{} dB", db(g));
    }

    #[test]
    fn quiet_key_leaves_signal_alone_and_release_recovers() {
        let mut fx = make(kind::TIDE, &[(p::THRESHOLD, -30.0), (p::DEPTH, 20.0), (p::RELEASE, 50.0), (p::HOLD, 0.0)]);
        let music = sine(400.0, 0.5, 48_000);
        let mut key = sine(60.0, 0.9, 9600);
        key.extend(vec![0.0f32; 38_400]);
        let (a, _) = run_sc(fx.as_mut(), &music, &music, Some((&key, &key)));
        assert!(rms(&a[4800..9600]) < 0.1 * rms(&music[4800..9600]) * 1.5);
        assert!((rms(&a[40_000..]) - rms(&music[40_000..])).abs() < 0.01);
    }

    #[test]
    fn tempo_mode_pumps_on_the_beat() {
        // 120 BPM, quarter notes: the level dips at each beat and recovers.
        let mut fx = make(kind::TIDE, &[(p::SOURCE, 1.0), (p::DEPTH, 24.0), (p::ATTACK, 0.5)]);
        let dc = vec![0.5f32; 48_000];
        let (a, _) = run(fx.as_mut(), &dc, &dc);
        // Beat starts every 24 000 frames; just after one the level is low,
        // late in the beat it is nearly back.
        assert!(a[24_000 + 200] < 0.1, "{}", a[24_000 + 200]);
        assert!(a[24_000 + 20_000] > 0.45, "{}", a[24_000 + 20_000]);
    }
}
