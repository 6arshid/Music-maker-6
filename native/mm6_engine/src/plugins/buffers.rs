//! The audio buffers of one direction of a plugin, laid out the way every
//! plugin format reads them: one pointer per channel, channels grouped into
//! ports (CLAP), buses (VST3) or all in a row (VST2).

use std::ptr::null_mut;

use crate::engine::BLOCK;

/// Channels of one port we make room for; a plugin that wants more does
/// not fit a stereo mixer.
pub const MAX_PORT_CHANNELS: u32 = 64;
pub const MAX_PORTS: u32 = 64;

/// The pointers in `channels` lead into `data`; their storage never moves
/// after `new`.
pub struct Buffers {
    data: Vec<f32>,
    channels: Vec<*mut f32>,
    /// Port → (first channel, channel count).
    layout: Vec<(usize, usize)>,
    pub main: Option<usize>,
}

impl Buffers {
    pub fn new(counts: &[u32], main: Option<usize>) -> Self {
        let total: usize = counts.iter().map(|c| *c as usize).sum();
        let mut data = vec![0.0f32; total * BLOCK];
        let base = data.as_mut_ptr();
        // SAFETY: every offset is inside `data`.
        let channels: Vec<*mut f32> = (0..total).map(|c| unsafe { base.add(c * BLOCK) }).collect();
        let mut layout = Vec::new();
        let mut first = 0usize;
        for c in counts.iter().map(|c| *c as usize) {
            layout.push((first, c));
            first += c;
        }
        Self { data, channels, layout, main }
    }

    /// The channel pointers of port `p`; null when it has none.
    pub fn pointers(&mut self, p: usize) -> *mut *mut f32 {
        let (first, count) = self.layout[p];
        if count == 0 {
            null_mut()
        } else {
            // SAFETY: `first + count` ≤ the number of channels.
            unsafe { self.channels.as_mut_ptr().add(first) }
        }
    }

    pub fn clear(&mut self) {
        self.data.fill(0.0);
    }

    fn channel(&mut self, c: usize, n: usize) -> &mut [f32] {
        &mut self.data[c * BLOCK..c * BLOCK + n]
    }

    /// Writes a stereo signal into port `p` (mono ports get the middle).
    pub fn feed(&mut self, p: usize, l: &[f32], r: &[f32]) {
        let (first, count) = self.layout[p];
        let n = l.len();
        match count {
            0 => {}
            1 => {
                for (x, (a, b)) in self.channel(first, n).iter_mut().zip(l.iter().zip(r)) {
                    *x = 0.5 * (a + b);
                }
            }
            _ => {
                self.channel(first, n).copy_from_slice(l);
                self.channel(first + 1, n).copy_from_slice(r);
            }
        }
    }

    /// Writes a stereo signal into channels `from` and `from + 1` of port
    /// `p`, if it has both.
    pub fn feed_from(&mut self, p: usize, from: usize, l: &[f32], r: &[f32]) {
        let (first, count) = self.layout[p];
        if count >= from + 2 {
            self.channel(first + from, l.len()).copy_from_slice(l);
            self.channel(first + from + 1, r.len()).copy_from_slice(r);
        }
    }

    /// Reads port `p` as stereo (a port without channels changes nothing).
    pub fn read(&mut self, p: usize, l: &mut [f32], r: &mut [f32]) {
        let (first, count) = self.layout[p];
        let n = l.len();
        match count {
            0 => {}
            1 => {
                l.copy_from_slice(self.channel(first, n));
                r.copy_from_slice(l);
            }
            _ => {
                l.copy_from_slice(self.channel(first, n));
                r.copy_from_slice(self.channel(first + 1, n));
            }
        }
    }
}
