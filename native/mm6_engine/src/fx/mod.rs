//! Mixer effects. Each effect is built on the control thread (where its
//! buffers are allocated for the engine's sample rate), handed to the audio
//! thread inside an `FxUnit`, and processes blocks in place without
//! allocating, locking or blocking.
//!
//! Parameter tables (indices, ranges, defaults) are generated from one
//! source shared with the Dart model: see `specs.rs`.

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
use std::sync::Arc;

use crate::dsp::align::Line;
use crate::dsp::smooth::Smoothed;
use crate::engine::BLOCK;
use crate::plugins::PluginRuntime;

mod analyzers;
mod ceiling;
mod contour;
mod dynamics;
mod ember;
pub mod kiln;
mod modulation;
mod mosaic;
mod nave;
mod plugin;
mod press;
mod relay;
mod sluice;
mod span;
pub mod specs;
mod sweep;
mod tame;
mod tide;

pub use specs::{kind, MAX_PARAMS, NUM_KINDS};

/// Effect kind of a plugin (it has no parameter table of ours).
pub const PLUGIN: u8 = u8::MAX;

/// Effect slots per mixer insert.
pub const FX_SLOTS: usize = 10;

/// What an effect sees besides its audio: transport and sidechain.
pub struct FxContext<'a> {
    pub sr: f32,
    pub tempo: f64,
    /// Song position (ticks) at the start of the block.
    pub position: f64,
    pub playing: bool,
    /// Time signature.
    pub numerator: u32,
    pub denominator: u32,
    /// Sum of everything routed to this insert's sidechain input.
    pub sc_l: &'a [f32],
    pub sc_r: &'a [f32],
    /// Whether anything is routed to the sidechain input at all.
    pub sc_connected: bool,
}

impl FxContext<'_> {
    /// Length of a quarter note in seconds.
    pub fn beat_seconds(&self) -> f32 {
        (60.0 / self.tempo.clamp(10.0, 999.0)) as f32
    }
}

pub trait Effect: Send {
    /// Applies parameter `index` (already clamped to its range).
    fn set_param(&mut self, index: usize, value: f32);
    /// Clears internal state (delay lines, envelopes, filters).
    fn reset(&mut self);
    /// Processes `l`/`r` (equal length, ≤ BLOCK) in place.
    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, tap: &FxTap);
    /// True when the effect feeds its tap itself (otherwise the slot
    /// feeds it the processed audio).
    fn taps_itself(&self) -> bool {
        false
    }
    /// True while sound may still come although nothing goes in and nothing
    /// is heard (a delay between two echoes): the insert must not sleep.
    fn awake(&self) -> bool {
        false
    }
    /// Sets a plugin's parameter `id` (ours go through `set_param`).
    fn set_plugin_param(&mut self, _id: u32, _value: f64) {}
    /// The amp modeler behind this effect, which takes model files.
    fn kiln(&mut self) -> Option<&mut kiln::Kiln> {
        None
    }
}

/// Length of the audio tap ring (frames, power of two).
pub const TAP_FRAMES: usize = 16_384;
/// Number of readouts (meters an editor shows, e.g. gain reduction).
pub const READOUTS: usize = 8;
/// Blocks the audio thread keeps feeding the tap after the last read.
const WATCH_BLOCKS: u32 = 400;

/// Lock-free window into a running effect for its editor: an audio ring
/// for spectrum / scope / tuner displays and a few live readouts. The
/// audio thread only writes; readers never block it (a reader may see a
/// block that is being overwritten, which is harmless for a display).
pub struct FxTap {
    ring: Box<[AtomicU32]>,
    written: AtomicUsize,
    watch: AtomicU32,
    readouts: [AtomicU32; READOUTS],
    sample_rate: AtomicU32,
}

impl FxTap {
    /// `audio`: keep an audio ring (visual effects only).
    pub fn new(audio: bool) -> Self {
        let len = if audio { TAP_FRAMES * 2 } else { 0 };
        Self {
            ring: (0..len).map(|_| AtomicU32::new(0)).collect(),
            written: AtomicUsize::new(0),
            watch: AtomicU32::new(0),
            readouts: std::array::from_fn(|_| AtomicU32::new(0)),
            sample_rate: AtomicU32::new(48_000),
        }
    }

    pub fn has_audio(&self) -> bool {
        !self.ring.is_empty()
    }

