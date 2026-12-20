//! Model files for effects: the amp modeler (Kiln) plays `.nam` files.
//! Also the band levels of a sound, for matching an amp's tone to a
//! reference.
//!
//! The model is kept by effect id. `kiln_load` may come before the effect
//! exists (the mixer sync creates it later and it starts with the model)
//! or after (it switches with a short crossfade). Opening another project
//! (`forget_plugin_states`) forgets every model, so load models after that
//! call. The file is parsed and the model built without holding the
//! engine lock; only the hand-over takes it.

use std::io::Read;
use std::sync::Arc;

use anyhow::{anyhow, bail, Context};

use crate::controller;
use crate::fx::kiln::{nam, runtime, ModelRuntime};
use crate::mir;
use crate::sample::Sample;

/// Largest model file accepted.
const MAX_FILE_BYTES: u64 = 256 << 20;
/// Rate assumed for `resampled` while no engine runs.
const ASSUMED_RATE: u32 = 48_000;

/// What `kiln_load` loaded.
#[derive(Debug, Clone)]
pub struct KilnModelInfo {
    /// From the file's metadata, else the file name without extension.
    pub name: String,
    /// `WaveNet`, `LSTM` or `Linear`.
    pub architecture: String,
    /// The rate the model was trained at (48000 when the file does not say).
    pub sample_rate: u32,
    /// Whether the model runs through a rate converter at the engine's
    /// rate (48 kHz assumed while no engine runs). False with a rate
    /// mismatch means the rates are too far apart to convert (beyond 8×)
    /// and the model runs at the engine rate.
    pub resampled: bool,
    /// Number of weights.
    pub params: u64,
}

fn read_model(path: &str) -> anyhow::Result<nam::NamModel> {
    let mut file = crate::vfs::File::open(path).with_context(|| format!("cannot open {path}"))?;
    let mut bytes = Vec::new();
    (&mut file).take(MAX_FILE_BYTES + 1).read_to_end(&mut bytes).with_context(|| format!("cannot read {path}"))?;
    if bytes.len() as u64 > MAX_FILE_BYTES {
        bail!("{path} is too large for a model file");
    }
    let text = String::from_utf8(bytes).context("the model file is not UTF-8 text")?;
    let stem = std::path::Path::new(&path.replace('\\', "/")).file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    nam::parse(&text, &stem).with_context(|| format!("cannot load the model {path}"))
}

/// Loads a `.nam` model file into the amp modeler `effect_id` (also when
/// that effect does not exist yet).
pub fn kiln_load(effect_id: u32, path: String) -> anyhow::Result<KilnModelInfo> {
    let model = Arc::new(read_model(&path)?);
    let rate = controller::lock().kiln_attach(effect_id, Some(model.clone()));
    if let Some(sr) = rate {
        // Built (and warmed up) without the lock; placed only if nothing
        // changed meanwhile.
        let rt = Box::new(ModelRuntime::new(model.clone(), sr as f32));
        controller::lock().kiln_place(effect_id, Some(&model), Some(rt), sr);
    }
    let engine = controller::lock().engine_rate().unwrap_or(ASSUMED_RATE);
    Ok(KilnModelInfo {
        name: model.name.clone(),
        architecture: model.architecture.clone(),
        sample_rate: model.sample_rate.round() as u32,
        resampled: runtime::needs_conversion(&model, engine as f32),
        params: model.weight_count as u64,
    })
}

/// Takes the model out of the amp modeler `effect_id`: it goes back to
/// its built-in amp (with a short crossfade).
pub fn kiln_clear(effect_id: u32) -> anyhow::Result<()> {
    let mut c = controller::lock();
    if let Some(sr) = c.kiln_attach(effect_id, None) {
        c.kiln_place(effect_id, None, None, sr);
    }
    Ok(())
}

// ---- band levels -------------------------------------------------------------------

/// FFT size of `band_levels`.
const BAND_FFT: usize = 4096;
/// Most frames analysed (spread evenly through the sound).
const BAND_MAX_FRAMES: usize = 400;
/// Frames quieter than this (RMS) are skipped.
const BAND_SILENCE_DB: f64 = -60.0;

