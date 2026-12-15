//! Sluice: noise gate with hold, hysteresis, range and a filtered
//! (optionally external) key.

use super::dynamics::{key_source, level_db};
use super::specs::sluice as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::{time_coef, Follower};
use crate::dsp::filter::{EqSvf, EqType, SvfCoefs};

pub struct Sluice {
    sr: f32,
    threshold: f32,
    floor: f32,
    hysteresis: f32,
    hold: usize,
    att: f32,
    rel: f32,
    external: bool,
    listen: bool,
    hp: SvfCoefs,
    lp: SvfCoefs,
    hp_on: bool,
    lp_on: bool,
    f_hp: EqSvf,
    f_lp: EqSvf,
    det: Follower,
    open: bool,
    hold_left: usize,
    gain: f32,
}

impl Sluice {
    pub fn new(sr: f32) -> Self {
        let mut det = Follower::default();
        det.set(0.05, 8.0, sr);
        Self {
            sr,
            threshold: -40.0,
            floor: db_to_gain(-60.0),
            hysteresis: 4.0,
            hold: 0,
            att: time_coef(1.0, sr),
            rel: time_coef(150.0, sr),
            external: false,
            listen: false,
            hp: SvfCoefs::default(),
            lp: SvfCoefs::default(),
            hp_on: false,
            lp_on: false,
            f_hp: EqSvf::default(),
            f_lp: EqSvf::default(),
            det,
            open: false,
            hold_left: 0,
            gain: db_to_gain(-60.0),
        }
    }
}

impl Effect for Sluice {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::THRESHOLD => self.threshold = v,
            p::RANGE => self.floor = if v <= -89.5 { 0.0 } else { db_to_gain(v) },
            p::ATTACK => self.att = time_coef(v, self.sr),
            p::HOLD => self.hold = (v * 0.001 * self.sr) as usize,
            p::RELEASE => self.rel = time_coef(v, self.sr),
            p::HYSTERESIS => self.hysteresis = v,
            p::KEY => self.external = v >= 0.5,
            p::KEY_HPF => {
                self.hp_on = v > 20.5;
                self.hp = SvfCoefs::new(EqType::HighPass, v, 0.707, 0.0, self.sr);
            }
            p::KEY_LPF => {
                self.lp_on = v < 19_500.0;
                self.lp = SvfCoefs::new(EqType::LowPass, v, 0.707, 0.0, self.sr);
            }
            p::LISTEN => self.listen = v >= 0.5,
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.f_hp.reset();
        self.f_lp.reset();
        self.det.reset();
        self.open = false;
        self.hold_left = 0;
        self.gain = self.floor;
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, tap: &FxTap) {
        let ext = key_source(self.external, ctx.sc_connected);
        let close_at = self.threshold - self.hysteresis;
        let (mut min_g, mut key_pk) = (1.0f32, 0.0f32);
        for i in 0..l.len() {
            let mut k = if ext { 0.5 * (ctx.sc_l[i] + ctx.sc_r[i]) } else { 0.5 * (l[i] + r[i]) };
            if self.hp_on {
                k = self.f_hp.process(&self.hp, k);
            }
            if self.lp_on {
                k = self.f_lp.process(&self.lp, k);
            }
            let e = self.det.process(k);
            key_pk = key_pk.max(e);
            let e_db = level_db(e);
            if e_db > self.threshold {
                self.open = true;
                self.hold_left = self.hold;
            } else if e_db < close_at {
                if self.hold_left > 0 {
                    self.hold_left -= 1;
                } else {
                    self.open = false;
                }
            }
            let (target, c) = if self.open { (1.0, self.att) } else { (self.floor, self.rel) };
            self.gain = target + (self.gain - target) * c;
            min_g = min_g.min(self.gain);
            if self.listen {
                l[i] = k;
                r[i] = k;
            } else {
                l[i] *= self.gain;
                r[i] *= self.gain;
            }
        }
        tap.set_readout(0, -level_db(min_g));
        tap.set_readout(1, level_db(key_pk));
        tap.set_readout(2, if self.open { 1.0 } else { 0.0 });
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn closes_on_quiet_and_opens_on_loud() {
        let mut fx = make(kind::SLUICE, &[(p::THRESHOLD, -30.0), (p::RANGE, -90.0), (p::RELEASE, 5.0), (p::HOLD, 0.0)]);
        let quiet = sine(300.0, 0.003, 24_000); // about −50 dB
        let loud = sine(300.0, 0.3, 24_000);
        let (a, _) = run(fx.as_mut(), &quiet, &quiet);
        assert!(peak(&a[12_000..]) < 1e-4, "closed: {}", peak(&a[12_000..]));
        let (b, _) = run(fx.as_mut(), &loud, &loud);
        assert!(peak(&b[12_000..]) > 0.29);
    }

    #[test]
    fn range_limits_attenuation() {
        let mut fx = make(kind::SLUICE, &[(p::THRESHOLD, -20.0), (p::RANGE, -12.0)]);
        let quiet = sine(300.0, 0.01, 48_000);
        let (a, _) = run(fx.as_mut(), &quiet, &quiet);
        let g = peak(&a[40_000..]) / 0.01;
        assert!((db(g) + 12.0).abs() < 0.5, "{}", db(g));
    }

    #[test]
    fn hold_keeps_it_open() {
        let mut fx = make(kind::SLUICE, &[(p::THRESHOLD, -30.0), (p::RANGE, -90.0), (p::HOLD, 200.0), (p::RELEASE, 5.0)]);
        let mut s = sine(300.0, 0.3, 4800);
        s.extend(vec![0.001f32; 19_200]); // quiet for 400 ms
        let (a, _) = run(fx.as_mut(), &s, &s);
        // 100 ms into the quiet part the hold still keeps it open…
        assert!(a[4800 + 4800] > 0.0009);
        // …and well after the hold it is closed.
        assert!(a[a.len() - 1] < 1e-6, "{}", a[a.len() - 1]);
    }

    #[test]
    fn external_key_opens_the_gate() {
        let mut fx = make(kind::SLUICE, &[(p::THRESHOLD, -30.0), (p::RANGE, -90.0), (p::KEY, 1.0)]);
        let pad = sine(200.0, 0.2, 24_000);
        let silent = vec![0.0f32; 24_000];
        let hits = sine(80.0, 0.8, 24_000);
        let (a, _) = run_sc(fx.as_mut(), &pad, &pad, Some((&silent, &silent)));
        assert!(peak(&a[12_000..]) < 1e-3);
        let (b, _) = run_sc(fx.as_mut(), &pad, &pad, Some((&hits, &hits)));
        assert!(peak(&b[12_000..]) > 0.19);
    }
}
