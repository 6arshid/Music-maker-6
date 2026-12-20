//! Clipping repair.
//!
//! Clipped runs are found as in [`super::loudness::clip_runs`]. For each
//! run an autoregressive model (order ≤ 12, least squares on forward and
//! backward prediction errors — unlike Burg's method this stays exact on
//! the short clean stretches between dense clips) is fitted to the clean
//! (never clipped) audio within 256 samples on either side; then the missing samples are the ones that
//! minimize the model's prediction error across the gap (least-squares AR
//! interpolation, Janssen et al. 1986), solved as a banded Toeplitz system
//! by Cholesky. Both sides of the gap shape the curve, so a clipped peak
//! comes back rounded and higher than the old plateau. Rebuilt samples are
//! kept on the clipped side of the threshold (|y| ≥ clip level, same sign)
//! and capped at 4× that level against unstable fits; when there is too
//! little clean audio around a run, a cubic Hermite curve through its
//! neighbours (with their slopes) is used instead.
//!
//! Afterwards a single gain sets the peak to the target level (the
//! repaired audio is louder than the clipped plateau, so this is usually a
//! reduction).
//!
//! Limits: long runs (several milliseconds) in dense mixes are educated
//! guesses; clipping that happened before lossy coding leaves no flat
//! plateaus and is not detected.

use super::db;
use super::loudness::{clip_runs, clip_threshold};
use crate::sample::Sample;

const ORDER: usize = 12;
/// Clean samples looked at on each side of a run.
const CONTEXT: usize = 256;

/// Result of [`repair`].
#[derive(Debug, Clone)]
pub struct Repaired {
    /// Samples rebuilt, over all channels.
    pub repaired_samples: u64,
    /// Clipped runs rebuilt, over all channels.
    pub regions: u32,
    pub gain_db: f64,
    pub new_peak_db: f64,
    /// The repaired, gain-adjusted audio (planar).
    pub channels: Vec<Vec<f32>>,
}

/// Rebuilds the clipped runs of every channel and sets the peak to
/// `target_peak_db`.
pub fn repair(s: &Sample, target_peak_db: f64) -> Repaired {
    let peak = s.channels.iter().flat_map(|c| c.iter()).fold(0.0f32, |m, v| m.max(v.abs()));
    let thr = clip_threshold(peak);
    let mut channels = s.channels.clone();
    let (mut repaired, mut regions) = (0u64, 0u32);
    for ch in channels.iter_mut() {
        let runs = clip_runs(ch, thr, peak);
        regions += runs.len() as u32;
        for i in 0..runs.len() {
            rebuild(ch, &runs, i, thr);
            repaired += (runs[i].1 - runs[i].0) as u64;
        }
    }
    let new_peak = channels.iter().flat_map(|c| c.iter()).fold(0.0f32, |m, v| m.max(v.abs()));
    let target = 10f64.powf(target_peak_db.clamp(-60.0, 0.0) / 20.0);
    let gain = if new_peak > 1e-9 { target / new_peak as f64 } else { 1.0 };
    for v in channels.iter_mut().flat_map(|c| c.iter_mut()) {
        *v = (*v as f64 * gain) as f32;
    }
    let final_peak = channels.iter().flat_map(|c| c.iter()).fold(0.0f32, |m, v| m.max(v.abs()));
    Repaired { repaired_samples: repaired, regions, gain_db: db(gain), new_peak_db: db(final_peak as f64), channels }
}

