//! Small VST3 plugins of our own to test the host with: compiled into the
//! engine's tests, and as a real file by `examples/mm6_test_vst3.rs`. Never
//! part of the app.
//!
//! - [`GAIN`], an effect in two halves, like most: gain (0 – 2), a mode
//!   with three steps (1 plays the sidechain), and a delay that is its
//!   latency (steps of 1000 frames, 0 – 4). The gain is in both halves and
//!   only the host keeps them alike; the delay tells the controller about
//!   itself with a message. The view is a window of 300 × 150 that grows
//!   in steps of ten.
//! - [`TONE`], an instrument in one piece that plays a constant level per
//!   note.

#![allow(non_snake_case)]

use std::cell::{Cell, RefCell};
use std::ffi::{c_char, c_void, CStr};
use std::ptr::null_mut;
use std::sync::atomic::{AtomicIsize, AtomicU64, AtomicUsize, Ordering};

use vst3::Steinberg::Vst::*;
use vst3::Steinberg::*;
use vst3::{uid, Class, ComPtr, ComRef, ComWrapper};

pub const GAIN: &str = "4D6D364761696E000000000000000001";
pub const TONE: &str = "4D6D36546F6E65000000000000000002";
const GAIN_ID: TUID = uid(0x4D6D3647, 0x61696E00, 0x00000000, 0x00000001);
const GAIN_CTL: TUID = uid(0x4D6D3647, 0x61696E00, 0x00000000, 0x000000FF);
const TONE_ID: TUID = uid(0x4D6D3654, 0x6F6E6500, 0x00000000, 0x00000002);

pub const P_GAIN: u32 = 11;
pub const P_MODE: u32 = 22;
pub const P_DELAY: u32 = 33;
pub const P_LEVEL: u32 = 55;

/// Objects that exist.
pub static LIVE: AtomicUsize = AtomicUsize::new(0);
/// Calls that came in the wrong order.
pub static WRONG: AtomicUsize = AtomicUsize::new(0);
/// Song position (beats, as bits) the last block was told.
pub static BEATS: AtomicU64 = AtomicU64::new(0);
/// Latency the controller heard of through a message.
pub static HEARD: AtomicIsize = AtomicIsize::new(-1);
/// Size of the view (width << 32 | height), 0 = closed.
pub static VIEW: AtomicU64 = AtomicU64::new(0);

thread_local! {
    /// The view that is open.
    static OPEN: Cell<*const View> = const { Cell::new(std::ptr::null()) };
}

/// Presses a key in the open view, on the plugin main thread: `a` turns
/// the gain to an eighth, `b` makes the view larger.
pub fn press(key: u8) {
    // SAFETY: set while the view is attached, on the same thread.
    unsafe {
        if let Some(v) = OPEN.with(|o| o.get()).as_ref() {
            v.onKeyDown(key as char16, 0, 0);
        }
    }
}

fn check(ok: bool) {
    if !ok {
        WRONG.fetch_add(1, Ordering::SeqCst);
    }
}

fn put(s: &str, out: &mut [TChar]) {
    out.fill(0);
    let last = out.len() - 1;
    for (to, c) in out[..last].iter_mut().zip(s.encode_utf16()) {
        *to = c as TChar;
    }
}

fn put8(s: &str, out: &mut [c_char]) {
    out.fill(0);
    let last = out.len() - 1;
    for (to, c) in out[..last].iter_mut().zip(s.bytes()) {
        *to = c as c_char;
    }
}

struct Alive;

impl Alive {
    fn new() -> Self {
        LIVE.fetch_add(1, Ordering::SeqCst);
        Self
    }
}

impl Drop for Alive {
    fn drop(&mut self) {
        LIVE.fetch_sub(1, Ordering::SeqCst);
    }
}

unsafe fn read_values<const N: usize>(s: *mut IBStream) -> Option<[f64; N]> {
    let s = ComRef::from_raw(s)?;
    let mut out = [0.0; N];
    for v in &mut out {
        let (mut b, mut got) = ([0u8; 8], 0);
        s.read(b.as_mut_ptr().cast(), 8, &mut got);
        if got != 8 {
            return None;
        }
        *v = f64::from_le_bytes(b);
    }
    Some(out)
}

