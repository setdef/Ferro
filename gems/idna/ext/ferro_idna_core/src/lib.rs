// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The part of ferro-idna's native layer that calls nothing in Ruby: it
//! catches idna's panics, refuses the inputs idna would panic on, and names
//! idna's outcomes, for the extension to turn into Ruby values and
//! exceptions (`gems/idna/docs/contributors/design.md`, "The crates").

pub mod deprecated;
pub mod uts46;

use std::any::Any;
use std::cell::Cell;
use std::fmt::Debug;
use std::panic::{self, AssertUnwindSafe};

/// A panic inside idna, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic `operation` made, if it made one.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(&payload))
}

thread_local! {
    /// Whether a sink has failed a write of idna's on this thread since
    /// `quietly` began, so the panic idna may make of it is expected and
    /// caught, and the hook stays silent.
    static QUIET: Cell<bool> = const { Cell::new(false) };
}

/// Keeps the hook silent until `quietly` returns.
///
/// A sink calls it as it fails a write, and runs no Ruby code after it, so nothing else on this
/// thread can panic before idna returns but idna, with
/// `uts46::FAILED_PUNYCODE_WRITE`.
pub fn hush() {
    QUIET.with(|quiet| quiet.set(true));
}

/// Runs `operation`, catching a panic, which the hook `install_quiet_hook`
/// installs hands to the hook before it unless `hush` came first.
///
/// # Errors
///
/// The panic `operation` made, if it made one.
pub fn quietly<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    let result = capture(operation);
    QUIET.with(|quiet| quiet.set(false));
    result
}

/// Installs a panic hook that defers to the previous one unless `hush`
/// came first in a call `quietly` runs.
pub fn install_quiet_hook() {
    let previous = panic::take_hook();
    panic::set_hook(Box::new(move |info| {
        if !QUIET.with(Cell::get) {
            previous(info);
        }
    }));
}

/// `value`'s `Debug` text, formatted under `catch_unwind`.
///
/// # Errors
///
/// The panic `value`'s `Debug` made, if it made one.
pub fn debug_text<T: Debug + ?Sized>(value: &T) -> Result<String, Panic> {
    capture(|| format!("{value:?}"))
}

/// Whether `left` and `right` are equal by their `PartialEq`, under
/// `catch_unwind`.
///
/// # Errors
///
/// The panic their `PartialEq` made, if it made one.
pub fn equal<T: PartialEq + ?Sized>(left: &T, right: &T) -> Result<bool, Panic> {
    capture(|| left == right)
}

/// The value `T`'s `Default` makes, under `catch_unwind`.
///
/// # Errors
///
/// The panic `T`'s `Default` made, if it made one.
pub fn defaulted<T: Default>() -> Result<T, Panic> {
    capture(T::default)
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
    format!("idna panicked: {}", panic.0)
}

/// The class a caught panic raises, under `Ferro::Idna`: the gem's base
/// `Error`, never the crate's `Errors`, which idna's own results raise
/// (`docs/contributors/design/translation.md`, the error rule).
pub const PANIC_CLASS: &str = "Error";

/// The class path and message of the exception a caught panic raises.
#[must_use]
pub fn panic_exception(panic: &Panic) -> (&'static str, String) {
    (PANIC_CLASS, panicked(panic))
}

/// `Errors`' `Debug` text (`src/lib.rs:64`), formatted by Rust so Ruby's
/// `Errors#debug` cannot drift from it.
///
/// # Errors
///
/// The panic `Errors`' `Default` or `Debug` made, if one made one.
pub fn errors_debug_text() -> Result<String, Panic> {
    debug_text(&defaulted::<idna::Errors>()?)
}

/// What the three methods of std's `Error` answer for `error`.
///
/// Each error is its `Display` text. `description` and `cause` are deprecated, and
/// bound all the same, as the translation table's row for std's `Error`
/// has it.
#[allow(deprecated)]
#[must_use]
pub fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

#[cfg(test)]
mod tests {
    use super::{
        capture, debug_text, defaulted, equal, errors_debug_text, hush, panic_exception, panicked,
        quietly, std_answers, Panic, QUIET,
    };
    use std::cell::Cell;
    use std::fmt::{self, Debug, Formatter};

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

