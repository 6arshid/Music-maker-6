//! Control-thread side of the engine: owns the mirror of the song, the
//! sample bank, the audio device and the command producer. Everything here
//! may allocate and lock; nothing here runs on the audio thread.

use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::thread;
use std::time::Duration;

use rtrb::{Consumer, Producer, RingBuffer};

use rustysynth::SoundFont;

use crate::device::{self, Output};
use crate::drumkit;
use crate::engine::{Command, Engine, Garbage, TransportSnapshot, BLOCK};
use crate::instruments::sf2::{self, PresetInfo, Sf2Runtime};
use crate::instruments::{Instrument, SynthChange};
use crate::sample::{self, Sample};
use crate::song::{ChannelParams, InsertParams, Song, NUM_INSERTS};
use crate::telemetry::Telemetry;

const COMMAND_CAPACITY: usize = 8192;
const GARBAGE_CAPACITY: usize = 8192;

pub struct Controller {
    pub song: Song,
    pub transport: TransportSnapshot,
    pub bank: HashMap<String, Arc<Sample>>,
    /// Loaded SoundFonts by id (`sf2:<path>`).
    pub fonts: HashMap<String, Arc<SoundFont>>,
    /// (channel id, font pointer) of every SoundFont synthesizer the
    /// running engine owns, so a resync only builds synthesizers for new
    /// channels and the engine moves the rest across.
    sf2_live: Vec<(u32, usize)>,
    pub telemetry: Arc<Telemetry>,
    tx: Option<Producer<Command>>,
    garbage: Option<Consumer<Garbage>>,
    output: Option<Output>,
    last_error: Option<String>,
}

pub struct TelemetrySnapshot {
    pub position: f64,
    pub playing: bool,
    pub count_in: bool,
    pub cpu: f32,
    pub voices: u32,
    /// [peak_l, peak_r, rms_l, rms_r] per bus (0 = master).
    pub meters: Vec<f32>,
    pub device_error: Option<String>,
}

impl Default for Controller {
    fn default() -> Self {
        Self::new()
    }
}

impl Controller {
    pub fn new() -> Self {
        let mut bank = HashMap::new();
        for s in drumkit::render_all() {
            bank.insert(s.id.clone(), s);
        }
        Self {
            song: Song::default(),
            transport: TransportSnapshot::default(),
            bank,
            fonts: HashMap::new(),
            sf2_live: Vec::new(),
            telemetry: Arc::new(Telemetry::default()),
            tx: None,
            garbage: None,
            output: None,
            last_error: None,
        }
    }

    fn send(&mut self, cmd: Command) {
        if let Some(tx) = self.tx.as_mut() {
            // Capacity is far beyond what the UI can produce per audio
            // callback; a full queue means the device stalled.
            let _ = tx.push(cmd);
        }
    }

    pub fn is_running(&self) -> bool {
        self.output.is_some()
    }

    pub fn output_info(&self) -> Option<device::OpenedInfo> {
        self.output.as_ref().map(|o| o.info.clone())
    }

    pub fn last_error(&self) -> Option<String> {
        self.output
            .as_ref()
            .and_then(|o| o.error.lock().ok().and_then(|e| e.clone()))
            .or_else(|| self.last_error.clone())
    }

    // ---- device -------------------------------------------------------

