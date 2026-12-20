//! Kiln tests: model files checked against a slow, straightforward
//! reference written here (reading the flat weights in the reference
//! order itself), stability, the built-in amp, click-free switching and
//! an allocation-free audio path.

use std::alloc::{GlobalAlloc, Layout, System};
use std::cell::Cell;
use std::fmt::Write as _;
use std::sync::Arc;

use super::nam::{self, NamModel};
use super::net::{self, Net};
use super::*;
use crate::fx::test_util::*;
use crate::fx::{kind, sanitize_params, FxTap, FxUnit, MAX_PARAMS};

// ---- allocation counting ---------------------------------------------------

/// Counts allocations per thread, so tests running in parallel do not
/// disturb each other.
struct Counting;

thread_local! {
    static ALLOCS: Cell<usize> = const { Cell::new(0) };
}

fn bump() {
    let _ = ALLOCS.try_with(|c| c.set(c.get() + 1));
}

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        bump();
        unsafe { System.alloc(layout) }
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        bump();
        unsafe { System.alloc_zeroed(layout) }
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        bump();
        unsafe { System.realloc(ptr, layout, new_size) }
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        bump();
        unsafe { System.dealloc(ptr, layout) }
    }
}

#[global_allocator]
static COUNTING: Counting = Counting;

/// Allocations and frees made on this thread while `f` runs.
fn allocations(f: impl FnOnce()) -> usize {
    let before = ALLOCS.with(Cell::get);
    f();
    ALLOCS.with(Cell::get) - before
}

// ---- fixtures ----------------------------------------------------------------

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> f32 {
        self.0 = self.0.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        ((self.0 >> 40) as f32 / (1u64 << 24) as f32) * 2.0 - 1.0
    }
}

#[derive(Clone)]
struct ArrCfg {
    input: usize,
    ch: usize,
    head: usize,
    k: usize,
    dil: Vec<usize>,
    act: &'static str,
    gated: bool,
    head_bias: bool,
}

impl ArrCfg {
    fn z(&self) -> usize {
        if self.gated {
            2 * self.ch
        } else {
            self.ch
        }
    }

    fn weights(&self) -> usize {
        let z = self.z();
        let layer = z * self.ch * self.k + z + z + self.ch * self.ch + self.ch;
        self.ch * self.input + self.dil.len() * layer + self.head * self.ch + if self.head_bias { self.head } else { 0 }
    }
}

fn weights_json(w: &[f32]) -> String {
    let mut s = String::from("[");
    for (i, v) in w.iter().enumerate() {
        if i > 0 {
            s.push(',');
        }
        write!(s, "{v:?}").unwrap();
    }
    s.push(']');
    s
}

/// A WaveNet model file with random weights (`amp` wide); the last weight
/// is the head scale.
fn wavenet_file(arrs: &[ArrCfg], seed: u64, amp: f32, extra: &str) -> (String, Vec<f32>) {
    let mut rng = Rng(seed);
    let count: usize = arrs.iter().map(ArrCfg::weights).sum::<usize>() + 1;
    let mut w: Vec<f32> = (0..count).map(|_| rng.next() * amp).collect();
    w[count - 1] = 0.7;
    let layers: Vec<String> = arrs
        .iter()
        .map(|a| {
            format!(
                r#"{{"input_size": {}, "condition_size": 1, "head_size": {}, "channels": {}, "kernel_size": {}, "dilations": {:?}, "activation": "{}", "gated": {}, "head_bias": {}}}"#,
                a.input, a.head, a.ch, a.k, a.dil, a.act, a.gated, a.head_bias
            )
        })
        .collect();
    let text = format!(
        r#"{{"version": "0.5.4", "architecture": "WaveNet", "config": {{"layers": [{}], "head": null, "head_scale": 0.02}}, "weights": {}{extra}}}"#,
        layers.join(", "),
        weights_json(&w)
    );
    (text, w)
}

fn lstm_file(layers: usize, hidden: usize, seed: u64) -> (String, Vec<f32>) {
    let mut rng = Rng(seed);
    let mut count = 0;
    for l in 0..layers {
        let input = if l == 0 { 1 } else { hidden };
        count += 4 * hidden * (input + hidden) + 4 * hidden + 2 * hidden;
    }
    count += hidden + 1;
    let w: Vec<f32> = (0..count).map(|_| rng.next() * 0.8).collect();
    let text = format!(
        r#"{{"version": "0.5.2", "architecture": "LSTM", "config": {{"num_layers": {layers}, "input_size": 1, "hidden_size": {hidden}}}, "weights": {}, "sample_rate": 48000, "metadata": {{"name": "Tiny LSTM", "loudness": null}}}}"#,
        weights_json(&w)
    );
    (text, w)
}

