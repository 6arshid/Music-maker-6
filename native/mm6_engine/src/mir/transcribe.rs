//! Audio → notes.
//!
//! - Melody (monophonic): YIN on the ~11 kHz mixdown (46 ms window,
//!   5.8 ms hop, 38 Hz–2.1 kHz): cumulative-mean-normalized difference
//!   with an absolute threshold of 0.15 and parabolic refinement. A frame
//!   is voiced when its aperiodicity is below 0.3 and its level within
//!   40 dB of the loudest frame. Pitches get a 5-frame median; notes split
//!   at unvoiced gaps, at pitch changes held for ≥ 3 frames (> 0.6
//!   semitone) and at level onsets (+6 dB within 46 ms). Notes shorter
//!   than 60 ms are dropped; velocity follows the note's peak RMS.
//! - Polyphonic (basic): 186 ms STFT (11.6 ms hop) of the ~11 kHz
//!   mixdown; interpolated spectral peaks; harmonic-sum salience over MIDI
//!   28–96 (10 harmonics, weights 0.85^(h−1), ±40 cent tolerance).
//!   Up to six F0s per frame are taken greedily; after each one its
//!   partials are subtracted, using a spectral-smoothness estimate for
//!   shared partials (Klapuri 2006). A candidate needs a real fundamental
//!   peak, which keeps sub-octave ghosts out. Per pitch, a note starts after
//!   3 of 4 active frames and ends after 4 inactive ones; its start is
//!   placed where it first reaches half its early strength (the long window
//!   otherwise hears notes early).
//! - Drums: band energies (46 ms STFT, 11.6 ms hop) in low (30–150 Hz),
//!   mid (0.3–4 kHz), upper-mid (4–6 kHz) and high (> 6 kHz) bands;
//!   onsets per band (≥ 6 dB rise, 4.5 dB in the high band). Low → kick (36) unless the mid band
//!   dominates; mid → snare (38) when its level is near or above the low
//!   band's; high (louder per bin than the upper-mid, so a snare's own
//!   top end does not count) → closed hat (42), open hat (46) or crash (49)
//!   by how fast the energy above the pre-hit level decays (15 dB in
//!   < 0.15 s, < 0.8 s, longer). A mid onset only counts as a snare when
//!   the mid band is about as loud per bin as the high band (a hat's skirt
//!   reaches into the mid band).
//!
//! Limits: melody mode follows the strongest periodic voice and gets
//! confused by dense accompaniment; polyphonic mode misses notes an
//! octave above another note (their partials coincide), and repeated
//! notes of the same pitch without a gap merge; drum classes are
//! band-based guesses (toms, rides and percussion map onto the nearest),
//! and hats under a ringing crash, or much quieter than a snare hit on
//! the same beat, are masked.

use super::{for_each_frame, inverse, forward, median, mono_at, pow2_near, spectral_peaks};
use crate::sample::Sample;

/// Transcription mode (the API's `u8`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Mode {
    Melody = 0,
    Polyphonic = 1,
    Drums = 2,
}

impl Mode {
    pub fn from_u8(v: u8) -> Option<Mode> {
        match v {
            0 => Some(Mode::Melody),
            1 => Some(Mode::Polyphonic),
            2 => Some(Mode::Drums),
            _ => None,
        }
    }
}

/// One transcribed note.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Note {
    pub start: f64,
    pub length: f64,
    pub key: u8,
    /// 0..1.
    pub velocity: f32,
}

/// Notes of `s` in the given mode, sorted by start.
pub fn transcribe(s: &Sample, mode: Mode) -> Vec<Note> {
    let mut notes = match mode {
        Mode::Melody => {
            let (x, sr) = mono_at(s, 11_025.0);
            melody(&x, sr)
        }
        Mode::Polyphonic => {
            let (x, sr) = mono_at(s, 11_025.0);
            polyphonic(&x, sr)
        }
        Mode::Drums => {
            let (x, sr) = mono_at(s, 22_050.0);
            drums(&x, sr)
        }
    };
    notes.sort_by(|a, b| a.start.total_cmp(&b.start).then(a.key.cmp(&b.key)));
    notes
}

