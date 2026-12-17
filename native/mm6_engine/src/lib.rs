//! Music Maker 6 native audio engine.
//!
//! Real-time rule: code that runs inside the audio callback never allocates,
//! locks, performs I/O or logs. See CLAUDE.md at the repository root.

pub mod analysis;
#[cfg(target_os = "android")]
mod android;
pub mod automation;
pub mod api;
pub mod controller;
pub mod device;
pub mod drumkit;
pub mod dsp;
pub mod engine;
pub mod export;
pub mod flac;
pub mod fx;
pub mod input;
pub mod instruments;
pub mod midi;
pub mod mixer;
pub mod plugins;
mod frb_generated;
pub mod recorder;
pub mod render;
pub mod sample;
pub mod song;
pub mod telemetry;

/// Timeline resolution: ticks per quarter note.
pub const PPQ: u32 = 960;
