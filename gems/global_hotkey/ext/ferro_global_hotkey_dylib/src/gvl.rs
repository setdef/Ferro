// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Waits for hotkey events with Ruby's global VM lock released.
//!
//! It runs the manager's other waits the same way: the Linux manager's,
//! which wait on a thread of the gem's (`wait_thread.rs`), and macOS's,
//! which wait for Carbon's lock (`carbon.rs`) and then call Carbon.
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
//! (`gems/arboard/ext/ferro_arboard_dylib/src/gvl.rs`). magnus wraps
//! `rb_thread_call_without_gvl` only under its `gvl` feature, which
//! ferro-magnus's library doesn't build, so this module calls rb-sys
//! directly.

use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::ptr;
use std::time::Instant;

use crossbeam_channel::{bounded, Receiver};
use ferro_global_hotkey_core::gvl::{
    drive, interrupt, run, take_when_ready, wait_unlocked, Call, Received,
};
#[cfg(not(windows))]
use ferro_global_hotkey_core::gvl::{unblock_with, until_some, Unblock};
use ferro_magnus_dylib::magnus::rb_sys::{protect, AsRawValue};
use ferro_magnus_dylib::magnus::{Error, Ruby};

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

/// Waits for a message on `receiver` with the GVL released, until
/// `deadline` if there is one, letting Ruby interrupt the wait.
///
/// Returns what the read found, or the payload of a panic, or the
/// exception an interrupt raised. Ruby runs an interrupt as each wait
/// returns; one that raises nothing (a trap that returns,
/// `Thread#wakeup`) lets the wait start again. An interrupt that raises
/// after the wait found a message ready leaves it in the channel, for the
/// reason the comment at the top of this file gives.
///
/// # Errors
///
/// The exception an interrupt raised.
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

/// Runs `wait` with the GVL released, with `unblock` as Ruby's unblocking
/// function, and returns the value it gives, or the payload of a panic in
/// it. Or returns the exception an interrupt raised, before `wait` ran or
/// after it returned, which discards its value.
///
/// `wait` returns `None` to give up after `unblock` ran; Ruby then runs
/// the interrupt, and unless it raised, `wait` runs again. That is the
/// case of a trap that returns and of `Thread#wakeup`.
#[cfg(not(windows))]
pub(crate) fn wait_until<T, U: Unblock>(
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
pub(crate) fn call<T>(
    ruby: &Ruby,
    work: impl FnOnce() -> T,
) -> Result<std::thread::Result<T>, Error> {
    drive(Call::new(work), |call| release_and_run(ruby, call, None))
}