fn velocity(level_db: f64, max_db: f64, range: f64) -> f32 {
    (1.0 + (level_db - max_db) / range).clamp(0.1, 1.0) as f32
}

// ---- melody -----------------------------------------------------------

struct PitchTrack {
    /// MIDI pitch per frame (NaN = unvoiced).
    midi: Vec<f32>,
    rms_db: Vec<f32>,
    hop_sec: f64,
}

fn yin_track(x: &[f32], sr: f64) -> PitchTrack {
    let w = pow2_near(sr * 0.046);
    let tau_max = ((sr / 38.0).ceil() as usize).min(w);
    let tau_min = ((sr / 2100.0).floor() as usize).max(2);
    let hop = ((sr * 0.0058).round() as usize).max(1);
    let frame = w + tau_max + 2;
    let m = frame.next_power_of_two();
    let (fwd, inv) = (forward(m), inverse(m));
    let mut seg = vec![0.0f32; frame];
    let mut a_in = fwd.make_input_vec();
    let mut b_in = fwd.make_input_vec();
    let mut a_sp = fwd.make_output_vec();
    let mut b_sp = fwd.make_output_vec();
    let mut r = inv.make_output_vec();
    let mut scratch = fwd.make_scratch_vec();
    let mut iscratch = inv.make_scratch_vec();
    let mut energy = vec![0.0f64; frame + 1];
    let mut d = vec![0.0f32; tau_max + 1];
    let frames = super::frame_count(x.len(), hop);
    let mut midi = Vec::with_capacity(frames);
    let mut rms_db = Vec::with_capacity(frames);
    let mut aper = Vec::with_capacity(frames);
    for t in 0..frames {
        let start = (t * hop) as isize - (w / 2) as isize;
        for (i, v) in seg.iter_mut().enumerate() {
            let p = start + i as isize;
            *v = if p >= 0 && (p as usize) < x.len() { x[p as usize] } else { 0.0 };
        }
        energy[0] = 0.0;
        for i in 0..frame {
            energy[i + 1] = energy[i] + (seg[i] as f64).powi(2);
        }
        let e0 = energy[w];
        rms_db.push(super::db((e0 / w as f64).sqrt()) as f32);
        if e0 < 1e-10 {
            midi.push(f32::NAN);
            aper.push(1.0);
            continue;
        }
        a_in.fill(0.0);
        a_in[..frame].copy_from_slice(&seg);
        b_in.fill(0.0);
        b_in[..w].copy_from_slice(&seg[..w]);
        if fwd.process_with_scratch(&mut a_in, &mut a_sp, &mut scratch).is_err() || fwd.process_with_scratch(&mut b_in, &mut b_sp, &mut scratch).is_err() {
            midi.push(f32::NAN);
            aper.push(1.0);
            continue;
        }
        for (a, b) in a_sp.iter_mut().zip(&b_sp) {
            *a *= b.conj();
        }
        a_sp[0].im = 0.0;
        if let Some(last) = a_sp.last_mut() {
            last.im = 0.0;
        }
        if inv.process_with_scratch(&mut a_sp, &mut r, &mut iscratch).is_err() {
            midi.push(f32::NAN);
            aper.push(1.0);
            continue;
        }
        let scale = 1.0 / m as f32;
        let mut cum = 0.0f32;
        d[0] = 1.0;
        for tau in 1..=tau_max {
            let et = (energy[tau + w] - energy[tau]) as f32;
            let diff = (e0 as f32 + et - 2.0 * r[tau] * scale).max(0.0);
            cum += diff;
            d[tau] = if cum > 1e-20 { diff * tau as f32 / cum } else { 1.0 };
        }
        let mut best = None;
        let mut tau = tau_min;
        while tau < tau_max {
            if d[tau] < 0.15 {
                while tau + 1 < tau_max && d[tau + 1] < d[tau] {
                    tau += 1;
                }
                best = Some(tau);
                break;
            }
            tau += 1;
        }
        let tau = best.unwrap_or_else(|| (tau_min..tau_max).min_by(|a, b| d[*a].total_cmp(&d[*b])).unwrap_or(tau_min));
        let (ya, yb, yc) = (d[tau - 1], d[tau], d[tau + 1]);
        let den = ya - 2.0 * yb + yc;
        let shift = if den.abs() > 1e-12 { (0.5 * (ya - yc) / den).clamp(-0.5, 0.5) } else { 0.0 };
        let f0 = sr / (tau as f64 + shift as f64);
        midi.push((69.0 + 12.0 * (f0 / 440.0).log2()) as f32);
        aper.push(yb);
    }
    let max_db = rms_db.iter().cloned().fold(-200.0f32, f32::max);
    let floor = (max_db - 40.0).max(-60.0);
    for i in 0..midi.len() {
        if aper[i] > 0.3 || rms_db[i] < floor {
            midi[i] = f32::NAN;
        }
    }
    // 5-frame median over voiced neighbours.
    let smooth: Vec<f32> = (0..midi.len())
        .map(|i| {
            if midi[i].is_nan() {
                return f32::NAN;
            }
            let mut v: Vec<f32> = midi[i.saturating_sub(2)..(i + 3).min(midi.len())].iter().copied().filter(|p| !p.is_nan()).collect();
            median(&mut v)
        })
        .collect();
    PitchTrack { midi: smooth, rms_db, hop_sec: hop as f64 / sr }
}

