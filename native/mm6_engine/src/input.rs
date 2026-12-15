//! Audio input device (cpal; WASAPI shared mode on Windows).
//!
//! The capture callback converts its samples to f32 and pushes them into a
//! lock-free ring that the engine reads once per block, together with a
//! stamp per callback (when its first frame was captured), from which the
//! engine measures the round-trip latency. Opening an input also starts
//! the recorder thread that writes what the engine captures.

use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{FromSample, Sample, SampleFormat, SizedSample, StreamConfig};
use rtrb::{Consumer, Producer, RingBuffer};

use crate::device::{self, describe, error_slot, id_string, OpenedInfo};
use crate::recorder::{self, CaptureEvent, RecorderShared, CAPTURE_RING_SECONDS, EVENT_CAPACITY, MAX_CAP_CH};

/// Input channels the engine reads (more are ignored).
pub const MAX_IN_CH: usize = 16;
/// Seconds of input the ring holds before the callback drops frames (the
/// engine normally keeps it a few milliseconds full).
const RING_SECONDS: usize = 1;
const STAMP_CAPACITY: usize = 64;

/// Input frame `frame` (counted over everything pushed into the ring) was
/// captured at `nanos` on the stream clock.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Stamp {
    pub frame: u64,
    pub nanos: u64,
}

/// Counters the capture callback updates.
#[derive(Default)]
pub struct InputShared {
    /// Largest callback seen, in input frames.
    pub period: AtomicU32,
    /// Frames dropped because the ring was full.
    pub overruns: AtomicU64,
}

/// The engine's side of an open input.
pub struct InputPort {
    pub rx: Consumer<f32>,
    pub stamps: Consumer<Stamp>,
    /// Samples per frame in `rx`.
    pub channels: usize,
    pub sample_rate: u32,
    pub shared: Arc<InputShared>,
    /// What the engine captures, to the recorder thread.
    pub cap_data: Producer<f32>,
    pub cap_events: Producer<CaptureEvent>,
}

impl InputPort {
    /// A port fed by hand (tests and offline checks): returns the producer
    /// side of the input ring and of the stamps, and the recorder's rings.
    #[allow(clippy::type_complexity)]
    pub fn manual(
        channels: usize,
        sample_rate: u32,
        out_rate: u32,
    ) -> (Box<InputPort>, Producer<f32>, Producer<Stamp>, Consumer<f32>, Consumer<CaptureEvent>) {
        let (tx, rx) = RingBuffer::new(sample_rate as usize * RING_SECONDS * channels.max(1));
        let (stx, stamps) = RingBuffer::new(STAMP_CAPACITY);
        let cap_ch = channels.clamp(1, MAX_CAP_CH);
        let (cap_data, cdc) = RingBuffer::new(out_rate as usize * CAPTURE_RING_SECONDS * cap_ch);
        let (cap_events, cec) = RingBuffer::new(EVENT_CAPACITY);
        let port = Box::new(InputPort {
            rx,
            stamps,
            channels: channels.max(1),
            sample_rate,
            shared: Arc::new(InputShared::default()),
            cap_data,
            cap_events,
        });
        (port, tx, stx, cdc, cec)
    }
}

/// An open input stream (control side).
pub struct Input {
    _stream: cpal::Stream,
    pub info: OpenedInfo,
    pub error: Arc<Mutex<Option<String>>>,
    pub shared: Arc<InputShared>,
}

pub fn list() -> Vec<device::DeviceInfo> {
    device::list_inputs()
}

