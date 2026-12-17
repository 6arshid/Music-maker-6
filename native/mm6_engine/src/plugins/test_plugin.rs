//! Small CLAP plugins of our own to test the host with: compiled into the
//! engine's tests, and as a real `.clap` file by `examples/mm6_test_clap.rs`.
//! Never part of the app.
//!
//! - `mm6.test.gain`: an effect. Gain, a stepped mode, a latency that can be
//!   changed, and a "nudge" that reports a move of the gain as if the user
//!   had made it. Mode 1 plays its sidechain input instead of its main one.
//! - `mm6.test.tone`: an instrument that plays a constant level per note.
//! - `mm6.test.midi`: the same, for notes that come as MIDI.
//! - `mm6.test.refuse`: cannot be initialized.

use std::ffi::{c_char, c_void, CStr};
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicI64, AtomicU32, AtomicU64, AtomicUsize, Ordering};

use clap_sys::entry::clap_plugin_entry;
use clap_sys::events::*;
use clap_sys::ext::audio_ports::*;
use clap_sys::ext::gui::*;
use clap_sys::ext::latency::*;
use clap_sys::ext::note_ports::*;
use clap_sys::ext::params::*;
use clap_sys::ext::state::*;
use clap_sys::ext::thread_check::*;
use clap_sys::factory::plugin_factory::{clap_plugin_factory, CLAP_PLUGIN_FACTORY_ID};
use clap_sys::host::clap_host;
use clap_sys::id::{clap_id, CLAP_INVALID_ID};
use clap_sys::plugin::{clap_plugin, clap_plugin_descriptor};
use clap_sys::process::*;
use clap_sys::stream::{clap_istream, clap_ostream};
use clap_sys::version::CLAP_VERSION;

pub const GAIN: &str = "mm6.test.gain";
pub const TONE: &str = "mm6.test.tone";
pub const MIDI: &str = "mm6.test.midi";
pub const REFUSE: &str = "mm6.test.refuse";

pub const P_GAIN: u32 = 11;
pub const P_MODE: u32 = 22;
pub const P_DELAY: u32 = 33;
pub const P_NUDGE: u32 = 44;
pub const P_LEVEL: u32 = 55;

/// Instances that exist.
pub static LIVE: AtomicUsize = AtomicUsize::new(0);
/// Calls that came on the wrong thread or in the wrong order.
pub static WRONG: AtomicUsize = AtomicUsize::new(0);
/// Song position (ticks of 960) the last block was told, and its tempo.
pub static BEATS: AtomicI64 = AtomicI64::new(0);

struct Desc(clap_plugin_descriptor);
struct Features([*const c_char; 3]);
// SAFETY: constant data.
unsafe impl Sync for Desc {}
unsafe impl Sync for Features {}

static EFFECT: Features = Features([c"audio-effect".as_ptr(), c"stereo".as_ptr(), null()]);
static SYNTH: Features = Features([c"instrument".as_ptr(), c"synthesizer".as_ptr(), null()]);

const fn desc(id: &'static CStr, name: &'static CStr, features: &'static Features) -> Desc {
    Desc(clap_plugin_descriptor {
        clap_version: CLAP_VERSION,
        id: id.as_ptr(),
        name: name.as_ptr(),
        vendor: c"6arshid".as_ptr(),
        url: c"".as_ptr(),
        manual_url: c"".as_ptr(),
        support_url: c"".as_ptr(),
        version: c"1.0".as_ptr(),
        description: c"For testing the host".as_ptr(),
        features: features.0.as_ptr(),
    })
}

static LIST: [Desc; 4] = [
    desc(c"mm6.test.gain", c"Test Gain", &EFFECT),
    desc(c"mm6.test.tone", c"Test Tone", &SYNTH),
    desc(c"mm6.test.midi", c"Test MIDI Tone", &SYNTH),
    desc(c"mm6.test.refuse", c"Test Refusal", &EFFECT),
];

pub static ENTRY: clap_plugin_entry = ENTRY_VALUE;

pub const ENTRY_VALUE: clap_plugin_entry =
    clap_plugin_entry { clap_version: CLAP_VERSION, init: Some(entry_init), deinit: Some(entry_deinit), get_factory: Some(entry_factory) };

