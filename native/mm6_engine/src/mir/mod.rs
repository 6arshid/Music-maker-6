//! Music information retrieval: offline analysis of decoded audio.
//!
//! Everything here reads a whole [`Sample`] at once on a worker thread
//! (never the audio thread) and may allocate freely. The pieces:
//!
//! - [`tempo`]: spectral-flux onset envelope (~10 ms hop), comb-filtered
//!   autocorrelation with a log-normal prior around 120 BPM, an off-beat
//!   test against octave errors, dynamic-programming beat tracking and a
//!   straight-line fit through the beats for a fractional BPM.
//! - [`key`]: a tuning-corrected chromagram from interpolated spectral
//!   peaks (27.5 Hz–5 kHz) correlated with Krumhansl–Kessler profiles.
//! - [`chords`]: beat-synchronous chroma against seven chord templates,
//!   smoothed by a Viterbi pass; names spelled after the detected key.
//! - [`loudness`]: sample peak, 4× oversampled true peak, RMS, integrated
//!   loudness (ITU-R BS.1770-4) and clipping runs.
//! - [`declip`]: least-squares autoregressive interpolation of clipped runs.
//! - [`transcribe`]: audio to notes (melody, basic polyphony, drums).
//! - [`separate`]: median-filter HPSS stem separation.
//!
//! Limits shared by all of them: they are signal processing, not trained
//! models, and are tuned for typical popular music. Tempo assumes a
//! steady pulse; key assumes one key for the whole file; transcription
//! and separation are basic (see each module).

use std::f64::consts::PI;
use std::sync::{Arc, Mutex, OnceLock};

use realfft::num_complex::Complex;
use realfft::{ComplexToReal, RealFftPlanner, RealToComplex};

use crate::sample::Sample;

pub mod chords;
pub mod declip;
pub mod key;
pub mod loudness;
pub mod separate;
pub mod tempo;
pub mod transcribe;

/// Floor of every level reported in dB (silence).
pub const DB_FLOOR: f64 = -120.0;

/// Linear amplitude → dB, floored at [`DB_FLOOR`].
pub fn db(lin: f64) -> f64 {
    if lin.is_finite() && lin > 1e-6 {
        20.0 * lin.log10()
    } else {
        DB_FLOOR
    }
}

fn planner() -> &'static Mutex<RealFftPlanner<f32>> {
    static P: OnceLock<Mutex<RealFftPlanner<f32>>> = OnceLock::new();
    P.get_or_init(|| Mutex::new(RealFftPlanner::new()))
}

pub(crate) fn forward(n: usize) -> Arc<dyn RealToComplex<f32>> {
    crate::threads::lock(planner()).plan_fft_forward(n)
}

pub(crate) fn inverse(n: usize) -> Arc<dyn ComplexToReal<f32>> {
    crate::threads::lock(planner()).plan_fft_inverse(n)
}

/// Periodic Hann window.
pub(crate) fn hann(n: usize) -> Vec<f32> {
    (0..n).map(|i| (0.5 - 0.5 * (2.0 * PI * i as f64 / n as f64).cos()) as f32).collect()
}

/// The power of two nearest to `x` (in log terms), 64..=65536.
pub(crate) fn pow2_near(x: f64) -> usize {
    let e = x.max(1.0).log2().round().clamp(6.0, 16.0) as u32;
    1usize << e
}

/// Average of all channels.
pub(crate) fn mono(s: &Sample) -> Vec<f32> {
    let n = s.frames();
    match s.channels.len() {
        0 => Vec::new(),
        1 => s.channels[0].clone(),
        c => {
            let g = 1.0 / c as f32;
            (0..n).map(|i| s.channels.iter().map(|ch| ch[i]).sum::<f32>() * g).collect()
        }
    }
}

/// Dot product with eight accumulators (lets the compiler vectorize).
#[inline]
pub(crate) fn dot(a: &[f32], b: &[f32]) -> f32 {
    let n = a.len().min(b.len());
    let (a, b) = (&a[..n], &b[..n]);
    let mut acc = [0.0f32; 8];
    let (ca, ra) = a.as_chunks::<8>();
    let (cb, rb) = b.as_chunks::<8>();
    for (x, y) in ca.iter().zip(cb) {
        for i in 0..8 {
            acc[i] += x[i] * y[i];
        }
    }
    let tail: f32 = ra.iter().zip(rb).map(|(x, y)| x * y).sum();
    acc.iter().sum::<f32>() + tail
}

