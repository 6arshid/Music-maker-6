//! A small VST2 plugin of our own to test the host with: compiled into the
//! engine's tests, and as a real file by `examples/mm6_test_vst2.rs`.
//! Never part of the app.
//!
//! The file is a "shell" with two plugins in it:
//! - [`GAIN`], an effect with a gain, a delay that is its latency (in
//!   steps of 1000 frames), and a nudge that reports a move of the gain.
//!   Its third input is added to the sound.
//! - [`TONE`], an instrument that plays a constant level per note. It keeps
//!   its settings as plain parameters; the effect has a chunk.

use std::ffi::{c_char, c_void, CStr};
use std::ptr::null_mut;
use std::sync::atomic::{AtomicIsize, AtomicU64, AtomicUsize, Ordering};

use super::vst2_abi::{flag, master, op, Effect, EventList, Master, Rect, TimeInfo, MAGIC};

pub const GAIN: i32 = i32::from_be_bytes(*b"M6Ga");
pub const TONE: i32 = i32::from_be_bytes(*b"M6To");

/// Instances that exist.
pub static LIVE: AtomicUsize = AtomicUsize::new(0);
/// Song position (beats, as bits) the last block was told.
pub static BEATS: AtomicU64 = AtomicU64::new(0);
/// The window the view was opened in, 0 = closed.
pub static VIEW: AtomicIsize = AtomicIsize::new(0);

struct Plug {
    effect: Effect,
    master: Master,
    values: [f32; 3],
    notes: [f32; 128],
    /// Note changes of the next block: frame, key, level.
    queue: Vec<(i32, u8, f32)>,
    rect: Rect,
    chunk: Vec<u8>,
    line: Vec<[f32; 2]>,
    at: usize,
}

pub unsafe extern "C" fn main(host: Master) -> *mut Effect {
    let id = host(null_mut(), master::CURRENT_ID, 0, 0, null_mut(), 0.0) as i32;
    let (inputs, params, flags) = match id {
        GAIN => (4, 3, flag::EDITOR | flag::CHUNKS | flag::REPLACING),
        TONE => (0, 1, flag::SYNTH | flag::REPLACING),
        _ => (2, 0, 0),
    };
    LIVE.fetch_add(1, Ordering::SeqCst);
    let p = Box::into_raw(Box::new(Plug {
        effect: Effect {
            magic: MAGIC,
            dispatcher: Some(dispatch),
            accumulate: None,
            set_parameter: Some(set),
            get_parameter: Some(get),
            programs: 1,
            params,
            inputs,
            outputs: 2,
            flags,
            host: null_mut(),
            host2: null_mut(),
            delay: 0,
            unused: [0; 2],
            unused_ratio: 0.0,
            object: null_mut(),
            user: null_mut(),
            id,
            version: 1,
            replace: Some(process),
            replace_double: None,
            future: [0; 56],
        },
        master: host,
        values: [0.5, 0.0, 0.0],
        notes: [0.0; 128],
        queue: Vec::with_capacity(512),
        rect: Rect { top: 0, left: 0, bottom: 120, right: 260 },
        chunk: Vec::new(),
        line: vec![[0.0; 2]; 4096],
        at: 0,
    }));
    (*p).effect.object = p.cast();
    &mut (*p).effect
}

unsafe fn plug<'a>(e: *mut Effect) -> &'a mut Plug {
    &mut *((*e).object as *mut Plug)
}

unsafe fn say(p: *mut c_void, s: &CStr) -> isize {
    std::ptr::copy_nonoverlapping(s.as_ptr(), p as *mut c_char, s.to_bytes_with_nul().len());
    1
}

