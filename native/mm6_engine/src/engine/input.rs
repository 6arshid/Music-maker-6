//! Audio input inside the engine: reads the input ring once per block,
//! resamples it to the engine rate (which also absorbs the drift between
//! the input and output clocks), measures the round-trip latency, feeds
//! meters and monitoring, and captures recordings for the recorder.
//!
//! Capture model: while playback runs with audio recording on, every
//! block of the armed inputs goes to the recorder, one continuous stream
//! per capture. The parts of the stream that belong on the timeline (each
//! pass through the loop, cut to the punch range) are sent as regions
//! with sample-accurate (stream frame, tick) ends. After the transport
//! stops the capture runs on for one round trip plus a margin, because
//! what the performer played at the stop arrives that much later.

use std::sync::atomic::Ordering;

use super::{push_garbage, Engine, Garbage, BLOCK};
use crate::dsp::interp::hermite;
use crate::input::{InputPort, Stamp, MAX_IN_CH};
use crate::recorder::{CapRoute, CaptureEvent, MAX_CAP_CH, MAX_CAP_ROUTES, MONO};
use crate::song::NUM_INSERTS;

/// Which input feeds an insert, and its record / monitor switches.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InputRoute {
    /// Device channel of the left (or mono) signal; negative = no input.
    pub left: i16,
    /// Device channel of the right signal; negative = mono.
    pub right: i16,
    pub monitor: bool,
    pub arm: bool,
}

impl InputRoute {
    pub const NONE: InputRoute = InputRoute { left: -1, right: -1, monitor: false, arm: false };

    /// (left, right) channels when they exist among `available`.
    pub fn channels(&self, available: usize) -> Option<(usize, Option<usize>)> {
        if self.left < 0 || self.left as usize >= available {
            return None;
        }
        let right = (self.right >= 0 && (self.right as usize) < available).then_some(self.right as usize);
        Some((self.left as usize, right))
    }
}

impl Default for InputRoute {
    fn default() -> Self {
        Self::NONE
    }
}

/// Blocks after priming over which the queue level the drift control
/// then holds is measured (~1 s).
const SETTLE_BLOCKS: u32 = 192;
/// Queue level smoothing per block (~0.5 s).
const FILL_SMOOTH: f64 = 0.01;
/// Drift control (PI): relative rate change per second of queue error,
/// and its integral gain (per second²). Critically damped, settles in
/// about 15 s; the integral removes the steady error of a clock offset.
const DRIFT_KP: f64 = 0.5;
const DRIFT_KI: f64 = 0.08;
/// Largest rate change the drift control applies (0.2 %, 3.5 cents).
const MAX_ADJUST: f64 = 0.002;
/// Input frames kept queued on top of one input and one output period.
const PRIME_MARGIN: usize = 128;
/// Queued input beyond the target that counts as a stall and is skipped.
const MAX_BACKLOG_SECONDS: f64 = 0.25;
const LATENCY_SMOOTH: f64 = 0.05;
/// Capture after the stop: one round trip plus this (seconds).
const TAIL_MARGIN: f64 = 0.25;
/// Round trip assumed for the tail while none is measured.
const FALLBACK_LATENCY: f64 = 0.3;

pub(super) struct InputReader {
    pub port: Option<Box<InputPort>>,
    /// Channels read (at most `MAX_IN_CH`).
    pub ch: usize,
    /// Last four input frames per channel, oldest first; the read
    /// position lies `frac` past `hist[1]`.
    hist: [[f32; 4]; MAX_IN_CH],
    frac: f64,
    /// Input rate ÷ engine rate.
    base: f64,
    out_rate: f64,
    /// Drift correction of the read rate (relative) and its integral part.
    adjust: f64,
    integral: f64,
    primed: bool,
    /// Queue level (input frames) at which reading starts.
    threshold: usize,
    settle: u32,
    settle_sum: f64,
    /// Queue level the drift control holds, and its smoothed value.
    target: f64,
    fill: f64,
    /// Input frames taken out of the ring so far.
    consumed: u64,
    stamp: Option<Stamp>,
    /// Smoothed round trip (output to speaker to input), seconds; < 0 =
    /// not measured.
    pub latency: f64,
    /// This block's input at the engine rate, per channel.
    pub buf: Vec<[f32; BLOCK]>,
    /// `buf` holds input this block (else silence).
    pub live: bool,
    pub dropouts: u32,
}

fn silence(buf: &mut [[f32; BLOCK]], ch: usize, n: usize) {
    for b in buf.iter_mut().take(ch) {
        b[..n].fill(0.0);
    }
}

fn skip(port: &mut InputPort, frames: usize) {
    if let Ok(chunk) = port.rx.read_chunk(frames * port.channels) {
        chunk.commit_all();
    }
}

