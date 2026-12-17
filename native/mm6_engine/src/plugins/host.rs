//! The plugin main thread: owns every plugin instance and its window.
//!
//! The controller tells it what the project wants ([`PluginHost::ensure`],
//! [`PluginHost::release`], [`PluginHost::set_rate`]) and goes on at once;
//! it may hold its lock while doing so. When an instance is ready to play,
//! the host hands its [`PluginRuntime`] to the [`Station`], which puts it
//! into the engine. A runtime the engine lets go of comes home by itself
//! (see its `drop`); the host then deactivates the instance, and starts it
//! again if it is still wanted.
//!
//! Questions ([`PluginHost::ask`]) wait for an answer. They must never be
//! asked with the controller lock held, nor on the app's window thread: a
//! plugin window talks to that thread, and both would wait forever.

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::rc::Rc;
use std::sync::atomic::{AtomicU64, Ordering};
#[cfg(not(windows))]
use std::sync::mpsc::RecvTimeoutError;
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex, MutexGuard};
use std::thread;
use std::time::Duration;

use rtrb::{Consumer, Producer, RingBuffer};

use super::clap::{ClapInstance, Modules};
use super::window::{Frame, Frames};
use super::{AudioEvent, Format, Instance, ParamInfo, PluginKey, PluginRef, PluginRuntime, Processor, Role, FROM_AUDIO, TO_AUDIO};

/// How often plugins get their turn while any exist.
const TICK: Duration = Duration::from_millis(15);
/// Longest wait for an answer: a plugin that loads a library of samples
/// takes its time, one that hangs must not hang the caller for good.
const PATIENCE: Duration = Duration::from_secs(60);
/// Name of the file that says which plugin is being started (see
/// [`PluginHost::configure`]).
const GUARD_FILE: &str = "plugin-starting";

/// Why an instance does not play.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Trouble {
    /// The plugin is not installed here.
    Missing,
    /// It brought the app down when it was started last time.
    Blocked,
    /// It is there and refused.
    Failed,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    Loading,
    Ready,
    Trouble(Trouble, String),
}

/// What the app shows of an instance.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct View {
    pub key: PluginKey,
    pub plugin: PluginRef,
    pub name: String,
    pub status: Status,
    /// Frames.
    pub latency: u32,
    pub has_gui: bool,
    pub gui_open: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum EventKind {
    /// Its view changed.
    View,
    /// Parameters were added, removed or renamed.
    Params,
    /// Many values changed at once.
    Values,
    /// The project has something new to save.
    Dirty,
    Value(u32, f64),
    GestureBegin(u32),
    GestureEnd(u32),
    /// The space bar was pressed in its window and the plugin did not use it.
    PlayPause,
}

pub type PluginEvent = (PluginKey, EventKind);
type Sink = Box<dyn FnMut(PluginEvent) -> bool + Send>;

/// Where finished runtimes go. Called on the plugin main thread.
pub trait Station: Send {
    /// Puts a runtime into the engine. False when nothing wants it (it is
    /// dropped then).
    fn place(&self, key: PluginKey, runtime: Box<PluginRuntime>) -> bool;
    /// Takes the runtime of `serial` out of the engine, so it comes home.
    fn recall(&self, key: PluginKey, serial: u64);
}

enum Msg {
    Ensure { key: PluginKey, serial: u64, plugin: PluginRef },
    Release { key: PluginKey, serial: u64 },
    Rate(Option<u32>),
    Retired { serial: u64, proc: Box<dyn Processor> },
    Call(Box<dyn FnOnce(&mut Host) + Send>),
    Quit,
}

/// The way back to the host, kept by every runtime.
#[derive(Clone)]
pub struct Home {
    tx: Sender<Msg>,
    wake: Arc<Wake>,
}

impl Home {
    fn send(&self, m: Msg) {
        if self.tx.send(m).is_ok() {
            self.wake.ring();
        }
    }

    pub(crate) fn retired(&self, serial: u64, proc: Box<dyn Processor>) {
        self.send(Msg::Retired { serial, proc });
    }
}

#[derive(Default)]
struct Board {
    views: Vec<View>,
    sink: Option<Sink>,
}

type SharedBoard = Arc<Mutex<Board>>;

fn locked(b: &SharedBoard) -> MutexGuard<'_, Board> {
    b.lock().unwrap_or_else(|p| p.into_inner())
}

