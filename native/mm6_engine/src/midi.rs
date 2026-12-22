//! MIDI input. Notes are routed straight to the target channel inside the
//! MIDI callback thread (lowest latency, no round trip through Dart) and
//! every event is also forwarded to the UI for recording and display.
//!
//! Lock order: ROUTE, then the controller. Connections are opened and
//! closed under CONN only and dropped outside ROUTE, so a callback waiting
//! for ROUTE can never deadlock a close.

use std::sync::Mutex;

#[cfg(not(target_family = "wasm"))]
use midir::{Ignore, MidiInput, MidiInputConnection};

use crate::controller;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PortInfo {
    pub id: String,
    pub name: String,
}

/// Parsed channel-voice message.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum MidiMsg {
    NoteOn { key: u8, velocity: f32 },
    NoteOff { key: u8 },
    Control { cc: u8, value: u8 },
    PitchBend { value: f32 },
}

pub fn parse(bytes: &[u8]) -> Option<MidiMsg> {
    let (&status, rest) = bytes.split_first()?;
    let d1 = rest.first().copied().unwrap_or(0) & 0x7F;
    let d2 = rest.get(1).copied().unwrap_or(0) & 0x7F;
    match status & 0xF0 {
        0x90 if d2 > 0 => Some(MidiMsg::NoteOn { key: d1, velocity: d2 as f32 / 127.0 }),
        0x80 | 0x90 => Some(MidiMsg::NoteOff { key: d1 }),
        0xB0 => Some(MidiMsg::Control { cc: d1, value: d2 }),
        0xE0 => Some(MidiMsg::PitchBend { value: (((d2 as i32) << 7 | d1 as i32) - 8192) as f32 / 8192.0 }),
        _ => None,
    }
}

pub type EventSink = Box<dyn FnMut(MidiMsg) -> bool + Send>;

struct Route {
    target: Option<u32>,
    pedal: bool,
    /// Keys physically held / sounding because of the pedal.
    down: [bool; 128],
    sustained: [bool; 128],
    sink: Option<EventSink>,
}

static ROUTE: Mutex<Route> = Mutex::new(Route { target: None, pedal: false, down: [false; 128], sustained: [false; 128], sink: None });

struct Conn {
    #[cfg(not(target_family = "wasm"))]
    conn: MidiInputConnection<()>,
    port_id: String,
}

static CONN: Mutex<Option<Conn>> = Mutex::new(None);

fn route() -> std::sync::MutexGuard<'static, Route> {
    ROUTE.lock().unwrap_or_else(|p| p.into_inner())
}

/// In a browser the page talks to Web MIDI itself (it has to, on the main
/// thread) and hands every message to [`feed`]; the engine lists nothing.
#[cfg(target_family = "wasm")]
pub fn inputs() -> anyhow::Result<Vec<PortInfo>> {
    Ok(Vec::new())
}

#[cfg(not(target_family = "wasm"))]
pub fn inputs() -> anyhow::Result<Vec<PortInfo>> {
    let midi = MidiInput::new("Edner records 6")?;
    Ok(midi.ports().iter().map(|p| PortInfo { id: p.id(), name: midi.port_name(p).unwrap_or_else(|_| p.id()) }).collect())
}

/// Handles one message: plays it on the target channel and forwards it.
pub fn dispatch(msg: MidiMsg) {
    let mut r = route();
    let target = r.target;
    match msg {
        MidiMsg::NoteOn { key, velocity } => {
            let k = key as usize;
            r.down[k] = true;
            r.sustained[k] = false;
            if let Some(ch) = target {
                controller::lock().note_on(ch, key, velocity);
            }
        }
        MidiMsg::NoteOff { key } => {
            let k = key as usize;
            r.down[k] = false;
            if r.pedal {
                r.sustained[k] = true;
            } else if let Some(ch) = target {
                controller::lock().note_off(ch, key);
            }
        }
        MidiMsg::Control { cc: 64, value } => {
            let on = value >= 64;
            if r.pedal && !on {
                if let Some(ch) = target {
                    let mut c = controller::lock();
                    for (k, _) in r.sustained.iter().enumerate().filter(|(_, held)| **held) {
                        c.note_off(ch, k as u8);
                    }
                }
                r.sustained = [false; 128];
            }
            r.pedal = on;
        }
        MidiMsg::Control { cc: 120 | 123, .. } => {
            r.sustained = [false; 128];
            r.down = [false; 128];
            controller::lock().all_notes_off();
        }
        _ => {}
    }
    if let Some(sink) = r.sink.as_mut() {
        if !sink(msg) {
            r.sink = None;
        }
    }
}

