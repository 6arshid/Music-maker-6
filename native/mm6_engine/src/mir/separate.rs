//! Basic stem separation (signal processing, no trained model).
//!
//! STFT with a Hann window of ~93 ms (4096 at 44.1/48 kHz, scaled with
//! the rate), hop = window/4, phase kept. Harmonic/percussive separation
//! by median filtering (Fitzgerald 2010) of the mono magnitude: 17 frames
//! across time (≈ 0.4 s) for the harmonic estimate, 17 bins across
//! frequency (≈ 180 Hz) for the percussive one, combined into soft Wiener
//! masks H = Ĥ²/(Ĥ² + P̂²), P = 1 − H. The same masks apply to both
//! channels, so the stereo image is kept. Stems:
//!
//! - drums = P;
//! - bass = H below ~180 Hz (raised-cosine crossover 150–220 Hz);
//! - vocals = H above the bass crossover and below ~8 kHz, times a
//!   centre mask: per bin (2·Re(L·R̄) / (|L|² + |R|²))⁶, which keeps what is
//!   panned to the middle and in phase. A mono file has no panning cue, so
//!   there the centre mask is replaced by a weak spectral-flux weight (0.5
//!   for steady partials up to 1 for changing ones) — mono "vocals" are
//!   mostly "the harmonic midrange";
//! - other = mix − vocals − drums − bass, computed in the time domain, so
//!   the four stems add up to the mix exactly (to float rounding);
//! - kick = drums below ~150 Hz (crossover 100–200 Hz), snare = drums
//!   between that and ~5 kHz, hi-hat = drums − kick − snare (above ~5 kHz
//!   with a 4–6 kHz crossover; cymbals included), so the three add up to
//!   drums.
//!
//! Processing streams through the file with a 17-frame delay, so memory
//! stays small for long files; stems are written as they become final.
//!
//! Limits, honestly: this separates by sound *type* (sustained vs. hits),
//! *register* and *panning*, not by instrument. Centre-panned guitars,
//! keys and pads leak into "vocals"; vocal consonants and plucked attacks
//! leak into "drums"; reverb stays mostly in "other". Guitar, piano or
//! string stems cannot be separated at all without a trained model.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

use anyhow::{bail, Result};
use realfft::num_complex::Complex;

use super::{forward, hann, inverse, median, pow2_near};
use crate::sample::Sample;

pub const VOCALS: u8 = 0;
pub const DRUMS: u8 = 1;
pub const BASS: u8 = 2;
pub const OTHER: u8 = 3;
pub const KICK: u8 = 4;
pub const SNARE: u8 = 5;
pub const HIHAT: u8 = 6;
/// Number of stem kinds.
pub const KINDS: usize = 7;

const LABELS: [&str; KINDS] = ["Vocals", "Drums", "Bass", "Other", "Kick", "Snare", "Hi-hat"];
const MEDIAN_LEN: usize = 17;
const HALF: usize = MEDIAN_LEN / 2;

/// File-name label of a stem kind.
pub fn stem_label(kind: u8) -> &'static str {
    LABELS.get(kind as usize).copied().unwrap_or("Stem")
}

/// Progress (0..1000) and cancellation of one run.
pub struct Control<'a> {
    pub cancel: &'a AtomicBool,
    pub progress: &'a AtomicU32,
}

/// 1 below `a` Hz, 0 above `b`, raised cosine in between.
fn fall(f: f64, a: f64, b: f64) -> f32 {
    if f <= a {
        1.0
    } else if f >= b {
        0.0
    } else {
        (0.5 + 0.5 * (std::f64::consts::PI * (f - a) / (b - a)).cos()) as f32
    }
}

/// One overlap-add accumulator.
struct Ola(Vec<f32>);

impl Ola {
    fn add(&mut self, frame: &[f32]) {
        for (a, v) in self.0.iter_mut().zip(frame) {
            *a += v;
        }
    }

    /// Takes the first `hop` (final) samples and shifts the rest.
    fn pop(&mut self, hop: usize, out: &mut [f32]) {
        out.copy_from_slice(&self.0[..hop]);
        self.0.copy_within(hop.., 0);
        let n = self.0.len();
        self.0[n - hop..].fill(0.0);
    }
}

