//! VST3 plugins, through the bindings of the `vst3` crate (the VST3 SDK is
//! MIT licensed since version 3.8).
//!
//! A VST3 plugin has two halves: the component, which makes the sound, and
//! the controller, which knows the parameters and has the window. They do
//! not talk about parameters with each other, the host carries every change
//! from one side to the other:
//! - what the user turns in the plugin's window arrives at `Handler` and
//!   goes to the audio thread through a queue,
//! - what the engine sets (automation, our knobs) is applied by
//!   `Vst3Processor` and comes back through a second queue, for
//!   [`Vst3Instance::tick`] to tell the controller.
//!
//! VST3 parameters run from 0 to 1. Those with steps are shown to the rest
//! of the app as whole numbers from 0 to the number of steps.
//!
//! The state we keep is a standard `.vstpreset` file (see [`Preset`]).

#![allow(non_snake_case)]

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::ffi::{c_char, c_void};
use std::path::{Path, PathBuf};
use std::ptr::null_mut;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use rtrb::{Consumer, Producer, RingBuffer};
use vst3::Steinberg::Vst::*;
use vst3::Steinberg::*;
use vst3::{ComPtr, ComWrapper, Interface};

use super::buffers::{Buffers, MAX_PORTS, MAX_PORT_CHANNELS};
use super::library::Library;
use super::{AudioEvent, Block, Instance, NoteEvent, NoteKind, ParamInfo, PluginInfo, Processor, Requests, FROM_AUDIO, MAX_NOTES, TO_AUDIO};
use crate::engine::BLOCK;
use crate::fx::FxContext;
use crate::PPQ;

mod lists;
mod objects;
mod state;

use lists::{Changes, Events};
use objects::{normal, pack, Handler, HostApp, Metas, Meta, PlugFrame, Shared, Stream};
use state::Preset;

const MAX_PARAMS: i32 = 20_000;
/// Controller 120, "all sound off".
const ALL_SOUND_OFF: CtrlNumber = 120;
/// What plugins do not say about their tail: silence must last this long
/// (seconds) before they sleep.
const PATIENCE: f64 = 2.0;

// ---- text and ids --------------------------------------------------------

/// Text in a fixed 8-bit buffer, which may lack its final zero.
fn narrow(buf: &[c_char]) -> String {
    let bytes: Vec<u8> = buf.iter().take_while(|c| **c != 0).map(|c| *c as u8).collect();
    String::from_utf8_lossy(&bytes).trim().to_owned()
}

fn wide(buf: &[TChar]) -> String {
    let units: Vec<u16> = buf.iter().take_while(|c| **c != 0).map(|c| *c as u16).collect();
    String::from_utf16_lossy(&units).trim().to_owned()
}

fn put_wide(s: &str, out: &mut [TChar]) {
    let Some(last) = out.len().checked_sub(1) else { return };
    let mut n = 0;
    for (to, c) in out[..last].iter_mut().zip(s.encode_utf16()) {
        *to = c as TChar;
        n += 1;
    }
    out[n] = 0;
}

/// Positions of the canonical bytes inside an id as it lies in memory: on
/// Windows its first half is a COM GUID, which is little-endian.
const ORDER: [usize; 16] =
    if cfg!(windows) { [3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15] } else { [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15] };

/// The 32 digits every program writes a class id with.
pub fn id_text(id: &TUID) -> String {
    ORDER.iter().map(|i| format!("{:02X}", id[*i] as u8)).collect()
}

fn parse_id(s: &str) -> Option<TUID> {
    if s.len() != 32 || !s.is_ascii() {
        return None;
    }
    let mut id: TUID = [0; 16];
    for (k, i) in ORDER.iter().enumerate() {
        id[*i] = u8::from_str_radix(&s[2 * k..2 * k + 2], 16).ok()? as c_char;
    }
    Some(id)
}

// ---- the plugin file -----------------------------------------------------

/// An opened `.vst3` file or bundle.
pub struct Vst3Module {
    factory: ComPtr<IPluginFactory>,
    host: ComWrapper<HostApp>,
    _library: Option<Library>,
}

/// The program file of a plugin: newer ones are folders with one file per
/// system inside.
pub fn binary(path: &str) -> Option<PathBuf> {
    let p = Path::new(path);
    if !p.is_dir() {
        return p.is_file().then(|| p.to_owned());
    }
    let arch = if cfg!(target_arch = "aarch64") { "arm64-win" } else { "x86_64-win" };
    let dir = p.join("Contents").join(arch);
    let named = dir.join(p.file_name()?);
    if named.is_file() {
        return Some(named);
    }
    let files = std::fs::read_dir(dir).ok()?.flatten().map(|e| e.path());
    files.filter(|f| f.is_file()).find(|f| f.extension().is_some_and(|x| x.eq_ignore_ascii_case("vst3")))
}