    pub fn start(&mut self, device_id: Option<&str>, buffer_size: Option<u32>) -> anyhow::Result<device::OpenedInfo> {
        // Keep the transport where the old stream left it.
        self.sync_transport_from_telemetry();
        self.stop_device();
        let (tx, rx) = RingBuffer::new(COMMAND_CAPACITY);
        let (gtx, grx) = RingBuffer::new(GARBAGE_CAPACITY);
        let mut song = Box::new(self.song.clone());
        let transport = self.transport;
        let telemetry = self.telemetry.clone();
        let hi = self.bank.get("builtin:metro_hi").cloned();
        let lo = self.bank.get("builtin:metro_lo").cloned();
        let live = std::sync::Arc::new(Mutex::new(Vec::new()));
        let live_out = live.clone();
        let result = device::open(device_id, buffer_size, move |sr| {
            *live_out.lock().unwrap_or_else(|p| p.into_inner()) = build_sf2_runtimes(&mut song, sr, &[]);
            Engine::new(sr, song, transport, rx, gtx, telemetry, hi, lo)
        });
        match result {
            Ok(out) => {
                self.sf2_live = std::mem::take(&mut *live.lock().unwrap_or_else(|p| p.into_inner()));
                let info = out.info.clone();
                self.output = Some(out);
                self.tx = Some(tx);
                self.garbage = Some(grx);
                self.last_error = None;
                Ok(info)
            }
            Err(e) => {
                self.last_error = Some(e.to_string());
                Err(e)
            }
        }
    }

    pub fn stop_device(&mut self) {
        self.sync_transport_from_telemetry();
        // Dropping the stream joins the audio thread, then the engine (and
        // everything it owns) is freed here, off the audio thread.
        self.output = None;
        self.tx = None;
        self.sf2_live.clear();
        self.drain_garbage();
        self.garbage = None;
        self.transport.playing = false;
        self.telemetry.set_transport(self.transport.position, false, false);
    }

    fn sync_transport_from_telemetry(&mut self) {
        if self.output.is_some() {
            self.transport.position = self.telemetry.position();
            self.transport.playing = self.telemetry.playing();
        }
    }

    pub fn drain_garbage(&mut self) -> usize {
        let mut n = 0;
        if let Some(g) = self.garbage.as_mut() {
            while g.pop().is_ok() {
                n += 1;
            }
        }
        n
    }

    // ---- transport ----------------------------------------------------

    pub fn play(&mut self) {
        self.transport.playing = true;
        self.send(Command::Play);
    }

    pub fn pause(&mut self) {
        self.transport.playing = false;
        self.send(Command::Pause);
    }

    pub fn stop(&mut self) {
        self.transport.playing = false;
        self.transport.position = 0.0;
        self.send(Command::Stop);
    }

    pub fn set_position(&mut self, ticks: f64) {
        self.transport.position = ticks.max(0.0);
        self.send(Command::SetPosition(ticks));
    }

    pub fn set_tempo(&mut self, bpm: f64) {
        self.transport.tempo = bpm.clamp(10.0, 999.0);
        self.send(Command::SetTempo(bpm));
    }

    pub fn set_signature(&mut self, num: u32, den: u32) {
        self.transport.numerator = num;
        self.transport.denominator = den;
        self.send(Command::SetSignature(num, den));
    }

    pub fn set_song_mode(&mut self, on: bool) {
        self.transport.song_mode = on;
        self.send(Command::SetSongMode(on));
    }

    pub fn set_metronome(&mut self, on: bool) {
        self.transport.metronome = on;
        self.send(Command::SetMetronome(on));
    }

    pub fn set_count_in(&mut self, on: bool) {
        self.transport.count_in = on;
        self.send(Command::SetCountIn(on));
    }

    pub fn set_record_armed(&mut self, on: bool) {
        self.transport.record_armed = on;
        self.send(Command::SetRecordArmed(on));
    }

    // ---- project ------------------------------------------------------

    pub fn replace_song(&mut self, mut song: Song) {
        song.normalize();
        self.song = song.clone();
        if let Some(sr) = self.output.as_ref().map(|o| o.info.sample_rate) {
            self.sf2_live = build_sf2_runtimes(&mut song, sr, &self.sf2_live);
        }
        self.send(Command::ReplaceSong(Box::new(song)));
    }

    /// Instrument knob moves. Returns false when the channel is unknown or
    /// plays a different instrument (caller should resync).
    pub fn set_synth(&mut self, channel_id: u32, change: SynthChange) -> bool {
        let Some(index) = self.song.channel_index(channel_id) else {
            return false;
        };
        if !self.song.channels[index].instrument.apply(&change) {
            return false;
        }
        self.send(Command::SetSynth { index, change });
        true
    }

