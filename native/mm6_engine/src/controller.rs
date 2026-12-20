//! Control-thread side of the engine: owns the mirror of the song, the
//! sample bank, the audio device and the command producer. Everything here
//! may allocate and lock; nothing here runs on the audio thread.

use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::thread;
use std::time::Duration;

use rtrb::{Consumer, Producer, RingBuffer};

use rustysynth::SoundFont;

use crate::device::{self, Output};
use crate::drumkit;
use crate::dsp::stretch;
use crate::engine::{Command, Engine, Garbage, InputRoute, TransportSnapshot, BLOCK};
use crate::input::{self, Input};
use crate::recorder::{RecorderConfig, RecorderShared};
use crate::fx::kiln::nam::NamModel;
use crate::fx::kiln::ModelRuntime;
use crate::fx::{self, FxTap, FxUnit, FX_SLOTS, MAX_PARAMS};
use crate::instruments::sf2::{self, PresetInfo, Sf2Runtime};
use crate::instruments::{Instrument, SynthChange};
use crate::mixer::{Compensation, MixerInit, Route, Routing};
use crate::plugins::host::{PluginHost, Station};
use crate::plugins::{PluginKey, PluginRef, PluginRuntime, Role};
use crate::sample::{self, Sample};
use crate::song::{ChannelParams, InsertParams, Song, NUM_INSERTS};
use crate::telemetry::Telemetry;

const COMMAND_CAPACITY: usize = 8192;
const GARBAGE_CAPACITY: usize = 8192;
/// Stretched variants kept after no clip uses them any more, so undo or
/// dragging a setting back does not render again.
const KEEP_UNUSED_VARIANTS: usize = 4;
/// Files decoded for the browser preview stay decoded (at most this many,
/// and this many sample values in all), so clicking one again plays at once.
const PREVIEW_CACHE_FILES: usize = 16;
const PREVIEW_CACHE_VALUES: usize = 24 << 20;

type Pyramid = Arc<Vec<Vec<f32>>>;

/// What the controller knows about one effect slot. The tap is shared
/// with the running unit (and survives device restarts).
#[derive(Clone)]
pub struct SlotMirror {
    pub id: u32,
    pub kind: u8,
    pub enabled: bool,
    pub mix: f32,
    pub params: [f32; MAX_PARAMS],
    pub tap: Arc<FxTap>,
    /// The plugin of a slot of kind `fx::PLUGIN`.
    pub plugin: Option<PluginRef>,
    /// The model of an amp modeler (None: its built-in amp).
    pub model: Option<Arc<NamModel>>,
}

/// Desired state of one slot, as the UI sends it.
#[derive(Clone, Debug)]
pub struct SlotWant {
    pub id: u32,
    pub kind: u8,
    pub enabled: bool,
    pub mix: f32,
    pub params: Vec<f32>,
    pub plugin: Option<PluginRef>,
}

/// Desired state of one insert.
#[derive(Clone, Debug, Default)]
pub struct InsertWant {
    pub params: InsertParams,
    pub routes: Vec<Route>,
    pub slots: [Option<SlotWant>; FX_SLOTS],
}

#[derive(Clone)]
pub struct MixerMirror {
    pub params: [InsertParams; NUM_INSERTS],
    pub routes: Vec<Vec<Route>>,
    pub slots: Vec<[Option<SlotMirror>; FX_SLOTS]>,
}

impl Default for MixerMirror {
    fn default() -> Self {
        let mut routes = vec![Vec::new(); NUM_INSERTS];
        for r in routes.iter_mut().skip(1) {
            r.push(Route { to: 0, level: 1.0, sidechain: false });
        }
        Self { params: [InsertParams::default(); NUM_INSERTS], routes, slots: (0..NUM_INSERTS).map(|_| std::array::from_fn(|_| None)).collect() }
    }
}

impl MixerMirror {
    /// Every plugin in a slot, by its effect's id.
    pub fn plugins(&self) -> impl Iterator<Item = (u32, &PluginRef)> {
        self.slots.iter().flatten().flatten().filter_map(|s| s.plugin.as_ref().map(|p| (s.id, p)))
    }

    /// Delays for this mixer when its plugins lag as `latency` says.
    pub fn compensation(&self, latency: impl Fn(u32) -> usize) -> Box<Compensation> {
        let mut lag = [0usize; NUM_INSERTS];
        for (b, slots) in self.slots.iter().enumerate() {
            lag[b] = slots.iter().flatten().map(|s| if s.plugin.is_some() { latency(s.id) } else { fx::latency(s.kind) }).sum();
        }
        Box::new(Compensation::build(&Routing::build(&self.routes), &lag))
    }

    /// A new engine's mixer: every slot built for `sr`, except the plugins,
    /// which arrive when they are ready.
    pub fn init(&self, sr: u32) -> MixerInit {
        let mut units = Vec::new();
        for (b, slots) in self.slots.iter().enumerate() {
            for (s, slot) in slots.iter().enumerate() {
                if let Some(u) = slot.as_ref().and_then(|m| build_unit(m, sr)) {
                    units.push((b, s, u));
                }
            }
        }
        MixerInit { params: self.params, routing: Box::new(Routing::build(&self.routes)), units, compensation: self.compensation(|_| 0) }
    }

    pub fn tap(&self, insert: usize, id: u32) -> Option<Arc<FxTap>> {
        self.slots.get(insert)?.iter().flatten().find(|s| s.id == id).map(|s| s.tap.clone())
    }
}

fn build_unit(m: &SlotMirror, sr: u32) -> Option<Box<FxUnit>> {
    let mut unit = FxUnit::new(m.id, m.kind, &m.params, m.enabled, m.mix, sr as f32, m.tap.clone()).map(Box::new)?;
    if let Some(model) = &m.model {
        // Built here, off the audio thread; nothing is displaced.
        unit.load_kiln(Some(Box::new(ModelRuntime::new(model.clone(), sr as f32))), &mut |_| {});
    }
    Some(unit)
}

