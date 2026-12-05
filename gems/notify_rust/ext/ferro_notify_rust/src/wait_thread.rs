// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs one of notify-rust's waits for the person on a thread of its own,
//! so that an interrupt and the process's exit end the Ruby call
//! (`docs/contributors/design/gems/notify_rust.md`, "A wait for the person on
//! Linux" and "A wait for the person on macOS and Windows").
//!
//! Linux's `handle_action` waits for the notification server's
//! `ActionInvoked` or `NotificationClosed` signal (`src/xdg/zbus_rs.rs:117-176`
//! in notify-rust 4.19.0), Windows' handle waits on a channel its toast's
//! callbacks feed (`src/windows.rs:109-144`), and the NS handle waits for
//! mac-notification-sys's answer (`src/macos/nsusernotifications.rs:23-139`),
//! each for as long as the person takes, and notify-rust offers no way to end
//! any of them. Run on the calling thread with the GVL released and no
//! unblocking function that ends it, such a wait could not be cut short:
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
//! On NS the answer reaches the gem's thread only while the process's main
//! thread runs its run loop. So a caller on the main thread runs that loop
//! itself while it waits, in slices, and between slices looks at the flag
//! the unblocking function sets and at the outcome
//! (`Handoff::wait_pumping`, `main_run_loop.rs`).
//!
//! This is ferro-arboard's `wait_thread.rs` (`gems/arboard`;
//! `docs/contributors/design/gems/arboard.md`, "A write that waits"), without
//! the turn with a clipboard, since no wait for the person shares anything
//! with another call. Their author, Kerrick Long, licenses this copy as MIT OR
//! Apache-2.0 with the rest of ferro-notify_rust.

use std::panic::{self, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread;
#[cfg(any(test, all(target_os = "macos", not(feature = "preview-macos-un"))))]
use std::time::Duration;

use magnus::{Error, Ruby};

use crate::gvl::{self, Unblock};
#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
use crate::main_run_loop;

/// The longest a pumping wait sleeps when the run loop had nothing to run,
/// before it runs the loop again: one of the loop's own slices.
#[cfg(any(test, all(target_os = "macos", not(feature = "preview-macos-un"))))]
const IDLE: Duration = Duration::from_millis(100);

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
                .name("ferro-notify_rust wait".to_owned())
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

    /// Waits for the outcome as `wait` does, running `pump` between looks
    /// at it: on NS, a slice of the main run loop, which must run for the
    /// thread's call to hear its answer. `pump` answers whether it ran
    /// anything; when it did not, this waits for the outcome or a wake for
    /// [`IDLE`] at most, so it does not spin, then runs it again.
    ///
    /// `interrupted` is asked between slices, so an interrupt ends the wait
    /// within one slice, however `pump` was woken.
    #[cfg(any(test, all(target_os = "macos", not(feature = "preview-macos-un"))))]
    fn wait_pumping(
        &self,
        interrupted: impl Fn() -> bool,
        mut pump: impl FnMut() -> bool,
    ) -> Option<thread::Result<T>> {
        loop {
            let mut outcome = self
                .slot
                .outcome
                .lock()
                .unwrap_or_else(PoisonError::into_inner);
            if let Some(ready) = outcome.take() {
                return Some(ready);
            }
            if interrupted() {
                return None;
            }
            drop(outcome);
            if !pump() {
                let outcome = self
                    .slot
                    .outcome
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner);
                if outcome.is_none() {
                    drop(
                        self.slot
                            .filled
                            .wait_timeout(outcome, IDLE)
                            .unwrap_or_else(PoisonError::into_inner),
                    );
                }
            }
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
/// exception an interrupt raised, which leaves the thread running. On NS, a
/// caller on the process's main thread runs the main run loop while it
/// waits, which the thread's call needs to hear its answer.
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
    let outcome = gvl::wait_until(
        ruby,
        &wake,
        || {
            if let Some(unstarted) = work.take() {
                handoff.start(unstarted);
            }
            #[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
            if main_run_loop::is_main_thread() {
                return handoff.wait_pumping(|| wake.interrupted(), main_run_loop::run_slice);
            }
            handoff.wait(|| wake.interrupted())
        },
        |outcome| outcome,
    )?;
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

    /// The case NS has: the work finishes only once the waiting thread has
    /// pumped, as mac-notification-sys's call hears its answer only while
    /// the main thread runs its run loop.
    #[test]
    fn a_pumping_wait_pumps_until_the_work_it_lets_finish_is_done() {
        let handoff = Handoff::new();
        let (answer, answers) = mpsc::channel::<u8>();
        handoff.start(move || answers.recv().unwrap_or(0));
        let flag = AtomicBool::new(false);
        let mut pumps = 0;
        let outcome = handoff
            .wait_pumping(asked(&flag), || {
                pumps += 1;
                if pumps == 3 {
                    answer.send(9).expect("the work listens");
                }
                true
            })
            .expect("not interrupted");
        assert_eq!(outcome.expect("no panic"), 9);
        assert!(pumps >= 3, "pumped {pumps} times");
    }

    /// An interrupt ends a pumping wait at the next look between pumps,
    /// and the work goes on.
    #[test]
    fn the_unblocking_function_ends_a_pumping_wait_and_the_work_goes_on() {
        let handoff = Handoff::new();
        let (finish, finishes) = mpsc::channel::<()>();
        handoff.start(move || finishes.recv().is_ok());
        let wake = Wake::new(&handoff);
        let mut pumps = 0;
        let gave_up = handoff.wait_pumping(
            || wake.interrupted(),
            || {
                pumps += 1;
                if pumps == 2 {
                    wake.unblock();
                }
                true
            },
        );
        assert!(gave_up.is_none(), "the interrupt ended the wait");
        assert_eq!(pumps, 2);
        finish.send(()).expect("the work listens");
        let outcome = handoff.wait(|| false).expect("not interrupted");
        assert!(outcome.expect("no panic"), "the work went on and finished");
    }

    /// A pump with nothing to run returns at once; the wait then sleeps
    /// between pumps instead of spinning. The work takes about three idle
    /// waits, so a wait that spun would pump many thousand times.
    #[test]
    fn a_pumping_wait_with_nothing_to_pump_sleeps_between_pumps() {
        let handoff = Handoff::new();
        handoff.start(|| thread::sleep(super::IDLE * 3));
        let flag = AtomicBool::new(false);
        let mut pumps = 0_u32;
        let outcome = handoff
            .wait_pumping(asked(&flag), || {
                pumps += 1;
                false
            })
            .expect("not interrupted");
        assert!(outcome.is_ok(), "no panic");
        assert!(pumps < 50, "pumped {pumps} times");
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