/// The app's side of the plugin main thread.
pub struct PluginHost {
    home: Home,
    board: SharedBoard,
    serial: AtomicU64,
}

impl PluginHost {
    pub fn start(station: Box<dyn Station>) -> Self {
        let (tx, rx) = mpsc::channel();
        let home = Home { tx, wake: Arc::new(Wake::new()) };
        let board = SharedBoard::default();
        let (h, b) = (home.clone(), board.clone());
        thread::Builder::new()
            .name("mm6-plugins".into())
            .spawn(move || {
                let _thread = ThreadSetup::new();
                Host::new(h, b, station).run(rx);
            })
            .expect("spawn plugin thread");
        Self { home, board, serial: AtomicU64::new(1) }
    }

    /// A number for a new instance.
    pub fn next_serial(&self) -> u64 {
        self.serial.fetch_add(1, Ordering::Relaxed)
    }

    /// Wants an instance of `plugin`. Its settings come from what was
    /// offered for `key`, or from the last instance there.
    pub fn ensure(&self, key: PluginKey, serial: u64, plugin: PluginRef) {
        self.home.send(Msg::Ensure { key, serial, plugin });
    }

    /// Done with the instance; its settings are remembered for `key`.
    pub fn release(&self, key: PluginKey, serial: u64) {
        self.home.send(Msg::Release { key, serial });
    }

    /// The engine runs at this rate now (None: it does not run).
    pub fn set_rate(&self, rate: Option<u32>) {
        self.home.send(Msg::Rate(rate));
    }

    fn tell(&self, f: impl FnOnce(&mut Host) + Send + 'static) {
        self.home.send(Msg::Call(Box::new(f)));
    }

