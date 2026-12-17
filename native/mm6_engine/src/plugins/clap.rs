//! CLAP plugins (<https://github.com/free-audio/clap>, MIT), through the
//! raw bindings of `clap-sys`.
//!
//! Threads, as CLAP wants them: everything here runs on the plugin main
//! thread, except [`ClapProcessor`], which the engine drives. The host's
//! callbacks may come from any thread, so they only set flags in
//! [`Shared`]; [`ClapInstance::tick`] acts on them.

use std::cell::Cell;
use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr, CString};
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, ThreadId};
use std::time::{Duration, Instant};

use clap_sys::audio_buffer::clap_audio_buffer;
use clap_sys::entry::clap_plugin_entry;
use clap_sys::events::*;
use clap_sys::ext::audio_ports::*;
use clap_sys::ext::gui::*;
use clap_sys::ext::latency::*;
use clap_sys::ext::log::*;
use clap_sys::ext::note_ports::*;
use clap_sys::ext::params::*;
use clap_sys::ext::render::*;
use clap_sys::ext::state::*;
use clap_sys::ext::tail::*;
use clap_sys::ext::thread_check::*;
use clap_sys::ext::timer_support::*;
use clap_sys::factory::plugin_factory::{clap_plugin_factory, CLAP_PLUGIN_FACTORY_ID};
use clap_sys::fixedpoint::{CLAP_BEATTIME_FACTOR, CLAP_SECTIME_FACTOR};
use clap_sys::host::clap_host;
use clap_sys::id::clap_id;
use clap_sys::plugin::{clap_plugin, clap_plugin_descriptor};
use clap_sys::process::*;
use clap_sys::stream::{clap_istream, clap_ostream};
use clap_sys::version::{clap_version_is_compatible, CLAP_VERSION};
use rtrb::Producer;

use super::library::Library;
use super::{AudioEvent, Block, Instance, NoteEvent, NoteKind, ParamInfo, PluginInfo, Processor, Requests, MAX_NOTES, TO_AUDIO};
use crate::engine::BLOCK;
use crate::fx::FxContext;
use crate::PPQ;

/// Channels of one port we make room for; a plugin that wants more does
/// not fit a stereo mixer.
const MAX_PORT_CHANNELS: u32 = 64;
const MAX_PORTS: u32 = 64;
/// Parameters beyond this are left out (the plugin still has them).
const MAX_PARAMS: u32 = 20_000;

/// Text of a C string, or empty.
unsafe fn text(p: *const c_char) -> String {
    if p.is_null() {
        String::new()
    } else {
        // SAFETY (caller): a plugin's string ends with a zero.
        unsafe { CStr::from_ptr(p) }.to_string_lossy().trim().to_owned()
    }
}

/// Text in a fixed C buffer, which may lack its final zero.
fn fixed(buf: &[c_char]) -> String {
    let bytes: Vec<u8> = buf.iter().take_while(|c| **c != 0).map(|c| *c as u8).collect();
    String::from_utf8_lossy(&bytes).trim().to_owned()
}

// ---- the plugin file -----------------------------------------------------

/// An opened `.clap` file.
pub struct ClapModule {
    _library: Option<Library>,
    factory: *const clap_plugin_factory,
}

impl ClapModule {
    pub fn open(path: &str) -> anyhow::Result<Self> {
        #[cfg(test)]
        if let Some(entry) = super::tests::entry_for(path) {
            return Self::from_entry(entry, path, None);
        }
        let library = Library::open(path)?;
        let entry = library.symbol(c"clap_entry") as *const clap_plugin_entry;
        anyhow::ensure!(!entry.is_null(), "this is not a CLAP plugin");
        Self::from_entry(entry, path, Some(library))
    }

    fn from_entry(entry: *const clap_plugin_entry, path: &str, library: Option<Library>) -> anyhow::Result<Self> {
        let c_path = CString::new(path)?;
        // SAFETY: the entry is the one CLAP documents for this symbol.
        unsafe {
            let e = &*entry;
            anyhow::ensure!(clap_version_is_compatible(e.clap_version), "made for an unknown version of CLAP");
            anyhow::ensure!(e.init.is_some_and(|f| f(c_path.as_ptr())), "the plugin file could not be initialized");
            let factory = e.get_factory.map_or(null(), |f| f(CLAP_PLUGIN_FACTORY_ID.as_ptr())) as *const clap_plugin_factory;
            anyhow::ensure!(!factory.is_null(), "the file holds no plugins");
            Ok(Self { _library: library, factory })
        }
    }

    pub fn plugins(&self) -> Vec<PluginInfo> {
        // SAFETY: the factory lives as long as the library.
        unsafe {
            let f = &*self.factory;
            let n = f.get_plugin_count.map_or(0, |c| c(self.factory)).min(1024);
            (0..n).filter_map(|i| info(f.get_plugin_descriptor.map_or(null(), |d| d(self.factory, i)))).collect()
        }
    }
}

/// None for a descriptor that does not say what it describes.
unsafe fn info(d: *const clap_plugin_descriptor) -> Option<PluginInfo> {
    // SAFETY (caller): null or a descriptor of the factory.
    unsafe {
        let d = d.as_ref()?;
        let id = text(d.id);
        if id.is_empty() {
            return None;
        }
        let mut features = Vec::new();
        let mut p = d.features;
        while !p.is_null() && !(*p).is_null() && features.len() < 64 {
            features.push(text(*p));
            p = p.add(1);
        }
        let has = |f: &str| features.iter().any(|x| x == f);
        let instrument = has("instrument") || has("synthesizer");
        let name = text(d.name);
        Some(PluginInfo {
            name: if name.is_empty() { id.clone() } else { name },
            vendor: text(d.vendor),
            version: text(d.version),
            instrument,
            // One that says nothing is taken for an effect.
            effect: has("audio-effect") || has("analyzer") || !(instrument || has("note-effect") || has("note-detector")),
            features,
            id,
        })
    }
}