/// Separates `s` into the stem kinds `kinds`. `sink(kind, block)` receives
/// each requested stem's audio (interleaved like the source) in order,
/// block by block. Returns the peak (linear) of every kind (0 for kinds
/// not requested). Fails with "cancelled" when `ctl.cancel` is set.
pub fn separate_with(s: &Sample, kinds: &[u8], ctl: &Control, sink: &mut dyn FnMut(u8, &[f32]) -> Result<()>) -> Result<[f32; KINDS]> {
    let want = |k: u8| kinds.contains(&k);
    let chans = s.channels.len();
    if chans == 0 || chans > 2 {
        bail!("unsupported channel count {chans}");
    }
    let len = s.frames();
    let sr = s.sample_rate.max(1) as f64;
    let n = pow2_near(4096.0 * sr / 44_100.0).clamp(512, 16_384);
    let hop = n / 4;
    let bins = n / 2 + 1;
    let bin_hz = sr / n as f64;
    let win = hann(n);
    // realfft's inverse is unnormalized (×n); Σ w² over the overlap is 1.5.
    let norm = 1.0 / (n as f32 * 1.5);
    let total = if len == 0 { 0 } else { (len + n - hop).div_ceil(hop) };

    // Stems computed in the frequency domain, in this order.
    let fd: Vec<u8> = [
        (VOCALS, want(VOCALS) || want(OTHER)),
        (DRUMS, want(DRUMS) || want(OTHER) || want(HIHAT)),
        (BASS, want(BASS) || want(OTHER)),
        (KICK, want(KICK) || want(HIHAT)),
        (SNARE, want(SNARE) || want(HIHAT)),
    ]
    .into_iter()
    .filter(|v| v.1)
    .map(|v| v.0)
    .collect();
    let freq: Vec<f64> = (0..bins).map(|k| k as f64 * bin_hz).collect();
    let bass_lp: Vec<f32> = freq.iter().map(|&f| fall(f, 150.0, 220.0)).collect();
    let voc_band: Vec<f32> = freq.iter().zip(&bass_lp).map(|(&f, lp)| (1.0 - lp) * fall(f, 7000.0, 9000.0)).collect();
    let kick_lp: Vec<f32> = freq.iter().map(|&f| fall(f, 100.0, 200.0)).collect();
    let snare_band: Vec<f32> = freq.iter().zip(&kick_lp).map(|(&f, k)| (1.0 - k) * fall(f, 4000.0, 6000.0)).collect();

    let fwd = forward(n);
    let inv = inverse(n);
    let mut input = fwd.make_input_vec();
    let mut fscratch = fwd.make_scratch_vec();
    let mut iscratch = inv.make_scratch_vec();
    let mut spec_ring = vec![vec![Complex::new(0.0f32, 0.0); chans * bins]; MEDIAN_LEN];
    let mut mag_ring = vec![vec![0.0f32; bins]; MEDIAN_LEN];
    let mut perc_ring = vec![vec![0.0f32; bins]; MEDIAN_LEN];
    let mut ola: Vec<Ola> = (0..fd.len() * chans).map(|_| Ola(vec![0.0; n])).collect();
    let mut y = vec![Complex::new(0.0f32, 0.0); bins];
    let mut frame = vec![0.0f32; n];
    let mut harm = vec![0.0f32; bins];
    let mut masks = vec![vec![0.0f32; bins]; fd.len()];
    let mut tmp = [0.0f32; MEDIAN_LEN];
    let mut fwin: Vec<f32> = Vec::with_capacity(MEDIAN_LEN);
    // Final time-domain blocks: [fd stem][channel][hop].
    let mut blocks = vec![vec![vec![0.0f32; hop]; chans]; fd.len()];
    let mut out = vec![0.0f32; hop * chans];
    let mut peaks = [0.0f32; KINDS];
    let mut pos = [None::<usize>; KINDS];
    for (i, &k) in fd.iter().enumerate() {
        pos[k as usize] = Some(i);
    }

    for j in 0..total + HALF {
        if ctl.cancel.load(Ordering::Relaxed) {
            bail!("cancelled");
        }
        let slot = j % MEDIAN_LEN;
        if j < total {
            let start = (j * hop) as isize - (n - hop) as isize;
            for c in 0..chans {
                let x = &s.channels[c];
                for (i, v) in input.iter_mut().enumerate() {
                    let p = start + i as isize;
                    *v = if p >= 0 && (p as usize) < len { x[p as usize] * win[i] } else { 0.0 };
                }
                let dst = &mut spec_ring[slot][c * bins..(c + 1) * bins];
                if fwd.process_with_scratch(&mut input, dst, &mut fscratch).is_err() {
                    dst.fill(Complex::new(0.0, 0.0));
                }
            }
            let sp = &spec_ring[slot];
            for k in 0..bins {
                let e: f32 = (0..chans).map(|c| sp[c * bins + k].norm_sqr()).sum();
                mag_ring[slot][k] = (e / chans as f32).sqrt();
            }
            let m = &mag_ring[slot];
            for k in 0..bins {
                fwin.clear();
                fwin.extend_from_slice(&m[k.saturating_sub(HALF)..(k + HALF + 1).min(bins)]);
                perc_ring[slot][k] = median(&mut fwin);
            }
        } else {
            spec_ring[slot].fill(Complex::new(0.0, 0.0));
            mag_ring[slot].fill(0.0);
            perc_ring[slot].fill(0.0);
        }
        if j < HALF {
            continue;
        }
        // Frame q is now centred in the ring.
        let q = j - HALF;
        let qs = q % MEDIAN_LEN;
        let prev = (q + MEDIAN_LEN - 2) % MEDIAN_LEN;
        for (k, h) in harm.iter_mut().enumerate() {
            for (i, t) in tmp.iter_mut().enumerate() {
                *t = mag_ring[i][k];
            }
            *h = median(&mut tmp);
        }
        let sp = &spec_ring[qs];
        for k in 0..bins {
            let (hm, pm) = (harm[k] * harm[k], perc_ring[qs][k] * perc_ring[qs][k]);
            let h = if hm + pm > 1e-24 { hm / (hm + pm) } else { 0.5 };
            let p = 1.0 - h;
            let weight = if chans == 2 {
                let (l, r) = (sp[k], sp[bins + k]);
                let e = l.norm_sqr() + r.norm_sqr();
                if e > 1e-24 {
                    (2.0 * (l * r.conj()).re / e).max(0.0).powi(6)
                } else {
                    0.0
                }
            } else {
                let (a, b) = (mag_ring[qs][k], mag_ring[prev][k]);
                0.5 + 0.5 * ((a - b).abs() / (0.5 * (a + b) + 1e-12)).min(1.0)
            };
            for (mi, &kind) in fd.iter().enumerate() {
                masks[mi][k] = match kind {
                    VOCALS => h * voc_band[k] * weight,
                    DRUMS => p,
                    BASS => h * bass_lp[k],
                    KICK => p * kick_lp[k],
                    _ => p * snare_band[k],
                };
            }
        }
        for (mi, mask) in masks.iter().enumerate() {
            for c in 0..chans {
                let x = &sp[c * bins..(c + 1) * bins];
                for ((yv, xv), m) in y.iter_mut().zip(x).zip(mask) {
                    *yv = xv * *m;
                }
                y[0].im = 0.0;
                y[bins - 1].im = 0.0;
                if inv.process_with_scratch(&mut y, &mut frame, &mut iscratch).is_err() {
                    frame.fill(0.0);
                }
                for (v, w) in frame.iter_mut().zip(&win) {
                    *v *= w * norm;
                }
                let o = &mut ola[mi * chans + c];
                o.add(&frame);
                o.pop(hop, &mut blocks[mi][c]);
            }
        }
        // Samples [start, start + hop) are final.
        let start = (q * hop) as isize - (n - hop) as isize;
        let from = (-start).max(0) as usize;
        let to = ((len as isize - start).min(hop as isize)).max(0) as usize;
        if from < to {
            for kind in 0..KINDS as u8 {
                if !want(kind) {
                    continue;
                }
                let count = to - from;
                for c in 0..chans {
                    for i in from..to {
                        let get = |k: u8| pos[k as usize].map_or(0.0, |mi| blocks[mi][c][i]);
                        let v = match kind {
                            OTHER => s.channels[c][(start + i as isize) as usize] - get(VOCALS) - get(DRUMS) - get(BASS),
                            HIHAT => get(DRUMS) - get(KICK) - get(SNARE),
                            k => get(k),
                        };
                        out[(i - from) * chans + c] = v;
                    }
                }
                let block = &out[..count * chans];
                let pk = block.iter().fold(0.0f32, |m, v| m.max(v.abs()));
                peaks[kind as usize] = peaks[kind as usize].max(pk);
                sink(kind, block)?;
            }
        }
        ctl.progress.store(((q + 1) * 1000 / total.max(1)) as u32, Ordering::Relaxed);
    }
    ctl.progress.store(1000, Ordering::Relaxed);
    Ok(peaks)
}

