//! The host with our own test plugins: alone, inside the engine, and with
//! plugins loaded from a real file.

use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex, MutexGuard, Weak};
use std::time::{Duration, Instant};

use clap_sys::entry::clap_plugin_entry;

use super::host::{EventKind, PluginEvent, PluginHost, Station, Status, Trouble};
use super::scan::Scanner;
use super::test_plugin::{self as tp, BEATS, GAIN, LIVE, MIDI, P_DELAY, P_GAIN, P_LEVEL, P_MODE, P_NUDGE, REFUSE, TONE, WRONG};
use super::{test_vst2 as v2, test_vst3 as v3, *};
use crate::controller::{Controller, InsertWant, SlotWant};
use crate::engine::Engine;
use crate::export::{self, Control, Job, Source};
use crate::fx::{self, kind};
use crate::instruments::{Instrument, PluginInstrument};
use crate::mixer::Route;
use crate::sample::Sample;
use crate::song::{Channel, ChannelParams, Note, Pattern, Song, NUM_INSERTS, STEP_TICKS};

const SR: u32 = 48_000;

/// What a `test:` path stands for in place of a file.
pub fn entry_for(path: &str) -> Option<*const clap_plugin_entry> {
    match path.strip_prefix("test:")? {
        "crash" => std::process::abort(),
        "hang" => loop {
            std::thread::sleep(Duration::from_secs(1));
        },
        _ => Some(&tp::ENTRY),
    }
}

fn new_plugin(id: &str) -> PluginRef {
    PluginRef { format: Format::Vst3, path: "test:vst3".into(), id: id.into() }
}

fn old_plugin(id: i32) -> PluginRef {
    PluginRef { format: Format::Vst2, path: "test:vst2".into(), id: format!("{id:08X}") }
}

fn plugin(id: &str) -> PluginRef {
    PluginRef { format: Format::Clap, path: "test:".into(), id: id.into() }
}

/// One test at a time, so the counters of the test plugins mean something.
/// On the way out every instance must be gone and no rule broken.
struct Alone {
    _guard: MutexGuard<'static, ()>,
    wrong: usize,
}

fn alone() -> Alone {
    static ONE: Mutex<()> = Mutex::new(());
    let guard = ONE.lock().unwrap_or_else(|p| p.into_inner());
    for live in [&LIVE, &v2::LIVE, &v3::LIVE] {
        live.store(0, Ordering::SeqCst);
    }
    Alone { _guard: guard, wrong: wrong() }
}

fn wrong() -> usize {
    WRONG.load(Ordering::SeqCst) + v3::WRONG.load(Ordering::SeqCst)
}

impl Drop for Alone {
    fn drop(&mut self) {
        if !std::thread::panicking() {
            until("every instance is destroyed", || [&LIVE, &v2::LIVE, &v3::LIVE].iter().all(|l| l.load(Ordering::SeqCst) == 0));
            assert_eq!(wrong(), self.wrong, "calls on the wrong thread or in the wrong order");
        }
    }
}

fn until(what: &str, mut f: impl FnMut() -> bool) {
    let end = Instant::now() + Duration::from_secs(20);
    while !f() {
        assert!(Instant::now() < end, "waited for: {what}");
        std::thread::sleep(Duration::from_millis(2));
    }
}

// ---- the host alone ---------------------------------------------------------

type Shelf = Arc<Mutex<Vec<(PluginKey, Box<PluginRuntime>)>>>;

/// Keeps the runtimes for the test to play with.
struct Hands(Shelf);

impl Station for Hands {
    fn place(&self, key: PluginKey, runtime: Box<PluginRuntime>) -> bool {
        self.0.lock().unwrap().push((key, runtime));
        true
    }

    fn recall(&self, _key: PluginKey, serial: u64) {
        self.0.lock().unwrap().retain(|(_, r)| r.serial != serial);
    }
}

struct Bench {
    host: PluginHost,
    shelf: Shelf,
    events: Arc<Mutex<Vec<PluginEvent>>>,
    made: Mutex<Vec<(PluginKey, u64)>>,
}

impl Bench {
    fn new(rate: Option<u32>) -> Self {
        let shelf = Shelf::default();
        let host = PluginHost::start(Box::new(Hands(shelf.clone())));
        let events = Arc::new(Mutex::new(Vec::new()));
        let e = events.clone();
        host.set_sink(Box::new(move |x| {
            e.lock().unwrap().push(x);
            true
        }));
        host.set_rate(rate);
        Self { host, shelf, events, made: Mutex::default() }
    }

    fn add(&self, key: PluginKey, id: &str) -> u64 {
        self.add_ref(key, plugin(id))
    }

    fn add_ref(&self, key: PluginKey, p: PluginRef) -> u64 {
        let serial = self.host.next_serial();
        self.host.ensure(key, serial, p);
        self.made.lock().unwrap().push((key, serial));
        self.sync();
        serial
    }

    /// Everything sent before an answered question is done.
    fn sync(&self) {
        self.host.ask(|_| ());
    }

    fn view(&self, key: PluginKey) -> Option<host::View> {
        self.host.views().into_iter().find(|v| v.key == key)
    }

    fn status(&self, key: PluginKey) -> Status {
        self.view(key).unwrap().status
    }

    fn ready(&self, key: PluginKey) {
        until("a runtime", || self.shelf.lock().unwrap().iter().any(|(k, _)| *k == key));
    }

    fn with<R>(&self, key: PluginKey, f: impl FnOnce(&mut PluginRuntime) -> R) -> R {
        let mut all = self.shelf.lock().unwrap();
        f(&mut all.iter_mut().find(|(k, _)| *k == key).unwrap().1)
    }

    /// Runs the runtime of `key` over a constant signal (0.25 at the
    /// sidechain); returns the left side of the result.
    fn run(&self, key: PluginKey, level: f32, frames: usize) -> Vec<f32> {
        self.with(key, |rt| {
            let (mut l, mut r) = (vec![level; frames], vec![level; frames]);
            let side = [0.25f32; BLOCK];
            for i in (0..frames).step_by(BLOCK) {
                let n = (frames - i).min(BLOCK);
                let mut c = fx::test_util::ctx(&side, &side, true);
                c.position = 480.0;
                rt.process(&mut l[i..i + n], &mut r[i..i + n], &c);
            }
            assert_eq!(l, r);
            l
        })
    }

