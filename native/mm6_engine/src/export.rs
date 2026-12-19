//! Audio export: renders the song (or the current pattern) offline with
//! an engine of its own, then writes WAV (16 / 24-bit, 32-bit float),
//! FLAC (16 / 24-bit, our own encoder) and MP3 (through ffmpeg, when it is
//! installed). Options: one file per mixer insert (stems), normalization,
//! and the release / effect tail after the end.
//!
//! Rendering goes to raw temporary files first, so normalization knows the
//! peak before anything is written; then each output is encoded to every
//! format in one pass over its temporary file. Runs on its own thread;
//! the UI polls [`status`].

use std::collections::HashMap;
use std::fmt;
use crate::vfs::{self as fs, File};
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command as Proc, Stdio};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

use crate::controller::{build_sf2_runtimes, MixerMirror};
use crate::engine::{Command, Engine, TransportSnapshot, BLOCK};
use crate::flac::FlacWriter;
use crate::fx::{self, FxUnit};
use crate::instruments::Instrument;
use crate::mixer::MixerInit;
use crate::plugins::{PluginHost, PluginKey, PluginRef, PluginRuntime};
use crate::song::{Song, NUM_INSERTS};
use crate::telemetry::Telemetry;
use crate::PPQ;

/// Below this (−100 dBFS) the tail counts as silent.
const SILENCE: f32 = 1e-5;
/// Silence that ends the tail, and the longest tail.
const SILENCE_SECS: f64 = 2.0;
const MAX_TAIL_SECS: f64 = 30.0;
/// Normalization targets: −0.1 dBFS, and −1 dBFS for MP3 (decoded MP3
/// overshoots its source).
const TARGET: f32 = 0.988_553;
const TARGET_MP3: f32 = 0.891_251;
/// Frames per read while encoding.
const CHUNK: usize = 16_384;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    Wav16,
    Wav24,
    Wav32f,
    Flac16,
    Flac24,
    Mp3,
}

impl Format {
    pub fn extension(self) -> &'static str {
        match self {
            Format::Wav16 | Format::Wav24 | Format::Wav32f => "wav",
            Format::Flac16 | Format::Flac24 => "flac",
            Format::Mp3 => "mp3",
        }
    }

    fn target(self) -> f32 {
        if self == Format::Mp3 {
            TARGET_MP3
        } else {
            TARGET
        }
    }
}

#[derive(Clone, Debug)]
pub struct Job {
    pub sample_rate: u32,
    pub song_mode: bool,
    /// Song mode: the range in ticks; `end ≤ start` plays to the song end.
    pub start: f64,
    pub end: f64,
    /// Pattern mode: loops of the current pattern.
    pub loops: u32,
    pub tail: bool,
    pub normalize: bool,
    pub formats: Vec<Format>,
    pub mp3_kbps: u32,
    pub ffmpeg: Option<PathBuf>,
    /// The mix, as a path without extension (None: stems only).
    pub mix: Option<PathBuf>,
    /// (insert, path without extension).
    pub stems: Vec<(usize, PathBuf)>,
    pub title: String,
}

/// What the export plays: copies taken from the controller.
pub struct Source {
    pub song: Song,
    pub mixer: MixerMirror,
    pub tempo: f64,
    pub numerator: u32,
    pub denominator: u32,
    /// Makes the export's own copies of the plugins (None: they are left
    /// out).
    pub plugins: Option<Arc<PluginHost>>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Phase {
    #[default]
    Idle,
    Rendering,
    Tail,
    Encoding,
    Done,
    Failed,
    Cancelled,
}

#[derive(Clone, Debug, Default)]
pub struct Report {
    pub files: Vec<PathBuf>,
    pub seconds: f64,
    /// Peak of the loudest output after the gain, dBFS.
    pub peak_db: f32,
    /// Gain applied by normalization, dB.
    pub gain_db: f32,
    /// An integer or MP3 output went over full scale (clipped).
    pub clipped: bool,
    /// Nothing audible was rendered.
    pub silent: bool,
    /// Plugins that could not take part.
    pub skipped: Vec<String>,
}

#[derive(Debug)]
pub enum ExportError {
    Cancelled,
    Failed(String),
}

impl fmt::Display for ExportError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ExportError::Cancelled => write!(f, "cancelled"),
            ExportError::Failed(m) => write!(f, "{m}"),
        }
    }
}

impl From<io::Error> for ExportError {
    fn from(e: io::Error) -> Self {
        ExportError::Failed(e.to_string())
    }
}

impl From<hound::Error> for ExportError {
    fn from(e: hound::Error) -> Self {
        ExportError::Failed(e.to_string())
    }
}

fn fail<T>(msg: impl Into<String>) -> Result<T, ExportError> {
    Err(ExportError::Failed(msg.into()))
}

/// Progress and cancellation, shared with whoever watches the export.
#[derive(Default)]
pub struct Control {
    cancel: AtomicBool,
    state: Mutex<(Phase, f64)>,
}

impl Control {
    pub fn cancel(&self) {
        self.cancel.store(true, Ordering::Relaxed);
    }

    fn cancelled(&self) -> bool {
        self.cancel.load(Ordering::Relaxed)
    }

    fn set(&self, phase: Phase, progress: f64) {
        *self.state.lock().unwrap_or_else(|p| p.into_inner()) = (phase, progress.clamp(0.0, 1.0));
    }

