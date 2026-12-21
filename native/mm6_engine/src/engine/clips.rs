//! Song mode: the playlist scheduler (pattern clips and audio clips), the
//! loop range, the song end, and the voices that play audio clips.
//!
//! Runs on the audio thread like the rest of the engine: no allocation, no
//! locks. Clip voices are preallocated in `Engine::new`.

use std::f64::consts::FRAC_PI_2;
use std::sync::Arc;

use super::{push_garbage, Engine, Garbage};
use crate::dsp::interp::hermite;
use crate::dsp::smooth::Smoothed;
use crate::sample::Sample;
use crate::song::{Arrangement, AudioClip, StretchMode};
use crate::PPQ;

/// Audio clips that can sound at once, release tails included.
pub(super) const MAX_CLIP_VOICES: usize = 256;
/// Fade-in when playback enters a clip in its middle (2 ms at 48 kHz).
const ENTRY_RAMP: u32 = 96;
/// Fade-out when playback stops, seeks or loops (≈ 2.7 ms at 48 kHz).
const RELEASE_FRAMES: u32 = 128;
/// Shortest fades at clip edges, so a clip cut mid-wave never clicks.
const MIN_FADE_IN_SECS: f64 = 0.001;
const MIN_FADE_OUT_SECS: f64 = 0.002;
/// Output frames over which a clip fades when its audio runs out.
const END_FADE: f64 = 64.0;
/// Clips restarted by one resync (the rest wait for the next seek / loop).
const MAX_RESTARTS: usize = 64;

/// What a clip voice plays. A resync keeps a voice going only while this
/// stays the same; otherwise the voice fades and a new one takes over.
#[derive(Clone, Copy, Debug, PartialEq)]
struct ClipSig {
    start: u64,
    offset: u64,
    sample: usize,
    factor: u64,
    mode: StretchMode,
    pitch: u32,
    ratio: u64,
    bpm: u64,
}

impl ClipSig {
    fn of(c: &AudioClip) -> Self {
        Self {
            start: c.start,
            offset: c.offset_secs.to_bits(),
            sample: c.sample.as_ref().map_or(0, |s| Arc::as_ptr(s) as usize),
            factor: c.sample_factor.to_bits(),
            mode: c.mode,
            pitch: c.pitch.to_bits(),
            ratio: c.ratio.to_bits(),
            bpm: c.source_bpm.to_bits(),
        }
    }

    const NONE: Self =
        Self { start: 0, offset: 0, sample: 0, factor: 0, mode: StretchMode::Off, pitch: 0, ratio: 0, bpm: 0 };
}

pub(super) struct ClipVoice {
    active: bool,
    clip_id: u32,
    /// Index into the arrangement's audio clips; `usize::MAX` once the
    /// voice no longer follows its clip (it only finishes its release).
    clip: usize,
    sig: ClipSig,
    sample: Option<Arc<Sample>>,
    /// Read position in `sample` frames.
    pos: f64,
    /// Timeline tick of the next output frame.
    tick: f64,
    /// Frames to wait in the current block (sample-accurate start).
    delay: usize,
    ramp: u32,
    releasing: bool,
    release: u32,
    /// Block frame at which the release starts (loop wraps).
    stop_at: usize,
    // Taken from the clip every block while bound; kept for the release.
    step: f64,
    start: f64,
    end: f64,
    fade_in: f64,
    fade_out: f64,
    bus: usize,
    gain: Smoothed,
}

impl ClipVoice {
    pub(super) fn idle(sr: f32) -> Self {
        Self {
            active: false,
            clip_id: 0,
            clip: usize::MAX,
            sig: ClipSig::NONE,
            sample: None,
            pos: 0.0,
            tick: 0.0,
            delay: 0,
            ramp: 0,
            releasing: false,
            release: 0,
            stop_at: usize::MAX,
            step: 1.0,
            start: 0.0,
            end: 0.0,
            fade_in: 0.0,
            fade_out: 0.0,
            bus: 0,
            gain: Smoothed::new(0.0, 0.01, sr),
        }
    }

    #[inline]
    pub(super) fn is_active(&self) -> bool {
        self.active
    }