/// Every file opened so far, kept for good (see `library.rs`).
#[derive(Default)]
pub struct Modules(HashMap<String, Arc<ClapModule>>);

impl Modules {
    pub fn open(&mut self, path: &str) -> anyhow::Result<Arc<ClapModule>> {
        if let Some(m) = self.0.get(path) {
            return Ok(m.clone());
        }
        #[allow(clippy::arc_with_non_send_sync)] // shared by instances of one thread
        let m = Arc::new(ClapModule::open(path)?);
        self.0.insert(path.to_owned(), m.clone());
        Ok(m)
    }
}

// ---- the host as the plugin sees it --------------------------------------

struct Timer {
    id: clap_id,
    period: Duration,
    due: Instant,
}

/// What the callbacks leave behind. Reached through `clap_host.host_data`.
struct Shared {
    main_thread: ThreadId,
    callback: AtomicBool,
    restart: AtomicBool,
    /// The plugin wants to be run although its input is silent.
    flush: AtomicBool,
    dirty: AtomicBool,
    rescan_params: AtomicBool,
    rescan_values: AtomicBool,
    /// Width << 32 | height, 0 = none.
    resize: AtomicU64,
    show: AtomicBool,
    hide: AtomicBool,
    timers: Mutex<(clap_id, Vec<Timer>)>,
}

impl Shared {
    fn timers(&self) -> std::sync::MutexGuard<'_, (clap_id, Vec<Timer>)> {
        self.timers.lock().unwrap_or_else(|p| p.into_inner())
    }
}

/// The instance's `Shared` behind a host pointer.
unsafe fn shared<'a>(host: *const clap_host) -> Option<&'a Shared> {
    // SAFETY (caller): the host structure outlives its plugin.
    unsafe { host.as_ref().and_then(|h| (h.host_data as *const Shared).as_ref()) }
}

unsafe extern "C" fn host_extension(_host: *const clap_host, id: *const c_char) -> *const c_void {
    if id.is_null() {
        return null();
    }
    // SAFETY: an extension id ends with a zero.
    let id = unsafe { CStr::from_ptr(id) };
    fn ptr<T>(x: &'static T) -> *const c_void {
        (x as *const T).cast()
    }
    match id {
        i if i == CLAP_EXT_LOG => ptr(&HOST_LOG),
        i if i == CLAP_EXT_THREAD_CHECK => ptr(&HOST_THREAD_CHECK),
        i if i == CLAP_EXT_PARAMS => ptr(&HOST_PARAMS),
        i if i == CLAP_EXT_STATE => ptr(&HOST_STATE),
        i if i == CLAP_EXT_LATENCY => ptr(&HOST_LATENCY),
        i if i == CLAP_EXT_TAIL => ptr(&HOST_TAIL),
        i if i == CLAP_EXT_GUI => ptr(&HOST_GUI),
        i if i == CLAP_EXT_TIMER_SUPPORT => ptr(&HOST_TIMER),
        i if i == CLAP_EXT_AUDIO_PORTS => ptr(&HOST_AUDIO_PORTS),
        i if i == CLAP_EXT_NOTE_PORTS => ptr(&HOST_NOTE_PORTS),
        _ => null(),
    }
}

/// A callback that sets one flag.
macro_rules! flag {
    ($name:ident, $field:ident) => {
        unsafe extern "C" fn $name(host: *const clap_host) {
            // SAFETY: see `shared`.
            if let Some(s) = unsafe { shared(host) } {
                s.$field.store(true, Ordering::Release);
            }
        }
    };
}

flag!(host_request_restart, restart);
flag!(host_request_callback, callback);
// Processing starts as soon as the engine has the plugin; one that sleeps
// wakes up with the next block.
flag!(host_request_process, flush);
flag!(host_request_flush, flush);
flag!(host_mark_dirty, dirty);
flag!(host_latency_changed, restart);

unsafe extern "C" fn host_log(_host: *const clap_host, severity: clap_log_severity, msg: *const c_char) {
    // Never from the audio thread (no I/O there), and only what matters.
    if severity >= CLAP_LOG_ERROR && !super::on_audio_thread() {
        // SAFETY: a log message ends with a zero.
        eprintln!("plugin: {}", unsafe { text(msg) });
    }
}

unsafe extern "C" fn host_is_main(host: *const clap_host) -> bool {
    // SAFETY: see `shared`.
    unsafe { shared(host) }.is_some_and(|s| s.main_thread == thread::current().id()) && !super::on_audio_thread()
}

unsafe extern "C" fn host_is_audio(_host: *const clap_host) -> bool {
    super::on_audio_thread()
}

unsafe extern "C" fn host_params_rescan(host: *const clap_host, flags: clap_param_rescan_flags) {
    // SAFETY: see `shared`.
    if let Some(s) = unsafe { shared(host) } {
        if flags & (CLAP_PARAM_RESCAN_INFO | CLAP_PARAM_RESCAN_ALL) != 0 {
            s.rescan_params.store(true, Ordering::Release);
        }
        s.rescan_values.store(true, Ordering::Release);
    }
}

unsafe extern "C" fn host_params_clear(_host: *const clap_host, _id: clap_id, _flags: clap_param_clear_flags) {
    // The automation of a parameter that is gone does nothing; it stays in
    // the project in case the parameter comes back.
}

unsafe extern "C" fn host_gui_hints(_host: *const clap_host) {}

unsafe extern "C" fn host_gui_resize(host: *const clap_host, w: u32, h: u32) -> bool {
    if w == 0 || h == 0 || w > 16_384 || h > 16_384 {
        return false;
    }
    // SAFETY: see `shared`.
    unsafe { shared(host) }.is_some_and(|s| {
        s.resize.store((w as u64) << 32 | h as u64, Ordering::Release);
        true
    })
}

unsafe extern "C" fn host_gui_show(host: *const clap_host) -> bool {
    // SAFETY: see `shared`.
    unsafe { shared(host) }.is_some_and(|s| {
        s.show.store(true, Ordering::Release);
        true
    })
}