unsafe extern "C" fn dispatch(e: *mut Effect, code: i32, index: i32, value: isize, ptr: *mut c_void, _opt: f32) -> isize {
    let p = plug(e);
    let id = p.effect.id;
    let shell = id != GAIN && id != TONE;
    match code {
        op::CLOSE => {
            LIVE.fetch_sub(1, Ordering::SeqCst);
            drop(Box::from_raw((*e).object as *mut Plug));
        }
        op::MAINS => p.line.fill([0.0; 2]),
        op::CATEGORY => return if shell { 10 } else { 1 + (id == TONE) as isize },
        op::SHELL_NEXT if shell => {
            p.at += 1;
            match p.at {
                1 => say(ptr, c"Old Gain"),
                2 => say(ptr, c"Old Tone"),
                _ => return 0,
            };
            return if p.at == 1 { GAIN as isize } else { TONE as isize };
        }
        op::EFFECT_NAME => return say(ptr, if id == GAIN { c"Old Gain" } else { c"Old Tone" }),
        op::VENDOR => return say(ptr, c"6arshid"),
        op::VENDOR_VERSION => return 12,
        op::PARAM_NAME => return say(ptr, [c"Gain", c"Delay", c"Nudge"][index as usize]),
        op::PARAM_LABEL => return say(ptr, if index == 0 { c"%" } else { c"" }),
        op::PARAM_DISPLAY => {
            let text = std::ffi::CString::new(format!("{:.0}", p.values[index as usize] * 100.0)).unwrap();
            return say(ptr, &text);
        }
        op::PARAM_FROM_TEXT => {
            let text = CStr::from_ptr(ptr as *const c_char).to_string_lossy();
            let Ok(v) = text.trim_end_matches(['%', ' ']).parse::<f32>() else { return 0 };
            set(e, index, v / 100.0);
            return 1;
        }
        op::GET_CHUNK => {
            p.chunk = p.values.iter().flat_map(|v| v.to_le_bytes()).collect();
            *(ptr as *mut *mut c_void) = p.chunk.as_mut_ptr().cast();
            return p.chunk.len() as isize;
        }
        op::SET_CHUNK => {
            let b = std::slice::from_raw_parts(ptr as *const u8, value as usize);
            for (v, x) in p.values.iter_mut().zip(b.as_chunks::<4>().0) {
                *v = f32::from_le_bytes(*x);
            }
            p.effect.delay = delay(p);
        }
        op::EVENTS => {
            let l = &*(ptr as *const EventList);
            for m in &l.events[..l.count as usize] {
                let m = &**m;
                match (m.data[0] & 0xF0, m.data[1]) {
                    (0x90, k) => p.queue.push((m.frame, k, m.data[2] as f32 / 127.0)),
                    (0x80, k) => p.queue.push((m.frame, k, 0.0)),
                    (0xB0, 120) => (0..128).for_each(|k| p.queue.push((m.frame, k, 0.0))),
                    _ => {}
                }
            }
        }
        op::EDIT_RECT => *(ptr as *mut *mut Rect) = &mut p.rect,
        op::EDIT_OPEN => {
            VIEW.store(ptr as isize, Ordering::SeqCst);
            return 1;
        }
        op::EDIT_CLOSE => VIEW.store(0, Ordering::SeqCst),
        _ => {}
    }
    0
}

fn delay(p: &Plug) -> i32 {
    (p.values[1] * 4.0).round() as i32 * 1000
}

unsafe extern "C" fn set(e: *mut Effect, i: i32, v: f32) {
    let p = plug(e);
    p.values[i as usize] = v;
    // As plugins do: tell the host, whoever it was.
    (p.master)(e, master::AUTOMATE, i, 0, null_mut(), v);
    if i == 1 && p.effect.delay != delay(p) {
        p.effect.delay = delay(p);
        (p.master)(e, master::IO_CHANGED, 0, 0, null_mut(), 0.0);
    }
}

unsafe extern "C" fn get(e: *mut Effect, i: i32) -> f32 {
    plug(e).values[i as usize]
}

unsafe extern "C" fn process(e: *mut Effect, ins: *const *mut f32, outs: *const *mut f32, n: i32) {
    let p = plug(e);
    let t = (p.master)(e, master::GET_TIME, 0, 0, null_mut(), 0.0) as *const TimeInfo;
    if let Some(t) = t.as_ref() {
        BEATS.store(t.beats.to_bits(), Ordering::Relaxed);
    }
    if p.effect.id == TONE {
        let mut next = 0;
        for i in 0..n {
            while p.queue.get(next).is_some_and(|q| q.0 <= i) {
                p.notes[p.queue[next].1 as usize] = p.queue[next].2;
                next += 1;
            }
            let x = p.notes.iter().sum::<f32>() * p.values[0];
            *(*outs).add(i as usize) = x;
            *(*outs.add(1)).add(i as usize) = x;
        }
        p.queue.clear();
        return;
    }
    if p.values[2] > 0.0 {
        // As if the user had moved the gain in the plugin's window.
        p.values[2] = 0.0;
        p.values[0] = 0.25;
        (p.master)(e, master::BEGIN_EDIT, 0, 0, null_mut(), 0.0);
        (p.master)(e, master::AUTOMATE, 0, 0, null_mut(), 0.25);
        (p.master)(e, master::END_EDIT, 0, 0, null_mut(), 0.0);
    }
    let (gain, lag) = (p.values[0] * 2.0, p.effect.delay as usize);
    for i in 0..n as usize {
        let side = *(*ins.add(2)).add(i);
        let len = p.line.len();
        p.line[p.at] = [*(*ins).add(i) + side, *(*ins.add(1)).add(i) + side];
        let y = p.line[(p.at + len - lag) % len];
        p.at = (p.at + 1) % len;
        *(*outs).add(i) = y[0] * gain;
        *(*outs.add(1)).add(i) = y[1] * gain;
    }
}