    /// Runs `f` on the plugin main thread and waits for its answer. None
    /// when it did not come in time. See the module about where not to
    /// call it.
    pub fn ask<R: Send + 'static>(&self, f: impl FnOnce(&mut Host) -> R + Send + 'static) -> Option<R> {
        let (tx, rx) = mpsc::sync_channel(1);
        self.tell(move |h| {
            let _ = tx.send(f(h));
        });
        rx.recv_timeout(PATIENCE).ok()
    }

    pub fn views(&self) -> Vec<View> {
        locked(&self.board).views.clone()
    }

    /// Installs the receiver of events. It returns false when it is gone.
    pub fn set_sink(&self, sink: Sink) {
        locked(&self.board).sink = Some(sink);
    }

    /// `guard`: folder for a note about the plugin being started. If the
    /// plugin takes the app down, the note is still there next time.
    /// Returns the plugin of such a note and removes it.
    pub fn configure(&self, guard: PathBuf) -> Option<PluginRef> {
        let file = guard.join(GUARD_FILE);
        let left = std::fs::read_to_string(&file).ok();
        let _ = std::fs::remove_file(&file);
        self.tell(move |h| h.guard = Some(file));
        let left = left?;
        let mut parts = left.trim_end().split('\n');
        let format = Format::parse(parts.next()?)?;
        Some(PluginRef { format, path: parts.next()?.to_owned(), id: parts.next()?.to_owned() })
    }

    /// Plugins that must not be started, and those known from a scan (a
    /// project from another computer finds its plugins there by their id).
    pub fn set_known(&self, blocked: Vec<PluginRef>, installed: Vec<PluginRef>) {
        self.tell(move |h| {
            h.blocked = blocked.into_iter().collect();
            h.installed = installed;
            h.retry(|t| matches!(t, Trouble::Missing | Trouble::Blocked));
        });
    }

    /// Tries again to start the plugin of `key`.
    pub fn retry(&self, key: PluginKey) {
        self.tell(move |h| h.retry_one(key));
    }

    /// Settings for the next instance of `key` (an opened project).
    pub fn offer_state(&self, key: PluginKey, plugin: PluginRef, state: Vec<u8>) {
        self.tell(move |h| {
            h.shelf.insert(key, (plugin, state));
        });
    }

    /// The next instance of `to` starts as a copy of `from`.
    pub fn copy_state(&self, from: PluginKey, to: PluginKey) {
        self.tell(move |h| {
            if let Some(s) = h.state_of(from) {
                h.shelf.insert(to, s);
            }
        });
    }

    /// Another project is opened: what was remembered is not for it.
    pub fn forget(&self) {
        self.tell(|h| h.shelf.clear());
    }

    /// The settings of every instance that runs.
    pub fn states(&self) -> Vec<(PluginKey, Vec<u8>)> {
        self.ask(|h| {
            let mut out = Vec::new();
            for s in h.slots.iter().filter(|s| !s.released && s.key.role != Role::Offline) {
                if let Some(state) = s.inst.as_ref().and_then(|i| i.save_state().ok()) {
                    out.push((s.key, state));
                }
            }
            out
        })
        .unwrap_or_default()
    }

    pub fn params(&self, key: PluginKey) -> Vec<ParamInfo> {
        self.ask(move |h| h.instance(key).map(|i| i.params())).flatten().unwrap_or_default()
    }

    /// Value and text of each parameter in `ids` (None = unknown).
    pub fn values(&self, key: PluginKey, ids: Vec<u32>) -> Vec<Option<(f64, String)>> {
        self.ask(move |h| {
            let i = h.instance(key)?;
            Some(
                ids.iter()
                    .map(|id| {
                        let v = i.param_value(*id)?;
                        Some((v, i.param_text(*id, v).unwrap_or_else(|| plain(v))))
                    })
                    .collect(),
            )
        })
        .flatten()
        .unwrap_or_default()
    }

    /// `value` as the plugin would show it.
    pub fn text(&self, key: PluginKey, id: u32, value: f64) -> Option<String> {
        self.ask(move |h| h.instance(key)?.param_text(id, value)).flatten()
    }

    pub fn parse(&self, key: PluginKey, id: u32, text: String) -> Option<f64> {
        self.ask(move |h| h.instance(key)?.param_parse(id, &text)).flatten()
    }

    pub fn set_param(&self, key: PluginKey, id: u32, value: f64) {
        self.tell(move |h| h.set_param(key, id, value));
    }

    /// Opens (or brings forward) the plugin's window. `owner` is the app's
    /// window; `activate` false leaves the keyboard where it is.
    pub fn open_gui(&self, key: PluginKey, title: String, owner: usize, dark: bool, activate: bool) -> anyhow::Result<()> {
        self.ask(move |h| h.open_gui(key, &title, owner, dark, activate)).unwrap_or_else(|| Err(anyhow::anyhow!("the plugin does not answer")))
    }

    pub fn close_gui(&self, key: PluginKey) {
        self.tell(move |h| h.close_gui(key));
    }

    /// A second copy of the plugin of `key`, with the settings it has now,
    /// for an export at `rate`. It disappears when the runtime is dropped.
    pub fn offline(&self, key: PluginKey, plugin: PluginRef, rate: u32) -> anyhow::Result<Box<PluginRuntime>> {
        let serial = self.next_serial();
        self.ask(move |h| h.offline(key, &plugin, serial, rate)).unwrap_or_else(|| Err(anyhow::anyhow!("the plugin does not answer")))
    }
}

impl Drop for PluginHost {
    fn drop(&mut self) {
        self.home.send(Msg::Quit);
    }
}

fn plain(v: f64) -> String {
    format!("{v:.2}")
}

/// One instance, or the wish for one that could not be fulfilled.
struct Slot {
    key: PluginKey,
    serial: u64,
    plugin: PluginRef,
    inst: Option<Rc<dyn Instance>>,
    /// Its runtime is in the engine (or on the way).
    away: bool,
    /// The engine had no use for it; waits for the next rate.
    parked: bool,
    /// Not wanted any more; goes as soon as the runtime is home.
    released: bool,
    to_audio: Option<Producer<(u32, f64)>>,
    from_audio: Option<Consumer<AudioEvent>>,
    frame: Option<Frame>,
}

pub struct Host {
    home: Home,
    board: SharedBoard,
    station: Box<dyn Station>,
    slots: Vec<Slot>,
    rate: Option<u32>,
    shelf: HashMap<PluginKey, (PluginRef, Vec<u8>)>,
    modules: Modules,
    blocked: HashSet<PluginRef>,
    installed: Vec<PluginRef>,
    guard: Option<PathBuf>,
    /// The instances the windows keep alive while one of them is dragged.
    frames: Frames,
    places: HashMap<PluginKey, (i32, i32)>,
}

