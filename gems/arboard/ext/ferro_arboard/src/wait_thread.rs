// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs a write that waits on a thread of its own, so that an interrupt and
//! the process's exit end the Ruby call (`docs/contributors/design/gems/arboard.md`,
//! "A write that waits").
//!
//! On Linux, a `Set` with `wait`, `wait_until`, or `wait_once` serves the
//! clipboard until another program takes it, and arboard offers no way to
//! end that wait (arboard `src/platform/linux/x11.rs:281-296`,
//! `wayland.rs:63-68`). Run on the calling thread, with the GVL released,
//! it could not be cut short: `Thread#raise`, `Thread#kill`, and Ctrl-C took
//! effect when it returned, and a process could not exit while a thread
//! waited there, since Ruby's exit kills every other thread and waits for
//! each to finish (`rb_thread_terminate_all`, `thread.c:484-493` at Ruby
//! v4.0.9). A Rust program whose `main` returns ends its waiting threads
//! with it.
//!
//! So the calling thread waits for its turn with the clipboard, as every
//! call does, and hands the turn and the write to a thread of the gem's.
//! Then it waits for that thread's outcome with the GVL released, a wait
//! that Ruby's unblocking function ends ([`Wake`]). An interrupt that
//! raises ends the Ruby call there; one that raises nothing waits again.
//! The thread keeps the turn until arboard returns, as a Rust thread that
//! holds `&mut Clipboard` keeps it, then gives it back, so a later call on
//! the same clipboard waits for its turn until then. It touches nothing of
//! Ruby's: the write is Rust values, and the outcome becomes a Ruby value
//! on the calling thread once it has the GVL back. The thread is never
//! joined, and the process's exit ends it, as it ends a Rust program's.

use std::panic::{self, AssertUnwindSafe};
use std::sync::mpsc;
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread;

use magnus::{Error, Ruby};

use crate::gvl::{self, Unblock};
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
struct Handoff<T> {
    slot: Arc<Slot<T>>,
}

/// The unblocking function of a write that waits: it wakes the caller from
/// whichever wait it is in, the one for its turn or the one for the thread.
struct Wake<'a, L, T> {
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
    fn new() -> Self {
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
    fn start(&self, work: impl FnOnce() -> T + Send + 'static) {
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
    fn wait(&self, interrupted: impl Fn() -> bool) -> Option<thread::Result<T>> {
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

impl<L: Send, T: Send + 'static> Unblock for Wake<'_, L, T> {
    /// Sets the waiter's flag, which wakes a wait for the turn, then wakes
    /// a wait for the thread, which reads the same flag.
    fn unblock(&self) {
        self.waiter.unblock();
        self.handoff.wake();
    }
}

/// Waits with the GVL released for a turn from `waiter`, runs `work` on
/// the value on a thread of its own, holding the turn, and returns its
/// outcome: its value, or the payload of a panic in it. Or returns the
/// exception an interrupt raised, before the work started or while it ran.
/// The thread then goes on, and gives the turn back when `work` returns.
pub fn run<L, T>(
    ruby: &Ruby,
    waiter: &Waiter<'_, L>,
    work: impl FnOnce(&mut L) -> T + Send + 'static,
) -> Result<thread::Result<T>, Error>
where
    L: Send + 'static,
    T: Send + 'static,
{
    let handoff = Handoff::new();
    let wake = Wake {
        waiter,
        handoff: &handoff,
    };
    let mut work = Some(work);
    let outcome = gvl::without_gvl(
        ruby,
        &wake,
        || {
            if let Some(unstarted) = work.take() {
                let Some(turn) = waiter.hold() else {
                    work = Some(unstarted);
                    return None;
                };
                handoff.start(move || {
                    let value = turn.with(unstarted);
                    // The turn ends before the outcome is there, so the
                    // caller's next call finds the clipboard free.
                    drop(turn);
                    value
                });
            }
            handoff.wait(|| waiter.interrupted())
        },
        |outcome| outcome,
    )?;
    Ok(outcome.and_then(|outcome| outcome))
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
