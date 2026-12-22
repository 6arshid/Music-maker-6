//! The host as a VST3 plugin sees it: the objects we hand to it. Their
//! methods may be called from any thread, so they only leave notes in
//! [`Shared`]; the instance acts on them in its turn.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::ffi::{c_void, CStr, CString};
use std::ptr::null_mut;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};

use rtrb::Producer;
use vst3::Steinberg::Vst::*;
use vst3::Steinberg::*;
use vst3::{Class, ComRef, ComWrapper};

use super::put_wide;
use crate::plugins::{on_audio_thread, AudioEvent};

type AttrID = IAttrID;

/// A stream in memory.
pub struct Stream {
    data: RefCell<Vec<u8>>,
    at: Cell<usize>,
}

impl Class for Stream {
    type Interfaces = (IBStream,);
}

impl Stream {
    fn new(data: Vec<u8>) -> ComWrapper<Self> {
        ComWrapper::new(Self { data: RefCell::new(data), at: Cell::new(0) })
    }

    fn raw(s: &ComWrapper<Self>) -> *mut IBStream {
        s.as_com_ref::<IBStream>().map_or(null_mut(), |r| r.as_ptr())
    }

    /// Lets `f` read `data`.
    pub fn read(data: &[u8], f: impl FnOnce(*mut IBStream) -> tresult) -> tresult {
        let s = Self::new(data.to_vec());
        f(Self::raw(&s))
    }

    /// What `f` writes.
    pub fn write(f: impl FnOnce(*mut IBStream) -> tresult) -> (tresult, Vec<u8>) {
        let s = Self::new(Vec::new());
        let r = f(Self::raw(&s));
        (r, s.data.take())
    }
}

impl IBStreamTrait for Stream {
    unsafe fn read(&self, buffer: *mut c_void, bytes: int32, got: *mut int32) -> tresult {
        let data = self.data.borrow();
        let at = self.at.get().min(data.len());
        let n = (bytes.max(0) as usize).min(data.len() - at);
        // SAFETY: the plugin's buffer has room for what it asked for.
        unsafe {
            if n > 0 && !buffer.is_null() {
                std::ptr::copy_nonoverlapping(data[at..].as_ptr(), buffer as *mut u8, n);
            }
            if !got.is_null() {
                *got = n as i32;
            }
        }
        self.at.set(at + n);
        kResultOk
    }

    unsafe fn write(&self, buffer: *mut c_void, bytes: int32, put: *mut int32) -> tresult {
        let n = bytes.max(0) as usize;
        if buffer.is_null() && n > 0 {
            return kInvalidArgument;
        }
        let mut data = self.data.borrow_mut();
        let at = self.at.get();
        if data.len() < at + n {
            data.resize(at + n, 0);
        }
        // SAFETY: as above; `put` may be null.
        unsafe {
            if n > 0 {
                std::ptr::copy_nonoverlapping(buffer as *const u8, data[at..].as_mut_ptr(), n);
            }
            if !put.is_null() {
                *put = n as i32;
            }
        }
        self.at.set(at + n);
        kResultOk
    }

    unsafe fn seek(&self, pos: int64, mode: int32, result: *mut int64) -> tresult {
        let from = match mode {
            0 => 0,
            1 => self.at.get() as i64,
            2 => self.data.borrow().len() as i64,
            _ => return kInvalidArgument,
        };
        let to = from.saturating_add(pos);
        if !(0..=i32::MAX as i64).contains(&to) {
            return kInvalidArgument;
        }
        self.at.set(to as usize);
        if !result.is_null() {
            // SAFETY: the plugin's to fill.
            unsafe { *result = to };
        }
        kResultOk
    }

    unsafe fn tell(&self, pos: *mut int64) -> tresult {
        if pos.is_null() {
            return kInvalidArgument;
        }
        // SAFETY: the plugin's to fill.
        unsafe { *pos = self.at.get() as i64 };
        kResultOk
    }
}