    fn close(self) {
        for (key, serial) in self.made.lock().unwrap().drain(..) {
            self.host.release(key, serial);
        }
        self.sync();
        self.shelf.lock().unwrap().clear();
        self.sync();
    }
}

const FX: PluginKey = PluginKey { role: Role::Effect, id: 7 };
const CH: PluginKey = PluginKey { role: Role::Channel, id: 3 };

#[test]
fn an_effect_is_described_played_and_turned() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add(FX, GAIN);
    b.ready(FX);
    let v = b.view(FX).unwrap();
    assert_eq!((v.name.as_str(), &v.status, v.latency), ("Test Gain", &Status::Ready, 0));
    assert_eq!(v.has_gui, cfg!(windows));

    let params = b.host.params(FX);
    let names: Vec<_> = params.iter().map(|p| (p.id, p.name.as_str(), p.group.as_str(), p.stepped)).collect();
    assert_eq!(names, [(P_GAIN, "Gain", "Level", false), (P_MODE, "Mode", "", true), (P_DELAY, "Delay", "", true), (P_NUDGE, "Nudge", "", false)]);
    assert_eq!((params[0].min, params[0].max, params[0].default), (0.0, 2.0, 1.0));
    assert!(params[0].automatable && !params[0].hidden && !params[0].read_only);

    assert!(b.run(FX, 0.5, 600).iter().all(|x| *x == 0.5));
    assert_eq!(BEATS.load(Ordering::Relaxed), clap_sys::fixedpoint::CLAP_BEATTIME_FACTOR / 2, "half a beat into the song");

    b.host.set_param(FX, P_GAIN, 0.5);
    b.sync();
    assert!(b.run(FX, 0.5, 600).iter().all(|x| *x == 0.25));
    assert_eq!(b.host.values(FX, vec![P_GAIN, 999, P_MODE]), vec![Some((0.5, "50.0 %".into())), None, Some((0.0, "Main".into()))]);
    assert_eq!(b.host.text(FX, P_DELAY, 64.0).as_deref(), Some("64 frames"));
    assert_eq!(b.host.parse(FX, P_GAIN, " 150 % ".into()), Some(1.5));
    assert_eq!(b.host.parse(FX, P_GAIN, "loud".into()), None);

    // The second input is the sidechain.
    b.host.set_param(FX, P_MODE, 1.0);
    b.sync();
    assert!(b.run(FX, 0.9, 300).iter().all(|x| *x == 0.125));
    b.close();
}

#[test]
fn the_plugins_own_moves_are_reported() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add(FX, GAIN);
    b.ready(FX);
    b.events.lock().unwrap().clear();
    b.host.set_param(FX, P_NUDGE, 1.25);
    b.sync();
    b.run(FX, 0.5, 256);
    until("the report", || b.events.lock().unwrap().contains(&(FX, EventKind::Dirty)));
    let got: Vec<_> = b.events.lock().unwrap().iter().map(|e| e.1).collect();
    let want = [EventKind::GestureBegin(P_GAIN), EventKind::Value(P_GAIN, 1.25), EventKind::GestureEnd(P_GAIN), EventKind::Dirty];
    assert_eq!(got, want);
    b.close();

    // Also while no engine runs.
    let b = Bench::new(None);
    b.add(FX, GAIN);
    assert_eq!(b.status(FX), Status::Ready);
    b.events.lock().unwrap().clear();
    b.host.set_param(FX, P_NUDGE, 0.75);
    until("the report", || b.events.lock().unwrap().contains(&(FX, EventKind::Value(P_GAIN, 0.75))));
    assert_eq!(b.host.values(FX, vec![P_GAIN])[0].as_ref().unwrap().0, 0.75);
    b.close();
}

#[test]
fn settings_survive_undo_copies_and_files() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    let first = b.add(FX, GAIN);
    b.ready(FX);
    b.host.set_param(FX, P_GAIN, 0.25);
    b.sync();
    b.run(FX, 1.0, 10);
    let states = b.host.states();
    assert_eq!(states.len(), 1);
    assert_eq!(states[0].0, FX);

    // Deleted and brought back.
    b.host.release(FX, first);
    b.sync();
    b.shelf.lock().unwrap().clear();
    assert!(b.view(FX).is_none());
    b.add(FX, GAIN);
    b.ready(FX);
    assert_eq!(b.run(FX, 1.0, 10)[9], 0.25, "undo finds the settings");

    // A copy in another slot.
    let other = PluginKey::effect(8);
    b.host.copy_state(FX, other);
    b.add(other, GAIN);
    b.ready(other);
    assert_eq!(b.run(other, 1.0, 10)[9], 0.25);

    // A different plugin at the same key does not get them.
    let tone = PluginKey::effect(9);
    b.host.copy_state(FX, tone);
    b.add(tone, TONE);
    b.ready(tone);
    assert_eq!(b.status(tone), Status::Ready);
    assert_eq!(b.host.values(tone, vec![P_LEVEL])[0].as_ref().unwrap().0, 0.5);

    // From a project file.
    let loaded = PluginKey::effect(10);
    b.host.offer_state(loaded, plugin(GAIN), states[0].1.clone());
    b.add(loaded, GAIN);
    b.ready(loaded);
    assert_eq!(b.run(loaded, 1.0, 10)[9], 0.25);

    // Settings that make no sense to the plugin.
    let broken = PluginKey::effect(11);
    b.host.offer_state(broken, plugin(GAIN), vec![1, 2, 3]);
    b.add(broken, GAIN);
    assert!(matches!(b.status(broken), Status::Trouble(Trouble::Failed, _)));

    // Nothing is remembered for the next project.
    let fresh = PluginKey::effect(12);
    b.host.offer_state(fresh, plugin(GAIN), states[0].1.clone());
    b.host.forget();
    b.add(fresh, GAIN);
    b.ready(fresh);
    assert_eq!(b.run(fresh, 1.0, 10)[9], 1.0);
    b.close();
}

