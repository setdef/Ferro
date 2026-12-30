// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs notify-rust's work with Ruby's global VM lock released.
//!
//! Showing a notification talks to D-Bus, the notification center, or a
//! toast, and waiting for one waits for a person, so holding the GVL
//! through either would stop every other Ruby thread. Three kinds of work
//! run here:
//!
//! - A call notify-rust cannot cancel, through [`without_gvl`], with no
//!   unblocking function. `Thread#kill`, `Thread#raise`, and Ctrl-C take
//!   effect once it returns. Ruby documents that a call without one "will
//!   not stop for Control+C" (`thread.c:1676-1679` at Ruby v4.0.9), and
//!   process exit waits for it, since Ruby kills the other threads and
//!   then waits for each to finish (`rb_thread_terminate_all`,
//!   `thread.c:484-493`).
//! - A wait that Ruby's unblocking function can end, through
//!   [`wait_until`], with the waiter's [`Unblock`], and then the work the
//!   wait allows: a wait for the Linux handle's lock (`lock.rs`), and a wait
//!   for a thread of the gem's that waits for the person (`wait_thread.rs`).
//! - Polling a future on Linux, or with `preview-macos-un`, through
//!   [`wait`], with an unblocking function. Waiting is only parking the
//!   thread until the future's waker unparks it, so an interrupt can unpark
//!   it too: the wait ends, and the caller drops the future.
//!
//! The work never runs with the GVL held. It goes through
//! `rb_thread_call_without_gvl`, which always runs it, and which runs
//! Ruby's pending interrupts before releasing the GVL and after taking it
//! back (`thread.c:319-343`, `:1628-1638`). An interrupt that raises
//! (`Thread#raise`, `Thread#kill`, Ctrl-C) jumps out of that function with
//! `longjmp`, so the call runs inside magnus's `protect`, which catches the
//! jump and returns it as an `Err` for magnus to raise again once every
//! Rust value of the call has been dropped. The jump skips only the
//! closure `protect` runs, which owns nothing.
//!
//! An interrupt that arrives just after the work returned, before Ruby
//! takes the GVL back, raises there and discards what the work produced,
//! as Ruby's IO path does (`rb_thread_io_blocking_call`,
//! `thread.c:1986-1999`, which checks interrupts after the call
//! returned): a response a wait received, a handle `show` made (the
//! notification is shown all the same), an action `handle_action` saw.
//! Without the release the same interrupt would fire as the method
//! returned and discard it all the same.
//!
//! The comment at `thread.c:1694-1699` calls that check after the work
//! finished harmful and recommends `rb_thread_call_without_gvl2` instead.
//! That function was rejected: it skips the work while any interrupt is
//! pending, and inside a user-defined `Exception#backtrace`, where a thread
//! runs no interrupts, one stays pending, so the work would never run.
//! Running it with the GVL held instead would stop every other thread for
//! as long as a person takes to answer.
//!
//! The work runs with no Ruby API in reach: callers convert every argument
//! to Rust values first and build Ruby values after it returns, and the
//! work never sees a `Ruby` handle. It catches its own panics, since a
//! panic cannot unwind out of the `extern "C"` function Ruby calls.
//!
//! This module is ferro-arboard's (`gems/arboard/ext/ferro_arboard_dylib/src/gvl.rs`),
//! with the future wait of ferro-rfd's
//! (`gems/rfd/docs/contributors/design.md`, "Futures"). magnus 0.9.4 does not wrap
//! `rb_thread_call_without_gvl`, so this module calls rb-sys directly.

use std::ffi::c_void;
#[cfg(all(unix, any(not(target_os = "macos"), feature = "preview-macos-un")))]
use std::future::Future;
#[cfg(all(unix, any(not(target_os = "macos"), feature = "preview-macos-un")))]
use std::pin::Pin;
use std::ptr;
#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicUsize, Ordering};
#[cfg(all(unix, any(not(target_os = "macos"), feature = "preview-macos-un")))]
use std::task::Poll;

use ferro_notify_rust_core::gvl::{drive, interrupt, run, Call, Unblock};
#[cfg(all(unix, any(not(target_os = "macos"), feature = "preview-macos-un")))]
use ferro_notify_rust_core::gvl::{poll_until, Waiter};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

/// How many times work has run with the GVL released in this process.
///
/// The tests read it (`Native.gvl_releases`, a hook that only a build with
/// the `test-hooks` feature has) to tell that a call released the GVL, so
/// only such a build counts at all. Whether
/// another Ruby thread actually runs meanwhile is up to Ruby's scheduler:
/// from Ruby 4.0.6 on, a thread returning from a short blocking region
/// takes the GVL straight back when the thread it woke has not started yet
/// (`thread_pthread.c:846-867` and `:1055-1066` at v4.0.9).
#[cfg(feature = "test-hooks")]
pub static RELEASES: AtomicUsize = AtomicUsize::new(0);

/// The unblocking function of work nothing can cancel, which Ruby is never
/// given: [`release_and_run`] passes a null one instead.
struct Uncancellable;

impl Unblock for Uncancellable {
    fn unblock(&self) {}
}

