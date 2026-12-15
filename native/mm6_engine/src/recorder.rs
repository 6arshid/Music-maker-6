//! Audio recording, writer side: turns the stream the engine captures into
//! WAV files (32-bit float) and reports finished takes.
//!
//! While it captures, the engine pushes every frame (only the input
//! channels the armed inserts use) into one lock-free ring and events into
//! a second one. Events carry stream frame positions, so the writer places
//! them exactly however its reads of the two rings interleave.
//!
//! One capture is one continuous file per armed insert, from the moment
//! playback (with recording on) starts until shortly after it stops. The
//! parts of it that belong on the timeline (each loop pass, cut to the
//! punch range) arrive as regions; the UI turns every region into a clip.

use std::fs::{self, File};
use std::io::BufWriter;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use rtrb::Consumer;

/// Input channels one capture carries.
pub const MAX_CAP_CH: usize = 16;
/// Armed inserts one capture records.
pub const MAX_CAP_ROUTES: usize = 16;
/// `CapRoute::right` of a mono route.
pub const MONO: u8 = u8::MAX;
/// Seconds of captured audio the ring holds while the writer catches up
/// (a slow disk), per channel.
pub const CAPTURE_RING_SECONDS: usize = 8;
/// Event ring size; a capture produces a few events per loop pass.
pub const EVENT_CAPACITY: usize = 1024;

/// Header rewrite interval (frames), so a crash leaves a readable file.
const FLUSH_FRAMES: u64 = 96_000;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CapRoute {
    pub insert: u8,
    /// Device input channels (0-based); `right == MONO` records mono.
    pub left: u8,
    pub right: u8,
}

impl CapRoute {
    pub const EMPTY: CapRoute = CapRoute { insert: 0, left: 0, right: MONO };
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum CaptureEvent {
    /// A capture begins; every frame that follows carries the device
    /// channels `channels[..n_ch]`, in that order.
    Start { routes: [CapRoute; MAX_CAP_ROUTES], n_routes: u8, channels: [u8; MAX_CAP_CH], n_ch: u8, sample_rate: u32 },
    /// A part of the stream that belongs on the timeline: stream frame
    /// `frame_start` was rendered at tick `tick_start`, and so on.
    Region { frame_start: f64, tick_start: f64, frame_end: f64, tick_end: f64 },
    /// `frames` frames at stream position `at` were lost (the ring was
    /// full): the writer writes silence there so the timeline holds.
    Gap { at: u64, frames: u64 },
    /// The capture ended after `frames` stream frames. `latency` is the
    /// measured round trip in seconds (negative = unknown).
    End { frames: u64, latency: f32 },
}

/// A timeline part of a finished capture (see [`CaptureEvent::Region`]).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Region {
    pub frame_start: f64,
    pub tick_start: f64,
    pub frame_end: f64,
    pub tick_end: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct RecordedFile {
    pub insert: u32,
    pub path: String,
    pub channels: u16,
}

#[derive(Clone, Debug, PartialEq)]
pub struct FinishedSession {
    pub files: Vec<RecordedFile>,
    pub regions: Vec<Region>,
    pub sample_rate: u32,
    /// Stream length in frames.
    pub frames: u64,
    /// Measured round trip in seconds; negative = unknown.
    pub latency: f32,
    /// Frames lost to a full ring (written as silence).
    pub lost_frames: u64,
    pub error: Option<String>,
}

#[derive(Clone, Debug, Default)]
pub struct RecorderConfig {
    /// Folder new takes go to (created when needed).
    pub folder: PathBuf,
    /// File name start, e.g. the project name.
    pub prefix: String,
}

/// Shared between the controller and every writer thread.
#[derive(Default)]
pub struct RecorderShared {
    config: Mutex<RecorderConfig>,
    finished: Mutex<Vec<FinishedSession>>,
}

impl RecorderShared {
    pub fn configure(&self, config: RecorderConfig) {
        *self.config.lock().unwrap_or_else(|p| p.into_inner()) = config;
    }

    pub fn config(&self) -> RecorderConfig {
        self.config.lock().unwrap_or_else(|p| p.into_inner()).clone()
    }

    /// Takes every finished capture since the last call.
    pub fn take_finished(&self) -> Vec<FinishedSession> {
        std::mem::take(&mut *self.finished.lock().unwrap_or_else(|p| p.into_inner()))
    }

    pub fn finished_count(&self) -> usize {
        self.finished.lock().unwrap_or_else(|p| p.into_inner()).len()
    }