unsafe extern "C" fn entry_init(_path: *const c_char) -> bool {
    true
}

unsafe extern "C" fn entry_deinit() {}

unsafe extern "C" fn entry_factory(id: *const c_char) -> *const c_void {
    static FACTORY: clap_plugin_factory =
        clap_plugin_factory { get_plugin_count: Some(count), get_plugin_descriptor: Some(descriptor), create_plugin: Some(create) };
    if CStr::from_ptr(id) == CLAP_PLUGIN_FACTORY_ID {
        (&FACTORY as *const clap_plugin_factory).cast()
    } else {
        null()
    }
}

unsafe extern "C" fn count(_: *const clap_plugin_factory) -> u32 {
    LIST.len() as u32
}

unsafe extern "C" fn descriptor(_: *const clap_plugin_factory, i: u32) -> *const clap_plugin_descriptor {
    LIST.get(i as usize).map_or(null(), |d| &d.0)
}

struct Param {
    id: u32,
    name: &'static str,
    module: &'static str,
    min: f64,
    max: f64,
    default: f64,
    stepped: bool,
}

const GAIN_PARAMS: &[Param] = &[
    Param { id: P_GAIN, name: "Gain", module: "Level", min: 0.0, max: 2.0, default: 1.0, stepped: false },
    Param { id: P_MODE, name: "Mode", module: "", min: 0.0, max: 2.0, default: 0.0, stepped: true },
    Param { id: P_DELAY, name: "Delay", module: "", min: 0.0, max: 4096.0, default: 0.0, stepped: true },
    Param { id: P_NUDGE, name: "Nudge", module: "", min: 0.0, max: 2.0, default: 0.0, stepped: false },
];
const TONE_PARAMS: &[Param] = &[Param { id: P_LEVEL, name: "Level", module: "", min: 0.0, max: 1.0, default: 0.5, stepped: false }];

struct Plug {
    plugin: clap_plugin,
    host: *const clap_host,
    index: usize,
    values: Vec<AtomicU64>,
    /// Latency the running instance was activated with.
    latency: AtomicU32,
    active: bool,
    line: Vec<[f32; 2]>,
    at: usize,
    /// Velocity per key, 0 = silent.
    notes: [f32; 128],
    window: *mut c_void,
}

impl Plug {
    fn params(&self) -> &'static [Param] {
        if matches!(self.index, 1 | 2) {
            TONE_PARAMS
        } else {
            GAIN_PARAMS
        }
    }

    fn value(&self, id: u32) -> f64 {
        self.params().iter().position(|p| p.id == id).map_or(0.0, |i| f64::from_bits(self.values[i].load(Ordering::Relaxed)))
    }

    fn set(&self, id: u32, v: f64) {
        if let Some(i) = self.params().iter().position(|p| p.id == id) {
            let p = &self.params()[i];
            self.values[i].store(v.clamp(p.min, p.max).to_bits(), Ordering::Relaxed);
        }
    }

    /// Counts a mistake unless this is the thread the host says it is.
    unsafe fn expect(&self, audio: bool) {
        let h = &*self.host;
        let ext = h.get_extension.map_or(null(), |f| f(self.host, CLAP_EXT_THREAD_CHECK.as_ptr())) as *const clap_host_thread_check;
        let f = if audio { (*ext).is_audio_thread } else { (*ext).is_main_thread };
        if !f.is_some_and(|f| f(self.host)) {
            WRONG.fetch_add(1, Ordering::Relaxed);
        }
    }
}

#[allow(clippy::mut_from_ref)]
unsafe fn plug<'a>(p: *const clap_plugin) -> &'a mut Plug {
    &mut *((*p).plugin_data as *mut Plug)
}

