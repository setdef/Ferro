// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs url's `socket_addrs` on a thread of its own and waits for it with
//! Ruby's global VM lock released, so an interrupt ends the wait.
//!
//! `socket_addrs` resolves a domain through the system's resolver (url
//! 2.5.9 `src/lib.rs:1360-1364`), which can wait seconds for DNS, and std
//! cannot cancel a lookup. Holding the GVL through it would stop every
//! other Ruby thread, and releasing it around the lookup itself would leave
//! Ctrl-C, `Thread#raise`, and `Timeout` waiting until the resolver
//! answers. So the lookup runs on a new thread, and the Ruby thread waits on
//! a channel with the GVL released and an unblocking function that sends
//! the channel a message of its own. On an interrupt the wait ends, the
//! interrupt runs, and the lookup thread is abandoned to finish alone, as
//! Ruby's own `Addrinfo.getaddrinfo` abandons its resolver thread
//! (`ext/socket/raddrinfo.c:489-498`, `:554-618` at Ruby v4.0.9). An
//! interrupt that raises nothing (`Thread#wakeup`, a trap that returns)
//! lets the wait start again.
//!
//! If the operating system will not start the thread, the gem falls back to
//! url's own behavior rather than raising an error of its own
//! (`docs/contributors/design/translation.md`, the error rule): the lookup
//! runs on the calling thread, with the GVL still released, and no interrupt
//! can end it, as Ruby says of a call without an unblocking function
//! (`thread.c:1676-1679` warns that built-in or missing ones leave a program
//! deaf to Control+C, and `thread.c:367-372` calls an unblocking function
//! only when it is non-null).
//!
//! The wait and the fallback never run with the GVL held. Both go through
//! `rb_thread_call_without_gvl`, which always runs its function, and which
//! runs Ruby's pending interrupts before releasing the GVL, proceeding even
//! when the thread is marked as raising, and again after taking it back
//! (`thread.c:319-343`, `:1628-1638`). An interrupt that raises
//! (`Thread#raise`, `Thread#kill`, Ctrl-C) jumps out of that function with
//! `longjmp`, so the call runs inside magnus's `protect`, which catches the
//! jump and returns it as an `Err` for magnus to raise again once every
//! Rust value of the call has been dropped. The jump skips only the
//! closure `protect` runs, which owns nothing.
//!
//! An interrupt that arrives after the lookup answered, but before the GVL
//! is back, raises then, which discards the addresses. Ruby's own IO does
//! the same: `rb_thread_io_blocking_call` checks interrupts after a read or
//! write returns (`thread.c:1986-1999`), and one that raises there discards
//! what it read. The passage on `rb_thread_call_without_gvl` calls that
//! check harmful for work that has finished and recommends
//! `rb_thread_call_without_gvl2` for such work (`thread.c:1685-1699`). This
//! module rejects that function on purpose: it skips the work while any
//! interrupt is pending (`thread.c:320-327`), and an interrupt Ruby holds
//! back stays pending, as inside a user-defined `Exception#backtrace`
//! (`thread.c:2625`), so the gem's previous design retried with the GVL
//! held, forever. A lookup has no side effect to lose, and without the
//! release the interrupt would fire as the method returned all the same.
//!
//! The work runs with no Ruby API in reach: callers convert every argument
//! to Rust values first and build Ruby values after it returns, and the
//! work never sees a `Ruby` handle. It catches its own panics, since a
//! panic cannot unwind out of the `extern "C"` function Ruby calls. Every
//! other url call is short and keeps the GVL: getting it back after a
//! release waits for each thread that wants it to use up its time slice,
//! which Ruby warns about for short calls (`thread.c:1721-1723`).
//!
//! The design is ferro-arboard's (`gems/arboard/ext/ferro_arboard_dylib/src/gvl.rs`).
//! magnus wraps `rb_thread_call_without_gvl` only under its `gvl` feature,
//! which ferro-magnus's library doesn't build, so this module calls rb-sys
//! directly.
//!
//! `ferro_url_core::gvl` holds the parts that call nothing in Ruby: the wait
//! and its unblocking function, the thread's start, and the fallback's job,
//! with their tests.

use std::ffi::c_void;
use std::ptr;
#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::Sender;
use std::thread;

use ferro_magnus_dylib::magnus;
use ferro_rb_sys_dylib::rb_sys;
use ferro_url_core::gvl::{drive, interrupt, run_job, run_once, start, wait, Job, Message, Wait};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

