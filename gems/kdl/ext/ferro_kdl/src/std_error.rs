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

use crate::Raise;
use crate::{base_error, capture, Panic};
use ferro_kdl_core::std_error::Answers;
use ferro_kdl_dylib::parts::{diagnostic_of, error_of, Fields};
use kdl::{de, se};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use std::error::Error as StdError;

/// The answers for `error`, a panic raised as the gem's base `Error`.
fn answers(ruby: &Ruby, error: &dyn StdError) -> Result<Value, Error> {
    let answered = capture(|| Answers::of(error)).map_err(|panic: Panic| panic.into_error(ruby))?;
    into_value(&answered, ruby)
}

/// The answers for the `KdlError` the text and the diagnostics' fields
/// stand for.
fn kdl_error(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    answers(ruby, &error_of(ruby, input, diagnostics)?)
}

/// The answers for the `KdlDiagnostic` the fields stand for.
fn kdl_diagnostic(ruby: &Ruby, fields: Fields) -> Result<Value, Error> {
    answers(ruby, &diagnostic_of(ruby, fields)?)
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

/// The Ruby Array `description`, `source`, `cause`. An answer that is
/// an error is raised as the gem's base `Error`, since no Ruby value
/// stands for it.
fn into_value(answered: &Answers, ruby: &Ruby) -> Result<Value, Error> {
    for (name, answer) in [("source", &answered.source), ("cause", &answered.cause)] {
        if let Some(shown) = answer {
            return Err(Error::new(
                base_error(ruby)?,
                format!("kdl's {name} answered an error the gem has no Ruby value for: {shown}"),
            ));
        }
    }
    Ok(ruby
        .ary_new_from_values(&[
            ruby.str_new(&answered.description).as_value(),
            ruby.qnil().as_value(),
            ruby.qnil().as_value(),
        ])
        .as_value())
}
