//! SoundFont (SF2) player built on rustysynth. Each channel owns one
//! synthesizer (MIDI channel 0). The synthesizer is created on the control
//! thread; the audio thread only sends note events and renders.

use std::fs::File;
use std::io::BufReader;
use std::sync::Arc;

use rustysynth::{SoundFont, Synthesizer, SynthesizerSettings};

use crate::dsp::smooth::Smoothed;

pub const MAX_EVENTS: usize = 256;

#[derive(Clone, Copy, Debug, Default)]
pub struct Sf2Event {
    pub frame: u32,
    /// 0 = note off, 1 = note on, 2 = all notes off.
    pub kind: u8,
    pub key: u8,
    pub velocity: u8,
}

/// Engine-side state of a SoundFont channel.
pub struct Sf2Runtime {
    pub synth: Synthesizer,
    pub events: [Sf2Event; MAX_EVENTS],
    pub n_events: usize,
    pub gain_l: Smoothed,
    pub gain_r: Smoothed,
    pub left: Vec<f32>,
    pub right: Vec<f32>,
    /// (bank, preset) currently selected in the synthesizer.
    pub program: (i32, i32),
    /// MIDI channel the notes go to: 9 (percussion) for bank 128 kits.
    pub midi_ch: i32,
}

impl Sf2Runtime {
    pub fn new(font: &Arc<SoundFont>, sample_rate: u32, max_block: usize) -> anyhow::Result<Self> {
        let mut settings = SynthesizerSettings::new(sample_rate as i32);
        settings.enable_reverb_and_chorus = false;
        settings.maximum_polyphony = 64;
        // Note events take effect at the synthesizer's block boundary:
        // 32 frames (< 0.75 ms) keeps timing tight at a small CPU cost.
        settings.block_size = 32;
        let synth = Synthesizer::new(font, &settings).map_err(|e| anyhow::anyhow!("{e:?}"))?;
        Ok(Self {
            synth,
            events: [Sf2Event::default(); MAX_EVENTS],
            n_events: 0,
            gain_l: Smoothed::new(0.0, 0.01, sample_rate as f32),
            gain_r: Smoothed::new(0.0, 0.01, sample_rate as f32),
            left: vec![0.0; max_block],
            right: vec![0.0; max_block],
            program: (-1, -1),
            midi_ch: 0,
        })
    }

    #[inline]
    pub fn push(&mut self, e: Sf2Event) {
        if self.n_events < MAX_EVENTS {
            self.events[self.n_events] = e;
            self.n_events += 1;
        }
    }

    /// Bank select + program change (no allocation). Banks ≥ 128 are
    /// percussion kits and play on MIDI channel 9.
    pub fn select(&mut self, bank: i32, preset: i32) {
        if self.program == (bank, preset) {
            return;
        }
        self.synth.note_off_all(false);
        let (ch, b) = if bank >= 128 { (9, bank - 128) } else { (0, bank) };
        self.midi_ch = ch;
        self.synth.process_midi_message(ch, 0xB0, 0x00, b.clamp(0, 127));
        self.synth.process_midi_message(ch, 0xC0, preset.clamp(0, 127), 0);
        self.program = (bank, preset);
    }
}

/// SoundFont channel description. Cloning yields a description without a
/// runtime (the controller builds one for the engine's sample rate).
pub struct Sf2Instrument {
    pub font: Arc<SoundFont>,
    pub font_id: String,
    pub bank: i32,
    pub preset: i32,
    pub runtime: Option<Box<Sf2Runtime>>,
}

impl Clone for Sf2Instrument {
    fn clone(&self) -> Self {
        Self { font: self.font.clone(), font_id: self.font_id.clone(), bank: self.bank, preset: self.preset, runtime: None }
    }
}

impl std::fmt::Debug for Sf2Instrument {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Sf2Instrument")
            .field("font_id", &self.font_id)
            .field("bank", &self.bank)
            .field("preset", &self.preset)
            .field("runtime", &self.runtime.is_some())
            .finish()
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct PresetInfo {
    pub bank: i32,
    pub preset: i32,
    pub name: String,
}

pub fn load_font(path: &str) -> anyhow::Result<Arc<SoundFont>> {
    let mut r = BufReader::new(File::open(path)?);
    let font = SoundFont::new(&mut r).map_err(|e| anyhow::anyhow!("not a valid SoundFont: {e:?}"))?;
    Ok(Arc::new(font))
}

pub fn presets(font: &SoundFont) -> Vec<PresetInfo> {
    let mut v: Vec<PresetInfo> = font
        .get_presets()
        .iter()
        .map(|p| PresetInfo { bank: p.get_bank_number(), preset: p.get_patch_number(), name: p.get_name().trim().to_owned() })
        .collect();
    v.sort_by_key(|p| (p.bank, p.preset));
    v
}

/// A minimal valid SoundFont built in memory (one looping sine preset at
/// 440 Hz on key 69) so the player can be tested without shipping a font.
#[cfg(test)]
pub(crate) mod test_font {
    use super::*;

