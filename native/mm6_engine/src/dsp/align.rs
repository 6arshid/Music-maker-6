//! A fixed stereo delay of whole frames, for keeping signals in step that
//! took paths of different latency. It knows when nothing but silence is
//! left in it, so whoever feeds it may stop.

pub struct Line {
    l: Vec<f32>,
    r: Vec<f32>,
    pos: usize,
    /// Silent frames since the last sound went in (no more than the length).
    quiet: usize,
}

impl Line {
    /// Delays by `len` ≥ 1 frames.
    pub fn new(len: usize) -> Self {
        let len = len.max(1);
        Self { l: vec![0.0; len], r: vec![0.0; len], pos: 0, quiet: len }
    }

    #[allow(clippy::len_without_is_empty)] // never empty
    pub fn len(&self) -> usize {
        self.l.len()
    }

    /// Nothing is left to come out.
    pub fn silent(&self) -> bool {
        self.quiet >= self.l.len()
    }

    /// Delays `l` and `r` (equal lengths) in place.
    pub fn run(&mut self, l: &mut [f32], r: &mut [f32]) {
        let len = self.l.len();
        for (a, b) in l.iter_mut().zip(r.iter_mut()) {
            self.quiet = if *a == 0.0 && *b == 0.0 { (self.quiet + 1).min(len) } else { 0 };
            std::mem::swap(a, &mut self.l[self.pos]);
            std::mem::swap(b, &mut self.r[self.pos]);
            self.pos += 1;
            if self.pos == len {
                self.pos = 0;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn delays_by_exactly_its_length_whatever_the_block() {
        for len in [1, 23, 256, 1000] {
            let mut line = Line::new(len);
            assert!(line.silent());
            let mut out = Vec::new();
            let mut t = 0usize;
            for n in [100, 1, 256, 7, 256, 256, 256] {
                let mut l: Vec<f32> = (t..t + n).map(|i| if i == 5 { 1.0 } else { 0.0 }).collect();
                let mut r: Vec<f32> = l.iter().map(|x| -x).collect();
                line.run(&mut l, &mut r);
                assert!(l.iter().zip(&r).all(|(a, b)| *a == -*b));
                out.extend(l);
                t += n;
                assert_eq!(line.silent(), t >= 6 + len, "len {len} at {t}");
            }
            let hits: Vec<usize> = out.iter().enumerate().filter(|(_, x)| **x != 0.0).map(|(i, _)| i).collect();
            assert_eq!(hits, if 5 + len < t { vec![5 + len] } else { vec![] });
        }
    }
}