unsafe fn write_values(s: *mut IBStream, values: &[f64]) -> tresult {
    let Some(s) = ComRef::from_raw(s) else { return kInvalidArgument };
    for v in values {
        s.write(v.to_le_bytes().as_mut_ptr().cast(), 8, null_mut());
    }
    kResultOk
}

/// The last value of each parameter that changes in a block.
unsafe fn changes(data: &ProcessData, mut f: impl FnMut(u32, f64)) {
    let Some(c) = ComRef::from_raw(data.inputParameterChanges) else { return };
    for i in 0..c.getParameterCount() {
        if let Some(q) = ComRef::from_raw(c.getParameterData(i)) {
            let (mut at, mut v) = (0, 0.0);
            if q.getPoint(q.getPointCount() - 1, &mut at, &mut v) == kResultOk {
                f(q.getParameterId(), v);
            }
        }
    }
}

unsafe fn stereo_bus(kind: BusTypes, name: &str, dir: BusDirection, bus: *mut BusInfo) -> tresult {
    let b = &mut *bus;
    b.mediaType = MediaTypes_::kAudio as MediaType;
    b.direction = dir;
    b.channelCount = 2;
    b.busType = kind as BusType;
    b.flags = 0;
    put(name, &mut b.name);
    kResultOk
}

fn is_input(dir: BusDirection) -> bool {
    dir == BusDirections_::kInput as BusDirection
}

fn is_audio(media: MediaType) -> bool {
    media == MediaTypes_::kAudio as MediaType
}

// ---- the effect's sound ------------------------------------------------------

struct GainSound {
    _alive: Alive,
    /// Normalized: gain, mode, delay.
    values: Cell<[f64; 3]>,
    active: Cell<bool>,
    latency: Cell<usize>,
    line: RefCell<Vec<[f32; 2]>>,
    at: Cell<usize>,
    host: RefCell<Option<ComPtr<IHostApplication>>>,
    peer: RefCell<Option<ComPtr<IConnectionPoint>>>,
}

impl Class for GainSound {
    type Interfaces = (IComponent, IAudioProcessor, IConnectionPoint);
}

impl IPluginBaseTrait for GainSound {
    unsafe fn initialize(&self, context: *mut FUnknown) -> tresult {
        *self.host.borrow_mut() = ComRef::from_raw(context).and_then(|c| c.cast());
        kResultOk
    }

    unsafe fn terminate(&self) -> tresult {
        check(!self.active.get());
        self.host.borrow_mut().take();
        kResultOk
    }
}

impl IConnectionPointTrait for GainSound {
    unsafe fn connect(&self, other: *mut IConnectionPoint) -> tresult {
        *self.peer.borrow_mut() = ComRef::from_raw(other).map(|o| o.to_com_ptr());
        kResultOk
    }

    unsafe fn disconnect(&self, _other: *mut IConnectionPoint) -> tresult {
        self.peer.borrow_mut().take();
        kResultOk
    }

    unsafe fn notify(&self, _message: *mut IMessage) -> tresult {
        kResultFalse
    }
}

impl GainSound {
    fn wanted_latency(&self) -> usize {
        (self.values.get()[2] * 4.0).round() as usize * 1000
    }

    /// Tells the controller how long the sound takes.
    unsafe fn tell(&self) {
        let (host, peer) = (self.host.borrow(), self.peer.borrow());
        let (Some(h), Some(p)) = (host.as_ref(), peer.as_ref()) else { return };
        let mut id = IMessage_iid;
        let mut iid = IMessage_iid;
        let mut obj: *mut c_void = null_mut();
        if h.createInstance(&mut id, &mut iid, &mut obj) == kResultOk {
            if let Some(m) = ComPtr::from_raw(obj as *mut IMessage) {
                m.setMessageID(c"latency".as_ptr());
                if let Some(a) = ComRef::from_raw(m.getAttributes()) {
                    a.setInt(c"frames".as_ptr(), self.latency.get() as i64);
                }
                p.notify(m.as_ptr());
            }
        }
    }
}

