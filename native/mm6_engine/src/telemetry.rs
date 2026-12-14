//! Lock-free state the audio thread publishes for the UI (~60 Hz reader).

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};

use crate::song::NUM_INSERTS;

#[derive(Default)]
pub struct MeterCell {
    peak_l: AtomicU32,
    peak_r: AtomicU32,
    rms_l: AtomicU32,
    rms_r: AtomicU32,
}

impl MeterCell {
    /// Audio thread: peaks accumulate (max) until the reader takes them.
    #[inline]
    pub fn publish(&self, peak_l: f32, peak_r: f32, rms_l: f32, rms_r: f32) {
        // Non-negative f32 values order the same as their bit patterns.
        self.peak_l.fetch_max(peak_l.max(0.0).to_bits(), Ordering::Relaxed);
        self.peak_r.fetch_max(peak_r.max(0.0).to_bits(), Ordering::Relaxed);
        self.rms_l.store(rms_l.to_bits(), Ordering::Relaxed);
        self.rms_r.store(rms_r.to_bits(), Ordering::Relaxed);
    }

    /// Reader: returns (peak_l, peak_r, rms_l, rms_r) and resets peaks.
    pub fn take(&self) -> [f32; 4] {
        [
            f32::from_bits(self.peak_l.swap(0, Ordering::Relaxed)),
            f32::from_bits(self.peak_r.swap(0, Ordering::Relaxed)),
            f32::from_bits(self.rms_l.load(Ordering::Relaxed)),
            f32::from_bits(self.rms_r.load(Ordering::Relaxed)),
        ]
    }
}

pub struct Telemetry {
    position: AtomicU64,
    playing: AtomicBool,
    count_in: AtomicBool,
    cpu: AtomicU32,
    voices: AtomicU32,
    pub meters: [MeterCell; NUM_INSERTS],
}

impl Default for Telemetry {
    fn default() -> Self {
        Self {
            position: AtomicU64::new(0f64.to_bits()),
            playing: AtomicBool::new(false),
            count_in: AtomicBool::new(false),
            cpu: AtomicU32::new(0),
            voices: AtomicU32::new(0),
            meters: std::array::from_fn(|_| MeterCell::default()),
        }
    }
}

impl Telemetry {
    pub fn set_transport(&self, position_ticks: f64, playing: bool, count_in: bool) {
        self.position.store(position_ticks.to_bits(), Ordering::Relaxed);
        self.playing.store(playing, Ordering::Relaxed);
        self.count_in.store(count_in, Ordering::Relaxed);
    }

    pub fn position(&self) -> f64 {
        f64::from_bits(self.position.load(Ordering::Relaxed))
    }

    pub fn playing(&self) -> bool {
        self.playing.load(Ordering::Relaxed)
    }

    pub fn count_in(&self) -> bool {
        self.count_in.load(Ordering::Relaxed)
    }

    pub fn set_cpu(&self, load: f32) {
        self.cpu.store(load.to_bits(), Ordering::Relaxed);
    }

    pub fn cpu(&self) -> f32 {
        f32::from_bits(self.cpu.load(Ordering::Relaxed))
    }

    pub fn set_voices(&self, n: u32) {
        self.voices.store(n, Ordering::Relaxed);
    }

    pub fn voices(&self) -> u32 {
        self.voices.load(Ordering::Relaxed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn peaks_accumulate_until_taken() {
        let m = MeterCell::default();
        m.publish(0.2, 0.1, 0.05, 0.05);
        m.publish(0.5, 0.05, 0.1, 0.1);
        let v = m.take();
        assert_eq!(v[0], 0.5);
        assert_eq!(v[1], 0.1);
        assert_eq!(v[2], 0.1);
        assert_eq!(m.take()[0], 0.0);
    }
}