/// Rebuilds run `i` of `runs` in `x`.
fn rebuild(x: &mut [f32], runs: &[(usize, usize)], i: usize, thr: f32) {
    let (a, b) = runs[i];
    let sign = if x[a] >= 0.0 { 1.0f32 } else { -1.0 };
    // Clean stretches around the run (other runs cut them).
    let (lo, hi) = (a.saturating_sub(CONTEXT), (b + CONTEXT).min(x.len()));
    let mut first = i;
    while first > 0 && runs[first - 1].1 > lo {
        first -= 1;
    }
    let mut segments: Vec<&[f32]> = Vec::new();
    let mut pos = lo;
    for &(ra, rb) in runs[first..].iter().take_while(|r| r.0 < hi) {
        if ra > pos && ra - pos >= 4 {
            segments.push(&x[pos..ra]);
        }
        pos = pos.max(rb);
    }
    if hi > pos && hi - pos >= 4 {
        segments.push(&x[pos..hi]);
    }
    let guess = fit_ar(&segments, ORDER).and_then(|model| interpolate(x, a, b, &model));
    let guess = match guess {
        Some(g) if g.iter().all(|v| v.is_finite() && v.abs() <= 8.0 * thr as f64) => g,
        _ => hermite(x, a, b),
    };
    let cap = 4.0 * thr;
    for (k, g) in guess.iter().enumerate() {
        let mag = (*g as f32 * sign).clamp(thr, cap);
        x[a + k] = if mag.is_finite() { sign * mag } else { sign * thr };
    }
}

/// Least-squares AR fit over several segments (forward and backward
/// prediction errors, "modified covariance" method; exact for sinusoids
/// whatever their phase): prediction polynomial `a` (a[0] = 1,
/// `x[n] ≈ −Σ a[k]·x[n−k]`), or None with too little data.
fn fit_ar(segments: &[&[f32]], max_order: usize) -> Option<Vec<f64>> {
    let longest = segments.iter().map(|s| s.len()).max().unwrap_or(0);
    let p = max_order.min(longest / 2);
    if p < 2 {
        return None;
    }
    let mut c = vec![0.0f64; p * p];
    let mut rhs = vec![0.0f64; p];
    let mut x: Vec<f64> = Vec::new();
    for seg in segments {
        if seg.len() <= p {
            continue;
        }
        x.clear();
        x.extend(seg.iter().map(|v| *v as f64));
        for n in p..x.len() {
            for i in 1..=p {
                let (fi, bi) = (x[n - i], x[n - p + i]);
                rhs[i - 1] -= x[n] * fi + x[n - p] * bi;
                for j in i..=p {
                    c[(i - 1) * p + (j - 1)] += fi * x[n - j] + bi * x[n - p + j];
                }
            }
        }
    }
    for i in 0..p {
        for j in 0..i {
            c[i * p + j] = c[j * p + i];
        }
    }
    let trace: f64 = (0..p).map(|i| c[i * p + i]).sum();
    if trace <= 1e-20 {
        return None;
    }
    let load = 1e-7 * trace / p as f64;
    for i in 0..p {
        c[i * p + i] += load;
    }
    let coef = solve_dense(&mut c, &rhs, p)?;
    let mut a = Vec::with_capacity(p + 1);
    a.push(1.0);
    a.extend(coef);
    a.iter().all(|v| v.is_finite()).then_some(a)
}

/// Solves the symmetric positive definite system `m·y = rhs` (m is p×p,
/// overwritten) by Cholesky.
fn solve_dense(m: &mut [f64], rhs: &[f64], p: usize) -> Option<Vec<f64>> {
    for j in 0..p {
        let mut d = m[j * p + j];
        for k in 0..j {
            d -= m[j * p + k] * m[j * p + k];
        }
        if d <= 0.0 || !d.is_finite() {
            return None;
        }
        let d = d.sqrt();
        m[j * p + j] = d;
        for i in j + 1..p {
            let mut s = m[i * p + j];
            for k in 0..j {
                s -= m[i * p + k] * m[j * p + k];
            }
            m[i * p + j] = s / d;
        }
    }
    let mut y = vec![0.0f64; p];
    for i in 0..p {
        let mut s = rhs[i];
        for k in 0..i {
            s -= m[i * p + k] * y[k];
        }
        y[i] = s / m[i * p + i];
    }
    for i in (0..p).rev() {
        let mut s = y[i];
        for k in i + 1..p {
            s -= m[k * p + i] * y[k];
        }
        y[i] = s / m[i * p + i];
    }
    Some(y)
}