fn small_wavenet() -> Vec<ArrCfg> {
    vec![ArrCfg { input: 1, ch: 3, head: 1, k: 3, dil: vec![1, 2, 4], act: "Tanh", gated: false, head_bias: true }]
}

fn gated_two_arrays() -> Vec<ArrCfg> {
    vec![
        ArrCfg { input: 1, ch: 4, head: 2, k: 2, dil: vec![1, 3], act: "Tanh", gated: true, head_bias: false },
        ArrCfg { input: 4, ch: 2, head: 1, k: 3, dil: vec![2, 1], act: "Hardtanh", gated: false, head_bias: true },
    ]
}

/// The usual full-size WaveNet layout (16 + 8 channels, 2 × 10 dilations).
fn standard_wavenet() -> Vec<ArrCfg> {
    let dil: Vec<usize> = (0..10).map(|i| 1 << i).collect();
    vec![
        ArrCfg { input: 1, ch: 16, head: 8, k: 3, dil: dil.clone(), act: "Tanh", gated: false, head_bias: false },
        ArrCfg { input: 16, ch: 8, head: 1, k: 3, dil, act: "Tanh", gated: false, head_bias: true },
    ]
}

fn model(text: &str) -> Arc<NamModel> {
    Arc::new(nam::parse(text, "fixture").unwrap())
}

fn test_signal(n: usize) -> Vec<f32> {
    let nz = noise(n, 0.3, 5);
    (0..n).map(|i| (i as f32 * 0.031).sin() * 0.6 + nz[i]).collect()
}

// ---- slow reference ------------------------------------------------------------

fn act(name: &str, v: f64) -> f64 {
    match name {
        "Tanh" => v.tanh(),
        "Hardtanh" => v.clamp(-1.0, 1.0),
        "ReLU" => v.max(0.0),
        _ => panic!("{name}"),
    }
}

fn sigm(v: f64) -> f64 {
    1.0 / (1.0 + (-v).exp())
}

#[allow(clippy::needless_range_loop)]
/// WaveNet over a whole signal, zero history, reading the flat weights in
/// the reference order (conv: out, in, tap; 1×1: out, in).
fn ref_wavenet(arrs: &[ArrCfg], w: &[f32], x: &[f64]) -> Vec<f64> {
    let n = x.len();
    let mut it = 0;
    let mut next = || {
        let v = w[it] as f64;
        it += 1;
        v
    };
    let mut arr_in: Vec<Vec<f64>> = x.iter().map(|v| vec![*v]).collect();
    let mut head_prev: Option<Vec<Vec<f64>>> = None;
    for a in arrs {
        let ch = a.ch;
        let z = a.z();
        let rech: Vec<Vec<f64>> = (0..ch).map(|_| (0..a.input).map(|_| next()).collect()).collect();
        let mut layer: Vec<Vec<f64>> = (0..n).map(|t| (0..ch).map(|o| (0..a.input).map(|j| rech[o][j] * arr_in[t][j]).sum()).collect()).collect();
        let mut head = head_prev.take().unwrap_or_else(|| vec![vec![0.0; ch]; n]);
        for &d in &a.dil {
            let mut cw = vec![vec![vec![0.0; a.k]; ch]; z];
            for row in cw.iter_mut() {
                for col in row.iter_mut() {
                    for tap in col.iter_mut() {
                        *tap = next();
                    }
                }
            }
            let cb: Vec<f64> = (0..z).map(|_| next()).collect();
            let mix: Vec<f64> = (0..z).map(|_| next()).collect();
            let one: Vec<Vec<f64>> = (0..ch).map(|_| (0..ch).map(|_| next()).collect()).collect();
            let ob: Vec<f64> = (0..ch).map(|_| next()).collect();
            let mut out = vec![vec![0.0; ch]; n];
            for t in 0..n {
                let mut zt = cb.clone();
                for o in 0..z {
                    for k in 0..a.k {
                        let back = d * (a.k - 1 - k);
                        if t >= back {
                            for j in 0..ch {
                                zt[o] += cw[o][j][k] * layer[t - back][j];
                            }
                        }
                    }
                    zt[o] += mix[o] * x[t];
                }
                let top: Vec<f64> = (0..ch).map(|o| if a.gated { act(a.act, zt[o]) * sigm(zt[o + ch]) } else { act(a.act, zt[o]) }).collect();
                for o in 0..ch {
                    head[t][o] += top[o];
                    out[t][o] = layer[t][o] + ob[o] + (0..ch).map(|j| one[o][j] * top[j]).sum::<f64>();
                }
            }
            layer = out;
        }
        let hw: Vec<Vec<f64>> = (0..a.head).map(|_| (0..ch).map(|_| next()).collect()).collect();
        let hb: Vec<f64> = if a.head_bias { (0..a.head).map(|_| next()).collect() } else { vec![0.0; a.head] };
        head_prev = Some((0..n).map(|t| (0..a.head).map(|o| hb[o] + (0..ch).map(|j| hw[o][j] * head[t][j]).sum::<f64>()).collect()).collect());
        arr_in = layer;
    }
    let scale = next();
    assert_eq!(it, w.len(), "the reference read every weight");
    head_prev.unwrap().iter().map(|h| scale * h[0]).collect()
}

