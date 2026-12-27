// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Runs a kdl call with Ruby's global VM lock released
//! (`gems/kdl/docs/contributors/design.md`, "The GVL").
//!
//! Parsing and printing a document is computation that grows with the
//! document: a megabyte takes hundreds of milliseconds. Holding the GVL
//! through it would stop every other Ruby thread.
//!
//! The work never runs with the GVL held. It goes through
//! `rb_thread_call_without_gvl`, which always runs it, and which runs
//! Ruby's pending interrupts before releasing the GVL and after taking it
//! back (`thread.c:1628-1638` at Ruby v4.0.9). An interrupt that raises
//! jumps out of that function with `longjmp`, so the call runs inside
//! magnus's `protect`, which catches the jump and returns it as an `Err`
//! for magnus to raise once every Rust value of the call has been dropped.
//! The jump skips only the closure `protect` runs, which owns nothing.
//!
//! kdl offers no way to cancel a call, so no unblocking function is given:
//! `Thread#kill`, `Thread#raise`, and Ctrl-C take effect when the call
//! returns, as Ruby warns for a call nothing can stop (`thread.c:1676-1679`).
//!
//! The work touches no Ruby API: callers convert every argument to Rust
//! values first and build Ruby values after it returns. It catches its own
//! panics, since a panic cannot unwind out of the `extern "C"` function
//! Ruby calls.
//!
//! magnus 0.9.4 does not wrap `rb_thread_call_without_gvl`, so this module
//! calls rb-sys directly. The design is ferro-usage_lib's `gvl.rs`.

use crate::Panic;
use ferro_kdl_core::gvl::{run, Call};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};
use std::ffi::c_void;
use std::ptr;
#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
#[cfg(feature = "test-hooks")]
use std::thread;
#[cfg(feature = "test-hooks")]
use std::time::Duration;

/// How many pieces of work have started with the GVL released in this
/// process, for the tests (`Native.gvl_releases`, a hook that only a build
/// with the `test-hooks` feature has).
#[cfg(feature = "test-hooks")]
pub static RELEASES: AtomicUsize = AtomicUsize::new(0);

/// Whether work that has started waits before it goes on, for the tests
/// (`Native.gvl_hold`, a hook).
#[cfg(feature = "test-hooks")]
pub static HOLD: AtomicBool = AtomicBool::new(false);

/// Counts the work that has started, then waits while the tests hold it.
/// No Ruby value is touched here. A test lets the work go on from a Ruby
/// thread, which can run only because the work released the GVL, so a
/// call that held the GVL would wait here for good, with no clock to
/// read.
#[cfg(feature = "test-hooks")]
fn hold() {
    RELEASES.fetch_add(1, Ordering::SeqCst);
    while HOLD.load(Ordering::SeqCst) {
        thread::sleep(Duration::from_millis(1));
    }
}

/// Runs `work` with the GVL released, returning its outcome, a caught
/// panic as `Err(Panic)`, or the Ruby jump of an interrupt that raised as
/// `Err` for magnus to raise.
pub fn released<F: FnOnce() -> T, T>(ruby: &Ruby, work: F) -> Result<Result<T, Panic>, Error> {
    // The tests' hooks wait inside the work, once it runs without the GVL.
    #[cfg(feature = "test-hooks")]
    let work = move || {
        hold();
        work()
    };
    unlocked(ruby, work)
}

/// `released`, for the work as it runs.
fn unlocked<F: FnOnce() -> T, T>(ruby: &Ruby, work: F) -> Result<Result<T, Panic>, Error> {
    let mut call = Call::new(work);
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = run::<F, T>;
    let data = ptr::from_mut(&mut call).cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: `run` matches `rb_thread_call_without_gvl`'s function
        // type, and `data` points at `call`, which lives on this stack frame
        // until after the call returns. The caller holds the GVL, as magnus
        // guarantees for any `&Ruby`. No unblocking function is given, as
        // `thread.c:1676-1679` allows, so Ruby waits for the work. The
        // function touches no Ruby object (the module documentation). An
        // interrupt that raises jumps out of this call with `longjmp`,
        // either before the GVL is released (`unblock_function_set`,
        // `thread.c:328-329`) or after it is taken back (`thread.c:1636-1638`);
        // `protect` (magnus `src/rb_sys.rs:186-191`, `src/error.rs:452-513`)
        // runs this closure under `rb_protect`, so the jump lands there and
        // skips only this closure and magnus's adapter, which hold raw
        // pointers and a `VALUE`, nothing with a destructor; `call` lives in
        // this frame and drops normally.
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, None, ptr::null_mut());
        }
        nil
    })?;
    Ok(call.into_outcome())
}
