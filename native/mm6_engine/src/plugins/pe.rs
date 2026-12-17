//! Looks into a Windows program file without running any of it: which
//! processor it is for and whether it exports a function. Folders of VST2
//! plugins are full of other `.dll` files, and loading one just to see what
//! it is would run its code.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};

const MACHINE_I386: u16 = 0x014C;

/// An opened program file.
pub struct Pe {
    file: File,
    machine: u16,
    /// (virtual address, size, file offset)
    sections: Vec<(u32, u32, u32)>,
    /// Virtual address of the export directory, 0 = none.
    exports: u32,
}

fn u16_at(b: &[u8], at: usize) -> u16 {
    u16::from_le_bytes([b[at], b[at + 1]])
}

fn u32_at(b: &[u8], at: usize) -> u32 {
    u32::from_le_bytes([b[at], b[at + 1], b[at + 2], b[at + 3]])
}

impl Pe {
    /// None when it is no program file.
    pub fn open(path: &str) -> Option<Self> {
        let mut file = File::open(path).ok()?;
        let mut dos = [0u8; 64];
        file.read_exact(&mut dos).ok()?;
        if &dos[..2] != b"MZ" {
            return None;
        }
        file.seek(SeekFrom::Start(u32_at(&dos, 60) as u64)).ok()?;
        let mut head = [0u8; 24];
        file.read_exact(&mut head).ok()?;
        if &head[..4] != b"PE\0\0" {
            return None;
        }
        let (machine, count, size) = (u16_at(&head, 4), u16_at(&head, 6), u16_at(&head, 20) as usize);
        let mut opt = vec![0u8; size];
        file.read_exact(&mut opt).ok()?;
        let table = match opt.get(..2).map(|m| u16_at(m, 0))? {
            0x10B => 96,
            0x20B => 112,
            _ => return None,
        };
        let exports = if opt.len() >= table + 8 { u32_at(&opt, table) } else { 0 };
        let mut sections = Vec::new();
        for _ in 0..count.min(96) {
            let mut s = [0u8; 40];
            file.read_exact(&mut s).ok()?;
            sections.push((u32_at(&s, 12), u32_at(&s, 16), u32_at(&s, 20)));
        }
        Some(Self { file, machine, sections, exports })
    }

    pub fn is_32_bit(&self) -> bool {
        self.machine == MACHINE_I386
    }

    /// Reads up to `n` bytes at a virtual address.
    fn read(&mut self, at: u32, n: usize) -> Option<Vec<u8>> {
        let (va, size, offset) = *self.sections.iter().find(|(va, size, _)| at >= *va && at - va < *size)?;
        let room = (size - (at - va)) as usize;
        self.file.seek(SeekFrom::Start((offset + (at - va)) as u64)).ok()?;
        let mut out = vec![0u8; n.min(room)];
        let mut got = 0;
        while got < out.len() {
            match self.file.read(&mut out[got..]).ok()? {
                0 => break,
                k => got += k,
            }
        }
        out.truncate(got);
        Some(out)
    }

    /// Whether the file exports `name`. The table is sorted, as Windows
    /// itself needs it.
    pub fn exports(&mut self, name: &str) -> bool {
        self.find(name).unwrap_or(false)
    }

    fn find(&mut self, name: &str) -> Option<bool> {
        if self.exports == 0 {
            return None;
        }
        let dir = self.read(self.exports, 40).filter(|d| d.len() == 40)?;
        let (count, names) = (u32_at(&dir, 24).min(1 << 20), u32_at(&dir, 32));
        let (mut lo, mut hi) = (0u32, count);
        while lo < hi {
            let mid = (lo + hi) / 2;
            let at = self.read(names.checked_add(mid * 4)?, 4).filter(|p| p.len() == 4)?;
            let text = self.read(u32_at(&at, 0), name.len() + 1)?;
            let text = text.split(|b| *b == 0).next().unwrap_or_default();
            match text.cmp(name.as_bytes()) {
                std::cmp::Ordering::Equal => return Some(true),
                std::cmp::Ordering::Less => lo = mid + 1,
                std::cmp::Ordering::Greater => hi = mid,
            }
        }
        Some(false)
    }
}

#[cfg(all(test, windows))]
mod tests {
    use super::*;

    #[test]
    fn exports_are_found_without_loading() {
        let system = std::env::var("SystemRoot").unwrap();
        let mut pe = Pe::open(&format!("{system}\\System32\\kernel32.dll")).unwrap();
        assert!(!pe.is_32_bit());
        assert!(pe.exports("CreateFileW") && pe.exports("AcquireSRWLockExclusive") && pe.exports("lstrlenW"));
        assert!(!pe.exports("VSTPluginMain") && !pe.exports("CreateFile"));
        if let Some(old) = Pe::open(&format!("{system}\\SysWOW64\\kernel32.dll")) {
            assert!(old.is_32_bit());
        }
        assert!(Pe::open(&format!("{system}\\win.ini")).is_none());
        assert!(Pe::open("C:/not there.dll").is_none());
    }
}
