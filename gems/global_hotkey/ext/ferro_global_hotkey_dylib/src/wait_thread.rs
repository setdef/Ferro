// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Runs a Linux manager call on a thread of its own, so that an interrupt
//! and the process's exit end the Ruby call.
//!
//! `register`, `unregister`, and their `_all` forms send their work to the
//! X11 thread the manager started, and wait on a channel for its answer
//! (global-hotkey 0.11.0 `src/platform_impl/x11/mod.rs:42-92`). The channel
//! is local to the crate's method, so nothing can end that wait from
//! outside, and it has no end when the X server stops answering, or in a
//! forked child, which has no X11 thread at all. Run on the calling thread
//! with the GVL released, such a wait could not be cut short:
//! `Thread#raise`, `Thread#kill`, and Ctrl-C took effect when it returned,
//! and a process could not exit while a thread waited there, since Ruby's
//! exit kills every other thread and waits for each to finish
//! (`rb_thread_terminate_all`, `thread.c:484-493` at Ruby v4.0.9). A Rust
//! program whose `main` returns ends its waiting threads with it.
//!
//! So the calling thread starts a thread of the gem's that makes the call,
//! then waits for that thread's outcome with the GVL released, a wait that
//! Ruby's unblocking function ends ([`Wake`]). An interrupt that raises ends
//! the Ruby call there; one that raises nothing waits again. The thread
//! touches nothing of Ruby's: the call takes and returns Rust values, and
//! the outcome becomes a Ruby value on the calling thread once it has the
//! GVL back. The thread is never joined, and the process's exit ends it, as
//! it ends a Rust program's.
//!
//! This is ferro-notify_rust's `wait_thread.rs` (`gems/notify_rust`), itself
//! ferro-arboard's (`gems/arboard`;
//! `gems/arboard/docs/contributors/design.md`, "A write that waits"), without
//! the pumping of a main run loop and the turn with a clipboard.

use std::thread;

use ferro_global_hotkey_core::wait_thread::{Handoff, Wake};
use ferro_magnus_dylib::magnus::{Error, Ruby};

use crate::gvl;

/// Runs `work` on a thread of its own and waits for its outcome with the
/// GVL released: its value, or the payload of a panic in it. Or returns the
/// exception an interrupt raised, which leaves the thread running.
pub fn run<T>(
    ruby: &Ruby,
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<thread::Result<T>, Error>
where
    T: Send + 'static,
{
    let handoff = Handoff::new();
    let wake = Wake::new(&handoff);
    let mut work = Some(work);
    let outcome = gvl::wait_until(ruby, &wake, || {
        if let Some(unstarted) = work.take() {
            handoff.start(unstarted);
        }
        handoff.wait(|| wake.interrupted())
    })?;
    Ok(outcome.and_then(|outcome| outcome))
}
