//! Control-side analysis for effect editors: FFT spectra and pitch
//! detection over audio read from an effect's tap. Never runs on the audio
//! thread.

use std::sync::{Arc, Mutex, OnceLock};

use realfft::num_complex::Complex;
use realfft::{RealFftPlanner, RealToComplex};

const LOW_HZ: f32 = 20.0;
const HIGH_HZ: f32 = 20_000.0;

fn planner() -> &'static Mutex<RealFftPlanner<f32>> {
    static P: OnceLock<Mutex<RealFftPlanner<f32>>> = OnceLock::new();
    P.get_or_init(|| Mutex::new(RealFftPlanner::new()))
}

fn forward(n: usize) -> Arc<dyn RealToComplex<f32>> {
    planner().lock().unwrap_or_else(|p| p.into_inner()).plan_fft_forward(n)
}

/// Picks the analysed signal from interleaved stereo: 0 mid, 1 side,
/// 2 left, 3 right.
pub fn channel_of(interleaved: &[f32], channel: u8) -> Vec<f32> {
    interleaved
        .as_chunks::<2>()
        .0
        .iter()
        .map(|f| match channel {
            1 => 0.5 * (f[0] - f[1]),
            2 => f[0],
            3 => f[1],
            _ => 0.5 * (f[0] + f[1]),
        })
        .collect()
}

/// Frequency of output point `j` of `points` log-spaced points (20 Hz to
/// 20 kHz).
pub fn point_hz(j: usize, points: usize) -> f32 {
    let t = j as f32 / (points.max(2) - 1) as f32;
    LOW_HZ * (HIGH_HZ / LOW_HZ).powf(t)
}

/// Magnitude spectrum in dBFS (a full-scale sine reads 0 dB) at `points`
/// log-spaced frequencies from 20 Hz to 20 kHz. `signal` is mono; its
/// last `size` samples are analysed (zero-padded when shorter).
pub fn spectrum(signal: &[f32], sample_rate: u32, size: usize, points: usize) -> Vec<f32> {
    let size = size.clamp(256, 32_768).next_power_of_two();
    let points = points.clamp(2, 4096);
    let fft = forward(size);
    let mut input = fft.make_input_vec();
    let start = signal.len().saturating_sub(size);
    let src = &signal[start..];
    let offset = size - src.len();
    let mut wsum = 0.0f32;
    for (i, x) in input.iter_mut().enumerate() {
        let w = 0.5 - 0.5 * (std::f32::consts::TAU * i as f32 / size as f32).cos();
        wsum += w;
        *x = if i >= offset { src[i - offset] * w } else { 0.0 };
    }
    let mut out: Vec<Complex<f32>> = fft.make_output_vec();
    if fft.process(&mut input, &mut out).is_err() {
        return vec![-160.0; points];
    }
    let norm = 2.0 / wsum.max(1e-9);
    let mags: Vec<f32> = out.iter().map(|c| c.norm() * norm).collect();
    let bin_hz = sample_rate as f32 / size as f32;
    let nyquist = sample_rate as f32 * 0.5;
    let ratio = (HIGH_HZ / LOW_HZ).powf(0.5 / (points - 1) as f32);
    (0..points)
        .map(|j| {
            let f = point_hz(j, points);
            if f >= nyquist {
                return -160.0;
            }
            let (lo, hi) = (f / ratio / bin_hz, (f * ratio / bin_hz).min(mags.len() as f32 - 1.0));
            let m = if hi - lo >= 1.0 {
                // Several bins per point: the loudest one.
                let (a, b) = (lo.ceil() as usize, hi.floor() as usize);
                mags[a.min(mags.len() - 1)..=b.min(mags.len() - 1)].iter().cloned().fold(0.0, f32::max)
            } else {
                // Less than a bin per point: interpolate.
                let x = f / bin_hz;
                let i = (x.floor() as usize).min(mags.len() - 2);
                let t = x - i as f32;
                mags[i] + (mags[i + 1] - mags[i]) * t
            };
            if m <= 1e-8 {
                -160.0
            } else {
                20.0 * m.log10()
            }
        })
        .collect()
}

/// Detected pitch: frequency (Hz, 0 = none), clarity (0..1) and RMS level.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Pitch {
    pub hz: f32,
    pub clarity: f32,
    pub rms: f32,
}

