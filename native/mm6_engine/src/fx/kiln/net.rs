//! Real-time inference of a parsed model (see `nam.rs`): WaveNet, LSTM and
//! linear. Every buffer is allocated in `Net::new`; `process` never
//! allocates, locks or blocks. Processing goes in chunks of at most
//! `MAX_FRAMES`.
//!
//! WaveNet layers keep their input history in a linear buffer per layer
//! (time-major rows of `channels` values) holding at least the layer's
//! dilation × (kernel − 1) past rows plus room for new chunks; when the
//! room runs out the history is copied back to the front, which costs
//! less than one row per frame on average.

use std::sync::Arc;

use super::nam::{Activation, LayerArray, NamModel, Net as Spec, WaveLayer};

/// Longest chunk processed in one go.
pub const MAX_FRAMES: usize = 512;

/// tanh as a rational function (max error ≈ 1e-6, the same fit Eigen
/// uses for float tanh); it vectorizes, unlike the library call.
#[inline(always)]
pub fn tanh(x: f32) -> f32 {
    const CLAMP: f32 = 7.905_311;
    let x = x.clamp(-CLAMP, CLAMP);
    let x2 = x * x;
    let mut p = -2.760_768_5e-16f32;
    p = p * x2 + 2.000_188e-13;
    p = p * x2 - 8.604_672e-11;
    p = p * x2 + 5.122_297e-8;
    p = p * x2 + 1.485_722_4e-5;
    p = p * x2 + 6.372_619_3e-4;
    p = p * x2 + 4.893_524_6e-3;
    let mut q = 1.198_258_4e-6f32;
    q = q * x2 + 1.185_347_1e-4;
    q = q * x2 + 2.268_434_6e-3;
    q = q * x2 + 4.893_525e-3;
    x * p / q
}

/// The reference's cheap tanh ("Fasttanh").
#[inline(always)]
pub fn fast_tanh(x: f32) -> f32 {
    let ax = x.abs();
    let x2 = x * x;
    (x * (2.455_507_5 + 2.455_507_5 * ax + (0.893_229_85 + 0.821_226_7 * ax) * x2))
        / (2.445_066_3 + (2.445_066_3 + x2) * (x + 0.814_642_7 * x * ax).abs())
}

#[inline(always)]
pub fn sigmoid(x: f32) -> f32 {
    0.5 + 0.5 * tanh(0.5 * x)
}

/// Applies `act` to every value of `v`.
#[inline(always)]
fn activate(act: Activation, v: &mut [f32]) {
    match act {
        Activation::Tanh => v.iter_mut().for_each(|x| *x = tanh(*x)),
        Activation::FastTanh => v.iter_mut().for_each(|x| *x = fast_tanh(*x)),
        Activation::HardTanh => v.iter_mut().for_each(|x| *x = x.clamp(-1.0, 1.0)),
        Activation::Relu => v.iter_mut().for_each(|x| *x = x.max(0.0)),
        Activation::LeakyRelu => v.iter_mut().for_each(|x| *x = if *x > 0.0 { *x } else { 0.01 * *x }),
        Activation::Sigmoid => v.iter_mut().for_each(|x| *x = sigmoid(*x)),
        Activation::Silu => v.iter_mut().for_each(|x| *x *= sigmoid(*x)),
        Activation::HardSwish => v.iter_mut().for_each(|x| *x = *x * (*x + 3.0).clamp(0.0, 6.0) / 6.0),
    }
}

/// `out[o] += a * w[o]` over equal lengths.
#[inline(always)]
fn axpy(out: &mut [f32], w: &[f32], a: f32) {
    for (o, w) in out.iter_mut().zip(w) {
        *o += w * a;
    }
}

/// `out = bias + Σ_i x[i] · W[i]` with `W` input-major (`[in][out]`).
#[inline(always)]
fn matvec(out: &mut [f32], w: &[f32], bias: Option<&[f32]>, x: &[f32]) {
    match bias {
        Some(b) => out.copy_from_slice(b),
        None => out.fill(0.0),
    }
    let n = out.len();
    for (xi, wi) in x.iter().zip(w.chunks_exact(n)) {
        axpy(out, wi, *xi);
    }
}

/// History of one layer's input: rows of `ch` values, the newest chunk
/// written at `pos`.
struct History {
    data: Vec<f32>,
    ch: usize,
    rows: usize,
    /// Past rows kept.
    hist: usize,
    pos: usize,
}

