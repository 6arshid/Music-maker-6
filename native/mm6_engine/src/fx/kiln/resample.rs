//! Streaming sample-rate conversion around a model that expects another
//! rate than the engine's: a band-limited (Kaiser-windowed sinc)
//! interpolator at any ratio, and a bridge that runs engine rate → model
//! rate → model → engine rate and hands back exactly as many frames as it
//! was given. Buffers are allocated in `new`; nothing allocates while
//! processing.

use std::f64::consts::PI;

/// Zero crossings on each side of the kernel (at the lower of the rates).
const ZERO_CROSSINGS: usize = 16;
/// Kernel table points per zero crossing.
const RESOLUTION: usize = 256;
/// Passband edge as a share of the lower Nyquist frequency.
const ROLLOFF: f64 = 0.92;
const KAISER_BETA: f64 = 8.0;

fn bessel_i0(x: f64) -> f64 {
    let mut sum = 1.0;
    let mut term = 1.0;
    let q = x * x / 4.0;
    for k in 1..60 {
        term *= q / (k * k) as f64;
        sum += term;
        if term < 1e-14 * sum {
            break;
        }
    }
    sum
}

/// One channel of conversion from `sr_in` to `sr_out`.
#[derive(Clone)]
pub struct Resampler {
    /// Input frames per output frame.
    step: f64,
    /// Kernel compression (< 1 when the rate goes down).
    scale: f32,
    /// Half width of the kernel in input frames.
    half: f64,
    table: Vec<f32>,
    hist: Vec<f32>,
    len: usize,
    /// Time of the next output, in input frames from the start of `hist`.
    t: f64,
    start_len: usize,
    start_t: f64,
}

impl Resampler {
    /// `max_in`: most frames passed to one `push`.
    pub fn new(sr_in: f64, sr_out: f64, max_in: usize) -> Self {
        let scale = (sr_out / sr_in).min(1.0);
        let half = ZERO_CROSSINGS as f64 / scale;
        // Two points beyond the end (zeros) cover rounding at the edge.
        let len = ZERO_CROSSINGS * RESOLUTION + 4;
        let i0b = bessel_i0(KAISER_BETA);
        let table = (0..len)
            .map(|i| {
                let u = i as f64 / RESOLUTION as f64;
                if u >= ZERO_CROSSINGS as f64 {
                    return 0.0;
                }
                let x = ROLLOFF * u;
                let sinc = if x == 0.0 { 1.0 } else { (PI * x).sin() / (PI * x) };
                let r = u / ZERO_CROSSINGS as f64;
                let w = bessel_i0(KAISER_BETA * (1.0 - r * r).max(0.0).sqrt()) / i0b;
                (ROLLOFF * sinc * w) as f32
            })
            .collect();
        // Silence before the first input fills the kernel's past and its
        // look-ahead, so output starts at once (with a fixed delay).
        let pad = half.ceil() as usize;
        let start_len = 2 * pad + 1;
        let cap = start_len + 4 * max_in + 4 * pad + 16;
        let mut r = Self { step: sr_in / sr_out, scale: scale as f32, half, table, hist: vec![0.0; cap], len: 0, t: 0.0, start_len, start_t: pad as f64 };
        r.reset();
        r
    }

    pub fn reset(&mut self) {
        self.hist.fill(0.0);
        self.len = self.start_len;
        self.t = self.start_t;
    }

    /// Most outputs one `push` of `n` frames can give.
    pub fn max_out(&self, n: usize) -> usize {
        ((n + self.start_len) as f64 / self.step).ceil() as usize + 2
    }

    #[inline(always)]
    fn kernel(&self, u: f32) -> f32 {
        let p = (u.abs() * RESOLUTION as f32).min((self.table.len() - 2) as f32);
        let i = p as usize;
        let f = p - i as f32;
        self.table[i] + (self.table[i + 1] - self.table[i]) * f
    }

    fn sample_at(&self, t: f64) -> f32 {
        let first = (t - self.half).ceil().max(0.0) as usize;
        let last = ((t + self.half).floor() as usize).min(self.len - 1);
        let u0 = ((t - first as f64) * self.scale as f64) as f32;
        // Four partial sums: the adds do not wait on each other.
        let mut acc = [0.0f32; 4];
        for (k, x) in self.hist[first..=last].iter().enumerate() {
            acc[k & 3] += x * self.kernel(u0 - k as f32 * self.scale);
        }
        (acc[0] + acc[1] + acc[2] + acc[3]) * self.scale
    }

    /// Takes `input` and writes the outputs it completes; returns how many.
    pub fn push(&mut self, input: &[f32], out: &mut [f32]) -> usize {
        if self.len + input.len() > self.hist.len() {
            let keep = ((self.t - self.half).floor().max(1.0) as usize - 1).min(self.len);
            self.hist.copy_within(keep..self.len, 0);
            self.len -= keep;
            self.t -= keep as f64;
        }
        let n = input.len().min(self.hist.len() - self.len);
        self.hist[self.len..self.len + n].copy_from_slice(&input[..n]);
        self.len += n;
        let mut k = 0;
        while k < out.len() && self.t + self.half <= (self.len - 1) as f64 {
            out[k] = self.sample_at(self.t);
            k += 1;
            self.t += self.step;
        }
        k
    }
}

