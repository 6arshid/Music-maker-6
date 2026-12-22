//! VST2 plugins: the format before VST3, which a lot of older plugins (and
//! most older projects) still use.
//!
//! How such a plugin is called is written down in `vst2_abi.rs`.
//!
//! A VST2 plugin is one structure with a "dispatcher", a function for
//! everything that is not audio or parameters. Its parameters are numbered
//! from 0 and run from 0 to 1. The state we keep is a standard `.fxb` /
//! `.fxp` file (see [`Bank`]).

use std::cell::{Cell, UnsafeCell};
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::Path;
use std::ptr::null_mut;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};

use super::buffers::Buffers;
use super::library::Library;
use super::vst2_abi::*;
use super::{AudioEvent, Block, Instance, NoteEvent, NoteKind, ParamInfo, PluginInfo, Processor, Requests, FROM_AUDIO};
use crate::engine::BLOCK;
use crate::fx::FxContext;
use crate::PPQ;

// ---- the state -------------------------------------------------------------

/// The contents of a `.fxb` / `.fxp` file. Numbers in it are big-endian.
#[derive(Debug, PartialEq)]
pub enum Bank {
    /// Settings in the plugin's own form: of everything, or of one program.
    Chunk { whole: bool, data: Vec<u8> },
    /// The values of all parameters.
    Params(Vec<f32>),
}

impl Bank {
    pub fn write(&self, id: i32, version: i32, programs: i32) -> Vec<u8> {
        let mut out = Vec::new();
        let mut put = |b: &[u8]| out.extend_from_slice(b);
        let start = |put: &mut dyn FnMut(&[u8]), magic: &[u8; 4], format: i32, size: usize, count: i32| {
            put(b"CcnK");
            put(&(size as i32).to_be_bytes());
            put(magic);
            for v in [format, id, version, count] {
                put(&v.to_be_bytes());
            }
        };
        match self {
            Bank::Chunk { whole, data } => {
                // What follows the count: reserved room, or the program's name.
                let room = if *whole { 128 } else { 28 };
                start(&mut put, if *whole { b"FBCh" } else { b"FPCh" }, 1 + *whole as i32, 20 + room + 4 + data.len(), programs);
                put(&vec![0; room]);
                put(&(data.len() as i32).to_be_bytes());
                put(data);
            }
            Bank::Params(values) => {
                start(&mut put, b"FxCk", 1, 48 + 4 * values.len(), values.len() as i32);
                put(&[0; 28]);
                for v in values {
                    put(&v.to_be_bytes());
                }
            }
        }
        out
    }

    /// Also returns the id of the plugin it belongs to.
    pub fn read(data: &[u8]) -> Option<(i32, Self)> {
        let int = |at: usize| Some(i32::from_be_bytes(data.get(at..at + 4)?.try_into().ok()?));
        if data.get(..4)? != b"CcnK" {
            return None;
        }
        let id = int(16)?;
        let chunk = |whole: bool, at: usize| {
            let size = usize::try_from(int(at)?).ok()?;
            Some(Bank::Chunk { whole, data: data.get(at + 4..(at + 4).checked_add(size)?)?.to_vec() })
        };
        let params = |at: usize, n: i32| {
            let n = usize::try_from(n).ok().filter(|n| *n < 1 << 20)?;
            let bytes = data.get(at..at + 4 * n)?;
            Some(Bank::Params(bytes.as_chunks::<4>().0.iter().map(|b| f32::from_be_bytes(*b)).collect()))
        };
        let bank = match data.get(8..12)? {
            b"FBCh" => chunk(true, 156)?,
            b"FPCh" => chunk(false, 56)?,
            b"FxCk" => params(56, int(24)?)?,
            b"FxBk" => {
                // One program after the other; the current one counts.
                let (programs, current) = (int(24)?, int(28)?);
                let n = int(156 + 24)?;
                let size = 56 + 4 * usize::try_from(n).ok().filter(|n| *n < 1 << 20)?;
                let k = if (0..programs).contains(&current) { current as usize } else { 0 };
                params(156 + k * size + 56, n)?
            }
            _ => return None,
        };
        Some((id, bank))
    }
}

// ---- the host as the plugin sees it ----------------------------------------

