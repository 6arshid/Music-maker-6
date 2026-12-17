//! Instrument descriptions exchanged with Dart and the fast path for
//! instrument knob moves.

use crate::api::plugins::PluginRefDto;
use crate::controller;
use crate::instruments::{Env, LfoParams, OpParams, OrbitParams, OscParams, SynthChange, TrioParams};

#[derive(Debug, Clone, Copy)]
pub struct EnvDto {
    pub attack: f32,
    pub decay: f32,
    pub sustain: f32,
    pub release: f32,
}

impl From<EnvDto> for Env {
    fn from(e: EnvDto) -> Self {
        Env::new(e.attack.clamp(0.0, 20.0), e.decay.clamp(0.0, 20.0), e.sustain.clamp(0.0, 1.0), e.release.clamp(0.0, 20.0))
    }
}

#[derive(Debug, Clone, Copy)]
pub struct OscDto {
    /// 0 sine, 1 saw, 2 square, 3 triangle, 4 noise.
    pub wave: u8,
    pub octave: i8,
    pub semi: i8,
    /// Cents.
    pub fine: f32,
    pub level: f32,
    pub pulse_width: f32,
}

impl From<OscDto> for OscParams {
    fn from(o: OscDto) -> Self {
        OscParams {
            wave: o.wave.min(4),
            octave: o.octave.clamp(-4, 4),
            semi: o.semi.clamp(-12, 12),
            fine: o.fine.clamp(-100.0, 100.0),
            level: o.level.clamp(0.0, 1.0),
            pw: o.pulse_width.clamp(0.05, 0.95),
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct LfoDto {
    /// 0 sine, 1 saw, 2 square, 3 triangle, 5 sample & hold.
    pub wave: u8,
    pub rate: f32,
    pub amount: f32,
    /// 0 off, 1 pitch, 2 cutoff, 3 amplitude, 4 pan.
    pub target: u8,
}

impl From<LfoDto> for LfoParams {
    fn from(l: LfoDto) -> Self {
        LfoParams { wave: l.wave.min(5), rate: l.rate.clamp(0.01, 40.0), amount: l.amount.clamp(0.0, 1.0), target: l.target.min(4) }
    }
}

#[derive(Debug, Clone)]
pub struct TrioDto {
    /// Three oscillators (missing entries are silent).
    pub osc: Vec<OscDto>,
    pub unison: u8,
    pub detune: f32,
    pub spread: f32,
    /// 0 off, 1 low-pass, 2 high-pass, 3 band-pass, 4 notch.
    pub filter: u8,
    pub cutoff: f32,
    pub resonance: f32,
    pub env_amount: f32,
    pub key_track: f32,
    pub filter_env: EnvDto,
    pub amp_env: EnvDto,
    /// Two LFOs.
    pub lfo: Vec<LfoDto>,
    pub glide: f32,
    pub gain: f32,
}

impl From<&TrioDto> for TrioParams {
    fn from(d: &TrioDto) -> Self {
        let silent = OscParams::new(0, 0, 0, 0.0, 0.0);
        let osc = |i: usize| d.osc.get(i).map_or(silent, |o| (*o).into());
        let lfo = |i: usize| d.lfo.get(i).map_or(LfoParams::OFF, |l| (*l).into());
        TrioParams {
            osc: [osc(0), osc(1), osc(2)],
            unison: d.unison.clamp(1, 8),
            detune: d.detune.clamp(0.0, 1.0),
            spread: d.spread.clamp(0.0, 1.0),
            filter: d.filter.min(4),
            cutoff: d.cutoff.clamp(20.0, 20_000.0),
            resonance: d.resonance.clamp(0.0, 1.0),
            env_amount: d.env_amount.clamp(-1.0, 1.0),
            key_track: d.key_track.clamp(0.0, 1.0),
            filter_env: d.filter_env.into(),
            amp_env: d.amp_env.into(),
            lfo: [lfo(0), lfo(1)],
            glide: d.glide.clamp(0.0, 5.0),
            gain: d.gain.clamp(0.0, 1.0),
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct OpDto {
    pub ratio: f32,
    pub detune: f32,
    pub level: f32,
    pub env: EnvDto,
    pub velocity: f32,
}

#[derive(Debug, Clone)]
pub struct OrbitDto {
    pub algorithm: u8,
    /// Four operators.
    pub ops: Vec<OpDto>,
    pub feedback: f32,
    pub glide: f32,
    pub gain: f32,
}

impl From<&OrbitDto> for OrbitParams {
    fn from(d: &OrbitDto) -> Self {
        let def = OrbitParams::default();
        let op = |i: usize| {
            d.ops.get(i).map_or(OpParams { level: 0.0, ..def.ops[i] }, |o| OpParams {
                ratio: o.ratio.clamp(0.125, 32.0),
                detune: o.detune.clamp(-100.0, 100.0),
                level: o.level.clamp(0.0, 1.0),
                env: o.env.into(),
                velocity: o.velocity.clamp(0.0, 1.0),
            })
        };
        OrbitParams {
            algorithm: d.algorithm.min(7),
            ops: [op(0), op(1), op(2), op(3)],
            feedback: d.feedback.clamp(0.0, 1.0),
            glide: d.glide.clamp(0.0, 5.0),
            gain: d.gain.clamp(0.0, 1.0),
        }
    }
}

#[derive(Debug, Clone)]
pub struct KitPadDto {
    /// Bank id of the pad sound; None = empty pad.
    pub sample_id: Option<String>,
    pub tune: f32,
    pub decay: f32,
    pub level: f32,
    pub pan: f32,
    pub choke: u8,
}

#[derive(Debug, Clone)]
pub struct Sf2Dto {
    /// Id returned by `load_soundfont`.
    pub font_id: String,
    pub bank: i32,
    pub preset: i32,
}

#[derive(Debug, Clone)]
pub struct InstrumentSync {
    /// 0 sampler, 1 Trio, 2 Orbit, 3 Kit, 4 SoundFont, 5 plugin.
    pub kind: u8,
    pub trio: Option<TrioDto>,
    pub orbit: Option<OrbitDto>,
    /// 16 pads (MIDI keys 36–51).
    pub kit: Option<Vec<KitPadDto>>,
    pub sf2: Option<Sf2Dto>,
    pub plugin: Option<PluginRefDto>,
}

#[derive(Debug, Clone)]
pub struct Sf2PresetDto {
    pub bank: i32,
    pub preset: i32,
    pub name: String,
}

#[derive(Debug, Clone)]
pub struct SoundFontInfo {
    pub id: String,
    pub presets: Vec<Sf2PresetDto>,
}

/// Parses a .sf2 file and registers it; returns its id and presets.
pub fn load_soundfont(path: String) -> anyhow::Result<SoundFontInfo> {
    let (id, font) = controller::load_soundfont_file(&path)?;
    let presets = crate::instruments::sf2::presets(&font)
        .into_iter()
        .map(|p| Sf2PresetDto { bank: p.bank, preset: p.preset, name: p.name })
        .collect();
    Ok(SoundFontInfo { id, presets })
}

#[flutter_rust_bridge::frb(sync)]
pub fn soundfont_presets(font_id: String) -> Vec<Sf2PresetDto> {
    controller::soundfont_presets(&font_id).into_iter().map(|p| Sf2PresetDto { bank: p.bank, preset: p.preset, name: p.name }).collect()
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_trio_params(channel_id: u32, params: TrioDto) -> bool {
    controller::lock().set_synth(channel_id, SynthChange::Trio((&params).into()))
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_orbit_params(channel_id: u32, params: OrbitDto) -> bool {
    controller::lock().set_synth(channel_id, SynthChange::Orbit((&params).into()))
}

/// Pad knobs (the pad sound itself changes through a full sync).
#[flutter_rust_bridge::frb(sync)]
pub fn set_kit_pad(channel_id: u32, pad: u32, tune: f32, decay: f32, level: f32, pan: f32, choke: u8) -> bool {
    controller::lock().set_synth(
        channel_id,
        SynthChange::KitPad {
            pad: pad as usize,
            tune: tune.clamp(-24.0, 24.0),
            decay: decay.clamp(0.02, 1.0),
            level: level.clamp(0.0, 1.0),
            pan: pan.clamp(-1.0, 1.0),
            choke: choke.min(8),
        },
    )
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_sf2_program(channel_id: u32, bank: i32, preset: i32) -> bool {
    controller::lock().set_synth(channel_id, SynthChange::Sf2Program { bank: bank.clamp(0, 128), preset: preset.clamp(0, 127) })
}
