// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Runs a Linux manager call on a thread of its own, so that an interrupt
//! and the process's exit end the Ruby call
//! (`gems/global_hotkey/docs/contributors/design.md`, "Manager calls on
//! Linux").
//!
//! `register`, `unregister`, and their `_all` forms send their work to the
//! X11 thread the manager started, and wait on a channel for its answer
//! (global-hotkey 0.11.0 `src/platform_impl/x11/mod.rs:42-92`). The channel
//! is local to the crate's method, so nothing can end that wait from
//! outside, and it has no end when the X server stops answering, or in a
//! forked child, which has no X11 thread at all. Run on the calling thread
//! with the GVL released, such a wait could not be cut short:
//! `Thread#raise`, `Thread#kill`, and Ctrl-C took effect when it returned,
//! and a process could not exit while a thread waited there, since Ruby's
//! exit kills every other thread and waits for each to finish
//! (`rb_thread_terminate_all`, `thread.c:484-493` at Ruby v4.0.9). A Rust
//! program whose `main` returns ends its waiting threads with it.
//!
//! So the calling thread starts a thread of the gem's that makes the call,
//! then waits for that thread's outcome with the GVL released, a wait that
//! Ruby's unblocking function ends ([`Wake`]). An interrupt that raises ends
//! the Ruby call there; one that raises nothing waits again. The thread
//! touches nothing of Ruby's: the call takes and returns Rust values, and
//! the outcome becomes a Ruby value on the calling thread once it has the
//! GVL back. The thread is never joined, and the process's exit ends it, as
//! it ends a Rust program's.
//!
//! This is ferro-notify_rust's `wait_thread.rs` (`gems/notify_rust`;
//! `gems/notify_rust/docs/contributors/design.md`, "A wait for the person on
//! Linux"), itself ferro-arboard's (`gems/arboard`;
//! `gems/arboard/docs/contributors/design.md`, "A write that waits"), without
//! the pumping of a main run loop and the turn with a clipboard. Their
//! author, Kerrick Long, licenses this copy as Apache-2.0 OR MIT with the
//! rest of ferro-global_hotkey.

use magnus::{Error, Ruby};
use std::panic::{self, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread;

use crate::gvl::{self, Unblock};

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

/// The unblocking function of the wait: it sets the flag the wait reads,
/// then wakes the wait.
struct Wake<'a, T> {
    handoff: &'a Handoff<T>,
    interrupted: AtomicBool,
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
                .name("ferro-global_hotkey wait".to_owned())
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

impl<'a, T: Send + 'static> Wake<'a, T> {
    const fn new(handoff: &'a Handoff<T>) -> Self {
        Self {
            handoff,
            interrupted: AtomicBool::new(false),
        }
    }

    /// Whether Ruby asked for the thread back since this last answered
    /// `true`.
    fn interrupted(&self) -> bool {
        self.interrupted.swap(false, Ordering::Relaxed)
    }
}

impl<T: Send + 'static> Unblock for Wake<'_, T> {
    fn unblock(&self) {
        self.interrupted.store(true, Ordering::Relaxed);
        self.handoff.wake();
    }
}

/// Runs `work` on a thread of its own and waits for its outcome with the
/// GVL released: its value, or the payload of a panic in it. Or returns the
/// exception an interrupt raised, which leaves the thread running.
pub fn run<T>(
    ruby: &Ruby,
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<thread::Result<T>, Error>
where
    T: Send + 'static,
{
    let handoff = Handoff::new();
    let wake = Wake::new(&handoff);
    let mut work = Some(work);
    let outcome = gvl::wait_until(ruby, &wake, || {
        if let Some(unstarted) = work.take() {
            handoff.start(unstarted);
        }
        handoff.wait(|| wake.interrupted())
    })?;
    Ok(outcome.and_then(|outcome| outcome))
}

#[cfg(test)]
mod tests {
    use super::{Handoff, Wake};
    use crate::gvl::Unblock as _;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::mpsc;
    use std::thread;
    use std::time::Duration;

    /// Gives up once `flag` is set, clearing it, as `Wake::interrupted`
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

    #[test]
    fn a_panic_in_the_work_is_its_outcome_when_no_thread_can_start() {
        let handoff = Handoff::<u8>::new();
        handoff.start_on(|| panic!("here"), |_refused| false);
        let flag = AtomicBool::new(false);
        let payload = handoff
            .wait(asked(&flag))
            .expect("not interrupted")
            .expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"here"));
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
    /// handle, and the thread goes on and drops the outcome nobody takes.
    #[test]
    fn the_thread_goes_on_after_the_caller_is_gone() {
        let handoff = Handoff::new();
        let (finish, finishes) = mpsc::channel::<()>();
        let (done, dones) = mpsc::channel::<()>();
        handoff.start(move || {
            let _ = finishes.recv();
            done.send(()).expect("the test listens");
        });
        drop(handoff);
        finish.send(()).expect("the work listens");
        dones
            .recv_timeout(Duration::from_secs(30))
            .expect("the work finished");
    }

    /// The unblocking function sets the flag and wakes a caller waiting for
    /// the thread, which reads that flag.
    #[test]
    fn the_unblocking_function_ends_a_wait_for_the_thread() {
        let handoff = Handoff::new();
        let (finish, finishes) = mpsc::channel::<()>();
        handoff.start(move || finishes.recv().is_ok());
        let wake = Wake::new(&handoff);
        let (waiting, waits) = mpsc::channel();
        let (ended, ends) = mpsc::channel();
        thread::scope(|scope| {
            scope.spawn(|| {
                waiting.send(()).expect("the test listens");
                ended
                    .send(handoff.wait(|| wake.interrupted()).is_none())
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