    pub fn set_current_pattern(&mut self, index: usize) {
        if index < self.song.patterns.len() {
            self.song.current_pattern = index;
            self.send(Command::SetCurrentPattern(index));
        }
    }

    pub fn set_swing(&mut self, swing: f32) {
        self.song.swing = swing.clamp(0.0, 1.0);
        self.send(Command::SetSwing(swing));
    }

    /// Returns false when the channel id is unknown (caller should resync).
    pub fn set_channel_params(&mut self, channel_id: u32, params: ChannelParams) -> bool {
        let Some(index) = self.song.channel_index(channel_id) else {
            return false;
        };
        self.song.channels[index].params = params;
        self.send(Command::SetChannelParams { index, params });
        true
    }

    pub fn set_insert_params(&mut self, index: usize, params: InsertParams) {
        if index < NUM_INSERTS {
            self.song.inserts[index] = params;
            self.send(Command::SetInsertParams { index, params });
        }
    }

    pub fn note_on(&mut self, channel_id: u32, key: u8, velocity: f32) {
        if let Some(channel) = self.song.channel_index(channel_id) {
            self.send(Command::NoteOn { channel, key, velocity });
        }
    }

    pub fn note_off(&mut self, channel_id: u32, key: u8) {
        if let Some(channel) = self.song.channel_index(channel_id) {
            self.send(Command::NoteOff { channel, key });
        }
    }

    pub fn all_notes_off(&mut self) {
        self.send(Command::AllNotesOff);
    }

    // ---- samples ------------------------------------------------------

    pub fn sample(&self, id: &str) -> Option<Arc<Sample>> {
        self.bank.get(id).cloned()
    }

    pub fn insert_sample(&mut self, s: Sample) -> Arc<Sample> {
        let arc = Arc::new(s);
        self.bank.insert(arc.id.clone(), arc.clone());
        arc
    }

    pub fn font(&self, id: &str) -> Option<Arc<SoundFont>> {
        self.fonts.get(id).cloned()
    }

    // ---- telemetry ----------------------------------------------------

    pub fn snapshot(&self) -> TelemetrySnapshot {
        let t = &self.telemetry;
        let mut meters = Vec::with_capacity(NUM_INSERTS * 4);
        for m in &t.meters {
            meters.extend_from_slice(&m.take());
        }
        let running = self.output.is_some();
        TelemetrySnapshot {
            position: if running { t.position() } else { self.transport.position },
            playing: running && t.playing(),
            count_in: running && t.count_in(),
            cpu: if running { t.cpu() } else { 0.0 },
            voices: if running { t.voices() } else { 0 },
            meters,
            device_error: self.last_error(),
        }
    }
}

/// Decodes a file off the controller lock (decoding can take a while) and
/// registers it in the bank. Reuses an already-loaded sample.
pub fn load_sample_file(path: &str) -> anyhow::Result<Arc<Sample>> {
    let p = std::path::Path::new(path);
    let id = sample::file_sample_id(p);
    if let Some(s) = lock().sample(&id) {
        return Ok(s);
    }
    let decoded = sample::decode_file(p)?;
    Ok(lock().insert_sample(decoded))
}

/// Id under which a SoundFont file is registered.
pub fn font_id(path: &str) -> String {
    format!("sf2:{path}")
}

/// Loads a SoundFont off the controller lock (parsing large fonts takes a
/// while) and registers it. Reuses an already-loaded font.
pub fn load_soundfont_file(path: &str) -> anyhow::Result<(String, Arc<SoundFont>)> {
    let id = font_id(path);
    if let Some(f) = lock().font(&id) {
        return Ok((id, f));
    }
    let font = sf2::load_font(path)?;
    lock().fonts.insert(id.clone(), font.clone());
    Ok((id, font))
}

pub fn soundfont_presets(id: &str) -> Vec<PresetInfo> {
    lock().font(id).map(|f| sf2::presets(&f)).unwrap_or_default()
}

