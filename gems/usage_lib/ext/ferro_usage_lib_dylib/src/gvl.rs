// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Runs a usage call with Ruby's global VM lock released.
//!
//! Reading a spec reads its file and the files it includes. A parse runs a
//! `mount`'s command once the line reaches a word the mounting command does
//! not know (usage-lib 7.6.0 `src/spec/cmd.rs:1172-1215`), and a
//! `choices run=` command to check a value (`src/spec/choices.rs:217-255`),
//! through `sh -c` (`src/sh.rs:95-130`). A Markdown render runs templates
//! that can loop for as long as they like. Holding the GVL through those
//! would stop every other Ruby thread.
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
//! usage offers no way to cancel a call, so no unblocking function is
//! given: `Thread#kill`, `Thread#raise`, and Ctrl-C take effect when the
//! call returns, as Ruby warns for a call nothing can stop
//! (`thread.c:1677-1679`).
//!
//! The work touches no Ruby API: callers convert every argument to Rust
//! values first and build Ruby values after it returns. It catches its own
//! panics, since a panic cannot unwind out of the `extern "C"` function
//! Ruby calls.
//!
//! magnus wraps `rb_thread_call_without_gvl` only under its `gvl` feature,
//! which ferro-magnus's library doesn't build, so this module calls rb-sys
//! directly.
//!
//! Another gem's extension that calls usage does so through `deep`, so its
//! users' other threads run meanwhile, a spec as deep as ferro-usage_lib reads
//! doesn't end the process, and a panic is a Ruby exception.

use std::ffi::c_void;
use std::ptr;

use ferro_usage_lib_core::{stack, Panic};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

use crate::raise::Raise;

/// One piece of work, the levels it recurses over, and the slot its outcome
/// lands in.
struct Call<F, T> {
    levels: usize,
    work: Option<F>,
    outcome: Option<Result<T, Panic>>,
}

/// The function Ruby runs without the GVL. It runs the work once and
/// touches nothing of Ruby's.
extern "C" fn run<F: FnOnce() -> T + Send, T: Send>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Call` that `released` passed in, and it
    // outlives this call: `rb_nogvl` calls `func` synchronously on the
    // calling thread and returns only after it does (`thread.c:1628-1631`
    // at Ruby v4.0.9), so nothing else holds the reference meanwhile.
    #[allow(unsafe_code)]
    let call = unsafe { &mut *data.cast::<Call<F, T>>() };
    if let Some(work) = call.work.take() {
        call.outcome = Some(stack::over(call.levels, work));
    }
    ptr::null_mut()
}

/// Runs `work`, a call into usage, with the GVL released, on the thread with
/// a large stack that ferro-usage_lib runs usage's recursion on
/// (`ferro_usage_lib_core`'s `stack.rs`).
///
/// A spec `work` answers drops where the caller lets it, and usage's `Drop`
/// recurses once for each level of its commands, so a caller makes a Ruby
/// object of a deep one before it drops.
///
/// # Errors
///
/// `Ferro::UsageLib::Error` for a panic in `work`, or the exception of an
/// interrupt that raised, which takes effect once `work` ends.
pub fn deep<T: Send>(ruby: &Ruby, work: impl FnOnce() -> T + Send) -> Result<T, Error> {
    released(ruby, stack::UNKNOWN, work)?.map_err(|panic| panic.into_error(ruby))
}

/// Runs `work`, which recurses once for each of `levels` levels, with the
/// GVL released, returning its outcome, a caught panic as `Err(Panic)`.
///
/// Work over more than `stack::SHALLOW` levels runs on a thread with a large
/// stack, since the calling thread's stack is small, and an overflow in a
/// block where the GVL is released hangs the process on Linux and macOS:
/// Ruby's handler for a fault near the stack pointer raises
/// `SystemStackError` by jumping to the thread's latest tag, which is the
/// `protect` around `rb_thread_call_without_gvl`, so the jump skips the end
/// of the blocking region, which takes the GVL back.
///
/// # Errors
///
/// The Ruby jump of an interrupt that raised, for magnus to raise.
pub fn released<F, T>(ruby: &Ruby, levels: usize, work: F) -> Result<Result<T, Panic>, Error>
where
    F: FnOnce() -> T + Send,
    T: Send,
{
    let mut call = Call {
        levels,
        work: Some(work),
        outcome: None,
    };
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = run::<F, T>;
    let data = ptr::from_mut(&mut call).cast::<c_void>();
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: `run` matches `rb_thread_call_without_gvl`'s function
        // type, and `data` points at `call`, which lives on this stack frame
        // until after the call returns. No unblocking function is given, as
        // `thread.c:1676-1679` allows, so Ruby waits for the work. The
        // function touches no Ruby object (the module documentation).
        #[allow(unsafe_code)]
        unsafe {
            rb_sys::rb_thread_call_without_gvl(Some(function), data, None, ptr::null_mut());
        }
        nil
    })?;
    // `rb_thread_call_without_gvl` always runs its function
    // (`thread.c:1628-1631`), so the outcome is set; were it not, the call
    // did not run, which only a panic could explain.
    Ok(call
        .outcome
        .unwrap_or_else(|| Err(Panic("the call did not run".to_owned()))))
}