struct Shared {
    /// Written before each block; the plugin reads it inside.
    time: UnsafeCell<TimeInfo>,
    rate: AtomicU32,
    offline: AtomicBool,
    /// The plugin to become, for files that hold several.
    id: i32,
    restart: AtomicBool,
    changed: AtomicBool,
    /// Width << 32 | height, 0 = none.
    resize: AtomicU64,
    events: Mutex<Vec<AudioEvent>>,
}

// SAFETY: the time is only written while the plugin is not running, and
// what another thread reads of it meanwhile are plain numbers.
unsafe impl Sync for Shared {}

impl Shared {
    fn new(id: i32) -> Self {
        Self {
            time: UnsafeCell::default(),
            rate: AtomicU32::new(48_000),
            offline: AtomicBool::new(false),
            id,
            restart: AtomicBool::new(false),
            changed: AtomicBool::new(false),
            resize: AtomicU64::new(0),
            events: Mutex::new(Vec::with_capacity(FROM_AUDIO)),
        }
    }

    fn events(&self) -> MutexGuard<'_, Vec<AudioEvent>> {
        self.events.lock().unwrap_or_else(|p| p.into_inner())
    }

    fn push(&self, e: AudioEvent) {
        // A plugin may report from the audio thread, which must neither
        // wait nor allocate.
        if super::on_audio_thread() {
            if let Ok(mut v) = self.events.try_lock() {
                if v.len() < v.capacity() {
                    v.push(e);
                }
            }
        } else {
            self.events().push(e);
        }
    }
}

thread_local! {
    /// The instance being made: the plugin calls back before it exists.
    static MAKING: Cell<*const Shared> = const { Cell::new(std::ptr::null()) };
    /// We are setting a parameter; what the plugin reports now is an echo.
    static SETTING: Cell<bool> = const { Cell::new(false) };
}

unsafe fn put_text(p: *mut c_void, s: &CStr) -> isize {
    if p.is_null() {
        return 0;
    }
    // SAFETY (caller): the plugin's buffer, of 64 characters at least.
    unsafe { std::ptr::copy_nonoverlapping(s.as_ptr(), p as *mut c_char, s.to_bytes_with_nul().len()) };
    1
}

unsafe extern "C" fn callback(effect: *mut Effect, code: i32, index: i32, value: isize, ptr: *mut c_void, opt: f32) -> isize {
    // SAFETY: the pointer is one we put there, or null; the structure
    // outlives its plugin.
    let shared = unsafe {
        let own = effect.as_ref().map_or(null_mut(), |e| e.host) as *const Shared;
        (if own.is_null() { MAKING.with(|m| m.get()) } else { own }).as_ref()
    };
    match code {
        master::VERSION => return VST_2_4,
        master::WANT_MIDI => return 1,
        master::BLOCK_SIZE => return BLOCK as isize,
        master::LANGUAGE => return 1,
        master::VENDOR_VERSION => return 1000,
        // SAFETY: the plugin's buffers.
        master::VENDOR => return unsafe { put_text(ptr, c"6arshid") },
        master::PRODUCT => return unsafe { put_text(ptr, c"Edner records 6") },
        master::CAN_DO => {
            const ABLE: [&CStr; 7] = [c"sendVstEvents", c"sendVstMidiEvent", c"sendVstTimeInfo", c"sizeWindow", c"startStopProcess", c"shellCategory", c"supplyIdle"];
            // SAFETY: null or text that ends with a zero.
            return (!ptr.is_null() && ABLE.contains(&unsafe { CStr::from_ptr(ptr as *const c_char) })) as isize;
        }
        _ => {}
    }
    let Some(s) = shared else { return 0 };
    match code {
        master::AUTOMATE => {
            if opt.is_finite() && index >= 0 && !SETTING.with(|x| x.get()) {
                s.push(AudioEvent::Value(index as u32, opt.clamp(0.0, 1.0) as f64));
            }
            1
        }
        master::BEGIN_EDIT => {
            s.push(AudioEvent::GestureBegin(index.max(0) as u32));
            1
        }
        master::END_EDIT => {
            s.push(AudioEvent::GestureEnd(index.max(0) as u32));
            1
        }
        master::CURRENT_ID => s.id as isize,
        master::GET_TIME => s.time.get() as isize,
        master::SAMPLE_RATE => s.rate.load(Ordering::Acquire) as isize,
        master::IO_CHANGED => {
            s.restart.store(true, Ordering::Release);
            1
        }
        master::UPDATE_DISPLAY => {
            s.changed.store(true, Ordering::Release);
            1
        }
        master::SIZE_WINDOW => {
            if (1..=16_384).contains(&index) && (1..=16_384).contains(&value) {
                s.resize.store((index as u64) << 32 | value as u64, Ordering::Release);
                1
            } else {
                0
            }
        }
        master::PROCESS_LEVEL => match (super::on_audio_thread(), s.offline.load(Ordering::Acquire)) {
            (true, true) => 4,
            (true, false) => 2,
            _ => 1,
        },
        _ => 0,
    }
}

