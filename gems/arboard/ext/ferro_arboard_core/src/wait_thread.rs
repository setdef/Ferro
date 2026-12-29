// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Work on a thread of its own, and its caller's wait for it, which Ruby's
//! unblocking function can end (the extension's `wait_thread.rs`).

use std::panic::{self, AssertUnwindSafe};
use std::sync::mpsc;
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread;

use crate::gvl::Unblock;
use crate::lock::Waiter;

/// Where the thread leaves its outcome for the caller.
struct Slot<T> {
    outcome: Mutex<Option<thread::Result<T>>>,
    filled: Condvar,
}

/// One caller's wait for work running on a thread of its own.
///
/// The caller and the thread each hold the slot, so whichever ends last
/// frees it, and an outcome nobody took drops with it.
pub struct Handoff<T> {
    slot: Arc<Slot<T>>,
}

/// The unblocking function of a write that waits: it wakes the caller from
/// whichever wait it is in, the one for its turn or the one for the thread.
pub struct Wake<'a, L, T> {
    waiter: &'a Waiter<'a, L>,
    handoff: &'a Handoff<T>,
}

impl<T> Slot<T> {
    fn fill(&self, outcome: thread::Result<T>) {
        *self.outcome.lock().unwrap_or_else(PoisonError::into_inner) = Some(outcome);
        self.filled.notify_all();
    }
}

impl<T: Send + 'static> Handoff<T> {
    #[must_use]
    pub fn new() -> Self {
        Self {
            slot: Arc::new(Slot {
                outcome: Mutex::new(None),
                filled: Condvar::new(),
            }),
        }
    }

    /// Runs `work` on a new thread, catching a panic in it as its outcome.
    /// If no thread can start, `work` runs here, as it did before the gem
    /// had such a thread.
    pub fn start(&self, work: impl FnOnce() -> T + Send + 'static) {
        self.start_on(work, |thread| {
            std::thread::Builder::new()
                .name("ferro-arboard wait".to_owned())
                .spawn(thread)
                .is_ok()
        });
    }

    /// `start`, with the way to start a thread passed in, so a test can
    /// refuse it. `spawn` answers whether the thread started.
    fn start_on<W, S>(&self, work: W, spawn: S)
    where
        W: FnOnce() -> T + Send + 'static,
        S: FnOnce(Box<dyn FnOnce() + Send>) -> bool,
    {
        // The work goes to the thread only once it has started, so a
        // refused start leaves the work here to run.
        let (send, receive) = mpsc::sync_channel::<W>(1);
        let slot = Arc::clone(&self.slot);
        let started = spawn(Box::new(move || {
            if let Ok(work) = receive.recv() {
                slot.fill(panic::catch_unwind(AssertUnwindSafe(work)));
            }
        }));
        let unsent = if started {
            send.send(work).err().map(|unsent| unsent.0)
        } else {
            Some(work)
        };
        if let Some(work) = unsent {
            self.slot.fill(panic::catch_unwind(AssertUnwindSafe(work)));
        }
    }

    /// Waits for the outcome. Returns `None` once `interrupted` answers
    /// `true`, which it is asked under the slot's mutex, before each wait
    /// and after each wake. An outcome already there wins over an
    /// interrupt: the work is done, and Ruby discards its value if the
    /// interrupt raises.
    pub fn wait(&self, interrupted: impl Fn() -> bool) -> Option<thread::Result<T>> {
        let mut outcome = self
            .slot
            .outcome
            .lock()
            .unwrap_or_else(PoisonError::into_inner);
        loop {
            if let Some(ready) = outcome.take() {
                return Some(ready);
            }
            if interrupted() {
                return None;
            }
            outcome = self
                .slot
                .filled
                .wait(outcome)
                .unwrap_or_else(PoisonError::into_inner);
        }
    }

    /// Wakes `wait`, so it asks `interrupted` again. Taking the mutex first
    /// means a caller that asked before the flag was set is waiting by now,
    /// and wakes.
    fn wake(&self) {
        drop(
            self.slot
                .outcome
                .lock()
                .unwrap_or_else(PoisonError::into_inner),
        );
        self.slot.filled.notify_all();
    }
}

impl<T: Send + 'static> Default for Handoff<T> {
    fn default() -> Self {
        Self::new()
    }
}

impl<'a, L, T> Wake<'a, L, T> {
    /// The unblocking function of the wait for `handoff` by `waiter`.
    #[must_use]
    pub const fn new(waiter: &'a Waiter<'a, L>, handoff: &'a Handoff<T>) -> Self {
        Self { waiter, handoff }
    }
}

impl<L: Send, T: Send + 'static> Unblock for Wake<'_, L, T> {
    /// Sets the waiter's flag, which wakes a wait for the turn, then wakes
    /// a wait for the thread, which reads the same flag.
    fn unblock(&self) {
        self.waiter.unblock();
        self.handoff.wake();
    }
}

#[cfg(test)]
mod tests {
    use super::{Handoff, Wake};
    use crate::gvl::Unblock as _;
    use crate::lock::Lock;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{mpsc, Arc};
    use std::thread;
    use std::time::{Duration, Instant};

