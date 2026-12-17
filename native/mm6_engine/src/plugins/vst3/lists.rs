//! The lists a VST3 plugin reads parameters and notes from, and writes
//! them to, within one block. All their room is made in `new`, so the audio
//! thread never allocates.

use std::cell::{Cell, UnsafeCell};
use std::ptr::null_mut;

use vst3::Steinberg::Vst::*;
use vst3::Steinberg::*;
use vst3::{Class, ComWrapper};

/// The values of one parameter within a block.
struct Queue {
    id: Cell<u32>,
    used: Cell<usize>,
    points: Box<[Cell<(i32, f64)>]>,
}

impl Class for Queue {
    type Interfaces = (IParamValueQueue,);
}

impl IParamValueQueueTrait for Queue {
    unsafe fn getParameterId(&self) -> ParamID {
        self.id.get()
    }

    unsafe fn getPointCount(&self) -> int32 {
        self.used.get() as i32
    }

    unsafe fn getPoint(&self, index: int32, offset: *mut int32, value: *mut ParamValue) -> tresult {
        if index < 0 || index as usize >= self.used.get() || offset.is_null() || value.is_null() {
            return kInvalidArgument;
        }
        // SAFETY: the plugin's to fill.
        unsafe { (*offset, *value) = self.points[index as usize].get() };
        kResultOk
    }

    unsafe fn addPoint(&self, offset: int32, value: ParamValue, index: *mut int32) -> tresult {
        // Without room the last one is replaced: it is the one that stays.
        let at = self.used.get().min(self.points.len() - 1);
        self.points[at].set((offset, value));
        self.used.set(at + 1);
        if !index.is_null() {
            // SAFETY: the plugin's to fill.
            unsafe { *index = at as i32 };
        }
        kResultOk
    }
}

struct QueueList {
    queues: Vec<ComWrapper<Queue>>,
    used: Cell<usize>,
}

impl Class for QueueList {
    type Interfaces = (IParameterChanges,);
}

impl QueueList {
    /// The queue of `id`, a new one if need be; None without room.
    fn queue(&self, id: u32) -> Option<usize> {
        let used = self.used.get();
        if let Some(i) = self.queues[..used].iter().position(|q| q.id.get() == id) {
            return Some(i);
        }
        let q = self.queues.get(used)?;
        q.id.set(id);
        q.used.set(0);
        self.used.set(used + 1);
        Some(used)
    }

    fn raw_queue(&self, i: usize) -> *mut IParamValueQueue {
        self.queues[i].as_com_ref::<IParamValueQueue>().map_or(null_mut(), |r| r.as_ptr())
    }
}

impl IParameterChangesTrait for QueueList {
    unsafe fn getParameterCount(&self) -> int32 {
        self.used.get() as i32
    }

    unsafe fn getParameterData(&self, index: int32) -> *mut IParamValueQueue {
        if index >= 0 && (index as usize) < self.used.get() {
            self.raw_queue(index as usize)
        } else {
            null_mut()
        }
    }

    unsafe fn addParameterData(&self, id: *const ParamID, index: *mut int32) -> *mut IParamValueQueue {
        // SAFETY: null or an id; `index` may be null.
        unsafe {
            let Some(i) = id.as_ref().and_then(|id| self.queue(*id)) else { return null_mut() };
            if !index.is_null() {
                *index = i as i32;
            }
            self.raw_queue(i)
        }
    }
}

pub struct Changes(ComWrapper<QueueList>);

impl Changes {
    pub fn new(queues: usize, points: usize) -> Self {
        let queue = || ComWrapper::new(Queue { id: Cell::new(0), used: Cell::new(0), points: (0..points).map(|_| Cell::new((0, 0.0))).collect() });
        Self(ComWrapper::new(QueueList { queues: (0..queues).map(|_| queue()).collect(), used: Cell::new(0) }))
    }

    pub fn clear(&self) {
        self.0.used.set(0);
    }

