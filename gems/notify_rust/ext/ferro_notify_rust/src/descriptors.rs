// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A D-Bus connection that cannot open because the process has no file
//! descriptor left, and the one retry Ruby's own `IO` makes for it
//! (`docs/contributors/design/gems/notify_rust.md`, "Descriptors").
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
//! failures with the C library's own text, and the retry is safe there for
//! the reason the design document gives: `Connection::get_private` is the
//! first call of every path that opens one, and it sends nothing.

use magnus::Ruby;

use crate::Panic;

/// `ENFILE`: Linux `include/uapi/asm-generic/errno-base.h:27`, and the
/// same number on the BSDs (`sys/errno.h`), the other systems notify-rust's
/// XDG code builds for.
const ENFILE: i32 = 23;

/// `EMFILE`: Linux `errno-base.h:28`, as above.
const EMFILE: i32 = 24;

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
fn code_after(text: &str, prefixes: &[&str]) -> Option<i32> {
    let rest = prefixes
        .iter()
        .find_map(|prefix| text.strip_prefix(prefix))?;
    let digits = rest.split(',').next()?;
    digits.parse().ok()
}

const fn is_out_of_descriptors(code: Option<i32>) -> bool {
    matches!(code, Some(ENFILE | EMFILE))
}

/// What notify-rust's `Error` has before dbus-rs's own `Debug` text, which
/// is `D-Bus error: <message> (<name>)` (dbus 0.9.12 `src/error.rs:77-82`).
const DBUS_DEBUG_PREFIX: &str = "Error { kind: Dbus(D-Bus error: ";

/// What follows the message of a `LimitsExceeded` error in that text. libdbus
/// gives that name to `ENFILE` and `EMFILE`, and the bus daemon gives it to
/// other limits (libdbus-sys 0.2.7 `vendor/dbus/dbus/dbus-sysdeps.c:620-626`,
/// `vendor/dbus/bus/connection.c:1719`).
const DBUS_DEBUG_SUFFIX: &str = " (org.freedesktop.DBus.Error.LimitsExceeded)) }";

/// What libdbus's message begins with when `socket` fails
/// (`vendor/dbus/dbus/dbus-sysdeps-unix.c:253-255`), before the C library's
/// text for the `errno`.
const DBUS_OPEN_FAILED: &str = "Failed to open socket: ";

/// The C library's text for `code`, which libdbus copies into its message
/// from `strerror` (`dbus-sysdeps-unix.c:3494-3503`). Rust reads the same
/// text with `strerror_r` and adds ` (os error N)` to it (`Display` for
/// `io::Error`), which this takes off.
fn c_library_text(code: i32) -> String {
    let shown = std::io::Error::from_raw_os_error(code).to_string();
    let suffix = format!(" (os error {code})");
    shown.strip_suffix(&suffix).unwrap_or(&shown).to_owned()
}

/// Whether `message` is libdbus's own failure to open a socket, with the
/// C library's text for `ENFILE` or `EMFILE`. Nothing but that text tells
/// the failure from the bus daemon's other `LimitsExceeded` errors, which
/// word their limits themselves, and the prefix keeps a reply from the
/// notification server, which has been sent the notification, from being
/// taken for it.
fn dbus_open_failed_for_descriptors(message: &str) -> bool {
    message.strip_prefix(DBUS_OPEN_FAILED).is_some_and(|text| {
        [ENFILE, EMFILE]
            .into_iter()
            .any(|code| text == c_library_text(code))
    })
}

/// Whether `debug`, the `Debug` text of a notify-rust `Error`, is the
/// failure to open a connection with no descriptor left, with zbus or
/// with dbus-rs.
pub fn out_of_descriptors(debug: &str) -> bool {
    is_out_of_descriptors(code_after(debug, &DEBUG_PREFIXES)) || dbus_out_of_descriptors(debug)
}

/// Whether `debug` is the failure to open a dbus-rs connection with no
/// descriptor left.
fn dbus_out_of_descriptors(debug: &str) -> bool {
    debug
        .strip_prefix(DBUS_DEBUG_PREFIX)
        .and_then(|rest| rest.strip_suffix(DBUS_DEBUG_SUFFIX))
        .is_some_and(dbus_open_failed_for_descriptors)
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
    use super::{c_library_text, out_of_descriptors, panic_out_of_descriptors};
    use crate::Panic;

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

    /// notify-rust's `Debug` text for a dbus-rs error, which
    /// `D-Bus error: <message> (<name>)` is (dbus 0.9.12 `src/error.rs:77-82`).
    fn dbus(message: &str, name: &str) -> String {
        format!("Error {{ kind: Dbus(D-Bus error: {message} ({name})) }}")
    }

    const LIMITS: &str = "org.freedesktop.DBus.Error.LimitsExceeded";

    #[test]
    fn the_c_librarys_text_comes_without_rusts_addition() {
        let (system_wide, per_process) = (c_library_text(23), c_library_text(24));
        assert!(!per_process.is_empty() && !per_process.contains("os error"));
        assert!(!system_wide.contains("os error"));
        assert_ne!(system_wide, per_process);
    }

    #[test]
    fn libdbus_failing_to_open_a_socket_for_want_of_a_descriptor_is_out_of_them() {
        for code in [23, 24] {
            let message = format!("Failed to open socket: {}", c_library_text(code));
            assert!(out_of_descriptors(&dbus(&message, LIMITS)), "{message}");
        }
    }

    #[test]
    fn other_dbus_failures_are_not() {
        let open = format!("Failed to open socket: {}", c_library_text(24));
        let permission = format!("Failed to open socket: {}", c_library_text(13));
        for debug in [
            // the bus daemon's own limits (bus/connection.c:1719, :1999)
            dbus(
                "The maximum number of active connections has been reached",
                LIMITS,
            ),
            dbus(
                "The maximum number of pending replies per connection has been reached",
                LIMITS,
            ),
            // another errno, which libdbus names differently or the same
            dbus(&permission, "org.freedesktop.DBus.Error.AccessDenied"),
            // the text under another name
            dbus(&open, "org.freedesktop.DBus.Error.Failed"),
            // the text without libdbus's words before it, as a reply from
            // the server, which the notification has reached, could have it
            dbus(&c_library_text(24), LIMITS),
            dbus(&format!("Notify failed: {}", c_library_text(24)), LIMITS),
            // and with words after it
            dbus(&format!("{open}, again"), LIMITS),
            dbus(
                "Failed to connect to socket /run/bus: No such file or directory",
                LIMITS,
            ),
        ] {
            assert!(!out_of_descriptors(&debug), "{debug}");
        }
    }
}
