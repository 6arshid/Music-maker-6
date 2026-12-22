//! Our own FLAC encoder, used by audio export. Lossless: fixed
//! predictors (orders 0–4) with Rice-coded residuals in up to 256
//! partitions, constant and verbatim subframes, and per-frame choice of
//! stereo decorrelation (left/right, left/side, side/right, mid/side).
//! Frames carry CRC-8 / CRC-16; STREAMINFO carries the stream's MD5 and
//! is filled in when the stream is finished.
//!
//! Not real-time code: it allocates freely and runs on the export thread.

use std::io::{self, Seek, SeekFrom, Write};

/// Samples per channel in every frame but the last.
pub const BLOCK_SIZE: usize = 4096;
const MAX_PARTITION_ORDER: u32 = 8;
const MAX_FIXED_ORDER: usize = 4;
/// Largest Rice parameter of the 4-bit (14) and 5-bit (30) codings.
const RICE_MAX_4: u32 = 14;
const RICE_MAX_5: u32 = 30;

/// Streaming FLAC writer for 1–2 channels at 16 or 24 bits.
pub struct FlacWriter<W: Write + Seek> {
    out: W,
    sample_rate: u32,
    channels: usize,
    bits: u32,
    /// Pending samples per channel (less than a block).
    pending: Vec<Vec<i32>>,
    frame_number: u64,
    total_samples: u64,
    min_frame: u32,
    max_frame: u32,
    md5: Md5,
    md5_scratch: Vec<u8>,
    /// Where STREAMINFO starts in the output.
    info_at: u64,
    scratch: Scratch,
}

#[derive(Default)]
struct Scratch {
    mid: Vec<i32>,
    side: Vec<i32>,
    residual: Vec<u32>,
    frame: BitWriter,
}