impl IComponentTrait for GainSound {
    unsafe fn getControllerClassId(&self, id: *mut TUID) -> tresult {
        *id = GAIN_CTL;
        kResultOk
    }

    unsafe fn setIoMode(&self, _mode: IoMode) -> tresult {
        kNotImplemented
    }

    unsafe fn getBusCount(&self, media: MediaType, dir: BusDirection) -> int32 {
        if is_audio(media) {
            1 + is_input(dir) as i32
        } else {
            0
        }
    }

    unsafe fn getBusInfo(&self, _media: MediaType, dir: BusDirection, index: int32, bus: *mut BusInfo) -> tresult {
        if index == 0 {
            stereo_bus(BusTypes_::kMain, "Main", dir, bus)
        } else {
            stereo_bus(BusTypes_::kAux, "Sidechain", dir, bus)
        }
    }

    unsafe fn getRoutingInfo(&self, _in: *mut RoutingInfo, _out: *mut RoutingInfo) -> tresult {
        kNotImplemented
    }

    unsafe fn activateBus(&self, _media: MediaType, _dir: BusDirection, _index: int32, _state: TBool) -> tresult {
        check(!self.active.get());
        kResultOk
    }

    unsafe fn setActive(&self, state: TBool) -> tresult {
        check(self.active.get() != (state != 0));
        self.active.set(state != 0);
        if state != 0 {
            self.latency.set(self.wanted_latency());
            self.line.borrow_mut().fill([0.0; 2]);
            self.tell();
        }
        kResultOk
    }

    unsafe fn setState(&self, s: *mut IBStream) -> tresult {
        match read_values::<3>(s) {
            Some(v) => {
                self.values.set(v);
                kResultOk
            }
            None => kResultFalse,
        }
    }

    unsafe fn getState(&self, s: *mut IBStream) -> tresult {
        write_values(s, &self.values.get())
    }
}

impl IAudioProcessorTrait for GainSound {
    unsafe fn setBusArrangements(&self, ins: *mut SpeakerArrangement, ni: int32, outs: *mut SpeakerArrangement, no: int32) -> tresult {
        let ok = ni == 2 && no == 1 && *ins == SpeakerArr::kStereo && *ins.add(1) == SpeakerArr::kStereo && *outs == SpeakerArr::kStereo;
        if ok {
            kResultTrue
        } else {
            kResultFalse
        }
    }

    unsafe fn getBusArrangement(&self, _dir: BusDirection, _index: int32, arr: *mut SpeakerArrangement) -> tresult {
        *arr = SpeakerArr::kStereo;
        kResultOk
    }

    unsafe fn canProcessSampleSize(&self, size: int32) -> tresult {
        if size == SymbolicSampleSizes_::kSample32 {
            kResultTrue
        } else {
            kResultFalse
        }
    }

    unsafe fn getLatencySamples(&self) -> uint32 {
        check(self.active.get());
        self.latency.get() as u32
    }

    unsafe fn setupProcessing(&self, setup: *mut ProcessSetup) -> tresult {
        check(!self.active.get() && (*setup).maxSamplesPerBlock > 0);
        kResultOk
    }

    unsafe fn setProcessing(&self, _state: TBool) -> tresult {
        check(self.active.get());
        kNotImplemented
    }

    unsafe fn process(&self, data: *mut ProcessData) -> tresult {
        check(self.active.get());
        let d = &*data;
        changes(d, |id, v| {
            let mut all = self.values.get();
            all[match id {
                P_GAIN => 0,
                P_MODE => 1,
                _ => 2,
            }] = v;
            self.values.set(all);
        });
        if let Some(c) = d.processContext.as_ref() {
            BEATS.store(c.projectTimeMusic.to_bits(), Ordering::Relaxed);
        }
        if d.numSamples == 0 {
            return kResultOk;
        }
        let [gain, mode, _] = self.values.get();
        let bus = if (mode * 2.0).round() == 1.0 { 1 } else { 0 };
        let input = (*d.inputs.add(bus)).__field0.channelBuffers32;
        let output = (*d.outputs).__field0.channelBuffers32;
        let mut line = self.line.borrow_mut();
        let (len, lag) = (line.len(), self.latency.get());
        for i in 0..d.numSamples as usize {
            let at = self.at.get();
            line[at] = [*(*input).add(i), *(*input.add(1)).add(i)];
            let y = line[(at + len - lag) % len];
            self.at.set((at + 1) % len);
            for (c, y) in y.iter().enumerate() {
                *(*output.add(c)).add(i) = y * (2.0 * gain) as f32;
            }
        }
        kResultOk
    }