    /// Copies the clip's current settings (gain, fades, length, routing,
    /// speed) into the voice.
    fn follow(&mut self, c: &AudioClip, arr: &Arrangement, tempo: f64, sr: f32) {
        let Some(s) = self.sample.as_ref() else { return };
        let (_, src_rate) = c.timing(tempo);
        self.step = src_rate * c.sample_factor * s.sample_rate as f64 / sr as f64;
        self.start = c.start as f64;
        self.end = c.end() as f64;
        let len = self.end - self.start;
        let ticks_per_sec = tempo * PPQ as f64 / 60.0;
        self.fade_in = (c.fade_in as f64).max(MIN_FADE_IN_SECS * ticks_per_sec).min(len);
        self.fade_out = (c.fade_out as f64).max(MIN_FADE_OUT_SECS * ticks_per_sec).min(len);
        self.bus = arr.track_insert(c.track);
        let audible = !c.muted && arr.track_audible(c.track);
        self.gain.set_target(if audible { c.gain } else { 0.0 });
    }
}

impl Engine {
    /// The loop window in song mode, if looping.
    fn loop_window(&self) -> Option<(f64, f64)> {
        if !self.t.looping {
            return None;
        }
        let arr = &self.song.arrangement;
        if arr.loop_end > arr.loop_start {
            return Some((arr.loop_start as f64, arr.loop_end as f64));
        }
        let end = self.song_end();
        (end > 0.0).then_some((0.0, end))
    }

    /// End of the last clip rounded up to a whole bar (0 = empty song).
    pub(crate) fn song_end(&self) -> f64 {
        let end = self.song.arrangement.end as f64;
        if end <= 0.0 {
            return 0.0;
        }
        let bar = self.bar_ticks().max(1.0);
        (end / bar).ceil() * bar
    }

    /// Song-mode counterpart of the pattern loop in `advance`: plays the
    /// playlist, wraps at the loop end and stops at the song end.
    pub(super) fn advance_song(&mut self, span: f64, frame0: f64, tpf: f64, n: usize) {
        let a = self.t.position;
        let b = a + span;
        if self.enter_pending {
            self.enter_pending = false;
            self.enter_audio_clips(a, frame_at(frame0, n));
        }
        if let Some((ls, le)) = self.loop_window() {
            if a < le && b >= le {
                self.schedule_song(a, le, frame0, tpf, n, le);
                let wrap = frame0 + (le - a) / tpf;
                self.block_wrap = Some((wrap, le, ls));
                let wrap_frame = frame_at(wrap, n);
                self.release_clip_voices_at(wrap_frame);
                let len = le - ls;
                let rest = if len > 0.0 { (b - le) % len } else { 0.0 };
                self.enter_audio_clips(ls, wrap_frame);
                self.schedule_song(ls, ls + rest, wrap, tpf, n, le);
                self.t.position = ls + rest;
                return;
            }
            // Inside the loop, notes are cut at its end.
            let hard = if a < le { le } else { f64::INFINITY };
            self.schedule_song(a, b, frame0, tpf, n, hard);
            self.t.position = b;
            return;
        }
        // An export ends at its own tick and cuts notes there.
        let (end, hard) = match self.bounce {
            Some(bc) => (bc.end, bc.end),
            None => (self.song_end(), f64::INFINITY),
        };
        if end > 0.0 && a < end && b >= end {
            // Not looping: play to the end, stop on the next block.
            self.schedule_song(a, end, frame0, tpf, n, end);
            let at = frame0 + (end - a) / tpf;
            self.block_end = Some((at, end));
            if self.bounce.is_some() {
                // Clips running past an export's end fade out there.
                self.release_clip_voices_at(frame_at(at, n));
            }
            self.t.position = end;
            self.stop_pending = true;
            return;
        }
        self.schedule_song(a, b, frame0, tpf, n, hard);
        self.t.position = b;
    }

    /// Schedules everything in [a, b): notes of pattern clips (cut at
    /// `hard`), audio clip starts and metronome clicks.
    fn schedule_song(&mut self, a: f64, b: f64, frame0: f64, tpf: f64, n: usize, hard: f64) {
        if b <= a {
            return;
        }
        self.schedule_pattern_clips(a, b, frame0, tpf, n, hard);
        self.schedule_audio_clips(a, b, frame0, tpf, n);
        if self.t.metronome {
            self.schedule_clicks(a, b, frame0, tpf, n, false);
        }
    }

