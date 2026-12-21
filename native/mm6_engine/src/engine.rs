//! The real-time engine: transport, sample-accurate pattern scheduler,
//! instrument voices (sampler, drum kit, subtractive, FM, SoundFont),
//! the mixer (see `mixer`), metronome and metering.
//!
//! Everything here runs on the audio thread. All buffers are allocated in
//! `Engine::new`; `process` never allocates, locks, logs or performs I/O.
//! Large objects arrive through the command queue and leave through the
//! garbage queue so they are freed on a non-real-time thread.

use std::sync::Arc;
use crate::threads::Instant;

use rtrb::{Consumer, Producer};

use crate::dsp::adsr::Adsr;
use crate::dsp::interp::hermite;
use crate::dsp::smooth::Smoothed;
use crate::dsp::svf::{FilterMode, Svf};
use crate::dsp::{pan_gains, sanitize, volume_to_gain};
use crate::fx::kiln::ModelRuntime;
use crate::fx::{FxContext, FxUnit, FX_SLOTS};
use crate::input::InputPort;
use crate::instruments::orbit::OrbitVoice;
use crate::instruments::sf2::Sf2Event;
use crate::instruments::trio::{Glide, TrioVoice};
use crate::instruments::{osc, Instrument, KitParams, OrbitParams, SynthChange, TrioParams};
use crate::mixer::{Compensation, MixTransport, Mixer, MixerInit, Routing};
use crate::plugins::{NoteEvent, NoteKind, PluginRuntime};
use crate::sample::Sample;
use crate::song::{ChannelParams, InsertParams, Song, NUM_INSERTS};
use crate::telemetry::Telemetry;
use crate::PPQ;

mod clips;
mod input;
mod lanes;
mod preview;
use clips::{ClipVoice, MAX_CLIP_VOICES};
pub use input::InputRoute;
use input::{Capture, InputReader};
use preview::Preview;

/// Internal processing block (scheduling resolution is still per sample:
/// voices start at an exact frame offset inside a block).
pub const BLOCK: usize = 256;
pub const MAX_VOICES: usize = 256;
/// Above this many sounding voices the oldest are faded out so a free slot
/// is always available without a hard cut.
const SOFT_VOICE_LIMIT: usize = 224;
/// Gate values with special meaning (anything smaller counts down).
const PREVIEW_GATE: u64 = u64::MAX;
const ONE_SHOT_GATE: u64 = u64::MAX - 1;
/// Output frames over which a voice fades as it reaches the sample end.
const END_FADE: f64 = 64.0;
/// Control-rate chunk for pitch updates of sample voices.
const PITCH_CHUNK: usize = 16;
/// Release of a drum pad once its decay point is reached.
const PAD_DECAY_RELEASE: f32 = 0.06;

pub enum Command {
    ReplaceSong(Box<Song>),
    Play,
    Stop,
    /// Pause keeps the position.
    Pause,
    SetPosition(f64),
    SetTempo(f64),
    SetSignature(u32, u32),
    SetSongMode(bool),
    /// Song mode: loop the loop range (or the whole song) instead of
    /// stopping at the end.
    SetLoop(bool),
    SetMetronome(bool),
    SetCountIn(bool),
    SetRecordArmed(bool),
    SetCurrentPattern(usize),
    SetSwing(f32),
    SetChannelParams { index: usize, params: ChannelParams },
    SetSynth { index: usize, change: SynthChange },
    SetInsertParams { index: usize, params: InsertParams },
    SetRouting(Box<Routing>),
    SetRouteLevel { from: usize, to: usize, level: f32 },
    /// Delays that keep the mixer's paths in step.
    SetCompensation(Box<Compensation>),
    /// Gives a channel's plugin its runtime (None takes it away).
    SetChannelPlugin { index: usize, runtime: Option<Box<PluginRuntime>> },
    /// Puts a unit into a mixer slot (None empties it); the old unit goes
    /// to the garbage queue.
    SetEffect { insert: usize, slot: usize, unit: Option<Box<FxUnit>> },
    /// Slot i of the insert receives the unit of old slot `perm[i]`.
    ReorderSlots { insert: usize, perm: [u8; FX_SLOTS] },
    SetEffectParam { insert: usize, slot: usize, index: usize, value: f32 },
    /// Gives the amp modeler `id` in a slot its model (None: its built-in
    /// amp). It crossfades; the old model goes to the garbage queue.
    SetKilnModel { insert: usize, slot: usize, id: u32, model: Option<Box<ModelRuntime>> },
    SetSlotState { insert: usize, slot: usize, enabled: bool, mix: f32 },
    NoteOn { channel: usize, key: u8, velocity: f32 },
    NoteOff { channel: usize, key: u8 },
    AllNotesOff,
    /// The user holds (or records) an automated control: its lane waits.
    TouchLane { index: usize, touched: bool },
    /// Hands the engine an audio input (None closes it); the old port
    /// goes to the garbage queue.
    SetInput(Option<Box<InputPort>>),
    SetInsertInput { index: usize, route: InputRoute },
    /// Audio recording on / off, and the punch range in ticks.
    SetCapture { audio: bool, punch: Option<(f64, f64)> },
    /// Browser preview: plays the sound from its start at a volume
    /// (replacing what previews now), stops it, or changes the volume.
    PreviewPlay(Arc<Sample>, f32),
    PreviewStop,
    PreviewGain(f32),
}

