//! Audio output device (cpal; WASAPI shared mode on Windows).

use std::sync::{Arc, Mutex};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{BufferSize, FromSample, SampleFormat, SizedSample, StreamConfig, SupportedBufferSize};

use crate::engine::Engine;

#[derive(Clone, Debug, PartialEq)]
pub struct DeviceInfo {
    pub id: String,
    pub name: String,
    pub is_default: bool,
    pub default_sample_rate: u32,
    pub channels: u16,
    pub buffer_min: Option<u32>,
    pub buffer_max: Option<u32>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct OpenedInfo {
    pub id: String,
    pub name: String,
    pub sample_rate: u32,
    pub channels: u16,
    /// Requested fixed buffer size (None = device default).
    pub buffer_size: Option<u32>,
}

pub struct Output {
    _stream: cpal::Stream,
    pub info: OpenedInfo,
    pub error: Arc<Mutex<Option<String>>>,
}

pub(crate) fn describe(d: &cpal::Device) -> String {
    d.description().map(|x| x.name().to_owned()).unwrap_or_else(|_| "Audio device".to_owned())
}

pub(crate) fn id_string(d: &cpal::Device) -> String {
    d.id().map(|i| i.to_string()).unwrap_or_default()
}

pub fn list() -> Vec<DeviceInfo> {
    list_devices(false)
}

/// Input (capture) devices.
pub fn list_inputs() -> Vec<DeviceInfo> {
    list_devices(true)
}

fn list_devices(input: bool) -> Vec<DeviceInfo> {
    let host = cpal::default_host();
    let default = if input { host.default_input_device() } else { host.default_output_device() };
    let default_id = default.map(|d| id_string(&d));
    let devices = if input { host.input_devices() } else { host.output_devices() };
    let Ok(devices) = devices else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for d in devices {
        let cfg = if input { d.default_input_config() } else { d.default_output_config() };
        let Ok(cfg) = cfg else {
            continue;
        };
        let id = id_string(&d);
        let (buffer_min, buffer_max) = match cfg.buffer_size() {
            SupportedBufferSize::Range { min, max } => (Some(*min), Some(*max)),
            SupportedBufferSize::Unknown => (None, None),
        };
        out.push(DeviceInfo {
            is_default: default_id.as_deref() == Some(id.as_str()),
            name: describe(&d),
            id,
            default_sample_rate: cfg.sample_rate(),
            channels: cfg.channels(),
            buffer_min,
            buffer_max,
        });
    }
    out
}

/// Opens `device_id` (or the default output), builds the engine for the
/// device's sample rate with `make_engine`, and starts the stream.
pub fn open(
    device_id: Option<&str>,
    buffer_size: Option<u32>,
    make_engine: impl FnOnce(u32) -> Engine,
) -> anyhow::Result<Output> {
    let host = cpal::default_host();
    let device = match device_id {
        Some(id) if !id.is_empty() => {
            let parsed: cpal::DeviceId = id.parse().map_err(|_| anyhow::anyhow!("invalid device id"))?;
            host.device_by_id(&parsed).ok_or_else(|| anyhow::anyhow!("audio device not found"))?
        }
        _ => host.default_output_device().ok_or_else(|| anyhow::anyhow!("no audio output device"))?,
    };
    let supported = device.default_output_config()?;
    let format = supported.sample_format();
    let mut config: StreamConfig = supported.config();
    let fixed = match (buffer_size, supported.buffer_size()) {
        (Some(n), SupportedBufferSize::Range { min, max }) => Some(n.clamp(*min, *max)),
        (Some(n), SupportedBufferSize::Unknown) => Some(n),
        (None, _) => None,
    };
    config.buffer_size = fixed.map_or(BufferSize::Default, BufferSize::Fixed);

    let engine = make_engine(config.sample_rate);
    let error = Arc::new(Mutex::new(None));
    let stream = match format {
        SampleFormat::F32 => build_f32(&device, &config, engine, error.clone())?,
        SampleFormat::I16 => build::<i16>(&device, &config, engine, error.clone())?,
        SampleFormat::I32 => build::<i32>(&device, &config, engine, error.clone())?,
        SampleFormat::U16 => build::<u16>(&device, &config, engine, error.clone())?,
        other => anyhow::bail!("unsupported sample format {other:?}"),
    };
    stream.play()?;
    Ok(Output {
        _stream: stream,
        info: OpenedInfo {
            id: id_string(&device),
            name: describe(&device),
            sample_rate: config.sample_rate,
            channels: config.channels,
            buffer_size: fixed,
        },
        error,
    })
}

pub(crate) fn error_slot(error: Arc<Mutex<Option<String>>>) -> impl FnMut(cpal::Error) + Send + 'static {
    move |e: cpal::Error| {
        // Error callback runs off the audio path; locking here is fine.
        if let Ok(mut slot) = error.lock() {
            *slot = Some(e.to_string());
        }
    }
}

fn build_f32(
    device: &cpal::Device,
    config: &StreamConfig,
    mut engine: Engine,
    error: Arc<Mutex<Option<String>>>,
) -> anyhow::Result<cpal::Stream> {
    let channels = config.channels as usize;
    Ok(device.build_output_stream::<f32, _, _>(
        *config,
        move |data: &mut [f32], info: &cpal::OutputCallbackInfo| {
            let (at, latency) = playback_clock(info);
            engine.process_at(data, channels, at, latency)
        },
        error_slot(error),
        None,
    )?)
}

/// When the first frame of this callback reaches the speaker (stream clock
/// nanoseconds) and how far ahead of the callback that is (seconds).
fn playback_clock(info: &cpal::OutputCallbackInfo) -> (u64, f32) {
    let ts = info.timestamp();
    let at = u64::try_from(ts.playback.as_nanos()).unwrap_or(0);
    (at, ts.playback.saturating_duration_since(ts.callback).as_secs_f32())
}

/// Largest chunk converted per engine pass for integer-format devices.
const SCRATCH_FRAMES: usize = 8192;

fn build<T>(
    device: &cpal::Device,
    config: &StreamConfig,
    mut engine: Engine,
    error: Arc<Mutex<Option<String>>>,
) -> anyhow::Result<cpal::Stream>
where
    T: SizedSample + FromSample<f32> + Send + 'static,
{
    let channels = config.channels as usize;
    let err_fn = error_slot(error);
    let mut scratch = vec![0.0f32; SCRATCH_FRAMES * channels.max(1)];
    let stream = device.build_output_stream::<T, _, _>(
        *config,
        move |data: &mut [T], info: &cpal::OutputCallbackInfo| {
            let (mut at, latency) = playback_clock(info);
            for chunk in data.chunks_mut(scratch.len()) {
                let buf = &mut scratch[..chunk.len()];
                engine.process_at(buf, channels, at, latency);
                if at != 0 && channels > 0 {
                    at += (chunk.len() / channels) as u64 * 1_000_000_000 / engine.sample_rate().max(1) as u64;
                }
                for (o, &s) in chunk.iter_mut().zip(buf.iter()) {
                    *o = T::from_sample(s.clamp(-1.0, 1.0));
                }
            }
        },
        err_fn,
        None,
    )?;
    Ok(stream)
}
