//! The real-time engine: transport, sample-accurate pattern scheduler,
//! sampler voices, insert buses, metronome and metering.
//!
//! Everything here runs on the audio thread. All buffers are allocated in
//! `Engine::new`; `process` never allocates, locks, logs or performs I/O.
//! Large objects arrive through the command queue and leave through the
//! garbage queue so they are freed on a non-real-time thread.

use std::sync::Arc;
use std::time::Instant;

use rtrb::{Consumer, Producer};

use crate::dsp::adsr::Adsr;
use crate::dsp::interp::hermite;
use crate::dsp::smooth::Smoothed;
use crate::dsp::svf::{FilterMode, Svf};
use crate::dsp::{pan_gains, sanitize, volume_to_gain};
use crate::sample::Sample;
use crate::song::{ChannelParams, InsertParams, Song, NUM_INSERTS};
use crate::telemetry::Telemetry;
use crate::PPQ;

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
    SetMetronome(bool),
    SetCountIn(bool),
    SetRecordArmed(bool),
    SetCurrentPattern(usize),
    SetSwing(f32),
    SetChannelParams { index: usize, params: ChannelParams },
    SetInsertParams { index: usize, params: InsertParams },
    NoteOn { channel: usize, key: u8, velocity: f32 },
    NoteOff { channel: usize, key: u8 },
    AllNotesOff,
}

pub enum Garbage {
    Song(Box<Song>),
    Sample(Arc<Sample>),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TransportSnapshot {
    pub playing: bool,
    pub position: f64,
    pub tempo: f64,
    pub numerator: u32,
    pub denominator: u32,
    pub song_mode: bool,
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
            metronome: false,
            count_in: false,
            record_armed: false,
        }
    }
}

struct Voice {
    active: bool,
    sample: Option<Arc<Sample>>,
    channel_id: u32,
    channel: usize,
    key: u8,
    velocity: f32,
    note_pan: f32,
    /// Frames to wait before the first output sample (sample accuracy).
    delay: usize,
    pos: f64,
    step: f64,
    /// Frames left until note-off (PREVIEW_GATE = until NoteOff).
    gate: u64,
    env: Adsr,
    filter_l: Svf,
    filter_r: Svf,
    gain_l: Smoothed,
    gain_r: Smoothed,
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
            sample: None,
            channel_id: 0,
            channel: 0,
            key: 60,
            velocity: 0.0,
            note_pan: 0.0,
            delay: 0,
            pos: 0.0,
            step: 1.0,
            gate: 0,
            env: Adsr::default(),
            filter_l: Svf::new(),
            filter_r: Svf::new(),
            gain_l: Smoothed::new(0.0, 0.004, sr),
            gain_r: Smoothed::new(0.0, 0.004, sr),
            age: 0,
            preview: false,
            dying: false,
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

    clicks: [Click; 2],
    click_hi: Option<Arc<Sample>>,
    click_lo: Option<Arc<Sample>>,

    /// Stereo bus buffers, [bus][frame].
    bus_l: Vec<[f32; BLOCK]>,
    bus_r: Vec<[f32; BLOCK]>,
    insert_gain_l: Vec<Smoothed>,
    insert_gain_r: Vec<Smoothed>,