unsafe extern "C" fn create(_: *const clap_plugin_factory, host: *const clap_host, id: *const c_char) -> *const clap_plugin {
    let Some(index) = LIST.iter().position(|d| CStr::from_ptr(d.0.id) == CStr::from_ptr(id)) else { return null() };
    LIVE.fetch_add(1, Ordering::SeqCst);
    let mut b = Box::new(Plug {
        plugin: clap_plugin {
            desc: &LIST[index].0,
            plugin_data: null_mut(),
            init: Some(init),
            destroy: Some(destroy),
            activate: Some(activate),
            deactivate: Some(deactivate),
            start_processing: Some(start),
            stop_processing: Some(stop),
            reset: Some(reset),
            process: Some(process),
            get_extension: Some(extension),
            on_main_thread: Some(on_main),
        },
        host,
        index,
        values: Vec::new(),
        latency: AtomicU32::new(0),
        active: false,
        line: Vec::new(),
        at: 0,
        notes: [0.0; 128],
        window: null_mut(),
    });
    b.values = b.params().iter().map(|p| AtomicU64::new(p.default.to_bits())).collect();
    let raw = Box::into_raw(b);
    (*raw).plugin.plugin_data = raw.cast();
    &(*raw).plugin
}

unsafe extern "C" fn init(p: *const clap_plugin) -> bool {
    plug(p).expect(false);
    plug(p).index != 3
}

unsafe extern "C" fn destroy(p: *const clap_plugin) {
    let x = plug(p);
    x.expect(false);
    if x.active || !x.window.is_null() {
        WRONG.fetch_add(1, Ordering::Relaxed);
    }
    drop(Box::from_raw(x as *mut Plug));
    LIVE.fetch_sub(1, Ordering::SeqCst);
}

unsafe extern "C" fn activate(p: *const clap_plugin, _sr: f64, _min: u32, _max: u32) -> bool {
    let x = plug(p);
    x.expect(false);
    let lag = if x.index == 0 { x.value(P_DELAY) as u32 } else { 0 };
    x.latency.store(lag, Ordering::Relaxed);
    x.line = vec![[0.0; 2]; lag as usize];
    x.at = 0;
    x.active = true;
    true
}

unsafe extern "C" fn deactivate(p: *const clap_plugin) {
    plug(p).expect(false);
    plug(p).active = false;
}

unsafe extern "C" fn start(p: *const clap_plugin) -> bool {
    plug(p).expect(true);
    true
}

unsafe extern "C" fn stop(p: *const clap_plugin) {
    plug(p).expect(true);
}

unsafe extern "C" fn reset(p: *const clap_plugin) {
    plug(p).expect(true);
    plug(p).notes = [0.0; 128];
    plug(p).line.fill([0.0; 2]);
}

unsafe extern "C" fn on_main(p: *const clap_plugin) {
    let x = plug(p);
    x.expect(false);
    // The new latency needs a restart.
    if x.active && x.latency.load(Ordering::Relaxed) != x.value(P_DELAY) as u32 {
        (*x.host).request_restart.unwrap()(x.host);
    }
}

unsafe fn events(x: &mut Plug, list: *const clap_input_events, out: *const clap_output_events, upto: u32, next: &mut u32) {
    let size = (*list).size.unwrap()(list);
    while *next < size {
        let e = (*list).get.unwrap()(list, *next);
        if (*e).time > upto {
            return;
        }
        *next += 1;
        match (*e).type_ {
            CLAP_EVENT_PARAM_VALUE => {
                let v = &*(e as *const clap_event_param_value);
                x.set(v.param_id, v.value);
                if v.param_id == P_DELAY {
                    (*x.host).request_callback.unwrap()(x.host);
                }
                if v.param_id == P_NUDGE {
                    x.set(P_GAIN, v.value);
                    nudge(out, v.value);
                }
            }
            CLAP_EVENT_NOTE_ON | CLAP_EVENT_NOTE_OFF | CLAP_EVENT_NOTE_CHOKE if x.index == 1 => {
                let n = &*(e as *const clap_event_note);
                let v = if (*e).type_ == CLAP_EVENT_NOTE_ON { n.velocity as f32 } else { 0.0 };
                match n.key {
                    -1 => x.notes = [0.0; 128],
                    k => x.notes[k as usize] = v,
                }
            }
            CLAP_EVENT_MIDI if x.index == 2 => {
                let m = (*(e as *const clap_event_midi)).data;
                match m[0] & 0xF0 {
                    0x90 => x.notes[m[1] as usize] = m[2] as f32 / 127.0,
                    0x80 => x.notes[m[1] as usize] = 0.0,
                    0xB0 if m[1] == 120 => x.notes = [0.0; 128],
                    _ => {}
                }
            }
            _ => {}
        }
    }
}

