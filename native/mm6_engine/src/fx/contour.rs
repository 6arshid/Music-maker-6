//! Contour: eight-band parametric EQ. Bell, shelves, cuts (12–48 dB/oct),
//! notch and band pass, all as state-variable sections whose frequency,
//! gain and Q glide (no zipper noise) and whose bands fade in and out.

use super::specs::contour as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::filter::{butterworth_qs, EqSvf, EqType, SvfCoefs};
use crate::dsp::smooth::Smoothed;

/// Samples between coefficient updates while a band glides.
const CTRL: usize = 16;
const MAX_SECTIONS: usize = 4;

/// Engine type for a band's type choice (spec order).
pub fn band_type(choice: u8) -> EqType {
    match choice {
        1 => EqType::LowShelf,
        2 => EqType::HighShelf,
        3 => EqType::HighPass,
        4 => EqType::LowPass,
        5 => EqType::Notch,
        6 => EqType::BandPass,
        _ => EqType::Bell,
    }
}

/// The sections of one band: (type, freq, q) per section and the count.
pub fn band_sections(choice: u8, slope: usize, freq: f32, q: f32, gain: f32, sr: f32) -> ([SvfCoefs; MAX_SECTIONS], usize) {
    let ty = band_type(choice);
    let mut out = [SvfCoefs::default(); MAX_SECTIONS];
    if matches!(ty, EqType::HighPass | EqType::LowPass) {
        let qs = butterworth_qs(slope + 1);
        // Q above / below Butterworth adds / removes resonance on the
        // sharpest section.
        let res = q / std::f32::consts::FRAC_1_SQRT_2;
        for (k, bq) in qs.iter().enumerate() {
            let sq = if k == qs.len() - 1 { bq * res } else { *bq };
            out[k] = SvfCoefs::new(ty, freq, sq, 0.0, sr);
        }
        (out, qs.len())
    } else {
        out[0] = SvfCoefs::new(ty, freq, q, gain, sr);
        (out, 1)
    }
}

#[derive(Clone, Copy)]
struct Band {
    on: bool,
    choice: u8,
    slope: usize,
    target: [f32; 3],
    current: [f32; 3],
    amt: f32,
    coefs: [SvfCoefs; MAX_SECTIONS],
    sections: usize,
    state: [[EqSvf; MAX_SECTIONS]; 2],
    /// Filter memory is cleared (the band is off and silent).
    clear: bool,
    dirty: bool,
}

impl Band {
    fn new() -> Self {
        Self {
            on: false,
            choice: 0,
            slope: 0,
            target: [1000f32.log2(), 0.0, 0.0],
            current: [1000f32.log2(), 0.0, 0.0],
            amt: 0.0,
            coefs: [SvfCoefs::default(); MAX_SECTIONS],
            sections: 1,
            state: [[EqSvf::default(); MAX_SECTIONS]; 2],
            clear: true,
            dirty: true,
        }
    }

    fn reset(&mut self) {
        self.state = [[EqSvf::default(); MAX_SECTIONS]; 2];
        self.clear = true;
        self.current = self.target;
        self.amt = if self.on { 1.0 } else { 0.0 };
        self.dirty = true;
    }

    /// Glides toward the targets; recomputes coefficients when needed.
    fn update(&mut self, sr: f32, glide: f32) {
        let mut moved = self.dirty;
        for k in 0..3 {
            let d = self.target[k] - self.current[k];
            if d != 0.0 {
                self.current[k] = if d.abs() < 1e-3 { self.target[k] } else { self.current[k] + d * glide };
                moved = true;
            }
        }
        if moved {
            let (c, n) = band_sections(self.choice, self.slope, self.current[0].exp2(), self.current[2].exp2(), self.current[1], sr);
            self.coefs = c;
            self.sections = n;
            self.dirty = false;
        }
    }

    #[inline]
    fn run(&mut self, ch: usize, mut x: f32) -> f32 {
        for k in 0..self.sections {
            x = self.state[ch][k].process(&self.coefs[k], x);
        }
        x
    }
}

pub struct Contour {
    sr: f32,
    bands: [Band; p::BANDS],
    output: Smoothed,
    glide: f32,
    fade_step: f32,
}

impl Contour {
    pub fn new(sr: f32) -> Self {
        Self {
            sr,
            bands: [Band::new(); p::BANDS],
            output: Smoothed::new(1.0, 0.02, sr),
            glide: 1.0 - (-(CTRL as f32) / (0.02 * sr)).exp(),
            // Band on/off fades over ~10 ms.
            fade_step: 1.0 / (0.01 * sr),
        }
    }
}