fn melody(x: &[f32], sr: f64) -> Vec<Note> {
    let tr = yin_track(x, sr);
    let n = tr.midi.len();
    let min_frames = (0.06 / tr.hop_sec).ceil() as usize;
    let look = ((0.046 / tr.hop_sec).round() as usize).max(2);
    let rise: Vec<f32> = (0..n)
        .map(|t| {
            let lo = tr.rms_db[t.saturating_sub(look)..t].iter().cloned().fold(f32::MAX, f32::min);
            if lo == f32::MAX {
                0.0
            } else {
                tr.rms_db[t] - lo
            }
        })
        .collect();
    let onset: Vec<bool> = (0..n).map(|t| rise[t] > 6.0 && (t == 0 || rise[t] >= rise[t - 1]) && (t + 1 >= n || rise[t] > rise[t + 1])).collect();
    let max_db = tr.rms_db.iter().cloned().fold(-200.0f32, f32::max) as f64;
    let mut notes = Vec::new();
    // Current note: first frame, its pitches, its loudest frame.
    let mut cur: Option<(usize, Vec<f32>, f32)> = None;
    let mut unvoiced = 0;
    let mut deviate = 0;
    let close = |c: (usize, Vec<f32>, f32), end: usize, notes: &mut Vec<Note>| {
        let (start, mut p, level) = c;
        if end > start && end - start >= min_frames && !p.is_empty() {
            let key = median(&mut p).round().clamp(0.0, 127.0) as u8;
            notes.push(Note {
                start: start as f64 * tr.hop_sec,
                length: (end - start) as f64 * tr.hop_sec,
                key,
                velocity: velocity(level as f64, max_db, 40.0),
            });
        }
    };
    for t in 0..n {
        let p = tr.midi[t];
        if p.is_nan() {
            unvoiced += 1;
            if unvoiced >= 2 {
                if let Some(c) = cur.take() {
                    close(c, t + 1 - unvoiced, &mut notes);
                }
            }
            continue;
        }
        unvoiced = 0;
        let Some(c) = cur.as_mut() else {
            cur = Some((t, vec![p], tr.rms_db[t]));
            deviate = 0;
            continue;
        };
        let mut tail = c.1[c.1.len().saturating_sub(8)..].to_vec();
        let reference = median(&mut tail);
        if (p - reference).abs() > 0.6 {
            deviate += 1;
            c.1.push(p);
            if deviate >= 3 {
                // The deviating frames start the next note.
                let moved = c.1.split_off(c.1.len() - deviate);
                let split = t + 1 - deviate;
                if let Some(o) = cur.take() {
                    close(o, split, &mut notes);
                }
                cur = Some((split, moved, tr.rms_db[t]));
                deviate = 0;
            }
            continue;
        }
        deviate = 0;
        if onset[t] && t - c.0 >= min_frames {
            if let Some(o) = cur.take() {
                close(o, t, &mut notes);
            }
            cur = Some((t, vec![p], tr.rms_db[t]));
            continue;
        }
        c.1.push(p);
        c.2 = c.2.max(tr.rms_db[t]);
    }
    if let Some(c) = cur.take() {
        close(c, n - unvoiced, &mut notes);
    }
    notes
}

