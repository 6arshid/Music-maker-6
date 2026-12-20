//! Tempo and beats.
//!
//! 1. Onset envelope: magnitude STFT (46 ms Hann, 10 ms hop) grouped into
//!    48 log-spaced bands (40 Hz–16 kHz), log-compressed; the positive
//!    change against the frame 20 ms earlier, summed over bands, minus its
//!    local mean (±0.25 s).
//! 2. Periodicity: the envelope's autocorrelation, read as a comb (the lag
//!    and its multiples up to 4) and weighted by a log-normal prior around
//!    120 BPM (σ = 1 octave), over 60–200 BPM.
//! 3. Octave errors: when the half-beat positions hold at least half the
//!    onset strength of the beats, the faster tempo is taken (if it stays
//!    ≤ 200 BPM).
//! 4. The lag is refined from autocorrelation peaks at up to 16 multiples,
//!    beats are tracked by dynamic programming (Ellis 2007) and the BPM is
//!    the slope of a straight line fitted through the beats.
//!
//! Limits: one global tempo (tempo changes give an average); a pulse with
//! no accents (an even click track) is genuinely ambiguous between T and
//! 2T, where the prior and the off-beat test decide; the first beat is a
//! beat, not necessarily the downbeat of a bar.

use super::{for_each_frame, pow2_near};

/// The onset envelope's frame rate is close to this (Hz).
const FRAME_RATE: f64 = 100.0;
const BANDS: usize = 48;
const MIN_BPM: f64 = 60.0;
const MAX_BPM: f64 = 200.0;
/// Peaks of the onset envelope come this much after the onset (seconds);
/// measured on synthetic clicks (see tests).
const ONSET_LAG: f64 = 0.0;

/// Tempo estimate.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Tempo {
    /// Beats per minute; 0 = no steady pulse found.
    pub bpm: f64,
    /// 0..1: how periodic the onsets are at that tempo.
    pub confidence: f32,
    /// Time of the first tracked beat (seconds).
    pub first_beat: f64,
    /// Every tracked beat (seconds).
    pub beats: Vec<f64>,
}

/// Onset-strength envelope: one value per frame, frame `t` centred on
/// `t / fps` seconds.
#[derive(Debug, Clone)]
pub struct Novelty {
    pub env: Vec<f32>,
    pub fps: f64,
}

/// Onset envelope of mono `x` at rate `sr`.
pub fn novelty(x: &[f32], sr: f64) -> Novelty {
    let n = pow2_near(sr * 0.046);
    let hop = ((sr / FRAME_RATE).round() as usize).max(1);
    let fps = sr / hop as f64;
    let bins = n / 2 + 1;
    let bin_hz = sr / n as f64;
    let (lo, hi) = (40.0f64, (sr * 0.45).min(16_000.0));
    // Band of each bin (BANDS = none).
    let band_of: Vec<usize> = (0..bins)
        .map(|k| {
            let f = k as f64 * bin_hz;
            if f < lo || f >= hi {
                BANDS
            } else {
                (((f / lo).ln() / (hi / lo).ln() * BANDS as f64) as usize).min(BANDS - 1)
            }
        })
        .collect();
    let mut count = [0usize; BANDS];
    for &b in &band_of {
        if b < BANDS {
            count[b] += 1;
        }
    }
    let lag = ((0.02 * fps).round() as usize).max(1);
    let mut hist: Vec<[f32; BANDS]> = Vec::new();
    let mut flux: Vec<f32> = Vec::new();
    let mut band = [0.0f32; BANDS];
    for_each_frame(x, n, hop, |t, mags| {
        band.fill(0.0);
        for (m, &b) in mags.iter().zip(&band_of) {
            if b < BANDS {
                band[b] += m * m;
            }
        }
        let mut cur = [0.0f32; BANDS];
        for b in 0..BANDS {
            cur[b] = if count[b] > 0 { (1.0 + 1000.0 * (band[b] / count[b] as f32).sqrt()).ln() } else { 0.0 };
        }
        let v = if t >= lag {
            let prev = &hist[t - lag];
            cur.iter().zip(prev).map(|(c, p)| (c - p).max(0.0)).sum::<f32>() / BANDS as f32
        } else {
            0.0
        };
        hist.push(cur);
        flux.push(v);
    });
    // Subtract the local mean, keep the positive part.
    let w = ((0.25 * fps) as usize).max(1);
    let mut prefix = vec![0.0f64; flux.len() + 1];
    for (i, v) in flux.iter().enumerate() {
        prefix[i + 1] = prefix[i] + *v as f64;
    }
    let env = (0..flux.len())
        .map(|i| {
            let (a, b) = (i.saturating_sub(w), (i + w + 1).min(flux.len()));
            let mean = (prefix[b] - prefix[a]) / (b - a) as f64;
            (flux[i] as f64 - mean).max(0.0) as f32
        })
        .collect();
    Novelty { env, fps }
}

