// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A wait the test controls, for the tests of `wait_thread.rs` (a hook: only
//! a build with the `test-hooks` feature has it, `Cargo.toml`).
//!
//! The waits for the person (`NotificationHandle#wait_for_action` and its
//! kin) end when a toast does, and on a machine with no desktop session
//! Windows ends the toast at once, so a test that needs a wait still
//! running when it interrupts it cannot lean on one
//! (`gems/notify_rust/docs/contributors/design.md`, "A wait for the person on
//! macOS and Windows"). [`hold`] makes the same call the handle's waits do,
//! `wait_thread::run`, around a wait that ends only when [`release`] is
//! called, on every system.

use std::sync::{Condvar, Mutex, PoisonError};

use magnus::{Error, Ruby};

use crate::{error, panic_of, wait_thread};

/// How many times [`release`] has run; a held wait ends when it changes.
static RELEASES: Mutex<u64> = Mutex::new(0);
static RELEASED: Condvar = Condvar::new();

/// `Native.hold_wait`: waits, as the handle's waits do, until `release_waits`
/// is called, and answers `"released"`.
pub fn hold(ruby: &Ruby) -> Result<&'static str, Error> {
    // Read before the thread starts, so a release between the two is not
    // lost.
    let before = *RELEASES.lock().unwrap_or_else(PoisonError::into_inner);
    wait_thread::run(ruby, move || {
        let releases = RELEASES.lock().unwrap_or_else(PoisonError::into_inner);
        drop(
            RELEASED
                .wait_while(releases, |releases| *releases == before)
                .unwrap_or_else(PoisonError::into_inner),
        );
        "released"
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

/// `Native.release_waits`: ends every held wait now waiting.
pub fn release() {
    *RELEASES.lock().unwrap_or_else(PoisonError::into_inner) += 1;
    RELEASED.notify_all();
}