// ---- polyphonic -------------------------------------------------------

const LOW_KEY: i32 = 28;
const HIGH_KEY: i32 = 96;
const KEYS: usize = (HIGH_KEY - LOW_KEY + 1) as usize;
const HARMONICS: usize = 10;

/// Active pitches per frame: (key index, strength).
fn multi_f0(x: &[f32], sr: f64) -> (Vec<Vec<(usize, f32)>>, f64) {
    let n = pow2_near(sr * 0.186);
    let hop = (n / 16).max(1);
    let bin_hz = sr / n as f64;
    let weights: Vec<f32> = (0..HARMONICS).map(|h| 0.85f32.powi(h as i32)).collect();
    let low_hz = 440.0 * 2f64.powf((LOW_KEY as f64 - 69.0) / 12.0);
    let mut out = Vec::new();
    let mut raw = Vec::new();
    for_each_frame(x, n, hop, |_, mags| {
        let max = mags.iter().cloned().fold(0.0f32, f32::max);
        let hi = ((sr * 0.45) / bin_hz) as usize;
        spectral_peaks(mags, (low_hz * 0.9 / bin_hz) as usize, hi, (max * 0.003).max(3e-5), &mut raw);
        let mut peaks: Vec<(f64, f32)> = raw.iter().map(|&(b, a)| (b as f64 * bin_hz, a)).collect();
        let mut chosen: Vec<(usize, f32)> = Vec::new();
        let mut first = 0.0f32;
        for _ in 0..6 {
            // amps[key][h] = (amplitude, peak index)
            let mut amps = vec![[(0.0f32, usize::MAX); HARMONICS]; KEYS];
            for (i, &(f, a)) in peaks.iter().enumerate() {
                if a <= 0.0 {
                    continue;
                }
                for h in 1..=HARMONICS {
                    let f0 = f / h as f64;
                    if f0 < low_hz * 0.97 {
                        break;
                    }
                    let pm = 69.0 + 12.0 * (f0 / 440.0).log2();
                    let key = pm.round() as i32;
                    let dev = (pm - key as f64).abs();
                    if !(LOW_KEY..=HIGH_KEY).contains(&key) || dev > 0.4 {
                        continue;
                    }
                    let v = a * (1.0 - (dev / 0.5).powi(2)) as f32;
                    let slot = &mut amps[(key - LOW_KEY) as usize][h - 1];
                    if v > slot.0 {
                        *slot = (v, i);
                    }
                }
            }
            let mut best: Option<(usize, f32)> = None;
            for (k, row) in amps.iter().enumerate() {
                if chosen.iter().any(|(c, _)| (*c as i32 - k as i32).abs() <= 1) {
                    continue;
                }
                let strongest = row.iter().map(|v| v.0).fold(0.0f32, f32::max);
                if row[0].0 <= 0.0 || row[0].0 < 0.1 * strongest {
                    continue;
                }
                let sal: f32 = row.iter().zip(&weights).map(|(v, w)| v.0 * w).sum();
                if best.is_none_or(|b| sal > b.1) {
                    best = Some((k, sal));
                }
            }
            let Some((k, sal)) = best else {
                break;
            };
            if chosen.is_empty() {
                first = sal;
            } else if sal < 0.2 * first {
                break;
            }
            chosen.push((k, sal));
            // Subtract this note's partials (smoothness for shared ones).
            let row = amps[k];
            for h in 0..HARMONICS {
                let (a, i) = row[h];
                if i == usize::MAX {
                    continue;
                }
                let est = if h == 0 {
                    a
                } else {
                    let (lo, hi) = (h - 1, (h + 1).min(HARMONICS - 1));
                    let mean = row[lo..=hi].iter().map(|v| v.0).sum::<f32>() / (hi - lo + 1) as f32;
                    a.min(mean)
                };
                peaks[i].1 = (peaks[i].1 - est).max(0.0);
            }
        }
        out.push(chosen);
    });
    (out, hop as f64 / sr)
}

