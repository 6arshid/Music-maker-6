//! Chord recognition.
//!
//! The chromagram is averaged per beat (or per 0.5 s when there is no
//! reliable beat), normalized and compared (cosine) with binary templates
//! for 12 roots × {maj, min, 7, maj7, min7, dim, sus4}; four-note and
//! unusual templates carry a small penalty so plain triads win ties, and
//! a root that the bass line (chroma below 200 Hz) plays gets a bonus. A
//! Viterbi pass over the 85 states (84 chords + "N", no chord) smooths
//! the sequence, then equal neighbours merge. Quiet segments are "N".
//!
//! Limits: inversions report the chord, not the bass; extended chords
//! (9ths, 11ths), augmented chords and power chords map onto the nearest
//! template; chord changes are placed on beat (or 0.5 s) boundaries.

use super::key::{pitch_name, Chroma};

/// Chord quality; the `u8` value is what the API reports.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Quality {
    /// No chord (silence or noise).
    None = 0,
    Major = 1,
    Minor = 2,
    Dominant7 = 3,
    Major7 = 4,
    Minor7 = 5,
    Diminished = 6,
    Sus4 = 7,
}

const QUALITIES: [(Quality, &[usize], f32, &str); 7] = [
    (Quality::Major, &[0, 4, 7], 1.0, ""),
    (Quality::Minor, &[0, 3, 7], 1.0, "m"),
    (Quality::Dominant7, &[0, 4, 7, 10], 0.95, "7"),
    (Quality::Major7, &[0, 4, 7, 11], 0.95, "maj7"),
    (Quality::Minor7, &[0, 3, 7, 10], 0.95, "m7"),
    (Quality::Diminished, &[0, 3, 6], 0.94, "dim"),
    (Quality::Sus4, &[0, 5, 7], 0.94, "sus4"),
];

/// Cosine score above which a segment can be a chord at all ("N" scores
/// this; a flat chroma scores 0.5 against a triad).
const N_SCORE: f32 = 0.6;
/// Emission sharpness and self-transition probability of the HMM.
const KAPPA: f32 = 20.0;
const STAY: f32 = 0.6;
/// Bonus (in cosine units) for a root that the bass plays.
const BASS_BONUS: f32 = 0.12;

/// One chord over a span of time.
#[derive(Debug, Clone, PartialEq)]
pub struct Chord {
    pub start: f64,
    pub end: f64,
    /// Pitch class 0 = C … 11 = B (0 for "N").
    pub root: u8,
    pub quality: Quality,
    /// Display name, e.g. "Am7", "F#", "Bbmaj7", "N".
    pub name: String,
}

/// Chord name with the given spelling.
pub fn chord_name(root: u8, quality: Quality, flats: bool) -> String {
    match QUALITIES.iter().find(|q| q.0 == quality) {
        Some(q) => format!("{}{}", pitch_name(root, flats), q.3),
        None => "N".to_owned(),
    }
}

/// Segment boundaries: the beats when there are enough, else 0.5 s steps.
fn boundaries(beats: &[f64], duration: f64) -> Vec<f64> {
    let mut b = vec![0.0];
    if beats.len() >= 4 {
        b.extend(beats.iter().copied().filter(|t| *t > 0.05 && *t < duration - 0.05));
    } else {
        let mut t = 0.5;
        while t < duration - 0.05 {
            b.push(t);
            t += 0.5;
        }
    }
    b.dedup_by(|a, b| (*a - *b).abs() < 0.05);
    b.push(duration);
    b
}

