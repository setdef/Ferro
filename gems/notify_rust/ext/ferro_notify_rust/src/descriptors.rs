// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A D-Bus connection that cannot open because the process has no file
//! descriptor left, and the one retry Ruby's own `IO` makes for it
//! (`doc/contributors/design/gems/notify_rust.md`, "Descriptors").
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

use magnus::Ruby;

use crate::Panic;

/// `ENFILE`: Linux `include/uapi/asm-generic/errno-base.h:27`, and the
/// same number on the BSDs (`sys/errno.h`), the other systems notify-rust's
/// XDG code builds for.
const ENFILE: i64 = 23;

/// `EMFILE`: Linux `errno-base.h:28`, as above.
const EMFILE: i64 = 24;

/// Where `Error`'s derived `Debug` text puts the operating system error of
/// a zbus failure that opening the connection raised: `InputOutput` when
/// the reactor could not open its descriptors (zbus 6.5.0
/// `src/error.rs:23`, from `src/runtime/mod.rs:87`'s `?`), `Connection` when
/// the socket could not (`src/error.rs:108-113`).
const DEBUG_PREFIXES: [&str; 2] = [
    "Error { kind: Zbus(InputOutput(Os { code: ",
    "Error { kind: Zbus(Connection(Os { code: ",
];

/// What the panic text of `Connection::session().await.unwrap()` has before
/// the same two variants (notify-rust 4.19.0 `src/xdg/zbus_rs.rs:118`, which
/// `handle_action` runs): `Result::unwrap`'s own words.
const PANIC_MARKER: &str = "called `Result::unwrap()` on an `Err` value: ";

/// The two variants, without `Error`'s wrapper.
const PANIC_PREFIXES: [&str; 2] = ["InputOutput(Os { code: ", "Connection(Os { code: "];

/// The number at the start of `text` after one of `prefixes`, read up to
/// the comma that follows it.
fn code_after(text: &str, prefixes: &[&str]) -> Option<i64> {
    let rest = prefixes
        .iter()
        .find_map(|prefix| text.strip_prefix(prefix))?;
    let digits = rest.split(',').next()?;
    digits.parse().ok()
}

const fn is_out_of_descriptors(code: Option<i64>) -> bool {
    matches!(code, Some(ENFILE | EMFILE))
}

/// Whether `debug`, the `Debug` text of a notify-rust `Error`, is the
/// failure to open a zbus connection with no descriptor left.
pub fn out_of_descriptors(debug: &str) -> bool {
    is_out_of_descriptors(code_after(debug, &DEBUG_PREFIXES))
}

/// Whether `panic` is `handle_action`'s `unwrap` of that failure.
pub fn panic_out_of_descriptors(panic: &Panic) -> bool {
    panic
        .0
        .split_once(PANIC_MARKER)
        .is_some_and(|(_, value)| is_out_of_descriptors(code_after(value, &PANIC_PREFIXES)))
}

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

#[cfg(test)]
mod tests {
    use super::panic_out_of_descriptors;
    use crate::Panic;

    #[cfg(feature = "z")]
    use super::out_of_descriptors;
    #[cfg(feature = "z")]
    use std::{io, sync::Arc};

    #[cfg(feature = "z")]
    fn zbus(failure: zbus::Error) -> String {
        format!("{:?}", notify_rust::error::Error::from(failure))
    }

    #[cfg(feature = "z")]
    fn os(code: i32) -> Arc<io::Error> {
        Arc::new(io::Error::from_raw_os_error(code))
    }

    #[cfg(feature = "z")]
    #[test]
    fn a_reactor_that_cannot_open_its_descriptors_is_out_of_them() {
        for code in [23, 24] {
            assert!(out_of_descriptors(&zbus(zbus::Error::InputOutput(os(
                code
            )))));
        }
    }

    #[cfg(feature = "z")]
    #[test]
    fn a_socket_that_cannot_open_is_out_of_descriptors() {
        let address = "unix:path=/run/user/1000/bus"
            .parse::<zbus::Address>()
            .expect("an address");
        for code in [23, 24] {
            let failure = zbus::Error::Connection(os(code), Box::new(address.clone()));
            assert!(out_of_descriptors(&zbus(failure)));
        }
    }

    #[cfg(feature = "z")]
    #[test]
    fn other_failures_are_not() {
        let address = "unix:path=/run/user/1000/bus"
            .parse::<zbus::Address>()
            .expect("an address");
        for failure in [
            zbus::Error::InputOutput(os(32)),
            zbus::Error::InputOutput(os(2)),
            zbus::Error::Connection(os(111), Box::new(address)),
            zbus::Error::Failure("Too many open files (os error 24)".into()),
            zbus::Error::Address("code: 24".into()),
        ] {
            assert!(!out_of_descriptors(&zbus(failure)));
        }
        assert!(!out_of_descriptors(&format!(
            "{:?}",
            notify_rust::error::Error::from("Os { code: 24, kind: TooManyOpenFiles }")
        )));
    }

    #[test]
    fn handle_actions_unwrap_of_that_failure_is_out_of_descriptors() {
        for (variant, code) in [("InputOutput", 24), ("Connection", 23)] {
            let text = format!(
                "called `Result::unwrap()` on an `Err` value: {variant}(Os {{ code: {code}, kind: TooManyOpenFiles, message: \"Too many open files\" }})"
            );
            assert!(panic_out_of_descriptors(&Panic(text)));
        }
    }

    #[test]
    fn other_panics_are_not() {
        for text in [
            "called `Result::unwrap()` on an `Err` value: InputOutput(Os { code: 32, kind: BrokenPipe })",
            "called `Option::unwrap()` on a `None` value",
            "InputOutput(Os { code: 24, kind: TooManyOpenFiles })",
            "Os { code: 24 }",
        ] {
            assert!(!panic_out_of_descriptors(&Panic(text.to_owned())));
        }
    }
}