impl InputReader {
    pub fn new() -> Self {
        Self {
            port: None,
            ch: 0,
            hist: [[0.0; 4]; MAX_IN_CH],
            frac: 0.0,
            base: 1.0,
            out_rate: 48_000.0,
            adjust: 0.0,
            integral: 0.0,
            primed: false,
            threshold: 0,
            settle: 0,
            settle_sum: 0.0,
            target: 0.0,
            fill: 0.0,
            consumed: 0,
            stamp: None,
            latency: -1.0,
            buf: vec![[0.0; BLOCK]; MAX_IN_CH],
            live: false,
            dropouts: 0,
        }
    }

    /// Takes a new port (None closes the input); returns the old one.
    pub fn attach(&mut self, port: Option<Box<InputPort>>, out_rate: f32) -> Option<Box<InputPort>> {
        let old = std::mem::replace(&mut self.port, port);
        self.ch = self.port.as_ref().map_or(0, |p| p.channels.min(MAX_IN_CH));
        self.out_rate = out_rate.max(1.0) as f64;
        self.base = self.port.as_ref().map_or(1.0, |p| p.sample_rate as f64 / self.out_rate);
        self.primed = false;
        self.consumed = 0;
        self.stamp = None;
        self.latency = -1.0;
        self.live = false;
        silence(&mut self.buf, MAX_IN_CH, BLOCK);
        old
    }

    /// Fills `buf[..ch][..n]` with the next `n` frames at the engine rate.
    /// `out_period`: engine frames per output callback; `heard_at`: when
    /// the block's first frame reaches the speaker (stream clock ns, 0 =
    /// unknown).
    pub fn read(&mut self, n: usize, out_period: usize, heard_at: u64) {
        let ch = self.ch;
        let Some(port) = self.port.as_mut() else {
            self.live = false;
            return;
        };
        self.live = false;
        while let Ok(s) = port.stamps.pop() {
            self.stamp = Some(s);
        }
        let width = port.channels;
        let in_rate = port.sample_rate.max(1) as f64;
        let mut avail = port.rx.slots() / width;
        if !self.primed {
            self.frac = 0.0;
            self.adjust = 0.0;
            self.integral = 0.0;
        }
        let ratio = self.base * (1.0 + self.adjust);
        // Frames this block takes (the interpolation pops them as it goes).
        let last = self.frac + n.saturating_sub(1) as f64 * ratio;
        let need = if last >= 1.0 { last.floor() as usize } else { 0 };

        if !self.primed {
            let period_in = port.shared.period.load(Ordering::Relaxed) as usize;
            self.threshold = period_in + (out_period as f64 * self.base).ceil() as usize + PRIME_MARGIN;
            if avail < self.threshold + need {
                silence(&mut self.buf, ch, n);
                return;
            }
            // Start with exactly the threshold queued.
            let extra = avail - (self.threshold + need);
            skip(port, extra);
            self.consumed += extra as u64;
            avail -= extra;
            self.hist = [[0.0; 4]; MAX_IN_CH];
            self.primed = true;
            self.settle = SETTLE_BLOCKS;
            self.settle_sum = 0.0;
        } else if avail < need {
            // The input stalled: silence until it is queued again.
            self.primed = false;
            self.dropouts = self.dropouts.wrapping_add(1);
            silence(&mut self.buf, ch, n);
            return;
        } else if avail as f64 > (self.threshold + need) as f64 + MAX_BACKLOG_SECONDS * in_rate {
            // The output stalled: drop the backlog.
            let extra = avail - (self.threshold + need);
            skip(port, extra);
            self.consumed += extra as u64;
            avail -= extra;
        }

        // Round trip: the frame read now was captured at `captured`; the
        // frame written now is heard at `heard_at`.
        if let Some(st) = self.stamp {
            if heard_at != 0 {
                let pos = self.consumed as f64 - 3.0 + self.frac;
                let captured = st.nanos as f64 + (pos - st.frame as f64) * 1e9 / in_rate;
                let d = (heard_at as f64 - captured) / 1e9;
                if (0.0..2.0).contains(&d) {
                    self.latency = if self.latency < 0.0 { d } else { self.latency + LATENCY_SMOOTH * (d - self.latency) };
                }
            }
        }

        let take = (need + 1).min(avail);
        let Ok(chunk) = port.rx.read_chunk(take * width) else {
            silence(&mut self.buf, ch, n);
            return;
        };
        let mut popped = 0usize;
        {
            let (a, b) = chunk.as_slices();
            let at = |i: usize| if i < a.len() { a[i] } else { b[i - a.len()] };
            for i in 0..n {
                while self.frac >= 1.0 {
                    if popped < take {
                        let base = popped * width;
                        for (c, h) in self.hist.iter_mut().enumerate().take(ch) {
                            *h = [h[1], h[2], h[3], at(base + c)];
                        }
                        popped += 1;
                    }
                    self.frac -= 1.0;
                }
                let pos = 1.0 + self.frac;
                for (c, h) in self.hist.iter().enumerate().take(ch) {
                    self.buf[c][i] = hermite(h, pos);
                }
                self.frac += ratio;
            }
        }
        chunk.commit(popped * width);
        self.consumed += popped as u64;
        self.live = true;

        // Drift control on the queue level.
        let left = (avail - popped) as f64;
        if self.settle > 0 {
            self.settle -= 1;
            self.settle_sum += left;
            if self.settle == 0 {
                self.target = self.settle_sum / SETTLE_BLOCKS as f64;
                self.fill = self.target;
            }
        } else {
            self.fill += FILL_SMOOTH * (left - self.fill);
            let err = (self.fill - self.target) / in_rate;
            let dt = n as f64 / self.out_rate;
            self.integral = (self.integral + DRIFT_KI * err * dt).clamp(-MAX_ADJUST, MAX_ADJUST);
            self.adjust = (DRIFT_KP * err + self.integral).clamp(-MAX_ADJUST, MAX_ADJUST);
        }
    }
}