impl<W: Write + Seek> FlacWriter<W> {
    /// Writes the stream header. `tags` become Vorbis comments
    /// (`("TITLE", "…")`).
    pub fn new(mut out: W, sample_rate: u32, channels: usize, bits: u32, tags: &[(&str, &str)]) -> io::Result<Self> {
        if !(1..=2).contains(&channels) || !(bits == 16 || bits == 24) || sample_rate == 0 || sample_rate >= 1 << 20 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "unsupported FLAC format"));
        }
        let start = out.stream_position()?;
        out.write_all(b"fLaC")?;
        // STREAMINFO (not last), filled in by finish().
        out.write_all(&[0x00, 0, 0, 34])?;
        out.write_all(&[0u8; 34])?;
        // VORBIS_COMMENT (last metadata block).
        let mut vc = Vec::new();
        let vendor = b"Edner records 6";
        vc.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
        vc.extend_from_slice(vendor);
        vc.extend_from_slice(&(tags.len() as u32).to_le_bytes());
        for (k, v) in tags {
            let entry = format!("{k}={v}");
            vc.extend_from_slice(&(entry.len() as u32).to_le_bytes());
            vc.extend_from_slice(entry.as_bytes());
        }
        let len = vc.len() as u32;
        out.write_all(&[0x80 | 4, (len >> 16) as u8, (len >> 8) as u8, len as u8])?;
        out.write_all(&vc)?;
        Ok(Self {
            out,
            sample_rate,
            channels,
            bits,
            pending: vec![Vec::with_capacity(BLOCK_SIZE); channels],
            frame_number: 0,
            total_samples: 0,
            min_frame: u32::MAX,
            max_frame: 0,
            md5: Md5::new(),
            md5_scratch: Vec::new(),
            info_at: start + 8,
            scratch: Scratch::default(),
        })
    }

    /// Appends interleaved samples (values must fit the bit depth).
    pub fn write(&mut self, interleaved: &[i32]) -> io::Result<()> {
        let ch = self.channels;
        let bytes = (self.bits / 8) as usize;
        let lim = 1i32 << (self.bits - 1);
        self.md5_scratch.clear();
        for frame in interleaved.chunks_exact(ch) {
            for (c, &s) in frame.iter().enumerate() {
                let s = s.clamp(-lim, lim - 1);
                self.md5_scratch.extend_from_slice(&s.to_le_bytes()[..bytes]);
                self.pending[c].push(s);
            }
            if self.pending[0].len() == BLOCK_SIZE {
                self.md5.update(&self.md5_scratch);
                self.md5_scratch.clear();
                self.flush_block()?;
            }
        }
        self.md5.update(&self.md5_scratch);
        Ok(())
    }

    /// Writes the last (short) frame and the final STREAMINFO.
    pub fn finish(mut self) -> io::Result<W> {
        if !self.pending[0].is_empty() {
            self.flush_block()?;
        }
        let end = self.out.stream_position()?;
        let md5 = self.md5.finish();
        let mut info = BitWriter::default();
        info.write(BLOCK_SIZE as u64, 16);
        info.write(BLOCK_SIZE as u64, 16);
        let (min_frame, max_frame) = if self.max_frame == 0 { (0, 0) } else { (self.min_frame, self.max_frame) };
        info.write(min_frame as u64, 24);
        info.write(max_frame as u64, 24);
        info.write(self.sample_rate as u64, 20);
        info.write(self.channels as u64 - 1, 3);
        info.write(self.bits as u64 - 1, 5);
        info.write(self.total_samples >> 32, 4);
        info.write(self.total_samples & 0xFFFF_FFFF, 32);
        let mut bytes = info.into_bytes();
        bytes.extend_from_slice(&md5);
        debug_assert_eq!(bytes.len(), 34);
        self.out.seek(SeekFrom::Start(self.info_at))?;
        self.out.write_all(&bytes)?;
        self.out.seek(SeekFrom::Start(end))?;
        self.out.flush()?;
        Ok(self.out)
    }

    fn flush_block(&mut self) -> io::Result<()> {
        let n = self.pending[0].len();
        let Self { pending, scratch, bits, channels, sample_rate, frame_number, .. } = self;
        let bps = *bits;
        let bw = &mut scratch.frame;
        bw.clear();

        // Channel assignment: the cheapest pair by estimated size.
        let (code, assign) = if *channels == 1 {
            (0b0000, Assign::Independent)
        } else {
            let (l, r) = (&pending[0], &pending[1]);
            scratch.mid.clear();
            scratch.side.clear();
            for i in 0..n {
                scratch.mid.push((l[i] + r[i]) >> 1);
                scratch.side.push(l[i] - r[i]);
            }
            let cl = estimate_bits(l);
            let cr = estimate_bits(r);
            let cm = estimate_bits(&scratch.mid);
            let cs = estimate_bits(&scratch.side);
            let options = [
                (cl + cr, 0b0001, Assign::Independent),
                (cl + cs, 0b1000, Assign::LeftSide),
                (cs + cr, 0b1001, Assign::SideRight),
                (cm + cs, 0b1010, Assign::MidSide),
            ];
            let best = options.iter().min_by(|a, b| a.0.total_cmp(&b.0)).expect("four options");
            (best.1, best.2)
        };

        // Frame header.
        bw.write(0b11_1111_1111_1110, 14);
        bw.write(0, 1);
        bw.write(0, 1);
        let (bs_code, bs_extra) = match n {
            BLOCK_SIZE => (0b1100, None),
            1..=256 => (0b0110, Some((n as u64 - 1, 8))),
            _ => (0b0111, Some((n as u64 - 1, 16))),
        };
        bw.write(bs_code, 4);
        bw.write(sample_rate_code(*sample_rate), 4);
        bw.write(code, 4);
        bw.write(if bps == 16 { 0b100 } else { 0b110 }, 3);
        bw.write(0, 1);
        write_utf8(bw, *frame_number);
        if let Some((v, b)) = bs_extra {
            bw.write(v, b);
        }
        let crc = crc8(bw.bytes());
        bw.write(crc as u64, 8);

        // Subframes.
        let res = &mut scratch.residual;
        match assign {
            Assign::Independent => {
                for ch in pending.iter() {
                    encode_subframe(bw, ch, bps, res);
                }
            }
            Assign::LeftSide => {
                encode_subframe(bw, &pending[0], bps, res);
                encode_subframe(bw, &scratch.side, bps + 1, res);
            }
            Assign::SideRight => {
                encode_subframe(bw, &scratch.side, bps + 1, res);
                encode_subframe(bw, &pending[1], bps, res);
            }
            Assign::MidSide => {
                encode_subframe(bw, &scratch.mid, bps, res);
                encode_subframe(bw, &scratch.side, bps + 1, res);
            }
        }
        bw.align();
        let crc = crc16(bw.bytes());
        bw.write(crc as u64, 16);

        let bytes = bw.bytes();
        self.out.write_all(bytes)?;
        let size = bytes.len() as u32;
        self.min_frame = self.min_frame.min(size);
        self.max_frame = self.max_frame.max(size);
        self.frame_number += 1;
        self.total_samples += n as u64;
        for ch in self.pending.iter_mut() {
            ch.clear();
        }
        Ok(())
    }
}

