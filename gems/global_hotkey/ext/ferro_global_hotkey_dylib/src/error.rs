// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The conversions, both ways, between global-hotkey's errors and the Ruby
//! exceptions that stand for them, and the exceptions the gem raises.
//!
//! A variant's class builds the crate's message from the field the variant
//! holds, as Rust does, so a field is all that crosses.

use ferro_global_hotkey_core::capture;
use ferro_global_hotkey_core::error::{io_error, os_error, panicked, Failure};
use ferro_magnus_dylib::magnus::{
    prelude::*, Error, Exception, ExceptionClass, RArray, Ruby, TryConvert, Value,
};
use global_hotkey::hotkey::{HotKey, HotKeyParseError};
use global_hotkey::Error as CrateError;

use crate::values::{check, gem, RubyValue};

/// Runs `operation` under `catch_unwind`, raising
/// `Ferro::GlobalHotkey::Error` for a panic.
///
/// # Errors
///
/// `operation`'s exception, or the base `Error` for its panic.
pub fn shielded<T>(ruby: &Ruby, operation: impl FnOnce() -> Result<T, Error>) -> Result<T, Error> {
    capture(operation).unwrap_or_else(|panic| Err(raised(ruby, panicked(&panic))))
}

/// What a function called from Ruby returns to raise `failure`: its
/// exception, or the one that making it raised.
pub fn raised(ruby: &Ruby, failure: impl Into<Failure>) -> Error {
    exception(ruby, failure.into()).map_or_else(|error| error, Error::from)
}

/// The Ruby exception for `failure`.
///
/// # Errors
///
/// An exception raised as Ruby makes the exception.
pub fn exception(ruby: &Ruby, failure: Failure) -> Result<Exception, Error> {
    let made = match failure {
        Failure::Error(error) => error.into_ruby(ruby)?,
        Failure::Parse(error) => error.into_ruby(ruby)?,
        Failure::Fieldless { path, message } => class(ruby, &path)?.funcall("new", (message,))?,
    };
    Exception::try_convert(made)
}

/// `Ferro::GlobalHotkey::Error`.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}

/// The exception class at `path` under `Ferro::GlobalHotkey`.
fn class(ruby: &Ruby, path: &str) -> Result<ExceptionClass, Error> {
    let found = path
        .split("::")
        .try_fold(gem(ruby)?.as_value(), |outer, name| {
            // A class is a Module, whose constants `const_get` reads.
            outer.funcall::<_, _, Value>("const_get", (name, false))
        })?;
    ExceptionClass::try_convert(found)
}

/// Whether `error` is an instance of the class at `path`.
fn is(ruby: &Ruby, error: Value, path: &str) -> Result<bool, Error> {
    Ok(error.is_kind_of(class(ruby, path)?))
}

/// The field of `error`, an instance of a class that holds one.
fn field<T: TryConvert>(error: Value) -> Result<T, Error> {
    error.funcall::<_, _, RArray>("deconstruct", ())?.entry(0)
}

/// `TypeError` for `error`, an instance of the class its variants share and
/// of no variant.
fn no_variant(ruby: &Ruby, error: Value) -> Error {
    match error.funcall::<_, _, Value>("class", ()) {
        Ok(given) => Error::new(
            ruby.exception_type_error(),
            format!("{given} is no variant of global-hotkey's errors"),
        ),
        Err(raised) => raised,
    }
}

/// `Error`, by its variant's class and the field it holds
/// (`src/error.rs:9-25`).
impl RubyValue for CrateError {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, base_error(&ruby)?)?;
        if is(&ruby, value, "Error::OsError")? {
            return Ok(Self::OsError(io_error(value.funcall("io_parts", ())?)));
        }
        if is(&ruby, value, "Error::HotKeyParseError")? {
            return HotKeyParseError::from_ruby(field(value)?).map(Self::HotKeyParseError);
        }
        if is(&ruby, value, "Error::FailedToRegister")? {
            return field(value).map(Self::FailedToRegister);
        }
        if is(&ruby, value, "Error::FailedToUnRegister")? {
            return HotKey::from_ruby(field(value)?).map(Self::FailedToUnRegister);
        }
        if is(&ruby, value, "Error::AlreadyRegistered")? {
            return HotKey::from_ruby(field(value)?).map(Self::AlreadyRegistered);
        }
        if is(&ruby, value, "Error::FailedToWatchMediaKeyEvent")? {
            return Ok(Self::FailedToWatchMediaKeyEvent);
        }
        Err(no_variant(&ruby, value))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let (variant, field) = match self {
            Self::OsError(io) => {
                return class(ruby, "Error::OsError")?.funcall("from_io_parts", os_error(&io));
            }
            Self::HotKeyParseError(error) => ("HotKeyParseError", error.into_ruby(ruby)?),
            Self::FailedToRegister(text) => ("FailedToRegister", ruby.str_new(&text).as_value()),
            Self::FailedToUnRegister(hotkey) => ("FailedToUnRegister", hotkey.into_ruby(ruby)?),
            Self::AlreadyRegistered(hotkey) => ("AlreadyRegistered", hotkey.into_ruby(ruby)?),
            Self::FailedToWatchMediaKeyEvent => {
                return class(ruby, "Error::FailedToWatchMediaKeyEvent")?.funcall("new", ());
            }
            // The enum is `#[non_exhaustive]`, so a variant a later
            // global-hotkey adds is the base class with its text.
            other => return base_error(ruby)?.funcall("new", (other.to_string(),)),
        };
        class(ruby, &format!("Error::{variant}"))?.funcall("new", (field,))
    }
}

/// `hotkey::HotKeyParseError`, by its variant's class and the text it holds
/// (`src/hotkey.rs:38-46`).
impl RubyValue for HotKeyParseError {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, class(&ruby, "Hotkey::HotKeyParseError")?)?;
        if is(&ruby, value, "Hotkey::HotKeyParseError::UnsupportedKey")? {
            return field(value).map(Self::UnsupportedKey);
        }
        if is(&ruby, value, "Hotkey::HotKeyParseError::EmptyToken")? {
            return field(value).map(Self::EmptyToken);
        }
        if is(&ruby, value, "Hotkey::HotKeyParseError::InvalidFormat")? {
            return field(value).map(Self::InvalidFormat);
        }
        Err(no_variant(&ruby, value))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let (variant, text) = match self {
            Self::UnsupportedKey(text) => ("UnsupportedKey", text),
            Self::EmptyToken(text) => ("EmptyToken", text),
            Self::InvalidFormat(text) => ("InvalidFormat", text),
        };
        class(ruby, &format!("Hotkey::HotKeyParseError::{variant}"))?.funcall("new", (text,))
    }
}
