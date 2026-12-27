// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's operations with std's `Duration`
//! (`docs/contributors/design/translation.md`: any Numeric number of
//! seconds in, a Rational number of seconds out).
//!
//! Ruby hands a std `Duration` over as its whole seconds and nanoseconds,
//! `[seconds, nanoseconds]`, which `Std` reads; `lib/ferro/time/internal/arguments.rb`
//! makes the pair from a Numeric. A std `Duration` coming back crosses as
//! its whole nanoseconds, which Ruby divides into a Rational. Every
//! operator time documents as panicking is refused first, with
//! `RangeError` and the panic's text, and the tests drive each real
//! operator into its panic and compare messages.

use std::cmp::Ordering;
use std::time::Duration as StdDuration;

use magnus::{function, prelude::*, Error, RModule, Ruby, Symbol, TryConvert, Value};
use time::SignedDuration;

use crate::calendar::unknown;
use crate::values::{NDate, NDuration, NOffsetDateTime, NPlain, NTime, NTimestamp, NUtc};
use crate::{frozen, frozen_option, guarded, Failure};
pub use ferro_time_core::std_duration::*;

/// A std `Duration` from Ruby's `[seconds, nanoseconds]`. magnus refuses
/// seconds outside `u64` with `RangeError`, as it refuses every Integer
/// outside a Rust parameter's type.
#[derive(Clone, Copy)]
pub struct Std(pub StdDuration);

impl TryConvert for Std {
    fn try_convert(value: Value) -> Result<Self, Error> {
        let (seconds, nanoseconds): (u64, u32) = TryConvert::try_convert(value)?;
        if nanoseconds >= 1_000_000_000 {
            let ruby = Ruby::get_with(value);
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("{nanoseconds} nanoseconds is not under a second"),
            ));
        }
        Ok(Self(StdDuration::new(seconds, nanoseconds)))
    }
}

/// The seconds and nanoseconds of `Duration::try_from_secs_f64(seconds)`,
/// or `ArgumentError` with core's text where `Duration::from_secs_f64`
/// would panic: a negative, NaN, or infinite count, or one past the
/// range. core rounds a Float to the nearest nanosecond, ties to even
/// (`library/core/src/time.rs:1900-1937` at Rust 1.99.1).
fn std_from_secs_f64(ruby: &Ruby, seconds: f64) -> Result<(u64, u32), Error> {
    let value = guarded(ruby, || {
        StdDuration::try_from_secs_f64(seconds)
            .map_err(|failure| Failure::Argument(failure.to_string()))
    })?;
    Ok((value.as_secs(), value.subsec_nanos()))
}

/// `SignedDuration::unsigned_abs` (`signed_duration.rs:375-391`).
fn duration_unsigned_abs(ruby: &Ruby, value: &NDuration) -> Result<u128, Error> {
    let value = value.0;
    guarded(ruby, || Ok(nanoseconds(value.unsigned_abs())))
}

/// `TryFrom<SignedDuration> for StdDuration` (`signed_duration.rs:1438-1455`),
/// raising `ConversionRange` for a negative duration.
fn duration_to_std(ruby: &Ruby, value: &NDuration) -> Result<u128, Error> {
    let value = value.0;
    guarded(ruby, || Ok(nanoseconds(StdDuration::try_from(value)?)))
}

/// `TryFrom<StdDuration> for SignedDuration` (`signed_duration.rs:1423-1436`),
/// raising `ConversionRange` past `i64` seconds.
fn duration_try_from_std(ruby: &Ruby, std: Std) -> Result<Value, Error> {
    let value = guarded(ruby, || Ok(SignedDuration::try_from(std.0)?))?;
    Ok(frozen(ruby, NDuration(value)).as_value())
}

/// `+` or `-` with a std `Duration` on the right, or `rsub`, std's `-`
/// with the duration on the right.
fn duration_std(ruby: &Ruby, value: &NDuration, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || match name.as_ref() {
        "+" => add(value, std),
        "-" => sub(value, std),
        "rsub" => rsub(std, value),
        other => Err(unknown("SignedDuration", other)),
    })?;
    Ok(frozen(ruby, NDuration(result)).as_value())
}

/// `PartialEq<StdDuration> for SignedDuration` (`signed_duration.rs:1879-1884`).
fn duration_std_eq(ruby: &Ruby, value: &NDuration, std: Std) -> Result<bool, Error> {
    let (value, std) = (value.0, std.0);
    guarded(ruby, || Ok(value == std))
}

