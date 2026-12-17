//! Automation lanes. The playlist's automation clips of one target form a
//! lane; while the song plays the engine evaluates every lane once per
//! block and sets the target parameter.
//!
//! Points hold knob positions (0..1). A lane's [`ValueMap`] turns them into
//! parameter values exactly like the UI's knob does, so a curve sounds the
//! way it looks. The UI evaluates lanes with the same rules (see
//! `lib/model/automation.dart`):
//! - inside clips: the clip that starts last among those under the tick
//!   (equal starts: the later one in the list);
//! - between clips: the value at the end of the clip that ended last;
//! - before the first clip: the value at its start.

use std::f64::consts::PI;

use crate::instruments::{Env, Instrument, OrbitParams, TrioParams, KIT_PADS};
use crate::song::{Channel, ChannelParams, InsertParams, NUM_INSERTS};

/// Shape of the segment from a point to the next one.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Curve {
    Linear,
    /// Holds the point's value until the next point.
    Step,
    /// Cosine ease in and out.
    Smooth,
}

impl Curve {
    pub fn from_u8(v: u8) -> Self {
        match v {
            1 => Curve::Step,
            2 => Curve::Smooth,
            _ => Curve::Linear,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AutoPoint {
    /// Absolute timeline tick.
    pub tick: f64,
    /// Knob position 0..1.
    pub value: f64,
    pub curve: Curve,
}

/// One automation clip: active over `[start, end)`. Its points (absolute
/// ticks, sorted) may reach outside the clip when its edges were trimmed.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LaneClip {
    pub start: f64,
    pub end: f64,
    /// Range in `Lane::points`.
    pub first: usize,
    pub count: usize,
}

/// How a knob position becomes a parameter value.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MapCurve {
    Linear,
    /// `min · (max / min)^t` (min > 0).
    Log,
    Square,
    Cube,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ValueMap {
    pub curve: MapCurve,
    pub min: f64,
    pub max: f64,
    /// Rounding step (0 = continuous).
    pub step: f64,
    /// When not empty, the rounded value indexes this table (choices whose
    /// engine values are not their positions, such as FM ratios).
    pub table: Vec<f32>,
}

impl ValueMap {
    pub fn linear(min: f64, max: f64) -> Self {
        Self { curve: MapCurve::Linear, min, max, step: 0.0, table: Vec::new() }
    }

    /// Parameter value at knob position `n`.
    pub fn apply(&self, n: f64) -> f32 {
        let t = if n.is_finite() { n.clamp(0.0, 1.0) } else { 0.0 };
        let (lo, hi) = (self.min, self.max);
        let mut v = match self.curve {
            MapCurve::Log if lo > 0.0 && hi > 0.0 => lo * (hi / lo).powf(t),
            MapCurve::Square => lo + (hi - lo) * t * t,
            MapCurve::Cube => lo + (hi - lo) * t * t * t,
            _ => lo + (hi - lo) * t,
        };
        v = v.clamp(lo.min(hi), lo.max(hi));
        if self.step > 0.0 {
            v = (v / self.step).round() * self.step;
        }
        if !self.table.is_empty() {
            let i = (v.round().max(0.0) as usize).min(self.table.len() - 1);
            return self.table[i];
        }
        v as f32
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ChannelField {
    Volume,
    Pan,
    Pitch,
    Attack,
    Decay,
    Sustain,
    Release,
    Cutoff,
    Resonance,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EnvField {
    Attack,
    Decay,
    Sustain,
    Release,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrioField {
    OscWave(usize),
    OscOctave(usize),
    OscSemi(usize),
    OscFine(usize),
    OscLevel(usize),
    OscPw(usize),
    Unison,
    Detune,
    Spread,
    Filter,
    Cutoff,
    Resonance,
    EnvAmount,
    KeyTrack,
    FilterEnv(EnvField),
    AmpEnv(EnvField),
    LfoWave(usize),
    LfoRate(usize),
    LfoAmount(usize),
    LfoTarget(usize),
    Glide,
    Gain,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OrbitField {
    Algorithm,
    Feedback,
    Glide,
    Gain,
    OpRatio(usize),
    OpDetune(usize),
    OpLevel(usize),
    OpEnv(usize, EnvField),
    OpVelocity(usize),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PadField {
    Tune,
    Decay,
    Level,
    Pan,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InsertField {
    Volume,
    Pan,
    Width,
}

/// What a lane changes. Channels are resolved to indices when the song
/// is built; effects by their stable id (they can move between slots).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Target {
    Channel { index: usize, field: ChannelField },
    Trio { index: usize, field: TrioField },
    Orbit { index: usize, field: OrbitField },
    Pad { index: usize, pad: usize, field: PadField },
    Insert { insert: usize, field: InsertField },
    Send { from: usize, to: usize },
    FxParam { id: u32, param: usize },
    FxMix { id: u32 },
    /// A parameter of a plugin, by the plugin's own id for it.
    FxPlugin { id: u32, param: u32 },
    ChannelPlugin { index: usize, param: u32 },
    Swing,
    Tempo,
}

fn env_field(s: &str) -> Option<EnvField> {
    Some(match s {
        "A" | "a" => EnvField::Attack,
        "D" | "d" => EnvField::Decay,
        "S" | "s" => EnvField::Sustain,
        "R" | "r" => EnvField::Release,
        _ => return None,
    })
}

/// "o2.level" → (2, "level") for prefix "o".
fn numbered<'a>(id: &'a str, prefix: &str) -> Option<(usize, &'a str)> {
    let rest = id.strip_prefix(prefix)?;
    let (n, field) = rest.split_once('.')?;
    let n: usize = n.parse().ok()?;
    Some((n.checked_sub(1)?, field))
}

fn trio_field(id: &str) -> Option<TrioField> {
    if let Some((o, f)) = numbered(id, "o") {
        if o >= 3 {
            return None;
        }
        return Some(match f {
            "wave" => TrioField::OscWave(o),
            "oct" => TrioField::OscOctave(o),
            "semi" => TrioField::OscSemi(o),
            "fine" => TrioField::OscFine(o),
            "level" => TrioField::OscLevel(o),
            "pw" => TrioField::OscPw(o),
            _ => return None,
        });
    }
    if let Some((l, f)) = numbered(id, "l") {
        if l >= 2 {
            return None;
        }
        return Some(match f {
            "wave" => TrioField::LfoWave(l),
            "rate" => TrioField::LfoRate(l),
            "amount" => TrioField::LfoAmount(l),
            "target" => TrioField::LfoTarget(l),
            _ => return None,
        });
    }
    Some(match id {
        "unison" => TrioField::Unison,
        "detune" => TrioField::Detune,
        "spread" => TrioField::Spread,
        "filter" => TrioField::Filter,
        "cutoff" => TrioField::Cutoff,
        "res" => TrioField::Resonance,
        "envAmt" => TrioField::EnvAmount,
        "keyTrack" => TrioField::KeyTrack,
        "glide" => TrioField::Glide,
        "gain" => TrioField::Gain,
        _ => {
            let (env, f) = id.split_at(1.min(id.len()));
            let f = env_field(f)?;
            match env {
                "f" => TrioField::FilterEnv(f),
                "a" => TrioField::AmpEnv(f),
                _ => return None,
            }
        }
    })
}

fn orbit_field(id: &str) -> Option<OrbitField> {
    if let Some((o, f)) = numbered(id, "op") {
        if o >= 4 {
            return None;
        }
        return Some(match f {
            "ratio" => OrbitField::OpRatio(o),
            "detune" => OrbitField::OpDetune(o),
            "level" => OrbitField::OpLevel(o),
            "vel" => OrbitField::OpVelocity(o),
            other => OrbitField::OpEnv(o, env_field(other)?),
        });
    }
    Some(match id {
        "alg" => OrbitField::Algorithm,
        "fb" => OrbitField::Feedback,
        "glide" => OrbitField::Glide,
        "gain" => OrbitField::Gain,
        _ => return None,
    })
}

/// Resolves a target key of the project (`ch:<id>:vol`, `syn:<id>:cutoff`,
/// `pad:<id>:<pad>:tune`, `ins:<n>:pan`, `send:<from>:<to>`,
/// `fx:<id>:<param>`, `fxmix:<id>`, `swing`, `tempo`;
/// plugins: `fxp:<effect>:<param>`, `chp:<channel>:<param>`). None when the key
/// is malformed or names something the song does not have.
pub fn parse_target(key: &str, channels: &[Channel]) -> Option<Target> {
    let parts: Vec<&str> = key.split(':').collect();
    let channel = |s: &str| -> Option<usize> {
        let id: u32 = s.parse().ok()?;
        channels.iter().position(|c| c.id == id)
    };
    Some(match parts.as_slice() {
        ["swing"] => Target::Swing,
        ["tempo"] => Target::Tempo,
        ["ch", id, f] => Target::Channel {
            index: channel(id)?,
            field: match *f {
                "vol" => ChannelField::Volume,
                "pan" => ChannelField::Pan,
                "pitch" => ChannelField::Pitch,
                "attack" => ChannelField::Attack,
                "decay" => ChannelField::Decay,
                "sustain" => ChannelField::Sustain,
                "release" => ChannelField::Release,
                "cutoff" => ChannelField::Cutoff,
                "res" => ChannelField::Resonance,
                _ => return None,
            },
        },
        ["syn", id, p] => {
            let index = channel(id)?;
            match channels[index].instrument {
                Instrument::Trio(_) => Target::Trio { index, field: trio_field(p)? },
                Instrument::Orbit(_) => Target::Orbit { index, field: orbit_field(p)? },
                _ => return None,
            }
        }
        ["pad", id, pad, f] => {
            let index = channel(id)?;
            if !matches!(channels[index].instrument, Instrument::Kit(_)) {
                return None;
            }
            Target::Pad {
                index,
                pad: index_in(pad, KIT_PADS)?,
                field: match *f {
                    "tune" => PadField::Tune,
                    "decay" => PadField::Decay,
                    "level" => PadField::Level,
                    "pan" => PadField::Pan,
                    _ => return None,
                },
            }
        }
        ["ins", n, f] => Target::Insert {
            insert: index_in(n, NUM_INSERTS)?,
            field: match *f {
                "vol" => InsertField::Volume,
                "pan" => InsertField::Pan,
                "width" => InsertField::Width,
                _ => return None,
            },
        },
        ["send", from, to] => Target::Send { from: index_in(from, NUM_INSERTS)?, to: index_in(to, NUM_INSERTS)? },
        ["fx", id, p] => Target::FxParam { id: id.parse().ok()?, param: index_in(p, crate::fx::MAX_PARAMS)? },
        ["fxp", id, p] => Target::FxPlugin { id: id.parse().ok()?, param: p.parse().ok()? },
        ["chp", id, p] => {
            let index = channel(id)?;
            if !matches!(channels[index].instrument, Instrument::Plugin(_)) {
                return None;
            }
            Target::ChannelPlugin { index, param: p.parse().ok()? }
        }
        ["fxmix", id] => Target::FxMix { id: id.parse().ok()? },
        _ => return None,
    })
}

fn index_in(s: &str, below: usize) -> Option<usize> {
    s.parse::<usize>().ok().filter(|v| *v < below)
}

fn set_env(e: &mut Env, f: EnvField, v: f32) {
    match f {
        EnvField::Attack => e.attack = v.clamp(0.0, 20.0),
        EnvField::Decay => e.decay = v.clamp(0.0, 20.0),
        EnvField::Sustain => e.sustain = v.clamp(0.0, 1.0),
        EnvField::Release => e.release = v.clamp(0.0, 20.0),
    }
}

/// Applies a value with the same limits the full sync uses.
pub fn set_channel(p: &mut ChannelParams, f: ChannelField, v: f32) {
    match f {
        ChannelField::Volume => p.volume = v.clamp(0.0, 1.0),
        ChannelField::Pan => p.pan = v.clamp(-1.0, 1.0),
        ChannelField::Pitch => p.pitch = v.clamp(-48.0, 48.0),
        ChannelField::Attack => p.attack = v.clamp(0.0, 10.0),
        ChannelField::Decay => p.decay = v.clamp(0.0, 10.0),
        ChannelField::Sustain => p.sustain = v.clamp(0.0, 1.0),
        ChannelField::Release => p.release = v.clamp(0.0, 10.0),
        ChannelField::Cutoff => p.cutoff = v.clamp(20.0, 20_000.0),
        ChannelField::Resonance => p.resonance = v.clamp(0.0, 1.0),
    }
}

pub fn set_trio(p: &mut TrioParams, f: TrioField, v: f32) {
    let byte = |v: f32, hi: u8| v.round().clamp(0.0, hi as f32) as u8;
    match f {
        TrioField::OscWave(o) => p.osc[o].wave = byte(v, 4),
        TrioField::OscOctave(o) => p.osc[o].octave = v.round().clamp(-4.0, 4.0) as i8,
        TrioField::OscSemi(o) => p.osc[o].semi = v.round().clamp(-12.0, 12.0) as i8,
        TrioField::OscFine(o) => p.osc[o].fine = v.clamp(-100.0, 100.0),
        TrioField::OscLevel(o) => p.osc[o].level = v.clamp(0.0, 1.0),
        TrioField::OscPw(o) => p.osc[o].pw = v.clamp(0.05, 0.95),
        TrioField::Unison => p.unison = v.round().clamp(1.0, 8.0) as u8,
        TrioField::Detune => p.detune = v.clamp(0.0, 1.0),
        TrioField::Spread => p.spread = v.clamp(0.0, 1.0),
        TrioField::Filter => p.filter = byte(v, 4),
        TrioField::Cutoff => p.cutoff = v.clamp(20.0, 20_000.0),
        TrioField::Resonance => p.resonance = v.clamp(0.0, 1.0),
        TrioField::EnvAmount => p.env_amount = v.clamp(-1.0, 1.0),
        TrioField::KeyTrack => p.key_track = v.clamp(0.0, 1.0),
        TrioField::FilterEnv(e) => set_env(&mut p.filter_env, e, v),
        TrioField::AmpEnv(e) => set_env(&mut p.amp_env, e, v),
        TrioField::LfoWave(l) => p.lfo[l].wave = byte(v, 5),
        TrioField::LfoRate(l) => p.lfo[l].rate = v.clamp(0.01, 40.0),
        TrioField::LfoAmount(l) => p.lfo[l].amount = v.clamp(0.0, 1.0),
        TrioField::LfoTarget(l) => p.lfo[l].target = byte(v, 4),
        TrioField::Glide => p.glide = v.clamp(0.0, 5.0),
        TrioField::Gain => p.gain = v.clamp(0.0, 1.0),
    }
}

pub fn set_orbit(p: &mut OrbitParams, f: OrbitField, v: f32) {
    match f {
        OrbitField::Algorithm => p.algorithm = v.round().clamp(0.0, 7.0) as u8,
        OrbitField::Feedback => p.feedback = v.clamp(0.0, 1.0),
        OrbitField::Glide => p.glide = v.clamp(0.0, 5.0),
        OrbitField::Gain => p.gain = v.clamp(0.0, 1.0),
        OrbitField::OpRatio(o) => p.ops[o].ratio = v.clamp(0.125, 32.0),
        OrbitField::OpDetune(o) => p.ops[o].detune = v.clamp(-100.0, 100.0),
        OrbitField::OpLevel(o) => p.ops[o].level = v.clamp(0.0, 1.0),
        OrbitField::OpEnv(o, e) => set_env(&mut p.ops[o].env, e, v),
        OrbitField::OpVelocity(o) => p.ops[o].velocity = v.clamp(0.0, 1.0),
    }
}

pub fn set_insert(p: &mut InsertParams, f: InsertField, v: f32) {
    match f {
        InsertField::Volume => p.volume = v.clamp(0.0, 1.0),
        InsertField::Pan => p.pan = v.clamp(-1.0, 1.0),
        InsertField::Width => p.width = v.clamp(0.0, 2.0),
    }
}

/// The automation clips of one target.
#[derive(Clone, Debug)]
pub struct Lane {
    /// The project's target key (the controller finds lanes by it).
    pub key: String,
    pub target: Target,
    pub map: ValueMap,
    /// Sorted by start; equal starts keep the project's order.
    pub clips: Vec<LaneClip>,
    pub points: Vec<AutoPoint>,
    /// Longest clip: bounds the search for clips under a tick.
    max_len: f64,
    /// For each clip, the index of the clip with the latest end among it
    /// and the ones before it.
    last_end: Vec<usize>,
    // Audio-thread state.
    /// The user holds the control (or records it): the lane waits.
    pub touched: bool,
    /// Last value applied and the engine generation it was applied in.
    pub applied: f32,
    pub applied_gen: u64,
    /// Slot the automated effect was last found in.
    pub fx_slot: Option<(usize, usize)>,
}

impl Lane {
    /// Builds a lane from (start, end, points) per clip, in the project's
    /// clip order. Points are sorted; clips without points or length are
    /// dropped. None when no clip is left.
    pub fn new(key: String, target: Target, map: ValueMap, clips: Vec<(f64, f64, Vec<AutoPoint>)>) -> Option<Self> {
        let mut list: Vec<(f64, f64, Vec<AutoPoint>)> = clips
            .into_iter()
            .filter(|(s, e, p)| s.is_finite() && e.is_finite() && e > s && !p.is_empty())
            .collect();
        if list.is_empty() {
            return None;
        }
        // Stable: equal starts keep their order (the later one wins).
        list.sort_by(|a, b| a.0.total_cmp(&b.0));
        let mut out = Vec::with_capacity(list.len());
        let mut points = Vec::new();
        for (start, end, mut pts) in list {
            pts.retain(|p| p.tick.is_finite() && p.value.is_finite());
            if pts.is_empty() {
                continue;
            }
            pts.sort_by(|a, b| a.tick.total_cmp(&b.tick));
            for p in pts.iter_mut() {
                p.value = p.value.clamp(0.0, 1.0);
            }
            out.push(LaneClip { start, end, first: points.len(), count: pts.len() });
            points.extend(pts);
        }
        if out.is_empty() {
            return None;
        }
        let max_len = out.iter().map(|c| c.end - c.start).fold(0.0, f64::max);
        let mut last_end = Vec::with_capacity(out.len());
        let mut best = 0usize;
        for (i, c) in out.iter().enumerate() {
            if c.end >= out[best].end {
                best = i;
            }
            last_end.push(best);
        }
        Some(Self {
            key,
            target,
            map,
            clips: out,
            points,
            max_len,
            last_end,
            touched: false,
            applied: f32::NAN,
            applied_gen: 0,
            fx_slot: None,
        })
    }

    /// Value of clip `c`'s curve at tick `t`.
    pub fn curve_at(&self, c: &LaneClip, t: f64) -> f64 {
        let pts = &self.points[c.first..c.first + c.count];
        let first = pts[0];
        let last = pts[pts.len() - 1];
        if t < first.tick {
            return first.value;
        }
        if t >= last.tick {
            return last.value;
        }
        // pts[i].tick <= t < pts[i + 1].tick
        let i = pts.partition_point(|p| p.tick <= t) - 1;
        let (a, b) = (pts[i], pts[i + 1]);
        let f = (t - a.tick) / (b.tick - a.tick);
        match a.curve {
            Curve::Linear => a.value + (b.value - a.value) * f,
            Curve::Step => a.value,
            Curve::Smooth => a.value + (b.value - a.value) * (1.0 - (PI * f).cos()) * 0.5,
        }
    }

    /// Knob position at tick `t`.
    pub fn value_at(&self, t: f64) -> f64 {
        let clips = &self.clips;
        let below = clips.partition_point(|c| c.start <= t);
        for i in (0..below).rev() {
            let c = &clips[i];
            if c.start < t - self.max_len {
                break;
            }
            if t < c.end {
                return self.curve_at(c, t);
            }
        }
        if below > 0 {
            let c = &clips[self.last_end[below - 1]];
            return self.curve_at(c, c.end);
        }
        // Before the first clip: the start of the clip that wins there.
        let first = clips[0].start;
        let j = clips.partition_point(|c| c.start <= first) - 1;
        self.curve_at(&clips[j], clips[j].start)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::instruments::KitParams;

    fn pt(tick: f64, value: f64, curve: Curve) -> AutoPoint {
        AutoPoint { tick, value, curve }
    }

    fn lane(clips: Vec<(f64, f64, Vec<AutoPoint>)>) -> Lane {
        Lane::new("t".into(), Target::Swing, ValueMap::linear(0.0, 1.0), clips).unwrap()
    }

    fn close(a: f64, b: f64) -> bool {
        (a - b).abs() < 1e-9
    }

    #[test]
    fn curves_interpolate_by_shape() {
        let l = lane(vec![(0.0, 400.0, vec![pt(0.0, 0.0, Curve::Linear), pt(100.0, 1.0, Curve::Step), pt(200.0, 0.0, Curve::Smooth), pt(300.0, 1.0, Curve::Linear)])]);
        assert!(close(l.value_at(50.0), 0.5));
        assert!(close(l.value_at(150.0), 1.0), "step holds");
        assert!(close(l.value_at(200.0), 0.0), "step lands on the next point");
        assert!(close(l.value_at(250.0), 0.5), "smooth is symmetric");
        assert!(l.value_at(225.0) < 0.25, "smooth eases in");
        assert!(close(l.value_at(350.0), 1.0), "after the last point");
    }

    #[test]
    fn equal_ticks_jump() {
        let l = lane(vec![(0.0, 200.0, vec![pt(0.0, 0.2, Curve::Linear), pt(100.0, 0.2, Curve::Linear), pt(100.0, 0.9, Curve::Linear), pt(200.0, 0.9, Curve::Linear)])]);
        assert!(close(l.value_at(99.999), 0.2));
        assert!(close(l.value_at(100.0), 0.9));
        // A jump on the first tick: the later point holds from that tick.
        let l = lane(vec![(0.0, 200.0, vec![pt(50.0, 0.1, Curve::Linear), pt(50.0, 0.7, Curve::Linear), pt(150.0, 0.7, Curve::Linear)])]);
        assert!(close(l.value_at(49.0), 0.1));
        assert!(close(l.value_at(50.0), 0.7));
    }

    #[test]
    fn later_start_wins_and_gaps_hold() {
        let flat = |v| vec![pt(0.0, v, Curve::Linear)];
        // A [0, 1000) = 0.1, B [400, 600) = 0.5, C [2000, 3000) = 0.9.
        let l = lane(vec![(2000.0, 3000.0, flat(0.9)), (0.0, 1000.0, flat(0.1)), (400.0, 600.0, flat(0.5))]);
        assert!(close(l.value_at(-50.0), 0.1), "before the first clip: its start");
        assert!(close(l.value_at(300.0), 0.1));
        assert!(close(l.value_at(500.0), 0.5), "the later start wins");
        assert!(close(l.value_at(700.0), 0.1), "back to the longer clip");
        assert!(close(l.value_at(1500.0), 0.1), "gap: the clip that ended last");
        assert!(close(l.value_at(2500.0), 0.9));
        assert!(close(l.value_at(9000.0), 0.9));
    }

    #[test]
    fn equal_starts_take_the_later_clip() {
        let l = lane(vec![(0.0, 100.0, vec![pt(0.0, 0.3, Curve::Linear)]), (0.0, 50.0, vec![pt(0.0, 0.7, Curve::Linear)])]);
        assert!(close(l.value_at(-1.0), 0.7));
        assert!(close(l.value_at(10.0), 0.7));
        assert!(close(l.value_at(70.0), 0.3));
    }

    #[test]
    fn gap_holds_the_value_at_the_clip_end() {
        // Points run past the (trimmed) clip end: hold where it was cut.
        let l = lane(vec![(0.0, 100.0, vec![pt(0.0, 0.0, Curve::Linear), pt(200.0, 1.0, Curve::Linear)])]);
        assert!(close(l.value_at(150.0), 0.5));
    }

    #[test]
    fn empty_clips_are_dropped() {
        assert!(Lane::new("t".into(), Target::Swing, ValueMap::linear(0.0, 1.0), vec![(0.0, 100.0, vec![])]).is_none());
        assert!(Lane::new("t".into(), Target::Swing, ValueMap::linear(0.0, 1.0), vec![(50.0, 50.0, vec![pt(0.0, 1.0, Curve::Linear)])]).is_none());
    }

    #[test]
    fn value_maps_match_the_knobs() {
        let lin = ValueMap::linear(-24.0, 24.0);
        assert_eq!(lin.apply(0.5), 0.0);
        let log = ValueMap { curve: MapCurve::Log, ..ValueMap::linear(20.0, 20_000.0) };
        assert!((log.apply(0.5) - 632.455).abs() < 0.01);
        let cube = ValueMap { curve: MapCurve::Cube, ..ValueMap::linear(0.0, 5.0) };
        assert!((cube.apply(0.5) - 0.625).abs() < 1e-6);
        let sq = ValueMap { curve: MapCurve::Square, ..ValueMap::linear(0.0, 100.0) };
        assert!((sq.apply(0.5) - 25.0).abs() < 1e-4);
        let stepped = ValueMap { step: 1.0, ..ValueMap::linear(0.0, 4.0) };
        assert_eq!(stepped.apply(0.6), 2.0);
        let table = ValueMap { step: 1.0, table: vec![0.0, 1.0, 2.0, 3.0, 5.0], ..ValueMap::linear(0.0, 4.0) };
        assert_eq!(table.apply(1.0), 5.0);
        assert_eq!(lin.apply(f64::NAN), -24.0);
        assert_eq!(lin.apply(7.0), 24.0);
    }

    fn channels() -> Vec<Channel> {
        vec![
            Channel::sampler(7, ChannelParams::default(), None),
            Channel { id: 8, params: ChannelParams::default(), sample: None, instrument: Instrument::Trio(TrioParams::default()) },
            Channel { id: 9, params: ChannelParams::default(), sample: None, instrument: Instrument::Orbit(OrbitParams::default()) },
            Channel { id: 10, params: ChannelParams::default(), sample: None, instrument: Instrument::Kit(Box::default()) },
        ]
    }

    #[test]
    fn target_keys_resolve() {
        let ch = channels();
        let p = |k: &str| parse_target(k, &ch);
        assert_eq!(p("ch:7:vol"), Some(Target::Channel { index: 0, field: ChannelField::Volume }));
        assert_eq!(p("ch:7:cutoff"), Some(Target::Channel { index: 0, field: ChannelField::Cutoff }));
        assert_eq!(p("syn:8:cutoff"), Some(Target::Trio { index: 1, field: TrioField::Cutoff }));
        assert_eq!(p("syn:8:o3.pw"), Some(Target::Trio { index: 1, field: TrioField::OscPw(2) }));
        assert_eq!(p("syn:8:fS"), Some(Target::Trio { index: 1, field: TrioField::FilterEnv(EnvField::Sustain) }));
        assert_eq!(p("syn:8:aR"), Some(Target::Trio { index: 1, field: TrioField::AmpEnv(EnvField::Release) }));
        assert_eq!(p("syn:8:l2.rate"), Some(Target::Trio { index: 1, field: TrioField::LfoRate(1) }));
        assert_eq!(p("syn:9:op4.d"), Some(Target::Orbit { index: 2, field: OrbitField::OpEnv(3, EnvField::Decay) }));
        assert_eq!(p("syn:9:op1.ratio"), Some(Target::Orbit { index: 2, field: OrbitField::OpRatio(0) }));
        assert_eq!(p("syn:9:gain"), Some(Target::Orbit { index: 2, field: OrbitField::Gain }));
        assert_eq!(p("pad:10:15:tune"), Some(Target::Pad { index: 3, pad: 15, field: PadField::Tune }));
        assert_eq!(p("ins:32:width"), Some(Target::Insert { insert: 32, field: InsertField::Width }));
        assert_eq!(p("send:3:0"), Some(Target::Send { from: 3, to: 0 }));
        assert_eq!(p("fx:44:2"), Some(Target::FxParam { id: 44, param: 2 }));
        assert_eq!(p("fxmix:44"), Some(Target::FxMix { id: 44 }));
        assert_eq!(p("swing"), Some(Target::Swing));
        assert_eq!(p("tempo"), Some(Target::Tempo));
        // Wrong instrument, unknown channel, out of range, malformed.
        for bad in ["syn:7:cutoff", "syn:9:cutoff", "syn:8:o4.level", "syn:8:op1.ratio", "pad:8:0:tune", "pad:10:16:tune", "ch:99:vol", "ins:33:vol", "send:1", "ch:7:mute", "", "fx:x:1", "syn:8:x"] {
            assert_eq!(p(bad), None, "{bad}");
        }
    }

    #[test]
    fn setters_clamp_like_the_sync() {
        let mut t = TrioParams::default();
        set_trio(&mut t, TrioField::OscWave(1), 9.0);
        assert_eq!(t.osc[1].wave, 4);
        set_trio(&mut t, TrioField::LfoWave(0), 5.0);
        assert_eq!(t.lfo[0].wave, 5);
        set_trio(&mut t, TrioField::Cutoff, 1.0);
        assert_eq!(t.cutoff, 20.0);
        let mut o = OrbitParams::default();
        set_orbit(&mut o, OrbitField::OpRatio(2), 3.5);
        assert_eq!(o.ops[2].ratio, 3.5);
        let mut c = ChannelParams::default();
        set_channel(&mut c, ChannelField::Pan, -3.0);
        assert_eq!(c.pan, -1.0);
        let mut i = InsertParams::default();
        set_insert(&mut i, InsertField::Width, 5.0);
        assert_eq!(i.width, 2.0);
        let _ = KitParams::default();
    }
}