// ---- the plugin file -------------------------------------------------------

/// An opened VST2 file.
pub struct Vst2Module {
    entry: Entry,
    /// Name of the file, for plugins that do not say theirs.
    stem: String,
    _library: Option<Library>,
}

/// How a VST2 id is written: the digits of its number.
pub fn id_text(id: i32) -> String {
    format!("{:08X}", id as u32)
}

/// A plugin that was made and opened. Closed when dropped.
struct Opened {
    effect: *mut Effect,
    // Dropped after the plugin is closed (see `drop`).
    shared: Arc<Shared>,
}

impl Opened {
    unsafe fn call(&self, code: i32, index: i32, value: isize, ptr: *mut c_void, opt: f32) -> isize {
        // SAFETY (caller): what the plugin expects for `code`.
        unsafe { (*self.effect).dispatcher.map_or(0, |f| f(self.effect, code, index, value, ptr, opt)) }
    }

    /// A call without arguments.
    fn ask(&self, code: i32) -> isize {
        // SAFETY: a call that takes nothing.
        unsafe { self.call(code, 0, 0, null_mut(), 0.0) }
    }

    /// A call that answers with text. Plugins write more than the few
    /// characters they are allowed, so there is room for it.
    fn text(&self, code: i32, index: i32) -> String {
        let mut buf = [0u8; 1024];
        // SAFETY: see above; the last byte stays 0.
        unsafe { self.call(code, index, 0, buf.as_mut_ptr().cast(), 0.0) };
        let n = buf.iter().position(|b| *b == 0).unwrap_or(buf.len());
        String::from_utf8_lossy(&buf[..n]).trim().to_owned()
    }

    fn effect(&self) -> &Effect {
        // SAFETY: it lives as long as `self`.
        unsafe { &*self.effect }
    }

    fn has(&self, f: i32) -> bool {
        self.effect().flags & f != 0
    }

    fn info(&self, stem: &str) -> PluginInfo {
        let name = [op::EFFECT_NAME, op::PRODUCT].iter().map(|c| self.text(*c, 0)).find(|t| !t.is_empty());
        let instrument = self.has(flag::SYNTH) || self.ask(op::CATEGORY) == CATEGORY_SYNTH;
        let version = self.ask(op::VENDOR_VERSION);
        PluginInfo {
            id: id_text(self.effect().id),
            name: name.unwrap_or_else(|| stem.to_owned()),
            vendor: self.text(op::VENDOR, 0),
            version: if version > 0 { version.to_string() } else { String::new() },
            instrument,
            effect: !instrument,
            features: Vec::new(),
        }
    }
}

impl Drop for Opened {
    fn drop(&mut self) {
        // The last call; the plugin frees itself.
        self.ask(op::CLOSE);
    }
}

impl Vst2Module {
    pub fn open(path: &str) -> anyhow::Result<Self> {
        let stem = Path::new(path).file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
        #[cfg(test)]
        if path.starts_with("test:") {
            return Ok(Self { entry: super::test_vst2::main, stem, _library: None });
        }
        let library = Library::open(path)?;
        let entry = [c"VSTPluginMain", c"main"].into_iter().map(|n| library.symbol(n)).find(|p| !p.is_null());
        let entry = entry.ok_or_else(|| anyhow::anyhow!("this is not a VST2 plugin"))?;
        // SAFETY: the function these names stand for.
        let entry: Entry = unsafe { std::mem::transmute(entry) };
        Ok(Self { entry, stem, _library: Some(library) })
    }