    fn publish(&self, s: FinishedSession) {
        self.finished.lock().unwrap_or_else(|p| p.into_inner()).push(s);
    }
}

type Wav = hound::WavWriter<BufWriter<File>>;

struct Out {
    insert: u8,
    /// Positions of the left / right channel in a stream frame.
    left: usize,
    right: Option<usize>,
    path: PathBuf,
    wav: Option<Wav>,
}

struct Session {
    sample_rate: u32,
    /// Samples per stream frame.
    width: usize,
    outs: Vec<Out>,
    regions: Vec<Region>,
    /// Stream frames handled (written or filled with silence).
    done: u64,
    lost: u64,
    since_flush: u64,
    error: Option<String>,
}

impl Session {
    fn fail(&mut self, e: impl std::fmt::Display) {
        if self.error.is_none() {
            self.error = Some(e.to_string());
        }
        // Stop writing; the files written so far are finalized at the end.
        for o in &mut self.outs {
            if let Some(w) = o.wav.take() {
                let _ = w.finalize();
            }
        }
    }

    /// Writes one frame given as a sample accessor.
    fn write_frame(&mut self, at: impl Fn(usize) -> f32) {
        let mut failed = None;
        for o in &mut self.outs {
            let Some(w) = o.wav.as_mut() else { continue };
            let l = at(o.left);
            let r = o.right.map(&at);
            let res = w.write_sample(l).and_then(|_| match r {
                Some(r) => w.write_sample(r),
                None => Ok(()),
            });
            if let Err(e) = res {
                failed = Some(e);
                break;
            }
        }
        if let Some(e) = failed {
            self.fail(e);
        }
        self.done += 1;
        self.since_flush += 1;
    }

    fn flush_if_due(&mut self) {
        if self.since_flush < FLUSH_FRAMES {
            return;
        }
        self.since_flush = 0;
        let mut failed = None;
        for o in &mut self.outs {
            if let Some(w) = o.wav.as_mut() {
                if let Err(e) = w.flush() {
                    failed = Some(e);
                }
            }
        }
        if let Some(e) = failed {
            self.fail(e);
        }
    }
}

/// The writer state machine; [`spawn_writer`] runs it on its own thread.
pub struct Writer {
    data: Consumer<f32>,
    events: Consumer<CaptureEvent>,
    shared: Arc<RecorderShared>,
    session: Option<Session>,
}

impl Writer {
    pub fn new(data: Consumer<f32>, events: Consumer<CaptureEvent>, shared: Arc<RecorderShared>) -> Self {
        Self { data, events, shared, session: None }
    }

    /// Handles everything the engine has pushed. Returns false once the
    /// engine side is gone and nothing is left to do.
    pub fn step(&mut self) -> bool {
        // Data visible now was pushed after every event it depends on, so
        // it may be written once the events below are handled.
        let mut budget = self.data.slots();
        while let Ok(ev) = self.events.pop() {
            match ev {
                CaptureEvent::Start { routes, n_routes, channels, n_ch, sample_rate } => {
                    // A capture that never ended (should not happen) ends here.
                    self.finish(-1.0);
                    let routes = &routes[..(n_routes as usize).min(MAX_CAP_ROUTES)];
                    let channels = &channels[..(n_ch as usize).min(MAX_CAP_CH)];
                    self.start(routes, channels, sample_rate);
                }
                CaptureEvent::Region { frame_start, tick_start, frame_end, tick_end } => {
                    if let Some(s) = self.session.as_mut() {
                        s.regions.push(Region { frame_start, tick_start, frame_end, tick_end });
                    }
                }
                CaptureEvent::Gap { at, frames } => {
                    self.write_until(at, &mut budget);
                    if let Some(s) = self.session.as_mut() {
                        for _ in 0..frames {
                            s.write_frame(|_| 0.0);
                        }
                        s.lost += frames;
                    }
                }
                CaptureEvent::End { frames, latency } => {
                    self.write_until(frames, &mut budget);
                    self.finish(latency);
                }
            }
        }
        self.write_budget(&mut budget);
        if let Some(s) = self.session.as_mut() {
            s.flush_if_due();
        }
        if self.events.is_abandoned() && self.events.is_empty() {
            // The engine (or the input) went away mid-capture: keep what
            // arrived.
            let mut rest = self.data.slots();
            self.write_budget(&mut rest);
            self.finish(-1.0);
            return false;
        }
        true
    }