impl History {
    fn new(ch: usize, hist: usize) -> Self {
        let rows = 2 * hist + 2 * MAX_FRAMES;
        Self { data: vec![0.0; rows * ch], ch, rows, hist, pos: hist }
    }

    /// Moves on by `n` rows, bringing the history to the front when there
    /// is no room for another chunk.
    fn advance(&mut self, n: usize) {
        self.pos += n;
        if self.pos + MAX_FRAMES > self.rows {
            let from = (self.pos - self.hist) * self.ch;
            self.data.copy_within(from..self.pos * self.ch, 0);
            self.pos = self.hist;
        }
    }

    /// Brings the history to the front now (for a snapshot).
    fn compact(&mut self) {
        let from = (self.pos - self.hist) * self.ch;
        self.data.copy_within(from..self.pos * self.ch, 0);
        self.pos = self.hist;
    }

    fn clear(&mut self) {
        self.data.fill(0.0);
        self.pos = self.hist;
    }
}

/// Scratch of one layer array.
struct ArrayState {
    /// Input of each layer (layer 0: the rechannelled array input).
    hist: Vec<History>,
    /// Output of the last layer, `[MAX_FRAMES][channels]`.
    out: Vec<f32>,
    /// Head accumulator, `[MAX_FRAMES][channels]`.
    head_in: Vec<f32>,
    /// Head output, `[MAX_FRAMES][head_size]`.
    head_out: Vec<f32>,
    /// One frame of the convolution output.
    z: Vec<f32>,
}

struct WaveNetState {
    arrays: Vec<ArrayState>,
}

struct LstmCellState {
    /// Input followed by the hidden state.
    xh: Vec<f32>,
    c: Vec<f32>,
    ifgo: Vec<f32>,
}

enum State {
    WaveNet(WaveNetState),
    Lstm(Vec<LstmCellState>),
    Linear(History),
}

/// A model ready to play: its weights (shared) and its own state.
pub struct Net {
    model: Arc<NamModel>,
    state: State,
    /// State after warming up, restored by `reset`.
    rest: Vec<f32>,
    /// Run the AVX2 build of the inner loops.
    avx: bool,
}

impl Net {
    /// Builds the state for `model` and warms it up (control thread).
    pub fn new(model: Arc<NamModel>) -> Self {
        let state = match &model.net {
            Spec::WaveNet(w) => State::WaveNet(WaveNetState {
                arrays: w
                    .arrays
                    .iter()
                    .map(|a| ArrayState {
                        hist: (0..a.layers.len()).map(|i| History::new(a.channels, a.history(i))).collect(),
                        out: vec![0.0; MAX_FRAMES * a.channels],
                        head_in: vec![0.0; MAX_FRAMES * a.channels],
                        head_out: vec![0.0; MAX_FRAMES * a.head_size],
                        z: vec![0.0; a.z_channels()],
                    })
                    .collect(),
            }),
            Spec::Lstm(l) => State::Lstm(
                l.cells
                    .iter()
                    .map(|c| {
                        let mut xh = vec![0.0; c.input + c.hidden];
                        xh[c.input..].copy_from_slice(&c.h0);
                        LstmCellState { xh, c: c.c0.clone(), ifgo: vec![0.0; 4 * c.hidden] }
                    })
                    .collect(),
            ),
            Spec::Linear(l) => State::Linear(History::new(1, l.weights.len() - 1)),
        };
        let mut net = Self {
            model,
            state,
            rest: Vec::new(),
            avx: has_avx2(),
        };
        net.prewarm();
        net
    }

    /// Runs silence through the model until its state settles, and keeps
    /// that state for `reset`.
    fn prewarm(&mut self) {
        let mut left = self.model.prewarm_samples();
        let zeros = [0.0f32; MAX_FRAMES];
        let mut out = [0.0f32; MAX_FRAMES];
        while left > 0 {
            let n = left.min(MAX_FRAMES);
            self.process(&zeros[..n], &mut out[..n]);
            left -= n;
        }
        self.rest = self.snapshot();
    }

    fn snapshot(&mut self) -> Vec<f32> {
        let mut rest = Vec::new();
        match &mut self.state {
            State::WaveNet(s) => {
                for a in s.arrays.iter_mut() {
                    for h in a.hist.iter_mut() {
                        h.compact();
                        rest.extend_from_slice(&h.data[..h.hist * h.ch]);
                    }
                }
            }
            State::Lstm(cells) => {
                for c in cells.iter() {
                    rest.extend_from_slice(&c.xh);
                    rest.extend_from_slice(&c.c);
                }
            }
            State::Linear(h) => {
                h.compact();
                rest.extend_from_slice(&h.data[..h.hist]);
            }
        }
        rest
    }

