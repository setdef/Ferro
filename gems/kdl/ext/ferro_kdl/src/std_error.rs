// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! std's `Error` trait, as kdl implements it for `KdlError`
//! (kdl 6.7.1 `src/error.rs:50`), `KdlDiagnostic` (`:97`), `de::Error`
//! (`src/de.rs:285`), and `se::Error` (`src/se.rs:54`).
//!
//! Each impl is empty, so the trait's defaults answer: `source` is `None`,
//! `description` is std's text, and `cause` is `source()`. Ruby asks for all
//! three at once, and each answer comes from the crate's value, so a kdl
//! release that overrides one changes the gem's answer with it. Ruby
//! builds the value from the fields it holds, as `error.rs` builds one for
//! `Debug`, and a `de::Error` or `se::Error`, whose fields no Ruby value
//! carries and no answer reads, from the message
//! (`gems/kdl/docs/contributors/design.md`,
//! "How the halves divide the work").

use std::error::Error as StdError;

use kdl::{de, se};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

use crate::error::{self, Fields};
use crate::{base_error, capture, Panic};

/// What the trait's three methods answer for one value. Each error that
/// `source` and `cause` answer is kept as its `Display` text, since the
/// gem has no Ruby value for one: kdl 6.7.1 answers none.
#[derive(Debug, PartialEq, Eq)]
struct Answers {
    description: String,
    source: Option<String>,
    cause: Option<String>,
}

impl Answers {
    /// Calls the three methods on `error`. `description` and `cause` are
    /// deprecated, and bound all the same, as the translation table's row
    /// for std's `Error` has it.
    #[allow(deprecated)]
    fn of(error: &dyn StdError) -> Self {
        Self {
            description: error.description().to_owned(),
            source: error.source().map(ToString::to_string),
            cause: error.cause().map(ToString::to_string),
        }
    }

    /// The Ruby Array `description`, `source`, `cause`. An answer that is
    /// an error is raised as the gem's base `Error`, since no Ruby value
    /// stands for it.
    fn into_value(self, ruby: &Ruby) -> Result<Value, Error> {
        for (name, answer) in [("source", &self.source), ("cause", &self.cause)] {
            if let Some(shown) = answer {
                return Err(Error::new(
                    base_error(ruby)?,
                    format!(
                        "kdl's {name} answered an error the gem has no Ruby value for: {shown}"
                    ),
                ));
            }
        }
        Ok(ruby
            .ary_new_from_values(&[
                ruby.str_new(&self.description).as_value(),
                ruby.qnil().as_value(),
                ruby.qnil().as_value(),
            ])
            .as_value())
    }
}

/// The answers for `error`, a panic raised as the gem's base `Error`.
fn answers(ruby: &Ruby, error: &dyn StdError) -> Result<Value, Error> {
    capture(|| Answers::of(error))
        .map_err(|panic: Panic| panic.into_error(ruby))?
        .into_value(ruby)
}

/// The answers for the `KdlError` the text and the diagnostics' fields
/// stand for.
fn kdl_error(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    answers(ruby, &error::kdl_error(ruby, input, diagnostics)?)
}

/// The answers for the `KdlDiagnostic` the fields stand for.
fn kdl_diagnostic(ruby: &Ruby, fields: Fields) -> Result<Value, Error> {
    answers(ruby, &error::diagnostic(ruby, fields)?)
}

/// The answers for serde's `custom` error in kdl's `de::Error`.
fn de_error(ruby: &Ruby, message: String) -> Result<Value, Error> {
    answers(ruby, &<de::Error as serde::de::Error>::custom(message))
}

/// The answers for serde's `custom` error in kdl's `se::Error`.
fn se_error(ruby: &Ruby, message: String) -> Result<Value, Error> {
    answers(ruby, &<se::Error as serde::ser::Error>::custom(message))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("kdl_error_std", function!(kdl_error, 2))?;
    native.define_singleton_method("kdl_diagnostic_std", function!(kdl_diagnostic, 1))?;
    native.define_singleton_method("de_error_std", function!(de_error, 1))?;
    native.define_singleton_method("se_error_std", function!(se_error, 1))
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use kdl::{de, se, KdlDiagnostic, KdlError};
    use miette::{Severity, SourceSpan};

    use super::Answers;

    /// std's default `description` text, at the Rust the gem builds with
    /// (`library/core/src/error.rs`). A Rust that words it otherwise fails
    /// this, and so the gem's Ruby tests.
    const DEFAULT: &str = "description() is deprecated; use Display";

    fn kept_the_defaults(answers: &Answers) {
        assert_eq!(
            answers,
            &Answers {
                description: DEFAULT.to_owned(),
                source: None,
                cause: None,
            }
        );
    }

    /// kdl's four impls are empty (`src/error.rs:50`, `:97`, `src/de.rs:285`,
    /// `src/se.rs:54`), so each answers the trait's defaults.
    #[test]
    fn the_four_impls_keep_the_traits_defaults() {
        let diagnostic = KdlDiagnostic {
            input: Arc::new("foo 1.".to_owned()),
            span: SourceSpan::new(4.into(), 2),
            message: Some("not float".to_owned()),
            label: None,
            help: None,
            severity: Severity::Error,
        };
        kept_the_defaults(&Answers::of(&diagnostic));
        kept_the_defaults(&Answers::of(&KdlError {
            input: Arc::new("foo 1.".to_owned()),
            diagnostics: vec![diagnostic],
        }));
        kept_the_defaults(&Answers::of(&<de::Error as serde::de::Error>::custom("x")));
        kept_the_defaults(&Answers::of(&<se::Error as serde::ser::Error>::custom("x")));
    }

    /// `cause` follows `source` (`library/core/src/error.rs`): an error
    /// that holds another answers it for both, so `Answers` keeps what
    /// each answered.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer(KdlError);
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&self.0)
            }
        }
        let answers = Answers::of(&Outer(KdlError {
            input: Arc::new(String::new()),
            diagnostics: vec![],
        }));
        assert_eq!(
            answers.source.as_deref(),
            Some("Failed to parse KDL document")
        );
        assert_eq!(answers.cause, answers.source);
    }
}