    /// Reader: keeps the audio ring fed for a few more seconds.
    pub fn watch(&self) {
        self.watch.store(WATCH_BLOCKS, Ordering::Relaxed);
    }

    /// Audio thread: appends a block if someone is watching.
    #[inline]
    pub fn push(&self, l: &[f32], r: &[f32]) {
        if self.ring.is_empty() {
            return;
        }
        let w = self.watch.load(Ordering::Relaxed);
        if w == 0 {
            return;
        }
        self.watch.store(w - 1, Ordering::Relaxed);
        let mut at = self.written.load(Ordering::Relaxed);
        for (a, b) in l.iter().zip(r) {
            let i = (at & (TAP_FRAMES - 1)) * 2;
            self.ring[i].store(a.to_bits(), Ordering::Relaxed);
            self.ring[i + 1].store(b.to_bits(), Ordering::Relaxed);
            at = at.wrapping_add(1);
        }
        self.written.store(at, Ordering::Release);
    }

    /// Reader: the latest `frames` frames, interleaved L/R, oldest first.
    pub fn snapshot(&self, frames: usize) -> Vec<f32> {
        if self.ring.is_empty() {
            return Vec::new();
        }
        let frames = frames.min(TAP_FRAMES);
        let end = self.written.load(Ordering::Acquire);
        let mut out = Vec::with_capacity(frames * 2);
        for k in 0..frames {
            let i = (end.wrapping_sub(frames - k) & (TAP_FRAMES - 1)) * 2;
            out.push(f32::from_bits(self.ring[i].load(Ordering::Relaxed)));
            out.push(f32::from_bits(self.ring[i + 1].load(Ordering::Relaxed)));
        }
        out
    }

    /// Frames written so far (lets a reader tell whether audio arrived).
    pub fn written(&self) -> usize {
        self.written.load(Ordering::Acquire)
    }

    #[inline]
    pub fn set_readout(&self, i: usize, v: f32) {
        if let Some(r) = self.readouts.get(i) {
            r.store(v.to_bits(), Ordering::Relaxed);
        }
    }

    pub fn readouts(&self) -> Vec<f32> {
        self.readouts.iter().map(|r| f32::from_bits(r.load(Ordering::Relaxed))).collect()
    }

    pub fn set_sample_rate(&self, sr: u32) {
        self.sample_rate.store(sr, Ordering::Relaxed);
    }

    pub fn sample_rate(&self) -> u32 {
        self.sample_rate.load(Ordering::Relaxed)
    }
}

/// Clamps `params` to the ranges of `kind` (missing entries get defaults).
pub fn sanitize_params(kind: u8, params: &[f32]) -> [f32; MAX_PARAMS] {
    let mut out = [0.0; MAX_PARAMS];
    if let Some(specs) = specs::PARAMS.get(kind as usize) {
        for (i, r) in specs.iter().enumerate() {
            out[i] = params.get(i).map_or(r.def, |v| r.clamp(*v));
        }
    }
    out
}

/// Longest latency that is made up for (frames).
pub const MAX_LATENCY: usize = 1 << 19;

/// Frames an effect of ours lags behind its input.
pub fn latency(kind: u8) -> usize {
    match kind {
        kind::EMBER => ember::LATENCY,
        _ => 0,
    }
}

/// Builds the effect for `kind` at `sr` with every parameter applied.
pub fn build(kind: u8, sr: f32, params: &[f32; MAX_PARAMS]) -> Option<Box<dyn Effect>> {
    let mut fx: Box<dyn Effect> = match kind {
        kind::CONTOUR => Box::new(contour::Contour::new(sr)),
        kind::PRESS => Box::new(press::Press::new(sr)),
        kind::CEILING => Box::new(ceiling::Ceiling::new(sr)),
        kind::SLUICE => Box::new(sluice::Sluice::new(sr)),
        kind::NAVE => Box::new(nave::Nave::new(sr)),
        kind::RELAY => Box::new(relay::Relay::new(sr)),
        kind::TANDEM => Box::new(modulation::Tandem::new(sr)),
        kind::JET => Box::new(modulation::Jet::new(sr)),
        kind::SWIRL => Box::new(modulation::Swirl::new(sr)),
        kind::EMBER => Box::new(ember::Ember::new(sr)),
        kind::MOSAIC => Box::new(mosaic::Mosaic::new(sr)),
        kind::SWEEP => Box::new(sweep::Sweep::new(sr)),
        kind::SPAN => Box::new(span::Span::new(sr)),
        kind::TIDE => Box::new(tide::Tide::new(sr)),
        kind::PRISM | kind::TRACE => Box::new(analyzers::PassThrough),
        kind::FORK => Box::new(analyzers::Fork::new(sr)),
        kind::TAME => Box::new(tame::Tame::new(sr)),
        kind::KILN => Box::new(kiln::Kiln::new(sr)),
        _ => return None,
    };
    let count = specs::PARAMS[kind as usize].len();
    for (i, v) in params.iter().enumerate().take(count) {
        fx.set_param(i, *v);
    }
    fx.reset();
    Some(fx)
}

