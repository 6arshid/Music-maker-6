//! Tame: de-esser. A high-passed copy of the signal measures sibilance;
//! above the threshold either only the band above the frequency (split
//! band) or the whole signal (wide band) is turned down.

use super::dynamics::{level_db, GainSmoother};
use super::specs::tame as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::Follower;
use crate::dsp::filter::{EqSvf, EqType, SvfCoefs};

/// Fixed ratio above the threshold (4:1).
const SLOPE: f32 = 0.75;

pub struct Tame {
    sr: f32,
    threshold: f32,
    range: f32,
    split: bool,
    listen: bool,
    det_c: SvfCoefs,
    split_c: SvfCoefs,
    det: EqSvf,
    lo: [EqSvf; 2],
    band: [EqSvf; 2],
    env: Follower,
    smoother: GainSmoother,
}

impl Tame {
    pub fn new(sr: f32) -> Self {
        let mut env = Follower::default();
        env.set(0.5, 40.0, sr);
        let mut smoother = GainSmoother::default();
        smoother.set(1.0, 60.0, sr);
        let mut t = Self {
            sr,
            threshold: -30.0,
            range: 8.0,
            split: true,
            listen: false,
            det_c: SvfCoefs::default(),
            split_c: SvfCoefs::default(),
            det: EqSvf::default(),
            lo: [EqSvf::default(); 2],
            band: [EqSvf::default(); 2],
            env,
            smoother,
        };
        t.set_param(p::FREQUENCY, 6500.0);
        t
    }
}

impl Effect for Tame {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::FREQUENCY => {
                self.det_c = SvfCoefs::new(EqType::HighPass, v, 0.707, 0.0, self.sr);
                self.split_c = SvfCoefs::new(EqType::LowPass, v, 0.5, 0.0, self.sr);
            }
            p::THRESHOLD => self.threshold = v,
            p::RANGE => self.range = v,
            p::MODE => self.split = v < 0.5,
            p::LISTEN => self.listen = v >= 0.5,
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.det.reset();
        self.lo = [EqSvf::default(); 2];
        self.band = [EqSvf::default(); 2];
        self.env.reset();
        self.smoother.reset();
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, tap: &FxTap) {
        let (mut max_red, mut det_pk) = (0.0f32, 0.0f32);
        for i in 0..l.len() {
            let d = self.det.process(&self.det_c, 0.5 * (l[i] + r[i]));
            let e = self.env.process(d);
            det_pk = det_pk.max(e);
            let over = level_db(e) - self.threshold;
            let target = -(over.max(0.0) * SLOPE).min(self.range);
            let gr = self.smoother.process(target);
            max_red = max_red.max(-gr);
            let g = db_to_gain(gr);
            for (ch, x) in [&mut l[i], &mut r[i]].into_iter().enumerate() {
                if self.listen {
                    *x = self.band[ch].process(&self.det_c, *x);
                } else if self.split {
                    // Complementary split: low + high = input exactly.
                    let low = self.lo[ch].process(&self.split_c, *x);
                    *x = low + (*x - low) * g;
                } else {
                    *x *= g;
                }
            }
        }
        tap.set_readout(0, max_red);
        tap.set_readout(1, level_db(det_pk));
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn sibilance_is_reduced_but_lows_are_kept() {
        let mut fx = make(kind::TAME, &[(p::THRESHOLD, -40.0), (p::RANGE, 12.0)]);
        let ess = sine(8000.0, 0.3, 48_000);
        let (a, _) = run(fx.as_mut(), &ess, &ess);
        assert!(db(rms(&a[24_000..]) / rms(&ess[24_000..])) < -6.0);
        let low = sine(200.0, 0.3, 48_000);
        let mut fx = make(kind::TAME, &[(p::THRESHOLD, -40.0), (p::RANGE, 12.0)]);
        let (b, _) = run(fx.as_mut(), &low, &low);
        assert!(db(rms(&b[24_000..]) / rms(&low[24_000..])).abs() < 0.5);
    }

    #[test]
    fn split_band_passes_everything_below_threshold() {
        let mut fx = make(kind::TAME, &[(p::THRESHOLD, 0.0)]);
        let n = noise(9600, 0.2, 9);
        let (a, _) = run(fx.as_mut(), &n, &n);
        for (x, y) in a.iter().zip(&n) {
            assert!((x - y).abs() < 1e-5);
        }
    }

    #[test]
    fn listen_outputs_only_the_band() {
        let mut fx = make(kind::TAME, &[(p::LISTEN, 1.0)]);
        let low = sine(150.0, 0.5, 24_000);
        let (a, _) = run(fx.as_mut(), &low, &low);
        assert!(rms(&a[12_000..]) < 0.01);
    }
}
