// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The failures the native layer hands Ruby as tagged arrays, and the
//! `Debug` and `Display` texts of each error type, rebuilt from its field.
//!
//! A function that can fail returns `[:ok, value]` or
//! `[:error, path, message, field]`, and the Ruby side raises the class at
//! `path` under `Ferro::GlobalHotkey`. Building the exception in Ruby keeps
//! its constructor, its field, and its docs in one place.
//! `ferro_global_hotkey_core` makes the failures from the crates' errors.

use ferro_global_hotkey_core::error::{
    base_error, io_error, parse_error, std_answers, unit_debug, unit_error, Failure, Field,
    OsError, ParseParts, Rebuilt,
};
use ferro_global_hotkey_dylib::global_hotkey::hotkey::HotKeyParseError;
use magnus::{Error, IntoValue, RArray, RString, Ruby, TryConvert, Value};

use crate::hotkey::{hotkey, Parts};
use ferro_global_hotkey_dylib::error::shielded;

/// `[:ok, value]`.
pub fn ok(ruby: &Ruby, value: impl IntoValue) -> RArray {
    let tag: Value = ruby.to_symbol("ok").into_value_with(ruby);
    ruby.ary_new_from_values(&[tag, value.into_value_with(ruby)])
}

/// The field as Ruby reads it: `nil`, `[:text, string]`,
/// `[:hotkey, parts]`, `[:os, code, text]`, or `[:parse, path, text]`.
fn field_value(ruby: &Ruby, field: Field) -> Value {
    let tag = |name: &str| ruby.to_symbol(name).into_value_with(ruby);
    let tagged = |values: &[Value]| ruby.ary_new_from_values(values).into_value_with(ruby);
    match field {
        Field::None => ruby.qnil().into_value_with(ruby),
        Field::Text(text) => tagged(&[tag("text"), text.into_value_with(ruby)]),
        Field::HotKey(parts) => tagged(&[tag("hotkey"), parts.into_value_with(ruby)]),
        Field::Os((code, text)) => tagged(&[
            tag("os"),
            code.into_value_with(ruby),
            text.into_value_with(ruby),
        ]),
        Field::Parse((path, text)) => tagged(&[
            tag("parse"),
            path.into_value_with(ruby),
            text.into_value_with(ruby),
        ]),
    }
}

/// `[:error, path, message, field]`, `field` being what `field_value`
/// makes of the value the variant carries.
pub fn error(ruby: &Ruby, failure: Failure) -> RArray {
    let values: [Value; 4] = [
        ruby.to_symbol("error").into_value_with(ruby),
        failure.path.into_value_with(ruby),
        failure.message.into_value_with(ruby),
        field_value(ruby, failure.field),
    ];
    ruby.ary_new_from_values(&values)
}

/// `[:ok, value]` or `[:error, ...]` for `result`.
pub fn settle<T: IntoValue>(ruby: &Ruby, result: Result<T, Failure>) -> RArray {
    match result {
        Ok(value) => ok(ruby, value),
        Err(failure) => error(ruby, failure),
    }
}

/// The global-hotkey value the error class at `path` under
/// `Ferro::GlobalHotkey` stands for, rebuilt from `value`, the field its
/// variant carries (`nil` for a unit variant), or `None` for a path that
/// names no variant of `Error` (`src/error.rs:10-25`) or
/// `hotkey::HotKeyParseError` (`src/hotkey.rs:38-46`). magnus raises
/// `TypeError` for a field of the wrong type, `nil` included.
fn rebuild(ruby: &Ruby, path: &str, value: Value) -> Result<Option<Rebuilt>, Error> {
    use ferro_global_hotkey_dylib::global_hotkey::Error as E;
    use HotKeyParseError as P;
    let text = || String::try_convert(value);
    let rebuilt = || {
        hotkey(Parts::try_convert(value)?)
            .map_err(|failure| Error::new(ruby.exception_type_error(), failure.message))
    };
    let error = |error: E| -> Result<Option<Rebuilt>, Error> { Ok(Some(Box::new(error))) };
    let parse = |error: P| -> Result<Option<Rebuilt>, Error> { Ok(Some(Box::new(error))) };
    match path {
        "Error::OsError" => error(E::OsError(io_error(OsError::try_convert(value)?))),
        "Error::HotKeyParseError" => {
            let inner = parse_error(ParseParts::try_convert(value)?).ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    "the field is no variant of Hotkey::HotKeyParseError",
                )
            })?;
            error(E::HotKeyParseError(inner))
        }
        "Error::FailedToRegister" => error(E::FailedToRegister(text()?)),
        "Error::FailedToUnRegister" => error(E::FailedToUnRegister(rebuilt()?)),
        "Error::AlreadyRegistered" => error(E::AlreadyRegistered(rebuilt()?)),
        "Error::FailedToWatchMediaKeyEvent" => error(E::FailedToWatchMediaKeyEvent),
        "Hotkey::HotKeyParseError::UnsupportedKey" => parse(P::UnsupportedKey(text()?)),
        "Hotkey::HotKeyParseError::EmptyToken" => parse(P::EmptyToken(text()?)),
        "Hotkey::HotKeyParseError::InvalidFormat" => parse(P::InvalidFormat(text()?)),
        _ => Ok(None),
    }
}

