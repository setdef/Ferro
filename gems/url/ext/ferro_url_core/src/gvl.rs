// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The wait for a lookup that runs on a thread of its own, and the fallback
//! that runs it on the calling thread: the parts of both that call nothing
//! in Ruby.
//!
//! The extension's `gvl.rs` says why the wait is built this way, and calls
//! Ruby to release the GVL around it.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;

/// How many times work has run with the GVL released, for the tests.
///
/// It counts each wait for the lookup thread, and each lookup run on the
/// calling thread (`Native.gvl_releases`, a hook that only a build with the
/// extension's `test-hooks` feature has).
pub static RELEASES: AtomicUsize = AtomicUsize::new(0);

/// What reaches the waiting Ruby thread: the work's outcome, or the
/// unblocking function's word that Ruby wants the thread back.
pub enum Message<T> {
    Done(thread::Result<T>),
    Interrupted,
}

/// The channel a wait reads, and what one wait read.
pub struct Wait<T> {
    receiver: Receiver<Message<T>>,
    seen: Option<Message<T>>,
}

impl<T> Wait<T> {
    /// Waits for the next message, blocking the calling thread.
    fn wait(&mut self) {
        // The unblocking function's sender lives as long as the wait, so
        // the channel never disconnects while anyone waits on it.
        self.seen = Some(self.receiver.recv().unwrap_or(Message::Interrupted));
    }
}

/// The function Ruby runs without the GVL: one wait for a message.
pub extern "C" fn wait<T>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Wait<T>` that `release_and_wait` (or a
    // test) passed, and it outlives this call: `rb_nogvl` calls `func`
    // synchronously on the calling thread and returns only after it does
    // (`thread.c:1628-1631` at Ruby v4.0.9), so nothing else holds the
    // reference meanwhile. The unblocking function's argument is the
    // channel's sender, a different object.
    #[allow(unsafe_code)]
    let state = unsafe { &mut *data.cast::<Wait<T>>() };
    RELEASES.fetch_add(1, Ordering::Relaxed);
    state.wait();
    ptr::null_mut()
}

/// The unblocking function: tells the waiting thread to return.
pub extern "C" fn interrupt<T>(data: *mut c_void) {
    // SAFETY: `data` is the `&Sender<Message<T>>` that `release_and_wait`
    // (or a test) passed, which outlives `rb_thread_call_without_gvl`. Ruby
    // calls this only between registering it and clearing it, both under
    // the thread's interrupt lock, which Ruby also holds while calling it
    // (`thread.c:319-351`, `:353-383` at Ruby v4.0.9), and it clears it
    // before returning (`blocking_region_end`, `thread.c:1546-1551`). Ruby
    // calls it from another thread, perhaps another Ractor's, and never
    // from a signal handler, which only an `RB_NOGVL_UBF_ASYNC_SAFE` call
    // allows (`thread_pthread.c:2683-2685`, `thread.c:1621-1625`). `Sender`
    // is `Sync`, so a shared
    // reference may be used from that thread, and sending on an unbounded
    // channel never blocks and touches nothing of Ruby's.
    #[allow(unsafe_code)]
    let sender = unsafe { &*data.cast_const().cast::<Sender<Message<T>>>() };
    // A panic cannot unwind out of an `extern "C"` function; `send` does
    // not panic, and if it did, the wait would only go on.
    let _ = panic::catch_unwind(AssertUnwindSafe(|| {
        let _ = sender.send(Message::Interrupted);
    }));
}

/// The wait loop, with Ruby's call passed in so tests can drive it.
///
/// Each try waits once. The work's outcome ends the loop. A try that read
/// the unblocking function's message, an interrupt that raised nothing,
/// waits again. An `Err` from a try (the exception an interrupt raised) is
/// returned, abandons the work, and drops whatever the try read.
///
/// # Errors
///
/// The `Err` a try returns.
pub fn drive<T, E>(
    mut state: Wait<T>,
    mut try_released: impl FnMut(&mut Wait<T>) -> Result<(), E>,
) -> Result<thread::Result<T>, E> {
    loop {
        state.seen = None;
        try_released(&mut state)?;
        if let Some(Message::Done(outcome)) = state.seen.take() {
            return Ok(outcome);
        }
    }
}

/// A new wait, and the work started on a thread `spawn` makes, which sends
/// its outcome, a panic included, to the wait's channel; or the work itself,
/// handed back, when no thread could start.
///
/// # Errors
///
/// The work itself, when no thread could start.
pub fn start<T: Send + 'static, F: FnOnce() -> T + Send + 'static>(
    work: F,
    spawn: impl FnOnce(Box<dyn FnOnce() + Send>) -> std::io::Result<()>,
) -> Result<(Wait<T>, Sender<Message<T>>), F> {
    let (sender, receiver) = mpsc::channel();
    let worker = sender.clone();
    // The work waits in a slot both sides can reach, so a thread that never
    // starts, whose job std drops unrun, leaves it for the caller.
    let slot = Arc::new(Mutex::new(Some(work)));
    let theirs = Arc::clone(&slot);
    let job = Box::new(move || {
        let work = theirs.lock().unwrap_or_else(PoisonError::into_inner).take();
        if let Some(work) = work {
            let outcome = panic::catch_unwind(AssertUnwindSafe(work));
            let _ = worker.send(Message::Done(outcome));
        }
    });
    if spawn(job).is_err() {
        // std drops the job of a thread that did not start without running
        // it, so the work is still in the slot. Had the job run and taken
        // it, it would send its outcome, and the wait below would get it.
        let unrun = slot.lock().unwrap_or_else(PoisonError::into_inner).take();
        if let Some(work) = unrun {
            return Err(work);
        }
    }
    Ok((
        Wait {
            receiver,
            seen: None,
        },
        sender,
    ))
}

/// The work `in_place` runs, and its outcome once it has run.
pub struct Job<F, T> {
    work: Option<F>,
    outcome: Option<thread::Result<T>>,
}

impl<F: FnOnce() -> T, T> Job<F, T> {
    pub const fn new(work: F) -> Self {
        Self {
            work: Some(work),
            outcome: None,
        }
    }

    /// Runs the work, if it has not run, catching a panic as the outcome.
    pub fn run(&mut self) {
        if let Some(work) = self.work.take() {
            self.outcome = Some(panic::catch_unwind(AssertUnwindSafe(work)));
        }
    }
}

/// The function Ruby runs without the GVL: the job's work, once.
pub extern "C" fn run_job<F: FnOnce() -> T, T>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Job<F, T>` that `release_and_run` (or a
    // test) passed, and it outlives this call: `rb_nogvl` calls `func`
    // synchronously on the calling thread and returns only after it does
    // (`thread.c:1628-1631` at Ruby v4.0.9), so nothing else holds the
    // reference meanwhile.
    #[allow(unsafe_code)]
    let job = unsafe { &mut *data.cast::<Job<F, T>>() };
    RELEASES.fetch_add(1, Ordering::Relaxed);
    job.run();
    ptr::null_mut()
}

