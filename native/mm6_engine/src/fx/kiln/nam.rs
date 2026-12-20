//! Reads amp model files (`.nam`, JSON): the public format of the
//! open-source amp modeling project (MIT), re-implemented here.
//!
//! A file holds `version`, `architecture`, `config`, a flat `weights`
//! array, an optional `sample_rate` and optional `metadata` (`name`,
//! `loudness`, `gain`, …). The weights are read in exactly the order the
//! reference implementation reads them; they are stored here already laid
//! out for the inference loops in `net.rs` (input-major matrices, so each
//! input value scales one contiguous row of outputs).
//!
//! Everything here runs off the audio thread.

use anyhow::{anyhow, bail, Context, Result};

use super::json::Json;

/// Rate models assume when the file does not say.
pub const DEFAULT_RATE: f64 = 48_000.0;
/// Loudness (dB) models are normalised to when the file knows its own.
pub const TARGET_LOUDNESS: f64 = -18.0;

// Sanity limits: a file beyond these is refused instead of allocating
// absurd buffers.
const MAX_WEIGHTS: usize = 64 << 20;
const MAX_CHANNELS: usize = 512;
const MAX_KERNEL: usize = 64;
const MAX_DILATION: usize = 1 << 16;
const MAX_LAYERS: usize = 512;
const MAX_HIDDEN: usize = 1024;
const MAX_LSTM_LAYERS: usize = 32;
const MAX_RECEPTIVE: usize = 1 << 18;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Activation {
    Tanh,
    /// The reference's cheap tanh approximation.
    FastTanh,
    HardTanh,
    Relu,
    /// Negative slope 0.01 (the PyTorch default).
    LeakyRelu,
    Sigmoid,
    Silu,
    HardSwish,
}

impl Activation {
    fn parse(name: &str) -> Result<Self> {
        Ok(match name {
            "Tanh" => Self::Tanh,
            "Fasttanh" => Self::FastTanh,
            "Hardtanh" => Self::HardTanh,
            "ReLU" => Self::Relu,
            "LeakyReLU" => Self::LeakyRelu,
            "Sigmoid" => Self::Sigmoid,
            "SiLU" | "Swish" => Self::Silu,
            "Hardswish" => Self::HardSwish,
            _ => bail!("unsupported activation '{name}'"),
        })
    }
}

/// One dilated layer of a WaveNet layer array.
#[derive(Debug, Clone)]
pub struct WaveLayer {
    pub dilation: usize,
    /// Dilated convolution, `[k][in channel][out]` with `out` = 2 × channels
    /// when gated, tap `k = kernel - 1` being the newest sample.
    pub conv_w: Vec<f32>,
    pub conv_b: Vec<f32>,
    /// Condition mix-in, `[condition channel][out]` (no bias).
    pub mixin_w: Vec<f32>,
    /// 1×1 output convolution, `[in][out]`, channels → channels.
    pub one_w: Vec<f32>,
    pub one_b: Vec<f32>,
}

#[derive(Debug, Clone)]
pub struct LayerArray {
    pub input_size: usize,
    pub condition_size: usize,
    pub head_size: usize,
    pub channels: usize,
    pub kernel_size: usize,
    pub activation: Activation,
    pub gated: bool,
    /// Input → channels, `[in][out]` (no bias).
    pub rechannel: Vec<f32>,
    pub layers: Vec<WaveLayer>,
    /// Channels → head size, `[in][out]`.
    pub head_w: Vec<f32>,
    /// Zeros when the file has no head bias.
    pub head_b: Vec<f32>,
}

impl LayerArray {
    /// Width of the convolution output (doubled when gated).
    pub fn z_channels(&self) -> usize {
        if self.gated {
            2 * self.channels
        } else {
            self.channels
        }
    }

    /// Past samples one layer needs.
    pub fn history(&self, layer: usize) -> usize {
        self.layers[layer].dilation * (self.kernel_size - 1)
    }

    pub fn receptive_field(&self) -> usize {
        (0..self.layers.len()).map(|i| self.history(i)).sum()
    }
}