    /// Makes and opens a plugin; `id` chooses one of several.
    fn start(&self, id: i32) -> anyhow::Result<Opened> {
        let shared = Arc::new(Shared::new(id));
        let before = MAKING.with(|m| m.replace(Arc::as_ptr(&shared)));
        // SAFETY: the function makes the plugin and may call back.
        let effect = unsafe { (self.entry)(callback) };
        MAKING.with(|m| m.set(before));
        // SAFETY: null or the plugin's structure.
        match unsafe { effect.as_mut() } {
            Some(e) if e.magic == MAGIC && e.dispatcher.is_some() => e.host = Arc::as_ptr(&shared).cast_mut().cast(),
            _ => anyhow::bail!("the plugin could not be created"),
        }
        let o = Opened { effect, shared };
        o.ask(op::OPEN);
        Ok(o)
    }

    pub fn plugins(&self) -> anyhow::Result<Vec<PluginInfo>> {
        let o = self.start(0)?;
        if o.ask(op::CATEGORY) != CATEGORY_SHELL {
            return Ok(vec![o.info(&self.stem)]);
        }
        let vendor = o.text(op::VENDOR, 0);
        let mut out: Vec<PluginInfo> = Vec::new();
        while out.len() < 4096 {
            let mut buf = [0u8; 1024];
            // SAFETY: room for far more than a name.
            let id = unsafe { o.call(op::SHELL_NEXT, 0, 0, buf.as_mut_ptr().cast(), 0.0) } as i32;
            if id == 0 {
                break;
            }
            let n = buf.iter().position(|b| *b == 0).unwrap_or(0);
            out.push(PluginInfo {
                id: id_text(id),
                name: String::from_utf8_lossy(&buf[..n]).trim().to_owned(),
                vendor: vendor.clone(),
                version: String::new(),
                // Shells hold effects; to be sure, each would have to run.
                instrument: false,
                effect: true,
                features: Vec::new(),
            });
        }
        Ok(out)
    }
}

// ---- the instance ----------------------------------------------------------

pub struct Vst2Instance {
    info: PluginInfo,
    it: Opened,
    active: Cell<bool>,
    gui: Cell<bool>,
    _module: Arc<Vst2Module>,
}

impl Vst2Instance {
    pub fn create(module: &Arc<Vst2Module>, id: &str) -> anyhow::Result<Self> {
        let number = u32::from_str_radix(id, 16).map_err(|_| anyhow::anyhow!("not a plugin id"))? as i32;
        let it = module.start(number)?;
        anyhow::ensure!(it.ask(op::CATEGORY) != CATEGORY_SHELL, "the file no longer holds this plugin");
        // One that gives itself another number is still the one in the file.
        let info = PluginInfo { id: id.to_owned(), ..it.info(&module.stem) };
        let e = it.effect();
        anyhow::ensure!(e.replace.is_some() || e.accumulate.is_some(), "the plugin does not process audio");
        Ok(Self { info, it, active: Cell::new(false), gui: Cell::new(false), _module: module.clone() })
    }

    fn count(&self) -> i32 {
        self.it.effect().params.clamp(0, 20_000)
    }

    fn set(&self, id: u32, value: f64) {
        set_parameter(self.it.effect, id, value);
    }

    fn rect(&self) -> Option<(u32, u32)> {
        let mut r: *mut Rect = null_mut();
        // SAFETY: the plugin fills in a pointer to its own rectangle.
        unsafe {
            self.it.call(op::EDIT_RECT, 0, 0, (&mut r as *mut *mut Rect).cast(), 0.0);
            let r = r.as_ref()?;
            let (w, h) = (r.right as i32 - r.left as i32, r.bottom as i32 - r.top as i32);
            (w > 0 && h > 0).then_some((w as u32, h as u32))
        }
    }
}

/// Runs `f`; parameters that change meanwhile were changed by us.
fn quietly<R>(f: impl FnOnce() -> R) -> R {
    let before = SETTING.with(|s| s.replace(true));
    let r = f();
    SETTING.with(|s| s.set(before));
    r
}