#[test]
fn a_plugin_that_will_not_start_says_why() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add(FX, REFUSE);
    assert!(matches!(b.status(FX), Status::Trouble(Trouble::Failed, _)));
    b.add(PluginKey::effect(2), "no.such.plugin");
    assert!(matches!(b.status(PluginKey::effect(2)), Status::Trouble(Trouble::Failed, _)));

    // Not here; then it is found somewhere else.
    let key = PluginKey::effect(3);
    let moved = PluginRef { path: "Z:/nowhere/x.clap".into(), ..plugin(GAIN) };
    let state = [0.5f64, 0.0, 0.0, 0.0].iter().flat_map(|v| v.to_le_bytes()).collect();
    b.host.offer_state(key, moved.clone(), state);
    b.add_ref(key, moved);
    assert!(matches!(b.status(key), Status::Trouble(Trouble::Missing, _)));
    b.host.set_known(vec![], vec![plugin(GAIN)]);
    b.ready(key);
    b.sync();
    assert_eq!(b.status(key), Status::Ready);
    assert_eq!(b.run(key, 1.0, 4)[3], 0.5, "with the settings of the project");

    // Blocked, until the user says otherwise.
    b.host.set_known(vec![plugin(TONE)], vec![]);
    let key = PluginKey::effect(4);
    b.add(key, TONE);
    assert!(matches!(b.status(key), Status::Trouble(Trouble::Blocked, _)));
    b.host.set_known(vec![], vec![]);
    b.ready(key);
    b.sync();
    assert_eq!(b.status(key), Status::Ready);
    b.close();
}

#[test]
fn the_guard_names_the_plugin_that_took_the_app_down() {
    let _a = alone();
    let dir = std::env::temp_dir().join(format!("mm6_guard_{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let b = Bench::new(Some(SR));
    assert_eq!(b.host.configure(dir.clone()), None);
    b.add(FX, GAIN);
    b.ready(FX);
    b.sync();
    assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 0, "no note is left when all went well");
    b.close();
    std::fs::write(dir.join("plugin-starting"), "clap\nC:/x y/a.clap\nsome.id\n").unwrap();
    let b = Bench::new(None);
    assert_eq!(b.host.configure(dir.clone()), Some(PluginRef { format: Format::Clap, path: "C:/x y/a.clap".into(), id: "some.id".into() }));
    assert_eq!(b.host.configure(dir.clone()), None, "told once");
    b.close();
    std::fs::remove_dir_all(&dir).ok();
}

#[test]
fn a_new_latency_restarts_the_plugin() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add(FX, GAIN);
    b.ready(FX);
    b.host.set_param(FX, P_DELAY, 100.0);
    b.sync();
    b.run(FX, 1.0, 10);
    until("the new latency", || b.view(FX).unwrap().latency == 100);
    b.ready(FX);
    let y = b.run(FX, 1.0, 300);
    assert_eq!(y.iter().position(|x| *x != 0.0), Some(100));

    // Another rate: the same instance starts again.
    b.host.set_rate(None);
    b.sync();
    b.shelf.lock().unwrap().clear();
    b.host.set_rate(Some(44_100));
    b.ready(FX);
    assert_eq!(b.with(FX, |r| (r.sample_rate, r.latency)), (44_100, 100));
    b.close();
}

#[test]
fn notes_arrive_on_their_frames_in_both_dialects() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    for (k, id) in [(CH, TONE), (PluginKey::channel(4), MIDI)] {
        b.add(k, id);
        b.ready(k);
        b.with(k, |rt| {
            let side = [0.0f32; BLOCK];
            let c = fx::test_util::ctx(&side, &side, false);
            // The end of an older note at the same frame comes first.
            rt.push_note(NoteEvent { frame: 40, kind: NoteKind::On, key: 60, velocity: 1.0 });
            rt.push_note(NoteEvent { frame: 40, kind: NoteKind::Off, key: 60, velocity: 0.0 });
            rt.push_note(NoteEvent { frame: 20, kind: NoteKind::On, key: 64, velocity: 1.0 });
            rt.push_note(NoteEvent { frame: 100, kind: NoteKind::Off, key: 64, velocity: 0.0 });
            rt.render(BLOCK, &c);
            let at = [19, 20, 39, 40, 99, 100, 255].map(|i: usize| rt.left[i]);
            assert_eq!(at, [0.0, 0.5, 0.5, 1.0, 1.0, 0.5, 0.5], "{id}");
            assert!(rt.awake());
            rt.push_note(NoteEvent { frame: 10, kind: NoteKind::AllOff, key: 0, velocity: 0.0 });
            rt.render(BLOCK, &c);
            assert_eq!([rt.left[9], rt.left[10]], [0.5, 0.0]);
            rt.render(BLOCK, &c);
            assert!(!rt.awake(), "silent instruments sleep");
        });
    }
    b.close();
}

#[cfg(windows)]
#[test]
fn the_window_follows_the_plugin_and_the_plugin_the_window() {
    let _a = alone();
    let b = Bench::new(None);
    let s = b.add(FX, GAIN);
    b.host.open_gui(FX, "Test Gain — Insert 1".into(), 0, true, false).unwrap();
    assert!(b.view(FX).unwrap().gui_open);
    // A second time brings the same one forward.
    b.host.open_gui(FX, "Again".into(), 0, true, false).unwrap();
    let size = || b.host.ask(|h| h.window_size(FX)).flatten().unwrap();
    assert_eq!(size(), (320, 180), "room for exactly the plugin's view");
    b.host.ask(|h| h.drag_window(FX, 517, 300));
    assert_eq!(size(), (517, 300));
    assert_eq!(tp::VIEW.load(Ordering::Relaxed), 510 << 32 | 300, "the width goes in steps of ten");
    b.host.ask(|h| h.press_close(FX));
    until("it closes", || !b.view(FX).unwrap().gui_open);
    // Open while the plugin goes away.
    b.host.open_gui(FX, "Test".into(), 0, false, false).unwrap();
    b.host.release(FX, s);
    b.sync();
    assert!(b.host.open_gui(FX, "Test".into(), 0, false, false).is_err());
    b.close();
}

// ---- VST3 and VST2 ------------------------------------------------------------