type Layout = ([CapRoute; MAX_CAP_ROUTES], usize, [u8; MAX_CAP_CH], usize);

pub(super) struct Capture {
    pub active: bool,
    /// Stream frames so far (written or lost).
    frames: u64,
    /// The transport part is over; `tail` frames are still captured.
    stopping: bool,
    tail: usize,
    /// Region being recorded: (stream frame, tick) where it began.
    open: Option<(f64, f64)>,
    channels: [u8; MAX_CAP_CH],
    n_ch: usize,
    /// The end event still has to be sent (the event ring was full).
    end_pending: bool,
    /// Audio recording on, and the punch range (ticks).
    pub audio: bool,
    pub punch: Option<(f64, f64)>,
}

impl Capture {
    pub fn new() -> Self {
        Self {
            active: false,
            frames: 0,
            stopping: false,
            tail: 0,
            open: None,
            channels: [0; MAX_CAP_CH],
            n_ch: 0,
            end_pending: false,
            audio: true,
            punch: None,
        }
    }

    /// Capturing for the timeline right now (not in the tail).
    pub fn recording(&self) -> bool {
        self.active && !self.stopping
    }
}

impl Engine {
    pub(super) fn set_input(&mut self, port: Option<Box<InputPort>>) {
        // A capture ends with its input.
        self.capture_cut();
        self.capture_end();
        self.capture.active = false;
        if let Some(old) = self.input.attach(port, self.sr) {
            push_garbage(&mut self.garbage, Garbage::Input(old));
        }
    }

    pub(super) fn set_insert_input(&mut self, index: usize, route: InputRoute) {
        if index == 0 || index >= NUM_INSERTS {
            return;
        }
        let before = self.armed_layout();
        self.input_routes[index] = route;
        if self.capture.recording() && before != self.armed_layout() {
            // Another set of armed inputs: the next block starts a new capture.
            self.capture_cut();
            self.capture_end();
        }
    }

    pub(super) fn set_capture(&mut self, audio: bool, punch: Option<(f64, f64)>) {
        let punch = punch.filter(|(s, e)| s.is_finite() && e.is_finite() && e > s && *s >= 0.0);
        if !audio || punch != self.capture.punch {
            // The open region ends here (a new one opens where it belongs).
            self.capture_cut();
        }
        self.capture.audio = audio;
        self.capture.punch = punch;
    }

    /// Reads this block's input and meters it.
    pub(super) fn input_block(&mut self, n: usize) {
        self.input.read(n, self.cb_frames, self.block_heard_at);
        if !self.input.live {
            return;
        }
        for c in 0..self.input.ch {
            let peak = self.input.buf[c][..n].iter().fold(0.0f32, |m, x| m.max(x.abs()));
            self.telemetry.publish_input_peak(c, peak);
        }
    }

    /// Adds the monitored inputs to their insert buses (before the mixer).
    pub(super) fn monitor_input(&mut self, n: usize) {
        if !self.input.live {
            return;
        }
        for b in 1..NUM_INSERTS {
            let r = self.input_routes[b];
            if !r.monitor {
                continue;
            }
            let Some((l, right)) = r.channels(self.input.ch) else { continue };
            let src_l = &self.input.buf[l];
            let src_r = &self.input.buf[right.unwrap_or(l)];
            let (bl, br) = (&mut self.bus_l[b], &mut self.bus_r[b]);
            for i in 0..n {
                bl[i] += src_l[i];
                br[i] += src_r[i];
            }
        }
    }

