//! Plugins made by others: effects for mixer slots and instruments for
//! channels, hosted inside the engine.
//!
//! Three parts, kept apart by thread:
//! - [`host`]: one "plugin main thread" owns every plugin instance. It
//!   creates them, loads and saves their state, answers questions about
//!   parameters and runs their windows (see [`window`]). Everything slow
//!   happens there, never under the controller lock.
//! - [`PluginRuntime`]: the running half of an instance. The host hands it
//!   to the controller, which puts it into a mixer slot or a channel; when
//!   the engine lets go of it (through the garbage queue, or with the whole
//!   engine) it travels back to the host, which may then stop the plugin.
//! - [`scan`]: finds installed plugins, each file in a process of its own.
//!
//! The format (CLAP, `clap.rs`; VST3, `vst3.rs`; VST2, `vst2.rs`) stays
//! behind two traits: [`Instance`] on the plugin main thread and
//! [`Processor`] on the audio thread.

use std::cell::Cell;

use rtrb::{Consumer, Producer};

use crate::dsp::sanitize;
use crate::dsp::smooth::Smoothed;
use crate::engine::BLOCK;
use crate::fx::FxContext;

mod buffers;
mod clap;
pub mod host;
mod library;
mod modules;
mod pe;
pub mod scan;
mod vst2;
mod vst2_abi;
#[allow(clippy::unnecessary_cast)] // the bindings' types differ between systems
mod vst3;
mod window;

pub use host::PluginHost;
pub use window::app_window;

/// Note events a plugin takes per block.
pub const MAX_NOTES: usize = 256;
/// Parameter changes on their way to the audio thread / back from it.
const TO_AUDIO: usize = 1024;
const FROM_AUDIO: usize = 4096;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Format {
    Clap,
    Vst3,
    Vst2,
}

impl Format {
    pub fn name(self) -> &'static str {
        match self {
            Format::Clap => "clap",
            Format::Vst3 => "vst3",
            Format::Vst2 => "vst2",
        }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "clap" => Some(Format::Clap),
            "vst3" => Some(Format::Vst3),
            "vst2" => Some(Format::Vst2),
            _ => None,
        }
    }
}

/// Which plugin: the file and the plugin inside it.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct PluginRef {
    pub format: Format,
    pub path: String,
    pub id: String,
}

/// Where an instance plays.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Role {
    /// A mixer effect (the id is the effect's).
    Effect,
    /// A channel's instrument (the id is the channel's).
    Channel,
    /// An export's own copy.
    Offline,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct PluginKey {
    pub role: Role,
    pub id: u32,
}

impl PluginKey {
    pub fn effect(id: u32) -> Self {
        Self { role: Role::Effect, id }
    }

    pub fn channel(id: u32) -> Self {
        Self { role: Role::Channel, id }
    }

    /// `fx:<effect>` / `ch:<channel>`, as Dart names them.
    pub fn parse(s: &str) -> Option<Self> {
        let (role, id) = s.split_once(':')?;
        let id = id.parse().ok()?;
        match role {
            "fx" => Some(Self::effect(id)),
            "ch" => Some(Self::channel(id)),
            _ => None,
        }
    }
}

impl std::fmt::Display for PluginKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let role = match self.role {
            Role::Effect => "fx",
            Role::Channel => "ch",
            Role::Offline => "offline",
        };
        write!(f, "{role}:{}", self.id)
    }
}

/// What a plugin says about itself.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct PluginInfo {
    pub id: String,
    pub name: String,
    pub vendor: String,
    pub version: String,
    /// Plays notes.
    pub instrument: bool,
    /// Processes audio.
    pub effect: bool,
    /// The plugin's own tags ("reverb", "synthesizer", …).
    pub features: Vec<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ParamInfo {
    pub id: u32,
    pub name: String,
    /// Path of the group it belongs to ("Filter/Envelope"), or empty.
    pub group: String,
    pub min: f64,
    pub max: f64,
    pub default: f64,
    pub stepped: bool,
    pub hidden: bool,
    pub read_only: bool,
    pub automatable: bool,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct NoteEvent {
    pub frame: u32,
    pub kind: NoteKind,
    pub key: u8,
    /// 0..1.
    pub velocity: f32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum NoteKind {
    #[default]
    Off,
    On,
    /// Silences every note at once (the key does not matter).
    AllOff,
}

/// What a plugin reports from the audio thread.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum AudioEvent {
    Value(u32, f64),
    GestureBegin(u32),
    GestureEnd(u32),
}

/// One block for a plugin.
pub struct Block<'a> {
    /// In: the signal before the plugin; out: its result. Equal lengths.
    pub l: &'a mut [f32],
    pub r: &'a mut [f32],
    /// Sorted by frame.
    pub notes: &'a [NoteEvent],
    /// Parameter values to set at the start of the block.
    pub params: &'a [(u32, f64)],
    pub ctx: &'a FxContext<'a>,
    pub out: &'a mut Producer<AudioEvent>,
}

