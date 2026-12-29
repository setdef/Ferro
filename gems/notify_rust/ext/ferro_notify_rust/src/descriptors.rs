// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A D-Bus connection that cannot open because the process has no file
//! descriptor left, and the one retry Ruby's own `IO` makes for it.
//!
//! A Rust caller's `NotificationHandle` closes its connection when it drops,
//! so a loop of `show` calls holds one connection at a time. A Ruby handle
//! closes it when Ruby frees the handle, so a loop can run out of
//! descriptors before a collection runs. Ruby's `IO` meets the same
//! shortage by running the collector once and trying again (`rb_gc_for_fd`
//! and `TRY_WITH_GC`, Ruby 4.0.9 `io.c:1137-1160`), and this does too.
//!
//! The retry is safe for the failures recognized here because zbus opens
//! every descriptor of a connection before it sends anything to the
//! notification server: the reactor `SharedRuntime::current` opens (zbus
//! 6.5.0 `src/runtime/mod.rs:80-88`, called at `src/connection/builder.rs:774`)
//! and the socket (`src/address/transport/unix.rs:55-59`), both before
//! `build` reads the bus's handshake and notify-rust's `Notify` call
//! (notify-rust 4.19.0 `src/xdg/zbus_rs.rs:62-73`) goes out. Neither
//! `write` nor `read` on an open socket fails with `EMFILE` or `ENFILE`.
//!
//! dbus-rs's connection opens through libdbus, which words the same
//! failures with the C library's own text, and the retry is safe there
//! too: `Connection::get_private` is the
//! first call of every path that opens one, and it sends nothing.

use ferro_notify_rust_core::descriptors::{out_of_descriptors, panic_out_of_descriptors};
use ferro_notify_rust_core::Panic;
use magnus::Ruby;

/// Runs Ruby's garbage collector, as `rb_gc_for_fd` does, and says whether
/// to try again: once per call, and only for the first such failure. It
/// runs where the GVL is held, on the Ruby thread.
fn collect(ruby: &Ruby, retried: &mut bool, failed: bool) -> bool {
    if *retried || !failed {
        return false;
    }
    *retried = true;
    // `rb_gc_start` is `rb_gc`, the call `rb_gc_for_fd` makes (Ruby 4.0.9
    // `gc.c:4270-4282`).
    ruby.gc_start();
    true
}

/// Whether to try again after notify-rust's `failure`, having run the
/// collector.
pub fn run_again(ruby: &Ruby, failure: &notify_rust::error::Error, retried: &mut bool) -> bool {
    collect(ruby, retried, out_of_descriptors(&format!("{failure:?}")))
}

/// Whether to try again after `panic`, having run the collector.
pub fn run_again_after_panic(ruby: &Ruby, panic: &Panic, retried: &mut bool) -> bool {
    collect(ruby, retried, panic_out_of_descriptors(panic))
}