#[test]
fn a_vst3_effect_is_described_played_and_turned() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add_ref(FX, new_plugin(v3::GAIN));
    b.ready(FX);
    let v = b.view(FX).unwrap();
    assert_eq!((v.name.as_str(), &v.status, v.latency, v.has_gui), ("New Gain", &Status::Ready, 0, cfg!(windows)));
    let params = b.host.params(FX);
    let facts: Vec<_> = params.iter().map(|p| (p.id, p.name.as_str(), p.group.as_str(), p.max, p.default, p.stepped)).collect();
    assert_eq!(facts, [(v3::P_GAIN, "Gain", "Level", 1.0, 0.5, false), (v3::P_MODE, "Mode", "", 2.0, 0.0, true), (v3::P_DELAY, "Delay", "", 4.0, 0.0, true)]);

    assert!(b.run(FX, 0.5, 600).iter().all(|x| *x == 0.5));
    assert_eq!(f64::from_bits(v3::BEATS.load(Ordering::Relaxed)), 0.5, "half a beat into the song");
    b.host.set_param(FX, v3::P_GAIN, 0.25);
    b.sync();
    assert!(b.run(FX, 0.5, 600).iter().all(|x| *x == 0.25));
    // The controller heard of it, too, and writes it its own way.
    until("the controller follows", || b.host.values(FX, vec![v3::P_GAIN])[0] == Some((0.25, "50.0 %".into())));
    assert_eq!(b.host.parse(FX, v3::P_GAIN, "150 %".into()), Some(0.75));
    assert_eq!(b.host.parse(FX, v3::P_GAIN, "loud".into()), None);
    assert_eq!(b.host.text(FX, v3::P_MODE, 1.0).as_deref(), Some("Side"));

    // The second input plays.
    b.host.set_param(FX, v3::P_MODE, 1.0);
    b.sync();
    assert_eq!(b.run(FX, 0.5, 600)[599], 0.125);
    b.close();
}

#[test]
fn a_vst3_plugin_starts_again_for_a_new_latency() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add_ref(FX, new_plugin(v3::GAIN));
    b.ready(FX);
    b.host.set_param(FX, v3::P_DELAY, 2.0);
    b.sync();
    b.run(FX, 1.0, 10);
    until("the new latency", || b.view(FX).unwrap().latency == 2000);
    b.ready(FX);
    assert_eq!(v3::HEARD.load(Ordering::SeqCst), 2000, "its two halves talk to each other");
    assert_eq!(b.run(FX, 1.0, 2600).iter().position(|x| *x != 0.0), Some(2000));
    b.close();
}

#[test]
fn vst3_settings_survive_files_and_silence() {
    let _a = alone();
    // Without an engine nothing runs, and what is set must still be saved.
    let b = Bench::new(None);
    let first = b.add_ref(FX, new_plugin(v3::GAIN));
    b.host.set_param(FX, v3::P_GAIN, 0.125);
    let state = b.host.states().remove(0).1;
    assert_eq!(&state[..4], b"VST3");
    b.host.release(FX, first);
    b.host.forget();
    b.host.set_rate(Some(SR));

    let loaded = PluginKey::effect(10);
    b.host.offer_state(loaded, new_plugin(v3::GAIN), state);
    b.add_ref(loaded, new_plugin(v3::GAIN));
    b.ready(loaded);
    assert_eq!(b.run(loaded, 1.0, 10)[9], 0.25);
    assert_eq!(b.host.values(loaded, vec![v3::P_GAIN])[0].as_ref().unwrap().0, 0.125, "both halves know");

    // What another program wrote may be nonsense; the plugin still plays.
    let odd = PluginKey::effect(11);
    b.host.offer_state(odd, new_plugin(v3::GAIN), vec![1, 2, 3]);
    b.add_ref(odd, new_plugin(v3::GAIN));
    b.ready(odd);
    assert_eq!(b.run(odd, 1.0, 10)[9], 1.0);
    b.close();
}

#[cfg(windows)]
#[test]
fn the_window_of_a_vst3_plugin_turns_and_grows() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add_ref(FX, new_plugin(v3::GAIN));
    b.ready(FX);
    b.host.open_gui(FX, "New Gain".into(), 0, true, false).unwrap();
    let size = || b.host.ask(|h| h.window_size(FX)).flatten().unwrap();
    assert_eq!(size(), (300, 150));
    b.host.ask(|_| v3::press(b'a'));
    let want = [EventKind::GestureBegin(v3::P_GAIN), EventKind::Value(v3::P_GAIN, 0.125), EventKind::GestureEnd(v3::P_GAIN)];
    until("the move is reported", || {
        let all: Vec<_> = b.events.lock().unwrap().iter().map(|e| e.1).filter(|k| want.contains(k)).collect();
        all == want
    });
    assert_eq!(b.run(FX, 1.0, 10)[9], 0.25, "and heard");

    b.host.ask(|_| v3::press(b'b'));
    assert_eq!(v3::VIEW.load(Ordering::SeqCst), 400 << 32 | 200, "told at once");
    until("the window follows", || size() == (400, 200));
    b.host.ask(|h| h.drag_window(FX, 517, 300));
    assert_eq!(v3::VIEW.load(Ordering::SeqCst), 510 << 32 | 300, "in steps of ten");
    b.host.close_gui(FX);
    b.sync();
    assert_eq!(v3::VIEW.load(Ordering::SeqCst), 0);
    b.close();
}

#[test]
fn a_vst2_effect_is_described_played_and_turned() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add_ref(FX, old_plugin(v2::GAIN));
    b.ready(FX);
    let v = b.view(FX).unwrap();
    assert_eq!((v.name.as_str(), &v.status, v.latency, v.has_gui), ("Old Gain", &Status::Ready, 0, cfg!(windows)));
    let names: Vec<_> = b.host.params(FX).into_iter().map(|p| (p.id, p.name)).collect();
    assert_eq!(names, [(0, "Gain".into()), (1, "Delay".into()), (2, "Nudge".into())]);

    // The sidechain of the bench is 0.25 and is added here.
    assert!(b.run(FX, 0.5, 600).iter().all(|x| *x == 0.75));
    assert_eq!(f64::from_bits(v2::BEATS.load(Ordering::Relaxed)), 0.5);
    b.host.set_param(FX, 0, 0.25);
    b.sync();
    assert_eq!(b.run(FX, 0.5, 600)[599], 0.375);
    assert_eq!(b.host.values(FX, vec![0, 99]), vec![Some((0.25, "25 %".into())), None]);
    assert_eq!(b.host.parse(FX, 0, "75 %".into()), Some(0.75));
    assert_eq!(b.host.values(FX, vec![0])[0].as_ref().unwrap().0, 0.25, "asking changes nothing");
    b.sync();
    assert!(!b.events.lock().unwrap().iter().any(|e| matches!(e.1, EventKind::Value(..))), "our own changes do not echo");

    // It moves its gain by itself.
    b.host.set_param(FX, 2, 1.0);
    b.sync();
    b.run(FX, 0.5, 10);
    let want = [EventKind::GestureBegin(0), EventKind::Value(0, 0.25), EventKind::GestureEnd(0)];
    until("its own move", || {
        let all: Vec<_> = b.events.lock().unwrap().iter().map(|e| e.1).filter(|k| want.contains(k)).collect();
        all == want
    });

    b.host.set_param(FX, 1, 0.5);
    b.sync();
    b.run(FX, 0.0, 10);
    until("the new latency", || b.view(FX).unwrap().latency == 2000);
    b.ready(FX);
    assert_eq!(b.run(FX, 1.0, 2600).iter().position(|x| *x != 0.0), Some(2000));
    b.close();
}