/// The audio half of an instance, between activation and deactivation.
pub trait Processor: Send {
    /// Processes one block (≤ `BLOCK` frames). False when the plugin has
    /// nothing more to say until its input changes.
    fn process(&mut self, b: Block) -> bool;
    /// The plugin asked to be run although nothing plays.
    fn wanted(&self) -> bool {
        false
    }
    /// Forgets sounding notes and tails.
    fn reset(&mut self);
    /// The last call before the instance is deactivated.
    fn stop(&mut self);
}

/// The main-thread half of an instance. Only the plugin main thread calls
/// it; methods take `&self` because plugins call back into the host from
/// almost everywhere (a resize asks for a resize).
pub trait Instance {
    fn info(&self) -> &PluginInfo;
    fn params(&self) -> Vec<ParamInfo>;
    fn param_value(&self, id: u32) -> Option<f64>;
    /// The value as the plugin shows it ("-6.0 dB").
    fn param_text(&self, id: u32, value: f64) -> Option<String>;
    /// The value that `text` stands for.
    fn param_parse(&self, id: u32, text: &str) -> Option<f64>;
    /// Sets parameters while the instance is not active.
    fn set_params(&self, values: &[(u32, f64)]);
    /// What the plugin reported while the instance was not active.
    fn take_events(&self) -> Vec<AudioEvent>;

    fn save_state(&self) -> anyhow::Result<Vec<u8>>;
    fn load_state(&self, state: &[u8]) -> anyhow::Result<()>;

    fn activate(&self, sample_rate: u32, offline: bool) -> anyhow::Result<Box<dyn Processor>>;
    fn deactivate(&self);
    /// Frames the output lags behind the input (valid while active).
    fn latency(&self) -> u32;

    /// Runs what the plugin asked to be called back for (call often).
    fn tick(&self);
    /// What the plugin asked of the host since the last call.
    fn take_requests(&self) -> Requests;

    fn has_gui(&self) -> bool;
    /// Creates the plugin's view inside `parent` (a native window) and
    /// shows it. Returns its size in pixels.
    fn gui_open(&self, parent: usize, scale: f64) -> anyhow::Result<(u32, u32)>;
    fn gui_close(&self);
    fn gui_resizable(&self) -> bool;
    /// The size closest to (w, h) the view can take.
    fn gui_adjust(&self, w: u32, h: u32) -> (u32, u32);
    fn gui_resize(&self, w: u32, h: u32);
    fn gui_scale(&self, scale: f64);
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Requests {
    /// Stop and start the plugin (its latency or ports changed).
    pub restart: bool,
    /// Parameters were added, removed or renamed.
    pub params_changed: bool,
    /// Many values changed at once (a preset was chosen).
    pub values_changed: bool,
    /// The state differs from the last saved one.
    pub dirty: bool,
    pub gui_resize: Option<(u32, u32)>,
    pub gui_show: Option<bool>,
}

thread_local! {
    static AUDIO: Cell<bool> = const { Cell::new(false) };
}

/// Whether this thread is calling a plugin as the audio thread.
pub(crate) fn on_audio_thread() -> bool {
    AUDIO.with(|a| a.get())
}

/// Runs `f` in the role of the audio thread.
pub(crate) fn as_audio_thread<R>(f: impl FnOnce() -> R) -> R {
    let before = AUDIO.with(|a| a.replace(true));
    let r = f();
    AUDIO.with(|a| a.set(before));
    r
}

/// The running half of an instance inside the engine. Dropping it (never
/// on the audio thread) gives the processor back to the host.
pub struct PluginRuntime {
    /// The instance it belongs to.
    pub serial: u64,
    pub latency: u32,
    /// The rate it was started for.
    pub sample_rate: u32,
    proc: Option<Box<dyn Processor>>,
    home: host::Home,
    to_audio: Consumer<(u32, f64)>,
    from_audio: Producer<AudioEvent>,
    params: Vec<(u32, f64)>,
    notes: Vec<NoteEvent>,
    awake: bool,
    /// Channel instruments: volume, pan and mute of the channel.
    pub gain_l: Smoothed,
    pub gain_r: Smoothed,
    pub left: [f32; BLOCK],
    pub right: [f32; BLOCK],
}

impl PluginRuntime {
    pub(crate) fn new(
        serial: u64,
        latency: u32,
        proc: Box<dyn Processor>,
        home: host::Home,
        to_audio: Consumer<(u32, f64)>,
        from_audio: Producer<AudioEvent>,
        sample_rate: u32,
    ) -> Self {
        Self {
            serial,
            latency,
            sample_rate,
            proc: Some(proc),
            home,
            to_audio,
            from_audio,
            params: Vec::with_capacity(TO_AUDIO),
            notes: Vec::with_capacity(MAX_NOTES),
            awake: true,
            gain_l: Smoothed::new(0.0, 0.01, sample_rate as f32),
            gain_r: Smoothed::new(0.0, 0.01, sample_rate as f32),
            left: [0.0; BLOCK],
            right: [0.0; BLOCK],
        }
    }

