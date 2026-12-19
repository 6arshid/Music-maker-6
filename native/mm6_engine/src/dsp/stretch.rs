//! Offline time-stretching for audio clips: a phase vocoder with identity
//! phase locking (Laroche & Dolson) and a phase reset on transients, so tones
//! keep their pitch and drum hits stay crisp.
//!
//! Runs on a worker thread when a clip's stretch or pitch settings change —
//! never on the audio thread. Pitch shifting is "stretch by r, then play back
//! r times faster", the second half done by the engine in real time.

use std::f32::consts::PI;

use realfft::num_complex::Complex32;
use realfft::RealFftPlanner;

use crate::sample::Sample;

const TWO_PI: f32 = 2.0 * PI;

/// Stretch factors outside this range are clamped.
pub const MIN_FACTOR: f64 = 0.1;
pub const MAX_FACTOR: f64 = 10.0;

/// FFT size for a sample rate: a window of about 85 ms (4096 at 44.1 and
/// 48 kHz), long enough to resolve bass notes.
pub fn fft_size(sample_rate: u32) -> usize {
    let target = (sample_rate as f64 * 0.085) as usize;
    target.next_power_of_two().clamp(512, 8192)
}

#[inline]
fn wrap_phase(x: f32) -> f32 {
    x - TWO_PI * (x / TWO_PI).round()
}

/// Stretches one channel so the output is `round(len × factor)` frames
/// long, keeping its pitch. `n` is the FFT size (a power of two).
pub fn stretch_channel(input: &[f32], factor: f64, n: usize) -> Vec<f32> {
    let factor = factor.clamp(MIN_FACTOR, MAX_FACTOR);
    let out_len = (input.len() as f64 * factor).round() as usize;
    if input.is_empty() || out_len == 0 {
        return vec![0.0; out_len];
    }
    let n = n.max(16).next_power_of_two();
    let hs = n / 4;
    let ha = hs as f64 / factor;
    let bins = n / 2 + 1;
    let half = (n / 2) as i64;

    let mut planner = RealFftPlanner::<f32>::new();
    let fwd = planner.plan_fft_forward(n);
    let inv = planner.plan_fft_inverse(n);
    let window: Vec<f32> = (0..n).map(|i| 0.5 - 0.5 * (TWO_PI * i as f32 / n as f32).cos()).collect();

    let mut frame = fwd.make_input_vec();
    let mut spec: Vec<Complex32> = fwd.make_output_vec();
    let mut synth = inv.make_output_vec();
    let mut scratch_f = fwd.make_scratch_vec();
    let mut scratch_i = inv.make_scratch_vec();
    let mut mag = vec![0f32; bins];
    let mut phase = vec![0f32; bins];
    let mut prev_phase = vec![0f32; bins];
    let mut syn_prev = vec![0f32; bins];
    let mut syn_new = vec![0f32; bins];
    let mut peaks: Vec<usize> = Vec::with_capacity(bins / 2);

    let mut out = vec![0f32; out_len];
    let mut wsum = vec![0f32; out_len];
    let norm = 1.0 / n as f32;

    // Frames start before 0 so every output frame gets the full overlap.
    let mut m: i64 = -((n / hs) as i64);
    let mut prev_center: Option<i64> = None;
    let mut prev_hfc = 0f32;
    loop {
        let syn_center = m * hs as i64;
        if syn_center - half >= out_len as i64 {
            break;
        }
        let ana_center = (m as f64 * ha).round() as i64;

        // Analysis.
        for (i, x) in frame.iter_mut().enumerate() {
            let idx = ana_center - half + i as i64;
            let v = if idx >= 0 && (idx as usize) < input.len() { input[idx as usize] } else { 0.0 };
            *x = v * window[i];
        }
        if fwd.process_with_scratch(&mut frame, &mut spec, &mut scratch_f).is_err() {
            break;
        }
        // High-frequency content: jumps at drum hits and note onsets.
        let mut hfc = 0f32;
        for k in 0..bins {
            let c = spec[k];
            mag[k] = c.norm();
            phase[k] = c.im.atan2(c.re);
            hfc += k as f32 * mag[k] * mag[k];
        }
        let transient = hfc > 2.5 * prev_hfc && hfc > 1e-9;

        match prev_center {
            Some(pc) if !transient => {
                let dt = (ana_center - pc) as f32;
                let advance = |k: usize, prev_syn: f32| -> f32 {
                    let omega = TWO_PI * k as f32 / n as f32;
                    let dev = if dt > 0.0 { wrap_phase(phase[k] - prev_phase[k] - omega * dt) / dt } else { 0.0 };
                    prev_syn + (omega + dev) * hs as f32
                };
                peaks.clear();
                for k in 1..bins - 1 {
                    if mag[k] > mag[k - 1] && mag[k] >= mag[k + 1] {
                        peaks.push(k);
                    }
                }
                if peaks.is_empty() {
                    for k in 0..bins {
                        syn_new[k] = advance(k, syn_prev[k]);
                    }
                } else {
                    for &p in &peaks {
                        syn_new[p] = advance(p, syn_prev[p]);
                    }
                    // Identity phase locking: bins around a peak keep their
                    // phase relation to it (less "phasiness").
                    let mut pi = 0usize;
                    for k in 0..bins {
                        while pi + 1 < peaks.len() && k > (peaks[pi] + peaks[pi + 1]) / 2 {
                            pi += 1;
                        }
                        let p = peaks[pi];
                        if k != p {
                            syn_new[k] = syn_new[p] + (phase[k] - phase[p]);
                        }
                    }
                }
            }
            // First frame or a transient: take the analysis phases as they
            // are, which keeps the attack's shape.
            _ => syn_new.copy_from_slice(&phase),
        }

        // Synthesis.
        for k in 0..bins {
            spec[k] = Complex32::from_polar(mag[k], syn_new[k]);
        }
        spec[0].im = 0.0;
        spec[bins - 1].im = 0.0;
        if inv.process_with_scratch(&mut spec, &mut synth, &mut scratch_i).is_err() {
            break;
        }
        for (i, &y) in synth.iter().enumerate() {
            let idx = syn_center - half + i as i64;
            if idx < 0 || idx as usize >= out_len {
                continue;
            }
            let w = window[i];
            out[idx as usize] += y * norm * w;
            wsum[idx as usize] += w * w;
        }

        prev_phase.copy_from_slice(&phase);
        std::mem::swap(&mut syn_prev, &mut syn_new);
        prev_center = Some(ana_center);
        prev_hfc = hfc;
        m += 1;
    }
    for (o, w) in out.iter_mut().zip(&wsum) {
        *o = if *w > 1e-3 { *o / *w } else { 0.0 };
        if !o.is_finite() {
            *o = 0.0;
        }
    }
    out
}

