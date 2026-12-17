//! Mixer synchronization and effect editor data. The Dart model is the
//! source of truth: `sync_mixer` mirrors it whole (the controller sends
//! only what changed); the `set_*` calls are fast paths for knob moves.

use crate::analysis;
use crate::controller::{self, InsertWant, SlotWant};
use crate::api::plugins::PluginRefDto;
use crate::fx::{self, FX_SLOTS};
use crate::mixer::Route;
use crate::song::{InsertParams, NUM_INSERTS};

#[derive(Debug, Clone, Copy)]
pub struct InsertParamsDto {
    /// 0..1 fader, 0.8 = unity.
    pub volume: f32,
    pub pan: f32,
    /// 0 mono .. 1 unchanged .. 2 extra wide.
    pub width: f32,
    pub invert: bool,
    pub mute: bool,
    pub solo: bool,
}

impl From<InsertParamsDto> for InsertParams {
    fn from(d: InsertParamsDto) -> Self {
        let f = |v: f32, lo: f32, hi: f32, def: f32| if v.is_finite() { v.clamp(lo, hi) } else { def };
        InsertParams {
            volume: f(d.volume, 0.0, 1.0, 0.8),
            pan: f(d.pan, -1.0, 1.0, 0.0),
            width: f(d.width, 0.0, 2.0, 1.0),
            invert: d.invert,
            mute: d.mute,
            solo: d.solo,
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct RouteDto {
    /// Target insert (0 = master).
    pub to: u32,
    pub level: f32,
    /// Feeds the target's sidechain input instead of its audio.
    pub sidechain: bool,
}

#[derive(Debug, Clone)]
pub struct FxSlotDto {
    /// Slot 0..9.
    pub slot: u32,
    /// Stable id of the effect (the project's id), so moving an effect to
    /// another slot keeps it running.
    pub id: u32,
    /// Effect kind code (see the generated parameter tables).
    pub kind: u32,
    pub enabled: bool,
    /// Slot dry/wet 0..1.
    pub mix: f32,
    /// Parameter values in table order (real units).
    pub params: Vec<f32>,
    /// The plugin of a slot of kind `fxPluginKind`.
    pub plugin: Option<PluginRefDto>,
}

#[derive(Debug, Clone)]
pub struct MixerInsertSync {
    pub params: InsertParamsDto,
    pub routes: Vec<RouteDto>,
    pub slots: Vec<FxSlotDto>,
}

#[derive(Debug, Clone)]
pub struct MixerSync {
    /// Up to 33 entries (0 = master); missing inserts get defaults.
    pub inserts: Vec<MixerInsertSync>,
}

fn want_slot(d: &FxSlotDto) -> SlotWant {
    let plugin = d.plugin.as_ref().and_then(|p| p.to_ref());
    let kind = match (d.kind, &plugin) {
        (_, Some(_)) => fx::PLUGIN,
        // Not a plugin after all: a kind nobody knows stays empty.
        (k, None) => k.min(fx::PLUGIN as u32 - 1) as u8,
    };
    SlotWant { id: d.id, kind, enabled: d.enabled, mix: d.mix, params: d.params.clone(), plugin }
}

#[flutter_rust_bridge::frb(sync)]
pub fn sync_mixer(sync: MixerSync) {
    let mut want: Vec<InsertWant> = (0..NUM_INSERTS).map(|_| InsertWant::default()).collect();
    for w in want.iter_mut().skip(1) {
        w.routes = vec![Route { to: 0, level: 1.0, sidechain: false }];
    }
    for (b, ins) in sync.inserts.iter().enumerate().take(NUM_INSERTS) {
        let w = &mut want[b];
        w.params = ins.params.into();
        w.routes = ins
            .routes
            .iter()
            .filter(|r| (r.to as usize) < NUM_INSERTS)
            .map(|r| Route { to: r.to as u8, level: if r.level.is_finite() { r.level.clamp(0.0, 2.0) } else { 0.0 }, sidechain: r.sidechain })
            .collect();
        for s in &ins.slots {
            if (s.slot as usize) < FX_SLOTS {
                w.slots[s.slot as usize] = Some(want_slot(s));
            }
        }
    }
    controller::lock().sync_mixer(&want);
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_insert_params(index: u32, params: InsertParamsDto) {
    controller::lock().set_insert_params(index as usize, params.into());
}

/// Send level fast path; false when the route does not exist yet.
#[flutter_rust_bridge::frb(sync)]
pub fn set_route_level(from: u32, to: u32, level: f32) -> bool {
    controller::lock().set_route_level(from as usize, to as usize, level)
}

/// Effect knob fast path; false when the slot does not hold this effect
/// (the caller should sync the mixer).
#[flutter_rust_bridge::frb(sync)]
pub fn set_fx_slot(insert: u32, slot: FxSlotDto) -> bool {
    controller::lock().set_fx_slot(insert as usize, slot.slot as usize, &want_slot(&slot))
}

/// Live readouts of an effect (gain reduction, levels…; meaning per kind).
#[flutter_rust_bridge::frb(sync)]
pub fn fx_readouts(insert: u32, slot_id: u32) -> Vec<f32> {
    controller::lock().mixer.tap(insert as usize, slot_id).map(|t| t.readouts()).unwrap_or_default()
}

/// Latest `frames` frames (interleaved stereo) at an analyzer slot.
#[flutter_rust_bridge::frb(sync)]
pub fn fx_scope(insert: u32, slot_id: u32, frames: u32) -> Vec<f32> {
    let Some(tap) = controller::lock().mixer.tap(insert as usize, slot_id) else { return Vec::new() };
    tap.watch();
    tap.snapshot(frames as usize)
}

#[derive(Debug, Clone)]
pub struct SpectrumDto {
    pub sample_rate: u32,
    /// dBFS at `points` log-spaced frequencies from 20 Hz to 20 kHz.
    pub db: Vec<f32>,
}

/// Spectrum at an effect slot. `channel`: 0 mid, 1 side, 2 left, 3 right.
pub fn fx_spectrum(insert: u32, slot_id: u32, fft_size: u32, points: u32, channel: u32) -> SpectrumDto {
    let Some(tap) = controller::lock().mixer.tap(insert as usize, slot_id) else {
        return SpectrumDto { sample_rate: 48_000, db: vec![-160.0; points as usize] };
    };
    tap.watch();
    let frames = tap.snapshot(fft_size as usize);
    let mono = analysis::channel_of(&frames, channel.min(3) as u8);
    SpectrumDto { sample_rate: tap.sample_rate(), db: analysis::spectrum(&mono, tap.sample_rate(), fft_size as usize, points as usize) }
}

#[derive(Debug, Clone, Copy)]
pub struct PitchDto {
    /// 0 when no clear pitch.
    pub hz: f32,
    pub clarity: f32,
    /// Input level (linear peak of the latest block).
    pub level: f32,
}

/// Pitch at a tuner slot.
pub fn fx_pitch(insert: u32, slot_id: u32) -> PitchDto {
    let Some(tap) = controller::lock().mixer.tap(insert as usize, slot_id) else {
        return PitchDto { hz: 0.0, clarity: 0.0, level: 0.0 };
    };
    tap.watch();
    let sr = tap.sample_rate();
    let n = if sr > 64_000 { 8192 } else { 4096 };
    let mono = analysis::channel_of(&tap.snapshot(n), 0);
    let p = analysis::pitch(&mono, sr);
    let level = tap.readouts()[0];
    PitchDto { hz: if p.clarity >= 0.8 { p.hz } else { 0.0 }, clarity: p.clarity, level }
}
