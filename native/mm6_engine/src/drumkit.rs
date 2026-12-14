//! The default sound set, synthesized by the engine itself (no third-party
//! samples). Rendered once at start-up into `Sample`s at 48 kHz.

use std::f32::consts::PI;
use std::sync::Arc;

use crate::dsp::svf::{FilterMode, Svf};
use crate::sample::Sample;

pub const KIT_RATE: u32 = 48_000;
/// Peak level of every built-in sound (−6 dBFS) so a default beat
/// keeps headroom on the master.
pub const KIT_PEAK: f32 = 0.5;
const SR: f32 = KIT_RATE as f32;

/// (id, display name, synth function).
type SynthFn = fn() -> Vec<f32>;
pub const BUILTIN: &[(&str, &str, SynthFn)] = &[
    ("builtin:kick", "Kick", kick),
    ("builtin:kick_punch", "Kick Punch", kick_punch),
    ("builtin:snare", "Snare", snare),
    ("builtin:clap", "Clap", clap),
    ("builtin:rim", "Rim", rim),
    ("builtin:hat_closed", "Hat Closed", hat_closed),
    ("builtin:hat_open", "Hat Open", hat_open),
    ("builtin:shaker", "Shaker", shaker),
    ("builtin:tom_low", "Tom Low", tom_low),
    ("builtin:tom_mid", "Tom Mid", tom_mid),
    ("builtin:tom_high", "Tom High", tom_high),
    ("builtin:cowbell", "Cowbell", cowbell),
    ("builtin:crash", "Crash", crash),
    ("builtin:sub_bass", "Sub Bass", sub_bass),
    ("builtin:pluck", "Pluck", pluck),
    ("builtin:metro_hi", "Metronome Accent", metro_hi),
    ("builtin:metro_lo", "Metronome", metro_lo),
];

/// Root key of pitched built-ins (MIDI note the sample sounds at).
pub fn root_key(id: &str) -> u8 {
    match id {
        "builtin:sub_bass" => 36, // C2
        "builtin:pluck" => 60,    // C4
        _ => 60,
    }
}

pub fn render_all() -> Vec<Arc<Sample>> {
    BUILTIN
        .iter()
        .map(|(id, name, f)| {
            let mut data = f();
            fade_head(&mut data);
            fade_tail(&mut data);
            normalize(&mut data, KIT_PEAK);
            Arc::new(Sample { id: (*id).to_owned(), name: (*name).to_owned(), sample_rate: KIT_RATE, channels: vec![data] })
        })
        .collect()
}

struct Noise(u32);
impl Noise {
    fn next(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        (self.0 as f32 / u32::MAX as f32) * 2.0 - 1.0
    }
}

fn len(secs: f32) -> usize {
    (secs * SR) as usize
}

fn env_exp(t: f32, decay: f32) -> f32 {
    (-t / decay).exp()
}

fn normalize(d: &mut [f32], peak: f32) {
    let m = d.iter().fold(0.0f32, |a, v| a.max(v.abs()));
    if m > 0.0 {
        let g = peak / m;
        d.iter_mut().for_each(|v| *v *= g);
    }
}

/// 0.3 ms raised-cosine fade-in: removes the DC step of noise-based
/// sounds while keeping the transient.
fn fade_head(d: &mut [f32]) {
    let n = len(0.0003).min(d.len());
    for (i, v) in d[..n].iter_mut().enumerate() {
        let x = i as f32 / n as f32;
        *v *= 0.5 - 0.5 * (PI * x).cos();
    }
}

/// 3 ms fade at the very end so every sound finishes on silence.
fn fade_tail(d: &mut [f32]) {
    let n = len(0.003).min(d.len());
    let start = d.len() - n;
    for (i, v) in d[start..].iter_mut().enumerate() {
        *v *= 1.0 - (i + 1) as f32 / n as f32;
    }
}

/// Sine with exponential pitch sweep from `f0` to `f1`.
fn swept_sine(n: usize, f0: f32, f1: f32, sweep: f32, decay: f32) -> Vec<f32> {
    let mut phase = 0.0f32;
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            let f = f1 + (f0 - f1) * env_exp(t, sweep);
            phase += 2.0 * PI * f / SR;
            phase.sin() * env_exp(t, decay)
        })
        .collect()
}

