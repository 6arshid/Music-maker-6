//! Levels, loudness and clipping.
//!
//! - Sample peak and RMS over all channels (RMS of a full-scale sine is
//!   −3.01 dBFS: no +3 dB "AES" offset).
//! - True peak: 4× oversampling with a 48-tap windowed-sinc interpolator
//!   (12 taps per phase, as in ITU-R BS.1770-4 Annex 2); blocks whose
//!   neighbourhood cannot exceed the running maximum are skipped.
//! - Integrated loudness (LUFS): BS.1770-4 K-weighting (pre-filter and
//!   RLB high-pass, designed for the file's rate), 400 ms blocks with 75 %
//!   overlap, absolute gate −70 LUFS and relative gate −10 LU. Channels
//!   weigh 1.0; a mono file counts as one channel. Files shorter than one
//!   block are measured as a single block.
//! - Clipping: runs of ≥ 3 consecutive same-sign samples at or above
//!   min(1.0, 0.999 × peak). Below 1.0 the run must also be flat (spread
//!   ≤ 1.5e-4 × peak), so a sine's rounded top is not taken for a clip.
//!   Lossy-coded clipping (ringing plateaus) is not detected.

use std::f64::consts::PI;

use super::{db, DB_FLOOR};
use crate::sample::Sample;

/// At most this many clip regions are listed.
pub const MAX_REGIONS: usize = 500;

/// Level report of one file.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Loudness {
    pub peak_db: f64,
    pub true_peak_db: f64,
    pub rms_db: f64,
    pub lufs: f64,
    /// Samples (over all channels) inside clipped runs.
    pub clipped_samples: u64,
    /// Merged clipped regions (seconds), at most [`MAX_REGIONS`].
    pub clip_regions: Vec<(f64, f64)>,
}

/// Measures everything in [`Loudness`].
pub fn measure(s: &Sample) -> Loudness {
    let sr = s.sample_rate.max(1) as f64;
    let peak = s.channels.iter().flat_map(|c| c.iter()).fold(0.0f32, |m, v| m.max(v.abs()));
    let total = s.channels.iter().map(|c| c.len()).sum::<usize>();
    let sq: f64 = s.channels.iter().map(|c| c.iter().map(|v| (*v as f64).powi(2)).sum::<f64>()).sum();
    let rms = if total > 0 { (sq / total as f64).sqrt() } else { 0.0 };
    let tp = s.channels.iter().fold(peak, |m, c| true_peak(c, m));
    let thr = clip_threshold(peak);
    let mut clipped = 0u64;
    let mut runs: Vec<(usize, usize)> = Vec::new();
    for c in &s.channels {
        let r = clip_runs(c, thr, peak);
        clipped += r.iter().map(|(a, b)| (b - a) as u64).sum::<u64>();
        runs.extend(r);
    }
    Loudness {
        peak_db: db(peak as f64),
        true_peak_db: db(tp as f64),
        rms_db: db(rms),
        lufs: integrated_lufs(s),
        clipped_samples: clipped,
        clip_regions: merge_regions(runs, sr),
    }
}

/// Level a sample must reach to count towards a clipped run (∞ when the
/// file is practically silent).
pub fn clip_threshold(peak: f32) -> f32 {
    if peak < 1e-3 {
        f32::INFINITY
    } else {
        (0.999 * peak).min(1.0)
    }
}

/// Clipped runs `[start, end)` of one channel (see the module docs).
pub fn clip_runs(x: &[f32], thr: f32, peak: f32) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    let flat = 1.5e-4 * peak;
    let mut i = 0;
    while i < x.len() {
        if x[i].abs() < thr {
            i += 1;
            continue;
        }
        let sign = x[i] > 0.0;
        let start = i;
        let (mut lo, mut hi) = (x[i].abs(), x[i].abs());
        let mut all_over = x[i].abs() >= 1.0;
        i += 1;
        while i < x.len() && x[i].abs() >= thr && (x[i] > 0.0) == sign {
            lo = lo.min(x[i].abs());
            hi = hi.max(x[i].abs());
            all_over &= x[i].abs() >= 1.0;
            i += 1;
        }
        if i - start >= 3 && (all_over || hi - lo <= flat) {
            out.push((start, i));
        }
    }
    out
}