    /// Phase and overall progress 0..1.
    pub fn progress(&self) -> (Phase, f64) {
        *self.state.lock().unwrap_or_else(|p| p.into_inner())
    }
}

/// Runs a whole export on the calling thread. Files it wrote are deleted
/// again when it fails or is cancelled.
pub fn run(job: &Job, source: Source, ctl: &Control) -> Result<Report, ExportError> {
    validate(job)?;
    let tmp = TempDir::new()?;
    let rendered = render(job, source, ctl, &tmp.0)?;
    let mut written = Vec::new();
    let result = encode(job, &rendered, ctl, &mut written);
    if result.is_err() {
        for f in &written {
            let _ = fs::remove_file(f);
        }
    }
    result
}

fn validate(job: &Job) -> Result<(), ExportError> {
    if !(8_000..=192_000).contains(&job.sample_rate) {
        return fail("unsupported sample rate");
    }
    if job.formats.is_empty() {
        return fail("no format chosen");
    }
    for (i, f) in job.formats.iter().enumerate() {
        if job.formats[..i].iter().any(|g| g.extension() == f.extension()) {
            return fail("two formats share one file extension");
        }
    }
    if job.mix.is_none() && job.stems.is_empty() {
        return fail("nothing to write");
    }
    if job.stems.iter().any(|(b, _)| *b == 0 || *b >= NUM_INSERTS) {
        return fail("stems come from inserts 1–32");
    }
    if job.formats.contains(&Format::Mp3) && job.ffmpeg.is_none() {
        return fail("MP3 needs ffmpeg");
    }
    Ok(())
}

/// One output (the mix or a stem) while rendering.
struct Out {
    insert: Option<usize>,
    dest: PathBuf,
    tmp: PathBuf,
    w: BufWriter<File>,
    peak: f32,
    /// Frames its signal comes late; they are left out.
    skip: u64,
}

struct Rendered {
    /// (destination without extension, temporary file).
    outputs: Vec<(PathBuf, PathBuf)>,
    peak: f32,
    frames: u64,
    skipped: Vec<String>,
}

/// The export's copy of a plugin, or its name in `skipped`.
fn offline(host: Option<&PluginHost>, key: PluginKey, p: &PluginRef, sr: u32, skipped: &mut Vec<String>) -> Option<Box<PluginRuntime>> {
    let made = host.and_then(|h| h.offline(key, p.clone(), sr).ok());
    if made.is_none() {
        let known = host.and_then(|h| h.views().into_iter().find(|v| v.key == key)).map(|v| v.name).filter(|n| !n.is_empty());
        let name = known.unwrap_or_else(|| p.id.clone());
        if !skipped.contains(&name) {
            skipped.push(name);
        }
    }
    made
}

/// The mixer with its plugins in their places.
fn mixer_with_plugins(mixer: &MixerMirror, host: Option<&PluginHost>, sr: u32, skipped: &mut Vec<String>) -> MixerInit {
    let mut init = mixer.init(sr);
    let mut lag = HashMap::new();
    for (b, slots) in mixer.slots.iter().enumerate() {
        for (s, m) in slots.iter().enumerate() {
            let Some(m) = m else { continue };
            let Some(p) = &m.plugin else { continue };
            if let Some(rt) = offline(host, PluginKey::effect(m.id), p, sr, skipped) {
                lag.insert(m.id, (rt.latency as usize).min(fx::MAX_LATENCY));
                init.units.push((b, s, Box::new(FxUnit::plugin(m.id, rt, m.enabled, m.mix, sr as f32, m.tap.clone()))));
            }
        }
    }
    init.compensation = mixer.compensation(|id| lag.get(&id).copied().unwrap_or(0));
    init
}

