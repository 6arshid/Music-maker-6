//! Threads and locks that also work in a browser.
//!
//! In a browser every thread is a web worker running this same module on
//! the same memory (see `web.rs`), and the page's main thread may never
//! wait: a lock that is held elsewhere stops the whole program there. So
//! locks reached from the main thread go through [`lock`], which spins
//! there instead of waiting. Holders keep such locks briefly.

use std::io;
use std::sync::mpsc::{Receiver, RecvTimeoutError};
use std::sync::{Mutex, MutexGuard};
use std::time::Duration;

/// Starts `f` on a thread of its own, named `name`.
pub fn spawn(name: &str, f: impl FnOnce() + Send + 'static) -> io::Result<()> {
    #[cfg(not(target_family = "wasm"))]
    {
        std::thread::Builder::new().name(name.to_owned()).spawn(f).map(|_| ())
    }
    #[cfg(target_family = "wasm")]
    {
        crate::web::spawn(name, Box::new(f))
    }
}

/// Locks `m`; a poisoned lock is taken over as it is.
pub fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    #[cfg(target_family = "wasm")]
    if crate::web::on_main_thread() {
        loop {
            match m.try_lock() {
                Ok(g) => return g,
                Err(std::sync::TryLockError::Poisoned(p)) => return p.into_inner(),
                Err(std::sync::TryLockError::WouldBlock) => std::hint::spin_loop(),
            }
        }
    }
    m.lock().unwrap_or_else(|p| p.into_inner())
}

/// `rx.recv_timeout(limit)`. A browser's threads have no clock for that,
/// so there it looks every millisecond and counts the milliseconds; and the
/// page's own thread, which may not wait, only looks once.
pub fn recv_timeout<T>(rx: &Receiver<T>, limit: Duration) -> Result<T, RecvTimeoutError> {
    #[cfg(not(target_family = "wasm"))]
    {
        rx.recv_timeout(limit)
    }
    #[cfg(target_family = "wasm")]
    {
        use std::sync::mpsc::TryRecvError;
        let step = Duration::from_millis(1);
        let mut waited = Duration::ZERO;
        loop {
            match rx.try_recv() {
                Ok(v) => return Ok(v),
                Err(TryRecvError::Disconnected) => return Err(RecvTimeoutError::Disconnected),
                Err(TryRecvError::Empty) if waited >= limit || crate::web::on_main_thread() => return Err(RecvTimeoutError::Timeout),
                Err(TryRecvError::Empty) => {
                    std::thread::sleep(step);
                    waited += step;
                }
            }
        }
    }
}

/// A clock for measuring short spans; `std::time::Instant` does not run in
/// a browser.
#[cfg(not(target_family = "wasm"))]
pub use std::time::Instant;
#[cfg(target_family = "wasm")]
pub use web_time::Instant;

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    #[test]
    fn spawned_threads_run() {
        let (tx, rx) = mpsc::channel();
        spawn("mm6-test", move || tx.send(7).unwrap()).unwrap();
        assert_eq!(rx.recv().unwrap(), 7);
    }

    #[test]
    fn receiving_waits_at_most_the_limit() {
        let (tx, rx) = mpsc::channel::<u8>();
        assert_eq!(recv_timeout(&rx, Duration::from_millis(5)), Err(RecvTimeoutError::Timeout));
        tx.send(3).unwrap();
        assert_eq!(recv_timeout(&rx, Duration::from_millis(5)), Ok(3));
        drop(tx);
        assert_eq!(recv_timeout(&rx, Duration::from_millis(5)), Err(RecvTimeoutError::Disconnected));
    }

    #[test]
    fn poisoned_locks_are_taken_over() {
        let m = std::sync::Arc::new(Mutex::new(1));
        let m2 = m.clone();
        let _ = std::thread::spawn(move || {
            let _g = m2.lock().unwrap();
            panic!("poison");
        })
        .join();
        assert!(m.is_poisoned());
        *lock(&m) += 1;
        assert_eq!(*lock(&m), 2);
    }
}