    /// Gives up once `flag` is set, clearing it, as `Waiter::interrupted`
    /// does.
    fn asked(flag: &AtomicBool) -> impl Fn() -> bool + '_ {
        || flag.swap(false, Ordering::Relaxed)
    }

    #[test]
    fn the_work_runs_on_another_thread_and_its_value_comes_back() {
        let handoff = Handoff::new();
        let caller = thread::current().id();
        handoff.start(move || thread::current().id() != caller);
        let flag = AtomicBool::new(false);
        let outcome = handoff.wait(asked(&flag)).expect("not interrupted");
        assert!(outcome.expect("no panic"), "the work ran on this thread");
    }

    #[test]
    fn a_panic_in_the_work_is_its_outcome() {
        let handoff = Handoff::<u8>::new();
        handoff.start(|| panic!("inside"));
        let flag = AtomicBool::new(false);
        let payload = handoff
            .wait(asked(&flag))
            .expect("not interrupted")
            .expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));
    }

    #[test]
    fn the_work_runs_here_when_no_thread_can_start() {
        let handoff = Handoff::new();
        let caller = thread::current().id();
        handoff.start_on(move || thread::current().id(), |_refused| false);
        let flag = AtomicBool::new(false);
        let ran_on = handoff.wait(asked(&flag)).expect("not interrupted");
        assert_eq!(ran_on.expect("no panic"), caller);
    }

    /// A wake while the caller waits, with the flag set, ends the wait
    /// without the outcome. The work goes on, and a later wait gets it.
    #[test]
    fn a_wake_with_the_flag_set_ends_the_wait_and_the_work_goes_on() {
        let handoff = Handoff::new();
        let (finish, finishes) = mpsc::channel::<()>();
        handoff.start(move || finishes.recv().map_or(0, |()| 7));
        let flag = AtomicBool::new(false);
        let (waiting, waits) = mpsc::channel();
        let (ended, ends) = mpsc::channel();
        thread::scope(|scope| {
            scope.spawn(|| {
                waiting.send(()).expect("the test listens");
                ended
                    .send(handoff.wait(asked(&flag)).is_none())
                    .expect("the test listens");
            });
            waits.recv().expect("the waiter starts");
            flag.store(true, Ordering::Relaxed);
            handoff.wake();
            // The timeout only turns a lost wake into a failure rather than
            // a hang: no run passes by it.
            let gave_up = ends.recv_timeout(Duration::from_secs(30));
            // Ends the work, and with it a wait whose wake was lost.
            finish.send(()).expect("the work listens");
            assert_eq!(gave_up, Ok(true), "the wake ended the wait");
        });
        let outcome = handoff.wait(asked(&flag)).expect("not interrupted");
        assert_eq!(outcome.expect("no panic"), 7);
    }

    /// The case `Thread#raise` makes: the caller stops waiting and drops its
    /// handle, and the thread still holds the turn, gives it back when the
    /// work returns, and drops the outcome nobody takes.
    #[test]
    fn the_thread_keeps_the_turn_after_the_caller_is_gone() {
        let lock = Arc::new(Lock::new(0, None));
        let turn = lock.waiter().hold().expect("free");
        let (finish, finishes) = mpsc::channel::<()>();
        let handoff = Handoff::new();
        handoff.start(move || {
            let _ = finishes.recv();
            turn.with(|value| *value += 1);
            drop(turn);
        });
        drop(handoff);
        assert!(lock.try_lock().is_none(), "the thread holds the turn");
        finish.send(()).expect("the work listens");
        let deadline = Instant::now() + Duration::from_secs(30);
        while lock.try_lock().is_none() {
            assert!(Instant::now() < deadline, "the turn never came back");
            thread::yield_now();
        }
        assert_eq!(*lock.try_lock().expect("free"), 1);
    }

    /// The unblocking function sets the waiter's flag and wakes a caller
    /// waiting for the thread, which reads that flag.
    #[test]
    fn the_unblocking_function_ends_a_wait_for_the_thread() {
        let lock = Arc::new(Lock::new((), None));
        let waiter = lock.waiter();
        let handoff = Handoff::new();
        let (finish, finishes) = mpsc::channel::<()>();
        handoff.start(move || finishes.recv().is_ok());
        let wake = Wake {
            waiter: &waiter,
            handoff: &handoff,
        };
        let (waiting, waits) = mpsc::channel();
        let (ended, ends) = mpsc::channel();
        thread::scope(|scope| {
            scope.spawn(|| {
                waiting.send(()).expect("the test listens");
                ended
                    .send(handoff.wait(|| waiter.interrupted()).is_none())
                    .expect("the test listens");
            });
            waits.recv().expect("the caller starts");
            wake.unblock();
            let gave_up = ends.recv_timeout(Duration::from_secs(30));
            finish.send(()).expect("the work listens");
            assert_eq!(gave_up, Ok(true), "the unblocking function ended the wait");
        });
    }
}