fn kick() -> Vec<f32> {
    let n = len(0.6);
    let mut d = swept_sine(n, 160.0, 46.0, 0.035, 0.32);
    let mut noise = Noise(0x9e37);
    let mut hp = Svf::new();
    hp.set(FilterMode::HighPass, 2500.0, 0.0, SR);
    for (i, v) in d.iter_mut().enumerate() {
        let t = i as f32 / SR;
        let click = hp.process(noise.next()) * env_exp(t, 0.002) * 0.35;
        *v = (*v * 1.6 + click).tanh();
    }
    d
}

fn kick_punch() -> Vec<f32> {
    let n = len(0.4);
    let mut d = swept_sine(n, 240.0, 55.0, 0.02, 0.16);
    for v in d.iter_mut() {
        *v = (*v * 2.4).tanh();
    }
    d
}

fn snare() -> Vec<f32> {
    let n = len(0.35);
    let mut noise = Noise(0x1234_5678);
    let mut hp = Svf::new();
    hp.set(FilterMode::HighPass, 1400.0, 0.1, SR);
    let mut p1 = 0.0f32;
    let mut p2 = 0.0f32;
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            p1 += 2.0 * PI * 185.0 / SR;
            p2 += 2.0 * PI * 330.0 / SR;
            let tone = (p1.sin() * 0.7 + p2.sin() * 0.3) * env_exp(t, 0.06);
            let rattle = hp.process(noise.next()) * env_exp(t, 0.11);
            tone * 0.8 + rattle
        })
        .collect()
}

fn clap() -> Vec<f32> {
    let n = len(0.4);
    let mut noise = Noise(0xc1a9);
    let mut bp = Svf::new();
    bp.set(FilterMode::BandPass, 1200.0, 0.35, SR);
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            // Three short bursts then a tail.
            let burst = [0.0f32, 0.011, 0.023]
                .iter()
                .map(|&s| if t >= s { env_exp(t - s, 0.0045) } else { 0.0 })
                .fold(0.0, f32::max);
            let tail = if t >= 0.031 { env_exp(t - 0.031, 0.12) * 0.8 } else { 0.0 };
            bp.process(noise.next()) * burst.max(tail)
        })
        .collect()
}

fn rim() -> Vec<f32> {
    let n = len(0.08);
    let mut p1 = 0.0f32;
    let mut p2 = 0.0f32;
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            p1 += 2.0 * PI * 1700.0 / SR;
            p2 += 2.0 * PI * 480.0 / SR;
            (p1.sin() * 0.6 + p2.sin()) * env_exp(t, 0.012)
        })
        .collect()
}

/// Six detuned square waves (classic analogue hat recipe) through a
/// high-pass.
fn metallic(n: usize, decay: f32, hp_cut: f32, seed: u32) -> Vec<f32> {
    let freqs = [205.3f32, 304.4, 369.6, 522.7, 540.0, 800.0];
    let mut phases = [0.0f32; 6];
    let mut hp1 = Svf::new();
    let mut hp2 = Svf::new();
    hp1.set(FilterMode::HighPass, hp_cut, 0.2, SR);
    hp2.set(FilterMode::HighPass, hp_cut, 0.0, SR);
    let mut noise = Noise(seed);
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            let mut s = 0.0;
            for (k, f) in freqs.iter().enumerate() {
                phases[k] = (phases[k] + f * 1.4 / SR).fract();
                s += if phases[k] < 0.5 { 1.0 } else { -1.0 };
            }
            let x = s / 6.0 + noise.next() * 0.25;
            hp2.process(hp1.process(x)) * env_exp(t, decay)
        })
        .collect()
}

fn hat_closed() -> Vec<f32> {
    metallic(len(0.12), 0.022, 7000.0, 7)
}

fn hat_open() -> Vec<f32> {
    metallic(len(0.7), 0.16, 6500.0, 11)
}

fn crash() -> Vec<f32> {
    let mut d = metallic(len(2.2), 0.55, 4500.0, 23);
    let mut noise = Noise(99);
    let mut hp = Svf::new();
    hp.set(FilterMode::HighPass, 5000.0, 0.0, SR);
    for (i, v) in d.iter_mut().enumerate() {
        let t = i as f32 / SR;
        *v += hp.process(noise.next()) * env_exp(t, 0.6) * 0.5;
    }
    d
}

