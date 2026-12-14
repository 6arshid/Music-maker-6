//! Sample bank: built-in sounds, file loading and waveform peaks.

use crate::controller;
use crate::drumkit;
use crate::sample::{Sample, PEAK_LEVELS};

#[derive(Debug, Clone)]
pub struct SampleInfo {
    pub id: String,
    pub name: String,
    pub sample_rate: u32,
    pub channels: u32,
    pub frames: u64,
    pub duration_secs: f64,
    /// Suggested root key (MIDI note) for this sound.
    pub root_key: u8,
    pub builtin: bool,
}

fn info(s: &Sample) -> SampleInfo {
    let builtin = s.id.starts_with("builtin:");
    SampleInfo {
        id: s.id.clone(),
        name: s.name.clone(),
        sample_rate: s.sample_rate,
        channels: s.channels.len() as u32,
        frames: s.frames() as u64,
        duration_secs: s.duration_secs(),
        root_key: if builtin { drumkit::root_key(&s.id) } else { 60 },
        builtin,
    }
}

/// The engine's own synthesized sounds, in display order.
#[flutter_rust_bridge::frb(sync)]
pub fn builtin_sounds() -> Vec<SampleInfo> {
    let c = controller::lock();
    drumkit::BUILTIN
        .iter()
        .filter(|(id, _, _)| !id.starts_with("builtin:metro"))
        .filter_map(|(id, _, _)| c.sample(id).map(|s| info(&s)))
        .collect()
}

/// Decodes an audio file (WAV, FLAC, MP3, OGG, AAC/M4A) into the bank.
pub fn load_sample(path: String) -> anyhow::Result<SampleInfo> {
    let s = controller::load_sample_file(&path)?;
    Ok(info(&s))
}

#[flutter_rust_bridge::frb(sync)]
pub fn sample_info(id: String) -> Option<SampleInfo> {
    controller::lock().sample(&id).map(|s| info(&s))
}

/// Min/max pairs (2 × buckets values) for drawing a waveform.
pub fn sample_peaks(id: String, buckets: u32) -> Vec<f32> {
    let s = controller::lock().sample(&id);
    s.map(|s| s.peaks(buckets as usize)).unwrap_or_default()
}

/// Frames summarized by one min/max pair at each waveform detail level,
/// finest first (each level is 4× coarser).
#[flutter_rust_bridge::frb(sync)]
pub fn peak_level_sizes() -> Vec<u32> {
    PEAK_LEVELS.iter().map(|&n| n as u32).collect()
}

/// One detail level of a sample's waveform: min/max pairs over all
/// channels (2 values per `peak_level_sizes()[level]` frames). Empty if
/// the sample or level is unknown.
pub fn sample_peak_level(id: String, level: u32) -> Vec<f32> {
    controller::peak_level(&id, level as usize)
}

/// Renders a time-stretched variant (an `fx:…` id reported missing by
/// `sync_project`); the next project sync plays it.
pub fn prepare_audio_variant(id: String) -> anyhow::Result<()> {
    controller::render_variant(&id)
}