/// Sorts runs from all channels and merges those less than 10 ms apart.
fn merge_regions(mut runs: Vec<(usize, usize)>, sr: f64) -> Vec<(f64, f64)> {
    runs.sort_unstable();
    let gap = (0.01 * sr) as usize;
    let mut merged: Vec<(usize, usize)> = Vec::new();
    for (a, b) in runs {
        match merged.last_mut() {
            Some(last) if a <= last.1 + gap => last.1 = last.1.max(b),
            _ => merged.push((a, b)),
        }
    }
    merged.truncate(MAX_REGIONS);
    merged.into_iter().map(|(a, b)| (a as f64 / sr, b as f64 / sr)).collect()
}

const TP_TAPS: usize = 12;

/// Interpolation taps for the fractional positions 1/4, 2/4, 3/4
/// (`y(n + μ) = Σ h[k]·x[n − 5 + k]`).
fn tp_filters() -> [[f32; TP_TAPS]; 3] {
    let mut f = [[0.0f32; TP_TAPS]; 3];
    for (p, row) in f.iter_mut().enumerate() {
        let mu = (p + 1) as f64 / 4.0;
        for (k, v) in row.iter_mut().enumerate() {
            let t = (k as f64 - 5.0) - mu;
            let sinc = if t.abs() < 1e-12 { 1.0 } else { (PI * t).sin() / (PI * t) };
            let w = (PI * t / (TP_TAPS as f64 + 1.0)).cos().powi(2);
            *v = (sinc * w) as f32;
        }
        let sum: f32 = row.iter().sum();
        row.iter_mut().for_each(|v| *v /= sum);
    }
    f
}

/// Largest of `start` and every 4× interpolated |value| of `x`.
pub fn true_peak(x: &[f32], start: f32) -> f32 {
    let filters = tp_filters();
    let gain = filters.iter().map(|r| r.iter().map(|v| v.abs()).sum::<f32>()).fold(0.0f32, f32::max);
    let mut best = start;
    const BLOCK: usize = 256;
    let n = x.len();
    let mut b = 0;
    while b < n {
        let e = (b + BLOCK).min(n);
        let (lo, hi) = (b.saturating_sub(TP_TAPS), (e + TP_TAPS).min(n));
        let local = x[lo..hi].iter().fold(0.0f32, |m, v| m.max(v.abs()));
        if local * gain > best {
            for i in b..e {
                if i >= 5 && i + 7 <= n {
                    let w = &x[i - 5..i + 7];
                    for f in &filters {
                        best = best.max(super::dot(w, f).abs());
                    }
                } else {
                    for f in &filters {
                        let mut acc = 0.0f32;
                        for (k, h) in f.iter().enumerate() {
                            let p = i as isize + k as isize - 5;
                            if p >= 0 && (p as usize) < n {
                                acc += x[p as usize] * h;
                            }
                        }
                        best = best.max(acc.abs());
                    }
                }
            }
        }
        b = e;
    }
    best
}

/// Biquad (direct form I, f64).
#[derive(Clone, Copy)]
struct Biquad {
    b: [f64; 3],
    a: [f64; 2],
}

/// The two K-weighting stages for `fs` (pre-filter shelf, RLB high-pass).
fn k_weighting(fs: f64) -> [Biquad; 2] {
    let (f0, g, q) = (1681.974450955533, 3.999843853973347, 0.7071752369554196);
    let k = (PI * f0 / fs).tan();
    let vh = 10f64.powf(g / 20.0);
    let vb = vh.powf(0.4996667741545416);
    let a0 = 1.0 + k / q + k * k;
    let shelf = Biquad {
        b: [(vh + vb * k / q + k * k) / a0, 2.0 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0],
        a: [2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0],
    };
    let (f0, q) = (38.13547087602444, 0.5003270373238773);
    let k = (PI * f0 / fs).tan();
    let a0 = 1.0 + k / q + k * k;
    let hp = Biquad { b: [1.0, -2.0, 1.0], a: [2.0 * (k * k - 1.0) / a0, (1.0 - k / q + k * k) / a0] };
    [shelf, hp]
}

