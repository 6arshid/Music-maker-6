//! The mixer: 32 insert tracks and the master, each with ten effect
//! slots, polarity, stereo width, pan, fader, mute and solo; routing from
//! any insert to the master or to other inserts with send levels, and
//! sidechain sends that feed an insert's detector without adding audio.
//!
//! Runs on the audio thread. The routing (a DAG, processed feeders first)
//! is built on the control thread; effect units arrive ready-made through
//! the command queue and leave through the garbage queue.

use crate::dsp::smooth::Smoothed;
use crate::dsp::{pan_gains, sanitize, volume_to_gain};
use crate::engine::BLOCK;
use crate::fx::{FxContext, FxUnit, FX_SLOTS};
use crate::song::{InsertParams, NUM_INSERTS};
use crate::telemetry::Telemetry;

/// Consecutive silent blocks after which an insert with silent input
/// sleeps (its effects' tails have died away).
const IDLE_BLOCKS: u32 = 32;
/// Output below this counts as silence for sleeping.
const IDLE_LEVEL: f32 = 1e-6;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Route {
    pub to: u8,
    pub level: f32,
    /// Feeds the target's sidechain input instead of its audio.
    pub sidechain: bool,
}

/// Validated routing: no cycles, no routes from the master or to itself.
#[derive(Clone, Debug)]
pub struct Routing {
    /// Inserts 1..NUM_INSERTS, every insert after all inserts feeding it
    /// (audio or sidechain). The master is processed last.
    pub order: Vec<u8>,
    /// Whether [from] routes to [to] (at any level, even 0).
    pub connected: Vec<[bool; NUM_INSERTS]>,
    /// Send level [from][to].
    pub level: Vec<[f32; NUM_INSERTS]>,
    /// Whether [from][to] feeds the sidechain input.
    pub sidechain: Vec<[bool; NUM_INSERTS]>,
    pub has_sidechain: [bool; NUM_INSERTS],
}

impl Default for Routing {
    /// Every insert straight to the master at unity.
    fn default() -> Self {
        let mut raw = vec![Vec::new(); NUM_INSERTS];
        for routes in raw.iter_mut().skip(1) {
            routes.push(Route { to: 0, level: 1.0, sidechain: false });
        }
        Self::build(&raw)
    }
}

impl Routing {
    /// Builds a routing from raw per-insert route lists. Routes from the
    /// master, to the insert itself, to unknown inserts, duplicates and
    /// any route that would close a loop are dropped (earlier ones win).
    pub fn build(raw: &[Vec<Route>]) -> Self {
        let mut level = vec![[0.0f32; NUM_INSERTS]; NUM_INSERTS];
        let mut sidechain = vec![[false; NUM_INSERTS]; NUM_INSERTS];
        let mut edge = [[false; NUM_INSERTS]; NUM_INSERTS];
        let mut has_sidechain = [false; NUM_INSERTS];
        for (from, routes) in raw.iter().enumerate().take(NUM_INSERTS).skip(1) {
            for r in routes {
                let to = r.to as usize;
                if to >= NUM_INSERTS || to == from || edge[from][to] || !r.level.is_finite() {
                    continue;
                }
                if reaches(&edge, to, from) {
                    continue;
                }
                edge[from][to] = true;
                level[from][to] = r.level.clamp(0.0, 2.0);
                sidechain[from][to] = r.sidechain;
                if r.sidechain {
                    has_sidechain[to] = true;
                }
            }
        }
        // Kahn's algorithm over inserts 1.. (the master has no outputs).
        let mut indeg = [0usize; NUM_INSERTS];
        for row in edge.iter().skip(1) {
            for (d, _) in indeg.iter_mut().zip(row).skip(1).filter(|(_, e)| **e) {
                *d += 1;
            }
        }
        let mut order = Vec::with_capacity(NUM_INSERTS - 1);
        let mut ready: Vec<usize> = (1..NUM_INSERTS).filter(|b| indeg[*b] == 0).collect();
        while let Some(b) = ready.pop() {
            order.push(b as u8);
            for to in (1..NUM_INSERTS).rev() {
                if edge[b][to] {
                    indeg[to] -= 1;
                    if indeg[to] == 0 {
                        ready.push(to);
                    }
                }
            }
        }
        debug_assert_eq!(order.len(), NUM_INSERTS - 1);
        Self { order, connected: edge.to_vec(), level, sidechain, has_sidechain }
    }

