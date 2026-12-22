//! Edner records 6 native audio engine.
//!
//! Real-time rule: code that runs inside the audio callback never allocates,
//! locks, performs I/O or logs. See CLAUDE.md at the repository root.

// The web build is made with nightly Rust (threads need it): the render
// thread waits on the worklet with wasm's own atomic wait.
#![cfg_attr(target_family = "wasm", feature(stdarch_wasm_atomic_wait))]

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
pub mod mir;
pub mod mixer;
pub mod plugins;
mod frb_generated;
pub mod recorder;
pub mod render;
pub mod sample;
pub mod song;
pub mod telemetry;
pub mod threads;
pub mod vfs;
#[cfg(target_family = "wasm")]
pub mod web;

/// Timeline resolution: ticks per quarter note.
pub const PPQ: u32 = 960;