    /// Back to the warmed-up state (copies only; no allocation).
    pub fn reset(&mut self) {
        let mut at = 0;
        let rest = &self.rest;
        let mut take = |dst: &mut [f32]| {
            dst.copy_from_slice(&rest[at..at + dst.len()]);
            at += dst.len();
        };
        match &mut self.state {
            State::WaveNet(s) => {
                for a in s.arrays.iter_mut() {
                    for h in a.hist.iter_mut() {
                        h.clear();
                        let n = h.hist * h.ch;
                        take(&mut h.data[..n]);
                    }
                }
            }
            State::Lstm(cells) => {
                for c in cells.iter_mut() {
                    take(&mut c.xh);
                    take(&mut c.c);
                }
            }
            State::Linear(h) => {
                h.clear();
                let n = h.hist;
                take(&mut h.data[..n]);
            }
        }
    }

    pub fn model(&self) -> &Arc<NamModel> {
        &self.model
    }

    /// Processes `input` into `out` (equal lengths, any length).
    pub fn process(&mut self, input: &[f32], out: &mut [f32]) {
        for (i, o) in input.chunks(MAX_FRAMES).zip(out.chunks_mut(MAX_FRAMES)) {
            #[cfg(target_arch = "x86_64")]
            if self.avx {
                // SAFETY: `avx` is only set when the CPU has AVX2.
                unsafe { chunk_avx2(&self.model.net, &mut self.state, i, o) };
                continue;
            }
            chunk_portable(&self.model.net, &mut self.state, i, o);
        }
    }

    /// Uses the code for any CPU even where AVX2 is there (tests compare
    /// both).
    #[cfg(test)]
    pub fn force_portable(&mut self) {
        self.avx = false;
    }
}

/// Whether the AVX2 build of the inner loops can run here. Both builds do
/// the same arithmetic in the same order; AVX2 only does more of it at
/// once.
fn has_avx2() -> bool {
    #[cfg(target_arch = "x86_64")]
    {
        std::arch::is_x86_feature_detected!("avx2")
    }
    #[cfg(not(target_arch = "x86_64"))]
    {
        false
    }
}

fn chunk_portable(spec: &Spec, state: &mut State, input: &[f32], out: &mut [f32]) {
    chunk(spec, state, input, out);
}

/// # Safety
/// The CPU must support AVX2.
#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn chunk_avx2(spec: &Spec, state: &mut State, input: &[f32], out: &mut [f32]) {
    chunk(spec, state, input, out);
}

#[inline(always)]
fn chunk(spec: &Spec, state: &mut State, input: &[f32], out: &mut [f32]) {
    match (spec, state) {
        (Spec::WaveNet(w), State::WaveNet(s)) => wavenet(&w.arrays, w.head_scale, s, input, out),
        (Spec::Lstm(l), State::Lstm(cells)) => {
            for (x, y) in input.iter().zip(out.iter_mut()) {
                *y = lstm_sample(l, cells, *x);
            }
        }
        (Spec::Linear(l), State::Linear(h)) => linear(l, h, input, out),
        _ => out.fill(0.0),
    }
}

/// What one WaveNet layer reads and writes for a chunk.
struct LayerIo<'a> {
    /// The layer's input history and where the chunk starts in it.
    data: &'a [f32],
    pos: usize,
    /// The layer's output rows for the chunk.
    out: &'a mut [f32],
    /// Head accumulator rows.
    head: &'a mut [f32],
    /// The model input (the condition).
    cond: &'a [f32],
}

/// One layer at a fixed width (`C` channels, `Z` convolution outputs), so
/// the sums stay in registers. (Computing several frames per pass over
/// the weights measured slower.)
#[inline(always)]
#[allow(clippy::needless_range_loop)]
fn layer_fixed<const C: usize, const Z: usize>(spec: &LayerArray, l: &WaveLayer, io: LayerIo) {
    let k_len = spec.kernel_size;
    let d = l.dilation;
    let bias: &[f32; Z] = l.conv_b[..].try_into().expect("bias width");
    for t in 0..io.cond.len() {
        let now = io.pos + t;
        let mut z = *bias;
        for k in 0..k_len {
            let r = now - d * (k_len - 1 - k);
            let x: &[f32; C] = io.data[r * C..(r + 1) * C].try_into().expect("row");
            let (wk, _) = l.conv_w[k * C * Z..(k + 1) * C * Z].as_chunks::<Z>();
            for (a, w) in x.iter().zip(wk) {
                for o in 0..Z {
                    z[o] += w[o] * a;
                }
            }
        }
        finish_frame::<C, Z>(spec, l, &io.data[now * C..(now + 1) * C], io.cond[t], &mut z, &mut io.head[t * C..(t + 1) * C], &mut io.out[t * C..(t + 1) * C]);
    }
}