#[derive(Clone, Copy)]
enum Assign {
    Independent,
    LeftSide,
    SideRight,
    MidSide,
}

fn sample_rate_code(sr: u32) -> u64 {
    match sr {
        88_200 => 0b0001,
        176_400 => 0b0010,
        192_000 => 0b0011,
        8_000 => 0b0100,
        16_000 => 0b0101,
        22_050 => 0b0110,
        24_000 => 0b0111,
        32_000 => 0b1000,
        44_100 => 0b1001,
        48_000 => 0b1010,
        96_000 => 0b1011,
        // Taken from STREAMINFO.
        _ => 0b0000,
    }
}

/// The frame number in FLAC's UTF-8-like coding.
fn write_utf8(bw: &mut BitWriter, v: u64) {
    if v < 0x80 {
        bw.write(v, 8);
        return;
    }
    let len = match v {
        0..=0x7FF => 2,
        0x800..=0xFFFF => 3,
        0x1_0000..=0x1F_FFFF => 4,
        0x20_0000..=0x3FF_FFFF => 5,
        _ => 6,
    };
    let lead_bits = 7 - len;
    let shift = 6 * (len - 1);
    let lead = (0xFFu64 << (8 - len)) & 0xFF;
    bw.write(lead | ((v >> shift) & ((1 << lead_bits) - 1)), 8);
    for i in (0..len - 1).rev() {
        bw.write(0x80 | ((v >> (6 * i)) & 0x3F), 8);
    }
}

/// Residual magnitude sums of fixed predictors 0..=4 over the same span.
fn fixed_sums(x: &[i32]) -> [u64; MAX_FIXED_ORDER + 1] {
    let mut sums = [0u64; MAX_FIXED_ORDER + 1];
    if x.len() <= MAX_FIXED_ORDER {
        return sums;
    }
    let mut p1 = x[3] as i64 - x[2] as i64;
    let mut p2 = p1 - (x[2] as i64 - x[1] as i64);
    let mut p3 = p2 - ((x[2] as i64 - x[1] as i64) - (x[1] as i64 - x[0] as i64));
    for i in MAX_FIXED_ORDER..x.len() {
        let e0 = x[i] as i64;
        let e1 = e0 - x[i - 1] as i64;
        let e2 = e1 - p1;
        let e3 = e2 - p2;
        let e4 = e3 - p3;
        sums[0] += e0.unsigned_abs();
        sums[1] += e1.unsigned_abs();
        sums[2] += e2.unsigned_abs();
        sums[3] += e3.unsigned_abs();
        sums[4] += e4.unsigned_abs();
        p1 = e1;
        p2 = e2;
        p3 = e3;
    }
    sums
}

fn best_fixed_order(x: &[i32]) -> usize {
    if x.len() <= MAX_FIXED_ORDER {
        return 0;
    }
    let sums = fixed_sums(x);
    let mut best = 0;
    for o in 1..=MAX_FIXED_ORDER {
        if sums[o] < sums[best] {
            best = o;
        }
    }
    best
}

/// Rough coded size of one channel, for choosing the stereo mode.
fn estimate_bits(x: &[i32]) -> f64 {
    let n = x.len().max(1) as f64;
    if x.len() <= MAX_FIXED_ORDER {
        return n * 32.0;
    }
    let sums = fixed_sums(x);
    let best = *sums.iter().min().expect("five sums") as f64;
    let mean = best / n;
    n * (1.0 + mean.max(1.0).log2())
}

#[inline]
fn zigzag(r: i64) -> u32 {
    ((r << 1) ^ (r >> 63)) as u32
}

