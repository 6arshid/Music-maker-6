//! Sample data: decoded audio files and the built-in synthesized kit.

use std::fs::File;
use std::path::Path;

use symphonia::core::codecs::audio::AudioDecoderOptions;
use symphonia::core::errors::Error as SymError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;

/// Immutable audio buffer, shared with the audio thread through `Arc`.
/// Stored planar; mono samples keep a single channel.
#[derive(Debug)]
pub struct Sample {
    pub id: String,
    pub name: String,
    pub sample_rate: u32,
    /// One Vec per channel (1 or 2), equal lengths.
    pub channels: Vec<Vec<f32>>,
}

impl Sample {
    pub fn frames(&self) -> usize {
        self.channels.first().map_or(0, |c| c.len())
    }

    pub fn duration_secs(&self) -> f64 {
        self.frames() as f64 / self.sample_rate as f64
    }

    pub fn left(&self) -> &[f32] {
        &self.channels[0]
    }

    pub fn right(&self) -> &[f32] {
        self.channels.get(1).unwrap_or(&self.channels[0])
    }

    /// Min/max pairs for `buckets` equal slices (for waveform display).
    pub fn peaks(&self, buckets: usize) -> Vec<f32> {
        let n = self.frames();
        let mut out = Vec::with_capacity(buckets * 2);
        if n == 0 || buckets == 0 {
            return out;
        }
        for b in 0..buckets {
            let s = b * n / buckets;
            let e = ((b + 1) * n / buckets).max(s + 1).min(n);
            let (mut lo, mut hi) = (0.0f32, 0.0f32);
            for ch in &self.channels {
                for &v in &ch[s..e] {
                    lo = lo.min(v);
                    hi = hi.max(v);
                }
            }
            out.push(lo);
            out.push(hi);
        }
        out
    }
}

/// Frames summarized by one min/max pair at each level of the waveform
/// peak pyramid, finest first. Each level is 4× coarser than the one below,
/// so a waveform at any zoom reads at most ~4 pairs per pixel.
pub const PEAK_LEVELS: [usize; 5] = [32, 128, 512, 2048, 8192];

/// Min/max pairs (interleaved lo, hi; over all channels) for every
/// `PEAK_LEVELS` entry. Level 0 reads the audio once; each coarser level is
/// built from the one below it.
pub fn peak_pyramid(sample: &Sample) -> Vec<Vec<f32>> {
    let n = sample.frames();
    let first = PEAK_LEVELS[0];
    let mut base = Vec::with_capacity(n.div_ceil(first) * 2);
    let mut s = 0;
    while s < n {
        let e = (s + first).min(n);
        let (mut lo, mut hi) = (0.0f32, 0.0f32);
        for ch in &sample.channels {
            for &v in &ch[s..e] {
                lo = lo.min(v);
                hi = hi.max(v);
            }
        }
        base.push(lo);
        base.push(hi);
        s = e;
    }
    let mut levels = Vec::with_capacity(PEAK_LEVELS.len());
    levels.push(base);
    for w in PEAK_LEVELS.windows(2) {
        let ratio = w[1] / w[0];
        let prev = &levels[levels.len() - 1];
        let pairs = prev.len() / 2;
        let mut next = Vec::with_capacity(pairs.div_ceil(ratio) * 2);
        for chunk in prev.chunks(ratio * 2) {
            let (mut lo, mut hi) = (0.0f32, 0.0f32);
            for p in chunk.as_chunks::<2>().0 {
                lo = lo.min(p[0]);
                hi = hi.max(p[1]);
            }
            next.push(lo);
            next.push(hi);
        }
        levels.push(next);
    }
    levels
}

/// Decodes any format symphonia supports (WAV, AIFF, FLAC, MP3,
/// OGG/Vorbis, AAC/MP4) into planar f32. Channels beyond two are mixed
/// down.
pub fn decode_file(path: &Path) -> anyhow::Result<Sample> {
    decode_file_limited(path, None).map(|(s, _)| s)
}