    unsafe fn getTailSamples(&self) -> uint32 {
        kNoTail
    }
}

// ---- the effect's controller ---------------------------------------------------

struct GainControl {
    _alive: Alive,
    values: Cell<[f64; 3]>,
    /// Something only the controller knows.
    color: Cell<f64>,
    handler: RefCell<Option<ComPtr<IComponentHandler>>>,
}

impl Class for GainControl {
    type Interfaces = (IEditController, IConnectionPoint, IUnitInfo);
}

impl IPluginBaseTrait for GainControl {
    unsafe fn initialize(&self, _context: *mut FUnknown) -> tresult {
        kResultOk
    }

    unsafe fn terminate(&self) -> tresult {
        check(self.handler.borrow().is_none());
        kResultOk
    }
}

impl IConnectionPointTrait for GainControl {
    unsafe fn connect(&self, _other: *mut IConnectionPoint) -> tresult {
        kResultOk
    }

    unsafe fn disconnect(&self, _other: *mut IConnectionPoint) -> tresult {
        kResultOk
    }

    unsafe fn notify(&self, message: *mut IMessage) -> tresult {
        let Some(m) = ComRef::from_raw(message) else { return kInvalidArgument };
        if CStr::from_ptr(m.getMessageID()) == c"latency" {
            let mut n = 0;
            if ComRef::from_raw(m.getAttributes()).is_some_and(|a| a.getInt(c"frames".as_ptr(), &mut n) == kResultOk) {
                HEARD.store(n as isize, Ordering::SeqCst);
            }
        }
        kResultOk
    }
}

impl IUnitInfoTrait for GainControl {
    unsafe fn getUnitCount(&self) -> int32 {
        2
    }

    unsafe fn getUnitInfo(&self, i: int32, info: *mut UnitInfo) -> tresult {
        let u = &mut *info;
        u.id = i;
        u.parentUnitId = if i == 0 { kNoParentUnitId } else { kRootUnitId };
        u.programListId = -1;
        put(if i == 0 { "Root" } else { "Level" }, &mut u.name);
        kResultOk
    }

    unsafe fn getProgramListCount(&self) -> int32 {
        0
    }
    unsafe fn getProgramListInfo(&self, _: int32, _: *mut ProgramListInfo) -> tresult {
        kResultFalse
    }
    unsafe fn getProgramName(&self, _: ProgramListID, _: int32, _: *mut String128) -> tresult {
        kResultFalse
    }
    unsafe fn getProgramInfo(&self, _: ProgramListID, _: int32, _: vst3::Steinberg::Vst::CString, _: *mut String128) -> tresult {
        kResultFalse
    }
    unsafe fn hasProgramPitchNames(&self, _: ProgramListID, _: int32) -> tresult {
        kResultFalse
    }
    unsafe fn getProgramPitchName(&self, _: ProgramListID, _: int32, _: int16, _: *mut String128) -> tresult {
        kResultFalse
    }
    unsafe fn getSelectedUnit(&self) -> UnitID {
        0
    }
    unsafe fn selectUnit(&self, _: UnitID) -> tresult {
        kResultFalse
    }
    unsafe fn getUnitByBus(&self, _: MediaType, _: BusDirection, _: int32, _: int32, _: *mut UnitID) -> tresult {
        kResultFalse
    }
    unsafe fn setUnitProgramData(&self, _: int32, _: int32, _: *mut IBStream) -> tresult {
        kResultFalse
    }
}

unsafe fn describe(p: *mut ParameterInfo, id: u32, name: &str, units: &str, steps: i32, default: f64, unit: UnitID) -> tresult {
    let p = &mut *p;
    p.id = id;
    put(name, &mut p.title);
    put(name, &mut p.shortTitle);
    put(units, &mut p.units);
    p.stepCount = steps;
    p.defaultNormalizedValue = default;
    p.unitId = unit;
    p.flags = ParameterInfo_::ParameterFlags_::kCanAutomate;
    kResultOk
}

