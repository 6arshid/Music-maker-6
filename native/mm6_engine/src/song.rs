//! Song data as the audio thread sees it. Built on the control thread,
//! handed over whole (`Box<Song>`) and never resized by the audio thread.

use std::sync::Arc;

use crate::automation::Lane;
use crate::instruments::Instrument;
use crate::sample::Sample;

/// 0 = master, 1..=32 = insert tracks.
pub const NUM_INSERTS: usize = 33;

/// Ticks of one 16th-note step at PPQ 960.
pub const STEP_TICKS: u64 = 240;

/// Maximum swing delay of an off-beat 16th, in ticks (2/3 of a step at
/// swing = 1; swing 0.5 gives a triplet feel).
pub const MAX_SWING_TICKS: f64 = 160.0;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ChannelParams {
    /// 0..1 knob, 0.8 = unity (see `dsp::volume_to_gain`).
    pub volume: f32,
    /// −1..1.
    pub pan: f32,
    pub mute: bool,
    pub solo: bool,
    /// Channel transpose in semitones (fractional = fine tune).
    pub pitch: f32,
    /// MIDI key at which the sample plays at its original pitch.
    pub root_key: u8,
    /// Play the whole sample regardless of note length (drums).
    pub one_shot: bool,
    /// Loop the sample while the note is held.
    pub looped: bool,
    pub reverse: bool,
    pub attack: f32,
    pub decay: f32,
    pub sustain: f32,
    pub release: f32,
    /// 0 off, 1 LP, 2 HP, 3 BP, 4 notch.
    pub filter: u8,
    pub cutoff: f32,
    pub resonance: f32,
    /// Mixer insert 0..=32 (0 = master).
    pub insert: u32,
}