    pub fn add(&self, id: u32, offset: i32, value: f64) {
        if let Some(i) = self.0.queue(id) {
            // SAFETY: no pointers are involved.
            unsafe { self.0.queues[i].addPoint(offset, value, null_mut()) };
        }
    }

    /// The last value of every parameter.
    pub fn last(&self) -> impl Iterator<Item = (u32, f64)> + '_ {
        self.0.queues[..self.0.used.get()].iter().filter(|q| q.used.get() > 0).map(|q| (q.id.get(), q.points[q.used.get() - 1].get().1))
    }

    /// Valid as long as `self`.
    pub fn raw(&self) -> *mut IParameterChanges {
        self.0.as_com_ref::<IParameterChanges>().map_or(null_mut(), |r| r.as_ptr())
    }
}

struct EventVec(UnsafeCell<Vec<Event>>);

impl Class for EventVec {
    type Interfaces = (IEventList,);
}

// SAFETY of all of these: one thread at a time uses the list, and no
// reference into it outlives a call.
impl IEventListTrait for EventVec {
    unsafe fn getEventCount(&self) -> int32 {
        unsafe { (&*self.0.get()).len() as i32 }
    }

    unsafe fn getEvent(&self, index: int32, e: *mut Event) -> tresult {
        unsafe {
            match (&*self.0.get()).get(index.max(0) as usize) {
                Some(x) if index >= 0 && !e.is_null() => {
                    *e = *x;
                    kResultOk
                }
                _ => kInvalidArgument,
            }
        }
    }

    unsafe fn addEvent(&self, e: *mut Event) -> tresult {
        unsafe {
            let v = &mut *self.0.get();
            if e.is_null() || v.len() == v.capacity() {
                return kResultFalse;
            }
            v.push(*e);
            kResultOk
        }
    }
}

pub struct Events(ComWrapper<EventVec>);

impl Events {
    pub fn new(room: usize) -> Self {
        Self(ComWrapper::new(EventVec(UnsafeCell::new(Vec::with_capacity(room)))))
    }

    pub fn clear(&self) {
        // SAFETY: see `EventVec`.
        unsafe { (&mut *self.0 .0.get()).clear() };
    }

    pub fn note(&self, frame: u32, on: bool, key: u8, velocity: f32) {
        // SAFETY: plain numbers; see `EventVec`.
        unsafe {
            let mut e: Event = std::mem::zeroed();
            e.sampleOffset = frame as i32;
            if on {
                e.r#type = Event_::EventTypes_::kNoteOnEvent as u16;
                e.__field0.noteOn = NoteOnEvent { channel: 0, pitch: key as i16, tuning: 0.0, velocity, length: 0, noteId: -1 };
            } else {
                e.r#type = Event_::EventTypes_::kNoteOffEvent as u16;
                e.__field0.noteOff = NoteOffEvent { channel: 0, pitch: key as i16, velocity, noteId: -1, tuning: 0.0 };
            }
            self.0.addEvent(&mut e);
        }
    }

    /// Valid as long as `self`.
    pub fn raw(&self) -> *mut IEventList {
        self.0.as_com_ref::<IEventList>().map_or(null_mut(), |r| r.as_ptr())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lists_stay_inside_their_room() {
        let c = Changes::new(2, 2);
        for (id, v) in [(7, 0.1), (8, 0.2), (7, 0.3), (9, 0.4), (7, 0.5)] {
            c.add(id, 0, v);
        }
        assert_eq!(c.last().collect::<Vec<_>>(), [(7, 0.5), (8, 0.2)], "one queue each, the last value stays");
        c.clear();
        assert_eq!(c.last().count(), 0);
        let e = Events::new(2);
        for k in 0..5 {
            e.note(k, true, 60, 1.0);
        }
        // SAFETY: our own list.
        assert_eq!(unsafe { e.0.getEventCount() }, 2);
    }
}