/// [`decode_file`] that stops after `max_secs` of audio; true = the file
/// is longer and was cut there.
pub fn decode_file_limited(path: &Path, max_secs: Option<f64>) -> anyhow::Result<(Sample, bool)> {
    let file = File::open(path)?;
    let mss = MediaSourceStream::new(Box::new(file), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }
    let mut format = symphonia::default::get_probe().probe(
        &hint,
        mss,
        FormatOptions::default(),
        MetadataOptions::default(),
    )?;
    let track = format
        .default_track(TrackType::Audio)
        .ok_or_else(|| anyhow::anyhow!("no audio track"))?;
    let params = track
        .codec_params
        .as_ref()
        .and_then(|p| p.audio())
        .ok_or_else(|| anyhow::anyhow!("unsupported codec"))?;
    let mut decoder =
        symphonia::default::get_codecs().make_audio_decoder(params, &AudioDecoderOptions::default())?;
    let track_id = track.id;

    let mut rate = 0u32;
    let mut src_channels = 0usize;
    let mut left: Vec<f32> = Vec::new();
    let mut right: Vec<f32> = Vec::new();
    let mut scratch: Vec<f32> = Vec::new();
    let mut cut = false;
    loop {
        if let Some(max) = max_secs {
            let limit = (max * rate as f64) as usize;
            if rate > 0 && left.len() >= limit {
                left.truncate(limit);
                right.truncate(limit);
                cut = true;
                break;
            }
        }
        let packet = match format.next_packet() {
            Ok(Some(p)) => p,
            Ok(None) => break,
            Err(SymError::IoError(_)) => break,
            Err(e) => return Err(e.into()),
        };
        if packet.track_id != track_id {
            continue;
        }
        let buf = match decoder.decode(&packet) {
            Ok(b) => b,
            Err(SymError::DecodeError(_)) => continue,
            Err(e) => return Err(e.into()),
        };
        rate = buf.spec().rate();
        let ch = buf.spec().channels().count().max(1);
        src_channels = ch;
        scratch.resize(buf.samples_interleaved(), 0.0);
        buf.copy_to_slice_interleaved(&mut scratch);
        for frame in scratch.chunks_exact(ch) {
            match ch {
                1 => left.push(frame[0]),
                2 => {
                    left.push(frame[0]);
                    right.push(frame[1]);
                }
                _ => {
                    // Downmix: odd channels left, even right.
                    let (mut l, mut r, mut nl, mut nr) = (0.0, 0.0, 0.0, 0.0);
                    for (i, v) in frame.iter().enumerate() {
                        if i % 2 == 0 {
                            l += v;
                            nl += 1.0;
                        } else {
                            r += v;
                            nr += 1.0;
                        }
                    }
                    left.push(l / nl);
                    right.push(r / f32::max(nr, 1.0));
                }
            }
        }
    }
    if left.is_empty() || rate == 0 {
        anyhow::bail!("file contains no audio");
    }
    let channels = if src_channels == 1 { vec![left] } else { vec![left, right] };
    let name = path.file_stem().and_then(|s| s.to_str()).unwrap_or("sample").to_owned();
    Ok((Sample { id: file_sample_id(path), name, sample_rate: rate, channels }, cut))
}

pub fn file_sample_id(path: &Path) -> String {
    format!("file:{}", path.display())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_wav_written_by_hound() {
        let dir = std::env::temp_dir().join(format!("mm6_decode_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("tone.wav");
        let spec = hound::WavSpec { channels: 2, sample_rate: 44100, bits_per_sample: 16, sample_format: hound::SampleFormat::Int };
        let mut w = hound::WavWriter::create(&path, spec).unwrap();
        for i in 0..4410 {
            let v = ((i as f32 * 0.05).sin() * 16000.0) as i16;
            w.write_sample(v).unwrap();
            w.write_sample(-v).unwrap();
        }
        w.finalize().unwrap();

        let s = decode_file(&path).unwrap();
        assert_eq!(s.sample_rate, 44100);
        assert_eq!(s.channels.len(), 2);
        assert_eq!(s.frames(), 4410);
        assert!((s.left()[100] + s.right()[100]).abs() < 1e-3);
        let peaks = s.peaks(10);
        assert_eq!(peaks.len(), 20);
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn peak_pyramid_levels_agree_with_the_audio() {
        // A ramp from −1 to 1 over 100 000 frames plus one spike.
        let n = 100_000usize;
        let mut left: Vec<f32> = (0..n).map(|i| -1.0 + 2.0 * i as f32 / (n - 1) as f32).collect();
        left[70_000] = 1.5;
        let right = vec![0.0; n];
        let s = Sample { id: "r".into(), name: "r".into(), sample_rate: 48_000, channels: vec![left.clone(), right] };
        let levels = peak_pyramid(&s);
        assert_eq!(levels.len(), PEAK_LEVELS.len());
        for (lvl, &size) in levels.iter().zip(PEAK_LEVELS.iter()) {
            assert_eq!(lvl.len(), n.div_ceil(size) * 2, "level {size}");
            // Every pair brackets the audio it summarizes (right is 0).
            for (b, p) in lvl.as_chunks::<2>().0.iter().enumerate() {
                let slice = &left[b * size..((b + 1) * size).min(n)];
                let lo = slice.iter().copied().fold(0.0f32, f32::min);
                let hi = slice.iter().copied().fold(0.0f32, f32::max);
                assert_eq!((p[0], p[1]), (lo, hi), "level {size} pair {b}");
            }
        }
        // The spike survives at the coarsest level.
        let coarse = &levels[PEAK_LEVELS.len() - 1];
        assert_eq!(coarse[(70_000 / 8192) * 2 + 1], 1.5);
        let empty = Sample { id: "e".into(), name: "e".into(), sample_rate: 48_000, channels: vec![vec![]] };
        assert!(peak_pyramid(&empty).iter().all(|l| l.is_empty()));
    }
}