/// Integrated loudness (LUFS) of `s`, [`DB_FLOOR`] for silence.
pub fn integrated_lufs(s: &Sample) -> f64 {
    let fs = s.sample_rate.max(1) as f64;
    let n = s.frames();
    if n == 0 || s.channels.is_empty() {
        return DB_FLOOR;
    }
    let step = ((0.1 * fs).round() as usize).max(1);
    let steps = (n / step).max(1);
    // Mean square of K-weighted audio per 100 ms step, summed over channels.
    let mut energy = vec![0.0f64; steps];
    for c in &s.channels {
        let [f1, f2] = k_weighting(fs);
        let (mut x1, mut x2, mut y1, mut y2) = (0.0f64, 0.0, 0.0, 0.0);
        let (mut z1, mut z2) = (0.0f64, 0.0);
        for (i, &v) in c.iter().enumerate() {
            let x = v as f64;
            let y = f1.b[0] * x + f1.b[1] * x1 + f1.b[2] * x2 - f1.a[0] * y1 - f1.a[1] * y2;
            x2 = x1;
            x1 = x;
            let z = f2.b[0] * y + f2.b[1] * y1 + f2.b[2] * y2 - f2.a[0] * z1 - f2.a[1] * z2;
            y2 = y1;
            y1 = y;
            z2 = z1;
            z1 = z;
            let j = i / step;
            if j < steps {
                energy[j] += z * z;
            }
        }
    }
    let len = if n < step { n } else { step };
    let blocks: Vec<f64> = if steps < 4 {
        vec![energy.iter().sum::<f64>() / (len * steps) as f64]
    } else {
        energy.windows(4).map(|w| w.iter().sum::<f64>() / (4 * step) as f64).collect()
    };
    let loud = |z: f64| -0.691 + 10.0 * z.max(1e-30).log10();
    let abs: Vec<f64> = blocks.iter().copied().filter(|z| loud(*z) > -70.0).collect();
    if abs.is_empty() {
        return DB_FLOOR;
    }
    let rel = loud(abs.iter().sum::<f64>() / abs.len() as f64) - 10.0;
    let gated: Vec<f64> = abs.into_iter().filter(|z| loud(*z) > rel).collect();
    if gated.is_empty() {
        return DB_FLOOR;
    }
    loud(gated.iter().sum::<f64>() / gated.len() as f64).max(DB_FLOOR)
}

#[cfg(test)]
mod tests {
    use super::super::testsig::sample;
    use super::*;

    fn sine(f: f64, amp: f64, secs: f64, sr: f64, phase: f64) -> Vec<f32> {
        (0..(secs * sr) as usize).map(|i| (amp * (2.0 * PI * f * i as f64 / sr + phase).sin()) as f32).collect()
    }

    #[test]
    fn k_weighting_matches_the_standard_at_48k() {
        let [s, h] = k_weighting(48_000.0);
        let want_s = [1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585];
        let got_s = [s.b[0], s.b[1], s.b[2], s.a[0], s.a[1]];
        for (g, w) in got_s.iter().zip(want_s) {
            assert!((g - w).abs() < 1e-6, "{got_s:?}");
        }
        assert!((h.a[0] + 1.99004745483398).abs() < 1e-6 && (h.a[1] - 0.99007225036621).abs() < 1e-6);
    }

