//! Ceiling: zero-latency brickwall limiter. The gain drops instantly to
//! whatever keeps each sample under the ceiling and recovers with the
//! release time; a final clamp guarantees the ceiling.

use super::dynamics::level_db;
use super::specs::ceiling as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::time_coef;
use crate::dsp::smooth::Smoothed;

pub struct Ceiling {
    sr: f32,
    gain: Smoothed,
    ceiling: Smoothed,
    rel: f32,
    link: f32,
    env_l: f32,
    env_r: f32,
}

impl Ceiling {
    pub fn new(sr: f32) -> Self {
        Self {
            sr,
            gain: Smoothed::new(1.0, 0.02, sr),
            ceiling: Smoothed::new(db_to_gain(-0.3), 0.02, sr),
            rel: time_coef(60.0, sr),
            link: 1.0,
            env_l: 1.0,
            env_r: 1.0,
        }
    }

    #[inline]
    fn follow(env: f32, target: f32, rel: f32) -> f32 {
        if target < env {
            target
        } else {
            target + (env - target) * rel
        }
    }
}

impl Effect for Ceiling {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::GAIN => self.gain.set_target(db_to_gain(v)),
            p::CEILING => self.ceiling.set_target(db_to_gain(v)),
            p::RELEASE => self.rel = time_coef(v, self.sr),
            p::LINK => self.link = v,
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.env_l = 1.0;
        self.env_r = 1.0;
        self.gain.snap(self.gain.target());
        self.ceiling.snap(self.ceiling.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, tap: &FxTap) {
        let (mut min_g, mut in_pk, mut out_pk) = (1.0f32, 0.0f32, 0.0f32);
        for i in 0..l.len() {
            let g_in = self.gain.next();
            let c = self.ceiling.next();
            let (xl, xr) = (l[i] * g_in, r[i] * g_in);
            let (al, ar) = (xl.abs(), xr.abs());
            in_pk = in_pk.max(al).max(ar);
            let tl = if al > c { c / al } else { 1.0 };
            let tr = if ar > c { c / ar } else { 1.0 };
            self.env_l = Self::follow(self.env_l, tl, self.rel);
            self.env_r = Self::follow(self.env_r, tr, self.rel);
            let linked = self.env_l.min(self.env_r);
            let gl = self.env_l + (linked - self.env_l) * self.link;
            let gr = self.env_r + (linked - self.env_r) * self.link;
            l[i] = (xl * gl).clamp(-c, c);
            r[i] = (xr * gr).clamp(-c, c);
            out_pk = out_pk.max(l[i].abs()).max(r[i].abs());
            min_g = min_g.min(gl.min(gr));
        }
        tap.set_readout(0, -level_db(min_g));
        tap.set_readout(1, level_db(in_pk));
        tap.set_readout(2, level_db(out_pk));
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn never_exceeds_the_ceiling() {
        let mut fx = make(kind::CEILING, &[(p::GAIN, 18.0), (p::CEILING, -1.0)]);
        let n = noise(48_000, 1.0, 5);
        let (l, r) = run(fx.as_mut(), &n, &n);
        let c = db_to_gain(-1.0);
        // After the parameter ramps settle (a few ms).
        assert!(peak(&l[2000..]) <= c + 1e-6);
        assert!(peak(&r[2000..]) <= c + 1e-6);
        assert!(peak(&l[2000..]) > c * 0.99, "it is driven into the ceiling");
    }

    #[test]
    fn quiet_signals_pass_unchanged() {
        let mut fx = make(kind::CEILING, &[]);
        let s = sine(440.0, 0.2, 9600);
        let (l, _) = run(fx.as_mut(), &s, &s);
        for (a, b) in l.iter().zip(&s) {
            assert!((a - b).abs() < 1e-6);
        }
    }

    #[test]
    fn release_recovers_gain() {
        let mut fx = make(kind::CEILING, &[(p::CEILING, -6.0), (p::RELEASE, 10.0)]);
        let mut s = vec![0.9f32; 4800];
        s.extend(std::iter::repeat_n(0.1, 48_000));
        let (l, _) = run(fx.as_mut(), &s, &s);
        assert!(l[100] <= db_to_gain(-6.0) + 1e-6);
        assert!((l[l.len() - 1] - 0.1).abs() < 1e-3, "back to unity: {}", l[l.len() - 1]);
    }

    #[test]
    fn unlinked_channels_limit_separately() {
        let mut fx = make(kind::CEILING, &[(p::CEILING, -6.0), (p::LINK, 0.0)]);
        let loud = vec![0.9f32; 9600];
        let soft = vec![0.1f32; 9600];
        let (l, r) = run(fx.as_mut(), &loud, &soft);
        assert!(l[9000] <= db_to_gain(-6.0) + 1e-6);
        assert!((r[9000] - 0.1).abs() < 1e-4);
        let mut linked = make(kind::CEILING, &[(p::CEILING, -6.0), (p::LINK, 1.0)]);
        let (_, r2) = run(linked.as_mut(), &loud, &soft);
        assert!(r2[9000] < 0.06, "linked: the soft side follows");
    }
}