impl Effect for Contour {
    fn set_param(&mut self, index: usize, v: f32) {
        if index == p::OUTPUT {
            self.output.set_target(db_to_gain(v));
            return;
        }
        let Some(b) = self.bands.get_mut(index / p::PER_BAND) else { return };
        match index % p::PER_BAND {
            p::ON => b.on = v >= 0.5,
            p::TYPE => {
                b.choice = v as u8;
                b.dirty = true;
            }
            p::FREQ => b.target[0] = v.max(1.0).log2(),
            p::GAIN => b.target[1] = v,
            p::Q => b.target[2] = v.max(0.01).log2(),
            p::SLOPE => {
                b.slope = (v as usize).min(MAX_SECTIONS - 1);
                b.dirty = true;
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for b in self.bands.iter_mut() {
            b.reset();
            b.update(self.sr, 1.0);
        }
        self.output.snap(self.output.target());
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let n = l.len();
        let mut start = 0;
        while start < n {
            let end = (start + CTRL).min(n);
            for b in self.bands.iter_mut() {
                if b.on || b.amt > 0.0 {
                    b.update(self.sr, self.glide);
                    b.clear = false;
                } else if !b.clear {
                    // Fully off: forget the filter memory.
                    b.state = [[EqSvf::default(); MAX_SECTIONS]; 2];
                    b.clear = true;
                }
            }
            for i in start..end {
                let (mut xl, mut xr) = (l[i], r[i]);
                for b in self.bands.iter_mut() {
                    let target = if b.on { 1.0 } else { 0.0 };
                    if b.amt != target {
                        b.amt = if b.amt < target { (b.amt + self.fade_step).min(1.0) } else { (b.amt - self.fade_step).max(0.0) };
                    }
                    if b.amt == 0.0 {
                        continue;
                    }
                    let yl = b.run(0, xl);
                    let yr = b.run(1, xr);
                    if b.amt == 1.0 {
                        xl = yl;
                        xr = yr;
                    } else {
                        xl += (yl - xl) * b.amt;
                        xr += (yr - xr) * b.amt;
                    }
                }
                let g = self.output.next();
                l[i] = xl * g;
                r[i] = xr * g;
            }
            start = end;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    fn idx(band: usize, field: usize) -> usize {
        band * p::PER_BAND + field
    }

    fn response_db(fx: &mut dyn Effect, freq: f32) -> f32 {
        let s = sine(freq, 0.25, 24_000);
        let (l, _) = run(fx, &s, &s);
        db(rms(&l[12_000..]) / rms(&s[12_000..]))
    }

    #[test]
    fn defaults_are_flat() {
        let mut fx = make(kind::CONTOUR, &[]);
        for f in [40.0, 250.0, 1000.0, 6000.0, 15_000.0] {
            assert!(response_db(fx.as_mut(), f).abs() < 0.05, "{f} Hz");
        }
    }

    #[test]
    fn bell_band_boosts() {
        let mut fx = make(kind::CONTOUR, &[(idx(3, p::GAIN), 9.0)]);
        assert!((response_db(fx.as_mut(), 1000.0) - 9.0).abs() < 0.3);
        assert!(response_db(fx.as_mut(), 60.0).abs() < 0.5);
    }

    #[test]
    fn cut_slopes_get_steeper() {
        let mut gentle = make(kind::CONTOUR, &[(idx(0, p::ON), 1.0), (idx(0, p::FREQ), 200.0), (idx(0, p::SLOPE), 0.0)]);
        let mut steep = make(kind::CONTOUR, &[(idx(0, p::ON), 1.0), (idx(0, p::FREQ), 200.0), (idx(0, p::SLOPE), 3.0)]);
        let a = response_db(gentle.as_mut(), 50.0);
        let b = response_db(steep.as_mut(), 50.0);
        assert!((a + 24.0).abs() < 2.0, "12 dB/oct two octaves down: {a}");
        assert!(b < -80.0 || b < a - 50.0, "48 dB/oct: {b}");
        assert!(response_db(steep.as_mut(), 2000.0).abs() < 0.3);
    }

    #[test]
    fn output_gain() {
        let mut fx = make(kind::CONTOUR, &[(p::OUTPUT, -6.0)]);
        assert!((response_db(fx.as_mut(), 1000.0) + 6.0).abs() < 0.1);
    }

    #[test]
    fn enabling_a_band_does_not_click() {
        let mut fx = make(kind::CONTOUR, &[(idx(0, p::FREQ), 1000.0), (idx(0, p::SLOPE), 3.0)]);
        let s = sine(200.0, 0.5, 4096);
        let tap = FxTap::new(false);
        let zeros = [0.0f32; 256];
        let c = ctx(&zeros, &zeros, false);
        let (mut l, mut r) = (s.clone(), s.clone());
        let mut prev = 0.0f32;
        let mut max_jump = 0.0f32;
        for (k, (cl, cr)) in l.chunks_mut(256).zip(r.chunks_mut(256)).enumerate() {
            if k == 4 {
                fx.set_param(idx(0, p::ON), 1.0);
            }
            fx.process(cl, cr, &c, &tap);
            for x in cl.iter() {
                max_jump = max_jump.max((x - prev).abs());
                prev = *x;
            }
        }
        // A 200 Hz sine at 0.5 moves at most ~0.013 per sample.
        assert!(max_jump < 0.03, "jump {max_jump}");
    }
}
