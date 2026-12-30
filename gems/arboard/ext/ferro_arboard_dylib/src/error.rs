// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Ruby exceptions that stand for arboard's errors and panics.

use ferro_arboard_core::failure::{class_and_message, panic_message, Failure};
use magnus::{prelude::*, Error, Exception, ExceptionClass, RModule, Ruby};

use crate::memory;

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
/// exception, or the one that making it raised.
#[must_use]
pub fn raised(ruby: &Ruby, failure: &Failure) -> Error {
    exception(ruby, failure).map_or_else(|lookup| lookup, Error::from)
}

/// The exception for `failure`, or the error that Ruby raised as it looked
/// up the class or made the object.
pub(crate) fn exception(ruby: &Ruby, failure: &Failure) -> Result<Exception, Error> {
    let base = base_error(ruby)?;
    let (variant, message) = class_and_message(failure);
    let class: ExceptionClass = match variant {
        Some(name) => base.const_get(name)?,
        None => base,
    };
    class.new_instance((memory::utf8_str(ruby, &message)?,))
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