#[test]
fn vst2_settings_survive_files_of_both_kinds() {
    let _a = alone();
    let b = Bench::new(None);
    let keys = [(FX, v2::GAIN, b"FBCh"), (CH, v2::TONE, b"FxCk")];
    let mut states = Vec::new();
    for (key, id, kind) in keys {
        let serial = b.add_ref(key, old_plugin(id));
        b.host.set_param(key, 0, 0.125);
        let state = b.host.states().into_iter().find(|s| s.0 == key).unwrap().1;
        assert_eq!(&state[8..12], kind);
        states.push((key, id, state));
        b.host.release(key, serial);
    }
    b.host.forget();
    b.host.set_rate(Some(SR));
    for (key, id, state) in states {
        b.host.offer_state(key, old_plugin(id), state);
        b.add_ref(key, old_plugin(id));
        b.ready(key);
        assert_eq!(b.host.values(key, vec![0])[0].as_ref().unwrap().0, 0.125);
    }
    b.close();
}

#[cfg(windows)]
#[test]
fn a_vst2_plugin_shows_its_window() {
    let _a = alone();
    let b = Bench::new(None);
    b.add_ref(FX, old_plugin(v2::GAIN));
    b.host.open_gui(FX, "Old Gain".into(), 0, true, false).unwrap();
    assert_eq!(b.host.ask(|h| h.window_size(FX)).flatten(), Some((260, 120)));
    assert_ne!(v2::VIEW.load(Ordering::SeqCst), 0);
    b.host.close_gui(FX);
    b.sync();
    assert_eq!(v2::VIEW.load(Ordering::SeqCst), 0);
    b.add_ref(CH, old_plugin(v2::TONE));
    assert!(b.host.open_gui(CH, "Old Tone".into(), 0, true, false).is_err(), "it has none");
    b.close();
}

#[test]
fn vst_instruments_hear_notes_on_their_frames() {
    let _a = alone();
    let b = Bench::new(Some(SR));
    for (k, p) in [(CH, new_plugin(v3::TONE)), (PluginKey::channel(4), old_plugin(v2::TONE))] {
        b.add_ref(k, p.clone());
        b.ready(k);
        b.with(k, |rt| {
            let side = [0.0f32; BLOCK];
            let c = fx::test_util::ctx(&side, &side, false);
            rt.push_note(NoteEvent { frame: 40, kind: NoteKind::On, key: 60, velocity: 1.0 });
            rt.push_note(NoteEvent { frame: 40, kind: NoteKind::Off, key: 60, velocity: 0.0 });
            rt.push_note(NoteEvent { frame: 20, kind: NoteKind::On, key: 64, velocity: 1.0 });
            rt.push_note(NoteEvent { frame: 100, kind: NoteKind::Off, key: 64, velocity: 0.0 });
            rt.render(BLOCK, &c);
            let at = [19, 20, 39, 40, 99, 100, 255].map(|i: usize| rt.left[i]);
            assert_eq!(at, [0.0, 0.5, 0.5, 1.0, 1.0, 0.5, 0.5], "{p:?}");
            rt.push_note(NoteEvent { frame: 10, kind: NoteKind::AllOff, key: 0, velocity: 0.0 });
            rt.render(BLOCK, &c);
            assert_eq!([rt.left[9], rt.left[10]], [0.5, 0.0]);

            // Stopped in the middle of a note it does not hang.
            rt.push_note(NoteEvent { frame: 0, kind: NoteKind::On, key: 70, velocity: 1.0 });
            rt.render(BLOCK, &c);
            rt.reset();
            rt.render(BLOCK, &c);
            assert_eq!(rt.left[255], 0.0);
            // A note it holds keeps it awake; after a while of silence it sleeps.
            for _ in 0..SR as usize * 3 / BLOCK {
                rt.render(BLOCK, &c);
            }
            assert!(!rt.awake());
        });
    }
    b.close();
}

#[test]
fn scanning_reads_every_format() {
    let found = scanner().scan("test:vst3").unwrap();
    let facts: Vec<_> = found.iter().map(|p| (p.id.as_str(), p.name.as_str(), p.version.as_str(), p.instrument, p.effect)).collect();
    assert_eq!(facts, [(v3::GAIN, "New Gain", "2.1.0", false, true), (v3::TONE, "New Tone", "2.1.0", true, false)]);
    assert_eq!(found[0].features, ["Fx", "Dynamics"]);
    let found = scanner().scan("test:vst2").unwrap();
    let facts: Vec<_> = found.iter().map(|p| (p.id.as_str(), p.name.as_str(), p.vendor.as_str())).collect();
    assert_eq!(facts, [("4D364761", "Old Gain", "6arshid"), ("4D36546F", "Old Tone", "6arshid")], "all that a shell holds");
}

// ---- inside the engine --------------------------------------------------------

struct Desk {
    host: Arc<PluginHost>,
    ctl: Arc<Mutex<Controller>>,
    engine: Option<Engine>,
}

struct ToController(Weak<Mutex<Controller>>);

impl Station for ToController {
    fn place(&self, key: PluginKey, runtime: Box<PluginRuntime>) -> bool {
        self.0.upgrade().is_some_and(|c| c.lock().unwrap().place_plugin(key, runtime))
    }

    fn recall(&self, key: PluginKey, serial: u64) {
        if let Some(c) = self.0.upgrade() {
            c.lock().unwrap().recall_plugin(key, serial);
        }
    }
}

