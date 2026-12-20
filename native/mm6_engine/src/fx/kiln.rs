//! Kiln: an amp modeler. It plays a loaded amp model file (`.nam`: the
//! WaveNet, LSTM and linear architectures), and without one it is a simple
//! built-in amp: drive into an asymmetric tanh stage, 2× oversampled. Both
//! sit between an input gain with a noise gate and a three-band tone stack
//! with output gain and dry/wet.
//!
//! The amp is mono: the input is summed to mono and the amp's output goes
//! to both sides (the dry signal stays stereo).
//!
//! Models are parsed and built on the control thread (`ModelRuntime`) and
//! arrive here ready-made through the command queue; switching crossfades
//! the old amp into the new one over `FADE_SECONDS`, after which the old
//! model waits in `retired` until the mixer hands it to the garbage queue.
//! Nothing here allocates, locks or frees on the audio thread.

pub mod json;
pub mod nam;
pub mod net;
pub mod resample;
pub mod runtime;

use super::specs::kiln as p;
use super::{Effect, FxContext, FxTap};
use crate::dsp::db_to_gain;
use crate::dsp::delay::DelayLine;
use crate::dsp::filter::{DcBlocker, EqSvf, EqType, OnePole, SvfCoefs};
use crate::dsp::oversample::{Oversampler2x, LATENCY as OS_LATENCY};
use crate::dsp::smooth::Smoothed;
use crate::engine::BLOCK;
pub use runtime::ModelRuntime;

/// Length of the crossfade between amps when a model is loaded or cleared.
pub const FADE_SECONDS: f32 = 0.02;
/// Longest amp latency the dry path follows.
const MAX_DRY_DELAY: usize = 1024;
/// Models switched out wait here until the mixer collects them.
const RETIRED: usize = 4;
/// Largest value fed to a model (they are trained on ±1).
const MODEL_INPUT_LIMIT: f32 = 32.0;
/// Gates at or below this threshold are off.
const GATE_OFF_DB: f32 = -99.9;

/// Noise gate before the amp: peak detector, hysteresis and hold, with
/// smooth opening and closing.
struct Gate {
    on: bool,
    open_at: f32,
    close_at: f32,
    env: f32,
    env_fall: f32,
    open: bool,
    hold: u32,
    hold_len: u32,
    gain: f32,
    attack: f32,
    release: f32,
}

impl Gate {
    fn new(sr: f32) -> Self {
        let coef = |s: f32| 1.0 - (-1.0 / (s * sr)).exp();
        let mut g = Self {
            on: true,
            open_at: 0.0,
            close_at: 0.0,
            env: 0.0,
            env_fall: (-1.0 / (0.01 * sr)).exp(),
            open: false,
            hold: 0,
            hold_len: (0.02 * sr) as u32,
            gain: 1.0,
            attack: coef(0.0005),
            release: coef(0.04),
        };
        g.set_threshold(-80.0);
        g
    }

    fn set_threshold(&mut self, db: f32) {
        self.on = db > GATE_OFF_DB;
        self.open_at = db_to_gain(db);
        // 4 dB of hysteresis.
        self.close_at = db_to_gain(db - 4.0);
    }

    fn reset(&mut self) {
        self.env = 0.0;
        self.open = !self.on;
        self.hold = 0;
        self.gain = if self.on { 0.0 } else { 1.0 };
    }

    #[inline]
    fn process(&mut self, x: f32) -> f32 {
        let a = x.abs();
        self.env = if a > self.env { a } else { self.env * self.env_fall };
        if !self.on {
            self.open = true;
        } else if self.env >= self.open_at {
            self.open = true;
            self.hold = self.hold_len;
        } else if self.env < self.close_at {
            if self.hold > 0 {
                self.hold -= 1;
            } else {
                self.open = false;
            }
        }
        let (target, rate) = if self.open { (1.0, self.attack) } else { (0.0, self.release) };
        self.gain += (target - self.gain) * rate;
        if self.gain < 1e-6 {
            self.gain = 0.0;
        }
        x * self.gain
    }
}

/// The amp used when no model is loaded.
struct BuiltinAmp {
    drive: Smoothed,
    tight: OnePole,
    os: Oversampler2x,
    dc: DcBlocker,
    smooth: OnePole,
}

/// Asymmetry of the built-in amp's stage (even harmonics).
const BIAS: f32 = 0.3;

impl BuiltinAmp {
    fn new(sr: f32) -> Self {
        let mut tight = OnePole::default();
        tight.set(90.0, sr);
        let mut smooth = OnePole::default();
        smooth.set(7_500.0, sr);
        Self { drive: Smoothed::new(drive_gain(0.5), 0.02, sr), tight, os: Oversampler2x::default(), dc: DcBlocker::new(sr), smooth }
    }

    fn reset(&mut self) {
        self.tight.reset();
        self.os.reset();
        self.dc.reset();
        self.smooth.reset();
        self.drive.snap(self.drive.target());
    }