/// Chords from a chromagram; `beats` in seconds (may be empty), `flats`
/// picks the spelling of the names.
pub fn detect(chroma: &Chroma, beats: &[f64], duration: f64, flats: bool) -> Vec<Chord> {
    if duration <= 0.0 || chroma.frames.is_empty() {
        return Vec::new();
    }
    let bounds = boundaries(beats, duration);
    let segs = bounds.len() - 1;
    let max_e = chroma.energy.iter().cloned().fold(0.0f32, f32::max);
    // Per segment: summed chroma and mean energy.
    let mut seg_chroma = vec![[0.0f32; 12]; segs];
    let mut seg_bass = vec![[0.0f32; 12]; segs];
    let mut seg_energy = vec![0.0f32; segs];
    let mut seg_count = vec![0usize; segs];
    let mut s = 0;
    for (t, f) in chroma.frames.iter().enumerate() {
        let time = t as f64 * chroma.hop_sec;
        while s + 1 < segs && time >= bounds[s + 1] {
            s += 1;
        }
        if time < bounds[s] || (time >= bounds[s + 1] && s + 1 == segs) {
            continue;
        }
        for (a, v) in seg_chroma[s].iter_mut().zip(f) {
            *a += v;
        }
        for (a, v) in seg_bass[s].iter_mut().zip(&chroma.bass[t]) {
            *a += v;
        }
        seg_energy[s] += chroma.energy[t];
        seg_count[s] += 1;
    }
    // Segments too short to hold a frame take the nearest frame.
    for i in 0..segs {
        if seg_count[i] == 0 {
            let mid = 0.5 * (bounds[i] + bounds[i + 1]);
            let t = ((mid / chroma.hop_sec).round() as usize).min(chroma.frames.len() - 1);
            seg_chroma[i] = chroma.frames[t];
            seg_bass[i] = chroma.bass[t];
            seg_energy[i] = chroma.energy[t];
            seg_count[i] = 1;
        }
    }
    // Emission scores: state 0 = N, then root × quality.
    let states = 1 + 12 * QUALITIES.len();
    let templates: Vec<[f32; 12]> = (0..12)
        .flat_map(|root| {
            QUALITIES.iter().map(move |(_, iv, _, _)| {
                let mut t = [0.0f32; 12];
                for &i in iv.iter() {
                    t[(root + i) % 12] = 1.0;
                }
                let norm = (iv.len() as f32).sqrt();
                t.iter_mut().for_each(|v| *v /= norm);
                t
            })
        })
        .collect();
    let mut emit = vec![0.0f32; segs * states];
    for i in 0..segs {
        let e = seg_energy[i] / seg_count[i] as f32;
        let silent = e < 1e-7 || e < max_e * 10f32.powf(-50.0 / 10.0);
        let c = &seg_chroma[i];
        let norm = c.iter().map(|v| v * v).sum::<f32>().sqrt();
        let row = &mut emit[i * states..(i + 1) * states];
        if silent || norm <= 1e-12 {
            row[0] = 0.0;
            row[1..].iter_mut().for_each(|v| *v = -1e9);
            continue;
        }
        row[0] = KAPPA * N_SCORE;
        let bmax = seg_bass[i].iter().cloned().fold(0.0f32, f32::max);
        for (j, t) in templates.iter().enumerate() {
            let cos = c.iter().zip(t).map(|(a, b)| a * b).sum::<f32>() / norm;
            let root = j / QUALITIES.len();
            let bass = if bmax > 1e-9 { BASS_BONUS * seg_bass[i][root] / bmax } else { 0.0 };
            row[1 + j] = KAPPA * (cos * QUALITIES[j % QUALITIES.len()].2 + bass);
        }
    }
    // Viterbi with a uniform switch probability.
    let stay = STAY.ln();
    let switch = ((1.0 - STAY) / (states - 1) as f32).ln();
    let mut score: Vec<f32> = emit[..states].to_vec();
    let mut back = vec![0u16; segs * states];
    for i in 1..segs {
        let (best_j, best_v) = score.iter().enumerate().fold((0, f32::MIN), |b, (j, v)| if *v > b.1 { (j, *v) } else { b });
        let mut next = vec![0.0f32; states];
        for s2 in 0..states {
            let (from, v) = if score[s2] + stay >= best_v + switch { (s2, score[s2] + stay) } else { (best_j, best_v + switch) };
            next[s2] = v + emit[i * states + s2];
            back[i * states + s2] = from as u16;
        }
        score = next;
    }
    let mut state = score.iter().enumerate().fold((0, f32::MIN), |b, (j, v)| if *v > b.1 { (j, *v) } else { b }).0;
    let mut path = vec![0usize; segs];
    for i in (0..segs).rev() {
        path[i] = state;
        state = back[i * states + state] as usize;
    }
    // Merge equal neighbours.
    let mut out: Vec<Chord> = Vec::new();
    for (i, &st) in path.iter().enumerate() {
        let (root, quality) = if st == 0 { (0u8, Quality::None) } else { (((st - 1) / QUALITIES.len()) as u8, QUALITIES[(st - 1) % QUALITIES.len()].0) };
        match out.last_mut() {
            Some(last) if last.root == root && last.quality == quality => last.end = bounds[i + 1],
            _ => out.push(Chord { start: bounds[i], end: bounds[i + 1], root, quality, name: chord_name(root, quality, flats) }),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::super::key::chromagram;
    use super::super::testsig::{progression, A_MINOR, C_MAJOR};
    use super::*;

    /// Fraction of time (10 ms grid) where `found` names the expected chord.
    fn accuracy(found: &[Chord], expected: &[(u8, Quality)], secs: f64, total: f64) -> f64 {
        let (mut ok, mut n) = (0, 0);
        let mut t = 0.0;
        while t < total {
            let want = expected[((t / secs) as usize) % expected.len()];
            if let Some(c) = found.iter().find(|c| c.start <= t && t < c.end) {
                if (c.root, c.quality) == want {
                    ok += 1;
                }
            }
            n += 1;
            t += 0.01;
        }
        ok as f64 / n as f64
    }

    fn beats(bpm: f64, total: f64) -> Vec<f64> {
        (0..).map(|i| i as f64 * 60.0 / bpm).take_while(|t| *t < total).collect()
    }

    #[test]
    fn progressions_in_c_major_and_a_minor() {
        let sr = 22_050.0;
        use Quality::*;
        type Case<'a> = (&'a [&'a [i32]], Vec<(u8, Quality)>, bool, &'a str);
        let cases: [Case; 2] = [
            (&C_MAJOR, vec![(0, Major), (7, Major), (9, Minor), (5, Major)], true, "C G Am F"),
            (&A_MINOR, vec![(9, Minor), (4, Minor), (5, Major), (2, Minor)], true, "Am Em F Dm"),
        ];
        for (chords, expected, flats, names) in cases {
            let secs = 2.0;
            let x = progression(chords, secs, 3, sr, 0.0);
            let total = x.len() as f64 / sr;
            let c = chromagram(&x, sr);
            // With beats (120 BPM) and without (0.5 s windows).
            for b in [beats(120.0, total), Vec::new()] {
                let found = detect(&c, &b, total, flats);
                let acc = accuracy(&found, &expected, secs, total);
                assert!(acc >= 0.8, "{names}: accuracy {acc:.2}: {:?}", found.iter().map(|c| &c.name).collect::<Vec<_>>());
                let first: Vec<&str> = found.iter().take(4).map(|c| c.name.as_str()).collect();
                assert_eq!(first.join(" "), names);
            }
        }
    }

    #[test]
    fn chords_in_a_full_mix_with_drums_bass_and_melody() {
        use super::super::testsig::{add_hat, add_kick, add_note, add_snare, Noise};
        use super::super::{analyze, testsig::sample};
        let sr = 22_050.0;
        let secs = 32.0;
        let mut x = vec![0.0f32; (secs * sr) as usize];
        let mut noise = Noise::new(7);
        // Inversions as a keyboard player would voice them.
        let chords: [&[i32]; 4] = [&[60, 64, 67], &[59, 62, 67], &[60, 64, 69], &[60, 65, 69]];
        let roots = [36, 31, 33, 29];
        let tune = [72, 74, 76, 79, 76, 74, 72, 71];
        for i in 0..64 {
            let t = i as f64 * 0.5;
            if i % 2 == 0 {
                add_kick(&mut x, sr, t, 0.7);
            } else {
                add_snare(&mut x, sr, t, 0.4, &mut noise);
            }
            add_hat(&mut x, sr, t + 0.25, 0.03, 0.15, &mut noise);
            if i % 4 == 0 {
                let c = (i / 4) % 4;
                for &m in chords[c] {
                    add_note(&mut x, sr, t, 2.0, m as f64, 0.1);
                }
                add_note(&mut x, sr, t, 2.0, roots[c] as f64, 0.25);
            }
            add_note(&mut x, sr, t, 0.45, tune[i % 8] as f64, 0.12);
        }
        let a = analyze(&sample(22_050, vec![x]));
        use Quality::*;
        let expected = [(0, Major), (7, Major), (9, Minor), (5, Major)];
        let acc = accuracy(&a.chords, &expected, 2.0, secs);
        assert!(acc >= 0.8, "accuracy {acc:.2}: {:?}", a.chords.iter().map(|c| &c.name).collect::<Vec<_>>());
        assert_eq!((a.key.root, a.key.minor), (0, false));
        assert!((a.tempo.bpm - 120.0).abs() < 1.0);
    }

    #[test]
    fn sevenths_suspended_and_diminished() {
        let sr = 22_050.0;
        use Quality::*;
        // Cmaj7, Dm7, G7, Bdim, Csus4 (bass = first note an octave lower).
        let chords: [&[i32]; 5] = [&[60, 64, 67, 71], &[62, 65, 69, 72], &[55, 59, 62, 65], &[59, 62, 65], &[60, 65, 67]];
        let expected = [(0, Major7), (2, Minor7), (7, Dominant7), (11, Diminished), (0, Sus4)];
        let x = progression(&chords, 2.0, 2, sr, 0.0);
        let total = x.len() as f64 / sr;
        let found = detect(&chromagram(&x, sr), &beats(120.0, total), total, true);
        let acc = accuracy(&found, &expected, 2.0, total);
        assert!(acc >= 0.8, "accuracy {acc:.2}: {:?}", found.iter().map(|c| &c.name).collect::<Vec<_>>());
        let names: Vec<&str> = found.iter().take(5).map(|c| c.name.as_str()).collect();
        assert_eq!(names, ["Cmaj7", "Dm7", "G7", "Bdim", "Csus4"]);
    }

    #[test]
    fn silence_is_no_chord_and_names_follow_the_key() {
        let sr = 22_050.0;
        let mut x = vec![0.0f32; (sr * 2.0) as usize];
        x.extend(progression(&[&[66, 70, 73]], 2.0, 1, sr, 0.0));
        let total = x.len() as f64 / sr;
        let c = chromagram(&x, sr);
        let sharp = detect(&c, &[], total, false);
        assert_eq!(sharp[0].quality, Quality::None);
        assert_eq!(sharp[0].name, "N");
        assert!(sharp.iter().any(|c| c.name == "F#"), "{sharp:?}");
        let flat = detect(&c, &[], total, true);
        assert!(flat.iter().any(|c| c.name == "Gb"));
        assert_eq!(chord_name(10, Quality::Major7, true), "Bbmaj7");
        assert_eq!(chord_name(9, Quality::Minor7, false), "Am7");
        assert!(detect(&c, &[], 0.0, true).is_empty());
    }
}
