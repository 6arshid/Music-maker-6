//! Project synchronization. The Dart model is the source of truth; these
//! calls mirror it into the engine.

use std::collections::HashSet;

use crate::api::instruments::InstrumentSync;
use crate::automation::{self, AutoPoint, Curve, Lane, MapCurve, ValueMap};
use crate::controller::{self, Controller};
use crate::dsp::db_to_gain;
use crate::instruments::{Instrument, KitParams, KitPad, PluginInstrument, Sf2Instrument, KIT_PADS};
use crate::song::{
    Arrangement, AudioClip, Channel, ChannelParams, Note, Pattern, PatternClip, Song, StretchMode, Track,
    MAX_TIME_RATIO, MIN_TIME_RATIO,
};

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

/// The notes of one channel in a pattern, one value per note in each list.
/// Lists of numbers cross the bridge in one piece, however long they are.
#[derive(Debug, Clone, Default)]
pub struct ChannelNotes {
    pub channel_id: u32,
    /// In ticks (PPQ 960), like `length`.
    pub start: Vec<u32>,
    pub length: Vec<u32>,
    pub key: Vec<u8>,
    pub velocity: Vec<f32>,
    pub pan: Vec<f32>,
    /// Not 0: glides the sounding notes to this key instead of starting a
    /// new one.
    pub slide: Vec<u8>,
}

impl ChannelNotes {
    /// The notes as the engine plays them; one that lacks a value is left
    /// out.
    fn notes(&self) -> Vec<Note> {
        let rest = self.length.iter().zip(&self.key).zip(&self.velocity).zip(&self.pan).zip(&self.slide);
        self.start
            .iter()
            .zip(rest)
            .map(|(&start, ((((&length, &key), &velocity), &pan), &slide))| Note {
                start: start as u64,
                length: length.max(1) as u64,
                key: key.min(127),
                velocity: if velocity.is_finite() { velocity.clamp(0.0, 1.0) } else { 0.0 },
                pan: if pan.is_finite() { pan.clamp(-1.0, 1.0) } else { 0.0 },
                slide: slide != 0,
            })
            .collect()
    }
}

#[derive(Debug, Clone)]
pub struct PatternSync {
    pub length_ticks: u64,
    pub channel_notes: Vec<ChannelNotes>,
}

#[derive(Debug, Clone, Copy)]
pub struct TrackSync {
    pub mute: bool,
    pub solo: bool,
    /// Mixer insert for the track's audio clips (0 = master).
    pub insert: u32,
}

/// Positions and lengths are in ticks (PPQ 960).
#[derive(Debug, Clone, Copy)]
pub struct PatternClipSync {
    /// Index into `ArrangementSync::tracks`.
    pub track: u32,
    pub start: u32,
    pub length: u32,
    /// Index into `ProjectSync::patterns`.
    pub pattern: u32,
    /// Pattern ticks skipped at the clip start.
    pub offset: u32,
    pub muted: bool,
}

#[derive(Debug, Clone)]
pub struct AudioClipSync {
    /// Stable clip id (keeps a playing clip going across syncs).
    pub id: u32,
    pub track: u32,
    pub start: u32,
    pub length: u32,
    /// Bank id of the source audio (`file:…`).
    pub sample_id: String,
    /// Source seconds skipped at the clip start.
    pub offset_secs: f64,
    /// −60 or lower = silent.
    pub gain_db: f32,
    pub fade_in: u32,
    pub fade_out: u32,
    /// Semitones, −24..24.
    pub pitch: f32,
    /// 0 original speed, 1 tape (speed and pitch together), 2 stretch.
    pub mode: u8,
    /// Timeline length ÷ source length, 0.25..4.
    pub ratio: f64,
    /// Tempo of the recording; > 0 follows the project tempo.
    pub source_bpm: f64,
    pub muted: bool,
}

