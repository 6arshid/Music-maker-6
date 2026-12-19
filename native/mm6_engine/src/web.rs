//! What the engine needs in a browser: threads as web workers, and the
//! ring the page's audio worklet plays from.
//!
//! Threads: a worker loads the bridge's script (`pkg/mm6_engine.js`) and
//! instantiates this module on the shared memory, then runs one closure
//! (see [`spawn`]). The script's address is found once, on the thread that
//! starts the bridge.
//!
//! Sound: the page owns the `AudioContext` (only the main thread may) and
//! an `AudioWorkletNode` that reads frames from [`Ring`] in this module's
//! memory. A render thread keeps the ring a little ahead of the worklet
//! (see `device.rs`). The ring lives as long as the page, so the worklet
//! can never read memory that was given back.

use std::cell::Cell;
use std::io;
use std::sync::atomic::{AtomicI32, AtomicU32, Ordering};
use std::sync::OnceLock;

use wasm_bindgen::prelude::*;

static SCRIPT: OnceLock<String> = OnceLock::new();

/// Remembers where the bridge's script is. Call where the script was
/// loaded directly (the page or a bridge worker), before any [`spawn`].
pub fn remember_script() {
    if SCRIPT.get().is_none() {
        if let Some(path) = script_path() {
            let _ = SCRIPT.set(path);
        }
    }
}

/// The script this code was loaded from, read off a stack trace (the same
/// way the bridge's own worker pool finds it).
fn script_path() -> Option<String> {
    js_sys::eval(
        r#"(() => {
    try {
        throw new Error("script path");
    } catch (e) {
        const parts = e.stack.match(/(?:\(|@)(\S+):\d+:\d+/);
        return parts ? parts[1] : undefined;
    }
})()"#,
    )
    .ok()?
    .as_string()
}

thread_local! {
    static MAIN: Cell<Option<bool>> = const { Cell::new(None) };
}

/// Whether this is the page's own thread, which may never wait.
pub fn on_main_thread() -> bool {
    MAIN.with(|m| match m.get() {
        Some(v) => v,
        None => {
            let v = js_sys::Reflect::has(&js_sys::global(), &JsValue::from_str("document")).unwrap_or(false);
            m.set(Some(v));
            v
        }
    })
}

type Job = Box<dyn FnOnce() + Send>;

fn js_err(e: JsValue) -> io::Error {
    io::Error::other(format!("{e:?}"))
}

/// Runs `f` in a new web worker.
pub fn spawn(name: &str, f: Job) -> io::Result<()> {
    remember_script();
    let src = SCRIPT.get().ok_or_else(|| io::Error::other("the engine's script was not found"))?;
    let code = format!(
        "importScripts({src:?});
onmessage = event => {{
    onmessage = null;
    const [init, job] = event.data;
    wasm_bindgen(...init).then(() => {{
        wasm_bindgen.mm6_thread_run(job);
        close();
    }}, err => {{
        setTimeout(() => {{ throw err; }});
    }});
}};"
    );
    let parts = js_sys::Array::of1(&JsValue::from_str(&code));
    let options = web_sys::BlobPropertyBag::new();
    options.set_type("text/javascript");
    let blob = web_sys::Blob::new_with_str_sequence_and_options(&parts, &options).map_err(js_err)?;
    let url = web_sys::Url::create_object_url_with_blob(&blob).map_err(js_err)?;
    let worker_options = web_sys::WorkerOptions::new();
    worker_options.set_name(name);
    let worker = web_sys::Worker::new_with_options(&url, &worker_options).map_err(js_err)?;
    let _ = web_sys::Url::revoke_object_url(&url);

    let init = js_sys::Object::new();
    js_sys::Reflect::set(&init, &"module_or_path".into(), &wasm_bindgen::module()).map_err(js_err)?;
    js_sys::Reflect::set(&init, &"memory".into(), &wasm_bindgen::memory()).map_err(js_err)?;
    let job = Box::into_raw(Box::new(f)) as usize as f64;
    let message = js_sys::Array::of2(&js_sys::Array::of1(&init), &JsValue::from_f64(job));
    if let Err(e) = worker.post_message(&message) {
        // SAFETY: the worker never got the pointer, so it is still ours.
        drop(unsafe { Box::from_raw(job as usize as *mut Job) });
        return Err(js_err(e));
    }
    Ok(())
}