/// A plugin instance the project has.
struct PluginMirror {
    serial: u64,
    plugin: PluginRef,
    /// Frames, known once it runs.
    latency: usize,
}

pub struct Controller {
    pub song: Song,
    pub mixer: MixerMirror,
    pub transport: TransportSnapshot,
    pub bank: HashMap<String, Arc<Sample>>,
    /// Loaded SoundFonts by id (`sf2:<path>`).
    pub fonts: HashMap<String, Arc<SoundFont>>,
    /// (channel id, font pointer) of every SoundFont synthesizer the
    /// running engine owns, so a resync only builds synthesizers for new
    /// channels and the engine moves the rest across.
    sf2_live: Vec<(u32, usize)>,
    /// Waveform peak pyramids by sample id, built on first request.
    peaks: HashMap<String, Pyramid>,
    /// Stretched variants by last use, oldest first.
    recent_variants: VecDeque<String>,
    /// Automation targets the user holds (or records): their lanes wait,
    /// also in songs built later.
    touched: HashSet<String>,
    pub telemetry: Arc<Telemetry>,
    tx: Option<Producer<Command>>,
    garbage: Option<Consumer<Garbage>>,
    output: Option<Output>,
    /// Rate of the running engine.
    rate: Option<u32>,
    last_error: Option<String>,
    /// Audio input: the open stream, the device asked for (None = closed,
    /// "" = system default), and what every insert records / monitors
    /// and the recording settings, kept across device restarts.
    input: Option<Input>,
    input_want: Option<String>,
    input_error: Option<String>,
    input_routes: [InputRoute; NUM_INSERTS],
    capture: (bool, Option<(f64, f64)>),
    pub recorder: Arc<RecorderShared>,
    /// Sounds decoded for the browser preview that are not in the bank,
    /// oldest first.
    previews: VecDeque<Arc<Sample>>,
    /// Bumped by every preview request and stop, so a slow decode never
    /// starts playing after a newer request.
    preview_gen: u64,
    preview_gain: f32,
    /// None where no plugins are hosted (tests, until they ask for it).
    plugin_host: Option<Arc<PluginHost>>,
    plugins: HashMap<PluginKey, PluginMirror>,
    /// Amp models by effect id, kept also before the effect exists (it
    /// gets its model when a sync creates it) and after it is removed (so
    /// undoing the removal brings the model back).
    kiln_models: HashMap<u32, Arc<NamModel>>,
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
    /// Capturing for the timeline now.
    pub recording: bool,
    /// Round trip and output latency in seconds (< 0 = unknown).
    pub input_latency: f32,
    pub output_latency: f32,
    /// Peak per input channel.
    pub input_peaks: Vec<f32>,
    /// Finished recordings waiting for `take_recordings`.
    pub takes_ready: u32,
    /// Browser preview position, 0–1 (< 0 = nothing plays).
    pub preview: f64,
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
            mixer: MixerMirror::default(),
            transport: TransportSnapshot::default(),
            bank,
            fonts: HashMap::new(),
            sf2_live: Vec::new(),
            peaks: HashMap::new(),
            recent_variants: VecDeque::new(),
            touched: HashSet::new(),
            telemetry: Arc::new(Telemetry::default()),
            tx: None,
            garbage: None,
            output: None,
            rate: None,
            last_error: None,
            input: None,
            input_want: None,
            input_error: None,
            input_routes: [InputRoute::NONE; NUM_INSERTS],
            capture: (true, None),
            recorder: Arc::new(RecorderShared::default()),
            previews: VecDeque::new(),
            preview_gen: 0,
            preview_gain: 1.0,
            plugin_host: None,
            plugins: HashMap::new(),
            kiln_models: HashMap::new(),
        }
    }

    /// Hosts plugins with `host` from now on.
    pub fn host_plugins(&mut self, host: Arc<PluginHost>) {
        self.plugin_host = Some(host);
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
        let mixer = self.mixer.clone();
        let result = device::open(device_id, buffer_size, move |sr| {
            *live_out.lock().unwrap_or_else(|p| p.into_inner()) = build_sf2_runtimes(&mut song, sr, &[]);
            Engine::new(sr, song, transport, rx, gtx, telemetry, hi, lo, mixer.init(sr))
        });
        match result {
            Ok(out) => {
                self.sf2_live = std::mem::take(&mut *live.lock().unwrap_or_else(|p| p.into_inner()));
                let info = out.info.clone();
                self.output = Some(out);
                self.rate = Some(info.sample_rate);
                self.tx = Some(tx);
                self.garbage = Some(grx);
                self.last_error = None;
                // Plugins start over at this rate and arrive one by one.
                if let Some(h) = &self.plugin_host {
                    h.set_rate(Some(info.sample_rate));
                }
                // The new engine starts without inputs: hand them over again.
                for index in 1..NUM_INSERTS {
                    let route = self.input_routes[index];
                    if route != InputRoute::NONE {
                        self.send(Command::SetInsertInput { index, route });
                    }
                }
                let (audio, punch) = self.capture;
                self.send(Command::SetCapture { audio, punch });
                if self.input_want.is_some() {
                    let _ = self.reopen_input();
                }
                Ok(info)
            }
            Err(e) => {
                self.last_error = Some(e.to_string());
                Err(e)
            }
        }
    }

    /// Runs the engine without a device: the caller processes it.
    #[cfg(test)]
    pub(crate) fn attach(&mut self, sr: u32) -> Engine {
        let (tx, rx) = RingBuffer::new(COMMAND_CAPACITY);
        let (gtx, grx) = RingBuffer::new(GARBAGE_CAPACITY);
        let engine = Engine::new(sr, Box::new(self.song.clone()), self.transport, rx, gtx, self.telemetry.clone(), None, None, self.mixer.init(sr));
        self.tx = Some(tx);
        self.garbage = Some(grx);
        self.rate = Some(sr);
        if let Some(h) = &self.plugin_host {
            h.set_rate(Some(sr));
        }
        engine
    }

    pub fn stop_device(&mut self) {
        self.sync_transport_from_telemetry();
        // The input goes with the engine that reads it (reopened on start).
        self.input = None;
        // What comes home from now on has no engine to go to.
        if let Some(h) = &self.plugin_host {
            h.set_rate(None);
        }
        // Dropping the stream joins the audio thread, then the engine (and
        // everything it owns) is freed here, off the audio thread.
        self.output = None;
        self.tx = None;
        self.rate = None;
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

    // ---- input and recording ------------------------------------------

    /// Opens an input (None or "" = the system default). It needs the
    /// output running (the engine reads it); otherwise it opens with it.
    pub fn open_input(&mut self, device_id: Option<&str>) -> anyhow::Result<device::OpenedInfo> {
        self.input_want = Some(device_id.unwrap_or_default().to_owned());
        self.reopen_input()
    }

    fn reopen_input(&mut self) -> anyhow::Result<device::OpenedInfo> {
        self.drop_input();
        let Some(want) = self.input_want.clone() else {
            anyhow::bail!("no input requested");
        };
        let Some(rate) = self.output.as_ref().map(|o| o.info.sample_rate) else {
            anyhow::bail!("audio output is not running");
        };
        let id = Some(want.as_str()).filter(|s| !s.is_empty());
        match input::open(id, rate, self.recorder.clone()) {
            Ok((stream, port)) => {
                let info = stream.info.clone();
                self.send(Command::SetInput(Some(port)));
                self.input = Some(stream);
                self.input_error = None;
                Ok(info)
            }
            Err(e) => {
                self.input_error = Some(e.to_string());
                Err(e)
            }
        }
    }

    pub fn close_input(&mut self) {
        self.input_want = None;
        self.input_error = None;
        self.drop_input();
    }

    fn drop_input(&mut self) {
        if self.input.take().is_some() {
            // The engine ends a capture and frees the port.
            self.send(Command::SetInput(None));
        }
    }

    pub fn input_info(&self) -> Option<device::OpenedInfo> {
        self.input.as_ref().map(|i| i.info.clone())
    }

    /// The device asked for while closed or failed: Some("") = default.
    pub fn input_wanted(&self) -> Option<&str> {
        self.input_want.as_deref()
    }

    pub fn input_error(&self) -> Option<String> {
        self.input
            .as_ref()
            .and_then(|i| i.error.lock().ok().and_then(|e| e.clone()))
            .or_else(|| self.input_error.clone())
    }

    pub fn set_insert_input(&mut self, index: usize, route: InputRoute) {
        if index == 0 || index >= NUM_INSERTS || self.input_routes[index] == route {
            return;
        }
        self.input_routes[index] = route;
        self.send(Command::SetInsertInput { index, route });
    }

    pub fn set_capture(&mut self, audio: bool, punch: Option<(f64, f64)>) {
        if self.capture == (audio, punch) {
            return;
        }
        self.capture = (audio, punch);
        self.send(Command::SetCapture { audio, punch });
    }

    pub fn configure_recorder(&mut self, folder: &str, prefix: &str) {
        self.recorder.configure(RecorderConfig { folder: folder.into(), prefix: prefix.to_owned() });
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

    pub fn set_loop(&mut self, on: bool) {
        self.transport.looping = on;
        self.send(Command::SetLoop(on));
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
        for ch in song.channels.iter_mut() {
            if let Instrument::Plugin(inst) = &mut ch.instrument {
                inst.serial = self.want_plugin(PluginKey::channel(ch.id), &inst.plugin);
            }
        }
        for lane in song.arrangement.lanes.iter_mut() {
            lane.touched = self.touched.contains(&lane.key);
        }
        self.song = song.clone();
        if let Some(sr) = self.output.as_ref().map(|o| o.info.sample_rate) {
            self.sf2_live = build_sf2_runtimes(&mut song, sr, &self.sf2_live);
        }
        self.send(Command::ReplaceSong(Box::new(song)));
        let wanted: HashSet<PluginKey> =
            self.song.channels.iter().filter(|c| matches!(c.instrument, Instrument::Plugin(_))).map(|c| PluginKey::channel(c.id)).collect();
        self.drop_plugins(Role::Channel, &wanted);
    }

    // ---- plugins ------------------------------------------------------

    /// The serial of the instance for `key`, a new one if there is none or
    /// it is of another plugin.
    fn want_plugin(&mut self, key: PluginKey, plugin: &PluginRef) -> u64 {
        if let Some(m) = self.plugins.get(&key).filter(|m| m.plugin == *plugin) {
            return m.serial;
        }
        let Some(h) = self.plugin_host.clone() else { return 0 };
        let serial = h.next_serial();
        if let Some(old) = self.plugins.insert(key, PluginMirror { serial, plugin: plugin.clone(), latency: 0 }) {
            h.release(key, old.serial);
        }
        h.ensure(key, serial, plugin.clone());
        serial
    }

    /// Lets go of every plugin of `role` that is not in `wanted`.
    fn drop_plugins(&mut self, role: Role, wanted: &HashSet<PluginKey>) {
        let Some(h) = self.plugin_host.clone() else { return };
        self.plugins.retain(|key, m| {
            let keep = key.role != role || wanted.contains(key);
            if !keep {
                h.release(*key, m.serial);
            }
            keep
        });
    }

    /// Another project is opened. Its ids can be the same as those of the
    /// one before, so a plugin must not be taken for one of them: all start
    /// anew with the next sync, and no settings are remembered.
    pub fn renew_plugins(&mut self) {
        let Some(h) = self.plugin_host.clone() else { return };
        for (key, m) in std::mem::take(&mut self.plugins) {
            h.release(key, m.serial);
        }
        for insert in 0..self.mixer.slots.len() {
            for slot in 0..FX_SLOTS {
                if self.mixer.slots[insert][slot].as_ref().is_some_and(|m| m.plugin.is_some()) {
                    self.mixer.slots[insert][slot] = None;
                    self.send(Command::SetEffect { insert, slot, unit: None });
                }
            }
        }
        h.forget();
    }

    /// A plugin is ready: puts it where the project wants it. False when
    /// it does not want it any more, or no engine runs.
    pub fn place_plugin(&mut self, key: PluginKey, runtime: Box<PluginRuntime>) -> bool {
        let Some(sr) = self.rate.filter(|sr| *sr == runtime.sample_rate && self.tx.is_some()) else { return false };
        // An older instance, replaced while it was on the way.
        if self.plugins.get(&key).is_none_or(|m| m.serial != runtime.serial) {
            return false;
        }
        let latency = runtime.latency as usize;
        let cmd = match key.role {
            Role::Effect => {
                let found = self.mixer.slots.iter().enumerate().find_map(|(b, s)| {
                    let i = s.iter().position(|m| m.as_ref().is_some_and(|m| m.id == key.id && m.plugin.is_some()))?;
                    Some((b, i))
                });
                let Some((insert, slot)) = found else { return false };
                let Some(m) = self.mixer.slots[insert][slot].as_ref() else { return false };
                let unit = FxUnit::plugin(m.id, runtime, m.enabled, m.mix, sr as f32, m.tap.clone());
                Command::SetEffect { insert, slot, unit: Some(Box::new(unit)) }
            }
            Role::Channel => {
                let Some(index) = self.song.channel_index(key.id) else { return false };
                match &self.song.channels[index].instrument {
                    Instrument::Plugin(i) if i.serial == runtime.serial => {}
                    _ => return false,
                }
                Command::SetChannelPlugin { index, runtime: Some(runtime) }
            }
            Role::Offline => return false,
        };
        let Some(m) = self.plugins.get_mut(&key) else { return false };
        let changed = std::mem::replace(&mut m.latency, latency) != latency;
        self.send(cmd);
        if changed && key.role == Role::Effect {
            self.compensate();
        }
        true
    }

    /// Takes a running plugin out of the engine; it comes back by itself
    /// when the host has started it again.
    pub fn recall_plugin(&mut self, key: PluginKey, serial: u64) {
        if self.plugins.get(&key).is_none_or(|m| m.serial != serial) {
            return;
        }
        match key.role {
            Role::Effect => {
                for (insert, slots) in self.mixer.slots.clone().iter().enumerate() {
                    if let Some(slot) = slots.iter().position(|m| m.as_ref().is_some_and(|m| m.id == key.id)) {
                        self.send(Command::SetEffect { insert, slot, unit: None });
                    }
                }
            }
            Role::Channel => {
                if let Some(index) = self.song.channel_index(key.id) {
                    self.send(Command::SetChannelPlugin { index, runtime: None });
                }
            }
            Role::Offline => {}
        }
    }

    /// Sends the delays the mixer needs for what its effects lag now.
    fn compensate(&mut self) {
        let c = self.mixer.compensation(|id| self.plugins.get(&PluginKey::effect(id)).map_or(0, |m| m.latency.min(fx::MAX_LATENCY)));
        self.send(Command::SetCompensation(c));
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

    /// Holds (or releases) the automation lane of `key` while the user
    /// moves or records its control.
    pub fn touch_automation(&mut self, key: &str, touched: bool) {
        if touched {
            self.touched.insert(key.to_owned());
        } else {
            self.touched.remove(key);
        }
        if let Some(index) = self.song.arrangement.lanes.iter().position(|l| l.key == key) {
            self.song.arrangement.lanes[index].touched = touched;
            self.send(Command::TouchLane { index, touched });
        }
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

    // ---- mixer --------------------------------------------------------

    fn sample_rate(&self) -> Option<u32> {
        self.rate
    }

    pub fn set_insert_params(&mut self, index: usize, params: InsertParams) {
        if index < NUM_INSERTS && self.mixer.params[index] != params {
            self.mixer.params[index] = params;
            self.send(Command::SetInsertParams { index, params });
        }
    }

    /// Mirrors the whole mixer: sends only what changed. Effects whose id
    /// and kind stay keep running (moved if their slot changed), so tails
    /// and analyzers are not interrupted.
    pub fn sync_mixer(&mut self, want: &[InsertWant]) {
        for (b, w) in want.iter().enumerate().take(NUM_INSERTS) {
            self.set_insert_params(b, w.params);
        }
        let mut routes: Vec<Vec<Route>> = want.iter().take(NUM_INSERTS).map(|w| w.routes.clone()).collect();
        routes.resize(NUM_INSERTS, Vec::new());
        routes[0].clear();
        if routes != self.mixer.routes {
            self.send(Command::SetRouting(Box::new(Routing::build(&routes))));
            self.mixer.routes = routes;
        }
        for (b, w) in want.iter().enumerate().take(NUM_INSERTS) {
            self.sync_slots(b, &w.slots);
        }
        let wanted: HashSet<PluginKey> = self.mixer.plugins().map(|(id, _)| PluginKey::effect(id)).collect();
        self.drop_plugins(Role::Effect, &wanted);
        self.compensate();
    }

    fn sync_slots(&mut self, b: usize, want: &[Option<SlotWant>; FX_SLOTS]) {
        // 1. Move surviving units to their new slots.
        let cur = &self.mixer.slots[b];
        let mut perm = [u8::MAX; FX_SLOTS];
        let mut used = [false; FX_SLOTS];
        for (i, w) in want.iter().enumerate() {
            let Some(w) = w else { continue };
            if let Some(j) = (0..FX_SLOTS).find(|&j| !used[j] && cur[j].as_ref().is_some_and(|c| c.id == w.id && c.kind == w.kind && c.plugin == w.plugin)) {
                perm[i] = j as u8;
                used[j] = true;
            }
        }
        let mut free = (0..FX_SLOTS).filter(|j| !used[*j]);
        for p in perm.iter_mut() {
            if *p == u8::MAX {
                *p = free.next().unwrap_or(0) as u8;
            }
        }
        if perm.iter().enumerate().any(|(i, p)| *p as usize != i) {
            let mut old: [Option<SlotMirror>; FX_SLOTS] = std::array::from_fn(|i| self.mixer.slots[b][i].take());
            for (i, p) in perm.iter().enumerate() {
                self.mixer.slots[b][i] = old[*p as usize].take();
            }
            self.send(Command::ReorderSlots { insert: b, perm });
        }
        // 2. Create, remove or update each slot.
        for (i, w) in want.iter().enumerate() {
            match (w, self.mixer.slots[b][i].as_ref()) {
                (None, None) => {}
                (None, Some(_)) => {
                    self.mixer.slots[b][i] = None;
                    self.send(Command::SetEffect { insert: b, slot: i, unit: None });
                }
                (Some(w), Some(c)) if c.id == w.id && c.kind == w.kind && c.plugin == w.plugin => {
                    self.update_slot(b, i, w);
                }
                (Some(w), _) => {
                    let m = SlotMirror {
                        id: w.id,
                        kind: w.kind,
                        enabled: w.enabled,
                        mix: w.mix.clamp(0.0, 1.0),
                        params: fx::sanitize_params(w.kind, &w.params),
                        tap: Arc::new(FxTap::new(fx::specs::VISUAL.get(w.kind as usize).copied().unwrap_or(false))),
                        plugin: w.plugin.clone(),
                        model: if w.kind == fx::kind::KILN { self.kiln_models.get(&w.id).cloned() } else { None },
                    };
                    if let Some(p) = &m.plugin {
                        self.want_plugin(PluginKey::effect(m.id), p);
                    }
                    let unit = self.sample_rate().and_then(|sr| build_unit(&m, sr));
                    self.mixer.slots[b][i] = Some(m);
                    if unit.is_some() {
                        self.send(Command::SetEffect { insert: b, slot: i, unit });
                    } else if self.is_running() {
                        // A plugin still to arrive, or an unknown kind: make
                        // sure the slot is empty.
                        self.send(Command::SetEffect { insert: b, slot: i, unit: None });
                    }
                }
            }
        }
    }

    /// Sends the parameter, enable and mix changes of an existing slot.
    fn update_slot(&mut self, b: usize, i: usize, w: &SlotWant) {
        let Some(m) = self.mixer.slots[b][i].as_mut() else { return };
        let next = fx::sanitize_params(w.kind, &w.params);
        let count = fx::specs::PARAMS.get(w.kind as usize).map_or(0, |p| p.len());
        let mut changes = Vec::new();
        for k in 0..count {
            if next[k] != m.params[k] {
                m.params[k] = next[k];
                changes.push((k, next[k]));
            }
        }
        let mix = w.mix.clamp(0.0, 1.0);
        let state = (m.enabled != w.enabled || m.mix != mix).then(|| {
            m.enabled = w.enabled;
            m.mix = mix;
        });
        for (index, value) in changes {
            self.send(Command::SetEffectParam { insert: b, slot: i, index, value });
        }
        if state.is_some() {
            self.send(Command::SetSlotState { insert: b, slot: i, enabled: w.enabled, mix });
        }
    }

    // ---- amp models ---------------------------------------------------

    /// Rate of the running engine.
    pub fn engine_rate(&self) -> Option<u32> {
        self.rate.filter(|_| self.tx.is_some())
    }

    /// Remembers `model` for the amp modeler `id` (None: back to its
    /// built-in amp). Returns the engine rate when a running engine has
    /// that effect: the caller then builds the model's runtime for that
    /// rate (without holding the lock) and hands it to `kiln_place`.
    pub fn kiln_attach(&mut self, id: u32, model: Option<Arc<NamModel>>) -> Option<u32> {
        match &model {
            Some(m) => self.kiln_models.insert(id, m.clone()),
            None => self.kiln_models.remove(&id),
        };
        let mut found = false;
        for m in self.mixer.slots.iter_mut().flatten().flatten().filter(|m| m.id == id && m.kind == fx::kind::KILN) {
            m.model = model.clone();
            found = true;
        }
        if found {
            self.engine_rate()
        } else {
            None
        }
    }

    /// Sends a runtime built for `model` at `sr` to the amp modeler `id`.
    /// False (and the runtime is dropped here) when meanwhile the effect,
    /// its model or the engine changed.
    pub fn kiln_place(&mut self, id: u32, model: Option<&Arc<NamModel>>, runtime: Option<Box<ModelRuntime>>, sr: u32) -> bool {
        if self.engine_rate() != Some(sr) {
            return false;
        }
        let same = |a: &Option<Arc<NamModel>>| match (a, model) {
            (Some(a), Some(b)) => Arc::ptr_eq(a, b),
            (None, None) => true,
            _ => false,
        };
        let found = self.mixer.slots.iter().enumerate().find_map(|(b, slots)| {
            let s = slots.iter().position(|m| m.as_ref().is_some_and(|m| m.id == id && m.kind == fx::kind::KILN && same(&m.model)))?;
            Some((b, s))
        });
        let Some((insert, slot)) = found else { return false };
        self.send(Command::SetKilnModel { insert, slot, id, model: runtime });
        true
    }

    /// Another project is opened: its effect ids may repeat the old
    /// project's, so no amp modeler keeps a model.
    pub fn forget_kiln_models(&mut self) {
        let ids: Vec<u32> = self.kiln_models.keys().copied().collect();
        self.kiln_models.clear();
        for id in ids {
            if let Some(sr) = self.kiln_attach(id, None) {
                self.kiln_place(id, None, None, sr);
            }
        }
    }

    /// Fast path for knob moves on one slot. False when the slot does not
    /// hold that effect (the caller should sync the mixer).
    pub fn set_fx_slot(&mut self, b: usize, i: usize, w: &SlotWant) -> bool {
        let ok = self.mixer.slots.get(b).and_then(|s| s.get(i)).and_then(|s| s.as_ref()).is_some_and(|c| c.id == w.id && c.kind == w.kind);
        if ok {
            self.update_slot(b, i, w);
        }
        ok
    }

    /// Fast path for send knobs. False when the route does not exist.
    pub fn set_route_level(&mut self, from: usize, to: usize, level: f32) -> bool {
        let Some(r) = self.mixer.routes.get_mut(from).and_then(|rs| rs.iter_mut().find(|r| r.to as usize == to)) else {
            return false;
        };
        let level = if level.is_finite() { level.clamp(0.0, 2.0) } else { 0.0 };
        if r.level != level {
            r.level = level;
            self.send(Command::SetRouteLevel { from, to, level });
        }
        true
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

    /// A sample of the bank, or one decoded for a browser preview.
    pub fn sample(&self, id: &str) -> Option<Arc<Sample>> {
        self.bank.get(id).or_else(|| self.previews.iter().find(|s| s.id == id)).cloned()
    }

    /// The bank's sample `id`; a sound decoded for a preview joins the
    /// bank (the project is about to use it).
    pub fn adopt_sample(&mut self, id: &str) -> Option<Arc<Sample>> {
        if let Some(s) = self.bank.get(id) {
            return Some(s.clone());
        }
        let i = self.previews.iter().position(|s| s.id == id)?;
        let s = self.previews.remove(i)?;
        self.bank.insert(s.id.clone(), s.clone());
        Some(s)
    }

    pub fn insert_sample(&mut self, s: Sample) -> Arc<Sample> {
        let arc = Arc::new(s);
        self.bank.insert(arc.id.clone(), arc.clone());
        arc
    }

    pub fn font(&self, id: &str) -> Option<Arc<SoundFont>> {
        self.fonts.get(id).cloned()
    }

    // ---- stretched variants ---------------------------------------------

    fn touch_variant(&mut self, id: &str) {
        self.recent_variants.retain(|v| v != id);
        self.recent_variants.push_back(id.to_owned());
    }

    /// What an audio clip of `source_id` plays when its settings need the
    /// variant stretched by `factor`: (sample, the factor that sample has,
    /// the variant to render if it is not ready). Until it is, the closest
    /// variant at hand stands in: the timing is right, the pitch is off by
    /// the factor difference. None if the source itself is unknown.
    pub fn resolve_variant(&mut self, source_id: &str, factor: f64) -> Option<(Arc<Sample>, f64, Option<String>)> {
        let source = self.sample(source_id)?;
        let f = quantize_factor(factor);
        if (f - 1.0).abs() < 1e-5 {
            return Some((source, 1.0, None));
        }
        let id = variant_id(source_id, f);
        if let Some(s) = self.bank.get(&id).cloned() {
            self.touch_variant(&id);
            return Some((s, f, None));
        }
        let mut best = (source, 1.0);
        let mut best_d = f.ln().abs();
        for (k, s) in &self.bank {
            if let Some((vf, src)) = parse_variant_id(k) {
                let d = (vf / f).ln().abs();
                if src == source_id && d < best_d {
                    best = (s.clone(), vf);
                    best_d = d;
                }
            }
        }
        Some((best.0, best.1, Some(id)))
    }

    /// Drops stretched variants that no clip in `used` plays, except the
    /// few used most recently.
    pub fn retain_variants(&mut self, used: &HashSet<String>) {
        let keep: HashSet<String> =
            self.recent_variants.iter().rev().filter(|id| !used.contains(*id)).take(KEEP_UNUSED_VARIANTS).cloned().collect();
        self.bank.retain(|id, _| !id.starts_with("fx:") || used.contains(id) || keep.contains(id));
        let bank = &self.bank;
        self.recent_variants.retain(|id| bank.contains_key(id));
    }

    pub fn variant_count(&self) -> usize {
        self.bank.keys().filter(|k| k.starts_with("fx:")).count()
    }

    // ---- browser preview ------------------------------------------------

    /// Starts a preview request; a later request or a stop supersedes it.
    pub fn begin_preview(&mut self) -> u64 {
        self.preview_gen += 1;
        self.preview_gen
    }

    /// A sound that can preview at once: in the bank, or decoded for an
    /// earlier preview (which then counts as the most recent).
    pub fn cached_preview(&mut self, id: &str) -> Option<Arc<Sample>> {
        if let Some(s) = self.bank.get(id) {
            return Some(s.clone());
        }
        let i = self.previews.iter().position(|s| s.id == id)?;
        let s = self.previews.remove(i)?;
        self.previews.push_back(s.clone());
        Some(s)
    }

    /// Keeps a sound decoded for a preview; the oldest go beyond the
    /// cache size (the newest always stays).
    pub fn remember_preview(&mut self, s: Sample) -> Arc<Sample> {
        let arc = Arc::new(s);
        self.previews.retain(|p| p.id != arc.id);
        self.previews.push_back(arc.clone());
        let values = |s: &Sample| s.frames() * s.channels.len();
        let mut total: usize = self.previews.iter().map(|s| values(s)).sum();
        while self.previews.len() > 1 && (self.previews.len() > PREVIEW_CACHE_FILES || total > PREVIEW_CACHE_VALUES) {
            if let Some(old) = self.previews.pop_front() {
                total -= values(&old);
            }
        }
        arc
    }

    pub fn preview_cache_len(&self) -> usize {
        self.previews.len()
    }

    /// Plays `s` if request `gen` is still the latest one.
    pub fn preview_play(&mut self, gen: u64, s: Arc<Sample>) -> bool {
        if gen != self.preview_gen {
            return false;
        }
        let gain = self.preview_gain;
        self.send(Command::PreviewPlay(s, gain));
        true
    }

    pub fn preview_stop(&mut self) {
        self.preview_gen += 1;
        self.send(Command::PreviewStop);
    }

    pub fn set_preview_gain(&mut self, gain: f32) {
        self.preview_gain = if gain.is_finite() { gain.clamp(0.0, 2.0) } else { 1.0 };
        let g = self.preview_gain;
        self.send(Command::PreviewGain(g));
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
            recording: running && t.recording(),
            input_latency: if running && self.input.is_some() { t.latency() } else { -1.0 },
            output_latency: if running { t.out_latency() } else { -1.0 },
            input_peaks: match &self.input {
                Some(i) if running => t.take_input_peaks((i.info.channels as usize).min(input::MAX_IN_CH)),
                _ => Vec::new(),
            },
            takes_ready: self.recorder.finished_count() as u32,
            preview: if running { t.preview() } else { -1.0 },
        }
    }
}

/// Decodes a file off the controller lock (decoding can take a while) and
/// registers it in the bank. Reuses an already-loaded sample.
pub fn load_sample_file(path: &str) -> anyhow::Result<Arc<Sample>> {
    let p = std::path::Path::new(path);
    let id = sample::file_sample_id(p);
    if let Some(s) = lock().adopt_sample(&id) {
        return Ok(s);
    }
    let decoded = sample::decode_file(p)?;
    Ok(lock().insert_sample(decoded))
}

/// Rounds a stretch factor to the precision of variant ids.
pub fn quantize_factor(f: f64) -> f64 {
    (f.clamp(stretch::MIN_FACTOR, stretch::MAX_FACTOR) * 1e5).round() / 1e5
}

/// Bank id of `source` stretched by `factor` (already quantized).
pub fn variant_id(source: &str, factor: f64) -> String {
    format!("fx:{factor:.5}:{source}")
}

/// (factor, source id) of a variant id.
pub fn parse_variant_id(id: &str) -> Option<(f64, &str)> {
    let (f, src) = id.strip_prefix("fx:")?.split_once(':')?;
    let f: f64 = f.parse().ok()?;
    (f.is_finite() && f > 0.0 && !src.is_empty()).then_some((f, src))
}

/// Renders the stretched variant `id` off the controller lock (it takes a
/// moment for long files) and adds it to the bank.
pub fn render_variant(id: &str) -> anyhow::Result<()> {
    let (factor, source_id) = parse_variant_id(id).ok_or_else(|| anyhow::anyhow!("not a variant id: {id}"))?;
    let source = {
        let c = lock();
        if c.bank.contains_key(id) {
            return Ok(());
        }
        c.sample(source_id)
    };
    let source = source.ok_or_else(|| anyhow::anyhow!("unknown sample: {source_id}"))?;
    let variant = stretch::stretch_sample(&source, factor, id.to_owned());
    let mut c = lock();
    c.bank.insert(id.to_owned(), Arc::new(variant));
    c.touch_variant(id);
    Ok(())
}

/// One level of a sample's waveform peak pyramid (see
/// `sample::PEAK_LEVELS`); built off the lock on first use.
pub fn peak_level(id: &str, level: usize) -> Vec<f32> {
    let cached = lock().peaks.get(id).cloned();
    let pyramid = match cached {
        Some(p) => p,
        None => {
            let Some(s) = lock().sample(id) else { return Vec::new() };
            let p: Pyramid = Arc::new(sample::peak_pyramid(&s));
            lock().peaks.insert(id.to_owned(), p.clone());
            p
        }
    };
    pyramid.get(level).cloned().unwrap_or_default()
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
pub(crate) fn build_sf2_runtimes(song: &mut Song, sample_rate: u32, live: &[(u32, usize)]) -> Vec<(u32, usize)> {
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
        let mut c = Controller::new();
        c.host_plugins(plugin_host());
        Mutex::new(c)
    });
    // A panic while holding the lock must not take the engine down.
    crate::threads::lock(m)
}

/// The app's plugin host, around the app's controller.
pub fn plugin_host() -> Arc<PluginHost> {
    static HOST: OnceLock<Arc<PluginHost>> = OnceLock::new();
    HOST.get_or_init(|| Arc::new(PluginHost::start(Box::new(AppStation)))).clone()
}

struct AppStation;

impl Station for AppStation {
    fn place(&self, key: PluginKey, runtime: Box<PluginRuntime>) -> bool {
        lock().place_plugin(key, runtime)
    }

    fn recall(&self, key: PluginKey, serial: u64) {
        lock().recall_plugin(key, serial);
    }
}

type FrameSink = Box<dyn FnMut(&TelemetrySnapshot) -> bool + Send>;
static SINK: Mutex<Option<FrameSink>> = Mutex::new(None);

/// Installs the consumer of ~60 Hz telemetry frames. It returns false when
/// the receiving side is gone.
pub fn set_telemetry_sink(sink: FrameSink) {
    *crate::threads::lock(&SINK) = Some(sink);
}

fn start_housekeeping() {
    crate::threads::spawn("mm6-housekeeping", || loop {
            thread::sleep(Duration::from_millis(16));
            let Some(m) = CONTROLLER.get() else {
                continue;
            };
            let snap = {
                let mut c = crate::threads::lock(m);
                c.drain_garbage();
                c.snapshot()
            };
            let mut sink = crate::threads::lock(&SINK);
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
    fn variant_ids_round_trip() {
        let id = variant_id("file:C:\\a b\\x.wav", quantize_factor(1.234_567_89));
        assert_eq!(id, "fx:1.23457:file:C:\\a b\\x.wav");
        assert_eq!(parse_variant_id(&id), Some((1.23457, "file:C:\\a b\\x.wav")));
        assert_eq!(parse_variant_id("file:x"), None);
        assert_eq!(parse_variant_id("fx:abc:file:x"), None);
        assert_eq!(parse_variant_id("fx:-1:file:x"), None);
        assert_eq!(quantize_factor(100.0), stretch::MAX_FACTOR);
    }

    fn tone(id: &str, secs: f32) -> Sample {
        let n = (48_000.0 * secs) as usize;
        let data = (0..n).map(|i| (i as f32 * 0.05).sin() * 0.5).collect();
        Sample { id: id.into(), name: id.into(), sample_rate: 48_000, channels: vec![data] }
    }

    #[test]
    fn variants_resolve_with_a_stand_in_until_rendered() {
        let mut c = Controller::new();
        c.insert_sample(tone("file:t", 0.5));
        assert!(c.resolve_variant("file:nope", 2.0).is_none());
        // Factor 1 plays the source.
        let (s, f, need) = c.resolve_variant("file:t", 1.000_001).unwrap();
        assert_eq!((s.id.as_str(), f, need), ("file:t", 1.0, None));
        // Missing variant: the source stands in, the id is requested.
        let (s, f, need) = c.resolve_variant("file:t", 2.0).unwrap();
        assert_eq!((s.id.as_str(), f), ("file:t", 1.0));
        let id = need.unwrap();
        assert_eq!(id, "fx:2.00000:file:t");
        // Rendered: the variant plays; a nearby factor uses it as stand-in.
        let src = c.sample("file:t").unwrap();
        c.insert_sample(stretch::stretch_sample(&src, 2.0, id.clone()));
        let (s, f, need) = c.resolve_variant("file:t", 2.0).unwrap();
        assert_eq!((s.id.as_str(), f, need), (id.as_str(), 2.0, None));
        assert_eq!(s.frames(), 48_000);
        let (s, f, need) = c.resolve_variant("file:t", 1.9).unwrap();
        assert_eq!((s.id.as_str(), f), (id.as_str(), 2.0));
        assert_eq!(need.as_deref(), Some("fx:1.90000:file:t"));
    }

    #[test]
    fn unused_variants_are_evicted_beyond_a_few_recent_ones() {
        let mut c = Controller::new();
        c.insert_sample(tone("file:t", 0.1));
        for i in 0..8 {
            let id = variant_id("file:t", 1.0 + i as f64 / 10.0 + 0.05);
            c.insert_sample(tone(&id, 0.1));
            c.touch_variant(&id);
        }
        let used: HashSet<String> = [variant_id("file:t", 1.05)].into_iter().collect();
        c.retain_variants(&used);
        assert_eq!(c.variant_count(), 1 + KEEP_UNUSED_VARIANTS);
        assert!(c.sample(&variant_id("file:t", 1.05)).is_some(), "used is kept");
        assert!(c.sample(&variant_id("file:t", 1.75)).is_some(), "newest unused is kept");
        assert!(c.sample(&variant_id("file:t", 1.15)).is_none(), "old unused is dropped");
        assert!(c.sample("file:t").is_some(), "sources stay");
    }

    fn mixer_want() -> Vec<InsertWant> {
        let mut want: Vec<InsertWant> = (0..NUM_INSERTS).map(|_| InsertWant::default()).collect();
        for w in want.iter_mut().skip(1) {
            w.routes = vec![Route { to: 0, level: 1.0, sidechain: false }];
        }
        want
    }

    fn slot(id: u32, kind: u8) -> Option<SlotWant> {
        Some(SlotWant { id, kind, enabled: true, mix: 1.0, params: vec![], plugin: None })
    }

    #[test]
    fn mixer_sync_moves_updates_and_removes_effects() {
        use crate::fx::kind;
        let mut c = Controller::new();
        let mut want = mixer_want();
        want[1].slots[0] = slot(10, kind::PRESS);
        want[1].slots[1] = slot(11, kind::NAVE);
        c.sync_mixer(&want);
        let tap10 = c.mixer.tap(1, 10).unwrap();
        assert!(!tap10.has_audio() && c.mixer.tap(1, 11).is_some());

        // Swapping slots moves the effects instead of rebuilding them.
        want[1].slots.swap(0, 1);
        c.sync_mixer(&want);
        assert_eq!(c.mixer.slots[1][0].as_ref().unwrap().id, 11);
        assert!(Arc::ptr_eq(&tap10, &c.mixer.tap(1, 10).unwrap()));

        // Knob fast path: only for the effect that is really there.
        let w = SlotWant { id: 10, kind: kind::PRESS, enabled: false, mix: 0.5, params: vec![-30.0], plugin: None };
        assert!(c.set_fx_slot(1, 1, &w));
        let m = c.mixer.slots[1][1].as_ref().unwrap();
        assert_eq!((m.params[0], m.enabled, m.mix), (-30.0, false, 0.5));
        assert!(!c.set_fx_slot(1, 0, &w));

        // A new kind in a slot replaces the effect; removing empties it.
        want[1].slots[0] = slot(11, kind::RELAY);
        c.sync_mixer(&want);
        assert_eq!(c.mixer.slots[1][0].as_ref().unwrap().kind, kind::RELAY);
        want[1].slots[0] = None;
        c.sync_mixer(&want);
        assert!(c.mixer.tap(1, 11).is_none());

        // Routes and the send fast path.
        want[2].routes = vec![Route { to: 3, level: 0.5, sidechain: false }];
        c.sync_mixer(&want);
        assert!(c.set_route_level(2, 3, 0.25));
        assert!(!c.set_route_level(2, 0, 1.0), "2 no longer goes to the master");
        let init = c.mixer.init(48_000);
        assert_eq!(init.units.len(), 1);
        assert_eq!(init.routing.level[2][3], 0.25);
        assert!(!init.routing.connected[2][0]);
        // Visual effects keep an audio tap.
        want[4].slots[9] = slot(40, kind::PRISM);
        c.sync_mixer(&want);
        assert!(c.mixer.tap(4, 40).unwrap().has_audio());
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