/// The fallback's one call, with Ruby's call passed in so tests can drive it.
///
/// Ruby runs the job's function unless an interrupt raises first, so one
/// call is enough. An `Err` from it (the exception an interrupt raised) is
/// returned, and drops the work unrun or its outcome unread.
///
/// # Errors
///
/// The `Err` the call returns.
pub fn run_once<F: FnOnce() -> T, T, E>(
    mut job: Job<F, T>,
    try_released: impl FnOnce(&mut Job<F, T>) -> Result<(), E>,
) -> Result<thread::Result<T>, E> {
    try_released(&mut job)?;
    Ok(job
        .outcome
        .take()
        .unwrap_or_else(|| Err(Box::new("Ruby returned without running the lookup"))))
}

#[cfg(test)]
mod tests {
    use super::{drive, interrupt, run_job, run_once, start, wait, Job, Message, Wait, RELEASES};
    use std::cell::Cell;
    use std::ffi::c_void;
    use std::ptr;
    use std::sync::atomic::Ordering;
    use std::sync::mpsc::{self, Sender};

    fn spawn(job: Box<dyn FnOnce() + Send>) -> std::io::Result<()> {
        std::thread::Builder::new().spawn(job).map(drop)
    }

    /// One wait as Ruby runs it, through the function Ruby calls.
    fn call_wait<T>(state: &mut Wait<T>) {
        wait::<T>(ptr::from_mut(state).cast::<c_void>());
    }

    /// The unblocking function, as Ruby calls it.
    fn call_interrupt<T>(sender: &Sender<Message<T>>) {
        interrupt::<T>(ptr::from_ref(sender).cast_mut().cast::<c_void>());
    }

    fn call_run_job<F: FnOnce() -> T, T>(job: &mut Job<F, T>) {
        run_job::<F, T>(ptr::from_mut(job).cast::<c_void>());
    }

    /// A lookup that answers `value` only once `answer` is sent to, so a
    /// test decides when it finishes, with no clock.
    fn gated(value: u8) -> (Wait<u8>, Sender<Message<u8>>, Sender<()>) {
        let (answer, gate) = mpsc::channel::<()>();
        let (state, sender) = start(
            move || {
                let _ = gate.recv();
                value
            },
            spawn,
        )
        .ok()
        .expect("a thread");
        (state, sender, answer)
    }

    #[test]
    fn a_thread_that_cannot_start_hands_the_work_back() {
        let refused = start(|| 7, |_job| Err(std::io::Error::other("no threads left")));
        let work = refused.err().expect("the work comes back");
        assert_eq!(work(), 7);
    }

    #[test]
    fn a_started_thread_runs_the_work_once() {
        let (state, sender) = start(|| 7, spawn).ok().expect("a thread");
        let outcome = drive(state, |state| -> Result<(), ()> {
            call_wait(state);
            Ok(())
        });
        drop(sender);
        assert!(matches!(outcome, Ok(Ok(7))));
    }

