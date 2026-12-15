//! Display-only effects. Prism (spectrum) and Trace (scope) pass audio
//! through untouched; their editors read the slot's tap. Fork (tuner) can
//! also mute its output while tuning. The analysis itself (FFT, pitch
//! detection) runs on the control side, never on the audio thread.

use super::specs::fork as fp;
use super::{Effect, FxContext, FxTap};
use crate::dsp::smooth::Smoothed;

pub struct PassThrough;

impl Effect for PassThrough {
    fn set_param(&mut self, _index: usize, _value: f32) {}

    fn reset(&mut self) {}

    fn process(&mut self, _l: &mut [f32], _r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {}
}

pub struct Fork {
    gain: Smoothed,
    muted: bool,
}

impl Fork {
    pub fn new(sr: f32) -> Self {
        Self { gain: Smoothed::new(1.0, 0.01, sr), muted: false }
    }
}

impl Effect for Fork {
    fn set_param(&mut self, index: usize, v: f32) {
        if index == fp::MUTE {
            self.muted = v >= 0.5;
            self.gain.set_target(if self.muted { 0.0 } else { 1.0 });
        }
    }

    fn reset(&mut self) {
        self.gain.snap(self.gain.target());
    }

    fn taps_itself(&self) -> bool {
        true
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, tap: &FxTap) {
        let mut pk = 0.0f32;
        for (a, b) in l.iter().zip(r.iter()) {
            pk = pk.max(a.abs()).max(b.abs());
        }
        tap.set_readout(0, pk);
        // The tuner hears the input even when its output is muted.
        tap.push(l, r);
        if !self.muted && self.gain.current() == 1.0 {
            return;
        }
        for (a, b) in l.iter_mut().zip(r.iter_mut()) {
            let g = self.gain.next();
            *a *= g;
            *b *= g;
        }
    }
}