unsafe extern "C" fn host_gui_hide(host: *const clap_host) -> bool {
    // SAFETY: see `shared`.
    unsafe { shared(host) }.is_some_and(|s| {
        s.hide.store(true, Ordering::Release);
        true
    })
}

unsafe extern "C" fn host_gui_closed(host: *const clap_host, _destroyed: bool) {
    // SAFETY: see `shared`.
    unsafe { host_gui_hide(host) };
}

unsafe extern "C" fn host_register_timer(host: *const clap_host, period_ms: u32, id: *mut clap_id) -> bool {
    // SAFETY: see `shared`; `id` is the plugin's to fill.
    unsafe {
        let Some(s) = shared(host) else { return false };
        if id.is_null() {
            return false;
        }
        let period = Duration::from_millis(period_ms.max(10) as u64);
        let mut t = s.timers();
        t.0 += 1;
        let next = t.0;
        t.1.push(Timer { id: next, period, due: Instant::now() + period });
        *id = next;
        true
    }
}

unsafe extern "C" fn host_unregister_timer(host: *const clap_host, id: clap_id) -> bool {
    // SAFETY: see `shared`.
    let Some(s) = (unsafe { shared(host) }) else { return false };
    let mut t = s.timers();
    let before = t.1.len();
    t.1.retain(|x| x.id != id);
    t.1.len() != before
}

unsafe extern "C" fn host_rescan_supported(_host: *const clap_host, _flag: u32) -> bool {
    // Every change of ports goes through a restart, which reads them anew.
    true
}

unsafe extern "C" fn host_ports_rescan(host: *const clap_host, _flags: u32) {
    // SAFETY: see `shared`.
    unsafe { host_request_restart(host) };
}

unsafe extern "C" fn host_dialects(_host: *const clap_host) -> clap_note_dialect {
    CLAP_NOTE_DIALECT_CLAP | CLAP_NOTE_DIALECT_MIDI
}

static HOST_LOG: clap_host_log = clap_host_log { log: Some(host_log) };
static HOST_THREAD_CHECK: clap_host_thread_check =
    clap_host_thread_check { is_main_thread: Some(host_is_main), is_audio_thread: Some(host_is_audio) };
static HOST_PARAMS: clap_host_params =
    clap_host_params { rescan: Some(host_params_rescan), clear: Some(host_params_clear), request_flush: Some(host_request_flush) };
static HOST_STATE: clap_host_state = clap_host_state { mark_dirty: Some(host_mark_dirty) };
static HOST_LATENCY: clap_host_latency = clap_host_latency { changed: Some(host_latency_changed) };
static HOST_TAIL: clap_host_tail = clap_host_tail { changed: Some(host_request_flush) };
static HOST_GUI: clap_host_gui = clap_host_gui {
    resize_hints_changed: Some(host_gui_hints),
    request_resize: Some(host_gui_resize),
    request_show: Some(host_gui_show),
    request_hide: Some(host_gui_hide),
    closed: Some(host_gui_closed),
};
static HOST_TIMER: clap_host_timer_support =
    clap_host_timer_support { register_timer: Some(host_register_timer), unregister_timer: Some(host_unregister_timer) };
static HOST_AUDIO_PORTS: clap_host_audio_ports =
    clap_host_audio_ports { is_rescan_flag_supported: Some(host_rescan_supported), rescan: Some(host_ports_rescan) };
static HOST_NOTE_PORTS: clap_host_note_ports = clap_host_note_ports { supported_dialects: Some(host_dialects), rescan: Some(host_ports_rescan) };

// ---- event lists ---------------------------------------------------------

#[derive(Clone, Copy)]
#[repr(C)]
union Event {
    note: clap_event_note,
    midi: clap_event_midi,
    param: clap_event_param_value,
}

// SAFETY: the only pointer inside is a parameter cookie, always null here.
unsafe impl Send for Event {}

/// Events for one call into the plugin. Allocates once, when it is made.
struct Events(Vec<Event>);

impl Events {
    fn new() -> Self {
        Self(Vec::with_capacity(MAX_NOTES + TO_AUDIO))
    }

    fn header<T>(time: u32, kind: clap_event_type) -> clap_event_header {
        clap_event_header { size: std::mem::size_of::<T>() as u32, time, space_id: CLAP_CORE_EVENT_SPACE_ID, type_: kind, flags: 0 }
    }

    fn push(&mut self, e: Event) {
        if self.0.len() < self.0.capacity() {
            self.0.push(e);
        }
    }

    fn param(&mut self, id: u32, value: f64) {
        let header = Self::header::<clap_event_param_value>(0, CLAP_EVENT_PARAM_VALUE);
        self.push(Event {
            param: clap_event_param_value { header, param_id: id, cookie: null_mut(), note_id: -1, port_index: -1, channel: -1, key: -1, value },
        });
    }

    fn note(&mut self, e: &NoteEvent, midi: bool) {
        let time = e.frame;
        if midi {
            let velocity = (e.velocity.clamp(0.0, 1.0) * 127.0).round().max(1.0) as u8;
            let data = match e.kind {
                NoteKind::On => [0x90, e.key, velocity],
                NoteKind::Off => [0x80, e.key, 0],
                // Controller 120: all sound off.
                NoteKind::AllOff => [0xB0, 120, 0],
            };
            let header = Self::header::<clap_event_midi>(time, CLAP_EVENT_MIDI);
            return self.push(Event { midi: clap_event_midi { header, port_index: 0, data } });
        }
        let (kind, channel, key) = match e.kind {
            NoteKind::On => (CLAP_EVENT_NOTE_ON, 0, e.key as i16),
            NoteKind::Off => (CLAP_EVENT_NOTE_OFF, 0, e.key as i16),
            NoteKind::AllOff => (CLAP_EVENT_NOTE_CHOKE, -1, -1),
        };
        let header = Self::header::<clap_event_note>(time, kind);
        self.push(Event { note: clap_event_note { header, note_id: -1, port_index: 0, channel, key, velocity: e.velocity as f64 } });
    }

