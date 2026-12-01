// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The one lock every macOS call that reaches Carbon takes
//! (`doc/contributors/design/gems/global_hotkey.md`, "Carbon's lock").
//!
//! Apple documents Carbon's `RegisterEventHotKey` as not thread safe
//! (`CarbonEvents.h`). global-hotkey's macOS manager calls it before it
//! takes the mutex of its table of hotkeys, and calls `UnregisterEventHotKey`,
//! `InstallEventHandler`, and `RemoveEventHandler` beside it
//! (`macos/mod.rs:59`, `:118`, `:142-145`, `:196`, `:304`), though it
//! asserts the manager `Sync` (`macos/mod.rs:41-42`). Ruby's global VM lock
//! kept those calls one at a time until a frozen manager could be shared
//! between Ractors, each of which has a separate lock. This lock is the
//! gem's, not the crate's: it makes a second Ractor wait its turn, as the
//! GVL made a second thread wait.
//!
//! Every other platform runs the work as it is.

/// Runs `work`, which reaches Carbon, one call at a time in the process.
///
/// The work must touch no Ruby object and must not take this lock again:
/// the lock is not reentrant.
#[cfg(target_os = "macos")]
pub fn serialized<T>(work: impl FnOnce() -> T) -> T {
    use std::sync::{Mutex, PoisonError};

    static LOCK: Mutex<()> = Mutex::new(());
    // A panic in the work is caught by every caller, so the lock holds no
    // state a panic could leave broken.
    let _held = LOCK.lock().unwrap_or_else(PoisonError::into_inner);
    #[cfg(feature = "test-hooks")]
    let _entry = probe::enter();
    work()
}

/// Runs `work`: only macOS has Carbon's calls to serialize.
#[cfg(not(target_os = "macos"))]
pub fn serialized<T>(work: impl FnOnce() -> T) -> T {
    work()
}

/// Counts the calls inside the lock, and the most there were at once, for
/// a test that the lock holds (`Cargo.toml`, `test-hooks`).
#[cfg(all(target_os = "macos", feature = "test-hooks"))]
pub mod probe {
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

#[cfg(all(test, target_os = "macos", feature = "test-hooks"))]
mod tests {
    use super::{probe, serialized};
    use std::thread;

    #[test]
    fn two_threads_never_work_inside_the_lock_at_once() {
        probe::reset();
        let threads: Vec<_> = (0..8)
            .map(|_| {
                thread::spawn(|| {
                    for _ in 0..20 {
                        serialized(|| ());
                    }
                })
            })
            .collect();
        for thread in threads {
            thread.join().expect("the thread ran");
        }
        // The other test may enter too, one call at a time as well.
        let (entries, peak) = probe::read();
        assert!(entries >= 160, "the probe saw {entries} entries");
        assert_eq!(peak, 1);
    }

    #[test]
    fn a_panic_in_the_work_leaves_the_lock_usable() {
        let panicked = std::panic::catch_unwind(|| serialized(|| panic!("inside")));
        assert!(panicked.is_err());
        assert_eq!(serialized(|| 7), 7);
    }
}
