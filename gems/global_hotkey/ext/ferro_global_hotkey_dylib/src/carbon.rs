// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The GVL side of the lock every macOS call that reaches Carbon takes,
//! which `ferro_global_hotkey_core` holds and documents.

use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;

use ferro_global_hotkey_core::carbon::acquire;
use ferro_global_hotkey_core::gvl::Unblock;
use ferro_global_hotkey_core::owned::exhume;
use ferro_magnus_dylib::magnus::{Error, Ruby};

use crate::gvl;

/// Ruby's unblocking function for the wait for the lock: it records that
/// Ruby wants the thread back, which the wait sees within [`RETRY`].
struct Wake(AtomicBool);

impl Unblock for Wake {
    fn unblock(&self) {
        self.0.store(true, Ordering::Relaxed);
    }
}

/// Runs `work`, which reaches Carbon, one call at a time in the process.
///
/// The wait for the lock runs with the GVL released and ends when Ruby
/// interrupts the thread: an interrupt that raises leaves with its exception
/// before `work` runs, and one that raises nothing (a trap that returns,
/// `Thread#wakeup`) waits again. Once the lock is held, `work` runs with the
/// GVL released, and an interrupt during it waits for it, since nothing
/// cancels a call in Carbon; an interrupt that raises after it discards its
/// value. Returns the work's value, or the payload of its panic, or the
/// exception an interrupt raised.
///
/// The work must touch no Ruby object and must not take this lock again.
///
/// # Errors
///
/// The exception an interrupt raised.
pub fn run<T>(ruby: &Ruby, work: impl FnOnce() -> T) -> Result<thread::Result<T>, Error> {
    let wake = Wake(AtomicBool::new(false));
    let held = gvl::wait_until(ruby, &wake, || {
        // Before the lock: a manager it drops takes the lock itself.
        exhume();
        acquire(|| wake.0.swap(false, Ordering::Relaxed))
    })?;
    match held {
        Ok(held) => gvl::call(ruby, move || {
            let _held = held;
            work()
        }),
        Err(payload) => Ok(Err(payload)),
    }
}