    /// Queues a note event for the next block. The last places are kept
    /// for note ends: a lost start is silence, a lost end a hanging note.
    pub fn push_note(&mut self, e: NoteEvent) {
        let room = if e.kind == NoteKind::On { MAX_NOTES / 2 } else { MAX_NOTES };
        if self.notes.len() < room {
            self.notes.push(e);
        }
    }

    /// Sets a parameter with the next block (the latest value wins).
    pub fn set_param(&mut self, id: u32, value: f64) {
        if let Some(p) = self.params.iter_mut().find(|p| p.0 == id) {
            p.1 = value;
        } else if self.params.len() < self.params.capacity() {
            self.params.push((id, value));
        }
    }

    /// Whether the plugin still has something to say, or something to hear.
    pub fn awake(&self) -> bool {
        self.awake
            || !self.params.is_empty()
            || !self.notes.is_empty()
            || !self.to_audio.is_empty()
            || self.proc.as_ref().is_some_and(|p| p.wanted())
    }

    /// Processes `l` / `r` in place.
    pub fn process(&mut self, l: &mut [f32], r: &mut [f32], ctx: &FxContext) {
        while let Ok((id, v)) = self.to_audio.pop() {
            self.set_param(id, v);
        }
        // Order within a frame: silence, ends, starts (allocation-free).
        self.notes.sort_unstable_by_key(|e| {
            (
                e.frame,
                match e.kind {
                    NoteKind::AllOff => 0u8,
                    NoteKind::Off => 1,
                    NoteKind::On => 2,
                },
            )
        });
        if let Some(p) = self.proc.as_mut() {
            let block = Block { l, r, notes: &self.notes, params: &self.params, ctx, out: &mut self.from_audio };
            self.awake = as_audio_thread(|| p.process(block));
        }
        self.notes.clear();
        self.params.clear();
        // Whatever comes out must not poison the effects after it.
        for x in l.iter_mut().chain(r.iter_mut()) {
            *x = sanitize(*x);
        }
    }

    /// Renders an instrument block into `left` / `right`.
    pub fn render(&mut self, n: usize, ctx: &FxContext) {
        let (mut l, mut r) = ([0.0f32; BLOCK], [0.0f32; BLOCK]);
        self.process(&mut l[..n], &mut r[..n], ctx);
        self.left[..n].copy_from_slice(&l[..n]);
        self.right[..n].copy_from_slice(&r[..n]);
    }

    pub fn reset(&mut self) {
        self.notes.clear();
        if let Some(p) = self.proc.as_mut() {
            as_audio_thread(|| p.reset());
        }
    }
}

impl Drop for PluginRuntime {
    fn drop(&mut self) {
        if let Some(mut p) = self.proc.take() {
            // The engine no longer runs it, so this thread may play the
            // audio thread for the last call.
            as_audio_thread(|| p.stop());
            self.home.retired(self.serial, p);
        }
    }
}

#[cfg(test)]
mod test_plugin;
#[cfg(test)]
mod test_vst2;
#[cfg(test)]
mod test_vst3;

#[cfg(test)]
pub(crate) mod tests;