/// Fixed-predictor residuals of `x` (zigzag-folded) into `out`.
fn fixed_residual(x: &[i32], order: usize, out: &mut Vec<u32>) {
    out.clear();
    for i in order..x.len() {
        let s = |k: usize| x[i - k] as i64;
        let r = match order {
            0 => s(0),
            1 => s(0) - s(1),
            2 => s(0) - 2 * s(1) + s(2),
            3 => s(0) - 3 * s(1) + 3 * s(2) - s(3),
            _ => s(0) - 4 * s(1) + 6 * s(2) - 4 * s(3) + s(4),
        };
        out.push(zigzag(r));
    }
}

/// Best Rice parameter for `count` values summing to `sum`, and its
/// estimated cost in bits.
fn rice_param(sum: u64, count: u64) -> (u32, u64) {
    if count == 0 {
        return (0, 0);
    }
    let mean = sum / count;
    let k0 = if mean == 0 { 0 } else { 63 - mean.leading_zeros() };
    let cost = |k: u32| count * (k as u64 + 1) + (sum >> k);
    let mut best = (k0.min(RICE_MAX_5), cost(k0.min(RICE_MAX_5)));
    for k in [k0.saturating_sub(1), k0 + 1] {
        let k = k.min(RICE_MAX_5);
        let c = cost(k);
        if c < best.1 {
            best = (k, c);
        }
    }
    best
}

/// Partition order and Rice parameters for a residual of a block of `n`
/// samples after an order-`order` predictor.
struct RicePlan {
    order: u32,
    params: Vec<u32>,
    method: u32,
    bits: u64,
}

fn plan_residual(res: &[u32], n: usize, order: usize) -> RicePlan {
    let mut max_po = 0u32;
    while max_po < MAX_PARTITION_ORDER && n.is_multiple_of(1 << (max_po + 1)) && (n >> (max_po + 1)) > order {
        max_po += 1;
    }
    // Sums at the finest level, merged pairwise for coarser ones.
    let parts = 1usize << max_po;
    let psize = n >> max_po;
    let mut sums = vec![0u64; parts];
    let mut counts = vec![0u64; parts];
    let mut idx = 0usize;
    for p in 0..parts {
        let len = if p == 0 { psize - order } else { psize };
        sums[p] = res[idx..idx + len].iter().map(|&u| u as u64).sum();
        counts[p] = len as u64;
        idx += len;
    }
    let mut best: Option<(u64, u32, Vec<u32>)> = None;
    let mut po = max_po;
    loop {
        let mut total = 0u64;
        let mut params = Vec::with_capacity(sums.len());
        for (s, c) in sums.iter().zip(&counts) {
            let (k, cost) = rice_param(*s, *c);
            params.push(k);
            total += cost;
        }
        let wide = params.iter().any(|&k| k > RICE_MAX_4);
        total += sums.len() as u64 * if wide { 5 } else { 4 };
        if best.as_ref().is_none_or(|b| total < b.0) {
            best = Some((total, po, params));
        }
        if po == 0 {
            break;
        }
        po -= 1;
        sums = sums.chunks(2).map(|c| c[0] + c[1]).collect();
        counts = counts.chunks(2).map(|c| c[0] + c[1]).collect();
    }
    let (_, order_p, params) = best.expect("at least one level");
    // Exact size of the chosen coding.
    let psize = n >> order_p;
    let wide = params.iter().any(|&k| k > RICE_MAX_4);
    let mut bits = 2 + 4 + params.len() as u64 * if wide { 5 } else { 4 };
    let mut idx = 0usize;
    for (p, &k) in params.iter().enumerate() {
        let len = if p == 0 { psize - order } else { psize };
        for &u in &res[idx..idx + len] {
            bits += (u >> k) as u64 + 1 + k as u64;
        }
        idx += len;
    }
    RicePlan { order: order_p, params, method: wide as u32, bits }
}