    /// A value whose `Debug`, `PartialEq`, and `Default` panic, in place of
    /// an idna type that does: none of idna's does for any value, so no
    /// real one can drive the wrappers.
    struct Panics;

    impl Debug for Panics {
        fn fmt(&self, _: &mut Formatter<'_>) -> fmt::Result {
            panic!("debug")
        }
    }

    impl PartialEq for Panics {
        fn eq(&self, _: &Self) -> bool {
            panic!("eq")
        }
    }

    impl Default for Panics {
        fn default() -> Self {
            panic!("default")
        }
    }

    #[test]
    fn the_wrappers_return_a_panic_in_the_impl_rather_than_unwind() {
        assert_eq!(debug_text(&Panics), Err(Panic("debug".to_owned())));
        assert_eq!(equal(&Panics, &Panics), Err(Panic("eq".to_owned())));
        assert_eq!(
            defaulted::<Panics>().err(),
            Some(Panic("default".to_owned()))
        );
    }

    /// idna's two impls of std's `Error` for `Errors` are empty
    /// (`src/lib.rs:75`, `:78`), so it answers the trait's defaults: std's
    /// `description` text, and no source or cause.
    #[test]
    fn errors_answers_the_defaults_of_stds_error() {
        assert_eq!(
            std_answers(&idna::Errors::default()),
            (
                "description() is deprecated; use Display".to_owned(),
                None,
                None
            )
        );
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer(idna::Errors);
        impl fmt::Display for Outer {
            fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&self.0)
            }
        }
        let (_, source, cause) = std_answers(&Outer(idna::Errors::default()));
        assert_eq!(source.as_deref(), Some("Errors"));
        assert_eq!(cause, source);
    }

    #[test]
    fn the_wrappers_answer_what_the_impl_answers() {
        use idna::uts46::{AsciiDenyList, ProcessingError};
        assert_eq!(
            debug_text(&ProcessingError::ValidityError),
            Ok("ValidityError".to_owned())
        );
        assert_eq!(equal(&AsciiDenyList::URL, &AsciiDenyList::URL), Ok(true));
        assert_eq!(equal(&AsciiDenyList::URL, &AsciiDenyList::STD3), Ok(false));
        assert_eq!(
            defaulted::<idna::Errors>().map(|errors| format!("{errors}")),
            Ok("Errors".to_owned())
        );
    }

    #[test]
    fn a_panic_raises_the_gems_base_error_not_the_crates() {
        let str_panic = capture::<()>(|| panic!("boom")).unwrap_err();
        assert_eq!(
            panic_exception(&str_panic),
            ("Error", "idna panicked: boom".to_owned())
        );
        let string_panic = capture::<()>(|| {
            panic!(
                "{} {}",
                std::hint::black_box("bad"),
                std::hint::black_box(7)
            )
        })
        .unwrap_err();
        assert_eq!(
            panic_exception(&string_panic),
            ("Error", "idna panicked: bad 7".to_owned())
        );
    }

    /// A panic nobody foresaw, later on the same thread, must print: the
    /// flag `hush` sets stays down once `quietly` returns, whether its
    /// operation panicked or not.
    #[test]
    fn quietly_lowers_the_flag_hush_raised() {
        assert_eq!(
            quietly(|| {
                hush();
                panic!("quiet")
            }),
            Err::<(), _>(Panic("quiet".to_owned()))
        );
        assert!(!QUIET.with(Cell::get));

        assert_eq!(quietly(hush), Ok(()));
        assert!(!QUIET.with(Cell::get));
    }

    #[test]
    fn a_panic_reads_as_idnas() {
        assert_eq!(panicked(&Panic("boom".to_owned())), "idna panicked: boom");
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Display text of idna 1.1.0's Errors
    //   (src/lib.rs:63-84), which Ruby's Errors copies

    #[test]
    fn errors_displays_its_debug_text() {
        assert_eq!(idna::Errors::default().to_string(), "Errors");
    }

    #[test]
    fn errors_debug_is_idnas_debug_text() {
        assert_eq!(errors_debug_text(), Ok("Errors".to_owned()));
        assert_eq!(
            errors_debug_text(),
            Ok(format!("{:?}", idna::Errors::default()))
        );
    }

    // SPDX-SnippetEnd
}
