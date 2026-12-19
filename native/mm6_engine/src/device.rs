//! Audio output device (cpal; WASAPI shared mode on Windows). In a browser
//! the page plays the sound and the engine renders into a ring for it
//! ([`browser`]).

use std::sync::{Arc, Mutex};

use cpal::traits::{DeviceTrait, HostTrait};
#[cfg(not(target_family = "wasm"))]
use cpal::traits::StreamTrait;
use cpal::SupportedBufferSize;
#[cfg(not(target_family = "wasm"))]
use cpal::{BufferSize, FromSample, SampleFormat, SizedSample, StreamConfig};

#[cfg(not(target_family = "wasm"))]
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
    #[cfg(not(target_family = "wasm"))]
    _stream: cpal::Stream,
    #[cfg(target_family = "wasm")]
    _render: browser::Render,
    pub info: OpenedInfo,
    pub error: Arc<Mutex<Option<String>>>,
}

pub(crate) fn describe(d: &cpal::Device) -> String {
    d.description().map(|x| x.name().to_owned()).unwrap_or_else(|_| "Audio device".to_owned())
}

pub(crate) fn id_string(d: &cpal::Device) -> String {
    d.id().map(|i| i.to_string()).unwrap_or_default()
}

#[cfg(not(target_family = "wasm"))]
pub fn list() -> Vec<DeviceInfo> {
    list_devices(false)
}

#[cfg(target_family = "wasm")]
pub use browser::{list, open};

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
#[cfg(not(target_family = "wasm"))]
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

#[cfg(not(target_family = "wasm"))]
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
#[cfg(not(target_family = "wasm"))]
fn playback_clock(info: &cpal::OutputCallbackInfo) -> (u64, f32) {
    let ts = info.timestamp();
    let at = u64::try_from(ts.playback.as_nanos()).unwrap_or(0);
    (at, ts.playback.saturating_duration_since(ts.callback).as_secs_f32())
}

/// Largest chunk converted per engine pass for integer-format devices.
#[cfg(not(target_family = "wasm"))]
const SCRATCH_FRAMES: usize = 8192;

#[cfg(not(target_family = "wasm"))]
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

#[cfg(target_family = "wasm")]
pub mod browser {
    //! The page's audio: one output, at the rate of the page's
    //! `AudioContext`. A render thread keeps the ring (`web.rs`) a little
    //! ahead of the worklet that plays it.

    use std::sync::atomic::Ordering;
    use std::sync::{Arc, Mutex};
    use std::time::Duration;

    use super::{DeviceInfo, OpenedInfo, Output};
    use crate::engine::Engine;
    use crate::web::{Ring, RATE, RING_CHANNELS, RING_FRAMES};

    pub const ID: &str = "browser";
    const NAME: &str = "Browser audio";
    /// Frames rendered at once (the size of one Web Audio render quantum).
    const QUANTUM: usize = 128;
    /// How far ahead of the worklet the ring is kept, unless asked otherwise
    /// (23 ms at 44.1 kHz).
    const DEFAULT_AHEAD: u32 = 1024;

    pub fn list() -> Vec<DeviceInfo> {
        vec![DeviceInfo {
            id: ID.to_owned(),
            name: NAME.to_owned(),
            is_default: true,
            default_sample_rate: RATE.load(Ordering::Relaxed),
            channels: RING_CHANNELS as u16,
            buffer_min: Some(256),
            buffer_max: Some(RING_FRAMES / 2),
        }]
    }

    /// Stops its render thread when dropped.
    pub struct Render {
        owner: i32,
    }

    impl Drop for Render {
        fn drop(&mut self) {
            let _ = Ring::get().head.owner.compare_exchange(self.owner, 0, Ordering::AcqRel, Ordering::Relaxed);
        }
    }

    pub fn open(_device_id: Option<&str>, buffer_size: Option<u32>, make_engine: impl FnOnce(u32) -> Engine) -> anyhow::Result<Output> {
        let sr = RATE.load(Ordering::Acquire);
        if sr == 0 {
            anyhow::bail!("the page has not started its audio yet");
        }
        let ahead = buffer_size.unwrap_or(DEFAULT_AHEAD).clamp(256, RING_FRAMES / 2);
        let engine = make_engine(sr);
        let ring = Ring::get();
        let owner = ring.claim();
        crate::threads::spawn("mm6-audio", move || render(engine, ring, owner, ahead as usize))?;
        Ok(Output {
            _render: Render { owner },
            info: OpenedInfo { id: ID.to_owned(), name: NAME.to_owned(), sample_rate: sr, channels: RING_CHANNELS as u16, buffer_size: Some(ahead) },
            error: Arc::new(Mutex::new(None)),
        })
    }

    fn render(mut engine: Engine, ring: &'static Ring, owner: i32, ahead: usize) {
        // The thread before this one finishes its last quantum first.
        while ring.busy.swap(1, Ordering::AcqRel) == 1 {
            if ring.head.owner.load(Ordering::Acquire) != owner {
                return;
            }
            std::thread::sleep(Duration::from_millis(1));
        }
        let sr = engine.sample_rate().max(1) as f32;
        let latency = ahead as f32 / sr;
        let mut block = vec![0.0f32; QUANTUM * RING_CHANNELS as usize];
        while ring.head.owner.load(Ordering::Acquire) == owner {
            if ring.filled() as usize + QUANTUM <= ahead {
                engine.process_at(&mut block, RING_CHANNELS as usize, 0, latency);
                ring.push(&block);
            } else {
                // Woken by the worklet; the timeout notices a new owner.
                ring.wait_for_room(Duration::from_millis(10));
            }
        }
        ring.busy.store(0, Ordering::Release);
    }
}
