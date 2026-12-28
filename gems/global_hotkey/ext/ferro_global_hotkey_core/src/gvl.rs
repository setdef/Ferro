// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The parts of a released wait that call nothing of Ruby's:
//!
//! the work and its outcome, the waits on crossbeam's channels, and the
//! loops that try again. The extension's `gvl.rs` hands these to Ruby, and
//! says how the wait behaves.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;
use std::time::Instant;

use crossbeam_channel::{Receiver, Select, Sender, TryRecvError};

/// One piece of work, and the slot its outcome lands in.
pub struct Call<F, T> {
    work: Option<F>,
    outcome: Option<std::thread::Result<T>>,
}

impl<F: FnOnce() -> T, T> Call<F, T> {
    /// `work`, not yet run.
    pub const fn new(work: F) -> Self {
        Self {
            work: Some(work),
            outcome: None,
        }
    }

    /// Runs the work, if it has not run, catching a panic as the outcome.
    fn run(&mut self) {
        if let Some(work) = self.work.take() {
            self.outcome = Some(panic::catch_unwind(AssertUnwindSafe(work)));
        }
    }
}

/// The function Ruby runs without the GVL. It runs the work once, catching
/// a panic as the outcome, and touches nothing of Ruby's.
pub extern "C" fn run<F: FnOnce() -> T, T>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Call<F, T>` that `release_and_run` (or a
    // test) passed in, and it outlives this call: `rb_nogvl` calls `func`
    // synchronously on the calling thread and returns only after it does
    // (`thread.c:1628-1631` at Ruby v4.0.9), so nothing else holds the
    // reference meanwhile. The unblocking function's argument is a
    // different object.
    #[allow(unsafe_code)]
    let call = unsafe { &mut *data.cast::<Call<F, T>>() };
    call.run();
    ptr::null_mut()
}

/// The loop, with Ruby's call passed in so tests can drive it.
///
/// Each try asks Ruby to run the work, and the loop ends once it has. An
/// `Err` from a try (the exception an interrupt raised) is returned, and
/// drops the work unrun or its outcome unread. With Ruby's plain call
/// the second pass cannot happen, since the call always runs the work
/// unless it raises; the loop stays defensive, and
/// `a_try_that_did_not_run_the_work_runs_again` pins it.
///
/// # Errors
///
/// The `Err` of the first try that fails.
pub fn drive<F: FnOnce() -> T, T, E>(
    mut call: Call<F, T>,
    mut try_released: impl FnMut(&mut Call<F, T>) -> Result<(), E>,
) -> Result<std::thread::Result<T>, E> {
    loop {
        try_released(&mut call)?;
        if let Some(outcome) = call.outcome.take() {
            return Ok(outcome);
        }
    }
}

/// What a read from an event channel found.
#[derive(Debug, PartialEq, Eq)]
pub enum Received<T> {
    Message(T),
    Timeout,
    Disconnected,
}

/// What one wait ended with: a channel ready to read (a message, or a
/// closed channel), the deadline, or an interrupt that sends the caller
/// around again.
#[derive(Debug, PartialEq, Eq)]
pub enum Wait {
    Ready,
    Timeout,
    Interrupted,
}

/// Waits until `receiver` is ready to read, or until `deadline`, or until
/// `cancel` receives, and takes nothing from either.
///
/// With the GVL released, this is the whole wait. `Ready` can be spurious,
/// or an event another reader took first, so the caller reads with
/// `try_recv` and waits again when nothing is there.
#[must_use]
pub fn wait_unlocked<T>(
    receiver: &Receiver<T>,
    deadline: Option<Instant>,
    cancel: &Receiver<()>,
) -> Wait {
    let mut select = Select::new();
    select.recv(receiver);
    let cancelled = select.recv(cancel);
    let ready = match deadline {
        Some(deadline) => select.ready_deadline(deadline).ok(),
        None => Some(select.ready()),
    };
    match ready {
        None => Wait::Timeout,
        Some(index) if index == cancelled => Wait::Interrupted,
        Some(_) => Wait::Ready,
    }
}

/// Ruby's unblocking function: fills the wait's cancel channel.
pub extern "C" fn interrupt(data: *mut c_void) {
    // SAFETY: `data` is the `Sender<()>` that `recv` keeps alive until
    // `rb_thread_call_without_gvl` returns or jumps, and Ruby calls this
    // only before then (see `release_and_run`). Ruby calls it from another
    // thread, perhaps another Ractor's, holding the waiting thread's
    // interrupt lock, and never from a signal handler, which only an
    // `RB_NOGVL_UBF_ASYNC_SAFE` call allows (`thread_pthread.c:2684-2686`,
    // `thread.c:1621-1624` at Ruby v4.0.9). `try_send` on a bounded channel
    // takes crossbeam's own lock, which no Ruby lock guards, wakes the
    // waiting thread, and never blocks; `Sender` is `Sync`, so a shared
    // reference may be used from this thread.
    #[allow(unsafe_code)]
    let cancel = unsafe { &*data.cast_const().cast::<Sender<()>>() };
    // A panic cannot unwind out of an `extern "C"` function; `try_send`
    // does not panic, and if it did, the wait would only go on.
    let _ = panic::catch_unwind(AssertUnwindSafe(|| cancel.try_send(())));
}

/// The read's loop, with one released wait passed in so tests can drive it:
///
/// waits again while a wait ends interrupted, or ready with nothing to
/// take, and otherwise returns what the first wait that finishes gives, or
/// the first `Err`. The event is taken here, with the GVL held and after
/// the wait's interrupts have run, so an `Err` an interrupt raised leaves
/// it in the channel.
///
/// # Errors
///
/// The first `Err` a wait gives.
pub fn take_when_ready<T, E>(
    receiver: &Receiver<T>,
    mut wait_once: impl FnMut() -> Result<std::thread::Result<Wait>, E>,
) -> Result<std::thread::Result<Received<T>>, E> {
    loop {
        match wait_once()? {
            Err(payload) => return Ok(Err(payload)),
            Ok(Wait::Interrupted) => {}
            Ok(Wait::Timeout) => return Ok(Ok(Received::Timeout)),
            Ok(Wait::Ready) => {
                match panic::catch_unwind(AssertUnwindSafe(|| receiver.try_recv())) {
                    Err(payload) => return Ok(Err(payload)),
                    Ok(Ok(message)) => return Ok(Ok(Received::Message(message))),
                    Ok(Err(TryRecvError::Empty)) => {}
                    Ok(Err(TryRecvError::Disconnected)) => {
                        return Ok(Ok(Received::Disconnected));
                    }
                }
            }
        }
    }
}

/// What Ruby calls when it wants the thread back from a wait running
/// without the GVL: Ruby's unblocking function, for a wait other than the
/// event wait's, whose cancel channel `interrupt` fills.
///
/// Ruby calls it from another thread, possibly another Ractor's, without
/// the GVL, holding the waiting thread's interrupt lock (`thread.c:353-383`
/// at Ruby v4.0.9), hence `Sync`. It touches nothing of Ruby's, never
/// unwinds, and never waits for long.
#[cfg(not(windows))]
pub trait Unblock: Sync {
    fn unblock(&self);
}

/// Ruby's unblocking function: passes Ruby's request on to `U`.
#[cfg(not(windows))]
pub extern "C" fn unblock_with<U: Unblock>(data: *mut c_void) {
    // SAFETY: `data` is the `&U` that `wait_until` passed, which outlives
    // `rb_thread_call_without_gvl`. Ruby calls this only between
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

/// The loop of `wait_until`, with one released try passed in so tests can
/// drive it:
///
/// tries again while a try gives up (`None`), and otherwise returns what
/// the first try that finishes gives, a value or the payload of a panic, or
/// the first `Err`.
///
/// # Errors
///
/// The first `Err` a try gives.
#[cfg(not(windows))]
pub fn until_some<T, E>(
    mut once: impl FnMut() -> Result<std::thread::Result<Option<T>>, E>,
) -> Result<std::thread::Result<T>, E> {
    loop {
        match once()? {
            Err(payload) => return Ok(Err(payload)),
            Ok(Some(value)) => return Ok(Ok(value)),
            Ok(None) => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{drive, interrupt, run, take_when_ready, wait_unlocked, Call, Received, Wait};
    use crossbeam_channel::{bounded, unbounded};
    use std::cell::Cell;
    use std::ffi::c_void;
    use std::ptr;
    use std::time::{Duration, Instant};

    fn call_run<F: FnOnce() -> T, T>(call: &mut Call<F, T>) {
        run::<F, T>(ptr::from_mut(call).cast::<c_void>());
    }

    #[test]
    fn run_runs_the_work_once_and_keeps_its_value() {
        let runs = Cell::new(0);
        let mut call = Call::new(|| {
            runs.set(runs.get() + 1);
            7
        });
        call_run(&mut call);
        call_run(&mut call);
        assert!(matches!(call.outcome, Some(Ok(7))));
        assert_eq!(runs.get(), 1);
    }

    #[test]
    fn run_catches_a_panic_as_the_outcome() {
        let mut call = Call::new(|| -> u8 { panic!("inside") });
        call_run(&mut call);
        let payload = call
            .outcome
            .expect("the work ran")
            .expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));
    }

    #[test]
    fn a_try_that_ran_the_work_returns_its_outcome() {
        let tries = Cell::new(0);
        let outcome = drive(Call::new(|| 5), |call| -> Result<(), ()> {
            tries.set(tries.get() + 1);
            call_run(call);
            Ok(())
        });
        assert!(matches!(outcome, Ok(Ok(5))));
        assert_eq!(tries.get(), 1);
    }

    #[test]
    fn a_try_that_did_not_run_the_work_runs_again() {
        let tries = Cell::new(0);
        let outcome = drive(Call::new(|| 5), |call| -> Result<(), ()> {
            tries.set(tries.get() + 1);
            if tries.get() > 1 {
                call_run(call);
            }
            Ok(())
        });
        assert!(matches!(outcome, Ok(Ok(5))));
        assert_eq!(tries.get(), 2);
    }

    #[test]
    fn an_interrupt_that_raises_before_the_work_drops_it_unrun() {
        let ran = Cell::new(false);
        let outcome = drive(Call::new(|| ran.set(true)), |_| Err("Interrupt"));
        assert_eq!(outcome.err(), Some("Interrupt"));
        assert!(!ran.get());
    }

    /// The wait takes nothing from the channel: an interrupt that raises
    /// after it found the event ready leaves the event for the next read.
    #[test]
    fn an_interrupt_that_raises_after_the_wait_leaves_the_event_in_the_channel() {
        let (events, receiver) = unbounded::<u32>();
        let (_cancel, cancelled) = bounded::<()>(1);
        events.send(3).expect("the receiver is open");
        let outcome = take_when_ready(&receiver, || {
            let mut call = Call::new(|| wait_unlocked(&receiver, None, &cancelled));
            call_run(&mut call);
            assert_eq!(
                call.outcome.take().expect("the wait ran").ok(),
                Some(Wait::Ready)
            );
            Err("Interrupt")
        });
        assert!(matches!(outcome, Err("Interrupt")));
        assert_eq!(receiver.try_recv(), Ok(3));
    }

    #[test]
    fn a_wait_ended_by_an_interrupt_that_raised_nothing_waits_again() {
        let (events, receiver) = unbounded::<u32>();
        events.send(9).expect("the receiver is open");
        let waits = Cell::new(0);
        let outcome = take_when_ready(&receiver, || -> Result<_, ()> {
            waits.set(waits.get() + 1);
            Ok(Ok(if waits.get() < 3 {
                Wait::Interrupted
            } else {
                Wait::Ready
            }))
        });
        assert!(matches!(outcome, Ok(Ok(Received::Message(9)))));
        assert_eq!(waits.get(), 3);
    }

    /// Ready can be spurious, or another reader can take the event first:
    /// with nothing to take, the read waits again.
    #[test]
    fn a_wait_ready_with_nothing_to_take_waits_again() {
        let (events, receiver) = unbounded::<u32>();
        let waits = Cell::new(0);
        let outcome = take_when_ready(&receiver, || -> Result<_, ()> {
            waits.set(waits.get() + 1);
            if waits.get() == 2 {
                events.send(4).expect("the receiver is open");
            }
            Ok(Ok(Wait::Ready))
        });
        assert!(matches!(outcome, Ok(Ok(Received::Message(4)))));
        assert_eq!(waits.get(), 2);
    }

    #[test]
    fn a_wait_ends_on_a_timeout_a_closed_channel_an_interrupt_that_raised_or_a_panic() {
        let (events, receiver) = unbounded::<u8>();
        let timed_out = take_when_ready(&receiver, || -> Result<_, ()> { Ok(Ok(Wait::Timeout)) });
        assert!(matches!(timed_out, Ok(Ok(Received::Timeout))));

        let raised = take_when_ready(&receiver, || -> Result<_, _> { Err("Interrupt") });
        assert_eq!(raised.err(), Some("Interrupt"));

        let panicked = take_when_ready(&receiver, || -> Result<_, ()> {
            Ok(Err(Box::new("inside")))
        });
        let payload = panicked.expect("no interrupt").expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));

        drop(events);
        let closed = take_when_ready(&receiver, || -> Result<_, ()> { Ok(Ok(Wait::Ready)) });
        assert!(matches!(closed, Ok(Ok(Received::Disconnected))));
    }

    /// A message already queued when the deadline has passed is still ready,
    /// as crossbeam's `recv_timeout` returns it.
    #[test]
    fn a_wait_ends_ready_when_a_message_arrives_and_takes_nothing() {
        let (events, receiver) = unbounded();
        let (_cancel, cancelled) = bounded::<()>(1);
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(50));
            events.send(7_u32).expect("the receiver is open");
        });
        assert_eq!(wait_unlocked(&receiver, None, &cancelled), Wait::Ready);
        assert_eq!(receiver.try_recv(), Ok(7));
    }

    #[test]
    fn a_message_queued_before_a_passed_deadline_is_ready() {
        let (events, receiver) = unbounded::<u32>();
        let (_cancel, cancelled) = bounded::<()>(1);
        events.send(5).expect("the receiver is open");
        assert_eq!(
            wait_unlocked(&receiver, Some(Instant::now()), &cancelled),
            Wait::Ready
        );
        assert_eq!(receiver.try_recv(), Ok(5));
    }

    /// Ruby's unblocking function, called from another thread as Ruby's
    /// timer thread calls it, ends a wait that has no deadline and leaves
    /// the channel's messages alone.
    #[test]
    fn the_unblocking_function_ends_a_wait_and_keeps_later_messages() {
        let (events, receiver) = unbounded::<u32>();
        let (cancel, cancelled) = bounded::<()>(1);
        let address = ptr::from_ref(&cancel) as usize;
        let interrupter = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(50));
            interrupt(address as *mut c_void);
        });
        let (done, finished) = bounded(1);
        let waiter = std::thread::spawn({
            let receiver = receiver.clone();
            move || {
                let _ = done.send(wait_unlocked(&receiver, None, &cancelled));
            }
        });
        assert_eq!(
            finished.recv_timeout(Duration::from_secs(10)),
            Ok(Wait::Interrupted)
        );
        waiter.join().expect("the waiter ran");
        interrupter.join().expect("the interrupter ran");
        events.send(9).expect("the receiver is open");
        assert_eq!(receiver.try_recv(), Ok(9));
    }

    #[test]
    fn a_wait_with_a_deadline_times_out() {
        let (_events, receiver) = unbounded::<u32>();
        let (_cancel, cancelled) = bounded::<()>(1);
        let started = Instant::now();
        let outcome = wait_unlocked(
            &receiver,
            Some(started + Duration::from_millis(100)),
            &cancelled,
        );
        assert_eq!(outcome, Wait::Timeout);
        assert!(started.elapsed() >= Duration::from_millis(100));
    }

    #[test]
    fn a_closed_channel_is_ready() {
        let (events, receiver) = unbounded::<u32>();
        drop(events);
        let (_cancel, cancelled) = bounded::<()>(1);
        assert_eq!(wait_unlocked(&receiver, None, &cancelled), Wait::Ready);
    }

    /// The waits only the Linux and macOS managers use.
    #[cfg(not(windows))]
    mod unblocking {
        use super::super::{unblock_with, until_some, Unblock};
        use std::cell::Cell;
        use std::ffi::c_void;
        use std::ptr;

        #[test]
        fn the_unblocking_function_reaches_its_argument() {
            struct Flag(std::sync::atomic::AtomicBool);
            impl Unblock for Flag {
                fn unblock(&self) {
                    self.0.store(true, std::sync::atomic::Ordering::Relaxed);
                }
            }
            let flag = Flag(std::sync::atomic::AtomicBool::new(false));
            unblock_with::<Flag>(ptr::from_ref(&flag).cast_mut().cast::<c_void>());
            assert!(flag.0.load(std::sync::atomic::Ordering::Relaxed));
        }

        #[test]
        fn a_wait_that_gives_up_runs_again_until_it_has_a_value() {
            let tries = Cell::new(0);
            let outcome = until_some(|| {
                tries.set(tries.get() + 1);
                Ok::<_, ()>(Ok((tries.get() == 3).then_some(tries.get())))
            });
            assert_eq!(outcome.expect("no interrupt").expect("no panic"), 3);
            assert_eq!(tries.get(), 3);
        }

        #[test]
        fn a_wait_ends_on_an_interrupt_that_raised_or_a_panic() {
            let tries = Cell::new(0);
            let raised = until_some(|| {
                tries.set(tries.get() + 1);
                if tries.get() == 2 {
                    Err("Interrupt")
                } else {
                    Ok(Ok(None::<u8>))
                }
            });
            assert!(matches!(raised, Err("Interrupt")));
            assert_eq!(tries.get(), 2);
            let panicked =
                until_some(|| Ok::<_, ()>(Err::<Option<u8>, _>(Box::new("inside") as _)))
                    .expect("no interrupt")
                    .expect_err("it panicked");
            assert_eq!(panicked.downcast_ref::<&str>(), Some(&"inside"));
        }
    }
}
