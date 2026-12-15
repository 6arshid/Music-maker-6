//! Mosaic: bitcrusher. Sample-rate reduction (sample and hold) and bit
//! depth reduction with continuous (fractional) bit settings.

use super::specs::mosaic as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::smooth::Smoothed;

pub struct Mosaic {
    bits: Smoothed,
    factor: Smoothed,
    dry: Smoothed,
    wet: Smoothed,
    output: Smoothed,
    phase: f32,
    held: [f32; 2],
}

impl Mosaic {
    pub fn new(sr: f32) -> Self {
        Self {
            bits: Smoothed::new(8.0, 0.02, sr),
            factor: Smoothed::new(4.0, 0.02, sr),
            dry: Smoothed::new(0.0, 0.02, sr),
            wet: Smoothed::new(1.0, 0.02, sr),
            output: Smoothed::new(1.0, 0.02, sr),
            phase: 1.0,
            held: [0.0; 2],
        }
    }

    /// Quantizes to 2^bits levels over −1..1.
    #[inline]
    pub fn quantize(x: f32, bits: f32) -> f32 {
        let steps = (bits - 1.0).exp2().max(0.5);
        (x.clamp(-1.0, 1.0) * steps).round() / steps
    }
}

impl Effect for Mosaic {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::BITS => self.bits.set_target(v),
            p::DOWNSAMPLE => self.factor.set_target(v),
            p::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            p::OUTPUT => self.output.set_target(db_to_gain(v)),
            _ => {}
        }
    }

    fn reset(&mut self) {
        self.phase = 1.0;
        self.held = [0.0; 2];
        for s in [&mut self.bits, &mut self.factor, &mut self.dry, &mut self.wet, &mut self.output] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        for i in 0..l.len() {
            let bits = self.bits.next();
            let factor = self.factor.next().max(1.0);
            self.phase += 1.0 / factor;
            if self.phase >= 1.0 {
                self.phase -= self.phase.floor();
                self.held = [Self::quantize(l[i], bits), Self::quantize(r[i], bits)];
            }
            let (dg, wg, og) = (self.dry.next(), self.wet.next(), self.output.next());
            l[i] = (l[i] * dg + self.held[0] * wg) * og;
            r[i] = (r[i] * dg + self.held[1] * wg) * og;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    #[test]
    fn bit_reduction_limits_levels() {
        let mut fx = make(kind::MOSAIC, &[(p::BITS, 2.0), (p::DOWNSAMPLE, 1.0)]);
        let s = sine(100.0, 0.9, 9600);
        let (l, _) = run(fx.as_mut(), &s, &s);
        let mut levels: Vec<i32> = l[4800..].iter().map(|v| (v * 1000.0).round() as i32).collect();
        levels.sort();
        levels.dedup();
        assert!(levels.len() <= 5, "{levels:?}");
    }

    #[test]
    fn downsampling_holds_samples() {
        let mut fx = make(kind::MOSAIC, &[(p::BITS, 24.0), (p::DOWNSAMPLE, 4.0)]);
        let s: Vec<f32> = (0..4800).map(|i| (i as f32 * 0.001).sin() * 0.5).collect();
        let (l, _) = run(fx.as_mut(), &s, &s);
        for k in (1200..4000).step_by(4) {
            assert_eq!(l[k], l[k + 1]);
            assert_eq!(l[k + 1], l[k + 2]);
        }
    }

    #[test]
    fn quantizer_is_symmetric() {
        assert_eq!(Mosaic::quantize(0.0, 8.0), 0.0);
        assert_eq!(Mosaic::quantize(0.7, 1.0), -Mosaic::quantize(-0.7, 1.0));
        assert!((Mosaic::quantize(0.3, 24.0) - 0.3).abs() < 1e-5);
    }
}
