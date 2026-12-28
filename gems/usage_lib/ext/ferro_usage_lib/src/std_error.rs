// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! std's `Error` trait, as usage-lib 7.6.0 implements it for the four
//! public types the gem binds: `EnumParseError` and `UsageErr`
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

use ferro_usage_lib_core::std_error::held;
pub use ferro_usage_lib_core::std_error::{Answers, Held};
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};

use crate::failure::{fields_from, rebuild};

/// What std's `Error` answers, in Ruby.
pub trait IntoArray {
    /// The Ruby Array `[description, source]`, `source` being `nil`,
    /// `[:miette, text]`, or `[:chained, text]`. An error with no Ruby value
    /// is raised as the gem's base `Error`.
    fn into_value(self, ruby: &Ruby) -> Result<Value, Error>;
}

impl IntoArray for Answers {
    fn into_value(self, ruby: &Ruby) -> Result<Value, Error> {
        let source = match self.source {
            None => ruby.qnil().as_value(),
            Some(Held::Miette(text)) => tagged(ruby, "miette", &text),
            Some(Held::Chained(text)) => tagged(ruby, "chained", &text),
            Some(Held::Other(text)) => {
                return Err(Error::new(
                    crate::base_error(ruby)?,
                    format!("usage-lib answered an error the gem has no Ruby value for: {text}"),
                ))
            }
        };
        Ok(ruby
            .ary_new_from_values(&[ruby.str_new(&self.description).as_value(), source])
            .as_value())
    }
}

fn tagged(ruby: &Ruby, tag: &str, text: &str) -> Value {
    ruby.ary_new_from_values(&[
        ruby.to_symbol(tag).as_value(),
        ruby.str_new(text).as_value(),
    ])
    .as_value()
}

/// `Native.error_std(path, fields)`: the answers of the error the class at
/// `path` and its fields stand for, or `TypeError` when the native layer
/// cannot rebuild it, as for a field of the wrong kind.
fn error_std(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields = fields_from(fields)?;
    let answers = crate::on(ruby, move || {
        rebuild(&path, &fields).map(|error| Answers::of(&*error, held))
    })?;
    answers
        .ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                "the fields stand for no Rust value of usage-lib",
            )
        })?
        .into_value(ruby)
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_std", function!(error_std, 2))
}