    fn schedule_pattern_clips(&mut self, a: f64, b: f64, frame0: f64, tpf: f64, n: usize, hard: f64) {
        let count = self.song.arrangement.pattern_clips.len();
        if count == 0 {
            return;
        }
        // Clips starting at or before this end before `a`.
        let lo = a - self.song.arrangement.max_pattern_clip as f64;
        let first = self.song.arrangement.pattern_clips.partition_point(|c| c.start as f64 <= lo);
        for i in first..count {
            let c = self.song.arrangement.pattern_clips[i];
            let cs = c.start as f64;
            if cs >= b {
                break;
            }
            let ce = c.end() as f64;
            if ce <= a || c.muted || !self.song.arrangement.track_audible(c.track) {
                continue;
            }
            let len = self.song.patterns[c.pattern].length as f64;
            if len <= 0.0 {
                continue;
            }
            // Pattern tick u plays at timeline tick base + u (+ k·len).
            let base = cs - c.offset as f64;
            let ua = a.max(cs) - base;
            let ub = b.min(ce) - base;
            let stop = ce.min(hard) - base;
            let mut k = (ua / len).floor();
            loop {
                let p0 = k * len;
                if p0 >= ub {
                    break;
                }
                let sa = ua.max(p0) - p0;
                let sb = ub.min(p0 + len) - p0;
                if sb > sa {
                    let f0 = frame0 + (base + p0 + sa - a) / tpf;
                    self.schedule_notes(c.pattern, sa, sb, f0, tpf, n, stop - p0);
                }
                k += 1.0;
            }
        }
    }

    fn schedule_audio_clips(&mut self, a: f64, b: f64, frame0: f64, tpf: f64, n: usize) {
        let count = self.song.arrangement.audio_clips.len();
        let first = self.song.arrangement.audio_clips.partition_point(|c| (c.start as f64) < a);
        for i in first..count {
            let s = self.song.arrangement.audio_clips[i].start as f64;
            if s >= b {
                break;
            }
            self.start_clip_voice(i, s, frame_at(frame0 + (s - a) / tpf, n), false);
        }
    }

    /// Starts the clips that are already running at `tick` (playback starts,
    /// seeks or loops into their middle), with a short fade-in.
    fn enter_audio_clips(&mut self, tick: f64, frame: usize) {
        let count = self.song.arrangement.audio_clips.len();
        if count == 0 {
            return;
        }
        let lo = tick - self.song.arrangement.max_audio_clip as f64;
        let first = self.song.arrangement.audio_clips.partition_point(|c| c.start as f64 <= lo);
        for i in first..count {
            let c = &self.song.arrangement.audio_clips[i];
            let (s, e) = (c.start as f64, c.end() as f64);
            if s >= tick {
                break;
            }
            if e > tick {
                self.start_clip_voice(i, tick, frame, true);
            }
        }
    }

    /// Starts clip `idx` at timeline `tick`, `frame` frames into the block.
    fn start_clip_voice(&mut self, idx: usize, tick: f64, frame: usize, ramp: bool) {
        let tempo = self.t.tempo;
        let sr = self.sr;
        let Self { song, clip_voices, garbage, .. } = self;
        let arr = &song.arrangement;
        let c = &arr.audio_clips[idx];
        let Some(sample) = c.sample.as_ref() else { return };
        let (_, src_rate) = c.timing(tempo);
        let secs = (tick - c.start as f64).max(0.0) * 60.0 / (tempo * PPQ as f64);
        let pos = (c.offset_secs + secs * src_rate) * sample.sample_rate as f64 * c.sample_factor;
        // Already past the end of the audio (or not a number).
        if pos.is_nan() || pos < 0.0 || pos >= sample.frames() as f64 {
            return;
        }
        let Some(v) = clip_voices.iter_mut().find(|v| !v.active) else { return };
        if let Some(old) = v.sample.replace(sample.clone()) {
            push_garbage(garbage, Garbage::Sample(old));
        }
        v.active = true;
        v.clip_id = c.id;
        v.clip = idx;
        v.sig = ClipSig::of(c);
        v.pos = pos;
        v.tick = tick;
        v.delay = frame;
        v.ramp = if ramp { ENTRY_RAMP } else { 0 };
        v.releasing = false;
        v.release = 0;
        v.stop_at = usize::MAX;
        v.follow(c, arr, tempo, sr);
        let target = v.gain.target();
        v.gain.snap(target);
    }

    /// Fades out every clip voice from block frame `frame` on. Voices that
    /// have not started yet are dropped.
    pub(super) fn release_clip_voices_at(&mut self, frame: usize) {
        let Self { clip_voices, garbage, .. } = self;
        for v in clip_voices.iter_mut().filter(|v| v.active) {
            if v.delay > frame {
                v.active = false;
                v.delay = 0;
                v.clip = usize::MAX;
                if let Some(s) = v.sample.take() {
                    push_garbage(garbage, Garbage::Sample(s));
                }
            } else {
                v.stop_at = v.stop_at.min(frame);
            }
        }
    }

