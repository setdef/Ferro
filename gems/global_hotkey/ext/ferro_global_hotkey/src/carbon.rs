// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The GVL side of the lock every macOS call that reaches Carbon takes,
//! which `ferro_global_hotkey_core` holds and documents.

use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;

use ferro_global_hotkey_core::carbon::acquire;
use ferro_global_hotkey_core::gvl::Unblock;
use ferro_global_hotkey_core::owned::exhume;
use magnus::{Error, Ruby};

use crate::gvl;

/// Ruby's unblocking function for the wait for the lock: it records that
/// Ruby wants the thread back, which the wait sees within [`RETRY`].
struct Wake(AtomicBool);

impl Unblock for Wake {
    fn unblock(&self) {
        self.0.store(true, Ordering::Relaxed);
    }
}

/// Runs `work`, which reaches Carbon, one call at a time in the process.
///
/// The wait for the lock runs with the GVL released and ends when Ruby
/// interrupts the thread: an interrupt that raises leaves with its exception
/// before `work` runs, and one that raises nothing (a trap that returns,
/// `Thread#wakeup`) waits again. Once the lock is held, `work` runs with the
/// GVL released, and an interrupt during it waits for it, since nothing
/// cancels a call in Carbon; an interrupt that raises after it discards its
/// value. Returns the work's value, or the payload of its panic, or the
/// exception an interrupt raised.
///
/// The work must touch no Ruby object and must not take this lock again.
pub fn run<T>(ruby: &Ruby, work: impl FnOnce() -> T) -> Result<thread::Result<T>, Error> {
    let wake = Wake(AtomicBool::new(false));
    let held = gvl::wait_until(ruby, &wake, || {
        // Before the lock: a manager it drops takes the lock itself.
        exhume();
        acquire(|| wake.0.swap(false, Ordering::Relaxed))
    })?;
    match held {
        Ok(held) => gvl::call(ruby, move || {
            let _held = held;
            // Declared after the lock, so it counts the call out before
            // another caller can count in.
            #[cfg(feature = "test-hooks")]
            let _entry = probe::enter();
            work()
        }),
        Err(payload) => Ok(Err(payload)),
    }
}

/// Counts the calls inside the lock, and the most there were at once, for
/// a test that the lock holds (`Cargo.toml`, `test-hooks`).
#[cfg(feature = "test-hooks")]
pub mod probe {
    use magnus::{Error, Ruby};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::thread;
    use std::time::Duration;

    static ACTIVE: AtomicUsize = AtomicUsize::new(0);
    static ENTRIES: AtomicUsize = AtomicUsize::new(0);
    static PEAK: AtomicUsize = AtomicUsize::new(0);

    /// One call inside the lock.
    pub struct Entry;

    /// Enters the probe, and stays a millisecond so that a second caller
    /// the lock failed to stop has time to arrive.
    pub fn enter() -> Entry {
        let active = ACTIVE.fetch_add(1, Ordering::SeqCst) + 1;
        PEAK.fetch_max(active, Ordering::SeqCst);
        ENTRIES.fetch_add(1, Ordering::SeqCst);
        thread::sleep(Duration::from_millis(1));
        Entry
    }

    impl Drop for Entry {
        fn drop(&mut self) {
            ACTIVE.fetch_sub(1, Ordering::SeqCst);
        }
    }

    /// Holds the lock for `seconds`, in a call that waits for it as a
    /// manager's does, so a test can fork while it is held.
    pub fn hold(ruby: &Ruby, seconds: f64) -> Result<(), Error> {
        let _ = super::run(ruby, || thread::sleep(Duration::from_secs_f64(seconds)))?;
        Ok(())
    }

    /// Forgets the entries and the peak so far.
    pub fn reset() {
        ENTRIES.store(0, Ordering::SeqCst);
        PEAK.store(0, Ordering::SeqCst);
    }

    /// How many calls entered since the reset, and the most at once.
    pub fn read() -> (usize, usize) {
        (ENTRIES.load(Ordering::SeqCst), PEAK.load(Ordering::SeqCst))
    }
}
