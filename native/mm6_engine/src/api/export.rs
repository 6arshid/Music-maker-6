//! Audio export (see `crate::export`): renders the song as the controller
//! mirrors it on a thread of its own; the UI polls the status.

use std::path::PathBuf;

use crate::controller;
use crate::export::{self, Format, Job, Phase, Source};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportFormat {
    Wav16,
    Wav24,
    Wav32f,
    Flac16,
    Flac24,
    Mp3,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExportPhase {
    Idle,
    Rendering,
    /// Rendering the release / effect tail after the end.
    Tail,
    Encoding,
    Done,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone)]
pub struct ExportStem {
    /// Mixer insert 1..=32.
    pub insert: u32,
    /// Output path without extension.
    pub path: String,
}

#[derive(Debug, Clone)]
pub struct ExportJob {
    /// 44100 or 48000.
    pub sample_rate: u32,
    /// Song (playlist) or the current pattern.
    pub song_mode: bool,
    /// Song mode: the range in ticks; end ≤ start = to the song end.
    pub start_ticks: f64,
    pub end_ticks: f64,
    /// Pattern mode: how many times the pattern plays.
    pub loops: u32,
    /// Keep the release / effect tail after the end.
    pub tail: bool,
    /// Peak to −0.1 dBFS (−1 dBFS for MP3).
    pub normalize: bool,
    /// At most one per file type.
    pub formats: Vec<ExportFormat>,
    pub mp3_kbps: u32,
    /// ffmpeg executable (needed for MP3).
    pub ffmpeg: Option<String>,
    /// The mix, as a path without extension (None: stems only).
    pub mix_path: Option<String>,
    pub stems: Vec<ExportStem>,
    /// Title tag (FLAC, MP3).
    pub title: String,
}

#[derive(Debug, Clone)]
pub struct ExportStatus {
    pub phase: ExportPhase,
    /// Overall progress 0..1.
    pub progress: f64,
    pub error: Option<String>,
    /// Done: the files written.
    pub files: Vec<String>,
    pub seconds: f64,
    /// Done: the loudest output's peak after the gain (dBFS) and the gain
    /// normalization applied (dB).
    pub peak_db: f32,
    pub gain_db: f32,
    /// Done: an integer or MP3 output went over full scale.
    pub clipped: bool,
    /// Done: nothing audible was rendered.
    pub silent: bool,
    /// Done: plugins that could not take part, by name.
    pub skipped_plugins: Vec<String>,
}

impl From<ExportFormat> for Format {
    fn from(f: ExportFormat) -> Self {
        match f {
            ExportFormat::Wav16 => Format::Wav16,
            ExportFormat::Wav24 => Format::Wav24,
            ExportFormat::Wav32f => Format::Wav32f,
            ExportFormat::Flac16 => Format::Flac16,
            ExportFormat::Flac24 => Format::Flac24,
            ExportFormat::Mp3 => Format::Mp3,
        }
    }
}

impl From<Phase> for ExportPhase {
    fn from(p: Phase) -> Self {
        match p {
            Phase::Idle => ExportPhase::Idle,
            Phase::Rendering => ExportPhase::Rendering,
            Phase::Tail => ExportPhase::Tail,
            Phase::Encoding => ExportPhase::Encoding,
            Phase::Done => ExportPhase::Done,
            Phase::Failed => ExportPhase::Failed,
            Phase::Cancelled => ExportPhase::Cancelled,
        }
    }
}

fn to_job(j: ExportJob) -> Job {
    Job {
        sample_rate: j.sample_rate,
        song_mode: j.song_mode,
        start: j.start_ticks,
        end: j.end_ticks,
        loops: j.loops,
        tail: j.tail,
        normalize: j.normalize,
        formats: j.formats.into_iter().map(Format::from).collect(),
        mp3_kbps: j.mp3_kbps,
        ffmpeg: j.ffmpeg.filter(|s| !s.is_empty()).map(PathBuf::from),
        mix: j.mix_path.filter(|s| !s.is_empty()).map(PathBuf::from),
        stems: j.stems.into_iter().map(|s| (s.insert as usize, PathBuf::from(s.path))).collect(),
        title: j.title,
    }
}

/// Starts an export of the project as the engine has it now. Fails while
/// another export runs.
#[flutter_rust_bridge::frb(sync)]
pub fn export_start(job: ExportJob) -> anyhow::Result<()> {
    let source = {
        let c = controller::lock();
        Source {
            song: c.song.clone(),
            mixer: c.mixer.clone(),
            tempo: c.transport.tempo,
            numerator: c.transport.numerator,
            denominator: c.transport.denominator,
            plugins: Some(controller::plugin_host()),
        }
    };
    export::start(to_job(job), source).map_err(anyhow::Error::msg)
}

#[flutter_rust_bridge::frb(sync)]
pub fn export_status() -> ExportStatus {
    let s = export::status();
    let report = s.report.unwrap_or_default();
    ExportStatus {
        phase: s.phase.into(),
        progress: s.progress,
        error: s.error,
        files: report.files.iter().map(|p| p.display().to_string()).collect(),
        seconds: report.seconds,
        peak_db: report.peak_db,
        gain_db: report.gain_db,
        clipped: report.clipped,
        silent: report.silent,
        skipped_plugins: report.skipped,
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn export_cancel() {
    export::cancel();
}

/// ffmpeg on the PATH that can write MP3, if any (runs it once to check).
pub fn export_find_ffmpeg() -> Option<String> {
    export::find_ffmpeg().map(|p| p.display().to_string())
}