fn polyphonic(x: &[f32], sr: f64) -> Vec<Note> {
    let (frames, hop_sec) = multi_f0(x, sr);
    let n = frames.len();
    let mut act = vec![vec![0.0f32; n]; KEYS];
    for (t, f) in frames.iter().enumerate() {
        for &(k, s) in f {
            act[k][t] = s;
        }
    }
    let global = act.iter().flatten().cloned().fold(0.0f32, f32::max);
    let floor = global * 10f32.powf(-35.0 / 20.0);
    let min_frames = (0.06 / hop_sec).ceil() as usize;
    let early = (0.2 / hop_sec).ceil() as usize;
    let mut notes = Vec::new();
    for (k, a) in act.iter().enumerate() {
        let on = |t: usize| a[t] > floor;
        let mut t = 0;
        while t < n {
            if !(on(t) && (t..(t + 4).min(n)).filter(|&i| on(i)).count() >= 3) {
                t += 1;
                continue;
            }
            let start = t;
            let mut last = t;
            while t < n && t - last < 4 {
                if on(t) {
                    last = t;
                }
                t += 1;
            }
            let end = last + 1;
            // Start where the note first reaches half its early strength.
            let peak = a[start..(start + early).min(end)].iter().cloned().fold(0.0f32, f32::max);
            let s2 = (start..end).find(|&i| a[i] >= 0.5 * peak).unwrap_or(start);
            let mut body: Vec<f32> = a[s2..end].iter().copied().filter(|v| *v > 0.0).collect();
            let typical = median(&mut body);
            let e2 = (s2..end).rev().find(|&i| a[i] >= 0.5 * typical).map_or(end, |i| i + 1);
            if e2 > s2 && e2 - s2 >= min_frames {
                let level = a[s2..e2].iter().cloned().fold(0.0f32, f32::max);
                notes.push(Note {
                    start: s2 as f64 * hop_sec,
                    length: (e2 - s2) as f64 * hop_sec,
                    key: (k as i32 + LOW_KEY) as u8,
                    velocity: velocity(super::db(level as f64), super::db(global as f64), 40.0),
                });
            }
        }
    }
    notes
}

// ---- drums ------------------------------------------------------------

const KICK: u8 = 36;
const SNARE: u8 = 38;
const CLOSED_HAT: u8 = 42;
const OPEN_HAT: u8 = 46;
const CRASH: u8 = 49;

/// Band levels in dB per frame: total energy for low/mid, per-bin mean for
/// upper-mid and high.
struct Bands {
    low: Vec<f32>,
    mid: Vec<f32>,
    mid_mean: Vec<f32>,
    umid: Vec<f32>,
    high: Vec<f32>,
    fps: f64,
}

