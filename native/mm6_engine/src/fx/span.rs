//! Span: stereo widener. Mid/side width, mono below a frequency (keeps
//! the low end centred) and a Haas delay that widens mono sources.

use super::specs::span as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::DelayLine;
use crate::dsp::filter::{EqSvf, EqType, SvfCoefs};
use crate::dsp::smooth::Smoothed;

const MAX_HAAS_MS: f32 = 30.0;

pub struct Span {
    sr: f32,
    width: Smoothed,
    mono_on: bool,
    hp_c: SvfCoefs,
    hp: [EqSvf; 2],
    haas: DelayLine,
    haas_cur: f32,
    haas_target: f32,
    output: Smoothed,
}

impl Span {
    pub fn new(sr: f32) -> Self {
        Self {
            sr,
            width: Smoothed::new(1.3, 0.02, sr),
            mono_on: false,
            hp_c: SvfCoefs::default(),
            hp: [EqSvf::default(); 2],
            haas: DelayLine::new((MAX_HAAS_MS * 0.001 * sr) as usize + 4),
            haas_cur: 0.0,
            haas_target: 0.0,
            output: Smoothed::new(1.0, 0.02, sr),
        }
    }
}

impl Effect for Span {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::WIDTH => self.width.set_target(v),
            p::MONO_BASS => {
                self.mono_on = v >= 20.0;
                self.hp_c = SvfCoefs::new(EqType::HighPass, v.max(20.0), 0.707, 0.0, self.sr);
            }
            p::HAAS => self.haas_target = v * 0.001 * self.sr,
            p::OUTPUT => self.output.set_target(db_to_gain(v)),
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.hp = [EqSvf::default(); 2];
        self.haas.reset();
        self.haas_cur = self.haas_target;
        self.width.snap(self.width.target());
        self.output.snap(self.output.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        for i in 0..l.len() {
            let (mut xl, mut xr) = (l[i], r[i]);
            // Haas: the right side arrives a few ms late.
            self.haas_cur += (self.haas_target - self.haas_cur) * 0.002;
            self.haas.push(xr);
            if self.haas_cur > 0.5 {
                xr = self.haas.read(self.haas_cur.max(1.0));
            }
            let mid = 0.5 * (xl + xr);
            let mut side = 0.5 * (xl - xr) * self.width.next();
            if self.mono_on {
                let first = self.hp[0].process(&self.hp_c, side);
                side = self.hp[1].process(&self.hp_c, first);
            }
            let g = self.output.next();
            xl = (mid + side) * g;
            xr = (mid - side) * g;
            l[i] = xl;
            r[i] = xr;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn width_one_is_identity_and_zero_is_mono() {
        let a = noise(4800, 0.5, 1);
        let b = noise(4800, 0.5, 2);
        let mut same = make(kind::SPAN, &[(p::WIDTH, 1.0)]);
        let (l, r) = run(same.as_mut(), &a, &b);
        for i in 0..4800 {
            assert!((l[i] - a[i]).abs() < 1e-5 && (r[i] - b[i]).abs() < 1e-5);
        }
        let mut mono = make(kind::SPAN, &[(p::WIDTH, 0.0)]);
        let (l, r) = run(mono.as_mut(), &a, &b);
        for i in 2000..4800 {
            assert!((l[i] - r[i]).abs() < 1e-5);
        }
    }

    #[test]
    fn mono_bass_centres_the_lows() {
        let mut fx = make(kind::SPAN, &[(p::WIDTH, 2.0), (p::MONO_BASS, 300.0)]);
        let lo = sine(60.0, 0.5, 24_000);
        let inv: Vec<f32> = lo.iter().map(|x| -x).collect();
        let (l, r) = run(fx.as_mut(), &lo, &inv);
        // A fully out-of-phase bass becomes (nearly) silent: its side part
        // is removed and its mid part is zero.
        assert!(rms(&l[12_000..]) < 0.05 && rms(&r[12_000..]) < 0.05);
    }

    #[test]
    fn haas_widens_a_mono_source() {
        let mut fx = make(kind::SPAN, &[(p::WIDTH, 1.0), (p::HAAS, 12.0)]);
        let n = noise(24_000, 0.5, 6);
        let (l, r) = run(fx.as_mut(), &n, &n);
        let diff: f32 = l[12_000..].iter().zip(&r[12_000..]).map(|(a, b)| (a - b).abs()).sum();
        assert!(diff > 1000.0);
    }
}