/// Low-passes (windowed sinc at 0.9 × the new Nyquist) and keeps every
/// `factor`-th sample.
pub(crate) fn decimate(x: &[f32], factor: usize) -> Vec<f32> {
    if factor <= 1 {
        return x.to_vec();
    }
    let half = 12 * factor;
    let len = 2 * half + 1;
    let fc = 0.45 / factor as f64;
    let mut h: Vec<f32> = (0..len)
        .map(|i| {
            let k = i as f64 - half as f64;
            let sinc = if k == 0.0 { 2.0 * fc } else { (2.0 * PI * fc * k).sin() / (PI * k) };
            let t = i as f64 / (len - 1) as f64;
            let w = 0.42 - 0.5 * (2.0 * PI * t).cos() + 0.08 * (4.0 * PI * t).cos();
            (sinc * w) as f32
        })
        .collect();
    let sum: f32 = h.iter().sum();
    h.iter_mut().for_each(|v| *v /= sum);
    let out_len = x.len().div_ceil(factor);
    let mut out = Vec::with_capacity(out_len);
    for i in 0..out_len {
        let c = i * factor;
        if c >= half && c + half < x.len() {
            out.push(dot(&x[c - half..=c + half], &h));
        } else {
            let mut acc = 0.0f32;
            for (j, hv) in h.iter().enumerate() {
                let p = c as isize + j as isize - half as isize;
                if p >= 0 && (p as usize) < x.len() {
                    acc += x[p as usize] * hv;
                }
            }
            out.push(acc);
        }
    }
    out
}

/// Mono mixdown decimated by an integer factor to about `target` Hz (no
/// lower than `target`): (signal, its rate).
pub(crate) fn mono_at(s: &Sample, target: f64) -> (Vec<f32>, f64) {
    let sr = s.sample_rate.max(1) as f64;
    let factor = ((sr / target).floor() as usize).max(1);
    (decimate(&mono(s), factor), sr / factor as f64)
}

/// Number of STFT frames centred on 0, hop, 2·hop, … covering `len`.
pub(crate) fn frame_count(len: usize, hop: usize) -> usize {
    if len == 0 {
        0
    } else {
        len / hop.max(1) + 1
    }
}

/// Short-time magnitude spectra of `x`: frame `t` is centred on sample
/// `t·hop` (zero padded at both ends). `f(t, mags)` sees `n/2 + 1`
/// magnitudes scaled so a full-scale sine reads about 1 in its peak bin.
pub(crate) fn for_each_frame(x: &[f32], n: usize, hop: usize, mut f: impl FnMut(usize, &[f32])) {
    let frames = frame_count(x.len(), hop);
    if frames == 0 {
        return;
    }
    let w = hann(n);
    let scale = 2.0 / w.iter().sum::<f32>();
    let fft = forward(n);
    let mut input = fft.make_input_vec();
    let mut spec: Vec<Complex<f32>> = fft.make_output_vec();
    let mut scratch = fft.make_scratch_vec();
    let mut mags = vec![0.0f32; n / 2 + 1];
    for t in 0..frames {
        let start = (t * hop) as isize - (n / 2) as isize;
        for (i, v) in input.iter_mut().enumerate() {
            let p = start + i as isize;
            *v = if p >= 0 && (p as usize) < x.len() { x[p as usize] * w[i] } else { 0.0 };
        }
        if fft.process_with_scratch(&mut input, &mut spec, &mut scratch).is_err() {
            continue;
        }
        for (m, c) in mags.iter_mut().zip(&spec) {
            *m = c.norm() * scale;
        }
        f(t, &mags);
    }
}

