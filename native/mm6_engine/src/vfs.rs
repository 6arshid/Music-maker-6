//! Files the engine reads and writes.
//!
//! On a computer these are the system's own. A browser has no file system,
//! so there they live in memory: the page puts a file in ([`put`]) before
//! the engine reads it, and takes out what the engine wrote ([`take`]).
//! Paths are plain strings with `/`; the engine never lists folders.

#[cfg(not(target_family = "wasm"))]
pub use std::fs::{create_dir_all, metadata, read_dir, remove_dir_all, remove_file, File};

/// Where temporary files go.
#[cfg(not(target_family = "wasm"))]
pub fn temp_dir() -> std::path::PathBuf {
    std::env::temp_dir()
}

/// Something that tells this process's temporary files from another's.
#[cfg(not(target_family = "wasm"))]
pub fn process_tag() -> u32 {
    std::process::id()
}

#[cfg(target_family = "wasm")]
pub use memory::*;

#[cfg(any(target_family = "wasm", test))]
#[cfg_attr(not(target_family = "wasm"), allow(dead_code))]
mod memory {
    use std::collections::BTreeMap;
    use std::io::{self, Cursor, Read, Seek, SeekFrom, Write};
    use std::path::{Path, PathBuf};
    use std::sync::{Arc, Mutex};

    use crate::threads::lock;

    static FILES: Mutex<BTreeMap<String, Arc<Vec<u8>>>> = Mutex::new(BTreeMap::new());

    fn key(p: &Path) -> String {
        p.to_string_lossy().replace('\\', "/")
    }

    /// Stores `bytes` as the file at `path`, replacing what was there.
    pub fn put(path: &str, bytes: Vec<u8>) {
        lock(&FILES).insert(key(Path::new(path)), Arc::new(bytes));
    }

    /// Removes the file at `path` and returns what was in it.
    pub fn take(path: &str) -> Option<Vec<u8>> {
        let f = lock(&FILES).remove(&key(Path::new(path)))?;
        Some(Arc::try_unwrap(f).unwrap_or_else(|f| (*f).clone()))
    }

    pub fn exists(path: &str) -> bool {
        lock(&FILES).contains_key(&key(Path::new(path)))
    }

    /// Every file under `dir`, at any depth.
    pub fn files_under(dir: &str) -> Vec<String> {
        let prefix = format!("{}/", key(Path::new(dir)).trim_end_matches('/'));
        lock(&FILES).keys().filter(|k| k.starts_with(&prefix)).cloned().collect()
    }

    pub fn temp_dir() -> PathBuf {
        PathBuf::from("/tmp")
    }

    pub fn process_tag() -> u32 {
        0
    }

    pub fn create_dir_all(_: impl AsRef<Path>) -> io::Result<()> {
        Ok(())
    }

    pub fn remove_file(p: impl AsRef<Path>) -> io::Result<()> {
        lock(&FILES).remove(&key(p.as_ref())).map(|_| ()).ok_or_else(|| io::ErrorKind::NotFound.into())
    }

    pub fn remove_dir_all(p: impl AsRef<Path>) -> io::Result<()> {
        let prefix = format!("{}/", key(p.as_ref()).trim_end_matches('/'));
        lock(&FILES).retain(|k, _| !k.starts_with(&prefix));
        Ok(())
    }

    #[derive(Clone)]
    struct Shared(Arc<Vec<u8>>);

    impl AsRef<[u8]> for Shared {
        fn as_ref(&self) -> &[u8] {
            &self.0
        }
    }

    enum Mode {
        Read(Cursor<Shared>),
        Write(Cursor<Vec<u8>>),
    }

    /// An open file: read from a snapshot, or written in memory and stored
    /// when it is dropped.
    pub struct File {
        path: String,
        mode: Mode,
    }

    impl File {
        pub fn open(p: impl AsRef<Path>) -> io::Result<File> {
            let path = key(p.as_ref());
            let bytes = lock(&FILES).get(&path).cloned().ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, format!("{path}: file not found")))?;
            Ok(File { path, mode: Mode::Read(Cursor::new(Shared(bytes))) })
        }

        pub fn create(p: impl AsRef<Path>) -> io::Result<File> {
            Ok(File { path: key(p.as_ref()), mode: Mode::Write(Cursor::new(Vec::new())) })
        }

        pub fn len(&self) -> u64 {
            match &self.mode {
                Mode::Read(c) => c.get_ref().0.len() as u64,
                Mode::Write(c) => c.get_ref().len() as u64,
            }
        }

        pub fn is_empty(&self) -> bool {
            self.len() == 0
        }
    }

    impl Read for File {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            match &mut self.mode {
                Mode::Read(c) => c.read(buf),
                Mode::Write(_) => Err(io::Error::other("file is open for writing")),
            }
        }
    }

    impl Write for File {
        fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
            match &mut self.mode {
                Mode::Write(c) => c.write(buf),
                Mode::Read(_) => Err(io::Error::other("file is open for reading")),
            }
        }

        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

    impl Seek for File {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            match &mut self.mode {
                Mode::Read(c) => c.seek(pos),
                Mode::Write(c) => c.seek(pos),
            }
        }
    }

    impl Drop for File {
        fn drop(&mut self) {
            if let Mode::Write(c) = &mut self.mode {
                let bytes = std::mem::take(c.get_mut());
                lock(&FILES).insert(std::mem::take(&mut self.path), Arc::new(bytes));
            }
        }
    }

    impl symphonia::core::io::MediaSource for File {
        fn is_seekable(&self) -> bool {
            true
        }

        fn byte_len(&self) -> Option<u64> {
            Some(self.len())
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn written_files_can_be_read_and_taken() {
            {
                let mut f = File::create("/t/vfs/a.bin").unwrap();
                f.write_all(b"hello world").unwrap();
                f.seek(SeekFrom::Start(0)).unwrap();
                f.write_all(b"J").unwrap();
            }
            assert!(exists("/t/vfs/a.bin"));
            let mut s = String::new();
            File::open("/t/vfs/a.bin").unwrap().read_to_string(&mut s).unwrap();
            assert_eq!(s, "Jello world");
            assert_eq!(files_under("/t/vfs"), vec!["/t/vfs/a.bin".to_owned()]);
            assert_eq!(take("/t/vfs/a.bin").as_deref(), Some(&b"Jello world"[..]));
            assert!(File::open("/t/vfs/a.bin").is_err());
        }

        #[test]
        fn folders_are_removed_with_their_files() {
            put("/t/dir/x/1", vec![1]);
            put("/t/dir/2", vec![2]);
            put("/t/dirt", vec![3]);
            remove_dir_all("/t/dir").unwrap();
            assert!(!exists("/t/dir/x/1") && !exists("/t/dir/2"));
            assert!(exists("/t/dirt"), "a neighbour with the same prefix stays");
            remove_file("/t/dirt").unwrap();
            assert!(remove_file("/t/dirt").is_err());
        }

        #[test]
        fn wav_round_trips_through_memory() {
            let spec = hound::WavSpec { channels: 1, sample_rate: 8000, bits_per_sample: 16, sample_format: hound::SampleFormat::Int };
            let mut w = hound::WavWriter::new(io::BufWriter::new(File::create("/t/wav/a.wav").unwrap()), spec).unwrap();
            for i in 0..800 {
                w.write_sample((i * 10) as i16).unwrap();
            }
            w.finalize().unwrap();
            let r = hound::WavReader::new(io::BufReader::new(File::open("/t/wav/a.wav").unwrap())).unwrap();
            assert_eq!(r.len(), 800);
            take("/t/wav/a.wav");
        }
    }
}