/// Asks Ruby to run one wait with the GVL released, inside `protect`,
/// interruptible through `sender`.
///
/// Returns the exception a pending interrupt raised, before the wait ran
/// or after it, in which case what it read is dropped with `state`.
fn release_and_wait<T>(
    ruby: &Ruby,
    state: &mut Wait<T>,
    sender: &Sender<Message<T>>,
) -> Result<(), Error> {
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = wait::<T>;
    let ubf: unsafe extern "C" fn(*mut c_void) = interrupt::<T>;
    let data = ptr::from_mut(state).cast::<c_void>();
    let ubf_data = ptr::from_ref(sender).cast_mut().cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: The caller holds the GVL, as magnus guarantees for any
        // `&Ruby`. Ruby runs `function` with `data` exactly once, on this
        // thread, with the GVL released, and returns after it does, unless
        // an interrupt raises first (`thread.c:1594-1643`, `:1737-1742`
        // at Ruby v4.0.9). `wait` touches no Ruby object, which the NOTE in
        // `thread.c:1709-1716` requires, and never unwinds; `interrupt` is
        // the unblocking function (see its SAFETY comment). An interrupt
        // that raises jumps out of this call with `longjmp`, either before
        // the GVL is released (`unblock_function_set`, `thread.c:328-329`)
        // or after it is taken back (`thread.c:1636-1638`). `protect`
        // (magnus `src/rb_sys.rs:188-193`, `src/error.rs:421-482`) runs
        // this closure under `rb_protect`, so the jump lands there and
        // skips only this closure and magnus's adapter, which hold raw
        // pointers and a `VALUE`, nothing with a destructor; `state` and
        // `sender` live in the caller's frames and drop normally. magnus's
        // own `thread_check_ints` jumps over its closure the same way
        // (`src/thread.rs:396-402`).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, Some(ubf), ubf_data);
        }
        nil
    })?;
    Ok(())
}

/// How many lookups have run on the calling thread because no thread could
/// start, for the tests (`Native.gvl_fallbacks`, a hook).
#[cfg(feature = "test-hooks")]
pub static FALLBACKS: AtomicUsize = AtomicUsize::new(0);

/// Whether `spawn` refuses to start a thread, as an operating system out
/// of threads would, so the tests reach the fallback
/// (`Native.gvl_refuse_threads`, a hook).
#[cfg(feature = "test-hooks")]
pub static REFUSE_THREADS: AtomicBool = AtomicBool::new(false);

/// Starts `job` on the lookup's thread.
fn spawn(job: Box<dyn FnOnce() + Send>) -> std::io::Result<()> {
    #[cfg(feature = "test-hooks")]
    if REFUSE_THREADS.load(Ordering::Relaxed) {
        return Err(std::io::Error::other("the tests refused a thread"));
    }
    thread::Builder::new()
        .name("ferro-url lookup".to_owned())
        .spawn(job)
        .map(drop)
}

/// Runs `work` on a thread of its own and waits for it with the GVL
/// released, returning its outcome (its value, or its panic's payload), or
/// the exception an interrupt raised, in which case the thread is left to
/// finish alone and its outcome, if it came, is dropped. If no thread can
/// start, `work` runs here instead, with the GVL released and no way to
/// interrupt it. The work never sees a `Ruby` handle.
pub fn in_background<T: Send + 'static>(
    ruby: &Ruby,
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<thread::Result<T>, Error> {
    match start(work, spawn) {
        Ok((state, sender)) => drive(state, |state| release_and_wait(ruby, state, &sender)),
        Err(work) => in_place(ruby, work),
    }
}

/// Asks Ruby to run the job with the GVL released and no unblocking
/// function, inside `protect`.
///
/// Returns the exception a pending interrupt raised, before the job ran
/// (then `job` still holds the work) or after (then it holds the outcome).
fn release_and_run<F: FnOnce() -> T, T>(ruby: &Ruby, job: &mut Job<F, T>) -> Result<(), Error> {
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = run_job::<F, T>;
    let data = ptr::from_mut(job).cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: The caller holds the GVL, as magnus guarantees for any
        // `&Ruby`. Ruby runs `function` with `data` exactly once, on this
        // thread, with the GVL released, and returns after it does, unless
        // an interrupt raises first (`thread.c:1594-1643`, `:1737-1742`
        // at Ruby v4.0.9). `run_job` touches no Ruby object, which the NOTE
        // in `thread.c:1709-1716` requires, and never unwinds. A null
        // unblocking function is allowed: Ruby calls one only when it is
        // non-null (`thread.c:367-372`). An interrupt that raises jumps out
        // of this call with `longjmp`, either before the GVL is released
        // (`unblock_function_set`, `thread.c:328-329`) or after it is taken
        // back (`thread.c:1636-1638`). `protect` (magnus
        // `src/rb_sys.rs:188-193`, `src/error.rs:421-482`) runs this
        // closure under `rb_protect`, so the jump lands there and skips
        // only this closure and magnus's adapter, which hold raw pointers
        // and a `VALUE`, nothing with a destructor; `job` lives in the
        // caller's frame and drops normally. magnus's own
        // `thread_check_ints` jumps over its closure the same way
        // (`src/thread.rs:396-402`).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, None, ptr::null_mut());
        }
        nil
    })?;
    Ok(())
}

/// Runs `work` on this thread with the GVL released, for when no thread
/// can start. Without an unblocking function no interrupt ends it, as
/// Ruby warns (`thread.c:1676-1679` at Ruby v4.0.9; an unblocking function
/// runs only when non-null, `thread.c:367-372`), so the lookup runs as
/// url runs it; an interrupt that arrives meanwhile raises once it
/// returns, discarding its outcome.
fn in_place<T, F: FnOnce() -> T>(ruby: &Ruby, work: F) -> Result<thread::Result<T>, Error> {
    #[cfg(feature = "test-hooks")]
    FALLBACKS.fetch_add(1, Ordering::Relaxed);
    run_once(Job::new(work), |job| release_and_run(ruby, job))
}
