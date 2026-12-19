//! What the browser build of the app needs from the engine: the page's
//! audio rate, where the ring it plays from lies, and files, which the page
//! keeps and hands over (a browser has no file system). On a computer these
//! do nothing.

/// The page's `AudioContext` runs at `rate`; the engine renders for it.
#[flutter_rust_bridge::frb(sync)]
pub fn web_audio_set_rate(rate: u32) {
    #[cfg(target_family = "wasm")]
    crate::web::RATE.store(rate, std::sync::atomic::Ordering::Release);
    #[cfg(not(target_family = "wasm"))]
    let _ = rate;
}

/// Where the ring is in the engine's memory: counters, frames, frames it
/// holds, channels. Empty on a computer.
#[flutter_rust_bridge::frb(sync)]
pub fn web_audio_ring() -> Vec<u32> {
    #[cfg(target_family = "wasm")]
    return crate::web::Ring::get().layout().to_vec();
    #[cfg(not(target_family = "wasm"))]
    Vec::new()
}

/// Times the page found the ring empty and played silence.
#[flutter_rust_bridge::frb(sync)]
pub fn web_audio_underruns() -> u32 {
    #[cfg(target_family = "wasm")]
    return crate::web::Ring::get().head.underruns.load(std::sync::atomic::Ordering::Relaxed) as u32;
    #[cfg(not(target_family = "wasm"))]
    0
}

/// Gives the engine the file at `path` (a path of the page's own).
#[flutter_rust_bridge::frb(sync)]
pub fn web_file_put(path: String, bytes: Vec<u8>) {
    #[cfg(target_family = "wasm")]
    crate::vfs::put(&path, bytes);
    #[cfg(not(target_family = "wasm"))]
    let _ = (path, bytes);
}

/// Whether the engine has a file at `path`.
#[flutter_rust_bridge::frb(sync)]
pub fn web_file_exists(path: String) -> bool {
    #[cfg(target_family = "wasm")]
    return crate::vfs::exists(&path);
    #[cfg(not(target_family = "wasm"))]
    {
        let _ = path;
        false
    }
}

/// Takes a file the engine wrote (an export) out of its memory.
#[flutter_rust_bridge::frb(sync)]
pub fn web_file_take(path: String) -> Option<Vec<u8>> {
    #[cfg(target_family = "wasm")]
    return crate::vfs::take(&path);
    #[cfg(not(target_family = "wasm"))]
    {
        let _ = path;
        None
    }
}

/// Every file the engine holds under `dir`.
#[flutter_rust_bridge::frb(sync)]
pub fn web_files_under(dir: String) -> Vec<String> {
    #[cfg(target_family = "wasm")]
    return crate::vfs::files_under(&dir);
    #[cfg(not(target_family = "wasm"))]
    {
        let _ = dir;
        Vec::new()
    }
}

/// Forgets the file at `path`.
#[flutter_rust_bridge::frb(sync)]
pub fn web_file_remove(path: String) {
    #[cfg(target_family = "wasm")]
    let _ = crate::vfs::remove_file(&path);
    #[cfg(not(target_family = "wasm"))]
    let _ = path;
}