/// The function Ruby runs without the GVL: the core's `run`, which this
/// build with the `test-hooks` feature counts.
extern "C" fn released<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T>(
    data: *mut c_void,
) -> *mut c_void {
    #[cfg(feature = "test-hooks")]
    RELEASES.fetch_add(1, Ordering::Relaxed);
    run::<W, F, G, T>(data)
}

/// Asks Ruby to run the call with the GVL released, inside `protect`, and
/// with `unblock` as its unblocking function, or none.
///
/// Returns the exception a pending interrupt raised, before the call ran
/// or after it, which leaves the outcome in `call`.
fn release_and_run<W: FnMut() -> Option<G>, F: FnOnce(G) -> T, G, T, U: Unblock>(
    ruby: &Ruby,
    call: &mut Call<W, F, T>,
    unblock: Option<&U>,
) -> Result<(), Error> {
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = released::<W, F, G, T>;
    let ubf: unsafe extern "C" fn(*mut c_void) = interrupt::<U>;
    let (ubf, ubf_data) = unblock.map_or((None, ptr::null_mut()), |unblock| {
        (
            Some(ubf),
            ptr::from_ref(unblock).cast_mut().cast::<c_void>(),
        )
    });
    let data = ptr::from_mut(call).cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: The caller holds the GVL, as magnus guarantees for any
        // `&Ruby`. Ruby runs `function` with `data` exactly once, on this
        // thread, with the GVL released, and returns after it does, unless
        // an interrupt raises first (`thread.c:1594-1643`, `:1737-1742`
        // at Ruby v4.0.9). `released` touches no Ruby object, which the NOTE in
        // `thread.c:1709-1716` requires, and never unwinds. A null
        // unblocking function is allowed: Ruby calls one only when it is
        // non-null (`thread.c:367-369`). A non-null one is `interrupt` (see
        // its SAFETY comment), whose argument the caller keeps alive past
        // this call. An interrupt that raises jumps out of this call with
        // `longjmp`, either before the GVL is released
        // (`unblock_function_set`, `thread.c:328`) or after it is taken
        // back (`thread.c:1636-1638`). `protect` (magnus
        // `src/error.rs:452-513`) runs this closure under `rb_protect`, so
        // the jump lands there and skips only this closure and magnus's
        // adapter, which hold raw pointers and a `VALUE`, nothing with a
        // destructor; `call` and everything it owns live in the caller's
        // frame and drop normally. magnus's own `thread_check_ints` jumps
        // over its closure the same way (`src/thread.rs:404-410`).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, ubf, ubf_data);
        }
        nil
    })?;
    Ok(())
}

/// Runs `work` with the GVL released and no unblocking function, and
/// returns its outcome: its value, or the payload of the panic it raised.
/// Or returns the exception an interrupt raised, before `work` ran or
/// after it returned, which discards its value.
pub fn without_gvl<F: FnOnce() -> T, T>(
    ruby: &Ruby,
    work: F,
) -> Result<std::thread::Result<T>, Error> {
    drive(Call::new(|| Some(()), |()| work()), |call| {
        release_and_run(ruby, call, None::<&Uncancellable>)
    })
}

/// Waits with the GVL released until `wait` gives what `work` needs, runs
/// `work` on it, and returns its outcome: its value, or the payload of the
/// panic it or `wait` raised. Or returns the exception an interrupt
/// raised.
///
/// `wait` returns `None` to give up after `unblock` ran; Ruby then runs
/// the interrupt, and unless it raised, `wait` runs again.
pub fn wait_until<W, F, G, T, U>(
    ruby: &Ruby,
    unblock: &U,
    wait: W,
    work: F,
) -> Result<std::thread::Result<T>, Error>
where
    W: FnMut() -> Option<G>,
    F: FnOnce(G) -> T,
    U: Unblock,
{
    drive(Call::new(wait, work), |call| {
        release_and_run(ruby, call, Some(unblock))
    })
}

#[cfg(all(unix, any(not(target_os = "macos"), feature = "preview-macos-un")))]
/// Waits for `future` to be ready with the GVL released, letting Ruby
/// interrupt the wait.
///
/// Returns the ready value, or the payload of a panic in a poll, or the
/// exception an interrupt raised; then the caller still holds `future`,
/// unfinished, and may wait on it again. An interrupt that raises nothing
/// (a trap that returns) waits again. An interrupt that raises just after
/// `future` was ready discards the value, as [`without_gvl`] says.
///
/// `future` is `Send` because a Ruby thread may resume on another native
/// thread between tries, as it can under the M:N scheduler, so one wait
/// can poll it from several.
pub fn wait<F: Future + Send>(
    ruby: &Ruby,
    mut future: Pin<&mut F>,
) -> Result<std::thread::Result<F::Output>, Error> {
    let waiter = Waiter::new();
    wait_until(
        ruby,
        &*waiter,
        || match poll_until(&waiter, |context| future.as_mut().poll(context)) {
            Poll::Ready(value) => Some(value),
            Poll::Pending => None,
        },
        |value| value,
    )
}