static BUSY: AtomicBool = AtomicBool::new(false);
static CANCEL: AtomicBool = AtomicBool::new(false);
static PROGRESS: AtomicU32 = AtomicU32::new(0);

/// Progress of the running (or last) separation, 0..1.
pub fn progress() -> f32 {
    PROGRESS.load(Ordering::Relaxed) as f32 / 1000.0
}

/// Asks the running separation to stop.
pub fn cancel() {
    CANCEL.store(true, Ordering::Relaxed);
}

/// A written stem.
#[derive(Debug, Clone)]
pub struct StemOut {
    pub kind: u8,
    pub path: String,
    pub peak_db: f64,
}

struct Busy;

impl Drop for Busy {
    fn drop(&mut self) {
        BUSY.store(false, Ordering::Release);
    }
}

/// Characters that cannot be in a file name on Windows (and `/`).
fn safe_name(name: &str) -> String {
    let s: String = name.chars().map(|c| if r#"\/:*?"<>|"#.contains(c) || c.is_control() { '_' } else { c }).collect();
    let s = s.trim().trim_end_matches('.').to_owned();
    if s.is_empty() {
        "audio".to_owned()
    } else {
        s
    }
}

type Writer = hound::WavWriter<std::io::BufWriter<crate::vfs::File>>;

/// Separates `s` and writes each requested stem as a 32-bit float WAV
/// `<name> - <Stem>.wav` in `out_dir`. One run at a time; [`cancel`]
/// stops it (the partial files are removed).
pub fn separate_to_files(s: &Sample, out_dir: &str, kinds: &[u8]) -> Result<Vec<StemOut>> {
    let mut kinds: Vec<u8> = kinds.to_vec();
    kinds.sort_unstable();
    kinds.dedup();
    if kinds.is_empty() {
        bail!("no stems requested");
    }
    if let Some(k) = kinds.iter().find(|k| **k as usize >= KINDS) {
        bail!("unknown stem kind {k}");
    }
    if BUSY.swap(true, Ordering::Acquire) {
        bail!("a separation is already running");
    }
    let _busy = Busy;
    CANCEL.store(false, Ordering::Relaxed);
    PROGRESS.store(0, Ordering::Relaxed);
    crate::vfs::create_dir_all(out_dir)?;
    let base = safe_name(&s.name);
    let spec = hound::WavSpec { channels: s.channels.len() as u16, sample_rate: s.sample_rate, bits_per_sample: 32, sample_format: hound::SampleFormat::Float };
    let mut paths: Vec<(u8, String)> = Vec::new();
    let mut writers: Vec<Option<Writer>> = (0..KINDS).map(|_| None).collect();
    let mut opened = || -> Result<()> {
        for &k in &kinds {
            let path = std::path::Path::new(out_dir).join(format!("{base} - {}.wav", stem_label(k)));
            let file = crate::vfs::File::create(&path).map_err(|e| anyhow::anyhow!("cannot write {}: {e}", path.display()))?;
            writers[k as usize] = Some(hound::WavWriter::new(std::io::BufWriter::with_capacity(1 << 20, file), spec)?);
            paths.push((k, path.display().to_string()));
        }
        Ok(())
    };
    let result = opened().and_then(|_| {
        let ctl = Control { cancel: &CANCEL, progress: &PROGRESS };
        separate_with(s, &kinds, &ctl, &mut |kind, block| {
            if let Some(w) = writers[kind as usize].as_mut() {
                for v in block {
                    w.write_sample(*v)?;
                }
            }
            Ok(())
        })
    });
    let result = result.and_then(|peaks| {
        for w in writers.iter_mut() {
            if let Some(w) = w.take() {
                w.finalize()?;
            }
        }
        Ok(peaks)
    });
    match result {
        Ok(peaks) => Ok(paths.into_iter().map(|(kind, path)| StemOut { kind, path, peak_db: super::db(peaks[kind as usize] as f64) }).collect()),
        Err(e) => {
            writers.clear();
            for (_, p) in &paths {
                crate::vfs::remove_file(p).ok();
            }
            Err(e)
        }
    }
}

/// Tests that use the global separation state take turns.
#[cfg(test)]
pub(crate) fn tests_serial() -> std::sync::MutexGuard<'static, ()> {
    static SERIAL: std::sync::Mutex<()> = std::sync::Mutex::new(());
    SERIAL.lock().unwrap_or_else(|p| p.into_inner())
}

