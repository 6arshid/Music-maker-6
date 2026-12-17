//! How a VST2 plugin is called: the structures and numbers both sides
//! agree on. Written by us from what is publicly known about the
//! interface. Nothing of Steinberg's old SDK, which is no longer given out,
//! is used here.

use std::ffi::c_void;

pub type Dispatcher = unsafe extern "C" fn(*mut Effect, i32, i32, isize, *mut c_void, f32) -> isize;
pub type Master = unsafe extern "C" fn(*mut Effect, i32, i32, isize, *mut c_void, f32) -> isize;
pub type Process = unsafe extern "C" fn(*mut Effect, *const *mut f32, *const *mut f32, i32);
pub type Entry = unsafe extern "C" fn(Master) -> *mut Effect;

pub const MAGIC: i32 = i32::from_be_bytes(*b"VstP");

#[repr(C)]
pub struct Effect {
    pub magic: i32,
    pub dispatcher: Option<Dispatcher>,
    /// Adds to the outputs instead of replacing them (the oldest plugins).
    pub accumulate: Option<Process>,
    pub set_parameter: Option<unsafe extern "C" fn(*mut Effect, i32, f32)>,
    pub get_parameter: Option<unsafe extern "C" fn(*mut Effect, i32) -> f32>,
    pub programs: i32,
    pub params: i32,
    pub inputs: i32,
    pub outputs: i32,
    pub flags: i32,
    /// Ours: the instance's `Shared`.
    pub host: *mut c_void,
    pub host2: *mut c_void,
    pub delay: i32,
    pub unused: [i32; 2],
    pub unused_ratio: f32,
    pub object: *mut c_void,
    pub user: *mut c_void,
    pub id: i32,
    pub version: i32,
    pub replace: Option<Process>,
    pub replace_double: Option<unsafe extern "C" fn(*mut Effect, *const *mut f64, *const *mut f64, i32)>,
    pub future: [u8; 56],
}

pub mod flag {
    pub const EDITOR: i32 = 1;
    pub const REPLACING: i32 = 1 << 4;
    pub const CHUNKS: i32 = 1 << 5;
    pub const SYNTH: i32 = 1 << 8;
}

/// What the host asks of the plugin.
pub mod op {
    pub const OPEN: i32 = 0;
    pub const CLOSE: i32 = 1;
    pub const PARAM_LABEL: i32 = 6;
    pub const PARAM_DISPLAY: i32 = 7;
    pub const PARAM_NAME: i32 = 8;
    pub const SET_SAMPLE_RATE: i32 = 10;
    pub const SET_BLOCK_SIZE: i32 = 11;
    pub const MAINS: i32 = 12;
    pub const EDIT_RECT: i32 = 13;
    pub const EDIT_OPEN: i32 = 14;
    pub const EDIT_CLOSE: i32 = 15;
    pub const EDIT_IDLE: i32 = 19;
    pub const GET_CHUNK: i32 = 23;
    pub const SET_CHUNK: i32 = 24;
    pub const EVENTS: i32 = 25;
    pub const PARAM_FROM_TEXT: i32 = 27;
    pub const CATEGORY: i32 = 35;
    pub const EFFECT_NAME: i32 = 45;
    pub const VENDOR: i32 = 47;
    pub const PRODUCT: i32 = 48;
    pub const VENDOR_VERSION: i32 = 49;
    pub const TAIL: i32 = 52;
    pub const SHELL_NEXT: i32 = 70;
    pub const START: i32 = 71;
    pub const STOP: i32 = 72;
}

/// What the plugin asks of the host.
pub mod master {
    pub const AUTOMATE: i32 = 0;
    pub const VERSION: i32 = 1;
    pub const CURRENT_ID: i32 = 2;
    pub const WANT_MIDI: i32 = 6;
    pub const GET_TIME: i32 = 7;
    pub const IO_CHANGED: i32 = 13;
    pub const SIZE_WINDOW: i32 = 15;
    pub const SAMPLE_RATE: i32 = 16;
    pub const BLOCK_SIZE: i32 = 17;
    pub const PROCESS_LEVEL: i32 = 23;
    pub const VENDOR: i32 = 32;
    pub const PRODUCT: i32 = 33;
    pub const VENDOR_VERSION: i32 = 34;
    pub const CAN_DO: i32 = 37;
    pub const LANGUAGE: i32 = 38;
    pub const UPDATE_DISPLAY: i32 = 42;
    pub const BEGIN_EDIT: i32 = 43;
    pub const END_EDIT: i32 = 44;
}

pub const CATEGORY_SYNTH: isize = 2;
pub const CATEGORY_SHELL: isize = 10;
pub const VST_2_4: isize = 2400;

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct TimeInfo {
    pub samples: f64,
    pub rate: f64,
    pub nanoseconds: f64,
    pub beats: f64,
    pub tempo: f64,
    pub bar_start: f64,
    pub cycle_start: f64,
    pub cycle_end: f64,
    pub numerator: i32,
    pub denominator: i32,
    pub smpte_offset: i32,
    pub smpte_rate: i32,
    pub to_next_clock: i32,
    pub flags: i32,
}

pub mod time {
    pub const CHANGED: i32 = 1;
    pub const PLAYING: i32 = 1 << 1;
    pub const BEATS: i32 = 1 << 9;
    pub const TEMPO: i32 = 1 << 10;
    pub const BARS: i32 = 1 << 11;
    pub const SIGNATURE: i32 = 1 << 13;
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct MidiEvent {
    /// 1 = MIDI.
    pub kind: i32,
    pub size: i32,
    pub frame: i32,
    pub flags: i32,
    pub length: i32,
    pub offset: i32,
    pub data: [u8; 4],
    pub detune: i8,
    pub off_velocity: u8,
    pub reserved: [u8; 2],
}

/// Events of one block: notes, a key each for "all off", and a bit more.
pub const MAX_EVENTS: usize = 256 + 128 + 2;

#[repr(C)]
pub struct EventList {
    pub count: i32,
    pub reserved: isize,
    pub events: [*mut MidiEvent; MAX_EVENTS],
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct Rect {
    pub top: i16,
    pub left: i16,
    pub bottom: i16,
    pub right: i16,
}