/// LSTM over a whole signal from the file's initial state.
fn ref_lstm(layers: usize, hidden: usize, w: &[f32], x: &[f64]) -> Vec<f64> {
    let mut it = 0;
    let mut next = || {
        let v = w[it] as f64;
        it += 1;
        v
    };
    struct Cell {
        w: Vec<Vec<f64>>,
        b: Vec<f64>,
        h: Vec<f64>,
        c: Vec<f64>,
    }
    let mut cells: Vec<Cell> = (0..layers)
        .map(|l| {
            let cols = if l == 0 { 1 } else { hidden } + hidden;
            let w = (0..4 * hidden).map(|_| (0..cols).map(|_| next()).collect()).collect();
            let b = (0..4 * hidden).map(|_| next()).collect();
            let h = (0..hidden).map(|_| next()).collect();
            let c = (0..hidden).map(|_| next()).collect();
            Cell { w, b, h, c }
        })
        .collect();
    let hw: Vec<f64> = (0..hidden).map(|_| next()).collect();
    let hb = next();
    assert_eq!(it, w.len());
    x.iter()
        .map(|&v| {
            let mut input = vec![v];
            for cell in cells.iter_mut() {
                let xh: Vec<f64> = input.iter().chain(cell.h.iter()).copied().collect();
                let g: Vec<f64> = (0..4 * hidden).map(|r| cell.b[r] + cell.w[r].iter().zip(&xh).map(|(a, b)| a * b).sum::<f64>()).collect();
                for j in 0..hidden {
                    cell.c[j] = sigm(g[hidden + j]) * cell.c[j] + sigm(g[j]) * g[2 * hidden + j].tanh();
                    cell.h[j] = sigm(g[3 * hidden + j]) * cell.c[j].tanh();
                }
                input = cell.h.clone();
            }
            hb + hw.iter().zip(&input).map(|(a, b)| a * b).sum::<f64>()
        })
        .collect()
}

/// Runs `net` over `x` in uneven chunks.
fn run_net(net: &mut Net, x: &[f32]) -> Vec<f32> {
    let mut out = vec![0.0f32; x.len()];
    let sizes = [256usize, 1, 37, 512, 100];
    let mut i = 0;
    let mut s = 0;
    while i < x.len() {
        let n = sizes[s % sizes.len()].min(x.len() - i);
        net.process(&x[i..i + n], &mut out[i..i + n]);
        i += n;
        s += 1;
    }
    out
}

/// The streaming net (after its warm-up over silence) against the
/// reference given the same silence first.
fn assert_matches(got: &[f32], reference: &[f64], prewarm: usize, what: &str) {
    let r = &reference[prewarm..];
    let peak = r.iter().fold(0.0f64, |m, v| m.max(v.abs()));
    assert!(peak > 1e-3, "{what}: the fixture is too quiet to test anything");
    let mut err = 0.0f64;
    for (a, b) in got.iter().zip(r) {
        err = err.max((*a as f64 - b).abs());
    }
    assert!(err < 1e-4 * (1.0 + peak), "{what}: max error {err} (peak {peak})");
}

// ---- format and inference ------------------------------------------------

#[test]
fn tanh_approximations() {
    let mut worst = 0.0f32;
    let mut worst_fast = 0.0f32;
    for i in -20_000..=20_000 {
        let x = i as f32 / 1000.0;
        worst = worst.max((net::tanh(x) - x.tanh()).abs());
        worst_fast = worst_fast.max((net::fast_tanh(x) - x.tanh()).abs());
    }
    assert!(worst < 2e-6, "tanh error {worst}");
    assert!(worst_fast < 0.01, "fast tanh error {worst_fast}");
    assert_eq!(net::tanh(0.0), 0.0);
    assert!((net::sigmoid(0.0) - 0.5).abs() < 1e-7);
}