    /// Outgoing routes of `from`, for the UI and tests.
    pub fn routes(&self, from: usize) -> Vec<Route> {
        (0..NUM_INSERTS)
            .filter(|to| self.connected[from][*to])
            .map(|to| Route { to: to as u8, level: self.level[from][to], sidechain: self.sidechain[from][to] })
            .collect()
    }
}

/// Whether `to` is reachable from `from` along `edge`.
fn reaches(edge: &[[bool; NUM_INSERTS]; NUM_INSERTS], from: usize, to: usize) -> bool {
    let mut seen = [false; NUM_INSERTS];
    let mut stack = [0usize; NUM_INSERTS];
    let mut top = 1;
    stack[0] = from;
    seen[from] = true;
    while top > 0 {
        top -= 1;
        let b = stack[top];
        if b == to {
            return true;
        }
        for (n, e) in edge[b].iter().enumerate() {
            if *e && !seen[n] {
                seen[n] = true;
                stack[top] = n;
                top += 1;
            }
        }
    }
    false
}

/// Everything a new engine's mixer starts with (built on the control
/// thread for the device's sample rate).
pub struct MixerInit {
    pub params: [InsertParams; NUM_INSERTS],
    pub routing: Box<Routing>,
    /// (insert, slot, unit).
    pub units: Vec<(usize, usize, Box<FxUnit>)>,
}

impl Default for MixerInit {
    fn default() -> Self {
        Self { params: [InsertParams::default(); NUM_INSERTS], routing: Box::default(), units: Vec::new() }
    }
}

/// Transport facts the effects need.
#[derive(Clone, Copy, Debug)]
pub struct MixTransport {
    pub tempo: f64,
    /// Song position at the start of the block.
    pub position: f64,
    pub playing: bool,
}

type Slots = [Option<Box<FxUnit>>; FX_SLOTS];

/// Export: copies of chosen inserts' outputs (after effects, fader, pan
/// and mute / solo: what each sends on), one block at a time.
struct StemTaps {
    on: [bool; NUM_INSERTS],
    l: Vec<[f32; BLOCK]>,
    r: Vec<[f32; BLOCK]>,
}

pub struct Mixer {
    sr: f32,
    params: [InsertParams; NUM_INSERTS],
    routing: Box<Routing>,
    slots: Vec<Slots>,
    /// Fader × pan.
    gain_l: Vec<Smoothed>,
    gain_r: Vec<Smoothed>,
    /// Mute / solo gate (sidechain sends ignore it).
    gate: Vec<Smoothed>,
    width: Vec<Smoothed>,
    polarity: Vec<Smoothed>,
    levels: Vec<[Smoothed; NUM_INSERTS]>,
    audible: [bool; NUM_INSERTS],
    sc_l: Vec<[f32; BLOCK]>,
    sc_r: Vec<[f32; BLOCK]>,
    work_l: [f32; BLOCK],
    work_r: [f32; BLOCK],
    dry: [[f32; BLOCK]; 2],
    idle: [u32; NUM_INSERTS],
    meter_peak: [[f32; 2]; NUM_INSERTS],
    meter_sq: [[f64; 2]; NUM_INSERTS],
    meter_frames: usize,
    taps: Option<Box<StemTaps>>,
}

impl Mixer {
    pub fn new(sr: f32, init: MixerInit) -> Self {
        let smooth = |v: f32| Smoothed::new(v, 0.01, sr);
        let mut m = Self {
            sr,
            params: init.params,
            routing: init.routing,
            slots: (0..NUM_INSERTS).map(|_| std::array::from_fn(|_| None)).collect(),
            gain_l: (0..NUM_INSERTS).map(|_| smooth(1.0)).collect(),
            gain_r: (0..NUM_INSERTS).map(|_| smooth(1.0)).collect(),
            gate: (0..NUM_INSERTS).map(|_| smooth(1.0)).collect(),
            width: (0..NUM_INSERTS).map(|_| smooth(1.0)).collect(),
            polarity: (0..NUM_INSERTS).map(|_| smooth(1.0)).collect(),
            levels: (0..NUM_INSERTS).map(|_| std::array::from_fn(|_| smooth(0.0))).collect(),
            audible: [true; NUM_INSERTS],
            sc_l: vec![[0.0; BLOCK]; NUM_INSERTS],
            sc_r: vec![[0.0; BLOCK]; NUM_INSERTS],
            work_l: [0.0; BLOCK],
            work_r: [0.0; BLOCK],
            dry: [[0.0; BLOCK]; 2],
            idle: [0; NUM_INSERTS],
            meter_peak: [[0.0; 2]; NUM_INSERTS],
            meter_sq: [[0.0; 2]; NUM_INSERTS],
            meter_frames: 0,
            taps: None,
        };
        for (b, s, unit) in init.units {
            if b < NUM_INSERTS && s < FX_SLOTS {
                m.slots[b][s] = Some(unit);
            }
        }
        m.update_audible();
        m.apply_targets(true);
        m
    }