/// `PartialOrd<StdDuration> for SignedDuration` (`signed_duration.rs:1893-1910`),
/// as `<=>` answers it.
fn duration_std_cmp(ruby: &Ruby, value: &NDuration, std: Std) -> Result<Option<i8>, Error> {
    let (value, std) = (value.0, std.0);
    guarded(ruby, || {
        Ok(value.partial_cmp(&std).map(|order| order as i8))
    })
}

/// `PartialOrd<SignedDuration> for StdDuration` (`signed_duration.rs:1912-1917`).
fn std_duration_cmp(ruby: &Ruby, std: Std, value: &NDuration) -> Result<Option<i8>, Error> {
    let (std, value) = (std.0, value.0);
    guarded(ruby, || {
        Ok(std.partial_cmp(&value).map(|order: Ordering| order as i8))
    })
}

/// `Div<SignedDuration> for StdDuration` (`signed_duration.rs:1866-1877`),
/// a Float.
fn std_duration_ratio(ruby: &Ruby, std: Std, value: &NDuration) -> Result<f64, Error> {
    let (std, value) = (std.0, value.0);
    guarded(ruby, || Ok(std / value))
}

/// `checked_add_std`, `checked_sub_std`, `+`, or `-` with a std
/// `Duration` on a `Date` (`date.rs:880-1044`, `:1675-1737`).
fn date_std(ruby: &Ruby, value: &NDate, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || date(value, &name, std))?;
    Ok(frozen_option(ruby, result.map(NDate)))
}

/// `+` or `-` with a std `Duration` on a `Time`, which wraps past
/// midnight and never panics (`time.rs:1110-1180`).
fn time_std(ruby: &Ruby, value: &NTime, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || match name.as_ref() {
        "+" => Ok(value + std),
        "-" => Ok(value - std),
        other => Err(unknown("Time", other)),
    })?;
    Ok(frozen(ruby, NTime(result)).as_value())
}

/// `+` or `-` with a std `Duration` on a `PlainDateTime`.
fn plain_std(ruby: &Ruby, value: &NPlain, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || plain(value, &name, std))?;
    Ok(frozen(ruby, NPlain(result)).as_value())
}

/// `+` or `-` with a std `Duration` on a `UtcDateTime`.
fn utc_std(ruby: &Ruby, value: &NUtc, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || utc(value, &name, std))?;
    Ok(frozen(ruby, NUtc(result)).as_value())
}

/// `+` or `-` with a std `Duration` on an `OffsetDateTime`.
fn offset_date_time_std(
    ruby: &Ruby,
    value: &NOffsetDateTime,
    name: Symbol,
    std: Std,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || offset(value, &name, std))?;
    Ok(frozen(ruby, NOffsetDateTime(result)).as_value())
}

/// `+` or `-` with a std `Duration` on a `Timestamp`.
fn timestamp_std(ruby: &Ruby, value: &NTimestamp, name: Symbol, std: Std) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, std) = (value.0, std.0);
    let result = guarded(ruby, || timestamp(value, &name, std))?;
    Ok(frozen(ruby, NTimestamp(result)).as_value())
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("std_from_secs_f64", function!(std_from_secs_f64, 1))?;
    native.define_singleton_method("duration_unsigned_abs", function!(duration_unsigned_abs, 1))?;
    native.define_singleton_method("duration_to_std", function!(duration_to_std, 1))?;
    native.define_singleton_method("duration_try_from_std", function!(duration_try_from_std, 1))?;
    native.define_singleton_method("duration_std", function!(duration_std, 3))?;
    native.define_singleton_method("duration_std_eq", function!(duration_std_eq, 2))?;
    native.define_singleton_method("duration_std_cmp", function!(duration_std_cmp, 2))?;
    native.define_singleton_method("std_duration_cmp", function!(std_duration_cmp, 2))?;
    native.define_singleton_method("std_duration_ratio", function!(std_duration_ratio, 2))?;
    native.define_singleton_method("date_std", function!(date_std, 3))?;
    native.define_singleton_method("time_std", function!(time_std, 3))?;
    native.define_singleton_method("plain_std", function!(plain_std, 3))?;
    native.define_singleton_method("utc_std", function!(utc_std, 3))?;
    native.define_singleton_method("offset_date_time_std", function!(offset_date_time_std, 3))?;
    native.define_singleton_method("timestamp_std", function!(timestamp_std, 3))?;
    Ok(())
}