/// Local maxima of `mags` between bins `lo..hi` above `floor`, refined by
/// parabolic interpolation of the log magnitude: (fractional bin, amplitude).
pub(crate) fn spectral_peaks(mags: &[f32], lo: usize, hi: usize, floor: f32, out: &mut Vec<(f32, f32)>) {
    out.clear();
    let hi = hi.min(mags.len().saturating_sub(1));
    for k in lo.max(1)..hi {
        let b = mags[k];
        if b <= floor || b <= mags[k - 1] || b < mags[k + 1] {
            continue;
        }
        let (la, lb, lc) = ((mags[k - 1] + 1e-12).ln(), b.ln(), (mags[k + 1] + 1e-12).ln());
        let den = la - 2.0 * lb + lc;
        let d = if den.abs() > 1e-12 { (0.5 * (la - lc) / den).clamp(-0.5, 0.5) } else { 0.0 };
        let amp = (lb - 0.25 * (la - lc) * d).exp();
        out.push((k as f32 + d, amp));
    }
}

/// Median of a small slice (reorders it).
pub(crate) fn median(v: &mut [f32]) -> f32 {
    if v.is_empty() {
        return 0.0;
    }
    let mid = v.len() / 2;
    *v.select_nth_unstable_by(mid, |a, b| a.total_cmp(b)).1
}

/// Everything [`analyze`] finds in one file.
#[derive(Debug, Clone)]
pub struct Analysis {
    pub duration: f64,
    pub tempo: tempo::Tempo,
    pub key: key::KeyEstimate,
    pub chords: Vec<chords::Chord>,
    pub loudness: loudness::Loudness,
}

/// Tempo, key, chords and loudness of `s`. One mono mixdown at ~22 kHz
/// feeds two STFTs: a short one (46 ms) for onsets and a longer one
/// (186 ms) for pitch, since one window cannot serve both.
pub fn analyze(s: &Sample) -> Analysis {
    let duration = s.duration_secs();
    let (x, sr) = mono_at(s, 22_050.0);
    let novelty = tempo::novelty(&x, sr);
    let tempo = tempo::estimate(&novelty);
    let chroma = key::chromagram(&x, sr);
    let key = key::estimate(&chroma);
    let flats = key::prefers_flats(key.root, key.minor);
    let beats = if tempo.confidence >= 0.15 { tempo.beats.as_slice() } else { &[] };
    let chords = chords::detect(&chroma, beats, duration, flats);
    let loudness = loudness::measure(s);
    Analysis { duration, tempo, key, chords, loudness }
}

/// Synthetic test signals shared by the module tests.
#[cfg(test)]
pub(crate) mod testsig {
    use std::f64::consts::TAU;

    use crate::sample::Sample;

    pub fn sample(sr: u32, channels: Vec<Vec<f32>>) -> Sample {
        Sample { id: "test".into(), name: "test".into(), sample_rate: sr, channels }
    }

    /// Deterministic white noise in −1..1.
    pub struct Noise(u32);

    impl Noise {
        pub fn new(seed: u32) -> Self {
            Noise(seed)
        }

        pub fn next(&mut self) -> f32 {
            self.0 = self.0.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (self.0 >> 8) as f32 / (1u32 << 23) as f32 - 1.0
        }
    }

    pub fn midi_hz(m: f64) -> f64 {
        440.0 * 2f64.powf((m - 69.0) / 12.0)
    }

    /// Adds an additive-synth note (harmonics falling as 1/h, 5 ms attack,
    /// gentle decay, 15 ms release) to `out`.
    pub fn add_note(out: &mut [f32], sr: f64, start: f64, dur: f64, midi: f64, amp: f32) {
        let f = midi_hz(midi);
        let s = (start * sr) as usize;
        let n = (dur * sr) as usize;
        let rel = (0.015 * sr) as usize;
        let att = (0.005 * sr).max(1.0) as usize;
        let harmonics: Vec<usize> = (1..=8).filter(|h| f * *h as f64 * 2.0 < sr * 0.9).collect();
        for i in 0..n.min(out.len().saturating_sub(s)) {
            let t = i as f64 / sr;
            let mut env = (-t * 1.5).exp();
            if i < att {
                env *= i as f64 / att as f64;
            }
            if i + rel > n {
                env *= (n - i) as f64 / rel as f64;
            }
            let v: f64 = harmonics.iter().map(|&h| (TAU * f * h as f64 * t).sin() / h as f64).sum();
            out[s + i] += (v * env) as f32 * amp;
        }
    }