fn index(id: u32) -> Option<usize> {
    [P_GAIN, P_MODE, P_DELAY].iter().position(|x| *x == id)
}

impl GainControl {
    /// What turning the gain in the view does.
    pub unsafe fn turn(&self, v: f64) {
        let mut all = self.values.get();
        all[0] = v;
        self.values.set(all);
        if let Some(h) = self.handler.borrow().as_ref() {
            h.beginEdit(P_GAIN);
            h.performEdit(P_GAIN, v);
            h.endEdit(P_GAIN);
        }
    }
}

impl IEditControllerTrait for GainControl {
    unsafe fn setComponentState(&self, s: *mut IBStream) -> tresult {
        if let Some(v) = read_values::<3>(s) {
            self.values.set(v);
        }
        kResultOk
    }

    unsafe fn setState(&self, s: *mut IBStream) -> tresult {
        if let Some([c]) = read_values::<1>(s) {
            self.color.set(c);
        }
        kResultOk
    }

    unsafe fn getState(&self, s: *mut IBStream) -> tresult {
        write_values(s, &[self.color.get()])
    }

    unsafe fn getParameterCount(&self) -> int32 {
        3
    }

    unsafe fn getParameterInfo(&self, i: int32, p: *mut ParameterInfo) -> tresult {
        match i {
            0 => describe(p, P_GAIN, "Gain", "%", 0, 0.5, 1),
            1 => describe(p, P_MODE, "Mode", "", 2, 0.0, 0),
            2 => describe(p, P_DELAY, "Delay", "", 4, 0.0, 0),
            _ => kInvalidArgument,
        }
    }

    unsafe fn getParamStringByValue(&self, id: ParamID, v: ParamValue, out: *mut String128) -> tresult {
        let text = match id {
            P_GAIN => format!("{:.1}", v * 200.0),
            P_MODE => ["Main", "Side", "Both"][(v * 2.0).round() as usize].to_owned(),
            _ => format!("{}", (v * 4.0).round()),
        };
        put(&text, &mut *out);
        kResultOk
    }

    unsafe fn getParamValueByString(&self, id: ParamID, text: *mut TChar, v: *mut ParamValue) -> tresult {
        let n = (0..128).find(|i| *text.add(*i) == 0).unwrap_or(0);
        let s: Vec<u16> = (0..n).map(|i| *text.add(i)).collect();
        match String::from_utf16_lossy(&s).parse::<f64>() {
            Ok(x) if id == P_GAIN => {
                *v = x / 200.0;
                kResultOk
            }
            _ => kResultFalse,
        }
    }

    unsafe fn normalizedParamToPlain(&self, _id: ParamID, v: ParamValue) -> ParamValue {
        v
    }

    unsafe fn plainParamToNormalized(&self, _id: ParamID, v: ParamValue) -> ParamValue {
        v
    }

    unsafe fn getParamNormalized(&self, id: ParamID) -> ParamValue {
        index(id).map_or(0.0, |i| self.values.get()[i])
    }

    unsafe fn setParamNormalized(&self, id: ParamID, v: ParamValue) -> tresult {
        let Some(i) = index(id) else { return kInvalidArgument };
        let mut all = self.values.get();
        let before = std::mem::replace(&mut all[i], v);
        self.values.set(all);
        if i == 2 && before != v {
            if let Some(h) = self.handler.borrow().as_ref() {
                h.restartComponent(RestartFlags_::kLatencyChanged);
            }
        }
        kResultOk
    }

    unsafe fn setComponentHandler(&self, h: *mut IComponentHandler) -> tresult {
        *self.handler.borrow_mut() = ComRef::from_raw(h).map(|h| h.to_com_ptr());
        kResultOk
    }

    unsafe fn createView(&self, name: FIDString) -> *mut IPlugView {
        if CStr::from_ptr(name) != c"editor" {
            return null_mut();
        }
        // The view is the controller's: it leads back to it.
        let me = (self as *const Self) as usize;
        let v = View { _alive: Alive::new(), size: Cell::new((300, 150)), frame: Cell::new(null_mut()), control: me };
        ComWrapper::new(v).to_com_ptr::<IPlugView>().map_or(null_mut(), |p| p.into_raw())
    }
}

