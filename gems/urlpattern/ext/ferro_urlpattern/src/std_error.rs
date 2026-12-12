// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! std's `Error` trait, as urlpattern implements it for `Error`
//! (urlpattern 0.6.0 `src/error.rs:35`).
//!
//! The impl is empty, so the trait's defaults answer: `source` is `None`,
//! `description` is std's text, and `cause` is `source()`. Ruby asks for
//! `description` and `source` at once, and each answer comes from the
//! crate's own value, so a urlpattern release that overrides one changes
//! the gem's answer with it. The impl is one for every variant, so the
//! answer is read from a variant Ruby code can build: `Tokenizer` and
//! `Parser` hold types in the crate's private modules, which no code
//! outside the crate can name. A test below drives all six.

use std::error::Error as StdError;

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby};

use super::{base_error, guarded};

/// What the trait's two methods answer for one value. A `source` that is
/// an error is kept as its `Display` text, since the gem has no Ruby value
/// for one: urlpattern 0.6.0 answers none.
#[derive(Debug, PartialEq, Eq)]
struct Answers {
    description: String,
    source: Option<String>,
}

impl Answers {
    /// Calls the two methods on `error`. `description` is deprecated, and
    /// bound all the same, as the translation table's row for std's
    /// `Error` has it.
    #[allow(deprecated)]
    fn of(error: &dyn StdError) -> Self {
        Self {
            description: error.description().to_owned(),
            source: error.source().map(ToString::to_string),
        }
    }

    /// The message of the base `Error` that stands for a `source` the gem
    /// has no Ruby value for, or `None` where the crate answers none.
    fn unbound_source(&self) -> Option<String> {
        self.source.as_ref().map(|shown| {
            format!("urlpattern's Error answered an error the gem has no Ruby value for: {shown}")
        })
    }
}

/// `Native.error_std`: what std's `Error` answers for urlpattern's
/// `Error`, as the Array `description`, `source`. A `source` that is an
/// error raises the base `Ferro::Urlpattern::Error`.
fn error_std(ruby: &Ruby) -> Result<RArray, Error> {
    let answers = guarded(ruby, || Answers::of(&urlpattern::Error::BaseUrlRequired))?;
    if let Some(message) = answers.unbound_source() {
        return Err(base_error(ruby, message));
    }
    Ok(ary![ruby; ruby.str_new(&answers.description).as_value(), ruby.qnil().as_value()])
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_std", function!(error_std, 0))
}

#[cfg(test)]
mod tests {
    use regex::Regex;
    use urlpattern::{Error, UrlPattern, UrlPatternInit, UrlPatternOptions};

    use super::Answers;

    /// std's default `description` text, at the Rust the gem builds with
    /// (`library/core/src/error.rs`). A Rust that words it otherwise fails
    /// this, and so the gem's Ruby tests.
    const DEFAULT: &str = "description() is deprecated; use Display";

    /// The crate's error for a pathname it refuses.
    fn refused(pathname: &str) -> Error {
        let init = UrlPatternInit {
            pathname: Some(pathname.to_owned()),
            ..Default::default()
        };
        UrlPattern::<Regex>::parse(init, UrlPatternOptions::default())
            .expect_err("the crate should refuse the pattern")
    }

    fn kept_the_defaults(error: &Error) {
        assert_eq!(
            Answers::of(error),
            Answers {
                description: DEFAULT.to_owned(),
                source: None,
            },
            "{error}"
        );
    }

    /// The impl is empty (`src/error.rs:35`), so each of the six variants
    /// answers the trait's defaults, which is why `Native.error_std` reads
    /// one for them all.
    #[test]
    fn every_variant_keeps_the_traits_defaults() {
        kept_the_defaults(&Error::BaseUrlRequired);
        kept_the_defaults(&Error::BaseUrlWithInit);
        kept_the_defaults(&Error::Url(url::ParseError::EmptyHost));
        kept_the_defaults(&Error::RegExp(()));
        kept_the_defaults(&refused("/:"));
        kept_the_defaults(&refused("/:a/:a"));
    }

    #[test]
    fn a_source_has_no_ruby_value_and_is_reported_by_its_text() {
        #[derive(Debug)]
        struct Outer(Error);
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
        let answers = Answers::of(&Outer(Error::BaseUrlRequired));

        assert_eq!(
            answers.unbound_source().as_deref(),
            Some("urlpattern's Error answered an error the gem has no Ruby value for: a relative input without a base URL is not valid")
        );
        assert_eq!(Answers::of(&Error::BaseUrlRequired).unbound_source(), None);
    }
}