/// The samples of `x[a..b]` that minimize the model's prediction error
/// (`a_` = prediction polynomial).
fn interpolate(x: &[f32], a: usize, b: usize, model: &[f64]) -> Option<Vec<f64>> {
    let p = model.len() - 1;
    let len = b - a;
    let r: Vec<f64> = (0..=p).map(|lag| (0..=p - lag).map(|k| model[k] * model[k + lag]).sum()).collect();
    // Known part of each prediction error touching the gap.
    let c: Vec<f64> = (0..len + p)
        .map(|n| {
            (0..=p)
                .map(|k| {
                    let idx = a as isize + n as isize - k as isize;
                    if idx >= a as isize && idx < b as isize || idx < 0 || idx as usize >= x.len() {
                        0.0
                    } else {
                        model[k] * x[idx as usize] as f64
                    }
                })
                .sum()
        })
        .collect();
    let rhs: Vec<f64> = (0..len).map(|j| -(0..=p).map(|k| model[k] * c[j + k]).sum::<f64>()).collect();
    solve_banded(&r, &rhs)
}

/// Solves T·y = rhs for the symmetric banded Toeplitz T (first row `r`,
/// zero beyond it) by Cholesky.
fn solve_banded(r: &[f64], rhs: &[f64]) -> Option<Vec<f64>> {
    let p = r.len() - 1;
    let w = p + 1;
    let n = rhs.len();
    let load = r[0] * 1e-9 + 1e-30;
    // l[i·w + d] = L(i, i − d)
    let mut l = vec![0.0f64; n * w];
    for i in 0..n {
        for j in i.saturating_sub(p)..=i {
            let mut s = r[i - j];
            if i == j {
                s += load;
            }
            for k in i.saturating_sub(p)..j {
                s -= l[i * w + (i - k)] * l[j * w + (j - k)];
            }
            if i == j {
                if s <= 0.0 || !s.is_finite() {
                    return None;
                }
                l[i * w] = s.sqrt();
            } else {
                l[i * w + (i - j)] = s / l[j * w];
            }
        }
    }
    let mut y = vec![0.0f64; n];
    for i in 0..n {
        let mut s = rhs[i];
        for k in i.saturating_sub(p)..i {
            s -= l[i * w + (i - k)] * y[k];
        }
        y[i] = s / l[i * w];
    }
    let mut out = vec![0.0f64; n];
    for i in (0..n).rev() {
        let mut s = y[i];
        for k in i + 1..=(i + p).min(n - 1) {
            s -= l[k * w + (k - i)] * out[k];
        }
        out[i] = s / l[i * w];
    }
    Some(out)
}