/// One automation point: absolute timeline tick, knob position 0..1 and
/// the shape of the segment to the next point (0 linear, 1 step, 2 smooth).
#[derive(Debug, Clone, Copy)]
pub struct AutoPointSync {
    pub tick: f64,
    pub value: f32,
    pub curve: u8,
}

/// An automation clip, active from `start` for `length` ticks. Its points
/// may lie outside that range (trimmed edges).
#[derive(Debug, Clone)]
pub struct AutoClipSync {
    pub start: u32,
    pub length: u32,
    pub points: Vec<AutoPointSync>,
}

/// Knob position → parameter value, as the UI's knob maps it.
#[derive(Debug, Clone)]
pub struct ValueMapDto {
    /// 0 linear, 1 logarithmic, 2 square, 3 cube.
    pub curve: u8,
    pub min: f32,
    pub max: f32,
    /// Rounding step (0 = continuous).
    pub step: f32,
    /// Engine values of a stepped parameter's positions (empty = the
    /// rounded value itself).
    pub table: Vec<f32>,
}

/// All automation clips of one target, in playlist order.
#[derive(Debug, Clone)]
pub struct AutoLaneSync {
    /// `ch:<id>:vol`, `syn:<id>:<param>`, `pad:<id>:<pad>:<field>`,
    /// `ins:<n>:<field>`, `send:<from>:<to>`, `fx:<id>:<param>`,
    /// `fxmix:<id>`, `fxp:<id>:<plugin param>`, `chp:<id>:<plugin param>`,
    /// `swing` or `tempo`.
    pub target: String,
    pub map: ValueMapDto,
    pub clips: Vec<AutoClipSync>,
}

#[derive(Debug, Clone)]
pub struct ArrangementSync {
    pub tracks: Vec<TrackSync>,
    pub pattern_clips: Vec<PatternClipSync>,
    pub audio_clips: Vec<AudioClipSync>,
    /// Loop range in ticks; end ≤ start loops the whole song.
    pub loop_start: u32,
    pub loop_end: u32,
    pub automation: Vec<AutoLaneSync>,
}

#[derive(Debug, Clone)]
pub struct ProjectSync {
    pub channels: Vec<ChannelSync>,
    pub patterns: Vec<PatternSync>,
    pub current_pattern: u32,
    pub swing: f32,
    pub arrangement: ArrangementSync,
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
        5 => match sync.plugin.as_ref().and_then(|p| p.to_ref()) {
            Some(p) => Instrument::Plugin(Box::new(PluginInstrument::new(p))),
            None => Instrument::Sampler,
        },
        _ => Instrument::Sampler,
    }
}

fn finite_or(v: f64, fallback: f64) -> f64 {
    if v.is_finite() {
        v
    } else {
        fallback
    }
}

fn value_map(d: &ValueMapDto) -> ValueMap {
    let finite = |v: f32, or: f64| if v.is_finite() { v as f64 } else { or };
    ValueMap {
        curve: match d.curve {
            1 => MapCurve::Log,
            2 => MapCurve::Square,
            3 => MapCurve::Cube,
            _ => MapCurve::Linear,
        },
        min: finite(d.min, 0.0),
        max: finite(d.max, 1.0),
        step: finite(d.step, 0.0).max(0.0),
        table: d.table.iter().copied().filter(|v| v.is_finite()).collect(),
    }
}

/// Automation lanes whose targets exist in the song being built.
fn build_lanes(sync: &[AutoLaneSync], channels: &[Channel]) -> Vec<Lane> {
    sync.iter()
        .filter_map(|l| {
            let target = automation::parse_target(&l.target, channels)?;
            let clips = l
                .clips
                .iter()
                .map(|c| {
                    let points = c.points.iter().map(|p| AutoPoint { tick: p.tick, value: p.value as f64, curve: Curve::from_u8(p.curve) }).collect();
                    (c.start as f64, c.start as f64 + c.length as f64, points)
                })
                .collect();
            Lane::new(l.target.clone(), target, value_map(&l.map), clips)
        })
        .collect()
}