#[derive(Debug, Clone)]
pub struct WaveNet {
    pub arrays: Vec<LayerArray>,
    pub head_scale: f32,
}

#[derive(Debug, Clone)]
pub struct LstmCell {
    pub input: usize,
    pub hidden: usize,
    /// Gates i, f, g, o: `[input + hidden][4 × hidden]` (input-major).
    pub w: Vec<f32>,
    pub b: Vec<f32>,
    /// Initial hidden and cell state.
    pub h0: Vec<f32>,
    pub c0: Vec<f32>,
}

#[derive(Debug, Clone)]
pub struct Lstm {
    pub cells: Vec<LstmCell>,
    pub head_w: Vec<f32>,
    pub head_b: f32,
}

#[derive(Debug, Clone)]
pub struct Linear {
    /// `weights[i]` scales the sample `i` frames ago.
    pub weights: Vec<f32>,
    /// The same, oldest sample first (for the inner loop).
    pub oldest_first: Vec<f32>,
    pub bias: f32,
}

#[derive(Debug, Clone)]
pub enum Net {
    Linear(Linear),
    Lstm(Lstm),
    WaveNet(WaveNet),
}

/// A model file, parsed. Shared (read-only) by every runtime that plays it.
#[derive(Debug, Clone)]
pub struct NamModel {
    pub name: String,
    pub architecture: String,
    pub version: String,
    /// The rate the model was trained at.
    pub sample_rate: f64,
    /// The model's output loudness (dB), when the file knows it.
    pub loudness: Option<f64>,
    /// The amp's gain setting during capture (informational).
    pub gain: Option<f64>,
    pub weight_count: usize,
    pub net: Net,
}

impl NamModel {
    /// Output gain that brings the model to the target loudness.
    pub fn normalisation(&self) -> f32 {
        match self.loudness {
            Some(l) if l.is_finite() => 10f64.powf((TARGET_LOUDNESS - l) / 20.0).clamp(1e-3, 1e3) as f32,
            _ => 1.0,
        }
    }

    /// Samples of silence the model is run over before it plays, so its
    /// state settles (as the reference does).
    pub fn prewarm_samples(&self) -> usize {
        match &self.net {
            Net::WaveNet(w) => 1 + w.arrays.iter().map(|a| a.receptive_field()).sum::<usize>(),
            Net::Lstm(_) => ((0.5 * self.sample_rate) as usize).max(1),
            Net::Linear(l) => l.weights.len(),
        }
    }
}

/// Parses a model file. `fallback_name` names it when its metadata does not.
pub fn parse(text: &str, fallback_name: &str) -> Result<NamModel> {
    let j = Json::parse(text).context("not a JSON model file")?;
    let architecture = j.get("architecture").and_then(Json::as_str).ok_or_else(|| anyhow!("the file names no architecture"))?.to_owned();
    let version = j.get("version").and_then(Json::as_str).unwrap_or("").to_owned();
    let config = j.get("config").ok_or_else(|| anyhow!("the file has no config"))?;
    let raw = j.get("weights").and_then(Json::as_array).ok_or_else(|| anyhow!("the file has no weights"))?;
    if raw.len() > MAX_WEIGHTS {
        bail!("the model is too large ({} weights)", raw.len());
    }
    let mut weights = Vec::with_capacity(raw.len());
    for (i, w) in raw.iter().enumerate() {
        match w.as_f64() {
            Some(v) if v.is_finite() => weights.push(v as f32),
            _ => bail!("weight {i} is not a finite number"),
        }
    }
    let sample_rate = match j.get("sample_rate").and_then(Json::as_f64) {
        Some(sr) if sr.is_finite() && sr > 0.0 => {
            if !(4_000.0..=768_000.0).contains(&sr) {
                bail!("unsupported sample rate {sr}");
            }
            sr
        }
        _ => DEFAULT_RATE,
    };
    let meta = j.get("metadata").filter(|m| !m.is_null());
    let num = |key: &str| meta.and_then(|m| m.get(key)).and_then(Json::as_f64).filter(|v| v.is_finite());
    let name = meta
        .and_then(|m| m.get("name"))
        .and_then(Json::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(fallback_name)
        .to_owned();
    let mut r = Weights { w: &weights, at: 0 };
    let net = match architecture.as_str() {
        "WaveNet" => Net::WaveNet(wavenet(config, &mut r)?),
        "LSTM" => Net::Lstm(lstm(config, &mut r)?),
        "Linear" => Net::Linear(linear(config, &mut r)?),
        other => bail!("unsupported model architecture '{other}'"),
    };
    if r.at != weights.len() {
        bail!("weight count mismatch: the file has {} weights, the model uses {}", weights.len(), r.at);
    }
    Ok(NamModel { name, architecture, version, sample_rate, loudness: num("loudness"), gain: num("gain"), weight_count: weights.len(), net })
}

/// Reads the flat weight array in order.
struct Weights<'a> {
    w: &'a [f32],
    at: usize,
}