    /// Renders chords (MIDI notes, bass an octave lower) of `secs` each.
    pub fn progression(chords: &[&[i32]], secs: f64, reps: usize, sr: f64, detune_cents: f64) -> Vec<f32> {
        let mut x = vec![0.0f32; (chords.len() as f64 * secs * reps as f64 * sr) as usize + 1];
        let shift = detune_cents / 100.0;
        for r in 0..reps {
            for (i, c) in chords.iter().enumerate() {
                let t = (r * chords.len() + i) as f64 * secs;
                for &m in c.iter() {
                    add_note(&mut x, sr, t, secs, m as f64 + shift, 0.12);
                }
                add_note(&mut x, sr, t, secs, (c[0] - 12) as f64 + shift, 0.15);
            }
        }
        x
    }

    // C G Am F (I–V–vi–IV in C major).
    pub const C_MAJOR: [&[i32]; 4] = [&[60, 64, 67], &[55, 59, 62], &[57, 60, 64], &[53, 57, 60]];
    // Am Em F Dm (i–v–VI–iv in A minor) and Am Dm E Am (harmonic minor).
    pub const A_MINOR: [&[i32]; 4] = [&[57, 60, 64], &[52, 55, 59], &[53, 57, 60], &[50, 53, 57]];
    pub const A_HARMONIC: [&[i32]; 4] = [&[57, 60, 64], &[50, 53, 57], &[52, 56, 59], &[57, 60, 64]];

    /// Kick: pitch sweep 150 → 50 Hz with a fast decay.
    pub fn add_kick(out: &mut [f32], sr: f64, start: f64, amp: f32) {
        let s = (start * sr) as usize;
        let n = (0.3 * sr) as usize;
        let mut phase = 0.0f64;
        for i in 0..n.min(out.len().saturating_sub(s)) {
            let t = i as f64 / sr;
            let f = 50.0 + 100.0 * (-t * 30.0).exp();
            phase += TAU * f / sr;
            out[s + i] += (phase.sin() * (-t * 12.0).exp()) as f32 * amp;
        }
    }

    /// Snare: 180 Hz body plus noise band-passed to ~300 Hz–4.5 kHz
    /// (two one-pole low-passes, one high-pass).
    pub fn add_snare(out: &mut [f32], sr: f64, start: f64, amp: f32, noise: &mut Noise) {
        let s = (start * sr) as usize;
        let n = (0.2 * sr) as usize;
        let (mut lp1, mut lp2, mut hp_prev, mut hp) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
        let a_lp = (1.0 - (-TAU * 4500.0 / sr).exp()) as f32;
        let a_hp = (-TAU * 300.0 / sr).exp() as f32;
        for i in 0..n.min(out.len().saturating_sub(s)) {
            let t = i as f64 / sr;
            let w = noise.next();
            lp1 += a_lp * (w - lp1);
            lp2 += a_lp * (lp1 - lp2);
            hp = a_hp * (hp + lp2 - hp_prev);
            hp_prev = lp2;
            let body = (TAU * 180.0 * t).sin() * (-t * 25.0).exp();
            out[s + i] += ((hp as f64 * 2.0 * (-t * 18.0).exp() + 0.6 * body) as f32) * amp;
        }
    }

