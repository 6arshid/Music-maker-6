//! Offline music analysis (see `crate::mir`): tempo, key, chords,
//! loudness, clipping repair, audio → MIDI and basic stem separation.
//! Everything works on a sample already in the bank (or a file on disk
//! for [`analyze_file`]); heavy calls run on a worker thread and never
//! hold the controller lock while they work.

use std::sync::Arc;

use anyhow::{anyhow, Context};

use crate::controller;
use crate::mir;
use crate::sample::Sample;

/// A span of time in seconds.
#[derive(Debug, Clone)]
pub struct TimeSpan {
    pub start_sec: f64,
    pub end_sec: f64,
}

/// A chord over a span of time.
#[derive(Debug, Clone)]
pub struct ChordSpan {
    pub start_sec: f64,
    pub end_sec: f64,
    /// Pitch class, 0 = C … 11 = B (0 when there is no chord).
    pub root: u8,
    /// 0 none ("N"), 1 major, 2 minor, 3 dominant 7th, 4 major 7th,
    /// 5 minor 7th, 6 diminished, 7 sus4.
    pub quality: u8,
    /// e.g. "Am7", "F#", "Bbmaj7", "N"; sharps or flats after the key.
    pub name: String,
}

/// Everything `analyze` finds in one file.
#[derive(Debug, Clone)]
pub struct AudioAnalysis {
    pub duration_sec: f64,
    /// 0 when no steady pulse was found.
    pub bpm: f64,
    /// 0..1.
    pub bpm_confidence: f64,
    pub first_beat_sec: f64,
    /// Pitch class, 0 = C … 11 = B.
    pub key_root: u8,
    pub key_minor: bool,
    /// 0..1.
    pub key_confidence: f64,
    /// Runner-up key (often the relative major/minor).
    pub key2_root: u8,
    pub key2_minor: bool,
    pub chords: Vec<ChordSpan>,
    /// dBFS; −120 means silence.
    pub peak_db: f64,
    /// 4× oversampled peak, dBTP.
    pub true_peak_db: f64,
    pub rms_db: f64,
    /// Integrated loudness (ITU-R BS.1770-4), LUFS; −120 for silence.
    pub lufs: f64,
    /// Samples (all channels) inside clipped runs.
    pub clipped_samples: u64,
    /// Merged clipped regions, at most 500.
    pub clip_regions: Vec<TimeSpan>,
}

/// What `repair_clipping` did.
#[derive(Debug, Clone)]
pub struct ClipRepairReport {
    pub repaired_samples: u64,
    pub regions: u32,
    /// Gain applied after the repair (usually negative).
    pub gain_db: f64,
    pub new_peak_db: f64,
    pub path: String,
}

/// A note found by `transcribe`.
#[derive(Debug, Clone)]
pub struct TranscribedNote {
    pub start_sec: f64,
    pub length_sec: f64,
    /// MIDI key (drums: General MIDI percussion).
    pub key: u8,
    /// 0..1.
    pub velocity: f32,
}

/// A stem written by `separate`.
#[derive(Debug, Clone)]
pub struct StemFile {
    /// 0 vocals, 1 drums, 2 bass, 3 other, 4 kick, 5 snare, 6 hi-hat.
    pub kind: u8,
    pub path: String,
    pub peak_db: f64,
}

/// The bank's sample `id`; the controller lock is released at once.
fn bank_sample(id: &str) -> anyhow::Result<Arc<Sample>> {
    let s = controller::lock().sample(id);
    s.ok_or_else(|| anyhow!("unknown sample: {id}"))
}

fn report(a: mir::Analysis) -> AudioAnalysis {
    AudioAnalysis {
        duration_sec: a.duration,
        bpm: a.tempo.bpm,
        bpm_confidence: a.tempo.confidence as f64,
        first_beat_sec: a.tempo.first_beat,
        key_root: a.key.root,
        key_minor: a.key.minor,
        key_confidence: a.key.confidence as f64,
        key2_root: a.key.second_root,
        key2_minor: a.key.second_minor,
        chords: a
            .chords
            .into_iter()
            .map(|c| ChordSpan { start_sec: c.start, end_sec: c.end, root: c.root, quality: c.quality as u8, name: c.name })
            .collect(),
        peak_db: a.loudness.peak_db,
        true_peak_db: a.loudness.true_peak_db,
        rms_db: a.loudness.rms_db,
        lufs: a.loudness.lufs,
        clipped_samples: a.loudness.clipped_samples,
        clip_regions: a.loudness.clip_regions.into_iter().map(|(s, e)| TimeSpan { start_sec: s, end_sec: e }).collect(),
    }
}

