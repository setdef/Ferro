// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The native layer's Rust that calls nothing in Ruby: catching a panic,
//! the failures and parts that cross to Ruby, the values that must not drop
//! in the garbage collector, and the waits
//! (`gems/global_hotkey/docs/contributors/design.md`, "The crates"). Each
//! module's file of the same name in `ext/ferro_global_hotkey` holds the
//! half that handles Ruby's values.

#[cfg(target_os = "macos")]
pub mod carbon;
pub mod error;
pub mod events;
pub mod gvl;
pub mod hotkey;
pub mod manager;
pub mod owned;
#[cfg(not(any(windows, target_os = "macos")))]
pub mod wait_thread;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use crate::error::Failure;

/// A panic inside global-hotkey, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic, when `operation` panics.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

/// Runs `operation` under `catch_unwind`, turning a panic into the base
/// `Error`.
///
/// # Errors
///
/// `operation`'s failure, or the base `Error` for its panic.
pub fn guarded<T>(operation: impl FnOnce() -> Result<T, Failure>) -> Result<T, Failure> {
    capture(operation).unwrap_or_else(|panic| Err(error::panicked(&panic)))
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
    use super::{capture, guarded, Panic};
    use crate::error::Failure;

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

    #[test]
    fn guarded_turns_a_panic_into_the_base_error() {
        assert!(matches!(guarded(|| Ok(7)), Ok(7)));
        let texts = [
            guarded::<()>(|| Err(Failure::new("Error::Named", "no"))),
            guarded::<()>(|| panic!("boom")),
        ]
        .map(|result| format!("{result:?}"));
        assert_eq!(
            texts,
            [
                "Err(Fieldless { path: \"Error::Named\", message: \"no\" })",
                "Err(Fieldless { path: \"Error\", message: \"global-hotkey panicked: boom\" })",
            ]
        );
    }
}
