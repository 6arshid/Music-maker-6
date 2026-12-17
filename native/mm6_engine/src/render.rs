//! Offline rendering: the same engine driven without a device. Used by
//! tests now and by export (stage 6).

use std::path::Path;
use std::sync::Arc;

use crate::engine::{Command, Engine, TransportSnapshot};
use crate::mixer::MixerInit;
use crate::sample::Sample;
use crate::song::Song;
use crate::telemetry::Telemetry;

/// Renders `frames` stereo frames of `song` through `mixer` from
/// position 0.
pub fn render_song(
    song: Song,
    transport: TransportSnapshot,
    sample_rate: u32,
    frames: usize,
    clicks: (Option<Arc<Sample>>, Option<Arc<Sample>>),
    mixer: MixerInit,
) -> Vec<f32> {
    let (mut tx, rx) = rtrb::RingBuffer::new(16);
    let (gtx, mut grx) = rtrb::RingBuffer::new(65_536);
    let t = TransportSnapshot { playing: false, position: 0.0, ..transport };
    let mut engine = Engine::new(sample_rate, Box::new(song), t, rx, gtx, Arc::new(Telemetry::default()), clicks.0, clicks.1, mixer);
    let _ = tx.push(Command::Play);
    let mut out = vec![0.0f32; frames * 2];
    for chunk in out.chunks_mut(2 * 512) {
        engine.process(chunk, 2);
        while grx.pop().is_ok() {}
    }
    out
}

