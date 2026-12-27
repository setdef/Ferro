// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The part of ferro-url's native layer that calls nothing in Ruby: catching
//! url's panics, the lock a `Url` sits behind and the changes it guards, the
//! inputs refused before url or `form_urlencoded` would panic on them, the
//! iterators that own what they borrow, the wait for a lookup, and the names
//! of url's variants (`gems/url/docs/contributors/design.md`, "The crates").
//! It links no Ruby, so its unit tests build a test binary of their own.

pub mod form;
pub mod gvl;
pub mod iter;
pub mod native_url;
pub mod values;

use std::any::Any;
use std::fmt::{Debug, Display};
use std::hash::{DefaultHasher, Hash, Hasher};
use std::panic::{self, AssertUnwindSafe};

/// A panic inside url, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// What url's `to_u32(..).unwrap()` panics with for a URL of 4 GiB or more.
///
/// It is std's text for `unwrap` on an `Err`, with the `Debug` of url's
/// `ParseError::Overflow` (url 2.5.9 `src/parser.rs:1751-1757`;
/// `src/lib.rs:1610`, `:1646`, and the rest).
pub const OVERFLOW: &str = "called `Result::unwrap()` on an `Err` value: Overflow";

impl Panic {
    /// The panic url's `to_u32(..).unwrap()` raises for a URL of 4 GiB or
    /// more, for a change the gem finds has left one that long
    /// (`native_url.rs`, `change_or_restore`).
    #[must_use]
    pub fn overflow() -> Self {
        Self(OVERFLOW.to_owned())
    }

    /// url's `ParseError` that this panic stands for, known by its whole
    /// message: `Overflow`, for a change whose result is 4 GiB or more,
    /// which no check before the call can foresee
    /// (`gems/url/docs/contributors/design.md`, "Inputs url panics on").
    #[must_use]
    pub fn parse_error(&self) -> Option<url::ParseError> {
        (self.0 == OVERFLOW).then_some(url::ParseError::Overflow)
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

/// `value`'s `Debug` text, formatted under `catch_unwind`.
///
/// # Errors
///
/// The panic `Debug` raised.
pub fn debug_text<T: Debug + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| format!("{value:?}"))
}

/// `value`'s `Display` text, formatted under `catch_unwind`.
///
/// # Errors
///
/// The panic `Display` raised.
pub fn display_text<T: Display + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| value.to_string())
}

/// A copy of `value`, as its `Clone` makes one, under `catch_unwind`.
///
/// # Errors
///
/// The panic `Clone` raised.
pub fn cloned<T: Clone>(value: &T) -> Result<T, Panic> {
    capture(|| value.clone())
}

/// Whether `left` and `right` are equal by their `PartialEq`, under
/// `catch_unwind`.
///
/// # Errors
///
/// The panic `PartialEq` raised.
pub fn equal<T: PartialEq + ?Sized>(left: &T, right: &T) -> Result<bool, Panic> {
    capture(|| left == right)
}

/// `value`'s `Hash`, through std's default hasher, whose keys are fixed so
/// that equal values hash alike, under `catch_unwind`.
///
/// # Errors
///
/// The panic `Hash` raised.
pub fn hashed<T: Hash + ?Sized>(value: &T) -> Result<u64, Panic> {
    capture(|| {
        let mut hasher = DefaultHasher::new();
        value.hash(&mut hasher);
        hasher.finish()
    })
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

/// The message of the `Error` a panic raises
/// (`docs/contributors/design/translation.md`, the error rule).
#[must_use]
pub fn panicked(panic: &Panic) -> String {
    format!("url panicked: {}", panic.0)
}

/// The message of the `Error` a `Result<_, ()>` raises
/// (`docs/contributors/design/translation.md`, the `Result<T, ()>` row):
/// `url::Url::set_port returned Err(())`.
#[must_use]
pub fn unit_error(function: &str) -> String {
    format!("{function} returned Err(())")
}

/// A failure from work done under a `Url`'s lock, in Rust values only, so
/// the Ruby exception is built after the lock is released.
#[derive(Debug, PartialEq, Eq)]
pub enum Failure {
    /// url's `ParseError`.
    Parse(url::ParseError),
    /// url's `Err(())`, from the function named.
    Unit(&'static str),
    /// `Ferro::Url::Error` with this message.
    Message(String),
    /// A panic inside url.
    Panic(Panic),
}

#[cfg(test)]
mod tests {
    use super::{
        capture, cloned, debug_text, display_text, equal, hashed, panicked, unit_error, Panic,
    };
    use std::fmt::{self, Debug, Display, Formatter};
    use std::hash::{Hash, Hasher};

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

    /// A value whose `Debug`, `Display`, `Clone`, `PartialEq`, and `Hash`
    /// panic, in place of a url type that does: none of url's does for any
    /// value, so no real one can drive the wrappers.
    struct Panics;

    impl Debug for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("debug")
        }
    }

    impl Display for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("display")
        }
    }

    impl Clone for Panics {
        fn clone(&self) -> Self {
            panic!("clone")
        }
    }

    impl PartialEq for Panics {
        fn eq(&self, _: &Self) -> bool {
            panic!("eq")
        }
    }

    impl Hash for Panics {
        fn hash<H: Hasher>(&self, _: &mut H) {
            panic!("hash")
        }
    }

    #[test]
    fn the_wrappers_return_a_panic_in_the_impl_rather_than_unwind() {
        assert_eq!(debug_text(&Panics), Err(Panic("debug".to_owned())));
        assert_eq!(display_text(&Panics), Err(Panic("display".to_owned())));
        assert_eq!(cloned(&Panics).err(), Some(Panic("clone".to_owned())));
        assert_eq!(equal(&Panics, &Panics), Err(Panic("eq".to_owned())));
        assert_eq!(hashed(&Panics), Err(Panic("hash".to_owned())));
    }

    #[test]
    fn the_wrappers_answer_what_the_impl_answers() {
        let error = url::ParseError::EmptyHost;
        assert_eq!(debug_text(&error), Ok("EmptyHost".to_owned()));
        assert_eq!(display_text(&error), Ok("empty host".to_owned()));
        let opaque = url::Origin::new_opaque();
        assert_eq!(cloned(&opaque), Ok(opaque.clone()));
        assert_eq!(equal(&opaque, &opaque.clone()), Ok(true));
        assert_eq!(equal(&opaque, &url::Origin::new_opaque()), Ok(false));
        assert_eq!(hashed(&opaque), hashed(&opaque.clone()));
    }

    #[test]
    fn only_urls_overflow_panic_stands_for_a_parse_error() {
        let text = "called `Result::unwrap()` on an `Err` value: Overflow";
        let overflow = Panic(text.to_owned());
        assert_eq!(overflow.parse_error(), Some(url::ParseError::Overflow));
        assert_eq!(Panic("boom".to_owned()).parse_error(), None);
        assert_eq!(Panic(format!("{text}!")).parse_error(), None);
        assert_eq!(
            Panic(text.replace("Overflow", "EmptyHost")).parse_error(),
            None
        );
    }

    #[test]
    fn messages_read_as_urls() {
        assert_eq!(panicked(&Panic("boom".to_owned())), "url panicked: boom");
        assert_eq!(
            unit_error("url::Url::set_port"),
            "url::Url::set_port returned Err(())"
        );
    }
}