impl Vst3Module {
    pub fn open(path: &str) -> anyhow::Result<Self> {
        #[cfg(test)]
        if path.starts_with("test:") {
            return Self::from_factory(super::test_vst3::factory(), None);
        }
        let file = binary(path).ok_or_else(|| anyhow::anyhow!("the plugin has no part for this system"))?;
        let library = Library::open(&file.to_string_lossy())?;
        // SAFETY: the functions VST3 documents for these names.
        unsafe {
            let init = library.symbol(c"InitDll");
            if !init.is_null() {
                let init: extern "system" fn() -> bool = std::mem::transmute(init);
                anyhow::ensure!(init(), "the plugin file could not be initialized");
            }
            let get = library.symbol(c"GetPluginFactory");
            anyhow::ensure!(!get.is_null(), "this is not a VST3 plugin");
            let get: extern "system" fn() -> *mut IPluginFactory = std::mem::transmute(get);
            Self::from_factory(get(), Some(library))
        }
    }

    fn from_factory(factory: *mut IPluginFactory, library: Option<Library>) -> anyhow::Result<Self> {
        let host = ComWrapper::new(HostApp);
        // SAFETY: the factory comes with a reference for us.
        unsafe {
            let factory = ComPtr::from_raw(factory).ok_or_else(|| anyhow::anyhow!("the file holds no plugins"))?;
            if let (Some(f), Some(h)) = (factory.cast::<IPluginFactory3>(), host.as_com_ref::<IHostApplication>()) {
                f.setHostContext(h.as_ptr().cast());
            }
            Ok(Self { factory, host, _library: library })
        }
    }

    pub fn plugins(&self) -> Vec<PluginInfo> {
        let f = &self.factory;
        // SAFETY: the structures are the plugin's to fill.
        unsafe {
            let mut maker: PFactoryInfo = std::mem::zeroed();
            f.getFactoryInfo(&mut maker);
            let (second, third) = (f.cast::<IPluginFactory2>(), f.cast::<IPluginFactory3>());
            let mut out = Vec::new();
            for i in 0..f.countClasses().clamp(0, 4096) {
                let mut c: PClassInfo = std::mem::zeroed();
                if f.getClassInfo(i, &mut c) != kResultOk || narrow(&c.category) != "Audio Module Class" {
                    continue;
                }
                let (mut name, mut vendor, mut version, mut tags) = (narrow(&c.name), String::new(), String::new(), String::new());
                let mut more: PClassInfo2 = std::mem::zeroed();
                if second.as_ref().is_some_and(|s| s.getClassInfo2(i, &mut more) == kResultOk) {
                    (vendor, version, tags) = (narrow(&more.vendor), narrow(&more.version), narrow(&more.subCategories));
                }
                let mut w: PClassInfoW = std::mem::zeroed();
                if third.as_ref().is_some_and(|t| t.getClassInfoUnicode(i, &mut w) == kResultOk) {
                    let full = wide(&w.name);
                    if !full.is_empty() {
                        (name, vendor) = (full, wide(&w.vendor));
                    }
                }
                let features: Vec<String> = tags.split('|').map(str::trim).filter(|t| !t.is_empty()).map(str::to_owned).collect();
                let has = |t: &str| features.iter().any(|f| f.eq_ignore_ascii_case(t));
                let instrument = has("Instrument");
                // One that says nothing is taken for an effect.
                let effect = has("Fx") || !instrument;
                let id = id_text(&c.cid);
                out.push(PluginInfo {
                    name: if name.is_empty() { id.clone() } else { name },
                    vendor: if vendor.is_empty() { narrow(&maker.vendor) } else { vendor },
                    version,
                    instrument,
                    effect,
                    features,
                    id,
                });
            }
            out
        }
    }

    /// A new object of class `id`.
    unsafe fn make<I: Interface>(&self, id: &TUID) -> Option<ComPtr<I>> {
        let mut obj: *mut c_void = null_mut();
        // SAFETY: what comes back has a reference for us.
        unsafe {
            let r = self.factory.createInstance(id.as_ptr(), I::IID.as_ptr().cast(), &mut obj);
            if r == kResultOk {
                ComPtr::from_raw(obj.cast())
            } else {
                None
            }
        }
    }
}

// ---- the instance --------------------------------------------------------

struct Gui {
    view: ComPtr<IPlugView>,
    _frame: ComWrapper<PlugFrame>,
}

pub struct Vst3Instance {
    info: PluginInfo,
    component: ComPtr<IComponent>,
    processor: ComPtr<IAudioProcessor>,
    controller: Option<ComPtr<IEditController>>,
    /// The controller is an object of its own.
    split: bool,
    wires: Option<(ComPtr<IConnectionPoint>, ComPtr<IConnectionPoint>)>,
    shared: Arc<Shared>,
    metas: RefCell<Arc<Metas>>,
    /// What the audio thread applied, for the controller.
    applied: RefCell<Option<Consumer<(u32, f64)>>>,
    active: Cell<bool>,
    rate: Cell<u32>,
    gui: RefCell<Option<Gui>>,
    has_gui: Cell<Option<bool>>,
    _handler: ComWrapper<Handler>,
    // Dropped last.
    _module: Arc<Vst3Module>,
}