    /// Hi-hat / cymbal: noise through two one-pole high-passes at 7 kHz,
    /// decaying with a `decay` seconds time constant.
    pub fn add_hat(out: &mut [f32], sr: f64, start: f64, decay: f64, amp: f32, noise: &mut Noise) {
        let s = (start * sr) as usize;
        let n = ((decay * 6.0).min(2.0) * sr) as usize;
        let a = (-TAU * 7000.0 / sr).exp() as f32;
        let (mut p1, mut h1, mut p2, mut h2) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
        for i in 0..n.min(out.len().saturating_sub(s)) {
            let t = i as f64 / sr;
            let w = noise.next();
            h1 = a * (h1 + w - p1);
            p1 = w;
            h2 = a * (h2 + h1 - p2);
            p2 = h1;
            out[s + i] += 1.5 * h2 * ((-t / decay).exp() as f32) * amp;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decimation_keeps_the_passband_and_removes_aliases() {
        let sr = 44_100.0;
        let tone = |f: f64| -> Vec<f32> { (0..44_100).map(|i| (2.0 * PI * f * i as f64 / sr).sin() as f32).collect() };
        // 1 kHz passes (factor 2 → 22 050 Hz).
        let y = decimate(&tone(1000.0), 2);
        let rms = (y[1000..20_000].iter().map(|v| v * v).sum::<f32>() / 19_000.0).sqrt();
        assert!((rms - std::f32::consts::FRAC_1_SQRT_2).abs() < 0.01, "rms {rms}");
        // 16 kHz would alias to 6 kHz; it must be gone.
        let y = decimate(&tone(16_000.0), 2);
        let rms = (y[1000..20_000].iter().map(|v| v * v).sum::<f32>() / 19_000.0).sqrt();
        assert!(rms < 0.01, "alias rms {rms}");
        assert!(decimate(&[], 4).is_empty());
        assert_eq!(decimate(&[1.0; 10], 1).len(), 10);
    }

    #[test]
    fn peaks_are_interpolated_between_bins() {
        let sr = 22_050.0;
        let f = 443.7;
        let x: Vec<f32> = (0..8192).map(|i| (2.0 * PI * f * i as f64 / sr).sin() as f32 * 0.5).collect();
        let n = 4096;
        let mut found = Vec::new();
        for_each_frame(&x, n, 2048, |t, m| {
            if t == 2 {
                let mut p = Vec::new();
                spectral_peaks(m, 1, m.len() - 1, 0.01, &mut p);
                found = p;
            }
        });
        let (bin, amp) = found.iter().cloned().max_by(|a, b| a.1.total_cmp(&b.1)).unwrap();
        let hz = bin as f64 * sr / n as f64;
        assert!((hz - f).abs() < 0.5, "{hz} Hz");
        assert!((amp - 0.5).abs() < 0.03, "amp {amp}");
    }

    /// A 4-minute stereo 44.1 kHz song (120 BPM drums, C G Am F chords,
    /// bass, a melody; a little clipped). Run in release:
    /// `cargo test --release --lib bench_four_minutes -- --ignored --nocapture`
    #[test]
    #[ignore]
    fn bench_four_minutes() {
        use std::sync::atomic::{AtomicBool, AtomicU32};
        use std::time::Instant;
        use testsig::*;
        let sr = 44_100.0;
        let secs = 240.0;
        let n = (secs * sr) as usize;
        let t0 = Instant::now();
        let mut drums = vec![0.0f32; n];
        let mut music = vec![0.0f32; n];
        let mut noise = Noise::new(7);
        let beat = 0.5;
        let chords: [&[i32]; 4] = [&[60, 64, 67], &[59, 62, 67], &[60, 64, 69], &[60, 65, 69]];
        let roots = [48, 43, 45, 41];
        let tune = [72, 74, 76, 79, 76, 74, 72, 71];
        let mut i = 0usize;
        while (i as f64) * beat < secs - 1.0 {
            let t = i as f64 * beat;
            if i.is_multiple_of(2) {
                add_kick(&mut drums, sr, t, 0.7);
            } else {
                add_snare(&mut drums, sr, t, 0.4, &mut noise);
            }
            add_hat(&mut drums, sr, t + beat / 2.0, 0.03, 0.15, &mut noise);
            if i.is_multiple_of(4) {
                let c = (i / 4) % 4;
                for &m in chords[c] {
                    add_note(&mut music, sr, t, 2.0, m as f64, 0.1);
                }
                add_note(&mut music, sr, t, 2.0, roots[c] as f64 - 12.0, 0.25);
            }
            add_note(&mut music, sr, t, beat * 0.9, tune[i % tune.len()] as f64, 0.12);
            i += 1;
        }
        let l: Vec<f32> = (0..n).map(|k| (1.4 * (drums[k] + music[k])).clamp(-1.0, 1.0)).collect();
        let r: Vec<f32> = (0..n).map(|k| (1.4 * (0.8 * drums[k] + music[k])).clamp(-1.0, 1.0)).collect();
        let s = testsig::sample(44_100, vec![l, r]);
        eprintln!("synthesis {:.2} s", t0.elapsed().as_secs_f64());

        let t = Instant::now();
        let (x, xsr) = mono_at(&s, 22_050.0);
        let t1 = t.elapsed().as_secs_f64();
        let nov = tempo::novelty(&x, xsr);
        let t2 = t.elapsed().as_secs_f64();
        let _ = tempo::estimate(&nov);
        let t3 = t.elapsed().as_secs_f64();
        let ch = key::chromagram(&x, xsr);
        let t4 = t.elapsed().as_secs_f64();
        let _ = chords::detect(&ch, &[], 240.0, true);
        let t5 = t.elapsed().as_secs_f64();
        let _ = loudness::true_peak(&s.channels[0], 0.0);
        let t6 = t.elapsed().as_secs_f64();
        let _ = loudness::integrated_lufs(&s);
        let t7 = t.elapsed().as_secs_f64();
        eprintln!("stages: mono+decimate {t1:.2}, novelty {:.2}, tempo {:.2}, chroma {:.2}, chords {:.2}, true peak (1 ch) {:.2}, lufs {:.2}", t2 - t1, t3 - t2, t4 - t3, t5 - t4, t6 - t5, t7 - t6);
        let t = Instant::now();
        let a = analyze(&s);
        eprintln!(
            "analyze {:.2} s: {:.2} BPM (conf {:.2}), first beat {:.3} s, key {} (conf {:.2}, 2nd {}), {} chords, first {:?}, peak {:.2} dB, TP {:.2} dB, RMS {:.2} dB, {:.2} LUFS, {} clipped samples in {} regions",
            t.elapsed().as_secs_f64(),
            a.tempo.bpm,
            a.tempo.confidence,
            a.tempo.first_beat,
            key::key_name(a.key.root, a.key.minor),
            a.key.confidence,
            key::key_name(a.key.second_root, a.key.second_minor),
            a.chords.len(),
            a.chords.iter().take(8).map(|c| c.name.as_str()).collect::<Vec<_>>(),
            a.loudness.peak_db,
            a.loudness.true_peak_db,
            a.loudness.rms_db,
            a.loudness.lufs,
            a.loudness.clipped_samples,
            a.loudness.clip_regions.len()
        );
        for (mode, name) in [(transcribe::Mode::Melody, "melody"), (transcribe::Mode::Polyphonic, "polyphonic"), (transcribe::Mode::Drums, "drums")] {
            let t = Instant::now();
            let notes = transcribe::transcribe(&s, mode);
            eprintln!("transcribe {name} {:.2} s: {} notes", t.elapsed().as_secs_f64(), notes.len());
        }
        let t = Instant::now();
        let r = declip::repair(&s, -1.0);
        eprintln!("repair {:.2} s: {} samples in {} runs, gain {:.2} dB", t.elapsed().as_secs_f64(), r.repaired_samples, r.regions, r.gain_db);
        let t = Instant::now();
        let (cancel, progress) = (AtomicBool::new(false), AtomicU32::new(0));
        let ctl = separate::Control { cancel: &cancel, progress: &progress };
        let mut count = 0usize;
        let peaks = separate::separate_with(&s, &[0, 1, 2, 3, 4, 5, 6], &ctl, &mut |_, b| {
            count += b.len();
            Ok(())
        })
        .unwrap();
        eprintln!("separate (all 7 stems, in memory) {:.2} s: {} samples, peaks {:?}", t.elapsed().as_secs_f64(), count, peaks.map(|p| (db(p as f64) * 10.0).round() / 10.0));
        let dir = std::env::temp_dir().join(format!("mm6_bench_{}", std::process::id()));
        let t = Instant::now();
        let files = separate::separate_to_files(&s, &dir.display().to_string(), &[0, 1, 2, 3]).unwrap();
        eprintln!("separate (4 stems to WAV files) {:.2} s: {} files", t.elapsed().as_secs_f64(), files.len());
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn analysis_of_silence_and_tiny_files_is_finite() {
        for (sr, len) in [(8000u32, 0usize), (8000, 10), (44_100, 4410), (192_000, 96_000), (48_000, 48_000 * 3)] {
            let s = testsig::sample(sr, vec![vec![0.0; len], vec![0.0; len]]);
            let a = analyze(&s);
            assert_eq!(a.tempo.bpm, 0.0);
            assert!(a.loudness.lufs <= DB_FLOOR && a.loudness.peak_db <= DB_FLOOR);
            assert!(a.chords.iter().all(|c| c.quality == chords::Quality::None));
            assert!(a.key.confidence.is_finite());
        }
    }
}
