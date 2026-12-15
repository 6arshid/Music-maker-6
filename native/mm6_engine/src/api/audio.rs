//! Audio device control and telemetry.

use crate::controller;
use crate::device;
use crate::engine::InputRoute;
use crate::input;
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
    /// Audio recording is capturing for the timeline.
    pub recording: bool,
    /// Measured round trip (output → speaker → input) and output latency,
    /// seconds; negative = unknown.
    pub input_latency: f32,
    pub output_latency: f32,
    /// Peak per input channel since the last frame.
    pub input_peaks: Vec<f32>,
    /// Finished recordings waiting for [`recorder_take`].
    pub takes_ready: u32,
    /// Browser preview position, 0–1; negative when nothing previews.
    pub preview_position: f64,
}

#[derive(Debug, Clone)]
pub struct AudioInputStatus {
    pub open: bool,
    pub device_id: Option<String>,
    pub device_name: Option<String>,
    pub sample_rate: u32,
    pub channels: u16,
    pub error: Option<String>,
}

#[derive(Debug, Clone)]
pub struct RecordedFileInfo {
    /// Mixer insert the file was recorded for.
    pub insert: u32,
    pub path: String,
    pub channels: u16,
}

/// A part of a recording that belongs on the timeline: stream frame
/// `frame_start` was played at tick `tick_start`, and so on.
#[derive(Debug, Clone)]
pub struct RecordedRegion {
    pub frame_start: f64,
    pub tick_start: f64,
    pub frame_end: f64,
    pub tick_end: f64,
}

/// One finished capture: a file per armed insert, and the regions that
/// become clips.
#[derive(Debug, Clone)]
pub struct RecordedTake {
    pub files: Vec<RecordedFileInfo>,
    pub regions: Vec<RecordedRegion>,
    pub sample_rate: u32,
    /// Stream length in frames.
    pub frames: f64,
    /// Measured round trip in seconds; negative = unknown.
    pub latency: f32,
    /// Frames lost to a full buffer (written as silence).
    pub lost_frames: u32,
    pub error: Option<String>,
}

pub fn audio_devices() -> Vec<AudioDevice> {
    device::list().into_iter().map(device_dto).collect()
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
            recording: s.recording,
            input_latency: s.input_latency,
            output_latency: s.output_latency,
            input_peaks: s.input_peaks.clone(),
            takes_ready: s.takes_ready,
            preview_position: s.preview,
        })
        .is_ok()
    }));
}

fn device_dto(d: device::DeviceInfo) -> AudioDevice {
    AudioDevice {
        id: d.id,
        name: d.name,
        is_default: d.is_default,
        default_sample_rate: d.default_sample_rate,
        channels: d.channels,
        buffer_min: d.buffer_min,
        buffer_max: d.buffer_max,
    }
}

/// Capture devices.
pub fn audio_input_devices() -> Vec<AudioDevice> {
    input::list().into_iter().map(device_dto).collect()
}

fn input_status(c: &controller::Controller) -> AudioInputStatus {
    match c.input_info() {
        Some(i) => AudioInputStatus {
            open: true,
            device_id: Some(i.id),
            device_name: Some(i.name),
            sample_rate: i.sample_rate,
            channels: i.channels,
            error: c.input_error(),
        },
        None => AudioInputStatus {
            open: false,
            device_id: c.input_wanted().filter(|s| !s.is_empty()).map(str::to_owned),
            device_name: None,
            sample_rate: 0,
            channels: 0,
            error: c.input_error(),
        },
    }
}

/// Opens an input device (None = system default). Needs the output
/// running; asked while it is not, the input opens when it starts.
pub fn audio_input_open(device_id: Option<String>) -> AudioInputStatus {
    let mut c = controller::lock();
    let _ = c.open_input(device_id.as_deref());
    input_status(&c)
}

pub fn audio_input_close() -> AudioInputStatus {
    let mut c = controller::lock();
    c.close_input();
    input_status(&c)
}

#[flutter_rust_bridge::frb(sync)]
pub fn audio_input_status() -> AudioInputStatus {
    input_status(&controller::lock())
}

/// The input of a mixer insert: device channels `left` (negative = none)
/// and `right` (negative = mono), monitoring and record arm.
#[flutter_rust_bridge::frb(sync)]
pub fn audio_set_insert_input(index: u32, left: i32, right: i32, monitor: bool, arm: bool) {
    let ch = |v: i32| v.clamp(-1, i16::MAX as i32) as i16;
    let route = InputRoute { left: ch(left), right: ch(right), monitor, arm };
    controller::lock().set_insert_input(index as usize, route);
}

/// Audio recording on / off (with the transport's record switch) and the
/// punch range in ticks (both None = record wherever playback runs).
#[flutter_rust_bridge::frb(sync)]
pub fn audio_set_capture(audio: bool, punch_start: Option<f64>, punch_end: Option<f64>) {
    let punch = punch_start.zip(punch_end);
    controller::lock().set_capture(audio, punch);
}

/// Where takes go and how their files are named.
#[flutter_rust_bridge::frb(sync)]
pub fn recorder_configure(folder: String, prefix: String) {
    controller::lock().configure_recorder(&folder, &prefix);
}

/// Every recording finished since the last call.
#[flutter_rust_bridge::frb(sync)]
pub fn recorder_take() -> Vec<RecordedTake> {
    let done = controller::lock().recorder.take_finished();
    done.into_iter()
        .map(|s| RecordedTake {
            files: s
                .files
                .into_iter()
                .map(|f| RecordedFileInfo { insert: f.insert, path: f.path, channels: f.channels })
                .collect(),
            regions: s
                .regions
                .into_iter()
                .map(|r| RecordedRegion {
                    frame_start: r.frame_start,
                    tick_start: r.tick_start,
                    frame_end: r.frame_end,
                    tick_end: r.tick_end,
                })
                .collect(),
            sample_rate: s.sample_rate,
            frames: s.frames as f64,
            latency: s.latency,
            lost_frames: s.lost_frames.min(u32::MAX as u64) as u32,
            error: s.error,
        })
        .collect()
}