impl Vst3Instance {
    pub fn create(module: &Arc<Vst3Module>, id: &str) -> anyhow::Result<Self> {
        let info = module.plugins().into_iter().find(|p| p.id == id).ok_or_else(|| anyhow::anyhow!("the file no longer holds this plugin"))?;
        let class = parse_id(id).ok_or_else(|| anyhow::anyhow!("not a plugin id"))?;
        let shared = Arc::new(Shared::default());
        shared.edits().events.reserve(FROM_AUDIO);
        // SAFETY: the calls VST3 prescribes, in its order, on this thread.
        unsafe {
            let host = module.host.as_com_ref::<IHostApplication>().map_or(null_mut(), |h| h.as_ptr().cast::<FUnknown>());
            let component = module.make::<IComponent>(&class).ok_or_else(|| anyhow::anyhow!("the plugin could not be created"))?;
            anyhow::ensure!(component.initialize(host) == kResultOk, "the plugin could not be initialized");
            let Some(processor) = component.cast::<IAudioProcessor>() else {
                component.terminate();
                anyhow::bail!("the plugin does not process audio");
            };
            let mut controller = component.cast::<IEditController>();
            let split = controller.is_none();
            if split {
                let mut id: TUID = [0; 16];
                if component.getControllerClassId(&mut id) == kResultOk {
                    controller = module.make::<IEditController>(&id).filter(|c| c.initialize(host) == kResultOk);
                }
            }
            let handler = ComWrapper::new(Handler(shared.clone()));
            let mut wires = None;
            if let Some(c) = &controller {
                if let Some(h) = handler.as_com_ref::<IComponentHandler>() {
                    c.setComponentHandler(h.as_ptr());
                }
                if let (true, Some(a), Some(b)) = (split, component.cast::<IConnectionPoint>(), c.cast::<IConnectionPoint>()) {
                    a.connect(b.as_ptr());
                    b.connect(a.as_ptr());
                    wires = Some((a, b));
                }
            }
            let i = Self {
                info,
                component,
                processor,
                controller,
                split,
                wires,
                shared,
                metas: RefCell::default(),
                applied: RefCell::default(),
                active: Cell::new(false),
                rate: Cell::new(48_000),
                gui: RefCell::default(),
                has_gui: Cell::new(None),
                _handler: handler,
                _module: module.clone(),
            };
            if let Ok(state) = i.component_state() {
                i.tell_controller(&state);
            }
            i.learn();
            Ok(i)
        }
    }

    /// Reads what we need to know about the parameters.
    fn learn(&self) {
        let mut all = Metas::new();
        self.each_param(|p| {
            let read_only = is(p, ParameterInfo_::ParameterFlags_::kIsReadOnly);
            all.insert(p.id, Meta { steps: p.stepCount.max(0), read_only, units: wide(&p.units) });
        });
        let all = Arc::new(all);
        self.shared.edits().metas = all.clone();
        *self.metas.borrow_mut() = all;
    }

    fn metas(&self) -> Arc<Metas> {
        self.metas.borrow().clone()
    }

    fn each_param(&self, mut f: impl FnMut(&ParameterInfo)) {
        let Some(c) = &self.controller else { return };
        // SAFETY: main thread; the structure is the plugin's to fill.
        unsafe {
            for i in 0..c.getParameterCount().clamp(0, MAX_PARAMS) {
                let mut p: ParameterInfo = std::mem::zeroed();
                if c.getParameterInfo(i, &mut p) == kResultOk {
                    f(&p);
                }
            }
        }
    }

    /// Path of every unit ("Filter/Envelope").
    fn groups(&self) -> HashMap<UnitID, String> {
        let mut out = HashMap::new();
        let Some(units) = self.controller.as_ref().and_then(|c| c.cast::<IUnitInfo>()) else { return out };
        let mut raw: HashMap<UnitID, (UnitID, String)> = HashMap::new();
        // SAFETY: as above.
        unsafe {
            for i in 0..units.getUnitCount().clamp(0, 4096) {
                let mut u: UnitInfo = std::mem::zeroed();
                if units.getUnitInfo(i, &mut u) == kResultOk && u.id != kRootUnitId {
                    raw.insert(u.id, (u.parentUnitId, wide(&u.name)));
                }
            }
        }
        for id in raw.keys() {
            let (mut at, mut path) = (*id, Vec::new());
            while let Some((parent, name)) = raw.get(&at).filter(|_| path.len() < 8) {
                path.push(name.as_str());
                at = *parent;
            }
            path.reverse();
            out.insert(*id, path.join("/"));
        }
        out
    }

    fn component_state(&self) -> anyhow::Result<Vec<u8>> {
        // SAFETY: the stream lives through the call.
        let (r, data) = Stream::write(|s| unsafe { self.component.getState(s) });
        anyhow::ensure!(r == kResultOk || r == kNotImplemented, "the plugin could not save its settings");
        Ok(data)
    }

    /// Tells the controller what the component's settings are.
    fn tell_controller(&self, state: &[u8]) {
        if let Some(c) = &self.controller {
            // SAFETY: the stream lives through the call.
            Stream::read(state, |s| unsafe { c.setComponentState(s) });
        }
    }

    /// Passes on to the controller what the engine set.
    fn follow(&self) {
        let mut last: Vec<(u32, f64)> = Vec::new();
        if let Some(rx) = self.applied.borrow_mut().as_mut() {
            while let Ok((id, v)) = rx.pop() {
                match last.iter_mut().find(|x| x.0 == id) {
                    Some(x) => x.1 = v,
                    None => last.push((id, v)),
                }
            }
        }
        if let Some(c) = &self.controller {
            for (id, v) in last {
                // SAFETY: main thread.
                unsafe { c.setParamNormalized(id, v) };
            }
        }
    }