impl Host {
    fn new(home: Home, board: SharedBoard, station: Box<dyn Station>) -> Self {
        Self {
            home,
            board,
            station,
            slots: Vec::new(),
            rate: None,
            shelf: HashMap::new(),
            modules: Modules::default(),
            blocked: HashSet::new(),
            installed: Vec::new(),
            guard: None,
            frames: Frames::default(),
            places: HashMap::new(),
        }
    }

    fn run(mut self, rx: Receiver<Msg>) {
        loop {
            let wait = if self.slots.is_empty() { Duration::from_secs(3600) } else { TICK };
            if self.home.wake.clone().wait(&rx, wait, |m| self.handle(m)) {
                // What the engine still plays must not lose its plugin.
                for s in self.slots.into_iter().filter(|s| s.away) {
                    std::mem::forget(s);
                }
                return;
            }
            self.turn();
        }
    }

    /// True ends the thread.
    fn handle(&mut self, m: Msg) -> bool {
        match m {
            Msg::Ensure { key, serial, plugin } => self.ensure(key, serial, plugin),
            Msg::Release { key, serial } => self.release(key, serial),
            Msg::Rate(rate) => {
                self.rate = rate;
                for i in 0..self.slots.len() {
                    self.slots[i].parked = false;
                    self.send_out(i);
                }
            }
            Msg::Retired { serial, proc } => {
                drop(proc);
                self.came_home(serial);
            }
            Msg::Call(f) => f(self),
            Msg::Quit => return true,
        }
        false
    }

    /// One round: callbacks, timers, reports from the audio thread and
    /// what the plugins ask for.
    fn turn(&mut self) {
        for i in 0..self.slots.len() {
            let Some(inst) = self.slots[i].inst.clone() else { continue };
            inst.tick();
            self.report(i, &inst);
            let r = inst.take_requests();
            let (key, serial) = (self.slots[i].key, self.slots[i].serial);
            if r.params_changed {
                self.emit(key, EventKind::Params);
            }
            if r.values_changed {
                self.emit(key, EventKind::Values);
            }
            if r.dirty || r.values_changed {
                self.emit(key, EventKind::Dirty);
            }
            if r.restart && self.slots[i].away && key.role != Role::Offline {
                self.station.recall(key, serial);
            }
            if let (Some(f), Some((w, h))) = (&self.slots[i].frame, r.gui_resize) {
                f.resize(w, h);
            }
            let closed = self.slots[i].frame.as_ref().is_some_and(|f| f.closed());
            if closed || r.gui_show == Some(false) {
                self.close_gui(key);
            }
            if self.slots[i].frame.as_ref().is_some_and(|f| f.take_space()) {
                self.emit(key, EventKind::PlayPause);
            }
        }
    }

    /// Passes on what the plugin reported; of several values of one
    /// parameter only the last.
    fn report(&mut self, i: usize, inst: &Rc<dyn Instance>) {
        let mut events = inst.take_events();
        if let Some(rx) = self.slots[i].from_audio.as_mut() {
            while let Ok(e) = rx.pop() {
                events.push(e);
            }
        }
        if events.is_empty() || self.slots[i].released {
            return;
        }
        let key = self.slots[i].key;
        let mut last: HashMap<u32, usize> = HashMap::new();
        for (k, e) in events.iter().enumerate() {
            match e {
                AudioEvent::Value(id, _) => {
                    last.insert(*id, k);
                }
                // Values before and after a gesture's edge both count.
                AudioEvent::GestureBegin(id) | AudioEvent::GestureEnd(id) => {
                    last.remove(id);
                }
            }
        }
        for (k, e) in events.iter().enumerate() {
            match *e {
                AudioEvent::Value(id, v) => {
                    let edge = events.get(k + 1).is_some_and(|n| matches!(n, AudioEvent::GestureBegin(x) | AudioEvent::GestureEnd(x) if *x == id));
                    if edge || last.get(&id) == Some(&k) {
                        self.emit(key, EventKind::Value(id, v));
                    }
                }
                AudioEvent::GestureBegin(id) => self.emit(key, EventKind::GestureBegin(id)),
                AudioEvent::GestureEnd(id) => self.emit(key, EventKind::GestureEnd(id)),
            }
        }
        self.emit(key, EventKind::Dirty);
    }

    fn emit(&self, key: PluginKey, kind: EventKind) {
        if key.role == Role::Offline {
            return;
        }
        let mut b = locked(&self.board);
        if let Some(f) = b.sink.as_mut() {
            if !f((key, kind)) {
                b.sink = None;
            }
        }
    }

