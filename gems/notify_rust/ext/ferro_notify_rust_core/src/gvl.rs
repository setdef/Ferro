// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What runs on either side of the call that releases Ruby's global VM
//! lock, which the library's `gvl.rs` makes: the functions Ruby calls,
//! the loop around the call, and the wait on a future.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, PoisonError};
use std::task::{Context, Poll, Wake, Waker};
use std::thread::Thread;

/// What Ruby calls when it wants the thread back from work running without
/// the GVL: Ruby's unblocking function.
///
/// Ruby calls it from another thread, possibly another Ractor's, without
/// the GVL, holding the waiting thread's interrupt lock (`thread.c:353-383`
/// at Ruby v4.0.9), hence `Sync`. It touches nothing of Ruby's, never
/// unwinds, and never waits for long.
pub trait Unblock: Sync {
    fn unblock(&self);
}

/// One piece of work: a wait that may give up, the work it lets run, and
/// the slot their outcome lands in.
pub struct Call<W, F, T> {
    wait: W,
    work: Option<F>,
    outcome: Option<std::thread::Result<T>>,
}

impl<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T> Call<W, F, T> {
    pub const fn new(wait: W, work: F) -> Self {
        Self {
            wait,
            work: Some(work),
            outcome: None,
        }
    }

    /// Waits and, if the wait did not give up, runs the work, catching a
    /// panic in either as the outcome.
    fn run(&mut self) {
        let Some(work) = self.work.take() else {
            return;
        };
        match panic::catch_unwind(AssertUnwindSafe(&mut self.wait)) {
            Ok(Some(ready)) => {
                self.outcome = Some(panic::catch_unwind(AssertUnwindSafe(|| work(ready))));
            }
            Ok(None) => self.work = Some(work),
            Err(payload) => self.outcome = Some(Err(payload)),
        }
    }
}

/// How many calls have run with the GVL released, in this process.
///
/// The gem's tests read it, through a hook of the extension's, to tell that a
/// call released the GVL. The count is in every build all the same: a Cargo
/// feature that turned it on would change the names of the library's symbols,
/// and another gem's extension could not load beside a build with it
/// (`gems/notify_rust/docs/contributors/design.md`, "The count of releases").
static RELEASES: AtomicUsize = AtomicUsize::new(0);

/// How many times this process has run work with the GVL released.
///
/// Whether another Ruby thread runs meanwhile is up to Ruby's scheduler: from
/// Ruby 4.0.6 on, a thread returning from a short blocking region takes the
/// GVL straight back when the thread it woke has not started yet
/// (`thread_pthread.c:846-867` and `:1055-1066` at v4.0.9).
#[must_use]
pub fn releases() -> usize {
    RELEASES.load(Ordering::Relaxed)
}

/// The function Ruby runs without the GVL. It runs the call once, counts it,
/// and touches nothing of Ruby's.
pub extern "C" fn run<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T>(
    data: *mut c_void,
) -> *mut c_void {
    // SAFETY: `data` is the `&mut Call` that `release_and_run` (or a test)
    // passed in, and it outlives this call: `rb_nogvl` calls `func`
    // synchronously on the calling thread and returns only after it does
    // (`thread.c:1628-1631` at Ruby v4.0.9), so nothing else holds the
    // reference meanwhile. The unblocking function's argument is a
    // different object, which the call only borrows shared.
    #[allow(unsafe_code)]
    let call = unsafe { &mut *data.cast::<Call<W, F, T>>() };
    RELEASES.fetch_add(1, Ordering::Relaxed);
    call.run();
    ptr::null_mut()
}

/// Ruby's unblocking function: passes Ruby's request on to `U`.
pub extern "C" fn interrupt<U: Unblock>(data: *mut c_void) {
    // SAFETY: `data` is the `&U` that `release_and_run` passed, which
    // outlives `rb_thread_call_without_gvl`. Ruby calls this only between
    // registering it and clearing it, both under the thread's interrupt
    // lock, which Ruby also holds while calling it (`thread.c:319-351`,
    // `:353-383` at Ruby v4.0.9), and it clears it before returning
    // (`blocking_region_end`, `thread.c:1546-1551`). Ruby never calls it
    // from a signal handler, which only an `RB_NOGVL_UBF_ASYNC_SAFE` call
    // allows (`thread_pthread.c:2684-2686`, `thread.c:1621-1624`). `U` is
    // `Sync`, so a shared reference may be used from this thread.
    #[allow(unsafe_code)]
    let unblock = unsafe { &*data.cast_const().cast::<U>() };
    // A panic cannot unwind out of an `extern "C"` function; `unblock`
    // does not panic, and if it did, the wait would only go on.
    let _ = panic::catch_unwind(AssertUnwindSafe(|| unblock.unblock()));
}