fn set_parameter(e: *mut Effect, id: u32, value: f64) {
    // SAFETY: an instance that lives; plugins take parameters on any thread.
    unsafe {
        let Some(f) = (*e).set_parameter.filter(|_| (id as i64) < (*e).params as i64 && value.is_finite()) else { return };
        quietly(|| f(e, id as i32, value.clamp(0.0, 1.0) as f32));
    }
}

impl Instance for Vst2Instance {
    fn info(&self) -> &PluginInfo {
        &self.info
    }

    fn params(&self) -> Vec<ParamInfo> {
        (0..self.count())
            .map(|i| {
                let name = self.it.text(op::PARAM_NAME, i);
                ParamInfo {
                    id: i as u32,
                    name: if name.is_empty() { format!("{}", i + 1) } else { name },
                    group: String::new(),
                    min: 0.0,
                    max: 1.0,
                    // The format has no word for it.
                    default: 0.0,
                    stepped: false,
                    hidden: false,
                    read_only: false,
                    automatable: true,
                }
            })
            .collect()
    }

    fn param_value(&self, id: u32) -> Option<f64> {
        if id as i64 >= self.count() as i64 {
            return None;
        }
        // SAFETY: a number the plugin has.
        let v = unsafe { self.it.effect().get_parameter?(self.it.effect, id as i32) };
        v.is_finite().then(|| v.clamp(0.0, 1.0) as f64)
    }

    /// The plugin can only say what the value it has now looks like.
    fn param_text(&self, id: u32, value: f64) -> Option<String> {
        let now = self.param_value(id)?;
        if (now - value).abs() > 1e-4 {
            return None;
        }
        let (text, label) = (self.it.text(op::PARAM_DISPLAY, id as i32), self.it.text(op::PARAM_LABEL, id as i32));
        if text.is_empty() {
            return None;
        }
        Some(if label.is_empty() || text.ends_with(&label) { text } else { format!("{text} {label}") })
    }

    fn param_parse(&self, id: u32, text: &str) -> Option<f64> {
        let before = self.param_value(id)?;
        let t = CString::new(text.trim()).ok()?;
        // SAFETY: the text ends with a zero.
        let ok = quietly(|| unsafe { self.it.call(op::PARAM_FROM_TEXT, id as i32, 0, t.as_ptr().cast_mut().cast(), 0.0) } != 0);
        // The plugin sets the value at once; we only wanted to know it.
        let v = self.param_value(id).filter(|_| ok);
        if v.is_some() {
            self.set(id, before);
        }
        v
    }

    fn set_params(&self, values: &[(u32, f64)]) {
        if !self.active.get() {
            for (id, v) in values {
                self.set(*id, *v);
            }
        }
    }

    fn take_events(&self) -> Vec<AudioEvent> {
        let mut e = self.it.shared.events();
        // The list keeps its room (see `Shared::push`).
        let out = e.clone();
        e.clear();
        out
    }

    fn save_state(&self) -> anyhow::Result<Vec<u8>> {
        let e = self.it.effect();
        let mut bank = None;
        if self.it.has(flag::CHUNKS) {
            let mut p: *mut c_void = null_mut();
            // SAFETY: the plugin answers with its own memory, valid until
            // the next call.
            unsafe {
                let n = self.it.call(op::GET_CHUNK, 0, 0, (&mut p as *mut *mut c_void).cast(), 0.0);
                if n > 0 && !p.is_null() {
                    bank = Some(Bank::Chunk { whole: true, data: std::slice::from_raw_parts(p as *const u8, n as usize).to_vec() });
                }
            }
        }
        let bank = bank.unwrap_or_else(|| Bank::Params((0..self.count()).map(|i| self.param_value(i as u32).unwrap_or(0.0) as f32).collect()));
        Ok(bank.write(e.id, e.version, e.programs))
    }

    /// See the same method of `vst3.rs` about settings that do not fit.
    fn load_state(&self, state: &[u8]) -> anyhow::Result<()> {
        // Another program may have kept the plugin's own form without the
        // file around it.
        let bank = Bank::read(state).map_or_else(|| Bank::Chunk { whole: true, data: state.to_vec() }, |(_, b)| b);
        match bank {
            Bank::Chunk { whole, mut data } => {
                if self.it.has(flag::CHUNKS) && !data.is_empty() {
                    // SAFETY: the plugin copies what it needs.
                    unsafe { self.it.call(op::SET_CHUNK, !whole as i32, data.len() as isize, data.as_mut_ptr().cast(), 0.0) };
                }
            }
            Bank::Params(v) => v.iter().enumerate().for_each(|(i, v)| self.set(i as u32, *v as f64)),
        }
        Ok(())
    }