fn slot(id: u32, plugin_id: &str) -> Option<SlotWant> {
    Some(SlotWant { id, kind: fx::PLUGIN, enabled: true, mix: 1.0, params: vec![], plugin: Some(plugin(plugin_id)) })
}

fn inserts() -> Vec<InsertWant> {
    let mut w: Vec<InsertWant> = (0..NUM_INSERTS).map(|_| InsertWant::default()).collect();
    for x in w.iter_mut().skip(1) {
        x.routes = vec![Route { to: 0, level: 1.0, sidechain: false }];
    }
    w
}

/// Two channels with a click at the start of the pattern, into inserts 1
/// and 2.
fn clicks() -> Song {
    let click = Arc::new(Sample { id: "c".into(), name: "c".into(), sample_rate: SR, channels: vec![vec![0.5; 400]] });
    let mut s = Song::default();
    for i in 1..=2 {
        let p = ChannelParams { insert: i, attack: 0.0, ..Default::default() };
        s.channels.push(Channel::sampler(i, p, Some(click.clone())));
    }
    let note = || vec![Note::new(0, 240, 60, 1.0)];
    s.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![note(), note()] }];
    s.normalize();
    s
}

fn onset(y: &[f32]) -> Option<usize> {
    y.iter().position(|x| x.abs() > 1e-6)
}

impl Desk {
    fn new() -> Self {
        let mut c = Controller::new();
        c.transport.tempo = 120.0;
        let ctl = Arc::new(Mutex::new(c));
        let host = Arc::new(PluginHost::start(Box::new(ToController(Arc::downgrade(&ctl)))));
        ctl.lock().unwrap().host_plugins(host.clone());
        Self { host, ctl, engine: None }
    }

    fn start(&mut self, sr: u32) {
        self.engine = Some(self.c().attach(sr));
    }

    fn c(&self) -> MutexGuard<'static, Controller> {
        let g = self.ctl.lock().unwrap();
        // SAFETY: only for the borrow checker: no guard outlives a
        // statement here, and the controller outlives them all.
        unsafe { std::mem::transmute(g) }
    }

    fn run(&mut self, frames: usize) -> Vec<f32> {
        let mut out = vec![0.0; frames * 2];
        self.engine.as_mut().unwrap().process(&mut out, 2);
        self.c().drain_garbage();
        out.into_iter().step_by(2).collect()
    }

    /// Lets the engine take commands until `f` holds.
    fn settle(&mut self, what: &str, f: impl Fn(&Engine) -> bool) {
        until(what, || {
            self.run(16);
            f(self.engine.as_ref().unwrap())
        });
    }

    fn has_effect(e: &Engine, b: usize, id: u32) -> bool {
        (0..10).any(|s| e.mixer().unit(b, s).is_some_and(|u| u.id == id && u.kind == fx::PLUGIN))
    }

    fn has_instrument(e: &Engine, i: usize) -> bool {
        matches!(&e.song().channels[i].instrument, Instrument::Plugin(p) if p.runtime.is_some())
    }

    /// Stops and lets everything fall silent.
    fn hush(&mut self) {
        self.c().stop();
        self.run(8192);
    }

    fn value(&self, key: PluginKey, id: u32) -> f64 {
        self.host.values(key, vec![id])[0].as_ref().unwrap().0
    }

    fn close(mut self) {
        self.c().sync_mixer(&inserts());
        self.c().replace_song(Song::default());
        if self.engine.is_some() {
            self.run(16);
        }
        self.engine = None;
        self.c().stop_device();
        self.host.ask(|_| ());
        self.host.ask(|_| ());
    }
}

#[test]
fn effects_play_in_their_slots_and_everything_stays_in_step() {
    let _a = alone();
    let mut d = Desk::new();
    d.c().replace_song(clicks());
    d.start(SR);
    let mut w = inserts();
    w[1].slots[3] = slot(70, GAIN);
    d.c().sync_mixer(&w);
    d.settle("the plugin", |e| Desk::has_effect(e, 1, 70));
    let key = PluginKey::effect(70);
    let peak = |y: &[f32]| y.iter().fold(0.0f32, |m, x| m.max(x.abs()));

    // Insert 1 silent: what insert 2 alone sounds like.
    d.host.set_param(key, P_GAIN, 0.0);
    d.host.ask(|_| ());
    d.c().play();
    let one = peak(&d.run(300));
    d.hush();

    // It now lags by 1000 frames; insert 2 has to wait for it.
    d.host.set_param(key, P_GAIN, 1.0);
    d.host.set_param(key, P_DELAY, 1000.0);
    d.settle("the mixer waits", |e| e.mixer().latency() == 1000 && Desk::has_effect(e, 1, 70));
    d.hush();
    d.c().play();
    let y = d.run(1300);
    assert_eq!(onset(&y), Some(1000), "nothing before the latency");
    assert!(one > 0.1 && (peak(&y) - 2.0 * one).abs() < 0.02, "both clicks at once: {} and {one}", peak(&y));
    d.hush();

    // Bypassed it lags just the same.
    w[1].slots[3].as_mut().unwrap().enabled = false;
    d.c().sync_mixer(&w);
    d.hush();
    d.c().play();
    assert_eq!(onset(&d.run(1300)), Some(1000));
    d.hush();

    // Moved to another insert it goes on; removed, the mixer waits no more.
    w[2].slots[0] = w[1].slots[3].take();
    d.c().sync_mixer(&w);
    d.settle("the move", |e| Desk::has_effect(e, 2, 70) && !Desk::has_effect(e, 1, 70));
    until("the new place", || d.host.views().len() == 1);
    w[2].slots[0] = None;
    d.c().sync_mixer(&w);
    d.settle("no latency", |e| e.mixer().latency() == 0);
    until("it is gone", || d.host.views().is_empty());
    d.close();
}