/// Autocorrelation of `x` (mean removed) for lags 0..x.len(), unbiased and
/// normalized to 1 at lag 0.
fn autocorrelation(x: &[f32]) -> Vec<f32> {
    let n = x.len();
    if n < 2 {
        return vec![0.0; n];
    }
    let mean = x.iter().map(|v| *v as f64).sum::<f64>() / n as f64;
    let size = (2 * n).next_power_of_two();
    let fwd = super::forward(size);
    let inv = super::inverse(size);
    let mut buf = fwd.make_input_vec();
    for (b, v) in buf.iter_mut().zip(x) {
        *b = (*v as f64 - mean) as f32;
    }
    let mut spec = fwd.make_output_vec();
    if fwd.process(&mut buf, &mut spec).is_err() {
        return vec![0.0; n];
    }
    for c in spec.iter_mut() {
        *c = realfft::num_complex::Complex::new(c.norm_sqr(), 0.0);
    }
    let mut r = inv.make_output_vec();
    if inv.process(&mut spec, &mut r).is_err() {
        return vec![0.0; n];
    }
    let r0 = r[0].max(1e-20);
    (0..n).map(|l| r[l] / r0 * n as f32 / (n - l) as f32).collect()
}

/// Linear interpolation of `v` at fractional index `x` (0 outside).
fn at(v: &[f32], x: f64) -> f32 {
    if x < 0.0 {
        return 0.0;
    }
    let i = x.floor() as usize;
    if i + 1 >= v.len() {
        return 0.0;
    }
    let t = (x - i as f64) as f32;
    v[i] + (v[i + 1] - v[i]) * t
}

/// Mean envelope over a pulse of period `p` frames: the best phase and its
/// mean, and the mean half a period later.
fn pulse(env: &[f32], p: f64) -> (f64, f32, f32) {
    let steps = p.ceil() as usize;
    let mut best = (0.0, 0.0f32, 0.0f32);
    for s in 0..steps.max(1) {
        let phase = s as f64;
        let (mut on, mut off, mut k) = (0.0f32, 0.0f32, 0usize);
        let mut t = phase;
        while t + p * 0.5 + 1.0 < env.len() as f64 {
            on += peak_near(env, t, 1);
            off += peak_near(env, t + p * 0.5, 1);
            k += 1;
            t += p;
        }
        if k > 0 && on / k as f32 > best.1 {
            best = (phase, on / k as f32, off / k as f32);
        }
    }
    best
}

/// Largest envelope value within ±`r` frames of `t`.
fn peak_near(env: &[f32], t: f64, r: usize) -> f32 {
    let c = t.round() as isize;
    (c - r as isize..=c + r as isize).filter(|&i| i >= 0 && (i as usize) < env.len()).map(|i| env[i as usize]).fold(0.0, f32::max)
}

/// Tempo, confidence and beats from an onset envelope.
pub fn estimate(nov: &Novelty) -> Tempo {
    let env = &nov.env;
    let fps = nov.fps;
    let n = env.len();
    let lag_max = 60.0 * fps / MIN_BPM;
    if (n as f64) < 1.5 * lag_max.max(1.0) || env.iter().all(|v| *v <= 1e-6) {
        return Tempo::default();
    }
    let r = autocorrelation(env);
    let lag_min = 60.0 * fps / MAX_BPM;
    let half = n / 2;
    let comb = |l: f64| -> f32 {
        let (mut s, mut c) = (0.0f32, 0);
        for k in 1..=4 {
            let kl = l * k as f64;
            if kl < half.max(2) as f64 || k == 1 {
                s += at(&r, kl).max(0.0);
                c += 1;
            }
        }
        s / c as f32
    };
    let prior = |l: f64| -> f32 {
        let bpm = 60.0 * fps / l;
        let z = (bpm / 120.0).log2();
        (-0.5 * z * z).exp() as f32
    };
    // Coarse search in quarter-frame steps.
    let mut best = (0.0f64, f32::MIN);
    let mut l = lag_min.floor();
    while l <= lag_max.ceil() {
        if l >= lag_min - 0.5 && l <= lag_max + 0.5 {
            let s = comb(l) * prior(l);
            if s > best.1 {
                best = (l, s);
            }
        }
        l += 0.25;
    }
    let mut period = best.0;
    if period <= 0.0 || at(&r, period) <= 0.02 {
        return Tempo::default();
    }
    // Octave check: strong off-beats → the faster pulse.
    let (_, on, off) = pulse(env, period);
    if off >= 0.5 * on && period / 2.0 >= lag_min - 0.5 && at(&r, period / 2.0) > 0.1 {
        period /= 2.0;
    }
    // Refine from peaks at multiples of the period.
    period = refine(&r, period, half);
    let confidence = ((at(&r, period).max(0.0) + at(&r, 2.0 * period).max(0.0)) * 0.5).clamp(0.0, 1.0);
    let beats = track(env, period);
    let mut bpm = 60.0 * fps / period;
    if beats.len() >= 8 {
        if let Some(t) = fit_period(&beats, period) {
            if (t / period - 1.0).abs() < 0.03 {
                bpm = 60.0 * fps / t;
            }
        }
    }
    let beats: Vec<f64> = beats.iter().map(|b| (b / fps - ONSET_LAG).max(0.0)).collect();
    Tempo { bpm, confidence, first_beat: beats.first().copied().unwrap_or(0.0), beats }
}

