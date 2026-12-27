// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The Rust of ferro-kdl's native layer that calls nothing in Ruby, which
//! the extension links, and its unit tests build a test binary of their own,
//! which links kdl and no Ruby
//! (`gems/kdl/docs/contributors/design.md`, "The crates").

pub mod de;
pub mod diagnostic;
pub mod document;
pub mod edit;
pub mod entry;
pub mod format_config;
pub mod gvl;
pub mod identifier;
pub mod model;
pub mod node;
pub mod place;
pub mod print;
pub mod se;
pub mod seed;
pub mod span;
pub mod stack;
pub mod std_error;
pub mod value;

#[cfg(test)]
mod error;
#[cfg(test)]
mod node_key;

use std::any::Any;
use std::cell::Cell;
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::panic::{self, AssertUnwindSafe};

/// The features this build has.
///
/// The features of the gem's `[features]` table (`Cargo.toml`), each with
/// whether this extension was built with it, for `Ferro::Kdl::FEATURES`
/// (`docs/contributors/design/cargo-features.md`, "What the design
/// accepts").
///
/// A test checks the names against the table.
pub const FEATURES: [(&str, bool); 2] = [
    ("v1", cfg!(feature = "v1")),
    ("v1-fallback", cfg!(feature = "v1-fallback")),
];

/// A panic inside kdl, with its message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Panic(pub String);

impl Panic {
    /// The message of the `Error` this panic raises, as
    /// "kdl panicked: <message>".
    #[must_use]
    pub fn message(&self) -> String {
        format!("kdl panicked: {}", self.0)
    }
}

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

thread_local! {
    /// Whether a panic on this thread is expected and caught, so the hook
    /// stays silent (`quietly`).
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Catches a panic quietly.
///
/// Runs `operation`, catching a panic without printing it: for the one
/// panic the gem cannot refuse beforehand, std's sort's for a comparison
/// that is not a total order, which it raises as `ArgumentError`
/// (`edit.rs`).
///
/// The hook `init` installs prints every other panic as Rust's default hook
/// would, as ferro-time's does. Every Ferro gem on ferro-std's `std` shares
/// one panic hook, so each gem that installs one wraps the hooks before it,
/// and silences only the panics it expects. It puts back what it found,
/// so a sort called from inside another's comparison leaves the outer one
/// quiet.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    let outer = QUIET.with(|quiet| quiet.replace(true));
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(outer));
    result
}

/// Runs `operation`, a call into Ruby from inside `quietly`, with the hook
/// printing again, then puts back what it found.
///
/// The Ruby code may run anything on this thread, another Fiber's code
/// included, and a panic there is not the one `quietly` expects.
pub fn loudly<T>(operation: impl FnOnce() -> T) -> T {
    let outer = QUIET.with(|quiet| quiet.replace(false));
    let result = operation();
    QUIET.with(|quiet| quiet.set(outer));
    result
}

/// Installs a panic hook that defers to the previous one unless the panic
/// happens inside `quietly`.
pub fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// The hash of `value` by its own `Hash` impl, through std's default
/// hasher, whose keys are fixed so that equal values hash alike. The number
/// has 62 bits, so a Ruby Integer holds it without a Bignum.
pub fn digest<T: Hash>(value: &T) -> i64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    i64::from_ne_bytes((hasher.finish() >> 2).to_ne_bytes())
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

#[cfg(test)]
mod tests {
    use std::cell::Cell;

    use super::{capture, loudly, quietly, Panic, QUIET};

    fn quiet() -> bool {
        QUIET.with(Cell::get)
    }

    /// The hook is quiet only inside `quietly`, which puts back what it
    /// found: a sort inside another's comparison leaves the outer one
    /// quiet, and the hook prints again once the outer one ends.
    #[test]
    fn quietly_puts_back_what_it_found() {
        assert!(!quiet());
        let inside = quietly(|| {
            let nested = quietly(quiet);
            (nested, quiet())
        });
        assert_eq!(inside, Ok((Ok(true), true)));
        assert!(!quiet());
        assert!(quietly::<()>(|| std::panic::resume_unwind(Box::new(()))).is_err());
        assert!(!quiet());
    }

    /// Ruby code that a comparison calls runs with the hook printing, and
    /// the comparison is quiet again once it returns.
    #[test]
    fn loudly_prints_inside_quietly_and_puts_back_what_it_found() {
        let inside = quietly(|| (loudly(quiet), quiet()));
        assert_eq!(inside, Ok((false, true)));
        assert!(!loudly(quiet));
        assert!(!quiet());
    }

    /// `FEATURES` names exactly the features of the `[features]` table in
    /// the extension crate's `Cargo.toml`, so a feature added there cannot be
    /// missing from `Ferro::Kdl::FEATURES`.
    #[test]
    fn features_name_the_cargo_feature_table() {
        let manifest = include_str!("../../ferro_kdl/Cargo.toml");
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

    /// A panic raises the gem's base `Error` with this message, as the
    /// error rule has it (`docs/contributors/design/translation.md`).
    #[test]
    fn a_caught_panic_raises_the_base_error_worded_kdl_panicked() {
        let panic = capture::<()>(|| panic!("boom")).unwrap_err();
        assert_eq!(panic.message(), "kdl panicked: boom");
    }
}