/// Builds the playlist. Audio clips whose stretch / pitch settings need a
/// variant that is not rendered yet play a stand-in and report the
/// variant id (`fx:…`) in `missing`.
fn build_arrangement(c: &mut Controller, sync: &ArrangementSync, channels: &[Channel], missing: &mut Vec<String>) -> Arrangement {
    let tempo = c.transport.tempo;
    let mut arr = Arrangement {
        tracks: sync.tracks.iter().map(|t| Track { mute: t.mute, solo: t.solo, insert: t.insert.min(32) }).collect(),
        loop_start: sync.loop_start as u64,
        loop_end: sync.loop_end as u64,
        lanes: build_lanes(&sync.automation, channels),
        ..Default::default()
    };
    arr.pattern_clips = sync
        .pattern_clips
        .iter()
        .map(|p| PatternClip {
            track: p.track as usize,
            start: p.start as u64,
            length: p.length as u64,
            pattern: p.pattern as usize,
            offset: p.offset as u64,
            muted: p.muted,
        })
        .collect();
    let mut used = HashSet::new();
    for d in &sync.audio_clips {
        let mut clip = AudioClip {
            id: d.id,
            track: d.track as usize,
            start: d.start as u64,
            length: d.length as u64,
            sample: None,
            sample_factor: 1.0,
            offset_secs: finite_or(d.offset_secs, 0.0).max(0.0),
            gain: if d.gain_db <= -60.0 { 0.0 } else { db_to_gain(d.gain_db.min(24.0)) },
            fade_in: d.fade_in as u64,
            fade_out: d.fade_out as u64,
            pitch: if d.pitch.is_finite() { d.pitch.clamp(-24.0, 24.0) } else { 0.0 },
            mode: match d.mode {
                1 => StretchMode::Resample,
                2 => StretchMode::Stretch,
                _ => StretchMode::Off,
            },
            ratio: finite_or(d.ratio, 1.0).clamp(MIN_TIME_RATIO, MAX_TIME_RATIO),
            source_bpm: finite_or(d.source_bpm, 0.0).clamp(0.0, 999.0),
            muted: d.muted,
        };
        let (factor, _) = clip.timing(tempo);
        match c.resolve_variant(&d.sample_id, factor) {
            Some((sample, f, need)) => {
                if sample.id.starts_with("fx:") {
                    used.insert(sample.id.clone());
                }
                clip.sample = Some(sample);
                clip.sample_factor = f;
                missing.extend(need);
            }
            None => missing.push(d.sample_id.clone()),
        }
        arr.audio_clips.push(clip);
    }
    c.retain_variants(&used);
    arr
}

/// Builds the engine song from a full project description. Unknown
/// sample / SoundFont ids leave the channel silent and are returned so the
/// UI can load or report the missing files; `fx:…` ids are stretched
/// variants to render with `prepare_audio_variant`.
pub fn sync_project(project: ProjectSync) -> Vec<String> {
    apply_project(&mut controller::lock(), project)
}

fn apply_project(c: &mut Controller, project: ProjectSync) -> Vec<String> {
    let mut missing = Vec::new();
    let mut song = Song::default();
    for ch in &project.channels {
        let instrument = resolve_instrument(c, &ch.instrument, &mut missing);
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
                    notes[i] = cn.notes();
                }
            }
            Pattern { length: p.length_ticks, notes }
        })
        .collect();
    song.current_pattern = project.current_pattern as usize;
    song.swing = project.swing.clamp(0.0, 1.0);
    song.arrangement = build_arrangement(c, &project.arrangement, &song.channels, &mut missing);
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

