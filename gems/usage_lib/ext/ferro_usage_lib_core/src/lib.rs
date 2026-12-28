// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Rust of ferro-usage_lib's native layer that calls nothing in Ruby,
//! which the extension links, and its unit tests build a test binary of their
//! own, which links usage-lib and no Ruby
//! (`gems/usage_lib/docs/contributors/design.md`, "The crates").

pub mod diagnostic;
pub mod failure;
pub mod held;
pub mod include_cycle;
pub mod macros;
pub mod miette;
pub mod parse;
#[cfg(any(feature = "markdown", feature = "manpage"))]
pub mod renderer;
pub mod source_code;
pub mod stack;
pub mod std_error;

// The unit tests of cli-help builds make a tera error; others have no use
// for the crate.
#[cfg(all(test, not(feature = "cli-help")))]
use tera as _;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// A panic inside usage, with its message.
#[derive(Debug, PartialEq, Eq)]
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

/// The features of the gem's `[features]` table, each with whether this build
/// has it.
///
/// The table is in the extension's `Cargo.toml`, and Ruby reads the built ones
/// as `Ferro::UsageLib::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design accepts"). A
/// test checks the names against the table.
pub const FEATURES: [(&str, bool); 7] = [
    ("docs", cfg!(feature = "docs")),
    ("markdown", cfg!(feature = "markdown")),
    ("manpage", cfg!(feature = "manpage")),
    ("roff", cfg!(feature = "roff")),
    ("cli-help", cfg!(feature = "cli-help")),
    ("validation", cfg!(feature = "validation")),
    (
        "unstable_choices_env",
        cfg!(feature = "unstable_choices_env"),
    ),
];

#[cfg(test)]
mod tests {
    use super::failure::Failure;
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
    /// the extension's `Cargo.toml`, so a feature added there cannot be
    /// missing from `Ferro::UsageLib::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../../ferro_usage_lib/Cargo.toml");
        let table: Vec<&str> = manifest
            .lines()
            .skip_while(|line| line.trim() != "[features]")
            .skip(1)
            .take_while(|line| !line.starts_with('['))
            .filter_map(|line| line.split_once('=').map(|(name, _)| name.trim()))
            .filter(|name| !name.starts_with('#') && !["default", "test-hooks"].contains(name))
            .collect();
        let names: Vec<&str> = super::FEATURES.iter().map(|(name, _)| *name).collect();
        assert_eq!(names, table);
    }

    #[test]
    fn a_panic_raises_the_gems_base_error() {
        let panic = capture::<()>(|| panic!("boom")).unwrap_err();
        let failure = Failure::panicked(&panic);
        assert_eq!(failure.path, "Error");
        assert_eq!(failure.message, "usage panicked: boom");
    }
}