    /// After a song replace: voices follow their clip by id. A clip that is
    /// gone or now plays something else fades out; one still under the
    /// playhead restarts with its new settings.
    pub(super) fn rebind_clip_voices(&mut self) {
        let playing = self.t.playing && self.t.song_mode && self.count_in_left <= 0.0;
        let position = self.t.position;
        let mut restart = [0usize; MAX_RESTARTS];
        let mut restarts = 0usize;
        {
            let Self { song, clip_voices, .. } = self;
            let arr = &song.arrangement;
            for v in clip_voices.iter_mut().filter(|v| v.active && v.clip != usize::MAX) {
                match arr.audio_clip_index(v.clip_id) {
                    Some(i) if ClipSig::of(&arr.audio_clips[i]) == v.sig => v.clip = i,
                    found => {
                        v.clip = usize::MAX;
                        v.stop_at = 0;
                        if let Some(i) = found {
                            let c = &arr.audio_clips[i];
                            let inside = (c.start as f64) < position && position < c.end() as f64;
                            if playing && !v.releasing && inside && restarts < MAX_RESTARTS {
                                restart[restarts] = i;
                                restarts += 1;
                            }
                        }
                    }
                }
            }
        }
        for &i in &restart[..restarts] {
            self.start_clip_voice(i, position, 0, true);
        }
    }

    pub(super) fn render_clip_voices(&mut self, n: usize) {
        let tempo = self.t.tempo;
        let tpf = self.ticks_per_frame();
        let sr = self.sr;
        let Self { clip_voices, song, bus_l, bus_r, garbage, .. } = self;
        let arr = &song.arrangement;
        for v in clip_voices.iter_mut() {
            if !v.active {
                continue;
            }
            if let Some(c) = arr.audio_clips.get(v.clip) {
                if c.id == v.clip_id {
                    v.follow(c, arr, tempo, sr);
                }
            }
            let Some(sample) = v.sample.as_ref() else {
                v.active = false;
                continue;
            };
            let left = sample.left();
            let right = sample.right();
            let mono = sample.channels.len() < 2;
            let len = left.len() as f64;
            let step = v.step.max(1e-9);
            let bus = v.bus;
            let mut i = v.delay.min(n);
            v.delay -= i;
            let mut finished = false;
            while i < n {
                if i >= v.stop_at && !v.releasing {
                    v.releasing = true;
                    v.release = RELEASE_FRAMES;
                }
                if v.tick >= v.end || v.pos >= len || v.pos < 0.0 || (v.releasing && v.release == 0) {
                    finished = true;
                    break;
                }
                let mut g = v.gain.next();
                let into = v.tick - v.start;
                if into < v.fade_in {
                    g *= (FRAC_PI_2 * into / v.fade_in).sin() as f32;
                }
                let left_ticks = v.end - v.tick;
                if left_ticks < v.fade_out {
                    g *= (FRAC_PI_2 * left_ticks / v.fade_out).sin() as f32;
                }
                let remain = (len - v.pos) / step;
                if remain < END_FADE {
                    g *= (remain / END_FADE) as f32;
                }
                if v.ramp > 0 {
                    g *= 1.0 - v.ramp as f32 / ENTRY_RAMP as f32;
                    v.ramp -= 1;
                }
                if v.releasing {
                    g *= v.release as f32 / RELEASE_FRAMES as f32;
                    v.release -= 1;
                }
                let l = hermite(left, v.pos);
                let r = if mono { l } else { hermite(right, v.pos) };
                bus_l[bus][i] += l * g;
                bus_r[bus][i] += r * g;
                v.pos += step;
                v.tick += tpf;
                i += 1;
            }
            v.stop_at = usize::MAX;
            if finished {
                v.active = false;
                v.releasing = false;
                v.clip = usize::MAX;
                if let Some(s) = v.sample.take() {
                    push_garbage(garbage, Garbage::Sample(s));
                }
            }
        }
    }

    pub fn active_clip_voices(&self) -> usize {
        self.clip_voices.iter().filter(|v| v.active).count()
    }
}

