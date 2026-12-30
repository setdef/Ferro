// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Ruby exceptions that stand for arboard's errors and panics.

use ferro_arboard_core::failure::{class_and_message, panic_message, Failure};
use magnus::{prelude::*, Error, ExceptionClass, RModule, Ruby};

/// `Ferro::Arboard`, which `ferro/arboard` defines before any extension that
/// uses this library loads.
pub(crate) fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Arboard")
}

/// `Ferro::Arboard::Error`, the base class.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}

/// What a function called from Ruby returns to raise `failure`: its
/// exception, or the one that looking its class up raised.
#[must_use]
pub fn raised(ruby: &Ruby, failure: &Failure) -> Error {
    exception(ruby, failure).unwrap_or_else(|lookup| lookup)
}

/// Builds the exception for `failure`, or returns the error that looking
/// up its class raised.
fn exception(ruby: &Ruby, failure: &Failure) -> Result<Error, Error> {
    let base = base_error(ruby)?;
    let (variant, message) = class_and_message(failure);
    let class = match variant {
        Some(name) => base.const_get(name)?,
        None => base,
    };
    Ok(Error::new(class, message))
}

/// The value of work that ran without the GVL, or the Ruby exception for
/// its failure. A panic outside `capture` (none is expected) still raises
/// `Ferro::Arboard::Error` rather than reaching magnus.
pub(crate) fn settle<T>(
    ruby: &Ruby,
    outcome: std::thread::Result<Result<T, Failure>>,
) -> Result<T, Error> {
    outcome
        .unwrap_or_else(|payload| Err(Failure::Panic(panic_message(payload.as_ref()))))
        .map_err(|failure| raised(ruby, &failure))
}