pub enum Garbage {
    Song(Box<Song>),
    Sample(Arc<Sample>),
    Effect(Box<FxUnit>),
    Routing(Box<Routing>),
    Input(Box<InputPort>),
    Compensation(Box<Compensation>),
    Plugin(Box<PluginRuntime>),
    KilnModel(Box<ModelRuntime>),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TransportSnapshot {
    pub playing: bool,
    pub position: f64,
    pub tempo: f64,
    pub numerator: u32,
    pub denominator: u32,
    pub song_mode: bool,
    pub looping: bool,
    pub metronome: bool,
    pub count_in: bool,
    pub record_armed: bool,
}

impl Default for TransportSnapshot {
    fn default() -> Self {
        Self {
            playing: false,
            position: 0.0,
            tempo: 130.0,
            numerator: 4,
            denominator: 4,
            song_mode: false,
            looping: true,
            metronome: false,
            count_in: false,
            record_armed: false,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Kind {
    Sample,
    Kit,
    Trio,
    Orbit,
    /// Bookkeeping only: tracks the gate of a note sent to the channel's
    /// SoundFont synthesizer.
    Sf2,
    Plugin,
}

impl Kind {
    /// The sound comes from a synthesizer of the whole channel; the voice
    /// only keeps track of when the note ends.
    fn external(self) -> bool {
        matches!(self, Kind::Sf2 | Kind::Plugin)
    }
}

struct Voice {
    active: bool,
    kind: Kind,
    sample: Option<Arc<Sample>>,
    channel_id: u32,
    channel: usize,
    key: u8,
    velocity: f32,
    note_pan: f32,
    /// Frames to wait before the first output sample (sample accuracy).
    delay: usize,
    pos: f64,
    /// Sample rate / engine rate.
    rate: f64,
    reverse: bool,
    /// Kit pad index and the sample position where its decay fade starts.
    pad: usize,
    limit: f64,
    /// Frames left until note-off (PREVIEW_GATE = until NoteOff).
    gate: u64,
    env: Adsr,
    filter_l: Svf,
    filter_r: Svf,
    gain_l: Smoothed,
    gain_r: Smoothed,
    /// Current pitch in keys (slides and portamento move it).
    glide: Glide,
    trio: TrioVoice,
    orbit: OrbitVoice,
    /// Monotonic start counter for oldest-voice stealing.
    age: u64,
    preview: bool,
    /// Set once kill() has been issued (stolen / cut).
    dying: bool,
}

impl Voice {
    fn idle(sr: f32) -> Self {
        Self {
            active: false,
            kind: Kind::Sample,
            sample: None,
            channel_id: 0,
            channel: 0,
            key: 60,
            velocity: 0.0,
            note_pan: 0.0,
            delay: 0,
            pos: 0.0,
            rate: 1.0,
            reverse: false,
            pad: 0,
            limit: f64::INFINITY,
            gate: 0,
            env: Adsr::default(),
            filter_l: Svf::new(),
            filter_r: Svf::new(),
            gain_l: Smoothed::new(0.0, 0.004, sr),
            gain_r: Smoothed::new(0.0, 0.004, sr),
            glide: Glide::default(),
            trio: TrioVoice::default(),
            orbit: OrbitVoice::default(),
            age: 0,
            preview: false,
            dying: false,
        }
    }

    fn kill(&mut self, sr: f32) {
        match self.kind {
            Kind::Sample | Kind::Kit => self.env.kill(sr),
            Kind::Trio => self.trio.kill(sr),
            Kind::Orbit => self.orbit.kill(sr),
            Kind::Sf2 | Kind::Plugin => self.gate = 0,
        }
        self.dying = true;
    }

    fn released(&self) -> bool {
        match self.kind {
            Kind::Sample | Kind::Kit => self.env.is_releasing(),
            Kind::Trio => self.trio.is_releasing(),
            Kind::Orbit => self.orbit.is_releasing(),
            Kind::Sf2 | Kind::Plugin => self.gate == 0,
        }
    }
}

/// Simple sample-playback click for the metronome.
struct Click {
    sample: Option<Arc<Sample>>,
    pos: f64,
    step: f64,
    delay: usize,
    gain: f32,
    active: bool,
}

pub struct Engine {
    sr: f32,
    song: Box<Song>,
    commands: Consumer<Command>,
    garbage: Producer<Garbage>,
    telemetry: Arc<Telemetry>,

    t: TransportSnapshot,
    /// Remaining count-in ticks (> 0 while counting in).
    count_in_left: f64,
    count_in_total: f64,

    voices: Vec<Voice>,
    voice_counter: u64,
    any_solo: bool,

    /// Song mode: audio clip voices, and flags for the next block: start
    /// the clips under the playhead / stop at the song end.
    clip_voices: Vec<ClipVoice>,
    enter_pending: bool,
    stop_pending: bool,

    /// More than two only while the mixer holds them back.
    clicks: [Click; 8],
    click_hi: Option<Arc<Sample>>,
    click_lo: Option<Arc<Sample>>,

    /// Stereo bus buffers, [bus][frame].
    bus_l: Vec<[f32; BLOCK]>,
    bus_r: Vec<[f32; BLOCK]>,
    /// Synth voice render buffers.
    scratch_l: [f32; BLOCK],
    scratch_r: [f32; BLOCK],
    mixer: Mixer,
    cpu: f32,
    /// Bumped by every command: automation re-applies its values after a
    /// command may have overwritten them.
    auto_gen: u64,

    /// Audio input, the input of every insert, and recording.
    input: InputReader,
    input_routes: [InputRoute; NUM_INSERTS],
    capture: Capture,
    /// Output clock of the current callback: when its first frame is heard
    /// (stream clock ns, 0 = unknown), the same for the current block, the
    /// output latency (s) and the callback size (frames).
    playback_ns: u64,
    block_heard_at: u64,
    out_latency: f32,
    cb_frames: usize,
    /// Set by the transport inside the current block: a loop wrap (frame,
    /// from tick, to tick) or the song end (frame, tick).
    block_wrap: Option<(f64, f64, f64)>,
    block_end: Option<(f64, f64)>,
    /// Offline export: where playback ends and that the voices still
    /// sounding then ring out (see [`Engine::set_bounce`]).
    bounce: Option<Bounce>,
    /// The browser's sound preview, mixed in after the master.
    preview: Preview,
}

/// An export range as the engine plays it.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Bounce {
    /// Song mode: the timeline tick where playback ends.
    pub end: f64,
    /// Pattern mode: loops of the pattern still to play, this one included.
    pub loops_left: u32,
}

#[inline]
fn audible(p: &ChannelParams, any_solo: bool) -> bool {
    !p.mute && (!any_solo || p.solo)
}

#[inline]
fn voice_targets(p: &ChannelParams, level: f32, pan: f32, audible: bool) -> (f32, f32) {
    if !audible {
        return (0.0, 0.0);
    }
    let g = volume_to_gain(p.volume) * level;
    let (l, r) = pan_gains((p.pan + pan).clamp(-1.0, 1.0));
    (g * l, g * r)
}

fn push_garbage(garbage: &mut Producer<Garbage>, g: Garbage) {
    if let Err(rtrb::PushError::Full(g)) = garbage.push(g) {
        // The housekeeping thread is stalled; leaking is better than
        // freeing memory on the audio thread.
        std::mem::forget(g);
    }
}

impl Engine {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        sample_rate: u32,
        song: Box<Song>,
        transport: TransportSnapshot,
        commands: Consumer<Command>,
        garbage: Producer<Garbage>,
        telemetry: Arc<Telemetry>,
        click_hi: Option<Arc<Sample>>,
        click_lo: Option<Arc<Sample>>,
        mixer: MixerInit,
    ) -> Self {
        osc::warm_up();
        let sr = sample_rate as f32;
        let any_solo = song.any_solo();
        let mk_click = || Click { sample: None, pos: 0.0, step: 1.0, delay: 0, gain: 0.0, active: false };
        let mut e = Self {
            sr,
            song,
            commands,
            garbage,
            telemetry,
            t: TransportSnapshot { playing: false, ..transport },
            count_in_left: 0.0,
            count_in_total: 0.0,
            voices: (0..MAX_VOICES).map(|_| Voice::idle(sr)).collect(),
            voice_counter: 0,
            any_solo,
            clip_voices: (0..MAX_CLIP_VOICES).map(|_| ClipVoice::idle(sr)).collect(),
            enter_pending: false,
            stop_pending: false,
            clicks: std::array::from_fn(|_| mk_click()),
            click_hi,
            click_lo,
            bus_l: vec![[0.0; BLOCK]; NUM_INSERTS],
            bus_r: vec![[0.0; BLOCK]; NUM_INSERTS],
            scratch_l: [0.0; BLOCK],
            scratch_r: [0.0; BLOCK],
            mixer: Mixer::new(sr, mixer),
            cpu: 0.0,
            auto_gen: 0,
            input: InputReader::new(),
            input_routes: [InputRoute::NONE; NUM_INSERTS],
            capture: Capture::new(),
            playback_ns: 0,
            block_heard_at: 0,
            out_latency: 0.0,
            cb_frames: BLOCK,
            block_wrap: None,
            block_end: None,
            bounce: None,
            preview: Preview::new(sr),
        };
        e.snap_channel_gains();
        if transport.playing {
            e.start_playback();
        }
        e
    }

    pub fn transport(&self) -> TransportSnapshot {
        self.t
    }

    pub fn sample_rate(&self) -> u32 {
        self.sr as u32
    }

    pub fn song(&self) -> &Song {
        &self.song
    }

    pub fn active_voices(&self) -> usize {
        self.voices.iter().filter(|v| v.active).count()
    }

    #[inline]
    fn ticks_per_frame(&self) -> f64 {
        self.t.tempo / 60.0 * PPQ as f64 / self.sr as f64
    }

    fn beat_ticks(&self) -> f64 {
        PPQ as f64 * 4.0 / self.t.denominator.max(1) as f64
    }

    fn bar_ticks(&self) -> f64 {
        self.beat_ticks() * self.t.numerator.max(1) as f64
    }

    fn pattern_len(&self) -> f64 {
        self.song.patterns[self.song.current_pattern].length as f64
    }

    pub fn mixer(&self) -> &Mixer {
        &self.mixer
    }

    pub fn mixer_mut(&mut self) -> &mut Mixer {
        &mut self.mixer
    }

    /// Offline export: playback stops at timeline tick `end` (song mode)
    /// or after `loops` loops of the pattern (pattern mode). Notes are cut
    /// there; what still sounds then (releases, one-shots, effect tails)
    /// rings out instead of being faded.
    pub(crate) fn set_bounce(&mut self, end: f64, loops: u32) {
        self.bounce = Some(Bounce { end, loops_left: loops.max(1) });
    }

    /// Block frame (fractional) where the export range ended in the last
    /// block rendered, if it did.
    pub(crate) fn range_end_frame(&self) -> Option<f64> {
        self.block_end.map(|(f, _)| f)
    }

    /// Synthesizers that render a whole channel start at its level.
    fn snap_channel_gains(&mut self) {
        let any_solo = self.any_solo;
        for ch in self.song.channels.iter_mut() {
            let (tl, tr) = voice_targets(&ch.params, 1.0, 0.0, audible(&ch.params, any_solo));
            if let Instrument::Sf2(inst) = &mut ch.instrument {
                if let Some(rt) = inst.runtime.as_mut() {
                    rt.gain_l.snap(tl);
                    rt.gain_r.snap(tr);
                }
            }
            if let Instrument::Plugin(inst) = &mut ch.instrument {
                if let Some(rt) = inst.runtime.as_mut() {
                    rt.gain_l.snap(tl);
                    rt.gain_r.snap(tr);
                }
            }
        }
    }

    fn start_playback(&mut self) {
        self.t.playing = true;
        self.enter_pending = self.t.song_mode;
        self.stop_pending = false;
        if self.t.record_armed && self.t.count_in {
            self.count_in_total = self.bar_ticks();
            self.count_in_left = self.count_in_total;
        } else {
            self.count_in_left = 0.0;
        }
        // Notes starting exactly at the play position are scheduled by the
        // first block (half-open interval [pos, end)).
    }

    fn release_song_voices(&mut self) {
        let sr = self.sr;
        for v in self.voices.iter_mut() {
            if !v.active || v.preview {
                continue;
            }
            if v.delay > 0 && !v.kind.external() {
                // Not started yet: drop silently.
                v.active = false;
                v.delay = 0;
                if let Some(s) = v.sample.take() {
                    push_garbage(&mut self.garbage, Garbage::Sample(s));
                }
            } else {
                v.kill(sr);
            }
        }
        self.release_clip_voices_at(0);
    }

    /// Playback reached the end of the song (loop off): back to the start.
    fn finish_song(&mut self) {
        self.stop_pending = false;
        self.t.playing = false;
        self.t.position = 0.0;
        self.count_in_left = 0.0;
        if self.bounce.is_some() {
            // Export: held notes release as if they ended here; one-shots
            // play out and effect tails ring on.
            for v in self.voices.iter_mut() {
                if v.active && !v.preview && v.gate < ONE_SHOT_GATE {
                    v.gate = 0;
                }
            }
            self.release_clip_voices_at(0);
        } else {
            self.release_song_voices();
        }
    }

    /// Moves SoundFont synthesizers and plugins from the outgoing song to channels of
    /// the incoming one with the same id and font (no audio-thread
    /// allocation; the controller only builds synthesizers for new ones).
    fn adopt_runtimes(new: &mut Song, old: &mut Song) {
        for ch in new.channels.iter_mut() {
            if let Instrument::Plugin(inst) = &mut ch.instrument {
                if inst.runtime.is_none() {
                    let same = old.channels.iter_mut().find_map(|c| match &mut c.instrument {
                        Instrument::Plugin(o) if o.serial == inst.serial => Some(o),
                        _ => None,
                    });
                    inst.runtime = same.and_then(|o| o.runtime.take());
                }
            }
            let Instrument::Sf2(inst) = &mut ch.instrument else { continue };
            if inst.runtime.is_some() {
                continue;
            }
            let Some(oc) = old.channels.iter_mut().find(|c| c.id == ch.id) else { continue };
            if let Instrument::Sf2(oi) = &mut oc.instrument {
                if Arc::ptr_eq(&oi.font, &inst.font) {
                    inst.runtime = oi.runtime.take();
                }
            }
        }
    }

    fn handle(&mut self, cmd: Command) {
        self.auto_gen = self.auto_gen.wrapping_add(1);
        match cmd {
            Command::ReplaceSong(song) => {
                let mut old = std::mem::replace(&mut self.song, song);
                Self::adopt_runtimes(&mut self.song, &mut old);
                self.any_solo = self.song.any_solo();
                // Re-point voices at their channel's new index; voices whose
                // channel is gone or changed instrument fade out.
                for v in self.voices.iter_mut().filter(|v| v.active) {
                    let found = self.song.channels.iter().position(|c| c.id == v.channel_id);
                    let same_kind = found.is_some_and(|i| {
                        matches!(
                            (&self.song.channels[i].instrument, v.kind),
                            (Instrument::Sampler, Kind::Sample)
                                | (Instrument::Kit(_), Kind::Kit)
                                | (Instrument::Trio(_), Kind::Trio)
                                | (Instrument::Orbit(_), Kind::Orbit)
                                | (Instrument::Sf2(_), Kind::Sf2)
                                | (Instrument::Plugin(_), Kind::Plugin)
                        )
                    });
                    match found {
                        Some(i) if same_kind => v.channel = i,
                        _ => {
                            if v.kind.external() {
                                // Its synthesizer left with the old song.
                                v.active = false;
                            } else {
                                v.kill(self.sr);
                            }
                            v.channel = usize::MAX;
                        }
                    }
                }
                self.rebind_clip_voices();
                push_garbage(&mut self.garbage, Garbage::Song(old));
            }
            Command::Play => {
                if !self.t.playing {
                    self.start_playback();
                }
            }
            Command::Pause => {
                self.capture_cut();
                self.t.playing = false;
                self.count_in_left = 0.0;
                self.stop_pending = false;
                self.release_song_voices();
            }
            Command::Stop => {
                self.capture_cut();
                self.t.playing = false;
                self.count_in_left = 0.0;
                self.stop_pending = false;
                self.t.position = 0.0;
                self.release_song_voices();
            }
            Command::SetPosition(p) => {
                if self.t.playing {
                    self.capture_cut();
                }
                self.t.position = if p.is_finite() { p.max(0.0) } else { 0.0 };
                if !self.t.song_mode {
                    let len = self.pattern_len();
                    self.t.position %= len;
                }
                self.stop_pending = false;
                if self.t.playing {
                    self.release_song_voices();
                    self.enter_pending = self.t.song_mode;
                }
            }
            Command::SetTempo(bpm) => self.t.tempo = bpm.clamp(10.0, 999.0),
            Command::SetSignature(n, d) => {
                self.t.numerator = n.clamp(1, 32);
                self.t.denominator = d.clamp(1, 32);
            }
            Command::SetSongMode(on) => {
                if self.t.song_mode != on {
                    self.capture_cut();
                    self.t.song_mode = on;
                    self.t.position = 0.0;
                    self.stop_pending = false;
                    self.release_song_voices();
                    self.enter_pending = on && self.t.playing;
                }
            }
            Command::SetLoop(on) => self.t.looping = on,
            Command::SetMetronome(on) => self.t.metronome = on,
            Command::SetCountIn(on) => self.t.count_in = on,
            Command::SetRecordArmed(on) => {
                if !on {
                    self.capture_cut();
                }
                self.t.record_armed = on;
            }
            Command::SetCurrentPattern(i) => {
                if i < self.song.patterns.len() && i != self.song.current_pattern {
                    self.song.current_pattern = i;
                    if !self.t.song_mode {
                        self.t.position %= self.pattern_len();
                    }
                }
            }
            Command::SetSwing(s) => self.song.swing = s.clamp(0.0, 1.0),
            Command::SetChannelParams { index, params } => {
                if let Some(c) = self.song.channels.get_mut(index) {
                    c.params = params;
                    self.any_solo = self.song.channels.iter().any(|c| c.params.solo);
                }
            }
            Command::SetSynth { index, change } => {
                if let Some(c) = self.song.channels.get_mut(index) {
                    c.instrument.apply(&change);
                }
            }
            Command::SetInsertParams { index, params } => self.mixer.set_params(index, params),
            Command::SetRouting(routing) => {
                let old = self.mixer.set_routing(routing);
                push_garbage(&mut self.garbage, Garbage::Routing(old));
            }
            Command::SetRouteLevel { from, to, level } => self.mixer.set_route_level(from, to, level),
            Command::SetCompensation(c) => {
                let old = self.mixer.set_compensation(c);
                push_garbage(&mut self.garbage, Garbage::Compensation(old));
            }
            Command::SetChannelPlugin { index, runtime } => self.set_channel_plugin(index, runtime),
            Command::SetEffect { insert, slot, unit } => {
                if let Some(old) = self.mixer.set_unit(insert, slot, unit) {
                    push_garbage(&mut self.garbage, Garbage::Effect(old));
                }
            }
            Command::ReorderSlots { insert, perm } => self.mixer.reorder(insert, perm),
            Command::SetEffectParam { insert, slot, index, value } => self.mixer.set_effect_param(insert, slot, index, value),
            Command::SetKilnModel { insert, slot, id, model } => {
                let garbage = &mut self.garbage;
                self.mixer.set_kiln_model(insert, slot, id, model, &mut |m| push_garbage(garbage, Garbage::KilnModel(m)));
            }
            Command::SetSlotState { insert, slot, enabled, mix } => self.mixer.set_slot_state(insert, slot, enabled, mix),
            Command::NoteOn { channel, key, velocity } => {
                if channel < self.song.channels.len() {
                    self.start_voice(channel, key, velocity, 0.0, 0, PREVIEW_GATE, true);
                }
            }
            Command::NoteOff { channel, key } => {
                for v in self.voices.iter_mut() {
                    if v.active && v.preview && v.channel == channel && v.key == key && v.gate == PREVIEW_GATE {
                        v.gate = 0;
                    }
                }
            }
            Command::TouchLane { index, touched } => {
                if let Some(lane) = self.song.arrangement.lanes.get_mut(index) {
                    lane.touched = touched;
                    lane.applied = f32::NAN;
                }
            }
            Command::SetInput(port) => self.set_input(port),
            Command::SetInsertInput { index, route } => self.set_insert_input(index, route),
            Command::SetCapture { audio, punch } => self.set_capture(audio, punch),
            Command::PreviewPlay(sample, gain) => self.preview.play(sample, gain, &mut self.garbage),
            Command::PreviewStop => self.preview.stop(&mut self.garbage),
            Command::PreviewGain(gain) => self.preview.set_gain(gain),
            Command::AllNotesOff => {
                let sr = self.sr;
                for v in self.voices.iter_mut().filter(|v| v.active) {
                    if v.kind.external() {
                        v.active = false;
                    } else {
                        v.kill(sr);
                    }
                }
                for ch in self.song.channels.iter_mut() {
                    if let Instrument::Sf2(inst) = &mut ch.instrument {
                        if let Some(rt) = inst.runtime.as_mut() {
                            rt.push(Sf2Event { frame: 0, kind: 2, key: 0, velocity: 0 });
                        }
                    }
                    if let Instrument::Plugin(inst) = &mut ch.instrument {
                        if let Some(rt) = inst.runtime.as_mut() {
                            rt.push_note(NoteEvent { frame: 0, kind: NoteKind::AllOff, key: 0, velocity: 0.0 });
                        }
                    }
                }
            }
        }
    }

    #[inline]
    fn channel_audible(&self, idx: usize) -> bool {
        audible(&self.song.channels[idx].params, self.any_solo)
    }

    /// Finds a free voice slot, fading the oldest voices beyond the soft
    /// limit.
    fn alloc_voice(&mut self) -> usize {
        let sounding = self.voices.iter().filter(|v| v.active && !v.dying).count();
        if sounding >= SOFT_VOICE_LIMIT {
            let sr = self.sr;
            if let Some(v) = self.voices.iter_mut().filter(|v| v.active && !v.dying && !v.kind.external()).min_by_key(|v| v.age) {
                v.kill(sr);
            }
        }
        match self.voices.iter().position(|v| !v.active) {
            Some(s) => s,
            None => {
                // Every slot busy (all fading): reuse the oldest. Rare.
                let (i, _) = self.voices.iter().enumerate().min_by_key(|(_, v)| v.age).unwrap();
                if let Some(s) = self.voices[i].sample.take() {
                    push_garbage(&mut self.garbage, Garbage::Sample(s));
                }
                i
            }
        }
    }

    /// Pitch (in keys) a new voice on `channel` starts from when
    /// portamento is on: the most recent voice of that channel.
    fn porta_from(&self, channel: usize) -> Option<f32> {
        self.voices
            .iter()
            .filter(|v| v.active && !v.dying && v.channel == channel && !v.kind.external())
            .max_by_key(|v| v.age)
            .map(|v| v.glide.current)
    }

    /// Glides the sounding voices of `channel` to `key` over `frames`.
    /// Returns false when nothing was sounding (the caller plays a note).
    fn slide_channel(&mut self, channel: usize, key: u8, frames: f32) -> bool {
        let mut any = false;
        for v in self.voices.iter_mut() {
            if v.active && !v.dying && !v.preview && v.channel == channel && !v.kind.external() && v.kind != Kind::Kit && !v.released() {
                v.glide.glide_to(key as f32, frames);
                any = true;
            }
        }
        any
    }

    /// Starts a voice on `channel` `delay` frames into the current block.
    #[allow(clippy::too_many_arguments)]
    fn start_voice(&mut self, channel: usize, key: u8, velocity: f32, note_pan: f32, delay: usize, gate: u64, preview: bool) {
        let sr = self.sr;
        let params = self.song.channels[channel].params;
        let channel_id = self.song.channels[channel].id;
        let velocity = velocity.clamp(0.0, 1.0);
        let porta = self.song.channels[channel].instrument.glide();
        let porta_from = if porta > 0.0 { self.porta_from(channel) } else { None };

        // What to play.
        let channel_sample = self.song.channels[channel].sample.clone();
        let mut sample: Option<Arc<Sample>> = None;
        let mut pad = 0usize;
        let mut pad_choke = 0u8;
        let mut pad_decay = 1.0f32;
        let kind = match &mut self.song.channels[channel].instrument {
            Instrument::Sampler => {
                sample = channel_sample;
                Kind::Sample
            }
            Instrument::Kit(kit) => {
                pad = KitParams::pad_for_key(key);
                let p = &kit.pads[pad];
                sample = p.sample.clone();
                pad_choke = p.choke;
                pad_decay = p.decay;
                Kind::Kit
            }
            Instrument::Trio(_) => Kind::Trio,
            Instrument::Orbit(_) => Kind::Orbit,
            Instrument::Sf2(inst) => {
                let Some(rt) = inst.runtime.as_mut() else { return };
                rt.push(Sf2Event { frame: delay as u32, kind: 1, key, velocity: (velocity * 127.0).round().max(1.0) as u8 });
                Kind::Sf2
            }
            Instrument::Plugin(inst) => {
                let Some(rt) = inst.runtime.as_mut() else { return };
                rt.push_note(NoteEvent { frame: delay as u32, kind: NoteKind::On, key, velocity });
                Kind::Plugin
            }
        };
        if matches!(kind, Kind::Sample | Kind::Kit) {
            match &sample {
                Some(s) if s.frames() > 0 => {}
                _ => return,
            }
        }

        // Choke groups: a pad cuts the sounding pads of its group.
        if kind == Kind::Kit && pad_choke > 0 {
            if let Instrument::Kit(kit) = &self.song.channels[channel].instrument {
                for v in self.voices.iter_mut() {
                    if v.active && !v.dying && v.kind == Kind::Kit && v.channel == channel && kit.pads[v.pad].choke == pad_choke {
                        v.kill(sr);
                    }
                }
            }
        }

        let slot = self.alloc_voice();
        self.voice_counter += 1;
        let age = self.voice_counter;
        let trio_params = match &self.song.channels[channel].instrument {
            Instrument::Trio(p) => Some(*p),
            _ => None,
        };
        let orbit_params = match &self.song.channels[channel].instrument {
            Instrument::Orbit(p) => Some(*p),
            _ => None,
        };
        let v = &mut self.voices[slot];
        if let Some(old) = std::mem::replace(&mut v.sample, sample) {
            push_garbage(&mut self.garbage, Garbage::Sample(old));
        }
        v.active = true;
        v.kind = kind;
        v.channel_id = channel_id;
        v.channel = channel;
        v.key = key;
        v.velocity = velocity;
        v.note_pan = note_pan;
        v.delay = delay;
        v.age = age;
        v.preview = preview;
        v.dying = false;
        v.pad = pad;
        v.limit = f64::INFINITY;
        v.glide.set(key as f32);
        if let Some(from) = porta_from {
            if kind != Kind::Kit {
                v.glide.set(from);
                v.glide.glide_to(key as f32, porta * sr);
            }
        }
        v.gate = gate;
        match kind {
            Kind::Sample | Kind::Kit => {
                let s = v.sample.as_ref().expect("checked above");
                let frames = s.frames() as f64;
                v.rate = s.sample_rate as f64 / sr as f64;
                v.reverse = kind == Kind::Sample && params.reverse;
                v.pos = if v.reverse { frames - 1.0 } else { 0.0 };
                if kind == Kind::Kit {
                    v.gate = ONE_SHOT_GATE;
                    v.env.set(0.0, 0.0, 1.0, PAD_DECAY_RELEASE, sr);
                    if pad_decay < 1.0 {
                        v.limit = frames * pad_decay.clamp(0.02, 1.0) as f64;
                    }
                } else {
                    if params.one_shot {
                        v.gate = ONE_SHOT_GATE;
                    }
                    v.env.set(params.attack, params.decay, params.sustain, params.release, sr);
                }
                v.env.trigger();
                v.filter_l.reset();
                v.filter_r.reset();
            }
            Kind::Trio => v.trio.start(&trio_params.unwrap_or_default(), sr, age as u32 ^ 0x9E37_79B9),
            Kind::Orbit => v.orbit.start(&orbit_params.unwrap_or_default(), sr),
            Kind::Sf2 | Kind::Plugin => {}
        }
        let level = match kind {
            Kind::Sample => velocity,
            Kind::Kit => {
                let p = match &self.song.channels[channel].instrument {
                    Instrument::Kit(k) => (volume_to_gain(k.pads[pad].level), k.pads[pad].pan),
                    _ => (1.0, 0.0),
                };
                v.note_pan = note_pan + p.1;
                velocity * p.0
            }
            // Synths apply velocity themselves.
            _ => 1.0,
        };
        let (gl, gr) = voice_targets(&params, level, v.note_pan, true);
        v.gain_l.snap(gl);
        v.gain_r.snap(gr);
    }

    /// Schedules notes of pattern `pat` whose (swung) start lies in [a, b)
    /// pattern ticks; `frame0` is the block frame where tick `a` falls.
    /// Notes are cut at pattern tick `limit` (the end of a playlist clip).
    #[allow(clippy::too_many_arguments)]
    fn schedule_notes(&mut self, pat: usize, a: f64, b: f64, frame0: f64, tpf: f64, n: usize, limit: f64) {
        let n_channels = self.song.channels.len();
        let swing_max = crate::song::MAX_SWING_TICKS;
        for ch in 0..n_channels {
            if !self.channel_audible(ch) || !self.song.channels[ch].playable() {
                continue;
            }
            let list_len = self.song.patterns[pat].notes.get(ch).map_or(0, |l| l.len());
            if list_len == 0 {
                continue;
            }
            // Notes are sorted by unswung start; swing only delays.
            let lo = (a - swing_max).max(0.0) as u64;
            let first = self.song.patterns[pat].notes[ch].partition_point(|nt| nt.start < lo);
            for i in first..list_len {
                let note = self.song.patterns[pat].notes[ch][i];
                if note.start as f64 >= b {
                    break;
                }
                let s = self.song.swung_start(&note);
                if s < a || s >= b {
                    continue;
                }
                let frame = clips::frame_at(frame0 + (s - a) / tpf, n);
                let ticks = (note.length as f64).min(limit - s);
                if ticks <= 0.0 {
                    continue;
                }
                let gate = ((ticks / tpf).round() as u64).max(1);
                if note.slide && self.slide_channel(ch, note.key, gate as f32) {
                    continue;
                }
                self.start_voice(ch, note.key, note.velocity, note.pan, frame, gate, false);
            }
        }
    }

    fn schedule_clicks(&mut self, a: f64, b: f64, frame0: f64, tpf: f64, n: usize, counting_in: bool) {
        let beat = self.beat_ticks();
        let mut k = (a / beat).ceil();
        loop {
            let t = k * beat;
            if t >= b {
                break;
            }
            let frame = clips::frame_at(frame0 + (t - a) / tpf, n);
            let accent = (k as i64).rem_euclid(self.t.numerator.max(1) as i64) == 0;
            let sample = if accent { self.click_hi.clone() } else { self.click_lo.clone() };
            let gain = if counting_in { 0.7 } else { 0.55 };
            if let Some(s) = sample {
                let slot = self.clicks.iter().position(|c| !c.active).unwrap_or(0);
                let rate = s.sample_rate as f64 / self.sr as f64;
                let c = &mut self.clicks[slot];
                if let Some(old) = c.sample.replace(s) {
                    push_garbage(&mut self.garbage, Garbage::Sample(old));
                }
                c.pos = 0.0;
                c.step = rate;
                // In step with what comes out of the mixer.
                c.delay = frame + self.mixer.latency();
                c.gain = gain;
                c.active = true;
            }
            k += 1.0;
        }
    }

    /// Fills `out` (interleaved, `channels` per frame).
    pub fn process(&mut self, out: &mut [f32], channels: usize) {
        self.process_at(out, channels, 0, 0.0);
    }

    /// [`Engine::process`] with the output clock: `heard_at` is when the
    /// first frame reaches the speaker (stream clock ns, 0 = unknown) and
    /// `latency` how far ahead of the callback that is (seconds).
    pub fn process_at(&mut self, out: &mut [f32], channels: usize, heard_at: u64, latency: f32) {
        let started = Instant::now();
        while let Ok(cmd) = self.commands.pop() {
            self.handle(cmd);
        }
        let channels = channels.max(1);
        let total = out.len() / channels;
        self.playback_ns = heard_at;
        self.out_latency = latency;
        self.cb_frames = total.max(1);
        let mut done = 0;
        while done < total {
            let n = (total - done).min(BLOCK);
            self.block_heard_at = if heard_at != 0 { heard_at + (done as f64 * 1e9 / self.sr as f64) as u64 } else { 0 };
            self.render_block(n);
            let frames = &mut out[done * channels..(done + n) * channels];
            for (i, f) in frames.chunks_exact_mut(channels).enumerate() {
                let l = self.bus_l[0][i];
                let r = self.bus_r[0][i];
                if channels == 1 {
                    f[0] = 0.5 * (l + r);
                } else {
                    f[0] = l;
                    f[1] = r;
                    for x in f.iter_mut().skip(2) {
                        *x = 0.0;
                    }
                }
            }
            done += n;
        }
        self.publish(started, total);
    }

    fn publish(&mut self, started: Instant, frames: usize) {
        self.telemetry.set_transport(self.t.position, self.t.playing, self.count_in_left > 0.0);
        self.telemetry.set_preview(self.preview.position());
        self.mixer.publish_meters(&self.telemetry);
        if frames > 0 {
            let budget = frames as f64 / self.sr as f64;
            let load = (started.elapsed().as_secs_f64() / budget) as f32;
            // A browser may pause the worker in the middle of a block (its
            // garbage collector, the scheduler) while the ring still keeps
            // the sound going: there the average says more than the peak.
            self.cpu = if load > self.cpu && cfg!(not(target_family = "wasm")) {
                load
            } else {
                let k = if cfg!(target_family = "wasm") { 0.01 } else { 0.05 };
                self.cpu * (1.0 - k) + load * k
            };
            self.telemetry.set_cpu(self.cpu);
        }
        let mut active = 0u32;
        for v in &self.voices {
            active += v.active as u32;
        }
        for v in &self.clip_voices {
            active += v.is_active() as u32;
        }
        self.telemetry.set_voices(active);
        let latency = if self.input.port.is_some() { self.round_trip() as f32 } else { -1.0 };
        let lag = self.mixer.latency() as f32 / self.sr;
        let out_latency = if self.out_latency >= 0.0 { self.out_latency + lag } else { self.out_latency };
        self.telemetry.set_input_state(self.capture.recording(), self.input.live, latency, out_latency);
    }

    /// Renders `n` (≤ BLOCK) frames into the bus buffers; master ends in bus 0.
    fn render_block(&mut self, n: usize) {
        for b in 0..NUM_INSERTS {
            self.bus_l[b][..n].fill(0.0);
            self.bus_r[b][..n].fill(0.0);
        }

        // Automation first: notes, effects and the tempo use its values.
        self.apply_automation();

        // Input: read, resample and meter.
        self.input_block(n);

        // Transport as the effects see it: the position at block start.
        let mix_t = MixTransport {
            tempo: self.t.tempo,
            position: self.t.position,
            playing: self.t.playing && self.count_in_left <= 0.0,
            numerator: self.t.numerator,
            denominator: self.t.denominator,
        };

        // 1. Transport + scheduling.
        if self.t.playing && self.stop_pending {
            self.finish_song();
        }
        self.block_wrap = None;
        self.block_end = None;
        let running = self.t.playing && self.count_in_left <= 0.0;
        let a0 = self.t.position;
        let tpf = self.ticks_per_frame();
        if self.t.playing {
            let span = n as f64 * tpf;
            if self.count_in_left > 0.0 {
                // Pre-roll: clicks only, position frozen.
                let a = self.count_in_total - self.count_in_left;
                let b = a + span.min(self.count_in_left);
                self.schedule_clicks(a, b, 0.0, tpf, n, true);
                self.count_in_left -= span;
                if self.count_in_left <= 0.0 {
                    // Remainder of the block plays from the start position.
                    let rest = -self.count_in_left;
                    self.count_in_left = 0.0;
                    let frame0 = (span - rest) / tpf;
                    self.advance(rest, frame0, tpf, n);
                }
            } else {
                self.advance(span, 0.0, tpf, n);
            }
        }

        // 2. Voices, then the SoundFont synthesizers and plugins they drive.
        self.render_voices(n);
        self.render_sf2(n);
        self.render_plugins(n, mix_t);
        self.render_clip_voices(n);

        // 3. Monitored inputs join their inserts; then the mixer: inserts,
        // effects, routing, master (ends in bus 0).
        self.monitor_input(n);
        self.mixer.process(&mut self.bus_l, &mut self.bus_r, n, mix_t);
        let garbage = &mut self.garbage;
        self.mixer.collect_kiln(&mut |m| push_garbage(garbage, Garbage::KilnModel(m)));

        // Recording: the block's input and where it sits on the timeline.
        self.capture_block(n, running, a0, tpf);

        // 4. Metronome after the master: monitoring only, not processed.
        for c in self.clicks.iter_mut() {
            if !c.active {
                continue;
            }
            let Some(s) = c.sample.as_ref() else {
                c.active = false;
                continue;
            };
            let data = s.left();
            let len = data.len() as f64;
            let mut i = c.delay.min(n);
            c.delay -= i;
            while i < n {
                if c.pos >= len {
                    c.active = false;
                    break;
                }
                let x = hermite(data, c.pos) * c.gain;
                self.bus_l[0][i] += x;
                self.bus_r[0][i] += x;
                c.pos += c.step;
                i += 1;
            }
        }

        // 5. The browser preview, also after the master.
        let (l, r) = (&mut self.bus_l[0], &mut self.bus_r[0]);
        self.preview.render(&mut l[..n], &mut r[..n], &mut self.garbage);
    }

    /// Advances the play position by `span` ticks starting at block frame
    /// `frame0`, scheduling notes and clicks on the way.
    fn advance(&mut self, span: f64, frame0: f64, tpf: f64, n: usize) {
        let a = self.t.position;
        let b = a + span;
        if self.t.song_mode {
            self.advance_song(span, frame0, tpf, n);
            return;
        }
        let pat = self.song.current_pattern;
        let len = self.pattern_len().max(1.0);
        // Export: the last loop cuts its notes at the pattern end.
        let limit = |e: &Self| if e.bounce.is_some_and(|bc| bc.loops_left <= 1) { len } else { f64::INFINITY };
        if b < len {
            self.schedule_notes(pat, a, b, frame0, tpf, n, limit(self));
            if self.t.metronome {
                self.schedule_clicks(a, b, frame0, tpf, n, false);
            }
            self.t.position = b;
        } else {
            // Wrap inside this block: [a, len) then [0, b - len).
            self.schedule_notes(pat, a, len, frame0, tpf, n, limit(self));
            if self.t.metronome {
                self.schedule_clicks(a, len, frame0, tpf, n, false);
            }
            let wrap_frame = frame0 + (len - a) / tpf;
            if let Some(bc) = self.bounce.as_mut() {
                if bc.loops_left <= 1 {
                    // End of the export: stop on the next block.
                    self.block_end = Some((wrap_frame, len));
                    self.t.position = len;
                    self.stop_pending = true;
                    return;
                }
                bc.loops_left -= 1;
            }
            let rest = (b - len) % len;
            self.schedule_notes(pat, 0.0, rest, wrap_frame, tpf, n, limit(self));
            if self.t.metronome {
                self.schedule_clicks(0.0, rest, wrap_frame, tpf, n, false);
            }
            self.t.position = rest;
        }
    }

    fn render_voices(&mut self, n: usize) {
        let sr = self.sr;
        let any_solo = self.any_solo;
        let Self { voices, song, bus_l, bus_r, scratch_l, scratch_r, garbage, .. } = self;
        let n_channels = song.channels.len();
        for v in voices.iter_mut() {
            if !v.active {
                continue;
            }
            let ch = v.channel;
            let (params, aud) =
                if ch < n_channels { (song.channels[ch].params, audible(&song.channels[ch].params, any_solo)) } else { (ChannelParams::default(), false) };
            let bus = (params.insert as usize).min(NUM_INSERTS - 1);
            let finished = match v.kind {
                Kind::Sf2 | Kind::Plugin => {
                    let start = v.delay.min(n);
                    v.delay -= start;
                    let off = if v.gate == 0 {
                        Some(start)
                    } else if v.gate < ONE_SHOT_GATE {
                        let left = (n - start) as u64;
                        if v.gate <= left {
                            Some(start + v.gate as usize)
                        } else {
                            v.gate -= left;
                            None
                        }
                    } else {
                        None
                    };
                    match off {
                        Some(f) => {
                            let frame = f.min(n.saturating_sub(1)) as u32;
                            match song.channels.get_mut(ch).map(|c| &mut c.instrument) {
                                Some(Instrument::Sf2(inst)) => {
                                    if let Some(rt) = inst.runtime.as_mut() {
                                        rt.push(Sf2Event { frame, kind: 0, key: v.key, velocity: 0 });
                                    }
                                }
                                Some(Instrument::Plugin(inst)) => {
                                    if let Some(rt) = inst.runtime.as_mut() {
                                        rt.push_note(NoteEvent { frame, kind: NoteKind::Off, key: v.key, velocity: 0.0 });
                                    }
                                }
                                _ => {}
                            }
                            true
                        }
                        None => false,
                    }
                }
                Kind::Trio | Kind::Orbit => {
                    let level = 1.0;
                    let (tl, tr) = voice_targets(&params, level, v.note_pan, aud);
                    v.gain_l.set_target(tl);
                    v.gain_r.set_target(tr);
                    let instrument = song.channels.get(ch).map(|c| &c.instrument);
                    let tp = match instrument {
                        Some(Instrument::Trio(p)) => *p,
                        _ => TrioParams::default(),
                    };
                    let op = match instrument {
                        Some(Instrument::Orbit(p)) => *p,
                        _ => OrbitParams::default(),
                    };
                    let start = v.delay.min(n);
                    v.delay -= start;
                    let mut i = start;
                    let mut done = false;
                    while i < n {
                        if v.gate == 0 && !v.released() {
                            v.trio.release();
                            v.orbit.release();
                        }
                        let counting = v.gate > 0 && v.gate < ONE_SHOT_GATE;
                        let seg = if counting { (v.gate as usize).min(n - i) } else { n - i };
                        let (l, r) = (&mut scratch_l[i..i + seg], &mut scratch_r[i..i + seg]);
                        done = if v.kind == Kind::Trio {
                            v.trio.render(&tp, &mut v.glide, v.velocity, sr, l, r)
                        } else {
                            v.orbit.render(&op, &mut v.glide, v.velocity, sr, l, r)
                        };
                        if counting {
                            v.gate -= seg as u64;
                        }
                        i += seg;
                        if done {
                            break;
                        }
                    }
                    for k in start..i {
                        bus_l[bus][k] += scratch_l[k] * v.gain_l.next();
                        bus_r[bus][k] += scratch_r[k] * v.gain_r.next();
                    }
                    done
                }
                Kind::Sample | Kind::Kit => {
                    let (level, pad_tune) = match song.channels.get(ch).map(|c| &c.instrument) {
                        Some(Instrument::Kit(k)) if v.kind == Kind::Kit => (v.velocity * volume_to_gain(k.pads[v.pad].level), k.pads[v.pad].tune),
                        _ => (v.velocity, 0.0),
                    };
                    let (tl, tr) = voice_targets(&params, level, v.note_pan, aud);
                    v.gain_l.set_target(tl);
                    v.gain_r.set_target(tr);
                    let mode = FilterMode::from_u8(params.filter);
                    if mode != FilterMode::Off {
                        v.filter_l.set(mode, params.cutoff, params.resonance, sr);
                        v.filter_r.set(mode, params.cutoff, params.resonance, sr);
                    }
                    let Some(sample) = v.sample.as_ref() else {
                        v.active = false;
                        continue;
                    };
                    let left = sample.left();
                    let right = sample.right();
                    let len = left.len() as f64;
                    let looped = v.kind == Kind::Sample && params.looped && !params.one_shot;
                    let mut step = 0.0f64;

                    let mut i = v.delay.min(n);
                    v.delay -= i;
                    let mut finished = false;
                    let mut since_pitch = PITCH_CHUNK;
                    while i < n {
                        if since_pitch >= PITCH_CHUNK {
                            since_pitch = 0;
                            let key = v.glide.advance(PITCH_CHUNK);
                            let semis = if v.kind == Kind::Kit {
                                pad_tune as f64 + params.pitch as f64
                            } else {
                                key as f64 - params.root_key as f64 + params.pitch as f64
                            };
                            step = v.rate * (semis / 12.0).exp2();
                            if v.reverse {
                                step = -step;
                            }
                        }
                        since_pitch += 1;
                        if v.gate == 0 {
                            if !v.env.is_releasing() {
                                v.env.release();
                            }
                        } else if v.gate < ONE_SHOT_GATE {
                            v.gate -= 1;
                        }
                        if v.pos >= v.limit && !v.env.is_releasing() {
                            v.env.release();
                        }
                        // Sample bounds.
                        if v.pos < 0.0 || v.pos >= len {
                            if looped && len > 1.0 {
                                v.pos = v.pos.rem_euclid(len);
                            } else {
                                finished = true;
                                break;
                            }
                        }
                        let e = v.env.next();
                        if v.env.is_idle() {
                            finished = true;
                            break;
                        }
                        let mut l = hermite(left, v.pos);
                        let mut r = if std::ptr::eq(left, right) { l } else { hermite(right, v.pos) };
                        if mode != FilterMode::Off {
                            l = v.filter_l.process(l);
                            r = v.filter_r.process(r);
                        }
                        // Declick abrupt sample ends (user files cut mid-wave).
                        let remain = if step > 0.0 { (len - v.pos) / step } else { v.pos / -step };
                        let edge = if !looped && remain < END_FADE { (remain / END_FADE) as f32 } else { 1.0 };
                        let gl = v.gain_l.next() * e * edge;
                        let gr = v.gain_r.next() * e * edge;
                        bus_l[bus][i] += l * gl;
                        bus_r[bus][i] += r * gr;
                        v.pos += step;
                        i += 1;
                    }
                    finished
                }
            };
            if finished {
                v.active = false;
                v.dying = false;
                if let Some(s) = v.sample.take() {
                    push_garbage(garbage, Garbage::Sample(s));
                }
            }
        }
    }

    /// Renders every SoundFont channel, applying its queued note events at
    /// their frame offsets.
    fn render_sf2(&mut self, n: usize) {
        let any_solo = self.any_solo;
        let Self { song, bus_l, bus_r, .. } = self;
        for ch in song.channels.iter_mut() {
            let (tl, tr) = voice_targets(&ch.params, 1.0, 0.0, audible(&ch.params, any_solo));
            let bus = (ch.params.insert as usize).min(NUM_INSERTS - 1);
            let Instrument::Sf2(inst) = &mut ch.instrument else { continue };
            let (bank, preset) = (inst.bank, inst.preset);
            let Some(rt) = inst.runtime.as_mut() else { continue };
            rt.select(bank, preset);
            rt.gain_l.set_target(tl);
            rt.gain_r.set_target(tr);
            // Order: all-off, off, on within a frame (allocation-free sort).
            let count = rt.n_events;
            rt.events[..count].sort_unstable_by_key(|e| (e.frame, [1u8, 2, 0][e.kind.min(2) as usize]));
            let mut cur = 0usize;
            for k in 0..count {
                let e = rt.events[k];
                let f = (e.frame as usize).min(n);
                if f > cur {
                    rt.synth.render(&mut rt.left[cur..f], &mut rt.right[cur..f]);
                    cur = f;
                }
                let mc = rt.midi_ch;
                match e.kind {
                    0 => rt.synth.note_off(mc, e.key as i32),
                    1 => rt.synth.note_on(mc, e.key as i32, e.velocity as i32),
                    _ => rt.synth.note_off_all(true),
                }
            }
            rt.n_events = 0;
            if cur < n {
                rt.synth.render(&mut rt.left[cur..n], &mut rt.right[cur..n]);
            }
            for i in 0..n {
                bus_l[bus][i] += sanitize(rt.left[i] * rt.gain_l.next());
                bus_r[bus][i] += sanitize(rt.right[i] * rt.gain_r.next());
            }
        }
    }

    /// Renders every channel whose instrument is a plugin.
    fn render_plugins(&mut self, n: usize, t: MixTransport) {
        const NOTHING: [f32; BLOCK] = [0.0; BLOCK];
        let any_solo = self.any_solo;
        let ctx = FxContext {
            sr: self.sr,
            tempo: t.tempo,
            position: t.position,
            playing: t.playing,
            numerator: t.numerator,
            denominator: t.denominator,
            sc_l: &NOTHING[..n],
            sc_r: &NOTHING[..n],
            sc_connected: false,
        };
        let Self { song, bus_l, bus_r, .. } = self;
        for ch in song.channels.iter_mut() {
            let (tl, tr) = voice_targets(&ch.params, 1.0, 0.0, audible(&ch.params, any_solo));
            let bus = (ch.params.insert as usize).min(NUM_INSERTS - 1);
            let Instrument::Plugin(inst) = &mut ch.instrument else { continue };
            let Some(rt) = inst.runtime.as_mut() else { continue };
            rt.gain_l.set_target(tl);
            rt.gain_r.set_target(tr);
            if !rt.awake() {
                rt.gain_l.advance(n);
                rt.gain_r.advance(n);
                continue;
            }
            rt.render(n, &ctx);
            for i in 0..n {
                bus_l[bus][i] += sanitize(rt.left[i] * rt.gain_l.next());
                bus_r[bus][i] += sanitize(rt.right[i] * rt.gain_r.next());
            }
        }
    }

    /// The channel's plugin arrives (or is taken back); notes the old one
    /// was playing end with it.
    fn set_channel_plugin(&mut self, index: usize, mut runtime: Option<Box<PluginRuntime>>) {
        let any_solo = self.any_solo;
        if let Some(ch) = self.song.channels.get_mut(index) {
            let (tl, tr) = voice_targets(&ch.params, 1.0, 0.0, audible(&ch.params, any_solo));
            if let Some(rt) = runtime.as_mut() {
                rt.gain_l.snap(tl);
                rt.gain_r.snap(tr);
            }
            if let Instrument::Plugin(inst) = &mut ch.instrument {
                if runtime.as_ref().is_none_or(|r| r.serial == inst.serial) {
                    runtime = std::mem::replace(&mut inst.runtime, runtime);
                    for v in self.voices.iter_mut().filter(|v| v.active && v.kind == Kind::Plugin && v.channel == index) {
                        v.active = false;
                    }
                }
            }
        }
        if let Some(r) = runtime {
            push_garbage(&mut self.garbage, Garbage::Plugin(r));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::song::{Channel, Note, Pattern, STEP_TICKS};

    const SR: u32 = 48_000;

    fn impulse_sample() -> Arc<Sample> {
        // A short DC block: easy to find the onset.
        Arc::new(Sample { id: "t".into(), name: "t".into(), sample_rate: SR, channels: vec![vec![0.5; 2000]] })
    }

    pub(crate) fn rig(song: Song, t: TransportSnapshot) -> (Engine, Producer<Command>, Consumer<Garbage>) {
        let (ctx, crx) = rtrb::RingBuffer::new(1024);
        let (gtx, grx) = rtrb::RingBuffer::new(4096);
        let e = Engine::new(SR, Box::new(song), t, crx, gtx, Arc::new(Telemetry::default()), None, None, MixerInit::default());
        (e, ctx, grx)
    }

    fn one_channel_song(notes: Vec<Note>, params: ChannelParams) -> Song {
        let mut s = Song::default();
        s.channels.push(Channel::sampler(1, params, Some(impulse_sample())));
        s.patterns = vec![Pattern { length: STEP_TICKS * 16 * 2, notes: vec![notes] }];
        s.normalize();
        s
    }

    fn render(e: &mut Engine, frames: usize) -> Vec<f32> {
        let mut out = vec![0.0; frames * 2];
        // Odd callback size to exercise block splitting.
        for chunk in out.chunks_mut(2 * 441) {
            e.process(chunk, 2);
        }
        out
    }

    fn first_nonzero(out: &[f32]) -> Option<usize> {
        out.iter().step_by(2).position(|x| x.abs() > 1e-6)
    }

    #[test]
    fn mixer_commands_reach_the_audio_thread() {
        use crate::fx::{kind, sanitize_params, FxTap};
        // The channel plays into insert 2, where a limiter holds −12 dB.
        let params = ChannelParams { insert: 2, ..Default::default() };
        let song = one_channel_song(vec![Note::new(0, 960, 60, 1.0)], params);
        let (mut e, mut tx, mut g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        let p = sanitize_params(kind::CEILING, &[0.0, -12.0]);
        let unit = FxUnit::new(1, kind::CEILING, &p, true, 1.0, SR as f32, Arc::new(FxTap::new(false))).unwrap();
        tx.push(Command::SetEffect { insert: 2, slot: 0, unit: Some(Box::new(unit)) }).ok();
        tx.push(Command::Play).ok();
        let out = render(&mut e, 1500);
        let pk = out.iter().fold(0.0f32, |m, x| m.max(x.abs()));
        assert!(pk <= 0.2512 && pk > 0.2, "limited to −12 dB: {pk}");
        assert_eq!(e.mixer().unit(2, 0).map(|u| u.id), Some(1));
        // Emptying the slot sends the unit to the garbage queue.
        tx.push(Command::SetEffect { insert: 2, slot: 0, unit: None }).ok();
        render(&mut e, 256);
        let mut freed = false;
        while let Ok(x) = g.pop() {
            freed |= matches!(x, Garbage::Effect(_));
        }
        assert!(freed);
        // Insert fader: volume 0.4 is a quarter of the gain of a twin engine at unity.
        let window = |volume: Option<f32>| {
            // A long DC sample, so the fader has settled well inside it.
            let long = Arc::new(Sample { id: "dc".into(), name: "dc".into(), sample_rate: SR, channels: vec![vec![0.5; 20_000]] });
            let mut song = Song::default();
            song.channels.push(Channel::sampler(1, params, Some(long)));
            song.patterns = vec![Pattern { length: STEP_TICKS * 32, notes: vec![vec![Note::new(0, 960, 60, 1.0)]] }];
            song.normalize();
            let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
            if let Some(volume) = volume {
                tx.push(Command::SetInsertParams { index: 2, params: InsertParams { volume, ..Default::default() } }).ok();
            }
            tx.push(Command::Play).ok();
            let out = render(&mut e, 10_000);
            out[2 * 8000..2 * 9000].iter().fold(0.0f32, |m, x| m.max(x.abs()))
        };
        let (unity, quiet) = (window(None), window(Some(0.4)));
        assert!(unity > 0.05 && (quiet / unity - 0.25).abs() < 0.005, "{quiet} / {unity}");
    }

    #[test]
    fn note_onset_is_sample_accurate() {
        // 120 BPM, PPQ 960, 48 kHz: tick 960 = 0.5 s = frame 24000.
        let note = Note { start: 960, length: 240, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let song = one_channel_song(vec![note], ChannelParams { attack: 0.0, ..Default::default() });
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 30000);
        assert_eq!(first_nonzero(&out), Some(24000));
    }

    #[test]
    fn swing_delays_offbeat_sixteenths() {
        let note = Note { start: STEP_TICKS, length: 120, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let mut song = one_channel_song(vec![note], ChannelParams::default());
        song.swing = 0.5; // +80 ticks
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 12000);
        // (240 + 80) ticks / 0.04 ticks per frame = 8000.
        assert_eq!(first_nonzero(&out), Some(8000));
    }

    #[test]
    fn pattern_wraps_and_retriggers() {
        let note = Note { start: 0, length: 240, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let mut song = one_channel_song(vec![note], ChannelParams::default());
        song.patterns[0].length = 1920; // half a bar at 120 BPM = 48000 frames
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 50000);
        assert!(out[0].abs() > 0.0);
        // Silence between the first hit and the wrap, then the retrigger.
        assert!(out[2 * 47000].abs() < 1e-6);
        assert!(out[2 * 48000].abs() > 0.0);
        assert!(out[2 * 47999].abs() < 1e-6);
    }

    /// A note between the last frame of a block and the next block's first
    /// one belongs to this block: it must not get lost.
    #[test]
    fn notes_on_block_edges_are_not_lost() {
        let bars = 64;
        let notes = (0..bars * 4).map(|b| Note::new(b * 960, 120, 60, 1.0)).collect();
        let mut song = one_channel_song(notes, ChannelParams::default());
        song.patterns[0].length = bars * 3840;
        for tempo in [120.0, 121.0, 127.3] {
            let (mut e, mut tx, _g) = rig(song.clone(), TransportSnapshot { tempo, ..Default::default() });
            tx.push(Command::Play).ok();
            let beat = 60.0 / tempo * SR as f64;
            let out = render(&mut e, (beat * (bars * 4) as f64) as usize);
            for b in 0..bars * 4 {
                let at = (b as f64 * beat) as usize * 2;
                let end = (at + 800).min(out.len());
                assert!(out[at..end].iter().any(|x| x.abs() > 0.05), "beat {b} at {tempo} BPM is missing");
            }
        }
    }

    #[test]
    fn note_start_and_end_are_click_free() {
        // A loud DC sample is the worst case for clicks.
        let note = Note { start: 0, length: 480, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let params = ChannelParams { one_shot: false, ..Default::default() };
        let song = one_channel_song(vec![note], params);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 4000);
        let max_jump = out.iter().step_by(2).copied().collect::<Vec<_>>().windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
        // 0.5 amplitude reached over ≥ 0.8 ms (38 frames) ⇒ ≤ ~0.014 per frame.
        assert!(max_jump < 0.02, "jump {max_jump}");
    }

    #[test]
    fn stop_fades_out_without_click() {
        let note = Note { start: 0, length: 9600, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let mut long = vec![0.5f32; 48000];
        long[0] = 0.5;
        let mut s = one_channel_song(vec![note], ChannelParams { one_shot: false, ..Default::default() });
        s.channels[0].sample = Some(Arc::new(Sample { id: "l".into(), name: "l".into(), sample_rate: SR, channels: vec![long] }));
        let (mut e, mut tx, _g) = rig(s, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let mut out = render(&mut e, 2000);
        tx.push(Command::Stop).ok();
        out.extend(render(&mut e, 2000));
        let jump = out.iter().step_by(2).copied().collect::<Vec<_>>().windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
        assert!(jump < 0.02, "jump {jump}");
        assert!(out[out.len() - 2].abs() < 1e-6);
        assert_eq!(e.transport().position, 0.0);
    }

    #[test]
    fn mute_and_solo_gate_channels() {
        let note = Note { start: 0, length: 240, key: 60, velocity: 1.0, pan: 0.0, slide: false };
        let mut s = one_channel_song(vec![note], ChannelParams::default());
        s.channels.push(Channel::sampler(2, ChannelParams::default(), Some(impulse_sample())));
        s.channels[1].params.solo = true;
        s.patterns[0].notes = vec![vec![note], vec![]];
        s.normalize();
        let (mut e, mut tx, _g) = rig(s, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 1000);
        // Channel 1 has the note but channel 2 is soloed.
        assert!(out.iter().all(|x| x.abs() < 1e-6));
    }

    #[test]
    fn count_in_plays_one_bar_before_position_moves() {
        let song = one_channel_song(vec![], ChannelParams::default());
        let t = TransportSnapshot { tempo: 120.0, count_in: true, record_armed: true, ..Default::default() };
        let (mut e, mut tx, _g) = rig(song, t);
        tx.push(Command::Play).ok();
        render(&mut e, 48000); // half the bar (4/4 at 120 = 2 s)
        assert_eq!(e.transport().position, 0.0);
        render(&mut e, 48000 + 4800);
        let p = e.transport().position;
        assert!((p - 4800.0 * 0.04).abs() < 0.5, "pos {p}");
    }

    #[test]
    fn browser_preview_plays_after_the_master() {
        let (mut e, mut tx, mut g) = rig(Song::default(), TransportSnapshot::default());
        // The master muted: the mix is silent, the preview is not.
        tx.push(Command::SetInsertParams { index: 0, params: InsertParams { mute: true, ..Default::default() } }).ok();
        let s = Arc::new(Sample { id: "p".into(), name: "p".into(), sample_rate: 24_000, channels: vec![vec![0.5; 4800], vec![-0.5; 4800]] });
        tx.push(Command::PreviewPlay(s, 1.0)).ok();
        let out = render(&mut e, 4000);
        assert!((out[2 * 3000] - 0.5).abs() < 1e-3, "{}", out[2 * 3000]);
        assert!((out[2 * 3000 + 1] + 0.5).abs() < 1e-3);
        // 4000 frames at half speed: 2000 of 4800 played.
        assert!((e.telemetry.preview() - 2000.0 / 4800.0).abs() < 0.01, "{}", e.telemetry.preview());
        // Half the volume, reached with a 20 ms glide.
        tx.push(Command::PreviewGain(0.5)).ok();
        let out = render(&mut e, 3000);
        assert!((out[2 * 2999] - 0.25).abs() < 0.02, "{}", out[2 * 2999]);
        tx.push(Command::PreviewStop).ok();
        let out = render(&mut e, 2000);
        assert!(out[2 * 1000..].iter().all(|x| x.abs() < 1e-6));
        assert!(e.telemetry.preview() < 0.0);
        let mut freed = false;
        while let Ok(x) = g.pop() {
            freed |= matches!(x, Garbage::Sample(_));
        }
        assert!(freed, "the sound went back to the control thread");
    }

    #[test]
    fn preview_note_sustains_until_note_off() {
        let params = ChannelParams { one_shot: false, looped: true, ..Default::default() };
        let song = one_channel_song(vec![], params);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot::default());
        tx.push(Command::NoteOn { channel: 0, key: 60, velocity: 1.0 }).ok();
        let out = render(&mut e, 10000);
        assert!(out[2 * 9999].abs() > 0.1, "looped preview keeps sounding");
        tx.push(Command::NoteOff { channel: 0, key: 60 }).ok();
        let out = render(&mut e, 4800);
        assert!(out[out.len() - 2].abs() < 1e-4);
        assert_eq!(e.active_voices(), 0);
    }

    #[test]
    fn no_nan_with_extreme_parameters() {
        let note = Note { start: 0, length: 60, key: 127, velocity: 1.0, pan: 1.0, slide: false };
        let params = ChannelParams {
            filter: 1,
            cutoff: 25.0,
            resonance: 1.0,
            pitch: 48.0,
            volume: 1.0,
            ..Default::default()
        };
        let mut notes = Vec::new();
        for i in 0..64 {
            notes.push(Note { start: i * 30, ..note });
        }
        let song = one_channel_song(notes, params);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 999.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 96000);
        assert!(out.iter().all(|x| x.is_finite()));
    }

    #[test]
    fn voice_pool_never_overflows() {
        let mut notes = Vec::new();
        for i in 0..(STEP_TICKS * 32) {
            if i % 4 == 0 {
                notes.push(Note { start: i, length: 1, key: 60, velocity: 0.3, pan: 0.0, slide: false });
            }
        }
        let song = one_channel_song(notes, ChannelParams::default());
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 200.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 48000);
        assert!(e.active_voices() <= MAX_VOICES);
        assert!(out.iter().all(|x| x.is_finite()));
    }

    // ---- instruments --------------------------------------------------

    use crate::instruments::sf2::{test_font, Sf2Runtime};
    use crate::instruments::{Env, KitPad, OscParams, Sf2Instrument};

    fn sine_trio() -> TrioParams {
        let mut p = TrioParams { filter: 0, gain: 0.8, ..Default::default() };
        p.osc = [OscParams::new(osc::WAVE_SINE, 0, 0, 0.0, 1.0), OscParams::new(0, 0, 0, 0.0, 0.0), OscParams::new(0, 0, 0, 0.0, 0.0)];
        p.amp_env = Env::new(0.002, 0.0, 1.0, 0.01);
        p
    }

    fn synth_song(instrument: Instrument, notes: Vec<Note>) -> Song {
        let mut s = Song::default();
        s.channels.push(Channel { id: 1, params: ChannelParams::default(), sample: None, instrument });
        s.patterns = vec![Pattern { length: STEP_TICKS * 64, notes: vec![notes] }];
        s.normalize();
        s
    }

    fn crossings(out: &[f32], from: usize, to: usize) -> usize {
        let l: Vec<f32> = out.iter().step_by(2).copied().collect();
        l[from..to].windows(2).filter(|w| w[0] <= 0.0 && w[1] > 0.0).count()
    }

    fn peak(out: &[f32], from: usize, to: usize) -> f32 {
        out[2 * from..2 * to].iter().fold(0.0f32, |a, v| a.max(v.abs()))
    }

    #[test]
    fn trio_channel_plays_its_note_and_releases() {
        // Key 69 for 480 ticks = 12000 frames at 120 BPM.
        let song = synth_song(Instrument::Trio(sine_trio()), vec![Note::new(0, 480, 69, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 24000);
        assert_eq!(crossings(&out, 0, 12000), 110, "440 Hz for 0.25 s");
        assert!(peak(&out, 2000, 11000) > 0.3);
        assert!(peak(&out, 14000, 24000) < 1e-4, "released");
        assert_eq!(e.active_voices(), 0);
        let jump = out.iter().step_by(2).copied().collect::<Vec<_>>().windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
        assert!(jump < 0.08, "click {jump}");
    }

    #[test]
    fn orbit_channel_is_audible() {
        let song = synth_song(Instrument::Orbit(OrbitParams::default()), vec![Note::new(0, 480, 57, 0.9)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 30000);
        assert!(peak(&out, 100, 10000) > 0.1);
        assert!(out.iter().all(|v| v.is_finite()));
        assert!(peak(&out, 29000, 30000) < 1e-3);
    }

    #[test]
    fn slide_note_glides_the_sounding_voice() {
        let mut slide = Note::new(480, 480, 81, 1.0);
        slide.slide = true;
        let song = synth_song(Instrument::Trio(sine_trio()), vec![Note::new(0, 1920, 69, 1.0), slide]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 40000);
        assert_eq!(e.active_voices(), 1, "a slide does not start a new voice");
        let before = crossings(&out, 0, 12000);
        let after = crossings(&out, 26000, 38000);
        assert_eq!(before, 110);
        assert!((219..=221).contains(&after), "an octave up after the glide: {after}");
    }

    #[test]
    fn slide_without_a_sounding_note_plays_normally() {
        let mut slide = Note::new(0, 480, 69, 1.0);
        slide.slide = true;
        let song = synth_song(Instrument::Trio(sine_trio()), vec![slide]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 6000);
        assert!(peak(&out, 1000, 6000) > 0.3);
    }

    #[test]
    fn portamento_glides_between_notes() {
        let mut p = sine_trio();
        p.glide = 0.1;
        let song = synth_song(Instrument::Trio(p), vec![Note::new(0, 480, 57, 1.0), Note::new(480, 960, 69, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 36000);
        // Second note settles at 440 Hz after 0.1 s of glide.
        assert_eq!(crossings(&out, 24000, 36000), 110);
    }

    fn dc(len: usize, v: f32) -> Option<Arc<Sample>> {
        Some(Arc::new(Sample { id: "dc".into(), name: "dc".into(), sample_rate: SR, channels: vec![vec![v; len]] }))
    }

    fn kit_with(pads: &[(usize, Option<Arc<Sample>>, u8)]) -> Instrument {
        let mut kit = KitParams::default();
        for (i, s, choke) in pads {
            kit.pads[*i] = KitPad { sample: s.clone(), choke: *choke, ..Default::default() };
        }
        Instrument::Kit(Box::new(kit))
    }

    #[test]
    fn kit_maps_keys_to_pads() {
        let inst = kit_with(&[(0, dc(4000, 0.2), 0), (1, dc(4000, 0.4), 0)]);
        let song = synth_song(inst, vec![Note::new(0, 240, 37, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 3000);
        // Pad 2 (0.4) at its default level 0.8 = unity.
        assert!((out[2 * 2000] - 0.4).abs() < 1e-3, "{}", out[2 * 2000]);
    }

    #[test]
    fn kit_choke_group_cuts_the_open_hat() {
        let inst = kit_with(&[(0, dc(48000, 0.5), 1), (1, dc(200, 0.1), 1)]);
        let song = synth_song(inst, vec![Note::new(0, 240, 36, 1.0), Note::new(480, 240, 37, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 20000);
        assert!(peak(&out, 5000, 11000) > 0.4, "open hat rings");
        assert!(peak(&out, 12600, 20000) < 1e-4, "closed hat choked it");
        let jump = out.iter().step_by(2).copied().collect::<Vec<_>>().windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
        assert!(jump < 0.2, "choke must fade, not cut: {jump}");
    }

    #[test]
    fn kit_pad_decay_shortens_the_sound() {
        let mut kit = KitParams::default();
        kit.pads[0] = KitPad { sample: dc(48000, 0.5), decay: 0.1, ..Default::default() };
        let song = synth_song(Instrument::Kit(Box::new(kit)), vec![Note::new(0, 240, 36, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 12000);
        assert!(peak(&out, 2000, 4000) > 0.4);
        assert!(peak(&out, 9000, 12000) < 1e-4);
    }

    fn sf2_song(notes: Vec<Note>) -> Song {
        let font = test_font::font();
        let mut rt = Sf2Runtime::new(&font, SR, BLOCK).unwrap();
        rt.select(0, 0);
        let inst = Sf2Instrument { font, font_id: "sf2:test".into(), bank: 0, preset: 0, runtime: Some(Box::new(rt)) };
        synth_song(Instrument::Sf2(Box::new(inst)), notes)
    }

    #[test]
    fn soundfont_channel_plays_on_time_and_stops() {
        let song = sf2_song(vec![Note::new(960, 240, 69, 1.0)]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 48000);
        let onset = first_nonzero(&out).expect("sound");
        assert!((24000..24000 + 64).contains(&onset), "onset {onset}");
        assert!(peak(&out, 25000, 29000) > 0.05);
        assert!(peak(&out, 40000, 48000) < 1e-3, "note released");
        assert_eq!(e.active_voices(), 0);
    }

    #[test]
    fn soundfont_synth_survives_a_resync() {
        let song = sf2_song(vec![Note::new(0, 3840, 69, 1.0)]);
        let mirror = song.clone();
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        render(&mut e, 4800);
        // The controller sends songs without a runtime for known channels.
        tx.push(Command::ReplaceSong(Box::new(mirror))).ok();
        let out = render(&mut e, 4800);
        assert!(peak(&out, 0, 4800) > 0.05, "keeps sounding");
        assert!(matches!(&e.song().channels[0].instrument, Instrument::Sf2(i) if i.runtime.is_some()));
    }

    #[test]
    fn soundfont_preview_note_off() {
        let song = sf2_song(vec![]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot::default());
        tx.push(Command::NoteOn { channel: 0, key: 69, velocity: 1.0 }).ok();
        let out = render(&mut e, 9600);
        assert!(peak(&out, 4800, 9600) > 0.05);
        tx.push(Command::NoteOff { channel: 0, key: 69 }).ok();
        let out = render(&mut e, 9600);
        assert!(peak(&out, 4800, 9600) < 1e-3);
    }

    #[test]
    fn synth_fast_path_changes_sound_live() {
        let song = synth_song(Instrument::Trio(sine_trio()), vec![]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot::default());
        tx.push(Command::NoteOn { channel: 0, key: 69, velocity: 1.0 }).ok();
        let loud = render(&mut e, 4800);
        let quiet_params = TrioParams { gain: 0.1, ..sine_trio() };
        tx.push(Command::SetSynth { index: 0, change: SynthChange::Trio(quiet_params) }).ok();
        let quiet = render(&mut e, 4800);
        assert!(peak(&quiet, 2400, 4800) < 0.3 * peak(&loud, 2400, 4800));
    }

    #[test]
    fn instrument_change_fades_old_voices() {
        let song = synth_song(Instrument::Trio(sine_trio()), vec![]);
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot::default());
        tx.push(Command::NoteOn { channel: 0, key: 69, velocity: 1.0 }).ok();
        render(&mut e, 4800);
        tx.push(Command::ReplaceSong(Box::new(synth_song(Instrument::Orbit(OrbitParams::default()), vec![])))).ok();
        let out = render(&mut e, 4800);
        assert!(peak(&out, 1000, 4800) < 1e-4);
        assert_eq!(e.active_voices(), 0);
    }
}