/// Reports the gain moving to `v`, as a turn of the knob would.
unsafe fn nudge(out: *const clap_output_events, v: f64) {
    let header = |size: usize, kind| clap_event_header { size: size as u32, time: 0, space_id: CLAP_CORE_EVENT_SPACE_ID, type_: kind, flags: 0 };
    let push = (*out).try_push.unwrap();
    let edge = |kind| clap_event_param_gesture { header: header(std::mem::size_of::<clap_event_param_gesture>(), kind), param_id: P_GAIN };
    push(out, &edge(CLAP_EVENT_PARAM_GESTURE_BEGIN).header);
    let value = clap_event_param_value {
        header: header(std::mem::size_of::<clap_event_param_value>(), CLAP_EVENT_PARAM_VALUE),
        param_id: P_GAIN,
        cookie: null_mut(),
        note_id: -1,
        port_index: -1,
        channel: -1,
        key: -1,
        value: v,
    };
    push(out, &value.header);
    push(out, &edge(CLAP_EVENT_PARAM_GESTURE_END).header);
}

unsafe extern "C" fn process(p: *const clap_plugin, b: *const clap_process) -> clap_process_status {
    let x = plug(p);
    x.expect(true);
    let b = &*b;
    BEATS.store((*b.transport).song_pos_beats, Ordering::Relaxed);
    let out = &*b.audio_outputs;
    let (ol, or) = (*out.data32, *out.data32.add(1));
    let mut next = 0;
    for i in 0..b.frames_count as usize {
        events(x, b.in_events, b.out_events, i as u32, &mut next);
        let y = if x.index == 0 {
            let port = &*b.audio_inputs.add((x.value(P_MODE) == 1.0) as usize);
            let g = x.value(P_GAIN) as f32;
            let y = [*(*port.data32).add(i) * g, *(*port.data32.add(1)).add(i) * g];
            if x.line.is_empty() {
                y
            } else {
                let late = std::mem::replace(&mut x.line[x.at], y);
                x.at = (x.at + 1) % x.line.len();
                late
            }
        } else {
            let v = x.notes.iter().sum::<f32>() * x.value(P_LEVEL) as f32;
            [v, v]
        };
        *ol.add(i) = y[0];
        *or.add(i) = y[1];
    }
    if x.index != 0 && x.notes.iter().all(|v| *v == 0.0) {
        CLAP_PROCESS_SLEEP
    } else {
        CLAP_PROCESS_CONTINUE_IF_NOT_QUIET
    }
}

// ---- extensions ------------------------------------------------------------

unsafe extern "C" fn extension(p: *const clap_plugin, id: *const c_char) -> *const c_void {
    static PARAMS: clap_plugin_params = clap_plugin_params {
        count: Some(params_count),
        get_info: Some(params_info),
        get_value: Some(params_value),
        value_to_text: Some(params_text),
        text_to_value: Some(params_parse),
        flush: Some(params_flush),
    };
    static STATE: clap_plugin_state = clap_plugin_state { save: Some(state_save), load: Some(state_load) };
    static LATENCY: clap_plugin_latency = clap_plugin_latency { get: Some(latency_get) };
    static PORTS: clap_plugin_audio_ports = clap_plugin_audio_ports { count: Some(ports_count), get: Some(ports_get) };
    static NOTES: clap_plugin_note_ports = clap_plugin_note_ports { count: Some(notes_count), get: Some(notes_get) };
    let id = CStr::from_ptr(id);
    let synth = matches!(plug(p).index, 1 | 2);
    if id == CLAP_EXT_PARAMS {
        (&PARAMS as *const clap_plugin_params).cast()
    } else if id == CLAP_EXT_STATE {
        (&STATE as *const clap_plugin_state).cast()
    } else if id == CLAP_EXT_LATENCY {
        (&LATENCY as *const clap_plugin_latency).cast()
    } else if id == CLAP_EXT_AUDIO_PORTS {
        (&PORTS as *const clap_plugin_audio_ports).cast()
    } else if id == CLAP_EXT_NOTE_PORTS && synth {
        (&NOTES as *const clap_plugin_note_ports).cast()
    } else if id == CLAP_EXT_GUI && !synth {
        gui_extension()
    } else {
        null()
    }
}

