// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The `Debug` and `Display` texts of each error, and what std's `Error`
//! answers for it.
//!
//! An error with a field crosses by the library's conversions, so the crate
//! writes its texts from the value itself. One without is looked up by its
//! class's path under `Ferro::GlobalHotkey`, since crossbeam's and
//! keyboard-types' errors are not global-hotkey's to convert.

use ferro_global_hotkey_core::error::{base_error, std_answers, unit_debug, unit_error, Rebuilt};
use ferro_global_hotkey_dylib::error::shielded;
use ferro_global_hotkey_dylib::global_hotkey::{self, hotkey::HotKeyParseError};
use ferro_global_hotkey_dylib::{error, RubyValue};
use magnus::{prelude::*, Error, RArray, RString, Ruby, Value};

/// The crate's value of `error`, an instance of one of global-hotkey's two
/// error types.
fn rebuilt(ruby: &Ruby, error: Value) -> Result<Rebuilt, Error> {
    if error.is_kind_of(error::base_error(ruby)?) {
        return Ok(Box::new(global_hotkey::Error::from_ruby(error)?));
    }
    Ok(Box::new(HotKeyParseError::from_ruby(error)?))
}

/// The crate's `Debug` text for `error`, which has a field
/// (`src/error.rs:11`, `src/hotkey.rs:38`).
pub fn error_debug(ruby: &Ruby, error: Value) -> Result<String, Error> {
    let error = rebuilt(ruby, error)?;
    shielded(ruby, || Ok(format!("{error:?}")))
}

/// The crate's `Display` text for `error`, which has a field, as its
/// `thiserror` derive writes it (`src/error.rs:13-24`,
/// `src/hotkey.rs:40-45`): the message a variant built in Ruby takes, as
/// Rust's value has it.
pub fn error_display(ruby: &Ruby, error: Value) -> Result<String, Error> {
    let error = rebuilt(ruby, error)?;
    shielded(ruby, || Ok(error.to_string()))
}

/// What std's `Error` answers for `error`, which has a field (`answers`).
pub fn error_std(ruby: &Ruby, error: Value) -> Result<RArray, Error> {
    let error = rebuilt(ruby, error)?;
    answers(ruby, &*error)
}

/// The `Debug` text of the error at `path` that has no field: global-hotkey's
/// (`src/error.rs:11`), keyboard-types' (`src/code.rs:947`), or crossbeam's
/// (`src/err.rs:53-74`).
pub fn fieldless_debug(ruby: &Ruby, path: RString) -> Result<String, Error> {
    let path = path.to_string()?;
    shielded(ruby, || {
        unit_debug(&path).ok_or_else(|| no_error(ruby, &path))
    })
}

/// What std's `Error` answers for the error at `path` that has no field
/// (`answers`). A class that stands for no variant answers as any variant
/// does (`base_error`).
pub fn fieldless_std(ruby: &Ruby, path: RString) -> Result<RArray, Error> {
    let path = path.to_string()?;
    let error = shielded(ruby, || {
        base_error(&path)
            .or_else(|| unit_error(&path))
            .ok_or_else(|| no_error(ruby, &path))
    })?;
    answers(ruby, &*error)
}

/// `TypeError` for a `path` with no error of that name.
fn no_error(ruby: &Ruby, path: &str) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!("{path} is no error type without a field"),
    )
}

/// What std's `Error` answers for `error`: `description`, then `source` and
/// `cause`.
///
/// A `source` or `cause` that is an error is raised as the gem's base
/// `Error`, since the gem has no Ruby value for one; none of global-hotkey's
/// two types' variants has a source (`src/error.rs:10-25`,
/// `src/hotkey.rs:38-46`: no field is `source`, nor `#[source]` or `#[from]`
/// but `OsError`'s, which is transparent to an `io::Error` with none), and
/// the error types of other crates have an empty `impl Error`
/// (crossbeam-channel 0.5.17 `src/err.rs`, keyboard-types 0.8.3
/// `src/code.rs:954`).
fn answers(ruby: &Ruby, error: &dyn std::error::Error) -> Result<RArray, Error> {
    let (description, source, cause) = shielded(ruby, || Ok(std_answers(error)))?;
    if let Some(held) = source.or(cause) {
        return Err(Error::new(
            error::base_error(ruby)?,
            format!("global-hotkey answered an error the gem has no Ruby value for: {held}"),
        ));
    }
    Ok(ruby.ary_new_from_values(&[
        ruby.str_new(&description).as_value(),
        ruby.qnil().as_value(),
        ruby.qnil().as_value(),
    ]))
}