/// Tempo, beat, key, chords, levels and clipping of a sample in the bank.
pub fn analyze(id: String) -> anyhow::Result<AudioAnalysis> {
    let s = bank_sample(&id)?;
    Ok(report(mir::analyze(&s)))
}

/// Like [`analyze`] for an audio file on disk; the file is decoded for
/// this call only and does not join the bank.
pub fn analyze_file(path: String) -> anyhow::Result<AudioAnalysis> {
    let s = crate::sample::decode_file(std::path::Path::new(&path)).with_context(|| format!("cannot decode {path}"))?;
    Ok(report(mir::analyze(&s)))
}

/// Key name in its own spelling, e.g. "A minor", "F# major", "Eb major".
#[flutter_rust_bridge::frb(sync)]
pub fn key_name(root: u8, minor: bool) -> String {
    mir::key::key_name(root % 12, minor)
}

/// Rebuilds clipped runs of a sample, sets its peak to `target_peak_db`
/// (None: −1 dBFS) and writes the result to `out_path` as a 32-bit float
/// WAV at the original rate and channel count.
pub fn repair_clipping(id: String, out_path: String, target_peak_db: Option<f64>) -> anyhow::Result<ClipRepairReport> {
    let s = bank_sample(&id)?;
    let target = target_peak_db.unwrap_or(-1.0);
    if !target.is_finite() {
        anyhow::bail!("target peak must be a number");
    }
    let r = mir::declip::repair(&s, target);
    write_wav(&out_path, s.sample_rate, &r.channels)?;
    Ok(ClipRepairReport { repaired_samples: r.repaired_samples, regions: r.regions, gain_db: r.gain_db, new_peak_db: r.new_peak_db, path: out_path })
}

fn write_wav(path: &str, rate: u32, channels: &[Vec<f32>]) -> anyhow::Result<()> {
    let p = std::path::Path::new(path);
    if let Some(dir) = p.parent().filter(|d| !d.as_os_str().is_empty()) {
        crate::vfs::create_dir_all(dir)?;
    }
    let spec = hound::WavSpec { channels: channels.len() as u16, sample_rate: rate, bits_per_sample: 32, sample_format: hound::SampleFormat::Float };
    let file = crate::vfs::File::create(p).with_context(|| format!("cannot write {path}"))?;
    let mut w = hound::WavWriter::new(std::io::BufWriter::with_capacity(1 << 20, file), spec)?;
    let frames = channels.first().map_or(0, |c| c.len());
    for i in 0..frames {
        for c in channels {
            w.write_sample(c[i])?;
        }
    }
    w.finalize()?;
    Ok(())
}

/// Audio → notes. `mode`: 0 monophonic melody, 1 polyphonic (basic),
/// 2 drums (GM keys 36 kick, 38 snare, 42 closed hat, 46 open hat,
/// 49 crash).
pub fn transcribe(id: String, mode: u8) -> anyhow::Result<Vec<TranscribedNote>> {
    let m = mir::transcribe::Mode::from_u8(mode).ok_or_else(|| anyhow!("unknown transcription mode {mode}"))?;
    let s = bank_sample(&id)?;
    Ok(mir::transcribe::transcribe(&s, m)
        .into_iter()
        .map(|n| TranscribedNote { start_sec: n.start, length_sec: n.length, key: n.key, velocity: n.velocity })
        .collect())
}

/// Splits a sample into stems (kinds: 0 vocals, 1 drums, 2 bass, 3 other,
/// 4 kick, 5 snare, 6 hi-hat) written as 32-bit float WAVs named
/// `<sample name> - <Stem>.wav` in `out_dir`. vocals + drums + bass +
/// other = the mix, and kick + snare + hi-hat = drums. One separation at
/// a time; see [`separation_progress`] and [`separation_cancel`].
pub fn separate(id: String, out_dir: String, stems: Vec<u8>) -> anyhow::Result<Vec<StemFile>> {
    let s = bank_sample(&id)?;
    Ok(mir::separate::separate_to_files(&s, &out_dir, &stems)?
        .into_iter()
        .map(|o| StemFile { kind: o.kind, path: o.path, peak_db: o.peak_db })
        .collect())
}

/// Progress of the running (or last) separation, 0..1.
#[flutter_rust_bridge::frb(sync)]
pub fn separation_progress() -> f32 {
    mir::separate::progress()
}

