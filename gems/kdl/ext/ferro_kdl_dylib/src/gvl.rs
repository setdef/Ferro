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
//! magnus wraps `rb_thread_call_without_gvl` only under its `gvl` feature,
//! which ferro-magnus's library doesn't build, so this module calls rb-sys
//! directly. The design is
//! ferro-usage_lib's `gvl.rs`.
//!
//! Another gem's extension that calls kdl does so through `deep`, so its
//! users' other threads run meanwhile, a document as deep as ferro-kdl reads
//! doesn't end the process, and a panic is a Ruby exception.

use ferro_kdl_core::gvl::{run, Call};
use ferro_kdl_core::{stack, Panic};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};
use std::ffi::c_void;
use std::ptr;

use crate::raise::Raise;

/// Runs `work`, a call into kdl, with the GVL released, on the thread with a
/// large stack that ferro-kdl runs kdl's recursion on (`ferro_kdl_core`'s
/// `stack.rs`).
///
/// A document `work` answers drops where the caller lets it, and kdl's
/// `Drop` recurses once for each level, so a caller answers a deep one in a
/// `Tree`, which drops without recursion, and makes a Ruby object of it
/// before it drops.
///
/// # Errors
///
/// `Ferro::Kdl::Error` for a panic in `work`, or the exception of an
/// interrupt that raised, which takes effect once `work` ends.
pub fn deep<T: Send>(ruby: &Ruby, work: impl FnOnce() -> T + Send) -> Result<T, Error> {
    released(ruby, || stack::deep(work))?
        .and_then(|outcome| outcome)
        .map_err(|panic| panic.into_error(ruby))
}

/// Runs `work` with the GVL released, returning its outcome, a caught panic
/// as `Err(Panic)`.
///
/// # Errors
///
/// The Ruby jump of an interrupt that raised, for magnus to raise.
pub fn released<F: FnOnce() -> T, T>(ruby: &Ruby, work: F) -> Result<Result<T, Panic>, Error> {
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
        // `protect` (magnus `src/rb_sys.rs:188-193`, `src/error.rs:421-482`)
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