/// Least-squares period through autocorrelation peaks near k·p.
fn refine(r: &[f32], p: f64, limit: usize) -> f64 {
    let (mut num, mut den) = (0.0f64, 0.0f64);
    for k in 1..=16usize {
        let c = p * k as f64;
        let w = (0.03 * c).max(2.0);
        if c + w + 1.0 >= limit as f64 {
            break;
        }
        let (a, b) = ((c - w).floor().max(1.0) as usize, (c + w).ceil() as usize);
        let Some(i) = (a..=b).max_by(|x, y| r[*x].total_cmp(&r[*y])) else {
            continue;
        };
        if i == a || i == b || r[i] <= 0.0 {
            continue;
        }
        let (ya, yb, yc) = (r[i - 1] as f64, r[i] as f64, r[i + 1] as f64);
        let den2 = ya - 2.0 * yb + yc;
        let d = if den2.abs() > 1e-12 { (0.5 * (ya - yc) / den2).clamp(-0.5, 0.5) } else { 0.0 };
        let wt = yb.max(0.0);
        num += wt * k as f64 * (i as f64 + d);
        den += wt * (k * k) as f64;
    }
    if den > 0.0 {
        let q = num / den;
        if (q / p - 1.0).abs() < 0.04 {
            return q;
        }
    }
    p
}

/// Dynamic-programming beat tracker: beat frames (fractional).
fn track(env: &[f32], period: f64) -> Vec<f64> {
    let n = env.len();
    let mean = env.iter().map(|v| *v as f64).sum::<f64>() / n.max(1) as f64;
    let sd = (env.iter().map(|v| (*v as f64 - mean).powi(2)).sum::<f64>() / n.max(1) as f64).sqrt().max(1e-9);
    let local: Vec<f64> = env.iter().map(|v| *v as f64 / sd).collect();
    let (lo, hi) = ((period * 0.5).round().max(1.0) as usize, (period * 2.0).round() as usize);
    let tight = 100.0;
    let penalty: Vec<f64> = (0..=hi).map(|d| if d < lo { f64::INFINITY } else { tight * ((d as f64 / period).ln()).powi(2) }).collect();
    let mut score = vec![0.0f64; n];
    let mut back = vec![usize::MAX; n];
    for t in 0..n {
        let mut best = 0.0;
        let mut arg = usize::MAX;
        for d in lo..=hi.min(t) {
            let v = score[t - d] - penalty[d];
            if v > best {
                best = v;
                arg = t - d;
            }
        }
        score[t] = local[t] + best;
        back[t] = arg;
    }
    let tail = (n as f64 - period).max(0.0) as usize;
    let Some(mut t) = (tail..n).max_by(|a, b| score[*a].total_cmp(&score[*b])) else {
        return Vec::new();
    };
    let mut beats = vec![t];
    while back[t] != usize::MAX {
        t = back[t];
        beats.push(t);
    }
    beats.reverse();
    // Trim beats in leading/trailing quiet parts.
    let strength: Vec<f32> = beats.iter().map(|&b| peak_near(env, b as f64, 2)).collect();
    let mut sorted = strength.clone();
    let med = super::median(&mut sorted);
    let thr = 0.1 * med;
    let first = strength.iter().position(|s| *s > thr).unwrap_or(0);
    let last = strength.iter().rposition(|s| *s > thr).unwrap_or(beats.len().saturating_sub(1));
    beats[first..=last.max(first)]
        .iter()
        .map(|&b| {
            // Snap to the nearest envelope peak (±2 frames), interpolated.
            let (a, z) = (b.saturating_sub(2), (b + 2).min(n - 1));
            let i = (a..=z).max_by(|x, y| env[*x].total_cmp(&env[*y])).unwrap_or(b);
            if i == 0 || i + 1 >= n || env[i] <= 0.0 {
                return i as f64;
            }
            let (ya, yb, yc) = (env[i - 1] as f64, env[i] as f64, env[i + 1] as f64);
            let den = ya - 2.0 * yb + yc;
            let d = if den.abs() > 1e-12 { (0.5 * (ya - yc) / den).clamp(-0.5, 0.5) } else { 0.0 };
            i as f64 + d
        })
        .collect()
}