    fn start(&mut self, routes: &[CapRoute], channels: &[u8], sample_rate: u32) {
        let config = self.shared.config();
        let mut s = Session {
            sample_rate,
            width: channels.len().max(1),
            outs: Vec::new(),
            regions: Vec::new(),
            done: 0,
            lost: 0,
            since_flush: 0,
            error: None,
        };
        let pos = |ch: u8| channels.iter().position(|&c| c == ch);
        let mut paths = take_paths(&config, routes);
        if let Err(e) = fs::create_dir_all(&config.folder) {
            s.error = Some(format!("{}: {e}", config.folder.display()));
        }
        for (r, path) in routes.iter().zip(paths.drain(..)) {
            let Some(left) = pos(r.left) else { continue };
            let right = if r.right == MONO { None } else { pos(r.right) };
            let spec = hound::WavSpec {
                channels: if right.is_some() { 2 } else { 1 },
                sample_rate,
                bits_per_sample: 32,
                sample_format: hound::SampleFormat::Float,
            };
            let wav = if s.error.is_none() {
                match hound::WavWriter::create(&path, spec) {
                    Ok(w) => Some(w),
                    Err(e) => {
                        s.error = Some(format!("{}: {e}", path.display()));
                        None
                    }
                }
            } else {
                None
            };
            s.outs.push(Out { insert: r.insert, left, right, path, wav });
        }
        self.session = Some(s);
    }

    /// Writes stream frames until `frames` are done. Their data is in the
    /// ring (the event that names the position was pushed after it).
    fn write_until(&mut self, frames: u64, budget: &mut usize) {
        let Some(s) = self.session.as_ref() else { return };
        let want = frames.saturating_sub(s.done) as usize * s.width;
        let avail = self.data.slots();
        let n = want.min(avail);
        self.write_samples(n);
        *budget = budget.saturating_sub(n);
    }

    /// Writes the whole frames among the first `budget` samples.
    fn write_budget(&mut self, budget: &mut usize) {
        let Some(s) = self.session.as_ref() else {
            // Data without a capture cannot be placed; drop it.
            if let Ok(chunk) = self.data.read_chunk(*budget) {
                chunk.commit_all();
            }
            *budget = 0;
            return;
        };
        let n = *budget / s.width * s.width;
        self.write_samples(n);
        *budget -= n;
    }

    fn write_samples(&mut self, n: usize) {
        if n == 0 {
            return;
        }
        let Some(s) = self.session.as_mut() else { return };
        let Ok(chunk) = self.data.read_chunk(n) else { return };
        {
            let (a, b) = chunk.as_slices();
            let at = |i: usize| if i < a.len() { a[i] } else { b[i - a.len()] };
            let w = s.width;
            for f in 0..n / w {
                let base = f * w;
                s.write_frame(|c| at(base + c));
            }
        }
        chunk.commit_all();
    }