    /// The list as the plugin reads it; valid while `self` stays as it is.
    fn list(&self) -> clap_input_events {
        clap_input_events { ctx: (&self.0 as *const Vec<Event>).cast_mut().cast(), size: Some(events_size), get: Some(events_get) }
    }
}

unsafe extern "C" fn events_size(list: *const clap_input_events) -> u32 {
    // SAFETY: `ctx` is the vector `Events::list` was made from.
    unsafe {
        let v = &*((*list).ctx as *const Vec<Event>);
        v.len() as u32
    }
}

unsafe extern "C" fn events_get(list: *const clap_input_events, index: u32) -> *const clap_event_header {
    // SAFETY: as above; every event starts with its header.
    unsafe {
        let v = &*((*list).ctx as *const Vec<Event>);
        v.get(index as usize).map_or(null(), |e| (e as *const Event).cast())
    }
}

/// Reads an event the plugin sends.
unsafe fn audio_event(e: *const clap_event_header) -> Option<AudioEvent> {
    // SAFETY (caller): an event of the type its header names.
    unsafe {
        let h = e.as_ref()?;
        if h.space_id != CLAP_CORE_EVENT_SPACE_ID {
            return None;
        }
        match h.type_ {
            CLAP_EVENT_PARAM_VALUE => {
                let p = &*(e as *const clap_event_param_value);
                Some(AudioEvent::Value(p.param_id, p.value))
            }
            CLAP_EVENT_PARAM_GESTURE_BEGIN => Some(AudioEvent::GestureBegin((*(e as *const clap_event_param_gesture)).param_id)),
            CLAP_EVENT_PARAM_GESTURE_END => Some(AudioEvent::GestureEnd((*(e as *const clap_event_param_gesture)).param_id)),
            _ => None,
        }
    }
}

unsafe extern "C" fn push_to_ring(list: *const clap_output_events, e: *const clap_event_header) -> bool {
    // SAFETY: `ctx` is the producer `ClapProcessor::process` put there.
    unsafe {
        let ring = &mut *((*list).ctx as *mut Producer<AudioEvent>);
        audio_event(e).is_none_or(|e| ring.push(e).is_ok())
    }
}

unsafe extern "C" fn push_to_vec(list: *const clap_output_events, e: *const clap_event_header) -> bool {
    // SAFETY: `ctx` is the vector `ClapInstance::flush` put there.
    unsafe {
        let v = &mut *((*list).ctx as *mut Vec<AudioEvent>);
        v.extend(audio_event(e));
        true
    }
}

// ---- the instance --------------------------------------------------------

struct Ext {
    params: Option<&'static clap_plugin_params>,
    state: Option<&'static clap_plugin_state>,
    latency: Option<&'static clap_plugin_latency>,
    tail: Option<&'static clap_plugin_tail>,
    render: Option<&'static clap_plugin_render>,
    audio_ports: Option<&'static clap_plugin_audio_ports>,
    note_ports: Option<&'static clap_plugin_note_ports>,
    gui: Option<&'static clap_plugin_gui>,
    timer: Option<&'static clap_plugin_timer_support>,
}

pub struct ClapInstance {
    info: PluginInfo,
    plugin: *const clap_plugin,
    ext: Ext,
    active: Cell<bool>,
    gui: Cell<bool>,
    flushed: Cell<Vec<AudioEvent>>,
    // Dropped after the plugin is destroyed (see `drop`).
    shared: Arc<Shared>,
    _host: Box<clap_host>,
    _module: Arc<ClapModule>,
}

impl ClapInstance {
    pub fn create(module: &Arc<ClapModule>, id: &str) -> anyhow::Result<Self> {
        let info = module.plugins().into_iter().find(|p| p.id == id).ok_or_else(|| anyhow::anyhow!("the file no longer holds this plugin"))?;
        let shared = Arc::new(Shared {
            main_thread: thread::current().id(),
            callback: AtomicBool::new(false),
            restart: AtomicBool::new(false),
            flush: AtomicBool::new(false),
            dirty: AtomicBool::new(false),
            rescan_params: AtomicBool::new(false),
            rescan_values: AtomicBool::new(false),
            resize: AtomicU64::new(0),
            show: AtomicBool::new(false),
            hide: AtomicBool::new(false),
            timers: Mutex::new((0, Vec::new())),
        });
        let host = Box::new(clap_host {
            clap_version: CLAP_VERSION,
            host_data: Arc::as_ptr(&shared).cast_mut().cast(),
            name: c"Music Maker 6".as_ptr(),
            vendor: c"6arshid".as_ptr(),
            url: c"https://www.6arshid.com".as_ptr(),
            version: c"1.0.0".as_ptr(),
            get_extension: Some(host_extension),
            request_restart: Some(host_request_restart),
            request_process: Some(host_request_process),
            request_callback: Some(host_request_callback),
        });
        let c_id = CString::new(id)?;
        // SAFETY: the calls CLAP prescribes, in its order, on this thread.
        unsafe {
            let f = &*module.factory;
            let plugin = f.create_plugin.map_or(null(), |c| c(module.factory, &*host, c_id.as_ptr()));
            anyhow::ensure!(!plugin.is_null(), "the plugin could not be created");
            let p = &*plugin;
            if !p.init.is_some_and(|f| f(plugin)) {
                if let Some(d) = p.destroy {
                    d(plugin);
                }
                anyhow::bail!("the plugin could not be initialized");
            }
            let get = |id: &CStr| p.get_extension.map_or(null(), |f| f(plugin, id.as_ptr()));
            let ext = Ext {
                params: (get(CLAP_EXT_PARAMS) as *const clap_plugin_params).as_ref(),
                state: (get(CLAP_EXT_STATE) as *const clap_plugin_state).as_ref(),
                latency: (get(CLAP_EXT_LATENCY) as *const clap_plugin_latency).as_ref(),
                tail: (get(CLAP_EXT_TAIL) as *const clap_plugin_tail).as_ref(),
                render: (get(CLAP_EXT_RENDER) as *const clap_plugin_render).as_ref(),
                audio_ports: (get(CLAP_EXT_AUDIO_PORTS) as *const clap_plugin_audio_ports).as_ref(),
                note_ports: (get(CLAP_EXT_NOTE_PORTS) as *const clap_plugin_note_ports).as_ref(),
                gui: (get(CLAP_EXT_GUI) as *const clap_plugin_gui).as_ref(),
                timer: (get(CLAP_EXT_TIMER_SUPPORT) as *const clap_plugin_timer_support).as_ref(),
            };
            Ok(Self {
                info,
                plugin,
                ext,
                active: Cell::new(false),
                gui: Cell::new(false),
                flushed: Cell::new(Vec::new()),
                shared,
                _host: host,
                _module: module.clone(),
            })
        }
    }