    pub fn params(&self, b: usize) -> InsertParams {
        self.params[b]
    }

    pub fn routing(&self) -> &Routing {
        &self.routing
    }

    pub fn unit(&self, b: usize, s: usize) -> Option<&FxUnit> {
        self.slots.get(b)?.get(s)?.as_deref()
    }

    /// Recomputes every smoothed target (and snaps them when `snap`).
    fn apply_targets(&mut self, snap: bool) {
        for b in 0..NUM_INSERTS {
            let p = self.params[b];
            let g = volume_to_gain(p.volume);
            let (pl, pr) = pan_gains(p.pan);
            let gate = if p.mute || !self.audible[b] { 0.0 } else { 1.0 };
            let targets = [
                (&mut self.gain_l[b], g * pl),
                (&mut self.gain_r[b], g * pr),
                (&mut self.gate[b], gate),
                (&mut self.width[b], p.width.clamp(0.0, 2.0)),
                (&mut self.polarity[b], if p.invert { -1.0 } else { 1.0 }),
            ];
            for (s, v) in targets {
                if snap {
                    s.snap(v);
                } else {
                    s.set_target(v);
                }
            }
            for to in 0..NUM_INSERTS {
                let v = self.routing.level[b][to];
                if snap {
                    self.levels[b][to].snap(v);
                } else {
                    self.levels[b][to].set_target(v);
                }
            }
        }
    }

    /// Solo: a soloed insert, everything it feeds and everything feeding
    /// it stay audible; the master always is.
    fn update_audible(&mut self) {
        let any = self.params.iter().skip(1).any(|p| p.solo);
        if !any {
            self.audible = [true; NUM_INSERTS];
            return;
        }
        let mut down = [false; NUM_INSERTS];
        let mut up = [false; NUM_INSERTS];
        for b in 1..NUM_INSERTS {
            down[b] = self.params[b].solo;
            up[b] = down[b];
        }
        for _ in 0..NUM_INSERTS {
            let mut changed = false;
            for from in 1..NUM_INSERTS {
                for to in 0..NUM_INSERTS {
                    if !self.routing.connected[from][to] || self.routing.sidechain[from][to] {
                        continue;
                    }
                    if down[from] && !down[to] {
                        down[to] = true;
                        changed = true;
                    }
                    if up[to] && !up[from] {
                        up[from] = true;
                        changed = true;
                    }
                }
            }
            if !changed {
                break;
            }
        }
        for b in 0..NUM_INSERTS {
            self.audible[b] = b == 0 || down[b] || up[b];
        }
    }

    // ---- commands (audio thread) -----------------------------------------

    pub fn set_params(&mut self, b: usize, p: InsertParams) {
        if b < NUM_INSERTS {
            let solo_changed = self.params[b].solo != p.solo;
            self.params[b] = p;
            if solo_changed {
                self.update_audible();
            }
            self.apply_targets(false);
        }
    }

    /// Swaps the routing in; returns the old one for the garbage queue.
    pub fn set_routing(&mut self, routing: Box<Routing>) -> Box<Routing> {
        let old = std::mem::replace(&mut self.routing, routing);
        self.update_audible();
        self.apply_targets(false);
        old
    }

    pub fn set_route_level(&mut self, from: usize, to: usize, level: f32) {
        if from < NUM_INSERTS && to < NUM_INSERTS && self.routing.connected[from][to] {
            let v = if level.is_finite() { level.clamp(0.0, 2.0) } else { 0.0 };
            self.routing.level[from][to] = v;
            self.levels[from][to].set_target(v);
        }
    }

    /// Places `unit` in a slot; returns what was there.
    pub fn set_unit(&mut self, b: usize, s: usize, unit: Option<Box<FxUnit>>) -> Option<Box<FxUnit>> {
        if b < NUM_INSERTS && s < FX_SLOTS {
            self.idle[b] = 0;
            std::mem::replace(&mut self.slots[b][s], unit)
        } else {
            unit
        }
    }