impl Weights<'_> {
    fn next(&mut self) -> Result<f32> {
        let v = *self.w.get(self.at).ok_or_else(|| anyhow!("the file has too few weights ({})", self.w.len()))?;
        self.at += 1;
        Ok(v)
    }

    /// A dense `out × in` matrix stored row by row (output-major) in the
    /// file, returned input-major (`[in][out]`).
    fn matrix(&mut self, out: usize, inp: usize) -> Result<Vec<f32>> {
        let mut m = vec![0.0; out * inp];
        for o in 0..out {
            for i in 0..inp {
                m[i * out + o] = self.next()?;
            }
        }
        Ok(m)
    }

    fn vector(&mut self, n: usize) -> Result<Vec<f32>> {
        (0..n).map(|_| self.next()).collect()
    }
}

fn usize_of(c: &Json, key: &str, max: usize) -> Result<usize> {
    let v = c.get(key).and_then(Json::as_f64).ok_or_else(|| anyhow!("config.{key} is missing"))?;
    if v.fract() != 0.0 || v < 0.0 || v > max as f64 {
        bail!("config.{key} = {v} is out of range");
    }
    Ok(v as usize)
}

fn bool_of(c: &Json, key: &str) -> Result<bool> {
    c.get(key).and_then(Json::as_bool).ok_or_else(|| anyhow!("config.{key} is missing"))
}