#[test]
fn instruments_play_notes_and_survive_a_new_engine() {
    let _a = alone();
    let mut d = Desk::new();
    let song = |notes: Vec<Note>| {
        let mut s = Song::default();
        let instrument = Instrument::Plugin(Box::new(PluginInstrument::new(plugin(TONE))));
        s.channels.push(Channel { id: 5, params: ChannelParams::default(), sample: None, instrument });
        s.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![notes] }];
        s.normalize();
        s
    };
    // Frames 6000 – 12000 at 120 BPM.
    d.c().replace_song(song(vec![Note::new(240, 240, 60, 1.0)]));
    d.start(SR);
    d.settle("the instrument", |e| Desk::has_instrument(e, 0));
    d.c().play();
    let y = d.run(13_000);
    assert_eq!(onset(&y), Some(6000), "to the frame");
    assert_eq!(y.iter().rposition(|x| x.abs() > 1e-6), Some(11_999));

    // An edit keeps the instance (and its sound).
    let views = d.host.views();
    d.c().replace_song(song(vec![Note::new(0, 960, 60, 1.0)]));
    d.run(64);
    assert!(Desk::has_instrument(d.engine.as_ref().unwrap(), 0));
    assert_eq!(d.host.views(), views);

    // The user plays; stopping ends every note.
    d.c().stop();
    d.run(512);
    d.c().note_on(5, 72, 0.5);
    assert!(d.run(600)[599] > 0.01);
    d.c().note_off(5, 72);
    assert!(d.run(600)[599].abs() < 1e-6);

    // A device at another rate.
    d.engine = None;
    d.c().stop_device();
    d.start(44_100);
    d.settle("it returns", |e| Desk::has_instrument(e, 0));
    d.c().note_on(5, 60, 1.0);
    assert!(d.run(600)[599] > 0.01);

    // Another kind of instrument in the channel.
    d.c().replace_song(clicks());
    d.run(64);
    until("it is gone", || d.host.views().is_empty());
    d.close();
}

/// Projects number their effects and channels alike.
#[test]
fn another_project_gets_plugins_of_its_own() {
    let _a = alone();
    let mut d = Desk::new();
    let mut song = clicks();
    song.channels[1].instrument = Instrument::Plugin(Box::new(PluginInstrument::new(plugin(TONE))));
    d.c().replace_song(song.clone());
    d.start(SR);
    let mut w = inserts();
    w[1].slots[0] = slot(70, GAIN);
    d.c().sync_mixer(&w);
    let there = |e: &Engine| Desk::has_effect(e, 1, 70) && Desk::has_instrument(e, 1);
    d.settle("the first project", there);
    let (fx, ch) = (PluginKey::effect(70), PluginKey::channel(2));
    d.host.set_param(fx, P_GAIN, 0.25);
    d.host.set_param(ch, P_LEVEL, 0.125);
    d.host.ask(|_| ());
    d.run(512);
    assert_eq!((d.value(fx, P_GAIN), d.value(ch, P_LEVEL)), (0.25, 0.125));

    // The same numbers and the same plugins, but another project.
    let mine = d.host.states().into_iter().find(|(k, _)| *k == ch).unwrap().1;
    d.c().renew_plugins();
    d.host.offer_state(ch, plugin(TONE), mine);
    d.c().sync_mixer(&w);
    d.c().replace_song(song);
    until("the new ones", || {
        d.run(16);
        let v = d.host.views();
        v.len() == 2 && v.iter().all(|v| v.status == Status::Ready) && there(d.engine.as_ref().unwrap())
    });
    assert_eq!(d.value(fx, P_GAIN), 1.0, "nothing of the project before");
    assert_eq!(d.value(ch, P_LEVEL), 0.125, "what its own file says");
    d.close();
}

#[test]
fn automation_turns_plugin_parameters() {
    use crate::automation::{parse_target, AutoPoint, Curve, Lane, MapCurve, Target, ValueMap};
    let _a = alone();
    let mut d = Desk::new();
    let mut song = clicks();
    let lane = |name: &str, target: Target, max: f64| {
        let map = ValueMap { curve: MapCurve::Linear, min: 0.0, max, step: 0.0, table: vec![] };
        let flat = vec![AutoPoint { tick: 0.0, value: 0.25, curve: Curve::from_u8(0) }];
        Lane::new(name.into(), target, map, vec![(0.0, 4.0 * 3840.0, flat)]).unwrap()
    };
    song.channels[1].instrument = Instrument::Plugin(Box::new(PluginInstrument::new(plugin(TONE))));
    let gain = parse_target(&format!("fxp:70:{P_GAIN}"), &song.channels).unwrap();
    let level = parse_target(&format!("chp:2:{P_LEVEL}"), &song.channels).unwrap();
    assert!(parse_target("chp:1:55", &song.channels).is_none(), "channel 1 is a sampler");
    song.arrangement.lanes = vec![lane("a", gain, 2.0), lane("b", level, 1.0)];
    song.normalize();
    d.c().transport.song_mode = true;
    d.c().replace_song(song);
    d.start(SR);
    let mut w = inserts();
    w[1].slots[0] = slot(70, GAIN);
    d.c().sync_mixer(&w);
    d.settle("the plugins", |e| Desk::has_effect(e, 1, 70) && Desk::has_instrument(e, 1));
    d.c().play();
    d.run(1024);
    assert_eq!(d.value(PluginKey::effect(70), P_GAIN), 0.5);
    assert_eq!(d.value(PluginKey::channel(2), P_LEVEL), 0.25);
    d.close();
}

#[test]
fn an_export_has_plugins_of_its_own_and_starts_on_time() {
    let _a = alone();
    let d = Desk::new();
    d.c().replace_song(clicks());
    let mut w = inserts();
    w[1].slots[0] = slot(70, GAIN);
    w[2].slots[0] = slot(71, REFUSE);
    d.c().sync_mixer(&w);
    let key = PluginKey::effect(70);
    d.host.set_param(key, P_GAIN, 0.5);
    d.host.set_param(key, P_DELAY, 777.0);
    d.host.ask(|_| ());
    let dir = std::env::temp_dir().join(format!("mm6_plug_export_{}", std::process::id()));
    let source = {
        let c = d.c();
        Source { song: c.song.clone(), mixer: c.mixer.clone(), tempo: 120.0, numerator: 4, denominator: 4, plugins: Some(d.host.clone()) }
    };
    let job = Job {
        sample_rate: SR,
        song_mode: false,
        start: 0.0,
        end: 0.0,
        loops: 1,
        tail: false,
        normalize: false,
        formats: vec![export::Format::Wav32f],
        mp3_kbps: 320,
        ffmpeg: None,
        mix: Some(dir.join("mix")),
        stems: vec![(1, dir.join("one")), (2, dir.join("two"))],
        title: String::new(),
    };
    let report = export::run(&job, source, &Control::default()).unwrap();
    assert_eq!(report.skipped, ["mm6.test.refuse"]);
    let read = |n: &str| {
        let mut r = hound::WavReader::open(dir.join(format!("{n}.wav"))).unwrap();
        r.samples::<f32>().step_by(2).map(|x| x.unwrap()).collect::<Vec<f32>>()
    };
    let (mix, one, two) = (read("mix"), read("one"), read("two"));
    std::fs::remove_dir_all(&dir).ok();
    assert_eq!((mix.len(), one.len(), two.len()), (96_000, 96_000, 96_000));
    assert_eq!((onset(&mix), onset(&one), onset(&two)), (Some(0), Some(0), Some(0)));
    assert!((one[200] - 0.5 * two[200]).abs() < 1e-3, "the settings came along: {} {}", one[200], two[200]);
    assert!((mix[200] - one[200] - two[200]).abs() < 1e-3);
    // The project's own plugin was not touched.
    assert_eq!(d.value(key, P_GAIN), 0.5);
    d.close();
}

