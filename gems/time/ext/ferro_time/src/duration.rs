// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `SignedDuration` (time 0.3.55 `src/signed_duration.rs`).
//!
//! Every operation time documents as panicking is refused first, with
//! `RangeError` and the message time's `expect` or `panic!` carries, by
//! checking the condition time checks
//! (`gems/time/docs/contributors/design.md`, "Panics"). The tests drive each
//! real operation into its panic and compare messages.

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages and conditions of time 0.3.55's
//   SignedDuration (src/signed_duration.rs:443-861, :1457-1716)

// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `SignedDuration` (time 0.3.55 `src/signed_duration.rs`).
//!
//! Every operation time documents as panicking is refused first, with
//! `RangeError` and the message time's `expect` or `panic!` carries, by
//! checking the condition time checks
//! (`gems/time/docs/contributors/design.md`, "Panics"). The tests drive each
//! real operation into its panic and compare messages.

use magnus::{function, prelude::*, Error, RModule, RString, Ruby, Symbol, Value};
use time::SignedDuration;

use crate::calendar::unknown;
use crate::integer::{integer, Int};
use crate::values::NDuration;
use crate::{display_text, frozen, frozen_option, guarded, Failure};

// SPDX-SnippetEnd

pub use ferro_time_core::duration::*;

/// The constant named `name` (`:240-317`).
fn duration_constant(ruby: &Ruby, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    let value = guarded(ruby, || {
        Ok(match name.as_ref() {
            "ZERO" => SignedDuration::ZERO,
            "NANOSECOND" => SignedDuration::NANOSECOND,
            "MICROSECOND" => SignedDuration::MICROSECOND,
            "MILLISECOND" => SignedDuration::MILLISECOND,
            "SECOND" => SignedDuration::SECOND,
            "MINUTE" => SignedDuration::MINUTE,
            "HOUR" => SignedDuration::HOUR,
            "DAY" => SignedDuration::DAY,
            "WEEK" => SignedDuration::WEEK,
            "MIN" => SignedDuration::MIN,
            "MAX" => SignedDuration::MAX,
            other => return Err(unknown("SignedDuration", other)),
        })
    })?;
    Ok(frozen(ruby, NDuration(value)).as_value())
}

/// A duration made by `operation`, wrapped.
fn made(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<SignedDuration, Failure>,
) -> Result<Value, Error> {
    let value = guarded(ruby, operation)?;
    Ok(frozen(ruby, NDuration(value)).as_value())
}

fn duration_new(
    ruby: &Ruby,
    Int(seconds): Int<i64>,
    Int(nanoseconds): Int<i32>,
) -> Result<Value, Error> {
    made(ruby, || new(seconds, nanoseconds))
}

fn duration_unit(ruby: &Ruby, name: Symbol, Int(value): Int<i64>) -> Result<Value, Error> {
    let name = name.name()?;
    made(ruby, || unit(&name, value))
}

fn duration_nanoseconds_i128(ruby: &Ruby, Int(value): Int<i128>) -> Result<Value, Error> {
    made(ruby, || nanoseconds_i128(value))
}

