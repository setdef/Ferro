// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

/// What the trait's three methods answer for one value. Each error that
/// `source` and `cause` answer is kept as its `Display` text, since the
/// gem has no Ruby value for one: kdl 6.7.1 answers none.
#[derive(Debug, PartialEq, Eq)]
pub struct Answers {
    pub description: String,
    pub source: Option<String>,
    pub cause: Option<String>,
}

impl Answers {
    /// Calls the three methods on `error`. `description` and `cause` are
    /// deprecated, and bound all the same, as the translation table's row
    /// for std's `Error` has it.
    #[allow(deprecated)]
    pub fn of(error: &dyn StdError) -> Self {
        Self {
            description: error.description().to_owned(),
            source: error.source().map(ToString::to_string),
            cause: error.cause().map(ToString::to_string),
        }
    }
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