fn bands(x: &[f32], sr: f64) -> Bands {
    let n = pow2_near(sr * 0.046);
    let hop = (n / 4).max(1);
    let bin_hz = sr / n as f64;
    let nyq = sr * 0.5;
    let (umid_lo, high_lo) = if nyq >= 7000.0 { (4000.0, 6000.0) } else { (0.45 * nyq, 0.6 * nyq) };
    let range = |lo: f64, hi: f64| ((lo / bin_hz).ceil().max(1.0) as usize, ((hi / bin_hz).floor() as usize).min(n / 2));
    let rl = range(30.0, 150.0);
    let rm = range(300.0, umid_lo.min(4000.0));
    let ru = range(umid_lo, high_lo);
    let rh = range(high_lo, nyq * 0.96);
    let mut b = Bands { low: Vec::new(), mid: Vec::new(), mid_mean: Vec::new(), umid: Vec::new(), high: Vec::new(), fps: sr / hop as f64 };
    let level = |m: &[f32], (lo, hi): (usize, usize), mean: bool| -> f32 {
        if hi < lo {
            return -120.0;
        }
        let e: f32 = m[lo..=hi].iter().map(|v| v * v).sum();
        let e = if mean { e / (hi - lo + 1) as f32 } else { e };
        10.0 * (e + 1e-12).log10()
    };
    for_each_frame(x, n, hop, |_, m| {
        b.low.push(level(m, rl, false));
        b.mid.push(level(m, rm, false));
        b.mid_mean.push(level(m, rm, true));
        b.umid.push(level(m, ru, true));
        b.high.push(level(m, rh, true));
    });
    b
}

/// Frames where `e` rises ≥ `min_rise` dB over its minimum of the previous three
/// frames (a local maximum of that rise), loud enough at once (within
/// 35 dB of the band's maximum), at least 50 ms apart.
fn band_onsets(e: &[f32], fps: f64, min_rise: f32) -> Vec<usize> {
    let n = e.len();
    let max = e.iter().cloned().fold(-200.0f32, f32::max);
    let rise: Vec<f32> = (0..n)
        .map(|t| {
            let lo = e[t.saturating_sub(3)..t].iter().cloned().fold(f32::MAX, f32::min);
            if lo == f32::MAX {
                e[t] + 120.0
            } else {
                e[t] - lo
            }
        })
        .collect();
    let gap = (0.05 * fps).ceil() as usize;
    let mut out: Vec<usize> = Vec::new();
    for t in 0..n {
        let local = (t.saturating_sub(2)..(t + 3).min(n)).all(|i| rise[i] <= rise[t]);
        let level = e[t..(t + 2).min(n)].iter().cloned().fold(-200.0f32, f32::max);
        if rise[t] >= min_rise && local && level > max - 35.0 && level > -100.0 && out.last().is_none_or(|&l| t - l >= gap) {
            out.push(t);
        }
    }
    out
}

fn peak_after(e: &[f32], t: usize) -> f32 {
    e[t..(t + 4).min(e.len())].iter().cloned().fold(-200.0f32, f32::max)
}

fn drums(x: &[f32], sr: f64) -> Vec<Note> {
    let b = bands(x, sr);
    let fps = b.fps;
    let near = |list: &[usize], t: usize| list.iter().any(|&u| (u as isize - t as isize).abs() <= 2);
    let lo_on = band_onsets(&b.low, fps, 6.0);
    let mid_on = band_onsets(&b.mid, fps, 6.0);
    // Hats often sit on a ringing open hat or cymbal: a smaller rise.
    let hi_on = band_onsets(&b.high, fps, 4.5);
    let maxes = [&b.low, &b.mid, &b.high].map(|e| e.iter().cloned().fold(-200.0f32, f32::max) as f64);
    let mut notes = Vec::new();
    let mut push = |t: usize, key: u8, level: f32, max: f64| {
        notes.push(Note { start: t as f64 / fps, length: 0.1, key, velocity: velocity(level as f64, max, 30.0) });
    };
    for &t in &lo_on {
        let (l, m) = (peak_after(&b.low, t), peak_after(&b.mid, t));
        if l >= m - 6.0 {
            push(t, KICK, l, maxes[0]);
        }
    }
    for &t in &mid_on {
        let (l, m) = (peak_after(&b.low, t), peak_after(&b.mid, t));
        // A hat's skirt reaches into the mid band too; a snare is at least
        // as loud per bin in the mid band as in the high band.
        if m >= l - 12.0 && peak_after(&b.mid_mean, t) >= peak_after(&b.high, t) - 3.0 {
            push(t, SNARE, m, maxes[1]);
        }
    }
    for (i, &t) in hi_on.iter().enumerate() {
        let (h, u) = (peak_after(&b.high, t), peak_after(&b.umid, t));
        if h < u && near(&mid_on, t) {
            continue;
        }
        // Decay of the energy above the level before the hit, until the
        // next high onset (≤ 0.4 s): time to fall 15 dB.
        let pre = b.high[t.saturating_sub(3)..t].iter().cloned().fold(f32::MAX, f32::min);
        let pre = if pre == f32::MAX { 0.0 } else { 10f64.powf(pre as f64 / 10.0) };
        let excess = |j: usize| (10f64.powf(b.high[j] as f64 / 10.0) - pre).max(1e-20);
        let p = (t..(t + 4).min(b.high.len())).max_by(|x, y| b.high[*x].total_cmp(&b.high[*y])).unwrap_or(t);
        let limit = hi_on.get(i + 1).map_or(b.high.len(), |&u| u.saturating_sub(2)).min(p + (0.4 * fps) as usize).min(b.high.len() - 1);
        let t15 = if limit <= p {
            0.0
        } else if let Some(j) = (p + 1..=limit).find(|&j| excess(j) <= excess(p) * 10f64.powf(-1.5)) {
            (j - p) as f64 / fps
        } else {
            let drop = 10.0 * (excess(p) / excess(limit)).log10();
            if drop > 0.5 {
                15.0 * (limit - p) as f64 / fps / drop
            } else {
                f64::INFINITY
            }
        };
        let key = if t15 < 0.15 {
            CLOSED_HAT
        } else if t15 < 0.8 {
            OPEN_HAT
        } else {
            CRASH
        };
        push(t, key, h, maxes[2]);
    }
    notes
}

