// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! Runs work with Ruby's global VM lock, the GVL, released.
//!
//! An `AppKit` window is looked up on the main thread, which may be a Ruby
//! thread that waits for the GVL, and another gem's work with a handle may
//! take as long as a person does. So neither runs with the GVL held.
//!
//! The work goes through `rb_thread_call_without_gvl`, which runs Ruby's
//! pending interrupts before it releases the GVL and after it takes it back
//! (`thread.c:319-343`, `:1628-1638` at Ruby v4.0.9). An interrupt that
//! raises jumps out of that function with `longjmp`, so the call runs inside
//! magnus's `protect`, which catches the jump and returns it as an `Err`, for
//! magnus to raise again once every Rust value of the call has been dropped.
//! Nothing can cancel the work, so an interrupt that arrives while it runs
//! waits for it, and then discards its value. magnus wraps
//! `rb_thread_call_without_gvl` only under its `gvl` feature, which
//! ferro-magnus's library doesn't build, so this module calls rb-sys.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;

use ferro_magnus_dylib::magnus::rb_sys::{protect, AsRawValue};
use ferro_magnus_dylib::magnus::{Error, Ruby};

/// One piece of work, and the slot its outcome lands in.
struct Call<F, T> {
    work: Option<F>,
    outcome: Option<std::thread::Result<T>>,
}

/// The function Ruby runs without the GVL. It runs the work once, catching a
/// panic as the outcome, and touches nothing of Ruby's.
extern "C" fn run<F: FnOnce() -> T, T>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Call<F, T>` that `without_gvl` passed in,
    // and it outlives this call: `rb_nogvl` calls `func` synchronously on the
    // calling thread and returns only after it does (`thread.c:1628-1631` at
    // Ruby v4.0.9), so nothing else holds the reference meanwhile.
    #[allow(unsafe_code)]
    let call = unsafe { &mut *data.cast::<Call<F, T>>() };
    if let Some(work) = call.work.take() {
        call.outcome = Some(panic::catch_unwind(AssertUnwindSafe(work)));
    }
    ptr::null_mut()
}

/// Runs `work` with the GVL released, and answers its value, or the payload
/// of its panic. The exception an interrupt raised is the `Err`: one already
/// pending raises before `work` runs, and one that arrives meanwhile raises
/// after.
pub fn without_gvl<F: FnOnce() -> T, T>(
    ruby: &Ruby,
    work: F,
) -> Result<std::thread::Result<T>, Error> {
    let mut call = Call {
        work: Some(work),
        outcome: None,
    };
    let nil = ruby.qnil().as_raw();
    loop {
        let data = ptr::from_mut(&mut call).cast::<c_void>();
        protect(|| {
            // SAFETY: The caller holds the GVL, as magnus guarantees for any
            // `&Ruby`. Ruby runs `run` with `data` at most once, on this
            // thread, with the GVL released, and returns after it does, unless
            // an interrupt raises first (`thread.c:1594-1643` at Ruby
            // v4.0.9). `run` touches no Ruby object, which the NOTE in
            // `thread.c:1709-1716` requires, and never unwinds. A null
            // unblocking function is allowed (`thread.c:367-372`). An
            // interrupt that raises jumps out of this call with `longjmp`,
            // before the GVL is released or after it is taken back. `protect`
            // (magnus `src/rb_sys.rs:188-193`) runs this closure under
            // `rb_protect`, so the jump lands there and skips only this
            // closure and magnus's adapter, which hold raw pointers and a
            // `VALUE`, nothing with a destructor; `call` lives in the frame
            // around it and drops normally.
            #[allow(unsafe_code)]
            unsafe {
                rb_sys::rb_thread_call_without_gvl(Some(run::<F, T>), data, None, ptr::null_mut());
            }
            nil
        })?;
        if let Some(outcome) = call.outcome.take() {
            return Ok(outcome);
        }
    }
}
