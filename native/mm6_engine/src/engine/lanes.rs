//! Automation playback: while the song plays (the count-in included, at
//! the start position) every automation lane sets its parameter once per
//! block. A lane the user holds (touch) waits; a value is only re-applied
//! when it changed or a command may have overwritten the parameter.

use super::Engine;
use crate::automation::{self, PadField, Target};
use crate::instruments::Instrument;
use crate::mixer::Mixer;
use crate::song::Song;

/// Slot of effect `id`, from the lane's cache when it is still right.
fn locate(mixer: &Mixer, cache: &mut Option<(usize, usize)>, id: u32) -> Option<(usize, usize)> {
    if let Some((b, s)) = *cache {
        if mixer.holds(b, s, id) {
            return Some((b, s));
        }
    }
    *cache = mixer.find_unit(id);
    *cache
}

impl Engine {
    pub(super) fn apply_automation(&mut self) {
        if !self.t.playing || !self.t.song_mode {
            return;
        }
        let pos = self.t.position;
        let gen = self.auto_gen;
        let Self { song, mixer, t, .. } = self;
        let Song { channels, arrangement, swing, .. } = &mut **song;
        for lane in arrangement.lanes.iter_mut() {
            if lane.touched {
                continue;
            }
            let v = lane.map.apply(lane.value_at(pos));
            if v == lane.applied && lane.applied_gen == gen {
                continue;
            }
            lane.applied = v;
            lane.applied_gen = gen;
            let target = lane.target;
            match target {
                Target::Channel { index, field } => {
                    if let Some(c) = channels.get_mut(index) {
                        automation::set_channel(&mut c.params, field, v);
                    }
                }
                Target::Trio { index, field } => {
                    if let Some(Instrument::Trio(p)) = channels.get_mut(index).map(|c| &mut c.instrument) {
                        automation::set_trio(p, field, v);
                    }
                }
                Target::Orbit { index, field } => {
                    if let Some(Instrument::Orbit(p)) = channels.get_mut(index).map(|c| &mut c.instrument) {
                        automation::set_orbit(p, field, v);
                    }
                }
                Target::Pad { index, pad, field } => {
                    if let Some(Instrument::Kit(k)) = channels.get_mut(index).map(|c| &mut c.instrument) {
                        if let Some(p) = k.pads.get_mut(pad) {
                            match field {
                                PadField::Tune => p.tune = v.clamp(-24.0, 24.0),
                                PadField::Decay => p.decay = v.clamp(0.02, 1.0),
                                PadField::Level => p.level = v.clamp(0.0, 1.0),
                                PadField::Pan => p.pan = v.clamp(-1.0, 1.0),
                            }
                        }
                    }
                }
                Target::Insert { insert, field } => {
                    let mut p = mixer.params(insert);
                    automation::set_insert(&mut p, field, v);
                    mixer.automate_insert(insert, p);
                }
                Target::Send { from, to } => mixer.set_route_level(from, to, v),
                Target::FxParam { id, param } => {
                    if let Some((b, s)) = locate(mixer, &mut lane.fx_slot, id) {
                        mixer.set_effect_param(b, s, param, v);
                    }
                }
                Target::FxMix { id } => {
                    if let Some((b, s)) = locate(mixer, &mut lane.fx_slot, id) {
                        mixer.set_slot_mix(b, s, v);
                    }
                }
                Target::FxPlugin { id, param } => {
                    if let Some((b, s)) = locate(mixer, &mut lane.fx_slot, id) {
                        mixer.set_plugin_param(b, s, param, v as f64);
                    }
                }
                Target::ChannelPlugin { index, param } => {
                    if let Some(Instrument::Plugin(p)) = channels.get_mut(index).map(|c| &mut c.instrument) {
                        if let Some(rt) = p.runtime.as_mut() {
                            rt.set_param(param, v as f64);
                        }
                    }
                }
                Target::Swing => *swing = v.clamp(0.0, 1.0),
                Target::Tempo => t.tempo = (v as f64).clamp(10.0, 999.0),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::automation::{AutoPoint, Curve, Lane, MapCurve, Target, ValueMap};
    use crate::engine::tests::rig;
    use crate::engine::{Command, TransportSnapshot};
    use crate::fx::{FxTap, FxUnit};
    use crate::song::{Channel, ChannelParams, InsertParams, PatternClip, Song, Track};
    use std::sync::Arc;

    fn ramp(key: &str, target: Target, map: ValueMap, from: f64, to: f64) -> Lane {
        let pts = vec![AutoPoint { tick: 0.0, value: from, curve: Curve::Linear }, AutoPoint { tick: 3840.0, value: to, curve: Curve::Linear }];
        Lane::new(key.into(), target, map, vec![(0.0, 3840.0, pts)]).unwrap()
    }

    fn song_with(lanes: Vec<Lane>) -> Song {
        let mut s = Song { channels: vec![Channel::sampler(1, ChannelParams::default(), None)], ..Song::default() };
        s.arrangement.tracks = vec![Track::default()];
        s.arrangement.pattern_clips = vec![PatternClip { track: 0, start: 0, length: 7680, pattern: 0, offset: 0, muted: false }];
        s.arrangement.lanes = lanes;
        s.normalize();
        s
    }

    fn song_t() -> TransportSnapshot {
        TransportSnapshot { song_mode: true, tempo: 120.0, ..TransportSnapshot::default() }
    }

    fn render(e: &mut crate::engine::Engine, frames: usize) {
        let mut out = vec![0.0f32; frames * 2];
        e.process(&mut out, 2);
    }

    #[test]
    fn channel_lane_follows_the_playhead() {
        let lane = ramp("ch:1:vol", Target::Channel { index: 0, field: crate::automation::ChannelField::Volume }, ValueMap::linear(0.0, 1.0), 0.0, 1.0);
        let (mut e, mut tx, _g) = rig(song_with(vec![lane]), song_t());
        tx.push(Command::Play).ok();
        render(&mut e, 256);
        assert!(e.song().channels[0].params.volume < 0.01, "starts at the first point");
        // 120 BPM at 48 kHz: 3840 ticks = 2 s; render 1 s.
        render(&mut e, 48_000);
        let v = e.song().channels[0].params.volume;
        assert!((v - 0.5).abs() < 0.02, "halfway: {v}");
    }

    #[test]
    fn lanes_wait_while_touched_and_outside_song_mode() {
        let lane = ramp("swing", Target::Swing, ValueMap::linear(0.0, 1.0), 0.8, 0.8);
        let (mut e, mut tx, _g) = rig(song_with(vec![lane]), song_t());
        tx.push(Command::TouchLane { index: 0, touched: true }).ok();
        tx.push(Command::Play).ok();
        render(&mut e, 512);
        assert_eq!(e.song().swing, 0.0, "touched lanes do not play");
        tx.push(Command::TouchLane { index: 0, touched: false }).ok();
        render(&mut e, 512);
        assert!((e.song().swing - 0.8).abs() < 1e-6);
        // Pattern mode: automation does not run.
        tx.push(Command::SetSwing(0.1)).ok();
        tx.push(Command::SetSongMode(false)).ok();
        render(&mut e, 512);
        assert!((e.song().swing - 0.1).abs() < 1e-6);
    }

    #[test]
    fn lane_reapplies_after_a_command_overwrites_its_parameter() {
        let lane = ramp("swing", Target::Swing, ValueMap::linear(0.0, 1.0), 0.6, 0.6);
        let (mut e, mut tx, _g) = rig(song_with(vec![lane]), song_t());
        tx.push(Command::Play).ok();
        render(&mut e, 512);
        tx.push(Command::SetSwing(0.0)).ok();
        render(&mut e, 256);
        assert!((e.song().swing - 0.6).abs() < 1e-6, "the lane wins again");
    }

    #[test]
    fn insert_and_tempo_lanes() {
        let ins = ramp("ins:3:pan", Target::Insert { insert: 3, field: crate::automation::InsertField::Pan }, ValueMap::linear(-1.0, 1.0), 1.0, 1.0);
        let tempo = ramp("tempo", Target::Tempo, ValueMap::linear(20.0, 400.0), 0.25, 0.25);
        let (mut e, mut tx, _g) = rig(song_with(vec![ins, tempo]), song_t());
        tx.push(Command::Play).ok();
        render(&mut e, 512);
        assert_eq!(e.mixer().params(3).pan, 1.0);
        assert_eq!(e.mixer().params(3), InsertParams { pan: 1.0, ..InsertParams::default() });
        assert!((e.transport().tempo - 115.0).abs() < 1e-9);
    }

    #[test]
    fn effect_lanes_follow_their_unit_between_slots() {
        let map = ValueMap { curve: MapCurve::Linear, min: 0.0, max: 1.0, step: 0.0, table: vec![] };
        let lane = ramp("fxmix:42", Target::FxMix { id: 42 }, map, 0.25, 0.25);
        let (mut e, mut tx, _g) = rig(song_with(vec![lane]), song_t());
        let params = crate::fx::sanitize_params(1, &[]);
        let unit = FxUnit::new(42, 1, &params, true, 1.0, 48_000.0, Arc::new(FxTap::new(false))).unwrap();
        tx.push(Command::SetEffect { insert: 2, slot: 0, unit: Some(Box::new(unit)) }).ok();
        tx.push(Command::Play).ok();
        render(&mut e, 512);
        let mix = |e: &crate::engine::Engine, b, s| e.mixer().unit(b, s).map(|u| u.mix());
        assert_eq!(mix(&e, 2, 0), Some(0.25));
        // Move the unit to slot 3: the lane finds it there.
        let mut perm = [0u8, 1, 2, 3, 4, 5, 6, 7, 8, 9];
        perm.swap(0, 3);
        tx.push(Command::ReorderSlots { insert: 2, perm }).ok();
        tx.push(Command::SetSlotState { insert: 2, slot: 3, enabled: true, mix: 1.0 }).ok();
        render(&mut e, 512);
        assert_eq!(mix(&e, 2, 3), Some(0.25));
    }
}