#[cfg(test)]
mod tests {
    use super::super::testsig::{add_hat, add_kick, add_note, add_snare, sample, Noise};
    use super::*;

    /// Onset-only note F-measure (pitch must match, onset within `tol`).
    fn f_measure(found: &[Note], truth: &[(f64, u8)], tol: f64) -> f64 {
        let mut used = vec![false; found.len()];
        let mut hits = 0;
        for &(t, k) in truth {
            if let Some(i) = (0..found.len()).find(|&i| !used[i] && found[i].key == k && (found[i].start - t).abs() <= tol) {
                used[i] = true;
                hits += 1;
            }
        }
        let p = hits as f64 / found.len().max(1) as f64;
        let r = hits as f64 / truth.len().max(1) as f64;
        if p + r == 0.0 {
            0.0
        } else {
            2.0 * p * r / (p + r)
        }
    }

    #[test]
    fn melody_is_recovered() {
        let sr = 44_100.0;
        // A tune with leaps, a repeated note and a low and a high note.
        let tune: [(f64, f64, u8); 10] =
            [(0.2, 0.3, 60), (0.55, 0.3, 62), (0.9, 0.3, 64), (1.25, 0.3, 64), (1.6, 0.5, 67), (2.15, 0.25, 72), (2.45, 0.25, 71), (2.75, 0.6, 69), (3.4, 0.4, 45), (3.9, 0.4, 84)];
        let mut x = vec![0.0f32; (4.5 * sr) as usize];
        for &(t, d, k) in &tune {
            add_note(&mut x, sr, t, d, k as f64, 0.4);
        }
        let notes = transcribe(&sample(44_100, vec![x]), Mode::Melody);
        let truth: Vec<(f64, u8)> = tune.iter().map(|n| (n.0, n.2)).collect();
        let f = f_measure(&notes, &truth, 0.05);
        assert!(f >= 0.9, "F {f:.2}: {notes:?}");
        for n in &notes {
            assert!(n.velocity > 0.3 && n.velocity <= 1.0 && n.length >= 0.06);
        }
    }