// ---- the host as the plugin sees it --------------------------------------

/// The application, and the maker of messages between a plugin's halves.
pub struct HostApp;

impl Class for HostApp {
    type Interfaces = (IHostApplication, IPlugInterfaceSupport);
}

impl IHostApplicationTrait for HostApp {
    unsafe fn getName(&self, name: *mut String128) -> tresult {
        // SAFETY: the plugin's buffer.
        match unsafe { name.as_mut() } {
            Some(n) => {
                put_wide("Edner records 6", n);
                kResultOk
            }
            None => kInvalidArgument,
        }
    }

    unsafe fn createInstance(&self, cid: *mut TUID, _iid: *mut TUID, obj: *mut *mut c_void) -> tresult {
        if cid.is_null() || obj.is_null() {
            return kInvalidArgument;
        }
        // SAFETY: both are the plugin's; the object starts with one
        // reference, which becomes the plugin's.
        unsafe {
            *obj = if *cid == IMessage_iid {
                ComWrapper::new(Message::new()).to_com_ptr::<IMessage>().map_or(null_mut(), |p| p.into_raw().cast())
            } else if *cid == IAttributeList_iid {
                ComWrapper::new(Attributes::default()).to_com_ptr::<IAttributeList>().map_or(null_mut(), |p| p.into_raw().cast())
            } else {
                null_mut()
            };
            if (*obj).is_null() {
                kNotImplemented
            } else {
                kResultOk
            }
        }
    }
}

impl IPlugInterfaceSupportTrait for HostApp {
    unsafe fn isPlugInterfaceSupported(&self, iid: *const TUID) -> tresult {
        const USED: [TUID; 8] = [
            IComponent_iid,
            IAudioProcessor_iid,
            IEditController_iid,
            IConnectionPoint_iid,
            IUnitInfo_iid,
            IMidiMapping_iid,
            IPlugViewContentScaleSupport_iid,
            IComponentHandler2_iid,
        ];
        // SAFETY: null or an id.
        match unsafe { iid.as_ref() } {
            Some(i) if USED.contains(i) => kResultTrue,
            _ => kResultFalse,
        }
    }
}

struct Message {
    id: RefCell<CString>,
    attributes: ComWrapper<Attributes>,
}

impl Class for Message {
    type Interfaces = (IMessage,);
}

impl Message {
    fn new() -> Self {
        Self { id: RefCell::default(), attributes: ComWrapper::new(Attributes::default()) }
    }
}

impl IMessageTrait for Message {
    unsafe fn getMessageID(&self) -> FIDString {
        self.id.borrow().as_ptr()
    }

    unsafe fn setMessageID(&self, id: FIDString) {
        if !id.is_null() {
            // SAFETY: an id ends with a zero.
            *self.id.borrow_mut() = unsafe { CStr::from_ptr(id) }.to_owned();
        }
    }

    unsafe fn getAttributes(&self) -> *mut IAttributeList {
        // Borrowed: it lives as long as the message.
        self.attributes.as_com_ref::<IAttributeList>().map_or(null_mut(), |r| r.as_ptr())
    }
}

enum Attribute {
    Int(i64),
    Float(f64),
    Text(Vec<u16>),
    Binary(Vec<u8>),
}

#[derive(Default)]
struct Attributes(RefCell<HashMap<CString, Attribute>>);

impl Class for Attributes {
    type Interfaces = (IAttributeList,);
}

impl Attributes {
    unsafe fn put(&self, id: AttrID, a: Attribute) -> tresult {
        if id.is_null() {
            return kInvalidArgument;
        }
        // SAFETY: an id ends with a zero.
        self.0.borrow_mut().insert(unsafe { CStr::from_ptr(id) }.to_owned(), a);
        kResultOk
    }

