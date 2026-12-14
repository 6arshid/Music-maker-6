//! Music Maker 6 native audio engine.
//!
//! Real-time rule: code that runs inside the audio callback never allocates,
//! locks, performs I/O or logs. See CLAUDE.md at the repository root.

pub mod api;
mod frb_generated;

/// Timeline resolution: ticks per quarter note.
pub const PPQ: u32 = 960;
