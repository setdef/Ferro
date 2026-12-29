// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! A panic inside global-hotkey, as the Ruby exception the gem raises for
//! it.

use ferro_global_hotkey_core::capture;
use ferro_global_hotkey_core::error::{panicked, Failure};
use ferro_magnus_dylib::magnus::{prelude::*, Error, ExceptionClass, Ruby};

use crate::values::gem;

/// Runs `operation` under `catch_unwind`, raising
/// `Ferro::GlobalHotkey::Error` for a panic.
///
/// # Errors
///
/// `operation`'s exception, or the base `Error` for its panic.
pub fn shielded<T>(ruby: &Ruby, operation: impl FnOnce() -> Result<T, Error>) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(raised(ruby, &panicked(&panic))))
}

/// The base `Ferro::GlobalHotkey::Error` with `failure`'s message, or the
/// exception that looking the class up raised.
pub(crate) fn raised(ruby: &Ruby, failure: &Failure) -> Error {
    match base_error(ruby) {
        Ok(class) => Error::new(class, failure.message.clone()),
        Err(error) => error,
    }
}

/// `Ferro::GlobalHotkey::Error`.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}
