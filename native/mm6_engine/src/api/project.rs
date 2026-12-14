//! Project synchronization. The Dart model is the source of truth; these
//! calls mirror it into the engine.

use crate::api::instruments::InstrumentSync;
use crate::controller::{self, Controller};
use crate::instruments::{Instrument, KitParams, KitPad, Sf2Instrument, KIT_PADS};
use crate::song::{Channel, ChannelParams, InsertParams, Note, Pattern, Song};

#[derive(Debug, Clone, Copy)]
pub struct ChannelParamsDto {
    pub volume: f32,
    pub pan: f32,
    pub mute: bool,
    pub solo: bool,
    pub pitch: f32,
    pub root_key: u8,
    pub one_shot: bool,
    pub looped: bool,
    pub reverse: bool,
    pub attack: f32,
    pub decay: f32,
    pub sustain: f32,
    pub release: f32,
    /// 0 off, 1 low-pass, 2 high-pass, 3 band-pass, 4 notch.
    pub filter: u8,
    pub cutoff: f32,
    pub resonance: f32,
    pub insert: u32,
}

impl From<ChannelParamsDto> for ChannelParams {
    fn from(d: ChannelParamsDto) -> Self {
        ChannelParams {
            volume: d.volume.clamp(0.0, 1.0),
            pan: d.pan.clamp(-1.0, 1.0),
            mute: d.mute,
            solo: d.solo,
            pitch: d.pitch.clamp(-48.0, 48.0),
            root_key: d.root_key.min(127),
            one_shot: d.one_shot,
            looped: d.looped,
            reverse: d.reverse,
            attack: d.attack.clamp(0.0, 10.0),
            decay: d.decay.clamp(0.0, 10.0),
            sustain: d.sustain.clamp(0.0, 1.0),
            release: d.release.clamp(0.0, 10.0),
            filter: d.filter.min(4),
            cutoff: d.cutoff.clamp(20.0, 20_000.0),
            resonance: d.resonance.clamp(0.0, 1.0),
            insert: d.insert.min(32),
        }
    }
}

#[derive(Debug, Clone)]
pub struct ChannelSync {
    pub id: u32,
    /// Bank id (`builtin:…` or `file:…`); None = empty channel.
    pub sample_id: Option<String>,
    pub params: ChannelParamsDto,
    pub instrument: InstrumentSync,
}

#[derive(Debug, Clone, Copy)]
pub struct NoteSync {
    pub start: u64,
    pub length: u64,
    pub key: u8,
    pub velocity: f32,
    pub pan: f32,
    /// Glide the sounding notes to this key instead of a new note.
    pub slide: bool,
}

#[derive(Debug, Clone)]
pub struct ChannelNotes {
    pub channel_id: u32,
    pub notes: Vec<NoteSync>,
}

#[derive(Debug, Clone)]
pub struct PatternSync {
    pub length_ticks: u64,
    pub channel_notes: Vec<ChannelNotes>,
}

#[derive(Debug, Clone, Copy)]
pub struct InsertSync {
    pub volume: f32,
    pub pan: f32,
    pub mute: bool,
}

#[derive(Debug, Clone)]
pub struct ProjectSync {
    pub channels: Vec<ChannelSync>,
    pub patterns: Vec<PatternSync>,
    pub current_pattern: u32,
    pub swing: f32,
    /// Up to 33 entries (0 = master); missing entries keep defaults.
    pub inserts: Vec<InsertSync>,
}