#[cfg(test)]
mod tests {
    use super::super::testsig::{sample, Noise};
    use super::*;
    use std::f64::consts::TAU;


    /// Runs a separation into memory: planar stems per kind.
    fn split(s: &Sample, kinds: &[u8]) -> Vec<Vec<Vec<f32>>> {
        let (cancel, progress) = (AtomicBool::new(false), AtomicU32::new(0));
        let chans = s.channels.len();
        let mut out = vec![vec![Vec::new(); chans]; KINDS];
        separate_with(s, kinds, &Control { cancel: &cancel, progress: &progress }, &mut |k, block| {
            for f in block.chunks(chans) {
                for (c, v) in f.iter().enumerate() {
                    out[k as usize][c].push(*v);
                }
            }
            Ok(())
        })
        .unwrap();
        assert_eq!(progress.load(Ordering::Relaxed), 1000);
        out
    }

    fn all() -> Vec<u8> {
        (0..KINDS as u8).collect()
    }

    fn dot(a: &[f32], b: &[f32]) -> f64 {
        a.iter().zip(b).map(|(x, y)| (*x as f64) * (*y as f64)).sum()
    }

    /// Mix: a centred 440 Hz tone, a 55 Hz bass tone and noise bursts.
    fn mix(sr: f64, secs: f64) -> (Vec<f32>, Vec<f32>, Vec<f32>) {
        let n = (sr * secs) as usize;
        let tone: Vec<f32> = (0..n).map(|i| (0.3 * (TAU * 440.0 * i as f64 / sr).sin()) as f32).collect();
        let bass: Vec<f32> = (0..n).map(|i| (0.3 * (TAU * 55.0 * i as f64 / sr).sin()) as f32).collect();
        let mut bursts = vec![0.0f32; n];
        let mut nz = Noise::new(8);
        let mut t = 0.25;
        while t < secs - 0.1 {
            let s0 = (t * sr) as usize;
            for i in 0..(0.03 * sr) as usize {
                bursts[s0 + i] = nz.next() * 0.6 * (-(i as f64) / (0.008 * sr)).exp() as f32;
            }
            t += 0.5;
        }
        (tone, bass, bursts)
    }