    fn buses(&self, dir: BusDirections) -> i32 {
        // SAFETY: main thread.
        unsafe { self.component.getBusCount(MediaTypes_::kAudio as MediaType, dir as BusDirection) }.clamp(0, MAX_PORTS as i32)
    }

    fn bus(&self, dir: BusDirections, i: i32) -> Option<BusInfo> {
        // SAFETY: main thread; the structure is the plugin's to fill.
        unsafe {
            let mut b: BusInfo = std::mem::zeroed();
            (self.component.getBusInfo(MediaTypes_::kAudio as MediaType, dir as BusDirection, i, &mut b) == kResultOk).then_some(b)
        }
    }

    /// Asks for stereo wherever we connect something, and for what the
    /// plugin likes elsewhere. If it takes neither it keeps its own layout,
    /// which `layout` reads.
    fn arrange(&self) {
        let list = |dir: BusDirections, stereo: i32| -> Vec<SpeakerArrangement> {
            (0..self.buses(dir))
                .map(|i| {
                    let mut a = SpeakerArr::kStereo;
                    if i >= stereo {
                        // SAFETY: main thread.
                        unsafe { self.processor.getBusArrangement(dir as BusDirection, i, &mut a) };
                    }
                    a
                })
                .collect()
        };
        // First with a stereo sidechain, then without.
        for stereo in [2, 1] {
            let (mut ins, mut outs) = (list(BusDirections_::kInput, stereo), list(BusDirections_::kOutput, 1));
            // SAFETY: the lists live through the call.
            let r = unsafe { self.processor.setBusArrangements(ins.as_mut_ptr(), ins.len() as i32, outs.as_mut_ptr(), outs.len() as i32) };
            if r == kResultTrue {
                return;
            }
        }
    }

    /// Channel counts, the main bus and the sidechain (for inputs).
    fn layout(&self, dir: BusDirections) -> (Vec<u32>, Option<usize>, Option<usize>) {
        let all: Vec<Option<BusInfo>> = (0..self.buses(dir)).map(|i| self.bus(dir, i)).collect();
        let counts: Vec<u32> = all.iter().map(|b| b.as_ref().map_or(0, |b| (b.channelCount.max(0) as u32).min(MAX_PORT_CHANNELS))).collect();
        let of = |kind: BusTypes, not: Option<usize>| {
            (0..all.len()).find(|i| counts[*i] > 0 && Some(*i) != not && all[*i].as_ref().is_some_and(|b| b.busType as BusTypes == kind))
        };
        let main = of(BusTypes_::kMain, None).or_else(|| counts.iter().position(|c| *c > 0));
        let side = of(BusTypes_::kAux, main);
        (counts, main, side)
    }

    fn setup(&self, rate: u32, offline: bool) -> bool {
        let mut s = ProcessSetup {
            processMode: mode(offline),
            symbolicSampleSize: SymbolicSampleSizes_::kSample32 as i32,
            maxSamplesPerBlock: BLOCK as i32,
            sampleRate: rate as f64,
        };
        // SAFETY: main thread, not active.
        fine(unsafe { self.processor.setupProcessing(&mut s) })
    }

    /// Hands waiting values to a component that is not running, so its
    /// state has them.
    fn flush(&self) {
        if self.active.get() {
            return;
        }
        let waiting = std::mem::take(&mut self.shared.edits().pending);
        if waiting.is_empty() {
            return;
        }
        let (changes, out_changes) = (Changes::new(waiting.len(), 1), Changes::new(256, 4));
        for (id, v) in &waiting {
            changes.add(*id, 0, *v);
        }
        let (events, out_events) = (Events::new(1), Events::new(64));
        // SAFETY: main thread, not active; a block of no frames only
        // carries parameters.
        unsafe {
            if !self.setup(self.rate.get(), false) || !fine(self.component.setActive(1)) {
                self.shared.edits().pending = waiting;
                return;
            }
            super::as_audio_thread(|| {
                self.processor.setProcessing(1);
                let mut data: ProcessData = std::mem::zeroed();
                data.symbolicSampleSize = SymbolicSampleSizes_::kSample32 as i32;
                data.inputParameterChanges = changes.raw();
                data.outputParameterChanges = out_changes.raw();
                data.inputEvents = events.raw();
                data.outputEvents = out_events.raw();
                self.processor.process(&mut data);
                self.processor.setProcessing(0);
            });
            self.component.setActive(0);
        }
    }

    fn view(&self) -> Option<ComPtr<IPlugView>> {
        self.gui.borrow().as_ref().map(|g| g.view.clone())
    }

    fn new_view(&self) -> Option<ComPtr<IPlugView>> {
        let c = self.controller.as_ref()?;
        // SAFETY: main thread; the view comes with a reference for us.
        unsafe {
            let v = ComPtr::from_raw(c.createView(ViewType::kEditor))?;
            (v.isPlatformTypeSupported(kPlatformTypeHWND) == kResultTrue).then_some(v)
        }
    }
}

fn mode(offline: bool) -> i32 {
    (if offline { ProcessModes_::kOffline } else { ProcessModes_::kRealtime }) as i32
}

