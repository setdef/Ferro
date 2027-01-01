// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Runs rfd's work with Ruby's global VM lock released
//! (`gems/rfd/docs/contributors/design.md`, "The GVL").
//!
//! A dialog waits for a person, so holding the GVL through one would stop
//! every other Ruby thread until the person answers. Two kinds of work run
//! here:
//!
//! - A sync dialog, through [`without_gvl`], with no unblocking function.
//!   rfd cannot cancel a dialog, so `Thread#kill`, `Thread#raise`, and
//!   Ctrl-C take effect once it closes. Ruby documents that a call without
//!   one "will not stop for Control+C" (`thread.c:1676-1679` at Ruby
//!   v4.0.9), and process exit waits for it, since Ruby kills the other
//!   threads and then waits for each to finish (`thread.c:484-493`).
//! - Waiting on a future, through [`wait`], with an unblocking function.
//!   Waiting is only parking the thread until rfd's waker unparks it, so
//!   an interrupt can unpark it too: the wait ends, the future stays
//!   pending, and the interrupt runs.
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
//! An interrupt that arrives while the work runs is raised after it
//! returns, which discards what the work returned, a dialog's answer among
//! them. Ruby's own IO does the same: `rb_thread_io_blocking_call` checks
//! interrupts after a read or write returns (`thread.c:1986-1999` at Ruby
//! v4.0.9), and one that raises there discards what it read. The passage
//! on `rb_thread_call_without_gvl` calls that check harmful for work that
//! has finished and recommends `rb_thread_call_without_gvl2` for such work
//! (`thread.c:1685-1699`). This module rejects that function on purpose:
//! it skips the work while any interrupt is pending (`thread.c:320-327`),
//! and an interrupt Ruby holds back stays pending, which led the gem's
//! previous design to run the work with the GVL held, stalling every
//! other thread. A future's answer is not lost: [`wait`]'s caller keeps
//! what `poll` finished with (`future.rs`).
//!
//! The work never touches Ruby: callers convert every argument to Rust
//! values first and build Ruby values after it returns. It catches its own
//! panics, since a panic cannot unwind out of the `extern "C"` function
//! Ruby calls.
//!
//! What calls nothing in Ruby is in `ferro_rfd_core`'s `gvl.rs`: the work and
//! its outcome, the loop, and the wait.
//!
//! The design is ferro-arboard's (`gems/arboard/ext/ferro_arboard_dylib/src/gvl.rs`).
//! magnus wraps `rb_thread_call_without_gvl` only under its `gvl` feature,
//! which ferro-magnus's library doesn't build, so this module calls rb-sys
//! directly.

use std::ffi::c_void;
use std::ptr;
use std::sync::Arc;
use std::task::{Context, Poll};

use ferro_rfd_core::gvl::{drive, interrupt, poll_until, run, wait_until_ready, Call, Waiter};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

/// An unblocking function and its argument, for Ruby to call when it
/// interrupts the thread while the work runs.
type Unblock = (unsafe extern "C" fn(*mut c_void), *mut c_void);

/// Asks Ruby to run the work with the GVL released, inside `protect`.
///
/// Returns the exception a pending interrupt raised, before the work ran
/// (then `call` still holds it) or after (then `call` holds its outcome).
fn release_and_run<F: FnOnce() -> T, T>(
    ruby: &Ruby,
    call: &mut Call<F, T>,
    unblock: Option<Unblock>,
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
        // `thread.c:1709-1716` requires, and never unwinds. A null
        // unblocking function is allowed: Ruby calls one only when it is
        // non-null (`thread.c:367-372`). A non-null one is `interrupt`
        // below, whose argument outlives this call, and Ruby clears it
        // before returning (`blocking_region_end`, `thread.c:1546-1551`,
        // under the lock Ruby holds while calling it, `:346-351`,
        // `:353-383`). An interrupt that raises jumps out of this call with
        // `longjmp`, either before the GVL is released
        // (`unblock_function_set`, `thread.c:328`) or after it is taken
        // back (`thread.c:1636-1638`). `protect` (magnus
        // `src/rb_sys.rs:188-193`, `src/error.rs:421-482`) runs this
        // closure under `rb_protect`, so the jump lands there and skips
        // only this closure and magnus's adapter, which hold raw pointers
        // and a `VALUE`, nothing with a destructor; `call` and everything
        // it owns live in the caller's frame and drop normally. magnus's
        // own `thread_check_ints` jumps over its closure the same way
        // (`src/thread.rs:396-402`).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, ubf, ubf_data);
        }
        nil
    })?;
    Ok(())
}

/// Runs `work` with the GVL released and returns its outcome: its value,
/// or the payload of the panic it raised. Or returns the exception an
/// interrupt raised: one already pending raises before `work` runs, and
/// one that arrives while it runs raises after, discarding its value.
pub fn without_gvl<F: FnOnce() -> T, T>(
    ruby: &Ruby,
    work: F,
) -> Result<std::thread::Result<T>, Error> {
    drive(Call::new(work), |call| release_and_run(ruby, call, None))
}

/// Waits for `poll` to be ready with the GVL released, letting Ruby
/// interrupt the wait (`gems/rfd/docs/contributors/design.md`, "Futures").
///
/// Returns the ready value, or the payload of a panic in `poll`, or the
/// exception an interrupt raised; then the caller still holds whatever
/// `poll` polls, unfinished, and may wait on it again. Ruby runs an
/// interrupt as each wait returns; one that raises nothing (a trap that
/// returns, `Thread#wakeup`) lets the wait start again. An interrupt that
/// raises after `poll` was ready discards the value it returned, the
/// trade-off the module documentation explains, so a caller that must not
/// lose it stores it from `poll` instead.
pub fn wait<T>(
    ruby: &Ruby,
    mut poll: impl FnMut(&mut Context<'_>) -> Poll<T>,
) -> Result<std::thread::Result<T>, Error> {
    wait_until_ready(|| {
        let waiter = Waiter::new();
        let unblock: Unblock = (interrupt, Arc::as_ptr(&waiter).cast_mut().cast::<c_void>());
        drive(Call::new(|| poll_until(&waiter, &mut poll)), |call| {
            release_and_run(ruby, call, Some(unblock))
        })
    })
}
