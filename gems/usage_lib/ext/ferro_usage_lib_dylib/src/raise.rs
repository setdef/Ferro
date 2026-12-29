// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Ruby exceptions for usage's errors and for a panic inside it, which
//! only a crate that knows Ruby can make
//! (`gems/usage_lib/docs/contributors/design.md`, "Values in another gem").

use std::sync::Arc;

use ferro_usage_lib_core::failure::{
    classify_miette, classify_shared, enum_parse_error, miette_error, Failure,
};
use ferro_usage_lib_core::{capture, stack, Panic};
use magnus::{prelude::*, Error, Exception, ExceptionClass, RModule, Ruby, TryConvert, Value};
use usage::error::{EnumParseError, UsageErr};
use usage::miette::{self, MietteError};

use crate::failure::Tagged;

/// `Ferro::UsageLib`, which `ferro/usage_lib` defines before any extension
/// that uses this library loads.
///
/// # Errors
///
/// An exception raised as Ruby looks the module up.
pub fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("UsageLib")
}

/// Runs `work` under `catch_unwind`, raising the gem's base `Error`,
/// `usage panicked: ...`, for a panic: for a call that usage cannot fail.
///
/// # Errors
///
/// `Ferro::UsageLib::Error` for a panic in `work`.
pub fn on<T>(ruby: &Ruby, work: impl FnOnce() -> T) -> Result<T, Error> {
    capture(work).map_err(|panic| panic_error(ruby, &panic))
}

/// Runs `work`, which recurses once for each of `levels` levels, as
/// `stack::over` does, raising the gem's base `Error`, `usage panicked: ...`,
/// for a panic. The work touches no Ruby API.
///
/// # Errors
///
/// `Ferro::UsageLib::Error` for a panic in `work`.
pub fn over<T: Send>(
    ruby: &Ruby,
    levels: usize,
    work: impl FnOnce() -> T + Send,
) -> Result<T, Error> {
    stack::over(levels, work).map_err(|panic| panic_error(ruby, &panic))
}

/// The gem's base `Error` for a caught panic, `usage panicked: ...`.
#[must_use]
pub fn panic_error(ruby: &Ruby, panic: &Panic) -> Error {
    let failure = Failure::panicked(panic);
    match base_error(ruby) {
        Ok(class) => Error::new(class, failure.message),
        Err(error) => error,
    }
}

/// `Ferro::UsageLib::Error`, the class a caught panic raises.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}

/// An error that Ruby raises as an exception of ferro-usage_lib's.
pub trait Raise: Sized {
    /// What the error is in Ruby (`ferro_usage_lib_core`'s `failure.rs`).
    fn failure(self) -> Failure;

    /// The exception, which a function Ruby called returns to raise it, or
    /// the one that making it raised.
    fn into_error(self, ruby: &Ruby) -> Error {
        exception(ruby, &self.failure())
            .and_then(Exception::try_convert)
            .map_or_else(|raised| raised, Error::from)
    }
}

/// The exception `failure` stands for, as ferro-usage_lib's Ruby makes it.
///
/// # Errors
///
/// An exception raised as Ruby makes this one.
pub fn exception(ruby: &Ruby, failure: &Failure) -> Result<Value, Error> {
    let parts = failure.to_ruby(ruby)?;
    // `[:error, path, message, debug, fields]`, without its tag.
    parts.shift::<Value>()?;
    gem(ruby)?
        .const_get::<_, RModule>("Arguments")?
        .funcall("failure", (parts,))
}

impl Raise for Panic {
    fn failure(self) -> Failure {
        Failure::panicked(&self)
    }
}

impl Raise for Failure {
    fn failure(self) -> Failure {
        self
    }
}

impl Raise for Arc<UsageErr> {
    fn failure(self) -> Failure {
        classify_shared(&self)
    }
}

impl Raise for UsageErr {
    fn failure(self) -> Failure {
        Arc::new(self).failure()
    }
}

impl Raise for EnumParseError {
    fn failure(self) -> Failure {
        enum_parse_error(&self)
    }
}

impl Raise for MietteError {
    fn failure(self) -> Failure {
        miette_error(&self)
    }
}

/// Raises the `Miette::Error` that a parse of ferro-usage_lib's raises for
/// the same fault.
impl Raise for miette::Error {
    fn failure(self) -> Failure {
        classify_miette(&self)
    }
}