/// Runs a mono process at another rate: up (or down) to the model's rate,
/// the process, and back, returning exactly as many frames as went in.
#[derive(Clone)]
pub struct RateBridge {
    up: Resampler,
    down: Resampler,
    mid_in: Vec<f32>,
    mid_out: Vec<f32>,
    back: Vec<f32>,
    fifo: Vec<f32>,
    read: usize,
    count: usize,
    /// Frames the FIFO starts with (safety margin).
    prime: usize,
    /// Frames the converted signal lags the input (measured).
    latency: usize,
    /// Times the FIFO ran dry (never expected).
    pub underruns: u32,
}

impl RateBridge {
    /// `max_block`: most frames passed to one `process`.
    pub fn new(engine_sr: f64, model_sr: f64, max_block: usize) -> Self {
        let up = Resampler::new(engine_sr, model_sr, max_block);
        let mid = up.max_out(max_block);
        let down = Resampler::new(model_sr, engine_sr, mid);
        let back = down.max_out(mid);
        let fifo = (back + max_block) * 4;
        let mut b = Self {
            up,
            down,
            mid_in: vec![0.0; mid],
            mid_out: vec![0.0; mid],
            back: vec![0.0; back],
            fifo: vec![0.0; fifo.next_power_of_two()],
            read: 0,
            count: 0,
            prime: 2,
            latency: 0,
            underruns: 0,
        };
        b.reset();
        b.latency = b.measure_latency(max_block);
        b
    }

    pub fn reset(&mut self) {
        self.up.reset();
        self.down.reset();
        self.fifo.fill(0.0);
        self.read = 0;
        self.count = self.prime;
        self.underruns = 0;
    }

    pub fn latency(&self) -> usize {
        self.latency
    }

    /// Where an impulse comes out when the process passes it through.
    fn measure_latency(&self, max_block: usize) -> usize {
        let mut probe = self.clone();
        let len = 4096;
        let mut input = vec![0.0f32; len];
        input[0] = 1.0;
        let mut out = vec![0.0f32; len];
        for (i, o) in input.chunks(max_block).zip(out.chunks_mut(max_block)) {
            probe.process(i, o, |a, b| b.copy_from_slice(a));
        }
        out.iter().enumerate().fold((0, 0.0f32), |best, (i, v)| if v.abs() > best.1 { (i, v.abs()) } else { best }).0
    }

    /// Converts `input`, runs `f` at the other rate, converts back into
    /// `out` (same length as `input`, at most `max_block`).
    pub fn process(&mut self, input: &[f32], out: &mut [f32], mut f: impl FnMut(&[f32], &mut [f32])) {
        let m = self.up.push(input, &mut self.mid_in);
        f(&self.mid_in[..m], &mut self.mid_out[..m]);
        let k = self.down.push(&self.mid_out[..m], &mut self.back);
        let mask = self.fifo.len() - 1;
        for v in &self.back[..k] {
            if self.count == self.fifo.len() {
                // Cannot happen with matched rates; drop the oldest.
                self.read = (self.read + 1) & mask;
                self.count -= 1;
            }
            self.fifo[(self.read + self.count) & mask] = *v;
            self.count += 1;
        }
        for o in out.iter_mut() {
            if self.count > 0 {
                *o = self.fifo[self.read];
                self.read = (self.read + 1) & mask;
                self.count -= 1;
            } else {
                *o = 0.0;
                self.underruns += 1;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sine(f: f64, sr: f64, n: usize) -> Vec<f32> {
        (0..n).map(|i| (2.0 * PI * f * i as f64 / sr).sin() as f32 * 0.5).collect()
    }

    #[test]
    fn round_trip_keeps_a_tone_and_never_runs_dry() {
        for (e, m) in [(44_100.0, 48_000.0), (96_000.0, 48_000.0), (48_000.0, 44_100.0), (22_050.0, 48_000.0), (192_000.0, 48_000.0)] {
            let mut b = RateBridge::new(e, m, 256);
            let x = sine(1000.0, e, 48_000);
            let mut y = vec![0.0f32; x.len()];
            // Uneven block sizes, like a device.
            let sizes = [256usize, 17, 1, 255, 128, 64, 200];
            let mut i = 0;
            let mut s = 0;
            while i < x.len() {
                let n = sizes[s % sizes.len()].min(x.len() - i);
                b.process(&x[i..i + n], &mut y[i..i + n], |a, o| o.copy_from_slice(a));
                i += n;
                s += 1;
            }
            assert_eq!(b.underruns, 0, "{e} → {m}");
            let lat = b.latency();
            assert!(lat > 0 && lat < 400, "{e} → {m}: latency {lat}");
            // After the delay the tone comes back nearly unchanged.
            let mut err = 0.0f32;
            for j in 4096..40_000 {
                err = err.max((y[j] - x[j - lat]).abs());
            }
            // Integer-rounded latency: allow the sub-sample offset.
            let tol = 0.5 * (2.0 * std::f32::consts::PI * 1000.0 / e as f32) + 0.01;
            assert!(err < tol, "{e} → {m}: error {err} (tolerance {tol})");
        }
    }
}