/// Many plugins answer "not implemented" or "no" to calls that only tell
/// them something.
fn fine(r: tresult) -> bool {
    r == kResultOk || r == kResultFalse || r == kNotImplemented
}

fn is(p: &ParameterInfo, flag: ParameterInfo_::ParameterFlags) -> bool {
    p.flags & flag as i32 != 0
}

fn rect(w: u32, h: u32) -> ViewRect {
    ViewRect { left: 0, top: 0, right: w as i32, bottom: h as i32 }
}

fn size_of(v: &ComPtr<IPlugView>) -> Option<(u32, u32)> {
    let mut r = rect(0, 0);
    // SAFETY: main thread.
    let ok = unsafe { v.getSize(&mut r) } == kResultOk;
    let (w, h) = (r.right - r.left, r.bottom - r.top);
    (ok && w > 0 && h > 0).then_some((w.min(16_384) as u32, h.min(16_384) as u32))
}

impl Instance for Vst3Instance {
    fn info(&self) -> &PluginInfo {
        &self.info
    }

    fn params(&self) -> Vec<ParamInfo> {
        use ParameterInfo_::ParameterFlags_::*;
        self.learn();
        let (groups, metas) = (self.groups(), self.metas());
        let mut out = Vec::new();
        self.each_param(|p| {
            let Some(m) = metas.get(&p.id) else { return };
            let name = wide(&p.title);
            out.push(ParamInfo {
                id: p.id,
                group: groups.get(&p.unitId).cloned().unwrap_or_default(),
                min: 0.0,
                max: m.steps.max(1) as f64,
                default: m.plain(p.defaultNormalizedValue),
                stepped: m.steps > 0,
                // Some toolkits offer a parameter for every MIDI controller.
                hidden: is(p, kIsHidden) || name.starts_with("MIDI CC "),
                read_only: m.read_only,
                automatable: is(p, kCanAutomate),
                name,
            });
        });
        out
    }

    fn param_value(&self, id: u32) -> Option<f64> {
        let metas = self.metas();
        let m = metas.get(&id)?;
        // SAFETY: main thread.
        let v = unsafe { self.controller.as_ref()?.getParamNormalized(id) };
        v.is_finite().then(|| m.plain(v))
    }

    fn param_text(&self, id: u32, value: f64) -> Option<String> {
        let metas = self.metas();
        let m = metas.get(&id)?;
        let mut buf: String128 = [0; 128];
        // SAFETY: main thread; the buffer has the size VST3 names.
        if unsafe { self.controller.as_ref()?.getParamStringByValue(id, m.normal(value), &mut buf) } != kResultOk {
            return None;
        }
        let text = wide(&buf);
        Some(if m.units.is_empty() || text.is_empty() || text.ends_with(&m.units) { text } else { format!("{text} {}", m.units) })
    }

    fn param_parse(&self, id: u32, text: &str) -> Option<f64> {
        let metas = self.metas();
        let m = metas.get(&id)?;
        let text = text.trim();
        let bare = if m.units.is_empty() { text } else { text.strip_suffix(m.units.as_str()).unwrap_or(text).trim() };
        for t in [text, bare] {
            let mut buf: String128 = [0; 128];
            put_wide(t, &mut buf);
            let mut v = f64::NAN;
            // SAFETY: main thread; the text ends with a zero.
            if unsafe { self.controller.as_ref()?.getParamValueByString(id, buf.as_mut_ptr(), &mut v) } == kResultOk && v.is_finite() {
                return Some(m.plain(v));
            }
        }
        None
    }

    fn set_params(&self, values: &[(u32, f64)]) {
        if self.active.get() {
            return;
        }
        let metas = self.metas();
        for (id, v) in values {
            let n = normal(&metas, *id, *v);
            if let Some(c) = &self.controller {
                // SAFETY: main thread.
                unsafe { c.setParamNormalized(*id, n) };
            }
            self.shared.edits().deliver(*id, n);
        }
    }

    fn take_events(&self) -> Vec<AudioEvent> {
        let mut e = self.shared.edits();
        // The list keeps its room (see `Shared::edit`).
        let out = e.events.clone();
        e.events.clear();
        out
    }

    fn save_state(&self) -> anyhow::Result<Vec<u8>> {
        self.flush();
        let component = self.component_state()?;
        let mut controller = Vec::new();
        if let (Some(c), true) = (&self.controller, self.split) {
            // SAFETY: the stream lives through the call.
            let (r, data) = Stream::write(|s| unsafe { c.getState(s) });
            if r == kResultOk {
                controller = data;
            }
        }
        Ok(Preset { class: self.info.id.clone(), component, controller }.write())
    }

    /// A plugin that does not take its settings starts with its own: what
    /// another program kept may not be what it wants, and a project is
    /// worth more than one sound in it.
    fn load_state(&self, state: &[u8]) -> anyhow::Result<()> {
        let p = Preset::read(state).unwrap_or_else(|| Preset { component: state.to_vec(), ..Preset::default() });
        if !p.component.is_empty() {
            // SAFETY: the streams live through the calls.
            Stream::read(&p.component, |s| unsafe { self.component.setState(s) });
            self.tell_controller(&p.component);
        }
        if let Some(c) = self.controller.as_ref().filter(|_| self.split && !p.controller.is_empty()) {
            // SAFETY: as above.
            Stream::read(&p.controller, |s| unsafe { c.setState(s) });
        }
        Ok(())
    }