    unsafe fn with(&self, id: AttrID, f: impl FnOnce(&Attribute) -> bool) -> tresult {
        if id.is_null() {
            return kInvalidArgument;
        }
        // SAFETY: as above.
        let id = unsafe { CStr::from_ptr(id) };
        if self.0.borrow().get(id).is_some_and(f) {
            kResultOk
        } else {
            kResultFalse
        }
    }
}

// SAFETY of all of these: the pointers are the plugin's, with room for what
// it says.
impl IAttributeListTrait for Attributes {
    unsafe fn setInt(&self, id: AttrID, value: int64) -> tresult {
        unsafe { self.put(id, Attribute::Int(value)) }
    }

    unsafe fn getInt(&self, id: AttrID, value: *mut int64) -> tresult {
        unsafe {
            self.with(id, |a| match a {
                Attribute::Int(v) if !value.is_null() => {
                    *value = *v;
                    true
                }
                _ => false,
            })
        }
    }

    unsafe fn setFloat(&self, id: AttrID, value: f64) -> tresult {
        unsafe { self.put(id, Attribute::Float(value)) }
    }

    unsafe fn getFloat(&self, id: AttrID, value: *mut f64) -> tresult {
        unsafe {
            self.with(id, |a| match a {
                Attribute::Float(v) if !value.is_null() => {
                    *value = *v;
                    true
                }
                _ => false,
            })
        }
    }

    unsafe fn setString(&self, id: AttrID, string: *const TChar) -> tresult {
        if string.is_null() {
            return kInvalidArgument;
        }
        unsafe {
            let n = (0..1 << 20).find(|i| *string.add(*i) == 0).unwrap_or(0);
            let text = (0..n).map(|i| *string.add(i) as u16).collect();
            self.put(id, Attribute::Text(text))
        }
    }

    unsafe fn getString(&self, id: AttrID, string: *mut TChar, size: uint32) -> tresult {
        let room = size as usize / 2;
        unsafe {
            self.with(id, |a| match a {
                Attribute::Text(t) if !string.is_null() && room > 0 => {
                    let n = t.len().min(room - 1);
                    for (i, c) in t[..n].iter().enumerate() {
                        *string.add(i) = *c as TChar;
                    }
                    *string.add(n) = 0;
                    true
                }
                _ => false,
            })
        }
    }

    unsafe fn setBinary(&self, id: AttrID, data: *const c_void, size: uint32) -> tresult {
        if data.is_null() && size > 0 {
            return kInvalidArgument;
        }
        unsafe {
            let bytes = if size == 0 { Vec::new() } else { std::slice::from_raw_parts(data as *const u8, size as usize).to_vec() };
            self.put(id, Attribute::Binary(bytes))
        }
    }

    unsafe fn getBinary(&self, id: AttrID, data: *mut *const c_void, size: *mut uint32) -> tresult {
        unsafe {
            self.with(id, |a| match a {
                Attribute::Binary(b) if !data.is_null() && !size.is_null() => {
                    *data = b.as_ptr().cast();
                    *size = b.len() as u32;
                    true
                }
                _ => false,
            })
        }
    }
}

// ---- values and wishes ---------------------------------------------------

/// What we have to know about a parameter to carry its values around.
#[derive(Clone, Debug, PartialEq)]
pub struct Meta {
    /// 0 = continuous.
    pub steps: i32,
    pub read_only: bool,
    pub units: String,
}

pub type Metas = HashMap<u32, Meta>;

impl Meta {
    /// A value of 0..1 as the rest of the app counts it.
    pub fn plain(&self, normal: f64) -> f64 {
        let v = if normal.is_finite() { normal.clamp(0.0, 1.0) } else { 0.0 };
        if self.steps > 0 {
            (v * (self.steps as f64 + 1.0)).floor().min(self.steps as f64)
        } else {
            v
        }
    }

    pub fn normal(&self, plain: f64) -> f64 {
        let v = if plain.is_finite() { plain } else { 0.0 };
        (if self.steps > 0 { v.round() / self.steps as f64 } else { v }).clamp(0.0, 1.0)
    }
}