/// An effect in a mixer slot: the effect plus its bypass / mix crossfade
/// and the tap its editor reads.
pub struct FxUnit {
    pub id: u32,
    pub kind: u8,
    params: [f32; MAX_PARAMS],
    effect: Box<dyn Effect>,
    enabled: bool,
    mix: f32,
    /// Processed share of the output: enable/bypass and the slot mix,
    /// crossfaded so neither clicks.
    wet: Smoothed,
    /// Whether the effect is running (it is reset when it stops, so a
    /// re-enabled delay does not replay stale audio).
    running: bool,
    /// Keeps the unprocessed signal in step with an effect that lags, so
    /// the slot mix does not smear and bypassing does not shift the sound.
    align: Option<Line>,
    pub tap: Arc<FxTap>,
}

impl FxUnit {
    #[allow(clippy::too_many_arguments)]
    pub fn new(id: u32, kind: u8, params: &[f32; MAX_PARAMS], enabled: bool, mix: f32, sr: f32, tap: Arc<FxTap>) -> Option<Self> {
        let effect = build(kind, sr, params)?;
        Some(Self::wrap(id, kind, *params, effect, latency(kind), enabled, mix, sr, tap))
    }

    /// A plugin as a mixer effect.
    pub fn plugin(id: u32, runtime: Box<PluginRuntime>, enabled: bool, mix: f32, sr: f32, tap: Arc<FxTap>) -> Self {
        let lag = (runtime.latency as usize).min(MAX_LATENCY);
        Self::wrap(id, PLUGIN, [0.0; MAX_PARAMS], Box::new(plugin::Plugin(runtime)), lag, enabled, mix, sr, tap)
    }

    #[allow(clippy::too_many_arguments)]
    fn wrap(id: u32, kind: u8, params: [f32; MAX_PARAMS], effect: Box<dyn Effect>, lag: usize, enabled: bool, mix: f32, sr: f32, tap: Arc<FxTap>) -> Self {
        tap.set_sample_rate(sr as u32);
        let mix = mix.clamp(0.0, 1.0);
        let w = if enabled { mix } else { 0.0 };
        let align = (lag > 0).then(|| Line::new(lag));
        Self { id, kind, params, effect, enabled, mix, wet: Smoothed::new(w, 0.012, sr), running: enabled, align, tap }
    }

    /// Frames the output lags behind the input, bypassed or not.
    pub fn latency(&self) -> usize {
        self.align.as_ref().map_or(0, |a| a.len())
    }

    /// Whether the insert must keep running for this effect although its
    /// input is silent.
    pub fn awake(&self) -> bool {
        (self.running && self.effect.awake()) || self.align.as_ref().is_some_and(|a| !a.silent())
    }

    pub fn set_plugin_param(&mut self, id: u32, value: f64) {
        self.effect.set_plugin_param(id, value);
    }

    /// The amp modeler in this slot, if it is one.
    pub fn kiln(&mut self) -> Option<&mut kiln::Kiln> {
        self.effect.kiln()
    }

    /// Gives an amp modeler its model (None: its built-in amp). Swaps at
    /// once while the effect is not running, else crossfades. Models no
    /// longer needed go to `sink`, or are collected later (see
    /// `Kiln::take_retired`). False (and `model` to `sink`) when this is
    /// not an amp modeler.
    pub fn load_kiln(&mut self, model: Option<Box<kiln::ModelRuntime>>, sink: &mut dyn FnMut(Box<kiln::ModelRuntime>)) -> bool {
        let immediate = !self.running;
        match self.effect.kiln() {
            Some(k) => {
                k.load(model, immediate, sink);
                true
            }
            None => {
                if let Some(m) = model {
                    sink(m);
                }
                false
            }
        }
    }