#[test]
fn wavenet_matches_the_reference() {
    // Widths 3, 4 / 8 and 2 run the fixed-width code; 5 the any-width code.
    let odd = vec![
        ArrCfg { input: 1, ch: 5, head: 3, k: 3, dil: vec![1, 2], act: "ReLU", gated: true, head_bias: true },
        ArrCfg { input: 5, ch: 3, head: 1, k: 1, dil: vec![1], act: "Tanh", gated: false, head_bias: false },
    ];
    for (arrs, seed, what) in [(small_wavenet(), 1, "one array"), (gated_two_arrays(), 2, "two arrays, gated"), (odd, 3, "odd widths")] {
        let (text, w) = wavenet_file(&arrs, seed, 0.5, "");
        let m = model(&text);
        assert_eq!(m.weight_count, w.len());
        assert_eq!(m.sample_rate, 48_000.0, "default rate");
        let x = test_signal(3000);
        let mut net = Net::new(m.clone());
        let got = run_net(&mut net, &x);
        let pre = m.prewarm_samples();
        let padded: Vec<f64> = std::iter::repeat_n(0.0, pre).chain(x.iter().map(|v| *v as f64)).collect();
        assert_matches(&got, &ref_wavenet(&arrs, &w, &padded), pre, what);
        // Reset brings back the warmed-up state exactly.
        net.reset();
        assert_eq!(run_net(&mut net, &x), got, "{what}: after reset");
        // The code for any CPU gives exactly the same.
        let mut portable = Net::new(m.clone());
        portable.force_portable();
        assert_eq!(run_net(&mut portable, &x), got, "{what}: portable build");
    }
}

#[test]
fn lstm_matches_the_reference() {
    let (text, w) = lstm_file(2, 3, 9);
    let m = model(&text);
    assert_eq!((m.name.as_str(), m.architecture.as_str()), ("Tiny LSTM", "LSTM"));
    let x = test_signal(3000);
    let mut net = Net::new(m.clone());
    let got = run_net(&mut net, &x);
    let pre = m.prewarm_samples();
    assert_eq!(pre, 24_000, "half a second at 48 kHz");
    let padded: Vec<f64> = std::iter::repeat_n(0.0, pre).chain(x.iter().map(|v| *v as f64)).collect();
    assert_matches(&got, &ref_lstm(2, 3, &w, &padded), pre, "LSTM");
    let mut portable = Net::new(m);
    portable.force_portable();
    assert_eq!(run_net(&mut portable, &x), got, "portable build");
}

#[test]
fn linear_model_is_a_filter() {
    let text = r#"{"version": "0.5.0", "architecture": "Linear", "config": {"receptive_field": 3, "bias": true},
                  "weights": [0.5, 0.25, -1.0, 0.125], "sample_rate": 44100}"#;
    let m = model(text);
    assert_eq!(m.sample_rate, 44_100.0);
    let mut net = Net::new(m);
    let x = [1.0f32, 0.0, 0.0, 0.0, 2.0];
    let mut y = [0.0f32; 5];
    net.process(&x, &mut y);
    assert_eq!(y, [0.625, 0.375, -0.875, 0.125, 1.125]);
}