    /// Channel counts of the ports in one direction, and which is the main
    /// one. Without the extension a plugin has no audio there.
    fn ports(&self, input: bool) -> (Vec<u32>, Option<usize>) {
        let mut list = Vec::new();
        let mut main = None;
        let Some(ext) = self.ext.audio_ports else { return (list, main) };
        // SAFETY: main thread, plugin not active.
        unsafe {
            let n = ext.count.map_or(0, |f| f(self.plugin, input)).min(MAX_PORTS);
            for i in 0..n {
                let mut info: clap_audio_port_info = std::mem::zeroed();
                let known = ext.get.is_some_and(|f| f(self.plugin, i, input, &mut info));
                if known && info.flags & CLAP_AUDIO_PORT_IS_MAIN != 0 && main.is_none() {
                    main = Some(list.len());
                }
                list.push(if known { info.channel_count.min(MAX_PORT_CHANNELS) } else { 0 });
            }
        }
        let first = list.iter().position(|c| *c > 0);
        (list, main.or(first))
    }

    /// Whether notes have to be sent as MIDI.
    fn wants_midi(&self) -> bool {
        let Some(ext) = self.ext.note_ports else { return false };
        // SAFETY: main thread.
        unsafe {
            let mut info: clap_note_port_info = std::mem::zeroed();
            ext.count.is_some_and(|f| f(self.plugin, true) > 0)
                && ext.get.is_some_and(|f| f(self.plugin, 0, true, &mut info))
                && info.supported_dialects & CLAP_NOTE_DIALECT_CLAP == 0
                && info.supported_dialects & CLAP_NOTE_DIALECT_MIDI != 0
        }
    }

    /// Exchanges parameter changes with an inactive plugin.
    fn flush(&self, values: &[(u32, f64)]) {
        let Some(f) = self.ext.params.and_then(|p| p.flush) else { return };
        let mut events = Events::new();
        for (id, v) in values {
            events.param(*id, *v);
        }
        let mut out = self.flushed.take();
        let list = events.list();
        let sink = clap_output_events { ctx: (&mut out as *mut Vec<AudioEvent>).cast(), try_push: Some(push_to_vec) };
        // SAFETY: main thread, not active; both lists live through the call.
        unsafe { f(self.plugin, &list, &sink) };
        self.flushed.set(out);
    }
}

impl Instance for ClapInstance {
    fn info(&self) -> &PluginInfo {
        &self.info
    }

    fn params(&self) -> Vec<ParamInfo> {
        let Some(ext) = self.ext.params else { return Vec::new() };
        // SAFETY: main thread; the structure is the plugin's to fill.
        unsafe {
            let n = ext.count.map_or(0, |f| f(self.plugin)).min(MAX_PARAMS);
            (0..n)
                .filter_map(|i| {
                    let mut p: clap_param_info = std::mem::zeroed();
                    if !ext.get_info.is_some_and(|f| f(self.plugin, i, &mut p)) {
                        return None;
                    }
                    let finite = |v: f64, or: f64| if v.is_finite() { v } else { or };
                    let min = finite(p.min_value, 0.0);
                    Some(ParamInfo {
                        id: p.id,
                        name: fixed(&p.name),
                        group: fixed(&p.module).trim_matches('/').to_owned(),
                        min,
                        max: finite(p.max_value, min + 1.0).max(min),
                        default: finite(p.default_value, min),
                        stepped: p.flags & (CLAP_PARAM_IS_STEPPED | CLAP_PARAM_IS_ENUM) != 0,
                        hidden: p.flags & CLAP_PARAM_IS_HIDDEN != 0,
                        read_only: p.flags & CLAP_PARAM_IS_READONLY != 0,
                        automatable: p.flags & CLAP_PARAM_IS_AUTOMATABLE != 0,
                    })
                })
                .collect()
        }
    }

    fn param_value(&self, id: u32) -> Option<f64> {
        let get = self.ext.params?.get_value?;
        let mut v = 0.0;
        // SAFETY: main thread.
        (unsafe { get(self.plugin, id, &mut v) } && v.is_finite()).then_some(v)
    }

    fn param_text(&self, id: u32, value: f64) -> Option<String> {
        let f = self.ext.params?.value_to_text?;
        let mut buf = [0 as c_char; 256];
        // SAFETY: the plugin writes at most the size it is told.
        (unsafe { f(self.plugin, id, value, buf.as_mut_ptr(), buf.len() as u32) }).then(|| fixed(&buf))
    }

    fn param_parse(&self, id: u32, text: &str) -> Option<f64> {
        let f = self.ext.params?.text_to_value?;
        let t = CString::new(text).ok()?;
        let mut v = 0.0;
        // SAFETY: main thread.
        (unsafe { f(self.plugin, id, t.as_ptr(), &mut v) } && v.is_finite()).then_some(v)
    }

    fn set_params(&self, values: &[(u32, f64)]) {
        if !self.active.get() && !values.is_empty() {
            self.flush(values);
        }
    }

