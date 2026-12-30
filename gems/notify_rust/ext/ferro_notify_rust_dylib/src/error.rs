// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! notify-rust's errors as Ruby exceptions.
//!
//! notify-rust's `Error` keeps its `ErrorKind` in a private field and has no
//! accessor (notify-rust 4.19.1 `src/error.rs:16-19`), so the core's
//! `failure.rs` reads the variant from the derived `Debug` text.
//!
//! Each exception raised for a value notify-rust returned keeps that
//! value's `Debug` text, formatted here, as `@debug`, which its Ruby
//! `debug` answers (`docs/contributors/design/translation.md`).

use std::sync::Arc;

use ferro_notify_rust_core::failure::classify;
use ferro_notify_rust_core::{panic_text, Panic};
use magnus::{
    prelude::*, Error, Exception, ExceptionClass, RClass, RModule, RObject, Ruby, TryConvert, Value,
};

use crate::kept::{CrateError, Kept, KEPT};

/// The class or module at `path` under `Ferro::NotifyRust`. Each step may be a
/// class, as `Error` is, so the lookup goes through `const_get`.
pub(crate) fn constant_at(ruby: &Ruby, path: &[&str]) -> Result<Value, Error> {
    let mut current: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("NotifyRust")?;
    for name in path {
        current = current.funcall("const_get", (*name, false))?;
    }
    Ok(current)
}

/// The class at `path` under `Ferro::NotifyRust`.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn class_at(ruby: &Ruby, path: &[&str]) -> Result<RClass, Error> {
    RClass::try_convert(constant_at(ruby, path)?)
}

/// An exception of the class at `path`, made with `arguments`, with each
/// instance variable that `keep` names set on it.
pub(crate) fn exception(
    ruby: &Ruby,
    path: &[&str],
    arguments: &[String],
    keep: &[(&str, Value)],
) -> Result<Exception, Error> {
    let class = class_at(ruby, path)?;
    let class = ExceptionClass::from_value(class.as_value()).ok_or_else(|| {
        Error::new(
            ruby.exception_type_error(),
            format!("{} is not an exception class", path.join("::")),
        )
    })?;
    let exception = match arguments {
        [] => class.new_instance(()),
        [only] => class.new_instance((only.as_str(),)),
        _ => Err(Error::new(
            ruby.exception_arg_error(),
            "an exception takes at most one argument",
        )),
    }?;
    // An exception is a plain object, which holds instance variables as any
    // object does.
    let object = RObject::try_convert(exception.as_value())?;
    for (name, value) in keep {
        object.ivar_set(*name, *value)?;
    }
    Ok(exception)
}

/// What a function called from Ruby returns to raise `made`, or the exception
/// that making it raised.
pub(crate) fn raising(made: Result<Exception, Error>) -> Error {
    made.map_or_else(|error| error, Error::from)
}

/// An exception of the class at `path`, made with `arguments`, keeping `debug`,
/// the `Debug` text of the Rust value it stands for, if there is one; or the
/// one that making it raised.
#[must_use]
pub fn raise(ruby: &Ruby, path: &[&str], arguments: &[String], debug: Option<String>) -> Error {
    raising(debug.map_or_else(
        || exception(ruby, path, arguments, &[]),
        |debug| {
            let debug = ruby.str_new(&debug).as_value();
            exception(ruby, path, arguments, &[("@debug", debug)])
        },
    ))
}

/// `Ferro::NotifyRust::Error` with `message`, for a panic, which is no
/// value of notify-rust's, so it keeps no `Debug` text.
pub fn base(ruby: &Ruby, message: impl Into<String>) -> Error {
    raise(ruby, &["Error"], &[message.into()], None)
}

/// The `IOError` a handle that a consuming call used up raises, as a
/// closed IO does (`docs/contributors/design/translation.md`); `by`
/// names that call.
#[must_use]
pub fn consumed(ruby: &Ruby, by: &str) -> Error {
    Error::new(
        ruby.exception_io_error(),
        format!("Ferro::NotifyRust::NotificationHandle consumed by {by}"),
    )
}

/// The base `Error` for a panic inside notify-rust.
#[must_use]
pub fn panicked(ruby: &Ruby, panic: &Panic) -> Error {
    base(ruby, panic_text(panic))
}

/// What a function called from Ruby returns to raise one of notify-rust's
/// errors: the exception that stands for it.
///
/// The exception keeps the error's `Debug` text and the error itself, so that
/// an extension that takes the exception gets the error back (`values.rs`).
#[must_use]
pub fn raised(ruby: &Ruby, error: impl Into<Arc<notify_rust::error::Error>>) -> Error {
    raising(exception_for(ruby, error.into()))
}

/// The exception that [`raised`] raises for `error`.
pub(crate) fn exception_for(
    ruby: &Ruby,
    error: Arc<notify_rust::error::Error>,
) -> Result<Exception, Error> {
    let debug = format!("{error:?}");
    let target = classify(&debug, &error.to_string());
    let debug = ruby.str_new(&debug).as_value();
    let kept = Kept::of(ruby, CrateError::Notify(error));
    exception(
        ruby,
        &target.path,
        &target.arguments,
        &[("@debug", debug), (KEPT, kept)],
    )
}
