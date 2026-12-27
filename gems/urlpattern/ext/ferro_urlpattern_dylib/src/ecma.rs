// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Ruby `Quirks::EcmaRegexp`.

use std::sync::Arc;

use ferro_magnus_dylib::magnus;
use urlpattern::quirks::EcmaRegexp;
use urlpattern::regexp::RegExp;
use urlpattern::RegexSyntax;

/// A `quirks::EcmaRegexp`, the Ruby `Quirks::EcmaRegexp`.
///
/// The crate's type keeps its fields private and has no `Clone` (`src/quirks.rs:178`), so a
/// component Ruby holds and the pattern compiled with it share one value
/// through an `Arc`, as a Rust caller's `UrlPattern<EcmaRegexp>` and a
/// borrow of one of its fields do. No method of the crate's changes one, so
/// the sharing is not observable.
#[magnus::wrap(
    class = "Ferro::Urlpattern::Quirks::EcmaRegexp",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Clone)]
pub struct Ecma(Arc<EcmaRegexp>);

/// Each method answers what `EcmaRegexp`'s own answers
/// (`src/quirks.rs:180-205`), so a pattern compiled with `Ecma` is one
/// compiled with `EcmaRegexp`.
impl RegExp for Ecma {
    fn syntax() -> RegexSyntax {
        EcmaRegexp::syntax()
    }

    fn parse(pattern: &str, flags: &str, force_eval: bool) -> Result<Self, ()> {
        EcmaRegexp::parse(pattern, flags, force_eval).map(|regexp| Self(Arc::new(regexp)))
    }

    fn matches<'a>(&self, text: &'a str) -> Option<Vec<Option<&'a str>>> {
        self.0.matches(text)
    }

    fn pattern_string(&self) -> &str {
        self.0.pattern_string()
    }
}
