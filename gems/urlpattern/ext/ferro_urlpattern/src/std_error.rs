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
//! outside the crate can name. A test of `Answers`, in
//! `ferro_urlpattern_core`, drives all six.

use super::{magnus, urlpattern};
use ferro_urlpattern_core::std_error::Answers;
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby};

use super::{base_error, guarded};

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
