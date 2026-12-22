//! The windows plugins show themselves in: a plain system window around
//! the plugin's own view, owned by the app's window so it stays above it.
//! Everything runs on the plugin main thread.

use std::cell::RefCell;
use std::rc::Rc;

use super::Instance;

/// Every instance alive. While the user drags a window's edge, Windows
/// runs its own message loop, and the window has to give all plugins their
/// turn from inside it.
#[derive(Clone, Default)]
pub struct Frames(Rc<RefCell<Vec<Rc<dyn Instance>>>>);

impl Frames {
    pub fn add(&self, i: Rc<dyn Instance>) {
        self.0.borrow_mut().push(i);
    }

    pub fn remove(&self, i: &Rc<dyn Instance>) {
        self.0.borrow_mut().retain(|x| !Rc::ptr_eq(x, i));
    }

    #[cfg(windows)]
    fn tick(&self) {
        let all = self.0.borrow().clone();
        for i in all {
            i.tick();
        }
    }
}

#[cfg(windows)]
pub use win::{app_window, Frame};

/// The app's window; there is none to speak of here.
#[cfg(not(windows))]
pub fn app_window() -> usize {
    0
}

#[cfg(windows)]
mod win {
    use std::cell::Cell;
    use std::ffi::c_void;
    use std::rc::Rc;
    use std::sync::Once;

    use windows_sys::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
    use windows_sys::Win32::Graphics::Dwm::{DwmSetWindowAttribute, DWMWA_USE_IMMERSIVE_DARK_MODE};
    use windows_sys::Win32::Graphics::Gdi::{GetMonitorInfoW, GetStockObject, MonitorFromWindow, BLACK_BRUSH, MONITORINFO, MONITOR_DEFAULTTONEAREST};
    use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows_sys::Win32::UI::HiDpi::{AdjustWindowRectExForDpi, GetDpiForWindow};
    use windows_sys::Win32::UI::Input::KeyboardAndMouse::VK_SPACE;
    use windows_sys::Win32::UI::WindowsAndMessaging::*;

    use super::{Frames, Instance};
    use crate::plugins::library::wide;

    /// The icon of the app's program file (`windows/runner/resource.h`).
    const APP_ICON: usize = 101;
    const CLASS: &str = "EdnerRecords6Plugin";
    const TIMER: usize = 1;

    /// Class of the app's window (`windows/runner/win32_window.cpp`).
    const APP_CLASS: &str = "FLUTTER_RUNNER_WIN32_WINDOW";

    /// The app's window (0 = none, as in tests).
    pub fn app_window() -> usize {
        use windows_sys::Win32::System::Threading::GetCurrentProcessId;
        let class = wide(APP_CLASS);
        let mut h: HWND = std::ptr::null_mut();
        loop {
            // SAFETY: plain queries; the class name outlives the call.
            unsafe {
                h = FindWindowExW(std::ptr::null_mut(), h, class.as_ptr(), std::ptr::null());
                if h.is_null() {
                    return 0;
                }
                let mut pid = 0;
                GetWindowThreadProcessId(h, &mut pid);
                if pid == GetCurrentProcessId() {
                    return h as usize;
                }
            }
        }
    }

    struct State {
        inst: Rc<dyn Instance>,
        frames: Frames,
        closed: Cell<bool>,
        space: Cell<bool>,
        /// The frame is being sized to the plugin, not the other way round.
        following: Cell<bool>,
        dpi: Cell<u32>,
    }

    pub struct Frame {
        hwnd: HWND,
        state: Box<State>,
    }