    #[test]
    fn stems_sum_to_the_mix_and_drum_parts_to_drums() {
        let sr = 44_100.0;
        let (tone, bass, bursts) = mix(sr, 3.0);
        let mut nz = Noise::new(5);
        let l: Vec<f32> = (0..tone.len()).map(|i| tone[i] + bass[i] + bursts[i] + 0.02 * nz.next()).collect();
        let r: Vec<f32> = (0..tone.len()).map(|i| tone[i] + bass[i] + 0.7 * bursts[i]).collect();
        let s = sample(44_100, vec![l, r]);
        let st = split(&s, &all());
        for c in 0..2 {
            assert_eq!(st[OTHER as usize][c].len(), s.frames());
            let mut err = 0.0f32;
            let mut derr = 0.0f32;
            for i in 0..s.frames() {
                let sum = st[0][c][i] + st[1][c][i] + st[2][c][i] + st[3][c][i];
                err = err.max((sum - s.channels[c][i]).abs());
                let d = st[4][c][i] + st[5][c][i] + st[6][c][i];
                derr = derr.max((d - st[1][c][i]).abs());
            }
            assert!(err < 1e-4 && derr < 1e-4, "errors {err} {derr}");
            for (k, stem) in st.iter().enumerate() {
                assert!(stem[c].iter().all(|v| v.is_finite()), "stem {k} has NaN");
            }
        }
    }

    #[test]
    fn tones_go_to_harmonic_stems_bass_to_bass_and_bursts_to_drums() {
        for sr in [44_100.0, 22_050.0, 96_000.0] {
            let (tone, bass, bursts) = mix(sr, 3.0);
            let x: Vec<f32> = (0..tone.len()).map(|i| tone[i] + bass[i] + bursts[i]).collect();
            // Stereo (centred) and mono.
            for s in [sample(sr as u32, vec![x.clone(), x.clone()]), sample(sr as u32, vec![x.clone()])] {
                let st = split(&s, &all());
                let c = 0;
                let get = |k: u8| &st[k as usize][c];
                let harmonic: Vec<f32> = (0..x.len()).map(|i| get(VOCALS)[i] + get(OTHER)[i]).collect();
                let tone_share = dot(&harmonic, &tone) / dot(&tone, &tone);
                let bass_share = dot(get(BASS), &bass) / dot(&bass, &bass);
                let burst_share = dot(get(DRUMS), &bursts) / dot(&bursts, &bursts);
                assert!(tone_share > 0.8, "{sr}/{}: tone {tone_share:.2}", s.channels.len());
                assert!(bass_share > 0.8, "{sr}/{}: bass {bass_share:.2}", s.channels.len());
                assert!(burst_share > 0.5, "{sr}/{}: bursts {burst_share:.2}", s.channels.len());
                // A centred tone in stereo counts as vocals.
                if s.channels.len() == 2 {
                    let v = dot(get(VOCALS), &tone) / dot(&tone, &tone);
                    assert!(v > 0.7, "vocals share {v:.2}");
                }
                // Bursts are mostly broadband: the hi-hat band holds a good part.
                assert!(dot(get(HIHAT), &bursts) > 0.0);
            }
        }
    }