fn render(job: &Job, source: Source, ctl: &Control, tmp: &Path) -> Result<Rendered, ExportError> {
    ctl.set(Phase::Rendering, 0.0);
    let sr = job.sample_rate;
    let Source { mut song, mixer, tempo, numerator, denominator, plugins } = source;
    // A control the user holds must not freeze its automation here.
    for lane in song.arrangement.lanes.iter_mut() {
        lane.touched = false;
    }
    build_sf2_runtimes(&mut song, sr, &[]);
    let mut skipped = Vec::new();
    for ch in song.channels.iter_mut() {
        if let Instrument::Plugin(inst) = &mut ch.instrument {
            inst.runtime = offline(plugins.as_deref(), PluginKey::channel(ch.id), &inst.plugin, sr, &mut skipped);
            inst.serial = inst.runtime.as_ref().map_or(0, |r| r.serial);
        }
    }
    let mixer = mixer_with_plugins(&mixer, plugins.as_deref(), sr, &mut skipped);
    if ctl.cancelled() {
        return Err(ExportError::Cancelled);
    }
    let pattern_len = song.patterns.get(song.current_pattern).map_or(0, |p| p.length) as f64;
    let tempo = if tempo.is_finite() { tempo.clamp(10.0, 999.0) } else { 120.0 };
    let start = if job.song_mode { job.start.max(0.0) } else { 0.0 };
    let t = TransportSnapshot {
        playing: false,
        position: start,
        tempo,
        numerator: numerator.max(1),
        denominator: denominator.max(1),
        song_mode: job.song_mode,
        looping: false,
        metronome: false,
        count_in: false,
        record_armed: false,
    };
    let (mut tx, rx) = rtrb::RingBuffer::new(4);
    let (gtx, mut grx) = rtrb::RingBuffer::new(65_536);
    let mut engine = Engine::new(sr, Box::new(song), t, rx, gtx, Arc::new(Telemetry::default()), None, None, mixer);
    let expected_ticks = if job.song_mode {
        let end = if job.end > start { job.end } else { engine.song_end() };
        if end <= start {
            return fail("the playlist is empty");
        }
        engine.set_bounce(end, 1);
        end - start
    } else {
        let loops = job.loops.max(1);
        engine.set_bounce(0.0, loops);
        pattern_len * loops as f64
    };
    let stems: Vec<usize> = job.stems.iter().map(|(b, _)| *b).collect();
    if !stems.is_empty() {
        engine.mixer_mut().set_stem_taps(&stems);
    }
    let _ = tx.push(Command::Play);

    let mut outs = Vec::new();
    let targets = job.mix.iter().map(|p| (None, p)).chain(job.stems.iter().map(|(b, p)| (Some(*b), p)));
    for (i, (insert, dest)) in targets.enumerate() {
        let path = tmp.join(format!("{i}.f32"));
        let w = BufWriter::with_capacity(1 << 20, File::create(&path)?);
        let skip = engine.mixer().output_latency(insert.unwrap_or(0)) as u64;
        outs.push(Out { insert, dest: dest.clone(), tmp: path, w, peak: 0.0, skip });
    }
    // The whole export lasts until the latest output is complete.
    let lead = outs.iter().map(|o| o.skip).max().unwrap_or(0);

    let ticks_per_frame = tempo * PPQ as f64 / 60.0 / sr as f64;
    let expected = (expected_ticks / ticks_per_frame).max(1.0);
    let silence = (SILENCE_SECS * sr as f64) as u64;
    let max_tail = (MAX_TAIL_SECS * sr as f64) as u64;
    // Far beyond any tempo automation: the range must have ended by then.
    let cap = (expected * 8.0) as u64 + 600 * sr as u64;
    let mut block = vec![0.0f32; BLOCK * 2];
    let mut inter = vec![0.0f32; BLOCK * 2];
    let mut bytes = Vec::with_capacity(BLOCK * 8);
    let mut rendered = 0u64;
    let mut end_at: Option<u64> = None;
    let mut last_loud = 0u64;
    loop {
        if ctl.cancelled() {
            return Err(ExportError::Cancelled);
        }
        engine.process(&mut block, 2);
        while grx.pop().is_ok() {}
        if end_at.is_none() {
            if let Some(f) = engine.range_end_frame() {
                // The play position accumulates rounding: a hair past a
                // whole frame is that frame.
                let f = f.max(0.0);
                let f = if (f - f.round()).abs() < 1e-3 { f.round() } else { f.ceil() };
                end_at = Some(rendered + (f as u64).min(BLOCK as u64));
            }
        }
        for out in outs.iter_mut() {
            // Frames of this block before the output begins, and those
            // before the range ends.
            let first = out.skip.saturating_sub(rendered).min(BLOCK as u64) as usize;
            let since_end = |e: u64| (e + out.skip).saturating_sub(rendered).min(BLOCK as u64) as usize;
            // Frames that count for the peak: without a tail, none after
            // the end.
            let keep = match end_at {
                Some(e) if !job.tail => since_end(e).max(first),
                _ => BLOCK,
            };
            let loud_from = end_at.map_or(BLOCK, since_end).max(first);
            let samples: &[f32] = match out.insert {
                None => &block,
                Some(b) => {
                    let (l, r) = engine.mixer().stem(b, BLOCK).expect("tapped insert");
                    for i in 0..BLOCK {
                        inter[2 * i] = l[i];
                        inter[2 * i + 1] = r[i];
                    }
                    &inter
                }
            };
            out.peak = samples[first * 2..keep * 2].iter().fold(out.peak, |a, x| a.max(x.abs()));
            if let Some(i) = (loud_from..BLOCK).rev().find(|&i| samples[2 * i].abs() > SILENCE || samples[2 * i + 1].abs() > SILENCE) {
                last_loud = last_loud.max(rendered + i as u64 + 1 - out.skip);
            }
            bytes.clear();
            for x in &samples[first * 2..] {
                bytes.extend_from_slice(&x.to_le_bytes());
            }
            out.w.write_all(&bytes)?;
        }
        rendered += BLOCK as u64;
        match end_at {
            None => {
                ctl.set(Phase::Rendering, 0.85 * rendered as f64 / expected);
                if rendered > cap {
                    return fail("the export did not reach its end");
                }
            }
            Some(e) if !job.tail => {
                if rendered >= e + lead {
                    break;
                }
            }
            Some(e) => {
                let quiet = last_loud.max(e);
                let done = rendered.saturating_sub(lead);
                ctl.set(Phase::Tail, 0.85 + 0.05 * done.saturating_sub(e) as f64 / max_tail as f64);
                if done.saturating_sub(quiet) >= silence || done.saturating_sub(e) >= max_tail {
                    break;
                }
            }
        }
    }
    let end = end_at.expect("loop ends after the range");
    let frames = if job.tail { last_loud.max(end).min(rendered - lead) } else { end };
    if frames == 0 {
        return fail("the range is empty");
    }
    let mut outputs = Vec::new();
    let mut peak = 0.0f32;
    for out in outs {
        let Out { dest, tmp, mut w, peak: p, .. } = out;
        w.flush()?;
        peak = peak.max(p);
        outputs.push((dest, tmp));
    }
    Ok(Rendered { outputs, peak, frames, skipped })
}