    #[inline]
    fn shape(x: f32) -> f32 {
        net::tanh(x + BIAS) - net::tanh(BIAS)
    }

    fn process(&mut self, input: &[f32], out: &mut [f32]) {
        for (x, y) in input.iter().zip(out.iter_mut()) {
            let g = self.drive.next();
            let up = self.os.upsample(self.tight.highpass(*x) * g);
            let v = self.dc.process(self.os.downsample([Self::shape(up[0]), Self::shape(up[1])]));
            // Keep the level roughly steady as the drive rises.
            *y = self.smooth.lowpass(v) / g.sqrt().max(1.0);
        }
    }
}

/// Drive 0..1 → 0..40 dB of gain into the built-in stage.
fn drive_gain(drive: f32) -> f32 {
    db_to_gain(drive.clamp(0.0, 1.0) * 40.0)
}

/// The amp stage: a model, or the built-in amp.
type Amp = Option<Box<ModelRuntime>>;

fn amp_latency(a: &Amp) -> usize {
    a.as_ref().map_or(OS_LATENCY, |m| m.latency()).min(MAX_DRY_DELAY)
}

pub struct Kiln {
    sr: f32,
    input: Smoothed,
    output: Smoothed,
    dry: Smoothed,
    wet: Smoothed,
    gate: Gate,
    builtin: BuiltinAmp,
    /// The amp now playing (None: the built-in amp).
    model: Amp,
    /// The amp faded out (Some while a crossfade runs).
    prev: Option<Amp>,
    /// The next amp, waiting for the current crossfade to end.
    queued: Option<Amp>,
    retired: [Option<Box<ModelRuntime>>; RETIRED],
    fade_pos: usize,
    fade_len: usize,
    tone: [EqSvf; 3],
    coefs: [SvfCoefs; 3],
    gains: [f32; 3],
    dry_l: DelayLine,
    dry_r: DelayLine,
    mono: [f32; BLOCK],
    cur: [f32; BLOCK],
    old: [f32; BLOCK],
}

impl Kiln {
    pub fn new(sr: f32) -> Self {
        let mut k = Self {
            sr,
            input: Smoothed::new(1.0, 0.02, sr),
            output: Smoothed::new(1.0, 0.02, sr),
            dry: Smoothed::new(0.0, 0.02, sr),
            wet: Smoothed::new(1.0, 0.02, sr),
            gate: Gate::new(sr),
            builtin: BuiltinAmp::new(sr),
            model: None,
            prev: None,
            queued: None,
            retired: std::array::from_fn(|_| None),
            fade_pos: 0,
            fade_len: ((FADE_SECONDS * sr) as usize).max(1),
            tone: [EqSvf::default(); 3],
            coefs: [SvfCoefs::default(); 3],
            gains: [0.0; 3],
            dry_l: DelayLine::new(MAX_DRY_DELAY + BLOCK),
            dry_r: DelayLine::new(MAX_DRY_DELAY + BLOCK),
            mono: [0.0; BLOCK],
            cur: [0.0; BLOCK],
            old: [0.0; BLOCK],
        };
        k.update_tone();
        k
    }

    fn update_tone(&mut self) {
        let [b, m, t] = self.gains;
        self.coefs = [
            SvfCoefs::new(EqType::LowShelf, 120.0, 0.7, b, self.sr),
            SvfCoefs::new(EqType::Bell, 700.0, 0.8, m, self.sr),
            SvfCoefs::new(EqType::HighShelf, 3_000.0, 0.7, t, self.sr),
        ];
    }

    /// The model playing (or about to), if any.
    pub fn model(&self) -> Option<&ModelRuntime> {
        match &self.queued {
            Some(q) => q.as_deref(),
            None => self.model.as_deref(),
        }
    }

    /// Switches to `amp` (None: the built-in amp). `immediate` swaps at
    /// once (the effect is not running, so nobody hears it); otherwise
    /// the switch crossfades. Models no longer needed go to `sink`
    /// (immediately) or wait in `retired` (after a crossfade).
    pub fn load(&mut self, amp: Amp, immediate: bool, sink: &mut dyn FnMut(Box<ModelRuntime>)) {
        // A switch that never got to play is simply replaced.
        if let Some(Some(m)) = self.queued.take() {
            sink(m);
        }
        if immediate {
            if let Some(Some(m)) = self.prev.take() {
                sink(m);
            }
            if let Some(m) = std::mem::replace(&mut self.model, amp) {
                sink(m);
            }
            if let Some(m) = self.model.as_mut() {
                m.reset();
            } else {
                self.builtin.reset();
            }
        } else {
            self.queued = Some(amp);
        }
    }

    /// A model switched out, ready to be freed elsewhere.
    pub fn take_retired(&mut self) -> Option<Box<ModelRuntime>> {
        self.retired.iter_mut().find_map(Option::take)
    }