    /// Changes the view of `key` and says so when it is different now.
    fn show(&self, key: PluginKey, change: impl FnOnce(&mut View)) {
        {
            let mut b = locked(&self.board);
            let Some(v) = b.views.iter_mut().find(|v| v.key == key) else { return };
            let before = v.clone();
            change(v);
            if *v == before {
                return;
            }
        }
        self.emit(key, EventKind::View);
    }

    fn find(&self, key: PluginKey) -> Option<usize> {
        self.slots.iter().position(|s| s.key == key && !s.released)
    }

    fn instance(&self, key: PluginKey) -> Option<Rc<dyn Instance>> {
        self.slots[self.find(key)?].inst.clone()
    }

    /// The settings of `key`: of its instance, or the remembered ones.
    fn state_of(&self, key: PluginKey) -> Option<(PluginRef, Vec<u8>)> {
        if let Some(i) = self.find(key) {
            let s = &self.slots[i];
            if let Some(state) = s.inst.as_ref().and_then(|i| i.save_state().ok()) {
                return Some((s.plugin.clone(), state));
            }
        }
        self.shelf.get(&key).cloned()
    }

    // ---- wishes of the project -------------------------------------------

    fn ensure(&mut self, key: PluginKey, serial: u64, plugin: PluginRef) {
        if self.slots.iter().any(|s| s.serial == serial) {
            return;
        }
        {
            let mut b = locked(&self.board);
            b.views.retain(|v| v.key != key);
            b.views.push(View {
                key,
                plugin: plugin.clone(),
                name: String::new(),
                status: Status::Loading,
                latency: 0,
                has_gui: false,
                gui_open: false,
            });
        }
        self.emit(key, EventKind::View);
        self.slots.push(Slot {
            key,
            serial,
            plugin,
            inst: None,
            away: false,
            parked: false,
            released: false,
            to_audio: None,
            from_audio: None,
            frame: None,
        });
        self.begin(self.slots.len() - 1);
    }

    /// Creates the instance of slot `i` and sends it out.
    fn begin(&mut self, i: usize) {
        let (key, plugin) = (self.slots[i].key, self.slots[i].plugin.clone());
        self.show(key, |v| v.status = Status::Loading);
        let state = self.shelf.get(&key).filter(|(p, _)| same_plugin(p, &plugin)).map(|(_, s)| s.clone());
        match self.create(&plugin, state.as_deref()) {
            Ok(inst) => {
                let (name, has_gui) = (inst.info().name.clone(), inst.has_gui());
                self.slots[i].inst = Some(inst.clone());
                self.frames.add(inst);
                // Without a running engine the plugin is ready to be edited.
                self.show(key, |v| {
                    v.name = name;
                    v.has_gui = has_gui;
                    v.status = Status::Ready;
                });
                self.send_out(i);
            }
            Err((t, message)) => self.show(key, |v| v.status = Status::Trouble(t, message)),
        }
    }

    fn create(&mut self, plugin: &PluginRef, state: Option<&[u8]>) -> Result<Rc<dyn Instance>, (Trouble, String)> {
        let real = self.resolve(plugin).ok_or((Trouble::Missing, plugin.path.clone()))?;
        if self.blocked.contains(&real) {
            return Err((Trouble::Blocked, real.path));
        }
        self.watch(Some(&real));
        let made = (|| -> anyhow::Result<Rc<dyn Instance>> {
            let inst: Rc<dyn Instance> = match real.format {
                Format::Clap => {
                    let module = self.modules.open(&real.path)?;
                    Rc::new(ClapInstance::create(&module, &real.id)?)
                }
            };
            if let Some(state) = state.filter(|s| !s.is_empty()) {
                inst.load_state(state)?;
            }
            Ok(inst)
        })();
        self.watch(None);
        made.map_err(|e| (Trouble::Failed, e.to_string()))
    }

    /// The plugin as it is installed here.
    fn resolve(&self, p: &PluginRef) -> Option<PluginRef> {
        #[cfg(test)]
        if p.path.starts_with("test:") {
            return Some(p.clone());
        }
        if std::path::Path::new(&p.path).exists() {
            return Some(p.clone());
        }
        self.installed.iter().find(|x| same_plugin(x, p)).cloned()
    }