    fn activate(&self, sample_rate: u32, offline: bool) -> anyhow::Result<Box<dyn Processor>> {
        anyhow::ensure!(!self.active.get(), "already active");
        let s = &self.it.shared;
        s.rate.store(sample_rate, Ordering::Release);
        s.offline.store(offline, Ordering::Release);
        s.restart.store(false, Ordering::Release);
        // SAFETY: main thread, not active.
        unsafe {
            self.it.call(op::SET_SAMPLE_RATE, 0, 0, null_mut(), sample_rate as f32);
            self.it.call(op::SET_BLOCK_SIZE, 0, BLOCK as isize, null_mut(), 0.0);
            self.it.call(op::MAINS, 0, 1, null_mut(), 0.0);
        }
        self.active.set(true);
        // 0 = it does not say, 1 = it has none.
        let tail = self.it.ask(op::TAIL).max(0) as u64;
        Ok(Box::new(Vst2Processor::new(self, sample_rate, tail)))
    }

    fn deactivate(&self) {
        if self.active.replace(false) {
            // SAFETY: main thread; the processor was stopped before.
            unsafe { self.it.call(op::MAINS, 0, 0, null_mut(), 0.0) };
        }
    }

    fn latency(&self) -> u32 {
        self.it.effect().delay.clamp(0, 10 * 192_000) as u32
    }

    fn tick(&self) {
        if self.gui.get() {
            self.it.ask(op::EDIT_IDLE);
        }
    }

    fn take_requests(&self) -> Requests {
        let s = &self.it.shared;
        let size = s.resize.swap(0, Ordering::AcqRel);
        let changed = s.changed.swap(false, Ordering::AcqRel);
        Requests {
            restart: s.restart.swap(false, Ordering::AcqRel),
            params_changed: changed,
            values_changed: changed,
            dirty: false,
            gui_resize: (size != 0).then_some(((size >> 32) as u32, size as u32)),
            gui_show: None,
        }
    }

    fn has_gui(&self) -> bool {
        cfg!(windows) && self.it.has(flag::EDITOR)
    }

    fn gui_open(&self, parent: usize, _scale: f64) -> anyhow::Result<(u32, u32)> {
        anyhow::ensure!(self.has_gui(), "the plugin has no window");
        // Some want to be asked for their size before, some know it after.
        let early = self.rect();
        // SAFETY: the window lives longer than the view in it.
        let ok = unsafe { self.it.call(op::EDIT_OPEN, 0, 0, parent as *mut c_void, 0.0) };
        self.gui.set(true);
        match self.rect().or(early) {
            Some(size) => Ok(size),
            None if ok != 0 => Ok((640, 400)),
            None => {
                self.gui_close();
                anyhow::bail!("the plugin could not open its window")
            }
        }
    }

    fn gui_close(&self) {
        if self.gui.replace(false) {
            self.it.ask(op::EDIT_CLOSE);
        }
    }

    // Such windows have the size they want.
    fn gui_resizable(&self) -> bool {
        false
    }

    fn gui_adjust(&self, w: u32, h: u32) -> (u32, u32) {
        (w, h)
    }

    fn gui_resize(&self, _w: u32, _h: u32) {}

    fn gui_scale(&self, _scale: f64) {}
}

impl Drop for Vst2Instance {
    fn drop(&mut self) {
        self.gui_close();
        self.deactivate();
    }
}

// ---- the audio thread ------------------------------------------------------

struct Vst2Processor {
    effect: *mut Effect,
    shared: Arc<Shared>,
    /// One port each, with all the channels.
    ins: Buffers,
    outs: Buffers,
    events: Vec<MidiEvent>,
    list: Box<EventList>,
    notes: bool,
    held: u128,
    hush: bool,
    started: bool,
    playing: bool,
    /// Frames since the start, for plugins that count along while stopped.
    quiet: u64,
    tail: u64,
}