impl Default for ChannelParams {
    fn default() -> Self {
        Self {
            volume: 0.8,
            pan: 0.0,
            mute: false,
            solo: false,
            pitch: 0.0,
            root_key: 60,
            one_shot: true,
            looped: false,
            reverse: false,
            attack: 0.0,
            decay: 0.0,
            sustain: 1.0,
            release: 0.01,
            filter: 0,
            cutoff: 20000.0,
            resonance: 0.0,
            insert: 0,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Note {
    pub start: u64,
    pub length: u64,
    pub key: u8,
    /// 0..1.
    pub velocity: f32,
    /// −1..1, added to the channel pan.
    pub pan: f32,
    /// Slide note: glides the channel's sounding voices to `key` over the
    /// note's length instead of starting a new voice.
    pub slide: bool,
}

impl Note {
    pub const fn new(start: u64, length: u64, key: u8, velocity: f32) -> Self {
        Self { start, length, key, velocity, pan: 0.0, slide: false }
    }
}

#[derive(Clone, Debug)]
pub struct Channel {
    pub id: u32,
    pub params: ChannelParams,
    pub sample: Option<Arc<Sample>>,
    pub instrument: Instrument,
}

impl Channel {
    pub fn sampler(id: u32, params: ChannelParams, sample: Option<Arc<Sample>>) -> Self {
        Self { id, params, sample, instrument: Instrument::Sampler }
    }

    /// Whether notes on this channel can make sound at all.
    pub fn playable(&self) -> bool {
        match &self.instrument {
            Instrument::Sampler => self.sample.is_some(),
            Instrument::Kit(k) => k.pads.iter().any(|p| p.sample.is_some()),
            _ => true,
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct Pattern {
    pub length: u64,
    /// Indexed like `Song::channels`; each list sorted by `start`.
    pub notes: Vec<Vec<Note>>,
}

/// Mixer insert strip settings (see `mixer`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct InsertParams {
    /// 0..1 fader, 0.8 = unity (see `dsp::volume_to_gain`).
    pub volume: f32,
    /// −1..1.
    pub pan: f32,
    /// Stereo width 0 (mono) .. 1 (unchanged) .. 2 (extra wide).
    pub width: f32,
    /// Polarity (phase) invert.
    pub invert: bool,
    pub mute: bool,
    pub solo: bool,
}

impl Default for InsertParams {
    fn default() -> Self {
        Self { volume: 0.8, pan: 0.0, width: 1.0, invert: false, mute: false, solo: false }
    }
}

/// A playlist track as the engine sees it.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Track {
    pub mute: bool,
    pub solo: bool,
    /// Mixer insert (0 = master) that audio clips on this track play into.
    pub insert: u32,
}

/// A pattern placed on the playlist. The pattern repeats when the clip is
/// longer than it; notes are cut at the clip end.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PatternClip {
    pub track: usize,
    pub start: u64,
    pub length: u64,
    /// Index into `Song::patterns`.
    pub pattern: usize,
    /// Pattern ticks skipped at the clip start (left-edge trim).
    pub offset: u64,
    pub muted: bool,
}

impl PatternClip {
    pub fn end(&self) -> u64 {
        self.start + self.length
    }
}

/// How an audio clip's length and pitch settings change its sound.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StretchMode {
    /// Plays at the recorded speed; a pitch shift keeps the timing.
    Off,
    /// Speed and pitch change together, like tape.
    Resample,
    /// The time ratio changes the length, not the pitch.
    Stretch,
}

/// Limits of an audio clip's time ratio (after tempo lock).
pub const MIN_TIME_RATIO: f64 = 0.25;
pub const MAX_TIME_RATIO: f64 = 4.0;

#[derive(Clone, Debug)]
pub struct AudioClip {
    /// Stable id from the project: lets playing voices survive a resync.
    pub id: u32,
    pub track: usize,
    pub start: u64,
    pub length: u64,
    /// The audio to play: the source, or a stretched variant of it.
    pub sample: Option<Arc<Sample>>,
    /// Stretch factor `sample` was rendered with (1 = the source itself).
    /// May differ from what the settings ask for while a new variant is
    /// being rendered: timing stays right, only the pitch is off.
    pub sample_factor: f64,
    /// Source seconds skipped at the clip start (left-edge trim).
    pub offset_secs: f64,
    /// Linear gain.
    pub gain: f32,
    pub fade_in: u64,
    pub fade_out: u64,
    /// Semitones.
    pub pitch: f32,
    pub mode: StretchMode,
    /// Timeline duration ÷ source duration (> 1 = slower).
    pub ratio: f64,
    /// Tempo the audio was recorded at; > 0 locks the clip to the project
    /// tempo (the ratio then scales with `source_bpm / tempo`).
    pub source_bpm: f64,
    pub muted: bool,
}

impl AudioClip {
    pub fn end(&self) -> u64 {
        self.start + self.length
    }

    /// The time ratio after the tempo lock.
    pub fn effective_ratio(&self, tempo: f64) -> f64 {
        let lock = if self.source_bpm > 0.0 { self.source_bpm / tempo.max(1.0) } else { 1.0 };
        (self.ratio * lock).clamp(MIN_TIME_RATIO, MAX_TIME_RATIO)
    }

    /// (stretch factor of the variant the settings need, source seconds
    /// played per timeline second).
    pub fn timing(&self, tempo: f64) -> (f64, f64) {
        let r = (self.pitch as f64 / 12.0).exp2();
        match self.mode {
            StretchMode::Off => (r, 1.0),
            StretchMode::Resample => (1.0, r / self.effective_ratio(tempo)),
            StretchMode::Stretch => {
                let q = self.effective_ratio(tempo);
                (q * r, 1.0 / q)
            }
        }
    }
}

/// The playlist: tracks, clips and the loop range, prepared for fast
/// lookups on the audio thread.
#[derive(Clone, Debug, Default)]
pub struct Arrangement {
    pub tracks: Vec<Track>,
    /// Sorted by start.
    pub pattern_clips: Vec<PatternClip>,
    /// Sorted by start.
    pub audio_clips: Vec<AudioClip>,
    /// (clip id, index into `audio_clips`), sorted by id.
    pub audio_index: Vec<(u32, usize)>,
    /// Longest clip of each kind: bounds the search for clips under a tick.
    pub max_pattern_clip: u64,
    pub max_audio_clip: u64,
    /// Loop range in ticks; empty (end ≤ start) loops the whole song.
    pub loop_start: u64,
    pub loop_end: u64,
    /// End of the last clip in ticks (0 = empty song).
    pub end: u64,
    pub any_solo: bool,
    /// Automation, one lane per automated parameter.
    pub lanes: Vec<Lane>,
}

impl Arrangement {
    #[inline]
    pub fn track_audible(&self, track: usize) -> bool {
        match self.tracks.get(track) {
            Some(t) => !t.mute && (!self.any_solo || t.solo),
            None => false,
        }
    }

    pub fn track_insert(&self, track: usize) -> usize {
        self.tracks.get(track).map_or(0, |t| (t.insert as usize).min(NUM_INSERTS - 1))
    }

    pub fn audio_clip_index(&self, id: u32) -> Option<usize> {
        self.audio_index.binary_search_by_key(&id, |e| e.0).ok().map(|i| self.audio_index[i].1)
    }

    /// Drops clips that point at missing tracks / patterns, sorts and
    /// builds the lookup tables.
    pub fn normalize(&mut self, patterns: usize) {
        let tracks = self.tracks.len();
        self.pattern_clips.retain(|c| c.track < tracks && c.pattern < patterns && c.length > 0);
        self.audio_clips.retain(|c| c.track < tracks && c.length > 0);
        self.pattern_clips.sort_by_key(|c| c.start);
        self.audio_clips.sort_by_key(|c| c.start);
        self.audio_index = self.audio_clips.iter().enumerate().map(|(i, c)| (c.id, i)).collect();
        self.audio_index.sort_unstable_by_key(|e| e.0);
        self.audio_index.dedup_by_key(|e| e.0);
        self.max_pattern_clip = self.pattern_clips.iter().map(|c| c.length).max().unwrap_or(0);
        self.max_audio_clip = self.audio_clips.iter().map(|c| c.length).max().unwrap_or(0);
        let pe = self.pattern_clips.iter().map(|c| c.end()).max().unwrap_or(0);
        let ae = self.audio_clips.iter().map(|c| c.end()).max().unwrap_or(0);
        self.end = pe.max(ae);
        self.any_solo = self.tracks.iter().any(|t| t.solo);
    }
}

#[derive(Clone, Debug)]
pub struct Song {
    pub channels: Vec<Channel>,
    pub patterns: Vec<Pattern>,
    pub current_pattern: usize,
    /// 0..1.
    pub swing: f32,
    pub arrangement: Arrangement,
}

impl Default for Song {
    fn default() -> Self {
        Self {
            channels: Vec::new(),
            patterns: vec![Pattern { length: STEP_TICKS * 16, notes: Vec::new() }],
            current_pattern: 0,
            swing: 0.0,
            arrangement: Arrangement::default(),
        }
    }
}

impl Song {
    pub fn any_solo(&self) -> bool {
        self.channels.iter().any(|c| c.params.solo)
    }

    pub fn channel_index(&self, id: u32) -> Option<usize> {
        self.channels.iter().position(|c| c.id == id)
    }

    /// Sorts notes and pads pattern note lists to the channel count so the
    /// audio thread can index without checks.
    pub fn normalize(&mut self) {
        let n = self.channels.len();
        if self.patterns.is_empty() {
            self.patterns.push(Pattern { length: STEP_TICKS * 16, notes: Vec::new() });
        }
        for p in &mut self.patterns {
            p.notes.resize_with(n, Vec::new);
            for list in &mut p.notes {
                list.sort_by_key(|note| note.start);
            }
            if p.length == 0 {
                p.length = STEP_TICKS * 16;
            }
        }
        self.current_pattern = self.current_pattern.min(self.patterns.len() - 1);
        self.arrangement.normalize(self.patterns.len());
    }

    /// Swing-adjusted start of a note in ticks: notes on the off-beat 16th
    /// of each 8th are delayed.
    #[inline]
    pub fn swung_start(&self, note: &Note) -> f64 {
        let s = note.start as f64;
        if note.start % (STEP_TICKS * 2) == STEP_TICKS {
            s + self.swing as f64 * MAX_SWING_TICKS
        } else {
            s
        }
    }
}