/// The loop, with Ruby's call passed in so tests can drive it.
///
/// Each try runs the call. When the wait gave up for an interrupt that
/// raised nothing (a signal trap that returned, `Thread#wakeup`), the call
/// runs again. An `Err` from a try (the exception an interrupt raised) is
/// returned, and drops the work unrun or the outcome unread.
///
/// # Errors
///
/// What `try_released` returned.
pub fn drive<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T, E>(
    mut call: Call<W, F, T>,
    mut try_released: impl FnMut(&mut Call<W, F, T>) -> Result<(), E>,
) -> Result<std::thread::Result<T>, E> {
    loop {
        try_released(&mut call)?;
        if let Some(outcome) = call.outcome.take() {
            return Ok(outcome);
        }
    }
}

/// The native thread waiting on a future, and whether Ruby has
/// interrupted it.
///
/// The thread is recorded where the wait parks, inside the released
/// region, not where the waiter is made: a Ruby thread may resume on
/// another native thread between tries, as it can under the M:N scheduler
/// (always on in Ractors other than the main one, Ruby NEWS for 3.3.0),
/// and the waker must unpark the thread that parked.
#[derive(Default)]
pub struct Waiter {
    thread: Mutex<Option<Thread>>,
    interrupted: AtomicBool,
}

impl Waiter {
    /// A waiter whose thread is not known yet.
    #[must_use]
    pub fn new() -> Arc<Self> {
        Arc::new(Self::default())
    }

    /// Records the current native thread as the one to unpark.
    fn park_here(&self) {
        *self.thread.lock().unwrap_or_else(PoisonError::into_inner) = Some(std::thread::current());
    }

    /// Unparks the recorded thread, if one has parked here.
    fn unpark(&self) {
        if let Some(thread) = self
            .thread
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_ref()
        {
            thread.unpark();
        }
    }

    /// Marks the wait interrupted and wakes the thread. An interrupt that
    /// comes before the thread is recorded is seen at its next check.
    pub fn interrupt(&self) {
        self.interrupted.store(true, Ordering::Release);
        self.unpark();
    }

    fn take_interrupt(&self) -> bool {
        self.interrupted.swap(false, Ordering::AcqRel)
    }
}

impl Wake for Waiter {
    fn wake(self: Arc<Self>) {
        self.unpark();
    }

    fn wake_by_ref(self: &Arc<Self>) {
        self.unpark();
    }
}

/// Ruby's unblocking function for a wait on a future: interrupts the waiter. It
/// stores a flag and unparks a thread under the waiter's own lock, which
/// no Ruby lock guards and which is held only to read or replace the
/// thread.
impl Unblock for Waiter {
    fn unblock(&self) {
        self.interrupt();
    }
}

