//! Relay: stereo / ping-pong delay with tempo sync, filtered and gently
//! saturated feedback and tape-style wow. Time changes glide (tape-like
//! pitch bend) instead of clicking.

use super::specs::relay as p;
use super::{mix_gains, note_div_beats, Effect, FxContext, FxTap};
use crate::dsp::delay::DelayLine;
use crate::dsp::filter::{EqSvf, EqType, SvfCoefs};
use crate::dsp::smooth::Smoothed;

/// Longest delay (seconds).
const MAX_SECONDS: f32 = 4.0;
/// Echoes below this (−120 dBFS) are over.
const AUDIBLE: f32 = 1e-6;

pub struct Relay {
    sr: f32,
    lines: [DelayLine; 2],
    sync: bool,
    div: [usize; 2],
    ms: [f32; 2],
    /// Current delay in samples, gliding toward the target.
    cur: [f32; 2],
    feedback: Smoothed,
    ping_pong: bool,
    lo_c: SvfCoefs,
    hi_c: SvfCoefs,
    lo: [EqSvf; 2],
    hi: [EqSvf; 2],
    warmth: f32,
    wow: f32,
    wow_phase: f32,
    flutter_phase: f32,
    dry: Smoothed,
    wet: Smoothed,
    fresh: bool,
    /// Frames since anything went into the lines.
    still: usize,
}

impl Relay {
    pub fn new(sr: f32) -> Self {
        let cap = (MAX_SECONDS * sr) as usize + 8;
        let mut r = Self {
            sr,
            lines: [DelayLine::new(cap), DelayLine::new(cap)],
            sync: true,
            div: [6, 6],
            ms: [375.0, 375.0],
            cur: [0.0; 2],
            feedback: Smoothed::new(0.4, 0.03, sr),
            ping_pong: true,
            lo_c: SvfCoefs::default(),
            hi_c: SvfCoefs::default(),
            lo: [EqSvf::default(); 2],
            hi: [EqSvf::default(); 2],
            warmth: 0.0,
            wow: 0.0,
            wow_phase: 0.0,
            flutter_phase: 0.0,
            dry: Smoothed::new(1.0, 0.02, sr),
            wet: Smoothed::new(0.0, 0.02, sr),
            fresh: true,
            still: usize::MAX,
        };
        r.set_param(p::LOW_CUT, 150.0);
        r.set_param(p::HIGH_CUT, 8000.0);
        r.set_param(p::MIX, 0.3);
        r
    }

    fn target(&self, ch: usize, ctx: &FxContext) -> f32 {
        let secs = if self.sync { note_div_beats(self.div[ch]) * ctx.beat_seconds() } else { self.ms[ch] * 0.001 };
        (secs.min(MAX_SECONDS) * self.sr).clamp(1.0, self.lines[ch].capacity() as f32 - 4.0)
    }
}

impl Effect for Relay {
    fn set_param(&mut self, index: usize, v: f32) {
        match index {
            p::SYNC => self.sync = v >= 0.5,
            p::DIV_L => self.div[0] = v as usize,
            p::DIV_R => self.div[1] = v as usize,
            p::TIME_L => self.ms[0] = v,
            p::TIME_R => self.ms[1] = v,
            // Up to 0.98: the saturation keeps even that from running away.
            p::FEEDBACK => self.feedback.set_target(v * 0.98),
            p::MODE => self.ping_pong = v >= 0.5,
            p::LOW_CUT => self.lo_c = SvfCoefs::new(EqType::HighPass, v, 0.6, 0.0, self.sr),
            p::HIGH_CUT => self.hi_c = SvfCoefs::new(EqType::LowPass, v, 0.6, 0.0, self.sr),
            p::WARMTH => self.warmth = v,
            p::WOW => self.wow = v,
            p::MIX => {
                let (d, w) = mix_gains(v);
                self.dry.set_target(d);
                self.wet.set_target(w);
            }
            _ => {}
        }
    }

    fn reset(&mut self) {
        for l in self.lines.iter_mut() {
            l.reset();
        }
        self.lo = [EqSvf::default(); 2];
        self.hi = [EqSvf::default(); 2];
        self.fresh = true;
        self.still = usize::MAX;
        for s in [&mut self.feedback, &mut self.dry, &mut self.wet] {
            s.snap(s.target());
        }
    }

    fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext, _tap: &FxTap) {
        let targets = [self.target(0, ctx), self.target(1, ctx)];
        if self.fresh {
            self.cur = targets;
            self.fresh = false;
        }
        // ~60 ms glide of the delay time.
        let glide = 1.0 - (-1.0 / (0.06 * self.sr)).exp();
        let wow_inc = 0.55 / self.sr;
        let flutter_inc = 6.3 / self.sr;
        let wow_depth = self.wow * 0.002 * self.sr;
        let drive = 1.0 + self.warmth * 3.0;
        for i in 0..l.len() {
            self.wow_phase = (self.wow_phase + wow_inc).fract();
            self.flutter_phase = (self.flutter_phase + flutter_inc).fract();
            let m = if wow_depth > 0.0 {
                wow_depth * ((self.wow_phase * std::f32::consts::TAU).sin() + 0.15 * (self.flutter_phase * std::f32::consts::TAU).sin())
            } else {
                0.0
            };
            let mut taps = [0.0f32; 2];
            for ch in 0..2 {
                self.cur[ch] += (targets[ch] - self.cur[ch]) * glide;
                taps[ch] = self.lines[ch].read(self.cur[ch] + m.abs());
            }
            let fb = self.feedback.next();
            // Feedback path: filtered, softly saturated.
            let mut f = [0.0f32; 2];
            for ch in 0..2 {
                let y = self.hi[ch].process(&self.hi_c, self.lo[ch].process(&self.lo_c, taps[ch]));
                f[ch] = (y * drive).tanh() / drive * fb;
            }
            let (xl, xr) = (l[i], r[i]);
            // Mono input enters the left line; the echoes bounce across.
            let into = if self.ping_pong { [0.5 * (xl + xr) + f[1], f[0]] } else { [xl + f[0], xr + f[1]] };
            self.lines[0].push(into[0]);
            self.lines[1].push(into[1]);
            self.still = if into[0].abs().max(into[1].abs()) > AUDIBLE { 0 } else { self.still.saturating_add(1) };
            let (dg, wg) = (self.dry.next(), self.wet.next());
            l[i] = xl * dg + taps[0] * wg;
            r[i] = xr * dg + taps[1] * wg;
        }
    }

    /// Between two echoes nothing is heard, but the next one is on its way.
    fn awake(&self) -> bool {
        self.still <= self.cur[0].max(self.cur[1]) as usize + (0.01 * self.sr) as usize
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_util::*;
    use super::*;
    use crate::fx::kind;

    fn first_peak(x: &[f32], from: usize) -> usize {
        from + x[from..].iter().position(|v| v.abs() > 0.05).unwrap_or(x.len())
    }

    #[test]
    fn echo_arrives_after_the_delay_time() {
        let mut fx = make(kind::RELAY, &[(p::SYNC, 0.0), (p::TIME_L, 100.0), (p::TIME_R, 100.0), (p::MODE, 0.0), (p::MIX, 1.0), (p::LOW_CUT, 20.0), (p::HIGH_CUT, 20_000.0)]);
        let mut x = vec![0.0f32; 24_000];
        x[0] = 1.0;
        let (l, _) = run(fx.as_mut(), &x, &x);
        let at = first_peak(&l, 1);
        assert!((at as i32 - 4800).abs() <= 2, "echo at {at}");
    }

    #[test]
    fn tempo_sync_uses_the_division() {
        // 120 BPM, 1/4 = 0.5 s.
        let mut fx = make(kind::RELAY, &[(p::SYNC, 1.0), (p::DIV_L, 8.0), (p::DIV_R, 8.0), (p::MODE, 0.0), (p::MIX, 1.0), (p::LOW_CUT, 20.0)]);
        let mut x = vec![0.0f32; 36_000];
        x[0] = 1.0;
        let (l, _) = run(fx.as_mut(), &x, &x);
        let at = first_peak(&l, 1);
        assert!((at as i32 - 24_000).abs() <= 2, "echo at {at}");
    }

    #[test]
    fn ping_pong_alternates_sides_and_feedback_decays() {
        let mut fx = make(kind::RELAY, &[(p::SYNC, 0.0), (p::TIME_L, 50.0), (p::TIME_R, 50.0), (p::MODE, 1.0), (p::FEEDBACK, 0.5), (p::MIX, 1.0), (p::LOW_CUT, 20.0), (p::HIGH_CUT, 20_000.0)]);
        let mut x = vec![0.0f32; 48_000];
        x[0] = 1.0;
        let (l, r) = run(fx.as_mut(), &x, &x);
        let e1 = peak(&l[2300..2500]);
        let e2 = peak(&r[4700..4900]);
        let e3 = peak(&l[7100..7300]);
        assert!(e1 > 0.3 && peak(&r[2300..2500]) < 0.01, "first echo left");
        assert!(e2 > 0.1 && peak(&l[4700..4900]) < 0.05, "second echo right");
        assert!(e3 < e2 && e2 < e1, "decaying: {e1} {e2} {e3}");
    }
}