    pub fn param(&self, index: usize) -> f32 {
        self.params.get(index).copied().unwrap_or(0.0)
    }

    pub fn set_param(&mut self, index: usize, value: f32) {
        let Some(r) = specs::PARAMS.get(self.kind as usize).and_then(|p| p.get(index)) else { return };
        let v = r.clamp(value);
        if self.params[index] != v {
            self.params[index] = v;
            self.effect.set_param(index, v);
        }
    }

    pub fn set_state(&mut self, enabled: bool, mix: f32) {
        self.enabled = enabled;
        self.mix = if mix.is_finite() { mix.clamp(0.0, 1.0) } else { 1.0 };
    }

    pub fn enabled(&self) -> bool {
        self.enabled
    }

    pub fn mix(&self) -> f32 {
        self.mix
    }

    /// Processes a block in place. `dry` is scratch space for the mix.
    pub fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, dry: &mut [[f32; BLOCK]; 2]) {
        let n = l.len();
        self.wet.set_target(if self.enabled { self.mix } else { 0.0 });
        let (dl, dr) = dry.split_at_mut(1);
        let (dl, dr) = (&mut dl[0][..n], &mut dr[0][..n]);
        if let Some(a) = self.align.as_mut() {
            dl.copy_from_slice(l);
            dr.copy_from_slice(r);
            a.run(dl, dr);
        }
        if !self.enabled && self.wet.current() == 0.0 {
            if self.running {
                self.effect.reset();
                self.running = false;
            }
            if self.align.is_some() {
                l.copy_from_slice(dl);
                r.copy_from_slice(dr);
            }
            return;
        }
        self.running = true;
        if self.wet.current() == 1.0 && self.wet.target() == 1.0 {
            self.effect.process(l, r, ctx, &self.tap);
        } else {
            if self.align.is_none() {
                dl.copy_from_slice(l);
                dr.copy_from_slice(r);
            }
            self.effect.process(l, r, ctx, &self.tap);
            for i in 0..n {
                let w = self.wet.next();
                l[i] = dl[i] + (l[i] - dl[i]) * w;
                r[i] = dr[i] + (r[i] - dr[i]) * w;
            }
        }
        if !self.effect.taps_itself() {
            self.tap.push(l, r);
        }
    }
}

/// Equal-power dry/wet gains for a 0..1 mix.
#[inline]
pub(crate) fn mix_gains(mix: f32) -> (f32, f32) {
    let a = mix.clamp(0.0, 1.0) * std::f32::consts::FRAC_PI_2;
    (a.cos(), a.sin())
}

/// Length of a note division in quarter notes, for the delay choices
/// (1/32 … 1/1 with triplet and dotted variants).
pub(crate) fn note_div_beats(index: usize) -> f32 {
    const T: f32 = 2.0 / 3.0;
    const D: f32 = 1.5;
    const DIVS: [f32; 14] = [0.125, 0.25 * T, 0.25, 0.25 * D, 0.5 * T, 0.5, 0.5 * D, T, 1.0, D, 2.0 * T, 2.0, 2.0 * D, 4.0];
    DIVS[index.min(DIVS.len() - 1)]
}

#[cfg(test)]
pub(crate) mod test_util {
    use super::*;

    pub const SR: f32 = 48_000.0;

    pub fn ctx<'a>(sc_l: &'a [f32], sc_r: &'a [f32], connected: bool) -> FxContext<'a> {
        FxContext { sr: SR, tempo: 120.0, position: 0.0, playing: true, numerator: 4, denominator: 4, sc_l, sc_r, sc_connected: connected }
    }

    /// Builds `kind` with defaults and the given overrides.
    pub fn make(kind: u8, overrides: &[(usize, f32)]) -> Box<dyn Effect> {
        let mut p = sanitize_params(kind, &[]);
        for (i, v) in overrides {
            p[*i] = *v;
        }
        build(kind, SR, &p).unwrap()
    }

    /// Runs `fx` over a stereo signal in BLOCK chunks; returns (l, r).
    pub fn run(fx: &mut dyn Effect, l: &[f32], r: &[f32]) -> (Vec<f32>, Vec<f32>) {
        run_sc(fx, l, r, None)
    }

