//! A model ready for the audio thread: its network state, the rate
//! conversion when the engine runs at another rate than the model was
//! trained at, and the loudness normalisation. Built on the control
//! thread (allocates and warms up); `process` and `reset` never allocate.

use std::sync::Arc;

use super::nam::NamModel;
use super::net::Net;
use super::resample::RateBridge;
use crate::engine::BLOCK;

/// Rates further apart than this run without conversion (reported).
const MAX_RATIO: f64 = 8.0;

pub struct ModelRuntime {
    net: Net,
    bridge: Option<Box<RateBridge>>,
    gain: f32,
    latency: usize,
}

impl ModelRuntime {
    pub fn new(model: Arc<NamModel>, engine_sr: f32) -> Self {
        let gain = model.normalisation();
        let bridge = needs_conversion(&model, engine_sr).then(|| Box::new(RateBridge::new(engine_sr as f64, model.sample_rate, BLOCK)));
        let latency = bridge.as_ref().map_or(0, |b| b.latency());
        Self { net: Net::new(model), bridge, gain, latency }
    }

    pub fn model(&self) -> &Arc<NamModel> {
        self.net.model()
    }

    /// Whether the model runs at its own rate through a converter.
    pub fn resampled(&self) -> bool {
        self.bridge.is_some()
    }

    /// Frames the output lags the input.
    pub fn latency(&self) -> usize {
        self.latency
    }

    /// Uses the code for any CPU (tests compare both).
    #[cfg(test)]
    pub fn force_portable(&mut self) {
        self.net.force_portable();
    }

    pub fn reset(&mut self) {
        self.net.reset();
        if let Some(b) = self.bridge.as_mut() {
            b.reset();
        }
    }

    /// Mono, at most `BLOCK` frames.
    pub fn process(&mut self, input: &[f32], out: &mut [f32]) {
        let net = &mut self.net;
        match self.bridge.as_mut() {
            Some(b) => b.process(input, out, |i, o| net.process(i, o)),
            None => net.process(input, out),
        }
        let g = self.gain;
        let mut broken = false;
        for y in out.iter_mut() {
            let v = *y * g;
            // A model can misbehave on input it never saw: keep it sane.
            broken |= !v.is_finite();
            *y = if v.is_finite() { v.clamp(-64.0, 64.0) } else { 0.0 };
        }
        if broken {
            // Its state is poisoned: start over from the warmed-up state.
            self.reset();
        }
    }
}

/// Whether a model at its rate needs conversion at `engine_sr`; false when
/// the rates match, or are too far apart to convert (then the model runs
/// at the engine rate and sounds off).
pub fn needs_conversion(model: &NamModel, engine_sr: f32) -> bool {
    let ratio = model.sample_rate / engine_sr as f64;
    (ratio - 1.0).abs() > 1e-6 && (1.0 / MAX_RATIO..=MAX_RATIO).contains(&ratio)
}