    fn take_events(&self) -> Vec<AudioEvent> {
        self.flushed.take()
    }

    fn save_state(&self) -> anyhow::Result<Vec<u8>> {
        let Some(save) = self.ext.state.and_then(|s| s.save) else { return Ok(Vec::new()) };
        let mut out = Vec::new();
        let stream = clap_ostream { ctx: (&mut out as *mut Vec<u8>).cast(), write: Some(stream_write) };
        // SAFETY: the stream lives through the call.
        anyhow::ensure!(unsafe { save(self.plugin, &stream) }, "the plugin could not save its settings");
        Ok(out)
    }

    fn load_state(&self, state: &[u8]) -> anyhow::Result<()> {
        let Some(load) = self.ext.state.and_then(|s| s.load) else { return Ok(()) };
        let mut rest = state;
        let stream = clap_istream { ctx: (&mut rest as *mut &[u8]).cast(), read: Some(stream_read) };
        // SAFETY: the stream lives through the call.
        anyhow::ensure!(unsafe { load(self.plugin, &stream) }, "the plugin could not read its settings");
        Ok(())
    }

    fn activate(&self, sample_rate: u32, offline: bool) -> anyhow::Result<Box<dyn Processor>> {
        anyhow::ensure!(!self.active.get(), "already active");
        // SAFETY: main thread, not active.
        unsafe {
            if let Some(set) = self.ext.render.and_then(|r| r.set) {
                set(self.plugin, if offline { CLAP_RENDER_OFFLINE } else { CLAP_RENDER_REALTIME });
            }
            let (ins, main_in) = self.ports(true);
            let (outs, main_out) = self.ports(false);
            let midi = self.wants_midi();
            let on = (*self.plugin).activate.is_some_and(|f| f(self.plugin, sample_rate as f64, 1, BLOCK as u32));
            anyhow::ensure!(on, "the plugin refused {sample_rate} Hz");
            self.active.set(true);
            self.shared.restart.store(false, Ordering::Release);
            Ok(Box::new(ClapProcessor::new(self, &ins, main_in, &outs, main_out, midi)))
        }
    }

    fn deactivate(&self) {
        if self.active.replace(false) {
            // SAFETY: main thread; the processor was stopped before.
            unsafe {
                if let Some(f) = (*self.plugin).deactivate {
                    f(self.plugin);
                }
            }
        }
    }

    fn latency(&self) -> u32 {
        // SAFETY: main thread, active.
        self.ext.latency.and_then(|l| l.get).map_or(0, |f| unsafe { f(self.plugin) })
    }

    fn tick(&self) {
        // SAFETY: main thread throughout; no lock is held while calling.
        unsafe {
            if self.shared.callback.swap(false, Ordering::AcqRel) {
                if let Some(f) = (*self.plugin).on_main_thread {
                    f(self.plugin);
                }
            }
            if let Some(f) = self.ext.timer.and_then(|t| t.on_timer) {
                let now = Instant::now();
                let mut due = Vec::new();
                for t in self.shared.timers().1.iter_mut().filter(|t| t.due <= now) {
                    t.due = now + t.period;
                    due.push(t.id);
                }
                for id in due {
                    f(self.plugin, id);
                }
            }
        }
        // While the engine runs the plugin, it exchanges the parameters.
        if !self.active.get() && self.shared.flush.swap(false, Ordering::AcqRel) {
            self.flush(&[]);
        }
    }

    fn take_requests(&self) -> Requests {
        let take = |f: &AtomicBool| f.swap(false, Ordering::AcqRel);
        let s = &self.shared;
        let size = s.resize.swap(0, Ordering::AcqRel);
        let (show, hide) = (take(&s.show), take(&s.hide));
        Requests {
            restart: take(&s.restart),
            params_changed: take(&s.rescan_params),
            values_changed: take(&s.rescan_values),
            dirty: take(&s.dirty),
            gui_resize: (size != 0).then_some(((size >> 32) as u32, size as u32)),
            gui_show: if hide { Some(false) } else { show.then_some(true) },
        }
    }

    fn has_gui(&self) -> bool {
        // SAFETY: main thread.
        self.ext.gui.and_then(|g| g.is_api_supported).is_some_and(|f| unsafe { f(self.plugin, CLAP_WINDOW_API_WIN32.as_ptr(), false) })
    }

    fn gui_open(&self, parent: usize, scale: f64) -> anyhow::Result<(u32, u32)> {
        let gui = self.ext.gui.ok_or_else(|| anyhow::anyhow!("the plugin has no window"))?;
        let api = CLAP_WINDOW_API_WIN32.as_ptr();
        // SAFETY: the order of calls CLAP prescribes for an embedded window.
        unsafe {
            anyhow::ensure!(gui.create.is_some_and(|f| f(self.plugin, api, false)), "the plugin could not open its window");
            self.gui.set(true);
            if let Some(f) = gui.set_scale {
                f(self.plugin, scale);
            }
            let (mut w, mut h) = (0, 0);
            if !gui.get_size.is_some_and(|f| f(self.plugin, &mut w, &mut h)) || w == 0 || h == 0 {
                (w, h) = (640, 400);
            }
            let window = clap_window { api, specific: clap_window_handle { win32: parent as *mut c_void } };
            if !gui.set_parent.is_some_and(|f| f(self.plugin, &window)) {
                self.gui_close();
                anyhow::bail!("the plugin could not open its window");
            }
            if let Some(f) = gui.show {
                f(self.plugin);
            }
            Ok((w.min(16_384), h.min(16_384)))
        }
    }

    fn gui_close(&self) {
        if self.gui.replace(false) {
            if let Some(g) = self.ext.gui {
                // SAFETY: main thread, created before.
                unsafe {
                    if let Some(f) = g.hide {
                        f(self.plugin);
                    }
                    if let Some(f) = g.destroy {
                        f(self.plugin);
                    }
                }
            }
        }
    }