/// Opens `device_id` (or the default input) at its own format, starts the
/// recorder thread for `out_rate` (the engine rate captures are written
/// at) and returns the stream with the engine's port.
pub fn open(
    device_id: Option<&str>,
    out_rate: u32,
    recorder: Arc<RecorderShared>,
) -> anyhow::Result<(Input, Box<InputPort>)> {
    let host = cpal::default_host();
    let device = match device_id {
        Some(id) if !id.is_empty() => {
            let parsed: cpal::DeviceId = id.parse().map_err(|_| anyhow::anyhow!("invalid device id"))?;
            host.device_by_id(&parsed).ok_or_else(|| anyhow::anyhow!("input device not found"))?
        }
        _ => host.default_input_device().ok_or_else(|| anyhow::anyhow!("no audio input device"))?,
    };
    let supported = device.default_input_config()?;
    let format = supported.sample_format();
    let config: StreamConfig = supported.config();
    let channels = config.channels.max(1) as usize;

    let (tx, rx) = RingBuffer::new(config.sample_rate as usize * RING_SECONDS * channels);
    let (stx, stamps) = RingBuffer::new(STAMP_CAPACITY);
    let cap_ch = channels.min(MAX_CAP_CH);
    let (cap_data, data_rx) = RingBuffer::new(out_rate as usize * CAPTURE_RING_SECONDS * cap_ch);
    let (cap_events, events_rx) = RingBuffer::new(EVENT_CAPACITY);
    let shared = Arc::new(InputShared::default());
    let error = Arc::new(Mutex::new(None));

    let feed = Feed { tx, stamps: stx, shared: shared.clone(), channels, pushed: 0 };
    let stream = match format {
        SampleFormat::F32 => build::<f32>(&device, &config, feed, error.clone())?,
        SampleFormat::I16 => build::<i16>(&device, &config, feed, error.clone())?,
        SampleFormat::I32 => build::<i32>(&device, &config, feed, error.clone())?,
        SampleFormat::U16 => build::<u16>(&device, &config, feed, error.clone())?,
        SampleFormat::U8 => build::<u8>(&device, &config, feed, error.clone())?,
        other => anyhow::bail!("unsupported input sample format {other:?}"),
    };
    stream.play()?;
    recorder::spawn_writer(data_rx, events_rx, recorder);
    let port = Box::new(InputPort {
        rx,
        stamps,
        channels,
        sample_rate: config.sample_rate,
        shared: shared.clone(),
        cap_data,
        cap_events,
    });
    let input = Input {
        _stream: stream,
        info: OpenedInfo {
            id: id_string(&device),
            name: describe(&device),
            sample_rate: config.sample_rate,
            channels: config.channels,
            buffer_size: None,
        },
        error,
        shared,
    };
    Ok((input, port))
}

/// The capture callback's state.
struct Feed {
    tx: Producer<f32>,
    stamps: Producer<Stamp>,
    shared: Arc<InputShared>,
    channels: usize,
    /// Frames pushed so far (the stamp frame counter).
    pushed: u64,
}

impl Feed {
    /// Real-time: no allocation, no locks.
    fn push<T>(&mut self, data: &[T], captured_nanos: u64)
    where
        T: Sample,
        f32: FromSample<T>,
    {
        let ch = self.channels;
        let frames = data.len() / ch;
        self.shared.period.fetch_max(frames as u32, Ordering::Relaxed);
        let n = frames.min(self.tx.slots() / ch);
        if n < frames {
            self.shared.overruns.fetch_add((frames - n) as u64, Ordering::Relaxed);
        }
        if n == 0 {
            return;
        }
        let _ = self.stamps.push(Stamp { frame: self.pushed, nanos: captured_nanos });
        if let Ok(chunk) = self.tx.write_chunk_uninit(n * ch) {
            chunk.fill_from_iter(data[..n * ch].iter().map(|&s| f32::from_sample(s)));
        }
        self.pushed += n as u64;
    }
}

fn build<T>(
    device: &cpal::Device,
    config: &StreamConfig,
    mut feed: Feed,
    error: Arc<Mutex<Option<String>>>,
) -> anyhow::Result<cpal::Stream>
where
    T: SizedSample + Send + 'static,
    f32: FromSample<T>,
{
    Ok(device.build_input_stream::<T, _, _>(
        *config,
        move |data: &[T], info: &cpal::InputCallbackInfo| {
            let nanos = u64::try_from(info.timestamp().capture.as_nanos()).unwrap_or(0);
            feed.push(data, nanos);
        },
        error_slot(error),
        None,
    )?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn feed_converts_stamps_and_counts_overruns() {
        let (tx, mut rx) = RingBuffer::new(6);
        let (stx, mut stamps) = RingBuffer::new(4);
        let shared = Arc::new(InputShared::default());
        let mut f = Feed { tx, stamps: stx, shared: shared.clone(), channels: 2, pushed: 0 };
        f.push(&[i16::MAX, 0, i16::MIN, 0], 1_000);
        assert_eq!(rx.slots(), 4);
        assert!((rx.pop().unwrap() - 1.0).abs() < 1e-3);
        assert_eq!(rx.pop().unwrap(), 0.0);
        assert_eq!(rx.pop().unwrap(), -1.0);
        assert_eq!(rx.pop().unwrap(), 0.0);
        assert_eq!(stamps.pop().unwrap(), Stamp { frame: 0, nanos: 1_000 });
        // Three frames into room for three: all fit; the next one is lost.
        f.push(&[0.5f32, 0.5, 0.5, 0.5, 0.5, 0.5], 2_000);
        f.push(&[0.25f32, 0.25], 3_000);
        assert_eq!(stamps.pop().unwrap(), Stamp { frame: 2, nanos: 2_000 });
        assert!(stamps.pop().is_err(), "nothing pushed, no stamp");
        assert_eq!(shared.overruns.load(Ordering::Relaxed), 1);
        assert_eq!(shared.period.load(Ordering::Relaxed), 3);
    }
}