fn resolve_instrument(c: &Controller, sync: &InstrumentSync, missing: &mut Vec<String>) -> Instrument {
    let mut lookup = |id: &str| {
        let s = c.sample(id);
        if s.is_none() {
            missing.push(id.to_owned());
        }
        s
    };
    match sync.kind {
        1 => Instrument::Trio(sync.trio.as_ref().map(Into::into).unwrap_or_default()),
        2 => Instrument::Orbit(sync.orbit.as_ref().map(Into::into).unwrap_or_default()),
        3 => {
            let mut kit = KitParams::default();
            for (pad, d) in kit.pads.iter_mut().zip(sync.kit.iter().flatten()).take(KIT_PADS) {
                *pad = KitPad {
                    sample: d.sample_id.as_deref().and_then(&mut lookup),
                    tune: d.tune.clamp(-24.0, 24.0),
                    decay: d.decay.clamp(0.02, 1.0),
                    level: d.level.clamp(0.0, 1.0),
                    pan: d.pan.clamp(-1.0, 1.0),
                    choke: d.choke.min(8),
                };
            }
            Instrument::Kit(Box::new(kit))
        }
        4 => match sync.sf2.as_ref() {
            Some(d) => match c.font(&d.font_id) {
                Some(font) => Instrument::Sf2(Box::new(Sf2Instrument {
                    font,
                    font_id: d.font_id.clone(),
                    bank: d.bank.clamp(0, 128),
                    preset: d.preset.clamp(0, 127),
                    runtime: None,
                })),
                None => {
                    missing.push(d.font_id.clone());
                    Instrument::Sampler
                }
            },
            None => Instrument::Sampler,
        },
        _ => Instrument::Sampler,
    }
}

/// Builds the engine song from a full project description. Unknown
/// sample / SoundFont ids leave the channel silent and are returned so the
/// UI can load or report the missing files.
pub fn sync_project(project: ProjectSync) -> Vec<String> {
    let mut c = controller::lock();
    let mut missing = Vec::new();
    let mut song = Song::default();
    for ch in &project.channels {
        let instrument = resolve_instrument(&c, &ch.instrument, &mut missing);
        let sample = match instrument {
            Instrument::Sampler => ch.sample_id.as_deref().and_then(|id| {
                let s = c.sample(id);
                if s.is_none() {
                    missing.push(id.to_owned());
                }
                s
            }),
            _ => None,
        };
        song.channels.push(Channel { id: ch.id, params: ch.params.into(), sample, instrument });
    }
    song.patterns = project
        .patterns
        .iter()
        .map(|p| {
            let mut notes = vec![Vec::new(); song.channels.len()];
            for cn in &p.channel_notes {
                if let Some(i) = song.channel_index(cn.channel_id) {
                    notes[i] = cn
                        .notes
                        .iter()
                        .map(|n| Note {
                            start: n.start,
                            length: n.length.max(1),
                            key: n.key.min(127),
                            velocity: n.velocity.clamp(0.0, 1.0),
                            pan: n.pan.clamp(-1.0, 1.0),
                            slide: n.slide,
                        })
                        .collect();
                }
            }
            Pattern { length: p.length_ticks, notes }
        })
        .collect();
    song.current_pattern = project.current_pattern as usize;
    song.swing = project.swing.clamp(0.0, 1.0);
    for (i, ins) in project.inserts.iter().enumerate().take(song.inserts.len()) {
        song.inserts[i] = InsertParams { volume: ins.volume.clamp(0.0, 1.0), pan: ins.pan.clamp(-1.0, 1.0), mute: ins.mute };
    }
    c.replace_song(song);
    missing.sort();
    missing.dedup();
    missing
}

/// Fast path for knob moves: no song rebuild. Returns false if the channel
/// is unknown to the engine (the caller should run a full sync).
#[flutter_rust_bridge::frb(sync)]
pub fn set_channel_params(channel_id: u32, params: ChannelParamsDto) -> bool {
    controller::lock().set_channel_params(channel_id, params.into())
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_insert_params(index: u32, volume: f32, pan: f32, mute: bool) {
    controller::lock().set_insert_params(index as usize, InsertParams { volume, pan, mute });
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_current_pattern(index: u32) {
    controller::lock().set_current_pattern(index as usize);
}

#[flutter_rust_bridge::frb(sync)]
pub fn set_swing(swing: f32) {
    controller::lock().set_swing(swing);
}

/// Live preview (clicking a channel, computer keyboard, MIDI input).
#[flutter_rust_bridge::frb(sync)]
pub fn note_on(channel_id: u32, key: u8, velocity: f32) {
    controller::lock().note_on(channel_id, key, velocity);
}

#[flutter_rust_bridge::frb(sync)]
pub fn note_off(channel_id: u32, key: u8) {
    controller::lock().note_off(channel_id, key);
}

#[flutter_rust_bridge::frb(sync)]
pub fn all_notes_off() {
    controller::lock().all_notes_off();
}