struct View {
    _alive: Alive,
    size: Cell<(i32, i32)>,
    frame: Cell<*mut IPlugFrame>,
    control: usize,
}

impl Class for View {
    type Interfaces = (IPlugView,);
}

impl IPlugViewTrait for View {
    unsafe fn isPlatformTypeSupported(&self, kind: FIDString) -> tresult {
        if CStr::from_ptr(kind) == c"HWND" {
            kResultTrue
        } else {
            kResultFalse
        }
    }

    unsafe fn attached(&self, parent: *mut c_void, _kind: FIDString) -> tresult {
        check(!parent.is_null());
        VIEW.store(300 << 32 | 150, Ordering::SeqCst);
        OPEN.with(|o| o.set(self));
        kResultOk
    }

    unsafe fn removed(&self) -> tresult {
        check(self.frame.get().is_null());
        VIEW.store(0, Ordering::SeqCst);
        OPEN.with(|o| o.set(std::ptr::null()));
        kResultOk
    }

    unsafe fn onWheel(&self, _distance: f32) -> tresult {
        kResultFalse
    }

    /// Stands for the mouse (see `press`).
    unsafe fn onKeyDown(&self, key: char16, _code: int16, _modifiers: int16) -> tresult {
        if key == b'a' as char16 {
            (*(self.control as *const GainControl)).turn(0.125);
        } else if let (Some(f), Some(me)) = (ComRef::from_raw(self.frame.get()), self.me()) {
            f.resizeView(me, &mut ViewRect { left: 0, top: 0, right: 400, bottom: 200 });
        }
        kResultTrue
    }

    unsafe fn onKeyUp(&self, _key: char16, _code: int16, _modifiers: int16) -> tresult {
        kResultFalse
    }

    unsafe fn getSize(&self, r: *mut ViewRect) -> tresult {
        let (w, h) = self.size.get();
        *r = ViewRect { left: 0, top: 0, right: w, bottom: h };
        kResultOk
    }

    unsafe fn onSize(&self, r: *mut ViewRect) -> tresult {
        let r = &*r;
        self.size.set((r.right - r.left, r.bottom - r.top));
        VIEW.store((self.size.get().0 as u64) << 32 | self.size.get().1 as u64, Ordering::SeqCst);
        kResultOk
    }

    unsafe fn onFocus(&self, _state: TBool) -> tresult {
        kResultOk
    }

    unsafe fn setFrame(&self, frame: *mut IPlugFrame) -> tresult {
        self.frame.set(frame);
        kResultOk
    }

    unsafe fn canResize(&self) -> tresult {
        kResultTrue
    }

    unsafe fn checkSizeConstraint(&self, r: *mut ViewRect) -> tresult {
        let r = &mut *r;
        r.right = r.left + (r.right - r.left) / 10 * 10;
        kResultTrue
    }
}

impl View {
    /// Its own interface pointer: the header lies right before the data.
    unsafe fn me(&self) -> Option<*mut IPlugView> {
        use vst3::com_scrape_types::Wrapper;
        Some(ComWrapper::<View>::header_from_data(self as *const Self as *mut Self).cast())
    }
}

// ---- the instrument --------------------------------------------------------------

struct Tone {
    _alive: Alive,
    level: Cell<f64>,
    notes: RefCell<[f32; 128]>,
}

impl Class for Tone {
    type Interfaces = (IComponent, IAudioProcessor, IEditController);
}

impl IPluginBaseTrait for Tone {
    unsafe fn initialize(&self, _context: *mut FUnknown) -> tresult {
        kResultOk
    }

    unsafe fn terminate(&self) -> tresult {
        kResultOk
    }
}

impl IComponentTrait for Tone {
    unsafe fn getControllerClassId(&self, _id: *mut TUID) -> tresult {
        kResultFalse
    }

    unsafe fn setIoMode(&self, _mode: IoMode) -> tresult {
        kNotImplemented
    }