/// Average power density of the mono mix of the bank's sample `id` in
/// each band `[edges_hz[i], edges_hz[i + 1])`, in dB (10·log10 of the mean
/// power per FFT bin, floor −120); `edges_hz.len() - 1` values. Power is
/// scaled so a full-scale sine puts about −3 dB in its peak bin. Hann
/// window, 4096-point FFT without overlap, at most 400 frames spread
/// through the sound; frames below −60 dBFS RMS are skipped. A band
/// narrower than a bin takes the bin nearest its centre.
pub fn band_levels(id: String, edges_hz: Vec<f32>) -> anyhow::Result<Vec<f32>> {
    let s = controller::lock().sample(&id).ok_or_else(|| anyhow!("unknown sample: {id}"))?;
    band_power_db(&s, &edges_hz)
}

/// Like [`band_levels`] for an audio file; it is decoded for this call
/// only and does not join the bank.
pub fn band_levels_file(path: String, edges_hz: Vec<f32>) -> anyhow::Result<Vec<f32>> {
    let s = crate::sample::decode_file(std::path::Path::new(&path)).with_context(|| format!("cannot decode {path}"))?;
    band_power_db(&s, &edges_hz)
}

fn band_power_db(s: &Sample, edges: &[f32]) -> anyhow::Result<Vec<f32>> {
    if edges.len() < 2 {
        bail!("at least two band edges are needed");
    }
    if edges.iter().any(|e| !e.is_finite() || *e < 0.0) || edges.windows(2).any(|w| w[1] <= w[0]) {
        bail!("band edges must be rising frequencies in Hz");
    }
    let x = mir::mono(s);
    let n = BAND_FFT;
    let total = x.len().div_ceil(n).max(1);
    let picks: Vec<usize> = if total <= BAND_MAX_FRAMES { (0..total).collect() } else { (0..BAND_MAX_FRAMES).map(|k| k * total / BAND_MAX_FRAMES).collect() };
    let window = mir::hann(n);
    let fft = mir::forward(n);
    let mut input = fft.make_input_vec();
    let mut spectrum = fft.make_output_vec();
    let mut power = vec![0.0f64; n / 2 + 1];
    let silence = 10f64.powf(BAND_SILENCE_DB / 20.0);
    let mut frames = 0usize;
    for f in picks {
        let start = f * n;
        let seg = &x[start.min(x.len())..(start + n).min(x.len())];
        let rms = (seg.iter().map(|v| (*v as f64).powi(2)).sum::<f64>() / n as f64).sqrt();
        if seg.is_empty() || rms.is_nan() || rms < silence {
            continue;
        }
        input.fill(0.0);
        for ((d, v), w) in input.iter_mut().zip(seg).zip(&window) {
            *d = v * w;
        }
        if fft.process(&mut input, &mut spectrum).is_err() {
            continue;
        }
        for (p, c) in power.iter_mut().zip(&spectrum) {
            *p += c.norm_sqr() as f64;
        }
        frames += 1;
    }
    // One-sided power, normalised by the window's gain.
    let wsum: f64 = window.iter().map(|w| *w as f64).sum();
    let scale = if frames > 0 { 2.0 / (wsum * wsum * frames as f64) } else { 0.0 };
    let hz_per_bin = s.sample_rate.max(1) as f64 / n as f64;
    let bins = power.len();
    let floor = |p: f64| if p.is_finite() && p > 1e-12 { (10.0 * p.log10()).max(-120.0) as f32 } else { -120.0 };
    Ok(edges
        .windows(2)
        .map(|e| {
            let lo = (e[0] as f64 / hz_per_bin).ceil() as usize;
            let hi = ((e[1] as f64 / hz_per_bin).ceil() as usize).min(bins);
            let mean = if lo < hi {
                power[lo..hi].iter().sum::<f64>() / (hi - lo) as f64
            } else {
                // Narrower than a bin (or above Nyquist): the nearest bin.
                let centre = ((e[0] as f64 + e[1] as f64) * 0.5 / hz_per_bin).round() as usize;
                power[centre.min(bins - 1)]
            };
            floor(mean * scale)
        })
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(sr: u32, hz: f64, secs: f64, amp: f32) -> Vec<f32> {
        (0..(sr as f64 * secs) as usize).map(|i| (2.0 * std::f64::consts::PI * hz * i as f64 / sr as f64).sin() as f32 * amp).collect()
    }

    #[test]
    fn a_sine_is_loudest_in_its_band() {
        let edges = vec![20.0, 200.0, 500.0, 800.0, 1200.0, 2000.0, 5000.0, 20_000.0];
        // Two seconds of 1 kHz, then a long silence that must not count.
        let mut x = tone(48_000, 1000.0, 2.0, 0.5);
        x.extend(std::iter::repeat_n(0.0, 48_000 * 4));
        let s = Sample { id: "test:band-sine".into(), name: "sine".into(), sample_rate: 48_000, channels: vec![x.clone(), x] };
        controller::lock().bank.insert(s.id.clone(), Arc::new(s));
        let db = band_levels("test:band-sine".into(), edges.clone()).unwrap();
        assert_eq!(db.len(), edges.len() - 1);
        let loudest = 3;
        for (i, v) in db.iter().enumerate().filter(|(i, _)| *i != loudest) {
            assert!(db[loudest] > v + 30.0, "band {i}: {v} dB vs {} dB", db[loudest]);
        }
        // Silence is skipped: the level matches the tone alone.
        let alone = Sample { id: "x".into(), name: "x".into(), sample_rate: 48_000, channels: vec![tone(48_000, 1000.0, 2.0, 0.5)] };
        let a = band_power_db(&alone, &edges).unwrap();
        assert!((a[loudest] - db[loudest]).abs() < 0.5, "{} vs {}", a[loudest], db[loudest]);
        // A band narrower than a bin, and nothing but silence.
        let narrow = band_power_db(&alone, &[999.0, 1001.0]).unwrap();
        assert!(narrow[0] > db[loudest]);
        let quiet = Sample { id: "q".into(), name: "q".into(), sample_rate: 48_000, channels: vec![vec![0.0; 10_000]] };
        assert_eq!(band_power_db(&quiet, &edges).unwrap(), vec![-120.0; 7]);
        // Bad requests.
        assert!(band_levels("test:nope".into(), edges.clone()).is_err());
        assert!(band_power_db(&alone, &[100.0]).is_err());
        assert!(band_power_db(&alone, &[100.0, 50.0]).is_err());
        assert!(band_power_db(&alone, &[100.0, f32::NAN]).is_err());
    }

    #[test]
    fn band_levels_of_a_file() {
        let dir = std::env::temp_dir().join(format!("mm6_bands_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("tone.wav");
        let spec = hound::WavSpec { channels: 1, sample_rate: 44_100, bits_per_sample: 32, sample_format: hound::SampleFormat::Float };
        let mut w = hound::WavWriter::create(&path, spec).unwrap();
        for v in tone(44_100, 3000.0, 1.0, 0.3) {
            w.write_sample(v).unwrap();
        }
        w.finalize().unwrap();
        let db = band_levels_file(path.display().to_string(), vec![100.0, 1000.0, 2500.0, 4000.0, 10_000.0]).unwrap();
        assert!(db[2] > db[0] + 30.0 && db[2] > db[1] + 30.0 && db[2] > db[3] + 30.0, "{db:?}");
        assert!(band_levels_file(dir.join("missing.wav").display().to_string(), vec![1.0, 2.0]).is_err());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn kiln_load_reads_a_file_and_reports() {
        let dir = std::env::temp_dir().join(format!("mm6_kiln_api_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("My Amp.nam");
        let text = r#"{"version": "0.5.4", "architecture": "Linear", "config": {"receptive_field": 2, "bias": false}, "weights": [1.0, 0.5], "sample_rate": 44100}"#;
        std::fs::write(&path, text).unwrap();
        let info = kiln_load(990_001, path.display().to_string()).unwrap();
        assert_eq!((info.name.as_str(), info.architecture.as_str(), info.sample_rate, info.params), ("My Amp", "Linear", 44_100, 2));
        assert!(info.resampled, "44.1 kHz model against a 48 kHz (or running) engine");
        kiln_clear(990_001).unwrap();
        std::fs::write(&path, "{\"architecture\": \"WaveNet\"}").unwrap();
        assert!(kiln_load(990_001, path.display().to_string()).is_err());
        assert!(kiln_load(990_001, dir.join("missing.nam").display().to_string()).is_err());
        std::fs::remove_dir_all(&dir).ok();
    }
}
