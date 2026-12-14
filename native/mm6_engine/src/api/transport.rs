//! Transport commands. All are cheap and synchronous.

use crate::controller;

#[flutter_rust_bridge::frb(sync)]
pub fn transport_play() {
    controller::lock().play();
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_pause() {
    controller::lock().pause();
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_stop() {
    controller::lock().stop();
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_position(ticks: f64) {
    controller::lock().set_position(ticks);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_tempo(bpm: f64) {
    controller::lock().set_tempo(bpm);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_signature(numerator: u32, denominator: u32) {
    controller::lock().set_signature(numerator, denominator);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_song_mode(on: bool) {
    controller::lock().set_song_mode(on);
}

/// Song mode: loop the loop range (or the whole song) instead of stopping
/// at the end.
#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_loop(on: bool) {
    controller::lock().set_loop(on);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_metronome(on: bool) {
    controller::lock().set_metronome(on);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_count_in(on: bool) {
    controller::lock().set_count_in(on);
}

#[flutter_rust_bridge::frb(sync)]
pub fn transport_set_record_armed(on: bool) {
    controller::lock().set_record_armed(on);
}