/// Block frame where fractional frame `f` lands (events at f start on the
/// first whole frame at or after it, but never past the block: an event in
/// its last fraction of a frame would otherwise belong to no block).
#[inline]
pub(super) fn frame_at(f: f64, n: usize) -> usize {
    ((f - 1e-7).ceil().max(0.0) as usize).min(n.saturating_sub(1))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::tests::rig;
    use crate::engine::{Command, TransportSnapshot};
    use crate::song::{Channel, ChannelParams, Note, Pattern, PatternClip, Song, Track};

    const SR: u32 = 48_000;
    /// 120 BPM at 48 kHz: 25 frames per tick, 0.5 s per 960 ticks.
    const FPT: usize = 25;

    fn dc(len: usize, v: f32) -> Arc<Sample> {
        Arc::new(Sample { id: "dc".into(), name: "dc".into(), sample_rate: SR, channels: vec![vec![v; len]] })
    }

    /// value(i) = i / len: the output tells which source frame played.
    fn ramp(len: usize) -> Arc<Sample> {
        let data = (0..len).map(|i| i as f32 / len as f32).collect();
        Arc::new(Sample { id: "ramp".into(), name: "ramp".into(), sample_rate: SR, channels: vec![data] })
    }

    fn audio(id: u32, track: usize, start: u64, length: u64, sample: Arc<Sample>) -> AudioClip {
        AudioClip {
            id,
            track,
            start,
            length,
            sample: Some(sample),
            sample_factor: 1.0,
            offset_secs: 0.0,
            gain: 1.0,
            fade_in: 0,
            fade_out: 0,
            pitch: 0.0,
            mode: StretchMode::Off,
            ratio: 1.0,
            source_bpm: 0.0,
            muted: false,
        }
    }

    fn pclip(track: usize, start: u64, length: u64, offset: u64) -> PatternClip {
        PatternClip { track, start, length, pattern: 0, offset, muted: false }
    }

    fn song_with(tracks: usize, pattern_clips: Vec<PatternClip>, audio_clips: Vec<AudioClip>) -> Song {
        let mut s = Song::default();
        s.arrangement.tracks = vec![Track::default(); tracks];
        s.arrangement.pattern_clips = pattern_clips;
        s.arrangement.audio_clips = audio_clips;
        s.normalize();
        s
    }

    /// A song whose pattern 0 (`len` ticks) holds `notes` for one
    /// sustaining DC channel.
    fn pattern_song(len: u64, notes: Vec<Note>, clips: Vec<PatternClip>) -> Song {
        let mut s = Song::default();
        let params = ChannelParams { one_shot: false, release: 0.001, ..Default::default() };
        s.channels.push(Channel::sampler(1, params, Some(dc(SR as usize * 8, 0.5))));
        s.patterns = vec![Pattern { length: len, notes: vec![notes] }];
        s.arrangement.tracks = vec![Track::default(); 2];
        s.arrangement.pattern_clips = clips;
        s.normalize();
        s
    }

    fn song_t() -> TransportSnapshot {
        TransportSnapshot { tempo: 120.0, song_mode: true, ..Default::default() }
    }

    fn render(e: &mut Engine, frames: usize) -> Vec<f32> {
        let mut out = vec![0.0; frames * 2];
        for chunk in out.chunks_mut(2 * 441) {
            e.process(chunk, 2);
        }
        out.iter().step_by(2).copied().collect()
    }

    fn max_jump(l: &[f32]) -> f32 {
        l.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max)
    }

    fn peak(l: &[f32]) -> f32 {
        l.iter().fold(0.0f32, |a, v| a.max(v.abs()))
    }

    #[test]
    fn pattern_clips_repeat_the_pattern_and_cut_at_the_clip_end() {
        // Pattern of 960 ticks with one 480-tick note; the clip (1920..4020)
        // plays it at 1920, 2880 and 3840, the last cut to 180 ticks.
        let song = pattern_song(960, vec![Note::new(0, 480, 60, 1.0)], vec![pclip(0, 1920, 2100, 0)]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 130_000);
        assert!(peak(&l[..48_000]) < 1e-6, "silent before the clip");
        for start in [1920, 2880, 3840] {
            let f = start * FPT;
            assert!((l[f + 200] - 0.5).abs() < 1e-3, "note at tick {start}: {}", l[f + 200]);
        }
        assert!(peak(&l[61_500..71_900]) < 1e-4, "gate of 480 ticks");
        assert!(l[96_000 + 4_000] > 0.4, "cut note still sounds before the clip end");
        assert!(peak(&l[102_000..]) < 1e-4, "cut at the clip end (tick 4020)");
        assert!(l[100_400] > 0.4);
    }

    #[test]
    fn pattern_clip_offset_skips_the_trimmed_part() {
        let notes = vec![Note::new(0, 240, 60, 0.25), Note::new(480, 240, 60, 1.0)];
        let song = pattern_song(960, notes, vec![pclip(0, 0, 480, 480)]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 20_000);
        assert!((l[2_000] - 0.5).abs() < 1e-3, "the full-velocity note plays at once: {}", l[2_000]);
    }

    #[test]
    fn audio_clip_starts_on_time_with_declicked_edges() {
        // 960..2880 ticks = frames 24 000..72 000.
        let song = song_with(1, vec![], vec![audio(1, 0, 960, 1920, dc(SR as usize * 4, 0.5))]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 80_000);
        let onset = l.iter().position(|v| v.abs() > 1e-6).unwrap();
        assert!((24_000..=24_002).contains(&onset), "onset {onset}");
        assert!((l[30_000] - 0.5).abs() < 1e-4);
        assert!(peak(&l[72_000..]) < 1e-6, "ends with the clip");
        assert!(max_jump(&l) < 0.02, "jump {}", max_jump(&l));
        assert_eq!(e.active_clip_voices(), 0);
    }

    #[test]
    fn audio_clip_fades_follow_their_length() {
        let mut c = audio(1, 0, 0, 3840, dc(SR as usize * 4, 0.5));
        c.fade_in = 960; // 0.5 s
        c.fade_out = 960;
        let song = song_with(1, vec![], vec![c]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 96_000);
        let half = (FRAC_PI_2 * 0.5).sin() as f32 * 0.5;
        assert!((l[12_000] - half).abs() < 2e-3, "half-way into the fade-in: {}", l[12_000]);
        assert!((l[48_000] - 0.5).abs() < 1e-4);
        assert!((l[84_000] - half).abs() < 2e-3, "half-way through the fade-out: {}", l[84_000]);
        assert!(l[95_990] < 0.01);
    }

    #[test]
    fn playback_entering_a_clip_midway_ramps_in_at_the_right_spot() {
        let song = song_with(1, vec![], vec![audio(1, 0, 0, 3840, ramp(96_000))]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::SetPosition(1920.0)).ok();
        tx.push(Command::Play).ok();
        let l = render(&mut e, 2_000);
        assert!(l[0].abs() < 1e-6, "starts from silence");
        assert!(max_jump(&l) < 0.02);
        // Tick 1920 = source frame 48 000.
        assert!((l[500] - 48_500.0 / 96_000.0).abs() < 1e-4, "{}", l[500]);
    }

    #[test]
    fn loop_range_wraps_and_restarts_the_clips() {
        let mut song = song_with(1, vec![], vec![audio(1, 0, 0, 3840, ramp(96_000))]);
        song.arrangement.loop_start = 0;
        song.arrangement.loop_end = 1920;
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 52_000);
        assert!((l[47_000] - 47_000.0 / 96_000.0).abs() < 1e-4);
        // After the wrap the clip plays from its start again.
        assert!((l[49_000] - 1_000.0 / 96_000.0).abs() < 1e-4, "{}", l[49_000]);
        assert!(max_jump(&l) < 0.02, "the wrap is click-free: {}", max_jump(&l));
        let p = e.transport().position;
        assert!((p - 4_000.0 / FPT as f64).abs() < 0.5, "position {p}");
        assert!(e.transport().playing);
    }

    #[test]
    fn loop_range_entered_inside_a_clip() {
        // The loop starts in the middle of the clip: after the wrap the
        // clip resumes from the matching spot.
        let mut song = song_with(1, vec![], vec![audio(1, 0, 0, 3840, ramp(96_000))]);
        song.arrangement.loop_start = 960;
        song.arrangement.loop_end = 1920;
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::SetPosition(960.0)).ok();
        tx.push(Command::Play).ok();
        let l = render(&mut e, 26_000);
        assert!((l[25_000] - (24_000.0 + 1_000.0) / 96_000.0).abs() < 1e-4, "{}", l[25_000]);
    }

    #[test]
    fn whole_song_loops_by_bars_when_no_range_is_set() {
        // A clip of one beat: the song loops after one full bar (3840).
        let song = song_with(1, vec![], vec![audio(1, 0, 0, 960, dc(SR as usize, 0.5))]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 98_000);
        assert!(peak(&l[30_000..95_000]) < 1e-6);
        assert!((l[97_000] - 0.5).abs() < 1e-4, "second pass");
    }

    #[test]
    fn song_stops_at_its_end_without_loop() {
        let song = song_with(1, vec![], vec![audio(1, 0, 0, 1920, dc(SR as usize * 2, 0.5))]);
        let t = TransportSnapshot { looping: false, ..song_t() };
        let (mut e, mut tx, _g) = rig(song, t);
        tx.push(Command::Play).ok();
        render(&mut e, 90_000);
        assert!(e.transport().playing);
        render(&mut e, 8_000); // past the bar end at 96 000
        assert!(!e.transport().playing, "stopped at the end of the bar");
        assert_eq!(e.transport().position, 0.0);
        assert_eq!(e.active_clip_voices(), 0);
    }

    #[test]
    fn stretch_mode_plays_a_variant_at_the_right_speed() {
        // Ratio 2: the clip lasts twice as long as the source. The variant
        // (factor 2) plays at normal speed; the source (still the stand-in
        // while a variant renders) plays at half speed: same timing.
        for (factor, expect) in [(2.0, 10_000.0), (1.0, 5_000.0)] {
            let mut c = audio(1, 0, 0, 3840, ramp(96_000));
            c.mode = StretchMode::Stretch;
            c.ratio = 2.0;
            c.sample_factor = factor;
            let song = song_with(1, vec![], vec![c]);
            let (mut e, mut tx, _g) = rig(song, song_t());
            tx.push(Command::Play).ok();
            let l = render(&mut e, 12_000);
            assert!((l[10_000] - expect / 96_000.0).abs() < 1e-4, "factor {factor}: {}", l[10_000]);
        }
    }

    #[test]
    fn tempo_locked_clips_follow_the_project_tempo() {
        // Recorded at 120 BPM, played at 240: tape mode runs twice as fast.
        let mut c = audio(1, 0, 0, 7680, ramp(96_000));
        c.mode = StretchMode::Resample;
        c.source_bpm = 120.0;
        let song = song_with(1, vec![], vec![c]);
        let t = TransportSnapshot { tempo: 240.0, ..song_t() };
        let (mut e, mut tx, _g) = rig(song, t);
        tx.push(Command::Play).ok();
        let l = render(&mut e, 12_000);
        assert!((l[10_000] - 20_000.0 / 96_000.0).abs() < 1e-4, "{}", l[10_000]);
    }

    #[test]
    fn resync_keeps_clips_playing_and_crossfades_real_changes() {
        let song = song_with(1, vec![], vec![audio(7, 0, 0, 7680, dc(SR as usize * 5, 0.5))]);
        let (mut e, mut tx, _g) = rig(song.clone(), song_t());
        tx.push(Command::Play).ok();
        let mut l = render(&mut e, 10_000);
        // Same clip: the voice carries on.
        tx.push(Command::ReplaceSong(Box::new(song.clone()))).ok();
        l.extend(render(&mut e, 10_000));
        assert!((l[10_000] - 0.5).abs() < 1e-4);
        // Gain change: smoothed, same voice.
        let mut quieter = song.clone();
        quieter.arrangement.audio_clips[0].gain = 0.5;
        tx.push(Command::ReplaceSong(Box::new(quieter.clone()))).ok();
        l.extend(render(&mut e, 10_000));
        assert!((l[29_000] - 0.25).abs() < 1e-3);
        // Pitch change: a new voice takes over without a click.
        let mut shifted = quieter.clone();
        shifted.arrangement.audio_clips[0].pitch = 3.0;
        tx.push(Command::ReplaceSong(Box::new(shifted))).ok();
        l.extend(render(&mut e, 10_000));
        assert!(max_jump(&l) < 0.02, "jump {}", max_jump(&l));
        assert!((l[39_000] - 0.25).abs() < 1e-3);
        assert_eq!(e.active_clip_voices(), 1);
        // Clip removed: fades out.
        tx.push(Command::ReplaceSong(Box::new(song_with(1, vec![], vec![])))).ok();
        l.extend(render(&mut e, 2_000));
        assert!(peak(&l[41_000..]) < 1e-6);
        assert!(max_jump(&l) < 0.02);
    }

    #[test]
    fn moving_a_playing_clip_resumes_it_at_its_new_place() {
        let song = song_with(1, vec![], vec![audio(3, 0, 0, 7680, ramp(192_000))]);
        let (mut e, mut tx, _g) = rig(song.clone(), song_t());
        tx.push(Command::Play).ok();
        render(&mut e, 24_000); // tick 960
        let mut moved = song.clone();
        moved.arrangement.audio_clips[0].start = 480;
        tx.push(Command::ReplaceSong(Box::new(moved))).ok();
        let l = render(&mut e, 1_000);
        // Now 480 ticks into the clip = source frame 12 000.
        assert!((l[500] - 12_500.0 / 192_000.0).abs() < 1e-4, "{}", l[500]);
    }

    #[test]
    fn stop_fades_clips_out() {
        let song = song_with(1, vec![], vec![audio(1, 0, 0, 7680, dc(SR as usize * 5, 0.5))]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let mut l = render(&mut e, 4_000);
        tx.push(Command::Stop).ok();
        l.extend(render(&mut e, 2_000));
        assert!(max_jump(&l) < 0.02);
        assert!(l[l.len() - 1].abs() < 1e-6);
        assert_eq!(e.active_clip_voices(), 0);
    }

    #[test]
    fn track_mute_solo_and_clip_mute() {
        let clips = || vec![audio(1, 0, 0, 3840, dc(SR as usize * 3, 0.1)), audio(2, 1, 0, 3840, dc(SR as usize * 3, 0.2))];
        type Case = (&'static str, fn(&mut Song), f32);
        let cases: [Case; 4] = [
            ("both", |_| {}, 0.3),
            ("solo track 2", |s| s.arrangement.tracks[1].solo = true, 0.2),
            ("mute track 2", |s| s.arrangement.tracks[1].mute = true, 0.1),
            ("mute clip 1", |s| s.arrangement.audio_clips[0].muted = true, 0.2),
        ];
        for (name, change, expect) in cases {
            let mut song = song_with(2, vec![], clips());
            change(&mut song);
            song.normalize();
            let (mut e, mut tx, _g) = rig(song, song_t());
            tx.push(Command::Play).ok();
            let l = render(&mut e, 4_000);
            assert!((l[3_000] - expect).abs() < 1e-4, "{name}: {}", l[3_000]);
        }
    }

    #[test]
    fn audio_clips_route_to_their_track_insert() {
        let mut song = song_with(1, vec![], vec![audio(1, 0, 0, 3840, dc(SR as usize * 3, 0.5))]);
        song.arrangement.tracks[0].insert = 3;
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::SetInsertParams { index: 3, params: crate::song::InsertParams { mute: true, ..Default::default() } }).ok();
        tx.push(Command::Play).ok();
        let l = render(&mut e, 8_000);
        // The mute fades over a few ms (no click), then the clip is silent.
        assert!(peak(&l[6_000..]) < 1e-4, "muted insert silences the clip");
    }

    #[test]
    fn audio_clip_offset_and_gain() {
        let mut c = audio(1, 0, 0, 3840, ramp(96_000));
        c.offset_secs = 0.5;
        c.gain = 0.5;
        let song = song_with(1, vec![], vec![c]);
        let (mut e, mut tx, _g) = rig(song, song_t());
        tx.push(Command::Play).ok();
        let l = render(&mut e, 2_000);
        assert!((l[1_000] - 0.5 * 25_000.0 / 96_000.0).abs() < 1e-4, "{}", l[1_000]);
    }

    #[test]
    fn many_overlapping_clips_stay_finite() {
        let clips = (0..300).map(|i| {
            let mut c = audio(i, 0, (i as u64) * 7, 2000, dc(SR as usize, 0.01));
            c.pitch = (i % 25) as f32 - 12.0;
            c.mode = [StretchMode::Off, StretchMode::Resample, StretchMode::Stretch][i as usize % 3];
            c.ratio = 0.3 + (i % 7) as f64;
            c
        });
        let song = song_with(1, vec![], clips.collect());
        let (mut e, mut tx, _g) = rig(song, TransportSnapshot { tempo: 999.0, ..song_t() });
        tx.push(Command::Play).ok();
        let l = render(&mut e, 48_000);
        assert!(l.iter().all(|v| v.is_finite()));
        assert!(e.active_clip_voices() <= MAX_CLIP_VOICES);
    }

    #[test]
    fn arrangement_normalize_drops_broken_clips() {
        let mut s = song_with(1, vec![pclip(0, 0, 960, 0), pclip(5, 0, 960, 0)], vec![audio(1, 0, 100, 500, dc(10, 0.1)), audio(2, 9, 0, 9000, dc(10, 0.1))]);
        s.arrangement.pattern_clips.push(PatternClip { pattern: 9, ..pclip(0, 0, 960, 0) });
        s.normalize();
        assert_eq!(s.arrangement.pattern_clips.len(), 1);
        assert_eq!(s.arrangement.audio_clips.len(), 1);
        assert_eq!(s.arrangement.end, 960);
        assert_eq!(s.arrangement.audio_clip_index(1), Some(0));
        assert_eq!(s.arrangement.audio_clip_index(2), None);
    }
}
