//! Browser preview: plays one sound straight to the output, after the
//! master (like the metronome), so auditioning a file never touches the
//! mix, its meters or a recording. Starting, stopping and replacing a
//! sound fade over a few milliseconds, so none of them clicks.

use std::sync::Arc;

use rtrb::Producer;

use super::{push_garbage, Garbage};
use crate::dsp::interp::hermite;
use crate::sample::Sample;

/// Fade-in at the start, and the edge applied to the last frames (s).
const FADE_IN_S: f32 = 0.002;
/// Fade-out when stopped or replaced (s).
const FADE_OUT_S: f32 = 0.012;
/// Time constant of volume changes (s).
const GAIN_TIME_S: f32 = 0.02;

struct Slot {
    sample: Option<Arc<Sample>>,
    pos: f64,
    step: f64,
    fade: f32,
    /// Per output frame: positive while fading in, negative while fading out.
    fade_step: f32,
}

impl Slot {
    const fn idle() -> Self {
        Self { sample: None, pos: 0.0, step: 1.0, fade: 0.0, fade_step: 0.0 }
    }

    fn release(&mut self, garbage: &mut Producer<Garbage>) {
        if let Some(s) = self.sample.take() {
            push_garbage(garbage, Garbage::Sample(s));
        }
    }
}

pub(crate) struct Preview {
    sr: f32,
    gain: f32,
    gain_now: f32,
    gain_coef: f32,
    /// The sound playing now, and the one it replaced (fading out).
    cur: Slot,
    old: Slot,
}

impl Preview {
    pub(crate) fn new(sr: f32) -> Self {
        Self {
            sr,
            gain: 1.0,
            gain_now: 1.0,
            gain_coef: 1.0 - (-1.0 / (GAIN_TIME_S * sr)).exp(),
            cur: Slot::idle(),
            old: Slot::idle(),
        }
    }

    /// Plays `sample` from its start; what played before fades out.
    pub(crate) fn play(&mut self, sample: Arc<Sample>, gain: f32, garbage: &mut Producer<Garbage>) {
        self.set_gain(gain);
        self.fade_out_current(garbage);
        let step = sample.sample_rate as f64 / self.sr as f64;
        self.cur = Slot { sample: Some(sample), pos: 0.0, step, fade: 0.0, fade_step: 1.0 / (FADE_IN_S * self.sr) };
    }

    pub(crate) fn stop(&mut self, garbage: &mut Producer<Garbage>) {
        self.fade_out_current(garbage);
    }

    pub(crate) fn set_gain(&mut self, gain: f32) {
        self.gain = if gain.is_finite() { gain.clamp(0.0, 2.0) } else { 1.0 };
    }

    fn fade_out_current(&mut self, garbage: &mut Producer<Garbage>) {
        // A sound still fading from an earlier change is cut: three
        // overlapping changes within 12 ms are not worth a third slot.
        self.old.release(garbage);
        if self.cur.sample.is_some() {
            self.old = std::mem::replace(&mut self.cur, Slot::idle());
            self.old.fade_step = -1.0 / (FADE_OUT_S * self.sr);
        }
    }

    /// Where the current sound is, 0–1; negative when nothing plays.
    pub(crate) fn position(&self) -> f64 {
        match &self.cur.sample {
            Some(s) if s.frames() > 0 => (self.cur.pos / s.frames() as f64).clamp(0.0, 1.0),
            _ => -1.0,
        }
    }

