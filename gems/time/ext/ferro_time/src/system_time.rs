// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Ruby's `::Time` as std's `SystemTime`,
//! and time's impls with it (time 0.3.55
//! `src/interop/offsetdatetime_systemtime.rs`,
//! `src/interop/utcdatetime_systemtime.rs`,
//! `src/interop/systemdatetime_timestamp.rs`, and `Add` and `Sub` of
//! `SignedDuration` for `SystemTime` in `src/signed_duration.rs:1939-2000`),
//! on either side.
//!
//! A `::Time` crosses as its whole seconds since the epoch and its
//! nanoseconds (`Time#to_i`, `Time#nsec`, floor and remainder), the
//! `SystemTime` is built from them as Rust would, and time's own `From`,
//! `PartialEq`, `PartialOrd`, and `Sub` run on it. Each step time or std
//! would panic on is refused first with `RangeError` and its message.

use crate::Raise;

use magnus::{function, prelude::*, Error, IntoValue, RModule, Ruby, Symbol, Value};

use crate::calendar::unknown;
use crate::values::{NDuration, NOffsetDateTime, NTimestamp, NUtc};
use crate::{frozen, guarded};
pub use ferro_time_core::system_time::*;

fn offset_date_time_from_system_time(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
) -> Result<Value, Error> {
    let value = guarded(ruby, || offset_from(system_time(seconds, nanoseconds)?))?;
    Ok(frozen(ruby, NOffsetDateTime(value)).as_value())
}

fn utc_from_system_time(ruby: &Ruby, seconds: i64, nanoseconds: u32) -> Result<Value, Error> {
    let value = guarded(ruby, || utc_from(system_time(seconds, nanoseconds)?))?;
    Ok(frozen(ruby, NUtc(value)).as_value())
}

fn offset_date_time_to_system_time(
    ruby: &Ruby,
    value: &NOffsetDateTime,
) -> Result<(i64, u32), Error> {
    let value = value.0;
    guarded(ruby, || Ok(since_epoch(system_from_offset(value)?)))
}

fn utc_to_system_time(ruby: &Ruby, value: &NUtc) -> Result<(i64, u32), Error> {
    let value = value.0;
    guarded(ruby, || Ok(since_epoch(system_from_utc(value)?)))
}

/// `==`, `<=>`, or `-` with a `SystemTime` on the right
/// (`offsetdatetime_systemtime.rs:7-57`, `utcdatetime_systemtime.rs:7-59`):
/// each converts the `SystemTime` with time's `From` first, so each
/// refuses what that `From` panics on.
macro_rules! with_system_time {
    ($name:ident, $wrapper:ident, $from:ident, $owner:literal) => {
        fn $name(
            ruby: &Ruby,
            value: &$wrapper,
            operator: Symbol,
            seconds: i64,
            nanoseconds: u32,
        ) -> Result<Value, Error> {
            let operator = operator.name()?;
            let value = value.0;
            let time = guarded(ruby, || {
                let time = system_time(seconds, nanoseconds)?;
                $from(time)?;
                Ok(time)
            })?;
            match operator.as_ref() {
                "==" => Ok(guarded(ruby, || Ok(value == time))?.into_value_with(ruby)),
                "<=>" => Ok(
                    guarded(ruby, || Ok(value.partial_cmp(&time).map(|o| o as i8)))?
                        .into_value_with(ruby),
                ),
                "-" => {
                    let difference = guarded(ruby, || Ok(value - time))?;
                    Ok(frozen(ruby, NDuration(difference)).as_value())
                }
                other => Err(unknown($owner, other).into_error(ruby)),
            }
        }
    };
}

with_system_time!(
    offset_date_time_with_system_time,
    NOffsetDateTime,
    offset_from,
    "OffsetDateTime"
);
with_system_time!(utc_with_system_time, NUtc, utc_from, "UtcDateTime");

/// `::Time#+` or `#-` with a `SignedDuration` under
/// `SystemTimeArithmetic`, as the seconds and nanoseconds of the
/// resulting `SystemTime`.
fn system_time_signed(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    operator: Symbol,
    duration: &NDuration,
) -> Result<(i64, u32), Error> {
    let operator = operator.name()?;
    let duration = duration.0;
    guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        Ok(since_epoch(signed(time, &operator, duration)?))
    })
}

/// `Sub<UtcDateTime> for SystemTime` (`utcdatetime_systemtime.rs:20-31`),
/// which converts the `SystemTime` with time's `From` first.
fn system_time_minus_utc(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NUtc,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        utc_from(time)?;
        Ok(time - value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `Sub<OffsetDateTime> for SystemTime` (`offsetdatetime_systemtime.rs:19-29`),
/// which converts the `SystemTime` with time's `From` first.
fn system_time_minus_offset_date_time(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NOffsetDateTime,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        offset_from(time)?;
        Ok(time - value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `Sub<Timestamp> for SystemTime` (`systemdatetime_timestamp.rs:25-37`).
fn system_time_minus_timestamp(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NTimestamp,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        minus_timestamp(system_time(seconds, nanoseconds)?, value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "offset_date_time_from_system_time",
        function!(offset_date_time_from_system_time, 2),
    )?;
    native.define_singleton_method("utc_from_system_time", function!(utc_from_system_time, 2))?;
    native.define_singleton_method(
        "offset_date_time_to_system_time",
        function!(offset_date_time_to_system_time, 1),
    )?;
    native.define_singleton_method("utc_to_system_time", function!(utc_to_system_time, 1))?;
    native.define_singleton_method(
        "offset_date_time_with_system_time",
        function!(offset_date_time_with_system_time, 4),
    )?;
    native.define_singleton_method("utc_with_system_time", function!(utc_with_system_time, 4))?;
    native.define_singleton_method("system_time_signed", function!(system_time_signed, 4))?;
    native.define_singleton_method("system_time_minus_utc", function!(system_time_minus_utc, 3))?;
    native.define_singleton_method(
        "system_time_minus_offset_date_time",
        function!(system_time_minus_offset_date_time, 3),
    )?;
    native.define_singleton_method(
        "system_time_minus_timestamp",
        function!(system_time_minus_timestamp, 3),
    )?;
    Ok(())
}