/// Entry of a worker made by [`spawn`].
#[wasm_bindgen]
pub fn mm6_thread_run(job: f64) {
    // SAFETY: `spawn` made this pointer with `Box::into_raw` and sent it to
    // exactly one worker.
    let f = unsafe { Box::from_raw(job as usize as *mut Job) };
    f();
}

/// The module's memory, for the page's audio worklet.
#[wasm_bindgen]
pub fn mm6_memory() -> JsValue {
    wasm_bindgen::memory()
}

/// Frames the ring holds; a power of two.
pub const RING_FRAMES: u32 = 8192;
pub const RING_CHANNELS: u32 = 2;

/// Counters shared with the worklet, in this order (it reads them as an
/// `Int32Array`). Frame counts wrap around.
#[repr(C)]
pub struct RingHead {
    /// Frames written by the render thread.
    pub write: AtomicI32,
    /// Frames played by the worklet.
    pub read: AtomicI32,
    /// The render thread that may write (see `device.rs`); 0 = none.
    pub owner: AtomicI32,
    /// Times the worklet found too little and played silence.
    pub underruns: AtomicI32,
}

pub struct Ring {
    pub head: RingHead,
    /// Interleaved frames as the bits of `f32`s (the worklet reads them as
    /// a `Float32Array`).
    pub data: Box<[AtomicU32]>,
    /// Whether a render thread is running.
    pub busy: AtomicU32,
    next_owner: AtomicI32,
}

impl Ring {
    pub fn get() -> &'static Ring {
        static RING: OnceLock<&'static Ring> = OnceLock::new();
        RING.get_or_init(|| {
            Box::leak(Box::new(Ring {
                head: RingHead { write: AtomicI32::new(0), read: AtomicI32::new(0), owner: AtomicI32::new(0), underruns: AtomicI32::new(0) },
                data: (0..RING_FRAMES * RING_CHANNELS).map(|_| AtomicU32::new(0)).collect(),
                busy: AtomicU32::new(0),
                next_owner: AtomicI32::new(1),
            }))
        })
    }

    /// A new number for a render thread, which becomes the owner.
    pub fn claim(&self) -> i32 {
        let me = self.next_owner.fetch_add(1, Ordering::Relaxed);
        self.head.owner.store(me, Ordering::Release);
        me
    }

    /// Where the worklet finds the counters and the frames, how many frames
    /// and channels there are.
    pub fn layout(&self) -> [u32; 4] {
        [&self.head as *const RingHead as u32, self.data.as_ptr() as u32, RING_FRAMES, RING_CHANNELS]
    }

    /// Writes `frames` (interleaved stereo) at the write position. Only the
    /// render thread that owns the ring calls this.
    pub fn push(&self, frames: &[f32]) {
        let w = self.head.write.load(Ordering::Relaxed);
        let n = frames.len() / RING_CHANNELS as usize;
        for (i, f) in frames.chunks_exact(RING_CHANNELS as usize).enumerate() {
            let at = ((w as u32).wrapping_add(i as u32) & (RING_FRAMES - 1)) as usize * RING_CHANNELS as usize;
            self.data[at].store(f[0].to_bits(), Ordering::Relaxed);
            self.data[at + 1].store(f[1].to_bits(), Ordering::Relaxed);
        }
        self.head.write.store(w.wrapping_add(n as i32), Ordering::Release);
    }

    /// Waits until the worklet has played more (it notifies on the read
    /// counter after every quantum), or `timeout` has passed. A browser may
    /// let a plain sleep last a whole timer tick (15.6 ms on Windows), longer
    /// than the ring lasts.
    pub fn wait_for_room(&self, timeout: std::time::Duration) {
        let seen = self.head.read.load(Ordering::Acquire);
        let ptr = self.head.read.as_ptr();
        // SAFETY: `ptr` points at an `AtomicI32` that lives as long as the
        // program; wait32 only reads it.
        unsafe {
            core::arch::wasm32::memory_atomic_wait32(ptr, seen, timeout.as_nanos() as i64);
        }
    }

    /// Frames written and not yet played.
    pub fn filled(&self) -> u32 {
        let w = self.head.write.load(Ordering::Acquire);
        let r = self.head.read.load(Ordering::Acquire);
        w.wrapping_sub(r).max(0) as u32
    }
}

/// The rate of the page's `AudioContext`; 0 until the page has one.
pub static RATE: AtomicU32 = AtomicU32::new(0);