    /// Whether a switch is still under way or a model waits to be freed.
    pub fn busy(&self) -> bool {
        self.prev.is_some() || self.queued.is_some() || self.retired.iter().any(Option::is_some)
    }

    fn retire(&mut self, amp: Amp) {
        let Some(m) = amp else { return };
        match self.retired.iter_mut().find(|s| s.is_none()) {
            Some(slot) => *slot = Some(m),
            // Never expected (the mixer collects every block); leaking is
            // better than freeing on the audio thread.
            None => std::mem::forget(m),
        }
    }

    /// Starts the queued switch if none runs and there is room to retire.
    fn start_switch(&mut self) {
        if self.prev.is_some() || self.queued.is_none() || self.retired.iter().all(Option::is_some) {
            return;
        }
        let Some(next) = self.queued.take() else { return };
        if next.is_none() {
            if self.model.is_none() {
                // Already the built-in amp.
                return;
            }
            // The built-in amp starts clean (it last played long ago).
            self.builtin.reset();
        }
        self.prev = Some(std::mem::replace(&mut self.model, next));
        self.fade_pos = 0;
    }

    fn run_amp(amp: &mut Amp, builtin: &mut BuiltinAmp, input: &[f32], out: &mut [f32]) {
        match amp {
            Some(m) => m.process(input, out),
            None => builtin.process(input, out),
        }
    }
}

impl Effect for Kiln {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::INPUT => self.input.set_target(db_to_gain(v)),
            p::GATE => self.gate.set_threshold(v),
            p::DRIVE => self.builtin.drive.set_target(drive_gain(v)),
            p::BASS | p::MID | p::TREBLE => {
                self.gains[index - p::BASS] = v;
                self.update_tone();
            }
            p::OUTPUT => self.output.set_target(db_to_gain(v)),
            p::MIX => {
                self.dry.set_target(1.0 - v);
                self.wet.set_target(v);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        // Silent now: finish any switch at once.
        if let Some(prev) = self.prev.take() {
            self.retire(prev);
        }
        if let Some(next) = self.queued.take() {
            let old = std::mem::replace(&mut self.model, next);
            self.retire(old);
        }
        self.gate.reset();
        self.builtin.reset();
        if let Some(m) = self.model.as_mut() {
            m.reset();
        }
        self.tone = [EqSvf::default(); 3];
        self.dry_l.reset();
        self.dry_r.reset();
        for s in [&mut self.input, &mut self.output, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn awake(&self) -> bool {
        self.prev.is_some() || self.queued.is_some()
    }

    fn kiln(&mut self) -> Option<&mut Kiln> {
        Some(self)
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], _ctx: &FxContext, _tap: &FxTap) {
        let n = l.len().min(BLOCK);
        self.start_switch();
        for i in 0..n {
            let g = self.input.next();
            let x = crate::dsp::sanitize(0.5 * (l[i] + r[i]) * g).clamp(-MODEL_INPUT_LIMIT, MODEL_INPUT_LIMIT);
            self.mono[i] = self.gate.process(x);
            self.dry_l.push(l[i]);
            self.dry_r.push(r[i]);
        }
        Self::run_amp(&mut self.model, &mut self.builtin, &self.mono[..n], &mut self.cur[..n]);
        let lat_cur = amp_latency(&self.model);
        let lat_prev = match &mut self.prev {
            Some(prev) => {
                Self::run_amp(prev, &mut self.builtin, &self.mono[..n], &mut self.old[..n]);
                amp_latency(prev)
            }
            None => lat_cur,
        };
        let fading = self.prev.is_some();
        for i in 0..n {
            let d = n - 1 - i;
            let (y, dl, dr) = if fading && self.fade_pos < self.fade_len {
                // Smoothstep from the old amp to the new one.
                let x = self.fade_pos as f32 / self.fade_len as f32;
                let w = x * x * (3.0 - 2.0 * x);
                self.fade_pos += 1;
                let y = self.old[i] + (self.cur[i] - self.old[i]) * w;
                let dl = self.dry_l.tap(d + lat_prev) * (1.0 - w) + self.dry_l.tap(d + lat_cur) * w;
                let dr = self.dry_r.tap(d + lat_prev) * (1.0 - w) + self.dry_r.tap(d + lat_cur) * w;
                (y, dl, dr)
            } else {
                (self.cur[i], self.dry_l.tap(d + lat_cur), self.dry_r.tap(d + lat_cur))
            };
            let mut y = y;
            for (s, c) in self.tone.iter_mut().zip(&self.coefs) {
                y = s.process(c, y);
            }
            let y = y * self.output.next();
            let (dg, wg) = (self.dry.next(), self.wet.next());
            l[i] = dl * dg + y * wg;
            r[i] = dr * dg + y * wg;
        }
        if fading && self.fade_pos >= self.fade_len {
            if let Some(prev) = self.prev.take() {
                self.retire(prev);
            }
        }
    }
}

#[cfg(test)]
mod tests;
