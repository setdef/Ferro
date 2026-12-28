// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

/// Whether a call holds the lock.
static HELD: AtomicBool = AtomicBool::new(false);

/// How long a caller that found the lock held sleeps before it tries again.
const RETRY: Duration = Duration::from_millis(1);

/// The lock, held until this drops.
pub struct Held(());

impl Drop for Held {
    fn drop(&mut self) {
        HELD.store(false, Ordering::Release);
    }
}

/// Takes the lock, trying again until `give_up` answers `true` after a
/// failed try. Returns `None` if it gave up. A lock that is free is taken
/// whatever `give_up` says.
#[must_use]
pub fn acquire(give_up: impl Fn() -> bool) -> Option<Held> {
    loop {
        if HELD
            .compare_exchange(false, true, Ordering::Acquire, Ordering::Relaxed)
            .is_ok()
        {
            return Some(Held(()));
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

#[cfg(test)]
mod tests {
    use super::{acquire, serialized};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::thread;
    use std::time::Duration;

    /// The tests share the one lock, so each takes it through `acquire`
    /// and one waits its turn for another's.
    #[test]
    fn two_threads_never_work_inside_the_lock_at_once() {
        let active = AtomicUsize::new(0);
        let peak = AtomicUsize::new(0);
        thread::scope(|scope| {
            for _ in 0..8 {
                scope.spawn(|| {
                    for _ in 0..5 {
                        serialized(|| {
                            peak.fetch_max(
                                active.fetch_add(1, Ordering::SeqCst) + 1,
                                Ordering::SeqCst,
                            );
                            // Time for a caller the lock failed to stop.
                            thread::sleep(Duration::from_millis(1));
                            active.fetch_sub(1, Ordering::SeqCst);
                        });
                    }
                });
            }
        });
        assert_eq!(peak.load(Ordering::SeqCst), 1);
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
