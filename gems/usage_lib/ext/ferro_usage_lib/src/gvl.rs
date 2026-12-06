// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! Runs a usage call with Ruby's global VM lock released.
//!
//! Reading a spec reads its file and the files it includes. A parse runs a
//! `mount`'s command once the line reaches a word the mounting command does
//! not know (usage-lib 7.5.0 `src/spec/cmd.rs:1172-1215`), and a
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
//! magnus 0.9.4 does not wrap `rb_thread_call_without_gvl`, so this module
//! calls rb-sys directly.

use std::ffi::c_void;
use std::ptr;
#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
#[cfg(feature = "test-hooks")]
use std::thread;
#[cfg(feature = "test-hooks")]
use std::time::Duration;

use magnus::rb_sys::{protect, AsRawValue};
use magnus::{Error, Ruby};

use crate::failure::Failure;
use crate::Panic;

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
    #[cfg(feature = "test-hooks")]
    hold();
    if let Some(work) = call.work.take() {
        call.outcome = Some(crate::stack::over(call.levels, work));
    }
    ptr::null_mut()
}

/// Runs `work`, which recurses once for each of `levels` levels, with the
/// GVL released, returning its outcome, a caught panic as the gem's base
/// `Error`, or the Ruby jump of an interrupt that raised as `Err` for
/// magnus to raise. Work over more than `stack::SHALLOW` levels runs on a
/// thread with a large stack, since the calling thread's stack is small, and
/// an overflow in a block where the GVL is released hangs the process on
/// Linux and macOS: Ruby's handler for a fault near the stack pointer raises
/// `SystemStackError` by jumping to the thread's latest tag, which is the
/// `protect` around `rb_thread_call_without_gvl`, so the jump skips the end
/// of the blocking region, which takes the GVL back.
pub fn released<F, T>(ruby: &Ruby, levels: usize, work: F) -> Result<Result<T, Failure>, Error>
where
    F: FnOnce() -> Result<T, Failure> + Send,
    T: Send,
{
    let mut call = Call {
        levels,
        work: Some(work),
        outcome: None,
    };
    let function: unsafe extern "C" fn(*mut c_void) -> *mut c_void = run::<F, Result<T, Failure>>;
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
    Ok(match call.outcome {
        Some(Ok(outcome)) => outcome,
        Some(Err(panic)) => Err(Failure::panicked(&panic)),
        // `rb_thread_call_without_gvl` always runs its function
        // (`thread.c:1628-1631`), so the outcome is set; were it not, the
        // call did not run, which only a panic could explain.
        None => Err(Failure::panicked(&Panic("the call did not run".to_owned()))),
    })
}