// SAFETY: one thread at a time uses it; the instance outlives it (see the
// host).
unsafe impl Send for Vst2Processor {}

impl Vst2Processor {
    fn new(i: &Vst2Instance, rate: u32, tail: u64) -> Self {
        let e = i.it.effect();
        let channels = |n: i32| n.clamp(0, 256) as u32;
        Self {
            effect: i.it.effect,
            shared: i.it.shared.clone(),
            ins: Buffers::new(&[channels(e.inputs)], Some(0)),
            outs: Buffers::new(&[channels(e.outputs)], Some(0)),
            events: Vec::with_capacity(MAX_EVENTS),
            list: Box::new(EventList { count: 0, reserved: 0, events: [null_mut(); MAX_EVENTS] }),
            notes: i.info.instrument || i.it.ask(op::CATEGORY) == CATEGORY_SYNTH,
            held: 0,
            hush: false,
            started: false,
            playing: false,
            quiet: 0,
            tail: tail.max(2 * rate as u64),
        }
    }

    fn midi(&mut self, frame: u32, data: [u8; 3]) {
        if self.events.len() < self.events.capacity() {
            self.events.push(MidiEvent {
                kind: 1,
                size: std::mem::size_of::<MidiEvent>() as i32,
                frame: frame as i32,
                flags: 1,
                length: 0,
                offset: 0,
                data: [data[0], data[1], data[2], 0],
                detune: 0,
                off_velocity: 0,
                reserved: [0; 2],
            });
        }
    }

    fn end_notes(&mut self, frame: u32) {
        while self.held != 0 {
            let key = self.held.trailing_zeros() as u8;
            self.held &= self.held - 1;
            self.midi(frame, [0x80, key, 0]);
        }
        // Controller 120: all sound off.
        self.midi(frame, [0xB0, 120, 0]);
    }

    fn note(&mut self, e: &NoteEvent, n: usize) {
        let (frame, key) = (e.frame.min(n as u32 - 1), e.key & 127);
        match e.kind {
            NoteKind::On => {
                self.held |= 1 << key;
                self.midi(frame, [0x90, key, (e.velocity.clamp(0.0, 1.0) * 127.0).round().max(1.0) as u8]);
            }
            NoteKind::Off => {
                self.held &= !(1 << key);
                self.midi(frame, [0x80, key, 0]);
            }
            NoteKind::AllOff => self.end_notes(frame),
        }
    }

    fn tell_time(&mut self, ctx: &FxContext) {
        let beats = ctx.position.max(0.0) / PPQ as f64;
        let rate = ctx.sr as f64;
        let bar = 4.0 * ctx.numerator.max(1) as f64 / ctx.denominator.max(1) as f64;
        let mut flags = time::BEATS | time::TEMPO | time::BARS | time::SIGNATURE;
        if ctx.playing {
            flags |= time::PLAYING;
        }
        if ctx.playing != self.playing {
            flags |= time::CHANGED;
            self.playing = ctx.playing;
        }
        let t = TimeInfo {
            samples: (beats * 60.0 / ctx.tempo.max(1.0) * rate).round(),
            rate,
            beats,
            tempo: ctx.tempo,
            bar_start: (beats / bar).floor() * bar,
            numerator: ctx.numerator.clamp(1, 999) as i32,
            denominator: ctx.denominator.clamp(1, 999) as i32,
            flags,
            ..TimeInfo::default()
        };
        // SAFETY: the plugin is not running at this moment.
        unsafe { *self.shared.time.get() = t };
    }
}

fn silent(l: &[f32], r: &[f32]) -> bool {
    l.iter().chain(r.iter()).all(|x| x.abs() < 1e-6)
}