/// Stops the running separation; it returns the error "cancelled".
#[flutter_rust_bridge::frb(sync)]
pub fn separation_cancel() {
    mir::separate::cancel();
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::testsig::{add_kick, add_note, Noise};

    fn insert(id: &str, sr: u32, channels: Vec<Vec<f32>>) {
        let s = Sample { id: id.into(), name: "song".into(), sample_rate: sr, channels };
        controller::lock().bank.insert(id.into(), Arc::new(s));
    }

    #[test]
    fn analysis_of_a_bank_sample_and_a_file() {
        let sr = 44_100.0;
        // C major chords on every 2 beats at 120 BPM with a kick on each beat.
        let chords: [&[i32]; 4] = [&[60, 64, 67], &[55, 59, 62], &[57, 60, 64], &[53, 57, 60]];
        let secs = 16.0;
        let mut x = vec![0.0f32; (secs * sr) as usize];
        for i in 0..32 {
            let t = i as f64 * 0.5;
            add_kick(&mut x, sr, t, 0.5);
            if i % 2 == 0 {
                for &m in chords[(i / 2) % 4] {
                    add_note(&mut x, sr, t, 1.0, m as f64, 0.12);
                }
            }
        }
        insert("test:analysis", 44_100, vec![x.clone(), x.clone()]);
        let a = analyze("test:analysis".into()).unwrap();
        assert!((a.bpm - 120.0).abs() < 1.0, "bpm {}", a.bpm);
        assert!(a.first_beat_sec < 0.05, "first beat {}", a.first_beat_sec);
        assert_eq!((a.key_root, a.key_minor), (0, false));
        assert!(a.chords.iter().any(|c| c.name == "Am"));
        assert!(a.lufs > -30.0 && a.lufs < 0.0 && a.peak_db <= 0.0);
        assert!((a.duration_sec - secs).abs() < 1e-6);
        assert!(analyze("test:nope".into()).is_err());

        // The same audio from a file on disk, without joining the bank.
        let dir = std::env::temp_dir().join(format!("mm6_analysis_{}", std::process::id()));
        let path = dir.join("song.wav");
        write_wav(&path.display().to_string(), 44_100, &[x]).unwrap();
        let f = analyze_file(path.display().to_string()).unwrap();
        assert!((f.bpm - a.bpm).abs() < 0.5);
        assert!(!controller::lock().bank.contains_key(&crate::sample::file_sample_id(&path)));
        assert!(analyze_file(dir.join("missing.wav").display().to_string()).is_err());
        assert_eq!(key_name(9, true), "A minor");
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn repair_transcribe_and_separate_through_the_api() {
        let sr = 48_000.0;
        let clipped: Vec<f32> = (0..48_000).map(|i| ((2.0 * std::f64::consts::PI * 500.0 * i as f64 / sr).sin().clamp(-0.6, 0.6) / 0.6) as f32).collect();
        insert("test:clipped", 48_000, vec![clipped.clone(), clipped]);
        let dir = std::env::temp_dir().join(format!("mm6_repair_{}", std::process::id()));
        let out = dir.join("sub").join("fixed.wav");
        let r = repair_clipping("test:clipped".into(), out.display().to_string(), None).unwrap();
        assert!(r.repaired_samples > 0 && r.regions > 0);
        assert!((r.new_peak_db + 1.0).abs() < 0.01);
        let rd = hound::WavReader::open(&out).unwrap();
        assert_eq!((rd.spec().channels, rd.spec().sample_rate, rd.spec().bits_per_sample), (2, 48_000, 32));
        assert_eq!(rd.len(), 96_000);
        assert!(repair_clipping("test:clipped".into(), out.display().to_string(), Some(f64::NAN)).is_err());

        let mut x = vec![0.0f32; 44_100 * 2];
        add_note(&mut x, 44_100.0, 0.2, 0.5, 69.0, 0.5);
        let mut nz = Noise::new(1);
        x.iter_mut().for_each(|v| *v += 0.0001 * nz.next());
        insert("test:melody", 44_100, vec![x]);
        let notes = transcribe("test:melody".into(), 0).unwrap();
        assert_eq!(notes.iter().map(|n| n.key).collect::<Vec<_>>(), vec![69]);
        assert!(transcribe("test:melody".into(), 7).is_err());

        let _g = mir::separate::tests_serial();
        let stems = separate("test:melody".into(), dir.join("stems").display().to_string(), vec![3, 1]).unwrap();
        assert_eq!(stems.len(), 2);
        assert!(stems.iter().all(|s| std::path::Path::new(&s.path).exists()));
        assert!((separation_progress() - 1.0).abs() < 1e-6);
        separation_cancel();
        assert!(separate("test:nope".into(), dir.display().to_string(), vec![0]).is_err());
        std::fs::remove_dir_all(&dir).ok();
    }
}