/// The rest of a layer for one frame: condition, activation, gate, head
/// and the 1×1 back to the residual stream.
#[inline(always)]
#[allow(clippy::needless_range_loop)]
fn finish_frame<const C: usize, const Z: usize>(spec: &LayerArray, l: &WaveLayer, xin: &[f32], c: f32, z: &mut [f32; Z], head: &mut [f32], out: &mut [f32]) {
    let mixin: &[f32; Z] = l.mixin_w[..].try_into().expect("mix-in width");
    for o in 0..Z {
        z[o] += mixin[o] * c;
    }
    let (top, bottom) = z.split_at_mut(C);
    activate(spec.activation, top);
    if spec.gated {
        for (a, b) in top.iter_mut().zip(bottom.iter()) {
            *a *= sigmoid(*b);
        }
    }
    let head: &mut [f32; C] = head.try_into().expect("head");
    for o in 0..C {
        head[o] += top[o];
    }
    let mut y: [f32; C] = l.one_b[..].try_into().expect("1x1 width");
    let (one_w, _) = l.one_w.as_chunks::<C>();
    for (a, w) in top.iter().zip(one_w) {
        for o in 0..C {
            y[o] += w[o] * a;
        }
    }
    let xin: &[f32; C] = xin.try_into().expect("row");
    for o in 0..C {
        y[o] += xin[o];
    }
    out.copy_from_slice(&y);
}

/// One layer at any width (same arithmetic as `layer_fixed`).
#[inline(always)]
fn layer_any(spec: &LayerArray, l: &WaveLayer, io: LayerIo, z: &mut [f32]) {
    let ch = spec.channels;
    let zc = spec.z_channels();
    let k_len = spec.kernel_size;
    let d = l.dilation;
    let z = &mut z[..zc];
    for (t, c) in io.cond.iter().enumerate() {
        let now = io.pos + t;
        z.copy_from_slice(&l.conv_b);
        for k in 0..k_len {
            let r = now - d * (k_len - 1 - k);
            let x = &io.data[r * ch..(r + 1) * ch];
            let wk = &l.conv_w[k * ch * zc..(k + 1) * ch * zc];
            for (a, w) in x.iter().zip(wk.chunks_exact(zc)) {
                axpy(z, w, *a);
            }
        }
        axpy(z, &l.mixin_w, *c);
        let (top, bottom) = z.split_at_mut(ch);
        activate(spec.activation, top);
        if spec.gated {
            for (a, b) in top.iter_mut().zip(bottom.iter()) {
                *a *= sigmoid(*b);
            }
        }
        for (h, v) in io.head[t * ch..(t + 1) * ch].iter_mut().zip(top.iter()) {
            *h += v;
        }
        let dst = &mut io.out[t * ch..(t + 1) * ch];
        matvec(dst, &l.one_w, Some(&l.one_b), top);
        for (o, x) in dst.iter_mut().zip(&io.data[now * ch..(now + 1) * ch]) {
            *o += x;
        }
    }
}

/// Runs a layer with the fixed-width code for the usual model sizes.
macro_rules! run_layer {
    ($spec:expr, $l:expr, $io:expr, $z:expr; $(($c:literal, $zc:literal)),*) => {
        match ($spec.channels, $spec.z_channels()) {
            $(($c, $zc) => layer_fixed::<$c, $zc>($spec, $l, $io),)*
            _ => layer_any($spec, $l, $io, $z),
        }
    };
}