    fn activate(&self, sample_rate: u32, offline: bool) -> anyhow::Result<Box<dyn Processor>> {
        anyhow::ensure!(!self.active.get(), "already active");
        self.learn();
        // SAFETY: main thread, not active; VST3's order of calls.
        unsafe {
            let float = self.processor.canProcessSampleSize(SymbolicSampleSizes_::kSample32 as i32);
            anyhow::ensure!(float == kResultTrue, "the plugin cannot work with 32-bit audio");
            self.arrange();
            anyhow::ensure!(self.setup(sample_rate, offline), "the plugin refused {sample_rate} Hz");
            let (ins, main_in, sidechain) = self.layout(BusDirections_::kInput);
            let (outs, main_out, _) = self.layout(BusDirections_::kOutput);
            let audio = MediaTypes_::kAudio as MediaType;
            for i in 0..ins.len() {
                let on = Some(i) == main_in || Some(i) == sidechain;
                self.component.activateBus(audio, BusDirections_::kInput as BusDirection, i as i32, on as TBool);
            }
            for i in 0..outs.len() {
                self.component.activateBus(audio, BusDirections_::kOutput as BusDirection, i as i32, (Some(i) == main_out) as TBool);
            }
            let (event, input) = (MediaTypes_::kEvent as MediaType, BusDirections_::kInput as BusDirection);
            let notes = self.component.getBusCount(event, input) > 0;
            if notes {
                self.component.activateBus(event, input, 0, 1);
            }
            anyhow::ensure!(fine(self.component.setActive(1)), "the plugin could not be started");
            self.active.set(true);
            self.rate.set(sample_rate);
            self.shared.restart.store(false, Ordering::Release);

            let mut silence = None;
            if let Some(map) = self.controller.as_ref().and_then(|c| c.cast::<IMidiMapping>()) {
                let mut id = 0;
                if map.getMidiControllerAssignment(0, 0, ALL_SOUND_OFF, &mut id) == kResultOk {
                    silence = Some(id);
                }
            }
            let (mut tx, edits) = RingBuffer::new(FROM_AUDIO);
            {
                let mut e = self.shared.edits();
                for v in e.pending.drain(..) {
                    let _ = tx.push(v);
                }
                e.to_audio = Some(tx);
            }
            let (back, applied) = RingBuffer::new(FROM_AUDIO);
            *self.applied.borrow_mut() = Some(applied);
            let tail = self.processor.getTailSamples();
            Ok(Box::new(Vst3Processor {
                processor: self.processor.clone(),
                metas: self.metas(),
                edits,
                applied: back,
                ins: Buses::new(&ins, main_in),
                outs: Buses::new(&outs, main_out),
                sidechain,
                notes,
                silence,
                changes: Changes::new(TO_AUDIO + 256, 2),
                out_changes: Changes::new(512, 4),
                events: Events::new(MAX_NOTES + 128),
                out_events: Events::new(256),
                held: 0,
                hush: false,
                started: false,
                rate: sample_rate as f64,
                offline,
                steady: 0,
                quiet: 0,
                tail: if tail == kInfiniteTail { u64::MAX } else { (tail as u64).max((PATIENCE * sample_rate as f64) as u64) },
            }))
        }
    }

    fn deactivate(&self) {
        if self.active.replace(false) {
            // SAFETY: main thread; the processor was stopped before.
            unsafe { self.component.setActive(0) };
            self.follow();
            *self.applied.borrow_mut() = None;
            self.shared.edits().to_audio = None;
        }
    }

    fn latency(&self) -> u32 {
        // SAFETY: main thread, active.
        unsafe { self.processor.getLatencySamples() }.min(self.rate.get() * 10)
    }

    fn tick(&self) {
        self.follow();
    }

    fn take_requests(&self) -> Requests {
        let take = |f: &AtomicBool| f.swap(false, Ordering::AcqRel);
        let s = &self.shared;
        let size = s.resize.swap(0, Ordering::AcqRel);
        let params_changed = take(&s.params);
        let mut restart = take(&s.restart);
        if params_changed {
            let before = self.metas();
            self.learn();
            // The audio half counts in steps, too.
            restart |= before != self.metas();
        }
        Requests {
            restart,
            params_changed,
            values_changed: take(&s.values),
            dirty: take(&s.dirty),
            gui_resize: (size != 0).then_some(((size >> 32) as u32, size as u32)),
            gui_show: None,
        }
    }

    fn has_gui(&self) -> bool {
        if let Some(known) = self.has_gui.get() {
            return known;
        }
        let has = cfg!(windows) && self.new_view().is_some();
        self.has_gui.set(Some(has));
        has
    }