    fn gui_resizable(&self) -> bool {
        // SAFETY: main thread, created before.
        self.gui.get() && self.ext.gui.and_then(|g| g.can_resize).is_some_and(|f| unsafe { f(self.plugin) })
    }

    fn gui_adjust(&self, w: u32, h: u32) -> (u32, u32) {
        let (mut a, mut b) = (w.max(1), h.max(1));
        match self.ext.gui.and_then(|g| g.adjust_size) {
            // SAFETY: main thread, created before.
            Some(f) if self.gui.get() && unsafe { f(self.plugin, &mut a, &mut b) } && a > 0 && b > 0 => (a, b),
            _ => (w, h),
        }
    }

    fn gui_resize(&self, w: u32, h: u32) {
        if let Some(f) = self.ext.gui.and_then(|g| g.set_size).filter(|_| self.gui.get()) {
            // SAFETY: main thread, created before.
            unsafe { f(self.plugin, w, h) };
        }
    }

    fn gui_scale(&self, scale: f64) {
        if let Some(f) = self.ext.gui.and_then(|g| g.set_scale).filter(|_| self.gui.get()) {
            // SAFETY: main thread, created before.
            unsafe { f(self.plugin, scale) };
        }
    }
}

impl Drop for ClapInstance {
    fn drop(&mut self) {
        self.gui_close();
        self.deactivate();
        // SAFETY: the last call; host and module are dropped afterwards.
        unsafe {
            if let Some(f) = (*self.plugin).destroy {
                f(self.plugin);
            }
        }
    }
}

unsafe extern "C" fn stream_write(s: *const clap_ostream, data: *const c_void, size: u64) -> i64 {
    // SAFETY: `ctx` is the vector of `save_state`; the plugin owns `data`.
    unsafe {
        let out = &mut *((*s).ctx as *mut Vec<u8>);
        if size == 0 {
            return 0;
        }
        if data.is_null() {
            return -1;
        }
        out.extend_from_slice(std::slice::from_raw_parts(data as *const u8, size as usize));
        size as i64
    }
}

unsafe extern "C" fn stream_read(s: *const clap_istream, data: *mut c_void, size: u64) -> i64 {
    // SAFETY: `ctx` is the slice of `load_state`; the plugin owns `data`.
    unsafe {
        let rest = &mut *((*s).ctx as *mut &[u8]);
        let n = (size as usize).min(rest.len());
        if n == 0 {
            return 0;
        }
        if data.is_null() {
            return -1;
        }
        std::ptr::copy_nonoverlapping(rest.as_ptr(), data as *mut u8, n);
        *rest = &rest[n..];
        n as i64
    }
}

// ---- the audio thread ----------------------------------------------------

/// The buffers of one direction. The pointers in `raw` lead into
/// `channels` and those into `data`; their storage never moves after `new`.
struct Ports {
    data: Vec<f32>,
    _channels: Vec<*mut f32>,
    raw: Vec<clap_audio_buffer>,
    /// Port → (first channel, channel count).
    layout: Vec<(usize, usize)>,
    main: Option<usize>,
}

impl Ports {
    fn new(counts: &[u32], main: Option<usize>) -> Self {
        let total: usize = counts.iter().map(|c| *c as usize).sum();
        let mut data = vec![0.0f32; total * BLOCK];
        let base = data.as_mut_ptr();
        // SAFETY: every offset is inside `data`.
        let mut channels: Vec<*mut f32> = (0..total).map(|c| unsafe { base.add(c * BLOCK) }).collect();
        let mut raw = Vec::new();
        let mut layout = Vec::new();
        let mut first = 0usize;
        for c in counts.iter().map(|c| *c as usize) {
            // SAFETY: `first + c` ≤ `total`.
            let data32 = if c == 0 { null_mut() } else { unsafe { channels.as_mut_ptr().add(first) } };
            raw.push(clap_audio_buffer { data32, data64: null_mut(), channel_count: c as u32, latency: 0, constant_mask: 0 });
            layout.push((first, c));
            first += c;
        }
        Self { data, _channels: channels, raw, layout, main }
    }

    fn channel(&mut self, c: usize, n: usize) -> &mut [f32] {
        &mut self.data[c * BLOCK..c * BLOCK + n]
    }

    /// Writes a stereo signal into port `p` (mono ports get the middle).
    fn feed(&mut self, p: usize, l: &[f32], r: &[f32]) {
        let (first, count) = self.layout[p];
        let n = l.len();
        match count {
            0 => {}
            1 => {
                for (x, (a, b)) in self.channel(first, n).iter_mut().zip(l.iter().zip(r)) {
                    *x = 0.5 * (a + b);
                }
            }
            _ => {
                self.channel(first, n).copy_from_slice(l);
                self.channel(first + 1, n).copy_from_slice(r);
            }
        }
    }

    /// Reads port `p` as stereo (a port without channels changes nothing).
    fn read(&mut self, p: usize, l: &mut [f32], r: &mut [f32]) {
        let (first, count) = self.layout[p];
        let n = l.len();
        match count {
            0 => {}
            1 => {
                l.copy_from_slice(self.channel(first, n));
                r.copy_from_slice(l);
            }
            _ => {
                l.copy_from_slice(self.channel(first, n));
                r.copy_from_slice(self.channel(first + 1, n));
            }
        }
    }
}

struct ClapProcessor {
    plugin: *const clap_plugin,
    shared: Arc<Shared>,
    tail: Option<unsafe extern "C" fn(*const clap_plugin) -> u32>,
    started: bool,
    /// It refused to start: it stays silent (an effect lets through).
    refused: bool,
    ins: Ports,
    outs: Ports,
    /// Second input, the sidechain of dynamics plugins.
    sidechain: Option<usize>,
    midi: bool,
    events: Events,
    steady: i64,
    /// Frames since the input was last heard.
    quiet: u64,
}