/// `Meta::normal` of parameter `id`, which may be unknown.
pub fn normal(m: &Metas, id: u32, v: f64) -> f64 {
    m.get(&id).map_or(if v.is_finite() { v.clamp(0.0, 1.0) } else { 0.0 }, |m| m.normal(v))
}

/// What the plugin's window changed.
#[derive(Default)]
pub struct Edits {
    pub events: Vec<AudioEvent>,
    /// The queue to the audio thread while the instance is active …
    pub to_audio: Option<Producer<(u32, f64)>>,
    /// … and what waits for it otherwise (normalized).
    pub pending: Vec<(u32, f64)>,
    pub metas: Arc<Metas>,
}

impl Edits {
    /// Sends a normalized value to the sounding half.
    pub fn deliver(&mut self, id: u32, value: f64) {
        match self.to_audio.as_mut() {
            Some(tx) => {
                let _ = tx.push((id, value));
            }
            None => match self.pending.iter_mut().find(|p| p.0 == id) {
                Some(p) => p.1 = value,
                None => self.pending.push((id, value)),
            },
        }
    }
}

/// What the callbacks leave behind.
#[derive(Default)]
pub struct Shared {
    pub restart: AtomicBool,
    pub params: AtomicBool,
    pub values: AtomicBool,
    pub dirty: AtomicBool,
    /// The size the plugin wants its window to have (see [`pack`]), 0 =
    /// none.
    pub resize: AtomicU64,
    /// The size the plugin was told last.
    pub size: AtomicU64,
    edits: Mutex<Edits>,
}

/// Width << 32 | height.
pub fn pack(w: u32, h: u32) -> u64 {
    (w as u64) << 32 | h as u64
}

impl Shared {
    pub fn edits(&self) -> MutexGuard<'_, Edits> {
        self.edits.lock().unwrap_or_else(|p| p.into_inner())
    }

    /// For the callbacks. They belong on the main thread; a plugin that
    /// calls from the audio thread must not make it wait or allocate.
    fn edit(&self, f: impl FnOnce(&mut Edits)) {
        if on_audio_thread() {
            if let Ok(mut e) = self.edits.try_lock() {
                if e.events.len() < e.events.capacity() && e.to_audio.is_some() {
                    f(&mut e);
                }
            }
        } else {
            f(&mut self.edits());
        }
    }
}

/// Hears what the user does in the plugin's window.
pub struct Handler(pub Arc<Shared>);

impl Class for Handler {
    type Interfaces = (IComponentHandler, IComponentHandler2, IUnitHandler);
}

impl IComponentHandlerTrait for Handler {
    unsafe fn beginEdit(&self, id: ParamID) -> tresult {
        self.0.edit(|e| e.events.push(AudioEvent::GestureBegin(id)));
        kResultOk
    }

    unsafe fn performEdit(&self, id: ParamID, value: ParamValue) -> tresult {
        if !value.is_finite() {
            return kInvalidArgument;
        }
        self.0.edit(|e| {
            let v = e.metas.get(&id).map_or(value, |m| m.plain(value));
            e.events.push(AudioEvent::Value(id, v));
            e.deliver(id, value.clamp(0.0, 1.0));
        });
        kResultOk
    }

    unsafe fn endEdit(&self, id: ParamID) -> tresult {
        self.0.edit(|e| e.events.push(AudioEvent::GestureEnd(id)));
        kResultOk
    }

    unsafe fn restartComponent(&self, flags: int32) -> tresult {
        let has = |f: RestartFlags| flags & f as i32 != 0;
        let s = &self.0;
        let reload = has(RestartFlags_::kReloadComponent);
        if reload || has(RestartFlags_::kIoChanged) || has(RestartFlags_::kLatencyChanged) {
            s.restart.store(true, Ordering::Release);
        }
        if reload || has(RestartFlags_::kParamTitlesChanged) {
            s.params.store(true, Ordering::Release);
        }
        if reload || has(RestartFlags_::kParamValuesChanged) {
            s.values.store(true, Ordering::Release);
        }
        kResultOk
    }
}

