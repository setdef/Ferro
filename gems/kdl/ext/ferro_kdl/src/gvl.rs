// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Runs a kdl call with Ruby's global VM lock released, through kdl's
//! shared library (`ferro_kdl_dylib`'s `gvl.rs`), with the hooks that the
//! gem's tests read. The hooks are here because a feature of the library
//! would change the names of its symbols, and another gem's extension
//! wouldn't find them (`gems/kdl/docs/contributors/design.md`, "The crates").

use crate::Panic;
use magnus::{Error, Ruby};
#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
#[cfg(feature = "test-hooks")]
use std::thread;
#[cfg(feature = "test-hooks")]
use std::time::Duration;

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

/// Runs `work` with the GVL released, returning its outcome, a caught
/// panic as `Err(Panic)`, or the Ruby jump of an interrupt that raised as
/// `Err` for magnus to raise.
pub fn released<F: FnOnce() -> T, T>(ruby: &Ruby, work: F) -> Result<Result<T, Panic>, Error> {
    // The tests' hooks wait inside the work, once it runs without the GVL.
    #[cfg(feature = "test-hooks")]
    let work = move || {
        hold();
        work()
    };
    ferro_kdl_dylib::gvl::released(ruby, work)
}