    /// Reorders the slots of insert `b`: slot i receives old slot `perm[i]`.
    pub fn reorder(&mut self, b: usize, perm: [u8; FX_SLOTS]) {
        if b >= NUM_INSERTS {
            return;
        }
        let mut seen = [false; FX_SLOTS];
        for p in perm {
            if p as usize >= FX_SLOTS || seen[p as usize] {
                return;
            }
            seen[p as usize] = true;
        }
        let mut old: Slots = std::array::from_fn(|i| self.slots[b][i].take());
        for (i, p) in perm.iter().enumerate() {
            self.slots[b][i] = old[*p as usize].take();
        }
    }

    pub fn set_effect_param(&mut self, b: usize, s: usize, index: usize, value: f32) {
        if let Some(Some(u)) = self.slots.get_mut(b).and_then(|x| x.get_mut(s)) {
            u.set_param(index, value);
            self.idle[b] = 0;
        }
    }

    pub fn set_slot_state(&mut self, b: usize, s: usize, enabled: bool, mix: f32) {
        if let Some(Some(u)) = self.slots.get_mut(b).and_then(|x| x.get_mut(s)) {
            u.set_state(enabled, mix);
            self.idle[b] = 0;
        }
    }

    // ---- automation (audio thread) -----------------------------------------

    /// Insert and slot of the effect unit with `id`.
    pub fn find_unit(&self, id: u32) -> Option<(usize, usize)> {
        for (b, slots) in self.slots.iter().enumerate() {
            for (s, u) in slots.iter().enumerate() {
                if u.as_ref().is_some_and(|u| u.id == id) {
                    return Some((b, s));
                }
            }
        }
        None
    }

    /// Whether slot (b, s) holds the unit `id`.
    pub fn holds(&self, b: usize, s: usize, id: u32) -> bool {
        self.unit(b, s).is_some_and(|u| u.id == id)
    }

    /// Changes the slot's mix and keeps its bypass state.
    pub fn set_slot_mix(&mut self, b: usize, s: usize, mix: f32) {
        if let Some(Some(u)) = self.slots.get_mut(b).and_then(|x| x.get_mut(s)) {
            let enabled = u.enabled();
            u.set_state(enabled, mix);
            self.idle[b] = 0;
        }
    }

    /// Level, pan or width of one insert (mute, solo and polarity stay):
    /// only that insert's smoothed gains are retargeted.
    pub fn automate_insert(&mut self, b: usize, p: InsertParams) {
        if b >= NUM_INSERTS {
            return;
        }
        let cur = self.params[b];
        self.params[b] = InsertParams { mute: cur.mute, solo: cur.solo, invert: cur.invert, ..p };
        let g = volume_to_gain(self.params[b].volume);
        let (pl, pr) = pan_gains(self.params[b].pan);
        self.gain_l[b].set_target(g * pl);
        self.gain_r[b].set_target(g * pr);
        self.width[b].set_target(self.params[b].width.clamp(0.0, 2.0));
        self.idle[b] = 0;
    }

    // ---- processing ------------------------------------------------------

    /// Mixes the insert buses (filled by voices) down to the master in
    /// bus 0.
    pub fn process(&mut self, bus_l: &mut [[f32; BLOCK]], bus_r: &mut [[f32; BLOCK]], n: usize, t: MixTransport) {
        for b in 0..NUM_INSERTS {
            if self.routing.has_sidechain[b] {
                self.sc_l[b][..n].fill(0.0);
                self.sc_r[b][..n].fill(0.0);
            }
        }
        let mut order = [0u8; NUM_INSERTS];
        let count = self.routing.order.len().min(NUM_INSERTS);
        order[..count].copy_from_slice(&self.routing.order[..count]);
        for &b in &order[..count] {
            self.process_insert(b as usize, bus_l, bus_r, n, t);
        }
        self.process_insert(0, bus_l, bus_r, n, t);
        self.meter_frames += n;
    }

