// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Runs a usage call with Ruby's global VM lock released, through usage-lib's
//! shared library (`ferro_usage_lib_dylib`'s `gvl.rs`), with the hooks that
//! the gem's tests read. The hooks are here because a feature of the library
//! would change the names of its symbols, and another gem's extension
//! wouldn't find them (`gems/usage_lib/docs/contributors/design.md`, "The
//! crates").

#[cfg(feature = "test-hooks")]
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
#[cfg(feature = "test-hooks")]
use std::thread;
#[cfg(feature = "test-hooks")]
use std::time::Duration;

use magnus::{Error, Ruby};

use crate::failure::Failure;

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

/// Runs `work`, which recurses once for each of `levels` levels, with the
/// GVL released, returning its outcome, a caught panic as the gem's base
/// `Error`, or the Ruby jump of an interrupt that raised as `Err` for
/// magnus to raise.
pub fn released<F, T>(ruby: &Ruby, levels: usize, work: F) -> Result<Result<T, Failure>, Error>
where
    F: FnOnce() -> Result<T, Failure> + Send,
    T: Send,
{
    // The tests' hooks wait inside the work, once it runs without the GVL.
    #[cfg(feature = "test-hooks")]
    let work = move || {
        hold();
        work()
    };
    let outcome = ferro_usage_lib_dylib::gvl::released(ruby, levels, work)?;
    Ok(outcome.unwrap_or_else(|panic| Err(Failure::panicked(&panic))))
}