/// A copy of `src` stretched by `factor` (all channels in parallel).
pub fn stretch_sample(src: &Sample, factor: f64, id: String) -> Sample {
    let n = fft_size(src.sample_rate);
    // A browser has no scoped threads: there the channels go one by one.
    #[cfg(target_family = "wasm")]
    let mut channels: Vec<Vec<f32>> = src.channels.iter().map(|ch| stretch_channel(ch, factor, n)).collect();
    #[cfg(not(target_family = "wasm"))]
    let mut channels: Vec<Vec<f32>> = std::thread::scope(|s| {
        let handles: Vec<_> = src.channels.iter().map(|ch| s.spawn(move || stretch_channel(ch, factor, n))).collect();
        handles.into_iter().map(|h| h.join().unwrap_or_default()).collect()
    });
    // Keep channels the same length even if a worker failed.
    let len = channels.iter().map(|c| c.len()).max().unwrap_or(0);
    for c in channels.iter_mut() {
        c.resize(len, 0.0);
    }
    Sample { id, name: src.name.clone(), sample_rate: src.sample_rate, channels }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: u32 = 48_000;

    fn sine(freq: f32, secs: f32, amp: f32) -> Vec<f32> {
        let n = (SR as f32 * secs) as usize;
        (0..n).map(|i| amp * (TWO_PI * freq * i as f32 / SR as f32).sin()).collect()
    }

    /// Frequency from upward zero crossings over the middle half.
    fn frequency(x: &[f32]) -> f32 {
        let (a, b) = (x.len() / 4, x.len() * 3 / 4);
        let mut first = None;
        let mut last = 0usize;
        let mut count = 0usize;
        for i in a + 1..b {
            if x[i - 1] < 0.0 && x[i] >= 0.0 {
                if first.is_none() {
                    first = Some(i);
                } else {
                    count += 1;
                }
                last = i;
            }
        }
        count as f32 * SR as f32 / (last - first.unwrap()) as f32
    }

    fn rms(x: &[f32]) -> f32 {
        let (a, b) = (x.len() / 4, x.len() * 3 / 4);
        (x[a..b].iter().map(|v| v * v).sum::<f32>() / (b - a) as f32).sqrt()
    }

    #[test]
    fn stretching_keeps_pitch_and_level() {
        let input = sine(440.0, 2.0, 0.5);
        let n = fft_size(SR);
        for factor in [0.6, 1.5, 2.0] {
            let out = stretch_channel(&input, factor, n);
            assert_eq!(out.len(), (input.len() as f64 * factor).round() as usize);
            let f = frequency(&out);
            assert!((f - 440.0).abs() < 2.0, "factor {factor}: {f} Hz");
            let db = 20.0 * (rms(&out) / rms(&input)).log10();
            assert!(db.abs() < 1.0, "factor {factor}: level changed by {db:.2} dB");
            assert!(out.iter().all(|v| v.is_finite()));
        }
    }

    #[test]
    fn chords_survive_stretching() {
        // Two tones a fifth apart: both must still be there (no smearing
        // into one or the other).
        let a = sine(220.0, 1.5, 0.3);
        let b = sine(330.0, 1.5, 0.3);
        let mix: Vec<f32> = a.iter().zip(&b).map(|(x, y)| x + y).collect();
        let out = stretch_channel(&mix, 1.3, fft_size(SR));
        let level = |freq: f32| {
            let (s, e) = (out.len() / 4, out.len() * 3 / 4);
            let (mut re, mut im) = (0f32, 0f32);
            for (i, v) in out[s..e].iter().enumerate() {
                let ph = TWO_PI * freq * (s + i) as f32 / SR as f32;
                re += v * ph.cos();
                im += v * ph.sin();
            }
            2.0 * (re * re + im * im).sqrt() / (e - s) as f32
        };
        for f in [220.0, 330.0] {
            assert!((level(f) - 0.3).abs() < 0.05, "{f} Hz at {}", level(f));
        }
        assert!(level(275.0) < 0.02, "energy between the tones");
    }

    #[test]
    fn hits_land_at_the_stretched_times() {
        // Clicks every 0.25 s; stretched by 1.5 they must come every 0.375 s.
        let len = SR as usize * 2;
        let mut x = vec![0f32; len];
        for k in 0..8 {
            let at = k * SR as usize / 4;
            for i in 0..200 {
                x[at + i] = (1.0 - i as f32 / 200.0) * if i % 2 == 0 { 0.8 } else { -0.8 };
            }
        }
        let out = stretch_channel(&x, 1.5, fft_size(SR));
        for k in 1..7 {
            let expect = (k as f64 * SR as f64 / 4.0 * 1.5) as usize;
            let win = &out[expect - 2400..expect + 2400];
            let peak_at = win.iter().enumerate().max_by(|a, b| a.1.abs().total_cmp(&b.1.abs())).unwrap().0;
            let err = peak_at as i64 - 2400;
            assert!(err.abs() < 1200, "hit {k} off by {err} frames");
            // And the gap before the hit is quiet (the attack is not smeared
            // far ahead of it).
            let pre: f32 = out[expect - 6000..expect - 2400].iter().map(|v| v.abs()).fold(0.0, f32::max);
            assert!(pre < 0.2, "hit {k}: pre-echo {pre}");
        }
    }

    #[test]
    fn silence_and_noise_stay_finite() {
        let silent = vec![0f32; 30_000];
        assert!(stretch_channel(&silent, 1.7, 2048).iter().all(|v| *v == 0.0));
        let mut seed = 1u32;
        let noise: Vec<f32> = (0..40_000)
            .map(|_| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (seed >> 8) as f32 / (1u32 << 24) as f32 * 2.0 - 1.0
            })
            .collect();
        for f in [0.25, 3.0] {
            let out = stretch_channel(&noise, f, 2048);
            assert!(out.iter().all(|v| v.is_finite() && v.abs() < 4.0));
        }
        assert!(stretch_channel(&[], 2.0, 1024).is_empty());
    }

    #[test]
    fn samples_stretch_per_channel() {
        let src = Sample { id: "s".into(), name: "s".into(), sample_rate: SR, channels: vec![sine(300.0, 0.5, 0.4), sine(500.0, 0.5, 0.4)] };
        let out = stretch_sample(&src, 2.0, "fx".into());
        assert_eq!(out.channels.len(), 2);
        assert_eq!(out.frames(), src.frames() * 2);
        assert!((frequency(out.left()) - 300.0).abs() < 2.0);
        assert!((frequency(out.right()) - 500.0).abs() < 2.0);
    }
}