fn wavenet(config: &Json, r: &mut Weights) -> Result<WaveNet> {
    if config.get("head").is_some_and(|h| !h.is_null()) {
        bail!("WaveNet models with a separate head are not supported");
    }
    let specs = config.get("layers").and_then(Json::as_array).ok_or_else(|| anyhow!("config.layers is missing"))?;
    if specs.is_empty() {
        bail!("the WaveNet has no layer arrays");
    }
    let mut arrays: Vec<LayerArray> = Vec::with_capacity(specs.len());
    let mut total_layers = 0;
    let mut receptive = 0;
    for (n, c) in specs.iter().enumerate() {
        let input_size = usize_of(c, "input_size", MAX_CHANNELS)?;
        let condition_size = usize_of(c, "condition_size", MAX_CHANNELS)?;
        let head_size = usize_of(c, "head_size", MAX_CHANNELS)?;
        let channels = usize_of(c, "channels", MAX_CHANNELS)?;
        let kernel_size = usize_of(c, "kernel_size", MAX_KERNEL)?;
        let activation = Activation::parse(c.get("activation").and_then(Json::as_str).ok_or_else(|| anyhow!("config.activation is missing"))?)?;
        let gated = bool_of(c, "gated")?;
        let head_bias = bool_of(c, "head_bias")?;
        let dilations: Vec<usize> = c
            .get("dilations")
            .and_then(Json::as_array)
            .ok_or_else(|| anyhow!("config.dilations is missing"))?
            .iter()
            .map(|d| match d.as_f64() {
                Some(v) if v.fract() == 0.0 && v >= 1.0 && v <= MAX_DILATION as f64 => Ok(v as usize),
                _ => Err(anyhow!("bad dilation in layer array {n}")),
            })
            .collect::<Result<_>>()?;
        if channels == 0 || kernel_size == 0 || head_size == 0 || input_size == 0 || dilations.is_empty() {
            bail!("layer array {n} has an empty dimension");
        }
        // The input is mono and the condition is the input itself.
        if condition_size != 1 {
            bail!("layer array {n}: condition size {condition_size} is not supported (mono models only)");
        }
        let expected_input = if n == 0 { 1 } else { arrays[n - 1].channels };
        if input_size != expected_input {
            bail!("layer array {n}: input size {input_size} does not match the previous array ({expected_input})");
        }
        if n > 0 && arrays[n - 1].head_size != channels {
            bail!("layer array {n}: {channels} channels do not match the previous head size ({})", arrays[n - 1].head_size);
        }
        total_layers += dilations.len();
        if total_layers > MAX_LAYERS {
            bail!("the WaveNet has too many layers");
        }
        let z = if gated { 2 * channels } else { channels };
        let rechannel = r.matrix(channels, input_size)?;
        let mut layers = Vec::with_capacity(dilations.len());
        for &dilation in &dilations {
            // Dilated convolution: for each output, each input, each tap.
            let mut conv_w = vec![0.0; kernel_size * channels * z];
            for o in 0..z {
                for i in 0..channels {
                    for k in 0..kernel_size {
                        conv_w[(k * channels + i) * z + o] = r.next()?;
                    }
                }
            }
            let conv_b = r.vector(z)?;
            let mixin_w = r.matrix(z, condition_size)?;
            let one_w = r.matrix(channels, channels)?;
            let one_b = r.vector(channels)?;
            layers.push(WaveLayer { dilation, conv_w, conv_b, mixin_w, one_w, one_b });
        }
        let head_w = r.matrix(head_size, channels)?;
        let head_b = if head_bias { r.vector(head_size)? } else { vec![0.0; head_size] };
        let a = LayerArray { input_size, condition_size, head_size, channels, kernel_size, activation, gated, rechannel, layers, head_w, head_b };
        receptive += a.receptive_field();
        if receptive > MAX_RECEPTIVE {
            bail!("the WaveNet's receptive field is too long");
        }
        arrays.push(a);
    }
    if arrays.last().is_some_and(|a| a.head_size != 1) {
        bail!("the last layer array must have head size 1 (mono output)");
    }
    let head_scale = r.next()?;
    Ok(WaveNet { arrays, head_scale })
}

fn lstm(config: &Json, r: &mut Weights) -> Result<Lstm> {
    let num_layers = usize_of(config, "num_layers", MAX_LSTM_LAYERS)?;
    let input_size = usize_of(config, "input_size", MAX_HIDDEN)?;
    let hidden = usize_of(config, "hidden_size", MAX_HIDDEN)?;
    if input_size != 1 {
        bail!("LSTM input size {input_size} is not supported (mono models only)");
    }
    if hidden == 0 {
        bail!("the LSTM has no hidden units");
    }
    let mut cells = Vec::with_capacity(num_layers);
    for n in 0..num_layers {
        let input = if n == 0 { input_size } else { hidden };
        let cols = input + hidden;
        let w = r.matrix(4 * hidden, cols)?;
        let b = r.vector(4 * hidden)?;
        let h0 = r.vector(hidden)?;
        let c0 = r.vector(hidden)?;
        cells.push(LstmCell { input, hidden, w, b, h0, c0 });
    }
    let head_w = r.vector(hidden)?;
    let head_b = r.next()?;
    Ok(Lstm { cells, head_w, head_b })
}

fn linear(config: &Json, r: &mut Weights) -> Result<Linear> {
    let rf = usize_of(config, "receptive_field", MAX_RECEPTIVE)?;
    let bias = bool_of(config, "bias")?;
    if rf == 0 {
        bail!("the linear model has no taps");
    }
    let weights = r.vector(rf)?;
    let bias = if bias { r.next()? } else { 0.0 };
    let oldest_first = weights.iter().rev().copied().collect();
    Ok(Linear { weights, oldest_first, bias })
}
