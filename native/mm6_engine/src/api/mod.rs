//! Public surface exposed to Dart through flutter_rust_bridge.
//! Keep this module thin: it only translates between Dart and the engine.
pub mod analysis;
pub mod audio;
pub mod engine;
pub mod export;
pub mod fx_models;
pub mod instruments;
pub mod midi;
pub mod mixer;
pub mod plugins;
pub mod project;
pub mod samples;
pub mod transport;
pub mod web;