fn font_key(id: u32, font: &Arc<SoundFont>) -> (u32, usize) {
    (id, Arc::as_ptr(font) as *const () as usize)
}

/// Gives every SoundFont channel that the engine does not already own a
/// synthesizer for `sample_rate`. Returns the new live set.
fn build_sf2_runtimes(song: &mut Song, sample_rate: u32, live: &[(u32, usize)]) -> Vec<(u32, usize)> {
    let mut now = Vec::new();
    for ch in song.channels.iter_mut() {
        let Instrument::Sf2(inst) = &mut ch.instrument else { continue };
        let key = font_key(ch.id, &inst.font);
        if live.contains(&key) {
            now.push(key);
            continue;
        }
        if let Ok(mut rt) = Sf2Runtime::new(&inst.font, sample_rate, BLOCK) {
            rt.select(inst.bank, inst.preset);
            inst.runtime = Some(Box::new(rt));
            now.push(key);
        }
    }
    now
}

static CONTROLLER: OnceLock<Mutex<Controller>> = OnceLock::new();

pub fn lock() -> MutexGuard<'static, Controller> {
    let m = CONTROLLER.get_or_init(|| {
        start_housekeeping();
        Mutex::new(Controller::new())
    });
    // A panic while holding the lock must not take the engine down.
    m.lock().unwrap_or_else(|p| p.into_inner())
}

type FrameSink = Box<dyn FnMut(&TelemetrySnapshot) -> bool + Send>;
static SINK: Mutex<Option<FrameSink>> = Mutex::new(None);

/// Installs the consumer of ~60 Hz telemetry frames. It returns false when
/// the receiving side is gone.
pub fn set_telemetry_sink(sink: FrameSink) {
    *SINK.lock().unwrap_or_else(|p| p.into_inner()) = Some(sink);
}

fn start_housekeeping() {
    thread::Builder::new()
        .name("mm6-housekeeping".into())
        .spawn(|| loop {
            thread::sleep(Duration::from_millis(16));
            let Some(m) = CONTROLLER.get() else {
                continue;
            };
            let snap = {
                let mut c = m.lock().unwrap_or_else(|p| p.into_inner());
                c.drain_garbage();
                c.snapshot()
            };
            let mut sink = SINK.lock().unwrap_or_else(|p| p.into_inner());
            if let Some(f) = sink.as_mut() {
                if !f(&snap) {
                    *sink = None;
                }
            }
        })
        .expect("spawn housekeeping thread");
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::song::Channel;

    #[test]
    fn bank_holds_the_builtin_kit() {
        let c = Controller::new();
        assert!(c.sample("builtin:kick").is_some());
        assert_eq!(c.bank.len(), drumkit::BUILTIN.len());
    }

    #[test]
    fn mirror_tracks_changes_without_a_device() {
        let mut c = Controller::new();
        let mut song = Song::default();
        song.channels.push(Channel::sampler(7, ChannelParams::default(), c.sample("builtin:kick")));
        c.replace_song(song);
        assert_eq!(c.song.patterns[0].notes.len(), 1, "normalize pads note lists");
        let p = ChannelParams { volume: 0.5, ..Default::default() };
        assert!(c.set_channel_params(7, p));
        assert_eq!(c.song.channels[0].params.volume, 0.5);
        assert!(!c.set_channel_params(99, p));
        c.set_tempo(140.0);
        c.play();
        assert!(c.transport.playing);
        c.stop();
        assert_eq!(c.transport.position, 0.0);
        let snap = c.snapshot();
        assert!(!snap.playing);
        assert_eq!(snap.meters.len(), NUM_INSERTS * 4);
    }

    #[test]
    fn soundfont_synths_are_built_once_per_channel() {
        use crate::instruments::sf2::test_font;
        use crate::instruments::Sf2Instrument;
        let font = test_font::font();
        let mut song = Song::default();
        let inst = Sf2Instrument { font: font.clone(), font_id: "sf2:t".into(), bank: 0, preset: 0, runtime: None };
        song.channels.push(Channel { id: 3, params: ChannelParams::default(), sample: None, instrument: Instrument::Sf2(Box::new(inst)) });
        let mut first = song.clone();
        let live = build_sf2_runtimes(&mut first, 48_000, &[]);
        assert_eq!(live.len(), 1);
        assert!(matches!(&first.channels[0].instrument, Instrument::Sf2(i) if i.runtime.is_some()));
        // A resync of the same channel leaves the engine's synth in place.
        let mut second = song.clone();
        assert_eq!(build_sf2_runtimes(&mut second, 48_000, &live), live);
        assert!(matches!(&second.channels[0].instrument, Instrument::Sf2(i) if i.runtime.is_none()));
        // A new channel id gets its own synth.
        second.channels[0].id = 4;
        build_sf2_runtimes(&mut second, 48_000, &live);
        assert!(matches!(&second.channels[0].instrument, Instrument::Sf2(i) if i.runtime.is_some()));
    }

    #[test]
    fn synth_fast_path_rejects_kind_mismatch() {
        use crate::instruments::TrioParams;
        let mut c = Controller::new();
        let mut song = Song::default();
        song.channels.push(Channel::sampler(1, ChannelParams::default(), None));
        song.channels.push(Channel { id: 2, params: ChannelParams::default(), sample: None, instrument: Instrument::Trio(TrioParams::default()) });
        c.replace_song(song);
        let change = SynthChange::Trio(TrioParams { gain: 0.3, ..Default::default() });
        assert!(!c.set_synth(1, change));
        assert!(c.set_synth(2, change));
        assert!(!c.set_synth(9, change));
        assert!(matches!(c.song.channels[1].instrument, Instrument::Trio(p) if p.gain == 0.3));
    }
}