unsafe extern "C" fn params_count(p: *const clap_plugin) -> u32 {
    plug(p).params().len() as u32
}

fn put(to: &mut [c_char], s: &str) {
    for (a, b) in to.iter_mut().zip(s.bytes().chain(std::iter::once(0))) {
        *a = b as c_char;
    }
}

unsafe extern "C" fn params_info(p: *const clap_plugin, i: u32, out: *mut clap_param_info) -> bool {
    let Some(d) = plug(p).params().get(i as usize) else { return false };
    let o = &mut *out;
    o.id = d.id;
    o.flags = CLAP_PARAM_IS_AUTOMATABLE | if d.stepped { CLAP_PARAM_IS_STEPPED } else { 0 };
    o.cookie = null_mut();
    put(&mut o.name, d.name);
    put(&mut o.module, d.module);
    o.min_value = d.min;
    o.max_value = d.max;
    o.default_value = d.default;
    true
}

unsafe extern "C" fn params_value(p: *const clap_plugin, id: clap_id, out: *mut f64) -> bool {
    *out = plug(p).value(id);
    plug(p).params().iter().any(|d| d.id == id)
}

unsafe extern "C" fn params_text(_: *const clap_plugin, id: clap_id, v: f64, out: *mut c_char, size: u32) -> bool {
    let s = match id {
        P_MODE => ["Main", "Side", "Both"][(v as usize).min(2)].to_owned(),
        P_DELAY => format!("{v:.0} frames"),
        _ => format!("{:.1} %", v * 100.0),
    };
    put(std::slice::from_raw_parts_mut(out, size as usize), &s);
    true
}

unsafe extern "C" fn params_parse(_: *const clap_plugin, _id: clap_id, s: *const c_char, out: *mut f64) -> bool {
    let s = CStr::from_ptr(s).to_string_lossy();
    match s.trim().trim_end_matches('%').trim().parse::<f64>() {
        Ok(v) => {
            *out = v / 100.0;
            true
        }
        Err(_) => false,
    }
}

unsafe extern "C" fn params_flush(p: *const clap_plugin, i: *const clap_input_events, o: *const clap_output_events) {
    let x = plug(p);
    // Only the audio thread while active, only the main thread otherwise.
    x.expect(x.active);
    events(x, i, o, u32::MAX, &mut 0);
}

unsafe extern "C" fn state_save(p: *const clap_plugin, s: *const clap_ostream) -> bool {
    let x = plug(p);
    x.expect(false);
    let bytes: Vec<u8> = x.values.iter().flat_map(|v| v.load(Ordering::Relaxed).to_le_bytes()).collect();
    // In small pieces, as a plugin may.
    bytes.chunks(5).all(|c| (*s).write.unwrap()(s, c.as_ptr().cast(), c.len() as u64) == c.len() as i64)
}

unsafe extern "C" fn state_load(p: *const clap_plugin, s: *const clap_istream) -> bool {
    let x = plug(p);
    x.expect(false);
    let mut bytes = Vec::new();
    let mut buf = [0u8; 7];
    loop {
        let n = (*s).read.unwrap()(s, buf.as_mut_ptr().cast(), buf.len() as u64);
        if n <= 0 {
            break;
        }
        bytes.extend_from_slice(&buf[..n as usize]);
    }
    if bytes.len() != x.values.len() * 8 {
        return false;
    }
    for (v, b) in x.values.iter().zip(bytes.chunks(8)) {
        v.store(u64::from_le_bytes(b.try_into().unwrap()), Ordering::Relaxed);
    }
    true
}

unsafe extern "C" fn latency_get(p: *const clap_plugin) -> u32 {
    plug(p).latency.load(Ordering::Relaxed)
}

unsafe extern "C" fn ports_count(p: *const clap_plugin, input: bool) -> u32 {
    match (input, plug(p).index) {
        (true, 0) => 2,
        (true, _) => 0,
        (false, _) => 1,
    }
}

