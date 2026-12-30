// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! notify-rust's errors as Ruby exceptions.
//!
//! notify-rust's `Error` keeps its `ErrorKind` in a private field and has no
//! accessor (notify-rust 4.19.0 `src/error.rs:16-19`), so the core's
//! `failure.rs` reads the variant from the derived `Debug` text.
//!
//! Each exception raised for a value notify-rust returned keeps that
//! value's `Debug` text, formatted here, as `@debug`, which its Ruby
//! `debug` answers (`docs/contributors/design/translation.md`).

use ferro_notify_rust_core::failure::classify;
use ferro_notify_rust_core::{panic_text, Panic};
use magnus::{
    prelude::*, Error, ExceptionClass, RClass, RModule, RObject, Ruby, TryConvert, Value,
};

/// The class at `path` under `Ferro::NotifyRust`. Each step may be a
/// class, as `Error` is, so the lookup goes through `const_get`.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn class_at(ruby: &Ruby, path: &[&str]) -> Result<RClass, Error> {
    let mut current: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("NotifyRust")?;
    for name in path {
        current = current.funcall("const_get", (*name, false))?;
    }
    RClass::try_convert(current)
}

/// An instance of the exception class at `path`, made with `arguments`,
/// keeping `debug`, the `Debug` text of the Rust value it stands for, if
/// there is one; or the error looking it up raised.
#[must_use]
pub fn raise(ruby: &Ruby, path: &[&str], arguments: &[String], debug: Option<String>) -> Error {
    raise_keeping(ruby, path, arguments, debug, None)
}

/// `raise`, also keeping `extra`, an instance variable's name and value,
/// on the exception.
#[must_use]
pub fn raise_keeping(
    ruby: &Ruby,
    path: &[&str],
    arguments: &[String],
    debug: Option<String>,
    extra: Option<(&str, Value)>,
) -> Error {
    let made = class_at(ruby, path).and_then(|class| {
        let class = ExceptionClass::from_value(class.as_value()).ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                format!("{} is not an exception class", path.join("::")),
            )
        })?;
        match arguments {
            [] => class.new_instance(()),
            [only] => class.new_instance((only.as_str(),)),
            _ => Err(Error::new(
                ruby.exception_arg_error(),
                "an exception takes at most one argument",
            )),
        }
    });
    let kept = made.and_then(|exception| {
        if let Some(text) = debug {
            // An exception is a plain object, which holds instance
            // variables as any object does.
            RObject::try_convert(exception.as_value())?.ivar_set("@debug", text)?;
        }
        if let Some((name, value)) = extra {
            RObject::try_convert(exception.as_value())?.ivar_set(name, value)?;
        }
        Ok(exception)
    });
    match kept {
        Ok(exception) => Error::from(exception),
        Err(error) => error,
    }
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

/// The Ruby exception for one of notify-rust's errors, keeping its
/// `Debug` text.
#[must_use]
pub fn notify_error(ruby: &Ruby, error: &notify_rust::error::Error) -> Error {
    let debug = format!("{error:?}");
    let target = classify(&debug, &error.to_string());
    raise(ruby, &target.path, &target.arguments, Some(debug))
}