fn shaker() -> Vec<f32> {
    let n = len(0.14);
    let mut noise = Noise(0x5a5a);
    let mut hp = Svf::new();
    hp.set(FilterMode::HighPass, 6000.0, 0.1, SR);
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            let attack = (t / 0.012).min(1.0);
            hp.process(noise.next()) * attack * env_exp(t, 0.035)
        })
        .collect()
}

fn tom(f0: f32, f1: f32) -> Vec<f32> {
    swept_sine(len(0.5), f0, f1, 0.05, 0.18)
}

fn tom_low() -> Vec<f32> {
    tom(150.0, 85.0)
}

fn tom_mid() -> Vec<f32> {
    tom(210.0, 125.0)
}

fn tom_high() -> Vec<f32> {
    tom(290.0, 175.0)
}

fn cowbell() -> Vec<f32> {
    let n = len(0.35);
    let mut bp = Svf::new();
    bp.set(FilterMode::BandPass, 800.0, 0.4, SR);
    let (mut a, mut b) = (0.0f32, 0.0f32);
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            a = (a + 540.0 / SR).fract();
            b = (b + 800.0 / SR).fract();
            let sq = (if a < 0.5 { 1.0 } else { -1.0 }) + (if b < 0.5 { 1.0 } else { -1.0 });
            bp.process(sq * 0.5) * (env_exp(t, 0.012) * 0.6 + env_exp(t, 0.11) * 0.4)
        })
        .collect()
}

/// Pitched sub bass tuned to C2 (65.41 Hz).
fn sub_bass() -> Vec<f32> {
    let n = len(1.6);
    let f = 65.406;
    let mut phase = 0.0f32;
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            let glide = 1.0 + 0.6 * env_exp(t, 0.012);
            phase += 2.0 * PI * f * glide / SR;
            (phase.sin() * 1.3).tanh() * env_exp(t, 0.7)
        })
        .collect()
}

/// Plucked string (Karplus–Strong) tuned to C4 (261.63 Hz).
fn pluck() -> Vec<f32> {
    let n = len(1.5);
    let period = SR / 261.626;
    let p = period.round() as usize;
    let mut noise = Noise(0xbeef);
    let mut line: Vec<f32> = (0..p).map(|_| noise.next()).collect();
    let mut out = Vec::with_capacity(n);
    let mut idx = 0;
    let mut prev = 0.0;
    for _ in 0..n {
        let cur = line[idx];
        let next = 0.996 * 0.5 * (cur + prev);
        prev = cur;
        line[idx] = next;
        idx = (idx + 1) % p;
        out.push(cur);
    }
    // Gentle fade-in to avoid the excitation click.
    for (i, v) in out.iter_mut().take(len(0.002)).enumerate() {
        *v *= i as f32 / len(0.002) as f32;
    }
    out
}

fn click(f: f32) -> Vec<f32> {
    let n = len(0.05);
    let mut p = 0.0f32;
    (0..n)
        .map(|i| {
            let t = i as f32 / SR;
            p += 2.0 * PI * f / SR;
            p.sin() * env_exp(t, 0.008)
        })
        .collect()
}

fn metro_hi() -> Vec<f32> {
    click(1760.0)
}

fn metro_lo() -> Vec<f32> {
    click(1175.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_sound_is_finite_normalized_and_ends_silent() {
        for s in render_all() {
            let d = s.left();
            assert!(d.len() > 100, "{} too short", s.id);
            assert!(d.iter().all(|v| v.is_finite()), "{} has NaN/inf", s.id);
            let peak = d.iter().fold(0.0f32, |a, v| a.max(v.abs()));
            assert!((peak - KIT_PEAK).abs() < 0.01, "{} peak {peak}", s.id);
            assert!(d.last().unwrap().abs() < 1e-3, "{} does not end silent", s.id);
            assert!(d[0].abs() < 1e-6, "{} starts with a jump: {}", s.id, d[0]);
        }
    }

    #[test]
    fn ids_are_unique() {
        let mut ids: Vec<_> = BUILTIN.iter().map(|b| b.0).collect();
        ids.sort();
        ids.dedup();
        assert_eq!(ids.len(), BUILTIN.len());
    }
}