fn encode(job: &Job, r: &Rendered, ctl: &Control, written: &mut Vec<PathBuf>) -> Result<Report, ExportError> {
    ctl.set(Phase::Encoding, 0.9);
    let silent = r.peak < SILENCE;
    let gain = |f: Format| if job.normalize && !silent { f.target() / r.peak } else { 1.0 };
    let total = (r.frames * r.outputs.len() as u64).max(1);
    let mut done = 0u64;
    let mut clipped = false;
    let mut buf = vec![0.0f32; CHUNK * 2];
    let mut raw = vec![0u8; CHUNK * 8];
    for (dest, tmp) in &r.outputs {
        if let Some(dir) = dest.parent().filter(|d| !d.as_os_str().is_empty()) {
            fs::create_dir_all(dir)?;
        }
        let mut sinks = Vec::new();
        for &f in &job.formats {
            let path = with_extension(dest, f.extension());
            let sink = Sink::open(f, &path, job)?;
            written.push(path);
            sinks.push((sink, gain(f)));
        }
        let mut reader = BufReader::with_capacity(1 << 20, File::open(tmp)?);
        let mut left = r.frames;
        while left > 0 {
            if ctl.cancelled() {
                for (s, _) in sinks {
                    s.abort();
                }
                return Err(ExportError::Cancelled);
            }
            let n = (left as usize).min(CHUNK);
            reader.read_exact(&mut raw[..n * 8])?;
            for (i, x) in buf[..n * 2].iter_mut().enumerate() {
                *x = f32::from_le_bytes([raw[4 * i], raw[4 * i + 1], raw[4 * i + 2], raw[4 * i + 3]]);
            }
            for (s, g) in sinks.iter_mut() {
                clipped |= s.write(&buf[..n * 2], *g)?;
            }
            left -= n as u64;
            done += n as u64;
            ctl.set(Phase::Encoding, 0.9 + 0.1 * done as f64 / total as f64);
        }
        for (s, _) in sinks {
            s.finish()?;
        }
    }
    let main = job.formats.iter().copied().find(|f| *f != Format::Mp3).unwrap_or(Format::Mp3);
    let g = gain(main);
    Ok(Report {
        files: written.clone(),
        seconds: r.frames as f64 / job.sample_rate as f64,
        peak_db: to_db(r.peak * g),
        gain_db: to_db(g),
        clipped,
        silent,
        skipped: r.skipped.clone(),
    })
}

fn to_db(v: f32) -> f32 {
    if v > 0.0 {
        20.0 * v.log10()
    } else {
        -200.0
    }
}

/// `base` with `ext` appended (the base may contain dots).
fn with_extension(base: &Path, ext: &str) -> PathBuf {
    let mut s = base.as_os_str().to_owned();
    s.push(".");
    s.push(ext);
    PathBuf::from(s)
}

/// Triangular (TPDF) dither of ±1 LSB.
struct Dither(u64);

impl Dither {
    fn uniform(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 >> 40) as f32 / (1u64 << 24) as f32
    }

    fn next(&mut self) -> f32 {
        self.uniform() - self.uniform()
    }
}

/// Scales `x` to a `bits`-bit integer; returns it and whether `x` was
/// over full scale.
#[inline]
fn quantize(x: f32, bits: u32, dither: Option<&mut Dither>) -> (i32, bool) {
    let max = ((1i64 << (bits - 1)) - 1) as f32;
    let over = x.abs() > 1.0;
    let mut v = x * max;
    if let Some(d) = dither {
        v += d.next();
    }
    ((v.round().clamp(-max - 1.0, max)) as i32, over)
}

enum Sink {
    Wav {
        w: hound::WavWriter<BufWriter<File>>,
        bits: u32,
        dither: Option<Dither>,
    },
    WavFloat(hound::WavWriter<BufWriter<File>>),
    Flac {
        // Boxed: the encoder's state is large next to the other sinks.
        w: Box<FlacWriter<BufWriter<File>>>,
        bits: u32,
        dither: Option<Dither>,
        ints: Vec<i32>,
    },
    Mp3 {
        child: Child,
        stdin: Option<ChildStdin>,
        errors: Option<thread::JoinHandle<String>>,
        bytes: Vec<u8>,
    },
}