    unsafe fn getBusCount(&self, media: MediaType, dir: BusDirection) -> int32 {
        (is_audio(media) != is_input(dir)) as i32
    }

    unsafe fn getBusInfo(&self, _media: MediaType, dir: BusDirection, _index: int32, bus: *mut BusInfo) -> tresult {
        stereo_bus(BusTypes_::kMain, "Out", dir, bus)
    }

    unsafe fn getRoutingInfo(&self, _in: *mut RoutingInfo, _out: *mut RoutingInfo) -> tresult {
        kNotImplemented
    }

    unsafe fn activateBus(&self, _media: MediaType, _dir: BusDirection, _index: int32, _state: TBool) -> tresult {
        kResultOk
    }

    unsafe fn setActive(&self, _state: TBool) -> tresult {
        kResultOk
    }

    unsafe fn setState(&self, s: *mut IBStream) -> tresult {
        if let Some([v]) = read_values::<1>(s) {
            self.level.set(v);
        }
        kResultOk
    }

    unsafe fn getState(&self, s: *mut IBStream) -> tresult {
        write_values(s, &[self.level.get()])
    }
}

impl IAudioProcessorTrait for Tone {
    unsafe fn setBusArrangements(&self, _ins: *mut SpeakerArrangement, ni: int32, _outs: *mut SpeakerArrangement, no: int32) -> tresult {
        if ni == 0 && no == 1 {
            kResultTrue
        } else {
            kResultFalse
        }
    }

    unsafe fn getBusArrangement(&self, _dir: BusDirection, _index: int32, arr: *mut SpeakerArrangement) -> tresult {
        *arr = SpeakerArr::kStereo;
        kResultOk
    }

    unsafe fn canProcessSampleSize(&self, _size: int32) -> tresult {
        kResultTrue
    }

    unsafe fn getLatencySamples(&self) -> uint32 {
        0
    }

    unsafe fn setupProcessing(&self, _setup: *mut ProcessSetup) -> tresult {
        kResultOk
    }

    unsafe fn setProcessing(&self, _state: TBool) -> tresult {
        kResultOk
    }

    unsafe fn process(&self, data: *mut ProcessData) -> tresult {
        let d = &*data;
        changes(d, |_, v| self.level.set(v));
        if d.numSamples == 0 {
            return kResultOk;
        }
        let out = (*d.outputs).__field0.channelBuffers32;
        let events = ComRef::from_raw(d.inputEvents);
        let count = events.map_or(0, |e| e.getEventCount());
        let (mut next, mut notes) = (0, self.notes.borrow_mut());
        for i in 0..d.numSamples {
            while next < count {
                let mut e: Event = std::mem::zeroed();
                events.unwrap().getEvent(next, &mut e);
                if e.sampleOffset > i {
                    break;
                }
                if e.r#type == Event_::EventTypes_::kNoteOnEvent as u16 {
                    notes[e.__field0.noteOn.pitch as usize] = e.__field0.noteOn.velocity;
                } else {
                    notes[e.__field0.noteOff.pitch as usize] = 0.0;
                }
                next += 1;
            }
            let x = notes.iter().sum::<f32>() * self.level.get() as f32;
            *(*out).add(i as usize) = x;
            *(*out.add(1)).add(i as usize) = x;
        }
        kResultOk
    }

    unsafe fn getTailSamples(&self) -> uint32 {
        kNoTail
    }
}

impl IEditControllerTrait for Tone {
    unsafe fn setComponentState(&self, _s: *mut IBStream) -> tresult {
        kResultOk
    }

    unsafe fn setState(&self, _s: *mut IBStream) -> tresult {
        kResultOk
    }

    unsafe fn getState(&self, _s: *mut IBStream) -> tresult {
        kResultOk
    }

    unsafe fn getParameterCount(&self) -> int32 {
        1
    }

    unsafe fn getParameterInfo(&self, _i: int32, p: *mut ParameterInfo) -> tresult {
        describe(p, P_LEVEL, "Level", "", 0, 0.5, 0)
    }

    unsafe fn getParamStringByValue(&self, _id: ParamID, v: ParamValue, out: *mut String128) -> tresult {
        put(&format!("{v:.2}"), &mut *out);
        kResultOk
    }