/// The `Debug` text of the error class at `path` under
/// `Ferro::GlobalHotkey`, rebuilt from `value`, the field its variant
/// carries (`nil` for a unit variant): global-hotkey's derived `Debug`
/// (`src/error.rs:11`, `src/hotkey.rs:38`), keyboard-types'
/// (`src/code.rs:947`), and crossbeam's (`src/err.rs:53-74`). magnus
/// raises `TypeError` for a field of the wrong type, `nil` included, and
/// so does a path that names no error type with a `Debug`.
pub fn error_debug(ruby: &Ruby, path: RString, value: Option<Value>) -> Result<String, Error> {
    let value = value.unwrap_or_else(|| ruby.qnil().into_value_with(ruby));
    let path = path.to_string()?;
    shielded(ruby, || {
        if let Some(rebuilt) = rebuild(ruby, &path, value)? {
            return Ok(format!("{rebuilt:?}"));
        }
        unit_debug(&path).ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                format!("{path} is no error type with a Debug"),
            )
        })
    })
}

/// The `Display` text of the error class at `path` under
/// `Ferro::GlobalHotkey`, which global-hotkey's `thiserror` derive writes
/// from `value`, the field its variant carries (`src/error.rs:13-24`,
/// `src/hotkey.rs:40-45`): the message a variant built in Ruby takes, as
/// Rust's value has it. Raises `TypeError` as `error_debug` does.
pub fn error_display(ruby: &Ruby, path: RString, value: Value) -> Result<String, Error> {
    let path = path.to_string()?;
    shielded(ruby, || {
        rebuild(ruby, &path, value)?.map_or_else(
            || {
                Err(Error::new(
                    ruby.exception_type_error(),
                    format!("{path} is no variant of global-hotkey's errors"),
                ))
            },
            |rebuilt| Ok(rebuilt.to_string()),
        )
    })
}

/// What std's `Error` answers for the error class at `path` under
/// `Ferro::GlobalHotkey`, rebuilt from `value` as `error_display` does:
/// `description`, then `source` and `cause`. The classes that stand for no
/// variant (`base_error`) answer as a variant does. A `source` or `cause`
/// that is an error is raised as the gem's base `Error`, since the gem has
/// no Ruby value for one; none of global-hotkey's two types' variants has a
/// source (`src/error.rs:10-25`, `src/hotkey.rs:38-46`: no field is
/// `source`, nor `#[source]` or `#[from]` but `OsError`'s, which is
/// transparent to an `io::Error` with none), and the four types of other
/// crates that `unit_error` builds have an empty `impl Error`
/// (crossbeam-channel 0.5.17 `src/err.rs`, keyboard-types 0.8.3
/// `src/code.rs:954`). Raises `TypeError` as `error_debug` does.
pub fn error_std(ruby: &Ruby, path: RString, value: Option<Value>) -> Result<RArray, Error> {
    let value = value.unwrap_or_else(|| ruby.qnil().into_value_with(ruby));
    let path = path.to_string()?;
    shielded(ruby, || {
        let rebuilt: Rebuilt = match base_error(&path).or_else(|| unit_error(&path)) {
            Some(rebuilt) => rebuilt,
            None => rebuild(ruby, &path, value)?.ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    format!("{path} is no variant of global-hotkey's errors"),
                )
            })?,
        };
        let (description, source, cause) = std_answers(&*rebuilt);
        if let Some(held) = source.or(cause) {
            return Err(Error::new(
                ferro_global_hotkey_dylib::error::base_error(ruby)?,
                format!("global-hotkey's {path} answered an error the gem has no Ruby value for: {held}"),
            ));
        }
        Ok(ruby.ary_new_from_values(&[
            ruby.str_new(&description).into_value_with(ruby),
            ruby.qnil().into_value_with(ruby),
            ruby.qnil().into_value_with(ruby),
        ]))
    })
}