    fn process_insert(&mut self, b: usize, bus_l: &mut [[f32; BLOCK]], bus_r: &mut [[f32; BLOCK]], n: usize, t: MixTransport) {
        let Self { sr, routing, slots, gain_l, gain_r, gate, width, polarity, levels, sc_l, sc_r, work_l, work_r, dry, idle, meter_peak, meter_sq, taps, .. } = self;
        let (wl, wr) = (&mut work_l[..n], &mut work_r[..n]);
        wl.copy_from_slice(&bus_l[b][..n]);
        wr.copy_from_slice(&bus_r[b][..n]);
        let silent_in = wl.iter().all(|x| *x == 0.0) && wr.iter().all(|x| *x == 0.0);
        if silent_in && idle[b] >= IDLE_BLOCKS {
            // Asleep: keep the ramps moving so waking up is clean.
            for s in [&mut gain_l[b], &mut gain_r[b], &mut gate[b], &mut width[b], &mut polarity[b]] {
                s.advance(n);
            }
            for lv in levels[b].iter_mut() {
                lv.advance(n);
            }
            if b == 0 {
                bus_l[0][..n].fill(0.0);
                bus_r[0][..n].fill(0.0);
            }
            if let Some(t) = taps.as_mut().filter(|t| t.on[b]) {
                t.l[b][..n].fill(0.0);
                t.r[b][..n].fill(0.0);
            }
            return;
        }

        // Polarity (pre-effects), crossfaded through zero when toggled.
        let pol = &mut polarity[b];
        if !(pol.current() == 1.0 && pol.target() == 1.0) {
            for i in 0..n {
                let g = pol.next();
                wl[i] *= g;
                wr[i] *= g;
            }
        }

        // Effects.
        let ctx = FxContext {
            sr: *sr,
            tempo: t.tempo,
            position: t.position,
            playing: t.playing,
            sc_l: &sc_l[b][..n],
            sc_r: &sc_r[b][..n],
            sc_connected: routing.has_sidechain[b],
        };
        for unit in slots[b].iter_mut().flatten() {
            unit.process(wl, wr, &ctx, dry);
        }

        // Stereo width (mid/side).
        let w = &mut width[b];
        if !(w.current() == 1.0 && w.target() == 1.0) {
            for i in 0..n {
                let k = w.next();
                let mid = 0.5 * (wl[i] + wr[i]);
                let side = 0.5 * (wl[i] - wr[i]) * k;
                wl[i] = mid + side;
                wr[i] = mid - side;
            }
        }

        // Fader and pan.
        let (gl, gr) = (&mut gain_l[b], &mut gain_r[b]);
        let mut out_pk = 0.0f32;
        for i in 0..n {
            wl[i] = sanitize(wl[i] * gl.next());
            wr[i] = sanitize(wr[i] * gr.next());
            out_pk = out_pk.max(wl[i].abs()).max(wr[i].abs());
        }
        idle[b] = if silent_in && out_pk < IDLE_LEVEL { idle[b].saturating_add(1) } else { 0 };

        // Sidechain sends take the signal before mute / solo.
        for to in 0..NUM_INSERTS {
            if !routing.sidechain[b][to] {
                continue;
            }
            let lv = &mut levels[b][to];
            for i in 0..n {
                let g = lv.next();
                sc_l[to][i] += wl[i] * g;
                sc_r[to][i] += wr[i] * g;
            }
        }

        // Mute / solo gate, metering.
        let gt = &mut gate[b];
        let mut pk = meter_peak[b];
        let mut sq = meter_sq[b];
        let steady = gt.current() == gt.target();
        for i in 0..n {
            if !steady || gt.current() != 1.0 {
                let g = gt.next();
                wl[i] *= g;
                wr[i] *= g;
            }
            pk[0] = pk[0].max(wl[i].abs());
            pk[1] = pk[1].max(wr[i].abs());
            sq[0] += (wl[i] * wl[i]) as f64;
            sq[1] += (wr[i] * wr[i]) as f64;
        }
        meter_peak[b] = pk;
        meter_sq[b] = sq;
        if let Some(t) = taps.as_mut().filter(|t| t.on[b]) {
            t.l[b][..n].copy_from_slice(wl);
            t.r[b][..n].copy_from_slice(wr);
        }

        if b == 0 {
            bus_l[0][..n].copy_from_slice(wl);
            bus_r[0][..n].copy_from_slice(wr);
            return;
        }
        // Audio routes (to the master and other inserts).
        for to in 0..NUM_INSERTS {
            if routing.sidechain[b][to] {
                continue;
            }
            let lv = &mut levels[b][to];
            if lv.current() == 0.0 && lv.target() == 0.0 {
                continue;
            }
            if lv.current() == lv.target() {
                let g = lv.current();
                for i in 0..n {
                    bus_l[to][i] += wl[i] * g;
                    bus_r[to][i] += wr[i] * g;
                }
            } else {
                for i in 0..n {
                    let g = lv.next();
                    bus_l[to][i] += wl[i] * g;
                    bus_r[to][i] += wr[i] * g;
                }
            }
        }
    }

