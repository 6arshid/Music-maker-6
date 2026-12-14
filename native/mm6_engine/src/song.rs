//! Song data as the audio thread sees it. Built on the control thread,
//! handed over whole (`Box<Song>`) and never resized by the audio thread.

use std::sync::Arc;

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

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct InsertParams {
    pub volume: f32,
    pub pan: f32,
    pub mute: bool,
}

impl Default for InsertParams {
    fn default() -> Self {
        Self { volume: 0.8, pan: 0.0, mute: false }
    }
}

#[derive(Clone, Debug)]
pub struct Song {
    pub channels: Vec<Channel>,
    pub patterns: Vec<Pattern>,
    pub current_pattern: usize,
    /// 0..1.
    pub swing: f32,
    pub inserts: Vec<InsertParams>,
}

impl Default for Song {
    fn default() -> Self {
        Self {
            channels: Vec::new(),
            patterns: vec![Pattern { length: STEP_TICKS * 16, notes: Vec::new() }],
            current_pattern: 0,
            swing: 0.0,
            inserts: vec![InsertParams::default(); NUM_INSERTS],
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
        self.inserts.resize(NUM_INSERTS, InsertParams::default());
        self.current_pattern = self.current_pattern.min(self.patterns.len() - 1);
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