unsafe extern "C" fn ports_get(_: *const clap_plugin, i: u32, _input: bool, out: *mut clap_audio_port_info) -> bool {
    let o = &mut *out;
    o.id = i;
    put(&mut o.name, "Port");
    o.flags = if i == 0 { CLAP_AUDIO_PORT_IS_MAIN } else { 0 };
    o.channel_count = 2;
    o.port_type = CLAP_PORT_STEREO.as_ptr();
    o.in_place_pair = CLAP_INVALID_ID;
    true
}

unsafe extern "C" fn notes_count(_: *const clap_plugin, input: bool) -> u32 {
    input as u32
}

unsafe extern "C" fn notes_get(p: *const clap_plugin, _i: u32, _input: bool, out: *mut clap_note_port_info) -> bool {
    let o = &mut *out;
    let dialect = if plug(p).index == 2 { CLAP_NOTE_DIALECT_MIDI } else { CLAP_NOTE_DIALECT_CLAP };
    o.id = 0;
    o.supported_dialects = dialect;
    o.preferred_dialect = dialect;
    put(&mut o.name, "Notes");
    true
}

// ---- the window ---------------------------------------------------------------

#[cfg(not(windows))]
fn gui_extension() -> *const c_void {
    null()
}

/// Size of the plugin's view; widths go in steps of ten.
#[cfg(windows)]
pub static VIEW: AtomicU64 = AtomicU64::new(0);

#[cfg(windows)]
fn gui_extension() -> *const c_void {
    use windows_sys::Win32::UI::WindowsAndMessaging::*;

    static GUI: clap_plugin_gui = clap_plugin_gui {
        is_api_supported: Some(supported),
        get_preferred_api: None,
        create: Some(gui_create),
        destroy: Some(gui_destroy),
        set_scale: None,
        get_size: Some(get_size),
        can_resize: Some(can_resize),
        get_resize_hints: None,
        adjust_size: Some(adjust),
        set_size: Some(set_size),
        set_parent: Some(set_parent),
        set_transient: None,
        suggest_title: None,
        show: Some(show),
        hide: Some(show),
    };
    unsafe extern "C" fn supported(_: *const clap_plugin, api: *const c_char, floating: bool) -> bool {
        CStr::from_ptr(api) == CLAP_WINDOW_API_WIN32 && !floating
    }
    unsafe extern "C" fn gui_create(p: *const clap_plugin, _api: *const c_char, _floating: bool) -> bool {
        plug(p).expect(false);
        true
    }
    unsafe extern "C" fn gui_destroy(p: *const clap_plugin) {
        let x = plug(p);
        x.expect(false);
        if !x.window.is_null() {
            DestroyWindow(x.window);
            x.window = null_mut();
        }
    }
    unsafe extern "C" fn get_size(_: *const clap_plugin, w: *mut u32, h: *mut u32) -> bool {
        (*w, *h) = (320, 180);
        true
    }
    unsafe extern "C" fn can_resize(_: *const clap_plugin) -> bool {
        true
    }
    unsafe extern "C" fn adjust(_: *const clap_plugin, w: *mut u32, _h: *mut u32) -> bool {
        *w = (*w / 10).max(1) * 10;
        true
    }
    unsafe extern "C" fn set_size(p: *const clap_plugin, w: u32, h: u32) -> bool {
        VIEW.store((w as u64) << 32 | h as u64, Ordering::Relaxed);
        SetWindowPos(plug(p).window, null_mut(), 0, 0, w as i32, h as i32, SWP_NOZORDER | SWP_NOACTIVATE) != 0
    }
    unsafe extern "C" fn set_parent(p: *const clap_plugin, w: *const clap_window) -> bool {
        let class: Vec<u16> = "STATIC\0".encode_utf16().collect();
        let text: Vec<u16> = "Test plugin\0".encode_utf16().collect();
        let x = plug(p);
        x.window = CreateWindowExW(
            0,
            class.as_ptr(),
            text.as_ptr(),
            WS_CHILD | WS_VISIBLE,
            0,
            0,
            320,
            180,
            (*w).specific.win32,
            null_mut(),
            null_mut(),
            null(),
        );
        !x.window.is_null()
    }
    unsafe extern "C" fn show(_: *const clap_plugin) -> bool {
        true
    }
    (&GUI as *const clap_plugin_gui).cast()
}