    fn gui_open(&self, parent: usize, scale: f64) -> anyhow::Result<(u32, u32)> {
        let view = self.new_view().ok_or_else(|| anyhow::anyhow!("the plugin has no window"))?;
        let frame = ComWrapper::new(PlugFrame(self.shared.clone()));
        self.shared.size.store(0, Ordering::Release);
        // SAFETY: the order of calls VST3 prescribes for a view.
        unsafe {
            if let Some(f) = frame.as_com_ref::<IPlugFrame>() {
                view.setFrame(f.as_ptr());
            }
            if let Some(s) = view.cast::<IPlugViewContentScaleSupport>() {
                s.setContentScaleFactor(scale as f32);
            }
            let attached = view.attached(parent as *mut c_void, kPlatformTypeHWND) == kResultOk;
            if !attached {
                view.setFrame(null_mut());
                anyhow::bail!("the plugin could not open its window");
            }
        }
        let (w, h) = size_of(&view).unwrap_or((640, 400));
        self.shared.size.store(pack(w, h), Ordering::Release);
        *self.gui.borrow_mut() = Some(Gui { view, _frame: frame });
        Ok((w, h))
    }

    fn gui_close(&self) {
        let gui = self.gui.borrow_mut().take();
        if let Some(g) = gui {
            // SAFETY: main thread, attached before.
            unsafe {
                g.view.setFrame(null_mut());
                g.view.removed();
            }
        }
    }

    fn gui_resizable(&self) -> bool {
        // SAFETY: main thread.
        self.view().is_some_and(|v| unsafe { v.canResize() } == kResultTrue)
    }

    fn gui_adjust(&self, w: u32, h: u32) -> (u32, u32) {
        let Some(v) = self.view() else { return (w, h) };
        let mut r = rect(w, h);
        // SAFETY: main thread.
        let ok = unsafe { v.checkSizeConstraint(&mut r) } == kResultTrue;
        let (a, b) = (r.right - r.left, r.bottom - r.top);
        if ok && a > 0 && b > 0 {
            (a as u32, b as u32)
        } else {
            (w, h)
        }
    }

    fn gui_resize(&self, w: u32, h: u32) {
        let Some(v) = self.view() else { return };
        if self.shared.size.swap(pack(w, h), Ordering::AcqRel) != pack(w, h) {
            // SAFETY: main thread.
            unsafe { v.onSize(&mut rect(w, h)) };
        }
    }

    fn gui_scale(&self, scale: f64) {
        if let Some(s) = self.view().and_then(|v| v.cast::<IPlugViewContentScaleSupport>()) {
            // SAFETY: main thread.
            unsafe { s.setContentScaleFactor(scale as f32) };
        }
    }
}

impl Drop for Vst3Instance {
    fn drop(&mut self) {
        self.gui_close();
        self.deactivate();
        // SAFETY: the last calls, in reverse of `create`.
        unsafe {
            if let Some((a, b)) = self.wires.take() {
                a.disconnect(b.as_ptr());
                b.disconnect(a.as_ptr());
            }
            if let Some(c) = self.controller.take() {
                c.setComponentHandler(null_mut());
                if self.split {
                    c.terminate();
                }
            }
            self.component.terminate();
        }
    }
}

// ---- the audio thread ----------------------------------------------------

struct Buses {
    bufs: Buffers,
    raw: Vec<AudioBusBuffers>,
}

impl Buses {
    fn new(counts: &[u32], main: Option<usize>) -> Self {
        let mut bufs = Buffers::new(counts, main);
        let raw = (0..counts.len())
            .map(|p| AudioBusBuffers { numChannels: counts[p] as i32, silenceFlags: 0, __field0: AudioBusBuffers__type0 { channelBuffers32: bufs.pointers(p) } })
            .collect();
        Self { bufs, raw }
    }
}

struct Vst3Processor {
    processor: ComPtr<IAudioProcessor>,
    metas: Arc<Metas>,
    /// What the plugin's window changed (normalized).
    edits: Consumer<(u32, f64)>,
    applied: Producer<(u32, f64)>,
    ins: Buses,
    outs: Buses,
    sidechain: Option<usize>,
    /// It takes notes at all.
    notes: bool,
    /// The parameter that stands for "all sound off".
    silence: Option<u32>,
    changes: Changes,
    out_changes: Changes,
    events: Events,
    out_events: Events,
    /// One bit per key that sounds.
    held: u128,
    /// The held notes end with the next block.
    hush: bool,
    started: bool,
    rate: f64,
    offline: bool,
    steady: i64,
    /// Frames since anything was last heard, in or out.
    quiet: u64,
    tail: u64,
}

// SAFETY: one thread at a time uses it, which is all the pointers and cells
// need; the instance outlives it (see the host).
unsafe impl Send for Vst3Processor {}

/// The transport as VST3 describes it.
fn context(ctx: &FxContext, rate: f64, steady: i64) -> ProcessContext {
    use ProcessContext_::StatesAndFlags_::*;
    let beats = ctx.position.max(0.0) / PPQ as f64;
    let bar = 4.0 * ctx.numerator.max(1) as f64 / ctx.denominator.max(1) as f64;
    // SAFETY: plain numbers.
    let mut c: ProcessContext = unsafe { std::mem::zeroed() };
    c.state = (kProjectTimeMusicValid | kTempoValid | kBarPositionValid | kTimeSigValid | kContTimeValid) as u32;
    if ctx.playing {
        c.state |= kPlaying as u32;
    }
    c.sampleRate = rate;
    c.projectTimeSamples = (beats * 60.0 / ctx.tempo.max(1.0) * rate).round() as i64;
    c.continousTimeSamples = steady;
    c.projectTimeMusic = beats;
    c.barPositionMusic = (beats / bar).floor() * bar;
    c.tempo = ctx.tempo;
    c.timeSigNumerator = ctx.numerator.clamp(1, 999) as i32;
    c.timeSigDenominator = ctx.denominator.clamp(1, 999) as i32;
    c
}