    /// Publishes peak / RMS per insert and resets the accumulators.
    pub fn publish_meters(&mut self, telemetry: &Telemetry) {
        if self.meter_frames == 0 {
            return;
        }
        let inv = 1.0 / self.meter_frames as f64;
        for b in 0..NUM_INSERTS {
            let rl = (self.meter_sq[b][0] * inv).sqrt() as f32;
            let rr = (self.meter_sq[b][1] * inv).sqrt() as f32;
            telemetry.meters[b].publish(self.meter_peak[b][0], self.meter_peak[b][1], rl, rr);
            self.meter_peak[b] = [0.0; 2];
            self.meter_sq[b] = [0.0; 2];
        }
        self.meter_frames = 0;
    }

    pub fn sample_rate(&self) -> f32 {
        self.sr
    }

    /// Export: keeps a copy of the output of each insert in `inserts`
    /// (allocates; never call on the audio thread).
    pub fn set_stem_taps(&mut self, inserts: &[usize]) {
        let mut on = [false; NUM_INSERTS];
        for &b in inserts {
            if b < NUM_INSERTS {
                on[b] = true;
            }
        }
        self.taps = Some(Box::new(StemTaps { on, l: vec![[0.0; BLOCK]; NUM_INSERTS], r: vec![[0.0; BLOCK]; NUM_INSERTS] }));
    }