/// Cubic Hermite through the samples around the run, with their slopes.
fn hermite(x: &[f32], a: usize, b: usize) -> Vec<f64> {
    let len = b - a;
    let p0 = if a > 0 { x[a - 1] as f64 } else { x[a] as f64 };
    let p1 = if b < x.len() { x[b] as f64 } else { x[b - 1] as f64 };
    let m0 = if a > 1 { (x[a - 1] - x[a - 2]) as f64 } else { 0.0 };
    let m1 = if b + 1 < x.len() { (x[b + 1] - x[b]) as f64 } else { 0.0 };
    let span = (len + 1) as f64;
    (0..len)
        .map(|i| {
            let t = (i + 1) as f64 / span;
            let (t2, t3) = (t * t, t * t * t);
            (2.0 * t3 - 3.0 * t2 + 1.0) * p0 + (t3 - 2.0 * t2 + t) * m0 * span + (-2.0 * t3 + 3.0 * t2) * p1 + (t3 - t2) * m1 * span
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::super::testsig::{sample, Noise};
    use super::*;
    use std::f64::consts::PI;

    /// THD of a signal holding whole periods of `f0` (bins are exact).
    fn thd(x: &[f32], sr: f64, f0: f64) -> f64 {
        let n = x.len();
        let k0 = (f0 * n as f64 / sr).round() as usize;
        let fft = super::super::forward(n);
        let mut buf = x.to_vec();
        let mut spec = fft.make_output_vec();
        fft.process(&mut buf, &mut spec).unwrap();
        let p = |k: usize| spec.get(k).map_or(0.0, |c| c.norm_sqr() as f64);
        let harm: f64 = (2..20).map(|h| p(h * k0)).sum();
        (harm / p(k0)).sqrt()
    }

    #[test]
    fn repair_lowers_thd_of_a_clipped_sine() {
        let sr = 48_000.0;
        for f in [1000.0, 250.0, 3000.0] {
            let n = 48_000;
            let clipped: Vec<f32> = (0..n).map(|i| ((2.0 * PI * f * i as f64 / sr).sin().clamp(-0.7, 0.7) / 0.7) as f32).collect();
            let before = thd(&clipped, sr, f);
            let r = repair(&sample(48_000, vec![clipped.clone()]), -1.0);
            let after = thd(&r.channels[0], sr, f);
            assert!(after < before * 0.5, "{f} Hz: THD {before:.4} → {after:.4}");
            assert!(r.repaired_samples > 10_000 && r.regions > 100);
            assert!((r.new_peak_db + 1.0).abs() < 0.01, "peak {}", r.new_peak_db);
            // The rebuilt peaks overshoot the plateau: gain is a cut.
            assert!(r.gain_db < -1.5, "gain {}", r.gain_db);
            assert!(r.channels[0].iter().all(|v| v.is_finite()));
        }
    }

    #[test]
    fn repair_handles_music_like_signals_and_clean_audio() {
        let sr = 44_100.0;
        let mut nz = Noise::new(4);
        // Two tones plus noise, driven into a 0.5 clip, stereo.
        let src: Vec<f32> = (0..44_100)
            .map(|i| {
                let t = i as f64 / sr;
                (0.6 * (2.0 * PI * 110.0 * t).sin() + 0.4 * (2.0 * PI * 523.0 * t).sin()) as f32 + 0.05 * nz.next()
            })
            .collect();
        let clipped: Vec<f32> = src.iter().map(|v| v.clamp(-0.5, 0.5) * 2.0).collect();
        let s = sample(44_100, vec![clipped.clone(), clipped.iter().map(|v| -v).collect()]);
        let r = repair(&s, -1.0);
        assert!(r.repaired_samples > 0);
        assert!(r.channels.iter().flatten().all(|v| v.is_finite()));
        // Closer to the unclipped source than the clipped one is.
        let target = 10f64.powf(-1.0 / 20.0) as f32;
        let src_peak = src.iter().fold(0.0f32, |m, v| m.max(v.abs()));
        let err = |y: &[f32], g: f32| -> f32 { y.iter().zip(&src).map(|(a, b)| (a * g - b).powi(2)).sum::<f32>() };
        let before = err(&clipped, 0.5);
        let after = err(&r.channels[0], src_peak / target);
        assert!(after < before, "error {before} → {after}");
        // Clean audio: no repair, only the gain.
        let clean: Vec<f32> = (0..4800).map(|i| (0.5 * (2.0 * PI * 440.0 * i as f64 / 48_000.0).sin()) as f32).collect();
        let r = repair(&sample(48_000, vec![clean]), -6.0);
        assert_eq!(r.repaired_samples, 0);
        assert!((r.new_peak_db + 6.0).abs() < 0.01);
        // Silence stays silence.
        let r = repair(&sample(48_000, vec![vec![0.0; 100]]), -1.0);
        assert_eq!(r.channels[0], vec![0.0; 100]);
        // Clipping at the very edges.
        let edge = vec![1.0f32; 10];
        let r = repair(&sample(48_000, vec![edge]), -1.0);
        assert!(r.channels[0].iter().all(|v| v.is_finite()));
    }
}