    /// Notes which plugin is being started, or that it went well.
    fn watch(&self, plugin: Option<&PluginRef>) {
        let Some(file) = &self.guard else { return };
        match plugin {
            Some(p) => {
                if let Some(dir) = file.parent() {
                    let _ = std::fs::create_dir_all(dir);
                }
                let _ = std::fs::write(file, format!("{}\n{}\n{}\n", p.format.name(), p.path, p.id));
            }
            None => {
                let _ = std::fs::remove_file(file);
            }
        }
    }

    fn retry(&mut self, which: impl Fn(Trouble) -> bool) {
        let keys: Vec<PluginKey> =
            locked(&self.board).views.iter().filter(|v| matches!(v.status, Status::Trouble(t, _) if which(t))).map(|v| v.key).collect();
        for key in keys {
            self.retry_one(key);
        }
    }

    fn retry_one(&mut self, key: PluginKey) {
        if let Some(i) = self.find(key) {
            if self.slots[i].inst.is_none() {
                self.begin(i);
            } else if !self.slots[i].away {
                self.slots[i].parked = false;
                self.send_out(i);
            }
        }
    }

    fn release(&mut self, key: PluginKey, serial: u64) {
        let Some(i) = self.slots.iter().position(|s| s.serial == serial) else { return };
        if let Some(state) = self.slots[i].inst.as_ref().and_then(|i| i.save_state().ok()) {
            self.shelf.insert(key, (self.slots[i].plugin.clone(), state));
        }
        self.drop_frame(i);
        self.slots[i].released = true;
        // A newer instance may have taken over the view already.
        if self.find(key).is_none() {
            locked(&self.board).views.retain(|v| v.key != key);
            self.emit(key, EventKind::View);
        }
        self.sweep(i);
    }

    /// Destroys slot `i` if it is released and its runtime is home.
    fn sweep(&mut self, i: usize) {
        if self.slots[i].released && !self.slots[i].away {
            let s = self.slots.remove(i);
            if let Some(inst) = &s.inst {
                self.frames.remove(inst);
                inst.deactivate();
            }
        }
    }

    // ---- to the engine and back ----------------------------------------------

    /// Starts the instance of slot `i` and hands its runtime to the engine,
    /// if there is one and it is not there already.
    fn send_out(&mut self, i: usize) {
        let Some(rate) = self.rate else { return };
        let s = &self.slots[i];
        if s.away || s.parked || s.released || s.key.role == Role::Offline {
            return;
        }
        let Some(inst) = s.inst.clone() else { return };
        let (key, plugin) = (s.key, s.plugin.clone());
        self.watch(Some(&plugin));
        let started = self.launch(i, &inst, rate, false);
        self.watch(None);
        match started {
            Ok(runtime) => {
                let latency = runtime.latency;
                self.show(key, |v| {
                    v.latency = latency;
                    v.status = Status::Ready;
                });
                if !self.station.place(key, runtime) {
                    self.slots[i].parked = true;
                }
            }
            Err(e) => self.show(key, |v| v.status = Status::Trouble(Trouble::Failed, e.to_string())),
        }
    }

    fn launch(&mut self, i: usize, inst: &Rc<dyn Instance>, rate: u32, offline: bool) -> anyhow::Result<Box<PluginRuntime>> {
        let proc = inst.activate(rate, offline)?;
        let (to_tx, to_rx) = RingBuffer::new(TO_AUDIO);
        let (from_tx, from_rx) = RingBuffer::new(FROM_AUDIO);
        let s = &mut self.slots[i];
        s.to_audio = Some(to_tx);
        s.from_audio = Some(from_rx);
        s.away = true;
        Ok(Box::new(PluginRuntime::new(s.serial, inst.latency(), proc, self.home.clone(), to_rx, from_tx, rate)))
    }

    fn came_home(&mut self, serial: u64) {
        let Some(i) = self.slots.iter().position(|s| s.serial == serial) else { return };
        let Some(inst) = self.slots[i].inst.clone() else { return };
        inst.deactivate();
        self.report(i, &inst);
        let s = &mut self.slots[i];
        s.away = false;
        s.to_audio = None;
        s.from_audio = None;
        if s.released {
            self.sweep(i);
        } else {
            self.send_out(i);
        }
    }