    pub fn run_sc(fx: &mut dyn Effect, l: &[f32], r: &[f32], sc: Option<(&[f32], &[f32])>) -> (Vec<f32>, Vec<f32>) {
        let tap = FxTap::new(false);
        let (mut ol, mut or) = (l.to_vec(), r.to_vec());
        let zeros = [0.0f32; BLOCK];
        let mut i = 0;
        let mut pos = 0.0;
        while i < l.len() {
            let n = (l.len() - i).min(BLOCK);
            let (scl, scr, con) = match sc {
                Some((a, b)) => (&a[i..i + n], &b[i..i + n], true),
                None => (&zeros[..n], &zeros[..n], false),
            };
            let mut c = ctx(scl, scr, con);
            c.position = pos;
            fx.process(&mut ol[i..i + n], &mut or[i..i + n], &c, &tap);
            pos += n as f64 * 120.0 / 60.0 * crate::PPQ as f64 / SR as f64;
            i += n;
        }
        (ol, or)
    }

    pub fn sine(freq: f32, amp: f32, frames: usize) -> Vec<f32> {
        (0..frames).map(|i| (std::f32::consts::TAU * freq * i as f32 / SR).sin() * amp).collect()
    }

    pub fn noise(frames: usize, amp: f32, seed: u32) -> Vec<f32> {
        let mut s = seed.max(1);
        (0..frames)
            .map(|_| {
                s ^= s << 13;
                s ^= s >> 17;
                s ^= s << 5;
                ((s >> 8) as f32 / (1u32 << 24) as f32 * 2.0 - 1.0) * amp
            })
            .collect()
    }

    pub fn rms(x: &[f32]) -> f32 {
        (x.iter().map(|v| (v * v) as f64).sum::<f64>() / x.len().max(1) as f64).sqrt() as f32
    }

    pub fn peak(x: &[f32]) -> f32 {
        x.iter().fold(0.0f32, |m, v| m.max(v.abs()))
    }

    pub fn db(x: f32) -> f32 {
        20.0 * x.max(1e-9).log10()
    }