impl Processor for Vst2Processor {
    fn process(&mut self, b: Block) -> bool {
        let Block { l, r, notes, params, ctx, .. } = b;
        let n = l.len();
        if n == 0 {
            return true;
        }
        // SAFETY: audio thread (the caller says so), plugin active; every
        // buffer and list lives through the call.
        unsafe {
            let e = &*self.effect;
            let Some(dispatch) = e.dispatcher else { return false };
            if !self.started {
                self.started = true;
                dispatch(self.effect, op::START, 0, 0, null_mut(), 0.0);
            }
            let heard = !silent(l, r) || !notes.is_empty();
            self.tell_time(ctx);
            for (id, v) in params {
                set_parameter(self.effect, *id, *v);
            }
            self.events.clear();
            if std::mem::take(&mut self.hush) {
                self.end_notes(0);
            }
            if self.notes {
                for x in notes {
                    self.note(x, n);
                }
            }
            if !self.events.is_empty() {
                for (p, x) in self.list.events.iter_mut().zip(self.events.iter_mut()) {
                    *p = x;
                }
                self.list.count = self.events.len() as i32;
                dispatch(self.effect, op::EVENTS, 0, 0, (&mut *self.list as *mut EventList).cast(), 0.0);
            }
            self.ins.clear();
            self.ins.feed(0, l, r);
            // The third and fourth input are a sidechain by custom.
            self.ins.feed_from(0, 2, &ctx.sc_l[..n], &ctx.sc_r[..n]);
            self.outs.clear();
            let (i, o) = (self.ins.pointers(0), self.outs.pointers(0));
            match (e.replace.filter(|_| e.flags & flag::REPLACING != 0), e.accumulate.or(e.replace)) {
                (Some(f), _) | (None, Some(f)) => f(self.effect, i, o, n as i32),
                _ => return false,
            }
            self.outs.read(0, l, r);
            self.quiet = if heard || self.held != 0 || !silent(l, r) { 0 } else { self.quiet.saturating_add(n as u64) };
            self.quiet < self.tail
        }
    }

    fn wanted(&self) -> bool {
        self.hush
    }

    fn reset(&mut self) {
        self.quiet = 0;
        self.hush = self.notes && self.started;
    }

    fn stop(&mut self) {
        if self.started {
            self.started = false;
            // SAFETY: the engine is done with it; this thread stands in.
            unsafe {
                if let Some(f) = (*self.effect).dispatcher {
                    f(self.effect, op::STOP, 0, 0, null_mut(), 0.0);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_structures_have_the_size_plugins_expect() {
        if cfg!(target_pointer_width = "64") {
            assert_eq!(std::mem::size_of::<Effect>(), 192);
            assert_eq!(std::mem::offset_of!(Effect, host), 64);
            assert_eq!(std::mem::offset_of!(Effect, id), 112);
            assert_eq!(std::mem::offset_of!(Effect, replace), 120);
            assert_eq!(std::mem::offset_of!(EventList, events), 16);
        }
        assert_eq!(std::mem::size_of::<MidiEvent>(), 32);
        assert_eq!(std::mem::size_of::<TimeInfo>(), 88);
    }

    #[test]
    fn banks_survive_the_file() {
        for whole in [true, false] {
            let b = Bank::Chunk { whole, data: vec![1, 2, 3, 4, 5] };
            let file = b.write(0x41424344, 7, 16);
            assert_eq!(&file[16..20], b"ABCD");
            assert_eq!(i32::from_be_bytes(file[4..8].try_into().unwrap()) as usize, file.len() - 8);
            assert_eq!(Bank::read(&file), Some((0x41424344, b)));
        }
        let p = Bank::Params(vec![0.0, 0.25, 1.0]);
        assert_eq!(Bank::read(&p.write(5, 1, 1)), Some((5, p)));
        assert_eq!(Bank::read(b"CcnK"), None);
        let mut cut = Bank::Chunk { whole: true, data: vec![9; 50] }.write(1, 1, 1);
        cut.truncate(180);
        assert_eq!(Bank::read(&cut), None);
    }

    #[test]
    fn a_bank_of_programs_gives_the_current_one() {
        let mut file = Bank::Params(vec![]).write(5, 1, 1);
        file[8..12].copy_from_slice(b"FxBk");
        file[24..28].copy_from_slice(&2i32.to_be_bytes());
        file[28..32].copy_from_slice(&1i32.to_be_bytes());
        file.resize(156, 0);
        for v in [0.25, 0.75] {
            file.extend(Bank::Params(vec![v, v]).write(5, 1, 1));
        }
        assert_eq!(Bank::read(&file), Some((5, Bank::Params(vec![0.75, 0.75]))));
    }
}