    fn offline(&mut self, key: PluginKey, plugin: &PluginRef, serial: u64, rate: u32) -> anyhow::Result<Box<PluginRuntime>> {
        let state = self.state_of(key).filter(|(p, _)| same_plugin(p, plugin)).map(|(_, s)| s);
        let inst = self.create(plugin, state.as_deref()).map_err(|(_, m)| anyhow::anyhow!(m))?;
        self.slots.push(Slot {
            key: PluginKey { role: Role::Offline, id: serial as u32 },
            serial,
            plugin: plugin.clone(),
            inst: Some(inst.clone()),
            away: false,
            parked: false,
            released: true,
            to_audio: None,
            from_audio: None,
            frame: None,
        });
        let i = self.slots.len() - 1;
        let r = self.launch(i, &inst, rate, true);
        self.sweep(i);
        r
    }

    fn set_param(&mut self, key: PluginKey, id: u32, value: f64) {
        let Some(i) = self.find(key) else { return };
        let s = &mut self.slots[i];
        match s.to_audio.as_mut() {
            Some(tx) => {
                let _ = tx.push((id, value));
            }
            None => {
                if let Some(inst) = &s.inst {
                    inst.set_params(&[(id, value)]);
                }
            }
        }
    }

    // ---- windows -----------------------------------------------------------------

    fn open_gui(&mut self, key: PluginKey, title: &str, owner: usize, dark: bool, activate: bool) -> anyhow::Result<()> {
        let i = self.find(key).ok_or_else(|| anyhow::anyhow!("the plugin is not loaded"))?;
        let inst = self.slots[i].inst.clone().ok_or_else(|| anyhow::anyhow!("the plugin is not loaded"))?;
        if let Some(f) = &self.slots[i].frame {
            f.focus(title, activate);
            return Ok(());
        }
        anyhow::ensure!(inst.has_gui(), "the plugin has no window");
        let place = self.places.get(&key).copied();
        let frame = Frame::open(inst, &self.frames, title, owner, dark, place, activate)?;
        self.slots[i].frame = Some(frame);
        self.show(key, |v| v.gui_open = true);
        Ok(())
    }

    fn drop_frame(&mut self, i: usize) {
        if let Some(f) = self.slots[i].frame.take() {
            if let Some(p) = f.place() {
                self.places.insert(self.slots[i].key, p);
            }
            // The plugin's view goes before the window it sits in.
            if let Some(inst) = &self.slots[i].inst {
                inst.gui_close();
            }
            drop(f);
        }
    }

    fn close_gui(&mut self, key: PluginKey) {
        if let Some(i) = self.find(key) {
            self.drop_frame(i);
            self.show(key, |v| v.gui_open = false);
        }
    }
}

/// Hands on the plugin windows, for tests.
#[cfg(all(test, windows))]
impl Host {
    fn hwnd(&self, key: PluginKey) -> Option<windows_sys::Win32::Foundation::HWND> {
        self.slots[self.find(key)?].frame.as_ref().map(|f| f.hwnd() as _)
    }

    /// Size of the inside.
    pub fn window_size(&self, key: PluginKey) -> Option<(i32, i32)> {
        let h = self.hwnd(key)?;
        // SAFETY: a window of this thread.
        unsafe {
            let mut r = std::mem::zeroed();
            windows_sys::Win32::UI::WindowsAndMessaging::GetClientRect(h, &mut r);
            Some((r.right, r.bottom))
        }
    }