    /// Hammers `kind` with loud noise while sweeping every parameter
    /// between its extremes; the output must stay finite and bounded.
    pub fn assert_stable(kind: u8) {
        let specs = specs::PARAMS[kind as usize];
        let mut fx = make(kind, &[]);
        let tap = FxTap::new(true);
        tap.watch();
        let src_l = noise(BLOCK, 4.0, 7);
        let src_r = noise(BLOCK, 4.0, 11);
        let sc = noise(BLOCK, 2.0, 3);
        for round in 0..600 {
            for (i, r) in specs.iter().enumerate() {
                let v = match (round + i) % 4 {
                    0 => r.min,
                    1 => r.max,
                    2 => r.def,
                    _ => r.min + (r.max - r.min) * 0.37,
                };
                fx.set_param(i, r.clamp(v));
            }
            let (mut l, mut r) = (src_l.clone(), src_r.clone());
            if round % 50 == 49 {
                l.fill(0.0);
                r.fill(0.0);
            }
            let mut c = ctx(&sc, &sc, round % 2 == 0);
            c.position = round as f64 * 100.0;
            fx.process(&mut l, &mut r, &c, &tap);
            for (a, b) in l.iter().zip(&r) {
                assert!(a.is_finite() && b.is_finite(), "{} produced NaN/inf (round {round})", specs::NAMES[kind as usize]);
                assert!(a.abs() < 1e4 && b.abs() < 1e4, "{} blew up (round {round}): {a} {b}", specs::NAMES[kind as usize]);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::test_util::*;
    use super::*;

    #[test]
    fn every_kind_builds_with_defaults() {
        for k in 0..NUM_KINDS as u8 {
            let p = sanitize_params(k, &[]);
            assert!(build(k, SR, &p).is_some(), "{}", specs::NAMES[k as usize]);
            for (i, r) in specs::PARAMS[k as usize].iter().enumerate() {
                assert!(r.min <= r.def && r.def <= r.max, "{} param {i}", specs::NAMES[k as usize]);
                assert_eq!(p[i], r.def);
            }
        }
        assert!(build(NUM_KINDS as u8, SR, &[0.0; MAX_PARAMS]).is_none());
    }

    #[test]
    fn every_kind_is_stable_under_abuse() {
        for k in 0..NUM_KINDS as u8 {
            assert_stable(k);
        }
    }

    #[test]
    fn params_are_clamped_and_rounded() {
        let p = sanitize_params(kind::PRESS, &[-500.0, f32::NAN, 0.0, 1e9]);
        assert_eq!(p[specs::press::THRESHOLD], -60.0);
        assert_eq!(p[specs::press::RATIO], 4.0, "NaN takes the default");
        assert_eq!(p[specs::press::ATTACK], 0.05);
        assert_eq!(p[specs::press::RELEASE], 3000.0);
        let q = sanitize_params(kind::RELAY, &[0.0, 3.4]);
        assert_eq!(q[specs::relay::DIV_L], 3.0);
    }

    #[test]
    fn bypass_crossfades_and_resets() {
        let tap = Arc::new(FxTap::new(false));
        let p = sanitize_params(kind::RELAY, &[0.0, 0.0, 0.0, 10.0, 10.0, 0.9, 0.0, 20.0, 20_000.0, 0.0, 0.0, 1.0]);
        let mut u = FxUnit::new(1, kind::RELAY, &p, true, 1.0, SR, tap).unwrap();
        let mut dry = [[0.0; BLOCK]; 2];
        let zeros = [0.0f32; BLOCK];
        let c = ctx(&zeros, &zeros, false);
        let (mut l, mut r) = (vec![0.5f32; BLOCK], vec![0.5f32; BLOCK]);
        u.process(&mut l, &mut r, &c, &mut dry);
        // Disable: the echo fades out within a few blocks, then the
        // effect stops and is reset.
        u.set_state(false, 1.0);
        let mut last = 1.0;
        for _ in 0..60 {
            let (mut l, mut r) = (vec![0.0f32; BLOCK], vec![0.0f32; BLOCK]);
            u.process(&mut l, &mut r, &c, &mut dry);
            last = peak(&l);
        }
        assert_eq!(last, 0.0);
        assert!(!u.running);
        // Re-enabled, it starts from silence (no stale echoes).
        u.set_state(true, 1.0);
        let (mut l, mut r) = (vec![0.0f32; BLOCK], vec![0.0f32; BLOCK]);
        u.process(&mut l, &mut r, &c, &mut dry);
        assert_eq!(peak(&l), 0.0);
    }

    #[test]
    fn slot_mix_blends_dry_and_wet() {
        let tap = Arc::new(FxTap::new(false));
        // Mosaic at 1 bit turns a small sine into a square; mix 0 keeps
        // the dry signal exactly.
        let p = sanitize_params(kind::MOSAIC, &[1.0, 1.0, 1.0, 0.0]);
        let mut u = FxUnit::new(2, kind::MOSAIC, &p, true, 0.0, SR, tap).unwrap();
        let mut dry = [[0.0; BLOCK]; 2];
        let zeros = [0.0f32; BLOCK];
        let c = ctx(&zeros, &zeros, false);
        let src = sine(440.0, 0.3, BLOCK);
        let (mut l, mut r) = (src.clone(), src.clone());
        u.process(&mut l, &mut r, &c, &mut dry);
        assert_eq!(l, src);
    }

    #[test]
    fn tap_keeps_the_latest_frames_while_watched() {
        let tap = FxTap::new(true);
        tap.push(&[1.0; 4], &[2.0; 4]);
        assert_eq!(tap.written(), 0, "nobody watching");
        tap.watch();
        let l: Vec<f32> = (0..8).map(|i| i as f32).collect();
        let r: Vec<f32> = (0..8).map(|i| -(i as f32)).collect();
        tap.push(&l, &r);
        assert_eq!(tap.snapshot(3), vec![5.0, -5.0, 6.0, -6.0, 7.0, -7.0]);
        tap.set_readout(2, -3.5);
        assert_eq!(tap.readouts()[2], -3.5);
        assert!(FxTap::new(false).snapshot(10).is_empty());
    }

    #[test]
    fn note_divisions() {
        assert_eq!(note_div_beats(8), 1.0);
        assert_eq!(note_div_beats(6), 0.75);
        assert!((note_div_beats(7) - 2.0 / 3.0).abs() < 1e-6);
        assert_eq!(note_div_beats(99), 4.0);
    }
}
