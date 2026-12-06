// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Waits for hotkey events with Ruby's global VM lock released, and runs
//! the manager's other waits the same way: the Linux manager's, which wait
//! on a thread of the gem's (`wait_thread.rs`), and macOS's, which wait for
//! Carbon's lock (`carbon.rs`) and then call Carbon.
//!
//! An event comes when a person presses a key, so holding the GVL through
//! the wait would stop every other Ruby thread until then. The wait has an
//! unblocking function: crossbeam cannot cancel a `recv` from outside, so
//! the wait is a `Select` over the event channel and a one-slot cancel
//! channel, which the unblocking function fills. The wait only learns that
//! a channel is ready (`Select::ready_deadline`) and takes nothing from the
//! event channel: the caller takes the event with the GVL held, once the
//! wait has returned and Ruby has run its pending interrupts. Ctrl-C,
//! `Thread#raise`, and `Thread#kill` end the wait; an interrupt that
//! raises nothing (a trap that returns, `Thread#wakeup`) lets it start
//! again.
//!
//! The wait never runs with the GVL held. It goes through
//! `rb_thread_call_without_gvl`, which always runs it, and which runs
//! Ruby's pending interrupts before releasing the GVL and after taking it
//! back (`thread.c:319-343`, `:1628-1638` at Ruby v4.0.9). An interrupt
//! that raises jumps out of that function with `longjmp`, so the call runs
//! inside magnus's `protect`, which catches the jump and returns it as an
//! `Err` for magnus to raise again once every Rust value of the call has
//! been dropped. The jump skips only the closure `protect` runs, which
//! owns nothing.
//!
//! An interrupt that raises after the wait found an event ready leaves the
//! event in global-hotkey's channel, since the wait took nothing from it.
//! That happens when the interrupt arrives after the event did but before
//! Ruby's check, or when both are ready together and `Select` picks the
//! event, as it picks one of two ready channels at random. The next read
//! finds the event. Ruby's own IO discards what a read took when an
//! interrupt raises after it (`rb_thread_io_blocking_call` checks
//! interrupts after a read or write returns, `thread.c:1986-1999` at Ruby
//! v4.0.9), and the passage on `rb_thread_call_without_gvl` calls that
//! check harmful for work that has finished and recommends
//! `rb_thread_call_without_gvl2` for such work (`thread.c:1685-1699`).
//! This module rejects that function on purpose: it skips the work while
//! any interrupt is pending (`thread.c:320-327`), and an interrupt Ruby
//! holds back stays pending, which led the gem's previous design to poll
//! the channel with the GVL held, in a loop that stalled every other
//! thread until an event came or the timeout passed. Taking nothing in the
//! released wait loses nothing to that check, and needs no such call. A wait
//! that took the event could not put it back after an interrupt, since
//! global-hotkey keeps its channel's sender private (`src/lib.rs:87-88`).
//!
//! The work never touches Ruby: callers convert every argument to Rust
//! values first and build Ruby values after it returns. It catches its own
//! panics, since a panic cannot unwind out of the `extern "C"` function
//! Ruby calls.
//!
//! The design is ferro-rfd's (`gems/rfd`; `gems/rfd/docs/contributors/design.md`,
//! "The GVL"), itself ferro-arboard's
//! (`gems/arboard/docs/contributors/design.md`, "The GVL and the clipboard's
//! lock"), whose author, Kerrick Long, licenses this copy as Apache-2.0 OR MIT
//! with the rest of ferro-global_hotkey. magnus 0.9.4 does not wrap
//! `rb_thread_call_without_gvl`, so this module calls rb-sys directly.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;
use std::time::Instant;

use crossbeam_channel::{bounded, Receiver, Select, Sender, TryRecvError};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

/// One piece of work, and the slot its outcome lands in.
struct Call<F, T> {
    work: Option<F>,
    outcome: Option<std::thread::Result<T>>,
}

impl<F: FnOnce() -> T, T> Call<F, T> {
    const fn new(work: F) -> Self {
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
extern "C" fn run<F: FnOnce() -> T, T>(data: *mut c_void) -> *mut c_void {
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

/// An unblocking function and its argument, for Ruby to call when it
/// interrupts the thread while the work runs.
type Hook = (unsafe extern "C" fn(*mut c_void), *mut c_void);

/// Asks Ruby to run the work with the GVL released, inside `protect`,
/// with `unblock` as its unblocking function, or none.
///
/// Returns the exception a pending interrupt raised, before the work ran
/// (then `call` still holds it) or after (then `call` holds its outcome).
fn release_and_run<F: FnOnce() -> T, T>(
    ruby: &Ruby,
    call: &mut Call<F, T>,
    unblock: Option<Hook>,
) -> Result<(), Error> {
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = run::<F, T>;
    let (ubf, ubf_data) = unblock.map_or((None, ptr::null_mut()), |(ubf, data)| (Some(ubf), data));
    let data = ptr::from_mut(call).cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: The caller holds the GVL, as magnus guarantees for any
        // `&Ruby`. Ruby runs `function` with `data` exactly once, on this
        // thread, with the GVL released, and returns after it does, unless
        // an interrupt raises first (`thread.c:1594-1643`, `:1737-1742`
        // at Ruby v4.0.9). `run` touches no Ruby object, which the NOTE in
        // `thread.c:1709-1716` requires, and never unwinds. The unblocking
        // function, when there is one, is `interrupt` or `unblock_with`
        // below, whose argument outlives this call, and Ruby clears it before returning
        // (`blocking_region_end`, `thread.c:1546-1551`, under the lock Ruby
        // holds while calling it, `:346-351`, `:353-383`). Without one, Ruby
        // calls none (`thread.c:367-372`, `:1621`; `:384-389`, `:1812` at
        // v4.1.0-preview1), and an interrupt waits for the work to return.
        // An interrupt that raises jumps out
        // of this call with `longjmp`, either before the GVL is released
        // (`unblock_function_set`, `thread.c:328`) or after it is taken
        // back (`thread.c:1636-1638`). `protect` (magnus
        // `src/rb_sys.rs:186-191`, `src/error.rs:452-513`) runs this
        // closure under `rb_protect`, so the jump lands there and skips
        // only this closure and magnus's adapter, which hold raw pointers
        // and a `VALUE`, nothing with a destructor; `call` and everything
        // it owns live in the caller's frame and drop normally. magnus's
        // own `thread_check_ints` jumps over its closure the same way
        // (`src/thread.rs:404-410`).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, ubf, ubf_data);
        }
        nil
    })?;
    Ok(())
}