/// Real-device smoke test (needs an audio output; run with
/// `cargo test -- --ignored real_device`).
#[cfg(test)]
mod device_tests {
    use super::*;
    use crate::song::{Channel, Note, Pattern, STEP_TICKS};

    #[test]
    #[ignore]
    fn real_device_plays_a_beat() {
        let mut c = Controller::new();
        let info = c.start(None, Some(256)).expect("open default output");
        println!("device: {} @ {} Hz, {} ch, buffer {:?}", info.name, info.sample_rate, info.channels, info.buffer_size);
        let mut song = Song::default();
        song.channels.push(Channel::sampler(1, ChannelParams::default(), c.sample("builtin:kick")));
        song.channels.push(Channel::sampler(2, ChannelParams::default(), c.sample("builtin:hat_closed")));
        let kicks = (0..4).map(|i| Note { start: i * 4 * STEP_TICKS, length: STEP_TICKS, key: 60, velocity: 0.8, pan: 0.0, slide: false }).collect();
        let hats = (0..8).map(|i| Note { start: (i * 2 + 1) * STEP_TICKS, length: STEP_TICKS, key: 60, velocity: 0.5, pan: 0.0, slide: false }).collect();
        song.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![kicks, hats] }];
        c.replace_song(song);
        c.set_tempo(120.0);
        c.set_metronome(true);
        c.play();
        let mut max_peak = 0.0f32;
        let mut max_cpu = 0.0f32;
        for _ in 0..60 {
            std::thread::sleep(Duration::from_millis(25));
            let s = c.snapshot();
            max_peak = max_peak.max(s.meters[0]).max(s.meters[1]);
            max_cpu = max_cpu.max(s.cpu);
            c.drain_garbage();
        }
        let pos = c.snapshot().position;
        c.stop();
        c.stop_device();
        println!("peak {max_peak:.3}, cpu {max_cpu:.3}, position {pos:.0} ticks");
        assert!(max_peak > 0.05, "no signal reached the master");
        assert!(pos > 1000.0, "transport did not advance");
        assert!(c.last_error().is_none(), "device error: {:?}", c.last_error());
    }
}