/// `seconds_f64` or `saturating_seconds_f64` (`:579-747`).
fn duration_float(ruby: &Ruby, name: Symbol, seconds: f64) -> Result<Value, Error> {
    let name = name.name()?;
    made(ruby, || match name.as_ref() {
        "seconds_f64" => seconds_f64(seconds),
        "saturating_seconds_f64" => Ok(SignedDuration::saturating_seconds_f64(seconds)),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// `seconds_f32` or `saturating_seconds_f32` (`:579-747`). magnus takes
/// the Float as Rust's `as f32` rounds it (magnus 0.10.0
/// `src/try_convert.rs:181-186`).
fn duration_float32(ruby: &Ruby, name: Symbol, seconds: f32) -> Result<Value, Error> {
    let name = name.name()?;
    made(ruby, || match name.as_ref() {
        "seconds_f32" => seconds_f32(seconds),
        "saturating_seconds_f32" => Ok(SignedDuration::saturating_seconds_f32(seconds)),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// `checked_seconds_f64` (`:749-765`).
fn duration_checked_float(ruby: &Ruby, seconds: f64) -> Result<Value, Error> {
    let value = guarded(ruby, || Ok(SignedDuration::checked_seconds_f64(seconds)))?;
    Ok(frozen_option(ruby, value.map(NDuration)))
}

/// `checked_seconds_f32` (`:767-782`).
fn duration_checked_float32(ruby: &Ruby, seconds: f32) -> Result<Value, Error> {
    let value = guarded(ruby, || Ok(SignedDuration::checked_seconds_f32(seconds)))?;
    Ok(frozen_option(ruby, value.map(NDuration)))
}

/// `is_zero`, `is_negative`, or `is_positive` (`:319-363`).
fn duration_bool(ruby: &Ruby, value: &NDuration, name: Symbol) -> Result<bool, Error> {
    let name = name.name()?;
    let value = value.0;
    guarded(ruby, || match name.as_ref() {
        "is_zero" => Ok(value.is_zero()),
        "is_negative" => Ok(value.is_negative()),
        "is_positive" => Ok(value.is_positive()),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// The whole and subsecond counts (`:863-1049`).
fn duration_int(ruby: &Ruby, value: &NDuration, name: Symbol) -> Result<i128, Error> {
    let name = name.name()?;
    let value = value.0;
    guarded(ruby, || {
        Ok(match name.as_ref() {
            "whole_weeks" => value.whole_weeks().into(),
            "whole_days" => value.whole_days().into(),
            "whole_hours" => value.whole_hours().into(),
            "whole_minutes" => value.whole_minutes().into(),
            "whole_seconds" => value.whole_seconds().into(),
            "whole_milliseconds" => value.whole_milliseconds(),
            "subsec_milliseconds" => value.subsec_milliseconds().into(),
            "whole_microseconds" => value.whole_microseconds(),
            "subsec_microseconds" => value.subsec_microseconds().into(),
            "whole_nanoseconds" => value.whole_nanoseconds(),
            "subsec_nanoseconds" => value.subsec_nanoseconds().into(),
            other => return Err(unknown("SignedDuration", other)),
        })
    })
}

/// `as_seconds_f64` or `as_seconds_f32` (`:939-963`), the latter widened
/// to a Float exactly.
fn duration_as_float(ruby: &Ruby, value: &NDuration, name: Symbol) -> Result<f64, Error> {
    let name = name.name()?;
    let value = value.0;
    guarded(ruby, || match name.as_ref() {
        "as_seconds_f64" => Ok(value.as_seconds_f64()),
        "as_seconds_f32" => Ok(f64::from(value.as_seconds_f32())),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// `abs` (`:365-370`).
fn duration_abs(ruby: &Ruby, value: &NDuration) -> Result<Value, Error> {
    let value = value.0;
    made(ruby, || Ok(value.abs()))
}

/// `checked_add`, `checked_sub`, `saturating_add`, or `saturating_sub`
/// with another duration (`:1051-1286`); the checked forms answer `nil`.
fn duration_with(
    ruby: &Ruby,
    value: &NDuration,
    name: Symbol,
    other: &NDuration,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, other) = (value.0, other.0);
    let result = guarded(ruby, || {
        Ok(match name.as_ref() {
            "checked_add" => value.checked_add(other),
            "checked_sub" => value.checked_sub(other),
            "saturating_add" => Some(value.saturating_add(other)),
            "saturating_sub" => Some(value.saturating_sub(other)),
            other => return Err(unknown("SignedDuration", other)),
        })
    })?;
    Ok(frozen_option(ruby, result.map(NDuration)))
}

/// `checked_mul`, `checked_div`, or `saturating_mul` by an `i32`
/// (`:1108-1296`).
fn duration_by(
    ruby: &Ruby,
    value: &NDuration,
    name: Symbol,
    Int(scalar): Int<i32>,
) -> Result<Value, Error> {
    let name = name.name()?;
    let value = value.0;
    let result = guarded(ruby, || {
        Ok(match name.as_ref() {
            "checked_mul" => value.checked_mul(scalar),
            "checked_div" => value.checked_div(scalar),
            "saturating_mul" => Some(value.saturating_mul(scalar)),
            other => return Err(unknown("SignedDuration", other)),
        })
    })?;
    Ok(frozen_option(ruby, result.map(NDuration)))
}

/// `checked_neg` (`:1158-1176`).
fn duration_checked_neg(ruby: &Ruby, value: &NDuration) -> Result<Value, Error> {
    let value = value.0;
    let result = guarded(ruby, || Ok(value.checked_neg()))?;
    Ok(frozen_option(ruby, result.map(NDuration)))
}

/// `+`, `-` with another duration, or `-@`.
fn duration_op(
    ruby: &Ruby,
    value: &NDuration,
    name: Symbol,
    other: &NDuration,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, other) = (value.0, other.0);
    made(ruby, || match name.as_ref() {
        "+" => add(value, other),
        "-" => sub(value, other),
        "-@" => neg(value),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// An Integer scalar, as the `i32` impl takes it, Rust's type for an
/// integer literal; magnus raises `RangeError` outside it. The other
/// integer impls reinterpret large unsigned values as negative, so
/// `duration * 200` through the `u8` impl would multiply by -56.
fn scalar(value: Value) -> Result<i128, Error> {
    integer::<i32>(value).map(i128::from)
}

/// `*` or `/` by an Integer.
fn duration_scale_int(
    ruby: &Ruby,
    value: &NDuration,
    name: Symbol,
    rhs: Value,
) -> Result<Value, Error> {
    let name = name.name()?;
    let value = value.0;
    let rhs = scalar(rhs)?;
    made(ruby, || match name.as_ref() {
        "*" => mul_int(value, rhs),
        "/" => div_int(value, rhs),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// `*` or `/` by a Float.
fn duration_scale_float(
    ruby: &Ruby,
    value: &NDuration,
    name: Symbol,
    rhs: f64,
) -> Result<Value, Error> {
    let name = name.name()?;
    let value = value.0;
    made(ruby, || match name.as_ref() {
        "*" => mul_float(value, rhs),
        "/" => div_float(value, rhs),
        other => Err(unknown("SignedDuration", other)),
    })
}

/// `Display` with a precision, for `to_s(precision)`.
fn duration_display_precision(
    ruby: &Ruby,
    value: &NDuration,
    Int(precision): Int<usize>,
) -> Result<RString, Error> {
    let value = value.0;
    let precise = guarded(ruby, || Precise::new(value, precision))?;
    display_text(ruby, &precise)
}

/// `Div<SignedDuration>` (`:1840-1851`), a Float.
fn duration_ratio(ruby: &Ruby, value: &NDuration, other: &NDuration) -> Result<f64, Error> {
    let (value, other) = (value.0, other.0);
    guarded(ruby, || Ok(value / other))
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("duration_constant", function!(duration_constant, 1))?;
    native.define_singleton_method("duration_new", function!(duration_new, 2))?;
    native.define_singleton_method("duration_unit", function!(duration_unit, 2))?;
    native.define_singleton_method(
        "duration_nanoseconds_i128",
        function!(duration_nanoseconds_i128, 1),
    )?;
    native.define_singleton_method("duration_float", function!(duration_float, 2))?;
    native.define_singleton_method("duration_float32", function!(duration_float32, 2))?;
    native.define_singleton_method(
        "duration_checked_float",
        function!(duration_checked_float, 1),
    )?;
    native.define_singleton_method(
        "duration_checked_float32",
        function!(duration_checked_float32, 1),
    )?;
    native.define_singleton_method("duration_bool", function!(duration_bool, 2))?;
    native.define_singleton_method("duration_int", function!(duration_int, 2))?;
    native.define_singleton_method("duration_as_float", function!(duration_as_float, 2))?;
    native.define_singleton_method("duration_abs", function!(duration_abs, 1))?;
    native.define_singleton_method("duration_with", function!(duration_with, 3))?;
    native.define_singleton_method("duration_by", function!(duration_by, 3))?;
    native.define_singleton_method("duration_checked_neg", function!(duration_checked_neg, 1))?;
    native.define_singleton_method("duration_op", function!(duration_op, 3))?;
    native.define_singleton_method("duration_scale_int", function!(duration_scale_int, 3))?;
    native.define_singleton_method("duration_scale_float", function!(duration_scale_float, 3))?;
    native.define_singleton_method("duration_ratio", function!(duration_ratio, 2))?;
    native.define_singleton_method(
        "duration_display_precision",
        function!(duration_display_precision, 2),
    )?;
    Ok(())
}