    #[test]
    fn chords_are_recovered_polyphonically() {
        let sr = 22_050.0;
        // C, F/A, G7 (no octave doublings: those are a known limit).
        let chords: [&[u8]; 3] = [&[48, 64, 67, 72], &[45, 60, 65, 69], &[43, 59, 62, 65, 67]];
        let mut x = vec![0.0f32; (4.0 * sr) as usize];
        let mut truth = Vec::new();
        for (i, c) in chords.iter().enumerate() {
            let t = 0.3 + i as f64 * 1.2;
            for &k in c.iter() {
                add_note(&mut x, sr, t, 1.0, k as f64, 0.15);
                truth.push((t, k));
            }
        }
        let notes = transcribe(&sample(22_050, vec![x]), Mode::Polyphonic);
        let f = f_measure(&notes, &truth, 0.05);
        assert!(f >= 0.8, "F {f:.2}: {:?}", notes.iter().map(|n| (n.key, (n.start * 100.0).round() / 100.0)).collect::<Vec<_>>());
    }

    #[test]
    fn drum_hits_are_classified() {
        let sr = 44_100.0;
        let mut noise = Noise::new(11);
        let beat = 0.5;
        let mut x = vec![0.0f32; (8.6 * sr) as usize];
        let mut truth = Vec::new();
        add_hat(&mut x, sr, 0.1, 1.2, 0.3, &mut noise);
        truth.push((0.1, CRASH));
        for i in 0..16 {
            let t = 0.1 + i as f64 * beat;
            if i % 2 == 0 {
                add_kick(&mut x, sr, t, 0.8);
                truth.push((t, KICK));
            } else {
                add_snare(&mut x, sr, t, 0.5, &mut noise);
                truth.push((t, SNARE));
            }
            // Hats start in bar 2: under the ringing crash they are masked
            // (a known limit).
            if i < 4 {
                continue;
            }
            add_hat(&mut x, sr, t, 0.025, 0.25, &mut noise);
            truth.push((t, CLOSED_HAT));
            let off = t + beat / 2.0;
            if i % 4 == 3 {
                add_hat(&mut x, sr, off, 0.3, 0.25, &mut noise);
                truth.push((off, OPEN_HAT));
            } else {
                add_hat(&mut x, sr, off, 0.025, 0.2, &mut noise);
                truth.push((off, CLOSED_HAT));
            }
        }
        let notes = transcribe(&sample(44_100, vec![x]), Mode::Drums);
        let f = f_measure(&notes, &truth, 0.05);
        let per = |k: u8| f_measure(&notes.iter().copied().filter(|n| n.key == k).collect::<Vec<_>>(), &truth.iter().copied().filter(|t| t.1 == k).collect::<Vec<_>>(), 0.05);
        assert!(f >= 0.85, "F {f:.2}: kick {:.2} snare {:.2} hat {:.2} open {:.2} crash {:.2}", per(KICK), per(SNARE), per(CLOSED_HAT), per(OPEN_HAT), per(CRASH));
        // Closed hats on the snare beats are 8 dB under the snare: masked.
        assert!(per(KICK) >= 0.9 && per(SNARE) >= 0.9 && per(CLOSED_HAT) >= 0.75, "kick {:.2} snare {:.2} hat {:.2}", per(KICK), per(SNARE), per(CLOSED_HAT));
    }

    #[test]
    fn silence_noise_and_short_input() {
        for mode in [Mode::Melody, Mode::Polyphonic, Mode::Drums] {
            assert!(transcribe(&sample(44_100, vec![vec![0.0; 44_100]]), mode).is_empty(), "{mode:?}");
            assert!(transcribe(&sample(8000, vec![vec![]]), mode).is_empty());
            assert!(transcribe(&sample(8000, vec![vec![0.3; 5]]), mode).iter().all(|n| n.length.is_finite()));
            let mut nz = Noise::new(2);
            let x: Vec<f32> = (0..96_000).map(|_| nz.next() * 0.2).collect();
            let notes = transcribe(&sample(96_000, vec![x]), mode);
            assert!(notes.iter().all(|n| n.start.is_finite() && n.velocity.is_finite()));
            if mode == Mode::Melody {
                assert!(notes.len() <= 2, "noise gave {} melody notes", notes.len());
            }
        }
        assert_eq!(Mode::from_u8(2), Some(Mode::Drums));
        assert_eq!(Mode::from_u8(3), None);
    }
}