    /// The armed inserts with a usable input, and the channels they need.
    fn armed_layout(&self) -> Option<Layout> {
        let mut routes = [CapRoute::EMPTY; MAX_CAP_ROUTES];
        let mut nr = 0;
        let mut chans = [0u8; MAX_CAP_CH];
        let mut nc = 0;
        for b in 1..NUM_INSERTS {
            let r = self.input_routes[b];
            if !r.arm || nr == MAX_CAP_ROUTES {
                continue;
            }
            let Some((l, right)) = r.channels(self.input.ch) else { continue };
            for c in std::iter::once(l).chain(right) {
                if !chans[..nc].contains(&(c as u8)) && nc < MAX_CAP_CH {
                    chans[nc] = c as u8;
                    nc += 1;
                }
            }
            routes[nr] = CapRoute { insert: b as u8, left: l as u8, right: right.map_or(MONO, |c| c as u8) };
            nr += 1;
        }
        (nr > 0).then_some((routes, nr, chans, nc))
    }

    fn capture_wanted(&self) -> bool {
        self.t.playing
            && self.count_in_left <= 0.0
            && self.t.song_mode
            && self.t.record_armed
            && self.capture.audio
            && self.input.port.is_some()
    }

    /// After the transport moved through the block: `running` = it played
    /// the whole block, from tick `a0` at `tpf` ticks per frame.
    pub(super) fn capture_block(&mut self, n: usize, running: bool, a0: f64, tpf: f64) {
        if self.capture.end_pending {
            self.capture_end();
            if self.capture.active {
                return;
            }
        }
        let want = self.capture_wanted();
        if self.capture.active && self.capture.stopping && want {
            // Playback started again during the tail: begin a new capture.
            self.capture_end();
            if self.capture.active {
                return;
            }
        }
        if !self.capture.active && !(want && running && self.capture_start()) {
            return;
        }
        let base = self.capture.frames as f64;
        self.capture_push(n);
        if self.capture.stopping {
            self.capture.tail = self.capture.tail.saturating_sub(n);
            if self.capture.tail == 0 {
                self.capture_end();
            }
            return;
        }
        if running {
            self.capture_regions(n, base, a0, tpf);
        }
        if !want {
            self.close_region(base + n as f64, self.t.position);
            self.capture.stopping = true;
            let latency = if self.input.latency >= 0.0 { self.input.latency } else { FALLBACK_LATENCY };
            self.capture.tail = ((latency + TAIL_MARGIN) * self.sr as f64) as usize + self.mixer.latency();
        }
    }

    fn capture_start(&mut self) -> bool {
        let Some((routes, nr, channels, nc)) = self.armed_layout() else { return false };
        let sample_rate = self.sr as u32;
        let Some(port) = self.input.port.as_mut() else { return false };
        let ev = CaptureEvent::Start { routes, n_routes: nr as u8, channels, n_ch: nc as u8, sample_rate };
        if port.cap_events.push(ev).is_err() {
            return false;
        }
        let c = &mut self.capture;
        c.active = true;
        c.frames = 0;
        c.stopping = false;
        c.tail = 0;
        c.open = None;
        c.channels = channels;
        c.n_ch = nc;
        c.end_pending = false;
        true
    }

    fn capture_push(&mut self, n: usize) {
        let nc = self.capture.n_ch;
        let chans = self.capture.channels;
        let at = self.capture.frames;
        self.capture.frames += n as u64;
        let Some(port) = self.input.port.as_mut() else { return };
        let buf = &self.input.buf;
        let samples = n * nc;
        if port.cap_data.slots() >= samples {
            if let Ok(chunk) = port.cap_data.write_chunk_uninit(samples) {
                chunk.fill_from_iter((0..n).flat_map(|i| chans[..nc].iter().map(move |&c| buf[c as usize][i])));
            }
        } else {
            let _ = port.cap_events.push(CaptureEvent::Gap { at, frames: n as u64 });
        }
    }

    /// Opens and closes regions over the block's timeline (loop wraps and
    /// the song end were recorded by the transport).
    fn capture_regions(&mut self, n: usize, base: f64, a0: f64, tpf: f64) {
        let n = n as f64;
        if let Some((wrap, le, ls)) = self.block_wrap {
            self.capture_segment(base, 0.0, wrap, a0, tpf);
            self.close_region(base + wrap, le);
            self.capture_segment(base, wrap, n, ls, tpf);
        } else if let Some((at, end)) = self.block_end {
            self.capture_segment(base, 0.0, at, a0, tpf);
            self.close_region(base + at, end);
        } else {
            self.capture_segment(base, 0.0, n, a0, tpf);
        }
    }