fn silent(l: &[f32], r: &[f32]) -> bool {
    l.iter().chain(r.iter()).all(|x| x.abs() < 1e-6)
}

impl Vst3Processor {
    fn end_notes(&mut self, frame: u32) {
        while self.held != 0 {
            let key = self.held.trailing_zeros();
            self.held &= self.held - 1;
            self.events.note(frame, false, key as u8, 0.0);
        }
        if let Some(id) = self.silence {
            self.changes.add(id, frame as i32, 1.0);
        }
    }

    fn note(&mut self, e: &NoteEvent, n: usize) {
        let (frame, key) = (e.frame.min(n as u32 - 1), e.key & 127);
        match e.kind {
            NoteKind::On => {
                self.held |= 1 << key;
                self.events.note(frame, true, key, e.velocity.clamp(0.0, 1.0));
            }
            NoteKind::Off => {
                self.held &= !(1 << key);
                self.events.note(frame, false, key, 0.0);
            }
            NoteKind::AllOff => self.end_notes(frame),
        }
    }
}

impl Processor for Vst3Processor {
    fn process(&mut self, b: Block) -> bool {
        let Block { l, r, notes, params, ctx, out } = b;
        let n = l.len();
        if n == 0 {
            return true;
        }
        // SAFETY: audio thread (the caller says so), plugin active; every
        // buffer and list lives through the call.
        unsafe {
            if !self.started {
                self.started = true;
                self.processor.setProcessing(1);
            }
            let heard = !silent(l, r) || !notes.is_empty();

            self.changes.clear();
            self.out_changes.clear();
            self.events.clear();
            self.out_events.clear();
            while let Ok((id, v)) = self.edits.pop() {
                self.changes.add(id, 0, v);
            }
            for (id, v) in params {
                let v = normal(&self.metas, *id, *v);
                self.changes.add(*id, 0, v);
                let _ = self.applied.push((*id, v));
            }
            if std::mem::take(&mut self.hush) {
                self.end_notes(0);
            }
            if self.notes {
                for e in notes {
                    self.note(e, n);
                }
            }

            if let Some(m) = self.ins.bufs.main {
                self.ins.bufs.feed(m, l, r);
            }
            if let Some(s) = self.sidechain {
                self.ins.bufs.feed(s, &ctx.sc_l[..n], &ctx.sc_r[..n]);
            }
            self.outs.bufs.clear();
            for b in self.ins.raw.iter_mut().chain(self.outs.raw.iter_mut()) {
                b.silenceFlags = 0;
            }
            let mut context = context(ctx, self.rate, self.steady);
            let mut data = ProcessData {
                processMode: mode(self.offline),
                symbolicSampleSize: SymbolicSampleSizes_::kSample32 as i32,
                numSamples: n as i32,
                numInputs: self.ins.raw.len() as i32,
                numOutputs: self.outs.raw.len() as i32,
                inputs: self.ins.raw.as_mut_ptr(),
                outputs: self.outs.raw.as_mut_ptr(),
                inputParameterChanges: self.changes.raw(),
                outputParameterChanges: self.out_changes.raw(),
                inputEvents: self.events.raw(),
                outputEvents: self.out_events.raw(),
                processContext: &mut context,
            };
            let result = self.processor.process(&mut data);
            self.steady += n as i64;
            for (id, v) in self.out_changes.last() {
                let _ = self.applied.push((id, v));
                if let Some(m) = self.metas.get(&id).filter(|m| !m.read_only) {
                    let _ = out.push(AudioEvent::Value(id, m.plain(v)));
                }
            }
            if !fine(result) {
                // Its output means nothing: the signal passes through.
                return false;
            }
            if let Some(m) = self.outs.bufs.main {
                self.outs.bufs.read(m, l, r);
            }
            self.quiet = if heard || self.held != 0 || !silent(l, r) { 0 } else { self.quiet.saturating_add(n as u64) };
            self.quiet < self.tail
        }
    }

    fn wanted(&self) -> bool {
        self.hush || !self.edits.is_empty()
    }

    fn reset(&mut self) {
        self.quiet = 0;
        self.hush = self.held != 0;
        if self.started {
            // SAFETY: audio thread, active. Off and on again drops tails.
            unsafe {
                self.processor.setProcessing(0);
                self.processor.setProcessing(1);
            }
        }
    }

    fn stop(&mut self) {
        if self.started {
            self.started = false;
            // SAFETY: the engine is done with it; this thread stands in.
            unsafe { self.processor.setProcessing(0) };
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_are_written_the_way_everybody_writes_them() {
        let id = vst3::uid(0x6E332252, 0x54224A00, 0xAA69301A, 0xF318797D);
        assert_eq!(id_text(&id), "6E33225254224A00AA69301AF318797D");
        assert_eq!(parse_id("6E33225254224A00AA69301AF318797D"), Some(id));
        assert_eq!(parse_id("6E33"), None);
        assert_eq!(parse_id("ZZ33225254224A00AA69301AF318797D"), None);
    }
}
