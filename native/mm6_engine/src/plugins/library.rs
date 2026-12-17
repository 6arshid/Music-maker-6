//! Loading plugin files. A library stays loaded until the app ends:
//! plugins leave threads, timers and window classes behind, and unloading
//! code that is still in use would take the app down with it.

use std::ffi::{c_void, CStr};

/// Said of a file that is for 32-bit programs (the app knows this text).
pub const OLD: &str = "a 32-bit plugin";

/// A loaded dynamic library.
pub struct Library {
    #[cfg(windows)]
    handle: windows_sys::Win32::Foundation::HMODULE,
}

#[cfg(windows)]
impl Library {
    pub fn open(path: &str) -> anyhow::Result<Self> {
        use windows_sys::Win32::System::LibraryLoader::{LoadLibraryExW, LOAD_LIBRARY_SEARCH_DEFAULT_DIRS, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR};
        // Absolute: anything else would be searched for.
        let full = std::path::absolute(path)?;
        if super::pe::Pe::open(&full.to_string_lossy()).is_some_and(|p| p.is_32_bit()) {
            anyhow::bail!("{}", OLD);
        }
        let wide = wide(&full.to_string_lossy());
        // SAFETY: `wide` ends with a zero. The plugin's own folder is
        // searched for the libraries it needs, the working folder is not.
        let handle = unsafe { LoadLibraryExW(wide.as_ptr(), std::ptr::null_mut(), LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS) };
        if handle.is_null() {
            let e = std::io::Error::last_os_error();
            anyhow::bail!("{}", e.to_string().trim());
        }
        Ok(Self { handle })
    }

    pub fn symbol(&self, name: &CStr) -> *const c_void {
        use windows_sys::Win32::System::LibraryLoader::GetProcAddress;
        // SAFETY: the handle is valid and never freed.
        unsafe { GetProcAddress(self.handle, name.as_ptr().cast()).map_or(std::ptr::null(), |f| f as *const c_void) }
    }
}

#[cfg(not(windows))]
impl Library {
    pub fn open(_path: &str) -> anyhow::Result<Self> {
        anyhow::bail!("plugins are not supported on this system yet")
    }

    pub fn symbol(&self, _name: &CStr) -> *const c_void {
        std::ptr::null()
    }
}

#[cfg(windows)]
pub(crate) fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}