impl Sink {
    fn open(f: Format, path: &Path, job: &Job) -> Result<Self, ExportError> {
        let sr = job.sample_rate;
        let wav = |bits: u16, format: hound::SampleFormat| hound::WavSpec { channels: 2, sample_rate: sr, bits_per_sample: bits, sample_format: format };
        let seed = 0x9E37_79B9_7F4A_7C15u64 ^ path.as_os_str().len() as u64;
        Ok(match f {
            Format::Wav16 => Sink::Wav { w: wav_writer(path, wav(16, hound::SampleFormat::Int))?, bits: 16, dither: Some(Dither(seed)) },
            Format::Wav24 => Sink::Wav { w: wav_writer(path, wav(24, hound::SampleFormat::Int))?, bits: 24, dither: None },
            Format::Wav32f => Sink::WavFloat(wav_writer(path, wav(32, hound::SampleFormat::Float))?),
            Format::Flac16 | Format::Flac24 => {
                let bits = if f == Format::Flac16 { 16 } else { 24 };
                let file = BufWriter::with_capacity(1 << 20, File::create(path)?);
                let tags: Vec<(&str, &str)> = if job.title.is_empty() { Vec::new() } else { vec![("TITLE", job.title.as_str())] };
                let w = FlacWriter::new(file, sr, 2, bits, &tags)?;
                Sink::Flac { w: Box::new(w), bits, dither: (bits == 16).then_some(Dither(seed)), ints: Vec::with_capacity(CHUNK * 2) }
            }
            Format::Mp3 => {
                let Some(ffmpeg) = job.ffmpeg.as_ref() else { return fail("MP3 needs ffmpeg") };
                let mut cmd = Proc::new(ffmpeg);
                cmd.args(["-hide_banner", "-loglevel", "error", "-y", "-f", "f32le", "-ar"])
                    .arg(sr.to_string())
                    .args(["-ac", "2", "-i", "pipe:0", "-c:a", "libmp3lame", "-b:a"])
                    .arg(format!("{}k", job.mp3_kbps.clamp(64, 320)));
                if !job.title.is_empty() {
                    cmd.arg("-metadata").arg(format!("title={}", job.title));
                }
                cmd.arg(path).stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::piped());
                #[cfg(windows)]
                {
                    use std::os::windows::process::CommandExt;
                    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
                    cmd.creation_flags(CREATE_NO_WINDOW);
                }
                let mut child = cmd.spawn().map_err(|e| ExportError::Failed(format!("ffmpeg: {e}")))?;
                let stdin = child.stdin.take();
                let errors = child.stderr.take().map(|mut err| {
                    thread::spawn(move || {
                        let mut s = String::new();
                        let _ = err.read_to_string(&mut s);
                        s
                    })
                });
                Sink::Mp3 { child, stdin, errors, bytes: Vec::with_capacity(CHUNK * 8) }
            }
        })
    }

    /// Writes interleaved stereo scaled by `gain`; returns whether
    /// anything clipped.
    fn write(&mut self, x: &[f32], gain: f32) -> Result<bool, ExportError> {
        let mut over = false;
        match self {
            Sink::Wav { w, bits, dither } => {
                for &s in x {
                    let (v, o) = quantize(s * gain, *bits, dither.as_mut());
                    over |= o;
                    if *bits == 16 {
                        w.write_sample(v as i16)?;
                    } else {
                        w.write_sample(v)?;
                    }
                }
            }
            Sink::WavFloat(w) => {
                for &s in x {
                    w.write_sample(s * gain)?;
                }
            }
            Sink::Flac { w, bits, dither, ints } => {
                ints.clear();
                for &s in x {
                    let (v, o) = quantize(s * gain, *bits, dither.as_mut());
                    over |= o;
                    ints.push(v);
                }
                w.write(ints)?;
            }
            Sink::Mp3 { stdin, bytes, .. } => {
                bytes.clear();
                for &s in x {
                    let v = s * gain;
                    over |= v.abs() > 1.0;
                    bytes.extend_from_slice(&v.clamp(-1.0, 1.0).to_le_bytes());
                }
                if let Some(pipe) = stdin.as_mut() {
                    if let Err(e) = pipe.write_all(bytes) {
                        // ffmpeg quit: its message says why (see finish).
                        *stdin = None;
                        if e.kind() != io::ErrorKind::BrokenPipe {
                            return Err(e.into());
                        }
                    }
                }
            }
        }
        Ok(over)
    }

    fn finish(self) -> Result<(), ExportError> {
        match self {
            Sink::Wav { w, .. } | Sink::WavFloat(w) => w.finalize()?,
            Sink::Flac { w, .. } => {
                w.finish()?;
            }
            Sink::Mp3 { mut child, stdin, errors, .. } => {
                drop(stdin);
                let status = child.wait()?;
                let message = errors.and_then(|h| h.join().ok()).unwrap_or_default();
                if !status.success() {
                    let message = message.trim();
                    return fail(if message.is_empty() { format!("ffmpeg failed ({status})") } else { format!("ffmpeg: {message}") });
                }
            }
        }
        Ok(())
    }

    fn abort(self) {
        if let Sink::Mp3 { mut child, stdin, .. } = self {
            drop(stdin);
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

fn wav_writer(path: &Path, spec: hound::WavSpec) -> Result<hound::WavWriter<BufWriter<File>>, ExportError> {
    Ok(hound::WavWriter::new(BufWriter::new(File::create(path)?), spec)?)
}

/// A temporary folder removed with everything in it when dropped.
struct TempDir(PathBuf);

impl TempDir {
    fn new() -> io::Result<Self> {
        static COUNTER: AtomicU64 = AtomicU64::new(0);
        let n = COUNTER.fetch_add(1, Ordering::Relaxed);
        let path = fs::temp_dir().join(format!("mm6_export_{}_{n}", fs::process_tag()));
        fs::create_dir_all(&path)?;
        Ok(Self(path))
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

// ---- ffmpeg --------------------------------------------------------------------

/// ffmpeg on the PATH that can encode MP3 (libmp3lame), if any.
pub fn find_ffmpeg() -> Option<PathBuf> {
    let exe = if cfg!(windows) { "ffmpeg.exe" } else { "ffmpeg" };
    let paths = std::env::var_os("PATH")?;
    let found = std::env::split_paths(&paths).map(|d| d.join(exe)).find(|p| p.is_file())?;
    can_encode_mp3(&found).then_some(found)
}

fn can_encode_mp3(ffmpeg: &Path) -> bool {
    let mut cmd = Proc::new(ffmpeg);
    cmd.args(["-hide_banner", "-encoders"]).stdin(Stdio::null()).stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x0800_0000);
    }
    cmd.output().map(|o| o.status.success() && String::from_utf8_lossy(&o.stdout).contains("libmp3lame")).unwrap_or(false)
}

// ---- the running export ---------------------------------------------------------

struct Running {
    ctl: Arc<Control>,
    outcome: Option<Result<Report, ExportError>>,
}

static CURRENT: Mutex<Option<Running>> = Mutex::new(None);

fn current() -> std::sync::MutexGuard<'static, Option<Running>> {
    CURRENT.lock().unwrap_or_else(|p| p.into_inner())
}

/// Starts an export on its own thread. Fails while another one runs.
pub fn start(job: Job, source: Source) -> Result<(), String> {
    let mut cur = current();
    if cur.as_ref().is_some_and(|r| r.outcome.is_none()) {
        return Err("an export is already running".into());
    }
    let ctl = Arc::new(Control::default());
    *cur = Some(Running { ctl: ctl.clone(), outcome: None });
    drop(cur);
    let spawned = crate::threads::spawn("mm6-export", move || {
        let outcome = run(&job, source, &ctl);
        if let Some(r) = current().as_mut() {
            if Arc::ptr_eq(&r.ctl, &ctl) {
                r.outcome = Some(outcome);
            }
        }
    });
    if let Err(e) = spawned {
        *current() = None;
        return Err(e.to_string());
    }
    Ok(())
}

pub struct Status {
    pub phase: Phase,
    pub progress: f64,
    pub error: Option<String>,
    pub report: Option<Report>,
}

pub fn status() -> Status {
    match current().as_ref() {
        None => Status { phase: Phase::Idle, progress: 0.0, error: None, report: None },
        Some(r) => match &r.outcome {
            None => {
                let (phase, progress) = r.ctl.progress();
                Status { phase, progress, error: None, report: None }
            }
            Some(Ok(report)) => Status { phase: Phase::Done, progress: 1.0, error: None, report: Some(report.clone()) },
            Some(Err(ExportError::Cancelled)) => Status { phase: Phase::Cancelled, progress: 0.0, error: None, report: None },
            Some(Err(ExportError::Failed(m))) => Status { phase: Phase::Failed, progress: 0.0, error: Some(m.clone()), report: None },
        },
    }
}

pub fn cancel() {
    if let Some(r) = current().as_ref() {
        r.ctl.cancel();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::controller::{Controller, InsertWant, SlotWant};
    use crate::drumkit;
    use crate::fx::kind;
    use crate::instruments::{Env, Instrument, TrioParams};
    use crate::mixer::Route;
    use crate::sample::Sample;
    use crate::song::{Channel, ChannelParams, Note, PatternClip, Pattern, Track, STEP_TICKS};

    fn kit(id: &str) -> Arc<Sample> {
        drumkit::render_all().into_iter().find(|s| s.id == id).unwrap()
    }

    fn steps(pattern: &[u8], key: u8) -> Vec<Note> {
        pattern
            .iter()
            .enumerate()
            .filter(|(_, &on)| on == 1)
            .map(|(i, _)| Note { start: i as u64 * STEP_TICKS, length: STEP_TICKS, key, velocity: 0.8, pan: 0.0, slide: false })
            .collect()
    }

    /// Kick on insert 1, hats on insert 2, one bar.
    fn beat() -> Song {
        let mut song = Song::default();
        let p1 = ChannelParams { insert: 1, ..ChannelParams::default() };
        let p2 = ChannelParams { insert: 2, ..ChannelParams::default() };
        song.channels.push(Channel::sampler(1, p1, Some(kit("builtin:kick"))));
        song.channels.push(Channel::sampler(2, p2, Some(kit("builtin:hat_closed"))));
        song.patterns = vec![Pattern {
            length: STEP_TICKS * 16,
            notes: vec![steps(&[1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0], 60), steps(&[0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0], 60)],
        }];
        song.normalize();
        song
    }

    fn source(song: Song, mixer: MixerMirror) -> Source {
        Source { song, mixer, tempo: 120.0, numerator: 4, denominator: 4, plugins: None }
    }

    fn job(dir: &Path, formats: &[Format]) -> Job {
        Job {
            sample_rate: 48_000,
            song_mode: false,
            start: 0.0,
            end: 0.0,
            loops: 1,
            tail: false,
            normalize: false,
            formats: formats.to_vec(),
            mp3_kbps: 320,
            ffmpeg: None,
            mix: Some(dir.join("mix")),
            stems: Vec::new(),
            title: "Test".into(),
        }
    }

    fn dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("mm6_export_test_{name}_{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    fn read_wav(path: &Path) -> (hound::WavSpec, Vec<f32>) {
        let mut r = hound::WavReader::open(path).unwrap();
        let spec = r.spec();
        let data: Vec<f32> = match spec.sample_format {
            hound::SampleFormat::Float => r.samples::<f32>().map(|s| s.unwrap()).collect(),
            hound::SampleFormat::Int => {
                let scale = ((1i64 << (spec.bits_per_sample - 1)) - 1) as f32;
                r.samples::<i32>().map(|s| s.unwrap() as f32 / scale).collect()
            }
        };
        (spec, data)
    }

    fn peak(x: &[f32]) -> f32 {
        x.iter().fold(0.0, |a, v| a.max(v.abs()))
    }

    fn rms(x: &[f32]) -> f64 {
        (x.iter().map(|v| (v * v) as f64).sum::<f64>() / x.len().max(1) as f64).sqrt()
    }

    fn reverb_on_master() -> MixerMirror {
        let mut c = Controller::new();
        let mut want: Vec<InsertWant> = (0..NUM_INSERTS).map(|_| InsertWant::default()).collect();
        want[0].slots[0] = Some(SlotWant { id: 1, kind: kind::NAVE, enabled: true, mix: 1.0, params: vec![10.0, 0.8, 4.0, 8000.0, 0.8, 0.3, 20.0, 16_000.0, 1.0, 0.4, 0.5], plugin: None });
        for w in want.iter_mut().skip(1) {
            w.routes = vec![Route { to: 0, level: 1.0, sidechain: false }];
        }
        c.sync_mixer(&want);
        c.mixer.clone()
    }

    /// The spec's integration test: build a pattern, play it, export WAV:
    /// the file is neither silent nor clipped.
    #[test]
    fn pattern_exports_to_a_sane_wav() {
        let d = dir("sane");
        let mut j = job(&d, &[Format::Wav24, Format::Flac16]);
        j.loops = 2;
        let report = run(&j, source(beat(), MixerMirror::default()), &Control::default()).unwrap();
        assert_eq!(report.files.len(), 2);
        let (spec, audio) = read_wav(&d.join("mix.wav"));
        assert_eq!((spec.channels, spec.sample_rate, spec.bits_per_sample), (2, 48_000, 24));
        // Two bars at 120 BPM, cut exactly at the end (no tail).
        assert_eq!(audio.len(), 2 * 96_000 * 2);
        assert!(rms(&audio) > 0.01, "not silent: {}", rms(&audio));
        assert!(peak(&audio) < 1.0, "no clipping: {}", peak(&audio));
        assert!(!report.clipped && !report.silent);
        assert!((report.seconds - 4.0).abs() < 1e-9);
        // The second bar repeats the first (from its middle on: its start
        // also holds the first bar's last hits ringing out).
        let half = 48_000 * 2;
        let (a, b) = (&audio[half..2 * half], &audio[3 * half..4 * half]);
        let diff = a.iter().zip(b).map(|(x, y)| (x - y).abs()).fold(0.0f32, f32::max);
        assert!(diff < 1e-3, "loops repeat: {diff}");
        assert!(fs::metadata(d.join("mix.flac")).unwrap().len() > 1000);
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn normalize_brings_the_peak_to_minus_a_tenth_db() {
        let d = dir("norm");
        let mut j = job(&d, &[Format::Wav32f]);
        j.normalize = true;
        let report = run(&j, source(beat(), MixerMirror::default()), &Control::default()).unwrap();
        let (_, audio) = read_wav(&d.join("mix.wav"));
        assert!((peak(&audio) - TARGET).abs() < 1e-4, "{}", peak(&audio));
        assert!((report.peak_db + 0.1).abs() < 0.01, "{}", report.peak_db);
        assert!(report.gain_db.abs() > 0.01);
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn tail_keeps_the_reverb_after_the_end() {
        let d = dir("tail");
        let mut j = job(&d, &[Format::Wav32f]);
        j.tail = true;
        run(&j, source(beat(), reverb_on_master()), &Control::default()).unwrap();
        let (_, with_tail) = read_wav(&d.join("mix.wav"));
        j.tail = false;
        run(&j, source(beat(), reverb_on_master()), &Control::default()).unwrap();
        let (_, cut) = read_wav(&d.join("mix.wav"));
        assert_eq!(cut.len(), 96_000 * 2);
        assert!(with_tail.len() > cut.len() + 48_000 * 2, "the tail rings on: {}", with_tail.len());
        assert!(with_tail.len() < cut.len() + (MAX_TAIL_SECS * 48_000.0) as usize * 2);
        let tail = &with_tail[cut.len()..cut.len() + 24_000 * 2];
        assert!(rms(tail) > 1e-3, "the reverb continues after the end");
        // The tail dies away to silence and was trimmed there.
        let last = &with_tail[with_tail.len() - 4800..];
        assert!(peak(last) < 1e-3);
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn held_notes_release_naturally_at_the_end() {
        // A pad note longer than the pattern: cut at the end, then its
        // release rings on in the tail instead of stopping dead.
        let mut song = Song::default();
        let trio = TrioParams { amp_env: Env::new(0.005, 0.0, 1.0, 0.5), ..TrioParams::default() };
        song.channels.push(Channel { instrument: Instrument::Trio(trio), ..Channel::sampler(1, ChannelParams::default(), None) });
        song.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![vec![Note { start: 0, length: STEP_TICKS * 64, key: 57, velocity: 0.9, pan: 0.0, slide: false }]] }];
        song.normalize();
        let d = dir("release");
        let mut j = job(&d, &[Format::Wav32f]);
        j.tail = true;
        run(&j, source(song, MixerMirror::default()), &Control::default()).unwrap();
        let (_, audio) = read_wav(&d.join("mix.wav"));
        let end = 96_000;
        assert!(audio.len() / 2 > end + 4_800, "release after the end: {}", audio.len() / 2);
        let before = rms(&audio[(end - 4_800) * 2..end * 2]);
        let after = rms(&audio[(end + 2_400) * 2..(end + 7_200) * 2]);
        assert!(after > before * 0.05 && after < before, "decaying release: {before} -> {after}");
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn song_mode_exports_the_whole_song_or_a_range() {
        let mut song = beat();
        song.arrangement.tracks = vec![Track::default()];
        // Two bars of the pattern from bar 2 (a bar is 3840 ticks): the
        // song ends after bar 3.
        song.arrangement.pattern_clips = vec![PatternClip { track: 0, start: 3_840, length: 7_680, pattern: 0, offset: 0, muted: false }];
        song.normalize();
        let d = dir("song");
        let mut j = job(&d, &[Format::Wav16]);
        j.song_mode = true;
        run(&j, source(song.clone(), MixerMirror::default()), &Control::default()).unwrap();
        let (spec, audio) = read_wav(&d.join("mix.wav"));
        assert_eq!(spec.bits_per_sample, 16);
        assert_eq!(audio.len(), 3 * 96_000 * 2);
        assert!(rms(&audio[..96_000 * 2]) < 1e-4, "bar 1 is empty");
        assert!(rms(&audio[96_000 * 2..]) > 0.01);
        // Bar 3 only.
        j.start = 7_680.0;
        j.end = 11_520.0;
        run(&j, source(song, MixerMirror::default()), &Control::default()).unwrap();
        let (_, range) = read_wav(&d.join("mix.wav"));
        assert_eq!(range.len(), 96_000 * 2);
        // From the bar's middle on (its start in the song also holds bar
        // 2's last hits ringing out).
        let half = 48_000 * 2;
        let song_bar3 = &audio[2 * 96_000 * 2..];
        let diff = range[half..].iter().zip(&song_bar3[half..]).map(|(x, y)| (x - y).abs()).fold(0.0f32, f32::max);
        assert!(diff < 2e-3, "the range matches the song: {diff}");
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn empty_playlist_is_an_error() {
        let d = dir("empty");
        let mut j = job(&d, &[Format::Wav16]);
        j.song_mode = true;
        let err = run(&j, source(beat(), MixerMirror::default()), &Control::default()).unwrap_err();
        assert!(matches!(err, ExportError::Failed(_)));
        assert!(!d.join("mix.wav").exists());
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn stems_split_the_mix_by_insert() {
        let d = dir("stems");
        let mut j = job(&d, &[Format::Wav32f]);
        j.stems = vec![(1, d.join("kick")), (2, d.join("hats"))];
        let report = run(&j, source(beat(), MixerMirror::default()), &Control::default()).unwrap();
        assert_eq!(report.files.len(), 3);
        let (_, mix) = read_wav(&d.join("mix.wav"));
        let (_, kick) = read_wav(&d.join("kick.wav"));
        let (_, hats) = read_wav(&d.join("hats.wav"));
        assert_eq!(kick.len(), mix.len());
        assert_eq!(hats.len(), mix.len());
        assert!(rms(&kick) > 0.01 && rms(&hats) > 0.001);
        // Step 0 has only the kick: the hats stem is silent there.
        let step = 6_000 * 2;
        assert!(rms(&hats[..step]) < 1e-6);
        // With no master effects the stems add up to the mix.
        let mut err = 0.0f32;
        for i in 0..mix.len() {
            err = err.max((mix[i] - kick[i] - hats[i]).abs());
        }
        assert!(err < 1e-4, "stems sum to the mix: {err}");
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn cancelling_leaves_no_files() {
        let d = dir("cancel");
        let mut j = job(&d, &[Format::Wav16, Format::Flac24]);
        j.loops = 50;
        let ctl = Control::default();
        ctl.cancel();
        let err = run(&j, source(beat(), MixerMirror::default()), &ctl).unwrap_err();
        assert!(matches!(err, ExportError::Cancelled));
        assert_eq!(fs::read_dir(&d).unwrap().count(), 0);
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn invalid_jobs_are_rejected() {
        let d = dir("invalid");
        let mut j = job(&d, &[Format::Wav16, Format::Wav24]);
        assert!(run(&j, source(beat(), MixerMirror::default()), &Control::default()).is_err());
        j.formats = vec![Format::Mp3];
        assert!(run(&j, source(beat(), MixerMirror::default()), &Control::default()).is_err());
        j.formats = vec![];
        assert!(run(&j, source(beat(), MixerMirror::default()), &Control::default()).is_err());
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn mp3_through_ffmpeg_when_installed() {
        let Some(ffmpeg) = find_ffmpeg() else { return };
        let d = dir("mp3");
        let mut j = job(&d, &[Format::Mp3]);
        j.ffmpeg = Some(ffmpeg);
        j.normalize = true;
        run(&j, source(beat(), MixerMirror::default()), &Control::default()).unwrap();
        let s = crate::sample::decode_file(&d.join("mix.mp3")).unwrap();
        assert_eq!(s.sample_rate, 48_000);
        let secs = s.frames() as f64 / 48_000.0;
        assert!((secs - 2.0).abs() < 0.1, "{secs}");
        assert!(peak(s.left()) < 1.0);
        fs::remove_dir_all(&d).ok();
    }

    #[test]
    fn dither_and_quantize() {
        let mut d = Dither(1);
        let mut sum = 0.0f64;
        for _ in 0..10_000 {
            let v = d.next();
            assert!((-1.0..=1.0).contains(&v));
            sum += v as f64;
        }
        assert!((sum / 10_000.0).abs() < 0.05);
        assert_eq!(quantize(1.0, 16, None), (32_767, false));
        assert_eq!(quantize(-1.0, 24, None), (-8_388_607, false));
        assert_eq!(quantize(1.5, 16, None), (32_767, true));
        assert_eq!(quantize(0.0, 16, None).0, 0);
    }
}
