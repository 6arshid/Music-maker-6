//! Sample bank: built-in sounds, file loading, waveform peaks and the
//! browser preview.

use std::path::Path;

use crate::controller;
use crate::drumkit;
use crate::sample::{self, Sample, PEAK_LEVELS};

/// Longer files preview their beginning only (seconds).
const PREVIEW_MAX_SECS: f64 = 180.0;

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

/// Plays a sound for the browser from its start, straight to the output
/// (after the master): a bank id (`builtin:…`, `file:…`) or the path of
/// an audio file. A newer preview or [`preview_stop`] wins over one still
/// decoding. Files longer than three minutes preview their beginning
/// (their id is then `preview:<path>`). Returns the sound's facts; peaks
/// of the id stay available while it is cached.
pub fn preview_sample(source: String) -> anyhow::Result<SampleInfo> {
    let gen = controller::lock().begin_preview();
    let (id, path) = match source.strip_prefix("file:") {
        Some(p) => (source.clone(), Some(p.to_owned())),
        None if source.starts_with("builtin:") => (source.clone(), None),
        None => (sample::file_sample_id(Path::new(&source)), Some(source.clone())),
    };
    let cut_id = path.as_ref().map(|p| format!("preview:{p}"));
    let cached = {
        let mut c = controller::lock();
        c.cached_preview(&id).or_else(|| cut_id.as_deref().and_then(|k| c.cached_preview(k)))
    };
    let s = match (cached, path) {
        (Some(s), _) => s,
        (None, Some(p)) => {
            let (mut decoded, cut) = sample::decode_file_limited(Path::new(&p), Some(PREVIEW_MAX_SECS))?;
            if cut {
                decoded.id = format!("preview:{p}");
            }
            controller::lock().remember_preview(decoded)
        }
        (None, None) => anyhow::bail!("unknown sound: {source}"),
    };
    let out = info(&s);
    controller::lock().preview_play(gen, s);
    Ok(out)
}

/// Stops the browser preview (it fades out in a few milliseconds).
#[flutter_rust_bridge::frb(sync)]
pub fn preview_stop() {
    controller::lock().preview_stop();
}

/// Browser preview volume (linear gain, 0–2).
#[flutter_rust_bridge::frb(sync)]
pub fn preview_set_gain(gain: f32) {
    controller::lock().set_preview_gain(gain);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write_wav(path: &Path, secs: f64) {
        let spec = hound::WavSpec { channels: 1, sample_rate: 8000, bits_per_sample: 16, sample_format: hound::SampleFormat::Int };
        let mut w = hound::WavWriter::create(path, spec).unwrap();
        for i in 0..(secs * 8000.0) as usize {
            w.write_sample(((i as f32 * 0.1).sin() * 8000.0) as i16).unwrap();
        }
        w.finalize().unwrap();
    }

    #[test]
    fn previews_decode_once_and_join_the_bank_when_used() {
        let dir = std::env::temp_dir().join(format!("mm6_preview_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let short = dir.join("short.wav");
        let long = dir.join("long.wav");
        write_wav(&short, 0.5);
        write_wav(&long, PREVIEW_MAX_SECS + 2.0);
        let path = short.display().to_string();

        let a = preview_sample(path.clone()).unwrap();
        assert_eq!(a.id, format!("file:{path}"));
        assert_eq!(a.frames, 4000);
        // Cached: peaks are there although the project does not use it.
        assert!(!controller::lock().bank.contains_key(&a.id));
        assert_eq!(sample_peaks(a.id.clone(), 10).len(), 20);
        // The same file again (by id) comes from the cache.
        let b = preview_sample(a.id.clone()).unwrap();
        assert_eq!(b.frames, 4000);
        // Loading it for the project moves it into the bank.
        load_sample(path).unwrap();
        assert!(controller::lock().bank.contains_key(&a.id));

        // Long files preview their beginning under another id, which a
        // project load never picks up.
        let l = preview_sample(long.display().to_string()).unwrap();
        assert_eq!(l.id, format!("preview:{}", long.display()));
        assert!((l.duration_secs - PREVIEW_MAX_SECS).abs() < 0.01, "{}", l.duration_secs);
        let full = load_sample(long.display().to_string()).unwrap();
        assert!(full.duration_secs > PREVIEW_MAX_SECS + 1.0);

        // Built-in sounds preview from the bank; unknown ones fail.
        assert!(preview_sample("builtin:kick".into()).unwrap().builtin);
        assert!(preview_sample("builtin:nope".into()).is_err());
        assert!(preview_sample(dir.join("missing.wav").display().to_string()).is_err());
        preview_stop();
        preview_set_gain(0.5);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn the_preview_cache_stays_bounded() {
        let mut c = controller::Controller::new();
        for i in 0..40 {
            let s = Sample { id: format!("file:x{i}"), name: "x".into(), sample_rate: 8000, channels: vec![vec![0.0; 100]] };
            c.remember_preview(s);
        }
        assert_eq!(c.preview_cache_len(), 16);
        assert!(c.sample("file:x39").is_some());
        assert!(c.sample("file:x0").is_none());
        // One huge file pushes the others out but stays itself.
        let big = Sample { id: "file:big".into(), name: "big".into(), sample_rate: 8000, channels: vec![vec![0.0; 30 << 20]] };
        c.remember_preview(big);
        assert_eq!(c.preview_cache_len(), 1);
        assert!(c.sample("file:big").is_some());
    }
}