/// Slope of the straight line through the beats (frames per beat), beat
/// numbers counted with `period` so skipped beats do not matter.
fn fit_period(beats: &[f64], period: f64) -> Option<f64> {
    let b0 = beats[0];
    let idx: Vec<f64> = beats.iter().map(|b| ((b - b0) / period).round()).collect();
    let n = beats.len() as f64;
    let mi = idx.iter().sum::<f64>() / n;
    let mb = beats.iter().sum::<f64>() / n;
    let (mut sxy, mut sxx) = (0.0, 0.0);
    for (i, b) in idx.iter().zip(beats) {
        sxy += (i - mi) * (b - mb);
        sxx += (i - mi) * (i - mi);
    }
    (sxx > 0.0).then(|| sxy / sxx)
}

#[cfg(test)]
mod tests {
    use super::super::testsig::{add_hat, add_kick, add_snare, Noise};
    use super::*;

    /// Drum pattern: kick on 1 and 3, snare on 2 and 4, closed hats on
    /// eighths (or a syncopated hat on the 16th before each beat).
    fn groove(bpm: f64, secs: f64, sr: f64, syncopated: bool, lead: f64) -> Vec<f32> {
        let mut x = vec![0.0f32; (secs * sr) as usize];
        let mut noise = Noise::new(9);
        let beat = 60.0 / bpm;
        let mut i = 0;
        loop {
            let t = lead + i as f64 * beat;
            if t >= secs - 0.3 {
                break;
            }
            if i % 2 == 0 {
                add_kick(&mut x, sr, t, 0.8);
            } else {
                add_snare(&mut x, sr, t, 0.5, &mut noise);
            }
            if syncopated {
                if t - beat * 0.25 > 0.0 {
                    add_hat(&mut x, sr, t - beat * 0.25, 0.03, 0.25, &mut noise);
                }
            } else {
                add_hat(&mut x, sr, t, 0.03, 0.2, &mut noise);
                add_hat(&mut x, sr, t + beat * 0.5, 0.03, 0.15, &mut noise);
            }
            i += 1;
        }
        x
    }

    fn clicks(bpm: f64, secs: f64, sr: f64, lead: f64) -> Vec<f32> {
        let mut x = vec![0.0f32; (secs * sr) as usize];
        let mut noise = Noise::new(3);
        let mut t = lead;
        while t < secs - 0.1 {
            add_hat(&mut x, sr, t, 0.01, 0.8, &mut noise);
            add_kick(&mut x, sr, t, 0.3);
            t += 60.0 / bpm;
        }
        x
    }

    fn run(x: &[f32], sr: f64) -> Tempo {
        estimate(&novelty(x, sr))
    }

    #[test]
    fn click_tracks_at_90_128_174() {
        for (bpm, sr) in [(90.0, 22_050.0), (128.0, 24_000.0), (174.0, 22_050.0), (123.9, 22_050.0)] {
            let t = run(&clicks(bpm, 30.0, sr, 0.5), sr);
            assert!((t.bpm - bpm).abs() < 1.0, "{bpm}: got {}", t.bpm);
            assert!(t.confidence > 0.5, "{bpm}: confidence {}", t.confidence);
            assert!((t.first_beat - 0.5).abs() < 0.03, "{bpm}: first beat {}", t.first_beat);
        }
    }

    #[test]
    fn grooves_with_straight_and_syncopated_hats() {
        for (bpm, sync) in [(90.0, false), (128.0, false), (128.0, true), (174.0, false), (100.0, true)] {
            let sr = 22_050.0;
            let t = run(&groove(bpm, 30.0, sr, sync, 0.25), sr);
            assert!((t.bpm - bpm).abs() < 1.0, "{bpm} sync={sync}: got {}", t.bpm);
            assert!((t.first_beat - 0.25).abs() < 0.03, "{bpm}: first beat {}", t.first_beat);
            // Beats line up with the pattern.
            for b in &t.beats {
                let phase = (b - 0.25) / (60.0 / bpm);
                assert!((phase - phase.round()).abs() < 0.1, "{bpm}: beat at {b}");
            }
        }
    }

    #[test]
    fn noise_silence_and_short_input_have_no_tempo() {
        let mut nz = Noise::new(1);
        let x: Vec<f32> = (0..22_050 * 10).map(|_| nz.next() * 0.3).collect();
        let t = run(&x, 22_050.0);
        assert!(t.confidence < 0.3, "noise confidence {}", t.confidence);
        assert_eq!(run(&vec![0.0; 22_050 * 5], 22_050.0).bpm, 0.0);
        assert_eq!(run(&clicks(120.0, 0.8, 22_050.0, 0.0), 22_050.0).bpm, 0.0);
        assert_eq!(run(&[], 22_050.0).bpm, 0.0);
    }
}