/// The loop, with Ruby's call passed in so tests can drive it.
///
/// Each try asks Ruby to run the work, and the loop ends once it has. An
/// `Err` from a try (the exception an interrupt raised) is returned, and
/// drops the work unrun or its outcome unread. With Ruby's plain call
/// the second pass cannot happen, since the call always runs the work
/// unless it raises; the loop stays defensive, and
/// `a_try_that_did_not_run_the_work_runs_again` pins it.
fn drive<F: FnOnce() -> T, T, E>(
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
/// `cancel` receives, and takes nothing from either. With the GVL released,
/// this is the whole wait. `Ready` can be spurious, or an event another
/// reader took first, so the caller reads with `try_recv` and waits again
/// when nothing is there.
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
extern "C" fn interrupt(data: *mut c_void) {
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

/// The read's loop, with one released wait passed in so tests can drive
/// it: waits again while a wait ends interrupted, or ready with nothing to
/// take, and otherwise returns what the first wait that finishes gives, or
/// the first `Err`. The event is taken here, with the GVL held and after
/// the wait's interrupts have run, so an `Err` an interrupt raised leaves
/// it in the channel.
fn take_when_ready<T, E>(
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

/// Waits for a message on `receiver` with the GVL released, until
/// `deadline` if there is one, letting Ruby interrupt the wait.
///
/// Returns what the read found, or the payload of a panic, or the
/// exception an interrupt raised. Ruby runs an interrupt as each wait
/// returns; one that raises nothing (a trap that returns,
/// `Thread#wakeup`) lets the wait start again. An interrupt that raises
/// after the wait found a message ready leaves it in the channel, the
/// module documentation explains.
pub fn recv<T>(
    ruby: &Ruby,
    receiver: &Receiver<T>,
    deadline: Option<Instant>,
) -> Result<std::thread::Result<Received<T>>, Error> {
    take_when_ready(receiver, || {
        // crossbeam makes and drops the cancel channel under
        // `catch_unwind` too, as it does every other crate call.
        let (cancel, cancelled) = match panic::catch_unwind(|| bounded::<()>(1)) {
            Ok(channel) => channel,
            Err(payload) => return Ok(Err(payload)),
        };
        let unblock: Hook = (
            interrupt,
            ptr::from_ref(&cancel).cast_mut().cast::<c_void>(),
        );
        let waited = drive(
            Call::new(|| wait_unlocked(receiver, deadline, &cancelled)),
            |call| release_and_run(ruby, call, Some(unblock)),
        );
        match panic::catch_unwind(AssertUnwindSafe(move || drop((cancel, cancelled)))) {
            Ok(()) => waited,
            Err(payload) => Ok(Err(payload)),
        }
    })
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
extern "C" fn unblock_with<U: Unblock>(data: *mut c_void) {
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
/// drive it: tries again while a try gives up (`None`), and otherwise
/// returns what the first try that finishes gives, a value or the payload
/// of a panic, or the first `Err`.
#[cfg(not(windows))]
fn until_some<T, E>(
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

/// Runs `wait` with the GVL released, with `unblock` as Ruby's unblocking
/// function, and returns the value it gives, or the payload of a panic in
/// it. Or returns the exception an interrupt raised, before `wait` ran or
/// after it returned, which discards its value.
///
/// `wait` returns `None` to give up after `unblock` ran; Ruby then runs
/// the interrupt, and unless it raised, `wait` runs again. That is the
/// case of a trap that returns and of `Thread#wakeup`.
#[cfg(not(windows))]
pub fn wait_until<T, U: Unblock>(
    ruby: &Ruby,
    unblock: &U,
    mut wait: impl FnMut() -> Option<T>,
) -> Result<std::thread::Result<T>, Error> {
    let function: unsafe extern "C" fn(*mut c_void) = unblock_with::<U>;
    let hook: Hook = (function, ptr::from_ref(unblock).cast_mut().cast::<c_void>());
    until_some(|| {
        drive(Call::new(&mut wait), |call| {
            release_and_run(ruby, call, Some(hook))
        })
    })
}

/// Runs `work` once with the GVL released, and no unblocking function,
/// for work that nothing outside it can cancel and that ends on its own,
/// such as the macOS manager's calls into Carbon (`manager.rs`).
///
/// Returns the work's value, or the payload of its panic, or the
/// exception an interrupt raised: before the work, which then never runs,
/// or after it, which then discards its value, as `IO#write` does after
/// a write. An interrupt during the work waits for it.
#[cfg(target_os = "macos")]
pub fn call<T>(ruby: &Ruby, work: impl FnOnce() -> T) -> Result<std::thread::Result<T>, Error> {
    drive(Call::new(work), |call| release_and_run(ruby, call, None))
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
