// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Rust of ferro-notify_rust's native layer that calls nothing in Ruby,
//! which the extension links, and whose tests build a test binary that needs
//! no Ruby (`gems/notify_rust/docs/contributors/design.md`, "The crates").

#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub mod bundle;
#[cfg(all(unix, not(target_os = "macos")))]
pub mod descriptors;
pub mod durations;
pub mod failure;
pub mod gvl;
#[cfg(all(unix, not(target_os = "macos")))]
pub mod image_source;
#[cfg(all(
    unix,
    not(target_os = "macos"),
    any(feature = "d", feature = "d_vendored")
))]
pub mod linux_home;
pub mod lock;
#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
pub mod mac_os_error;
#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
pub mod main_run_loop;
pub mod notification;
#[cfg(all(unix, not(target_os = "macos")))]
pub mod response;
pub mod slot;
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub mod un_values;
pub mod wait_thread;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// The features an app chooses at install, each with whether this
/// crate was built with it, as the extension that hands them on was.
///
/// They are the `[features]` table of the extension's `Cargo.toml`, `test-hooks`
/// and `default` aside, for `Ferro::NotifyRust::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts"). A test checks the names against the table.
pub const FEATURES: [(&str, bool); 4] = [
    ("z", cfg!(feature = "z")),
    ("preview-macos-un", cfg!(feature = "preview-macos-un")),
    ("d", cfg!(feature = "d")),
    ("d_vendored", cfg!(feature = "d_vendored")),
];

/// A panic inside notify-rust, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// The panic a caught payload carries.
#[must_use]
pub fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
    Panic(panic_message(payload.as_ref()))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The message `Ferro::NotifyRust::Error` carries for a panic.
#[must_use]
pub fn panic_text(panic: &Panic) -> String {
    format!("notify-rust panicked: {}", panic.0)
}

#[cfg(test)]
mod tests {
    use super::{capture, panic_text, Panic};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_turns_panics_into_their_messages() {
        assert_eq!(
            capture::<()>(|| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );

        // A message built at run time is a String payload; literal
        // arguments would be folded into a &'static str.
        let built = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        });
        assert_eq!(built, Err(Panic("bad 7".to_owned())));

        let other = capture::<()>(|| std::panic::panic_any(7_u8));
        assert_eq!(other, Err(Panic("Box<dyn Any>".to_owned())));
    }

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the extension's `Cargo.toml`, `test-hooks` and `default` aside, so a
    /// feature added there cannot be missing from
    /// `Ferro::NotifyRust::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../../ferro_notify_rust/Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && !["test-hooks", "default"].contains(name))
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }

    #[test]
    fn a_panic_reads_as_notify_rusts() {
        assert_eq!(
            panic_text(&Panic("boom".to_owned())),
            "notify-rust panicked: boom"
        );
    }
}