    /// The last block's output of tapped insert `b` (first `n` frames).
    pub fn stem(&self, b: usize, n: usize) -> Option<(&[f32], &[f32])> {
        let t = self.taps.as_ref()?;
        let n = n.min(BLOCK);
        (*t.on.get(b)?).then(|| (&t.l[b][..n], &t.r[b][..n]))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::fx::{sanitize_params, specs, FxTap};
    use std::sync::Arc;

    const SR: f32 = 48_000.0;
    const T: MixTransport = MixTransport { tempo: 120.0, position: 0.0, playing: true };

    fn buses() -> (Vec<[f32; BLOCK]>, Vec<[f32; BLOCK]>) {
        (vec![[0.0; BLOCK]; NUM_INSERTS], vec![[0.0; BLOCK]; NUM_INSERTS])
    }

    /// Runs `blocks` blocks with `input(bus)` written into each insert's
    /// bus; returns the master of the last block.
    fn run(m: &mut Mixer, blocks: usize, input: &dyn Fn(usize) -> (f32, f32)) -> ([f32; BLOCK], [f32; BLOCK]) {
        let (mut l, mut r) = buses();
        for _ in 0..blocks {
            for b in 0..NUM_INSERTS {
                let (a, c) = input(b);
                l[b].fill(a);
                r[b].fill(c);
            }
            m.process(&mut l, &mut r, BLOCK, T);
        }
        (l[0], r[0])
    }

    fn routes(list: &[(usize, u8, f32, bool)]) -> Vec<Vec<Route>> {
        let mut raw: Vec<Vec<Route>> = vec![Vec::new(); NUM_INSERTS];
        for (from, to, level, sc) in list {
            raw[*from].push(Route { to: *to, level: *level, sidechain: *sc });
        }
        raw
    }

    #[test]
    fn default_routing_sums_inserts_into_master() {
        let mut m = Mixer::new(SR, MixerInit::default());
        let (l, r) = run(&mut m, 4, &|b| if b == 3 || b == 7 { (0.25, 0.1) } else { (0.0, 0.0) });
        assert!((l[100] - 0.5).abs() < 1e-5);
        assert!((r[100] - 0.2).abs() < 1e-5);
    }

    #[test]
    fn insert_to_insert_to_master_with_send_level() {
        // 1 → 2 (group) at 0.5; 2 → master.
        let raw = routes(&[(1, 2, 0.5, false), (2, 0, 1.0, false)]);
        let init = MixerInit { routing: Box::new(Routing::build(&raw)), ..Default::default() };
        let mut m = Mixer::new(SR, init);
        let (l, _) = run(&mut m, 4, &|b| if b == 1 { (0.8, 0.8) } else { (0.0, 0.0) });
        assert!((l[10] - 0.4).abs() < 1e-5);
        let order = &m.routing().order;
        let p1 = order.iter().position(|b| *b == 1).unwrap();
        let p2 = order.iter().position(|b| *b == 2).unwrap();
        assert!(p1 < p2, "feeders first");
    }

    #[test]
    fn cycles_and_self_routes_are_dropped() {
        let raw = routes(&[(1, 2, 1.0, false), (2, 3, 1.0, false), (3, 1, 1.0, false), (4, 4, 1.0, false), (5, 99, 1.0, false), (1, 2, 0.3, false)]);
        let r = Routing::build(&raw);
        assert_eq!(r.level[1][2], 1.0, "first route wins");
        assert!(r.level[2][3] > 0.0);
        assert_eq!(r.level[3][1], 0.0, "3 → 1 would close a loop");
        assert_eq!(r.level[4][4], 0.0);
        assert_eq!(r.order.len(), NUM_INSERTS - 1);
        // A sidechain route counts for loops too.
        let raw = routes(&[(1, 2, 1.0, false), (2, 1, 1.0, true)]);
        let r = Routing::build(&raw);
        assert!(!r.sidechain[2][1]);
    }

    #[test]
    fn fader_pan_width_and_polarity() {
        let mut params = [InsertParams::default(); NUM_INSERTS];
        params[1] = InsertParams { volume: 0.4, pan: -1.0, ..Default::default() };
        params[2] = InsertParams { width: 0.0, ..Default::default() };
        params[3] = InsertParams { invert: true, ..Default::default() };
        let mut m = Mixer::new(SR, MixerInit { params, ..Default::default() });
        let (l, r) = run(&mut m, 2, &|b| if b == 1 { (1.0, 1.0) } else { (0.0, 0.0) });
        assert!((l[0] - 0.25).abs() < 1e-5 && r[0].abs() < 1e-6, "volume 0.4 = ¼ gain, hard left");
        let (l, r) = run(&mut m, 2, &|b| if b == 2 { (1.0, 0.0) } else { (0.0, 0.0) });
        assert!((l[0] - 0.5).abs() < 1e-5 && (r[0] - 0.5).abs() < 1e-5, "width 0 = mono");
        let (l, _) = run(&mut m, 2, &|b| if b == 3 { (0.5, 0.5) } else { (0.0, 0.0) });
        assert!((l[0] + 0.5).abs() < 1e-5, "inverted");
    }

    #[test]
    fn mute_fades_and_solo_keeps_the_chain() {
        // 1 → 2 → master, 3 → master. Solo 2: 1 (feeds it) and 2 play, 3 not.
        let raw = routes(&[(1, 2, 1.0, false), (2, 0, 1.0, false), (3, 0, 1.0, false)]);
        let mut params = [InsertParams::default(); NUM_INSERTS];
        params[2].solo = true;
        let init = MixerInit { params, routing: Box::new(Routing::build(&raw)), ..Default::default() };
        let mut m = Mixer::new(SR, init);
        let (l, _) = run(&mut m, 4, &|b| match b {
            1 => (0.1, 0.1),
            3 => (0.5, 0.5),
            _ => (0.0, 0.0),
        });
        assert!((l[BLOCK - 1] - 0.1).abs() < 1e-5, "{}", l[BLOCK - 1]);
        // Mute 1: the change ramps (no click) and ends in silence.
        let mut p = m.params(1);
        p.mute = true;
        m.set_params(1, p);
        let (first, _) = run(&mut m, 1, &|b| if b == 1 { (0.1, 0.1) } else { (0.0, 0.0) });
        assert!(first[0] > 0.09 && first[BLOCK - 1] < first[0]);
        let (l, _) = run(&mut m, 40, &|b| if b == 1 { (0.1, 0.1) } else { (0.0, 0.0) });
        assert!(l[BLOCK - 1].abs() < 1e-5);
    }

    #[test]
    fn sidechain_ducks_the_target_and_adds_no_audio() {
        // 1 (kick) sends only sidechain to 2 (bass), 2 → master; Tide on 2.
        let raw = routes(&[(1, 2, 1.0, true), (2, 0, 1.0, false)]);
        let tap = Arc::new(FxTap::new(false));
        let mut params = sanitize_params(crate::fx::kind::TIDE, &[]);
        params[specs::tide::DEPTH] = 20.0;
        params[specs::tide::THRESHOLD] = -40.0;
        let unit = FxUnit::new(9, crate::fx::kind::TIDE, &params, true, 1.0, SR, tap).unwrap();
        let init = MixerInit { routing: Box::new(Routing::build(&raw)), units: vec![(2, 0, Box::new(unit))], ..Default::default() };
        let mut m = Mixer::new(SR, init);
        let (quiet, _) = run(&mut m, 20, &|b| if b == 2 { (0.5, 0.5) } else { (0.0, 0.0) });
        assert!((quiet[100] - 0.5).abs() < 1e-3, "no key: untouched");
        let (ducked, _) = run(&mut m, 20, &|b| match b {
            1 => (0.9, 0.9),
            2 => (0.5, 0.5),
            _ => (0.0, 0.0),
        });
        assert!(ducked[100] < 0.06, "ducked by ~20 dB and the kick is not in the master: {}", ducked[100]);
        // Muting the kick keeps the ducking (sidechain is pre-mute).
        let mut p = m.params(1);
        p.mute = true;
        m.set_params(1, p);
        let (still, _) = run(&mut m, 20, &|b| match b {
            1 => (0.9, 0.9),
            2 => (0.5, 0.5),
            _ => (0.0, 0.0),
        });
        assert!(still[100] < 0.06);
    }

    #[test]
    fn effects_run_in_slot_order_and_reorder() {
        // Slot 0: Ceiling at −12 dB; slot 1: Mosaic at 1 bit. Order matters.
        let mk = |kind: u8, overrides: &[(usize, f32)]| {
            let mut p = sanitize_params(kind, &[]);
            for (i, v) in overrides {
                p[*i] = *v;
            }
            Box::new(FxUnit::new(kind as u32, kind, &p, true, 1.0, SR, Arc::new(FxTap::new(false))).unwrap())
        };
        let ceiling = mk(crate::fx::kind::CEILING, &[(specs::ceiling::CEILING, -12.0)]);
        let crush = mk(crate::fx::kind::MOSAIC, &[(specs::mosaic::BITS, 1.0), (specs::mosaic::DOWNSAMPLE, 1.0)]);
        let init = MixerInit { units: vec![(1, 0, ceiling), (1, 1, crush)], ..Default::default() };
        let mut m = Mixer::new(SR, init);
        let (a, _) = run(&mut m, 8, &|b| if b == 1 { (0.9, 0.9) } else { (0.0, 0.0) });
        // Ceiling first (0.25), then 1-bit crush rounds it to 0.
        assert!(a[BLOCK - 1].abs() < 1e-6, "{}", a[BLOCK - 1]);
        let mut perm = [0u8, 1, 2, 3, 4, 5, 6, 7, 8, 9];
        perm.swap(0, 1);
        m.reorder(1, perm);
        let (b, _) = run(&mut m, 8, &|b| if b == 1 { (0.9, 0.9) } else { (0.0, 0.0) });
        // Crush first (0.9 → 1.0), then the ceiling (0.25).
        assert!((b[BLOCK - 1] - 0.251).abs() < 0.01, "{}", b[BLOCK - 1]);
        assert_eq!(m.unit(1, 0).unwrap().kind, crate::fx::kind::MOSAIC);
    }

    #[test]
    fn silent_inserts_sleep_and_wake() {
        let mut m = Mixer::new(SR, MixerInit::default());
        run(&mut m, IDLE_BLOCKS as usize + 2, &|_| (0.0, 0.0));
        assert!(m.idle[5] >= IDLE_BLOCKS);
        let (l, _) = run(&mut m, 1, &|b| if b == 5 { (0.3, 0.3) } else { (0.0, 0.0) });
        assert!((l[0] - 0.3).abs() < 1e-6, "wakes immediately");
        assert_eq!(m.idle[5], 0);
    }

    #[test]
    fn route_level_fast_path_ramps() {
        let mut m = Mixer::new(SR, MixerInit::default());
        run(&mut m, 2, &|b| if b == 4 { (1.0, 1.0) } else { (0.0, 0.0) });
        m.set_route_level(4, 0, 0.5);
        let (l, _) = run(&mut m, 1, &|b| if b == 4 { (1.0, 1.0) } else { (0.0, 0.0) });
        assert!(l[0] > 0.9 && l[BLOCK - 1] < l[0]);
        let (l, _) = run(&mut m, 30, &|b| if b == 4 { (1.0, 1.0) } else { (0.0, 0.0) });
        assert!((l[0] - 0.5).abs() < 1e-4);
        // A pair that is not routed stays unrouted.
        m.set_route_level(4, 9, 1.0);
        assert_eq!(m.routing().level[4][9], 0.0);
    }
}