    /// Adds the preview to `l`/`r` (the output after the master).
    pub(crate) fn render(&mut self, l: &mut [f32], r: &mut [f32], garbage: &mut Producer<Garbage>) {
        if self.cur.sample.is_none() && self.old.sample.is_none() {
            self.gain_now = self.gain;
            return;
        }
        let n = l.len().min(r.len());
        let edge = FADE_IN_S * self.sr;
        let start_gain = self.gain_now;
        for slot in [&mut self.cur, &mut self.old] {
            let Some(s) = slot.sample.clone() else { continue };
            let (left, right) = (s.left(), s.right());
            let len = s.frames() as f64;
            let mut g = start_gain;
            let mut done = false;
            for i in 0..n {
                if slot.pos >= len {
                    done = true;
                    break;
                }
                g += (self.gain - g) * self.gain_coef;
                // The last frames taper off, so a sound cut short ends cleanly.
                let tail = (((len - slot.pos) / slot.step) as f32 / edge).min(1.0);
                let k = g * slot.fade * tail;
                l[i] += hermite(left, slot.pos) * k;
                r[i] += hermite(right, slot.pos) * k;
                slot.pos += slot.step;
                slot.fade = (slot.fade + slot.fade_step).min(1.0);
                if slot.fade <= 0.0 {
                    done = true;
                    break;
                }
            }
            drop(s);
            if done {
                slot.release(garbage);
            }
        }
        // Both slots follow the same volume ramp.
        let mut g = start_gain;
        for _ in 0..n {
            g += (self.gain - g) * self.gain_coef;
        }
        self.gain_now = g;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SR: f32 = 48_000.0;

    fn tone(rate: u32, frames: usize, channels: usize) -> Arc<Sample> {
        let data: Vec<f32> = (0..frames).map(|i| (i as f32 * 0.03).sin() * 0.5).collect();
        Arc::new(Sample { id: "t".into(), name: "t".into(), sample_rate: rate, channels: vec![data; channels] })
    }

    fn run(p: &mut Preview, g: &mut Producer<Garbage>, frames: usize) -> Vec<f32> {
        let mut out = Vec::with_capacity(frames);
        let mut done = 0;
        while done < frames {
            let n = (frames - done).min(256);
            let mut l = vec![0.0; n];
            let mut r = vec![0.0; n];
            p.render(&mut l, &mut r, g);
            out.extend_from_slice(&l);
            done += n;
        }
        out
    }

    fn max_jump(x: &[f32]) -> f32 {
        x.windows(2).fold(0.0f32, |m, w| m.max((w[1] - w[0]).abs()))
    }

    #[test]
    fn plays_at_the_sample_rate_of_the_file_and_ends() {
        let (mut gtx, mut grx) = rtrb::RingBuffer::new(16);
        let mut p = Preview::new(SR);
        assert_eq!(p.position(), -1.0);
        // 24 kHz: 1000 frames last 2000 output frames.
        p.play(tone(24_000, 1000, 1), 1.0, &mut gtx);
        let out = run(&mut p, &mut gtx, 1000);
        assert!((p.position() - 0.5).abs() < 0.01, "{}", p.position());
        assert!(out.iter().any(|x| x.abs() > 0.3));
        let out = run(&mut p, &mut gtx, 2000);
        assert!(out[1100..].iter().all(|x| *x == 0.0), "silent after the end");
        assert_eq!(p.position(), -1.0);
        // The finished sound goes back to the control thread.
        assert!(matches!(grx.pop(), Ok(Garbage::Sample(_))));
    }

    #[test]
    fn stopping_and_replacing_never_click() {
        let (mut gtx, mut grx) = rtrb::RingBuffer::new(16);
        let mut p = Preview::new(SR);
        // A full-scale square: the worst case for a hard cut.
        let square: Vec<f32> = (0..48_000).map(|i| if (i / 40) % 2 == 0 { 0.9 } else { -0.9 }).collect();
        let sq = Arc::new(Sample { id: "sq".into(), name: "sq".into(), sample_rate: 48_000, channels: vec![square] });
        p.play(tone(48_000, 48_000, 2), 1.0, &mut gtx);
        let a = run(&mut p, &mut gtx, 1000);
        assert!(max_jump(&a) < 0.05, "fade-in: {}", max_jump(&a));
        p.play(sq.clone(), 1.0, &mut gtx);
        let b = run(&mut p, &mut gtx, 30);
        // The sine fades over 12 ms while the square fades in over 2 ms:
        // the first frames move gently.
        assert!(max_jump(&[&a[a.len() - 1..], &b[..]].concat()[..20]) < 0.1);
        p.stop(&mut gtx);
        let c = run(&mut p, &mut gtx, 2000);
        assert!(c[1000..].iter().all(|x| *x == 0.0), "stopped within 12 ms");
        let mut freed = 0;
        while let Ok(Garbage::Sample(_)) = grx.pop() {
            freed += 1;
        }
        assert_eq!(freed, 2, "both sounds went back");
        assert_eq!(p.position(), -1.0);
    }

    #[test]
    fn volume_glides_and_rejects_nonsense() {
        let (mut gtx, _grx) = rtrb::RingBuffer::new(16);
        let mut p = Preview::new(SR);
        let dc = Arc::new(Sample { id: "dc".into(), name: "dc".into(), sample_rate: 48_000, channels: vec![vec![0.5; 96_000]] });
        p.play(dc, 1.0, &mut gtx);
        run(&mut p, &mut gtx, 4800);
        p.set_gain(0.5);
        let out = run(&mut p, &mut gtx, 9600);
        assert!(max_jump(&out) < 0.01, "no zipper noise");
        assert!((out[out.len() - 1] - 0.25).abs() < 1e-3, "{}", out[out.len() - 1]);
        p.set_gain(f32::NAN);
        assert_eq!(p.gain, 1.0);
        p.set_gain(9.0);
        assert_eq!(p.gain, 2.0);
    }
}
