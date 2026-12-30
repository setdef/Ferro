// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The exceptions the library raises: raw-window-handle's `HandleError` as
//! the class that stands for it, both ways, and Ruby's built-in classes for
//! what Rust's types or a lookup refuse.

use std::num::NonZeroU32;

use ferro_magnus_dylib::magnus::{
    value::ReprValue, Error, Exception, ExceptionClass, Module, Ruby, TryConvert, Value,
};
use ferro_raw_window_handle_core::{
    capture, handle_error_name, handle_error_named, Panic, Refusal, OFF_MAIN,
};
use raw_window_handle::HandleError;

use crate::values::{gem, wrong_type, RubyValue};

/// The exception for a handle that can't cross: `ArgumentError`, or
/// `ThreadError` where nothing reaches the main thread.
#[must_use]
pub fn refused(ruby: &Ruby, refusal: Refusal) -> Error {
    match refusal {
        Refusal::Argument(message) => Error::new(ruby.exception_arg_error(), message),
        Refusal::OffMain => Error::new(ruby.exception_thread_error(), OFF_MAIN),
    }
}

/// What a function called from Ruby returns to raise `error`: its exception,
/// or the one that making it raised.
#[must_use]
pub fn raised(ruby: &Ruby, error: HandleError) -> Error {
    error
        .into_ruby(ruby)
        .and_then(Exception::try_convert)
        .map_or_else(|error| error, Error::from)
}

/// The `RuntimeError` for a panic in the work a lookup ran, since
/// raw-window-handle has no error type that stands for one.
pub fn panicked(ruby: &Ruby, panic: &Panic) -> Error {
    Error::new(
        ruby.exception_runtime_error(),
        format!(
            "the work with a raw-window-handle handle panicked: {}",
            panic.0
        ),
    )
}

/// What `call`, which reaches raw-window-handle's code or a caller's
/// implementation of its traits, answers, run under `catch_unwind`, since a
/// panic that reached magnus would end the process.
///
/// # Errors
///
/// The `RuntimeError` of a panic.
pub fn caught<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    capture(call).map_err(|panic| panicked(ruby, &panic))
}

/// The `RangeError` for a zero where raw-window-handle holds a number or a
/// pointer that can't be zero, with the text Rust gives when it converts one
/// (`TryFromIntError`).
pub fn zero(ruby: &Ruby) -> Error {
    let message = NonZeroU32::try_from(0_u32)
        .err()
        .map_or_else(String::new, |error| error.to_string());
    Error::new(ruby.exception_range_error(), message)
}

/// `HandleError`, by the name of its variant
/// (raw-window-handle 0.6.2 `src/lib.rs:347-376`).
impl RubyValue for HandleError {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let base: ExceptionClass = gem(&ruby)?.const_get("HandleError")?;
        for name in ["NotSupported", "Unavailable"] {
            if value.is_kind_of(base.const_get::<_, ExceptionClass>(name)?) {
                return caught(&ruby, || handle_error_named(name))?
                    .ok_or_else(|| wrong_type(&ruby, value, base));
            }
        }
        if value.is_kind_of(base) {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!(
                    "{} is no variant of raw-window-handle's HandleError",
                    value.class()
                ),
            ));
        }
        Err(wrong_type(&ruby, value, base))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        gem(ruby)?
            .const_get::<_, ExceptionClass>("HandleError")?
            .const_get::<_, ExceptionClass>(caught(ruby, || handle_error_name(&self))?)?
            .funcall("new", ())
    }
}
