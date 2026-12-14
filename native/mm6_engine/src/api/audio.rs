//! Audio device control and telemetry.

use crate::controller;
use crate::device;
use crate::frb_generated::StreamSink;
use crate::song::NUM_INSERTS;

#[derive(Debug, Clone)]
pub struct AudioDevice {
    pub id: String,
    pub name: String,
    pub is_default: bool,
    pub default_sample_rate: u32,
    pub channels: u16,
    pub buffer_min: Option<u32>,
    pub buffer_max: Option<u32>,
}

#[derive(Debug, Clone)]
pub struct AudioStatus {
    pub running: bool,
    pub device_id: Option<String>,
    pub device_name: Option<String>,
    pub sample_rate: u32,
    pub channels: u16,
    /// Fixed buffer size in frames, None when the device default is used.
    pub buffer_size: Option<u32>,
    pub error: Option<String>,
}

/// One ~60 Hz telemetry frame.
#[derive(Debug, Clone)]
pub struct TelemetryFrame {
    pub position_ticks: f64,
    pub playing: bool,
    pub count_in: bool,
    /// Audio callback time ÷ buffer duration (1.0 = overload).
    pub cpu_load: f32,
    pub voices: u32,
    /// `[peak_l, peak_r, rms_l, rms_r]` per bus; bus 0 is the master.
    pub meters: Vec<f32>,
    pub device_error: Option<String>,
}

pub fn audio_devices() -> Vec<AudioDevice> {
    device::list()
        .into_iter()
        .map(|d| AudioDevice {
            id: d.id,
            name: d.name,
            is_default: d.is_default,
            default_sample_rate: d.default_sample_rate,
            channels: d.channels,
            buffer_min: d.buffer_min,
            buffer_max: d.buffer_max,
        })
        .collect()
}

fn status(c: &controller::Controller) -> AudioStatus {
    match c.output_info() {
        Some(i) => AudioStatus {
            running: true,
            device_id: Some(i.id),
            device_name: Some(i.name),
            sample_rate: i.sample_rate,
            channels: i.channels,
            buffer_size: i.buffer_size,
            error: c.last_error(),
        },
        None => AudioStatus {
            running: false,
            device_id: None,
            device_name: None,
            sample_rate: 0,
            channels: 0,
            buffer_size: None,
            error: c.last_error(),
        },
    }
}

/// Opens the device (None = system default) and starts the engine. The
/// project and transport state survive a restart.
pub fn audio_start(device_id: Option<String>, buffer_size: Option<u32>) -> AudioStatus {
    let mut c = controller::lock();
    let _ = c.start(device_id.as_deref(), buffer_size);
    status(&c)
}

pub fn audio_stop() -> AudioStatus {
    let mut c = controller::lock();
    c.stop_device();
    status(&c)
}

#[flutter_rust_bridge::frb(sync)]
pub fn audio_status() -> AudioStatus {
    status(&controller::lock())
}

#[flutter_rust_bridge::frb(sync)]
pub fn meter_bus_count() -> u32 {
    NUM_INSERTS as u32
}

/// Streams telemetry at ~60 Hz until the Dart side cancels.
pub fn telemetry_stream(sink: StreamSink<TelemetryFrame>) {
    // Make sure the controller (and its housekeeping thread) exists.
    drop(controller::lock());
    controller::set_telemetry_sink(Box::new(move |s| {
        sink.add(TelemetryFrame {
            position_ticks: s.position,
            playing: s.playing,
            count_in: s.count_in,
            cpu_load: s.cpu,
            voices: s.voices,
            meters: s.meters.clone(),
            device_error: s.device_error.clone(),
        })
        .is_ok()
    }));
}
