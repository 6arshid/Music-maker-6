//! Chromagram and key.
//!
//! Chroma: STFT (186 ms Hann, 46 ms hop) of the ~22 kHz mixdown; spectral
//! peaks between 27.5 Hz and 5 kHz, frequency refined by parabolic
//! interpolation (so the low octaves stay usable despite wide bins). The
//! tuning reference is the amplitude-weighted circular mean of every
//! peak's offset from the 440 Hz grid, so a detuned recording still lands
//! on the right pitch classes. Each peak adds its amplitude to the nearest
//! pitch class with a raised-cosine weight (zero at ±50 cents). Peaks
//! below 200 Hz also form a separate bass chroma (used by chords).
//!
//! Key: the summed chroma is correlated (Pearson) with the
//! Krumhansl–Kessler major and minor profiles in all 24 rotations; the
//! best and second-best keys are reported. Confidence combines the best
//! correlation and its margin over the runner-up.
//!
//! Limits: one key per file (modulations average out); relative
//! major/minor and modes (Dorian, Mixolydian…) are the usual confusions.

use super::{for_each_frame, pow2_near, spectral_peaks};

/// Krumhansl–Kessler probe-tone profiles, C first.
const MAJOR: [f32; 12] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
const MINOR: [f32; 12] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

const SHARPS: [&str; 12] = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"];
const FLATS: [&str; 12] = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"];

/// Pitch-class profile over time.
#[derive(Debug, Clone, Default)]
pub struct Chroma {
    /// One 12-bin vector (C first) per frame.
    pub frames: Vec<[f32; 12]>,
    /// The same from peaks below 200 Hz only (the bass line).
    pub bass: Vec<[f32; 12]>,
    /// Spectral energy of each frame (full-scale sine ≈ 1.5).
    pub energy: Vec<f32>,
    /// Frame `t` is centred on `t · hop_sec` seconds.
    pub hop_sec: f64,
    /// Detected tuning offset from A = 440 Hz, in cents.
    pub tuning_cents: f32,
}

/// Key estimate. Roots are pitch classes, 0 = C … 11 = B.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct KeyEstimate {
    pub root: u8,
    pub minor: bool,
    /// 0..1.
    pub confidence: f32,
    pub second_root: u8,
    pub second_minor: bool,
}

/// Chromagram of mono `x` at rate `sr`.
pub fn chromagram(x: &[f32], sr: f64) -> Chroma {
    let n = pow2_near(sr * 0.186);
    let hop = n / 4;
    let bin_hz = sr / n as f64;
    let lo = (27.5 / bin_hz).floor() as usize;
    let hi = ((5000.0f64.min(sr * 0.45)) / bin_hz).ceil() as usize;
    let mut peaks_per_frame: Vec<Vec<(f32, f32)>> = Vec::new();
    let mut energy = Vec::new();
    let mut scratch = Vec::new();
    // Tuning: Σ a·e^{iθ}, θ = 2π · (semitones from A440 mod 1).
    let (mut re, mut im) = (0.0f64, 0.0f64);
    for_each_frame(x, n, hop, |_, mags| {
        let e: f32 = mags.iter().map(|m| m * m).sum();
        let max = mags[lo.min(mags.len() - 1)..hi.min(mags.len())].iter().cloned().fold(0.0f32, f32::max);
        spectral_peaks(mags, lo, hi, (max * 0.01).max(1e-5), &mut scratch);
        let peaks: Vec<(f32, f32)> = scratch.iter().map(|&(bin, a)| ((bin as f64 * bin_hz) as f32, a)).filter(|p| p.0 >= 27.5).collect();
        for &(f, a) in &peaks {
            let semis = 12.0 * (f as f64 / 440.0).log2();
            let th = 2.0 * std::f64::consts::PI * semis;
            re += a as f64 * th.cos();
            im += a as f64 * th.sin();
        }
        energy.push(e);
        peaks_per_frame.push(peaks);
    });
    let tuning = if re.abs() + im.abs() > 1e-9 { im.atan2(re) / (2.0 * std::f64::consts::PI) } else { 0.0 };
    let reference = 440.0 * 2f64.powf(tuning / 12.0);
    let mut frames = Vec::with_capacity(peaks_per_frame.len());
    let mut bass = Vec::with_capacity(peaks_per_frame.len());
    for peaks in &peaks_per_frame {
        let (mut c, mut b) = ([0.0f32; 12], [0.0f32; 12]);
        for &(f, a) in peaks {
            let p = 12.0 * (f as f64 / reference).log2() + 69.0;
            let near = p.round();
            let d = p - near;
            let w = (std::f64::consts::PI * d).cos().powi(2) as f32;
            let pc = (near as i64).rem_euclid(12) as usize;
            c[pc] += a * w;
            if f < 200.0 {
                b[pc] += a * w;
            }
        }
        frames.push(c);
        bass.push(b);
    }
    Chroma { frames, bass, energy, hop_sec: hop as f64 / sr, tuning_cents: (tuning * 100.0) as f32 }
}