/// Ember is the one effect of ours that lags.
#[test]
fn our_own_lagging_effect_is_made_up_for_too() {
    let _a = alone();
    let mut d = Desk::new();
    let mut w = inserts();
    w[4].slots[0] = Some(SlotWant { id: 1, kind: kind::EMBER, enabled: true, mix: 1.0, params: vec![], plugin: None });
    d.c().sync_mixer(&w);
    d.start(SR);
    d.run(16);
    let lag = d.engine.as_ref().unwrap().mixer().latency();
    assert!(lag > 0);
    assert_eq!(lag, fx::latency(kind::EMBER));
    d.close();
}

// ---- from a file, in another process ----------------------------------------------

/// The file `examples/<name>.rs` becomes, if it was built.
fn real_file(name: &str) -> Option<std::path::PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let name = if cfg!(windows) { format!("{name}.dll") } else { format!("lib{name}.so") };
    exe.ancestors().map(|d| d.join("examples").join(&name)).find(|p| p.is_file())
}

/// Not a test: what [`scanner`] starts this program again for.
#[test]
#[ignore = "started by the scan tests"]
fn scan_child() {
    let args: Vec<String> = std::env::args().collect();
    if let [.., path, answer] = &args[..] {
        if answer.ends_with(".txt") {
            super::scan::run_child(path, std::path::Path::new(answer)).unwrap();
        }
    }
}

fn scanner() -> Scanner {
    Scanner {
        program: std::env::current_exe().unwrap(),
        args: ["--ignored", "--exact", "plugins::tests::scan_child"].map(String::from).to_vec(),
        limit: Duration::from_secs(60),
    }
}

#[test]
fn scanning_survives_plugins_that_crash_or_hang() {
    let found = scanner().scan("test:").unwrap();
    let ids: Vec<_> = found.iter().map(|p| p.id.as_str()).collect();
    assert_eq!(ids, [GAIN, TONE, MIDI, REFUSE]);
    assert!(found[0].effect && !found[0].instrument && found[1].instrument && !found[1].effect);
    assert_eq!((found[0].vendor.as_str(), found[0].version.as_str()), ("6arshid", "1.0"));
    assert_eq!(found[0].features, ["audio-effect", "stereo"]);

    assert!(scanner().scan("test:crash").is_err());
    let hasty = Scanner { limit: Duration::from_secs(2), ..scanner() };
    let t = Instant::now();
    assert!(hasty.scan("test:hang").is_err());
    assert!(t.elapsed() < Duration::from_secs(20));
    let nothing = std::env::temp_dir().join(format!("mm6_not_a_plugin_{}.clap", std::process::id()));
    std::fs::write(&nothing, b"text").unwrap();
    assert!(scanner().scan(&nothing.to_string_lossy()).is_err());
    std::fs::remove_file(&nothing).ok();
}

#[cfg(windows)]
#[test]
fn a_real_file_is_scanned_and_played() {
    let Some(file) = real_file("mm6_test_clap") else {
        eprintln!("skipped: build it with `cargo build --example mm6_test_clap`");
        return;
    };
    let path = file.to_string_lossy().into_owned();
    assert_eq!(scanner().scan(&path).unwrap().len(), 4);
    let _a = alone();
    let b = Bench::new(Some(SR));
    b.add_ref(FX, PluginRef { format: Format::Clap, path, id: GAIN.into() });
    b.ready(FX);
    b.host.set_param(FX, P_GAIN, 0.5);
    b.sync();
    assert_eq!(b.run(FX, 1.0, 10)[9], 0.5);
    b.close();
}

/// VST3 as a single file and as a bundle, VST2 as the `.dll` it always is.
#[cfg(windows)]
#[test]
fn real_vst_files_are_found_scanned_and_played() {
    let (Some(new), Some(old)) = (real_file("mm6_test_vst3"), real_file("mm6_test_vst2")) else {
        eprintln!("skipped: build them with `cargo build --examples`");
        return;
    };
    let dir = std::env::temp_dir().join(format!("mm6_vst_{}", std::process::id()));
    let inside = dir.join("Bundle.vst3").join("Contents").join("x86_64-win");
    std::fs::create_dir_all(&inside).unwrap();
    std::fs::copy(&new, inside.join("Bundle.vst3")).unwrap();
    std::fs::copy(&new, dir.join("Single.vst3")).unwrap();
    std::fs::copy(&old, dir.join("Old.dll")).unwrap();
    let found = super::scan::find(std::slice::from_ref(&dir));
    let kinds: Vec<_> = found.iter().map(|f| f.format).collect();
    assert_eq!(kinds, [Format::Vst3, Format::Vst2, Format::Vst3], "{found:?}");
    let _a = alone();
    let b = Bench::new(Some(SR));
    for (i, f) in found.iter().enumerate() {
        let inner = scanner().scan(&f.path).unwrap();
        assert_eq!(inner.len(), 2, "{}", f.path);
        let key = PluginKey::effect(20 + i as u32);
        b.add_ref(key, PluginRef { format: f.format, path: f.path.clone(), id: inner[0].id.clone() });
        b.ready(key);
        let y = b.run(key, 0.5, 10)[9];
        assert_eq!(y, if f.format == Format::Vst2 { 0.75 } else { 0.5 });
    }
    b.close();
    // Loaded libraries stay; whatever can be removed is.
    std::fs::remove_dir_all(&dir).ok();
}