    #[test]
    fn stereo_1k_sine_at_minus_23_reads_minus_23_lufs() {
        // EBU Tech 3341 case 1, at three rates.
        for sr in [44_100.0, 48_000.0, 96_000.0] {
            let x = sine(1000.0, 10f64.powf(-23.0 / 20.0), 20.0, sr, 0.0);
            let s = sample(sr as u32, vec![x.clone(), x]);
            let l = measure(&s);
            assert!((l.lufs + 23.0).abs() < 0.1, "{sr}: {} LUFS", l.lufs);
            assert!((l.peak_db + 23.0).abs() < 0.01);
            assert!((l.rms_db + 26.01).abs() < 0.02, "rms {}", l.rms_db);
            assert_eq!(l.clipped_samples, 0);
        }
        // Gating: 10 s at −36 and 10 s at −23 (Tech 3341 case 3 idea): the
        // quiet half falls under the relative gate.
        let sr = 48_000.0;
        let mut x = sine(1000.0, 10f64.powf(-36.0 / 20.0), 10.0, sr, 0.0);
        x.extend(sine(1000.0, 10f64.powf(-23.0 / 20.0), 10.0, sr, 0.0));
        let l = measure(&sample(48_000, vec![x.clone(), x]));
        assert!((l.lufs + 23.0).abs() < 0.15, "{}", l.lufs);
    }

    #[test]
    fn true_peak_finds_intersample_overs() {
        // fs/4 sine with 45° phase: samples at ±0.707, true peak 1.0.
        let x = sine(12_000.0, 1.0, 0.1, 48_000.0, PI / 4.0);
        let sp = x.iter().fold(0.0f32, |m, v| m.max(v.abs()));
        let tp = true_peak(&x, sp);
        assert!((sp - std::f32::consts::FRAC_1_SQRT_2).abs() < 1e-3);
        assert!(tp > 0.95 && tp < 1.05, "true peak {tp}");
        let s = sample(48_000, vec![x]);
        let l = measure(&s);
        assert!(l.true_peak_db > l.peak_db + 2.5);
    }

    #[test]
    fn clipping_runs_and_regions() {
        let sr = 48_000.0;
        // Clipped at 0.7 then rescaled to full scale.
        let x: Vec<f32> = sine(100.0, 1.0, 1.0, sr, 0.0).iter().map(|v| v.clamp(-0.7, 0.7) / 0.7).collect();
        let l = measure(&sample(48_000, vec![x]));
        assert!(l.clipped_samples > 20_000, "{}", l.clipped_samples);
        // Two plateaus per 10 ms period, merged across the 10 ms gap rule.
        assert!(!l.clip_regions.is_empty() && l.clip_regions.len() <= MAX_REGIONS);
        // A clean low sine at full scale is not clipped.
        let clean = sine(50.0, 1.0, 1.0, 44_100.0, 0.3);
        let l = measure(&sample(44_100, vec![clean]));
        assert_eq!(l.clipped_samples, 0);
        // Short runs (2 samples) do not count, 3 do.
        let mut y = vec![0.0f32; 100];
        y[10] = 1.0;
        y[11] = 1.0;
        y[50] = -1.0;
        y[51] = -1.0;
        y[52] = -1.0;
        assert_eq!(clip_runs(&y, clip_threshold(1.0), 1.0), vec![(50, 53)]);
        // Many separate bursts: the region list is capped.
        let mut z = vec![0.0f32; 48_000 * 20];
        for k in 0..900 {
            for v in &mut z[k * 1000..k * 1000 + 4] {
                *v = 1.0;
            }
        }
        let l = measure(&sample(48_000, vec![z]));
        assert_eq!(l.clip_regions.len(), MAX_REGIONS);
        assert_eq!(l.clipped_samples, 3600);
    }

    #[test]
    fn silence_and_tiny_files() {
        let l = measure(&sample(44_100, vec![vec![0.0; 1000]]));
        assert_eq!((l.peak_db, l.lufs, l.rms_db), (DB_FLOOR, DB_FLOOR, DB_FLOOR));
        let l = measure(&sample(8000, vec![vec![]]));
        assert_eq!(l.lufs, DB_FLOOR);
        // 50 ms of tone: one block, finite.
        let l = measure(&sample(48_000, vec![sine(1000.0, 0.5, 0.05, 48_000.0, 0.0)]));
        assert!(l.lufs.is_finite() && l.lufs > -20.0 && l.lufs < 0.0, "{}", l.lufs);
    }
}
