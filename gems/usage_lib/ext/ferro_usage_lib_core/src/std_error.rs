// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! std's `Error` trait, as usage-lib 7.6.0 implements it.
//!
//! It does for the four public types the gem binds: `EnumParseError` and `UsageErr`
//! (`src/error.rs:5-8`, `:17-18`), and the `miette` module's `MietteError`
//! and `Error` (`src/miette.rs:119`, `:166`).
//!
//! thiserror writes `source` for the first two, from each `#[from]` and each
//! `#[error(transparent)]` field, and neither writes `description` or `cause`,
//! so those are std's defaults. Every type here is an exception class, whose
//! `cause` is Ruby's own, so the native layer answers `description` and
//! `source` alone. `MietteError` keeps all three defaults, and `miette::Error`
//! writes `source` as the boxed error's (`:166-170`). Ruby asks for the three
//! answers at once, and each comes from the crate's value: the one the native
//! layer rebuilds from the fields Ruby holds (`failure::rebuild`), or, for a
//! `KdlError` or a `TeraError`, which hold a value only usage-lib makes, the
//! answers the native layer took when it raised it (`diagnostic::Report`).

use std::error::Error as StdError;

use usage::miette::MietteError;

/// An error that `source` or `cause` answered, as far as the gem has a Ruby
/// value for it.
#[derive(Debug, PartialEq, Eq)]
pub enum Held {
    /// usage's `MietteError`, which Ruby holds as `Miette::MietteError`,
    /// by its message.
    Miette(String),
    /// An error of the chain the gem makes for an exception it wraps
    /// (`miette.rs`), by its message: Ruby's counterpart is that
    /// exception's `cause`.
    Chained(String),
    /// Any other error, by its `Display` text: the gem has no Ruby value
    /// for it.
    Other(String),
}

/// What `description` and `source`, the two methods of std's `Error` that
/// the gem answers from the crate's value, answer.
#[derive(Debug, PartialEq, Eq)]
pub struct Answers {
    pub description: String,
    pub source: Option<Held>,
}

/// `held` for the errors usage makes: `MietteError` is Ruby's
/// `Miette::MietteError`, and any other is `Other`.
pub fn held(error: &(dyn StdError + 'static)) -> Held {
    error.downcast_ref::<MietteError>().map_or_else(
        || Held::Other(error.to_string()),
        |miette| Held::Miette(miette.to_string()),
    )
}

impl Answers {
    /// Calls `description` and `source` on `error`, classing the error
    /// `source` answers with `class`. `description` is deprecated, and
    /// bound all the same, as the translation table's row for std's
    /// `Error` has it.
    #[allow(deprecated)]
    pub fn of(error: &dyn StdError, class: impl Fn(&(dyn StdError + 'static)) -> Held) -> Self {
        Self {
            description: error.description().to_owned(),
            source: error.source().map(class),
        }
    }
}

#[cfg(test)]
mod tests {
    use usage::error::{EnumParseError, UsageErr};
    use usage::miette::{self, MietteError};

    use super::{held, Answers, Held};

    const DEFAULT: &str = "description() is deprecated; use Display";

    fn answers(error: &dyn std::error::Error) -> Answers {
        Answers::of(error, held)
    }

    fn kept_the_defaults(error: &dyn std::error::Error) {
        assert_eq!(
            answers(error),
            Answers {
                description: DEFAULT.to_owned(),
                source: None,
            },
            "{error:?}"
        );
    }

    /// thiserror writes only `source`, so `description` is std's text
    /// (`library/core/src/error.rs`), and for these
    /// errors `source` is `None`: no field is `#[source]` or `#[from]`, or
    /// it is transparent to an error that has none.
    #[test]
    fn errors_without_a_source_answer_the_defaults() {
        kept_the_defaults(&EnumParseError("x".to_owned()));
        kept_the_defaults(&MietteError::new("x"));
        kept_the_defaults(&UsageErr::MissingFlag("x".to_owned()));
        kept_the_defaults(&UsageErr::InvalidSpec("x".to_owned()));
        kept_the_defaults(&UsageErr::Strum(EnumParseError("x".to_owned())));
        kept_the_defaults(&UsageErr::IO(std::io::Error::from_raw_os_error(2)));
        kept_the_defaults(&UsageErr::IO(std::io::Error::other("no code")));
        kept_the_defaults(&UsageErr::FileError(
            std::io::Error::from_raw_os_error(2),
            "spec.usage".into(),
        ));
        kept_the_defaults(&UsageErr::FromUtf8Error(
            String::from_utf8(vec![0xff]).unwrap_err(),
        ));
    }

    /// `TeraError` is `#[error(transparent)]` over an error of tera's that
    /// has no source (`src/error.rs:88-90`), so it keeps the defaults.
    #[cfg(feature = "cli-help")]
    #[test]
    fn a_tera_error_answers_the_defaults() {
        kept_the_defaults(&UsageErr::TeraError(tera::Error::message("failed")));
    }

    /// `Miette(#[from] MietteError)` is a source (`src/error.rs:68`), the
    /// one a `UsageErr` has.
    #[test]
    fn a_miette_variant_answers_its_miette_error_as_its_source() {
        let answers = answers(&UsageErr::Miette(MietteError::new("folded")));
        assert_eq!(answers.description, DEFAULT);
        assert_eq!(answers.source, Some(Held::Miette("folded".to_owned())));
    }

    /// `miette::Error` answers the boxed error's `source`
    /// (`src/miette.rs:166-170`): none for an error without one, and the
    /// `MietteError` of a `UsageErr::Miette`.
    #[test]
    fn a_miette_error_answers_the_source_of_the_error_it_boxes() {
        kept_the_defaults(&miette::Error::msg("x"));
        kept_the_defaults(&miette::Error::from(UsageErr::MissingFlag("x".to_owned())));
        let answers = answers(&miette::Error::from(UsageErr::Miette(MietteError::new(
            "folded",
        ))));
        assert_eq!(answers.description, DEFAULT);
        assert_eq!(answers.source, Some(Held::Miette("folded".to_owned())));
    }

    /// An error that is not usage's `MietteError` is left to Ruby's
    /// refusal, by its text.
    #[test]
    fn another_error_is_held_by_its_text() {
        assert_eq!(
            held(&EnumParseError("x".to_owned())),
            Held::Other("invalid enum value `x`".to_owned())
        );
    }
}