    /// Frames [f_lo, f_hi) of the block play ticks from `t_lo` on.
    fn capture_segment(&mut self, base: f64, f_lo: f64, f_hi: f64, t_lo: f64, tpf: f64) {
        if f_hi <= f_lo || tpf <= 0.0 {
            return;
        }
        let t_hi = t_lo + (f_hi - f_lo) * tpf;
        let punch = self.capture.punch;
        let inside = punch.is_none_or(|(s, e)| t_lo >= s && t_lo < e);
        if self.capture.open.is_none() && inside {
            self.capture.open = Some((base + f_lo, t_lo));
        }
        if let Some((s, e)) = punch {
            if t_lo < s && s < t_hi && self.capture.open.is_none() {
                self.capture.open = Some((base + f_lo + (s - t_lo) / tpf, s));
            }
            if t_lo < e && e <= t_hi {
                self.close_region(base + f_lo + (e - t_lo) / tpf, e);
            }
        }
    }

    fn close_region(&mut self, frame: f64, tick: f64) {
        let Some((f0, t0)) = self.capture.open.take() else { return };
        if tick > t0 && frame > f0 {
            let ev = CaptureEvent::Region { frame_start: f0, tick_start: t0, frame_end: frame, tick_end: tick };
            if let Some(p) = self.input.port.as_mut() {
                let _ = p.cap_events.push(ev);
            }
        }
    }

    /// The transport stops or jumps: the open region ends here.
    pub(super) fn capture_cut(&mut self) {
        if self.capture.recording() {
            self.close_region(self.capture.frames as f64, self.t.position);
        }
    }

    /// Seconds between a tick being played and what the player answered to
    /// it coming in, the mixer's own lag included (< 0 unknown).
    pub(super) fn round_trip(&self) -> f64 {
        let lag = self.mixer.latency() as f64 / self.sr as f64;
        if self.input.latency >= 0.0 {
            self.input.latency + lag
        } else {
            -1.0
        }
    }