// SAFETY: one thread at a time uses it, which is all the pointers need; the
// plugin outlives it because the host destroys an instance only after its
// processor came back.
unsafe impl Send for ClapProcessor {}

impl ClapProcessor {
    fn new(i: &ClapInstance, ins: &[u32], main_in: Option<usize>, outs: &[u32], main_out: Option<usize>, midi: bool) -> Self {
        let sidechain = (0..ins.len()).find(|p| Some(*p) != main_in && ins[*p] > 0);
        Self {
            plugin: i.plugin,
            shared: i.shared.clone(),
            tail: i.ext.tail.and_then(|t| t.get),
            started: false,
            refused: false,
            ins: Ports::new(ins, main_in),
            outs: Ports::new(outs, main_out),
            sidechain,
            midi,
            events: Events::new(),
            steady: 0,
            quiet: 0,
        }
    }
}

/// The transport as CLAP describes it.
fn transport(ctx: &FxContext) -> clap_event_transport {
    let beats = ctx.position.max(0.0) / PPQ as f64;
    let seconds = beats * 60.0 / ctx.tempo.max(1.0);
    let bar = 4.0 * ctx.numerator.max(1) as f64 / ctx.denominator.max(1) as f64;
    let number = (beats / bar).floor();
    let fix = |v: f64, k: i64| (v * k as f64).round() as i64;
    let playing = if ctx.playing { CLAP_TRANSPORT_IS_PLAYING } else { 0 };
    clap_event_transport {
        header: Events::header::<clap_event_transport>(0, CLAP_EVENT_TRANSPORT),
        flags: CLAP_TRANSPORT_HAS_TEMPO
            | CLAP_TRANSPORT_HAS_BEATS_TIMELINE
            | CLAP_TRANSPORT_HAS_SECONDS_TIMELINE
            | CLAP_TRANSPORT_HAS_TIME_SIGNATURE
            | playing,
        song_pos_beats: fix(beats, CLAP_BEATTIME_FACTOR),
        song_pos_seconds: fix(seconds, CLAP_SECTIME_FACTOR),
        tempo: ctx.tempo,
        tempo_inc: 0.0,
        loop_start_beats: 0,
        loop_end_beats: 0,
        loop_start_seconds: 0,
        loop_end_seconds: 0,
        bar_start: fix(number * bar, CLAP_BEATTIME_FACTOR),
        bar_number: number as i32,
        tsig_num: ctx.numerator.clamp(1, 999) as u16,
        tsig_denom: ctx.denominator.clamp(1, 999) as u16,
    }
}

impl Processor for ClapProcessor {
    fn process(&mut self, b: Block) -> bool {
        let Block { l, r, notes, params, ctx, out } = b;
        let n = l.len();
        if n == 0 {
            return true;
        }
        // SAFETY: audio thread (the caller says so), plugin active; every
        // buffer and list lives through the call.
        unsafe {
            let p = &*self.plugin;
            if self.refused {
                return false;
            }
            if !self.started {
                self.started = p.start_processing.is_none_or(|f| f(self.plugin));
                if !self.started {
                    self.refused = true;
                    return false;
                }
            }
            let silent = l.iter().chain(r.iter()).all(|x| *x == 0.0) && notes.is_empty();
            self.quiet = if silent { self.quiet.saturating_add(n as u64) } else { 0 };
            self.shared.flush.store(false, Ordering::Release);

            if let Some(m) = self.ins.main {
                self.ins.feed(m, l, r);
            }
            if let Some(s) = self.sidechain {
                self.ins.feed(s, &ctx.sc_l[..n], &ctx.sc_r[..n]);
            }
            self.outs.data.fill(0.0);
            for b in self.outs.raw.iter_mut() {
                b.constant_mask = 0;
            }

            self.events.0.clear();
            for (id, v) in params {
                self.events.param(*id, *v);
            }
            for e in notes {
                let e = NoteEvent { frame: e.frame.min(n as u32 - 1), ..*e };
                self.events.note(&e, self.midi);
            }
            let in_events = self.events.list();
            let out_events = clap_output_events { ctx: (out as *mut Producer<AudioEvent>).cast(), try_push: Some(push_to_ring) };
            let t = transport(ctx);
            let process = clap_process {
                steady_time: self.steady,
                frames_count: n as u32,
                transport: &t,
                audio_inputs: self.ins.raw.as_ptr(),
                audio_outputs: self.outs.raw.as_mut_ptr(),
                audio_inputs_count: self.ins.raw.len() as u32,
                audio_outputs_count: self.outs.raw.len() as u32,
                in_events: &in_events,
                out_events: &out_events,
            };
            let status = p.process.map_or(CLAP_PROCESS_ERROR, |f| f(self.plugin, &process));
            self.steady += n as i64;
            if status == CLAP_PROCESS_ERROR {
                // Its output means nothing: the signal passes through.
                return false;
            }
            if let Some(m) = self.outs.main {
                self.outs.read(m, l, r);
            }
            match status {
                CLAP_PROCESS_SLEEP => false,
                CLAP_PROCESS_CONTINUE_IF_NOT_QUIET => l.iter().chain(r.iter()).any(|x| x.abs() > 1e-6),
                CLAP_PROCESS_TAIL => {
                    let tail = self.tail.map_or(0, |f| f(self.plugin));
                    tail >= i32::MAX as u32 || self.quiet < tail as u64
                }
                _ => true,
            }
        }
    }

    fn wanted(&self) -> bool {
        self.shared.flush.load(Ordering::Acquire)
    }

    fn reset(&mut self) {
        self.quiet = 0;
        if self.started {
            // SAFETY: audio thread, active.
            unsafe {
                if let Some(f) = (*self.plugin).reset {
                    f(self.plugin);
                }
            }
        }
    }

    fn stop(&mut self) {
        if self.started {
            self.started = false;
            // SAFETY: the engine is done with it; this thread stands in.
            unsafe {
                if let Some(f) = (*self.plugin).stop_processing {
                    f(self.plugin);
                }
            }
        }
    }
}