#[inline(always)]
#[allow(clippy::needless_range_loop)]
fn wavenet(specs: &[LayerArray], head_scale: f32, s: &mut WaveNetState, cond: &[f32], out: &mut [f32]) {
    let n = cond.len();
    for a in 0..specs.len() {
        let spec = &specs[a];
        let (before, rest) = s.arrays.split_at_mut(a);
        let st = &mut rest[0];
        let prev = before.last();
        let ch = spec.channels;
        // Head inputs: zero for the first array, else the previous head.
        match prev {
            None => st.head_in[..n * ch].fill(0.0),
            Some(p) => st.head_in[..n * ch].copy_from_slice(&p.head_out[..n * ch]),
        }
        // Rechannel the array input into layer 0's history.
        {
            let h = &mut st.hist[0];
            for t in 0..n {
                let x: &[f32] = match prev {
                    None => &cond[t..t + 1],
                    Some(p) => &p.out[t * spec.input_size..(t + 1) * spec.input_size],
                };
                let r = h.pos + t;
                matvec(&mut h.data[r * ch..(r + 1) * ch], &spec.rechannel, None, x);
            }
        }
        let last = spec.layers.len() - 1;
        for (li, layer) in spec.layers.iter().enumerate() {
            let (cur, next) = st.hist.split_at_mut(li + 1);
            let input = &cur[li];
            let out: &mut [f32] = if li == last {
                &mut st.out[..n * ch]
            } else {
                let nh = &mut next[0];
                &mut nh.data[nh.pos * ch..(nh.pos + n) * ch]
            };
            let io = LayerIo { data: &input.data, pos: input.pos, out, head: &mut st.head_in[..n * ch], cond };
            run_layer!(spec, layer, io, &mut st.z;
                (2, 2), (3, 3), (4, 4), (6, 6), (8, 8), (12, 12), (16, 16), (24, 24), (32, 32),
                (4, 8), (8, 16), (16, 32));
        }
        let hs = spec.head_size;
        for t in 0..n {
            matvec(&mut st.head_out[t * hs..(t + 1) * hs], &spec.head_w, Some(&spec.head_b), &st.head_in[t * ch..(t + 1) * ch]);
        }
        for h in st.hist.iter_mut() {
            h.advance(n);
        }
    }
    let last = s.arrays.last().expect("a WaveNet has layer arrays");
    let hs = specs[specs.len() - 1].head_size;
    for (t, o) in out.iter_mut().enumerate().take(n) {
        *o = head_scale * last.head_out[t * hs];
    }
}

#[inline(always)]
#[allow(clippy::needless_range_loop)]
fn lstm_sample(spec: &super::nam::Lstm, cells: &mut [LstmCellState], x: f32) -> f32 {
    if cells.is_empty() {
        return x;
    }
    for i in 0..cells.len() {
        let (before, rest) = cells.split_at_mut(i);
        let st = &mut rest[0];
        let c = &spec.cells[i];
        match before.last() {
            None => st.xh[0] = x,
            Some(p) => {
                let ph = &p.xh[p.xh.len() - c.input..];
                st.xh[..c.input].copy_from_slice(ph);
            }
        }
        // Gates i, f, g, o at once: input-major weights, one row per input.
        matvec(&mut st.ifgo, &c.w, Some(&c.b), &st.xh);
        let h = c.hidden;
        let (ig, rest) = st.ifgo.split_at(h);
        let (fg, rest) = rest.split_at(h);
        let (gg, og) = rest.split_at(h);
        for (((cj, i), f), g) in st.c.iter_mut().zip(ig).zip(fg).zip(gg) {
            *cj = sigmoid(*f) * *cj + sigmoid(*i) * tanh(*g);
        }
        for ((hj, o), cj) in st.xh[c.input..].iter_mut().zip(og).zip(&st.c) {
            *hj = sigmoid(*o) * tanh(*cj);
        }
    }
    let last = cells.last().expect("not empty");
    let h = &last.xh[last.xh.len() - spec.head_w.len()..];
    spec.head_w.iter().zip(h).map(|(w, v)| w * v).sum::<f32>() + spec.head_b
}

#[inline(always)]
fn linear(spec: &super::nam::Linear, h: &mut History, input: &[f32], out: &mut [f32]) {
    let n = input.len();
    h.data[h.pos..h.pos + n].copy_from_slice(input);
    let taps = spec.oldest_first.len();
    for (t, o) in out.iter_mut().enumerate().take(n) {
        let now = h.pos + t;
        let window = &h.data[now + 1 - taps..=now];
        // Eight partial sums, so the loop vectorizes.
        let mut acc = [0.0f32; 8];
        let (w8, wr) = spec.oldest_first.as_chunks::<8>();
        let (x8, xr) = window.as_chunks::<8>();
        for (w, x) in w8.iter().zip(x8) {
            for k in 0..8 {
                acc[k] += w[k] * x[k];
            }
        }
        let mut sum = spec.bias + acc.iter().sum::<f32>();
        for (w, x) in wr.iter().zip(xr) {
            sum += w * x;
        }
        *o = sum;
    }
    h.advance(n);
}