fn encode_subframe(bw: &mut BitWriter, x: &[i32], bps: u32, res: &mut Vec<u32>) {
    let n = x.len();
    if x.iter().all(|&v| v == x[0]) {
        bw.write(0, 8); // padding, CONSTANT, no wasted bits
        bw.write_signed(x[0], bps);
        return;
    }
    let order = best_fixed_order(x);
    fixed_residual(x, order, res);
    let plan = plan_residual(res, n, order);
    let fixed_bits = 8 + (order as u64) * bps as u64 + plan.bits;
    let verbatim_bits = 8 + n as u64 * bps as u64;
    if fixed_bits >= verbatim_bits {
        bw.write(0b0000_0010, 8); // VERBATIM
        for &v in x {
            bw.write_signed(v, bps);
        }
        return;
    }
    bw.write(0b0001_0000 | ((order as u64) << 1), 8); // FIXED, order
    for &v in &x[..order] {
        bw.write_signed(v, bps);
    }
    bw.write(plan.method as u64, 2);
    bw.write(plan.order as u64, 4);
    let pbits = if plan.method == 1 { 5 } else { 4 };
    let psize = n >> plan.order;
    let mut idx = 0usize;
    for (p, &k) in plan.params.iter().enumerate() {
        bw.write(k as u64, pbits);
        let len = if p == 0 { psize - order } else { psize };
        for &u in &res[idx..idx + len] {
            bw.write_unary((u >> k) as u64);
            if k > 0 {
                bw.write((u & ((1u32 << k) - 1)) as u64, k);
            }
        }
        idx += len;
    }
}

// ---- bit writer --------------------------------------------------------------

/// MSB-first bit writer.
#[derive(Default)]
struct BitWriter {
    bytes: Vec<u8>,
    acc: u64,
    n: u32,
}

impl BitWriter {
    fn clear(&mut self) {
        self.bytes.clear();
        self.acc = 0;
        self.n = 0;
    }

    /// Writes the low `bits` (≤ 32) bits of `v`.
    #[inline]
    fn write(&mut self, v: u64, bits: u32) {
        debug_assert!(bits <= 32);
        if bits == 0 {
            return;
        }
        self.acc = (self.acc << bits) | (v & ((1u64 << bits) - 1));
        self.n += bits;
        while self.n >= 8 {
            self.n -= 8;
            self.bytes.push((self.acc >> self.n) as u8);
        }
        self.acc &= (1u64 << self.n) - 1;
    }

    #[inline]
    fn write_signed(&mut self, v: i32, bits: u32) {
        self.write(v as i64 as u64, bits);
    }

    /// `q` zero bits, then a one.
    #[inline]
    fn write_unary(&mut self, mut q: u64) {
        while q >= 32 {
            self.write(0, 32);
            q -= 32;
        }
        self.write(1, q as u32 + 1);
    }

    fn align(&mut self) {
        if self.n > 0 {
            self.write(0, 8 - self.n);
        }
    }

    /// The whole bytes written so far.
    fn bytes(&self) -> &[u8] {
        &self.bytes
    }

    fn into_bytes(mut self) -> Vec<u8> {
        self.align();
        self.bytes
    }
}

// ---- checksums ---------------------------------------------------------------

const fn crc8_table() -> [u8; 256] {
    let mut t = [0u8; 256];
    let mut i = 0;
    while i < 256 {
        let mut c = i as u8;
        let mut j = 0;
        while j < 8 {
            c = if c & 0x80 != 0 { (c << 1) ^ 0x07 } else { c << 1 };
            j += 1;
        }
        t[i] = c;
        i += 1;
    }
    t
}

const fn crc16_table() -> [u16; 256] {
    let mut t = [0u16; 256];
    let mut i = 0;
    while i < 256 {
        let mut c = (i as u16) << 8;
        let mut j = 0;
        while j < 8 {
            c = if c & 0x8000 != 0 { (c << 1) ^ 0x8005 } else { c << 1 };
            j += 1;
        }
        t[i] = c;
        i += 1;
    }
    t
}

static CRC8: [u8; 256] = crc8_table();
static CRC16: [u16; 256] = crc16_table();

fn crc8(data: &[u8]) -> u8 {
    data.iter().fold(0u8, |c, &b| CRC8[(c ^ b) as usize])
}

fn crc16(data: &[u8]) -> u16 {
    data.iter().fold(0u16, |c, &b| (c << 8) ^ CRC16[((c >> 8) as u8 ^ b) as usize])
}

/// MD5 (RFC 1321), for the STREAMINFO signature.
pub struct Md5 {
    state: [u32; 4],
    buf: [u8; 64],
    len: usize,
    total: u64,
}