    fn chunk(id: &[u8; 4], data: &[u8]) -> Vec<u8> {
        let mut v = id.to_vec();
        v.extend_from_slice(&(data.len() as u32).to_le_bytes());
        v.extend_from_slice(data);
        if data.len() % 2 == 1 {
            v.push(0);
        }
        v
    }

    fn list(kind: &[u8; 4], parts: &[Vec<u8>]) -> Vec<u8> {
        let mut body = kind.to_vec();
        for p in parts {
            body.extend_from_slice(p);
        }
        chunk(b"LIST", &body)
    }

    fn name20(s: &str) -> Vec<u8> {
        let mut v = s.as_bytes().to_vec();
        v.resize(20, 0);
        v
    }

    fn u16s(vals: &[u16]) -> Vec<u8> {
        vals.iter().flat_map(|v| v.to_le_bytes()).collect()
    }

    pub fn bytes() -> Vec<u8> {
        // 100 frames per cycle at 44 kHz = 440 Hz; 20 cycles.
        let cycles = 20;
        let n = 100 * cycles;
        let mut pcm: Vec<u8> = (0..n)
            .flat_map(|i| (((i as f32 / 100.0 * std::f32::consts::TAU).sin() * 16000.0) as i16).to_le_bytes())
            .collect();
        pcm.extend(std::iter::repeat_n(0u8, 46 * 2));

        let info = list(b"INFO", &[chunk(b"ifil", &u16s(&[2, 1])), chunk(b"isng", b"EMU8000\0"), chunk(b"INAM", b"Test\0\0")]);
        let sdta = list(b"sdta", &[chunk(b"smpl", &pcm)]);

        let mut phdr = Vec::new();
        for (name, bag) in [("Sine", 0u16), ("EOP", 1)] {
            phdr.extend(name20(name));
            phdr.extend(u16s(&[0, 0, bag]));
            phdr.extend([0u8; 12]);
        }
        let pbag = u16s(&[0, 0, 1, 0]);
        let pmod = vec![0u8; 10];
        let pgen = u16s(&[41, 0, 0, 0]); // instrument 0
        let mut inst = Vec::new();
        for (name, bag) in [("Sine", 0u16), ("EOI", 1)] {
            inst.extend(name20(name));
            inst.extend(u16s(&[bag]));
        }
        let ibag = u16s(&[0, 0, 2, 0]);
        let imod = vec![0u8; 10];
        let igen = u16s(&[54, 1, 53, 0, 0, 0]); // loop continuously, sample 0
        let mut shdr = name20("Sine");
        for v in [0u32, n as u32, 100, (n - 100) as u32, 44_000] {
            shdr.extend(v.to_le_bytes());
        }
        shdr.extend([69u8, 0]);
        shdr.extend(u16s(&[0, 1]));
        shdr.extend(name20("EOS"));
        shdr.extend([0u8; 26]);
        let pdta = list(
            b"pdta",
            &[
                chunk(b"phdr", &phdr),
                chunk(b"pbag", &pbag),
                chunk(b"pmod", &pmod),
                chunk(b"pgen", &pgen),
                chunk(b"inst", &inst),
                chunk(b"ibag", &ibag),
                chunk(b"imod", &imod),
                chunk(b"igen", &igen),
                chunk(b"shdr", &shdr),
            ],
        );
        let mut body = b"sfbk".to_vec();
        body.extend(info);
        body.extend(sdta);
        body.extend(pdta);
        chunk(b"RIFF", &body)
    }

    pub fn font() -> Arc<SoundFont> {
        Arc::new(SoundFont::new(&mut std::io::Cursor::new(bytes())).expect("test font parses"))
    }

    #[test]
    fn test_font_lists_its_preset() {
        let p = presets(&font());
        assert_eq!(p, vec![PresetInfo { bank: 0, preset: 0, name: "Sine".into() }]);
    }

    #[test]
    fn runtime_renders_a_note() {
        let mut rt = Sf2Runtime::new(&font(), 48_000, 256).unwrap();
        rt.select(0, 0);
        rt.synth.note_on(0, 69, 100);
        let (mut l, mut r) = (vec![0.0; 4800], vec![0.0; 4800]);
        rt.synth.render(&mut l, &mut r);
        let peak = l.iter().fold(0.0f32, |a, v| a.max(v.abs()));
        assert!(peak > 0.05, "{peak}");
        assert!(l.iter().all(|v| v.is_finite()));
    }
}
