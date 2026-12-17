//! Built-in instruments. Parameters are plain `Copy` data (except the kit,
//! which holds sample references, and the SoundFont player, which owns a
//! synthesizer instance built off the audio thread).

pub mod orbit;
pub mod osc;
pub mod plugin;
pub mod sf2;
pub mod trio;

use std::sync::Arc;

use crate::sample::Sample;

pub use plugin::PluginInstrument;
pub use sf2::Sf2Instrument;

/// Envelope times in seconds, sustain 0..1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Env {
    pub attack: f32,
    pub decay: f32,
    pub sustain: f32,
    pub release: f32,
}

impl Env {
    pub const fn new(attack: f32, decay: f32, sustain: f32, release: f32) -> Self {
        Self { attack, decay, sustain, release }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct OscParams {
    /// osc::WAVE_*.
    pub wave: u8,
    pub octave: i8,
    pub semi: i8,
    /// Cents.
    pub fine: f32,
    pub level: f32,
    /// Pulse width for the square wave.
    pub pw: f32,
}

impl OscParams {
    pub const fn new(wave: u8, octave: i8, semi: i8, fine: f32, level: f32) -> Self {
        Self { wave, octave, semi, fine, level, pw: 0.5 }
    }
}

pub const LFO_OFF: u8 = 0;
pub const LFO_PITCH: u8 = 1;
pub const LFO_CUTOFF: u8 = 2;
pub const LFO_AMP: u8 = 3;
pub const LFO_PAN: u8 = 4;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LfoParams {
    pub wave: u8,
    /// Hz.
    pub rate: f32,
    /// 0..1 (pitch: ±12 st, cutoff: ±4 oct, amp: depth, pan: width).
    pub amount: f32,
    /// LFO_* target.
    pub target: u8,
}

impl LfoParams {
    pub const OFF: Self = Self { wave: 0, rate: 5.0, amount: 0.0, target: LFO_OFF };
}

/// Three-oscillator subtractive synthesizer.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TrioParams {
    pub osc: [OscParams; 3],
    /// 1..=8 voices per oscillator.
    pub unison: u8,
    /// 0..1 → up to ±50 cents spread.
    pub detune: f32,
    /// 0..1 stereo width of the unison voices.
    pub spread: f32,
    /// 0 off, 1 LP, 2 HP, 3 BP, 4 notch.
    pub filter: u8,
    pub cutoff: f32,
    pub resonance: f32,
    /// −1..1 → ±6 octaves of filter-envelope sweep.
    pub env_amount: f32,
    /// 0..1 cutoff follows the key.
    pub key_track: f32,
    pub filter_env: Env,
    pub amp_env: Env,
    pub lfo: [LfoParams; 2],
    /// Portamento: each new note glides from the previous one over this
    /// many seconds (0 = off).
    pub glide: f32,
    /// Output gain 0..1.
    pub gain: f32,
}

impl Default for TrioParams {
    fn default() -> Self {
        Self {
            osc: [
                OscParams::new(osc::WAVE_SAW, 0, 0, 0.0, 0.8),
                OscParams::new(osc::WAVE_SAW, 0, 0, 7.0, 0.6),
                OscParams::new(osc::WAVE_SQUARE, -1, 0, 0.0, 0.0),
            ],
            unison: 1,
            detune: 0.2,
            spread: 0.5,
            filter: 1,
            cutoff: 3200.0,
            resonance: 0.2,
            env_amount: 0.25,
            key_track: 0.3,
            filter_env: Env::new(0.005, 0.4, 0.3, 0.3),
            amp_env: Env::new(0.005, 0.3, 0.8, 0.25),
            lfo: [LfoParams::OFF, LfoParams::OFF],
            glide: 0.0,
            gain: 0.7,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct OpParams {
    /// Frequency ratio to the note (0.5..16).
    pub ratio: f32,
    /// Cents.
    pub detune: f32,
    /// 0..1: output level (carrier) or modulation depth (modulator).
    pub level: f32,
    pub env: Env,
    /// 0..1 velocity sensitivity.
    pub velocity: f32,
}

impl OpParams {
    pub const fn new(ratio: f32, level: f32, env: Env) -> Self {
        Self { ratio, detune: 0.0, level, env, velocity: 0.5 }
    }
}

/// Four-operator FM synthesizer.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct OrbitParams {
    /// 0..=7, see `orbit::ALGORITHMS`.
    pub algorithm: u8,
    /// Operators 1–4 (index 0 = op 1, always a carrier).
    pub ops: [OpParams; 4],
    /// 0..1 self-feedback of operator 4.
    pub feedback: f32,
    /// Portamento time in seconds (0 = off).
    pub glide: f32,
    pub gain: f32,
}

impl Default for OrbitParams {
    fn default() -> Self {
        Self {
            algorithm: 0,
            ops: [
                OpParams::new(1.0, 0.8, Env::new(0.002, 1.2, 0.4, 0.4)),
                OpParams::new(1.0, 0.35, Env::new(0.002, 0.8, 0.3, 0.3)),
                OpParams::new(2.0, 0.0, Env::new(0.002, 0.5, 0.0, 0.3)),
                OpParams::new(1.0, 0.0, Env::new(0.002, 0.5, 0.0, 0.3)),
            ],
            feedback: 0.0,
            glide: 0.0,
            gain: 0.7,
        }
    }
}

/// One pad of the drum machine.
#[derive(Clone, Debug)]
pub struct KitPad {
    pub sample: Option<Arc<Sample>>,
    /// Semitones.
    pub tune: f32,
    /// 0.02..1: fraction of the sample that plays before a fast fade.
    pub decay: f32,
    pub level: f32,
    pub pan: f32,
    /// 0 = none; pads in the same group cut each other (open/closed hat).
    pub choke: u8,
}

impl Default for KitPad {
    fn default() -> Self {
        Self { sample: None, tune: 0.0, decay: 1.0, level: 0.8, pan: 0.0, choke: 0 }
    }
}

pub const KIT_PADS: usize = 16;
/// MIDI key of pad 1 (C2); pads map to consecutive keys.
pub const KIT_BASE_KEY: u8 = 36;

#[derive(Clone, Debug, Default)]
pub struct KitParams {
    pub pads: [KitPad; KIT_PADS],
}

impl KitParams {
    /// Pad for a key; keys outside the pad range play pad 1 so the step
    /// sequencer (key 60) always sounds.
    pub fn pad_for_key(key: u8) -> usize {
        let k = key as i32 - KIT_BASE_KEY as i32;
        if (0..KIT_PADS as i32).contains(&k) {
            k as usize
        } else {
            0
        }
    }
}

/// What a channel plays.
#[derive(Clone, Debug)]
pub enum Instrument {
    /// Plays the channel sample (parameters in `ChannelParams`).
    Sampler,
    Trio(TrioParams),
    Orbit(OrbitParams),
    Kit(Box<KitParams>),
    Sf2(Box<Sf2Instrument>),
    Plugin(Box<PluginInstrument>),
}

impl Instrument {
    /// Portamento time in seconds (0 = off).
    pub fn glide(&self) -> f32 {
        match self {
            Instrument::Trio(p) => p.glide,
            Instrument::Orbit(p) => p.glide,
            _ => 0.0,
        }
    }

    /// Applies a fast-path parameter change. Returns false when the change
    /// does not match the instrument kind (the caller resyncs).
    pub fn apply(&mut self, change: &SynthChange) -> bool {
        match (self, change) {
            (Instrument::Trio(p), SynthChange::Trio(n)) => *p = *n,
            (Instrument::Orbit(p), SynthChange::Orbit(n)) => *p = *n,
            (Instrument::Kit(k), SynthChange::KitPad { pad, tune, decay, level, pan, choke }) => {
                let Some(p) = k.pads.get_mut(*pad) else { return false };
                p.tune = *tune;
                p.decay = *decay;
                p.level = *level;
                p.pan = *pan;
                p.choke = *choke;
            }
            (Instrument::Sf2(s), SynthChange::Sf2Program { bank, preset }) => {
                s.bank = *bank;
                s.preset = *preset;
            }
            _ => return false,
        }
        true
    }
}

/// Allocation-free instrument parameter change (knob moves).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum SynthChange {
    Trio(TrioParams),
    Orbit(OrbitParams),
    KitPad { pad: usize, tune: f32, decay: f32, level: f32, pan: f32, choke: u8 },
    Sf2Program { bank: i32, preset: i32 },
}