/// McLeod pitch method: normalized square difference via an FFT
/// autocorrelation, first key maximum above 0.9 of the highest one, with
/// parabolic refinement. Range about 30 Hz to 2 kHz.
pub fn pitch(signal: &[f32], sample_rate: u32) -> Pitch {
    let n = signal.len();
    if n < 256 {
        return Pitch::default();
    }
    let rms = (signal.iter().map(|x| (x * x) as f64).sum::<f64>() / n as f64).sqrt() as f32;
    if rms < 1e-4 {
        return Pitch { rms, ..Default::default() };
    }
    // Autocorrelation r(τ) through a zero-padded FFT.
    let size = (2 * n).next_power_of_two();
    let mut planner = planner().lock().unwrap_or_else(|p| p.into_inner());
    let fwd = planner.plan_fft_forward(size);
    let inv = planner.plan_fft_inverse(size);
    drop(planner);
    let mut buf = fwd.make_input_vec();
    buf[..n].copy_from_slice(signal);
    let mut spec = fwd.make_output_vec();
    if fwd.process(&mut buf, &mut spec).is_err() {
        return Pitch { rms, ..Default::default() };
    }
    for c in spec.iter_mut() {
        *c = Complex::new(c.norm_sqr(), 0.0);
    }
    let mut r = inv.make_output_vec();
    if inv.process(&mut spec, &mut r).is_err() {
        return Pitch { rms, ..Default::default() };
    }
    let scale = 1.0 / size as f32;
    let max_tau = ((sample_rate as f32 / 30.0) as usize).min(n / 2);
    let min_tau = ((sample_rate as f32 / 2000.0) as usize).max(2);
    // m(τ) = Σ x_j² + x_{j+τ}², updated incrementally.
    let mut m = 2.0 * signal.iter().map(|x| x * x).sum::<f32>();
    let mut nsdf = vec![0.0f32; max_tau + 2];
    for (tau, v) in nsdf.iter_mut().enumerate().take(max_tau + 2) {
        if tau > 0 {
            m -= signal[tau - 1] * signal[tau - 1] + signal[n - tau] * signal[n - tau];
        }
        *v = if m > 1e-12 { 2.0 * r[tau] * scale / m } else { 0.0 };
    }
    // Key maxima: the highest point of each positive lobe after the first
    // negative-going zero crossing.
    let mut keys: Vec<(usize, f32)> = Vec::new();
    let mut tau = 1;
    while tau < max_tau && nsdf[tau] > 0.0 {
        tau += 1;
    }
    let mut best: Option<(usize, f32)> = None;
    while tau < max_tau {
        if nsdf[tau] > 0.0 {
            if best.is_none_or(|(_, v)| nsdf[tau] > v) {
                best = Some((tau, nsdf[tau]));
            }
        } else if let Some(b) = best.take() {
            keys.push(b);
        }
        tau += 1;
    }
    if let Some(b) = best {
        keys.push(b);
    }
    keys.retain(|(t, _)| *t >= min_tau);
    let Some(highest) = keys.iter().map(|k| k.1).reduce(f32::max) else {
        return Pitch { rms, ..Default::default() };
    };
    let Some(&(t, v)) = keys.iter().find(|k| k.1 >= 0.9 * highest) else {
        return Pitch { rms, ..Default::default() };
    };
    // Parabolic interpolation around the peak.
    let (a, b, c) = (nsdf[t - 1], nsdf[t], nsdf[t + 1]);
    let den = a - 2.0 * b + c;
    let shift = if den.abs() > 1e-12 { 0.5 * (a - c) / den } else { 0.0 };
    let period = t as f32 + shift.clamp(-0.5, 0.5);
    Pitch { hz: sample_rate as f32 / period, clarity: v.clamp(0.0, 1.0), rms }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    fn tone(hz: f32, n: usize, sr: f32) -> Vec<f32> {
        (0..n).map(|i| (TAU * hz * i as f32 / sr).sin()).collect()
    }

    #[test]
    fn full_scale_sine_reads_zero_db_at_its_frequency() {
        // On a bin centre (1500 Hz = bin 256 of 8192 at 48 kHz): exact.
        let s = tone(1500.0, 8192, 48_000.0);
        let spec = spectrum(&s, 48_000, 8192, 512);
        let (j, peak) = spec.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap();
        assert!(peak.abs() < 0.1, "peak {peak} dB");
        assert!((point_hz(j, 512) / 1500.0 - 1.0).abs() < 0.03);
        // Between bins the Hann window loses at most ~1.4 dB.
        let s = tone(1000.0, 8192, 48_000.0);
        let spec = spectrum(&s, 48_000, 8192, 512);
        let peak = spec.iter().cloned().fold(f32::MIN, f32::max);
        assert!(peak < 0.1 && peak > -1.5, "peak {peak} dB");
        // Far from the tone the window keeps leakage low.
        let far = spec[(0..512).find(|k| point_hz(*k, 512) > 100.0).unwrap()];
        assert!(far < -80.0, "leakage {far}");
    }

    #[test]
    fn spectrum_of_silence_is_floor() {
        let spec = spectrum(&[0.0; 4096], 48_000, 4096, 64);
        assert!(spec.iter().all(|v| *v <= -159.0));
        assert_eq!(spectrum(&[], 48_000, 2048, 10).len(), 10);
    }

    #[test]
    fn detects_a_440_sine_within_a_cent() {
        let p = pitch(&tone(440.0, 4096, 48_000.0), 48_000);
        let cents = 1200.0 * (p.hz / 440.0).log2();
        assert!(cents.abs() < 1.0, "{} Hz ({cents} cents)", p.hz);
        assert!(p.clarity > 0.95);
    }

    #[test]
    fn detects_the_fundamental_of_a_rich_low_tone() {
        // Low E with strong harmonics (sawtooth-like).
        let sr = 48_000.0;
        let f = 82.41;
        let s: Vec<f32> = (0..4096).map(|i| (1..12).map(|h| (TAU * f * h as f32 * i as f32 / sr).sin() / h as f32).sum()).collect();
        let p = pitch(&s, 48_000);
        let cents = 1200.0 * (p.hz / f).log2();
        assert!(cents.abs() < 5.0, "{} Hz", p.hz);
    }

    #[test]
    fn noise_and_silence_have_no_clear_pitch() {
        let mut seed = 5u32;
        let n: Vec<f32> = (0..4096)
            .map(|_| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (seed >> 8) as f32 / (1u32 << 24) as f32 - 0.5
            })
            .collect();
        assert!(pitch(&n, 48_000).clarity < 0.7);
        assert_eq!(pitch(&[0.0; 4096], 48_000).hz, 0.0);
    }

    #[test]
    fn channel_selection() {
        let st = [1.0, 0.0, 0.5, 0.5];
        assert_eq!(channel_of(&st, 0), vec![0.5, 0.5]);
        assert_eq!(channel_of(&st, 1), vec![0.5, 0.0]);
        assert_eq!(channel_of(&st, 3), vec![0.0, 0.5]);
    }
}