/// Holds the automation of `target` while the user moves (or records)
/// its control, so the move is heard; false lets the automation play again.
#[flutter_rust_bridge::frb(sync)]
pub fn touch_automation(target: String, touched: bool) {
    controller::lock().touch_automation(&target, touched);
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sample::Sample;

    fn tone(id: &str) -> Sample {
        let data = (0..24_000).map(|i| (i as f32 * 0.05).sin() * 0.5).collect();
        Sample { id: id.into(), name: id.into(), sample_rate: 48_000, channels: vec![data] }
    }

    fn clip(id: u32, mode: u8, ratio: f64) -> AudioClipSync {
        AudioClipSync {
            id,
            track: 0,
            start: 960,
            length: 1920,
            sample_id: "file:t".into(),
            offset_secs: 0.0,
            gain_db: -6.0,
            fade_in: 0,
            fade_out: 0,
            pitch: 0.0,
            mode,
            ratio,
            source_bpm: 0.0,
            muted: false,
        }
    }

    fn project(clips: Vec<AudioClipSync>) -> ProjectSync {
        ProjectSync {
            channels: vec![],
            patterns: vec![PatternSync { length_ticks: 3840, channel_notes: vec![] }],
            current_pattern: 0,
            swing: 0.0,
            arrangement: ArrangementSync {
                tracks: vec![TrackSync { mute: false, solo: false, insert: 0 }],
                pattern_clips: vec![PatternClipSync { track: 0, start: 0, length: 3840, pattern: 0, offset: 0, muted: false }],
                audio_clips: clips,
                loop_start: 0,
                loop_end: 0,
                automation: vec![],
            },
        }
    }

    #[test]
    fn note_lists_become_the_notes_of_their_channel() {
        let mut c = Controller::new();
        let mut p = project(vec![]);
        let params = ChannelParams::default();
        let dto = ChannelParamsDto {
            volume: params.volume,
            pan: params.pan,
            mute: params.mute,
            solo: params.solo,
            pitch: params.pitch,
            root_key: params.root_key,
            one_shot: params.one_shot,
            looped: params.looped,
            reverse: params.reverse,
            attack: params.attack,
            decay: params.decay,
            sustain: params.sustain,
            release: params.release,
            filter: params.filter,
            cutoff: params.cutoff,
            resonance: params.resonance,
            insert: params.insert,
        };
        p.channels = [7, 9].map(|id| ChannelSync { id, sample_id: None, params: dto, instrument: InstrumentSync { kind: 0, trio: None, orbit: None, kit: None, sf2: None, plugin: None } }).into();
        p.patterns[0].channel_notes = vec![
            ChannelNotes {
                channel_id: 9,
                start: vec![960, 0, 240],
                length: vec![240, 0, 480],
                key: vec![64, 200, 60],
                velocity: vec![0.5, 3.0, f32::NAN],
                pan: vec![-0.25, -7.0, f32::NAN],
                slide: vec![0, 1, 0],
            },
            // A channel the project does not have.
            ChannelNotes { channel_id: 8, start: vec![0], length: vec![1], key: vec![60], velocity: vec![1.0], pan: vec![0.0], slide: vec![0] },
            // The last note lacks its length.
            ChannelNotes { channel_id: 7, start: vec![0, 10], length: vec![5], key: vec![1, 2], velocity: vec![1.0; 2], pan: vec![0.0; 2], slide: vec![0; 2] },
        ];
        apply_project(&mut c, p);
        let notes = &c.song.patterns[0].notes;
        assert_eq!(notes[0], vec![Note::new(0, 5, 1, 1.0)]);
        assert_eq!(
            notes[1],
            vec![
                Note { start: 0, length: 1, key: 127, velocity: 1.0, pan: -1.0, slide: true },
                Note { start: 240, length: 480, key: 60, velocity: 0.0, pan: 0.0, slide: false },
                Note { start: 960, length: 240, key: 64, velocity: 0.5, pan: -0.25, slide: false },
            ],
            "in order, within range"
        );
    }

    #[test]
    fn arrangement_reaches_the_engine_song() {
        let mut c = Controller::new();
        c.insert_sample(tone("file:t"));
        let missing = apply_project(&mut c, project(vec![clip(4, 0, 1.0)]));
        assert!(missing.is_empty(), "{missing:?}");
        let arr = &c.song.arrangement;
        assert_eq!(arr.pattern_clips.len(), 1);
        assert_eq!(arr.audio_clips.len(), 1);
        let a = &arr.audio_clips[0];
        assert_eq!((a.id, a.start, a.length), (4, 960, 1920));
        assert!((a.gain - 0.501).abs() < 1e-3);
        assert_eq!(arr.end, 3840);
    }

    #[test]
    fn stretched_clips_ask_for_their_variant_and_use_it_once_rendered() {
        let mut c = Controller::new();
        c.insert_sample(tone("file:t"));
        let missing = apply_project(&mut c, project(vec![clip(1, 2, 2.0)]));
        assert_eq!(missing, vec!["fx:2.00000:file:t".to_string()]);
        assert_eq!(c.song.arrangement.audio_clips[0].sample_factor, 1.0, "source stands in");
        let src = c.sample("file:t").unwrap();
        c.insert_sample(crate::dsp::stretch::stretch_sample(&src, 2.0, missing[0].clone()));
        assert!(apply_project(&mut c, project(vec![clip(1, 2, 2.0)])).is_empty());
        assert_eq!(c.song.arrangement.audio_clips[0].sample_factor, 2.0);
        // Tape mode never needs a variant.
        assert!(apply_project(&mut c, project(vec![clip(1, 1, 3.0)])).is_empty());
    }

    #[test]
    fn automation_lanes_resolve_their_targets() {
        let mut c = Controller::new();
        let mut p = project(vec![]);
        let point = |tick: f64, value: f32| AutoPointSync { tick, value, curve: 0 };
        let map = ValueMapDto { curve: 0, min: 0.0, max: 1.0, step: 0.0, table: vec![] };
        p.arrangement.automation = vec![
            AutoLaneSync { target: "swing".into(), map: map.clone(), clips: vec![AutoClipSync { start: 0, length: 960, points: vec![point(0.0, 0.2), point(960.0, 0.4)] }] },
            // Unknown channel: dropped.
            AutoLaneSync { target: "ch:5:vol".into(), map: map.clone(), clips: vec![AutoClipSync { start: 0, length: 960, points: vec![point(0.0, 1.0)] }] },
            // No points: dropped.
            AutoLaneSync { target: "ins:1:vol".into(), map, clips: vec![AutoClipSync { start: 0, length: 960, points: vec![] }] },
        ];
        apply_project(&mut c, p);
        let lanes = &c.song.arrangement.lanes;
        assert_eq!(lanes.len(), 1);
        assert_eq!(lanes[0].key, "swing");
        assert!((lanes[0].value_at(480.0) - 0.3).abs() < 1e-6);
        // Touching survives a rebuild.
        c.touch_automation("swing", true);
        apply_project(&mut c, project(vec![]));
        let mut p = project(vec![]);
        p.arrangement.automation = vec![AutoLaneSync {
            target: "swing".into(),
            map: ValueMapDto { curve: 0, min: 0.0, max: 1.0, step: 0.0, table: vec![] },
            clips: vec![AutoClipSync { start: 0, length: 10, points: vec![point(0.0, 1.0)] }],
        }];
        apply_project(&mut c, p);
        assert!(c.song.arrangement.lanes[0].touched);
    }

    #[test]
    fn unknown_audio_is_reported() {
        let mut c = Controller::new();
        let missing = apply_project(&mut c, project(vec![clip(1, 0, 1.0)]));
        assert_eq!(missing, vec!["file:t".to_string()]);
        assert!(c.song.arrangement.audio_clips[0].sample.is_none());
    }
}