    /// Sizes the inside as a drag would.
    pub fn drag_window(&self, key: PluginKey, w: i32, h: i32) {
        use windows_sys::Win32::UI::WindowsAndMessaging::*;
        let Some(hwnd) = self.hwnd(key) else { return };
        // SAFETY: a window of this thread.
        unsafe {
            let (mut outer, mut inner) = (std::mem::zeroed(), std::mem::zeroed());
            GetWindowRect(hwnd, &mut outer);
            GetClientRect(hwnd, &mut inner);
            let (ew, eh) = (outer.right - outer.left - inner.right, outer.bottom - outer.top - inner.bottom);
            SetWindowPos(hwnd, std::ptr::null_mut(), 0, 0, w + ew, h + eh, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
        }
    }

    pub fn press_close(&self, key: PluginKey) {
        use windows_sys::Win32::UI::WindowsAndMessaging::{SendMessageW, WM_CLOSE};
        if let Some(h) = self.hwnd(key) {
            // SAFETY: a window of this thread.
            unsafe { SendMessageW(h, WM_CLOSE, 0, 0) };
        }
    }
}

/// The same plugin, wherever its file is.
fn same_plugin(a: &PluginRef, b: &PluginRef) -> bool {
    a.format == b.format && a.id == b.id
}

// ---- waiting -----------------------------------------------------------------

/// What the plugin main thread needs to show windows, for as long as it runs.
struct ThreadSetup;

#[cfg(windows)]
impl ThreadSetup {
    fn new() -> Self {
        use windows_sys::Win32::System::Ole::OleInitialize;
        use windows_sys::Win32::UI::HiDpi::{SetThreadDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2};
        // SAFETY: affects this thread only.
        unsafe {
            SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
            // Plugins drag and drop, and open system dialogs.
            OleInitialize(std::ptr::null_mut());
        }
        Self
    }
}

#[cfg(windows)]
impl Drop for ThreadSetup {
    fn drop(&mut self) {
        // SAFETY: matches `OleInitialize` on the same thread.
        unsafe { windows_sys::Win32::System::Ole::OleUninitialize() };
    }
}

#[cfg(not(windows))]
impl ThreadSetup {
    fn new() -> Self {
        Self
    }
}

/// Wakes the plugin main thread while it waits for window messages.
#[cfg(windows)]
struct Wake(windows_sys::Win32::Foundation::HANDLE);

// SAFETY: an event handle may be used from any thread.
#[cfg(windows)]
unsafe impl Send for Wake {}
#[cfg(windows)]
unsafe impl Sync for Wake {}

#[cfg(windows)]
impl Wake {
    fn new() -> Self {
        // SAFETY: an unnamed auto-reset event.
        Self(unsafe { windows_sys::Win32::System::Threading::CreateEventW(std::ptr::null(), 0, 0, std::ptr::null()) })
    }

    fn ring(&self) {
        // SAFETY: the handle lives as long as `self`.
        unsafe { windows_sys::Win32::System::Threading::SetEvent(self.0) };
    }

    /// Waits up to `limit` for messages and handles what arrived, window
    /// messages included. True when `handle` said to stop.
    fn wait(&self, rx: &Receiver<Msg>, limit: Duration, mut handle: impl FnMut(Msg) -> bool) -> bool {
        use windows_sys::Win32::UI::WindowsAndMessaging::{
            DispatchMessageW, MsgWaitForMultipleObjectsEx, PeekMessageW, TranslateMessage, MSG, MWMO_INPUTAVAILABLE, PM_REMOVE, QS_ALLINPUT,
        };
        // SAFETY: plain message pump of this thread.
        unsafe {
            MsgWaitForMultipleObjectsEx(1, &self.0, limit.as_millis().min(3_600_000) as u32, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
            let mut m: MSG = std::mem::zeroed();
            // A busy window must not keep the rest waiting.
            for _ in 0..64 {
                if PeekMessageW(&mut m, std::ptr::null_mut(), 0, 0, PM_REMOVE) == 0 {
                    break;
                }
                TranslateMessage(&m);
                DispatchMessageW(&m);
            }
        }
        loop {
            match rx.try_recv() {
                Ok(m) => {
                    if handle(m) {
                        return true;
                    }
                }
                Err(mpsc::TryRecvError::Empty) => return false,
                Err(mpsc::TryRecvError::Disconnected) => return true,
            }
        }
    }
}

#[cfg(windows)]
impl Drop for Wake {
    fn drop(&mut self) {
        // SAFETY: the last user of the handle.
        unsafe { windows_sys::Win32::Foundation::CloseHandle(self.0) };
    }
}

#[cfg(not(windows))]
struct Wake;

#[cfg(not(windows))]
impl Wake {
    fn new() -> Self {
        Self
    }

    fn ring(&self) {}

    fn wait(&self, rx: &Receiver<Msg>, limit: Duration, mut handle: impl FnMut(Msg) -> bool) -> bool {
        let mut next = match rx.recv_timeout(limit) {
            Ok(m) => Some(m),
            Err(RecvTimeoutError::Timeout) => None,
            Err(RecvTimeoutError::Disconnected) => return true,
        };
        while let Some(m) = next {
            if handle(m) {
                return true;
            }
            next = rx.try_recv().ok();
        }
        false
    }
}