impl IComponentHandler2Trait for Handler {
    unsafe fn setDirty(&self, state: TBool) -> tresult {
        if state != 0 {
            self.0.dirty.store(true, Ordering::Release);
        }
        kResultOk
    }

    unsafe fn requestOpenEditor(&self, _name: FIDString) -> tresult {
        kNotImplemented
    }

    unsafe fn startGroupEdit(&self) -> tresult {
        kResultOk
    }

    unsafe fn finishGroupEdit(&self) -> tresult {
        kResultOk
    }
}

impl IUnitHandlerTrait for Handler {
    unsafe fn notifyUnitSelection(&self, _unit: UnitID) -> tresult {
        kResultOk
    }

    unsafe fn notifyProgramListChange(&self, _list: ProgramListID, _program: int32) -> tresult {
        self.0.values.store(true, Ordering::Release);
        kResultOk
    }
}

/// The window around the plugin's view, as the view sees it.
pub struct PlugFrame(pub Arc<Shared>);

impl Class for PlugFrame {
    type Interfaces = (IPlugFrame,);
}

impl IPlugFrameTrait for PlugFrame {
    unsafe fn resizeView(&self, view: *mut IPlugView, size: *mut ViewRect) -> tresult {
        // SAFETY: the plugin's own view and its wish.
        unsafe {
            let (Some(v), Some(r)) = (ComRef::from_raw(view), size.as_ref()) else { return kInvalidArgument };
            let (w, h) = (r.right - r.left, r.bottom - r.top);
            if !(1..=16_384).contains(&w) || !(1..=16_384).contains(&h) {
                return kInvalidArgument;
            }
            let packed = pack(w as u32, h as u32);
            self.0.resize.store(packed, Ordering::Release);
            // Told at once, as plugins expect; the window follows.
            if self.0.size.swap(packed, Ordering::AcqRel) != packed {
                v.onSize(&mut ViewRect { left: 0, top: 0, right: w, bottom: h });
            }
            kResultOk
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn steps_become_whole_numbers() {
        let m = Meta { steps: 3, read_only: false, units: String::new() };
        for k in 0..=3 {
            assert_eq!(m.plain(m.normal(k as f64)), k as f64);
        }
        assert_eq!((m.plain(0.24), m.plain(0.26), m.plain(1.0), m.plain(f64::NAN)), (0.0, 1.0, 3.0, 0.0));
        assert_eq!(m.normal(99.0), 1.0);
    }

    #[test]
    fn attributes_give_back_what_was_put_in() {
        let a = Attributes::default();
        let id = c"x".as_ptr();
        // SAFETY: buffers of our own.
        unsafe {
            a.setInt(id, 7);
            let (mut i, mut f) = (0, 0.0);
            assert_eq!((a.getInt(id, &mut i), i), (kResultOk, 7));
            assert_eq!(a.getFloat(id, &mut f), kResultFalse, "another kind");
            let text: Vec<TChar> = "سلام\0".encode_utf16().map(|c| c as TChar).collect();
            a.setString(id, text.as_ptr());
            let mut out = [1 as TChar; 4];
            assert_eq!(a.getString(id, out.as_mut_ptr(), 8), kResultOk);
            assert_eq!(out, [text[0], text[1], text[2], 0], "cut to the room there is");
            a.setBinary(id, [1u8, 2, 3].as_ptr().cast(), 3);
            let (mut p, mut n) = (std::ptr::null(), 0);
            assert_eq!((a.getBinary(id, &mut p, &mut n), n), (kResultOk, 3));
            assert_eq!(std::slice::from_raw_parts(p as *const u8, 3), [1, 2, 3]);
        }
    }
}
