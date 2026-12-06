// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The one lock every macOS call that reaches Carbon takes.
//!
//! Apple documents Carbon's `RegisterEventHotKey` as not thread safe
//! (`CarbonEvents.h`). global-hotkey's macOS manager calls it before it
//! takes the mutex of its table of hotkeys, and calls `UnregisterEventHotKey`,
//! `InstallEventHandler`, and `RemoveEventHandler` beside it
//! (`macos/mod.rs:69`, `:127`, `:151-159`, `:211`, `:326`), though it
//! asserts the manager `Sync` (`macos/mod.rs:47-48`). Ruby's global VM lock
//! kept those calls one at a time until a frozen manager could be shared
//! between Ractors, each of which has a separate lock. This lock is the
//! gem's, not the crate's: it makes a second Ractor wait its turn, as the
//! GVL made a second thread wait.
//!
//! The lock is one atomic flag, taken by a caller that tries again every
//! millisecond until it has the flag or Ruby asks for the thread back, so
//! that the wait ends on `Timeout`, `Thread#kill`, `Thread#raise`, a
//! signal's handler, and the process's exit. A `Mutex` cannot be left once a
//! thread waits on it, and a forked child inherits a lock held by a thread it
//! lacks, so a child's wait for it would have no end. A retry costs a
//! caller that finds the lock held a millisecond at most, where a call into
//! Carbon takes far less, and Ractors contend only when they share a
//! manager. The flag holds no mutex that `fork` could copy locked, and
//! nothing in it is reset in a child: a child must not use Carbon at all
//! (`gems/global_hotkey/docs/contributors/design.md`, "What the gem leaves to
//! its caller").
//!
//! Only macOS has Carbon's calls to serialize.

use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::Duration;

use magnus::{Error, Ruby};

use crate::gvl::{self, Unblock};
use crate::owned::exhume;

/// Whether a call holds the lock.
static HELD: AtomicBool = AtomicBool::new(false);

/// How long a caller that found the lock held sleeps before it tries again.
const RETRY: Duration = Duration::from_millis(1);

/// The lock, held until this drops.
pub struct Held {
    #[cfg(feature = "test-hooks")]
    entry: Option<probe::Entry>,
}

impl Held {
    #[cfg(feature = "test-hooks")]
    fn new() -> Self {
        Self {
            entry: Some(probe::enter()),
        }
    }

    #[cfg(not(feature = "test-hooks"))]
    const fn new() -> Self {
        Self {}
    }
}

impl Drop for Held {
    fn drop(&mut self) {
        // The probe counts the call out before another caller can count in.
        #[cfg(feature = "test-hooks")]
        drop(self.entry.take());
        HELD.store(false, Ordering::Release);
    }
}

/// Takes the lock, trying again until `give_up` answers `true` after a
/// failed try. Returns `None` if it gave up. A lock that is free is taken
/// whatever `give_up` says.
fn acquire(give_up: impl Fn() -> bool) -> Option<Held> {
    loop {
        if HELD
            .compare_exchange(false, true, Ordering::Acquire, Ordering::Relaxed)
            .is_ok()
        {
            return Some(Held::new());
        }
        if give_up() {
            return None;
        }
        thread::sleep(RETRY);
    }
}

/// Runs `work`, which reaches Carbon, one call at a time in the process,
/// and does not give up. For a drop, which no interrupt reaches
/// (`manager.rs`, `Drop for Platform`).
///
/// The work must touch no Ruby object and must not take this lock again:
/// the lock is not reentrant.
pub fn serialized<T>(work: impl FnOnce() -> T) -> T {
    let _held = acquire(|| false);
    work()
}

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

#[cfg(all(test, feature = "test-hooks"))]
mod tests {
    use super::{acquire, probe, serialized};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::thread;

    /// The tests share the one lock, so each takes it through `acquire`
    /// and one waits its turn for another's.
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
        // The other tests may enter too, one call at a time as well.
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

    /// The wait for a lock that stays held, as one inherited from a fork
    /// does, ends when its caller gives up.
    #[test]
    fn a_wait_for_a_lock_that_stays_held_ends_when_the_caller_gives_up() {
        let held = acquire(|| false).expect("the lock was free");
        let tries = AtomicUsize::new(0);
        let waited = thread::scope(|scope| {
            scope
                .spawn(|| acquire(|| tries.fetch_add(1, Ordering::SeqCst) >= 3).is_none())
                .join()
                .expect("the thread ran")
        });
        assert!(waited, "the wait took the lock while it was held");
        assert!(tries.load(Ordering::SeqCst) >= 4);
        drop(held);
        assert!(acquire(|| true).is_some(), "the lock is free again");
    }
}