/// Writes interleaved stereo f32 to a 32-bit float WAV file.
pub fn write_wav_f32(path: &Path, data: &[f32], sample_rate: u32) -> anyhow::Result<()> {
    let spec = hound::WavSpec { channels: 2, sample_rate, bits_per_sample: 32, sample_format: hound::SampleFormat::Float };
    let mut w = hound::WavWriter::create(path, spec)?;
    for &s in data {
        w.write_sample(s)?;
    }
    w.finalize()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::drumkit;
    use crate::song::{Channel, ChannelParams, Note, Pattern, STEP_TICKS};

    fn kit(id: &str) -> Arc<Sample> {
        drumkit::render_all().into_iter().find(|s| s.id == id).unwrap()
    }

    fn steps(pattern: &[u8]) -> Vec<Note> {
        pattern
            .iter()
            .enumerate()
            .filter(|(_, &on)| on == 1)
            .map(|(i, _)| Note { start: i as u64 * STEP_TICKS, length: STEP_TICKS, key: 60, velocity: 0.8, pan: 0.0, slide: false })
            .collect()
    }

    #[test]
    fn drum_pattern_renders_to_a_sane_wav() {
        let mut song = Song::default();
        for (i, id) in ["builtin:kick", "builtin:snare", "builtin:hat_closed"].iter().enumerate() {
            song.channels.push(Channel::sampler(i as u32 + 1, ChannelParams::default(), Some(kit(id))));
        }
        song.patterns = vec![Pattern {
            length: STEP_TICKS * 16,
            notes: vec![
                steps(&[1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]),
                steps(&[0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0]),
                steps(&[1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0]),
            ],
        }];
        song.normalize();
        let t = TransportSnapshot { tempo: 120.0, ..Default::default() };
        let audio = render_song(song, t, 48_000, 48_000 * 4, (None, None), MixerInit::default());

        let dir = std::env::temp_dir().join(format!("mm6_render_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("beat.wav");
        write_wav_f32(&path, &audio, 48_000).unwrap();

        let mut r = hound::WavReader::open(&path).unwrap();
        assert_eq!(r.spec().channels, 2);
        let read: Vec<f32> = r.samples::<f32>().map(|s| s.unwrap()).collect();
        assert_eq!(read.len(), audio.len());
        let peak = read.iter().fold(0.0f32, |a, v| a.max(v.abs()));
        let rms = (read.iter().map(|v| (v * v) as f64).sum::<f64>() / read.len() as f64).sqrt();
        assert!(rms > 0.01, "rms {rms}");
        assert!(peak < 1.0, "peak {peak}");
        assert!(read.iter().all(|v| v.is_finite()));
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn arrangement_renders_patterns_and_audio_clips() {
        use crate::song::{AudioClip, PatternClip, StretchMode, Track};
        let mut song = Song::default();
        song.channels.push(Channel::sampler(1, ChannelParams::default(), Some(kit("builtin:kick"))));
        song.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![steps(&[1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0])] }];
        song.arrangement.tracks = vec![Track::default(); 2];
        // Bar 1: kicks only. Bar 2: kicks + a hat loop as an audio clip.
        song.arrangement.pattern_clips = vec![PatternClip { track: 0, start: 0, length: 7680, pattern: 0, offset: 0, muted: false }];
        let hat = kit("builtin:hat_open");
        song.arrangement.audio_clips = vec![AudioClip {
            id: 1,
            track: 1,
            start: 3840,
            length: 3840,
            sample: Some(hat),
            sample_factor: 1.0,
            offset_secs: 0.0,
            gain: 1.0,
            fade_in: 0,
            fade_out: 240,
            pitch: 0.0,
            mode: StretchMode::Off,
            ratio: 1.0,
            source_bpm: 0.0,
            muted: false,
        }];
        song.normalize();
        let t = TransportSnapshot { tempo: 120.0, song_mode: true, looping: false, ..Default::default() };
        // Two bars at 120 BPM = 4 s; render 5 s: the last second is silent
        // because playback stops at the song end.
        let audio = render_song(song, t, 48_000, 48_000 * 5, (None, None), MixerInit::default());
        let rms = |from: usize, to: usize| {
            let s = &audio[from * 2..to * 2];
            (s.iter().map(|v| (v * v) as f64).sum::<f64>() / s.len() as f64).sqrt()
        };
        assert!(rms(0, 96_000) > 0.01);
        assert!(rms(96_000, 192_000) > 0.01);
        let hat_onset = audio[96_000 * 2..].iter().step_by(2).position(|v| v.abs() > 1e-3).unwrap();
        assert!(hat_onset < 50, "the hat clip starts with bar 2: {hat_onset}");
        assert!(rms(194_000, 240_000) < 1e-6, "stopped at the end");
        assert!(audio.iter().all(|v| v.is_finite() && v.abs() < 1.0));
    }

    #[test]
    fn metronome_clicks_on_every_beat() {
        let song = Song::default();
        let t = TransportSnapshot { tempo: 120.0, metronome: true, ..Default::default() };
        let audio = render_song(song, t, 48_000, 48_000 * 2, (Some(kit("builtin:metro_hi")), Some(kit("builtin:metro_lo"))), MixerInit::default());
        // Beats every 24000 frames.
        for beat in 0..4 {
            let f = beat * 24_000;
            let energy: f32 = audio[f * 2..(f + 480) * 2].iter().map(|v| v.abs()).sum();
            assert!(energy > 1.0, "beat {beat}");
            let before = if f > 600 { audio[(f - 600) * 2..(f - 1) * 2].iter().map(|v| v.abs()).sum::<f32>() } else { 0.0 };
            assert!(before < 1e-3, "silence before beat {beat}");
        }
    }

    #[test]
    fn master_effects_shape_the_render() {
        use crate::controller::{InsertWant, MixerMirror, SlotWant};
        use crate::fx::kind;
        let mut song = Song::default();
        song.channels.push(Channel::sampler(1, ChannelParams::default(), Some(kit("builtin:snare"))));
        song.patterns = vec![Pattern { length: STEP_TICKS * 16, notes: vec![steps(&[1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])] }];
        song.normalize();
        let t = TransportSnapshot { tempo: 120.0, ..Default::default() };
        let dry = render_song(song.clone(), t, 48_000, 48_000 * 2, (None, None), MixerInit::default());
        // A long reverb on the master fills the gap after the hit.
        let mut mirror = MixerMirror::default();
        let mut c = crate::controller::Controller::new();
        let mut want: Vec<InsertWant> = (0..crate::song::NUM_INSERTS).map(|_| InsertWant::default()).collect();
        want[0].slots[0] = Some(SlotWant { id: 1, kind: kind::NAVE, enabled: true, mix: 1.0, params: vec![10.0, 0.8, 4.0, 8000.0, 0.8, 0.3, 20.0, 16_000.0, 1.0, 0.4, 0.5], plugin: None });
        for w in want.iter_mut().skip(1) {
            w.routes = vec![crate::mixer::Route { to: 0, level: 1.0, sidechain: false }];
        }
        c.sync_mixer(&want);
        std::mem::swap(&mut mirror, &mut c.mixer);
        let wet = render_song(song, t, 48_000, 48_000 * 2, (None, None), mirror.init(48_000));
        let tail = |x: &[f32]| x[2 * 24_000..2 * 47_000].iter().map(|v| v * v).sum::<f32>();
        assert!(tail(&wet) > tail(&dry) * 10.0 + 1e-3, "reverb tail");
        assert!(wet.iter().all(|v| v.is_finite() && v.abs() < 2.0));
    }
}