/// Raw bytes of one message from an input the page opened (Web MIDI).
pub fn feed(bytes: &[u8]) {
    if let Some(m) = parse(bytes) {
        dispatch(m);
    }
}

/// In a browser the page has opened the port already; this only remembers
/// which one it is.
#[cfg(target_family = "wasm")]
pub fn open(port_id: &str) -> anyhow::Result<String> {
    close();
    *CONN.lock().unwrap_or_else(|p| p.into_inner()) = Some(Conn { port_id: port_id.to_owned() });
    Ok(port_id.to_owned())
}

/// Opens an input port by id (closing the current one).
#[cfg(not(target_family = "wasm"))]
pub fn open(port_id: &str) -> anyhow::Result<String> {
    close();
    let mut midi = MidiInput::new("Edner records 6")?;
    midi.ignore(Ignore::All);
    let port = midi.find_port_by_id(port_id).ok_or_else(|| anyhow::anyhow!("MIDI input not found"))?;
    let name = midi.port_name(&port).unwrap_or_else(|_| port_id.to_owned());
    let conn = midi
        .connect(
            &port,
            "mm6-in",
            |_, bytes, _| {
                if let Some(m) = parse(bytes) {
                    dispatch(m);
                }
            },
            (),
        )
        .map_err(|e| anyhow::anyhow!("{e}"))?;
    *CONN.lock().unwrap_or_else(|p| p.into_inner()) = Some(Conn { conn, port_id: port_id.to_owned() });
    Ok(name)
}

pub fn close() {
    let old = CONN.lock().unwrap_or_else(|p| p.into_inner()).take();
    #[cfg(not(target_family = "wasm"))]
    if let Some(c) = old {
        c.conn.close();
    }
    #[cfg(target_family = "wasm")]
    drop(old);
    release_all();
}

pub fn open_port_id() -> Option<String> {
    CONN.lock().unwrap_or_else(|p| p.into_inner()).as_ref().map(|c| c.port_id.clone())
}

/// Releases every key held from MIDI on the current target.
fn release_all() {
    let mut r = route();
    if let Some(ch) = r.target {
        let mut c = controller::lock();
        for k in 0..128 {
            if r.down[k] || r.sustained[k] {
                c.note_off(ch, k as u8);
            }
        }
    }
    r.down = [false; 128];
    r.sustained = [false; 128];
    r.pedal = false;
}

/// Channel that MIDI notes play (None = forward to the UI only).
pub fn set_target(channel_id: Option<u32>) {
    if route().target != channel_id {
        release_all();
        route().target = channel_id;
    }
}

pub fn set_sink(sink: EventSink) {
    route().sink = Some(sink);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_channel_voice_messages() {
        assert_eq!(parse(&[0x91, 60, 127]), Some(MidiMsg::NoteOn { key: 60, velocity: 1.0 }));
        assert_eq!(parse(&[0x90, 60, 0]), Some(MidiMsg::NoteOff { key: 60 }), "velocity 0 is note-off");
        assert_eq!(parse(&[0x80, 61, 40]), Some(MidiMsg::NoteOff { key: 61 }));
        assert_eq!(parse(&[0xB0, 64, 127]), Some(MidiMsg::Control { cc: 64, value: 127 }));
        assert_eq!(parse(&[0xE0, 0, 64]), Some(MidiMsg::PitchBend { value: 0.0 }));
        assert_eq!(parse(&[0xF8]), None);
        assert_eq!(parse(&[]), None);
    }

    #[test]
    fn listing_inputs_does_not_fail() {
        // Machines without MIDI hardware simply report no ports.
        assert!(inputs().is_ok());
    }
}