    fn capture_end(&mut self) {
        if !self.capture.active {
            return;
        }
        self.capture.open = None;
        let ev = CaptureEvent::End { frames: self.capture.frames, latency: self.round_trip() as f32 };
        let sent = self.input.port.as_mut().is_none_or(|p| p.cap_events.push(ev).is_ok());
        self.capture.end_pending = !sent;
        if sent {
            self.capture.active = false;
            self.capture.stopping = false;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::tests::rig as engine_rig;
    use crate::engine::{Command, TransportSnapshot};
    use crate::input::InputPort;
    use crate::recorder::{read_wav, FinishedSession, RecorderConfig, RecorderShared, Writer};
    use crate::song::Song;
    use rtrb::{Consumer, Producer};
    use std::path::{Path, PathBuf};
    use std::sync::Arc;

    const SR: u32 = 48_000;
    /// Ticks per frame at 120 BPM, 48 kHz.
    const TPF: f64 = 960.0 * 2.0 / 48_000.0;

    /// An engine with an input port fed by hand and a recorder.
    struct Rig {
        engine: Engine,
        ctl: Producer<Command>,
        _garbage: Consumer<Garbage>,
        tx: Producer<f32>,
        stamps: Producer<Stamp>,
        writer: Writer,
        shared: Arc<RecorderShared>,
        dir: PathBuf,
        channels: usize,
        fed: usize,
        /// Input fed with every rendered block, like a device would.
        auto: Option<fn(usize) -> f32>,
    }

    fn rig(name: &str, channels: usize, in_rate: u32, song: Song, t: TransportSnapshot) -> Rig {
        let (engine, mut ctl, garbage) = engine_rig(song, t);
        let (port, tx, stamps, data, events) = InputPort::manual(channels, in_rate, SR);
        port.shared.period.store(480, Ordering::Relaxed);
        ctl.push(Command::SetInput(Some(port))).ok();
        let dir = std::env::temp_dir().join(format!("mm6-cap-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let shared = Arc::new(RecorderShared::default());
        shared.configure(RecorderConfig { folder: dir.clone(), prefix: "T".into() });
        let writer = Writer::new(data, events, shared.clone());
        Rig { engine, ctl, _garbage: garbage, tx, stamps, writer, shared, dir, channels, fed: 0, auto: None }
    }

    impl Rig {
        fn send(&mut self, c: Command) {
            self.ctl.push(c).ok();
        }

        /// Feeds `frames` input frames of `f(frame index)` on every channel.
        fn feed(&mut self, frames: usize, f: impl Fn(usize) -> f32) {
            for i in self.fed..self.fed + frames {
                for _ in 0..self.channels {
                    self.tx.push(f(i)).unwrap();
                }
            }
            self.fed += frames;
        }

        fn render(&mut self, frames: usize) -> Vec<f32> {
            if let Some(f) = self.auto {
                self.feed(frames, f);
            }
            let mut out = vec![0.0; frames * 2];
            self.engine.process(&mut out, 2);
            out
        }

        fn blocks(&mut self, count: usize) {
            for _ in 0..count {
                self.render(256);
            }
        }

        fn finished(&mut self) -> Vec<FinishedSession> {
            self.writer.step();
            self.shared.take_finished()
        }
    }

    impl Drop for Rig {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.dir);
        }
    }

    fn mono_route(ch: i16, arm: bool, monitor: bool) -> InputRoute {
        InputRoute { left: ch, right: -1, monitor, arm }
    }

    fn quiet(t: TransportSnapshot) -> TransportSnapshot {
        TransportSnapshot { tempo: 120.0, ..t }
    }

    #[test]
    fn same_rate_input_passes_through_after_priming() {
        let mut r = rig("pass", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        r.send(Command::SetInsertInput { index: 1, route: mono_route(0, false, true) });
        r.feed(4000, |i| (i % 1000) as f32 / 1000.0);
        let out = r.render(512);
        assert!(r.engine.input.live);
        let buf = &r.engine.input.buf[0];
        // One input frame per output frame: the ramp steps by 0.001.
        let d = buf[100] - buf[99];
        assert!((d - 0.001).abs() < 1e-4, "step {d}");
        // Monitoring puts the input on insert 1, which feeds the master.
        assert!(out.iter().any(|x| x.abs() > 0.1), "monitored");
    }

    #[test]
    fn unmonitored_input_stays_silent() {
        let mut r = rig("quiet", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        r.send(Command::SetInsertInput { index: 1, route: mono_route(0, true, false) });
        r.feed(4000, |_| 0.5);
        let out = r.render(512);
        assert!(r.engine.input.live);
        assert!(out.iter().all(|&x| x == 0.0));
    }

    #[test]
    fn resamples_a_different_input_rate() {
        let mut r = rig("rate", 1, 24_000, Song::default(), quiet(TransportSnapshot::default()));
        r.feed(4000, |i| i as f32);
        r.render(256);
        r.render(256);
        let buf = r.engine.input.buf[0];
        // Half the engine rate: half an input frame per engine frame.
        let d = buf[200] - buf[199];
        assert!((d - 0.5).abs() < 1e-3, "step {d}");
    }

    #[test]
    fn underrun_gives_silence_and_primes_again() {
        let mut r = rig("under", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        r.feed(1400, |_| 0.5);
        r.render(256);
        assert!(r.engine.input.live);
        // Nothing more arrives: the queue runs dry.
        r.blocks(8);
        assert!(!r.engine.input.live);
        assert!(r.engine.input.dropouts >= 1);
        assert!(r.engine.input.buf[0][..256].iter().all(|&x| x == 0.0));
        // Input returns: reading resumes.
        r.feed(2000, |_| 0.5);
        r.render(256);
        assert!(r.engine.input.live);
    }

    #[test]
    fn drift_control_follows_a_fast_input_clock() {
        // The input clock runs 0.1 % fast: the reader speeds up to match
        // and the queue returns to its level.
        let mut r = rig("drift", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        r.feed(1200, |_| 0.1);
        let mut owed = 0.0;
        for _ in 0..8000 {
            owed += 256.0 * 1.001;
            let k = owed as usize;
            owed -= k as f64;
            r.feed(k, |_| 0.1);
            r.render(256);
        }
        let inp = &r.engine.input;
        assert!(inp.live && inp.dropouts == 0);
        assert!((inp.adjust - 0.001).abs() < 0.0002, "adjust {}", inp.adjust);
        assert!((inp.fill - inp.target).abs() < 100.0, "fill {} target {}", inp.fill, inp.target);
    }

    #[test]
    fn measures_the_round_trip_from_the_clocks() {
        let mut r = rig("clock", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        // Input frame 0 was captured at t = 1 s; the block is heard at 1.05 s.
        r.stamps.push(Stamp { frame: 0, nanos: 1_000_000_000 }).unwrap();
        r.feed(2000, |_| 0.0);
        let mut out = vec![0.0; 512];
        r.engine.process_at(&mut out, 2, 1_050_000_000, 0.01);
        // Priming keeps 480 + 256 + 128 frames plus the 255 the block reads
        // and skips the rest: the first frame read is 881, at
        // interpolation offset −3.
        let expect = 0.05 - (881.0 - 3.0) / SR as f64;
        let lat = r.engine.input.latency;
        assert!((lat - expect).abs() < 1e-6, "latency {lat} expect {expect}");
        assert!((r.engine.out_latency - 0.01).abs() < 1e-6);
    }

    #[test]
    fn the_mixers_own_lag_counts_as_latency() {
        use crate::mixer::{Compensation, Routing};
        let mut r = rig("lag", 1, SR, Song::default(), quiet(TransportSnapshot::default()));
        let mut lag = [0usize; NUM_INSERTS];
        lag[4] = 4800;
        let raw: Vec<Vec<crate::mixer::Route>> =
            (0..NUM_INSERTS).map(|b| if b > 0 { vec![crate::mixer::Route { to: 0, level: 1.0, sidechain: false }] } else { vec![] }).collect();
        r.send(Command::SetCompensation(Box::new(Compensation::build(&Routing::build(&raw), &lag))));
        r.feed(2000, |_| 0.0);
        r.render(256);
        assert_eq!(r.engine.round_trip(), -1.0, "still unknown");
        r.engine.input.latency = 0.02;
        assert!((r.engine.round_trip() - 0.12).abs() < 1e-9);
    }

    fn song_t(looping: bool) -> TransportSnapshot {
        quiet(TransportSnapshot { song_mode: true, looping, record_armed: true, ..Default::default() })
    }

    /// Two inputs: insert 3 records both (stereo), insert 4 the right one.
    fn song_rig(name: &str, song: Song, looping: bool) -> Rig {
        let mut r = rig(name, 2, SR, song, song_t(looping));
        r.send(Command::SetInsertInput { index: 3, route: InputRoute { left: 0, right: 1, monitor: false, arm: true } });
        r.send(Command::SetInsertInput { index: 4, route: mono_route(1, true, false) });
        r.feed(1200, |_| 0.25);
        r.auto = Some(|i| (i as f32 * 0.01).sin() * 0.5);
        r
    }

    fn regions(s: &FinishedSession) -> Vec<(f64, f64, f64, f64)> {
        s.regions.iter().map(|r| (r.frame_start, r.tick_start, r.frame_end, r.tick_end)).collect()
    }

    #[test]
    fn records_a_take_from_play_to_stop_plus_tail() {
        let mut r = song_rig("take", Song::default(), false);
        r.render(256); // primes
        r.send(Command::Play);
        r.blocks(40);
        assert!(r.engine.capture.recording());
        r.send(Command::Stop);
        r.blocks(10);
        assert!(r.engine.capture.active && !r.engine.capture.recording(), "tail");
        r.blocks(200);
        assert!(!r.engine.capture.active, "tail done");
        let s = r.finished().remove(0);
        assert_eq!(s.error, None);
        assert_eq!(s.files.len(), 2);
        assert_eq!((s.files[0].insert, s.files[0].channels), (3, 2));
        assert_eq!((s.files[1].insert, s.files[1].channels), (4, 1));
        // One region: 40 blocks of playback from tick 0.
        let reg = regions(&s);
        assert_eq!(reg.len(), 1);
        let (f0, t0, f1, t1) = reg[0];
        assert_eq!((f0, t0), (0.0, 0.0));
        assert!((f1 - 40.0 * 256.0).abs() < 1e-6);
        assert!((t1 - 40.0 * 256.0 * TPF).abs() < 1e-6);
        // The stream runs on after the stop: fallback round trip + margin.
        let tail = ((FALLBACK_LATENCY + TAIL_MARGIN) * SR as f64) as u64;
        assert!(s.frames >= 40 * 256 + tail, "frames {}", s.frames);
        // The mono file holds the right input channel, the stereo one both.
        let (_, mono) = read_wav(Path::new(&s.files[1].path)).unwrap();
        assert_eq!(mono.len() as u64, s.frames);
        assert!(mono.iter().any(|&x| x.abs() > 0.3));
        let (spec, stereo) = read_wav(Path::new(&s.files[0].path)).unwrap();
        assert_eq!(spec.channels, 2);
        assert_eq!(stereo.len() as u64, 2 * s.frames);
        assert_eq!(stereo[2001], mono[1000], "right channel = mono take");
    }

    #[test]
    fn punch_range_cuts_regions_sample_accurately() {
        let mut r = song_rig("punch", Song::default(), false);
        r.send(Command::SetCapture { audio: true, punch: Some((1000.5, 2000.25)) });
        r.render(256);
        r.send(Command::Play);
        r.blocks(250);
        r.send(Command::Stop);
        r.blocks(200);
        let s = r.finished().remove(0);
        let reg = regions(&s);
        assert_eq!(reg.len(), 1, "{reg:?}");
        let (f0, t0, f1, t1) = reg[0];
        assert_eq!((t0, t1), (1000.5, 2000.25));
        assert!((f0 - 1000.5 / TPF).abs() < 1e-6, "f0 {f0}");
        assert!((f1 - 2000.25 / TPF).abs() < 1e-6, "f1 {f1}");
    }

    #[test]
    fn stop_inside_the_punch_range_ends_the_region_there() {
        let mut r = song_rig("punchstop", Song::default(), false);
        r.send(Command::SetCapture { audio: true, punch: Some((100.0, 1_000_000.0)) });
        r.render(256);
        r.send(Command::Play);
        r.blocks(20);
        r.send(Command::Stop);
        r.blocks(200);
        let reg = regions(&r.finished().remove(0));
        assert_eq!(reg.len(), 1);
        assert_eq!(reg[0].1, 100.0);
        assert!((reg[0].3 - 20.0 * 256.0 * TPF).abs() < 1e-6);
    }

    #[test]
    fn loop_passes_become_regions_of_one_stream() {
        let mut song = Song::default();
        song.arrangement.loop_start = 0;
        song.arrangement.loop_end = 960;
        let mut r = song_rig("loop", song, true);
        r.render(256);
        r.send(Command::Play);
        // 960 ticks = 24000 frames: two passes and a part of the third.
        r.blocks((24_000 * 2 + 5_000) / 256);
        r.send(Command::Stop);
        r.blocks(200);
        let s = r.finished().remove(0);
        let reg = regions(&s);
        assert_eq!(reg.len(), 3, "{reg:?}");
        assert_eq!((reg[0].0, reg[0].1, reg[0].3), (0.0, 0.0, 960.0));
        assert!((reg[0].2 - 24_000.0).abs() < 1e-6);
        assert_eq!(reg[1].0, reg[0].2, "the next pass starts where the last ended");
        assert_eq!((reg[1].1, reg[1].3), (0.0, 960.0));
        assert!((reg[1].2 - 48_000.0).abs() < 1e-6);
        assert_eq!(reg[2].1, 0.0);
        assert_eq!(s.files.len(), 2, "one file per insert for all passes");
    }

    #[test]
    fn no_capture_in_pattern_mode_unarmed_or_with_audio_off() {
        let t = quiet(TransportSnapshot { record_armed: true, ..Default::default() });
        let mut r = rig("none", 1, SR, Song::default(), t);
        r.auto = Some(|_| 0.25);
        r.feed(1200, |_| 0.25);
        r.send(Command::SetInsertInput { index: 2, route: mono_route(0, true, false) });
        r.send(Command::Play);
        r.blocks(20);
        assert!(!r.engine.capture.active, "pattern mode");
        r.send(Command::SetSongMode(true));
        r.send(Command::SetInsertInput { index: 2, route: mono_route(0, false, false) });
        r.blocks(20);
        assert!(!r.engine.capture.active, "nothing armed");
        r.send(Command::SetCapture { audio: false, punch: None });
        r.send(Command::SetInsertInput { index: 2, route: mono_route(0, true, false) });
        r.blocks(20);
        assert!(!r.engine.capture.active, "audio recording off");
        r.send(Command::SetCapture { audio: true, punch: None });
        r.render(256);
        assert!(r.engine.capture.recording());
        r.send(Command::SetRecordArmed(false));
        r.render(256);
        assert!(!r.engine.capture.recording(), "record off: tail");
    }

    #[test]
    fn arming_another_input_starts_a_new_capture() {
        let mut r = song_rig("rearm", Song::default(), false);
        r.render(256);
        r.send(Command::Play);
        r.blocks(10);
        r.send(Command::SetInsertInput { index: 5, route: mono_route(0, true, false) });
        r.blocks(10);
        r.send(Command::Stop);
        r.blocks(200);
        let done = r.finished();
        assert_eq!(done.len(), 2);
        assert_eq!(done[0].files.len(), 2);
        assert_eq!(done[1].files.len(), 3);
        let a = regions(&done[0]);
        let b = regions(&done[1]);
        assert!((a[0].3 - 10.0 * 256.0 * TPF).abs() < 1e-6);
        assert_eq!(b[0].1, a[0].3, "the new capture goes on where the old one stopped");
    }

    #[test]
    fn closing_the_input_ends_the_capture() {
        let mut r = song_rig("close", Song::default(), false);
        r.render(256);
        r.send(Command::Play);
        r.blocks(10);
        r.send(Command::SetInput(None));
        r.render(256);
        assert!(!r.engine.capture.active);
        assert!(r.engine.input.port.is_none());
        let s = r.finished().remove(0);
        assert_eq!(regions(&s).len(), 1);
        assert_eq!(s.frames, 10 * 256);
    }
}
