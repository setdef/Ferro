// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The part of ferro-form_urlencoded's native layer that calls nothing in
//! Ruby: catching `form_urlencoded`'s panics, the `Serializer` operations
//! and the inputs refused before they would panic, and the iterators that own
//! what they borrow (`gems/form_urlencoded/docs/contributors/design.md`,
//! "The crates"). It links no Ruby, so its unit tests build a test binary of
//! their own.

pub mod form;
pub mod iter;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// A panic inside `form_urlencoded`, with its message.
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

/// The message of the `RuntimeError` a panic raises, since the crate has no
/// error type (`docs/contributors/design/translation.md`, the error rule).
#[must_use]
pub fn panicked(panic: &Panic) -> String {
    format!("form_urlencoded panicked: {}", panic.0)
}

#[cfg(test)]
mod tests {
    use super::{capture, panicked, Panic};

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

    #[test]
    fn a_panic_message_names_the_crate() {
        assert_eq!(
            panicked(&Panic("boom".to_owned())),
            "form_urlencoded panicked: boom"
        );
    }
}
