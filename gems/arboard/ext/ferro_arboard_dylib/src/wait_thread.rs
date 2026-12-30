// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Runs a write that waits on a thread of its own, so that an interrupt and
//! the process's exit end the Ruby call (`gems/arboard/docs/contributors/design.md`,
//! "A write that waits").
//!
//! On Linux, a `Set` with `wait`, `wait_until`, or `wait_once` serves the
//! clipboard until another program takes it, and arboard offers no way to
//! end that wait (arboard `src/platform/linux/x11.rs:281-296`,
//! `wayland.rs:63-68`). Run on the calling thread, with the GVL released,
//! it could not be cut short: `Thread#raise`, `Thread#kill`, and Ctrl-C took
//! effect when it returned, and a process could not exit while a thread
//! waited there, since Ruby's exit kills every other thread and waits for
//! each to finish (`rb_thread_terminate_all`, `thread.c:484-493` at Ruby
//! v4.0.9). A Rust program whose `main` returns ends its waiting threads
//! with it.
//!
//! So the calling thread waits for its turn with the clipboard, as every
//! call does, and hands the turn and the write to a thread of the gem's.
//! Then it waits for that thread's outcome with the GVL released, a wait
//! that Ruby's unblocking function ends ([`Wake`]). An interrupt that
//! raises ends the Ruby call there; one that raises nothing waits again.
//! The thread keeps the turn until arboard returns, as a Rust thread that
//! holds `&mut Clipboard` keeps it, then gives it back, so a later call on
//! the same clipboard waits for its turn until then. It touches nothing of
//! Ruby's: the write is Rust values, and the outcome becomes a Ruby value
//! on the calling thread once it has the GVL back. The thread is never
//! joined, and the process's exit ends it, as it ends a Rust program's.

use std::thread;

use ferro_arboard_core::lock::Waiter;
use ferro_arboard_core::wait_thread::{Handoff, Wake};
use magnus::{Error, Ruby};

use crate::gvl;

/// Waits with the GVL released for a turn from `waiter`, runs `work` on
/// the value on a thread of its own, holding the turn, and returns its
/// outcome: its value, or the payload of a panic in it. Or returns the
/// exception an interrupt raised, before the work started or while it ran.
/// The thread then goes on, and gives the turn back when `work` returns.
pub fn run<L, T>(
    ruby: &Ruby,
    waiter: &Waiter<'_, L>,
    work: impl FnOnce(&mut L) -> T + Send + 'static,
) -> Result<thread::Result<T>, Error>
where
    L: Send + 'static,
    T: Send + 'static,
{
    let handoff = Handoff::new();
    let wake = Wake::new(waiter, &handoff);
    let mut work = Some(work);
    let outcome = gvl::without_gvl(
        ruby,
        &wake,
        || {
            if let Some(unstarted) = work.take() {
                let Some(turn) = waiter.hold() else {
                    work = Some(unstarted);
                    return None;
                };
                handoff.start(move || {
                    let value = turn.with(unstarted);
                    // The turn ends before the outcome is there, so the
                    // caller's next call finds the clipboard free.
                    drop(turn);
                    value
                });
            }
            handoff.wait(|| waiter.interrupted())
        },
        |outcome| outcome,
    )?;
    Ok(outcome.and_then(|outcome| outcome))
}