    unsafe fn getParamValueByString(&self, _id: ParamID, _text: *mut TChar, _v: *mut ParamValue) -> tresult {
        kNotImplemented
    }

    unsafe fn normalizedParamToPlain(&self, _id: ParamID, v: ParamValue) -> ParamValue {
        v
    }

    unsafe fn plainParamToNormalized(&self, _id: ParamID, v: ParamValue) -> ParamValue {
        v
    }

    unsafe fn getParamNormalized(&self, _id: ParamID) -> ParamValue {
        self.level.get()
    }

    unsafe fn setParamNormalized(&self, _id: ParamID, v: ParamValue) -> tresult {
        self.level.set(v);
        kResultOk
    }

    unsafe fn setComponentHandler(&self, _h: *mut IComponentHandler) -> tresult {
        kResultOk
    }

    unsafe fn createView(&self, _name: FIDString) -> *mut IPlugView {
        null_mut()
    }
}

// ---- the file --------------------------------------------------------------------

struct Factory;

impl Class for Factory {
    type Interfaces = (IPluginFactory2,);
}

const CLASSES: [(TUID, &str, &str, &str); 3] = [
    (GAIN_ID, "Audio Module Class", "New Gain", "Fx|Dynamics"),
    (GAIN_CTL, "Component Controller Class", "New Gain Controller", ""),
    (TONE_ID, "Audio Module Class", "New Tone", "Instrument|Synth"),
];

impl IPluginFactoryTrait for Factory {
    unsafe fn getFactoryInfo(&self, info: *mut PFactoryInfo) -> tresult {
        put8("6arshid", &mut (*info).vendor);
        kResultOk
    }

    unsafe fn countClasses(&self) -> int32 {
        CLASSES.len() as i32
    }

    unsafe fn getClassInfo(&self, i: int32, info: *mut PClassInfo) -> tresult {
        let (id, category, name, _) = CLASSES[i as usize];
        let c = &mut *info;
        c.cid = id;
        c.cardinality = i32::MAX;
        put8(category, &mut c.category);
        put8(name, &mut c.name);
        kResultOk
    }

    unsafe fn createInstance(&self, cid: FIDString, iid: FIDString, obj: *mut *mut c_void) -> tresult {
        let made = match *(cid as *const TUID) {
            GAIN_ID => ComWrapper::new(GainSound {
                _alive: Alive::new(),
                values: Cell::new([0.5, 0.0, 0.0]),
                active: Cell::new(false),
                latency: Cell::new(0),
                line: RefCell::new(vec![[0.0; 2]; 8192]),
                at: Cell::new(0),
                host: RefCell::default(),
                peer: RefCell::default(),
            })
            .to_com_ptr::<FUnknown>(),
            GAIN_CTL => ComWrapper::new(GainControl {
                _alive: Alive::new(),
                values: Cell::new([0.5, 0.0, 0.0]),
                color: Cell::new(0.0),
                handler: RefCell::default(),
            })
            .to_com_ptr::<FUnknown>(),
            TONE_ID => ComWrapper::new(Tone { _alive: Alive::new(), level: Cell::new(0.5), notes: RefCell::new([0.0; 128]) }).to_com_ptr::<FUnknown>(),
            _ => None,
        };
        let Some(p) = made else { return kInvalidArgument };
        let raw = p.as_ptr();
        ((*(*raw).vtbl).queryInterface)(raw, iid as *const TUID, obj)
    }
}

impl IPluginFactory2Trait for Factory {
    unsafe fn getClassInfo2(&self, i: int32, info: *mut PClassInfo2) -> tresult {
        let (id, category, name, tags) = CLASSES[i as usize];
        let c = &mut *info;
        c.cid = id;
        put8(category, &mut c.category);
        put8(name, &mut c.name);
        put8(tags, &mut c.subCategories);
        put8("6arshid", &mut c.vendor);
        put8("2.1.0", &mut c.version);
        kResultOk
    }
}

pub fn factory() -> *mut IPluginFactory {
    ComWrapper::new(Factory).to_com_ptr::<IPluginFactory>().map_or(null_mut(), |p| p.into_raw())
}