fn correlate(x: &[f32; 12], profile: &[f32; 12], root: usize) -> f32 {
    let mx = x.iter().sum::<f32>() / 12.0;
    let mp = profile.iter().sum::<f32>() / 12.0;
    let (mut sxy, mut sxx, mut syy) = (0.0f32, 0.0f32, 0.0f32);
    for (pc, &xv) in x.iter().enumerate() {
        let p = profile[(pc + 12 - root) % 12];
        sxy += (xv - mx) * (p - mp);
        sxx += (xv - mx) * (xv - mx);
        syy += (p - mp) * (p - mp);
    }
    if sxx <= 1e-12 {
        0.0
    } else {
        sxy / (sxx * syy).sqrt()
    }
}

/// Key from the summed chroma.
pub fn estimate(chroma: &Chroma) -> KeyEstimate {
    let mut total = [0.0f32; 12];
    for f in &chroma.frames {
        for (t, v) in total.iter_mut().zip(f) {
            *t += v;
        }
    }
    key_of(&total)
}

/// Key from one 12-bin pitch-class profile.
pub fn key_of(total: &[f32; 12]) -> KeyEstimate {
    let mut scores: Vec<(f32, u8, bool)> = (0..12u8)
        .flat_map(|r| [(correlate(total, &MAJOR, r as usize), r, false), (correlate(total, &MINOR, r as usize), r, true)])
        .collect();
    scores.sort_by(|a, b| b.0.total_cmp(&a.0));
    let (r1, root, minor) = scores[0];
    let (r2, second_root, second_minor) = scores[1];
    let confidence = if r1 > 0.0 { (r1.clamp(0.0, 1.0) * (1.0 - (-(r1 - r2) / 0.05).exp())).clamp(0.0, 1.0) } else { 0.0 };
    KeyEstimate { root, minor, confidence, second_root, second_minor }
}

/// Whether a key is written with flats: sharp keys are G D A E B F# major
/// and E B F# C# G# minor; everything else (C and A minor included) uses
/// flats.
pub fn prefers_flats(root: u8, minor: bool) -> bool {
    let sharp = if minor { [4, 11, 6, 1, 8].contains(&root) } else { [7, 2, 9, 4, 11, 6].contains(&root) };
    !sharp
}

/// Pitch-class name, e.g. 10 → "Bb" (flats) or "A#".
pub fn pitch_name(pc: u8, flats: bool) -> &'static str {
    let i = (pc % 12) as usize;
    if flats {
        FLATS[i]
    } else {
        SHARPS[i]
    }
}

/// Key name in its own spelling, e.g. "A minor", "Eb major", "F# major".
pub fn key_name(root: u8, minor: bool) -> String {
    format!("{} {}", pitch_name(root, prefers_flats(root, minor)), if minor { "minor" } else { "major" })
}

#[cfg(test)]
mod tests {
    use super::super::testsig::{midi_hz, progression, A_HARMONIC, A_MINOR, C_MAJOR};
    use super::*;

    #[test]
    fn keys_of_synthetic_progressions() {
        let sr = 22_050.0;
        let cases: [(&[&[i32]], u8, bool, f64); 6] = [
            (&C_MAJOR, 0, false, 0.0),
            (&A_MINOR, 9, true, 0.0),
            (&A_HARMONIC, 9, true, 0.0),
            // Detuned by 35 cents: tuning estimation keeps it on C.
            (&C_MAJOR, 0, false, 35.0),
            // Transposed to E major (sharps) and F minor (flats).
            (&[&[64, 68, 71], &[59, 63, 66], &[61, 64, 68], &[57, 61, 64]], 4, false, 0.0),
            (&[&[53, 56, 60], &[48, 51, 55], &[49, 53, 56], &[46, 49, 53]], 5, true, -20.0),
        ];
        for (chords, root, minor, detune) in cases {
            let x = progression(chords, 1.0, 3, sr, detune);
            let c = chromagram(&x, sr);
            let k = estimate(&c);
            assert_eq!((k.root, k.minor), (root, minor), "{chords:?} detune {detune}: {}", key_name(k.root, k.minor));
            assert!(k.confidence > 0.2, "confidence {}", k.confidence);
            assert!((c.tuning_cents as f64 - detune).abs() < 10.0, "tuning {} vs {detune}", c.tuning_cents);
        }
    }

    #[test]
    fn spelling_follows_the_key() {
        assert_eq!(key_name(9, true), "A minor");
        assert_eq!(key_name(6, false), "F# major");
        assert_eq!(key_name(3, false), "Eb major");
        assert_eq!(key_name(1, true), "C# minor");
        assert_eq!(key_name(3, true), "Eb minor");
        assert!(prefers_flats(0, false) && !prefers_flats(7, false));
        assert_eq!(pitch_name(10, true), "Bb");
        assert_eq!(pitch_name(10, false), "A#");
    }

    #[test]
    fn silence_gives_a_finite_zero_confidence_key() {
        let c = chromagram(&vec![0.0; 22_050], 22_050.0);
        let k = estimate(&c);
        assert_eq!(k.confidence, 0.0);
        let one = chromagram(&[0.5], 22_050.0);
        assert!(estimate(&one).confidence.is_finite());
        assert!(midi_hz(69.0) == 440.0);
    }
}