    fn finish(&mut self, latency: f32) {
        let Some(mut s) = self.session.take() else { return };
        let mut files = Vec::new();
        for o in s.outs.drain(..) {
            let channels = if o.right.is_some() { 2 } else { 1 };
            if let Some(w) = o.wav {
                if let Err(e) = w.finalize() {
                    s.error.get_or_insert_with(|| e.to_string());
                    continue;
                }
                files.push(RecordedFile { insert: o.insert as u32, path: o.path.display().to_string(), channels });
            } else if s.error.is_some() && o.path.exists() {
                // Written until a failure: keep what is there.
                files.push(RecordedFile { insert: o.insert as u32, path: o.path.display().to_string(), channels });
            }
        }
        self.shared.publish(FinishedSession {
            files,
            regions: s.regions,
            sample_rate: s.sample_rate,
            frames: s.done,
            latency,
            lost_frames: s.lost,
            error: s.error,
        });
    }
}

/// Free file names `<prefix> - Take NNN - Insert II.wav`, one take number
/// shared by every armed insert.
fn take_paths(config: &RecorderConfig, routes: &[CapRoute]) -> Vec<PathBuf> {
    let prefix = sanitize(&config.prefix);
    let name = |take: u32, insert: u8| format!("{prefix} - Take {take:03} - Insert {insert:02}.wav");
    let taken = |take: u32| routes.iter().any(|r| config.folder.join(name(take, r.insert)).exists());
    let mut take = 1;
    while taken(take) && take < 100_000 {
        take += 1;
    }
    routes.iter().map(|r| config.folder.join(name(take, r.insert))).collect()
}

fn sanitize(prefix: &str) -> String {
    let s: String = prefix
        .chars()
        .map(|c| if c.is_control() || r#"<>:"/\|?*"#.contains(c) { '_' } else { c })
        .collect();
    let s = s.trim().trim_end_matches('.').to_string();
    if s.is_empty() {
        "Recording".to_string()
    } else {
        s
    }
}

/// Runs a [`Writer`] until the engine side of its rings is gone.
pub fn spawn_writer(data: Consumer<f32>, events: Consumer<CaptureEvent>, shared: Arc<RecorderShared>) {
    let mut w = Writer::new(data, events, shared);
    let spawned = thread::Builder::new().name("mm6-recorder".into()).spawn(move || {
        while w.step() {
            thread::sleep(Duration::from_millis(10));
        }
    });
    if let Err(e) = spawned {
        // Without the thread nothing is written; the capture still runs.
        eprintln!("mm6: recorder thread: {e}");
    }
}

/// Reads a finished take back (tests and checks).
pub fn read_wav(path: &Path) -> anyhow::Result<(hound::WavSpec, Vec<f32>)> {
    let mut r = hound::WavReader::open(path)?;
    let spec = r.spec();
    let samples = r.samples::<f32>().collect::<Result<Vec<_>, _>>()?;
    Ok((spec, samples))
}

#[cfg(test)]
mod tests {
    use super::*;
    use rtrb::{Producer, RingBuffer};

    struct Rig {
        data: Producer<f32>,
        events: Producer<CaptureEvent>,
        writer: Writer,
        shared: Arc<RecorderShared>,
        dir: PathBuf,
    }

    fn rig(name: &str) -> Rig {
        let dir = std::env::temp_dir().join(format!("mm6-rec-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let shared = Arc::new(RecorderShared::default());
        shared.configure(RecorderConfig { folder: dir.clone(), prefix: "Song: 1".into() });
        let (data, dc) = RingBuffer::new(4096);
        let (events, ec) = RingBuffer::new(64);
        let writer = Writer::new(dc, ec, shared.clone());
        Rig { data, events, writer, shared, dir }
    }

    fn start(routes: &[CapRoute], channels: &[u8]) -> CaptureEvent {
        let mut r = [CapRoute::EMPTY; MAX_CAP_ROUTES];
        r[..routes.len()].copy_from_slice(routes);
        let mut c = [0u8; MAX_CAP_CH];
        c[..channels.len()].copy_from_slice(channels);
        CaptureEvent::Start { routes: r, n_routes: routes.len() as u8, channels: c, n_ch: channels.len() as u8, sample_rate: 48_000 }
    }

    fn push(p: &mut Producer<f32>, samples: &[f32]) {
        for &s in samples {
            p.push(s).unwrap();
        }
    }

    #[test]
    fn writes_mono_and_stereo_takes_with_regions() {
        let mut r = rig("basic");
        let routes = [
            CapRoute { insert: 3, left: 1, right: MONO },
            CapRoute { insert: 4, left: 0, right: 1 },
        ];
        r.events.push(start(&routes, &[0, 1])).unwrap();
        // Frames carry channels [0, 1].
        push(&mut r.data, &[0.1, 0.2, 0.3, 0.4]);
        r.events.push(CaptureEvent::Region { frame_start: 0.5, tick_start: 960.0, frame_end: 3.0, tick_end: 1200.0 }).unwrap();
        // The writer may run between pushes: nothing is lost or misplaced.
        assert!(r.writer.step());
        push(&mut r.data, &[0.5, 0.6]);
        r.events.push(CaptureEvent::End { frames: 3, latency: 0.012 }).unwrap();
        assert!(r.writer.step());
        let done = r.shared.take_finished();
        assert_eq!(done.len(), 1);
        let s = &done[0];
        assert_eq!(s.frames, 3);
        assert_eq!(s.latency, 0.012);
        assert_eq!(s.error, None);
        assert_eq!(s.regions, vec![Region { frame_start: 0.5, tick_start: 960.0, frame_end: 3.0, tick_end: 1200.0 }]);
        assert_eq!(s.files.len(), 2);
        assert!(s.files[0].path.ends_with("Song_ 1 - Take 001 - Insert 03.wav"), "{}", s.files[0].path);
        let (spec, mono) = read_wav(Path::new(&s.files[0].path)).unwrap();
        assert_eq!((spec.channels, spec.sample_rate, spec.bits_per_sample), (1, 48_000, 32));
        assert_eq!(mono, vec![0.2, 0.4, 0.6]);
        let (spec, stereo) = read_wav(Path::new(&s.files[1].path)).unwrap();
        assert_eq!(spec.channels, 2);
        assert_eq!(stereo, vec![0.1, 0.2, 0.3, 0.4, 0.5, 0.6]);
        let _ = fs::remove_dir_all(&r.dir);
    }

    #[test]
    fn data_of_the_next_capture_waits_for_its_start() {
        let mut r = rig("order");
        let route = [CapRoute { insert: 2, left: 0, right: MONO }];
        r.events.push(start(&route, &[0])).unwrap();
        push(&mut r.data, &[1.0, 2.0]);
        r.events.push(CaptureEvent::End { frames: 2, latency: -1.0 }).unwrap();
        // Second capture: its data is in the ring together with the end of
        // the first; the writer must split them by position.
        r.events.push(start(&route, &[0])).unwrap();
        push(&mut r.data, &[3.0, 4.0, 5.0]);
        r.events.push(CaptureEvent::End { frames: 3, latency: -1.0 }).unwrap();
        assert!(r.writer.step());
        let done = r.shared.take_finished();
        assert_eq!(done.len(), 2);
        assert!(done[0].files[0].path.contains("Take 001"));
        assert!(done[1].files[0].path.contains("Take 002"), "next free take number");
        assert_eq!(read_wav(Path::new(&done[0].files[0].path)).unwrap().1, vec![1.0, 2.0]);
        assert_eq!(read_wav(Path::new(&done[1].files[0].path)).unwrap().1, vec![3.0, 4.0, 5.0]);
        let _ = fs::remove_dir_all(&r.dir);
    }

    #[test]
    fn gaps_become_silence_in_place() {
        let mut r = rig("gap");
        r.events.push(start(&[CapRoute { insert: 1, left: 0, right: MONO }], &[0])).unwrap();
        push(&mut r.data, &[1.0, 2.0]);
        r.events.push(CaptureEvent::Gap { at: 2, frames: 2 }).unwrap();
        push(&mut r.data, &[3.0]);
        r.events.push(CaptureEvent::End { frames: 5, latency: -1.0 }).unwrap();
        assert!(r.writer.step());
        let s = r.shared.take_finished().remove(0);
        assert_eq!(s.lost_frames, 2);
        assert_eq!(s.frames, 5);
        assert_eq!(read_wav(Path::new(&s.files[0].path)).unwrap().1, vec![1.0, 2.0, 0.0, 0.0, 3.0]);
        let _ = fs::remove_dir_all(&r.dir);
    }

    #[test]
    fn engine_gone_mid_capture_keeps_the_audio() {
        let mut r = rig("gone");
        r.events.push(start(&[CapRoute { insert: 1, left: 0, right: MONO }], &[0])).unwrap();
        push(&mut r.data, &[0.25, 0.5]);
        drop(r.events);
        drop(r.data);
        assert!(!r.writer.step(), "the writer stops");
        let s = r.shared.take_finished().remove(0);
        assert_eq!(s.latency, -1.0);
        assert_eq!(read_wav(Path::new(&s.files[0].path)).unwrap().1, vec![0.25, 0.5]);
        let _ = fs::remove_dir_all(&r.dir);
    }

    #[test]
    fn unwritable_folder_reports_an_error() {
        let mut r = rig("bad");
        // A file where the folder should be.
        fs::create_dir_all(r.dir.parent().unwrap()).unwrap();
        fs::write(&r.dir, b"x").unwrap();
        r.events.push(start(&[CapRoute { insert: 1, left: 0, right: MONO }], &[0])).unwrap();
        push(&mut r.data, &[1.0]);
        r.events.push(CaptureEvent::End { frames: 1, latency: -1.0 }).unwrap();
        assert!(r.writer.step());
        let s = r.shared.take_finished().remove(0);
        assert!(s.error.is_some());
        assert!(s.files.is_empty());
        assert_eq!(r.data.slots(), 4096, "the data was consumed anyway");
        let _ = fs::remove_file(&r.dir);
    }

    #[test]
    fn prefix_is_made_file_safe() {
        assert_eq!(sanitize("a/b:c*?"), "a_b_c__");
        assert_eq!(sanitize("  .. "), "Recording");
        assert_eq!(sanitize("آهنگ من"), "آهنگ من");
    }
}