const MD5_S: [u32; 64] = [
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 4,
    11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
];

const MD5_K: [u32; 64] = [
    0xd76a_a478, 0xe8c7_b756, 0x2420_70db, 0xc1bd_ceee, 0xf57c_0faf, 0x4787_c62a, 0xa830_4613, 0xfd46_9501, 0x6980_98d8,
    0x8b44_f7af, 0xffff_5bb1, 0x895c_d7be, 0x6b90_1122, 0xfd98_7193, 0xa679_438e, 0x49b4_0821, 0xf61e_2562, 0xc040_b340,
    0x265e_5a51, 0xe9b6_c7aa, 0xd62f_105d, 0x0244_1453, 0xd8a1_e681, 0xe7d3_fbc8, 0x21e1_cde6, 0xc337_07d6, 0xf4d5_0d87,
    0x455a_14ed, 0xa9e3_e905, 0xfcef_a3f8, 0x676f_02d9, 0x8d2a_4c8a, 0xfffa_3942, 0x8771_f681, 0x6d9d_6122, 0xfde5_380c,
    0xa4be_ea44, 0x4bde_cfa9, 0xf6bb_4b60, 0xbebf_bc70, 0x289b_7ec6, 0xeaa1_27fa, 0xd4ef_3085, 0x0488_1d05, 0xd9d4_d039,
    0xe6db_99e5, 0x1fa2_7cf8, 0xc4ac_5665, 0xf429_2244, 0x432a_ff97, 0xab94_23a7, 0xfc93_a039, 0x655b_59c3, 0x8f0c_cc92,
    0xffef_f47d, 0x8584_5dd1, 0x6fa8_7e4f, 0xfe2c_e6e0, 0xa301_4314, 0x4e08_11a1, 0xf753_7e82, 0xbd3a_f235, 0x2ad7_d2bb,
    0xeb86_d391,
];

impl Default for Md5 {
    fn default() -> Self {
        Self::new()
    }
}

impl Md5 {
    pub fn new() -> Self {
        Self { state: [0x6745_2301, 0xefcd_ab89, 0x98ba_dcfe, 0x1032_5476], buf: [0; 64], len: 0, total: 0 }
    }

    pub fn update(&mut self, mut data: &[u8]) {
        self.total += data.len() as u64;
        if self.len > 0 {
            let take = (64 - self.len).min(data.len());
            self.buf[self.len..self.len + take].copy_from_slice(&data[..take]);
            self.len += take;
            data = &data[take..];
            if self.len < 64 {
                return;
            }
            let block = self.buf;
            self.block(&block);
            self.len = 0;
        }
        let (blocks, rest) = data.as_chunks::<64>();
        for b in blocks {
            self.block(b);
        }
        self.buf[..rest.len()].copy_from_slice(rest);
        self.len = rest.len();
    }

    pub fn finish(mut self) -> [u8; 16] {
        let bits = self.total.wrapping_mul(8);
        let mut pad = vec![0x80u8];
        let fill = (64 + 56 - (self.len + 1) % 64) % 64;
        pad.resize(1 + fill, 0);
        pad.extend_from_slice(&bits.to_le_bytes());
        let total = self.total;
        self.update(&pad);
        self.total = total;
        debug_assert_eq!(self.len, 0);
        let mut out = [0u8; 16];
        for (i, s) in self.state.iter().enumerate() {
            out[i * 4..i * 4 + 4].copy_from_slice(&s.to_le_bytes());
        }
        out
    }