    impl Frame {
        pub fn open(
            inst: Rc<dyn Instance>,
            frames: &Frames,
            title: &str,
            owner: usize,
            dark: bool,
            place: Option<(i32, i32)>,
            activate: bool,
        ) -> anyhow::Result<Self> {
            register();
            let state = Box::new(State {
                inst: inst.clone(),
                frames: frames.clone(),
                closed: Cell::new(false),
                space: Cell::new(false),
                following: Cell::new(true),
                dpi: Cell::new(96),
            });
            let (class, title) = (wide(CLASS), wide(title));
            let owner = owner as HWND;
            // SAFETY: plain window calls on one thread; `state` is boxed and
            // outlives the window (see `drop`).
            unsafe {
                let hwnd = CreateWindowExW(
                    0,
                    class.as_ptr(),
                    title.as_ptr(),
                    WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_CLIPCHILDREN,
                    CW_USEDEFAULT,
                    CW_USEDEFAULT,
                    640,
                    400,
                    owner,
                    std::ptr::null_mut(),
                    GetModuleHandleW(std::ptr::null()),
                    std::ptr::null(),
                );
                if hwnd.is_null() {
                    anyhow::bail!("{}", std::io::Error::last_os_error());
                }
                SetWindowLongPtrW(hwnd, GWLP_USERDATA, (&*state as *const State) as isize);
                let frame = Self { hwnd, state };
                let on = dark as i32;
                DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE as u32, (&on as *const i32).cast::<c_void>(), 4);
                // On the app's screen before its scale is asked for.
                let (x, y) = place.unwrap_or_else(|| beside(owner, hwnd, 640, 400));
                SetWindowPos(hwnd, std::ptr::null_mut(), x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
                let dpi = GetDpiForWindow(hwnd).max(48);
                frame.state.dpi.set(dpi);
                let (w, h) = inst.gui_open(hwnd as usize, dpi as f64 / 96.0)?;
                if inst.gui_resizable() {
                    let style = GetWindowLongPtrW(hwnd, GWL_STYLE) | (WS_THICKFRAME | WS_MAXIMIZEBOX) as isize;
                    SetWindowLongPtrW(hwnd, GWL_STYLE, style);
                }
                frame.resize(w, h);
                if place.is_none() {
                    let (x, y) = beside(owner, hwnd, 0, 0);
                    SetWindowPos(hwnd, std::ptr::null_mut(), x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
                }
                frame.state.following.set(false);
                ShowWindow(hwnd, if activate { SW_SHOW } else { SW_SHOWNOACTIVATE });
                Ok(frame)
            }
        }

        /// Gives the plugin's view room for `w` × `h` pixels.
        pub fn resize(&self, w: u32, h: u32) {
            // SAFETY: our own window.
            unsafe {
                let (fw, fh) = outer(self.hwnd, w as i32, h as i32);
                let before = self.state.following.replace(true);
                SetWindowPos(self.hwnd, std::ptr::null_mut(), 0, 0, fw, fh, SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
                self.state.following.set(before);
            }
        }

        pub fn focus(&self, title: &str, activate: bool) {
            let title = wide(title);
            // SAFETY: our own window.
            unsafe {
                SetWindowTextW(self.hwnd, title.as_ptr());
                if IsIconic(self.hwnd) != 0 {
                    ShowWindow(self.hwnd, SW_RESTORE);
                }
                if activate {
                    SetForegroundWindow(self.hwnd);
                }
            }
        }

        /// The user closed it.
        pub fn closed(&self) -> bool {
            self.state.closed.get()
        }

        pub fn take_space(&self) -> bool {
            self.state.space.take()
        }

        /// Where it is on the screen.
        pub fn place(&self) -> Option<(i32, i32)> {
            // SAFETY: our own window.
            unsafe {
                let mut r: RECT = std::mem::zeroed();
                (IsIconic(self.hwnd) == 0 && GetWindowRect(self.hwnd, &mut r) != 0).then_some((r.left, r.top))
            }
        }

        #[cfg(test)]
        pub fn hwnd(&self) -> usize {
            self.hwnd as usize
        }
    }

    impl Drop for Frame {
        fn drop(&mut self) {
            // However it ends, the plugin's view is gone before its parent.
            self.state.inst.gui_close();
            // SAFETY: our own window; after this no message reaches `state`.
            unsafe {
                SetWindowLongPtrW(self.hwnd, GWLP_USERDATA, 0);
                DestroyWindow(self.hwnd);
            }
        }
    }

    /// Size of the whole window around a view of `w` × `h`.
    unsafe fn outer(hwnd: HWND, w: i32, h: i32) -> (i32, i32) {
        // SAFETY (caller): a window of this thread.
        unsafe {
            let mut r = RECT { left: 0, top: 0, right: w, bottom: h };
            let (style, ex) = (GetWindowLongPtrW(hwnd, GWL_STYLE) as u32, GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32);
            AdjustWindowRectExForDpi(&mut r, style, 0, ex, GetDpiForWindow(hwnd).max(48));
            (r.right - r.left, r.bottom - r.top)
        }
    }

    /// Top left corner that puts the window (of the given size, or its own)
    /// in the middle of `owner`, on the screen as a whole.
    unsafe fn beside(owner: HWND, hwnd: HWND, w: i32, h: i32) -> (i32, i32) {
        // SAFETY (caller): windows or null.
        unsafe {
            let mut mine: RECT = std::mem::zeroed();
            GetWindowRect(hwnd, &mut mine);
            let (w, h) = if w > 0 { (w, h) } else { (mine.right - mine.left, mine.bottom - mine.top) };
            let mut info: MONITORINFO = std::mem::zeroed();
            info.cbSize = std::mem::size_of::<MONITORINFO>() as u32;
            let at = if owner.is_null() { hwnd } else { owner };
            GetMonitorInfoW(MonitorFromWindow(at, MONITOR_DEFAULTTONEAREST), &mut info);
            let work = info.rcWork;
            let mut around = work;
            if !owner.is_null() {
                GetWindowRect(owner, &mut around);
            }
            let fit = |from: i32, to: i32, size: i32, lo: i32, hi: i32| ((from + to - size) / 2).min(hi - size).max(lo);
            (fit(around.left, around.right, w, work.left, work.right), fit(around.top, around.bottom, h, work.top, work.bottom))
        }
    }

    fn register() {
        static ONCE: Once = Once::new();
        ONCE.call_once(|| {
            let name = wide(CLASS);
            // SAFETY: registers our class; the name lives through the call.
            unsafe {
                let module = GetModuleHandleW(std::ptr::null());
                let class = WNDCLASSEXW {
                    cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
                    style: 0,
                    lpfnWndProc: Some(proc),
                    cbClsExtra: 0,
                    cbWndExtra: 0,
                    hInstance: module,
                    hIcon: LoadIconW(module, APP_ICON as *const u16),
                    hCursor: LoadCursorW(std::ptr::null_mut(), IDC_ARROW),
                    hbrBackground: GetStockObject(BLACK_BRUSH),
                    lpszMenuName: std::ptr::null(),
                    lpszClassName: name.as_ptr(),
                    hIconSm: std::ptr::null_mut(),
                };
                RegisterClassExW(&class);
            }
        });
    }

    unsafe extern "system" fn proc(hwnd: HWND, msg: u32, w: WPARAM, l: LPARAM) -> LRESULT {
        // SAFETY: the pointer is null or the `State` of a `Frame` that is
        // still open; both live on this thread.
        unsafe {
            let Some(s) = (GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *const State).as_ref() else {
                return DefWindowProcW(hwnd, msg, w, l);
            };
            match msg {
                WM_CLOSE => {
                    // The host cleans up after this message.
                    ShowWindow(hwnd, SW_HIDE);
                    s.closed.set(true);
                    return 0;
                }
                WM_SIZING => {
                    let r = &mut *(l as *mut RECT);
                    let (fw, fh) = outer(hwnd, 0, 0);
                    let (cw, ch) = (r.right - r.left - fw, r.bottom - r.top - fh);
                    let (aw, ah) = s.inst.gui_adjust(cw.max(1) as u32, ch.max(1) as u32);
                    let (nw, nh) = (aw as i32 + fw, ah as i32 + fh);
                    // The edge being dragged moves, the others stay.
                    if matches!(w as u32, WMSZ_LEFT | WMSZ_TOPLEFT | WMSZ_BOTTOMLEFT) {
                        r.left = r.right - nw;
                    } else {
                        r.right = r.left + nw;
                    }
                    if matches!(w as u32, WMSZ_TOP | WMSZ_TOPLEFT | WMSZ_TOPRIGHT) {
                        r.top = r.bottom - nh;
                    } else {
                        r.bottom = r.top + nh;
                    }
                    return 1;
                }
                WM_SIZE if w as u32 != SIZE_MINIMIZED && !s.following.get() => {
                    let (cw, ch) = ((l & 0xFFFF) as u32, ((l >> 16) & 0xFFFF) as u32);
                    if cw > 0 && ch > 0 {
                        let (aw, ah) = s.inst.gui_adjust(cw, ch);
                        s.inst.gui_resize(aw, ah);
                    }
                    return 0;
                }
                WM_DPICHANGED => {
                    let dpi = (w & 0xFFFF) as u32;
                    let before = s.dpi.replace(dpi.max(48));
                    let mut c: RECT = std::mem::zeroed();
                    GetClientRect(hwnd, &mut c);
                    s.inst.gui_scale(dpi as f64 / 96.0);
                    let grown = |v: i32| (v as f64 * dpi as f64 / before as f64).round().max(1.0) as u32;
                    let (aw, ah) = s.inst.gui_adjust(grown(c.right), grown(c.bottom));
                    let r = &*(l as *const RECT);
                    let (fw, fh) = outer(hwnd, aw as i32, ah as i32);
                    SetWindowPos(hwnd, std::ptr::null_mut(), r.left, r.top, fw, fh, SWP_NOZORDER | SWP_NOACTIVATE);
                    return 0;
                }
                WM_ENTERSIZEMOVE => {
                    SetTimer(hwnd, TIMER, 16, None);
                }
                WM_EXITSIZEMOVE => {
                    KillTimer(hwnd, TIMER);
                }
                WM_TIMER if w == TIMER => {
                    s.frames.tick();
                    return 0;
                }
                WM_KEYDOWN if w == VK_SPACE as usize && l & (1 << 30) == 0 => {
                    s.space.set(true);
                    return 0;
                }
                _ => {}
            }
            DefWindowProcW(hwnd, msg, w, l)
        }
    }
}

/// Plugin windows need a windowing system we know (Windows so far).
#[cfg(not(windows))]
pub struct Frame;

#[cfg(not(windows))]
impl Frame {
    #[allow(clippy::too_many_arguments)]
    pub fn open(
        _inst: Rc<dyn Instance>,
        _frames: &Frames,
        _title: &str,
        _owner: usize,
        _dark: bool,
        _place: Option<(i32, i32)>,
        _activate: bool,
    ) -> anyhow::Result<Self> {
        anyhow::bail!("plugin windows are not supported on this system yet")
    }

    pub fn resize(&self, _w: u32, _h: u32) {}
    pub fn focus(&self, _title: &str, _activate: bool) {}
    pub fn closed(&self) -> bool {
        false
    }
    pub fn take_space(&self) -> bool {
        false
    }
    pub fn place(&self) -> Option<(i32, i32)> {
        None
    }
}