    meter_peak: [[f32; 2]; NUM_INSERTS],
    meter_sq: [[f64; 2]; NUM_INSERTS],
    meter_frames: usize,
    cpu: f32,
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
    ) -> Self {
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
            clicks: [mk_click(), mk_click()],
            click_hi,
            click_lo,
            bus_l: vec![[0.0; BLOCK]; NUM_INSERTS],
            bus_r: vec![[0.0; BLOCK]; NUM_INSERTS],
            insert_gain_l: (0..NUM_INSERTS).map(|_| Smoothed::new(1.0, 0.01, sr)).collect(),
            insert_gain_r: (0..NUM_INSERTS).map(|_| Smoothed::new(1.0, 0.01, sr)).collect(),
            meter_peak: [[0.0; 2]; NUM_INSERTS],
            meter_sq: [[0.0; 2]; NUM_INSERTS],
            meter_frames: 0,
            cpu: 0.0,
        };
        e.snap_insert_gains();
        if transport.playing {
            e.start_playback();
        }
        e
    }

    pub fn transport(&self) -> TransportSnapshot {
        self.t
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

    fn insert_targets(p: &InsertParams) -> (f32, f32) {
        if p.mute {
            return (0.0, 0.0);
        }
        let g = volume_to_gain(p.volume);
        let (l, r) = pan_gains(p.pan);
        (g * l, g * r)
    }

    fn snap_insert_gains(&mut self) {
        for i in 0..NUM_INSERTS {
            let (l, r) = Self::insert_targets(&self.song.inserts[i]);
            self.insert_gain_l[i].snap(l);
            self.insert_gain_r[i].snap(r);
        }
    }

    fn dispose(&mut self, g: Garbage) {
        if let Err(rtrb::PushError::Full(g)) = self.garbage.push(g) {
            // The housekeeping thread is stalled; leaking is better than
            // freeing memory on the audio thread.
            std::mem::forget(g);
        }
    }

    fn start_playback(&mut self) {
        self.t.playing = true;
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
        for i in 0..MAX_VOICES {
            let v = &mut self.voices[i];
            if !v.active || v.preview {
                continue;
            }
            if v.delay > 0 {
                // Not started yet: drop silently.
                v.active = false;
                v.delay = 0;
                if let Some(s) = v.sample.take() {
                    self.dispose(Garbage::Sample(s));
                }
            } else {
                v.env.kill(sr);
                v.dying = true;
            }
        }
    }

    fn handle(&mut self, cmd: Command) {
        match cmd {
            Command::ReplaceSong(song) => {
                let old = std::mem::replace(&mut self.song, song);
                self.any_solo = self.song.any_solo();
                // Re-point voices at their channel's new index.
                for v in self.voices.iter_mut().filter(|v| v.active) {
                    match self.song.channels.iter().position(|c| c.id == v.channel_id) {
                        Some(i) => v.channel = i,
                        None => {
                            v.env.kill(self.sr);
                            v.dying = true;
                            v.channel = usize::MAX;
                        }
                    }
                }
                for i in 0..NUM_INSERTS {
                    let (l, r) = Self::insert_targets(&self.song.inserts[i]);
                    self.insert_gain_l[i].set_target(l);
                    self.insert_gain_r[i].set_target(r);
                }
                self.dispose(Garbage::Song(old));
            }
            Command::Play => {
                if !self.t.playing {
                    self.start_playback();
                }
            }
            Command::Pause => {
                self.t.playing = false;
                self.count_in_left = 0.0;
                self.release_song_voices();
            }
            Command::Stop => {
                self.t.playing = false;
                self.count_in_left = 0.0;
                self.t.position = 0.0;
                self.release_song_voices();
            }
            Command::SetPosition(p) => {
                self.t.position = p.max(0.0);
                if !self.t.song_mode {
                    let len = self.pattern_len();
                    self.t.position %= len;
                }
                if self.t.playing {
                    self.release_song_voices();
                }
            }
            Command::SetTempo(bpm) => self.t.tempo = bpm.clamp(10.0, 999.0),
            Command::SetSignature(n, d) => {
                self.t.numerator = n.clamp(1, 32);
                self.t.denominator = d.clamp(1, 32);
            }
            Command::SetSongMode(on) => {
                if self.t.song_mode != on {
                    self.t.song_mode = on;
                    self.t.position = 0.0;
                    self.release_song_voices();
                }
            }
            Command::SetMetronome(on) => self.t.metronome = on,
            Command::SetCountIn(on) => self.t.count_in = on,
            Command::SetRecordArmed(on) => self.t.record_armed = on,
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
            Command::SetInsertParams { index, params } => {
                if index < NUM_INSERTS {
                    self.song.inserts[index] = params;
                    let (l, r) = Self::insert_targets(&params);
                    self.insert_gain_l[index].set_target(l);
                    self.insert_gain_r[index].set_target(r);
                }
            }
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
            Command::AllNotesOff => {
                let sr = self.sr;
                for v in self.voices.iter_mut().filter(|v| v.active) {
                    v.env.kill(sr);
                    v.dying = true;
                }
            }
        }
    }

    #[inline]
    fn channel_audible(&self, idx: usize) -> bool {
        let p = &self.song.channels[idx].params;
        !p.mute && (!self.any_solo || p.solo)
    }

    /// Starts a voice on `channel` `delay` frames into the current block.
    #[allow(clippy::too_many_arguments)]
    fn start_voice(&mut self, channel: usize, key: u8, velocity: f32, note_pan: f32, delay: usize, gate: u64, preview: bool) {
        let Some(sample) = self.song.channels[channel].sample.clone() else {
            return;
        };
        if sample.frames() == 0 {
            return;
        }
        let params = self.song.channels[channel].params;
        let channel_id = self.song.channels[channel].id;

        // Soft limit: fade the oldest voice(s) so slots stay free.
        let sounding = self.voices.iter().filter(|v| v.active && !v.dying).count();
        if sounding >= SOFT_VOICE_LIMIT {
            if let Some(v) = self.voices.iter_mut().filter(|v| v.active && !v.dying).min_by_key(|v| v.age) {
                v.env.kill(self.sr);
                v.dying = true;
            }
        }
        let slot = match self.voices.iter().position(|v| !v.active) {
            Some(s) => s,
            None => {
                // Every slot busy (all fading): reuse the oldest. Rare.
                let (i, _) = self.voices.iter().enumerate().min_by_key(|(_, v)| v.age).unwrap();
                if let Some(s) = self.voices[i].sample.take() {
                    self.dispose(Garbage::Sample(s));
                }
                i
            }
        };

        self.voice_counter += 1;
        let semis = key as f64 - params.root_key as f64 + params.pitch as f64;
        let rate = sample.sample_rate as f64 / self.sr as f64;
        let step = rate * (semis / 12.0).exp2();
        let frames = sample.frames() as f64;
        let sr = self.sr;
        let v = &mut self.voices[slot];
        if let Some(old) = v.sample.replace(sample) {
            // Same Arc the bank holds; dropping would only decrement, but
            // route through the garbage queue to be safe.
            if let Err(rtrb::PushError::Full(g)) = self.garbage.push(Garbage::Sample(old)) {
                std::mem::forget(g);
            }
        }
        v.active = true;
        v.channel_id = channel_id;
        v.channel = channel;
        v.key = key;
        v.velocity = velocity.clamp(0.0, 1.0);
        v.note_pan = note_pan;
        v.delay = delay;
        v.step = if params.reverse { -step } else { step };
        v.pos = if params.reverse { frames - 1.0 } else { 0.0 };
        v.gate = if params.one_shot { ONE_SHOT_GATE } else { gate };
        v.env.set(params.attack, params.decay, params.sustain, params.release, sr);
        v.env.trigger();
        v.filter_l.reset();
        v.filter_r.reset();
        v.gain_l.snap(0.0);
        v.gain_r.snap(0.0);
        v.age = self.voice_counter;
        v.preview = preview;
        v.dying = false;
        let (gl, gr) = Self::voice_targets(&params, v.velocity, note_pan, true);
        v.gain_l.snap(gl);
        v.gain_r.snap(gr);
    }

    #[inline]
    fn voice_targets(p: &ChannelParams, velocity: f32, note_pan: f32, audible: bool) -> (f32, f32) {
        if !audible {
            return (0.0, 0.0);
        }
        let g = volume_to_gain(p.volume) * velocity;
        let (l, r) = pan_gains((p.pan + note_pan).clamp(-1.0, 1.0));
        (g * l, g * r)
    }

    /// Schedules notes of the current pattern whose (swung) start lies in
    /// [a, b) ticks; `frame0` is the block frame where tick `a` falls.
    fn schedule_range(&mut self, a: f64, b: f64, frame0: f64, tpf: f64, n: usize) {
        let pat = self.song.current_pattern;
        let n_channels = self.song.channels.len();
        let swing_max = crate::song::MAX_SWING_TICKS;
        for ch in 0..n_channels {
            if !self.channel_audible(ch) || self.song.channels[ch].sample.is_none() {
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
                let off = frame0 + (s - a) / tpf;
                let frame = (off - 1e-7).ceil().max(0.0) as usize;
                if frame >= n {
                    continue;
                }
                let gate = ((note.length as f64 / tpf).round() as u64).max(1);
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
            let frame = ((frame0 + (t - a) / tpf) - 1e-7).ceil().max(0.0) as usize;
            if frame < n {
                let accent = (k as i64).rem_euclid(self.t.numerator.max(1) as i64) == 0;
                let sample = if accent { self.click_hi.clone() } else { self.click_lo.clone() };
                let gain = if counting_in { 0.7 } else { 0.55 };
                if let Some(s) = sample {
                    let slot = if self.clicks[0].active { 1 } else { 0 };
                    let rate = s.sample_rate as f64 / self.sr as f64;
                    let c = &mut self.clicks[slot];
                    if let Some(old) = c.sample.replace(s) {
                        if let Err(rtrb::PushError::Full(g)) = self.garbage.push(Garbage::Sample(old)) {
                            std::mem::forget(g);
                        }
                    }
                    c.pos = 0.0;
                    c.step = rate;
                    c.delay = frame;
                    c.gain = gain;
                    c.active = true;
                }
            }
            k += 1.0;
        }
    }

    /// Fills `out` (interleaved, `channels` per frame).
    pub fn process(&mut self, out: &mut [f32], channels: usize) {
        let started = Instant::now();
        while let Ok(cmd) = self.commands.pop() {
            self.handle(cmd);
        }
        let channels = channels.max(1);
        let total = out.len() / channels;
        let mut done = 0;
        while done < total {
            let n = (total - done).min(BLOCK);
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
        if self.meter_frames > 0 {
            let inv = 1.0 / self.meter_frames as f64;
            for i in 0..NUM_INSERTS {
                let rl = (self.meter_sq[i][0] * inv).sqrt() as f32;
                let rr = (self.meter_sq[i][1] * inv).sqrt() as f32;
                self.telemetry.meters[i].publish(self.meter_peak[i][0], self.meter_peak[i][1], rl, rr);
                self.meter_peak[i] = [0.0; 2];
                self.meter_sq[i] = [0.0; 2];
            }
            self.meter_frames = 0;
        }
        if frames > 0 {
            let budget = frames as f64 / self.sr as f64;
            let load = (started.elapsed().as_secs_f64() / budget) as f32;
            self.cpu = if load > self.cpu { load } else { self.cpu * 0.95 + load * 0.05 };
            self.telemetry.set_cpu(self.cpu);
        }
        let mut active = 0u32;
        for v in &self.voices {
            active += v.active as u32;
        }
        self.telemetry.set_voices(active);
    }

    /// Renders `n` (≤ BLOCK) frames into the bus buffers; master ends in bus 0.
    fn render_block(&mut self, n: usize) {
        for b in 0..NUM_INSERTS {
            self.bus_l[b][..n].fill(0.0);
            self.bus_r[b][..n].fill(0.0);
        }

        // 1. Transport + scheduling.
        if self.t.playing {
            let tpf = self.ticks_per_frame();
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

        // 2. Voices.
        self.render_voices(n);

        // 3. Metronome into master.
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

        // 4. Inserts → master, metering.
        for b in 1..NUM_INSERTS {
            let (gl, gr) = (&mut self.insert_gain_l[b], &mut self.insert_gain_r[b]);
            let mut pk = self.meter_peak[b];
            let mut sq = self.meter_sq[b];
            for i in 0..n {
                let l = sanitize(self.bus_l[b][i] * gl.next());
                let r = sanitize(self.bus_r[b][i] * gr.next());
                pk[0] = pk[0].max(l.abs());
                pk[1] = pk[1].max(r.abs());
                sq[0] += (l * l) as f64;
                sq[1] += (r * r) as f64;
                self.bus_l[0][i] += l;
                self.bus_r[0][i] += r;
            }
            self.meter_peak[b] = pk;
            self.meter_sq[b] = sq;
        }
        let (gl, gr) = (&mut self.insert_gain_l[0], &mut self.insert_gain_r[0]);
        let mut pk = self.meter_peak[0];
        let mut sq = self.meter_sq[0];
        for i in 0..n {
            let l = sanitize(self.bus_l[0][i] * gl.next());
            let r = sanitize(self.bus_r[0][i] * gr.next());
            self.bus_l[0][i] = l;
            self.bus_r[0][i] = r;
            pk[0] = pk[0].max(l.abs());
            pk[1] = pk[1].max(r.abs());
            sq[0] += (l * l) as f64;
            sq[1] += (r * r) as f64;
        }
        self.meter_peak[0] = pk;
        self.meter_sq[0] = sq;
        self.meter_frames += n;
    }

    /// Advances the play position by `span` ticks starting at block frame
    /// `frame0`, scheduling notes and clicks on the way.
    fn advance(&mut self, span: f64, frame0: f64, tpf: f64, n: usize) {
        let a = self.t.position;
        let b = a + span;
        if self.t.song_mode {
            // Arrangement playback arrives with the playlist (stage 3).
            if self.t.metronome {
                self.schedule_clicks(a, b, frame0, tpf, n, false);
            }
            self.t.position = b;
            return;
        }
        let len = self.pattern_len().max(1.0);
        if b < len {
            self.schedule_range(a, b, frame0, tpf, n);
            if self.t.metronome {
                self.schedule_clicks(a, b, frame0, tpf, n, false);
            }
            self.t.position = b;
        } else {
            // Wrap inside this block: [a, len) then [0, b - len).
            self.schedule_range(a, len, frame0, tpf, n);
            if self.t.metronome {
                self.schedule_clicks(a, len, frame0, tpf, n, false);
            }
            let wrap_frame = frame0 + (len - a) / tpf;
            let rest = (b - len) % len;
            self.schedule_range(0.0, rest, wrap_frame, tpf, n);
            if self.t.metronome {
                self.schedule_clicks(0.0, rest, wrap_frame, tpf, n, false);
            }
            self.t.position = rest;
        }
    }

    fn render_voices(&mut self, n: usize) {
        let sr = self.sr;
        let n_channels = self.song.channels.len();
        for vi in 0..MAX_VOICES {
            if !self.voices[vi].active {
                continue;
            }
            let ch = self.voices[vi].channel;
            let (params, audible) = if ch < n_channels {
                (self.song.channels[ch].params, self.channel_audible(ch))
            } else {
                (ChannelParams::default(), false)
            };
            let bus = (params.insert as usize).min(NUM_INSERTS - 1);
            let v = &mut self.voices[vi];
            let (tl, tr) = Self::voice_targets(&params, v.velocity, v.note_pan, audible);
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
            let looped = params.looped && !params.one_shot;

            let mut i = v.delay.min(n);
            v.delay -= i;
            let mut finished = false;
            while i < n {
                if v.gate == 0 {
                    if !v.env.is_releasing() {
                        v.env.release();
                    }
                } else if v.gate < ONE_SHOT_GATE {
                    v.gate -= 1;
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
                let remain = if v.step > 0.0 { (len - v.pos) / v.step } else { v.pos / -v.step };
                let edge = if !looped && remain < END_FADE { (remain / END_FADE) as f32 } else { 1.0 };
                let gl = v.gain_l.next() * e * edge;
                let gr = v.gain_r.next() * e * edge;
                self.bus_l[bus][i] += l * gl;
                self.bus_r[bus][i] += r * gr;
                v.pos += v.step;
                i += 1;
            }
            if finished {
                v.active = false;
                v.dying = false;
                if let Some(s) = v.sample.take() {
                    if let Err(rtrb::PushError::Full(g)) = self.garbage.push(Garbage::Sample(s)) {
                        std::mem::forget(g);
                    }
                }
            }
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
        let e = Engine::new(SR, Box::new(song), t, crx, gtx, Arc::new(Telemetry::default()), None, None);
        (e, ctx, grx)
    }

    fn one_channel_song(notes: Vec<Note>, params: ChannelParams) -> Song {
        let mut s = Song::default();
        s.channels.push(Channel { id: 1, params, sample: Some(impulse_sample()) });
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
    fn note_onset_is_sample_accurate() {
        // 120 BPM, PPQ 960, 48 kHz: tick 960 = 0.5 s = frame 24000.
        let note = Note { start: 960, length: 240, key: 60, velocity: 1.0, pan: 0.0 };
        let song = one_channel_song(vec![note], ChannelParams { attack: 0.0, ..Default::default() });
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 120.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 30000);
        assert_eq!(first_nonzero(&out), Some(24000));
    }

    #[test]
    fn swing_delays_offbeat_sixteenths() {
        let note = Note { start: STEP_TICKS, length: 120, key: 60, velocity: 1.0, pan: 0.0 };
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
        let note = Note { start: 0, length: 240, key: 60, velocity: 1.0, pan: 0.0 };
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

    #[test]
    fn note_start_and_end_are_click_free() {
        // A loud DC sample is the worst case for clicks.
        let note = Note { start: 0, length: 480, key: 60, velocity: 1.0, pan: 0.0 };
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
        let note = Note { start: 0, length: 9600, key: 60, velocity: 1.0, pan: 0.0 };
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
        let note = Note { start: 0, length: 240, key: 60, velocity: 1.0, pan: 0.0 };
        let mut s = one_channel_song(vec![note], ChannelParams::default());
        s.channels.push(Channel { id: 2, params: ChannelParams::default(), sample: Some(impulse_sample()) });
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
        let note = Note { start: 0, length: 60, key: 127, velocity: 1.0, pan: 1.0 };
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
                notes.push(Note { start: i, length: 1, key: 60, velocity: 0.3, pan: 0.0 });
            }
        }
        let song = one_channel_song(notes, ChannelParams::default());
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 200.0, ..Default::default() });
        tx.push(Command::Play).ok();
        let out = render(&mut e, 48000);
        assert!(e.active_voices() <= MAX_VOICES);
        assert!(out.iter().all(|x| x.is_finite()));
    }
}