    fn block(&mut self, chunk: &[u8; 64]) {
        let mut m = [0u32; 16];
        for (i, w) in m.iter_mut().enumerate() {
            *w = u32::from_le_bytes([chunk[i * 4], chunk[i * 4 + 1], chunk[i * 4 + 2], chunk[i * 4 + 3]]);
        }
        let [mut a, mut b, mut c, mut d] = self.state;
        for i in 0..64 {
            let (f, g) = match i / 16 {
                0 => ((b & c) | (!b & d), i),
                1 => ((d & b) | (!d & c), (5 * i + 1) % 16),
                2 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | !d), (7 * i) % 16),
            };
            let f = f.wrapping_add(a).wrapping_add(MD5_K[i]).wrapping_add(m[g]);
            a = d;
            d = c;
            c = b;
            b = b.wrapping_add(f.rotate_left(MD5_S[i]));
        }
        self.state[0] = self.state[0].wrapping_add(a);
        self.state[1] = self.state[1].wrapping_add(b);
        self.state[2] = self.state[2].wrapping_add(c);
        self.state[3] = self.state[3].wrapping_add(d);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::File;
    use std::io::BufWriter;
    use std::path::Path;

    use symphonia::core::codecs::audio::AudioDecoderOptions;
    use symphonia::core::formats::probe::Hint;
    use symphonia::core::formats::{FormatOptions, TrackType};
    use symphonia::core::io::MediaSourceStream;
    use symphonia::core::meta::MetadataOptions;

    fn hex(d: [u8; 16]) -> String {
        d.iter().map(|b| format!("{b:02x}")).collect()
    }

    fn md5_of(data: &[u8]) -> String {
        let mut m = Md5::new();
        m.update(data);
        hex(m.finish())
    }

    #[test]
    fn md5_matches_reference_vectors() {
        assert_eq!(md5_of(b""), "d41d8cd98f00b204e9800998ecf8427e");
        assert_eq!(md5_of(b"abc"), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(md5_of(b"The quick brown fox jumps over the lazy dog"), "9e107d9d372bb6826bd81d3542a419d6");
        let long: Vec<u8> = (0..1000u32).map(|i| (i * 7 % 251) as u8).collect();
        // Fed in odd pieces it must give the same digest.
        let mut m = Md5::new();
        for c in long.chunks(37) {
            m.update(c);
        }
        assert_eq!(hex(m.finish()), md5_of(&long));
        assert_eq!(
            md5_of(b"12345678901234567890123456789012345678901234567890123456789012345678901234567890"),
            "57edf4a22be3c955ac49da2e2107b67a"
        );
    }

    #[test]
    fn crcs_match_known_values() {
        // CRC-8/SMBUS and CRC-16/UMTS (FLAC's) of "123456789".
        assert_eq!(crc8(b"123456789"), 0xF4);
        assert_eq!(crc16(b"123456789"), 0xFEE8);
    }

    #[test]
    fn utf8_frame_numbers() {
        for (v, want) in [(0u64, vec![0x00]), (0x7F, vec![0x7F]), (0x80, vec![0xC2, 0x80]), (0x7FF, vec![0xDF, 0xBF]), (0x800, vec![0xE0, 0xA0, 0x80])] {
            let mut bw = BitWriter::default();
            write_utf8(&mut bw, v);
            assert_eq!(bw.into_bytes(), want, "{v:#x}");
        }
    }

    /// Decodes a FLAC file with symphonia: (rate, channels, interleaved
    /// samples as f32, MD5 verified).
    fn decode(path: &Path) -> (u32, usize, Vec<f32>, Option<bool>) {
        let mss = MediaSourceStream::new(Box::new(File::open(path).unwrap()), Default::default());
        let mut hint = Hint::new();
        hint.with_extension("flac");
        let mut format =
            symphonia::default::get_probe().probe(&hint, mss, FormatOptions::default(), MetadataOptions::default()).unwrap();
        let track = format.default_track(TrackType::Audio).unwrap();
        let params = track.codec_params.as_ref().and_then(|p| p.audio()).unwrap().clone();
        let mut opts = AudioDecoderOptions::default();
        opts.verify = true;
        let mut dec = symphonia::default::get_codecs().make_audio_decoder(&params, &opts).unwrap();
        let mut out = Vec::new();
        let mut rate = 0;
        let mut channels = 0;
        let mut scratch: Vec<f32> = Vec::new();
        while let Ok(Some(p)) = format.next_packet() {
            let buf = dec.decode(&p).unwrap();
            rate = buf.spec().rate();
            channels = buf.spec().channels().count();
            scratch.resize(buf.samples_interleaved(), 0.0);
            buf.copy_to_slice_interleaved(&mut scratch);
            out.extend_from_slice(&scratch);
        }
        let verified = dec.finalize().verify_ok;
        (rate, channels, out, verified)
    }

    fn encode(path: &Path, rate: u32, channels: usize, bits: u32, data: &[i32]) -> u64 {
        let f = BufWriter::new(File::create(path).unwrap());
        let mut w = FlacWriter::new(f, rate, channels, bits, &[("TITLE", "Test")]).unwrap();
        for c in data.chunks(1000 * channels) {
            w.write(c).unwrap();
        }
        w.finish().unwrap();
        std::fs::metadata(path).unwrap().len()
    }

    struct Rng(u64);
    impl Rng {
        fn next(&mut self) -> u32 {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            (self.0 >> 32) as u32
        }
    }

    /// A mix of material: tones, silence, noise, a full-scale square,
    /// identical channels and a final short block.
    fn material(bits: u32, frames: usize) -> Vec<i32> {
        let full = (1i64 << (bits - 1)) as f64;
        let max = (1i32 << (bits - 1)) - 1;
        let min = -(1i32 << (bits - 1));
        let mut rng = Rng(0x1234_5678_9abc_def1);
        let mut v = Vec::with_capacity(frames * 2);
        for i in 0..frames {
            let t = i as f64 / 48_000.0;
            let seg = i / 3000;
            let (l, r) = match seg % 6 {
                0 => {
                    let s = (t * 440.0 * std::f64::consts::TAU).sin() * 0.7;
                    let c = (t * 660.0 * std::f64::consts::TAU).sin() * 0.5;
                    ((s * full) as i32, (c * full) as i32)
                }
                1 => (0, 0),
                2 => (rng.next() as i32 >> (33 - bits), rng.next() as i32 >> (33 - bits)),
                3 => {
                    let sq = if (i / 50) % 2 == 0 { max } else { min };
                    (sq, -sq.max(-max))
                }
                4 => {
                    let s = ((t * 220.0 * std::f64::consts::TAU).sin() * 0.9 * full) as i32;
                    (s, s)
                }
                _ => (min, max),
            };
            v.push(l.clamp(min, max));
            v.push(r.clamp(min, max));
        }
        v
    }

    fn round_trip(bits: u32, frames: usize, rate: u32) {
        let dir = std::env::temp_dir().join(format!("mm6_flac_{}_{bits}_{frames}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("t.flac");
        let data = material(bits, frames);
        let size = encode(&path, rate, 2, bits, &data);
        let (r, ch, got, verified) = decode(&path);
        assert_eq!(r, rate);
        assert_eq!(ch, 2);
        assert_eq!(got.len(), data.len(), "sample count");
        let scale = 1.0 / (1i64 << (bits - 1)) as f32;
        for (i, (a, b)) in data.iter().zip(&got).enumerate() {
            assert_eq!(*a as f32 * scale, *b, "sample {i} of {}", data.len());
        }
        assert_eq!(verified, Some(true), "MD5 signature");
        if frames >= 2 * BLOCK_SIZE {
            assert!(size < (data.len() * bits as usize / 8) as u64, "compressed: {size}");
        }
        std::fs::remove_dir_all(&dir).ok();
    }

    #[test]
    fn sixteen_bit_round_trip_is_lossless() {
        round_trip(16, 3 * BLOCK_SIZE + 1000 + 7 * 3000, 48_000);
    }

    #[test]
    fn twenty_four_bit_round_trip_is_lossless() {
        round_trip(24, 5 * BLOCK_SIZE + 333, 44_100);
    }

    #[test]
    fn short_streams_round_trip() {
        round_trip(16, 5, 48_000);
        round_trip(24, 200, 48_000);
        round_trip(16, BLOCK_SIZE, 48_000);
    }

    #[test]
    fn tones_compress_well() {
        let dir = std::env::temp_dir().join(format!("mm6_flac_tone_{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("tone.flac");
        let frames = 48_000;
        let data: Vec<i32> = (0..frames)
            .flat_map(|i| {
                let s = ((i as f64 / 48_000.0 * 440.0 * std::f64::consts::TAU).sin() * 20_000.0) as i32;
                [s, s / 2]
            })
            .collect();
        let size = encode(&path, 48_000, 2, 16, &data);
        let raw = (frames * 4) as u64;
        assert!(size * 3 < raw, "{size} of {raw}");
        std::fs::remove_dir_all(&dir).ok();
    }
}