    #[test]
    fn silence_and_short_files_are_finite() {
        for len in [0usize, 1, 100, 5000] {
            let s = sample(44_100, vec![vec![0.0; len], vec![0.0; len]]);
            let st = split(&s, &all());
            assert!(st.iter().flatten().all(|ch| ch.len() == len && ch.iter().all(|v| v.is_finite())));
        }
        let s = sample(8000, vec![vec![0.5; 300]]);
        let st = split(&s, &[OTHER, KICK]);
        assert_eq!(st[OTHER as usize][0].len(), 300);
        assert!(st[DRUMS as usize][0].is_empty(), "not requested");
    }

    #[test]
    fn files_are_written_and_a_run_can_be_cancelled() {
        let _g = tests_serial();
        let dir = std::env::temp_dir().join(format!("mm6_stems_{}", std::process::id()));
        let sr = 22_050.0;
        let (tone, bass, bursts) = mix(sr, 2.0);
        let x: Vec<f32> = (0..tone.len()).map(|i| tone[i] + bass[i] + bursts[i]).collect();
        let mut s = sample(22_050, vec![x.clone(), x]);
        s.name = "My: song?".into();
        let out = separate_to_files(&s, &dir.display().to_string(), &[DRUMS, VOCALS, OTHER, BASS, DRUMS]).unwrap();
        assert_eq!(out.iter().map(|o| o.kind).collect::<Vec<_>>(), vec![VOCALS, DRUMS, BASS, OTHER]);
        assert!((progress() - 1.0).abs() < 1e-6);
        let mut sum = vec![0.0f32; s.frames() * 2];
        for o in &out {
            assert!(o.path.ends_with(&format!("My_ song_ - {}.wav", stem_label(o.kind))), "{}", o.path);
            // Identical channels: the whole harmonic midrange is "centre",
            // so "other" is left nearly empty.
            assert!(o.peak_db < 6.0 && (o.kind == OTHER || o.peak_db > -40.0), "{} {} dB", o.kind, o.peak_db);
            let mut r = hound::WavReader::open(&o.path).unwrap();
            assert_eq!(r.spec().sample_format, hound::SampleFormat::Float);
            assert_eq!(r.spec().channels, 2);
            for (a, v) in sum.iter_mut().zip(r.samples::<f32>()) {
                *a += v.unwrap();
            }
        }
        let err = sum.iter().enumerate().map(|(i, v)| (v - s.channels[i % 2][i / 2]).abs()).fold(0.0f32, f32::max);
        assert!(err < 1e-4, "sum error {err}");
        assert!(separate_to_files(&s, &dir.display().to_string(), &[]).is_err());
        assert!(separate_to_files(&s, &dir.display().to_string(), &[9]).is_err());

        // Cancel: a long file stops promptly with "cancelled"; files removed.
        let long = sample(44_100, vec![vec![0.1; 44_100 * 600]]);
        let d2 = dir.join("cancel");
        let d2s = d2.display().to_string();
        PROGRESS.store(0, Ordering::Relaxed);
        let worker = std::thread::spawn(move || separate_to_files(&long, &d2s, &[DRUMS]));
        let t0 = std::time::Instant::now();
        while progress() <= 0.0 && t0.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(2));
        }
        // Busy while running.
        assert!(separate_to_files(&s, &dir.display().to_string(), &[DRUMS]).unwrap_err().to_string().contains("already running"));
        cancel();
        let t1 = std::time::Instant::now();
        let err = worker.join().unwrap().unwrap_err();
        assert_eq!(err.to_string(), "cancelled");
        assert!(t1.elapsed().as_millis() < 2000, "took {:?}", t1.elapsed());
        assert!(progress() < 1.0);
        assert!(!d2.join("test - Drums.wav").exists());
        std::fs::remove_dir_all(&dir).ok();
    }
}