/// Polls `poll` until it is ready or the waiter is interrupted, parking
/// the thread between polls. `Poll::Pending` means interrupted.
pub fn poll_until<T>(
    waiter: &Arc<Waiter>,
    mut poll: impl FnMut(&mut Context<'_>) -> Poll<T>,
) -> Poll<T> {
    waiter.park_here();
    let waker = Waker::from(Arc::clone(waiter));
    let mut context = Context::from_waker(&waker);
    loop {
        if let Poll::Ready(value) = poll(&mut context) {
            return Poll::Ready(value);
        }
        if waiter.take_interrupt() {
            return Poll::Pending;
        }
        std::thread::park();
    }
}

#[cfg(test)]
mod tests {
    use super::{drive, interrupt, poll_until, releases, run, Call, Unblock, Waiter};
    use std::cell::Cell;
    use std::ffi::c_void;
    use std::ptr;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::task::Poll;

    fn call_run<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T>(call: &mut Call<W, F, T>) {
        run::<W, F, G, T>(ptr::from_mut(call).cast::<c_void>());
    }

    #[test]
    fn run_runs_the_work_once_on_what_the_wait_gave() {
        let runs = Cell::new(0);
        let mut call = Call::new(
            || Some(4),
            |ready| {
                runs.set(runs.get() + 1);
                ready * 2
            },
        );
        call_run(&mut call);
        call_run(&mut call);
        assert!(matches!(call.outcome, Some(Ok(8))));
        assert_eq!(runs.get(), 1);
    }

    /// Other tests run work beside this one, so the count may grow by more.
    #[test]
    fn each_run_counts_a_release() {
        let before = releases();
        let mut call = Call::new(|| Some(()), |()| ());
        call_run(&mut call);
        call_run(&mut call);
        assert!(releases() >= before + 2);
    }

    #[test]
    fn a_wait_that_gives_up_keeps_the_work_for_the_next_run() {
        let waits = Cell::new(0);
        let mut call = Call::new(
            || {
                waits.set(waits.get() + 1);
                (waits.get() > 1).then_some(3)
            },
            |ready| ready,
        );
        call_run(&mut call);
        assert!(call.outcome.is_none());
        call_run(&mut call);
        assert!(matches!(call.outcome, Some(Ok(3))));
    }

    #[test]
    fn run_catches_a_panic_in_the_work_or_the_wait_as_the_outcome() {
        let mut call = Call::new(|| Some(()), |()| -> u8 { panic!("inside") });
        call_run(&mut call);
        let payload = call
            .outcome
            .expect("the work ran")
            .expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));

        let mut call = Call::new(|| -> Option<()> { panic!("waiting") }, |()| 0_u8);
        call_run(&mut call);
        let payload = call
            .outcome
            .expect("the wait ran")
            .expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"waiting"));
    }

    #[test]
    fn a_try_that_gave_up_runs_again() {
        let tries = Cell::new(0);
        let call = Call::new(|| (tries.get() > 1).then_some(5), |ready| ready);
        let outcome = drive(call, |call| -> Result<(), ()> {
            tries.set(tries.get() + 1);
            call_run(call);
            Ok(())
        });
        assert!(matches!(outcome, Ok(Ok(5))));
        assert_eq!(tries.get(), 2);
    }

    #[test]
    fn an_interrupt_that_raises_before_the_work_drops_it_unrun() {
        let ran = Cell::new(false);
        let call = Call::new(|| Some(()), |()| ran.set(true));
        let outcome = drive(call, |_| Err("Interrupt"));
        assert_eq!(outcome.err(), Some("Interrupt"));
        assert!(!ran.get());
    }

    #[test]
    fn an_interrupt_that_raises_after_the_work_drops_its_value() {
        struct Value<'a>(&'a Cell<bool>);
        impl Drop for Value<'_> {
            fn drop(&mut self) {
                self.0.set(true);
            }
        }
        let dropped = Cell::new(false);
        let call = Call::new(|| Some(()), |()| Value(&dropped));
        let outcome = drive(call, |call| {
            call_run(call);
            Err("Interrupt")
        });
        assert!(matches!(outcome, Err("Interrupt")));
        assert!(dropped.get());
    }

    #[test]
    fn the_unblocking_function_reaches_its_argument() {
        struct Flag(AtomicBool);
        impl Unblock for Flag {
            fn unblock(&self) {
                self.0.store(true, Ordering::Relaxed);
            }
        }
        let flag = Flag(AtomicBool::new(false));
        interrupt::<Flag>(ptr::from_ref(&flag).cast_mut().cast::<c_void>());
        assert!(flag.0.load(Ordering::Relaxed));
    }

    #[test]
    fn poll_until_waits_for_the_waker() {
        let waiter = Waiter::new();
        let mut polls = 0;
        let outcome = poll_until(&waiter, |context| {
            polls += 1;
            if polls == 3 {
                Poll::Ready(polls)
            } else {
                let waker = context.waker().clone();
                std::thread::spawn(move || waker.wake());
                Poll::Pending
            }
        });
        assert_eq!(outcome, Poll::Ready(3));
    }

    /// A waiter made on one thread and waited on from another wakes the
    /// thread that waits, as a Ruby thread that moved native threads needs.
    #[test]
    fn the_waker_unparks_the_thread_that_parked_not_the_one_that_made_it() {
        let waiter = Waiter::new();
        let (done, result) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let mut polls = 0;
            let outcome = poll_until(&waiter, |context| {
                polls += 1;
                if polls == 2 {
                    Poll::Ready(polls)
                } else {
                    let waker = context.waker().clone();
                    std::thread::spawn(move || waker.wake());
                    Poll::Pending
                }
            });
            let _ = done.send(outcome);
        });
        // The timeout only turns a lost wake into a failure rather than a
        // hang: no run passes by it.
        let outcome = result
            .recv_timeout(std::time::Duration::from_secs(30))
            .expect("the waiting thread was woken");
        assert_eq!(outcome, Poll::Ready(2));
    }

    #[test]
    fn unblocking_stops_poll_until_and_keeps_the_future_pending() {
        let waiter = Waiter::new();
        let (polled, polls) = std::sync::mpsc::channel();
        let other = std::sync::Arc::clone(&waiter);
        let interrupter = std::thread::spawn(move || {
            polls.recv().expect("the wait polls");
            other.unblock();
        });
        let outcome: Poll<()> = poll_until(&waiter, |_| {
            let _ = polled.send(());
            Poll::Pending
        });
        interrupter.join().expect("the interrupter ran");
        assert_eq!(outcome, Poll::Pending);
    }
}