#[test]
fn metadata_name_loudness_and_fallbacks() {
    let (text, _) = wavenet_file(&small_wavenet(), 3, 0.5, r#", "sample_rate": 44100, "metadata": {"name": "  Plexi crunch ", "loudness": -12.0, "gain": 6.5}"#);
    let m = nam::parse(&text, "file-stem").unwrap();
    assert_eq!(m.name, "Plexi crunch");
    assert_eq!(m.loudness, Some(-12.0));
    assert_eq!(m.gain, Some(6.5));
    assert!((m.normalisation() - 0.5012).abs() < 1e-3, "-12 dB brought to -18 dB");
    let (text, _) = wavenet_file(&small_wavenet(), 3, 0.5, r#", "metadata": {"name": null, "loudness": null}"#);
    let m = nam::parse(&text, "file-stem").unwrap();
    assert_eq!((m.name.as_str(), m.normalisation()), ("file-stem", 1.0));
}

#[test]
fn broken_files_are_refused() {
    let (good, w) = wavenet_file(&small_wavenet(), 4, 0.5, "");
    assert!(nam::parse(&good, "x").is_ok());
    // One weight too many, one too few.
    let more = good.replacen("\"weights\": [", "\"weights\": [0.0,", 1);
    assert!(nam::parse(&more, "x").unwrap_err().to_string().contains("mismatch"));
    let fewer = good.replacen(&format!("{:?},", w[0]), "", 1);
    assert!(nam::parse(&fewer, "x").is_err());
    assert!(nam::parse(&good.replace("\"WaveNet\"", "\"ConvNet\""), "x").is_err());
    assert!(nam::parse(&good.replace("\"Tanh\"", "\"Wobble\""), "x").is_err());
    assert!(nam::parse(&good.replace("\"head\": null", "\"head\": {}"), "x").is_err());
    assert!(nam::parse(&good.replacen("0.7]", "NaN]", 1), "x").is_err());
    assert!(nam::parse("{}", "x").is_err());
    assert!(nam::parse("not json", "x").is_err());
}

// ---- the effect ------------------------------------------------------------------

fn kiln(overrides: &[(usize, f32)]) -> Kiln {
    let mut p = sanitize_params(kind::KILN, &[]);
    for (i, v) in overrides {
        p[*i] = *v;
    }
    let mut k = Kiln::new(SR);
    for (i, v) in p.iter().enumerate().take(crate::fx::specs::PARAMS[kind::KILN as usize].len()) {
        k.set_param(i, *v);
    }
    k.reset();
    k
}

fn with_model(k: &mut Kiln, m: &Arc<NamModel>) {
    k.load(Some(Box::new(ModelRuntime::new(m.clone(), SR))), true, &mut |_| {});
}

fn run_kiln(k: &mut Kiln, x: &[f32]) -> Vec<f32> {
    run(k, x, x).0
}

#[test]
fn builtin_amp_is_bounded_and_silent_in_silence() {
    let silence = vec![0.0f32; 9600];
    let mut k = kiln(&[(p::GATE, -100.0)]);
    assert!(run_kiln(&mut k, &silence).iter().all(|v| *v == 0.0), "silence in, silence out");
    for drive in [0.0, 0.5, 1.0] {
        let mut k = kiln(&[(p::DRIVE, drive), (p::GATE, -100.0)]);
        let loud = noise(48_000, 4.0, 3);
        let y = run_kiln(&mut k, &loud);
        assert!(y.iter().all(|v| v.is_finite()));
        assert!(peak(&y) < 2.0, "drive {drive}: peak {}", peak(&y));
        // Back to silence: the tail dies away to nothing.
        let y = run_kiln(&mut k, &vec![0.0f32; 48_000]);
        assert!(peak(&y[38_400..]) < 1e-4, "tail {}", peak(&y[38_400..]));
    }
    // More drive, more distortion of a sine (relative to its level).
    let s = sine(220.0, 0.3, 24_000);
    let crest = |drive: f32| {
        let mut k = kiln(&[(p::DRIVE, drive), (p::GATE, -100.0)]);
        let y = run_kiln(&mut k, &s);
        peak(&y[12_000..]) / rms(&y[12_000..])
    };
    assert!(crest(1.0) < crest(0.0) - 0.15, "a driven sine squares up");
}

#[test]
fn gate_closes_on_quiet_input() {
    let quiet = noise(48_000, 0.001, 4);
    let mut open = kiln(&[(p::GATE, -100.0)]);
    let mut gated = kiln(&[(p::GATE, -40.0)]);
    let a = run_kiln(&mut open, &quiet);
    let b = run_kiln(&mut gated, &quiet);
    assert!(rms(&b[24_000..]) < rms(&a[24_000..]) * 0.01);
    let loud = sine(220.0, 0.3, 24_000);
    let c = run_kiln(&mut gated, &loud);
    assert!(rms(&c[12_000..]) > 0.01, "a loud note opens it");
}

#[test]
fn tone_stack_shapes_the_amp() {
    // Mix 0 → only the dry signal (aligned with the amp's latency).
    let s = sine(440.0, 0.3, 9600);
    let mut dry = kiln(&[(p::MIX, 0.0), (p::GATE, -100.0)]);
    let y = run_kiln(&mut dry, &s);
    for i in OS_LATENCY..9600 {
        assert!((y[i] - s[i - OS_LATENCY]).abs() < 1e-6);
    }
    // Treble up: a high tone gets louder than with a flat stack.
    let hi = sine(8_000.0, 0.05, 24_000);
    let level = |t: f32| {
        let mut k = kiln(&[(p::TREBLE, t), (p::DRIVE, 0.0), (p::GATE, -100.0)]);
        rms(&run_kiln(&mut k, &hi)[12_000..])
    };
    assert!(db(level(12.0)) > db(level(0.0)) + 6.0);
}

#[test]
fn no_nan_with_extreme_input() {
    let (wn, _) = wavenet_file(&gated_two_arrays(), 6, 0.5, "");
    let (ls, _) = lstm_file(1, 4, 7);
    let models = [None, Some(model(&wn)), Some(model(&ls))];
    let mut evil = noise(BLOCK * 40, 1e6, 9);
    for (i, v) in evil.iter_mut().enumerate() {
        match i % 97 {
            0 => *v = f32::NAN,
            1 => *v = f32::INFINITY,
            2 => *v = f32::NEG_INFINITY,
            3 => *v = f32::MAX,
            _ => {}
        }
    }
    for m in &models {
        let mut k = kiln(&[(p::INPUT, 24.0), (p::OUTPUT, 24.0), (p::BASS, 12.0), (p::TREBLE, 12.0), (p::GATE, -100.0)]);
        if let Some(m) = m {
            with_model(&mut k, m);
        }
        let y = run_kiln(&mut k, &evil);
        assert!(y.iter().all(|v| v.is_finite()), "{:?}", m.as_ref().map(|m| &m.architecture));
        // Normal audio afterwards still works.
        let y = run_kiln(&mut k, &test_signal(9600));
        assert!(y.iter().all(|v| v.is_finite()) && peak(&y) > 0.0);
    }
}

#[test]
fn switching_models_does_not_click() {
    let (a, _) = wavenet_file(&small_wavenet(), 11, 0.5, "");
    let (b, _) = wavenet_file(&gated_two_arrays(), 12, 0.6, "");
    let (ma, mb) = (model(&a), model(&b));
    let x = sine(220.0, 0.4, 48_000);
    let at = 96 * BLOCK;
    let opts = [(p::GATE, -100.0)];
    // What each model alone gives: a hard switch would jump between them.
    let alone = |m: &Arc<NamModel>| {
        let mut k = kiln(&opts);
        with_model(&mut k, m);
        run_kiln(&mut k, &x)
    };
    let (ya, yb) = (alone(&ma), alone(&mb));
    let step = |y: &[f32]| y.windows(2).map(|w| (w[1] - w[0]).abs()).fold(0.0f32, f32::max);
    let steady = step(&ya[4800..]).max(step(&yb[4800..]));
    let jump = (at - 8..at + 8).map(|i| (ya[i] - yb[i]).abs()).fold(0.0f32, f32::max);
    assert!(jump > 4.0 * steady, "the fixtures differ enough to click ({jump} vs {steady})");

    for (from, to) in [(Some(&ma), Some(&mb)), (Some(&ma), None), (None, Some(&mb))] {
        let mut k = kiln(&opts);
        if let Some(m) = from {
            with_model(&mut k, m);
        }
        let mut y = run_kiln(&mut k, &x[..at]);
        k.load(to.map(|m| Box::new(ModelRuntime::new(m.clone(), SR))), false, &mut |_| panic!("nothing is displaced"));
        assert!(k.awake() && k.busy());
        y.extend(run_kiln(&mut k, &x[at..]));
        let worst = step(&y[at - 4800..]);
        let settled = step(&y[at + 9600..]).max(step(&y[4800..at]));
        assert!(worst <= settled * 1.25 + 1e-3, "{:?} → {:?}: step {worst} vs {settled}", from.is_some(), to.is_some());
        // Afterwards the old model waits to be collected, once.
        assert!(!k.awake());
        let retired = std::iter::from_fn(|| k.take_retired()).count();
        assert_eq!(retired, usize::from(from.is_some()));
        assert!(!k.busy());
    }
}

#[test]
fn a_switch_while_stopped_is_immediate() {
    let (a, _) = wavenet_file(&small_wavenet(), 21, 0.5, "");
    let m = model(&a);
    let tap = Arc::new(FxTap::new(false));
    let p = sanitize_params(kind::KILN, &[]);
    let mut u = FxUnit::new(5, kind::KILN, &p, false, 1.0, SR, tap).unwrap();
    // Disabled: the unit stops (and resets) on its next block.
    let mut dry = [[0.0; BLOCK]; 2];
    let zeros = [0.0f32; BLOCK];
    let c = ctx(&zeros, &zeros, false);
    let (mut l, mut r) = (vec![0.1f32; BLOCK], vec![0.1f32; BLOCK]);
    u.process(&mut l, &mut r, &c, &mut dry);
    let mut freed = 0;
    assert!(u.load_kiln(Some(Box::new(ModelRuntime::new(m.clone(), SR))), &mut |_| freed += 1));
    assert!(u.load_kiln(Some(Box::new(ModelRuntime::new(m, SR))), &mut |_| freed += 1));
    assert_eq!(freed, 1, "the first model was swapped out at once");
    assert!(!u.kiln().unwrap().busy());
    // Not an amp modeler: the model comes straight back.
    let mut other = FxUnit::new(6, kind::EMBER, &sanitize_params(kind::EMBER, &[]), true, 1.0, SR, Arc::new(FxTap::new(false))).unwrap();
    let mut back = 0;
    assert!(!other.load_kiln(Some(Box::new(ModelRuntime::new(model(&a), SR))), &mut |_| back += 1));
    assert_eq!(back, 1);
}

#[test]
fn resampled_model_stays_aligned_with_the_dry_signal() {
    // An identity model trained at 44.1 kHz, played at 48 kHz: half dry,
    // half wet must add up to the input (delayed), not comb-filter.
    let text = r#"{"version": "0.5.4", "architecture": "Linear", "config": {"receptive_field": 1, "bias": false}, "weights": [1.0], "sample_rate": 44100}"#;
    let m = model(text);
    let rt = ModelRuntime::new(m.clone(), SR);
    assert!(rt.resampled() && rt.latency() > 0);
    let lat = rt.latency();
    let mut k = kiln(&[(p::MIX, 0.5), (p::GATE, -100.0)]);
    with_model(&mut k, &m);
    let x = sine(5_000.0, 0.3, 24_000);
    let y = run_kiln(&mut k, &x);
    let level = db(rms(&y[12_000..]) / rms(&x[12_000..]));
    assert!(level.abs() < 0.5, "level {level} dB");
    let err = (12_000..24_000).map(|i| (y[i] - x[i - lat]).abs()).fold(0.0f32, f32::max);
    assert!(err < 0.12, "error {err}");
}

#[test]
fn the_audio_path_does_not_allocate() {
    let (a, _) = wavenet_file(&gated_two_arrays(), 31, 0.5, "");
    let (b, _) = lstm_file(1, 4, 32);
    let resampled = r#"{"version": "0.5.4", "architecture": "Linear", "config": {"receptive_field": 4, "bias": true}, "weights": [0.5, 0.2, 0.1, 0.05, 0.0], "sample_rate": 44100}"#;
    let (ma, mb, mc) = (model(&a), model(&b), model(resampled));
    let tap = Arc::new(FxTap::new(false));
    let mut u = FxUnit::new(1, kind::KILN, &sanitize_params(kind::KILN, &[]), true, 1.0, SR, tap).unwrap();
    // Everything the audio thread receives is built beforehand.
    let mut incoming = vec![
        Some(Box::new(ModelRuntime::new(ma, SR))),
        Some(Box::new(ModelRuntime::new(mb, SR))),
        None,
        Some(Box::new(ModelRuntime::new(mc, SR))),
    ];
    let mut out: Vec<Box<ModelRuntime>> = Vec::with_capacity(16);
    let mut dry = [[0.0; BLOCK]; 2];
    let zeros = [0.0f32; BLOCK];
    let c = ctx(&zeros, &zeros, false);
    let src = test_signal(BLOCK);
    let (mut l, mut r) = (vec![0.0f32; BLOCK], vec![0.0f32; BLOCK]);
    let n = allocations(|| {
        for block in 0..400 {
            if block % 80 == 10 && !incoming.is_empty() {
                let next = incoming.remove(0);
                u.load_kiln(next, &mut |m| out.push(m));
            }
            u.set_param(p::DRIVE, (block % 7) as f32 / 7.0);
            u.set_param(p::BASS, (block % 5) as f32);
            l.copy_from_slice(&src);
            r.copy_from_slice(&src);
            u.process(&mut l, &mut r, &c, &mut dry);
            let k = u.kiln().unwrap();
            while let Some(m) = k.take_retired() {
                out.push(m);
            }
        }
    });
    assert_eq!(n, 0, "allocations on the audio path");
    assert!(allocations(|| drop(std::hint::black_box(vec![1u8; 10]))) >= 1, "the counter counts");
    assert_eq!(out.len(), 2, "every switched-out model came back");
    assert!(l.iter().all(|v| v.is_finite()));
}

#[test]
fn every_parameter_is_applied_and_stable() {
    assert_stable(kind::KILN);
    let p = sanitize_params(kind::KILN, &[]);
    assert_eq!(&p[..8], &[0.0, -80.0, 0.5, 0.0, 0.0, 0.0, 0.0, 1.0]);
    assert!(p[8..MAX_PARAMS].iter().all(|v| *v == 0.0));
}

// ---- the controller: models by effect id --------------------------------------

#[test]
fn models_wait_for_their_effect_and_reach_the_engine() {
    use crate::controller::{Controller, InsertWant, SlotWant};
    use crate::mixer::Route;
    use crate::song::NUM_INSERTS;

    let (a, _) = wavenet_file(&small_wavenet(), 41, 0.5, "");
    let (b, _) = wavenet_file(&small_wavenet(), 42, 0.5, "");
    let (ma, mb) = (model(&a), model(&b));
    let mut c = Controller::new();
    // Loaded before the effect exists, and before any engine runs.
    assert_eq!(c.kiln_attach(7, Some(ma.clone())), None);
    let mut want: Vec<InsertWant> = (0..NUM_INSERTS).map(|_| InsertWant::default()).collect();
    for w in want.iter_mut().skip(1) {
        w.routes = vec![Route { to: 0, level: 1.0, sidechain: false }];
    }
    want[2].slots[3] = Some(SlotWant { id: 7, kind: kind::KILN, enabled: true, mix: 1.0, params: vec![], plugin: None });
    c.sync_mixer(&want);
    let held = c.mixer.slots[2][3].as_ref().unwrap().model.clone().unwrap();
    assert!(Arc::ptr_eq(&held, &ma), "the new effect got the waiting model");
    // A new engine builds the effect with its model.
    let mut init = c.mixer.init(48_000);
    let (_, _, unit) = init.units.iter_mut().find(|(b, s, _)| (*b, *s) == (2, 3)).unwrap();
    assert!(Arc::ptr_eq(unit.kiln().unwrap().model().unwrap().model(), &ma));

    // With an engine running: a new model is built, sent and switched to;
    // the old one comes home through the garbage queue.
    let mut engine = c.attach(48_000);
    let sr = c.kiln_attach(7, Some(mb.clone())).expect("the engine has the effect");
    assert!(c.kiln_place(7, Some(&mb), Some(Box::new(ModelRuntime::new(mb.clone(), sr as f32))), sr));
    // A runtime built for a model that is no longer wanted is not sent.
    assert!(!c.kiln_place(7, Some(&ma), Some(Box::new(ModelRuntime::new(ma.clone(), sr as f32))), sr));
    let mut out = vec![0.0f32; BLOCK * 2];
    for _ in 0..20 {
        engine.process(&mut out, 2);
    }
    assert!(c.drain_garbage() >= 1, "the old model was handed back");
    // Clearing, and forgetting on a project change.
    assert_eq!(c.kiln_attach(7, None), Some(48_000));
    c.kiln_attach(7, Some(ma.clone()));
    c.forget_kiln_models();
    assert!(c.mixer.slots[2][3].as_ref().unwrap().model.is_none());
    want[2].slots[3] = None;
    c.sync_mixer(&want);
    want[2].slots[3] = Some(SlotWant { id: 7, kind: kind::KILN, enabled: true, mix: 1.0, params: vec![], plugin: None });
    c.sync_mixer(&want);
    assert!(c.mixer.slots[2][3].as_ref().unwrap().model.is_none(), "forgotten models do not come back");
}

// ---- speed (release build: cargo test --release kiln_speed -- --ignored --nocapture) ----

/// Windows puts window-less processes on the efficiency cores (power
/// throttling), which a real audio thread is not: switch that off for this
/// test process only, and run at high priority.
#[cfg(windows)]
fn full_speed() {
    use windows_sys::Win32::System::Threading::{
        GetCurrentProcess, GetCurrentThread, ProcessPowerThrottling, SetProcessInformation, SetThreadPriority, PROCESS_POWER_THROTTLING_CURRENT_VERSION,
        PROCESS_POWER_THROTTLING_EXECUTION_SPEED, PROCESS_POWER_THROTTLING_STATE, THREAD_PRIORITY_HIGHEST,
    };
    let state = PROCESS_POWER_THROTTLING_STATE {
        Version: PROCESS_POWER_THROTTLING_CURRENT_VERSION,
        ControlMask: PROCESS_POWER_THROTTLING_EXECUTION_SPEED,
        StateMask: 0,
    };
    // SAFETY: plain Win32 calls on this process and thread with a valid,
    // correctly sized structure.
    unsafe {
        SetProcessInformation(
            GetCurrentProcess(),
            ProcessPowerThrottling,
            &state as *const _ as *const std::ffi::c_void,
            std::mem::size_of::<PROCESS_POWER_THROTTLING_STATE>() as u32,
        );
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
    }
}

#[cfg(not(windows))]
fn full_speed() {}

#[test]
#[ignore]
fn kiln_speed() {
    use std::time::Instant;
    full_speed();
    let seconds = 10.0;
    let (wn, _) = wavenet_file(&standard_wavenet(), 51, 0.15, "");
    let (ls, _) = lstm_file(1, 24, 52);
    let x = test_signal((48_000.0 * seconds) as usize);
    let cases = [("WaveNet 16/8 x20", &wn, 48_000.0), ("WaveNet 16/8 x20, 44.1 kHz engine (resampled)", &wn, 44_100.0), ("LSTM 1x24", &ls, 48_000.0)];
    for (name, text, engine_sr) in cases {
        let m = model(text);
        for portable in [false, true] {
            let mut best = f32::MAX;
            let mut build = 0.0;
            for _ in 0..3 {
                let t0 = Instant::now();
                let mut rt = ModelRuntime::new(m.clone(), engine_sr);
                build = t0.elapsed().as_secs_f64() * 1000.0;
                if portable {
                    rt.force_portable();
                }
                let frames = (engine_sr * seconds) as usize;
                let mut y = vec![0.0f32; BLOCK];
                let t = Instant::now();
                for chunk in x[..frames].chunks(BLOCK) {
                    rt.process(chunk, &mut y[..chunk.len()]);
                }
                best = best.min(t.elapsed().as_secs_f32());
                assert!(y.iter().all(|v| v.is_finite()));
            }
            println!(
                "{name} [{}]: {} weights; best of 3: {seconds} s of audio in {best:.3} s = real-time factor {:.3} ({:.1}x faster than real time); build + warm-up {build:.1} ms",
                if portable { "portable" } else { "AVX2 if present" },
                m.weight_count,
                best / seconds,
                seconds / best,
            );
        }
    }
}
