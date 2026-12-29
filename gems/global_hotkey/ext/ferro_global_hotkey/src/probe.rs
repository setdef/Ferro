// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Test hooks that count the calls inside Carbon's lock, and the most there
//! were at once, for a test that the lock holds (`Cargo.toml`,
//! `test-hooks`). They are here and not beside the lock, in
//! `ferro_global_hotkey_dylib`, since a feature of that crate's would change
//! the names of its symbols.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;
use std::time::Duration;

use ferro_global_hotkey_dylib::carbon;
use magnus::{Error, Ruby};

static ACTIVE: AtomicUsize = AtomicUsize::new(0);
static ENTRIES: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);

/// One call inside the lock.
pub struct Entry;

/// Enters the probe, and stays a millisecond so that a second caller
/// the lock failed to stop has time to arrive.
pub fn enter() -> Entry {
    let active = ACTIVE.fetch_add(1, Ordering::SeqCst) + 1;
    PEAK.fetch_max(active, Ordering::SeqCst);
    ENTRIES.fetch_add(1, Ordering::SeqCst);
    thread::sleep(Duration::from_millis(1));
    Entry
}

impl Drop for Entry {
    fn drop(&mut self) {
        ACTIVE.fetch_sub(1, Ordering::SeqCst);
    }
}

/// Holds the lock for `seconds`, in a call that waits for it as a
/// manager's does, so a test can fork while it is held.
pub fn hold(ruby: &Ruby, seconds: f64) -> Result<(), Error> {
    let _ = carbon::run(ruby, || thread::sleep(Duration::from_secs_f64(seconds)))?;
    Ok(())
}

/// Forgets the entries and the peak so far.
pub fn reset() {
    ENTRIES.store(0, Ordering::SeqCst);
    PEAK.store(0, Ordering::SeqCst);
}

/// How many calls entered since the reset, and the most at once.
pub fn read() -> (usize, usize) {
    (ENTRIES.load(Ordering::SeqCst), PEAK.load(Ordering::SeqCst))
}