    // Other tests run `wait` on other threads at the same time, so this
    // looks only for its own increment.
    #[test]
    fn a_wait_counts_a_release_and_reads_the_lookups_answer() {
        let (state, sender, answer) = gated(7);
        let before = RELEASES.load(Ordering::Relaxed);
        answer.send(()).expect("the lookup waits");
        let outcome = drive(state, |state| -> Result<(), ()> {
            call_wait(state);
            Ok(())
        });
        drop(sender);
        assert!(matches!(outcome, Ok(Ok(7))));
        assert!(RELEASES.load(Ordering::Relaxed) > before);
    }

    #[test]
    fn a_panicking_lookup_ends_the_wait_with_its_payload() {
        let (state, _sender) = start(|| -> u8 { panic!("inside") }, spawn)
            .ok()
            .expect("a thread");
        let outcome = drive(state, |state| -> Result<(), ()> {
            call_wait(state);
            Ok(())
        });
        let payload = outcome.expect("no interrupt").expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));
    }

    #[test]
    fn the_unblocking_function_ends_a_wait_the_lookup_has_not_answered() {
        let (mut state, sender, _answer) = gated(7);
        call_interrupt(&sender);
        call_wait(&mut state);
        assert!(matches!(state.seen, Some(Message::Interrupted)));
    }

    #[test]
    fn an_interrupt_that_raises_abandons_a_lookup_that_never_answers() {
        let (state, sender, _answer) = gated(7);
        let outcome = drive(state, |state| {
            call_interrupt(&sender);
            call_wait(state);
            Err("Interrupt")
        });
        assert_eq!(outcome.err(), Some("Interrupt"));
    }

    #[test]
    fn an_interrupt_that_raises_nothing_waits_again_for_the_lookup() {
        let (state, sender, answer) = gated(7);
        let tries = Cell::new(0);
        let outcome = drive(state, |state| -> Result<(), ()> {
            tries.set(tries.get() + 1);
            if tries.get() == 1 {
                call_interrupt(&sender);
            } else {
                answer.send(()).expect("the lookup waits");
            }
            call_wait(state);
            Ok(())
        });
        assert!(matches!(outcome, Ok(Ok(7))));
        assert_eq!(tries.get(), 2);
    }

    #[test]
    fn an_interrupt_that_raises_after_the_lookup_answered_drops_its_value() {
        struct Value(Sender<()>);
        impl Drop for Value {
            fn drop(&mut self) {
                let _ = self.0.send(());
            }
        }
        let (dropped, drops) = mpsc::channel();
        let (state, _sender) = start(move || Value(dropped), spawn).ok().expect("a thread");
        let outcome = drive(state, |state| {
            call_wait(state);
            assert!(matches!(state.seen, Some(Message::Done(Ok(_)))));
            Err("Interrupt")
        });
        assert!(matches!(outcome, Err("Interrupt")));
        assert!(drops.try_recv().is_ok());
    }

    #[test]
    fn run_job_runs_the_work_once_counts_a_release_and_keeps_its_value() {
        let runs = Cell::new(0);
        let before = RELEASES.load(Ordering::Relaxed);
        let mut job = Job::new(|| {
            runs.set(runs.get() + 1);
            7
        });
        call_run_job(&mut job);
        call_run_job(&mut job);
        assert!(matches!(job.outcome, Some(Ok(7))));
        assert_eq!(runs.get(), 1);
        assert!(RELEASES.load(Ordering::Relaxed) > before);
    }

    #[test]
    fn run_job_catches_a_panic_as_the_outcome() {
        let mut job = Job::new(|| -> u8 { panic!("inside") });
        call_run_job(&mut job);
        let payload = job.outcome.expect("the work ran").expect_err("it panicked");
        assert_eq!(payload.downcast_ref::<&str>(), Some(&"inside"));
    }

    #[test]
    fn a_fallback_call_that_ran_the_work_returns_its_outcome() {
        let tries = Cell::new(0);
        let outcome = run_once(Job::new(|| 5), |job| -> Result<(), ()> {
            tries.set(tries.get() + 1);
            call_run_job(job);
            Ok(())
        });
        assert!(matches!(outcome, Ok(Ok(5))));
        assert_eq!(tries.get(), 1);
    }

    #[test]
    fn an_interrupt_that_raises_before_the_fallback_drops_the_work_unrun() {
        let ran = Cell::new(false);
        let outcome = run_once(Job::new(|| ran.set(true)), |_| Err("Interrupt"));
        assert_eq!(outcome.err(), Some("Interrupt"));
        assert!(!ran.get());
    }

    #[test]
    fn an_interrupt_that_raises_after_the_fallback_drops_its_value() {
        struct Value<'a>(&'a Cell<bool>);
        impl Drop for Value<'_> {
            fn drop(&mut self) {
                self.0.set(true);
            }
        }
        let dropped = Cell::new(false);
        let outcome = run_once(Job::new(|| Value(&dropped)), |job| {
            call_run_job(job);
            Err("Interrupt")
        });
        assert!(matches!(outcome, Err("Interrupt")));
        assert!(dropped.get());
    }
}
