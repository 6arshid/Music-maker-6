//! MIDI input for Dart: port list, open/close, target channel and an
//! event stream used for recording and on-screen keyboards.

use crate::frb_generated::StreamSink;
use crate::midi::{self, MidiMsg};

#[derive(Debug, Clone)]
pub struct MidiPort {
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, Copy)]
pub struct MidiEvent {
    /// 0 note off, 1 note on, 2 control change, 3 pitch bend.
    pub kind: u8,
    /// Key or controller number.
    pub data: u8,
    /// Velocity / controller value 0..1, pitch bend −1..1.
    pub value: f32,
}

pub fn midi_inputs() -> anyhow::Result<Vec<MidiPort>> {
    Ok(midi::inputs()?.into_iter().map(|p| MidiPort { id: p.id, name: p.name }).collect())
}

/// Opens an input; returns its display name.
pub fn midi_open(port_id: String) -> anyhow::Result<String> {
    midi::open(&port_id)
}

/// One message from an input the app opened itself (Web MIDI in a
/// browser): played and forwarded like one from a port the engine opened.
#[flutter_rust_bridge::frb(sync)]
pub fn midi_feed(bytes: Vec<u8>) {
    midi::feed(&bytes);
}

pub fn midi_close() {
    midi::close();
}

#[flutter_rust_bridge::frb(sync)]
pub fn midi_open_port() -> Option<String> {
    midi::open_port_id()
}

#[flutter_rust_bridge::frb(sync)]
pub fn midi_set_target(channel_id: Option<u32>) {
    midi::set_target(channel_id);
}

/// Every incoming message (after the engine has played it).
pub fn midi_stream(sink: StreamSink<MidiEvent>) {
    midi::set_sink(Box::new(move |m| {
        let e = match m {
            MidiMsg::NoteOn { key, velocity } => MidiEvent { kind: 1, data: key, value: velocity },
            MidiMsg::NoteOff { key } => MidiEvent { kind: 0, data: key, value: 0.0 },
            MidiMsg::Control { cc, value } => MidiEvent { kind: 2, data: cc, value: value as f32 / 127.0 },
            MidiMsg::PitchBend { value } => MidiEvent { kind: 3, data: 0, value },
        };
        sink.add(e).is_ok()
    }));
}
