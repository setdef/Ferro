// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The part of ferro-time's native layer that calls nothing in Ruby: catching
//! time's panics, the failures the gem raises for them, the inputs refused
//! before time would panic on them, and the values that cross to Ruby
//! (`gems/time/docs/contributors/design.md`, "The crates"). It links no Ruby,
//! so its unit tests build a test binary of their own.

pub mod calendar;
pub mod clock;
pub mod date;
pub mod datetime;
pub mod debug;
pub mod duration;
pub mod error_debug;
pub mod error_description;
pub mod extension;
pub mod failure;
pub mod format;
pub mod iso8601;
pub mod items;
pub mod iter;
pub mod macros;
pub mod memory;
pub mod parsed;
pub mod std_duration;
pub mod system_time;
pub mod timestamp;
pub mod unit;
pub mod values;

use std::any::Any;
use std::cell::Cell;
use std::panic::{self, AssertUnwindSafe};

pub use failure::Failure;

/// A panic inside time, with its message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// The panic a caught payload carries.
fn panic_of(payload: &Box<dyn Any + Send>) -> Panic {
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

thread_local! {
    /// Whether a panic on this thread is expected and caught, so the hook
    /// stays silent (`quietly`).
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Runs `operation`, catching a panic without printing it: the one panic the
/// gem cannot refuse beforehand (`parsed.rs`, `utc_refusing`), which it turns
/// into the refusal time's message names.
///
/// The hook `init` installs hands every other panic to the hook before it.
/// Every Ferro gem on ferro-std's `std` shares one panic hook, so each gem
/// that installs one wraps the hooks before it, and silences only the panics
/// it expects.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    QUIET.with(|quiet| quiet.set(true));
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(false));
    result
}

/// Installs a panic hook that defers to the previous one unless the
/// panic happens inside `quietly`.
pub fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// The features the gem offers.
///
/// The features of the gem's `[features]` table (`Cargo.toml`), each with
/// whether this extension was built with it, for `Ferro::Time::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design accepts").
///
/// A test checks the names against the table.
pub const FEATURES: [(&str, bool); 1] = [("large-dates", cfg!(feature = "large-dates"))];

#[cfg(test)]
mod tests {
    use super::{capture, Panic};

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
    /// the crate's `Cargo.toml`, so a feature added there cannot be
    /// missing from `Ferro::Time::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../../ferro_time/Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && *name != "default")
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }
}
