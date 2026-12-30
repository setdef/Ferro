// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs one of notify-rust's waits for the person on a thread of its own,
//! so that an interrupt and the process's exit end the Ruby call.
//!
//! Linux's `handle_action` waits for the notification server's
//! `ActionInvoked` or `NotificationClosed` signal (`src/xdg/zbus_rs.rs:117-176`
//! in notify-rust 4.19.0), Windows' handle waits on a channel its toast's
//! callbacks feed (`src/windows.rs:109-144`), and the NS handle waits for
//! mac-notification-sys's answer (`src/macos/nsusernotifications.rs:23-139`),
//! each for as long as the person takes, and notify-rust offers no way to end
//! any of them. Run on the calling thread with the GVL released and no
//! unblocking function that ends it, such a wait could not be cut short:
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
//! On NS the answer reaches the gem's thread only while the process's main
//! thread runs its run loop. So a caller on the main thread runs that loop
//! itself while it waits, in slices, and between slices looks at the flag
//! the unblocking function sets and at the outcome
//! (`Handoff::wait_pumping`, `main_run_loop.rs`).
//!
//! This is ferro-arboard's `wait_thread.rs` (`gems/arboard`;
//! `gems/arboard/docs/contributors/design.md`, "A write that waits"), without
//! the turn with a clipboard, since no wait for the person shares anything
//! with another call.

use std::thread;

#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
use ferro_notify_rust_core::main_run_loop;
use ferro_notify_rust_core::wait_thread::{Handoff, Wake};
use magnus::{Error, Ruby};

use crate::gvl;

/// Runs `work` on a thread of its own and waits for its outcome with the
/// GVL released: its value, or the payload of a panic in it.
///
/// Or returns the exception an interrupt raised, which leaves the thread
/// running. On NS, a caller on the process's main thread runs the main run loop while it
/// waits, which the thread's call needs to hear its answer.
///
/// # Errors
///
/// That exception.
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
    let outcome = gvl::wait_until(
        ruby,
        &wake,
        || {
            if let Some(unstarted) = work.take() {
                handoff.start(unstarted);
            }
            #[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
            if main_run_loop::is_main_thread() {
                return handoff.wait_pumping(|| wake.interrupted(), main_run_loop::run_slice);
            }
            handoff.wait(|| wake.interrupted())
        },
        |outcome| outcome,
    )?;
    Ok(outcome.and_then(|outcome| outcome))
}
